-- ===========================================================================
-- Mitgliedsantrag (Spezifikation Paket 2, Abschnitte 2.5, 2.6 und 4; seit
-- TCM-128: ein Antrag, eine Person)
--
-- Pflichtpunkte: 1 (eine Person), 2 (entscheiden), 3 (bestehende Person),
-- 4 (Regeln des Formulars), 5 (Missbrauch), 6 (aus dem Konto), dazu
-- Minderjährige mit erziehungsberechtigter Person und mehrere Anträge von
-- einer Kontaktadresse.
--
-- Übernommen aus alt/04_mitglieder.sql (Annehmen, Ablehnen, Spam),
-- alt/23_onboarding.sql (Pflichtfelder, "Bitte noch angeben: …"),
-- alt/34_haertung_welle4.sql (Grenzen, IP-Hash, Länge der Nachricht),
-- alt/38_verwaltungsprotokoll.sql (zugang_protokollieren) und
-- alt/39_antrag_bestaetigung.sql (Link, 24 Stunden, Aufräumen).
--
-- Abweichend von alt/04: Unbekannte Felder werden abgewiesen, nicht still
-- verworfen (Spezifikation 4.1, Regel 7).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Eine erwachsene Person für das Formular. */
create or replace function tests.antrag_erwachsen(p_vorname text, p_email text)
returns jsonb
language sql as $f$
  select jsonb_build_object(
    'vorname', p_vorname, 'nachname', 'Antrag', 'geschlecht', 'weiblich',
    'geburtsdatum', '1985-05-05', 'email', p_email,
    'strasse', 'Weg 1', 'plz', '77777', 'ort', 'Musterstadt', 'mobil', '0170 1');
$f$;

/** Ein Kind für das Formular, zehn Jahre alt, ohne eigene E-Mail-Adresse. */
create or replace function tests.antrag_kind(p_vorname text)
returns jsonb
language sql as $f$
  select jsonb_build_object(
    'vorname', p_vorname, 'nachname', 'Antrag', 'geschlecht', 'maennlich',
    'geburtsdatum', (private.heute() - interval '10 years')::date,
    'strasse', 'Weg 1', 'plz', '77777', 'ort', 'Musterstadt', 'mobil', '0170 1');
$f$;

/**
 * Die Eingabe des Formulars zu einer Person. Bei Minderjährigen mit
 * erziehungsberechtigter Person samt Zustimmung; p_kontakt ist die
 * Kontaktadresse, wenn es nicht die der Person ist.
 */
create or replace function tests.antrag_daten(p_person jsonb, p_kontakt text default null)
returns jsonb
language sql as $f$
  select jsonb_build_object('person', p_person)
    || case when p_kontakt is not null then jsonb_build_object('kontakt_email', p_kontakt) else '{}'::jsonb end
    || case when not private.volljaehrig_am((p_person ->> 'geburtsdatum')::date)
            then jsonb_build_object('erziehungsberechtigt', jsonb_build_object('name', 'Erna Antrag', 'zustimmung', true))
            else '{}'::jsonb end;
$f$;

/** Reicht das Formular ein (wie die Edge Function) und liefert die Antwort. */
create or replace function tests.antrag_einreichen(p_person jsonb, p_ip text default null, p_kontakt text default null)
returns table (antrag_id uuid, email text, vorname text, token text)
language sql as $f$
  select * from public.antrag_beginnen(tests.antrag_daten(p_person, p_kontakt), p_ip, 'Testbrowser');
$f$;

/** Reicht ein und bestätigt. Liefert die Antrags-ID. */
create or replace function tests.antrag_bestaetigt(p_person jsonb, p_kontakt text default null)
returns uuid
language plpgsql as $f$
declare v record;
begin
  select * into v from tests.antrag_einreichen(p_person, null, p_kontakt) limit 1;
  perform public.antrag_bestaetigen(v.token);
  return v.antrag_id;
end; $f$;

/** Die Zeile der Person im Antrag. */
create or replace function tests.antragszeile(p_antrag uuid)
returns uuid
language sql as $f$
  select id from public.antragspersonen where antrag_id = p_antrag;
