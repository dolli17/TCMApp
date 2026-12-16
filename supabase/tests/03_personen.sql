-- ===========================================================================
-- RPCs zu Personen und Rollen (Spezifikation Paket 1, Abschnitt 4)
--
-- Jede RPC: Normalfall, ein abgelehnter Fall der Regel, unangemeldet
-- abgewiesen, Fremde abgewiesen. Pflichtpunkte aus Abschnitt 6: 5
-- (person_aendern) und 8 (Kind ohne Anmeldung und E-Mail-Adresse).
--
-- Übernommen aus alt/04_mitglieder.sql (Anlegen, Ändern, Rollen, Zugänge),
-- alt/18_rollen.sql, alt/22_email_pflicht.sql (mit Zugang ist die E-Mail-
-- Adresse Pflicht) und alt/40_mein_zugang.sql (jetzt ich()).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Rechte an den RPCs, über alle hinweg
-- ---------------------------------------------------------------------------
create or replace function tests.test_rpcs_rechte()
returns setof text language plpgsql as $f$
declare v_liste text;
begin
  select string_agg(p.proname, ', ' order by p.proname) into v_liste
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('anon', p.oid, 'execute');
  -- Paket 2: Den Bestätigungslink aus der Antragsmail öffnen Besucher.
  -- Paket 3: Die Beitragsarten für das Formular liest jeder.
  return next is(v_liste, 'antrag_bestaetigen, antrag_bestaetigung_stand, antrag_optionen',
    'anon ruft nur die Bestätigung des Antrags und die Beitragsarten für das Formular auf');

  select string_agg(p.proname, ', ' order by p.proname) into v_liste
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('authenticated', p.oid, 'execute');
  -- Paket 4: Mandate (11_mandate.sql) und die übrigen RPCs zum Geld.
  return next is(v_liste,
    (select string_agg(n, ', ' order by n collate "C") from unnest(array[
      'antraege_uebersicht', 'antrag_akte', 'antrag_als_spam', 'antrag_aus_konto', 'antrag_bestaetigen',
      'antrag_bestaetigung_stand', 'antrag_optionen', 'antrag_zurueckziehen', 'antragsperson_ablehnen', 'antragsperson_annehmen',
      'beitraege_nachziehen_jetzt', 'beitraege_vorschau', 'beitragsart_aktiv_setzen', 'beitragsart_speichern', 'beitragsart_zuordnen',
      'beitragsarten_uebersicht', 'beitragsgemeinschaft_aufloesen', 'beitragsgemeinschaft_bilden', 'beitragspreis_setzen', 'beitragsstaffel_setzen',
      'beitragszuordnung_aendern', 'beitragszuordnung_entfernen', 'beitragszuordnungen', 'ich', 'kind_zugang_pausieren',
      'kind_zugang_vorbereiten', 'konto_loeschen', 'konto_loeschen_pruefen', 'konto_loeschen_verwaltung', 'kuendigen',
      'kuendigung_bestaetigen', 'kuendigung_zuruecknehmen', 'mein_beitrag', 'mein_onboarding', 'mein_profil',
      'meine_antraege', 'meine_merkmale', 'meine_zustimmungen', 'merkmal_entfernen', 'merkmal_entfernen_verwaltung',
      'merkmal_setzen', 'merkmal_setzen_verwaltung', 'merkmale_verwaltung', 'merkmalsart_loeschen', 'merkmalsart_speichern',
      'merkmalsoptionen_setzen', 'mitgliedschaft_aendern', 'mitgliedschaft_beenden', 'mitgliedschaft_ende_aufheben', 'notiz_anlegen',
      'notiz_loeschen', 'notizen', 'onboarding_abschliessen', 'onboarding_stammdaten_speichern', 'person_aendern',
      'person_aendern_verwaltung', 'person_akte', 'person_anlegen', 'person_sperren', 'personen_uebersicht',
      'pfand_erledigen', 'pfand_hinweise', 'rechtstext_aendern', 'rechtstext_anlegen', 'rechtstexte_zustimmen',
      'rolle_setzen', 'schluessel_setzen', 'vertretung_beenden', 'vertretung_setzen', 'verzeichnis',
      'zugang_protokollieren',
      -- Paket 4
      'mandat_entsperren', 'mandat_erfassen', 'mandat_erteilen', 'mandat_sperren', 'mandat_vorschau',
      'mandat_widerrufen', 'mein_mandat', 'zahlen_beenden', 'zahler_setzen',
      'forderung_anlegen', 'forderung_erlassen', 'forderung_stornieren', 'forderungen_erlassen',
      'zahlung_erfassen', 'zahlung_zuruecknehmen', 'zahlungen_erfassen',
      'naechster_einzugstag', 'einzug_vorschau', 'einzug_vorbereiten', 'lastschrift_verwerfen',
      'einzug_datei_daten', 'einzug_datei_vermerken', 'einzug_datei_verwerfen', 'einzug_eingereicht',
      'einzug_abbrechen', 'einzug_abgelehnt', 'rueckgabe_erfassen', 'rueckgabe_aufloesen',
      'monatslauf_jetzt', 'meine_forderungen', 'meine_lastschriften', 'forderungen_uebersicht', 'person_finanzen',
      'forderung_akte', 'einzuege_uebersicht', 'einzug', 'ohne_mandat', 'klaerungen',
      -- Paket 5
      'platz_speichern', 'platz_aktiv_setzen', 'plaetze_sortieren', 'belegungsart_speichern',
      'plaetze_aktiv', 'belegungsarten_aktiv',
      'buchung_anlegen', 'buchung_stornieren', 'buchung_austragen', 'buchung_mitspielen',
      'buchung_suche_setzen', 'buchung_mitspieler_setzen', 'mein_kontingent', 'meine_buchungen',
      'offene_spiele', 'tagesplan', 'buchungsregeln',
      'buchung_umsetzen', 'sperrung_anlegen', 'sperrung_aendern', 'sperrung_aufheben', 'serie_vorschau',
      'serie_anlegen', 'serie_aendern', 'serie_beenden', 'serientermin_absagen', 'serien_uebersicht',
      'plaetze_uebersicht',
      -- TCM-120: Buchungen in der Akte
      'person_belegungen',
      -- Paket 6
      'entnahme_buchen', 'entnahme_buchen_fuer', 'entnahme_stornieren', 'getraenkekarte',
      'meine_entnahmen', 'meine_getraenke_summe', 'entnahmen_zur_forderung',
      'getraenk_speichern', 'getraenk_aktiv_setzen', 'getraenke_sortieren', 'getraenkepreis_setzen',
      'getraenkepreis_entfernen', 'getraenke_uebersicht', 'getraenkepreis_verlauf', 'getraenkemonate',
      -- Paket 7
      'veranstaltungen_fuer_mich', 'mein_wartelistenplatz', 'veranstaltung_anmelden', 'anmeldung_aendern',
      'veranstaltung_abmelden', 'veranstaltung_speichern', 'veranstaltung_veroeffentlichen', 'veranstaltung_absagen',
      'veranstaltung_loeschen', 'veranstaltung_ankuendigen', 'veranstaltungen_uebersicht', 'veranstaltung_teilnehmer',
      'anmeldung_anlegen', 'anmeldung_setzen', 'anmeldung_abmelden',
      'arbeitseinsatz_bestaetigen', 'arbeitseinsatz_bestaetigung_zuruecknehmen', 'arbeitseinsatz_nachtragen',
      'arbeitseinsaetze', 'arbeitsstunden_eintragen', 'arbeitsstunden_loeschen', 'arbeitsdienst_regel_speichern',
      'arbeitsdienst_regel_entfernen', 'arbeitsdienst_uebersicht', 'arbeitsdienst_abrechnen',
      'mein_arbeitsdienst', 'meine_arbeitsstunden',
      -- Paket 8
      'kiosk_geraet_anlegen', 'kiosk_geraet_speichern', 'kiosk_geraet_aktiv_setzen', 'kiosk_geraete', 'theke_melden',
      'einstellungen_setzen', 'benachrichtigungsart_setzen', 'meine_benachrichtigungen', 'meine_ungelesenen',
      'benachrichtigungen_gelesen', 'push_geraet_anmelden', 'push_geraet_abmelden', 'push_geraet_aktiv',
      'ist_testadresse',
      -- Sammel 2 (Teil 21)
      'mitgliedschaft_anlegen', 'kinderzugang_pausieren', 'forderungen_summen', 'zugang_versand_gescheitert',
      'sperrungen_uebersicht', 'belegungsarten_uebersicht', 'arbeitsstunden_verwaltung',
      -- Schlusspaket (Teil 23)
      'personen_anzahl',
      -- Ideen & Fehler (TCM-100)
      'rueckmeldung_anlegen', 'ideen', 'idee_stimme_setzen', 'rueckmeldungen_uebersicht', 'rueckmeldung_entfernen'
    ]) n),
    'authenticated ruft genau die RPCs für Person und Verwaltung auf (Pakete 1 bis 8)');

  return next ok(
    has_function_privilege('service_role', 'public.anmeldung_verknuepfen(uuid, uuid)', 'execute')
    and has_function_privilege('service_role', 'public.person_fuer_anmeldung(uuid)', 'execute')
    and has_function_privilege('service_role', 'public.anmeldung_stand(uuid)', 'execute'),
    'Die RPCs für member-login ruft service_role auf');

  return next ok(
    has_function_privilege('service_role', 'public.antrag_beginnen(jsonb, text, text)', 'execute')
    and has_function_privilege('service_role', 'public.antrag_mail_freigeben(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.antrag_beginnen(jsonb, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.antrag_beginnen(jsonb, text, text)', 'execute'),
    'Die RPCs für die Edge Function mitgliedsantrag ruft nur service_role auf');
