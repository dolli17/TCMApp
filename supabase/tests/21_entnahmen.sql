-- ===========================================================================
-- Entnahmen (Spezifikation Paket 6, Abschnitte 2.4, 3.1 bis 3.4)
--
-- Pflichtpunkte aus Abschnitt 7:
--    1  (Teil) Rechte je RPC, die Theke liest keine Entnahmen:
--       test_entnahmen_rechte, test_entnahmen_lesen
--    3  Buchen: jede Prüfung mit Wortlaut, der Preis friert ein:
--       test_entnahme_pruefungen (Preis: 20_getraenkekarte.sql,
--       test_preisaenderung_laesst_altbuchung_unberuehrt)
--    4  Selbst buchen verlangt Mitglied; Elternteil für Kind; fremde Person;
--       Kind ohne Erlaubnis: test_selbst_buchen_verlangt_mitglied,
--       test_elternteil_bucht_und_storniert_fuer_kind,
--       test_kind_ohne_erlaubnis
--    5  Theke und Verwaltung buchen auf offenes Onboarding, nicht auf
--       Ausgetretene und Gesperrte: test_buchen_fuer
--    6  Storno je Zeile der Tabelle 3.3, Fenster, Fenster 0, fehlende
--       Einstellung: test_storno_selbst, test_storno_theke,
--       test_storno_volle_rechte, test_storno_fremd_abgewiesen,
--       test_storno_fenster_null_und_ohne_einstellung
--    7  Grund Pflicht bei fremder Entnahme: test_storno_volle_rechte
--    8  Protokoll: test_entnahmen_protokoll
--    9  meine_entnahmen: test_meine_entnahmen, test_meine_entnahmen_nach_austritt
--   14  Abgerechneter Monat gesperrt, hinein und heraus, auch für volle
--       Rechte: test_abgerechneter_monat_gesperrt, test_offener_monat_aenderbar
--
-- Übernommen aus alt/01_constraints.sql (Menge, Summe, Sperre),
-- alt/02_rls.sql (fremde Entnahmen unsichtbar, Theke bucht, liest nichts),
-- alt/23_onboarding.sql (offenes Onboarding sperrt das Buchen),
-- alt/32_haertung_welle3.sql (Austritt zu einem künftigen Tag, die Theke
-- bucht bis dahin), alt/42_app_rpcs.sql (Storno-Fenster, jetzt je Zeile in
-- meine_entnahmen), alt/46_ungetestete_rpcs.sql (Sperre des Zeitraums,
-- Verschieben heraus, meine Summe) und alt/11_forderungen.sql (Storno im
-- geschlossenen Monat).
-- ===========================================================================

/** Eine Entnahme direkt in die Tabelle, an den RPCs vorbei; monat setzt der Trigger. */
create or replace function tests.entnahme(p_person uuid, p_getraenk uuid, p_angelegt_am timestamptz default now(),
                                          p_menge integer default 1, p_quelle public.entnahmequelle default 'app')
returns uuid
language sql as $f$
  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, angelegt_am)
  values (p_person, p_getraenk, p_menge, 200, p_quelle, p_angelegt_am)
  returning id;
$f$;

/** Der Monatserste n Monate vor dem laufenden (Berliner Datum). */
create or replace function tests.monat_vor(p_monate integer)
returns date
language sql as $f$
  select (date_trunc('month', private.heute()) - make_interval(months => p_monate))::date;
$f$;

/** Mitte eines Monats, 12 Uhr in Berlin. */
create or replace function tests.mitte(p_monat date)
returns timestamptz
language sql as $f$
  select ((p_monat + 14) + time '12:00') at time zone 'Europe/Berlin';
$f$;

-- ---------------------------------------------------------------------------
-- 3.1 Buchen
-- ---------------------------------------------------------------------------

create or replace function tests.test_entnahme_pruefungen()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk('T-Bier', 250); v_still uuid := tests.getraenk('T-Still', 200);
        v_ohne uuid := tests.getraenk('T-Ohne Preis', null); v_kauf uuid; v_e public.entnahmen;
