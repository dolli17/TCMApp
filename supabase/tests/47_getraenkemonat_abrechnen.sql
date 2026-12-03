-- ===========================================================================
-- Getränkemonat in einem Schritt abrechnen (TCM-66)
--
-- close_and_charge_billing_period schließt einen vergangenen Monat und macht
-- daraus in derselben Transaktion die Forderungen. Ein schon geschlossener
-- Monat (Altfall aus der Zeit der zwei Schritte) wird nur noch abgerechnet.
--
-- Fixture aus 11_forderungen.sql (fixture_alte_entnahme), aus 02_rls.sql
-- (fixture_user, act_as).
--
-- Merke: nach tests.act_as() besteht kein Zugriff mehr auf das Schema tests.
-- Die Rolle wird deshalb inline mit set_config zurückgesetzt.
-- ===========================================================================

/** Offener vergangener Monat: geschlossen und abgerechnet in einem Aufruf. */
create or replace function tests.test_monat_abrechnen_schliesst_und_rechnet_ab()
returns setof text language plpgsql as $f$
declare adm record; f record; v record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into f from tests.fixture_alte_entnahme(2019, 2, 320) limit 1;

  perform tests.act_as(adm.auth_id);
  select * into v from public.close_and_charge_billing_period(2019, 2, null);
  perform set_config('role', 'postgres', true);

  return next is(v.erzeugt, 1, 'Eine Forderung je Mitglied mit Entnahmen');
  return next is(v.summe_cents, 320, 'mit der Summe des Monats');
  return next is(
    (select status::text from public.billing_periods where id = f.period_id),
    'charged', 'Der Monat steht danach auf abgerechnet');
  return next ok(
    (select closed_at is not null and closed_by = adm.member_id and charged_at is not null
       from public.billing_periods where id = f.period_id),
    'Geschlossen und abgerechnet sind beide vermerkt, mit dem, der geschlossen hat');
  return next is(
    (select amount_cents from public.charges
      where member_id = f.member_id and kind = 'drinks' and period_label = '2019-02'),
    320, 'Die Forderung trägt den Betrag des Mitglieds');
  return next ok(
    exists (select 1 from public.change_log
             where table_name = 'charges' and action = 'event'
               and ereignis = 'monatsabrechnung'
               and (kenn ->> 'jahr')::integer = 2019 and (kenn ->> 'monat')::integer = 2),
    'Das Verwaltungsprotokoll hält die Abrechnung als Sammeleintrag fest');
end; $f$;

/** Altfall: ein schon geschlossener Monat wird nur noch abgerechnet. */
create or replace function tests.test_monat_abrechnen_geschlossener_monat()
returns setof text language plpgsql as $f$
declare adm record; f record; v record; v_geschlossen timestamptz;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into f from tests.fixture_alte_entnahme(2019, 3) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.close_billing_period(2019, 3);
  perform set_config('role', 'postgres', true);
  select closed_at into v_geschlossen from public.billing_periods where id = f.period_id;

  perform tests.act_as(adm.auth_id);
  select * into v from public.close_and_charge_billing_period(2019, 3, null);
  perform set_config('role', 'postgres', true);

  return next is(v.erzeugt, 1, 'Der geschlossene Monat wird abgerechnet');
  return next is(
    (select status::text from public.billing_periods where id = f.period_id),
    'charged', 'und steht danach auf abgerechnet');
  return next is(
    (select closed_at from public.billing_periods where id = f.period_id),
    v_geschlossen, 'Der Zeitpunkt des Schließens bleibt, wie er war');
end; $f$;

/** Der laufende Monat lässt sich nicht abrechnen. */
create or replace function tests.test_monat_abrechnen_nicht_laufender_monat()
returns setof text language plpgsql as $f$
declare adm record; v_jahr integer; v_monat integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_jahr  := extract(year  from (now() at time zone 'Europe/Berlin'))::integer;
  v_monat := extract(month from (now() at time zone 'Europe/Berlin'))::integer;

  insert into public.billing_periods (year, month) values (v_jahr, v_monat)
  on conflict (year, month) do nothing;

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    format('select public.close_and_charge_billing_period(%L, %L, null)', v_jahr, v_monat),
    '22023', null,
    'Der laufende Monat lässt sich nicht abrechnen - an der Theke wird noch gebucht');
  perform set_config('role', 'postgres', true);

  return next is(
    (select status::text from public.billing_periods where year = v_jahr and month = v_monat),
    'open', 'Der laufende Monat bleibt offen');