end; $f$;

-- ---------------------------------------------------------------------------
-- Regeln der Tabelle personen (aus alt/22_email_pflicht.sql, alt/01)
-- ---------------------------------------------------------------------------
create or replace function tests.test_personen_regeln()
returns setof text language plpgsql as $f$
declare v_login uuid := tests.anmeldung(); a record;
begin
  return next lives_ok(
    $q$insert into public.personen (vorname, nachname) values ('Kind', 'Ohne Alles')$q$,
    'Eine Person ohne Anmeldung und ohne E-Mail-Adresse geht');
  return next throws_ok(
    format($q$insert into public.personen (vorname, nachname, auth_user_id) values ('Mit', 'Login', %L)$q$, v_login),
    '23514', null, 'Mit Anmeldung ist die E-Mail-Adresse Pflicht');

  select * into a from tests.person() limit 1;
  return next throws_ok(
    format($q$update public.personen set email = null where id = %L$q$, a.person_id),
    '23514', null, 'Die Adresse einer Person mit Anmeldung lässt sich nicht entfernen');
  return next throws_ok(
    format($q$insert into public.personen (vorname, nachname, email)
              values ('Doppelt', 'Adresse', %L)$q$, (select email from public.personen where id = a.person_id)),
    '23505', null, 'Eine E-Mail-Adresse gehört zu genau einer Person');
  return next throws_ok(
    $q$insert into public.personen (vorname, nachname) values ('  ', 'Leer')$q$,
    '23514', null, 'Ein leerer Vorname wird abgewiesen');
  return next throws_ok(
    $q$insert into public.personen (vorname, nachname, geburtsdatum) values ('Zukunft', 'Kind', '2999-01-01')$q$,
    '23514', null, 'Ein Geburtsdatum in der Zukunft wird abgewiesen');

  -- Löscht Supabase Auth die Anmeldung, bleibt die Person ohne Anmeldung.
  delete from auth.users where id = a.auth_id;
  return next is((select auth_user_id from public.personen where id = a.person_id), null,
    'Gelöschte Anmeldung: die Person bleibt ohne');
end; $f$;

-- ---------------------------------------------------------------------------
-- ich() (ersetzt ich, mein_zugang, am_i_admin; aus alt/40_mein_zugang.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_ich_mitglied_und_vorstand()
returns setof text language plpgsql as $f$
declare v record; m record; v_ich jsonb;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  insert into public.rollen (person_id, rolle) values (v.person_id, 'platzwart');
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);

  return next is(v_ich -> 'person' ->> 'id', v.person_id::text, 'ich() nennt die handelnde Person');
  return next is(v_ich -> 'rollen', '["vorstand", "platzwart"]'::jsonb, 'ihre Rollen');
  return next ok((v_ich ->> 'volle_rechte')::boolean, 'volle Rechte');
  return next ok((v_ich ->> 'mitglied')::boolean and (v_ich ->> 'zugang')::boolean, 'Mitglied mit Zugang');
  return next ok(not (v_ich ->> 'onboarding_offen')::boolean, 'Onboarding abgeschlossen');
  return next is(v_ich -> 'personen',
    jsonb_build_array(jsonb_build_object(
      'id', v.person_id, 'vorname', 'Vorstand', 'nachname', (select nachname from public.personen where id = v.person_id),
      'minderjaehrig', false, 'mitglied', true, 'art', 'selbst', 'onboarding_offen', false)),
    'Die Liste enthält nur die Person selbst');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);
  return next ok(v_ich -> 'rollen' = '[]'::jsonb and not (v_ich ->> 'volle_rechte')::boolean,
    'Ein Mitglied ohne Rolle hat keine');
end; $f$;

