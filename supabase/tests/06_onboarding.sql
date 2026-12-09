-- ===========================================================================
-- Onboarding, Zugang für das Kind, Vertretung, 18. Geburtstag
-- (Spezifikation Paket 2, Abschnitte 5 und 6)
--
-- Pflichtpunkte aus Abschnitt 8: 7 (Onboarding), 9 (Kind-Zugang),
-- 10 (18. Geburtstag).
--
-- Übernommen aus alt/23_onboarding.sql (Stammdaten, Pflicht des Passworts,
-- Meldung "Es fehlt noch: …") und alt/37_stammdaten.sql
-- (fehlende_stammdaten ergibt {Straße}).
-- ===========================================================================

/** Setzt ein Passwort für die Anmeldung der Person (wie nach der Einladung). */
create or replace function tests.passwort(p_auth uuid)
returns void
language sql as $f$
  update auth.users set encrypted_password = 'gesetzt' where id = p_auth;
$f$;

/** Öffnet das Onboarding der Person. */
create or replace function tests.onboarding_offen(p_person uuid)
returns void
language sql as $f$
  update public.personen set onboarding_abgeschlossen_am = null, onboarding_stammdaten_am = null
   where id = p_person;
$f$;

-- ---------------------------------------------------------------------------
-- Schritte
-- ---------------------------------------------------------------------------
create or replace function tests.test_fehlende_stammdaten()
returns setof text language plpgsql as $f$
begin
  return next is(private.fehlende_stammdaten('1980-01-01', 'weiblich', null, '77777', 'Ort', '1', null),
    array['Straße'], 'Es fehlt nur die Straße');
  return next is(private.fehlende_stammdaten('1980-01-01', 'weiblich', 'S', '77777', 'Ort', null, ' '),
    array['Telefon'], 'Telefon oder Mobil genügt, leer zählt nicht');
  return next is(private.fehlende_stammdaten(null, null, null, null, null, null, null),
    array['Geburtsdatum', 'Geschlecht', 'Straße', 'PLZ', 'Ort', 'Telefon'], 'Alles fehlt');
end; $f$;

