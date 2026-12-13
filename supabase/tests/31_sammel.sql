-- ===========================================================================
-- Sammel-Migration zum Abschluss der Phase 2 (docs/umbau/15-abschluss-phase-2.md,
-- 20270101002900_sammel.sql)
--
--   S1   test_sammel_einzugsstand_wort
--   S2   test_sammel_euro_anzeige, test_sammel_betraege_in_euro
--   S3   test_sammel_minderjaehrige_beschreibung
--   S4   test_sammel_lk_selbst, test_sammel_lk_verwaltung
--   S5   test_sammel_mails_pflichtmail
--   S6   test_sammel_profil_kuendigung_bestaetigt
--   S7   test_sammel_eingeladen_am_letzter_versand
--   S8   test_sammel_stunden_mindestens_viertel
--   S9   test_sammel_betrifft_vorname, test_sammel_mails_pflichtmail,
--        test_sammel_pushes_betrifft_vorname
--   S10  test_sammel_vertreter_laedt_kind_ein
--   S11  test_sammel_anfuehrungszeichen
--   S12a test_sammel_anmeldung_stand_gesperrt
--   S12b test_sammel_akte_ohne_import_hinweise
--
-- Die Hilfen tests.person, tests.kind, tests.act_as (01), tests.als_wirft,
-- tests.speichern_sql (23), tests.setzen_wirft (27), tests.mails_abholen,
-- tests.pushes_abholen, tests.zeile, tests.nachricht (29), tests.mailadresse,
-- tests.geraet (28), tests.platz, tests.slot (15) stehen in den Dateien davor.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- S1
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_einzugsstand_wort()
returns setof text language plpgsql as $f$
begin
  return next is(private.einzugsstand_wort('datei_erzeugt'), 'Bankdatei erzeugt', 'datei_erzeugt heißt „Bankdatei erzeugt“');
  return next is(array[private.einzugsstand_wort('entwurf'), private.einzugsstand_wort('eingereicht'),
                       private.einzugsstand_wort('abgeschlossen'), private.einzugsstand_wort('abgebrochen')],
    array['Angekündigt', 'Eingereicht', 'Abgeschlossen', 'Abgebrochen'], 'die übrigen Wörter bleiben');
end; $f$;

-- ---------------------------------------------------------------------------
-- S2, S3
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_euro_anzeige()
returns setof text language plpgsql as $f$
begin
  -- Wie Intl.NumberFormat("de-DE", { style: "currency", currency: "EUR" }).
  return next is(private.euro_anzeige(0), E'0,00\u00a0€', 'null Euro');
  return next is(private.euro_anzeige(5), E'0,05\u00a0€', 'fünf Cent');
  return next is(private.euro_anzeige(-5), E'-0,05\u00a0€', 'negativ');
  return next is(private.euro_anzeige(1000000), E'10.000,00\u00a0€', 'mit Tausenderpunkt');
  return next is(private.euro_anzeige(123456789), E'1.234.567,89\u00a0€', 'Millionen');
end; $f$;

create or replace function tests.test_sammel_betraege_in_euro()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;

  return next is((select array_agg(bezeichnung order by schluessel) from public.einstellungen
                   where schluessel in ('arbeitsdienst.stundensatz_cent', 'buchung.gastgebuehr_cent',
                                        'einzug.mindestbetrag_cent', 'schluessel.pfand_cent')),
    array['Stundensatz Arbeitsdienst', 'Gastgebühr', 'Mindestbetrag je Zahler', 'Schlüsselpfand'],
    'Die Bezeichnungen der Beträge nennen kein „in Cent“');
  return next is((select count(*)::integer from public.einstellungen where bezeichnung ilike '%cent%'), 0,
    'keine Bezeichnung nennt Cent');

  return next tests.setzen_wirft(a.auth_id, '{"einzug.mindestbetrag_cent": -1}',
    E'Mindestbetrag je Zahler muss zwischen 0,00\u00a0€ und 10.000,00\u00a0€ liegen.', 'Grenzen eines Betrags in Euro');
  update public.einstellungen set maximum = null where schluessel = 'schluessel.pfand_cent';
  return next tests.setzen_wirft(a.auth_id, '{"schluessel.pfand_cent": -100}',
    E'Schlüsselpfand muss mindestens 0,00\u00a0€ sein.', 'auch nur mit Minimum');
  update public.einstellungen set minimum = null, maximum = 2500 where schluessel = 'schluessel.pfand_cent';
  return next tests.setzen_wirft(a.auth_id, '{"schluessel.pfand_cent": 2501}',
    E'Schlüsselpfand darf höchstens 25,00\u00a0€ sein.', 'und nur mit Maximum');
  return next tests.setzen_wirft(a.auth_id, '{"einzug.tag": 0}',
    'Einzugstag im Monat muss zwischen 1 und 28 liegen.', 'Andere Zahlen bleiben ohne Euro');