create or replace function tests.test_ich_elternteil()
returns setof text language plpgsql as $f$
declare e record; k record; gross record; f record; v_ich jsonb; v_heute date := private.heute();
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into gross from tests.kind(e.person_id, true, ((v_heute - 1) - interval '18 years')::date) limit 1;
  select * into f from tests.person('Fremd') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);

  return next ok(not (v_ich ->> 'mitglied')::boolean, 'Der Elternteil ohne Mitgliedschaft ist kein Mitglied');
  return next is(
    (select jsonb_agg(jsonb_build_object('id', x ->> 'id', 'art', x ->> 'art', 'minderjaehrig', x -> 'minderjaehrig'))
       from jsonb_array_elements(v_ich -> 'personen') x),
    jsonb_build_array(
      jsonb_build_object('id', e.person_id, 'art', 'selbst', 'minderjaehrig', false),
      jsonb_build_object('id', k.person_id, 'art', 'vertretung', 'minderjaehrig', true),
      jsonb_build_object('id', gross.person_id, 'art', 'zahler', 'minderjaehrig', false)),
    'Liste für den Umschalter: selbst, das vertretene Kind, das volljährige Kind als Zahler');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(f.auth_id, k.person_id::text);
  return next throws_ok('select public.mein_profil()', '42501', null,
    'Ein Fremder kann nicht für das Kind handeln');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(f.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(jsonb_array_length(v_ich -> 'personen'), 1, 'und hat das Kind nicht in seiner Liste');
end; $f$;

create or replace function tests.test_ich_ohne_zugang()
returns setof text language plpgsql as $f$
declare g record; p record; l record; o record; v_ohne_person uuid := tests.anmeldung();
begin
  select * into g from tests.person('Gesperrt') limit 1;
  select * into p from tests.person('Pausiert') limit 1;
  select * into l from tests.person('Geloescht') limit 1;
  select * into o from tests.person('Neu') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  update public.personen set zugang_pausiert_am = now() where id = p.person_id;
  update public.personen set geloescht_am = now() where id = l.person_id;
  update public.personen set onboarding_abgeschlossen_am = null where id = o.person_id;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(g.auth_id);
  return next is(public.ich() - 'personen' - 'rollen' - 'theke' - 'person' - 'volle_rechte' - 'mitglied' - 'onboarding_offen',
    '{"zugang": false, "grund": "gesperrt"}'::jsonb, 'Gesperrt: kein Zugang, mit Grund');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(p.auth_id);
  return next is(public.ich() ->> 'grund', 'pausiert', 'Pausiert: kein Zugang, mit Grund');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(l.auth_id);
  return next is(public.ich() ->> 'grund', 'geloescht', 'Gelöscht: kein Zugang, mit Grund');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_ohne_person);
  return next is(public.ich() ->> 'grund', 'keine_person', 'Konto ohne Person: kein Zugang');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(o.auth_id);
  return next ok((public.ich() ->> 'zugang')::boolean and (public.ich() ->> 'onboarding_offen')::boolean
                 and not (public.ich() ->> 'mitglied')::boolean,
    'Onboarding offen: Zugang, Onboarding gemeldet, noch kein Mitglied');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select public.ich()', '42501', null, 'Ohne Anmeldung nicht aufrufbar');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
  return next throws_ok('select public.ich()', '42501', null, 'Auch nicht ohne Konto in der Datenbank');
end; $f$;

-- ---------------------------------------------------------------------------
-- mein_profil()
-- ---------------------------------------------------------------------------
create or replace function tests.test_mein_profil()
returns setof text language plpgsql as $f$
declare e record; k record; m record; f record; g record; v_profil jsonb;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into g from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  v_profil := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next is(v_profil ->> 'id', m.person_id::text, 'Das eigene Profil');
  return next is(v_profil -> 'mitgliedschaft' ->> 'nummer',
    (select nummer from public.mitgliedschaften where person_id = m.person_id), 'mit der laufenden Mitgliedschaft');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v_profil := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next is(v_profil ->> 'id', k.person_id::text, 'Mit Kopf: das Profil des Kindes');
  return next ok((v_profil ->> 'minderjaehrig')::boolean and not (v_profil ->> 'hat_zugang')::boolean,
    'minderjährig, ohne eigenen Zugang');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(f.auth_id, k.person_id::text);
  return next throws_ok('select public.mein_profil()', '42501', null, 'Ein Fremder bekommt es nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(g.auth_id);
  return next throws_ok('select public.mein_profil()', '42501', null, 'Gesperrt: kein Profil');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select public.mein_profil()', '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 5: person_aendern
-- ---------------------------------------------------------------------------
create or replace function tests.test_person_aendern()
returns setof text language plpgsql as $f$
declare e record; k record; a record; f record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into a from tests.person('Erwachsen') limit 1;
  select * into f from tests.person('Fremd') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next lives_ok(
    $q$select public.person_aendern('{"ort": " Neustadt ", "lk": "LK12.3", "titel": "",
         "notfall_name": "Erika Muster", "notfall_telefon": "0170 1", "staatsangehoerigkeit": "de",
         "geschlecht": "divers"}'::jsonb)$q$,
    'Ein Erwachsener ändert sich selbst');
  perform set_config('role', 'postgres', true);
  return next is(
    (select row(ort, lk, titel, notfall_name, staatsangehoerigkeit, geschlecht::text)::text
       from public.personen where id = a.person_id),
    row('Neustadt', 'LK12.3', null::text, 'Erika Muster', 'DE', 'divers')::text,
    'Getrimmt, leer wird null, Staatsangehörigkeit groß');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next lives_ok($q$select public.person_aendern('{"mobil": "0170 2"}'::jsonb)$q$,
    'Der Elternteil ändert sein Kind');
  perform set_config('role', 'postgres', true);
  return next is((select mobil from public.personen where id = k.person_id), '0170 2', 'beim Kind');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  return next throws_ok($q$select public.person_aendern('{"mobil": "0170 3"}'::jsonb)$q$,
    '42501', null, 'Das Kind ändert sich nicht selbst');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(f.auth_id, k.person_id::text);
  return next throws_ok($q$select public.person_aendern('{"mobil": "0170 4"}'::jsonb)$q$,
    '42501', null, 'Ein Fremder wird abgewiesen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok($q$select public.person_aendern('{"quatsch": "x"}'::jsonb)$q$,
    '22023', null, 'Ein unbekannter Schlüssel wird abgewiesen');
  return next throws_ok($q$select public.person_aendern('{"email": "neu@example.com"}'::jsonb)$q$,
    '22023', null, 'Die E-Mail-Adresse geht über Supabase Auth, nicht hier');
  return next throws_ok(format($q$select public.person_aendern('{"auth_user_id": "%s"}'::jsonb)$q$, f.auth_id),
    '22023', null, 'Die Anmeldung auch nicht');
  return next throws_ok($q$select public.person_aendern('{"gesperrt_am": null}'::jsonb)$q$,
    '22023', null, 'Technische Spalten auch nicht');
  return next throws_ok($q$select public.person_aendern('{"vorname": "  "}'::jsonb)$q$,
    '22023', null, 'Der Vorname darf nicht leer werden');
  return next throws_ok($q$select public.person_aendern('{"notfall_name": null}'::jsonb)$q$,
    '22023', 'Zur Notfallnummer gehört auch ein Name.', 'Notfallnummer ohne Namen');
  return next throws_ok($q$select public.person_aendern('{"geburtsdatum": "2999-01-01"}'::jsonb)$q$,
    '22023', 'Das Geburtsdatum liegt in der Zukunft.', 'Geburtsdatum in der Zukunft');
  return next throws_ok($q$select public.person_aendern('{"geburtsdatum": "31.12.1980"}'::jsonb)$q$,
    '22023', null, 'Ein Datum im falschen Format');
  return next throws_ok($q$select public.person_aendern('{"geschlecht": "female"}'::jsonb)$q$,
    '22023', null, 'Ein unbekannter Wert der Aufzählung');
  return next throws_ok($q$select public.person_aendern('{"plz": 77777}'::jsonb)$q$,
    '22023', null, 'Werte sind Text');
  return next throws_ok($q$select public.person_aendern('[]'::jsonb)$q$,
    '22023', null, 'Ohne Objekt keine Änderung');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok($q$select public.person_aendern('{"ort": "x"}'::jsonb)$q$,
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_person_aendern_geburtsdatum_meldet()
returns setof text language plpgsql as $f$
declare e record; k record; v record; a record; m record; aus record; v_eintrag record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, false, '2014-06-01') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into aus from tests.person('Ehemalig', 'vorstand', true, false) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.person_aendern('{"geburtsdatum": "2014-07-01"}'::jsonb);
  perform set_config('role', 'postgres', true);

  select * into v_eintrag from public.protokoll
   where betrifft_id = k.person_id and ereignis = 'geburtsdatum_geaendert';
  return next is(v_eintrag.aktion, 'ereignis', 'Das Geburtsdatum steht als Ereignis im Protokoll');
  return next is(v_eintrag.gehandelt_von, e.person_id, 'mit dem Elternteil als Urheber');
  return next is(v_eintrag.aenderung, '{"geburtsdatum": {"alt": "2014-06-01", "neu": "2014-07-01"}}'::jsonb,
    'mit altem und neuem Wert');

  return next is(
    (select array_agg(empfaenger_id order by empfaenger_id) from public.benachrichtigungen
      where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id
        and empfaenger_id in (v.person_id, a.person_id, m.person_id, aus.person_id, e.person_id)),
    (select array_agg(x order by x) from unnest(array[v.person_id, a.person_id]) x),
    'Alle mit vollen Rechten bekommen eine Nachricht, nicht Mitglieder, Ausgeschiedene oder der Elternteil');
  return next is(
    (select count(*)::integer from public.benachrichtigungen
      where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id),
    private.aktive_admins_ohne(null),
    'genau eine je Person, die volle Rechte ausüben kann, auch die aus dem Seed');
  return next is((select gueltig_bis from public.vertretungen where vertretene_id = k.person_id),
    '2032-07-01'::date, 'Die Vertretung folgt dem neuen Geburtsdatum');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.person_aendern('{"ort": "Neustadt"}'::jsonb);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll
                   where betrifft_id = k.person_id and ereignis = 'geburtsdatum_geaendert'), 1,
    'Andere Änderungen melden nichts');