$f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 1: ein Antrag, eine Person
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_eine_person()
returns setof text language plpgsql as $f$
declare v record; v_antrag uuid; v_erg record; z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Erna', 'erna-eine@example.com'));
  z := tests.antragszeile(v_antrag);

  return next is((select count(*)::integer from public.antragspersonen where antrag_id = v_antrag), 1,
    'Der Antrag hat genau eine Zeile');
  return next throws_ok(format(
      $$ insert into public.antragspersonen (antrag_id, vorname, nachname) values (%L, 'Zweite', 'Antrag') $$, v_antrag),
    '23505', null, 'Eine zweite Person nimmt die Tabelle nicht an');
  return next is((select erziehungsberechtigt_name from public.antragspersonen where id = z), null,
    'Bei Erwachsenen steht keine erziehungsberechtigte Person');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  select * into v_erg from public.antragsperson_annehmen(z);
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.personen where nachname = 'Antrag'), 1,
    'Mit der Annahme entsteht eine Person');
  return next is((select email::text from public.personen where id = v_erg.person_id), 'erna-eine@example.com',
    'mit ihrer Adresse');
  return next is((select row(count(*), max(zahler_id::text))::text from public.mitgliedschaften
                   where person_id = v_erg.person_id),
    row(1::bigint, null::text)::text, 'und eine Mitgliedschaft ohne Zahler');
  return next is((select person_id from public.mitgliedschaften where id = v_erg.mitgliedschaft_id), v_erg.person_id,
    'Die Antwort nennt die Mitgliedschaft');
  return next is(v_erg.einladen, true, 'einladen: Die Person hat eine Adresse und noch keinen Zugang');
  return next is((select antragsteller_id from public.mitgliedsantraege where id = v_antrag), v_erg.person_id,
    'Der Antrag gehört jetzt zu dieser Person');
  return next is((select offen from public.mitgliedsantraege where id = v_antrag), false,
    'Danach ist der Antrag nicht mehr offen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Minderjährige: Name und Zustimmung einer erziehungsberechtigten Person
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_minderjaehrig()
returns setof text language plpgsql as $f$
declare
  v record; v_kind jsonb := tests.antrag_kind('Karl'); v_antrag uuid; v_klara uuid; v_erg record; z uuid; v_zeile public.antragspersonen;
  v_fast jsonb := tests.antrag_kind('Fast')
                  || jsonb_build_object('geburtsdatum', (private.heute() - interval '18 years')::date + 1);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;

  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com')),
    '22023', 'Bei Minderjährigen braucht der Antrag den Namen und die Zustimmung einer erziehungsberechtigten Person.',
    'Ohne erziehungsberechtigte Person wird der Antrag eines Kindes abgewiesen');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_fast, 'kontakt_email', 'eltern-m@example.com')),
    '22023', 'Bei Minderjährigen braucht der Antrag den Namen und die Zustimmung einer erziehungsberechtigten Person.',
    'auch am Tag vor dem 18. Geburtstag');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com',
                         'erziehungsberechtigt', '{"name": "Erna Antrag"}'::jsonb)),
    '22023', 'Bitte die Zustimmung der erziehungsberechtigten Person bestätigen.',
    'Mit Namen, aber ohne Zustimmung abgewiesen');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com',
                         'erziehungsberechtigt', '{"name": "Erna Antrag", "zustimmung": false}'::jsonb)),
    '22023', 'Bitte die Zustimmung der erziehungsberechtigten Person bestätigen.',
    'Eine verneinte Zustimmung zählt nicht');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com',
                         'erziehungsberechtigt', '{"name": "  ", "zustimmung": true}'::jsonb)),
    '22023', 'Bitte den Namen einer erziehungsberechtigten Person angeben.',
    'Mit Zustimmung, aber ohne Namen abgewiesen');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com',
                         'erziehungsberechtigt', jsonb_build_object('name', repeat('x', 201), 'zustimmung', true))),
    '22023', 'Der Name der erziehungsberechtigten Person darf höchstens 200 Zeichen lang sein.',
    'Der Name ist begrenzt');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', v_kind, 'kontakt_email', 'eltern-m@example.com',
                         'erziehungsberechtigt', '{"name": "Erna Antrag", "zustimmung": true, "email": "x@example.com"}'::jsonb)),
    '22023', 'Unbekanntes Feld: email.', 'Ein unbekanntes Feld an der erziehungsberechtigten Person');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', tests.antrag_erwachsen('Anna', 'gross-m@example.com'),
                         'erziehungsberechtigt', '{"name": "Erna Antrag", "zustimmung": true}'::jsonb)),
    '22023', 'Eine erziehungsberechtigte Person gehört nur zum Antrag von Minderjährigen.',
    'Erwachsene nennen keine erziehungsberechtigte Person');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$, tests.antrag_daten(v_kind)),
    '22023', 'Bitte eine gültige E-Mail-Adresse angeben.',
    'Ohne Kontaktadresse und ohne eigene Adresse geht kein Antrag ein');

  -- Mit beidem angenommen. Die Kontaktadresse ist die der Eltern, die Person
  -- selbst hat keine.
  v_antrag := tests.antrag_bestaetigt(v_kind, 'Eltern-M@example.com');
  v_klara := tests.antrag_bestaetigt(tests.antrag_kind('Klara') || '{"email": "klara-m@example.com"}'::jsonb);
  z := tests.antragszeile(v_antrag);
  select * into v_zeile from public.antragspersonen where id = z;
  return next is(v_zeile.erziehungsberechtigt_name, 'Erna Antrag', 'Der Name der erziehungsberechtigten Person steht am Antrag');
  return next ok(v_zeile.erziehungsberechtigt_zugestimmt_am is not null, 'mit dem Zeitpunkt der Zustimmung');
  return next is((select email::text from public.mitgliedsantraege where id = v_antrag), 'eltern-m@example.com',
    'Die Kontaktadresse steht am Antrag, klein geschrieben');
  return next is(v_zeile.email, null, 'Die Person hat keine eigene Adresse');
  return next throws_ok(format(
      $$ update public.antragspersonen set erziehungsberechtigt_zugestimmt_am = null where id = %L $$, z),
    '23514', null, 'Ein Name ohne Zeitpunkt der Zustimmung steht nicht in der Tabelle');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  select * into v_erg from public.antragsperson_annehmen(z);
  perform set_config('role', 'postgres', true);

  return next is((select row(vorname, email, auth_user_id)::text from public.personen where id = v_erg.person_id),
    row('Karl', null::text, null::uuid)::text, 'Angenommen: eine Person ohne Adresse und ohne Zugang');
  return next is(v_erg.einladen, false, 'Ohne eigene Adresse wird niemand eingeladen');
  return next is((select zahler_id from public.mitgliedschaften where id = v_erg.mitgliedschaft_id), null,
    'Die Annahme setzt keinen Zahler');
  return next is((select count(*)::integer from public.personen where email = 'eltern-m@example.com'), 0,
    'Zur Kontaktadresse entsteht keine Person');

  -- Mit eigener Adresse wird auch eine minderjährige Person eingeladen.
  return next is((select email::text from public.mitgliedsantraege where id = v_klara), 'klara-m@example.com',
    'Ohne Kontaktadresse gilt die eigene Adresse der Person');
  z := tests.antragszeile(v_klara);
  perform tests.act_as(v.auth_id);
  select * into v_erg from public.antragsperson_annehmen(z);
  perform set_config('role', 'postgres', true);
  return next is(v_erg.einladen, true, 'einladen nennt auch eine minderjährige Person mit eigener Adresse');
end; $f$;