begin
  select * into a from tests.person() limit 1;
  update public.getraenke set aktiv = false where id = v_still;

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.entnahme_buchen(%L, 0)', v_id), '22023', 'Menge muss zwischen 1 und 50 liegen.', 'Menge 0');
  return next throws_ok(format('select public.entnahme_buchen(%L, 51)', v_id), '22023', 'Menge muss zwischen 1 und 50 liegen.', 'Menge 51');
  return next throws_ok(format('select public.entnahme_buchen(%L, null)', v_id), '22023', 'Menge muss zwischen 1 und 50 liegen.',
    'Menge leer (bisher ein Fehler der Tabelle)');
  return next throws_ok(format('select public.entnahme_buchen(%L, 0)', gen_random_uuid()), '22023', null,
    'Die Menge wird vor dem Artikel geprüft');
  return next throws_ok(format('select public.entnahme_buchen(%L)', gen_random_uuid()), 'P0002', 'Unbekannter Artikel.', 'Unbekannter Artikel');
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_still), '22023', '"T-Still" wird nicht mehr geführt.', 'Stillgelegt');
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_ohne), 'P0002', 'Für "T-Ohne Preis" ist kein Preis hinterlegt.', 'Ohne Preis');
  v_kauf := public.entnahme_buchen(v_id, 3);
  perform set_config('role', 'postgres', true);

  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.person_id::text, v_e.menge::text, v_e.einzelpreis_cent::text, v_e.summe_cent::text,
                       v_e.quelle::text, v_e.eingetragen_von::text, v_e.monat::text],
    array[a.person_id::text, '3', '250', '750', 'app', a.person_id::text, date_trunc('month', private.heute())::date::text],
    'Die Entnahme: Person, Menge, Preis von jetzt, Summe, Quelle app, eingetragen von ihr, Monat');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_kauf),
    'Was jemand für sich bucht, steht nicht im Protokoll');

  -- Die Person: laufende Mitgliedschaft, nicht gesperrt. Geprüft wird sie
  -- nach dem Getränk und vor dem Preis.
  return next throws_ok(format($$select private.entnahme_anlegen(%L, %L, 1, 'theke')$$, gen_random_uuid(), v_ohne),
    'P0002', 'Kein aktives Mitglied.', 'Die Person wird vor dem Preis geprüft');
  return next throws_ok(format($$select private.entnahme_anlegen(%L, %L, 1, 'theke')$$, gen_random_uuid(), v_still),
    '22023', null, 'und nach dem Getränk');
end; $f$;

/** alt/01_constraints.sql: Menge und Summe in der Tabelle. */
create or replace function tests.test_entnahmen_regeln_der_tabelle()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_e public.entnahmen;
begin
  select * into a from tests.person() limit 1;
  return next throws_ok(format($$insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle)
                                 values (%L, %L, 0, 200, 'app')$$, a.person_id, v_id), '23514', null, 'Menge 0 wird abgelehnt');
  return next throws_ok(format($$insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle)
                                 values (%L, %L, 51, 200, 'app')$$, a.person_id, v_id), '23514', null, 'Menge 51 auch');
  return next throws_ok(format($$insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle)
                                 values (%L, %L, 1, 0, 'app')$$, a.person_id, v_id), '23514', null, 'Preis 0 auch');
  return next throws_ok(format($$insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, storno_grund)
                                 values (%L, %L, 1, 200, 'app', 'x')$$, a.person_id, v_id), '23514', null,
    'Ein Grund nur mit storniert_am');

  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, monat)
  values (a.person_id, v_id, 3, 250, 'app', '2000-01-01') returning * into v_e;
  return next is(v_e.summe_cent, 750, 'Die Summe wird aus Menge und Einzelpreis berechnet');
  return next is(v_e.monat, date_trunc('month', private.heute())::date, 'Den Monat setzt der Trigger, nicht der Aufrufer');

  -- Die Theke storniert ohne Person.
  return next lives_ok(format('update public.entnahmen set storniert_am = now() where id = %L', v_e.id),
    'Ein Storno ohne storniert_von geht (Theke)');
  return next throws_ok(format($$update public.entnahmen set forderung_id = %L where id = %L$$,
                               private.forderung_anlegen(a.person_id, null, 'getraenke', 750, 'x', null, null), v_e.id),
    '23514', null, 'Eine stornierte Entnahme hat keine Forderung');
end; $f$;

/** alt/23_onboarding.sql: Selbst buchen verlangt ein Mitglied mit abgeschlossenem Onboarding. */
create or replace function tests.test_selbst_buchen_verlangt_mitglied()
returns setof text language plpgsql as $f$
declare n record; x record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk();
begin
  select * into n from tests.person('Neu') limit 1;
  perform tests.onboarding_offen(n.person_id);
  select * into x from tests.person('Ohne', null, true, false) limit 1;

  perform tests.act_as(n.auth_id);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', 'Das geht nur für Mitglieder.',
    'Mit offenem Onboarding bucht man nicht selbst');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(x.auth_id);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', 'Das geht nur für Mitglieder.',
    'ohne Mitgliedschaft auch nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', 'Das geht nur für Mitglieder.',
    'die Theke nicht über entnahme_buchen');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.entnahmen where getraenk_id = v_id), 0, 'Es entsteht keine Entnahme');
end; $f$;

create or replace function tests.test_elternteil_bucht_und_storniert_fuer_kind()
returns setof text language plpgsql as $f$
declare e record; k record; x record; v_id uuid := tests.getraenk(null, 150); v_kauf uuid; v_e public.entnahmen;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into x from tests.person('Fremd') limit 1;

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v_kauf := public.entnahme_buchen(v_id, 2);
  perform set_config('role', 'postgres', true);
  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.person_id, v_e.eingetragen_von], array[k.person_id, e.person_id],
    'Ein Elternteil ohne Mitgliedschaft bucht über den Umschalter für sein Kind ohne Zugang: belastet ist das Kind, eingetragen hat der Elternteil');

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.entnahme_stornieren(v_kauf);
  perform set_config('role', 'postgres', true);
  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.storniert_von::text, (v_e.storniert_am is not null)::text], array[e.person_id::text, 'true'],
    'und storniert sie im Fenster');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_kauf),
    'Was ein Elternteil für sein Kind tut, steht nicht im Protokoll');

  perform tests.act_as(e.auth_id);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', 'Das geht nur für Mitglieder.',
    'Ohne Umschalter bucht der Elternteil ohne Mitgliedschaft nicht für sich');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, x.person_id::text);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', null, 'Für eine fremde Person abgewiesen');
  perform set_config('role', 'postgres', true);

  v_kauf := tests.entnahme(k.person_id, v_id);
  perform tests.act_as(x.auth_id);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_kauf), '42501',
    'Du kannst nur eigene Buchungen zurückgeben.', 'Eine fremde Person storniert sie nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_kind_ohne_erlaubnis()