create or replace function tests.test_onboarding_schritte()
returns setof text language plpgsql as $f$
declare a record; e record; k record;
begin
  perform tests.texte();
  perform tests.merkmalsarten();
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;

  return next is((select array_agg(schluessel) from private.onboarding_schritte(a.person_id)),
    array['passwort', 'stammdaten', 'rechtliches', 'notfallkontakt', 'mandat', 'einwilligungen', 'tennis', 'einstellungen'],
    'Die Schritte in ihrer Reihenfolge (Paket 4: mandat nach notfallkontakt, Paket 8: einstellungen am Ende)');
  return next is(private.onboarding_fehlt(a.person_id), array['passwort', 'stammdaten', 'rechtliches', 'mandat'],
    'Für Erwachsene sind Passwort, Stammdaten und Rechtliches Pflicht, mit Paket 4 auch das Mandat');
  return next is(private.onboarding_fehlt(k.person_id), array['stammdaten', 'rechtliches', 'notfallkontakt'],
    'Für ein Kind ohne Zugang kein Passwort, dafür der Notfallkontakt');

  perform tests.passwort(a.auth_id);
  update public.personen set lk = 'LK 20' where id = a.person_id;
  return next is((select erledigt from private.onboarding_schritte(a.person_id) where schluessel = 'passwort'), true,
    'Mit Passwort ist der Schritt erledigt');
  return next is((select erledigt from private.onboarding_schritte(a.person_id) where schluessel = 'tennis'), true,
    'Mit LK ist Tennis erledigt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 7: Onboarding
-- ---------------------------------------------------------------------------
create or replace function tests.test_onboarding_elternteil_fuer_sich_und_kind()
returns setof text language plpgsql as $f$
declare e record; k record; v_kopf text; v_stamm jsonb; v_iban text := tests.iban(42);
begin
  perform tests.texte();
  perform tests.glaeubiger();
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  perform tests.onboarding_offen(e.person_id);
  perform tests.onboarding_offen(k.person_id);
  perform tests.passwort(e.auth_id);
  v_kopf := k.person_id::text;
  v_stamm := jsonb_build_object('geschlecht', 'divers', 'strasse', 'Weg 3', 'plz', '77777', 'ort', 'Musterstadt',
                                'mobil', '0170 3');

  -- Für sich
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '23514',
    'Es fehlt noch: Stammdaten, Zustimmung zu den Rechtstexten, SEPA-Mandat.', 'Ohne Pflichtschritte kein Abschluss');
  begin
    perform public.onboarding_abschliessen();
  exception when check_violation then
    declare v_detail text;
    begin
      get stacked diagnostics v_detail = pg_exception_detail;
      return next is(v_detail, 'stammdaten,rechtliches,mandat', 'Im detail stehen die Schlüssel');
    end;
  end;
  return next throws_ok(format($$ select public.onboarding_stammdaten_speichern(%L) $$, v_stamm - 'strasse'),
    '22023', 'Bitte noch angeben: Straße.', 'Stammdaten mit Lücke werden abgewiesen');
  perform public.onboarding_stammdaten_speichern(v_stamm);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  -- Paket 4: Der Elternteil zahlt für das Kind und braucht ein Mandat.
  perform public.mandat_erteilen(v_iban, null, true);
  return next ok(public.onboarding_abschliessen() is not null, 'Der Elternteil schließt für sich ab');
  return next is((public.ich() ->> 'onboarding_offen')::boolean, false, 'ich() meldet kein offenes Onboarding');
  return next is((select (x ->> 'onboarding_offen')::boolean from jsonb_array_elements(public.ich() -> 'personen') x
                   where (x ->> 'id')::uuid = k.person_id), true, 'aber beim Kind');

  -- Für das Kind
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  return next is((public.mein_onboarding() ->> 'person_id')::uuid, k.person_id, 'mein_onboarding zeigt das Kind');
  perform public.onboarding_stammdaten_speichern(v_stamm || '{"geschlecht":"maennlich","notfall_name":"Oma","notfall_telefon":"0170 4"}');
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  return next ok(public.onboarding_abschliessen() is not null, 'Der Elternteil schließt für das Kind ab');
  perform set_config('role', 'postgres', true);

  return next is((select array_agg(distinct erteilt_von) from public.zustimmungen where person_id = k.person_id),
    array[e.person_id], 'erteilt_von der Zustimmungen des Kindes ist der Elternteil');
  return next is((select anrede from public.personen where id = k.person_id), 'herr'::public.anrede,
    'Die Anrede folgt aus dem Geschlecht');
end; $f$;

create or replace function tests.test_onboarding_kind_nicht_selbst()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  perform tests.texte();
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  perform tests.onboarding_offen(k.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '42501', null,
    'Ein Kind schließt sein Onboarding nicht selbst ab');
  return next throws_ok($$ select public.onboarding_stammdaten_speichern('{"ort":"X"}') $$, '42501', null,
    'und speichert keine Stammdaten');
  return next is((public.mein_onboarding() ->> 'minderjaehrig')::boolean, true, 'Es sieht sein Onboarding');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.mein_onboarding() $$, '42501', null, 'mein_onboarding unangemeldet');
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '42501', null, 'onboarding_abschliessen unangemeldet');
  return next throws_ok($$ select public.onboarding_stammdaten_speichern('{}') $$, '42501', null,
    'onboarding_stammdaten_speichern unangemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_onboarding_fremd()
returns setof text language plpgsql as $f$
declare a record; f record; v_kopf text;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into f from tests.person('Fremd') limit 1;
  perform tests.onboarding_offen(a.person_id);
  v_kopf := a.person_id::text;

  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, v_kopf);
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '42501', null,
    'Ein Fremder schließt nichts für andere ab');
  return next throws_ok($$ select public.mein_onboarding() $$, '42501', null, 'und liest kein fremdes Onboarding');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Ein schon abgeschlossenes Onboarding liefert den alten Zeitpunkt. */
