-- ===========================================================================
-- Platzwart: Rechte an den Plaetzen, aber keine Verwaltung
--
-- Der Platzwart darf, was kurzfristig am Platz passiert: sperren und
-- aufheben, Serien pflegen, fremde Buchungen stornieren und ihre Besetzung
-- aendern. Plaetze, Buchungsarten, Einstellungen und Rollen bleiben bei
-- Vorstand und App Admin. Ein einfaches Mitglied darf von alledem nichts.
--
-- Wie in den anderen Dateien werden hier nur Funktionen definiert; ausgefuehrt
-- werden sie in 99_runtests.sql.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Sperren
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Serien
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Fremde Buchungen
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Was der Platzwart nicht darf
-- ---------------------------------------------------------------------------

create or replace function tests.test_platzwart_keine_verwaltung()
returns setof text language plpgsql as $f$
declare p record; x record; v_court uuid := tests.fixture_court();
begin
  select * into p from tests.fixture_user('groundskeeper', 'Platzwart') limit 1;
  select * into x from tests.fixture_user(null, 'Fremd') limit 1;
  perform tests.act_as(p.auth_id);

  return next ok(not public.am_i_admin(), 'Der Platzwart gilt nicht als Admin');

  return next throws_ok('select public.upsert_court(null, ''Platz X'', ''X'')',
    '42501', null, 'Der Platzwart legt keine Plaetze an');
  return next throws_ok(format('select public.set_court_active(%L, false)', v_court),
    '42501', null, 'und legt keinen still');
  return next throws_ok(format('select public.reorder_courts(array[%L]::uuid[])', v_court),
    '42501', null, 'und sortiert sie nicht um');
  return next throws_ok(
    'select public.upsert_booking_type(''zzpw'', ''ZZ'', ''booking'', 60, 2, 4, true, true)',
    '42501', null, 'Der Platzwart pflegt keine Buchungsarten');
  return next throws_ok('select public.set_setting(''booking.slot_minutes'', ''30'')',
    '42501', null, 'Der Platzwart aendert keine Einstellungen');
  return next throws_ok(
    format($q$select public.set_member_role(%L, 'groundskeeper', true)$q$, x.member_id),
    '42501', null, 'Der Platzwart vergibt keine Rollen');

  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Ein Mitglied darf weiterhin nichts davon
-- ---------------------------------------------------------------------------

-- Diese Datei definiert nur Testfunktionen; ausgefuehrt werden sie in
-- 99_runtests.sql. Ohne Plan haelt pg_prove die Datei fuer kaputt.
select extensions.plan(1);
select extensions.pass('Tests fuer den Platzwart sind eingespielt');
select * from extensions.finish();
