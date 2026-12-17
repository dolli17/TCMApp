-- ===========================================================================
-- Grundlagen: Helfer der Suite, Rechte an Tabellen und Funktionen, Protokoll,
-- Benachrichtigungen
--
-- Die Dateien unter tests/ definieren nur Funktionen. Ausgeführt werden sie in
-- 99_runtests.sql, jede in einer eigenen Transaktion, die danach
-- zurückgerollt wird.
--
-- Rollenwechsel wie PostgREST: request.jwt.claims und role. Nach dem Wechsel
-- auf authenticated oder anon gibt es keinen Zugriff mehr auf das Schema
-- tests; Helfer deshalb vorher aufrufen und zurück mit
--   perform set_config('role', 'postgres', true);
--
-- Übernommen aus alt/01_constraints.sql, alt/02_rls.sql, alt/04_mitglieder.sql
-- und alt/38_verwaltungsprotokoll.sql, soweit es Personen, Rollen und
-- Einstellungen betrifft.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Eine Anmeldung in auth.users, wie sie member-login vor der Person anlegt. */
create or replace function tests.anmeldung(p_email text default null)
returns uuid
language plpgsql as $f$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v_id, lower(coalesce(p_email, 'konto-' || v_id::text || '@example.com')),
          'authenticated', 'authenticated');
  return v_id;
end; $f$;

/**
 * Eine Person für einen Test. Vorgabe: erwachsen, mit Zugang, Mitglied mit
 * laufender Mitgliedschaft und abgeschlossenem Onboarding.
 */
create or replace function tests.person(
  p_vorname      text default 'Test',
  p_rolle        public.rolle default null,
  p_zugang       boolean default true,
  p_mitglied     boolean default true,
  p_geburtsdatum date default '1980-01-01'
)
returns table (person_id uuid, auth_id uuid)
language plpgsql as $f$
#variable_conflict use_column
declare
  v_kurz  text := substr(gen_random_uuid()::text, 1, 8);
  v_email text := 'test-' || v_kurz || '@example.com';
  v_auth  uuid;
  v_id    uuid;
begin
  if p_zugang then
    v_auth := tests.anmeldung(v_email);
  end if;

  insert into public.personen (vorname, nachname, auth_user_id, email, geburtsdatum,
                               onboarding_abgeschlossen_am)
  values (p_vorname, 'Tester ' || v_kurz, v_auth,
          case when p_zugang then v_email end, p_geburtsdatum,
          case when p_mitglied then now() end)
  returning id into v_id;

  if p_mitglied then
    insert into public.mitgliedschaften (person_id, nummer, beginn)
    values (v_id, 'T-' || v_kurz, private.heute() - 365);
  end if;

  if p_rolle is not null then
    insert into public.rollen (person_id, rolle) values (v_id, p_rolle);
  end if;

  return query select v_id, v_auth;
end; $f$;

/**
 * Ein Kind mit gültiger Vertretung durch p_vertreter und laufender
 * Mitgliedschaft, für die p_vertreter zahlt. Vorgabe: zehn Jahre alt, ohne
 * Zugang und ohne E-Mail-Adresse.
 */
create or replace function tests.kind(
  p_vertreter    uuid,
  p_zugang       boolean default false,
  p_geburtsdatum date default null
)
returns table (person_id uuid, auth_id uuid)
language plpgsql as $f$
#variable_conflict use_column
declare
  v_geb  date := coalesce(p_geburtsdatum, (private.heute() - interval '10 years')::date);
  v_k    record;
begin
  select * into v_k from tests.person('Kind', null, p_zugang, true, v_geb) limit 1;
  update public.mitgliedschaften set zahler_id = p_vertreter where person_id = v_k.person_id;
  insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
  values (p_vertreter, v_k.person_id, (v_geb + interval '18 years')::date);
  return query select v_k.person_id, v_k.auth_id;
end; $f$;

/** Als angemeldetes Konto handeln, ohne Kopf x-tcm-person. */
create or replace function tests.act_as(p_auth_id uuid)
returns void
language plpgsql as $f$
begin
  perform set_config('request.headers', null, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_auth_id::text, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end; $f$;

/** Als angemeldetes Konto für eine andere Person handeln (Kopf x-tcm-person). */
create or replace function tests.act_as_fuer(p_auth_id uuid, p_kopf text)
returns void
language plpgsql as $f$
begin
  perform set_config('role', 'postgres', true);
  perform tests.act_as(p_auth_id);
  perform set_config('request.headers', json_build_object('x-tcm-person', p_kopf)::text, true);
end; $f$;

/** Als nicht angemeldeter Besucher. */
create or replace function tests.act_as_anon()
returns void
language plpgsql as $f$
begin
  perform set_config('request.headers', null, true);
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'anon', true);
end; $f$;