end; $f$;

create or replace function tests.test_sammel_minderjaehrige_beschreibung()
returns setof text language plpgsql as $f$
declare v_text text := (select beschreibung from public.einstellungen where schluessel = 'minderjaehrige.erlaubt');
begin
  return next ok(v_text like '%plaetze_buchen, getraenke, veranstaltungen.', 'Die Beschreibung nennt die drei Schlüssel');
  return next ok(v_text !~ '(daten_aendern|bank|einwilligungen|kuendigen)',
    'und keinen, den private.einstellung_pruefen abweist');
end; $f$;

-- ---------------------------------------------------------------------------
-- S4
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_lk_selbst()
returns setof text language plpgsql as $f$
declare m record;
begin
  select * into m from tests.person('Lena') limit 1;

  return next tests.als_wirft(m.auth_id, $$ select public.person_aendern('{"lk": "30"}') $$, '22023',
    'Die LK muss zwischen 1 und 25 liegen.', 'LK über 25');
  return next tests.als_wirft(m.auth_id, $$ select public.person_aendern('{"lk": "0,5"}') $$, '22023',
    'Die LK muss zwischen 1 und 25 liegen.', 'LK unter 1');
  return next tests.als_wirft(m.auth_id, $$ select public.person_aendern('{"lk": "gut"}') $$, '22023',
    'Die LK muss zwischen 1 und 25 liegen.', 'keine Zahl');
  return next tests.als_wirft(m.auth_id, $$ select public.person_aendern('{"lk": "14,55"}') $$, '22023',
    'Die LK hat höchstens eine Nachkommastelle.', 'zwei Nachkommastellen');

  return next tests.als_lebt(m.auth_id, $$ select public.person_aendern('{"lk": "LK 14,5"}') $$, 'Eine LK mit „LK“ davor');
  return next is((select lk from public.personen where id = m.person_id), 'LK 14,5', 'Die Schreibweise bleibt, wie sie kam');
  return next tests.als_lebt(m.auth_id, $$ select public.person_aendern('{"lk": "25"}') $$, '25 ist erlaubt');
  return next tests.als_lebt(m.auth_id, $$ select public.person_aendern('{"lk": "1.0"}') $$, '1.0 ist erlaubt');
  return next tests.als_lebt(m.auth_id, $$ select public.person_aendern('{"lk": " "}') $$, 'Leer bleibt erlaubt');
  return next is((select lk from public.personen where id = m.person_id), null, 'und löscht die LK');
end; $f$;

create or replace function tests.test_sammel_lk_verwaltung()
returns setof text language plpgsql as $f$
declare a record; m record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person('Lena') limit 1;

  return next tests.als_wirft(a.auth_id, format($$ select public.person_aendern_verwaltung(%L, '{"lk": "26"}') $$, m.person_id),
    '22023', 'Die LK muss zwischen 1 und 25 liegen.', 'Die Verwaltung prüft dieselbe Grenze');
  return next tests.als_wirft(a.auth_id, format($$ select public.person_aendern_verwaltung(%L, '{"lk": "3,25"}') $$, m.person_id),
    '22023', 'Die LK hat höchstens eine Nachkommastelle.', 'und die Nachkommastelle');
  return next tests.als_lebt(a.auth_id, format($$ select public.person_aendern_verwaltung(%L, '{"lk": "3,5"}') $$, m.person_id),
    'Eine gültige LK geht durch');
  return next is((select lk from public.personen where id = m.person_id), '3,5', 'und steht so in der Spalte');

  -- person_eingabe gilt auch für person_anlegen.
  return next tests.als_wirft(a.auth_id, $$ select public.person_anlegen('{"vorname": "Lukas", "nachname": "Neu", "lk": "26"}') $$,
    '22023', 'Die LK muss zwischen 1 und 25 liegen.', 'Auch beim Anlegen wird die LK geprüft');
  return next tests.als_lebt(a.auth_id, $$ select public.person_anlegen('{"vorname": "Lukas", "nachname": "Neu", "lk": "LK12"}') $$,
    'Eine gültige LK beim Anlegen geht durch');
  return next is((select lk from public.personen where vorname = 'Lukas' and nachname = 'Neu'), 'LK12',
    'und steht so in der Spalte');
