-- ===========================================================================
-- Rechte-Kern und Sichtbarkeit (Spezifikation Paket 1, Abschnitte 3 und 5)
--
-- Pflichtpunkte aus Abschnitt 6: 1 (betroffene_person), 2 (Vertretung),
-- 3 (ist_mitglied), 4 (hat_rolle), 7 (überschneidende Mitgliedschaften).
--
-- Dazu neu geschrieben aus alt/29_zugang_ausgeschiedene.sql: Nach dem Austritt
-- bleibt das Konto, die Person sieht und ändert ihre Daten, löst aber im
-- Verein nichts mehr aus; Rollen enden mit der Mitgliedschaft (Zielbild, "Wenn
-- die Mitgliedschaft endet").
--
-- Die Hilfsfunktionen in private werden meist mit tests.als() aufgerufen: Die
-- Anmeldung ist gesetzt, die Datenbankrolle bleibt postgres. So braucht
-- authenticated kein execute auf Funktionen, die keine Policy nutzt.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 1: betroffene_person()
-- ---------------------------------------------------------------------------
create or replace function tests.test_betroffene_person()
returns setof text language plpgsql as $f$
declare e record; k record; f record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into f from tests.person('Fremd') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id);
  return next is(private.betroffene_person(), e.person_id, 'Ohne Kopf: die eigene Person');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, e.person_id::text);
  return next is(private.betroffene_person(), e.person_id, 'Kopf mit der eigenen Person: die eigene Person');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, k.person_id::text);
  return next is(private.betroffene_person(), k.person_id, 'Kopf mit dem eigenen Kind: das Kind');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, f.person_id::text);
  return next throws_ok('select private.betroffene_person()', '42501', null,
    'Kopf mit einer fremden Person: Ausnahme');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, 'kein-uuid');
  return next throws_ok('select private.betroffene_person()', '42501', null,
    'Kopf mit Unsinn: Ausnahme');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, '');
  return next throws_ok('select private.betroffene_person()', '42501', null,
    'Leerer Kopf: Ausnahme, kein Rückfall auf die eigene Person');

  perform set_config('role', 'postgres', true);

  perform tests.als(null, k.person_id::text);
  return next throws_ok('select private.betroffene_person()', '42501', null,
    'Ohne Anmeldung mit Kopf: Ausnahme');

  perform set_config('role', 'postgres', true);

  perform tests.als(null);
  return next is(private.betroffene_person(), null, 'Ohne Anmeldung und ohne Kopf: niemand');

  -- Derselbe Weg als authenticated, wie PostgREST aufruft.
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next is(private.betroffene_person(), k.person_id, 'Als authenticated mit Kopf: das Kind');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 2: Vertretung
-- ---------------------------------------------------------------------------
create or replace function tests.test_vertretung_gueltigkeit()
returns setof text language plpgsql as $f$
declare
  e record; morgen18 record; heute18 record; jung record;
  v_heute date := private.heute();
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  -- 18. Geburtstag morgen: heute ist der letzte Tag der Vertretung.
  select * into morgen18 from tests.kind(e.person_id, false,
    ((v_heute + 1) - interval '18 years')::date) limit 1;
  -- 18. Geburtstag heute: die Vertretung ist vorbei.
  select * into heute18 from tests.kind(e.person_id, false,
    (v_heute - interval '18 years')::date) limit 1;
  select * into jung from tests.kind(e.person_id) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id);
  return next ok(private.darf_handeln_fuer(morgen18.person_id),
    'Am Tag vor dem 18. Geburtstag gilt die Vertretung');
  return next ok(not private.darf_handeln_fuer(heute18.person_id),
    'Ab dem 18. Geburtstag nicht mehr');
  return next ok(private.ist_minderjaehrig(morgen18.person_id) and not private.ist_minderjaehrig(heute18.person_id),
    'ist_minderjaehrig wechselt am selben Tag');

  perform set_config('role', 'postgres', true);

  perform tests.als(null);
  update public.vertretungen set beendet_am = now() where vertretene_id = jung.person_id;
  perform set_config('role', 'postgres', true);
  perform tests.als(e.auth_id);
  return next ok(not private.darf_handeln_fuer(jung.person_id),
    'Vom Vorstand beendet: sofort nicht mehr');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  update public.personen set geburtsdatum = '2015-03-03' where id = morgen18.person_id;
  return next is((select gueltig_bis from public.vertretungen where vertretene_id = morgen18.person_id),
    '2033-03-03'::date, 'Ein neues Geburtsdatum führt gueltig_bis nach');
  update public.personen set geburtsdatum = null where id = morgen18.person_id;
  return next is((select gueltig_bis from public.vertretungen where vertretene_id = morgen18.person_id),
    '2033-03-03'::date, 'Ohne Geburtsdatum bleibt der bisherige Wert');
  update public.personen set geburtsdatum = '2016-01-01' where id = jung.person_id;
  return next is((select gueltig_bis from public.vertretungen where vertretene_id = jung.person_id),
    ((v_heute - interval '10 years') + interval '18 years')::date,
    'Eine beendete Vertretung bleibt beim neuen Geburtsdatum unverändert');