/**
 * Nur die Anmeldung setzen, die Datenbankrolle bleibt postgres. So lassen sich
 * Hilfsfunktionen in private aus Sicht eines Kontos aufrufen, ohne ihnen
 * execute für authenticated zu geben.
 */
create or replace function tests.als(p_auth_id uuid, p_kopf text default null)
returns void
language plpgsql as $f$
begin
  perform set_config('request.jwt.claims',
    case when p_auth_id is not null
         then json_build_object('sub', p_auth_id::text, 'role', 'authenticated')::text end, true);
  perform set_config('request.headers',
    case when p_kopf is not null then json_build_object('x-tcm-person', p_kopf)::text end, true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Vollständigkeit der Rechte
-- ---------------------------------------------------------------------------

/** Keine Tabelle in public ohne RLS oder ohne Policy (aus alt/02_rls.sql). */
create or replace function tests.test_rls_auf_allen_tabellen()
returns setof text language plpgsql as $f$
declare v_ohne text; v_ohne_policy text;
begin
  select string_agg(c.relname, ', ' order by c.relname) into v_ohne
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;

  return next is(v_ohne, null,
    'Alle Tabellen in public haben RLS' || coalesce(' (ohne: ' || v_ohne || ')', ''));

  select string_agg(c.relname, ', ' order by c.relname) into v_ohne_policy
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
    and not exists (select 1 from pg_policy p where p.polrelid = c.oid);

  return next is(v_ohne_policy, null,
    'Keine Tabelle hat RLS ohne Policy' || coalesce(' (betroffen: ' || v_ohne_policy || ')', ''));
end; $f$;

/** Spezifikation 1.4: authenticated und anon bekommen nie insert, update, delete. */
create or replace function tests.test_kein_schreibrecht_fuer_clients()
returns setof text language plpgsql as $f$
declare v_recht text;
begin
  select string_agg(format('%s %s %s', g.grantee, g.privilege_type, g.table_name), ', ') into v_recht
  from information_schema.role_table_grants g
  where g.table_schema = 'public'
    and g.grantee in ('authenticated', 'anon', 'public')
    and g.privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE');
  return next is(v_recht, null, 'Kein Tabellenrecht zum Schreiben' || coalesce(' (' || v_recht || ')', ''));

  select string_agg(format('%s %s %s.%s', g.grantee, g.privilege_type, g.table_name, g.column_name), ', ')
    into v_recht
  from information_schema.column_privileges g
  where g.table_schema = 'public'
    and g.grantee in ('authenticated', 'anon', 'public')
    and g.privilege_type in ('INSERT', 'UPDATE');
  return next is(v_recht, null, 'Kein Spaltenrecht zum Schreiben' || coalesce(' (' || v_recht || ')', ''));

  -- Paket 2: Die aktiven Rechtstexte braucht das Antragsformular.
  select string_agg(format('%s %s %s', g.grantee, g.privilege_type, g.table_name), ', ') into v_recht
  from information_schema.role_table_grants g
  where g.table_schema = 'public' and g.grantee in ('anon', 'public');
  return next is(v_recht, 'anon SELECT rechtstexte',
    'anon liest nur die Rechtstexte' || coalesce(' (' || v_recht || ')', ''));
end; $f$;

/**
 * Pflichtpunkt 6: insert, update und delete als authenticated scheitern auf
 * allen sieben Tabellen, auch für jemanden mit vollen Rechten.
 */
create or replace function tests.test_kein_direkter_schreibzugriff()
returns setof text language plpgsql as $f$
declare
  m record; a record;
  v_tabelle text;
  v_konto uuid;
  v_wer text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;

  foreach v_wer in array array['Mitglied', 'Vorstand'] loop
    v_konto := case v_wer when 'Mitglied' then m.auth_id else a.auth_id end;
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_konto);

    foreach v_tabelle in array array['personen', 'mitgliedschaften', 'rollen', 'vertretungen',
                                     'einstellungen', 'protokoll', 'benachrichtigungen'] loop
      return next throws_ok(
        format('insert into public.%I default values', v_tabelle),
        '42501', null, format('%s: kein insert in %s', v_wer, v_tabelle));
      return next throws_ok(
        format('update public.%I set %I = %2$I', v_tabelle,
               case v_tabelle
                 when 'personen' then 'vorname'
                 when 'mitgliedschaften' then 'nummer'
                 when 'rollen' then 'rolle'
                 when 'vertretungen' then 'art'
                 when 'einstellungen' then 'wert'
                 when 'protokoll' then 'tabelle'
                 else 'titel'
               end),
        '42501', null, format('%s: kein update in %s', v_wer, v_tabelle));
      return next throws_ok(
        format('delete from public.%I', v_tabelle),
        '42501', null, format('%s: kein delete in %s', v_wer, v_tabelle));
    end loop;

    perform set_config('role', 'postgres', true);
  end loop;
