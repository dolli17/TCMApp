-- ===========================================================================
-- Paket 8: Einstellungen und Aufbewahrung des Protokolls
-- (docs/umbau/08-uebriges.md, Abschnitte 3 und 8)
--
-- Pflichtpunkte aus Abschnitt 10:
--    4  Mitglied und Theke sehen keine Zeile mit nur_verwaltung, insbesondere
--       nicht die IBAN; volle Rechte alles: test_einstellungen_lesen_nur_verwaltung
--    5  einstellungen_setzen: jede Prüfung mit Wortlaut, alles oder nichts,
--       Platzwart und Mitglied abgewiesen, IBAN im Protokoll maskiert, jede
--       Art von Wert: test_einstellungen_setzen_*
--   14  (Teil) Protokoll nach der Einstellung: test_protokoll_aufraeumen
--
-- Übernommen aus alt/20_platzwart.sql (Platzwart ändert keine Einstellung)
-- und alt/38_verwaltungsprotokoll.sql (IBAN maskiert, über die RPC).
-- ===========================================================================

/** Ruft einstellungen_setzen als Konto auf und erwartet einen Fehler mit Wortlaut. */
create or replace function tests.setzen_wirft(p_auth uuid, p_werte jsonb, p_meldung text, p_text text)
returns text
language plpgsql as $f$
begin
  return tests.als_wirft(p_auth, format('select public.einstellungen_setzen(%L::jsonb)', p_werte),
                         '22023', p_meldung, p_text);
end; $f$;

create or replace function tests.test_einstellungen_lesen_nur_verwaltung()
returns setof text language plpgsql as $f$
declare m record; pw record; a record; v_theke uuid := tests.theke(); v_verborgen integer;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select count(*)::integer into v_verborgen from public.einstellungen where nur_verwaltung;

  return next ok(v_verborgen >= 15, 'Die Schlüssel zu SEPA, Einzug, Antrag, Konto und Protokoll sind der Verwaltung vorbehalten');
  return next is((select count(*)::integer from public.einstellungen
                   where nur_verwaltung <> (schluessel ~ '^(sepa|einzug|antrag|konto|protokoll)\.')), 0,
    'genau diese');
  return next throws_ok($$insert into public.einstellungen (schluessel, wert, art, bezeichnung) values ('sepa.neu', '""', 'text', 'Neu')$$,
    '23514', null, 'Ein neuer Schlüssel dieser Bereiche ohne nur_verwaltung geht nicht');

  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.einstellungen where schluessel = 'sepa.glaeubiger_iban'), 0,
    'Ein Mitglied liest die IBAN des Vereins nicht');
  return next is((select count(*)::integer from public.einstellungen where nur_verwaltung), 0,
    'und keine Zeile mit nur_verwaltung');
  return next ok(exists (select 1 from public.einstellungen where schluessel = 'buchung.raster_minuten'),
    'die Buchungsregeln schon');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.einstellungen where nur_verwaltung), 0,
    'Der Platzwart auch nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v_theke);
  return next is((select count(*)::integer from public.einstellungen where schluessel like 'sepa.%'), 0,
    'Die Theke liest keine SEPA-Daten');
  return next ok(exists (select 1 from public.einstellungen where schluessel = 'getraenke.storno_minuten'),
    'aber das Storno-Fenster');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.einstellungen where nur_verwaltung), v_verborgen,
    'Der Vorstand liest alles');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_einstellungen_setzen_rechte()