returns setof text language plpgsql as $f$
declare e record; k record; v_id uuid := tests.getraenk(); v_kauf uuid;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  perform tests.setze('minderjaehrige.erlaubt', '["plaetze_buchen"]'::jsonb);
  v_kauf := tests.entnahme(k.person_id, v_id);

  perform tests.act_as(k.auth_id);
  return next throws_ok(format('select public.entnahme_buchen(%L)', v_id), '42501', 'Getränke bucht für dich dein Elternteil.',
    'Ein Kind ohne die Erlaubnis getraenke bucht nicht selbst');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_kauf), '42501', 'Getränke bucht für dich dein Elternteil.',
    'und storniert nicht selbst');
  return next is((select stornierbar_bis from public.meine_entnahmen() m where m.id = v_kauf), null,
    'meine_entnahmen zeigt dem Kind kein stornierbar_bis');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next lives_ok(format('select public.entnahme_buchen(%L)', v_id), 'Sein Elternteil bucht trotzdem für es');
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_kauf), 'und storniert');
  return next isnt((select stornierbar_bis from public.meine_entnahmen() m where m.storniert_am is null limit 1), null,
    'dem Elternteil zeigt meine_entnahmen stornierbar_bis');
  perform set_config('role', 'postgres', true);

  perform tests.setze('minderjaehrige.erlaubt', '["plaetze_buchen", "getraenke"]'::jsonb);
  perform tests.act_as(k.auth_id);
  return next lives_ok(format('select public.entnahme_buchen(%L)', v_id), 'Mit der Erlaubnis bucht das Kind selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Theke und Verwaltung buchen auf eine andere Person (Pflichtpunkt 5; alt/02, alt/32). */
create or replace function tests.test_buchen_fuer()
returns setof text language plpgsql as $f$
declare n record; adm record; a record; k record; aus record; ges record; ohne record; eltern record; kind record;
        v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(null, 250); v_kauf uuid; v_e public.entnahmen;
begin
  select * into n from tests.person('Neu') limit 1;
  perform tests.onboarding_offen(n.person_id);
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  select * into k from tests.person('Kuenftig') limit 1;
  update public.mitgliedschaften set ende = private.heute() + 60 where person_id = k.person_id;
  select * into aus from tests.person('Ausgetreten') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = aus.person_id;
  select * into ges from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = ges.person_id;
  select * into ohne from tests.person('Ohne', null, false, false) limit 1;
  select * into eltern from tests.person('Elternteil', null, true, false) limit 1;
  select * into kind from tests.kind(eltern.person_id) limit 1;

  perform tests.act_as(v_theke);
  v_kauf := public.entnahme_buchen_fuer(n.person_id, v_id, 2);
  perform set_config('role', 'postgres', true);
  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.person_id::text, v_e.quelle::text, coalesce(v_e.eingetragen_von::text, '(leer)'), v_e.einzelpreis_cent::text],
    array[n.person_id::text, 'theke', '(leer)', '250'],
    'Die Theke bucht auf eine Person mit offenem Onboarding: Quelle theke, ohne eingetragen_von, Preis aus der Karte');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_kauf),
    'Was die Theke bucht, steht nicht im Protokoll');
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id = n.person_id),
    'und benachrichtigt niemanden');

  -- Paket 8 könnte der Theke eine Person geben: Quelle theke bleibt ohne eingetragen_von (2.4).
  perform tests.als(adm.auth_id);
  v_kauf := private.entnahme_anlegen(n.person_id, v_id, 1, 'theke');
  perform tests.als(null);
  return next is((select eingetragen_von from public.entnahmen where id = v_kauf), null,
    'Quelle theke: eingetragen_von bleibt leer, auch wenn die Anmeldung eine Person hat');

  perform tests.act_as(v_theke);
  return next lives_ok(format('select public.entnahme_buchen_fuer(%L, %L)', kind.person_id, v_id),
    'Die Theke bucht auf ein Kind ohne eigenen Zugang');
  return next lives_ok(format('select public.entnahme_buchen_fuer(%L, %L)', k.person_id, v_id),
    'Bis zum Austritt zu einem künftigen Tag bucht die Theke für die Person');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', aus.person_id, v_id),
    'P0002', 'Kein aktives Mitglied.', 'nach dem Austritt nicht mehr');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', ges.person_id, v_id),
    'P0002', 'Kein aktives Mitglied.', 'nicht auf eine gesperrte Person');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', ohne.person_id, v_id),
    'P0002', 'Kein aktives Mitglied.', 'nicht auf eine Person ohne Mitgliedschaft');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', gen_random_uuid(), v_id),
    'P0002', 'Kein aktives Mitglied.', 'nicht auf eine unbekannte Person');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  return next lives_ok(format('select public.entnahme_buchen(%L)', v_id), 'Bis zum Austrittstag bucht man auch selbst (alt/32)');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  v_kauf := public.entnahme_buchen_fuer(n.person_id, v_id, 1);
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', aus.person_id, v_id),
    'P0002', 'Kein aktives Mitglied.', 'Die Verwaltung bucht nicht auf Ausgetretene');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', ges.person_id, v_id),
    'P0002', 'Kein aktives Mitglied.', 'und nicht auf Gesperrte');
  perform set_config('role', 'postgres', true);
  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.quelle::text, v_e.eingetragen_von::text], array['verwaltung', adm.person_id::text],
    'Die Verwaltung trägt nach: Quelle verwaltung, eingetragen von ihr');

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', a.person_id, v_id),
    '42501', 'Das ist der Theke, Vorstand und App Admins vorbehalten.', 'Ein Mitglied bucht nicht auf eine Person');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 3.3 Storno