-- ---------------------------------------------------------------------------
-- Mehrere Anträge von einer Kontaktadresse
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_zwei_von_einer_adresse()
returns setof text language plpgsql as $f$
declare vs record; v1 record; v2 record; v_e1 record; v_e2 record; z1 uuid; z2 uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into v1 from tests.antrag_einreichen(tests.antrag_kind('Karl'), null, 'eltern-zwei@example.com') limit 1;
  select * into v2 from tests.antrag_einreichen(tests.antrag_kind('Klara'), null, 'eltern-zwei@example.com') limit 1;

  return next ok(v1.token is not null and v2.token is not null and v1.antrag_id <> v2.antrag_id,
    'Zwei Kinder, zwei Anträge von einer Adresse');
  return next is(v2.email, 'eltern-zwei@example.com', 'Die Bestätigung geht an die Kontaktadresse');
  return next is(v2.vorname, 'Klara', 'und nennt den Vornamen der Person');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_kind('karl'), null, 'ELTERN-ZWEI@example.com')), 0,
    'Dieselbe Person noch einmal: innerhalb von 10 Minuten still kein zweiter Antrag');

  perform public.antrag_bestaetigen(v1.token);
  perform public.antrag_bestaetigen(v2.token);
  return next is((select count(*)::integer from public.mitgliedsantraege
                   where email = 'eltern-zwei@example.com' and offen and bestaetigt_am is not null), 2,
    'Beide Anträge sind bestätigt und offen');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_kind('Karl'), null, 'eltern-zwei@example.com')), 0,
    'Zu einem bestätigten offenen Antrag derselben Person kommt still kein zweiter');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_kind('Kurt'), null, 'eltern-zwei@example.com')), 1,
    'für ein drittes Kind schon');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_kind('Karl') || jsonb_build_object('geburtsdatum', (private.heute() - interval '9 years')::date),
      null, 'eltern-zwei@example.com')), 1,
    'und für eine Person gleichen Namens mit anderem Geburtsdatum');

  z1 := tests.antragszeile(v1.antrag_id);
  z2 := tests.antragszeile(v2.antrag_id);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  select * into v_e1 from public.antragsperson_annehmen(z1);
  return next is((select offen from public.mitgliedsantraege where id = v2.antrag_id), true,
    'Der Antrag des Geschwisters bleibt offen');
  select * into v_e2 from public.antragsperson_annehmen(z2);
  perform set_config('role', 'postgres', true);

  return next ok(v_e1.person_id <> v_e2.person_id, 'Jede Annahme legt ihre eigene Person an');
  return next is((select count(*)::integer from public.mitgliedschaften
                   where person_id in (v_e1.person_id, v_e2.person_id) and zahler_id is null), 2,
    'je mit einer Mitgliedschaft ohne Zahler');
  return next is((select count(*)::integer from public.personen where email = 'eltern-zwei@example.com'), 0,
    'Zur Kontaktadresse entsteht keine Person');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 2: entscheiden
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_entscheiden()
returns setof text language plpgsql as $f$
declare v record; m record; v_an uuid; v_ab uuid; z_an uuid; z_ab uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  v_an := tests.antrag_bestaetigt(tests.antrag_erwachsen('Erna', 'erna-entscheiden@example.com'));
  v_ab := tests.antrag_bestaetigt(tests.antrag_kind('Klara'), 'erna-entscheiden@example.com');
  z_an := tests.antragszeile(v_an);
  z_ab := tests.antragszeile(v_ab);

  -- Rechte
  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.antragsperson_ablehnen(%L) $$, z_an),
    '42501', null, 'Ein Mitglied lehnt nicht ab');
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$, z_an),
    '42501', null, 'Ein Mitglied nimmt nicht an');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.antragsperson_ablehnen(%L) $$, z_an),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next is((select stand from public.antraege_uebersicht('offen') a where a.antrag_id = v_an),
    'neu'::public.antragsstand, 'Die Übersicht nennt den Stand der Person');
  perform public.antragsperson_annehmen(z_an);
  perform public.antragsperson_ablehnen(z_ab, 'Zu jung für das Training');
  return next throws_ok(format($$ select public.antragsperson_ablehnen(%L) $$, z_ab),
    '23514', 'Dieser Antrag wurde bereits bearbeitet.', 'Zweimal entscheiden geht nicht');
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$, z_an),
    '23514', 'Dieser Antrag wurde bereits bearbeitet.', 'auch nicht nach der Annahme');
  return next is((select array_agg(a.stand::text order by a.stand::text) from public.antraege_uebersicht('erledigt') a
                   where a.antrag_id in (v_an, v_ab)), array['abgelehnt', 'angenommen'],
    'Beide stehen unter erledigt, je mit ihrem Stand');
  return next is((select a.antragsteller from public.antraege_uebersicht('erledigt') a where a.antrag_id = v_ab),
    'Klara Antrag', 'mit dem Namen der Person');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.mitgliedsantraege where id in (v_an, v_ab) and offen), 0,
    'Beide sind nicht mehr offen');
  return next is((select hinweis from public.antragspersonen where id = z_ab),
    'Zu jung für das Training', 'Der Hinweis zur Ablehnung bleibt');
  return next is((select count(*)::integer from public.personen where vorname = 'Klara' and nachname = 'Antrag'), 0,
    'Eine Ablehnung legt keine Person an');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 3: bestehende Person
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_bestehende_person()
returns setof text language plpgsql as $f$
declare v record; b record; v_antrag uuid; v_erg record; z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  -- Eine ehemalige Person mit Zugang, ohne laufende Mitgliedschaft.
  select * into b from tests.person('Bestand', null, true, false) limit 1;
  update public.personen set email = 'bestand-antrag@example.com', telefon = '07222 1'
   where id = b.person_id;

  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Anders', 'bestand-antrag@example.com'));
  z := tests.antragszeile(v_antrag);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$, z),
    '23505', 'Diese E-Mail-Adresse ist schon vergeben.',
    'Ohne Angabe sucht die Annahme keine Person über die Adresse und legt keine zweite an');
  return next is((public.antrag_akte(v_antrag) #>> '{person,dubletten,0,person_id}')::uuid, b.person_id,
    'Die Akte nennt die bestehende Person als Dublette');
  select * into v_erg from public.antragsperson_annehmen(z, jsonb_build_object('person_id', b.person_id));
  perform set_config('role', 'postgres', true);

  return next is(v_erg.person_id, b.person_id, 'Die gewählte Person wird verknüpft');
  return next is((select vorname from public.personen where id = b.person_id), 'Bestand',
    'und nicht überschrieben');
  return next is((select telefon from public.personen where id = b.person_id), '07222 1',
    'auch nicht beim Telefon');
  return next is((select antragsteller_id from public.mitgliedsantraege where id = v_antrag), b.person_id,
    'Der Antrag gehört zu ihr');
  return next is(v_erg.einladen, false, 'Wer einen Zugang hat, wird nicht eingeladen');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = b.person_id and art = 'antrag_angenommen'), 1,
    'Mit Zugang kommt eine Nachricht');
end; $f$;

/** Verwaltung wählt eine Dublette aus (person_id in p_angaben) und vergibt Nummer und Beginn. */
create or replace function tests.test_antrag_annehmen_angaben()
returns setof text language plpgsql as $f$
declare v record; d record; v_antrag uuid; v_erg record; z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into d from tests.person('Dublette', null, false, false) limit 1;
  v_antrag := tests.antrag_bestaetigt(tests.antrag_kind('Karl'), 'erna-angaben@example.com');
  z := tests.antragszeile(v_antrag);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next is(public.antrag_akte(v_antrag) #>> '{person,vorname}', 'Karl', 'Die Akte zeigt die Person');
  return next is(public.antrag_akte(v_antrag) #>> '{person,erziehungsberechtigt_name}', 'Erna Antrag',
    'mit der erziehungsberechtigten Person');
  return next is(public.antrag_akte(v_antrag) #> '{person,minderjaehrig}', 'true'::jsonb, 'und dass sie minderjährig ist');
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L, '{"farbe":"rot"}') $$,
      z), '22023', null, 'Unbekannte Angaben werden abgewiesen');
  select * into v_erg from public.antragsperson_annehmen(z,
    jsonb_build_object('person_id', d.person_id, 'nummer', 'T-999', 'beginn', private.heute() + 30));
  perform set_config('role', 'postgres', true);

  return next is(v_erg.person_id, d.person_id, 'Die gewählte Person wird verwendet');
  return next is(v_erg.nummer, 'T-999', 'mit der angegebenen Nummer');
  return next is((select beginn from public.mitgliedschaften where id = v_erg.mitgliedschaft_id), private.heute() + 30,
    'und dem angegebenen Beginn');
end; $f$;

