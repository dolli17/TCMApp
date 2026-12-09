-- ===========================================================================
-- Security-Audit run-1, bestaetigte Befunde 3.1 bis 3.5
--
-- Jeder Test stellt den Angriff aus dem Bericht nach und erwartet, dass er
-- jetzt scheitert.
--
-- Fixtures aus 02_rls.sql (fixture_user, act_as), 03_rpc_bookings.sql
-- (naechster_slot), 09_benachrichtigungs_mails.sql (fixture_user_mit_mail,
-- lege_nachricht_an), 16_benachrichtigungs_pushes.sql
-- (fixture_user_mit_geraet, lege_push_nachricht_an) und
-- 25_veranstaltungen.sql (fixture_event).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 3.1 Benachrichtigungs-Warteschlange
-- ---------------------------------------------------------------------------

/**
 * Der Kern des Befunds: ein Rueckstand vor der Vorabankuendigung. Frueher
 * kam sie erst im vierten Lauf. Jetzt geht sie im ersten raus, und das
 * geflutete Mitglied bekommt hoechstens 20 Posten je Lauf.
 */
create or replace function tests.test_audit_flut_haelt_vorabankuendigung_nicht_auf()
returns setof text language plpgsql as $f$
declare v record; l record; v_id uuid; v_posten integer; v_ids uuid[];
begin
  select * into v from tests.fixture_user_mit_mail() limit 1;
  select * into l from tests.fixture_user_mit_mail() limit 1;

  -- Die Flut, aelter als die Vorabankuendigung.
  insert into public.notifications (member_id, kind, title, body, created_at)
  select v.member_id, 'booking_removed', 'ZZFlut', 'Flut ' || i, now() - interval '1 hour' + make_interval(secs => i)
  from generate_series(1, 300) as i;
  v_id := tests.lege_nachricht_an(l.member_id, 'charge_announced');

  create temporary table zz_lauf on commit drop as
    select * from public.claim_notification_mails(50);

  select c.notification_ids into v_ids from zz_lauf c where c.member_id = l.member_id;
  return next ok(v_id = any (coalesce(v_ids, '{}')),
    'Die Vorabankuendigung geht im ersten Lauf raus, trotz 300 Zeilen davor');

  select jsonb_array_length(c.items) into v_posten from zz_lauf c where c.member_id = v.member_id;
  return next is(v_posten, 20, 'Das geflutete Mitglied bekommt hoechstens 20 Posten je Lauf');
  return next is(
    (select count(*)::integer from public.notifications
      where member_id = v.member_id and mailed_at is null),
    280, 'Der Rest wartet auf die naechsten Laeufe, nichts ist verloren');
end; $f$;

/**
 * Zweites Szenario aus dem Bericht: der Rueckstand ist ueber einen Tag alt.
 * Frueher wurde die Vorabankuendigung abgehakt und nie verschickt.
 */
create or replace function tests.test_audit_alte_vorabankuendigung_geht_noch_raus()
returns setof text language plpgsql as $f$
declare l record; v_ankuendigung uuid; v_alt uuid; v_ids uuid[];
begin
  select * into l from tests.fixture_user_mit_mail() limit 1;
  v_ankuendigung := tests.lege_nachricht_an(l.member_id, 'charge_announced');
  v_alt := tests.lege_nachricht_an(l.member_id, 'booking_removed');
  update public.notifications set created_at = now() - interval '25 hours'
   where id in (v_ankuendigung, v_alt);

  select c.notification_ids into v_ids
  from public.claim_notification_mails() c where c.member_id = l.member_id;

  return next is(v_ids, array[v_ankuendigung],
    'Die Vorabankuendigung verfaellt nicht nach Alter, die alte Absage schon');
  return next is(
    (select mail_discarded_at from public.notifications where id = v_ankuendigung), null,
    'Die Vorabankuendigung gilt als verschickt, nicht als verworfen');
  return next isnt(
    (select mailed_at from public.notifications where id = v_alt), null,
    'Die alte Absage ist abgehakt');
  return next isnt(
    (select mail_discarded_at from public.notifications where id = v_alt), null,
    'und als verworfen markiert, nicht als verschickt');
end; $f$;

/** Unzustellbares belegt keinen Platz im Lauf mehr. */
create or replace function tests.test_audit_unzustellbares_belegt_keinen_platz()
returns setof text language plpgsql as $f$
declare u record; v_frisch uuid; v_ids uuid[];
begin
  select * into u from tests.fixture_user_mit_mail() limit 1;
  -- 30 Zeilen einer Art, die nicht gemailt wird, vor der einen wichtigen.
  insert into public.notifications (member_id, kind, title, body, created_at)
  select u.member_id, 'player_joined', 'ZZ', 'x', now() - interval '1 hour'
  from generate_series(1, 30);
  v_frisch := tests.lege_nachricht_an(u.member_id, 'booking_displaced');

  select c.notification_ids into v_ids
  from public.claim_notification_mails(5) c where c.member_id = u.member_id;
  return next is(v_ids, array[v_frisch], 'Ein Lauf mit Platz fuer fuenf liefert die wichtige Nachricht');
  return next is(
    (select count(*)::integer from public.notifications
      where member_id = u.member_id and kind = 'player_joined'
        and mailed_at is not null and mail_discarded_at is not null),
    30, 'Die unerwuenschten sind abgehakt und verworfen');