-- ---------------------------------------------------------------------------

create or replace function tests.test_storno_selbst()
returns setof text language plpgsql as $f$
declare a record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk();
        v_neu uuid; v_alt uuid; v_theke_kauf uuid;
begin
  select * into a from tests.person() limit 1;
  v_neu := tests.entnahme(a.person_id, v_id, now() - interval '14 minutes');
  v_alt := tests.entnahme(a.person_id, v_id, now() - interval '16 minutes');
  v_theke_kauf := tests.entnahme(a.person_id, v_id, now() - interval '1 minute', 1, 'theke');

  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.entnahme_stornieren(%L, %L)', v_neu, 'Vertippt'), 'Die Person storniert im Fenster');
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_neu), 'Ein zweites Storno ändert nichts und wirft nicht');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_alt), '23514',
    'Eigene Buchungen können nur innerhalb von 15 Minuten zurückgenommen werden. Bitte beim Vorstand melden.',
    'nach dem Fenster nicht mehr');
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_theke_kauf),
    'auch eine Entnahme, die die Theke für sie eingetragen hat');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', gen_random_uuid()), 'P0002',
    'Diese Buchung gibt es nicht.', 'Eine unbekannte Entnahme');
  perform set_config('role', 'postgres', true);

  return next is((select array[storniert_von::text, storno_grund] from public.entnahmen where id = v_neu),
    array[a.person_id::text, 'Vertippt'], 'Storno mit Person und Grund');
  return next is((select storniert_am from public.entnahmen where id = v_alt), null, 'Die alte bleibt stehen');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'entnahmen' and zeile_id in (v_neu, v_theke_kauf)),
    'Das eigene Storno steht nicht im Protokoll');
end; $f$;

create or replace function tests.test_storno_theke()
returns setof text language plpgsql as $f$
declare a record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk();
        v_neu uuid; v_alt uuid; v_app uuid; v_verw uuid;
begin
  select * into a from tests.person() limit 1;
  v_neu := tests.entnahme(a.person_id, v_id, now() - interval '5 minutes', 1, 'theke');
  v_alt := tests.entnahme(a.person_id, v_id, now() - interval '20 minutes', 1, 'theke');
  v_app := tests.entnahme(a.person_id, v_id, now() - interval '1 minute', 1, 'app');
  v_verw := tests.entnahme(a.person_id, v_id, now() - interval '1 minute', 1, 'verwaltung');

  perform tests.act_as(v_theke);
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_neu), 'Die Theke nimmt eine Buchung der Theke im Fenster zurück');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_alt), '23514',
    'An der Theke lässt sich eine Buchung nur innerhalb von 15 Minuten zurücknehmen. Bitte beim Vorstand melden.',
    'nach dem Fenster nicht');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_app), '42501',
    'An der Theke lassen sich nur Buchungen der Theke zurücknehmen.', 'eine aus der App nicht');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_verw), '42501',
    'An der Theke lassen sich nur Buchungen der Theke zurücknehmen.', 'einen Nachtrag der Verwaltung nicht');
  perform set_config('role', 'postgres', true);

  return next is((select array[(storniert_am is not null)::text, coalesce(storniert_von::text, '(leer)')] from public.entnahmen where id = v_neu),
    array['true', '(leer)'], 'Die Theke storniert ohne Person');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_neu),
    'Was die Theke storniert, steht nicht im Protokoll');
end; $f$;