end; $f$;

create or replace function tests.test_vertretung_eine_je_person()
returns setof text language plpgsql as $f$
declare e record; z record; k record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into z from tests.person('Zweiter', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;

  return next throws_ok(
    format($q$insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
              values (%L, %L, '2040-01-01')$q$, z.person_id, k.person_id),
    '23505', null, 'Je Kind höchstens eine nicht beendete Vertretung');

  update public.vertretungen set beendet_am = now() where vertretene_id = k.person_id;
  return next lives_ok(
    format($q$insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
              values (%L, %L, '2040-01-01')$q$, z.person_id, k.person_id),
    'Nach dem Ende eine neue');
  return next throws_ok(
    format($q$insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
              values (%L, %1$L, '2040-01-01')$q$, z.person_id),
    '23514', null, 'Niemand vertritt sich selbst');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 3: ist_mitglied
-- ---------------------------------------------------------------------------
create or replace function tests.test_ist_mitglied()
returns setof text language plpgsql as $f$
declare
  kuenftig record; letzter record; danach record; neu record; ohne record;
  v_heute date := private.heute();
begin
  select * into kuenftig from tests.person('Kuenftig', null, true, false) limit 1;
  select * into letzter  from tests.person('Letzter', null, true, false) limit 1;
  select * into danach   from tests.person('Danach', null, true, false) limit 1;
  select * into neu      from tests.person('Neu') limit 1;
  select * into ohne     from tests.person('Ohne', null, true, false) limit 1;

  update public.personen set onboarding_abgeschlossen_am = now()
   where id in (kuenftig.person_id, letzter.person_id, danach.person_id);
  update public.personen set onboarding_abgeschlossen_am = null where id = neu.person_id;

  insert into public.mitgliedschaften (person_id, nummer, beginn, ende) values
    (kuenftig.person_id, 'IM-1', v_heute + 1, null),
    (letzter.person_id,  'IM-2', v_heute - 100, v_heute),
    (danach.person_id,   'IM-3', v_heute - 100, v_heute - 1);

  return next ok(not private.ist_mitglied(kuenftig.person_id), 'Vor dem Beginn: nein');
  return next ok(private.ist_mitglied(letzter.person_id), 'Am letzten Tag: ja');
  return next ok(not private.ist_mitglied(danach.person_id), 'Am Tag danach: nein');
  return next ok(not private.ist_mitglied(neu.person_id), 'Ohne abgeschlossenes Onboarding: nein');
  return next ok(not private.ist_mitglied(ohne.person_id), 'Ohne Mitgliedschaft: nein');
  return next ok(not private.ist_mitglied(null), 'Niemand: nein');

  perform set_config('role', 'postgres', true);

  perform tests.als(letzter.auth_id);
  return next ok(private.ist_mitglied(), 'Ohne Argument: die betroffene Person');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  return next is(private.mitgliedschaft_am(danach.person_id, v_heute - 1),
    (select id from public.mitgliedschaften where person_id = danach.person_id),
    'mitgliedschaft_am an einem vergangenen Tag');
end; $f$;

create or replace function tests.test_pruefe_mitglied()
returns setof text language plpgsql as $f$
declare m record; e record;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(m.auth_id);
  return next lives_ok('select private.pruefe_mitglied()', 'Ein Mitglied kommt durch');
  perform set_config('role', 'postgres', true);
  perform tests.als(e.auth_id);
  return next throws_ok('select private.pruefe_mitglied()', '42501', null, 'Ohne Mitgliedschaft nicht');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 4: hat_rolle
-- ---------------------------------------------------------------------------
create or replace function tests.test_hat_rolle()
returns setof text language plpgsql as $f$
declare
  bis_heute record; bis_gestern record; v record; k record; g record; p record;
  v_heute date := private.heute();
begin
  select * into bis_heute from tests.person('Heute', 'vorstand', true, false) limit 1;
  select * into bis_gestern from tests.person('Gestern', 'vorstand', true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende) values
    (bis_heute.person_id, 'HR-1', v_heute - 100, v_heute),
    (bis_gestern.person_id, 'HR-2', v_heute - 100, v_heute - 1);

  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into k from tests.kind(v.person_id, true) limit 1;
  select * into g from tests.person('Gesperrt', 'vorstand') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(bis_heute.auth_id);
  return next ok(private.hat_rolle('vorstand'), 'Am Austrittstag hat der Vorstand seine Rolle');
  return next ok(private.hat_volle_rechte(), 'und volle Rechte');

  perform set_config('role', 'postgres', true);

  perform tests.als(bis_gestern.auth_id);
  return next ok(not private.hat_rolle('vorstand'), 'Am Tag nach dem Austritt nicht mehr');
  return next ok(not private.hat_volle_rechte(), 'und keine vollen Rechte, ohne Cron');

  perform set_config('role', 'postgres', true);

  perform tests.als(v.auth_id, k.person_id::text);
  return next ok(private.hat_rolle('vorstand'), 'Wer für sein Kind handelt, bleibt Vorstand');
  return next ok(private.hat_volle_rechte(), 'mit vollen Rechten');

  perform set_config('role', 'postgres', true);

  perform tests.als(k.auth_id);
  return next ok(not private.hat_rolle('vorstand') and not private.hat_volle_rechte(),
    'Das Kind erbt keine Rolle');

  perform set_config('role', 'postgres', true);

  perform tests.als(g.auth_id);
  return next ok(not private.hat_rolle('vorstand'), 'Ein gesperrter Vorstand hat keine Rolle');
  return next ok(not private.hat_volle_rechte(), 'und keine Rechte');

  perform set_config('role', 'postgres', true);

  perform tests.als(p.auth_id);
  return next ok(private.hat_rolle('platzwart'), 'Der Platzwart hat seine Rolle');
  return next ok(not private.hat_volle_rechte(), 'aber keine vollen Rechte');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(g.auth_id);
  return next is((select count(*)::integer from public.personen), 0,
    'Ein gesperrter Vorstand sieht keine Personen, auch sich selbst nicht');
  return next throws_ok('select * from public.personen_uebersicht()', '42501', null,
    'und kommt nicht an die Verwaltung');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 7: überschneidende Mitgliedschaften
-- ---------------------------------------------------------------------------
create or replace function tests.test_mitgliedschaften_ohne_ueberschneidung()
returns setof text language plpgsql as $f$
declare a record; v_heute date := private.heute();
begin
  select * into a from tests.person('Doppelt', null, true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
  values (a.person_id, 'UE-1', v_heute - 400, v_heute - 10);

  return next throws_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn)
              values (%L, 'UE-2', %L)$q$, a.person_id, v_heute - 10),
    '23P01', null, 'Beginn am letzten Tag der alten: abgewiesen');
  return next throws_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
              values (%L, 'UE-3', %L, %L)$q$, a.person_id, v_heute - 500, v_heute - 300),
    '23P01', null, 'Teilweise Überschneidung: abgewiesen');
  return next lives_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn)
              values (%L, 'UE-4', %L)$q$, a.person_id, v_heute - 9),
    'Wiedereintritt am Tag nach dem Ende: geht');
  return next throws_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn)
              values (%L, 'UE-5', %L)$q$, a.person_id, v_heute + 100),
    '23P01', null, 'Eine zweite offene neben der laufenden: abgewiesen');
  return next throws_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn, ende)
              values (%L, 'UE-6', %L, %L)$q$, a.person_id, v_heute, v_heute - 1),
    '23514', null, 'Ende vor Beginn: abgewiesen');
  return next throws_ok(
    format($q$insert into public.mitgliedschaften (person_id, nummer, beginn, zahler_id)
              values (%L, 'UE-7', '1990-01-01', %1$L)$q$, a.person_id),
    '23514', null, 'Niemand ist sein eigener Zahler');
