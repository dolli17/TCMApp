-- ===========================================================================
-- Rechte-Kern und Sichtbarkeit (Spezifikation Paket 1, Abschnitte 3 und 5)
--
-- Pflichtpunkte aus Abschnitt 6: 1 (handelnde_person), 3 (ist_mitglied),
-- 4 (hat_rolle), 7 (überschneidende Mitgliedschaften).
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
-- Pflichtpunkt 1: handelnde_person(). Jede Person handelt nur für sich; ein
-- mitgeschickter Kopf x-tcm-person wirkt nicht.
-- ---------------------------------------------------------------------------
create or replace function tests.test_handelnde_person()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;

  perform tests.als(e.auth_id);
  return next is(private.handelnde_person(), e.person_id, 'Angemeldet: die eigene Person');
  perform tests.als(null);
  return next is(private.handelnde_person(), null, 'Ohne Anmeldung: niemand');

  -- Der Kopf, über den früher ein Elternteil für sein Kind handelte.
  perform tests.als(e.auth_id);
  perform set_config('request.headers', json_build_object('x-tcm-person', k.person_id)::text, true);
  return next is(private.handelnde_person(), e.person_id, 'Mit Kopf x-tcm-person: weiter die eigene Person');
  return next ok(not private.ist_mitglied(), 'Die Mitgliedschaft des Kindes zählt nicht für sie');

  -- Derselbe Weg als authenticated, wie PostgREST aufruft.
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  perform set_config('request.headers', json_build_object('x-tcm-person', k.person_id)::text, true);
  return next is(public.mein_profil() ->> 'id', e.person_id::text, 'mein_profil liefert die eigene Person');
  return next is(public.ich() -> 'person' ->> 'id', e.person_id::text, 'ich() ebenso');
  return next is((select array_agg(id) from public.personen), array[e.person_id],
    'In personen steht nur die eigene Zeile');
  return next is((select count(*)::integer from public.mitgliedschaften), 0,
    'und keine Mitgliedschaft des Kindes');
  return next lives_ok($q$select public.person_aendern('{"ort": "Kopfstadt"}'::jsonb)$q$, 'person_aendern läuft');
  perform set_config('role', 'postgres', true);
  perform set_config('request.headers', null, true);
  perform tests.als(null);

  return next is((select ort from public.personen where id = e.person_id), 'Kopfstadt',
    'geändert ist die eigene Person');
  return next is((select ort from public.personen where id = k.person_id), null, 'nicht das Kind');
end; $f$;

-- ---------------------------------------------------------------------------
-- Minderjährig bis zum 18. Geburtstag
-- ---------------------------------------------------------------------------
create or replace function tests.test_minderjaehrig_bis_zum_geburtstag()
returns setof text language plpgsql as $f$
declare
  morgen18 record; heute18 record;
  v_heute date := private.heute();
begin
  select * into morgen18 from tests.person('Morgen', null, false, true,
    ((v_heute + 1) - interval '18 years')::date) limit 1;
  select * into heute18 from tests.person('Heute', null, false, true,
    (v_heute - interval '18 years')::date) limit 1;

  return next ok(private.ist_minderjaehrig(morgen18.person_id), 'Am Tag vor dem 18. Geburtstag minderjährig');
  return next ok(not private.ist_minderjaehrig(heute18.person_id), 'Ab dem 18. Geburtstag nicht mehr');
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
  return next ok(private.ist_mitglied(), 'Ohne Argument: die handelnde Person');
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
  select * into e from tests.person('Ohne', null, true, false) limit 1;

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
  bis_heute record; bis_gestern record; g record; p record;
  v_heute date := private.heute();
begin
  select * into bis_heute from tests.person('Heute', 'vorstand', true, false) limit 1;
  select * into bis_gestern from tests.person('Gestern', 'vorstand', true, false) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn, ende) values
    (bis_heute.person_id, 'HR-1', v_heute - 100, v_heute),
    (bis_gestern.person_id, 'HR-2', v_heute - 100, v_heute - 1);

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
  return next ok(not private.sieht_abrechnung_von(f.person_id), 'Eine fremde Abrechnung sieht er nicht');

  perform set_config('role', 'postgres', true);

  perform tests.als(f.auth_id);
  return next ok(not private.sieht_abrechnung_von(k.person_id), 'Ein Fremder sieht die des Kindes nicht');
  return next ok(private.sieht_abrechnung_von(f.person_id), 'seine eigene schon');
  perform set_config('role', 'postgres', true);
  perform tests.als(null);