create or replace function tests.test_storno_volle_rechte()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(); v_fremd uuid; v_eigen uuid; v_e public.entnahmen;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  v_fremd := tests.entnahme(a.person_id, v_id, now() - interval '3 days');
  v_eigen := tests.entnahme(adm.person_id, v_id, now() - interval '3 days');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_fremd), '22023', 'Bitte einen Grund angeben.',
    'Ohne Grund storniert die Verwaltung keine fremde Entnahme');
  return next throws_ok(format('select public.entnahme_stornieren(%L, %L)', v_fremd, '   '), '22023', 'Bitte einen Grund angeben.',
    'auch nicht mit Leerzeichen');
  return next lives_ok(format('select public.entnahme_stornieren(%L, %L)', v_fremd, 'Doppelt gebucht'),
    'Mit Grund jede, auch nach dem Fenster');
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_eigen), 'Die eigene ohne Grund und nach dem Fenster');
  perform set_config('role', 'postgres', true);

  select * into v_e from public.entnahmen where id = v_fremd;
  return next is(array[v_e.storniert_von::text, v_e.storno_grund], array[adm.person_id::text, 'Doppelt gebucht'],
    'Storno mit Person und Grund');
end; $f$;

create or replace function tests.test_storno_fremd_abgewiesen()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_id uuid := tests.getraenk(); v_kauf uuid; v_storno uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_kauf := tests.entnahme(a.person_id, v_id);
  v_storno := tests.entnahme(a.person_id, v_id);
  update public.entnahmen set storniert_am = now() where id = v_storno;

  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_storno), '42501',
    'Du kannst nur eigene Buchungen zurückgeben.', 'Auch eine schon zurückgenommene fremde Entnahme: abgewiesen, nicht still');
  perform set_config('role', 'postgres', true);

  foreach v_id in array array[b.auth_id, pw.auth_id] loop
    perform tests.act_as(v_id);
    return next throws_ok(format('select public.entnahme_stornieren(%L)', v_kauf), '42501',
      'Du kannst nur eigene Buchungen zurückgeben.', 'Fremde Entnahme: abgewiesen');
    perform set_config('role', 'postgres', true);
  end loop;
  -- Entscheidung 11.10: ohne Anmeldung wie in den Paketen 1 bis 5.
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'authenticated', true);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_kauf), '42501', 'Bitte melde dich an.',
    'Ohne Anmeldung: „Bitte melde dich an.“ (bisher „Nicht angemeldet.“)');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_kauf), '42501', null, 'anon');
  perform set_config('role', 'postgres', true);
  return next is((select storniert_am from public.entnahmen where id = v_kauf), null, 'Die Entnahme steht');
end; $f$;

create or replace function tests.test_storno_fenster_null_und_ohne_einstellung()
returns setof text language plpgsql as $f$
declare a record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(); v_jetzt uuid; v_theke_kauf uuid; v_zehn uuid; v_zwanzig uuid;
begin
  select * into a from tests.person() limit 1;
  v_jetzt := tests.entnahme(a.person_id, v_id);
  v_theke_kauf := tests.entnahme(a.person_id, v_id, now(), 1, 'theke');
  perform tests.setze('getraenke.storno_minuten', '0'::jsonb);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_jetzt), '23514',
    'Eigene Buchungen können nur innerhalb von 0 Minuten zurückgenommen werden. Bitte beim Vorstand melden.',
    'Fenster 0: gar nicht, auch sofort nicht');
  return next is((select stornierbar_bis from public.meine_entnahmen() m where m.id = v_jetzt), null,
    'meine_entnahmen zeigt kein stornierbar_bis');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_theke_kauf), '23514', null, 'die Theke auch nicht');
  perform set_config('role', 'postgres', true);

  -- alt/42: ein eingestellter Wert, etwa 20 Minuten.
  perform tests.setze('getraenke.storno_minuten', '20'::jsonb);
  v_zehn := tests.entnahme(a.person_id, v_id, now() - interval '18 minutes');
  perform tests.act_as(a.auth_id);
  return next ok((select m.stornierbar_bis = m.angelegt_am + interval '20 minutes' from public.meine_entnahmen() m where m.id = v_zehn),
    'Mit 20 Minuten: stornierbar_bis ist angelegt_am plus 20 Minuten');
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_zehn), 'und nach 18 Minuten geht es noch');
  perform set_config('role', 'postgres', true);

  delete from public.einstellungen where schluessel = 'getraenke.storno_minuten';
  v_zehn := tests.entnahme(a.person_id, v_id, now() - interval '10 minutes');
  v_zwanzig := tests.entnahme(a.person_id, v_id, now() - interval '20 minutes');
  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.entnahme_stornieren(%L)', v_zehn),
    'Fehlt die Einstellung, gelten 15 Minuten (bisher ein Fehler)');
  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_zwanzig), '23514',
    'Eigene Buchungen können nur innerhalb von 15 Minuten zurückgenommen werden. Bitte beim Vorstand melden.',
    'und danach nicht mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Die Zeile wird gesperrt, bevor geprüft wird, und vorher der Monat, geteilt. */
create or replace function tests.test_storno_sperrt_monat_und_zeile()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_kauf uuid; v_monat date := date_trunc('month', private.heute())::date;
        v_schluessel integer;