returns setof text language plpgsql as $f$
declare m record; pw record; v_theke uuid := tests.theke();
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;

  return next tests.als_wirft(m.auth_id, $$select public.einstellungen_setzen('{"buchung.raster_minuten": 60}')$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein Mitglied ändert keine Einstellung');
  return next tests.als_wirft(pw.auth_id, $$select public.einstellungen_setzen('{"buchung.raster_minuten": 60}')$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Der Platzwart auch nicht (alt/20_platzwart.sql)');
  return next tests.als_wirft(v_theke, $$select public.einstellungen_setzen('{"buchung.raster_minuten": 60}')$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Die Theke auch nicht');
  perform tests.act_as_anon();
  return next throws_ok($$select public.einstellungen_setzen('{"buchung.raster_minuten": 60}')$$, '42501', null,
    'anon auch nicht');
  perform set_config('role', 'postgres', true);
  return next is((select wert from public.einstellungen where schluessel = 'buchung.raster_minuten'), '30'::jsonb,
    'Der Wert ist unverändert');
end; $f$;

create or replace function tests.test_einstellungen_setzen_normalfall()
returns setof text language plpgsql as $f$
declare a record; v_anzahl integer; v_e public.einstellungen; v_protokoll bigint;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;

  perform tests.act_as(a.auth_id);
  v_anzahl := public.einstellungen_setzen(jsonb_build_object(
    'buchung.raster_minuten', 60, 'buchung.oeffnung', '07:30', 'einzug.automatisch', false,
    'sepa.glaeubiger_name', 'TC Muckensturm', 'minderjaehrige.erlaubt', jsonb_build_array('getraenke', 'plaetze_buchen', 'getraenke')));
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 5, 'Fünf Werte, fünf geänderte Zeilen');
  select * into v_e from public.einstellungen where schluessel = 'buchung.raster_minuten';
  return next is(array[v_e.wert::text, v_e.geaendert_von::text], array['60', a.person_id::text],
    'Ganzzahl gespeichert, mit dem Urheber');
  return next is((select wert from public.einstellungen where schluessel = 'buchung.oeffnung'), '"07:30"'::jsonb, 'Uhrzeit');
  return next is((select wert from public.einstellungen where schluessel = 'einzug.automatisch'), 'false'::jsonb, 'Wahrheitswert');
  return next is((select wert from public.einstellungen where schluessel = 'sepa.glaeubiger_name'), '"TC Muckensturm"'::jsonb, 'Text');
  return next is((select wert from public.einstellungen where schluessel = 'minderjaehrige.erlaubt'),
    '["getraenke", "plaetze_buchen"]'::jsonb, 'Liste, jeder Eintrag einmal');

  select count(*) into v_protokoll from public.protokoll
   where tabelle = 'einstellungen' and kennung ->> 'schluessel' = 'buchung.raster_minuten';
  perform tests.act_as(a.auth_id);
  v_anzahl := public.einstellungen_setzen('{"buchung.raster_minuten": 60, "buchung.vorlauf_tage": 10}');
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 1, 'Geschrieben wird nur, was sich ändert');
  return next is((select count(*) from public.protokoll
                   where tabelle = 'einstellungen' and kennung ->> 'schluessel' = 'buchung.raster_minuten'), v_protokoll,
    'Ein unveränderter Wert erzeugt keinen zweiten Protokolleintrag');

  -- Datum und Dezimalzahl gibt es zum Start nicht; zwei Zeilen für den Test.
  insert into public.einstellungen (schluessel, wert, art, bezeichnung) values
    ('test.datum', '"2027-01-01"', 'datum', 'Testdatum'),
    ('test.dezimal', '1.5', 'dezimal', 'Testzahl');
  perform tests.act_as(a.auth_id);
  v_anzahl := public.einstellungen_setzen('{"test.datum": "2027-02-28", "test.dezimal": 2.25}');
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 2, 'Datum und Dezimalzahl');
  return next is((select wert from public.einstellungen where schluessel = 'test.dezimal'), '2.25'::jsonb, 'Dezimal gespeichert');
end; $f$;