/** Eine gesperrte Person wird nicht aufgenommen. */
create or replace function tests.test_antrag_gesperrte_person()
returns setof text language plpgsql as $f$
declare v record; g record; v_antrag uuid; z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into g from tests.person('Gesperrt', null, true, false) limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Gesine', 'gesperrt-antrag@example.com'));
  z := tests.antragszeile(v_antrag);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L, %L) $$, z,
      jsonb_build_object('person_id', g.person_id)),
    '23514', 'Diese Person ist gesperrt. Bitte zuerst die Sperre aufheben.',
    'Eine gesperrte Person wird nicht aufgenommen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 4: Regeln des Formulars
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_regeln()
returns setof text language plpgsql as $f$
declare v_anna jsonb := tests.antrag_erwachsen('Anna', 'a1@example.com'); v_konto uuid;
begin
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$, v_anna || '{"iban":"DE00"}'),
    '22023', 'Unbekanntes Feld: iban.', 'Ein unbekannter Schlüssel an der Person wird abgewiesen');
  return next throws_ok($$ select * from public.antrag_beginnen('{"person":{},"spam":1}') $$,
    '22023', 'Unbekanntes Feld: spam.', 'auch oben im Objekt');
  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('personen', jsonb_build_array(v_anna))),
    '22023', 'Unbekanntes Feld: personen.', 'Eine Liste von Personen nimmt das Formular nicht mehr an');
  return next throws_ok($$ select * from public.antrag_beginnen('{}') $$,
    '22023', 'Die Angaben zur Person sind ungültig.', 'Ohne Person kein Antrag');

  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$, v_anna - 'strasse' - 'mobil'),
    '22023', 'Bitte noch angeben: Straße, Telefon.', 'Adresse und Telefon der Person sind Pflicht');

  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$, tests.antrag_erwachsen('Otto', null)),
    '22023', 'Jede erwachsene Person braucht eine eigene E-Mail-Adresse.',
    'Ein Erwachsener ohne Adresse wird abgewiesen');
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L, null, 'andere@example.com') $$, v_anna),
    '22023', 'Erwachsene stellen den Antrag mit ihrer eigenen E-Mail-Adresse.',
    'Ein Erwachsener mit fremder Kontaktadresse wird abgewiesen');
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L, null, 'keine-mail') $$, tests.antrag_kind('Kurt')),
    '22023', 'Bitte eine gültige E-Mail-Adresse angeben.', 'Eine ungültige Kontaktadresse');

  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$, jsonb_build_object(
      'nachricht', repeat('x', 2001), 'person', v_anna)),
    '22023', 'Die Nachricht darf höchstens 2000 Zeichen lang sein.', 'Die Nachricht ist begrenzt');

  return next is((select count(*)::integer from tests.antrag_einreichen(v_anna, null, 'A1@Example.com')), 1,
    'Die eigene Adresse als Kontaktadresse geht durch, auch in anderer Schreibweise');
  return next is((select anrede from public.antragspersonen where vorname = 'Anna' and nachname = 'Antrag'),
    'frau'::public.anrede, 'Die Anrede folgt aus dem Geschlecht');

  -- Mit Anmeldung geht das Formular nicht.
  v_konto := (select auth_id from tests.person('Konto') limit 1);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_konto);
  return next throws_ok($$ select * from public.antrag_beginnen('{}') $$, '42501', null,
    'Nur der Antragsdienst nimmt das Formular an');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 5: Missbrauch
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_grenze_rechner()
returns setof text language plpgsql as $f$
begin
  insert into public.mitgliedsantraege (email, ip_hash)
  select 'ip' || i || '@example.com', private.ip_hash('203.0.113.7') from generate_series(1, 9) i;
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_erwachsen('Anna', 'ip10@example.com'), '203.0.113.7')), 1,
    'Der zehnte Antrag aus derselben Herkunft geht durch');
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L, '203.0.113.7') $$,
      tests.antrag_erwachsen('Anna', 'ip11@example.com')),
    '23514', null, 'Der elfte nicht');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_erwachsen('Anna', 'ip12@example.com'), '203.0.113.8')), 1,
    'Eine andere Herkunft schon');
  return next ok((select ip_hash from public.mitgliedsantraege where email = 'ip10@example.com') !~ '203',
    'Die Adresse steht nicht im Klartext da');
end; $f$;

create or replace function tests.test_antrag_grenze_gesamt()
returns setof text language plpgsql as $f$
begin
  insert into public.mitgliedsantraege (email, bestaetigt_am)
  select 'g' || i || '@example.com', now() - interval '30 minutes' from generate_series(1, 20) i;
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$,
      tests.antrag_erwachsen('Anna', 'g21@example.com')),
    '23514', null, 'Nach 20 bestätigten Anträgen in einer Stunde ist Schluss');
  update public.mitgliedsantraege set bestaetigt_am = now() - interval '2 hours' where email like 'g%@example.com';
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_erwachsen('Anna', 'g22@example.com'))), 1,
    'Ältere zählen nicht');
end; $f$;

create or replace function tests.test_antrag_mails_zur_adresse()
returns setof text language plpgsql as $f$
declare v_daten jsonb := tests.antrag_erwachsen('Anna', 'mail@example.com'); v record;
begin
  select * into v from tests.antrag_einreichen(v_daten) limit 1;
  return next ok(v.token is not null, 'Der erste Antrag liefert ein Token');
  return next is((select count(*)::integer from tests.antrag_einreichen(v_daten)), 0,
    'Innerhalb von 10 Minuten still kein zweites');

  update public.mitgliedsantraege set mail_gesendet_am = now() - interval '11 minutes' where id = v.antrag_id;
  return next is((select count(*)::integer from tests.antrag_einreichen(v_daten)), 1,
    'Nach 10 Minuten ein neuer Link zum selben Antrag');
  return next is((select count(*)::integer from public.mitgliedsantraege where email = 'mail@example.com'), 1,
    'Es bleibt ein Antrag');
  return next is((select mails::integer from public.mitgliedsantraege where id = v.antrag_id), 2, 'Zwei Mails');
  return next is(public.antrag_bestaetigen(v.token), 'abgelaufen', 'Der alte Link gilt nicht mehr');

  update public.mitgliedsantraege set mail_gesendet_am = now() - interval '11 minutes', mails = 5 where id = v.antrag_id;
  return next is((select count(*)::integer from tests.antrag_einreichen(v_daten)), 0,
    'Nach 5 Mails still keine weitere');
  return next is((select count(*)::integer from tests.antrag_einreichen(tests.antrag_kind('Karl'), null, 'mail@example.com')), 0,
    'auch nicht für eine weitere Person von derselben Adresse: Die Grenze gilt je Adresse');

  -- Ein Fehler beim Versand gibt die Mail frei.
  update public.mitgliedsantraege set mails = 3 where id = v.antrag_id;
  select * into v from tests.antrag_einreichen(v_daten) limit 1;
  perform public.antrag_mail_freigeben(v.antrag_id);
  return next is((select mails::integer from public.mitgliedsantraege where id = v.antrag_id), 3,
    'antrag_mail_freigeben zählt die Mail zurück');
  return next is(public.antrag_bestaetigung_stand(v.token), 'abgelaufen', 'und der Link gilt nicht');
end; $f$;

create or replace function tests.test_antrag_bestaetigen()
returns setof text language plpgsql as $f$
declare v record; vs record; v_vorher integer;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into v from tests.antrag_einreichen(
    tests.antrag_erwachsen('Anna', 'bestaetigen@example.com')) limit 1;
  v_vorher := (select count(*) from public.benachrichtigungen where empfaenger_id = vs.person_id and art = 'antrag_neu');

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next is(public.antrag_bestaetigung_stand(v.token), 'offen', 'Der Link ist offen');
  return next is(public.antrag_bestaetigung_stand('falsch'), 'abgelaufen', 'Ein falsches Token gilt als abgelaufen');
  return next is(public.antrag_bestaetigen(v.token), 'bestaetigt', 'Besucher bestätigen');
  return next is(public.antrag_bestaetigen(v.token), 'schon_bestaetigt', 'Zweimal geht nicht');
  return next is(public.antrag_bestaetigung_stand(v.token), 'bestaetigt', 'Der Stand ist bestätigt');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = vs.person_id and art = 'antrag_neu'), v_vorher + 1,
    'Der Vorstand erfährt vom Antrag');
  return next is((select text from public.benachrichtigungen
                   where empfaenger_id = vs.person_id and art = 'antrag_neu' order by angelegt_am desc limit 1),
    'Ein neuer Mitgliedsantrag ist eingegangen.', 'ohne Namen (Entscheidung Lucas, Frage 1)');
  return next is((select count(*)::integer from tests.antrag_einreichen(
      tests.antrag_erwachsen('Anna', 'bestaetigen@example.com'))), 0,
    'Zu einem bestätigten offenen Antrag kommt still kein zweiter');