create or replace function tests.test_onboarding_schon_abgeschlossen()
returns setof text language plpgsql as $f$
declare a record; v_am timestamptz;
begin
  select * into a from tests.person('Anna') limit 1;
  update public.personen set onboarding_abgeschlossen_am = '2026-01-01' where id = a.person_id;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  v_am := public.onboarding_abschliessen();
  perform set_config('role', 'postgres', true);
  return next is(v_am, '2026-01-01'::timestamptz, 'Der alte Zeitpunkt bleibt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 9: Kind-Zugang
-- ---------------------------------------------------------------------------
create or replace function tests.test_kind_zugang()
returns setof text language plpgsql as $f$
declare e record; k record; f record; v_kopf text; v_eigen text;
begin
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  v_kopf := k.person_id::text;
  v_eigen := (select email from public.personen where id = e.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, v_kopf);
  return next throws_ok($$ select public.kind_zugang_vorbereiten('kind-zugang@example.com') $$, '42501', null,
    'Ein Fremder bereitet keinen Zugang vor');
  return next throws_ok($$ select public.kind_zugang_pausieren(true) $$, '42501', null, 'und pausiert nicht');

  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  return next throws_ok(format($$ select public.kind_zugang_vorbereiten(%L) $$, v_eigen), '23514', null,
    'Nicht die eigene Adresse des Elternteils');
  return next throws_ok($$ select public.kind_zugang_vorbereiten('keine-adresse') $$, '22023', null,
    'Eine ungültige Adresse wird abgewiesen');
  perform public.kind_zugang_vorbereiten('Kind-Zugang@Example.com');
  perform set_config('role', 'postgres', true);
  return next is((select email::text from public.personen where id = k.person_id), 'kind-zugang@example.com',
    'Der Vertreter trägt die Adresse ein');

  -- Das Kind bekommt einen Zugang (Edge Function) und wird pausiert.
  update public.personen set auth_user_id = tests.anmeldung('kind-zugang@example.com') where id = k.person_id;
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  return next throws_ok($$ select public.kind_zugang_vorbereiten('anders@example.com') $$, '23514', null,
    'Mit Zugang nicht noch einmal');
  perform public.kind_zugang_pausieren(true);
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as((select auth_user_id from public.personen where id = k.person_id));
  return next is(private.handelnde_person(), null, 'Ein pausiertes Kind handelt nicht selbst');
  return next is(public.ich() ->> 'grund', 'pausiert', 'ich() nennt den Grund');
  perform set_config('role', 'postgres', true);
  return next is(private.ist_mitglied(k.person_id), true, 'Es bleibt Mitglied');

  -- Das Kind selbst kann die Pause nicht aufheben, der Elternteil schon.
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  perform public.kind_zugang_pausieren(false);
  perform set_config('role', 'postgres', true);
  perform tests.act_as((select auth_user_id from public.personen where id = k.person_id));
  return next is(private.handelnde_person(), k.person_id, 'Ohne Pause handelt das Kind wieder');
  return next throws_ok($$ select public.kind_zugang_pausieren(true) $$, '42501', null,
    'Das Kind pausiert sich nicht selbst');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.kind_zugang_vorbereiten('x@example.com') $$, '42501', null, 'Unangemeldet abgewiesen');
  return next throws_ok($$ select public.kind_zugang_pausieren(true) $$, '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Vertretung durch die Verwaltung
-- ---------------------------------------------------------------------------
create or replace function tests.test_vertretung_setzen()
returns setof text language plpgsql as $f$
declare vs record; e record; neu record; k record; m record; v_id uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into e from tests.person('Elternteil') limit 1;
  select * into neu from tests.person('Neuer', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  v_id := public.vertretung_setzen(k.person_id, neu.person_id);
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, m.person_id, neu.person_id), '23514', null,
    'Erwachsene werden nicht vertreten');
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, k.person_id, k.person_id), '23514', null,
    'Niemand vertritt sich selbst');
  perform set_config('role', 'postgres', true);

  return next is((select vertreter_id from public.vertretungen where vertretene_id = k.person_id and beendet_am is null),
    neu.person_id, 'Die neue Vertretung gilt, die alte ist beendet');
  return next is((select zahler_id from public.mitgliedschaften where person_id = k.person_id), e.person_id,
    'Der Zahler bleibt');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.vertretung_beenden(v_id);
  return next throws_ok(format($$ select public.vertretung_beenden(%L) $$, v_id), '23514', null, 'Zweimal beenden geht nicht');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.vertretungen where vertretene_id = k.person_id and beendet_am is null), 0,
    'Beendet');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, k.person_id, m.person_id), '42501', null,
    'Ein Mitglied setzt keine Vertretung');
  return next throws_ok(format($$ select public.vertretung_beenden(%L) $$, v_id), '42501', null,
    'und beendet keine');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, k.person_id, m.person_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 10: 18. Geburtstag