create or replace function tests.test_einstellungen_setzen_pruefungen()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  insert into public.einstellungen (schluessel, wert, art, bezeichnung) values
    ('test.datum', '"2027-01-01"', 'datum', 'Testdatum'),
    ('test.dezimal', '1.5', 'dezimal', 'Testzahl'),
    ('test.hoechstens', '1', 'ganzzahl', 'Testgrenze');
  update public.einstellungen set maximum = 5 where schluessel = 'test.hoechstens';

  return next tests.setzen_wirft(a.auth_id, '{}', 'Es fehlt, was geändert werden soll.', 'Ohne Werte nichts');
  return next tests.setzen_wirft(a.auth_id, '[1]', 'Es fehlt, was geändert werden soll.', 'Kein Objekt');
  -- 1. Schlüssel
  return next tests.setzen_wirft(a.auth_id, '{"buchung.gibtsnicht": 1}', 'Unbekannte Einstellung: buchung.gibtsnicht.',
    '1. Unbekannter Schlüssel');
  -- 2. Art
  return next tests.setzen_wirft(a.auth_id, '{"buchung.raster_minuten": 30.5}',
    '"30.5" ist kein gültiger Wert für Raster der Startzeiten.', '2. Ganzzahl mit Komma');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.raster_minuten": "30"}',
    '"30" ist kein gültiger Wert für Raster der Startzeiten.', '2. Ganzzahl als Text');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.raster_minuten": null}',
    '"null" ist kein gültiger Wert für Raster der Startzeiten.', '2. Ganzzahl leer');
  return next tests.setzen_wirft(a.auth_id, '{"sepa.glaeubiger_name": 5}',
    '"5" ist kein gültiger Wert für Name des Gläubigers.', '2. Text als Zahl');
  return next tests.setzen_wirft(a.auth_id, '{"einzug.automatisch": "ja"}',
    '"ja" ist kein gültiger Wert für Einzug automatisch anlegen.', '2. Wahrheitswert');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.oeffnung": "8:00"}',
    '"8:00" ist kein gültiger Wert für Spielbeginn am Morgen.', '2. Uhrzeit nur als HH:MM');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.schluss": "24:00"}',
    '"24:00" ist kein gültiger Wert für Spielschluss am Abend.', '2. Uhrzeit bis 23:59');
  return next tests.setzen_wirft(a.auth_id, '{"test.datum": "2027-02-30"}',
    '"2027-02-30" ist kein gültiger Wert für Testdatum.', '2. Datum, das es nicht gibt');
  return next tests.setzen_wirft(a.auth_id, '{"test.datum": "1.2.2027"}',
    '"1.2.2027" ist kein gültiger Wert für Testdatum.', '2. Datum nur als JJJJ-MM-TT');
  return next tests.setzen_wirft(a.auth_id, '{"test.dezimal": "1,5"}',
    '"1,5" ist kein gültiger Wert für Testzahl.', '2. Dezimalzahl als Text');
  return next tests.setzen_wirft(a.auth_id, '{"minderjaehrige.erlaubt": "getraenke"}',
    '"getraenke" ist kein gültiger Wert für Was Minderjährige selbst dürfen.', '2. Liste als Text');
  return next tests.setzen_wirft(a.auth_id, '{"minderjaehrige.erlaubt": [1]}',
    '"[1]" ist kein gültiger Wert für Was Minderjährige selbst dürfen.', '2. Liste mit Zahl');
  return next tests.setzen_wirft(a.auth_id, jsonb_build_object('sepa.glaeubiger_name', repeat('x', 201)),
    'Name des Gläubigers darf höchstens 200 Zeichen lang sein.', '2. Text höchstens 200 Zeichen');
  -- 3. Grenzen
  return next tests.setzen_wirft(a.auth_id, '{"einzug.tag": 29}',
    'Einzugstag im Monat muss zwischen 1 und 28 liegen.', '3. zwischen');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.raster_minuten": 10}',
    'Raster der Startzeiten muss zwischen 15 und 120 liegen.', '3. auch nach unten');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.max_offen": -1}',
    'Offene Buchungen je Mitglied muss mindestens 0 sein.', '3. mindestens');
  return next tests.setzen_wirft(a.auth_id, '{"protokoll.aufbewahrung_tage": 364}',
    'Aufbewahrung des Protokolls in Tagen muss mindestens 365 sein.', '3. Aufbewahrung mindestens ein Jahr');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.gastgebuehr_cent": 1000001}',
    E'Gastgebühr muss zwischen 0,00\u00a0€ und 10.000,00\u00a0€ liegen.', '3. Beträge bis 10.000,00 €, in Euro genannt');
  return next tests.setzen_wirft(a.auth_id, '{"test.hoechstens": 6}',
    'Testgrenze darf höchstens 5 sein.', '3. höchstens');
  -- 4. einzelne Schlüssel
  return next tests.setzen_wirft(a.auth_id, '{"sepa.glaeubiger_iban": "DE00 1234"}',
    'Die IBAN des Vereins ist ungültig.', '4. IBAN');
  return next tests.setzen_wirft(a.auth_id, '{"sepa.pain_version": "pain.001.001.03"}',
    '"pain.001.001.03" ist kein gültiger Wert für Format der Bankdatei.', '4. Fassung der Bankdatei');
  return next tests.setzen_wirft(a.auth_id, '{"minderjaehrige.erlaubt": ["getraenke", "bank"]}',
    '"bank" ist kein gültiger Wert für Was Minderjährige selbst dürfen.', '4. nur Plätze, Getränke, Veranstaltungen');
  -- 5. gemeinsam
  return next tests.setzen_wirft(a.auth_id, '{"buchung.oeffnung": "21:00"}',
    'Die Öffnung muss vor dem Schluss liegen.', '5. Öffnung gleich Schluss');
  return next tests.setzen_wirft(a.auth_id, '{"buchung.oeffnung": "10:00", "buchung.schluss": "09:00"}',
    'Die Öffnung muss vor dem Schluss liegen.', '5. auch wenn beide sich ändern');
  return next tests.als_lebt(a.auth_id, $$select public.einstellungen_setzen('{"buchung.oeffnung": "22:00", "buchung.schluss": "23:00"}')$$,
    '5. Gemeinsam geprüft: Öffnung nach dem alten Schluss geht, wenn der neue Schluss danach liegt');
end; $f$;

