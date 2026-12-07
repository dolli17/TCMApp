-- ===========================================================================
-- Der Einzug läuft von selbst (Migration einzug_automatisch)
--
-- Zusagen:
--
--   1. Der nächste Einzugstag ist der feste Tag im Monat, der mit voller
--      Vorabankündigung noch erreichbar ist.
--   2. Ausgeschaltet tut die Automatik nichts.
--   3. Am Tag der Ankündigung kündigt sie an, wer eingezogen werden kann, und
--      legt den Einzug an - einmal. Ohne Mandat bleibt offen; Rückläufer
--      kommen mit.
--   4. Nach der Frist für Rückläufer schließt sie eingereichte Einzüge ab;
--      eingetragene Rückläufer bleiben zurückgebucht.
--   5. Kein Client kann die Automatik selbst auslösen.
--
-- Fixtures aus 02_rls.sql (fixture_user, act_as), 13_lastschrift.sql
-- (fixture_mandat) und 24_einzug.sql (fixture_offen).
-- ===========================================================================

create or replace function tests.einzug_setze(p_key text, p_wert jsonb)
returns void language sql as $f$
  update public.settings set value = p_wert where key = p_key;
$f$;

/**
 * Stellt Einzugstag und Frist so, dass heute der Tag der Ankündigung ist,
 * und gibt den Einzugstag zurück. Die Frist wandert dafür zwischen 14 und 18
 * Tagen, bis der Einzugstag auf einen Tag bis zum 28. fällt.
 */
create or replace function tests.einzug_heute_ankuendigen()
returns date language plpgsql as $f$
declare v_heute date := (now() at time zone 'Europe/Berlin')::date; v_f integer;
begin
  for v_f in 14..18 loop
    if extract(day from v_heute + v_f)::integer <= 28 then
      perform tests.einzug_setze('sepa.prenotification_days', to_jsonb(v_f));
      perform tests.einzug_setze('sepa.collection_day', to_jsonb(extract(day from v_heute + v_f)::integer));
      return v_heute + v_f;
    end if;
  end loop;
  raise exception 'kein passender Einzugstag';
end; $f$;

create or replace function tests.test_einzug_naechster_einzugstag()
returns setof text language plpgsql as $f$
begin
  perform tests.einzug_setze('sepa.collection_day', '15'::jsonb);
  perform tests.einzug_setze('sepa.prenotification_days', '14'::jsonb);
  return next is(public.naechster_einzugstag('2026-12-01'), '2026-12-15'::date,
    'Am 1.12. reicht die Frist genau bis zum 15.12.');
  return next is(public.naechster_einzugstag('2026-12-02'), '2027-01-15'::date,
    'Einen Tag später geht es erst im Januar');
  perform tests.einzug_setze('sepa.collection_day', '31'::jsonb);
  return next is(public.naechster_einzugstag('2027-01-20'), '2027-02-28'::date,
    'Ein Tag über 28 wird auf den 28. begrenzt');
end; $f$;

create or replace function tests.test_einzug_automatisch_aus_tut_nichts()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  perform tests.einzug_heute_ankuendigen();
  perform tests.einzug_setze('sepa.auto_collection', 'false'::jsonb);
  select * into a from tests.fixture_user() limit 1;
  perform tests.fixture_mandat(a.member_id);
  v_id := tests.fixture_offen(a.member_id, 9000, 'fee', v_period);

  return next is(private.einzug_automatisch_anlegen((now() at time zone 'Europe/Berlin')::date), null,
    'Ausgeschaltet legt sie keinen Einzug an');
  return next is((select status::text from public.charges where id = v_id), 'open',
    'und die Forderung bleibt offen');
end; $f$;