end; $f$;

-- ---------------------------------------------------------------------------
-- Zahler (3.3)
-- ---------------------------------------------------------------------------
create or replace function tests.test_zahler()
returns setof text language plpgsql as $f$
declare e record; k record; gross record; f record; aus record; v_heute date := private.heute();
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  -- Seit gestern volljährig, der Elternteil zahlt weiter.
  select * into gross from tests.kind(e.person_id, true, ((v_heute - 1) - interval '18 years')::date) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into aus from tests.person('Ausgetreten', null, true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende, zahler_id)
  values (aus.person_id, 'ZA-1', v_heute - 400, v_heute - 10, e.person_id);

  return next is(private.zahler_von(k.person_id), e.person_id, 'Für das Kind zahlt der Elternteil');
  return next is(private.zahler_von(f.person_id), f.person_id, 'Wer keinen Zahler hat, zahlt selbst');
  return next is(private.zahler_von(aus.person_id), e.person_id,
    'Ohne laufende Mitgliedschaft gilt der Zahler der letzten');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id);
  return next ok(private.sieht_abrechnung_von(k.person_id), 'Der Elternteil sieht die Abrechnung des Kindes');
  return next ok(private.sieht_abrechnung_von(gross.person_id), 'auch nach dem 18. Geburtstag als Zahler');
  return next ok(not private.darf_handeln_fuer(gross.person_id), 'handelt dann aber nicht mehr für die Person');
  return next ok(not private.sieht_abrechnung_von(f.person_id), 'Eine fremde Abrechnung sieht er nicht');

  perform set_config('role', 'postgres', true);

  perform tests.als(f.auth_id);
  return next ok(not private.sieht_abrechnung_von(k.person_id), 'Ein Fremder sieht die des Kindes nicht');
  return next ok(private.sieht_abrechnung_von(f.person_id), 'seine eigene schon');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