end; $f$;

create or replace function tests.test_antrag_24_stunden()
returns setof text language plpgsql as $f$
declare v record;
begin
  select * into v from tests.antrag_einreichen(
    tests.antrag_erwachsen('Anna', 'alt@example.com')) limit 1;
  update public.mitgliedsantraege set mail_gesendet_am = now() - interval '25 hours',
                                      eingegangen_am = now() - interval '25 hours' where id = v.antrag_id;
  return next is(public.antrag_bestaetigen(v.token), 'abgelaufen', 'Nach 24 Stunden gilt der Link nicht');
  return next ok(private.unbestaetigte_antraege_loeschen() >= 1, 'Der Lauf räumt auf');
  return next is((select count(*)::integer from public.mitgliedsantraege where id = v.antrag_id), 0,
    'Der Antrag ist weg, mit seiner Person');
  return next is((select count(*)::integer from cron.job where jobname = 'unbestaetigte-antraege'), 1,
    'Der Lauf ist stündlich eingeplant');
end; $f$;

create or replace function tests.test_antrag_unbestaetigt_unsichtbar()
returns setof text language plpgsql as $f$
declare v record; vs record; z uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into v from tests.antrag_einreichen(
    tests.antrag_erwachsen('Anna', 'unsichtbar@example.com')) limit 1;
  z := tests.antragszeile(v.antrag_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next is((select count(*)::integer from public.mitgliedsantraege where id = v.antrag_id), 0,
    'Die Verwaltung liest keinen unbestätigten Antrag');
  return next is((select count(*)::integer from public.antragspersonen where antrag_id = v.antrag_id), 0,
    'auch nicht seine Person');
  return next is((select count(*)::integer from public.antraege_uebersicht('offen') a where a.antrag_id = v.antrag_id), 0,
    'Er steht nicht in der Übersicht');
  return next throws_ok(format($$ select public.antrag_akte(%L) $$, v.antrag_id), 'P0002', null,
    'Die Akte gibt es nicht');
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$,
      z), 'P0002', null, 'Annehmen geht nicht');
  return next throws_ok(format($$ select public.antrag_als_spam(%L) $$, v.antrag_id), 'P0002', null,
    'Spam auch nicht');
  return next throws_ok($$ select token_hash from public.mitgliedsantraege $$, '42501', null,
    'Den Token-Hash liest niemand');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Spam, Übersicht, Akte
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_spam()
returns setof text language plpgsql as $f$
declare vs record; m record; v_antrag uuid; v_zwei uuid; z_anna uuid; z_erna uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Anna', 'spam@example.com'));
  v_zwei := tests.antrag_bestaetigt(tests.antrag_erwachsen('Erna', 'spam2@example.com'));
  z_anna := tests.antragszeile(v_antrag);
  z_erna := tests.antragszeile(v_zwei);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.antrag_als_spam(%L) $$, v_antrag), '42501', null,
    'Ein Mitglied markiert keinen Spam');
  return next throws_ok($$ select * from public.antraege_uebersicht() $$, '42501', null,
    'und liest keine Übersicht');
  return next throws_ok(format($$ select public.antrag_akte(%L) $$, v_antrag), '42501', null, 'und keine Akte');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.antrag_als_spam(v_antrag);
  return next is((select count(*)::integer from public.antraege_uebersicht('spam') a where a.antrag_id = v_antrag), 1,
    'Der Antrag steht unter Spam');
  return next is((select count(*)::integer from public.antraege_uebersicht('offen') a where a.antrag_id = v_antrag), 0,
    'nicht mehr unter offen');
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$, z_anna),
    '23514', null, 'Ein Spam-Antrag wird nicht angenommen');

  perform public.antragsperson_annehmen(z_erna);
  return next throws_ok(format($$ select public.antrag_als_spam(%L) $$, v_zwei), '23514', null,
    'Ein angenommener Antrag wird kein Spam mehr');
  return next throws_ok($$ select * from public.antraege_uebersicht('alles') $$, '22023', null,
    'Ein unbekannter Filter wird abgewiesen');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.antrag_als_spam(%L) $$, v_antrag), '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_antrag_akte_dubletten()
