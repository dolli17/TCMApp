-- ===========================================================================
-- Onboarding (Spezifikation Paket 2, Abschnitt 5)
--
-- Pflichtpunkt aus Abschnitt 8: 7 (Onboarding). Jede Person schließt ihr
-- Onboarding selbst ab, auch ein Kind.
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
declare a record; k record;
begin
  perform tests.texte();
  perform tests.merkmalsarten();
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind() limit 1;

  return next is((select array_agg(schluessel) from private.onboarding_schritte(a.person_id)),
    array['passwort', 'stammdaten', 'rechtliches', 'notfallkontakt', 'mandat', 'einwilligungen', 'tennis', 'einstellungen'],
    'Die Schritte in ihrer Reihenfolge (Paket 4: mandat nach notfallkontakt, Paket 8: einstellungen am Ende)');
  return next is(private.onboarding_fehlt(a.person_id), array['passwort', 'stammdaten', 'rechtliches', 'mandat'],
    'Für Erwachsene sind Passwort, Stammdaten und Rechtliches Pflicht, mit Paket 4 auch das Mandat');
  return next is(private.onboarding_fehlt(k.person_id), array['stammdaten', 'rechtliches', 'mandat'],
    'Ohne Zugang kein Passwort; der Notfallkontakt ist freiwillig, das Mandat Pflicht wie für alle Mitglieder');
  return next is((select count(*) from unnest(array[a.person_id, k.person_id]) p(id), private.onboarding_schritte(p.id) s
                   where s.schluessel = 'notfallkontakt' and not s.pflicht),
    2::bigint, 'Der Notfallkontakt ist für Erwachsene und Kinder ein freiwilliger Schritt (Entscheidung vom 19.12.2026)');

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
create or replace function tests.test_onboarding_abschliessen()
returns setof text language plpgsql as $f$
declare a record; k record; v_stamm jsonb; v_iban text := tests.iban(42);
begin
  perform tests.texte();
  perform tests.glaeubiger();
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind() limit 1;
  perform tests.onboarding_offen(a.person_id);
  perform tests.onboarding_offen(k.person_id);
  perform tests.passwort(a.auth_id);
  v_stamm := jsonb_build_object('geschlecht', 'divers', 'strasse', 'Weg 3', 'plz', '77777', 'ort', 'Musterstadt',
                                'mobil', '0170 3');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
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
  -- Paket 4: Ein Mitglied braucht ein Mandat.
  perform public.mandat_erteilen(v_iban, 'Anna Tester', true);
  return next is((public.mein_onboarding() ->> 'person_id')::uuid, a.person_id, 'mein_onboarding zeigt die eigene Person');
  return next ok(not public.mein_onboarding() ? 'personen', 'und keine Liste weiterer Personen');
  return next ok(public.onboarding_abschliessen() is not null, 'Mit allen Pflichtschritten ist es abgeschlossen');
  return next is((public.ich() ->> 'onboarding_offen')::boolean, false, 'ich() meldet kein offenes Onboarding');
  perform set_config('role', 'postgres', true);

  return next is((select onboarding_abgeschlossen_am from public.personen where id = k.person_id), null,
    'Das Onboarding anderer Personen bleibt offen');
end; $f$;

/** Wer Zugang hat, schließt sein Onboarding selbst ab, auch ein Kind: der Notfallkontakt freiwillig, das eigene Mandat Pflicht. */
create or replace function tests.test_onboarding_kind_selbst()
returns setof text language plpgsql as $f$
declare k record; k2 record; v_stamm jsonb; v_iban text := tests.iban(43);
begin
  perform tests.texte();
  perform tests.glaeubiger();
  select * into k from tests.kind(true) limit 1;
  select * into k2 from tests.kind(true) limit 1;
  perform tests.onboarding_offen(k.person_id);
  perform tests.passwort(k.auth_id);
  v_stamm := jsonb_build_object('geschlecht', 'maennlich', 'strasse', 'Weg 3', 'plz', '77777', 'ort', 'Musterstadt',
                                'mobil', '0170 3');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next is((public.mein_onboarding() ->> 'person_id')::uuid, k.person_id, 'Die Person sieht ihr Onboarding');
  return next ok(not public.mein_onboarding() ? 'minderjaehrig', 'ohne Kennzeichen für das Alter');
  perform public.onboarding_stammdaten_speichern(v_stamm);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '23514',
    'Es fehlt noch: SEPA-Mandat.', 'Ohne Notfallkontakt, aber nicht ohne eigenes Mandat');
  return next throws_ok(format('select public.mandat_erteilen(%L, null, true)', v_iban), '22023',
    'Bitte den Kontoinhaber angeben.', 'Auch ein Kind gibt den Kontoinhaber selbst an, ohne Vorschlag');
  perform public.mandat_erteilen(v_iban, 'Erika Kontoinhaberin', true);
  return next ok(public.onboarding_abschliessen() is not null, 'Mit Mandat schließt sie selbst ab, wie alle anderen');
  return next is((public.ich() ->> 'onboarding_offen')::boolean, false, 'ich() meldet kein offenes Onboarding');
  perform set_config('role', 'postgres', true);

  return next is((select array_agg(distinct erteilt_von) from public.zustimmungen where person_id = k.person_id),
    array[k.person_id], 'Die Zustimmungen hat die Person selbst erteilt');
  return next is((select anrede from public.personen where id = k.person_id), 'herr'::public.anrede,
    'Die Anrede folgt aus dem Geschlecht');
  return next ok(not private.volljaehrig_am((select geburtsdatum from public.personen where id = k.person_id), private.heute()),
    'Sie war beim Abschluss minderjährig');

  -- Im Onboarding ändert eine Minderjährige ihr Geburtsdatum frei, auch auf ein volljähriges (19.12.2026).
  perform tests.onboarding_offen(k2.person_id);
  perform tests.act_as(k2.auth_id);
  perform public.onboarding_stammdaten_speichern(v_stamm || jsonb_build_object('geburtsdatum', '1990-01-01'));
  perform set_config('role', 'postgres', true);
  return next is((select geburtsdatum from public.personen where id = k2.person_id), '1990-01-01'::date,
    'Das Geburtsdatum aus dem Onboarding steht an der Person, ohne Prüfung des Alters');
end; $f$;

create or replace function tests.test_onboarding_unangemeldet()
returns setof text language plpgsql as $f$
begin
  perform tests.act_as_anon();
  return next throws_ok($$ select public.mein_onboarding() $$, '42501', null, 'mein_onboarding unangemeldet');
  return next throws_ok($$ select public.onboarding_abschliessen() $$, '42501', null, 'onboarding_abschliessen unangemeldet');
  return next throws_ok($$ select public.onboarding_stammdaten_speichern('{}') $$, '42501', null,
    'onboarding_stammdaten_speichern unangemeldet');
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

select extensions.plan(1);
select extensions.pass('Tests zu Onboarding sind eingespielt');
select * from extensions.finish();