end; $f$;

-- ---------------------------------------------------------------------------
-- Minderjährige (3.4)
-- ---------------------------------------------------------------------------
create or replace function tests.test_darf_selbst()
returns setof text language plpgsql as $f$
declare e record; k record; a record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into a from tests.person('Erwachsen') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(k.auth_id);
  return next ok(private.darf_selbst('plaetze_buchen'), 'Das Kind bucht selbst Plätze');
  return next ok(private.darf_selbst('getraenke') and private.darf_selbst('veranstaltungen'),
    'nimmt Getränke und meldet sich zu Veranstaltungen an');
  return next ok(not private.darf_selbst('daten_aendern'), 'ändert seine Daten nicht selbst');
  return next ok(not private.darf_selbst('bank') and not private.darf_selbst('einwilligungen')
                 and not private.darf_selbst('kuendigen'),
    'und keine Bankverbindung, Einwilligung oder Kündigung');

  perform set_config('role', 'postgres', true);

  perform tests.als(e.auth_id, k.person_id::text);
  return next ok(private.darf_selbst('daten_aendern'), 'Der Elternteil darf das für das Kind');

  perform set_config('role', 'postgres', true);

  perform tests.als(a.auth_id);
  return next ok(private.darf_selbst('daten_aendern'), 'Ein Erwachsener darf alles selbst');

  perform set_config('role', 'postgres', true);

  perform tests.als(null);
  update public.einstellungen set wert = wert || '["daten_aendern"]'::jsonb
   where schluessel = 'minderjaehrige.erlaubt';
  perform set_config('role', 'postgres', true);
  perform tests.als(k.auth_id);
  return next ok(private.darf_selbst('daten_aendern'), 'Die Liste ist einstellbar');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