end; $f$;

create or replace function tests.test_audit_push_fair_und_verworfen()
returns setof text language plpgsql as $f$
declare u record; v_alt uuid; v_posten integer;
begin
  select * into u from tests.fixture_user_mit_geraet() limit 1;
  for i in 1..30 loop
    perform tests.lege_push_nachricht_an(u.member_id, 'booking_cancelled');
  end loop;
  v_alt := tests.lege_push_nachricht_an(u.member_id, 'booking_cancelled');
  update public.notifications set created_at = now() - interval '25 hours' where id = v_alt;

  select jsonb_array_length(c.items) into v_posten
  from public.claim_notification_pushes() c where c.member_id = u.member_id;
  return next is(v_posten, 20, 'Hoechstens 20 Pushes je Empfaenger und Lauf');
  return next is(
    (select count(*)::integer from public.notifications
      where member_id = u.member_id and pushed_at is null),
    10, 'Der Rest bleibt fuer den naechsten Lauf');
  return next isnt((select push_discarded_at from public.notifications where id = v_alt), null,
    'Ein alter Push ist als verworfen markiert');
end; $f$;

-- ---------------------------------------------------------------------------
-- 3.2 Mitspieler ohne Zustimmung (seit 02.11.2026: Austragen storniert)
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- 3.3 Nachruecken ohne Zugang
-- ---------------------------------------------------------------------------

create or replace function tests.test_audit_nachruecken_nur_mit_zugang()
returns setof text language plpgsql as $f$
declare v_event uuid := tests.fixture_event(1000, 1); a record; gesperrt record; c record;
begin
  select * into a from tests.fixture_user() limit 1;
  select * into gesperrt from tests.fixture_user() limit 1;
  select * into c from tests.fixture_user() limit 1;

  perform tests.act_as(a.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(gesperrt.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(c.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);

  -- Gesperrt, ohne dass die Warteliste geraeumt wurde (Altbestand). Ohne
  -- Anmeldung, sonst greift die Selbstpflege-Sperre.
  perform set_config('request.jwt.claims', null, true);
  update public.members set login_disabled_at = now() where id = gesperrt.member_id;

  perform tests.act_as(a.auth_id);
  perform public.event_abmelden(v_event);
  perform set_config('role', 'postgres', true);

  return next is(
    (select status::text from public.event_registrations where event_id = v_event and member_id = gesperrt.member_id),
    'waitlisted', 'Wer keinen Zugang hat, rueckt nicht nach');
  return next is((tests.event_forderung(v_event, gesperrt.member_id)).id, null,
    'und bekommt keine Forderung');
  return next is(
    (select status::text from public.event_registrations where event_id = v_event and member_id = c.member_id),
    'registered', 'Der Naechste mit Zugang rueckt nach');
end; $f$;

create or replace function tests.test_audit_sperre_und_austritt_raeumen_warteliste()
returns setof text language plpgsql as $f$
declare v_event uuid := tests.fixture_event(1000, 1); adm record; a record; b record; c record;
        v_heute date := private.heute();
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into a from tests.fixture_user() limit 1;
  select * into b from tests.fixture_user() limit 1;
  select * into c from tests.fixture_user() limit 1;
  insert into public.memberships (member_id, number, started_on)
  values (c.member_id, 'ZZ-' || substr(gen_random_uuid()::text, 1, 8), current_date - 100);

  perform tests.act_as(a.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(c.auth_id);
  perform public.event_anmelden(v_event, 0);
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  perform public.set_login_disabled(b.member_id, true);
  perform public.end_membership(c.member_id, v_heute);
  perform set_config('role', 'postgres', true);

  return next is(
    (select status::text from public.event_registrations where event_id = v_event and member_id = b.member_id),
    'cancelled', 'Sperren nimmt von der Warteliste');
  return next is(
    (select status::text from public.event_registrations where event_id = v_event and member_id = c.member_id),
    'cancelled', 'Austritt zu heute auch');
  return next is(
    (select status::text from public.event_registrations where event_id = v_event and member_id = a.member_id),
    'registered', 'Angemeldete bleiben angemeldet');
end; $f$;

-- ---------------------------------------------------------------------------
-- 3.4 S15 in day_schedule, open_matches und booking_players
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- 3.5 Platzwart und Gastgebuehren
-- ---------------------------------------------------------------------------

select extensions.plan(1);
select extensions.pass('Tests zum Security-Audit sind eingespielt');
select * from extensions.finish();