returns setof text language plpgsql as $f$
declare vs record; d record; v_antrag uuid; v_akte jsonb;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into d from tests.person('Doppelt', null, false, false) limit 1;
  update public.personen set nachname = 'Antrag', geburtsdatum = '1985-05-05' where id = d.person_id;

  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Doppelt', 'doppelt@example.com'));
  return next is((select moegliches_duplikat from public.antragspersonen where antrag_id = v_antrag), true,
    'Name und Geburtsdatum gleich: mögliches Duplikat');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  v_akte := public.antrag_akte(v_antrag);
  perform set_config('role', 'postgres', true);
  return next is((v_akte #>> '{person,dubletten,0,person_id}')::uuid, d.person_id, 'Die Akte nennt die Dublette');
  return next is(v_akte #>> '{person,dubletten,0,stand}', 'ohne_mitgliedschaft', 'mit ihrem Stand');
  return next is(v_akte #>> '{antrag,email}', 'doppelt@example.com', 'und den Kopf');
  return next ok(not v_akte ? 'personen', 'Eine Liste von Personen hat die Akte nicht mehr');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 6: aus dem Konto, nur für die eigene Person
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_aus_konto()
returns setof text language plpgsql as $f$
declare a record; m record; vs record; v_antrag uuid; v_zeile uuid; v_erg record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into a from tests.person('Ehemalig') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 100 where person_id = a.person_id;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  v_antrag := public.antrag_aus_konto('{"nachricht":"Wieder dabei"}');
  return next is((select array_agg(x.person_id) from public.meine_antraege() x where x.antrag_id = v_antrag),
    array[a.person_id], 'Die Person sieht ihren Antrag, eine Zeile für sie selbst');
  return next throws_ok($$ select public.antrag_aus_konto('{}') $$,
    '23514', 'Es ist noch ein Antrag offen.', 'Höchstens ein offener Antrag');
  return next throws_ok($$ select public.antrag_aus_konto('{"personen":[]}') $$,
    '22023', 'Unbekanntes Feld: personen.', 'Für andere stellt niemand einen Antrag');
  return next throws_ok($$ select public.antrag_aus_konto('{"ich":true}') $$,
    '22023', 'Unbekanntes Feld: ich.', 'Der Schalter für die eigene Person ist entfallen');
  perform set_config('role', 'postgres', true);

  return next is((select row(bestaetigt_am is not null, antragsteller_id)::text from public.mitgliedsantraege where id = v_antrag),
    row(true, a.person_id)::text, 'Aus dem Konto ist der Antrag gleich bestätigt und gehört zur Person');

  v_zeile := tests.antragszeile(v_antrag);
  perform tests.act_as(vs.auth_id);
  select * into v_erg from public.antragsperson_annehmen(v_zeile);
  perform set_config('role', 'postgres', true);
  return next is(v_erg.person_id, a.person_id, 'Angenommen wird dieselbe Person');
  return next is((select count(*)::integer from public.mitgliedschaften where person_id = a.person_id), 2,
    'Wiedereintritt erzeugt eine zweite Mitgliedschaft');
  return next is((select count(*)::integer from public.personen where id = a.person_id), 1, 'keine zweite Person');
  return next is(v_erg.einladen, false, 'Niemand muss eingeladen werden');

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select public.antrag_aus_konto('{}') $$,
    '23514', 'Du hast bereits eine laufende Mitgliedschaft.', 'Wer Mitglied ist, tritt nicht noch einmal ein');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.antrag_aus_konto('{}') $$, '42501', null, 'Unangemeldet abgewiesen');
  return next throws_ok($$ select * from public.meine_antraege() $$, '42501', null, 'meine_antraege unangemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Aus dem Konto als Minderjährige: nur mit erziehungsberechtigter Person und Zustimmung. */
create or replace function tests.test_antrag_aus_konto_minderjaehrig()
returns setof text language plpgsql as $f$
declare j record; e record; v_antrag uuid;
begin
  select * into j from tests.person('Jung', null, true, false, (private.heute() - interval '16 years')::date) limit 1;
  select * into e from tests.person('Erwachsen', null, true, false) limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(j.auth_id);
  return next throws_ok($$ select public.antrag_aus_konto('{}') $$, '22023',
    'Bei Minderjährigen braucht der Antrag den Namen und die Zustimmung einer erziehungsberechtigten Person.',
    'Ohne erziehungsberechtigte Person abgewiesen');
  return next throws_ok($$ select public.antrag_aus_konto('{"erziehungsberechtigt":{"name":"Erna Jung"}}') $$, '22023',
    'Bitte die Zustimmung der erziehungsberechtigten Person bestätigen.', 'Ohne Zustimmung abgewiesen');
  v_antrag := public.antrag_aus_konto('{"erziehungsberechtigt":{"name":" Erna Jung ","zustimmung":true}}');
  perform set_config('role', 'postgres', true);

  return next is((select erziehungsberechtigt_name from public.antragspersonen where antrag_id = v_antrag), 'Erna Jung',
    'Mit beidem geht der Antrag ein, der Name steht getrimmt an der Zeile');
  return next ok((select erziehungsberechtigt_zugestimmt_am is not null from public.antragspersonen where antrag_id = v_antrag),
    'mit dem Zeitpunkt der Zustimmung');

  perform tests.act_as(e.auth_id);
  return next throws_ok($$ select public.antrag_aus_konto('{"erziehungsberechtigt":{"name":"Erna","zustimmung":true}}') $$,
    '22023', 'Eine erziehungsberechtigte Person gehört nur zum Antrag von Minderjährigen.',
    'Erwachsene nennen keine erziehungsberechtigte Person');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_antrag_zurueckziehen()
returns setof text language plpgsql as $f$
declare e record; f record; vs record; v_antrag uuid; z uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into e from tests.person('Ehemalig', null, true, false) limit 1;
  select * into f from tests.person('Fremd') limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  v_antrag := public.antrag_aus_konto('{}');
  perform set_config('role', 'postgres', true);
  z := tests.antragszeile(v_antrag);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(f.auth_id);
  return next throws_ok(format($$ select public.antrag_zurueckziehen(%L) $$, v_antrag), 'P0002', null,
    'Ein Fremder zieht keinen Antrag zurück');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.antragsperson_ablehnen(z);
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  return next throws_ok(format($$ select public.antrag_zurueckziehen(%L) $$, v_antrag), '23514', null,
    'Nach einer Entscheidung nicht mehr');
  perform set_config('role', 'postgres', true);
  update public.antragspersonen set stand = 'neu', entschieden_am = null where antrag_id = v_antrag;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  perform public.antrag_zurueckziehen(v_antrag);
  return next is((select count(*)::integer from public.meine_antraege()), 0, 'Zurückgezogen ist er weg');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.antrag_zurueckziehen(%L) $$, v_antrag), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Zugang protokollieren (aus alt/38_verwaltungsprotokoll.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_zugang_protokollieren()
returns setof text language plpgsql as $f$
declare vs record; m record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.zugang_protokollieren(m.person_id, 'einladung');
  return next throws_ok(format($$ select public.zugang_protokollieren(%L, 'hacken') $$, m.person_id), '22023', null,
    'Ein unbekanntes Ereignis wird abgewiesen');
  return next throws_ok(format($$ select public.zugang_protokollieren(%L, 'einladung') $$, gen_random_uuid()), 'P0002', null,
    'Eine unbekannte Person');
  perform set_config('role', 'postgres', true);
  return next is((select gehandelt_von from public.protokoll where betrifft_id = m.person_id and ereignis = 'einladung'),
    vs.person_id, 'Das Ereignis steht mit Urheber im Protokoll');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.zugang_protokollieren(%L, 'einladung') $$, m.person_id), '42501', null,
    'Ein Mitglied protokolliert nichts');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.zugang_protokollieren(%L, 'einladung') $$, m.person_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Erneutes Absenden ersetzt Angaben und Nachricht des unbestätigten Antrags. */
create or replace function tests.test_antrag_erneut_absenden_ersetzt()
returns setof text language plpgsql as $f$
declare v record; v2 record; v_person jsonb := tests.antrag_erwachsen('Erst', 'ersetzen@example.com');
begin
  select * into v from public.antrag_beginnen(jsonb_build_object('person', v_person, 'nachricht', 'Erste Fassung')) limit 1;
  update public.mitgliedsantraege set mail_gesendet_am = now() - interval '11 minutes' where id = v.antrag_id;
  select * into v2 from public.antrag_beginnen(jsonb_build_object(
    'person', v_person || '{"strasse": "Neuer Weg 9"}'::jsonb, 'nachricht', 'Zweite Fassung')) limit 1;
  return next is(v2.antrag_id, v.antrag_id, 'Derselbe Antrag');
  return next is((select array_agg(strasse) from public.antragspersonen where antrag_id = v.antrag_id),
    array['Neuer Weg 9'], 'mit den neuen Angaben, weiter eine Zeile');
  return next is((select nachricht from public.mitgliedsantraege where id = v.antrag_id), 'Zweite Fassung',
    'und der neuen Nachricht');
end; $f$;

/** Zu lange Angaben geben eine lesbare Meldung, nicht die der Tabelle. */
create or replace function tests.test_antrag_laengen()
returns setof text language plpgsql as $f$
begin
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$,
      tests.antrag_erwachsen('Anna', 'lang@example.com') || jsonb_build_object('mobil', repeat('1', 51))),
    '22023', 'Telefon und Mobil dürfen höchstens 50 Zeichen lang sein.', 'Zu langes Telefon');
end; $f$;

-- ---------------------------------------------------------------------------
-- Entscheidungen von Lucas zu PR #216
-- ---------------------------------------------------------------------------

