-- ===========================================================================
-- Meine Buchungen, Austragen und Benachrichtigungen
--
-- Wie in den anderen Dateien werden hier nur Funktionen definiert; ausgefuehrt
-- werden sie in 99_runtests.sql.
--
-- Merke: nach tests.act_as() besteht kein Zugriff mehr auf das Schema tests.
-- Alle Helferaufrufe und Zeitberechnungen muessen vorher passieren.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- my_bookings
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- leave_booking
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Benachrichtigungen
-- ---------------------------------------------------------------------------

/**
 * Fremde Benachrichtigungen bleiben fremd.
 *
 * my_notifications laeuft als security definer und umgeht damit RLS - die
 * Einschraenkung auf das eigene Mitglied steckt in der Funktion selbst. Genau
 * deshalb muss sie geprueft werden.
 */
create or replace function tests.test_my_notifications_nur_eigene()
returns setof text language plpgsql as $f$
declare a record; b record; v_court uuid := tests.fixture_court(); v_id uuid;
        s1 timestamptz := tests.naechster_slot(4, 11); v_anzahl integer;
begin
  select * into a from tests.fixture_user() limit 1;
  select * into b from tests.fixture_user() limit 1;
  perform tests.act_as(a.auth_id);
  select public.create_booking(v_court, s1, 'einzel', array[b.member_id]) into v_id;

  select count(*)::integer into v_anzahl from public.my_notifications(50);
  return next is(v_anzahl, 0, 'Der Bucher sieht keine fremde Benachrichtigung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  select count(*)::integer into v_anzahl from public.my_notifications(50);
  return next is(v_anzahl, 1, 'Der Mitspieler sieht seine eigene');
  return next is(public.mark_notifications_read(null), 1, 'Als gelesen markieren zaehlt sie');
  return next is(public.mark_notifications_read(null), 0, 'Ein zweiter Aufruf tut nichts mehr');
  perform set_config('role', 'postgres', true);

  select count(*)::integer into v_anzahl
  from public.notifications where member_id = b.member_id and read_at is not null;
  return next is(v_anzahl, 1, 'Das Lesedatum steht in der Tabelle');
end; $f$;

/**
 * Der Zaehler der Glocke zaehlt nur eigene Benachrichtigungen.
 *
 * Admins sehen ueber RLS alle Zeilen in notifications. Der Zaehler darf das
 * nicht mitnehmen, sonst zeigt die Glocke eine Zahl, die Liste aber nichts.
 */
create or replace function tests.test_ungelesen_zaehler_nur_eigene()
returns setof text language plpgsql as $f$
declare adm record; b record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into b from tests.fixture_user() limit 1;
  insert into public.notifications (member_id, kind, title, body)
  values (b.member_id, 'booking_added', 'Eins', 'x'),
         (b.member_id, 'booking_added', 'Zwei', 'x');

  perform tests.act_as(adm.auth_id);
  return next is(public.my_unread_notification_count(), 0,
    'Der Admin zaehlt keine fremden Benachrichtigungen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  return next is(public.my_unread_notification_count(), 2,
    'Das Mitglied zaehlt seine eigenen');
  perform public.mark_notifications_read(null);
  return next is(public.my_unread_notification_count(), 0,
    'Nach dem Lesen steht der Zaehler auf null');
end; $f$;

-- Diese Datei definiert nur Testfunktionen; ausgefuehrt werden sie in
-- 99_runtests.sql. Ohne Plan haelt pg_prove die Datei fuer kaputt.
select extensions.plan(1);
select extensions.pass('Tests fuer meine Buchungen sind eingespielt');
select * from extensions.finish();
