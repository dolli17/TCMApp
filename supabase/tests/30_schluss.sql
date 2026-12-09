-- ===========================================================================
-- Schlussprüfungen über den ganzen Stand (docs/umbau/08-uebriges.md, 9.3)
--
-- Schon in 01_grundlagen.sql, für alle Tabellen und Funktionen:
--   jede Tabelle hat RLS               test_rls_auf_allen_tabellen
--   kein Schreibrecht für Clients      test_kein_schreibrecht_fuer_clients
--   search_path = '' überall           test_funktionen_mit_search_path
--   private nur die Liste aus Paket 1  test_private_nur_fuer_policies
-- Die Liste der RPCs je Rolle steht in 03_personen.sql (test_rpcs_rechte),
-- jede Art im Katalog in 28_benachrichtigungen.sql (test_jede_art_im_katalog).
--
-- Hier:
--   test_anon_abgewiesen                   jede RPC weist anon ab, außer der Liste
--   test_kuenftige_objekte_ohne_rechte     neue Funktionen und Tabellen bekommen keine Rechte
--   test_kein_current_date                 kein current_date und kein now()::date
--   test_keine_umschreibungen              keine ae/oe/ue/ss in Meldungen und Texten
--   test_freitext_laengen                  jeder Freitext hat eine Längenregel
--   test_gelesene_einstellungen_vorhanden  jede gelesene Einstellung gibt es
--   test_sammelmodus_nur_in_laeufen        den Sammelmodus setzen nur feste RPCs
--
-- Übernommen aus alt/34_haertung_welle4.sql (private nicht für PUBLIC, auch
-- künftig; Freitexte), alt/35_haertung_welle5.sql (kein current_date),
-- alt/36_pgtap_luecken.sql (keine Einstellung mit frei gewähltem Namen),
-- alt/37_umlaute.sql und alt/38_verwaltungsprotokoll.sql (Sammelmodus).
-- ===========================================================================

/** Quelltext ohne Kommentare. */
create or replace function tests.ohne_kommentare(p_s text)
returns text
language sql immutable as $f$
  select regexp_replace(regexp_replace(p_s, '/\*.*?\*/', '', 'g'), '--[^\n]*', '', 'g');
$f$;

/** Alle Zeichenketten in Funktionen aus public und private, die wie Text für Menschen aussehen. */
create or replace function tests.texte_der_funktionen()
returns table (funktion text, text text)
language sql as $f$
  select p.oid::regprocedure::text, m[1]
  from pg_proc p, regexp_matches(tests.ohne_kommentare(p.prosrc), '''((?:[^'']|'''')*)''', 'g') m
  where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prolang <> 13
    and m[1] ~ ' ' and m[1] ~ '[A-Za-zÄÖÜäöüß]{3}';
$f$;

create or replace function tests.test_anon_abgewiesen()
returns setof text language plpgsql as $f$
declare r record; v_fehler text[] := '{}';
begin
  -- Ausnahmen: Paket 2 (Bestätigungslink aus der Antragsmail), Paket 3
  -- (Beitragsarten im Formular).
  for r in
    select p.oid::regprocedure::text as sig, p.proname, p.proretset, p.pronargs
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      and p.proname not in ('antrag_bestaetigen', 'antrag_bestaetigung_stand', 'antrag_optionen')
  loop
    perform tests.act_as_anon();
    begin
      execute format('select %s public.%I(%s)', case when r.proretset then '* from' else '' end, r.proname,
                     coalesce((select string_agg('null', ', ') from generate_series(1, r.pronargs)), ''));
      v_fehler := v_fehler || r.sig;
    exception when insufficient_privilege then
      null;
    when others then
      v_fehler := v_fehler || (r.sig || ': ' || sqlstate);
    end;
    perform set_config('role', 'postgres', true);
  end loop;
  return next is(v_fehler, '{}'::text[], 'Jede RPC in public weist anon ab, außer der Liste');
end; $f$;