create or replace function tests.test_einzug_automatisch_kuendigt_an_und_legt_an()
returns setof text language plpgsql as $f$
declare v_tag date; v_heute date := (now() at time zone 'Europe/Berlin')::date;
        a record; ohne record; zurueck record; v_mit uuid; v_ohne uuid; v_rueck uuid; v_batch uuid;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  v_tag := tests.einzug_heute_ankuendigen();
  perform tests.einzug_setze('sepa.auto_collection', 'true'::jsonb);
  select * into a from tests.fixture_user() limit 1;
  select * into ohne from tests.fixture_user() limit 1;
  select * into zurueck from tests.fixture_user() limit 1;
  perform tests.fixture_mandat(a.member_id);
  perform tests.fixture_mandat(zurueck.member_id);
  v_mit  := tests.fixture_offen(a.member_id, 9000, 'fee', v_period);
  v_ohne := tests.fixture_offen(ohne.member_id, 9000, 'fee', v_period);
  v_rueck := tests.fixture_offen(zurueck.member_id, 9000, 'fee', v_period);
  update public.charges set status = 'returned' where id = v_rueck;

  v_batch := private.einzug_automatisch_anlegen(v_heute);

  return next isnt(v_batch, null, 'Am Tag der Ankündigung entsteht ein Einzug');
  return next is((select automatisch from public.debit_batches where id = v_batch), true,
    'als automatisch markiert');
  return next is((select collection_date from public.debit_batches where id = v_batch), v_tag,
    'für den Einzugstag');
  return next is((select status::text from public.charges where id = v_mit), 'notified',
    'Die Forderung mit Mandat ist angekündigt');
  return next is((select due_date from public.charges where id = v_mit), v_tag,
    'zum Einzugstag');
  return next ok(exists (select 1 from public.debit_items where batch_id = v_batch and charge_id = v_mit),
    'und steht im Einzug');
  return next is((select count(*)::integer from public.notifications
                   where member_id = a.member_id and kind = 'charge_announced'), 1,
    'Der Zahler bekommt eine Ankündigung');
  return next is((select status::text from public.charges where id = v_ohne), 'open',
    'Ohne Mandat bleibt die Forderung offen');
  return next is((select count(*)::integer from public.notifications
                   where member_id = ohne.member_id and kind = 'charge_announced'), 0,
    'und es geht keine Ankündigung raus');
  return next ok(exists (select 1 from public.debit_items where batch_id = v_batch and charge_id = v_rueck),
    'Ein Rückläufer kommt mit in den nächsten Einzug');
  return next is((select due_date from public.charges where id = v_rueck), v_tag,
    'neu angekündigt zum Einzugstag');
  return next is((select count(*)::integer from public.notifications
                   where member_id = zurueck.member_id and kind = 'charge_announced'), 1,
    'Sein Zahler bekommt die Ankündigung');

  return next is(private.einzug_automatisch_anlegen(v_heute), null,
    'Ein zweiter Lauf am selben Tag legt nichts mehr an');
  return next is(private.einzug_automatisch_anlegen(v_heute + 1), null,
    'Am Tag danach ist nicht der Tag der Ankündigung');
end; $f$;

create or replace function tests.test_einzug_automatisch_achtet_ankuendigung_von_hand()
returns setof text language plpgsql as $f$
declare v_tag date; v_heute date := (now() at time zone 'Europe/Berlin')::date;
        gleich record; eigen record; v_gleich uuid; v_eigen uuid; v_batch uuid;
        v_vorher timestamptz := now() - interval '2 days';
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  v_tag := tests.einzug_heute_ankuendigen();
  perform tests.einzug_setze('sepa.auto_collection', 'true'::jsonb);
  select * into gleich from tests.fixture_user() limit 1;
  select * into eigen from tests.fixture_user() limit 1;
  perform tests.fixture_mandat(gleich.member_id);
  perform tests.fixture_mandat(eigen.member_id);
  v_gleich := tests.fixture_offen(gleich.member_id, 9000, 'fee', v_period);
  v_eigen  := tests.fixture_offen(eigen.member_id, 9000, 'fee', v_period);
  -- Von Hand angekündigt: einmal für den Einzugstag, einmal für einen
  -- eigenen Termin, der noch kommt.
  update public.charges set status = 'notified', notified_at = v_vorher, due_date = v_tag
   where id = v_gleich;
  update public.charges set status = 'notified', notified_at = v_vorher, due_date = v_heute + 3
   where id = v_eigen;

  v_batch := private.einzug_automatisch_anlegen(v_heute);

  return next ok(exists (select 1 from public.debit_items where batch_id = v_batch and charge_id = v_gleich),
    'Eine Ankündigung für den Einzugstag kommt in den Einzug');
  return next is((select notified_at from public.charges where id = v_gleich), v_vorher,
    'ohne sie neu anzukündigen');
  return next is((select count(*)::integer from public.notifications
                   where member_id = gleich.member_id and kind = 'charge_announced'), 0,
    'und ohne zweite Nachricht');
  return next ok(not exists (select 1 from public.debit_items where charge_id = v_eigen),
    'Eine Ankündigung für einen eigenen, kommenden Termin lässt die Automatik liegen');
  return next is((select due_date from public.charges where id = v_eigen), v_heute + 3,
    'mit ihrem Termin');
end; $f$;