end; $f$;

create or replace function tests.test_geburtsdatum_meldung_empfaenger()
returns setof text language plpgsql as $f$
declare
  v record; a record; p record; o record; g record; k record; v_vorher integer;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into p from tests.person('Pausiert', 'vorstand') limit 1;
  update public.personen set zugang_pausiert_am = now() where id = p.person_id;
  select * into o from tests.person('Ohnelogin', 'app_admin', false) limit 1;
  select * into g from tests.person('Gesperrt', 'vorstand') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  select * into k from tests.person('Betroffen', null, false) limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  perform public.person_aendern_verwaltung(k.person_id, '{"geburtsdatum": "1980-03-03"}'::jsonb);
  perform set_config('role', 'postgres', true);

  return next ok(exists (select 1 from public.benachrichtigungen
                          where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id
                            and empfaenger_id = a.person_id),
    'Die anderen mit vollen Rechten bekommen die Nachricht');
  return next is(
    (select array_agg(empfaenger_id) from public.benachrichtigungen
      where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id
        and empfaenger_id in (v.person_id, p.person_id, o.person_id, g.person_id)),
    null,
    'nicht der Ändernde, nicht Pausierte, nicht ohne Anmeldung, nicht Gesperrte');

  -- Ohne Empfänger entsteht der Eintrag im Protokoll trotzdem.
  delete from public.rollen where person_id <> v.person_id;
  select count(*)::integer into v_vorher from public.benachrichtigungen
   where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id;
  perform tests.act_as(v.auth_id);
  perform public.person_aendern_verwaltung(k.person_id, '{"geburtsdatum": "1981-03-03"}'::jsonb);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'geburtsdatum_geaendert' and betrifft_id = k.person_id), v_vorher,
    'Ist der Ändernde der Einzige, geht keine weitere Nachricht raus');
  return next is((select count(*)::integer from public.protokoll
                   where betrifft_id = k.person_id and ereignis = 'geburtsdatum_geaendert'), 2,
    'der Eintrag im Protokoll entsteht trotzdem');
end; $f$;

-- ---------------------------------------------------------------------------
-- verzeichnis() und Pflichtpunkt 8
-- ---------------------------------------------------------------------------
create or replace function tests.test_kind_ohne_zugang_im_verzeichnis()
returns setof text language plpgsql as $f$
declare a record; m record; v_kind uuid;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  v_kind := public.person_anlegen('{"vorname": "Zora", "nachname": "Ohnezugang", "geburtsdatum": "2017-02-02"}'::jsonb,
                                  '{"beginn": "2024-04-01"}'::jsonb);
  perform set_config('role', 'postgres', true);

  return next is((select row(auth_user_id, email)::text from public.personen where id = v_kind),
    row(null::uuid, null::text)::text, 'Ein Kind ohne Anmeldung und ohne E-Mail-Adresse lässt sich anlegen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next ok(exists (select 1 from public.verzeichnis('ohnezug') where id = v_kind),
    'und erscheint im Verzeichnis');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_verzeichnis()