/** Frage 2: Der monatliche Lauf löscht alten Spam und abgelehnte Anträge samt Protokoll. */
create or replace function tests.test_antraege_aufraeumen()
returns setof text language plpgsql as $f$
declare v_spam_alt uuid; v_spam_neu uuid; v_abg_alt uuid; v_abg_neu uuid; v_ang uuid;
begin
  v_spam_alt := tests.antrag_bestaetigt(tests.antrag_erwachsen('S1', 'spam-alt@example.com'));
  v_spam_neu := tests.antrag_bestaetigt(tests.antrag_erwachsen('S2', 'spam-neu@example.com'));
  v_abg_alt := tests.antrag_bestaetigt(tests.antrag_erwachsen('A1', 'abg-alt@example.com'));
  v_abg_neu := tests.antrag_bestaetigt(tests.antrag_erwachsen('A2', 'abg-neu@example.com'));
  v_ang := tests.antrag_bestaetigt(tests.antrag_erwachsen('T1', 'angenommen-alt@example.com'));

  update public.mitgliedsantraege set spam_am = now() - interval '31 days' where id = v_spam_alt;
  update public.mitgliedsantraege set spam_am = now() - interval '29 days' where id = v_spam_neu;
  update public.antragspersonen set stand = 'abgelehnt', entschieden_am = now() - interval '13 months'
   where antrag_id = v_abg_alt;
  update public.antragspersonen set stand = 'abgelehnt', entschieden_am = now() - interval '11 months'
   where antrag_id = v_abg_neu;
  update public.antragspersonen set stand = 'angenommen', entschieden_am = now() - interval '13 months'
   where antrag_id = v_ang;

  perform private.antraege_aufraeumen_lauf();

  return next is((select count(*)::integer from public.mitgliedsantraege where id in (v_spam_alt, v_abg_alt)), 0,
    'Spam nach 30 Tagen und abgelehnte Anträge nach 12 Monaten sind weg');
  return next is((select count(*)::integer from public.mitgliedsantraege where id in (v_spam_neu, v_abg_neu, v_ang)), 3,
    'Jüngere und angenommene bleiben');
  return next is((select count(*)::integer from public.protokoll
                   where zeile_id = v_abg_alt
                      or (tabelle = 'antragspersonen' and kennung ->> 'vorname' in ('S1', 'A1'))), 0,
    'samt ihrer Protokollzeilen');
  return next is((select count(*)::integer from public.einstellungen
                   where schluessel in ('antrag.spam_tage', 'antrag.abgelehnt_monate')), 2, 'Beides ist einstellbar');
  return next is((select count(*)::integer from public.einstellungen where schluessel = 'antrag.personen_hoechstens'), 0,
    'Eine Grenze für die Zahl der Personen gibt es nicht mehr');
  return next is((select count(*)::integer from cron.job where jobname = 'antraege-aufraeumen'), 1,
    'Der Lauf ist monatlich eingeplant');
end; $f$;

/** Frage 5: Der Antrag aus dem Konto löscht einen unbestätigten Formularantrag für dieselbe Person. */
create or replace function tests.test_antrag_aus_konto_geht_vor()
returns setof text language plpgsql as $f$
declare e record; v_person jsonb; v_form record; v_antrag uuid;
begin
  select * into e from tests.person('Ehemalig', null, true, false) limit 1;
  select tests.antrag_erwachsen(p.vorname, p.email::text)
         || jsonb_build_object('nachname', p.nachname, 'geburtsdatum', p.geburtsdatum)
    into v_person from public.personen p where p.id = e.person_id;
  select * into v_form from tests.antrag_einreichen(v_person) limit 1;

  perform tests.act_as(e.auth_id);
  v_antrag := public.antrag_aus_konto('{}');
  perform set_config('role', 'postgres', true);
  return next ok(v_antrag is not null, 'Der Antrag aus dem Konto geht durch');
  return next is((select count(*)::integer from public.mitgliedsantraege where id = v_form.antrag_id), 0,
    'Der unbestätigte Formularantrag ist weg');
end; $f$;

/** Frage 5: Ein bestätigter offener Formularantrag für dieselbe Person blockiert weiter. */
create or replace function tests.test_antrag_aus_konto_bestaetigter_blockiert()
returns setof text language plpgsql as $f$
declare e record; v_person jsonb;
begin
  select * into e from tests.person('Ehemalig', null, true, false) limit 1;
  select tests.antrag_erwachsen(p.vorname, p.email::text)
         || jsonb_build_object('nachname', p.nachname, 'geburtsdatum', p.geburtsdatum)
    into v_person from public.personen p where p.id = e.person_id;
  perform tests.antrag_bestaetigt(v_person);

  perform tests.act_as(e.auth_id);
  return next throws_ok($$ select public.antrag_aus_konto('{}') $$, '23514',
    'Es ist noch ein Antrag offen.', 'Ein bestätigter offener Antrag blockiert');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/23 test_onboarding_antrag_pflichtfelder: das Geschlecht ist Pflicht. */
create or replace function tests.test_antrag_geschlecht_pflicht()
returns setof text language plpgsql as $f$
begin
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$,
      tests.antrag_erwachsen('Anna', 'g1@example.com') - 'geschlecht'),
    '22023', 'Bitte noch angeben: Geschlecht.', 'Ohne Geschlecht wird der Antrag abgewiesen');
end; $f$;

/** alt/34 test_welle4_antrag_herkunft_aus_dem_kopf: die Herkunft kommt nur aus p_ip. */
create or replace function tests.test_antrag_herkunft_nur_aus_p_ip()
returns setof text language plpgsql as $f$
declare v record;
begin
  perform set_config('request.headers', '{"x-forwarded-for": "198.51.100.99"}', true);
  select * into v from tests.antrag_einreichen(tests.antrag_erwachsen('Anna', 'ip-a@example.com'),
    '203.0.113.50') limit 1;
  return next is((select ip_hash from public.mitgliedsantraege where id = v.antrag_id), private.ip_hash('203.0.113.50'),
    'Die Herkunft kommt aus p_ip, nicht aus dem Kopf');
  select * into v from tests.antrag_einreichen(tests.antrag_erwachsen('Berta', 'ip-b@example.com')) limit 1;
  return next is((select ip_hash from public.mitgliedsantraege where id = v.antrag_id), null, 'Ohne p_ip keine Herkunft');
  perform set_config('request.headers', null, true);
end; $f$;