create or replace function tests.test_einzug_automatisch_schliesst_nach_frist_ab()
returns setof text language plpgsql as $f$
declare v_tag date; v_heute date := (now() at time zone 'Europe/Berlin')::date;
        a record; b record; v_a uuid; v_b uuid; v_batch uuid;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  v_tag := tests.einzug_heute_ankuendigen();
  perform tests.einzug_setze('sepa.auto_collection', 'true'::jsonb);
  perform tests.einzug_setze('sepa.return_deadline_days', '14'::jsonb);
  select * into a from tests.fixture_user() limit 1;
  select * into b from tests.fixture_user() limit 1;
  perform tests.fixture_mandat(a.member_id);
  perform tests.fixture_mandat(b.member_id);
  v_a := tests.fixture_offen(a.member_id, 9000, 'fee', v_period);
  v_b := tests.fixture_offen(b.member_id, 7000, 'fee', v_period);
  v_batch := private.einzug_automatisch_anlegen(v_heute);

  -- Eingereicht; b kommt als Rückläufer zurück.
  update public.debit_batches set status = 'submitted' where id = v_batch;
  update public.debit_items set result = 'returned' where batch_id = v_batch and charge_id = v_b;
  update public.charges set status = 'returned' where id = v_b;

  -- Andere eingereichte Einzüge im Bestand dürfen mitgehen; hier zählt nur dieser.
  perform private.einzuege_automatisch_abschliessen(v_tag + 14);
  return next is((select status::text from public.debit_batches where id = v_batch), 'submitted',
    'Am letzten Tag der Frist bleibt der Einzug eingereicht');

  return next ok(private.einzuege_automatisch_abschliessen(v_tag + 15) >= 1,
    'Danach schließt die Automatik ihn ab');
  return next is((select status::text from public.debit_batches where id = v_batch), 'completed',
    'Der Einzug ist abgeschlossen');
  return next is((select status::text from public.charges where id = v_a), 'settled',
    'Die Forderung ohne Rückläufer ist bezahlt');
  return next is((select status::text from public.charges where id = v_b), 'returned',
    'Der Rückläufer bleibt zurückgebucht');

  perform tests.einzug_setze('sepa.auto_collection', 'false'::jsonb);
  update public.debit_batches set status = 'submitted' where id = v_batch;
  return next is(private.einzuege_automatisch_abschliessen(v_tag + 30), 0,
    'Ausgeschaltet schließt sie nichts ab');
end; $f$;

create or replace function tests.test_einzug_automatisch_nicht_fuer_clients()
returns setof text language plpgsql as $f$
declare adm record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    'select private.einzug_automatisch_anlegen(current_date)', '42501', null,
    'Auch ein Admin löst die Automatik nicht selbst aus');
  return next throws_ok(
    'select private.einzuege_automatisch_abschliessen(current_date)', '42501', null,
    'und schließt nichts über sie ab');
  return next throws_ok(
    'select private.einzug_taeglich()', '42501', null,
    'und startet den täglichen Lauf nicht');
  return next ok(public.naechster_einzugstag() >= current_date,
    'Den nächsten Einzugstag darf jeder Angemeldete lesen');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'anon', true);
  return next throws_ok(
    'select private.einzug_taeglich()', '42501', null,
    'Ohne Anmeldung erst recht nicht');
  return next throws_ok(
    'select public.naechster_einzugstag()', '42501', null,
    'und ohne Anmeldung gibt es auch keinen Einzugstag');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_einzug_automatisch_wartet_auf_faelligkeit()
returns setof text language plpgsql as $f$
declare v_tag date; v_heute date := (now() at time zone 'Europe/Berlin')::date;
        a record; klein record; v_spaeter uuid; v_jetzt uuid; v_klein uuid; v_batch uuid;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  v_tag := tests.einzug_heute_ankuendigen();
  perform tests.einzug_setze('sepa.auto_collection', 'true'::jsonb);
  select * into a from tests.fixture_user() limit 1;
  select * into klein from tests.fixture_user() limit 1;
  perform tests.fixture_mandat(a.member_id);
  perform tests.fixture_mandat(klein.member_id);
  v_spaeter := tests.fixture_offen(a.member_id, 9000, 'fee', v_period);
  v_jetzt   := tests.fixture_offen(a.member_id, 3000, 'fee', v_period || 'b');
  v_klein   := tests.fixture_offen(klein.member_id, 100, 'drinks', v_period);
  update public.charges set due_date = v_tag + 30 where id = v_spaeter;
  update public.charges set due_date = v_tag where id = v_jetzt;

  v_batch := private.einzug_automatisch_anlegen(v_heute);

  return next is((select status::text from public.charges where id = v_spaeter), 'open',
    'Eine später fällige Forderung wartet');
  return next is((select due_date from public.charges where id = v_spaeter), v_tag + 30,
    'und behält ihre Fälligkeit');
  return next is((select status::text from public.charges where id = v_jetzt), 'notified',
    'Eine zum Einzugstag fällige geht mit');
  return next is((select status::text from public.charges where id = v_klein), 'open',
    'Unter dem Mindestbetrag bleibt die Forderung offen');
  return next ok(exists (select 1 from public.change_log
                          where table_name = 'charges' and action = 'event'
                            and ereignis = 'ankuendigung' and changed_by is null
                            and kenn ->> 'batch_id' = v_batch::text),
    'Die Ankündigung steht im Verwaltungsprotokoll');
end; $f$;

create or replace function tests.test_einzug_automatisch_zeitgeber()
returns setof text language plpgsql as $f$
begin
  return next is(
    (select count(*)::integer from cron.job
      where jobname = 'einzug-taeglich'
        and schedule = '15 5 * * *'
        and command = 'select private.einzug_taeglich()'
        and active),
    1, 'Der tägliche Lauf ist eingeplant');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zum automatischen Einzug sind eingespielt');
select * from extensions.finish();