end; $f$;

-- ---------------------------------------------------------------------------
-- S5, S9 Versand
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_mails_pflichtmail()
returns setof text language plpgsql as $f$
declare a record; k record; v_id uuid; v_z jsonb; v_pflicht jsonb; v_kind jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind(a.person_id, true) limit 1;
  perform tests.mailadresse(a.person_id);
  perform tests.nachricht(a.person_id, 'lastschrift_angekuendigt', '2 hours');
  v_id := tests.nachricht(a.person_id, 'austritt', '1 hour');
  update public.benachrichtigungen set betrifft_id = k.person_id where id = v_id;

  v_z := tests.zeile(tests.mails_abholen(), a.person_id);
  select e into v_pflicht from jsonb_array_elements(v_z -> 'eintraege') e where e ->> 'art' = 'lastschrift_angekuendigt';
  select e into v_kind from jsonb_array_elements(v_z -> 'eintraege') e where e ->> 'art' = 'austritt';

  return next is(v_pflicht -> 'pflichtmail', 'true'::jsonb, 'Die Vorabankündigung ist eine Pflichtmail');
  return next is(v_kind -> 'pflichtmail', 'false'::jsonb, 'Der Austritt nicht');
  return next is(v_kind ->> 'betrifft_vorname', 'Kind', 'Der Eintrag nennt den Vornamen des Kindes');
  return next is(v_kind ->> 'betrifft_name', private.person_name(k.person_id), 'neben dem vollen Namen');
  return next ok(v_pflicht ? 'betrifft_vorname' and v_pflicht ->> 'betrifft_vorname' is null,
    'Betrifft der Eintrag niemand anderen, ist der Vorname leer');
end; $f$;

create or replace function tests.test_sammel_pushes_betrifft_vorname()
returns setof text language plpgsql as $f$
declare a record; k record; v_id uuid; v_e jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind(a.person_id, true) limit 1;
  perform tests.geraet(a.person_id, 'tok-sammel');
  v_id := tests.nachricht(a.person_id, 'buchung_storniert');
  update public.benachrichtigungen set betrifft_id = k.person_id where id = v_id;

  v_e := tests.zeile(tests.pushes_abholen(), a.person_id) -> 'eintraege' -> 0;
  return next is(v_e ->> 'betrifft_vorname', 'Kind', 'Der Push nennt den Vornamen des Kindes');
  return next is(v_e ->> 'betrifft_name', private.person_name(k.person_id), 'neben dem vollen Namen');
  return next ok(not (v_e ? 'pflichtmail'), 'pflichtmail gehört nur zur Mail');
end; $f$;

create or replace function tests.test_sammel_betrifft_vorname()
returns setof text language plpgsql as $f$
declare a record; k record; v_kind uuid; v_eigen uuid; v_zeilen jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind(a.person_id, true) limit 1;
  v_kind := tests.nachricht(a.person_id, 'austritt');
  update public.benachrichtigungen set betrifft_id = k.person_id where id = v_kind;
  v_eigen := tests.nachricht(a.person_id, 'austritt');
  update public.benachrichtigungen set betrifft_id = a.person_id where id = v_eigen;

  perform tests.act_as(a.auth_id);
  select jsonb_object_agg(x.id, to_jsonb(x)) into v_zeilen from public.meine_benachrichtigungen() x;
  perform set_config('role', 'postgres', true);

  return next is(v_zeilen -> v_kind::text ->> 'betrifft_vorname', 'Kind', 'Die Nachricht zum Kind nennt seinen Vornamen');
  return next is(v_zeilen -> v_kind::text ->> 'betrifft_name', private.person_name(k.person_id), 'und den vollen Namen');
  return next ok(v_zeilen -> v_eigen::text ? 'betrifft_vorname' and v_zeilen -> v_eigen::text ->> 'betrifft_vorname' is null,
    'Die eigene Nachricht nennt keinen');
  return next ok(has_function_privilege('authenticated', 'public.meine_benachrichtigungen(integer)', 'execute')
                 and not has_function_privilege('anon', 'public.meine_benachrichtigungen(integer)', 'execute'),
    'Die Rechte sind dieselben wie vorher');
end; $f$;