/** alt/38 test_protokoll_antrag_nur_entscheidung: im Protokoll steht nur, was die Verwaltung entscheidet. */
create or replace function tests.test_antrag_protokoll_nur_entscheidung()
returns setof text language plpgsql as $f$
declare vs record; v_antrag uuid; v_zeile uuid; v_p public.protokoll;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Anna', 'prot@example.com'));
  v_zeile := tests.antragszeile(v_antrag);
  return next is((select count(*)::integer from public.protokoll
                   where tabelle in ('mitgliedsantraege', 'antragspersonen') and zeile_id in (v_antrag, v_zeile)), 0,
    'Einreichen und Bestätigen stehen nicht im Protokoll');

  perform tests.act_as(vs.auth_id);
  perform public.antragsperson_ablehnen(v_zeile, 'Kein Platz');
  perform set_config('role', 'postgres', true);
  select * into v_p from public.protokoll where tabelle = 'antragspersonen' and zeile_id = v_zeile;
  return next is(array[v_p.aenderung -> 'stand' ->> 'neu', v_p.gehandelt_von::text, v_p.kennung ->> 'vorname'],
    array['abgelehnt', vs.person_id::text, 'Anna'], 'Die Ablehnung steht darin, mit Urheber und Namen');
  return next is((select count(*)::integer from jsonb_object_keys(v_p.aenderung) k
                   where k not in ('stand', 'entschieden_am', 'entschieden_von', 'person_id', 'mitgliedschaft_id')), 0,
    'ohne Angaben aus dem Antrag (Adresse, Hinweis, Nachricht)');
end; $f$;

/** Volljährig ab dem 18. Geburtstag; am 29. Februar Geborene am 1. März (§ 188 Abs. 3 BGB). */
create or replace function tests.test_volljaehrig_am()
returns setof text language plpgsql as $f$
begin
  return next is(private.volljaehrig_am('2008-05-05', '2026-05-04'), false, 'Am Tag vor dem 18. Geburtstag minderjährig');
  return next is(private.volljaehrig_am('2008-05-05', '2026-05-05'), true, 'am 18. Geburtstag volljährig');
  return next is(private.volljaehrig_am('2008-02-29', '2026-02-28'), false, 'Am 29. Februar geboren: am 28. Februar noch minderjährig');
  return next is(private.volljaehrig_am('2008-02-29', '2026-03-01'), true, 'am 1. März volljährig');
  return next is(private.volljaehrig_am('2010-03-01', '2028-02-29'), false,
    'Am 1. März geboren: am 29. Februar des Schaltjahres noch minderjährig');
  return next is(private.volljaehrig_am('2010-03-01', '2028-03-01'), true, 'am 1. März volljährig');
  return next is(private.volljaehrig_am(null, '2026-03-01'), false, 'Ohne Geburtsdatum nicht volljährig');
end; $f$;

/** Council zu TCM-128: Name aus Leerraum, Akte ohne Geburtsdatum, minderjährige Dublette. */
create or replace function tests.test_antrag_minderjaehrig_grenzen()
returns setof text language plpgsql as $f$
declare vs record; k record; v_antrag uuid; z uuid; v_dublette uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  -- Alle Anträge gehen ein, bevor der Test als Vorstand handelt.
  select * into k from tests.person('Klein', null, true, false, (private.heute() - interval '12 years')::date) limit 1;
  v_dublette := tests.antragszeile(tests.antrag_bestaetigt(tests.antrag_erwachsen('Klein', 'klein-dublette@example.com')));

  return next throws_ok(format($$ select * from public.antrag_beginnen(%L) $$,
      jsonb_build_object('person', tests.antrag_kind('Tab'), 'kontakt_email', 'eltern-tab@example.com',
                         'erziehungsberechtigt', jsonb_build_object('name', E'\t\n', 'zustimmung', true))),
    '22023', 'Bitte den Namen einer erziehungsberechtigten Person angeben.',
    'Ein Name nur aus Tabulator und Zeilenumbruch zählt nicht');

  v_antrag := tests.antrag_bestaetigt(tests.antrag_kind('Leer'), 'eltern-leer@example.com');
  z := tests.antragszeile(v_antrag);
  return next throws_ok(format(
      $$ update public.antragspersonen set erziehungsberechtigt_name = E'\t' where id = %L $$, z),
    '23514', null, 'auch nicht in der Tabelle');

  -- Akte ohne Geburtsdatum: nicht als minderjährig markiert.
  v_antrag := tests.antrag_bestaetigt(tests.antrag_erwachsen('Ohne', 'ohne-geburt@example.com'));
  update public.antragspersonen set geburtsdatum = null where antrag_id = v_antrag;
  perform tests.act_as(vs.auth_id);
  return next is((public.antrag_akte(v_antrag) #>> '{person,minderjaehrig}')::boolean, false,
    'Ohne Geburtsdatum ist die Person in der Akte nicht minderjährig');
  perform set_config('role', 'postgres', true);

  -- Ein Erwachsenenantrag, verknüpft mit einer minderjährigen Person: ohne
  -- Zustimmung keine Annahme.
  perform tests.act_as(vs.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L, %L) $$, v_dublette,
      jsonb_build_object('person_id', k.person_id)),
    '23514', 'Diese Person ist minderjährig. Dem Antrag fehlt die Zustimmung einer erziehungsberechtigten Person.',
    'Eine minderjährige Person wird ohne Zustimmung nicht verknüpft');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/04 test_antrag_verraet_keine_bestehende_mail: gleicher Ausgang, Hinweis auf die Dublette. */
create or replace function tests.test_antrag_adresse_eines_mitglieds()
returns setof text language plpgsql as $f$
declare m record; v_anzahl integer; v_antrag uuid;
begin
  select * into m from tests.person('Schon') limit 1;
  update public.personen set email = 'schon-mitglied@example.com' where id = m.person_id;
  select count(*)::integer into v_anzahl
  from tests.antrag_einreichen(tests.antrag_erwachsen('Schon', 'schon-mitglied@example.com')) x
  where x.token is not null;
  return next is(v_anzahl, 1, 'Der Antrag geht ein wie mit jeder anderen Adresse');
  v_antrag := (select id from public.mitgliedsantraege where email = 'schon-mitglied@example.com');
  return next is((select moegliches_duplikat from public.antragspersonen where antrag_id = v_antrag), true,
    'Die Verwaltung sieht den Hinweis auf eine Dublette');
end; $f$;

/** alt/04 test_antrag_braucht_pflichtangaben. */
create or replace function tests.test_antrag_name_und_adresse()
returns setof text language plpgsql as $f$
begin
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$,
      tests.antrag_erwachsen('Anna', 'p1@example.com') || '{"vorname": "  "}'),
    '22023', 'Bitte Vor- und Nachnamen angeben.', 'Ein leerer Vorname');
  return next throws_ok(format($$ select * from tests.antrag_einreichen(%L) $$,
      tests.antrag_erwachsen('Anna', 'keine-mail')),
    '22023', 'Bitte eine gültige E-Mail-Adresse angeben.', 'Eine ungültige Adresse');
end; $f$;

/** alt/04 test_antraege_nur_fuer_admins: Mitglieder lesen keine Anträge. */
create or replace function tests.test_antraege_lesen()
returns setof text language plpgsql as $f$
declare m record; p record; vs record;
begin
  perform tests.antrag_bestaetigt(tests.antrag_erwachsen('Anna', 'lesen@example.com'));
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.mitgliedsantraege) + (select count(*)::integer from public.antragspersonen), 0,
    'Ein Mitglied liest keine Anträge');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(p.auth_id);
  return next is((select count(*)::integer from public.mitgliedsantraege) + (select count(*)::integer from public.antragspersonen), 0,
    'Der Platzwart auch nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next ok((select count(*) from public.antragspersonen where email = 'lesen@example.com') = 1, 'Der Vorstand schon');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Antrag sind eingespielt');
select * from extensions.finish();