-- ---------------------------------------------------------------------------
create or replace function tests.test_volljaehrig_vier_wochen_vorher()
returns setof text language plpgsql as $f$
declare e record; k record; v_geb date := (private.heute() - interval '18 years')::date + 20;
begin
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true, v_geb) limit 1;

  perform private.volljaehrigkeit_lauf();
  perform private.volljaehrigkeit_lauf();
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = k.person_id and art = 'volljaehrig_bald'), 1,
    'Die Person bekommt die Nachricht genau einmal');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = e.person_id and betrifft_id = k.person_id and art = 'volljaehrig_bald'), 1,
    'der Vertreter auch');
  return next is((select count(*)::integer from cron.job where jobname = 'volljaehrigkeit'), 1,
    'Der Lauf ist täglich eingeplant');
end; $f$;

/** Die Nachricht kommt frühestens 28 Tage vorher. */
create or replace function tests.test_volljaehrig_nicht_zu_frueh()
returns setof text language plpgsql as $f$
declare e record; k28 record; k29 record;
begin
  select * into e from tests.person('Elternteil') limit 1;
  select * into k28 from tests.kind(e.person_id, true, (private.heute() - interval '18 years')::date + 28) limit 1;
  select * into k29 from tests.kind(e.person_id, true, (private.heute() - interval '18 years')::date + 29) limit 1;
  perform private.volljaehrigkeit_lauf();
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = k28.person_id and art = 'volljaehrig_bald'), 1, '28 Tage vorher: Nachricht');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = k29.person_id and art = 'volljaehrig_bald'), 0, '29 Tage vorher: noch nicht');
end; $f$;

/** Fiel der Lauf am Geburtstag aus, holt der nächste ihn nach, genau einmal. */
create or replace function tests.test_volljaehrig_nachlauf()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true, (private.heute() - interval '18 years')::date - 2) limit 1;
  update public.personen set zugang_pausiert_am = now() - interval '1 year' where id = k.person_id;

  perform private.volljaehrigkeit_lauf();
  perform private.volljaehrigkeit_lauf();
  return next is((select zugang_pausiert_am from public.personen where id = k.person_id), null,
    'Zwei Tage nach dem Geburtstag ist die Pause trotzdem weg');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = k.person_id and art = 'volljaehrig'), 1, 'mit genau einer Nachricht');
end; $f$;