-- ---------------------------------------------------------------------------
-- S6
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_profil_kuendigung_bestaetigt()
returns setof text language plpgsql as $f$
declare m record; v jsonb;
begin
  select * into m from tests.person('Kurt') limit 1;

  perform tests.act_as(m.auth_id);
  v := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next ok(v -> 'mitgliedschaft' ? 'kuendigung_bestaetigt_am', 'Das Profil nennt kuendigung_bestaetigt_am');
  return next is(v -> 'mitgliedschaft' ->> 'kuendigung_bestaetigt_am', null, 'leer ohne Kündigung');

  update public.mitgliedschaften
     set gekuendigt_am = now(), kuendigung_bestaetigt_am = '2026-11-02 10:00+01'
   where person_id = m.person_id;
  perform tests.act_as(m.auth_id);
  v := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next is((v -> 'mitgliedschaft' ->> 'kuendigung_bestaetigt_am')::timestamptz, '2026-11-02 10:00+01'::timestamptz,
    'mit dem Zeitpunkt der Bestätigung');
end; $f$;

-- ---------------------------------------------------------------------------
-- S7, S10 Zugang protokollieren
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_eingeladen_am_letzter_versand()
returns setof text language plpgsql as $f$
declare vs record; m record; v_vorher bigint;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  update public.personen set eingeladen_am = now() - interval '30 days' where id = m.person_id;
  select count(*) into v_vorher from public.protokoll where tabelle = 'personen' and zeile_id = m.person_id;

  perform tests.act_as(vs.auth_id);
  perform public.zugang_protokollieren(m.person_id, 'einladung_erneut');
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = m.person_id), now(),
    'Ein erneuter Versand setzt eingeladen_am auf jetzt');
  return next is((select count(*) from public.protokoll where tabelle = 'personen' and zeile_id = m.person_id),
    v_vorher + 1, 'Im Protokoll steht nur das Ereignis, keine Änderung an eingeladen_am');

  update public.personen set eingeladen_am = now() - interval '3 days' where id = m.person_id;
  perform tests.act_as(vs.auth_id);
  perform public.zugang_protokollieren(m.person_id, 'einladung');
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = m.person_id), now(), 'ebenso die Einladung');

  update public.personen set eingeladen_am = now() - interval '3 days' where id = m.person_id;
  perform tests.act_as(vs.auth_id);
  perform public.zugang_protokollieren(m.person_id, 'passwort_zuruecksetzen');
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = m.person_id), now() - interval '3 days',
    'Das Zurücksetzen des Passworts lässt eingeladen_am stehen');
end; $f$;

create or replace function tests.test_sammel_vertreter_laedt_kind_ein()
returns setof text language plpgsql as $f$
declare e record; k record; f record; fk record; gross record;
begin
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id, false) limit 1;
  select * into f from tests.person('Fritz') limit 1;
  select * into fk from tests.kind(f.person_id, false) limit 1;
  -- Eine erwachsene Person, die Eva trotzdem vertritt.
  select * into gross from tests.person('Gross', null, false) limit 1;
  insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
  values (e.person_id, gross.person_id, private.heute() + 30);

  perform tests.act_as(e.auth_id);
  return next lives_ok(format($$ select public.zugang_protokollieren(%L, 'einladung') $$, k.person_id),
    'Der Elternteil hält die Einladung seines Kindes fest');
  perform set_config('role', 'postgres', true);
  return next is((select gehandelt_von from public.protokoll
                   where betrifft_id = k.person_id and ereignis = 'einladung'), e.person_id,
    'mit sich als Urheber');
  return next is((select eingeladen_am from public.personen where id = k.person_id), now(),
    'und eingeladen_am steht beim Kind');

  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'einladung_erneut') $$, k.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Nur die Einladung, nicht den erneuten Versand');
  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'passwort_zuruecksetzen') $$, k.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'und kein Zurücksetzen');
  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'einladung') $$, fk.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein fremdes Kind nicht');
  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'einladung') $$, gross.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Eine vertretene erwachsene Person nicht');
  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'einladung') $$, e.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Sich selbst nicht');

  -- Hat das Kind schon ein Konto, gibt es nichts einzuladen.
  -- Das Konto von Fritz wandert zum Kind; ein eigenes legt tests.kind nicht an.
  update public.personen set auth_user_id = null where id = f.person_id;
  update public.personen set auth_user_id = f.auth_id, email = 'kind-konto@tcm.local' where id = k.person_id;
  return next tests.als_wirft(e.auth_id, format($$ select public.zugang_protokollieren(%L, 'einladung') $$, k.person_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein Kind mit Konto nicht');
end; $f$;

-- ---------------------------------------------------------------------------
-- S8
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_stunden_mindestens_viertel()
returns setof text language plpgsql as $f$
declare vs record;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;

  -- Seit Sammel 2 (S5) gelten nur ganze Stunden ab 1; die Viertelstunde aus
  -- S8 ist damit überholt (tests.test_sammel2_ganze_stunden).
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 0.2), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', 'Unter einer Viertelstunde abgewiesen');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 0), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', 'null Stunden ebenso');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 1),
    'Eine Stunde geht');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 24, p_titel => 'Ganzer Tag'),
    '24 Stunden gehen');