end; $f$;

/** Ein zweiter Aufruf erzeugt keine doppelten Forderungen. */
create or replace function tests.test_monat_abrechnen_zweimal_erzeugt_nichts()
returns setof text language plpgsql as $f$
declare adm record; f record; v record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into f from tests.fixture_alte_entnahme(2019, 4) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.close_and_charge_billing_period(2019, 4, null);
  select * into v from public.close_and_charge_billing_period(2019, 4, null);
  perform set_config('role', 'postgres', true);

  return next is(v.erzeugt, 0, 'Der zweite Aufruf erzeugt keine Forderung mehr');
  return next is(
    (select count(*)::integer from public.charges
      where member_id = f.member_id and kind = 'drinks' and period_label = '2019-04'),
    1, 'Es bleibt bei einer Forderung für den Monat');
end; $f$;

/** Ohne Rechte: ein Mitglied rechnet nichts ab, der Monat bleibt offen. */
create or replace function tests.test_monat_abrechnen_nur_admin()
returns setof text language plpgsql as $f$
declare u record; f record;
begin
  select * into f from tests.fixture_alte_entnahme(2019, 5) limit 1;
  select * into u from tests.fixture_user() limit 1;

  perform tests.act_as(u.auth_id);
  return next throws_ok(
    'select public.close_and_charge_billing_period(2019, 5, null)', '42501', null,
    'Ein normales Mitglied rechnet keinen Getränkemonat ab');
  perform set_config('role', 'postgres', true);

  return next is(
    (select status::text from public.billing_periods where id = f.period_id),
    'open', 'Der Monat bleibt offen');
  return next is(
    (select count(*)::integer from public.charges where kind = 'drinks' and period_label = '2019-05'),
    0, 'und es entsteht keine Forderung');
end; $f$;

/** Ein Monat ohne Abrechnungszeitraum: klare Meldung statt stiller Erfolg. */
create or replace function tests.test_monat_abrechnen_ohne_zeitraum()
returns setof text language plpgsql as $f$
declare adm record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  delete from public.billing_periods where year = 2019 and month = 6;

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    'select public.close_and_charge_billing_period(2019, 6, null)', 'P0002', null,
    'Ohne Abrechnungszeitraum gibt es nichts abzurechnen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Der Fälligkeitstag geht an die Forderung. */
create or replace function tests.test_monat_abrechnen_mit_faelligkeit()
returns setof text language plpgsql as $f$
declare adm record; f record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into f from tests.fixture_alte_entnahme(2019, 7) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.close_and_charge_billing_period(2019, 7, date '2019-08-15');
  perform set_config('role', 'postgres', true);

  return next is(
    (select due_date from public.charges
      where member_id = f.member_id and kind = 'drinks' and period_label = '2019-07'),
    date '2019-08-15', 'Die Forderung trägt den mitgegebenen Fälligkeitstag');
end; $f$;

/** Ohne Anmeldung ist die Funktion nicht einmal aufrufbar. */
create or replace function tests.test_monat_abrechnen_nicht_fuer_anon()
returns setof text language plpgsql as $f$
begin
  return next ok(
    not has_function_privilege('anon', 'public.close_and_charge_billing_period(integer, integer, date)', 'execute'),
    'anon darf close_and_charge_billing_period nicht ausführen');
  return next ok(
    has_function_privilege('authenticated', 'public.close_and_charge_billing_period(integer, integer, date)', 'execute'),
    'angemeldete Konten schon; die Funktion prüft die Rolle selbst');
end; $f$;

-- Diese Datei definiert nur Testfunktionen; ausgeführt werden sie in
-- 99_runtests.sql. Ohne Plan hält pg_prove die Datei für kaputt.
select extensions.plan(1);
select extensions.pass('Tests für das Abrechnen eines Getränkemonats sind eingespielt');
select * from extensions.finish();