create or replace function tests.test_volljaehrig_am_geburtstag()
returns setof text language plpgsql as $f$
declare e record; k record; v_geb date := (private.heute() - interval '18 years')::date;
begin
  perform tests.texte();
  -- Heute ist der 18. Geburtstag. Pause und Zustimmung stammen aus der Zeit
  -- als Kind.
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true, v_geb) limit 1;
  perform tests.zustimmen(k.person_id, e.person_id);
  update public.personen set zugang_pausiert_am = now() - interval '1 year' where id = k.person_id;

  return next ok(cardinality(private.offene_rechtstexte(k.person_id)) > 0,
    'Ab 18 zählen Zustimmungen des Elternteils nicht mehr');

  perform private.volljaehrigkeit_lauf();

  return next is((select zugang_pausiert_am from public.personen where id = k.person_id), null, 'Die Pause ist weg');
  return next is((select onboarding_abgeschlossen_am from public.personen where id = k.person_id), null,
    'Das Onboarding ist offen');
  return next is((select count(*)::integer from public.vertretungen
                   where vertretene_id = k.person_id and beendet_am is null and private.heute() < gueltig_bis), 0,
    'Die Vertretung gilt nicht mehr');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = e.person_id and betrifft_id = k.person_id and art = 'volljaehrig'), 1,
    'Der bisherige Vertreter erfährt es');
  return next is((select zahler_id from public.mitgliedschaften where person_id = k.person_id), e.person_id,
    'Der Zahler bleibt');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next is(private.handelnde_person(), k.person_id, 'Die Person handelt selbst');
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform set_config('role', 'postgres', true);
  return next is(private.offene_rechtstexte(k.person_id), '{}'::text[], 'Mit eigener Zustimmung ist nichts offen');
end; $f$;

/** Vertreter wird nur, wer nachweislich volljährig und nicht gesperrt ist. */
create or replace function tests.test_vertretung_setzen_vertreter_pruefen()
returns setof text language plpgsql as $f$
declare vs record; e record; k record; o record; g record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into o from tests.person('Ohne', null, true, false) limit 1;
  select * into g from tests.person('Gesperrt', null, true, false) limit 1;
  update public.personen set geburtsdatum = null where id = o.person_id;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  perform tests.act_as(vs.auth_id);
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, k.person_id, o.person_id), '23514', null,
    'Ohne Geburtsdatum kein Vertreter');
  return next throws_ok(format($$ select public.vertretung_setzen(%L, %L) $$, k.person_id, g.person_id), '23514', null,
    'Gesperrt kein Vertreter');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Onboarding sind eingespielt');
select * from extensions.finish();

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/23 test_onboarding_create_member_laesst_es_offen: divers ergibt die Anrede keine. */
create or replace function tests.test_onboarding_anrede_divers()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.onboarding_offen(a.person_id);
  perform tests.act_as(a.auth_id);
  perform public.onboarding_stammdaten_speichern(jsonb_build_object('geschlecht', 'divers', 'strasse', 'Weg 3',
    'plz', '77777', 'ort', 'Musterstadt', 'mobil', '0170 3'));
  perform set_config('role', 'postgres', true);
  return next is((select anrede from public.personen where id = a.person_id), 'keine'::public.anrede, 'divers: Anrede keine');
end; $f$;

/** alt/23 test_onboarding_offen_sperrt: die eigenen Daten bleiben bei offenem Onboarding erreichbar. */
create or replace function tests.test_onboarding_offen_was_geht()
returns setof text language plpgsql as $f$
declare n record;
begin
  perform tests.texte();
  perform tests.merkmalsarten();
  select * into n from tests.person('Neu') limit 1;
  perform tests.onboarding_offen(n.person_id);

  return next tests.als_lebt(n.auth_id, $$select public.ich()$$, 'ich()');
  return next tests.als_lebt(n.auth_id, $$select * from public.mein_profil()$$, 'mein_profil()');
  return next tests.als_lebt(n.auth_id, $$select public.mein_onboarding()$$, 'mein_onboarding()');
  return next tests.als_lebt(n.auth_id, $$select public.person_aendern('{"ort": "Anderswo"}')$$, 'die eigenen Daten ändern');
  return next tests.als_lebt(n.auth_id, $$select public.merkmal_setzen('t_mail', 'alle')$$, 'ein Merkmal setzen');
  return next tests.als_lebt(n.auth_id, $$select public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz'])$$,
    'den Rechtstexten zustimmen');
  perform tests.act_as(n.auth_id);
  return next is((select count(*)::integer from public.personen where id = n.person_id), 1, 'Die eigene Zeile ist lesbar');
  perform set_config('role', 'postgres', true);
end; $f$;