returns setof text language plpgsql as $f$
declare m record; e record; k record; aus record; n record; f record; v_heute date := private.heute();
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into aus from tests.person('Ausgetreten', null, true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (aus.person_id, 'VZ-1', v_heute - 400, v_heute - 1);
  select * into n from tests.person('Neu') limit 1;
  update public.personen set onboarding_abgeschlossen_am = null where id = n.person_id;
  select * into f from tests.person('Fremd') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next ok(exists (select 1 from public.verzeichnis() where id = k.person_id),
    'Ein Mitglied findet das Kind');
  return next ok(not exists (select 1 from public.verzeichnis() where id in (e.person_id, aus.person_id)),
    'aber weder den Elternteil ohne Mitgliedschaft noch Ausgetretene');
  return next is((select array_agg(id) from public.verzeichnis(
                    (select nachname from public.personen where id = m.person_id))),
    array[m.person_id], 'Die Suche filtert nach dem Namen');
  return next ok(exists (select 1 from public.verzeichnis() where id = n.person_id),
    'Wer eine laufende Mitgliedschaft hat, steht darin, auch mit offenem Onboarding');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next throws_ok('select * from public.verzeichnis()', '42501', null,
    'Der Elternteil ohne Mitgliedschaft bekommt es nicht für sich');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next lives_ok('select * from public.verzeichnis()', 'aber für sein Kind, das Mitglied ist');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(n.auth_id);
  return next throws_ok('select * from public.verzeichnis()', '42501', null,
    'Mit offenem Onboarding nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, k.person_id::text);
  return next throws_ok('select * from public.verzeichnis()', '42501', null,
    'Ein Fremder mit dem Kopf des Kindes wird abgewiesen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select * from public.verzeichnis()', '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_verzeichnis_ohne_gesperrte_und_geloeschte()
returns setof text language plpgsql as $f$
declare m record; g record; l record; a record;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into g from tests.person('Gesperrt') limit 1;
  select * into l from tests.person('Geloescht') limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  update public.personen set gesperrt_am = now(), gesperrt_von = a.person_id where id = g.person_id;
  update public.personen set geloescht_am = now() where id = l.person_id;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next ok(not exists (select 1 from public.verzeichnis() where id = g.person_id),
    'Gesperrte stehen nicht im Verzeichnis, auch mit laufender Mitgliedschaft');
  return next ok(not exists (select 1 from public.verzeichnis() where id = l.person_id),
    'Gelöschte auch nicht');
  return next ok(exists (select 1 from public.verzeichnis() where id = m.person_id),
    'Alle anderen Mitglieder schon');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next ok(exists (select 1 from public.personen_uebersicht('gesperrt') where id = g.person_id),
    'Die Verwaltung findet Gesperrte weiter über personen_uebersicht');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_volle_rechte_nur_mit_laufender_mitgliedschaft()
returns setof text language plpgsql as $f$
declare a record; aus record; v_heute date := private.heute();
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into aus from tests.person('Ehemalig', 'vorstand', true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (aus.person_id, 'VR-1', v_heute - 400, v_heute - 1);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next is((select row(volle_rechte, rollen::text[])::text from public.personen_uebersicht('alle') where id = aus.person_id),
    row(false, array['vorstand'])::text,
    'Übersicht: Ein ausgetretener Vorstand behält die Rolle, aber keine vollen Rechte');
  return next is((select volle_rechte from public.personen_uebersicht('alle') where id = a.person_id), true,
    'Übersicht: ein App Admin mit laufender Mitgliedschaft hat sie');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'service_role', true);
  return next is((select volle_rechte from public.anmeldung_stand(aus.person_id)), false,
    'anmeldung_stand: ausgetretener Vorstand ohne volle Rechte');
  return next is((select volle_rechte from public.anmeldung_stand(a.person_id)), true,
    'anmeldung_stand: App Admin mit laufender Mitgliedschaft mit vollen Rechten');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: personen_uebersicht
-- ---------------------------------------------------------------------------
create or replace function tests.test_personen_uebersicht()
returns setof text language plpgsql as $f$
declare
  a record; m record; e record; aus record; g record; p record; v record;
  v_heute date := private.heute();
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into aus from tests.person('Ausgetreten', null, true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (aus.person_id, 'PU-1', v_heute - 400, v_heute - 1);
  select * into g from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next ok(exists (select 1 from public.personen_uebersicht('mitglieder') where id = m.person_id and stand = 'mitglied')
                 and not exists (select 1 from public.personen_uebersicht('mitglieder') where id in (e.person_id, aus.person_id)),
    'Filter mitglieder');
  return next ok(exists (select 1 from public.personen_uebersicht('ausgetreten') where id = aus.person_id)
                 and not exists (select 1 from public.personen_uebersicht('ausgetreten') where id = m.person_id),
    'Filter ausgetreten');
  return next is((select stand from public.personen_uebersicht('ohne_mitgliedschaft') where id = e.person_id),
    'ohne_mitgliedschaft', 'Filter ohne_mitgliedschaft');
  return next is((select array_agg(id) from public.personen_uebersicht('gesperrt') where id in (g.person_id, m.person_id)),
    array[g.person_id], 'Filter gesperrt');
  return next is((select count(*)::integer from public.personen_uebersicht('alle')
                   where id in (a.person_id, m.person_id, e.person_id, aus.person_id, g.person_id)), 5,
    'Filter alle');
  return next is((select row(rollen::text[], volle_rechte)::text from public.personen_uebersicht('alle') where id = v.person_id),
    row(array['vorstand'], true)::text, 'Rollen und volle Rechte des Vorstands');
  return next is((select row(rollen::text[], volle_rechte)::text from public.personen_uebersicht('alle') where id = p.person_id),
    row(array['platzwart'], false)::text, 'Der Platzwart hat keine vollen Rechte');
  return next is((select array_agg(id) from public.personen_uebersicht('alle',
                    (select nachname from public.personen where id = m.person_id))),
    array[m.person_id], 'Suche nach dem Namen');
  return next is((select count(*)::integer from public.personen_uebersicht('alle', null, 1)), 1, 'Begrenzung');
  return next throws_ok($q$select * from public.personen_uebersicht('aktiv')$q$, '22023', null,
    'Ein unbekannter Filter wird abgewiesen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok('select * from public.personen_uebersicht()', '42501', null, 'Ein Mitglied wird abgewiesen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(p.auth_id);
  return next throws_ok('select * from public.personen_uebersicht()', '42501', null, 'der Platzwart auch');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select * from public.personen_uebersicht()', '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: person_akte
-- ---------------------------------------------------------------------------
create or replace function tests.test_person_akte()
returns setof text language plpgsql as $f$
declare a record; e record; k record; v_akte jsonb;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into e from tests.person('Elternteil', 'platzwart', true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  update public.mitgliedschaften set notizen = 'Notiz' where person_id = k.person_id;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  v_akte := public.person_akte(k.person_id);
  return next is(v_akte -> 'person' ->> 'id', k.person_id::text, 'Die Akte nennt die Person');
  return next is(v_akte -> 'mitgliedschaften' -> 0 ->> 'notizen', 'Notiz', 'mit Mitgliedschaften samt Notizen');
  return next is(v_akte -> 'vertretungen' -> 0 ->> 'vertreter_id', e.person_id::text, 'und Vertretungen');
  return next is(public.person_akte(e.person_id) -> 'rollen' -> 0 ->> 'rolle', 'platzwart', 'und Rollen');
  return next throws_ok(format('select public.person_akte(%L)', gen_random_uuid()), 'P0002', null,
    'Eine unbekannte Person');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next throws_ok(format('select public.person_akte(%L)', k.person_id), '42501', null,
    'Auch der Elternteil bekommt keine Akte');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select public.person_akte(%L)', k.person_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: person_anlegen (aus alt/04_mitglieder.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_person_anlegen()
returns setof text language plpgsql as $f$
declare a record; m record; v_a uuid; v_b uuid; v_c uuid;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  v_a := public.person_anlegen(
    '{"vorname": "Max", "nachname": "Muster", "email": " Max.Muster@Example.com ",
      "geburtsdatum": "1990-05-17", "geschlecht": "maennlich", "anrede": "herr"}'::jsonb, '{}'::jsonb);
  v_b := public.person_anlegen('{"vorname": "Bea", "nachname": "Zweite"}'::jsonb, '{"nummer": "A-77"}'::jsonb);
  v_c := public.person_anlegen('{"vorname": "Ohne", "nachname": "Mitgliedschaft"}'::jsonb);
  perform set_config('role', 'postgres', true);

  return next is((select email::text from public.personen where id = v_a), 'max.muster@example.com',
    'Die Adresse wird bereinigt abgelegt');
  return next is((select beginn from public.mitgliedschaften where person_id = v_a), private.heute(),
    'Die Mitgliedschaft beginnt ohne Angabe heute');
  return next ok((select nummer ~ '^[0-9]+$' from public.mitgliedschaften where person_id = v_a),
    'und bekommt die nächste freie Nummer');
  return next is((select nummer from public.mitgliedschaften where person_id = v_b), 'A-77',
    'Eine vorgegebene Nummer wird übernommen');
  return next is((select count(*)::integer from public.mitgliedschaften where person_id = v_c), 0,
    'Ohne Angabe keine Mitgliedschaft');
  return next is((select count(*)::integer from public.rollen where person_id = v_a), 0,
    'Eine neue Person hat keine Rolle');
  return next ok((select onboarding_abgeschlossen_am is null from public.personen where id = v_a),
    'und durchläuft das Onboarding');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok($q$select public.person_anlegen('{"vorname": "  ", "nachname": "Leer"}'::jsonb)$q$,
    '22023', null, 'Ein leerer Vorname wird abgewiesen');
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B", "status": "active"}'::jsonb)$q$,
    '22023', null, 'Ein unbekanntes Feld wird abgewiesen');
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B"}'::jsonb, '{"ende": "2030-01-01"}'::jsonb)$q$,
    '22023', null, 'Ein unbekanntes Feld der Mitgliedschaft auch');
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B", "email": "max.muster@example.com"}'::jsonb)$q$,
    '23505', 'Diese E-Mail-Adresse ist schon vergeben.', 'Eine vergebene Adresse');
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B"}'::jsonb, '{"nummer": "A-77"}'::jsonb)$q$,
    '23505', null, 'Eine vergebene Nummer');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B"}'::jsonb)$q$,
    '42501', null, 'Ein Mitglied legt niemanden an');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($q$select public.person_anlegen('{"vorname": "A", "nachname": "B"}'::jsonb)$q$,
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_mitgliedsnummer_ist_eindeutig()
returns setof text language plpgsql as $f$
declare a record; v_a uuid; v_b uuid;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  v_a := public.person_anlegen('{"vorname": "Anna", "nachname": "Erste"}'::jsonb, '{}'::jsonb);
  v_b := public.person_anlegen('{"vorname": "Bert", "nachname": "Zweiter"}'::jsonb, '{}'::jsonb);
  perform set_config('role', 'postgres', true);

  return next isnt((select nummer from public.mitgliedschaften where person_id = v_a),
                   (select nummer from public.mitgliedschaften where person_id = v_b),
    'Zwei Anlagen hintereinander bekommen verschiedene Nummern');
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: person_aendern_verwaltung (aus alt/04 und alt/22)
-- ---------------------------------------------------------------------------
create or replace function tests.test_person_aendern_verwaltung()
returns setof text language plpgsql as $f$
declare a record; b record; k record; m record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into b from tests.person() limit 1;
  select * into k from tests.person('Kind', null, false) limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next lives_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"email": "Neu.Adresse@Example.com", "lk": "LK14.2"}'::jsonb)$q$,
           b.person_id),
    'Volle Rechte ändern auch die E-Mail-Adresse');
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"email": ""}'::jsonb)$q$, b.person_id),
    '22023', 'Wer einen Zugang hat, braucht eine E-Mail-Adresse.', 'Mit Zugang lässt sie sich nicht leeren');
  return next lives_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"email": "kind@example.com"}'::jsonb)$q$, k.person_id),
    'Ein Kind ohne Zugang bekommt eine Adresse');
  return next lives_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"email": null}'::jsonb)$q$, k.person_id),
    'und verliert sie wieder');
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"auth_user_id": null}'::jsonb)$q$, b.person_id),
    '22023', null, 'Die Anmeldung ist kein Feld der Verwaltung');
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"ort": "x"}'::jsonb)$q$, gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Person');
  perform set_config('role', 'postgres', true);

  return next is((select row(email::text, lk)::text from public.personen where id = b.person_id),
    row('neu.adresse@example.com', 'LK14.2')::text, 'Die Werte stehen danach in der Tabelle');
  return next is((select email from public.personen where id = k.person_id), null,
    'Ein leer geräumtes Feld wird null');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"ort": "Woanders"}'::jsonb)$q$, b.person_id),
    '42501', null, 'Ein Mitglied ändert keine fremde Person');
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"ort": "Woanders"}'::jsonb)$q$, m.person_id),
    '42501', null, 'auch sich selbst nicht über die Verwaltung');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(
    format($q$select public.person_aendern_verwaltung(%L, '{"ort": "Woanders"}'::jsonb)$q$, b.person_id),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: person_sperren (aus alt/04, Zugänge)
-- ---------------------------------------------------------------------------
create or replace function tests.test_person_sperren()
returns setof text language plpgsql as $f$
declare a record; b record; m record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into b from tests.person() limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.person_sperren(b.person_id, true);
  perform set_config('role', 'postgres', true);
  return next is((select gesperrt_von from public.personen where id = b.person_id), a.person_id,
    'Die Sperre hält fest, wer gesperrt hat');
  perform set_config('role', 'postgres', true);
  perform tests.als(b.auth_id);
  return next is(private.handelnde_person(), null, 'Gesperrt: die Person handelt nicht mehr');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.person_sperren(b.person_id, false);
  perform set_config('role', 'postgres', true);
  return next is((select row(gesperrt_am, gesperrt_von)::text from public.personen where id = b.person_id),
    row(null::timestamptz, null::uuid)::text, 'Entsperrt');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.person_sperren(%L, true)', a.person_id),
    '23514', null, 'Niemand sperrt sich selbst');
  return next throws_ok(format('select public.person_sperren(%L, true)', gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Person');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format('select public.person_sperren(%L, true)', b.person_id),
    '42501', null, 'Ein Mitglied sperrt niemanden');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select public.person_sperren(%L, true)', b.person_id),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: mitgliedschaft_aendern (aus alt/36, update_membership)
-- ---------------------------------------------------------------------------
create or replace function tests.test_mitgliedschaft_aendern()
returns setof text language plpgsql as $f$
declare a record; b record; m record; v_ms uuid; v_alt uuid; v_heute date := private.heute();
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into b from tests.person() limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select id into v_ms from public.mitgliedschaften where person_id = b.person_id;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (b.person_id, 'MA-ALT', v_heute - 1000, v_heute - 500) returning id into v_alt;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next lives_ok(
    format($q$select public.mitgliedschaft_aendern(%L,
      '{"nummer": " 4711 ", "spielrecht": "zweitverein", "spielrecht_seit": "2020-01-01", "notizen": "Notiz"}'::jsonb)$q$, v_ms),
    'Volle Rechte ändern Nummer, Spielrecht und Notizen');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"ende": "2030-01-01"}'::jsonb)$q$, v_ms),
    '22023', null, 'Das Ende ist kein Feld dieser RPC');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"beginn": "%s"}'::jsonb)$q$, v_ms, v_heute - 600),
    '23514', null, 'Ein Beginn, der in die alte Mitgliedschaft fällt, wird abgewiesen');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"beginn": "%s"}'::jsonb)$q$, v_alt, v_heute - 400),
    '23514', 'Der Beginn liegt nach dem Ende.', 'Beginn nach dem Ende');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"nummer": "MA-ALT"}'::jsonb)$q$, v_ms),
    '23505', null, 'Eine vergebene Nummer');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"nummer": ""}'::jsonb)$q$, v_ms),
    '22023', null, 'Die Nummer ist Pflicht');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"nummer": "1"}'::jsonb)$q$, gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Mitgliedschaft');
  perform set_config('role', 'postgres', true);

  return next is((select row(nummer, spielrecht::text, notizen)::text from public.mitgliedschaften where id = v_ms),
    row('4711', 'zweitverein', 'Notiz')::text, 'Die Werte stehen danach in der Tabelle');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"nummer": "1"}'::jsonb)$q$,
           (select id from public.mitgliedschaften where person_id = m.person_id)),
    '42501', null, 'Ein Mitglied ändert auch seine eigene Mitgliedschaft nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"nummer": "1"}'::jsonb)$q$, v_ms),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung: rolle_setzen (aus alt/04_mitglieder.sql und alt/18_rollen.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_rolle_setzen()
returns setof text language plpgsql as $f$
declare v record; x record; p record; m record; v_ohne uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into x from tests.person('Fremd') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select person_id into v_ohne from tests.person('Ohne', null, false) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'platzwart', true)$q$, x.person_id),
    'Der Vorstand vergibt Rollen');
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'platzwart', true)$q$, x.person_id),
    'Ein zweites Mal ändert nichts');
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'vorstand', true)$q$, v_ohne),
    '23514', null, 'Ohne Zugang wird niemand Vorstand');
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'platzwart', true)$q$, v_ohne),
    'Platzwart geht auch ohne Zugang');
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'platzwart', true)$q$, gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Person');
  perform set_config('role', 'postgres', true);

  return next is((select erteilt_von from public.rollen where person_id = x.person_id), v.person_id,
    'Die Rolle hält fest, wer sie erteilt hat');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(p.auth_id);
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'platzwart', true)$q$, m.person_id),
    '42501', null, 'Der Platzwart vergibt keine Rollen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'app_admin', true)$q$, m.person_id),
    '42501', null, 'Ein Mitglied gibt sich keine Rolle');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'app_admin', true)$q$, m.person_id),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rolle_letzte_person_mit_vollen_rechten()
