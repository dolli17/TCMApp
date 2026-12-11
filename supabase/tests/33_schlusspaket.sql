-- ===========================================================================
-- Schlusspaket vor der Gesamtprüfung (docs/umbau/23-schluss.md, Z1;
-- 20270101003100_schluss.sql)
--
--   Z-a  test_schluss_zustimmung_fuer_alle_bleibt,
--        test_schluss_zustimmung_von_anderen_wird_ersetzt
--   Z-b  test_schluss_personen_anzahl, test_schluss_personen_anzahl_ohne_grenze,
--        test_schluss_personen_anzahl_abgewiesen
--
-- Die Hilfen tests.person, tests.kind, tests.act_as (01), tests.texte,
-- tests.zustimmen (04), tests.beitragsart (08), tests.mandat (11) und
-- tests.ausgetreten (32) stehen in den Dateien davor.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Z-a Zustimmungen nur für Texte der Mitglieder erneuern
-- ---------------------------------------------------------------------------

create or replace function tests.test_schluss_zustimmung_fuer_alle_bleibt()
returns setof text language plpgsql as $f$
declare a record; p record; v_art uuid; v_alt_alle timestamptz; v_alt_mitglieder timestamptz;
begin
  perform tests.texte();
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into p from tests.ausgetreten() limit 1;
  v_art := tests.beitragsart();
  select erteilt_am into v_alt_alle from public.zustimmungen where person_id = p.person_id and code = 't_datenschutz';
  select erteilt_am into v_alt_mitglieder from public.zustimmungen where person_id = p.person_id and code = 't_satzung';

  perform tests.act_as(a.auth_id);
  perform public.mitgliedschaft_anlegen(p.person_id, private.heute(), v_art);
  perform set_config('role', 'postgres', true);

  -- Die Person stimmt nach der Wiederaufnahme beiden Texten erneut zu.
  perform tests.act_as(p.auth_id);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform set_config('role', 'postgres', true);

  return next is((select erteilt_am from public.zustimmungen where person_id = p.person_id and code = 't_datenschutz'),
    v_alt_alle, 'Ein Text für alle: der Zeitpunkt der früheren Zustimmung bleibt stehen');
  return next ok((select erteilt_am > v_alt_mitglieder from public.zustimmungen where person_id = p.person_id and code = 't_satzung'),
    'Ein Text für Mitglieder: die Zustimmung wird erneuert');
  return next is(private.offene_rechtstexte(p.person_id), '{}'::text[], 'Danach ist nichts offen');
  return next is((select count(*)::integer from public.zustimmungen where person_id = p.person_id), 2,
    'eine Zeile je Text und Fassung');
end; $f$;

create or replace function tests.test_schluss_zustimmung_von_anderen_wird_ersetzt()
returns setof text language plpgsql as $f$
declare e record; p record;
begin
  perform tests.texte();
  select * into e from tests.person('Eva') limit 1;
  select * into p from tests.person('Paula') limit 1;
  -- Früher hat der Elternteil zugestimmt (vor dem 18. Geburtstag).
  perform tests.zustimmen(p.person_id, e.person_id);
  update public.zustimmungen set erteilt_am = now() - interval '400 days' where person_id = p.person_id;

  perform tests.act_as(p.auth_id);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform set_config('role', 'postgres', true);

  -- Der Zweig erteilt_von gilt weiter für alle Texte, auch ohne Wiederaufnahme.
  return next is((select count(*)::integer from public.zustimmungen
                   where person_id = p.person_id and erteilt_von = p.person_id and erteilt_am > now() - interval '1 day'), 2,
    'Beide Zustimmungen gehen auf die Person selbst über, auch die zum Text für alle');
end; $f$;

-- ---------------------------------------------------------------------------
-- Z-b Zahl der Liste „Ohne Mandat“
-- ---------------------------------------------------------------------------

create or replace function tests.test_schluss_personen_anzahl()
returns setof text language plpgsql as $f$
declare a record; m record; o record; e record; k record; v_filter text;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person('Mitmandat') limit 1;
  perform tests.mandat(m.person_id);
  select * into o from tests.person('Ohnemandat') limit 1;
  select * into e from tests.person('Eltern') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;

  perform tests.act_as(a.auth_id);
  -- Je Filter dieselbe Zahl wie die Liste (unter der Grenze von 1000 Zeilen).
  foreach v_filter in array array['mitglieder', 'ausgetreten', 'ohne_mitgliedschaft', 'gesperrt', 'ohne_mandat', 'alle'] loop
    return next is(public.personen_anzahl(v_filter),
      (select count(*)::integer from public.personen_uebersicht(v_filter, null, 1000)),
      format('Filter %s: so viele wie in der Liste', v_filter));
  end loop;
  -- Mit Suche wie die Liste mit Suche.
  return next is(public.personen_anzahl('ohne_mandat', 'Ohnemandat'), 1, 'mit Suche: nur die gesuchte Person');
  return next is(public.personen_anzahl('ohne_mandat', 'Mitmandat'), 0, 'wer ein Mandat hat, zählt nicht');
  return next is(public.personen_anzahl('ohne_mandat', 'Eltern'), 1, 'der Zahler des Kindes zählt einmal');
  return next is(public.personen_anzahl('ohne_mandat', 'gibt es nicht'), 0, 'unbekannte Suche: keine');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_schluss_personen_anzahl_ohne_grenze()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  -- 1001 Mitglieder ohne Mandat, die für sich selbst zahlen.
  with neu as (
    insert into public.personen (vorname, nachname, onboarding_abgeschlossen_am)
    select 'Viele', 'Grenze ' || lpad(g::text, 4, '0'), now() from generate_series(1, 1001) g
    returning id, nachname
  )
  insert into public.mitgliedschaften (person_id, nummer, beginn)
  select id, 'G-' || right(nachname, 4), private.heute() - 30 from neu;

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.personen_uebersicht('ohne_mandat', 'Viele Grenze', 5000)), 1000,
    'Die Liste endet bei 1000 Zeilen');
  return next is(public.personen_anzahl('ohne_mandat', 'Viele Grenze'), 1001, 'Die Zahl zählt ohne diese Grenze');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_schluss_personen_anzahl_abgewiesen()
returns setof text language plpgsql as $f$
declare a record; m record; pw record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person('Mia') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;

  return next tests.als_wirft(m.auth_id, $$select public.personen_anzahl('ohne_mandat')$$,
    '42501', null, 'Ein Mitglied darf nicht zählen');
  return next tests.als_wirft(pw.auth_id, $$select public.personen_anzahl('ohne_mandat')$$,
    '42501', null, 'der Platzwart auch nicht');
  return next tests.als_wirft(a.auth_id, $$select public.personen_anzahl('unbekannt')$$,
    '22023', 'Unbekannter Filter: unbekannt.', 'Unbekannter Filter');
  -- personen_uebersicht prüft den Filter weiter selbst, auch bei einer Grenze von 0.
  return next tests.als_wirft(a.auth_id, $$select count(*) from public.personen_uebersicht('unbekannt', null, 0)$$,
    '22023', 'Unbekannter Filter: unbekannt.', 'Die Liste weist einen unbekannten Filter ab, auch mit Grenze 0');
  return next tests.als_wirft(a.auth_id, $$select count(*) from public.personen_uebersicht('unbekannt')$$,
    '22023', 'Unbekannter Filter: unbekannt.', 'Die Liste weist einen unbekannten Filter ab');

  perform tests.act_as_anon();
  return next throws_ok($$select public.personen_anzahl('ohne_mandat')$$, '42501', null, 'anon wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Schlusspakets sind eingespielt');
select * from extensions.finish();