create or replace function tests.test_kuenftige_objekte_ohne_rechte()
returns setof text language plpgsql as $f$
begin
  create function private.zz_neu() returns integer language sql as 'select 1';
  create function public.zz_neu() returns integer language sql as 'select 1';
  create table public.zz_neu (id integer);
  return next ok(not has_function_privilege('anon', 'private.zz_neu()', 'execute')
                 and not has_function_privilege('authenticated', 'private.zz_neu()', 'execute')
                 and not exists (select 1 from aclexplode((select proacl from pg_proc where oid = 'private.zz_neu()'::regprocedure)) a
                                  where a.grantee = 0),
    'Eine neue Funktion in private ist für niemanden ausführbar, auch nicht für PUBLIC');
  return next ok(not has_function_privilege('anon', 'public.zz_neu()', 'execute')
                 and not has_function_privilege('authenticated', 'public.zz_neu()', 'execute'),
    'Eine neue Funktion in public auch nicht');
  return next ok(not has_table_privilege('anon', 'public.zz_neu', 'select,insert,update,delete')
                 and not has_table_privilege('authenticated', 'public.zz_neu', 'select,insert,update,delete'),
    'Eine neue Tabelle hat keine Rechte für Clients');
end; $f$;

create or replace function tests.test_kein_current_date()
returns setof text language plpgsql as $f$
begin
  return next is(
    (select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text)
       from pg_proc p
      where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
        and (tests.ohne_kommentare(p.prosrc) ~* '\mcurrent_date\M|\mnow\(\)\s*::\s*date|\mlocaltimestamp\M'
             or pg_get_expr(p.proargdefaults, 0) ~* '\mcurrent_date\M')),
    null, 'Keine Funktion nimmt current_date oder now()::date als heute');
  return next is(
    (select array_agg(c.relname || '.' || a.attname order by c.relname || '.' || a.attname)
       from pg_attrdef d
       join pg_class c on c.oid = d.adrelid
       join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
      where c.relnamespace in ('public'::regnamespace, 'private'::regnamespace)
        and pg_get_expr(d.adbin, d.adrelid) ~* '\mcurrent_date\M|now\(\)\)?::date'),
    null, 'Kein Standardwert');
  return next is(
    (select array_agg(conname::text order by conname::text)
       from pg_constraint
      where connamespace in ('public'::regnamespace, 'private'::regnamespace)
        and pg_get_constraintdef(oid) ~* '\mcurrent_date\M|now\(\)\)?::date'),
    null, 'Keine Prüfung');
end; $f$;

create or replace function tests.test_keine_umschreibungen()
returns setof text language plpgsql as $f$
declare
  -- Wörter mit ae, oe, ue, die richtig geschrieben sind.
  c_erlaubt constant text := '^(dauer|neu(e|en|er|es|em)?|zuerst|aktuell\w*|steuer\w*|feuer\w*|bauer\w*|abenteuer\w*|quelle\w*|poet\w*)$';
  -- Umschreibungen von ß, die es geben könnte.
  c_ss constant text := '\m(strasse\w*|weiss|schliess\w*|gross\w*|gruess\w*|heiss\w*|fuss\w*|aeusser\w*|massnahm\w*|regelmaessig\w*|gemaess|ausser|draussen|beissen|giess\w*)\M';
begin
  return next is(
    (select array_agg(distinct w order by w) from tests.texte_der_funktionen() t,
       lateral regexp_matches(t.text, '\m([A-Za-zÄÖÜäöüß]*(ae|oe|ue|Ae|Oe|Ue)[A-Za-zÄÖÜäöüß]*)\M', 'g') x(m),
       lateral (select x.m[1] as w) y
      where lower(w) !~ c_erlaubt),
    null, 'Keine Meldung und kein Text schreibt ae, oe, ue statt Umlaut');
  return next is(
    (select array_agg(distinct m[1] order by m[1]) from tests.texte_der_funktionen() t,
       lateral regexp_matches(lower(t.text), c_ss, 'g') m),
    null, 'und keiner ss statt ß');
  return next is(
    (select array_agg(x order by x) from (
       select schluessel || ': ' || bezeichnung || ' ' || coalesce(beschreibung, '') as x from public.einstellungen
       union all select art || ': ' || bezeichnung from public.benachrichtigungsarten
       union all select code || ': ' || name || ' ' || beschreibung from public.merkmalsarten) t
      where lower(split_part(x, ': ', 2)) ~ ('\m\w*(ae|oe|ue)\w*\M')
        and not exists (select 1 from regexp_matches(lower(split_part(x, ': ', 2)), '\m(\w*(ae|oe|ue)\w*)\M', 'g') m
                         where m[1] ~ c_erlaubt)),
    null, 'Bezeichnungen der Einstellungen, Benachrichtigungen und Merkmale mit Umlauten');
  return next is((select bezeichnung from public.einstellungen where schluessel = 'buchung.oeffnung'), 'Spielbeginn am Morgen',
    'Stichprobe Einstellung');
  return next is(private.fehlende_stammdaten(date '1990-01-01', 'weiblich', null, '77815', 'Bühl', '1', null),
    array['Straße'], 'Stichprobe Pflichtfeld: Straße mit ß');