returns setof text language plpgsql as $f$
declare v record; a record; aus record; v_heute date := private.heute();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  -- Ein ausgeschiedener Vorstand zählt nicht: Er kann die Rechte nicht ausüben.
  select * into aus from tests.person('Ehemalig', 'vorstand', true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (aus.person_id, 'LV-1', v_heute - 400, v_heute - 1);
  delete from public.rollen
   where rolle in ('vorstand', 'app_admin') and person_id not in (v.person_id, a.person_id, aus.person_id);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'app_admin', false)$q$, a.person_id),
    'Der App Admin darf gehen, solange ein Vorstand bleibt');
  return next throws_ok(format($q$select public.rolle_setzen(%L, 'vorstand', false)$q$, v.person_id),
    '23514', null, 'Der letzte Vorstand bleibt, auch wenn ein Ausgeschiedener die Rolle noch trägt');

  perform set_config('role', 'postgres', true);
  insert into public.rollen (person_id, rolle) values (v.person_id, 'app_admin');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'vorstand', false)$q$, v.person_id),
    'Wer Vorstand und App Admin ist, gibt eine der Rollen ab');
  return next lives_ok(format($q$select public.rolle_setzen(%L, 'vorstand', false)$q$, aus.person_id),
    'Dem Ausgeschiedenen lässt sich die Rolle nehmen');
  perform set_config('role', 'postgres', true);

  return next is(private.aktive_admins_ohne(null), 1, 'aktive_admins_ohne zählt nur, wer die Rechte ausüben kann');