begin
  select * into a from tests.person() limit 1;
  v_kauf := tests.entnahme(a.person_id, v_id);
  v_schluessel := (extract(year from v_monat) * 100 + extract(month from v_monat))::integer;
  return next ok(exists (select 1 from pg_locks l where l.locktype = 'advisory' and l.pid = pg_backend_pid()
                           and l.classid = hashtext('getraenkemonat')::oid and l.objid = v_schluessel::oid
                           and l.mode = 'ShareLock' and l.granted),
    'Das Schreiben hält die geteilte Sperre des Monats');
  perform tests.act_as(a.auth_id);
  perform public.entnahme_stornieren(v_kauf);
  -- Ein zweites Storno sperrt die (neue) Zeile und kehrt ohne Änderung zurück.
  perform public.entnahme_stornieren(v_kauf);
  perform set_config('role', 'postgres', true);
  return next is(tests.sperrmodi_entnahme(v_kauf), array['For Update']::text[], 'Das Storno sperrt die Zeile mit for update, bevor es prüft');
end; $f$;

/** Die Sperrmodi auf der Zeile einer Entnahme (wie tests.sperrmodi für Belegungen). */
create or replace function tests.sperrmodi_entnahme(p_id uuid)
returns text[]
language plpgsql as $f$
declare v_modi text[];
begin
  create extension if not exists pgrowlocks with schema extensions;
  select coalesce(array_agg(m), '{}') into v_modi
  from extensions.pgrowlocks('public.entnahmen') r, unnest(r.modes) m
  where r.locked_row = (select ctid from public.entnahmen where id = p_id);
  return v_modi;
end; $f$;

-- ---------------------------------------------------------------------------
-- 3.4 Protokoll
-- ---------------------------------------------------------------------------

create or replace function tests.test_entnahmen_protokoll()
returns setof text language plpgsql as $f$
declare a record; adm record; ak record; v_id uuid := tests.getraenk('T-Spezi', 220); v_nach uuid; v_eigen uuid; v_kind uuid;
        v_fremd uuid; v_p public.protokoll;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  select * into ak from tests.kind(adm.person_id) limit 1;
  v_fremd := tests.entnahme(a.person_id, v_id, now() - interval '1 day', 2);

  perform tests.act_as(adm.auth_id);
  v_nach := public.entnahme_buchen_fuer(a.person_id, v_id, 3);
  v_eigen := public.entnahme_buchen_fuer(adm.person_id, v_id, 1);
  v_kind := public.entnahme_buchen_fuer(ak.person_id, v_id, 1);
  perform public.entnahme_stornieren(v_fremd, 'Falsches Mitglied');
  perform public.entnahme_stornieren(v_eigen);
  perform public.entnahme_stornieren(v_kind);
  perform set_config('role', 'postgres', true);

  select * into v_p from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_nach;
  return next is(array[v_p.ereignis, v_p.betrifft_id::text, v_p.gehandelt_von::text, v_p.kennung ->> 'getraenk', v_p.kennung ->> 'menge'],
    array['entnahme_nachgetragen', a.person_id::text, adm.person_id::text, 'T-Spezi', '3'],
    'Der Nachtrag der Verwaltung steht im Protokoll: Person, Getränk, Menge');
  select * into v_p from public.protokoll where tabelle = 'entnahmen' and zeile_id = v_fremd;
  return next is(array[v_p.ereignis, v_p.betrifft_id::text, v_p.kennung ->> 'menge', v_p.kennung ->> 'grund'],
    array['entnahme_storniert', a.person_id::text, '2', 'Falsches Mitglied'],
    'Das Storno einer fremden Entnahme auch, mit Grund');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'entnahmen' and zeile_id in (v_eigen, v_kind)), 0,
    'Was die Verwaltung für sich oder ihr Kind bucht oder storniert, nicht');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'entnahmen'
                    and betrifft_id in (a.person_id, adm.person_id, ak.person_id)), 2, 'Sonst nichts');
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen
-- ---------------------------------------------------------------------------