end; $f$;

/** Keine Funktion in private für PUBLIC oder anon; authenticated nur, was Policies brauchen. */
create or replace function tests.test_private_nur_fuer_policies()
returns setof text language plpgsql as $f$
declare v_liste text;
begin
  select string_agg(p.proname, ', ' order by p.proname) into v_liste
  from pg_proc p
  where p.pronamespace = 'private'::regnamespace
    and (has_function_privilege('anon', p.oid, 'execute')
         or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                     where x.grantee = 0 and x.privilege_type = 'EXECUTE'));
  return next is(v_liste, null, 'Keine private Funktion für PUBLIC oder anon' || coalesce(' (' || v_liste || ')', ''));

  select string_agg(p.proname, ', ' order by p.proname) into v_liste
  from pg_proc p
  where p.pronamespace = 'private'::regnamespace
    and has_function_privilege('authenticated', p.oid, 'execute');
  -- Paket 5: belegung_sichtbar und darf_plaetze (Policies auf belegungen,
  -- mitspieler, plaetze, belegungsarten, serien); TCM-120:
  -- belegung_namen_sichtbar (Policy auf mitspieler).
  -- Paket 3: sieht_abrechnung_von (Policy auf forderungen) und
  -- sieht_abrechnung_der_mitgliedschaft (Policy auf beitragszuordnungen).
  return next is(v_liste,
    'belegung_namen_sichtbar, belegung_sichtbar, betroffene_person, darf_handeln_fuer, darf_plaetze, handelnde_person, hat_volle_rechte, heute, ist_mitglied, ist_theke, '
    || 'sieht_abrechnung_der_mitgliedschaft, sieht_abrechnung_von',
    'authenticated ruft aus private nur, was Policies brauchen');
end; $f$;

/** Jede eigene Funktion hat einen festen search_path (Abnahme, Abschnitt 8). */
create or replace function tests.test_funktionen_mit_search_path()
returns setof text language plpgsql as $f$
declare v_ohne text;
begin
  select string_agg(n.nspname || '.' || p.proname, ', ' order by n.nspname, p.proname) into v_ohne
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private')
    and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c in ('search_path=""', 'search_path='));
  return next is(v_ohne, null, 'Alle Funktionen haben den leeren search_path' || coalesce(' (ohne: ' || v_ohne || ')', ''));

  select string_agg(p.proname, ', ' order by p.proname) into v_ohne
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and not p.prosecdef;
  return next is(v_ohne, null, 'Alle RPCs sind security definer' || coalesce(' (nicht: ' || v_ohne || ')', ''));
end; $f$;

/** anon kommt an keine Tabelle und keine RPC (aus alt/02_rls.sql). */
create or replace function tests.test_anon_sieht_nichts()
returns setof text language plpgsql as $f$
declare v_tabelle text;
begin
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  foreach v_tabelle in array array['personen', 'mitgliedschaften', 'rollen', 'vertretungen',
                                   'einstellungen', 'protokoll', 'benachrichtigungen'] loop
    return next throws_ok(format('select count(*) from public.%I', v_tabelle),
      '42501', null, format('anon liest %s nicht', v_tabelle));
  end loop;
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Einstellungen
-- ---------------------------------------------------------------------------