end; $f$;

create or replace function tests.test_mitgliedschaft_letzte_person_mit_vollen_rechten()
returns setof text language plpgsql as $f$
declare v record; a record; v_ms uuid; v_heute date := private.heute();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  delete from public.rollen
   where rolle in ('vorstand', 'app_admin') and person_id not in (v.person_id, a.person_id);
  select id into v_ms from public.mitgliedschaften where person_id = v.person_id;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next lives_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"beginn": "%s"}'::jsonb)$q$,
           (select id from public.mitgliedschaften where person_id = a.person_id), v_heute + 30),
    'Solange ein anderer volle Rechte behält, lässt sich ein Beginn in die Zukunft legen');
  return next throws_ok(
    format($q$select public.mitgliedschaft_aendern(%L, '{"beginn": "%s"}'::jsonb)$q$, v_ms, v_heute + 30),
    '23514', null, 'Die letzte Person mit vollen Rechten verliert ihre laufende Mitgliedschaft nicht');
  perform set_config('role', 'postgres', true);
  return next is(private.aktive_admins_ohne(null), 1, 'Der Vorstand behält seine Rechte');
end; $f$;

-- ---------------------------------------------------------------------------
-- member-login: anmeldung_verknuepfen, person_fuer_anmeldung, anmeldung_stand
--
-- Die Edge Function ruft mit dem Service-Schlüssel, ohne angemeldete Person.
-- Als Eigentümer ohne Anmeldung ist das derselbe Weg.
-- ---------------------------------------------------------------------------
create or replace function tests.test_anmeldung_verknuepfen()
returns setof text language plpgsql as $f$
declare
  k record; b record; a record; v_ohne uuid;
  v_login uuid := tests.anmeldung('kind.eigen@example.com');
  v_fremd uuid := tests.anmeldung('jemand.anders@example.com');
begin
  select * into k from tests.person('Kind', null, false) limit 1;
  select * into b from tests.person() limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;

  perform set_config('role', 'service_role', true);
  perform public.anmeldung_verknuepfen(k.person_id, v_login);
  perform set_config('role', 'postgres', true);

  return next is((select row(auth_user_id, email::text)::text from public.personen where id = k.person_id),
    row(v_login, 'kind.eigen@example.com')::text,
    'Die Anmeldung ist verknüpft, die Adresse kommt aus der Anmeldung');
  return next isnt((select eingeladen_am from public.personen where id = k.person_id), null,
    'Der Zeitpunkt der Einladung steht fest');
  perform set_config('role', 'service_role', true);
  return next lives_ok(format('select public.anmeldung_verknuepfen(%L, %L)', k.person_id, v_login),
    'Dieselbe Verknüpfung noch einmal schadet nicht');

  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', b.person_id, v_login),
    '23514', null, 'Eine Anmeldung gehört genau einer Person');
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', b.person_id, v_fremd),
    '23514', null, 'Und eine Person hat genau eine Anmeldung');
  perform set_config('role', 'postgres', true);
  select person_id into v_ohne from tests.person('Ohne', null, false) limit 1;
  update public.personen set email = 'andere.adresse@example.com' where id = v_ohne;
  perform set_config('role', 'service_role', true);
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', v_ohne, v_fremd),
    '22023', null, 'Anmeldung und Person gehören zur selben Adresse');
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', v_ohne, gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Anmeldung');
  perform set_config('role', 'postgres', true);

  perform tests.als(a.auth_id);
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', k.person_id, v_fremd),
    '42501', null, 'Mit angemeldetem Konto abgewiesen, auch für volle Rechte');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', k.person_id, v_fremd),
    '42501', null, 'authenticated hat kein Recht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', k.person_id, v_fremd),
    '42501', null, 'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_person_fuer_anmeldung_und_stand()