create or replace function tests.test_einstellungen_setzen_alles_oder_nichts()
returns setof text language plpgsql as $f$
declare a record; v_vorher bigint;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select count(*) into v_vorher from public.protokoll where tabelle = 'einstellungen';

  return next tests.setzen_wirft(a.auth_id, '{"buchung.vorlauf_tage": 10, "einzug.tag": 99, "getraenke.storno_minuten": 5}',
    'Einzugstag im Monat muss zwischen 1 und 28 liegen.', 'Ein falscher Wert unter dreien');
  return next is(array[(select wert::text from public.einstellungen where schluessel = 'buchung.vorlauf_tage'),
                       (select wert::text from public.einstellungen where schluessel = 'getraenke.storno_minuten')],
    array['7', '15'], 'Keiner ist geschrieben');
  return next is((select count(*) from public.protokoll where tabelle = 'einstellungen'), v_vorher, 'und nichts protokolliert');
end; $f$;

/** alt/38_verwaltungsprotokoll.sql: die IBAN steht nur maskiert im Protokoll, auch über die RPC. */
create or replace function tests.test_einstellungen_setzen_iban()
returns setof text language plpgsql as $f$
declare a record; v_diff jsonb;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;

  perform tests.act_as(a.auth_id);
  perform public.einstellungen_setzen('{"sepa.glaeubiger_iban": "de89 3704 0044 0532 0130 00"}');
  perform set_config('role', 'postgres', true);
  return next is((select wert from public.einstellungen where schluessel = 'sepa.glaeubiger_iban'),
    '"DE89370400440532013000"'::jsonb, 'Die IBAN wird normalisiert gespeichert');
  select aenderung into v_diff from public.protokoll
   where tabelle = 'einstellungen' and kennung ->> 'schluessel' = 'sepa.glaeubiger_iban' order by id desc limit 1;
  return next is(v_diff -> 'wert', '{"alt": "***", "neu": "***"}'::jsonb, 'Im Protokoll steht sie maskiert');
  return next ok(v_diff::text not like '%013000%' and v_diff::text not like '%4711%', 'alt und neu, auch nicht in Teilen');

  perform tests.act_as(a.auth_id);
  perform public.einstellungen_setzen('{"sepa.glaeubiger_iban": "  "}');
  perform set_config('role', 'postgres', true);
  return next is((select wert from public.einstellungen where schluessel = 'sepa.glaeubiger_iban'), '""'::jsonb,
    'Leer ist erlaubt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 8. Aufbewahrung des Protokolls
-- ---------------------------------------------------------------------------

create or replace function tests.test_protokoll_aufraeumen()
returns setof text language plpgsql as $f$
declare v_alt bigint; v_jung bigint; v_grenze bigint;
begin
  insert into public.protokoll (tabelle, aktion, ereignis, geaendert_am)
  values ('test', 'ereignis', 'alt', now() - interval '1096 days') returning id into v_alt;
  insert into public.protokoll (tabelle, aktion, ereignis, geaendert_am)
  values ('test', 'ereignis', 'jung', now() - interval '1094 days') returning id into v_jung;
  insert into public.protokoll (tabelle, aktion, ereignis, geaendert_am)
  values ('test', 'ereignis', 'grenze', now() - interval '400 days') returning id into v_grenze;

  return next is(private.protokoll_aufraeumen() >= 1, true, 'Der Lauf löscht');
  return next ok(not exists (select 1 from public.protokoll where id = v_alt), 'was älter als 1095 Tage ist');
  return next ok(exists (select 1 from public.protokoll where id = v_jung), 'den Rest nicht');

  perform tests.setze('protokoll.aufbewahrung_tage', '365');
  perform private.protokoll_aufraeumen();
  return next ok(not exists (select 1 from public.protokoll where id in (v_jung, v_grenze)), 'Die Einstellung gilt');

  -- Direkt unter das Minimum gesetzt, hält der Lauf trotzdem ein Jahr.
  insert into public.protokoll (tabelle, aktion, ereignis, geaendert_am)
  values ('test', 'ereignis', 'halb', now() - interval '200 days') returning id into v_jung;
  perform tests.setze('protokoll.aufbewahrung_tage', '30');
  perform private.protokoll_aufraeumen();
  return next ok(exists (select 1 from public.protokoll where id = v_jung), 'Weniger als ein Jahr löscht der Lauf nie');

  return next is((select schedule from cron.job where jobname = 'protokoll-aufraeumen'), '20 3 3 * *',
    'Der Lauf steht in pg_cron: am 3. um 03:20 UTC');
  return next ok(not has_function_privilege('authenticated', 'private.protokoll_aufraeumen()', 'execute'),
    'Clients rufen ihn nicht');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Einstellungen sind eingespielt');
select * from extensions.finish();