end; $f$;

-- ---------------------------------------------------------------------------
-- Minderjährige handeln selbst, ohne Freigabe in den Einstellungen
-- ---------------------------------------------------------------------------
create or replace function tests.test_minderjaehrige_handeln_selbst()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  perform tests.texte();
  perform tests.merkmalsarten();

  return next ok(private.ist_minderjaehrig(k.person_id), 'Die Person ist minderjährig');
  return next ok(not exists (select 1 from public.einstellungen where schluessel like 'minderjaehrige.%'),
    'Eine Einstellung dazu gibt es nicht');

  perform set_config('role', 'postgres', true);
  perform tests.als(k.auth_id);
  return next lives_ok('select private.pruefe_mitglied()', 'Sie handelt im Verein');
  perform tests.act_as(k.auth_id);
  return next lives_ok($q$select public.person_aendern('{"ort": "Neustadt"}'::jsonb)$q$, 'ändert ihre Daten');
  return next lives_ok($q$select public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz'])$q$,
    'stimmt den Rechtstexten zu');
  return next lives_ok($q$select public.merkmal_setzen('t_foto')$q$, 'erteilt eine Einwilligung');
  return next lives_ok($q$select public.merkmal_entfernen('t_foto')$q$, 'und widerruft sie');
  return next lives_ok($q$select public.kuendigen()$q$, 'und kündigt');
  perform set_config('role', 'postgres', true);

  return next is((select ort from public.personen where id = k.person_id), 'Neustadt', 'Die Änderung steht an ihr');
  return next is((select array_agg(distinct erteilt_von) from public.zustimmungen where person_id = k.person_id),
    array[k.person_id], 'Die Zustimmung hat sie selbst erteilt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Zugang nach dem Austritt (neu geschrieben aus alt/29_zugang_ausgeschiedene.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_zugang_nach_dem_austritt()
returns setof text language plpgsql as $f$
declare
  g record; h record; m record;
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

  perform set_config('role', 'postgres', true);

  perform tests.als(g.auth_id);
  return next is(private.handelnde_person(), g.person_id, 'Ausgetreten bis gestern: das Konto bleibt');
  return next ok(not private.ist_mitglied(), 'kein Mitglied mehr');
  return next ok(not private.hat_volle_rechte(), 'Ein ausgeschiedener Vorstand hat keine vollen Rechte');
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
  return next is((select count(*)::integer from public.personen), 1, 'sonst niemanden');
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
  return next is((select array_agg(id) from public.personen), array[e.person_id],
    'Der Elternteil sieht sich, nicht das Kind, für das er zahlt');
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
  return next is((select count(*)::integer from public.mitgliedschaften), 0,
    'Der Elternteil sieht die Mitgliedschaft des Kindes nicht, für das er zahlt');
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
  select * into e from tests.person('Ohne', 'platzwart', true, false) limit 1;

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

-- ---------------------------------------------------------------------------
-- Die Sperre legt die Person im Verein still; die Mitgliedschaft läuft weiter.
-- ---------------------------------------------------------------------------
create or replace function tests.test_sperre_legt_im_verein_still()
returns setof text language plpgsql as $f$
declare m record;
begin
  select * into m from tests.person('Mitglied') limit 1;
  update public.personen set gesperrt_am = now() where id = m.person_id;

  return next ok(not private.ist_mitglied(m.person_id), 'Eine gesperrte Person ist kein Mitglied');
  return next isnt(private.mitgliedschaft_am(m.person_id), null,
    'Die Mitgliedschaft läuft weiter; die Sperre ist kein Austritt');

  perform tests.als(m.auth_id);
  return next is(private.handelnde_person(), null, 'Ihre Anmeldung ruht');
  return next throws_ok('select private.pruefe_mitglied()', '42501', null, 'pruefe_mitglied scheitert');
  perform tests.als(null);

  update public.personen set gesperrt_am = null where id = m.person_id;
  return next ok(private.ist_mitglied(m.person_id), 'Entsperrt ist alles wie vorher');
end; $f$;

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

select extensions.plan(1);
select extensions.pass('Tests des Rechte-Kerns sind eingespielt');
select * from extensions.finish();