end; $f$;

create or replace function tests.test_freitext_laengen()
returns setof text language plpgsql as $f$
begin
  -- Ausnahmen: Werte, die kein Mensch eintippt. Sie kommen aus der Datenbank
  -- selbst (Kennung, Hash, Kopie aus den Einstellungen oder dem Mandat) oder
  -- verweisen per Fremdschlüssel (zustimmungen.code).
  return next is(
    (select array_agg(c.relname || '.' || a.attname order by c.relname || '.' || a.attname)
       from pg_attribute a join pg_class c on c.oid = a.attrelid
      where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
        and a.atttypid in ('text'::regtype, 'citext'::regtype, 'varchar'::regtype)
        and c.relname || '.' || a.attname not in (
          'einzuege.glaeubiger_id', 'einzuege.pain_version', 'lastschriften.kennung', 'lastschriften.mandatsreferenz',
          'mitgliedsantraege.token_hash', 'zustimmungen.code')
        and not exists (select 1 from pg_constraint k
                         where k.conrelid = c.oid and k.contype = 'c' and a.attnum = any (k.conkey)
                           and pg_get_constraintdef(k.oid) ~* '(char_length|length|~|\m in \(|= any)')),
    null, 'Jeder Freitext hat eine Längenregel');
  return next throws_ok($$update public.personen set vorname = repeat('x', 101) where id = (select id from public.personen limit 1)$$,
    '23514', null, 'Stichprobe: Vorname mit 101 Zeichen');
end; $f$;

create or replace function tests.test_gelesene_einstellungen_vorhanden()
returns setof text language plpgsql as $f$
begin
  return next is(
    (select array_agg(distinct m[1] order by m[1])
       from pg_proc p, regexp_matches(tests.ohne_kommentare(p.prosrc), '''([a-z_]+\.[a-z_]+)''', 'g') m
      where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prolang <> 13
        and split_part(m[1], '.', 1) not in ('private', 'public', 'request', 'tcm', 'auth', 'extensions', 'net', 'vault', 'cron')
        and not exists (select 1 from public.einstellungen e where e.schluessel = m[1])),
    null, 'Jede Einstellung, die eine Funktion liest, gibt es (alt/04: Startwerte)');
end; $f$;

create or replace function tests.test_sammelmodus_nur_in_laeufen()
returns setof text language plpgsql as $f$
begin
  return next is(
    (select array_agg(p.proname::text order by p.proname::text collate "C") from pg_proc p
      where p.pronamespace = 'public'::regnamespace and p.prosrc like '%tcm.protokoll_sammel%'),
    array['arbeitsdienst_abrechnen', 'einzug_eingereicht', 'serie_aendern', 'serie_anlegen', 'serie_beenden',
          'sperrung_aendern', 'sperrung_anlegen'],
    'Den Sammelmodus setzen nur diese RPCs (nach der Prüfung der Rechte, siehe test_sammelmodus_erst_nach_rechten)');
  return next is(
    (select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text) from pg_proc p
      where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
        and tests.ohne_kommentare(p.prosrc) ~ 'set_config\s*\(\s*[^''\s]'),
    null, 'Keine Funktion setzt eine Einstellung mit frei gewähltem Namen');
  return next ok(not exists (select 1 from pg_proc p where p.pronamespace in ('public'::regnamespace, 'graphql_public'::regnamespace)
                               and p.proname in ('set_config', 'protokoll_sammel')),
    'set_config ist über die API nicht erreichbar');
end; $f$;

select extensions.plan(1);
select extensions.pass('Schlussprüfungen sind eingespielt');
select * from extensions.finish();