end; $f$;

-- ---------------------------------------------------------------------------
-- Zugang nach dem Austritt (neu geschrieben aus alt/29_zugang_ausgeschiedene.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_zugang_nach_dem_austritt()
returns setof text language plpgsql as $f$
declare
  g record; h record; m record; k record;
  v_heute date := private.heute();
begin
  select * into g from tests.person('Gestern', 'vorstand', true, false) limit 1;
  select * into h from tests.person('Heute', 'platzwart', true, false) limit 1;
  select * into m from tests.person('Morgen', 'vorstand', true, false) limit 1;
  update public.personen set onboarding_abgeschlossen_am = now()
   where id in (g.person_id, h.person_id, m.person_id);
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende) values
    (g.person_id, 'ZG-1', v_heute - 400, v_heute - 1),
    (h.person_id, 'ZG-2', v_heute - 400, v_heute),
    (m.person_id, 'ZG-3', v_heute - 400, v_heute + 30);
  -- Der ausgetretene Vorstand vertritt weiter sein Kind.
  select * into k from tests.kind(g.person_id) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.als(g.auth_id);
  return next is(private.handelnde_person(), g.person_id, 'Ausgetreten bis gestern: das Konto bleibt');
  return next ok(not private.ist_mitglied(), 'kein Mitglied mehr');
  return next ok(not private.hat_volle_rechte(), 'Ein ausgeschiedener Vorstand hat keine vollen Rechte');
  return next ok(private.darf_handeln_fuer(k.person_id), 'vertritt aber weiter sein Kind');
  perform set_config('role', 'postgres', true);
  perform tests.als(h.auth_id);
  return next ok(private.ist_mitglied() and private.hat_rolle('platzwart'),
    'Am Austrittstag selbst: Mitglied mit Rolle');
  perform set_config('role', 'postgres', true);
  perform tests.als(m.auth_id);
  return next ok(private.ist_mitglied() and private.hat_volle_rechte(),
    'Austritt zum künftigen Datum: bis dahin alles wie bisher');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(g.auth_id);
  return next is((select count(*)::integer from public.personen where id = g.person_id), 1,
    'Ausgetreten: sieht seine eigenen Daten');
  return next is((select count(*)::integer from public.personen), 2,
    'und die seines Kindes, sonst niemanden');
  return next lives_ok($q$select public.person_aendern('{"ort": "Neustadt"}'::jsonb)$q$,
    'ändert seine Daten');
  return next is((public.mein_profil() -> 'mitgliedschaft' ->> 'ende')::date, v_heute - 1,
    'mein_profil zeigt die letzte Mitgliedschaft');
  return next throws_ok('select * from public.verzeichnis()', '42501', null,
    'löst im Verein nichts aus: kein Verzeichnis');
  return next is((select count(*)::integer from public.einstellungen), 0,
    'und keine Einstellungen');
  return next ok((public.ich() ->> 'zugang')::boolean and not (public.ich() ->> 'mitglied')::boolean,
    'ich(): Zugang, aber kein Mitglied');
  return next is(public.ich() -> 'rollen', '[]'::jsonb, 'ich(): keine wirksamen Rollen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 5. Sichtbarkeit der Tabellen
-- ---------------------------------------------------------------------------
create or replace function tests.test_sichtbarkeit_personen()
returns setof text language plpgsql as $f$
declare e record; k record; m record; p record; a record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next is((select array_agg(id) from public.personen), array[m.person_id],
    'Ein Mitglied sieht nur sich selbst');
  return next throws_ok('select import_hinweise from public.personen', '42501', null,
    'import_hinweise ist für Clients gesperrt');
  return next throws_ok('select altdaten from public.personen', '42501', null,
    'altdaten ebenso');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select count(*)::integer from public.personen
                   where id in (e.person_id, k.person_id)), 2,
    'Der Elternteil sieht sich und sein Kind');
  return next is((select count(*)::integer from public.personen), 2, 'sonst niemanden');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  return next is((select array_agg(id) from public.personen), array[k.person_id],
    'Das Kind sieht sich, nicht den Elternteil');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(p.auth_id);
  return next is((select array_agg(id) from public.personen), array[p.person_id],
    'Der Platzwart bekommt durch seine Rolle keine Personendaten');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.personen
                   where id in (e.person_id, k.person_id, m.person_id, p.person_id)), 4,
    'Volle Rechte sehen alle');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_sichtbarkeit_mitgliedschaften()