create or replace function tests.test_einstellungen_lesen_nur_mitglieder()
returns setof text language plpgsql as $f$
declare m record; e record; n record;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into n from tests.person('Neu') limit 1;
  update public.personen set onboarding_abgeschlossen_am = null where id = n.person_id;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  -- Ohne Rücksicht auf die Reihenfolge: der Seed legt die Liste sortiert ab
  -- (docs/umbau/19-web-schluss.md, Schritt 1), die Migration nicht.
  return next is((select array_agg(x order by x) from public.einstellungen,
                         jsonb_array_elements_text(wert) x
                   where schluessel = 'minderjaehrige.erlaubt'),
    array['getraenke', 'plaetze_buchen', 'veranstaltungen'],
    'Ein Mitglied liest die Einstellungen, Startwert von minderjaehrige.erlaubt');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select count(*)::integer from public.einstellungen), 0,
    'Ohne Mitgliedschaft keine Einstellungen');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(n.auth_id);
  return next is((select count(*)::integer from public.einstellungen), 0,
    'Mit offenem Onboarding auch nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Protokoll (aus alt/04_mitglieder.sql und alt/38_verwaltungsprotokoll.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_protokoll_haelt_urheber_fest()
returns setof text language plpgsql as $f$
declare a record; b record; v_eintrag record;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into b from tests.person() limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.person_aendern_verwaltung(b.person_id, '{"mobil": "0170 9999999"}'::jsonb);
  perform set_config('role', 'postgres', true);

  select * into v_eintrag from public.protokoll
   where betrifft_id = b.person_id and tabelle = 'personen' and aktion = 'geaendert'
   order by id desc limit 1;

  return next is(v_eintrag.gehandelt_von, a.person_id, 'Das Protokoll hält fest, wer geändert hat');
  return next is(v_eintrag.gehandelt_als, a.auth_id, 'und mit welchem Konto');
  return next is(v_eintrag.aenderung -> 'mobil' ->> 'neu', '0170 9999999', 'Der neue Wert steht darin');
  return next ok(not (v_eintrag.aenderung ? 'geaendert_am'), 'Der Zeitstempel selbst nicht');
  return next ok(v_eintrag.kennung ? 'nachname', 'Die Kennfelder stehen darin');
end; $f$;

create or replace function tests.test_protokoll_ohne_leereintrag()
returns setof text language plpgsql as $f$
declare a record; v_vorher integer; v_nachher integer;
begin
  select * into a from tests.person() limit 1;
  select count(*) into v_vorher from public.protokoll where betrifft_id = a.person_id;
  update public.personen set vorname = vorname where id = a.person_id;
  select count(*) into v_nachher from public.protokoll where betrifft_id = a.person_id;
  return next is(v_nachher, v_vorher, 'Eine Änderung ohne fachlichen Inhalt erzeugt keinen Eintrag');
end; $f$;

create or replace function tests.test_protokoll_ohne_notizen()
returns setof text language plpgsql as $f$
declare a record; b record;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into b from tests.person() limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.mitgliedschaft_aendern(
    (select id from public.mitgliedschaften where person_id = b.person_id),
    '{"notizen": "Geheime Notiz", "spielrecht": "zweitverein"}'::jsonb);
  perform set_config('role', 'postgres', true);
  update public.personen set import_hinweise = 'Geheim', altdaten = '{"x": 1}' where id = b.person_id;

  return next ok(exists (select 1 from public.protokoll
                          where betrifft_id = b.person_id and aenderung ? 'spielrecht'),
    'Die übrigen Änderungen stehen im Protokoll');
  return next ok(not exists (select 1 from public.protokoll
                              where betrifft_id = b.person_id
                                and (aenderung ? 'notizen' or aenderung ? 'import_hinweise' or aenderung ? 'altdaten')),
    'Notizen, Importhinweise und Altdaten nicht');
end; $f$;

create or replace function tests.test_protokoll_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare a record; b record; v_eigen integer; v_admin integer;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person('Admin', 'vorstand') limit 1;
  update public.personen set mobil = '0170 1111111' where id = a.person_id;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  select count(*) into v_eigen from public.protokoll;
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  select count(*) into v_admin from public.protokoll where betrifft_id = a.person_id;
  perform set_config('role', 'postgres', true);

  return next is(v_eigen, 0, 'Ein Mitglied sieht keinen Eintrag, auch nicht die eigenen (S29)');
  return next cmp_ok(v_admin, '>', 0, 'Der Vorstand sieht sie');
end; $f$;

create or replace function tests.test_protokoll_einstellung_iban_maskiert()
returns setof text language plpgsql as $f$
declare v_diff jsonb;
begin
  insert into public.einstellungen (schluessel, wert, art, bezeichnung)
  values ('test.glaeubiger_iban', '"DE02120300000000202051"', 'text', 'Test');
  update public.einstellungen set wert = '"DE89370400440532013000"' where schluessel = 'test.glaeubiger_iban';

  select aenderung into v_diff from public.protokoll
   where tabelle = 'einstellungen' and kennung ->> 'schluessel' = 'test.glaeubiger_iban' and aktion = 'geaendert';
  return next is(v_diff -> 'wert' ->> 'neu', '***', 'Eine IBAN in den Einstellungen steht nur maskiert im Protokoll');
  return next ok(v_diff::text not like '%013000%', 'auch nicht in Teilen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Benachrichtigungen
-- ---------------------------------------------------------------------------

create or replace function tests.test_benachrichtigungen_nur_empfaenger()
returns setof text language plpgsql as $f$
declare e record; k record; f record; a record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  perform private.benachrichtigen(e.person_id, k.person_id, 'volljaehrig_bald', 'Titel', 'Über das Kind');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select betrifft_id from public.benachrichtigungen), k.person_id,
    'Der Empfänger sieht seine Nachricht und um wen es geht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  return next is((select count(*)::integer from public.benachrichtigungen), 0,
    'Die betroffene Person sieht die Nachricht an den Elternteil nicht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(f.auth_id);
  return next is((select count(*)::integer from public.benachrichtigungen), 0, 'Ein Fremder nicht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.benachrichtigungen), 0,
    'Auch der Vorstand liest nur seine eigenen');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Grundlagen sind eingespielt');
select * from extensions.finish();