create or replace function tests.test_meine_entnahmen()
returns setof text language plpgsql as $f$
declare a record; b record; e record; k record; v_bier uuid := tests.getraenk('T-Bier', 200); v_wasser uuid := tests.getraenk('T-Wasser', 150);
        v_storno uuid; v_alt uuid; v_zeilen text[]; v_r record; v_vor date := tests.monat_vor(3);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  v_alt := tests.entnahme(a.person_id, v_bier, tests.mitte(v_vor), 4);
  perform tests.entnahme(k.person_id, v_wasser, now(), 2);

  perform tests.act_as(a.auth_id);
  perform public.entnahme_buchen(v_bier, 2);
  perform public.entnahme_buchen(v_bier, 1);
  perform public.entnahme_buchen(v_wasser, 1);
  v_storno := public.entnahme_buchen(v_wasser, 5);
  perform public.entnahme_stornieren(v_storno);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  perform public.entnahme_buchen(v_bier, 7);
  perform set_config('role', 'postgres', true);
  update public.entnahmen set angelegt_am = angelegt_am - interval '1 second' where id <> v_storno and person_id = a.person_id
     and monat = date_trunc('month', private.heute());

  perform tests.act_as(a.auth_id);
  select array_agg(m.getraenk_name || ' ' || m.menge || ' ' || m.summe_cent || ' ' || (m.storniert_am is not null) order by m.angelegt_am desc, m.id)
    into v_zeilen from public.meine_entnahmen() m;
  return next is(cardinality(v_zeilen), 4, 'Der laufende Monat: alle eigenen Entnahmen, auch die stornierte, ohne die des Vormonats');
  select * into v_r from public.meine_entnahmen() m where m.id = v_storno;
  return next is(array[v_r.getraenk_name, v_r.quelle::text, (v_r.storniert_am is not null)::text, coalesce(v_r.stornierbar_bis::text, '(leer)')],
    array['T-Wasser', 'app', 'true', '(leer)'], 'Die stornierte steht darin, ohne stornierbar_bis');
  return next ok((select bool_and(m.stornierbar_bis between now() + interval '14 minutes' and now() + interval '15 minutes')
                    from public.meine_entnahmen() m where m.storniert_am is null),
    'Die übrigen sind bis angelegt_am plus 15 Minuten stornierbar');
  return next is((select m.id from public.meine_entnahmen() m limit 1), v_storno, 'Neueste zuerst');
  select array_agg(m.getraenk_name || ' ' || m.menge) into v_zeilen from public.meine_entnahmen(v_vor + 9) m;
  return next is(v_zeilen, array['T-Bier 4'], 'Ein anderer Monat, auch mit einem Tag mitten im Monat');
  return next is((select count(*)::integer from public.meine_entnahmen('2190-08-01')), 0, 'Ein Monat ohne Entnahmen ist leer');

  -- alt/46: meine Summe.
  select array_agg(s.getraenk_name || ' ' || s.menge || ' ' || s.summe_cent) into v_zeilen from public.meine_getraenke_summe() s;
  return next is(v_zeilen, array['T-Bier 3 600', 'T-Wasser 1 150'],
    'meine_getraenke_summe: je Getränk eine Zeile, nach Name, ohne Storniertes und ohne fremde Entnahmen');
  select array_agg(s.getraenk_name || ' ' || s.menge || ' ' || s.summe_cent) into v_zeilen from public.meine_getraenke_summe(v_vor) s;
  return next is(v_zeilen, array['T-Bier 4 800'], 'ein anderer Monat nur dessen');

  -- Direkt in der Tabelle: nur die eigenen (alt/02).
  return next is((select count(*)::integer from public.entnahmen where person_id = b.person_id), 0,
    'Ein Mitglied liest die Entnahmen eines anderen nicht');
  return next is((select count(*)::integer from public.entnahmen), 5, 'nur seine eigenen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  select array_agg(m.getraenk_name || ' ' || m.menge) into v_zeilen from public.meine_entnahmen() m;
  return next is(v_zeilen, array['T-Wasser 2'], 'Der Elternteil sieht über den Umschalter die seines Kindes');
  return next is((select count(*)::integer from public.entnahmen), 1, 'und liest dessen Zeilen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  return next is((select count(*)::integer from public.entnahmen), 0, 'ohne Umschalter nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, a.person_id::text);
  return next throws_ok('select * from public.meine_entnahmen()', '42501', null, 'Für eine fremde Person abgewiesen');
  return next throws_ok('select * from public.meine_getraenke_summe()', '42501', null, 'die Summe auch');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select * from public.meine_entnahmen()', '42501', null, 'anon ruft meine_entnahmen nicht');
  return next throws_ok('select * from public.meine_getraenke_summe()', '42501', null, 'und meine_getraenke_summe nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_meine_entnahmen_nach_austritt()
returns setof text language plpgsql as $f$
declare a record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(); v_kauf uuid;
begin
  select * into a from tests.person() limit 1;
  v_kauf := tests.entnahme(a.person_id, v_id);
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;

  perform tests.act_as(a.auth_id);
  return next is((select m.id from public.meine_entnahmen() m), v_kauf, 'Nach dem Austritt sieht die Person, was abgerechnet wird');
  return next is((select count(*)::integer from public.meine_getraenke_summe()), 1, 'auch die Summe');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next throws_ok('select * from public.meine_entnahmen()', '42501', 'Das geht nur mit einem eigenen Konto.',
    'Die Theke hat keine eigenen Entnahmen (bisher leer)');
  return next throws_ok('select * from public.meine_getraenke_summe()', '42501', 'Das geht nur mit einem eigenen Konto.',
    'und keine Summe (bisher leer)');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 1: die Theke liest keine Entnahmen, volle Rechte alle. */
create or replace function tests.test_entnahmen_lesen()
returns setof text language plpgsql as $f$
declare a record; adm record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(); v_kauf uuid;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.act_as(v_theke);
  v_kauf := public.entnahme_buchen_fuer(a.person_id, v_id);
  return next is((select count(*)::integer from public.entnahmen), 0, 'Die Theke liest keine Entnahmen, auch nicht die eigene Buchung');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm.auth_id);
  return next ok(exists (select 1 from public.entnahmen where id = v_kauf), 'Volle Rechte lesen alle');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select count(*) from public.entnahmen', '42501', null, 'anon liest nichts');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 1: jede RPC der Entnahmen für anon gesperrt, private Hilfen für Clients auch. */
create or replace function tests.test_entnahmen_rechte()
returns setof text language plpgsql as $f$
declare v_f text;
begin
  foreach v_f in array array['public.entnahme_buchen(uuid, integer)', 'public.entnahme_buchen_fuer(uuid, uuid, integer)',
                             'public.entnahme_stornieren(uuid, text)', 'public.getraenkekarte()', 'public.meine_entnahmen(date)',
                             'public.meine_getraenke_summe(date)', 'public.entnahmen_zur_forderung(uuid)'] loop
    return next ok(not has_function_privilege('anon', v_f, 'execute') and has_function_privilege('authenticated', v_f, 'execute'),
      'Nur angemeldet: ' || v_f);
  end loop;
  foreach v_f in array array['private.entnahme_anlegen(uuid, uuid, integer, public.entnahmequelle)', 'private.getraenkepreis(uuid)',
                             'private.getraenkemonat_sperren(date, boolean)', 'private.entnahme_pruefen()',
                             'private.entnahme_protokollieren(uuid, text)'] loop
    return next ok(not has_function_privilege('authenticated', v_f, 'execute') and not has_function_privilege('anon', v_f, 'execute'),
      'Für Clients nicht ausführbar: ' || v_f);
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- 2.4 Sperre des abgerechneten Monats
-- ---------------------------------------------------------------------------

/** alt/46, alt/01, alt/11: Im offenen Monat geht alles, auch das Verschieben in einen offenen. */
create or replace function tests.test_offener_monat_aenderbar()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_kauf uuid;
begin
  select * into a from tests.person() limit 1;
  v_kauf := tests.entnahme(a.person_id, v_id, tests.mitte(tests.monat_vor(5)));
  return next lives_ok(format('update public.entnahmen set menge = 3 where id = %L', v_kauf), 'Im offenen Monat lässt sich ändern');
  return next is((select summe_cent from public.entnahmen where id = v_kauf), 600, 'und die Summe zieht mit');
  return next lives_ok(format('update public.entnahmen set angelegt_am = %L where id = %L', tests.mitte(tests.monat_vor(4)), v_kauf),
    'Verschieben in einen anderen offenen Monat geht');
  return next is((select monat from public.entnahmen where id = v_kauf), tests.monat_vor(4), 'der Monat zieht mit');
  return next lives_ok(format('delete from public.entnahmen where id = %L', v_kauf), 'Löschen auch');
end; $f$;

create or replace function tests.test_abgerechneter_monat_gesperrt()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(5); v_offen date := tests.monat_vor(4);
        v_kauf uuid; v_offen_kauf uuid; v_meldung text;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  v_kauf := tests.entnahme(a.person_id, v_id, tests.mitte(v_monat));
  v_offen_kauf := tests.entnahme(a.person_id, v_id, tests.mitte(v_offen));
  insert into public.abrechnungsmonate (monat) values (v_monat);
  v_meldung := format('Der Monat %s ist abgerechnet. Entnahmen lassen sich nicht mehr ändern.', private.monat_text(v_monat));

  return next throws_ok(format('update public.entnahmen set menge = 5 where id = %L', v_kauf), '23514', v_meldung,
    'Ändern im abgerechneten Monat wird abgewiesen, die Meldung nennt den Monat');
  return next throws_ok(format('delete from public.entnahmen where id = %L', v_kauf), '23514', v_meldung, 'Löschen auch');
  return next throws_ok(format($$insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, angelegt_am)
                                 values (%L, %L, 1, 200, 'app', %L)$$, a.person_id, v_id, tests.mitte(v_monat)),
    '23514', v_meldung, 'und eine neue Entnahme');
  return next throws_ok(format('update public.entnahmen set angelegt_am = %L where id = %L', tests.mitte(v_offen), v_kauf),
    '23514', v_meldung, 'Verschieben heraus wird abgewiesen (bisher nicht geprüft)');
  return next throws_ok(format('update public.entnahmen set angelegt_am = %L where id = %L', tests.mitte(v_monat), v_offen_kauf),
    '23514', v_meldung, 'Verschieben hinein auch');
  return next throws_ok('truncate public.entnahmen', '23514', 'Die Tabelle entnahmen wird nie geleert.', 'truncate auch');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.entnahme_stornieren(%L, %L)', v_kauf, 'Test'), '23514', v_meldung,
    'Volle Rechte stornieren im abgerechneten Monat nicht');
  perform set_config('role', 'postgres', true);
  return next is((select array[menge::text, monat::text, coalesce(storniert_am::text, '(leer)')] from public.entnahmen where id = v_kauf),
    array['1', v_monat::text, '(leer)'], 'Die Entnahme ist unverändert');
  return next is((select monat from public.entnahmen where id = v_offen_kauf), v_offen, 'die andere auch');

  return next throws_ok(format('delete from public.abrechnungsmonate where monat = %L', v_monat), '23514',
    'Ein abgerechneter Monat bleibt abgerechnet.', 'Der Monat lässt sich nicht wieder öffnen');
  return next throws_ok(format($$update public.abrechnungsmonate set monat = '2000-01-01' where monat = %L$$, v_monat), '23514',
    'Ein abgerechneter Monat bleibt abgerechnet.', 'auch nicht durch Ändern');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Entnahmen sind eingespielt');
select * from extensions.finish();