returns setof text language plpgsql as $f$
declare e record; k record; m record; a record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next is((select array_agg(person_id) from public.mitgliedschaften), array[m.person_id],
    'Ein Mitglied sieht nur seine Mitgliedschaft');
  return next throws_ok('select notizen from public.mitgliedschaften', '42501', null,
    'Notizen sind für Clients gesperrt');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select array_agg(person_id) from public.mitgliedschaften), array[k.person_id],
    'Der Elternteil sieht die Mitgliedschaft seines Kindes');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.mitgliedschaften
                   where person_id in (k.person_id, m.person_id)), 2, 'Volle Rechte sehen alle');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_sichtbarkeit_rollen()
returns setof text language plpgsql as $f$
declare v record; m record; e record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  select * into e from tests.person('Elternteil', 'platzwart', true, false) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next ok(exists (select 1 from public.rollen where person_id = v.person_id and rolle = 'vorstand'),
    'Mitglieder sehen, wer Vorstand ist');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select array_agg(person_id) from public.rollen), array[e.person_id],
    'Ohne Mitgliedschaft nur die eigenen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_sichtbarkeit_vertretungen()
returns setof text language plpgsql as $f$
declare e record; k record; f record; a record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into a from tests.person('Admin', 'app_admin') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select count(*)::integer from public.vertretungen), 1, 'Der Vertreter sieht sie');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next is((select count(*)::integer from public.vertretungen), 1, 'Die vertretene Person auch');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(f.auth_id);
  return next is((select count(*)::integer from public.vertretungen), 0, 'Ein Fremder nicht');
  perform set_config('role', 'postgres', true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next ok(exists (select 1 from public.vertretungen where vertretene_id = k.person_id),
    'Volle Rechte schon');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Sperre und Löschung beim Handeln für andere (Entscheidung Lucas zu
-- Frage 5, 08.12.2026): Die Sperre legt die Person im Verein still, auch
-- wenn ein Elternteil für sie handelt; Einsicht und Datenpflege bleiben.
-- Pausieren legt nur die eigene Anmeldung still. Gelöschte sind nicht
-- vertretbar.
-- ---------------------------------------------------------------------------
create or replace function tests.test_sperre_legt_im_verein_still()
returns setof text language plpgsql as $f$
declare e record; ohne record; mit record; v_ich jsonb;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into ohne from tests.kind(e.person_id) limit 1;
  select * into mit from tests.kind(e.person_id, true) limit 1;
  update public.personen set gesperrt_am = now() where id in (ohne.person_id, mit.person_id);

  return next ok(not private.ist_mitglied(ohne.person_id), 'Gesperrtes Kind ohne Zugang ist kein Mitglied');
  return next ok(not private.ist_mitglied(mit.person_id), 'Gesperrtes Kind mit Zugang ist kein Mitglied');
  return next isnt(private.mitgliedschaft_am(ohne.person_id), null,
    'Die Mitgliedschaft läuft weiter; die Sperre ist kein Austritt');

  perform tests.als(e.auth_id, ohne.person_id::text);
  return next ok(private.darf_handeln_fuer(ohne.person_id), 'Der Elternteil handelt weiter für das gesperrte Kind');
  return next ok(not private.ist_mitglied(), 'über den Kopf ist es kein Mitglied');
  return next throws_ok('select private.pruefe_mitglied()', '42501', null,
    'pruefe_mitglied scheitert, egal wer es auslöst');
  perform tests.als(e.auth_id, mit.person_id::text);
  return next ok(not private.ist_mitglied(), 'auch beim Kind mit eigenem Zugang');
  perform tests.als(null);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, ohne.person_id::text);
  return next is(public.mein_profil() ->> 'id', ohne.person_id::text, 'Das Profil bleibt lesbar');
  return next lives_ok($q$select public.person_aendern('{"mobil": "0170 9"}'::jsonb)$q$, 'und änderbar');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(
    (select x ->> 'mitglied' from jsonb_array_elements(v_ich -> 'personen') x where x ->> 'id' = ohne.person_id::text),
    'false', 'Im Umschalter steht das gesperrte Kind, als Nichtmitglied');

  update public.personen set gesperrt_am = null where id in (ohne.person_id, mit.person_id);
  return next ok(private.ist_mitglied(ohne.person_id) and private.ist_mitglied(mit.person_id),
    'Entsperrt ist alles wie vorher');