end; $f$;

-- ---------------------------------------------------------------------------
-- S11
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_anfuehrungszeichen()
returns setof text language plpgsql as $f$
declare m record; v_platz uuid := tests.platz();
begin
  select * into m from tests.person('Mia') limit 1;

  return next tests.als_wirft(m.auth_id, format($$ select public.buchung_anlegen(%L, %L, 'einzel') $$, v_platz, tests.slot(2, 10)),
    '22023', 'Für „Einzel“ musst du mindestens einen Mitspieler angeben.', 'Die Art steht in deutschen Anführungszeichen');
  return next is((select array_agg(p.proname::text order by p.proname) from pg_proc p
                   where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
                     and p.proname in ('pruefe_mindestbesetzung', 'buchung_anlegen', 'buchung_suche_setzen',
                                       'buchung_mitspieler_setzen', 'sperrart')
                     and p.prosrc like '%"\%"%'),
    null, 'Keine Meldung der Belegungen nennt eine Art in geraden Anführungszeichen');
end; $f$;

-- ---------------------------------------------------------------------------
-- S12a
-- ---------------------------------------------------------------------------

/** anmeldung_stand als Anmeldedienst; liefert grund. */
create or replace function tests.anmeldung_grund(p_person uuid)
returns text
language plpgsql as $f$
declare v text;
begin
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'service_role', true);
  select s.grund into v from public.anmeldung_stand(p_person) s;
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

create or replace function tests.test_sammel_anmeldung_stand_gesperrt()
returns setof text language plpgsql as $f$
declare g record; o record;
begin
  select * into g from tests.person('Gerd') limit 1;
  select * into o from tests.person('Olga', null, false) limit 1;

  return next is(tests.anmeldung_grund(g.person_id), null, 'Ohne Hindernis kein Grund');
  update public.personen set gesperrt_am = now() where id = g.person_id;
  return next is(tests.anmeldung_grund(g.person_id), 'Diese Person ist gesperrt.', 'Eine gesperrte Person hat einen Grund');

  update public.personen set gesperrt_am = now() where id = o.person_id;
  return next is(tests.anmeldung_grund(o.person_id), 'Diese Person ist gesperrt.', 'Gesperrt geht vor „ohne Adresse“');
  update public.personen set gesperrt_am = null where id = o.person_id;
  return next is(tests.anmeldung_grund(o.person_id), 'Ohne E-Mail-Adresse gibt es keinen Zugang.', 'ohne Sperre der Grund der Adresse');

  update public.personen set geloescht_am = now() where id = g.person_id;
  return next is(tests.anmeldung_grund(g.person_id), 'Gelöschte Konten bekommen keinen Zugang.', 'Gelöscht geht vor gesperrt');
end; $f$;

-- ---------------------------------------------------------------------------
-- S12b
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel_akte_ohne_import_hinweise()
returns setof text language plpgsql as $f$
declare a record; m record; v jsonb;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person('Mona') limit 1;
  update public.personen set import_hinweise = 'aus eBuSy' where id = m.person_id;
  update public.mitgliedschaften set import_hinweise = 'aus eBuSy', notizen = 'Vereinsnotiz' where person_id = m.person_id;

  perform tests.act_as(a.auth_id);
  v := public.person_akte(m.person_id);
  perform set_config('role', 'postgres', true);

  return next ok(not (v -> 'person' ? 'import_hinweise') and not (v -> 'person' ? 'altdaten'),
    'Die Person in der Akte ohne import_hinweise und altdaten');
  return next ok(not (v -> 'mitgliedschaften' -> 0 ? 'import_hinweise'), 'die Mitgliedschaft ohne import_hinweise');
  return next is(v -> 'mitgliedschaften' -> 0 ->> 'notizen', 'Vereinsnotiz', 'Die Notizen der Mitgliedschaft bleiben');
  return next is(v -> 'person' ->> 'vorname', 'Mona', 'Die übrigen Felder bleiben');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Sammel-Migration sind eingespielt');
select * from extensions.finish();