returns setof text language plpgsql as $f$
declare b record; k record; a record;
begin
  select * into b from tests.person('Vorstand', 'vorstand') limit 1;
  select * into k from tests.person('Kind', null, false) limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;

  perform set_config('role', 'service_role', true);
  return next is((select row(auth_user_id, gesperrt, geloescht)::text from public.person_fuer_anmeldung(b.person_id)),
    row(b.auth_id, false, false)::text, 'person_fuer_anmeldung liefert Anmeldung und Stand');
  return next is((select row(hat_zugang, volle_rechte, grund)::text from public.anmeldung_stand(b.person_id)),
    row(true, true, null::text)::text, 'anmeldung_stand für den Vorstand');
  return next is((select grund from public.anmeldung_stand(k.person_id)),
    'Ohne E-Mail-Adresse gibt es keinen Zugang.', 'und erklärt, warum nicht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.als(a.auth_id);
  return next throws_ok(format('select * from public.person_fuer_anmeldung(%L)', b.person_id),
    '42501', null, 'person_fuer_anmeldung: mit angemeldetem Konto abgewiesen');
  return next throws_ok(format('select * from public.anmeldung_stand(%L)', b.person_id),
    '42501', null, 'anmeldung_stand: mit angemeldetem Konto abgewiesen');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select * from public.person_fuer_anmeldung(%L)', b.person_id),
    '42501', null, 'person_fuer_anmeldung: authenticated hat kein Recht');
  return next throws_ok(format('select * from public.anmeldung_stand(%L)', b.person_id),
    '42501', null, 'anmeldung_stand: authenticated hat kein Recht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select * from public.person_fuer_anmeldung(%L)', b.person_id),
    '42501', null, 'person_fuer_anmeldung: unangemeldet abgewiesen');
  return next throws_ok(format('select * from public.anmeldung_stand(%L)', b.person_id),
    '42501', null, 'anmeldung_stand: unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- E-Mail-Adresse aus Supabase Auth
-- ---------------------------------------------------------------------------
create or replace function tests.test_email_uebernehmen()
returns setof text language plpgsql as $f$
declare b record; c record;
begin
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;

  update auth.users set email = 'Bestaetigt.Neu@Example.com' where id = b.auth_id;
  return next is((select email::text from public.personen where id = b.person_id), 'bestaetigt.neu@example.com',
    'Eine bestätigte neue Adresse steht danach an der Person');

  update auth.users set email_change = 'noch.offen@example.com' where id = c.auth_id;
  return next isnt((select email::text from public.personen where id = c.person_id), 'noch.offen@example.com',
    'Eine unbestätigte Änderung nicht');
end; $f$;

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/32 test_welle3_austritt_kuenftig_im_verzeichnis_und_am_kiosk (Teil Verzeichnis). */
create or replace function tests.test_verzeichnis_kuenftiger_austritt()
returns setof text language plpgsql as $f$
declare a record; k record; w record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.person('Kuenftig') limit 1;
  select * into w from tests.person('Weg') limit 1;
  update public.mitgliedschaften set ende = private.heute() + 60 where person_id = k.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = w.person_id;

  perform tests.act_as(a.auth_id);
  return next ok(exists (select 1 from public.verzeichnis() v where v.id = k.person_id), 'Wer künftig austritt, steht bis dahin darin');
  return next ok(not exists (select 1 from public.verzeichnis() v where v.id = w.person_id), 'wer ausgetreten ist, nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/35 test_letzter_admin_zaehlt_nur_mit_zugang. */
create or replace function tests.test_letzte_volle_rechte_nur_mit_zugang()
returns setof text language plpgsql as $f$
declare v record; g record; o record; p record; l record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.nur_noch(v.person_id);
  select * into g from tests.person('Gesperrt', 'app_admin') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  select * into o from tests.person('Ohne', 'app_admin', false) limit 1;
  select * into p from tests.person('Pausiert', 'app_admin') limit 1;
  update public.personen set zugang_pausiert_am = now() where id = p.person_id;
  select * into l from tests.person('Geloescht', 'app_admin') limit 1;
  update public.personen set geloescht_am = now() where id = l.person_id;

  return next is(private.aktive_admins_ohne(v.person_id), 0,
    'Gesperrt, ohne Anmeldung, pausiert und gelöscht zählen nicht');
  return next tests.als_wirft(v.auth_id, format($q$select public.rolle_setzen(%L, 'vorstand', false)$q$, v.person_id),
    '23514', null, 'Der Vorstand bleibt der letzte');

  update public.personen set gesperrt_am = null where id = g.person_id;
  return next is(private.aktive_admins_ohne(v.person_id), 1, 'Ein aktiver App Admin zählt');
  return next tests.als_lebt(v.auth_id, format($q$select public.rolle_setzen(%L, 'vorstand', false)$q$, v.person_id),
    'dann geht das Abgeben');
end; $f$;

/** Entscheidung Lucas (09.12.2026): Name und Telefon des Notfallkontakts nur zusammen. */
create or replace function tests.test_notfallkontakt_zusammen()
returns setof text language plpgsql as $f$
declare a record; vs record; v_m constant text := 'Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins.';
begin
  select * into a from tests.person('Anna') limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  return next tests.als_wirft(a.auth_id, $$select public.person_aendern('{"notfall_name": "Oma"}')$$,
    '22023', v_m, 'Name ohne Telefon');
  return next tests.als_wirft(a.auth_id, $$select public.person_aendern('{"notfall_telefon": "0170 1"}')$$,
    '22023', v_m, 'Telefon ohne Name');
  return next tests.als_wirft(a.auth_id, $$select public.person_aendern('{"notfall_name": "Oma", "notfall_telefon": " "}')$$,
    '22023', v_m, 'Leeres Telefon zählt als keins');
  return next tests.als_lebt(a.auth_id, $$select public.person_aendern('{"notfall_name": "Oma", "notfall_telefon": "0170 1"}')$$,
    'Beides geht');
  return next tests.als_lebt(a.auth_id, $$select public.person_aendern('{"notfall_name": null, "notfall_telefon": null}')$$,
    'Keins geht auch');
  -- Altdaten (Import): ein Name ohne Telefon bleibt stehen, solange niemand den Kontakt ändert.
  update public.personen set notfall_name = 'Opa', notfall_telefon = null where id = a.person_id;
  return next tests.als_lebt(a.auth_id, $$select public.person_aendern('{"ort": "Anderswo"}')$$,
    'Andere Änderungen gehen trotz unvollständiger Altdaten');
  return next tests.als_wirft(vs.auth_id,
    $$select public.person_anlegen('{"vorname": "Neu", "nachname": "Person", "notfall_name": "Oma"}')$$,
    '22023', v_m, 'auch beim Anlegen');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Personen-RPCs sind eingespielt');
select * from extensions.finish();