end; $f$;

create or replace function tests.test_pausiertes_kind_bleibt_mitglied()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  update public.personen set zugang_pausiert_am = now() where id = k.person_id;

  return next ok(private.ist_mitglied(k.person_id), 'Ein pausiertes Kind bleibt Mitglied');
  perform tests.als(k.auth_id);
  return next is(private.handelnde_person(), null, 'seine eigene Anmeldung ruht');
  perform tests.als(e.auth_id, k.person_id::text);
  return next ok(private.ist_mitglied(), 'der Elternteil handelt für es als Mitglied');
  perform tests.als(null);
end; $f$;

create or replace function tests.test_geloeschtes_kind_nicht_vertretbar()
returns setof text language plpgsql as $f$
declare e record; k record; v_ich jsonb;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  update public.personen set geloescht_am = now() where id = k.person_id;

  perform tests.als(e.auth_id);
  return next ok(not private.darf_handeln_fuer(k.person_id), 'Für ein gelöschtes Kind handelt niemand');
  perform tests.als(null);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next throws_ok('select public.mein_profil()', '42501', null, 'auch nicht über den Kopf');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);
  return next ok(not exists (select 1 from jsonb_array_elements(v_ich -> 'personen') x
                              where x ->> 'id' = k.person_id::text),
    'Im Umschalter steht es nicht mehr');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Rechte-Kerns sind eingespielt');
select * from extensions.finish();

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/23 test_onboarding_admin_und_kiosk_unberuehrt: ein Vorstand mit offenem Onboarding behält seine Rechte. */
create or replace function tests.test_volle_rechte_mit_offenem_onboarding()
returns setof text language plpgsql as $f$
declare v record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.onboarding_offen(v.person_id);
  perform tests.als(v.auth_id);
  return next ok(private.hat_volle_rechte(), 'Volle Rechte bleiben');
  return next ok(not private.ist_mitglied(), 'Mitglied im Sinne des Vereinslebens ist er erst nach dem Onboarding');
  perform tests.als(null);
  return next tests.als_lebt(v.auth_id, $$select * from public.personen_uebersicht()$$, 'Die Verwaltung geht');
  return next tests.als_wirft(v.auth_id, $$select * from public.verzeichnis()$$, '42501', null, 'das Verzeichnis nicht');
end; $f$;
