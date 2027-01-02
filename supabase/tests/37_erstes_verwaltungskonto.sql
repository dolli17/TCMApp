-- ===========================================================================
-- Das erste Konto mit vollen Rechten (docs/goLive.md)
--
-- Die Funktion läuft nur als postgres im SQL-Editor. Der Seed hat schon
-- Vorstand und App Admin; die Tests nehmen ihnen die Rollen, damit die
-- Datenbank wie in einem neuen Projekt niemanden mit vollen Rechten hat.
-- ===========================================================================

/** Niemand hat eine Rolle, dazu ein bestätigtes Konto ohne Person. */
create or replace function tests.ohne_verwaltung(p_email text)
returns uuid
language plpgsql as $f$
declare v_konto uuid := tests.anmeldung(p_email);
begin
  delete from public.rollen;
  update auth.users set email_confirmed_at = now() where id = v_konto;
  return v_konto;
end; $f$;

/** Das Konto kommt an der Einrichtung vorbei in die Verwaltung und kann dort weitermachen. */
create or replace function tests.test_erstes_verwaltungskonto()
returns setof text language plpgsql as $f$
declare v_konto uuid := tests.ohne_verwaltung('erste@example.com'); v_person uuid; v_zweite uuid;
begin
  -- Wie in einem neuen Projekt: Die Gläubiger-ID fehlt, ein Mandat geht nicht.
  update public.einstellungen set wert = '""'::jsonb where schluessel = 'sepa.glaeubiger_id';

  v_person := private.erstes_verwaltungskonto(' Erste@Example.com ', ' Erika ', 'Erste', '2015-04-01', 'vorstand');

  perform tests.act_as(v_konto);
  return next ok(public.ich() @> jsonb_build_object('zugang', true, 'rollen', jsonb_build_array('vorstand'),
      'person', jsonb_build_object('id', v_person, 'vorname', 'Erika', 'nachname', 'Erste'),
      'volle_rechte', true, 'mitglied', true, 'onboarding_offen', false),
    'Das Konto hat volle Rechte und kein offenes Onboarding');
  return next is(public.mein_profil() #>> '{mitgliedschaft,beginn}', '2015-04-01', 'Die Mitgliedschaft beginnt wie angegeben');
  return next lives_ok($$ select public.einstellungen_setzen('{"sepa.glaeubiger_id": "DE98ZZZ09999999999"}') $$,
    'Es trägt die Gläubiger-ID ein');
  v_zweite := public.person_anlegen('{"vorname": "Zoe", "nachname": "Zweite"}', '{}');
  return next lives_ok(format($$ select public.rolle_setzen(%L, 'platzwart', true) $$, v_zweite),
    'und vergibt Rollen an weitere Personen');
end; $f$;

/** Sobald jemand volle Rechte ausüben kann, ist Schluss. */
create or replace function tests.test_erstes_verwaltungskonto_nur_einmal()
returns setof text language plpgsql as $f$
declare v_zweites uuid := tests.anmeldung('zweite@example.com'); v_personen bigint;
begin
  perform tests.ohne_verwaltung('erste@example.com');
  update auth.users set email_confirmed_at = now() where id = v_zweites;
  perform private.erstes_verwaltungskonto('erste@example.com', 'Erika', 'Erste', '2015-04-01', 'app_admin');
  select count(*) into v_personen from public.personen;

  return next throws_ok(
    $$ select private.erstes_verwaltungskonto('zweite@example.com', 'Zoe', 'Zweite', '2015-04-01', 'vorstand') $$, '23514',
    'Es gibt schon jemanden mit vollen Rechten. Weitere Rollen bitte in der Verwaltung vergeben.',
    'Ein zweites Konto geht nur über die Verwaltung');
  return next is((select count(*) from public.personen), v_personen, 'und es entsteht keine Person');
end; $f$;

/** Ohne bestätigtes Konto, mit falscher Rolle, gesperrt oder ohne laufende Mitgliedschaft geschieht nichts. */
create or replace function tests.test_erstes_verwaltungskonto_abgelehnt()
returns setof text language plpgsql as $f$
declare
  a record;
  v_aufruf text;
  v_meldung text := 'Diese Person hätte keine vollen Rechte. Ihre Mitgliedschaft muss heute laufen, und sie darf nicht gesperrt sein.';
begin
  perform tests.ohne_verwaltung('erste@example.com');
  perform tests.anmeldung('offen@example.com');
  return next throws_ok(
    $$ select private.erstes_verwaltungskonto('offen@example.com', 'Otto', 'Offen', '2015-04-01', 'vorstand') $$, 'P0002',
    'Zu dieser E-Mail-Adresse gibt es kein bestätigtes Konto. Bitte zuerst in Supabase unter „Authentication“ anlegen.',
    'Ein unbestätigtes Konto bekommt keine Rechte');
  return next throws_ok(
    $$ select private.erstes_verwaltungskonto('erste@example.com', 'Erika', 'Erste', '2015-04-01', 'platzwart') $$, '22023',
    'Das erste Konto wird Vorstand oder App Admin.', 'Platzwart genügt nicht');

  select * into a from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = a.person_id;
  update auth.users set email_confirmed_at = now() where id = a.auth_id;
  v_aufruf := format($$ select private.erstes_verwaltungskonto(%L, 'Egal', 'Egal', '2015-04-01', 'vorstand') $$,
                     (select email from auth.users where id = a.auth_id));
  return next throws_ok(v_aufruf, '23514', v_meldung, 'Eine gesperrte Person auch nicht');
  update public.personen set gesperrt_am = null where id = a.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;
  return next throws_ok(v_aufruf, '23514', v_meldung, 'Nach dem Austritt auch nicht, es entsteht keine neue Mitgliedschaft');
  return next is((select count(*) from public.rollen), 0::bigint, 'Nach allen Versuchen hat niemand eine Rolle');
end; $f$;

/** Sind die Mitglieder schon übernommen, gilt die vorhandene Person samt Mitgliedschaft. */
create or replace function tests.test_erstes_verwaltungskonto_vorhandene_person()
returns setof text language plpgsql as $f$
declare v_konto uuid := tests.ohne_verwaltung('schon@example.com'); v_person uuid;
begin
  insert into public.personen (vorname, nachname, email) values ('Sina', 'Schon', 'Schon@example.com')
  returning id into v_person;
  insert into public.mitgliedschaften (person_id, nummer, beginn) values (v_person, 'T-4711', '2010-01-01');

  return next is(private.erstes_verwaltungskonto('schon@example.com', 'Anders', 'Geschrieben', '2020-01-01', 'vorstand'), v_person,
    'Die vorhandene Person bekommt das Konto');
  return next results_eq(
    format($$ select p.vorname, p.auth_user_id, m.nummer, m.beginn from public.personen p
              join public.mitgliedschaften m on m.person_id = p.id where p.id = %L $$, v_person),
    format($$ values ('Sina'::text, %L::uuid, 'T-4711'::text, '2010-01-01'::date) $$, v_konto),
    'Name, Nummer und Beginn bleiben');
end; $f$;

/** Kein Client und auch nicht der Dienstschlüssel ruft die Funktion auf. */
create or replace function tests.test_erstes_verwaltungskonto_rechte()
returns setof text language plpgsql as $f$
declare v_rolle text;
begin
  foreach v_rolle in array array['anon', 'authenticated', 'service_role'] loop
    return next ok(not has_function_privilege(v_rolle,
      'private.erstes_verwaltungskonto(text, text, text, date, public.rolle)', 'execute'), v_rolle || ' darf nicht');
  end loop;
end; $f$;
