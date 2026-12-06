-- ===========================================================================
-- Forderungen im Stapel, Notizen als eigene Einträge
-- (Migration forderungen_stapel_notizen)
--
-- Zusagen:
--
--   1. settle_charges_manually und waive_charges erledigen alle gewählten
--      Forderungen - oder keine. Die Meldung nennt, an wem es scheiterte.
--   2. Nur Administratoren; eine leere Auswahl und ein leerer Grund werden
--      abgewiesen. Das Protokoll bekommt einen Sammeleintrag.
--   3. Notizen: nur Administratoren legen an, lesen und löschen; der Text
--      kommt nicht ins Protokoll.
--   4. Anonymisieren löscht die Notizen über das Mitglied, legt den Vermerk
--      als Eintrag an und nimmt den Namen aus Notizen, die es selbst
--      verfasst hat.
--   5. Die Übernahme aus members.notes liest die Zeit einer Zeile nur, wenn es
--      sie gibt; ein unmögliches Datum bricht die Migration nicht ab.
--
-- Fixtures aus 02_rls.sql (fixture_user, act_as) und 24_einzug.sql
-- (fixture_offen).
-- ===========================================================================

create or replace function tests.test_forderungen_stapel_abhaken()
returns setof text language plpgsql as $f$
declare adm record; a record; b record; v1 uuid; v2 uuid; v3 uuid; v_n integer;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into a from tests.fixture_user(null, 'Anna') limit 1;
  select * into b from tests.fixture_user(null, 'Bert') limit 1;
  v1 := tests.fixture_offen(a.member_id, 1000, 'misc', v_period);
  v2 := tests.fixture_offen(b.member_id, 2000, 'misc', v_period);
  v3 := tests.fixture_offen(b.member_id, 3000, 'misc', v_period || 'b');

  perform tests.act_as(adm.auth_id);
  v_n := public.settle_charges_manually(array[v1, v2, v1], 'bar bezahlt');
  perform set_config('role', 'postgres', true);
  return next is(v_n, 2, 'Doppelte Einträge zählen einmal');
  return next is(
    (select count(*)::integer from public.charges where id in (v1, v2) and status = 'settled'), 2,
    'Beide Forderungen sind als bezahlt vermerkt');
  return next ok(
    (select description like '%[bar bezahlt]' from public.charges where id = v1),
    'Mit der Notiz');
  return next is(
    (select (kenn ->> 'anzahl')::integer from public.change_log
      where ereignis = 'forderungen_abhaken' and changed_by = adm.member_id), 2,
    'Ein Sammeleintrag im Protokoll für beide');

  -- Alles oder nichts: v1 ist schon bezahlt, v3 noch offen.
  perform tests.act_as(adm.auth_id);
  return next throws_like(
    format('select public.settle_charges_manually(array[%L, %L]::uuid[])', v3, v1),
    'Anna %bereits als bezahlt%',
    'Eine schon bezahlte Forderung lässt den Stapel scheitern, mit Namen');
  perform set_config('role', 'postgres', true);
  return next is((select status::text from public.charges where id = v3), 'open',
    'und die übrigen bleiben offen');
end; $f$;

create or replace function tests.test_forderungen_stapel_erlassen()
returns setof text language plpgsql as $f$
declare adm record; a record; v1 uuid; v2 uuid;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into a from tests.fixture_user() limit 1;
  v1 := tests.fixture_offen(a.member_id, 1000, 'misc', v_period);
  v2 := tests.fixture_offen(a.member_id, 500, 'misc', v_period || 'b');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    format('select public.waive_charges(array[%L]::uuid[], %L)', v1, '  '),
    '22023', 'Bitte einen Grund angeben.', 'Ohne Grund wird nichts erlassen');
  return next is(public.waive_charges(array[v1, v2], 'Härtefall'), 2, 'Mit Grund beide');
  perform set_config('role', 'postgres', true);
  return next is(
    (select count(*)::integer from public.charges
      where id in (v1, v2) and status = 'waived' and description like '%[erlassen: Härtefall]'), 2,
    'Beide sind erlassen, mit Grund');
end; $f$;

create or replace function tests.test_forderungen_stapel_rechte()
returns setof text language plpgsql as $f$
declare m record; adm record; a record; v1 uuid;
        v_period text := 'ZZ-' || substr(gen_random_uuid()::text, 1, 8);
begin
  select * into m from tests.fixture_user() limit 1;
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into a from tests.fixture_user() limit 1;
  v1 := tests.fixture_offen(a.member_id, 1000, 'misc', v_period);

  perform tests.act_as(m.auth_id);
  return next throws_ok(format('select public.settle_charges_manually(array[%L]::uuid[])', v1),
    '42501', null, 'Ein Mitglied hakt nichts ab');
  return next throws_ok(format('select public.waive_charges(array[%L]::uuid[], %L)', v1, 'x'),
    '42501', null, 'und erlässt nichts');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm.auth_id);
  return next throws_ok('select public.settle_charges_manually(array[]::uuid[])',
    '22023', 'Bitte mindestens eine Forderung auswählen.', 'Leere Auswahl wird abgewiesen');
  return next throws_ok('select public.waive_charges(null, ''x'')',
    '22023', 'Bitte mindestens eine Forderung auswählen.', 'auch beim Erlassen');
  perform set_config('role', 'postgres', true);
  return next is((select status::text from public.charges where id = v1), 'open',
    'Die Forderung ist unberührt');
end; $f$;

create or replace function tests.test_notizen_eintraege()
returns setof text language plpgsql as $f$
declare adm record; m record; a record; v_id uuid; v_zweite uuid;
begin
  select * into adm from tests.fixture_user('admin', 'Sabine') limit 1;
  select * into m from tests.fixture_user() limit 1;
  select * into a from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  v_id := public.add_member_note(a.member_id, '  Zahlt   künftig bar  ');
  v_zweite := public.add_member_note(a.member_id, 'Zweite Notiz');
  return next is(
    (select body from public.member_note_entries where id = v_id), 'Zahlt künftig bar',
    'Die Notiz steht als eigener Eintrag, Leerraum bereinigt');
  return next is(
    (select author_id from public.member_note_entries where id = v_id), adm.member_id,
    'mit Verfasser');
  return next ok(
    (select author_name like 'Sabine %' from public.member_note_entries where id = v_id),
    'und seinem Namen');
  return next is(
    (select count(*)::integer from public.member_note_entries where member_id = a.member_id), 2,
    'Der Admin liest beide');
  return next throws_ok(format('select public.add_member_note(%L, %L)', a.member_id, ' '),
    '22023', 'Erst eine Notiz schreiben.', 'Eine leere Notiz wird abgewiesen');
  return next throws_ok(format('select public.add_member_note(%L, %L)', a.member_id, repeat('x', 2001)),
    '22023', null, 'eine zu lange auch');

  perform public.delete_member_note(v_zweite);
  return next is(
    (select count(*)::integer from public.member_note_entries where member_id = a.member_id), 1,
    'Eine einzelne Notiz lässt sich löschen');
  perform set_config('role', 'postgres', true);
  return next ok(
    not exists (select 1 from public.change_log
                 where table_name = 'member_note_entries' and member_id = a.member_id
                   and (diff::text like '%künftig%' or coalesce(kenn::text, '') like '%künftig%')),
    'Der Text steht nicht im Protokoll');
  return next is(
    (select count(*)::integer from public.change_log
      where table_name = 'member_note_entries' and member_id = a.member_id), 3,
    'aber dass zwei Notizen angelegt und eine gelöscht wurden');

  perform tests.act_as(m.auth_id);
  return next is(
    (select count(*)::integer from public.member_note_entries), 0,
    'Ein Mitglied sieht keine Notizen');
  return next throws_ok(format('select public.add_member_note(%L, %L)', a.member_id, 'x'),
    '42501', null, 'und schreibt keine');
  return next throws_ok(format('select public.delete_member_note(%L)', v_id),
    '42501', null, 'und löscht keine');
  return next throws_ok(format('insert into public.member_note_entries (member_id, body) values (%L, %L)', a.member_id, 'x'),
    '42501', null, 'auch nicht an der RPC vorbei');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_notizen_anonymisieren()
returns setof text language plpgsql as $f$
declare adm record; adm2 record; a record; v_von_adm2 uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into adm2 from tests.fixture_user('admin', 'Vorstand') limit 1;
  select * into a from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.add_member_note(adm2.member_id, 'Über den Vorstand');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm2.auth_id);
  v_von_adm2 := public.add_member_note(a.member_id, 'Vom Vorstand');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm.auth_id);
  perform public.anonymize_member(adm2.member_id, 'Austritt');
  perform set_config('role', 'postgres', true);

  return next is(
    (select count(*)::integer from public.member_note_entries
      where member_id = adm2.member_id and body not like 'Anonymisiert am %'), 0,
    'Notizen über ein anonymisiertes Mitglied sind weg');
  return next ok(
    (select body like '%: Austritt' and author_id is null from public.member_note_entries
      where member_id = adm2.member_id and body like 'Anonymisiert am %'),
    'an ihrer Stelle steht der Vermerk mit Grund, ohne Verfasser');
  return next ok(
    (select author_id is null and author_name is null from public.member_note_entries where id = v_von_adm2),
    'seine eigenen Notizen über andere bleiben, ohne Namen');
end; $f$;

create or replace function tests.test_notizen_uebernahme_zeit()
returns setof text language plpgsql as $f$
begin
  return next is(
    private.notizzeile_zeit('06.12.2026 14:30 · Uwe Engel: zahlt bar'),
    '2026-12-06 14:30:00+01'::timestamptz,
    'Eine Zeile von notizAnhaengen bekommt ihre Zeit in Berliner Zeit');
  return next is(private.notizzeile_zeit('31.02.2026 10:00 · Uwe Engel: x'), null::timestamptz,
    'Ein unmöglicher Tag bricht nichts ab, die Zeile zählt zum Rest');
  return next is(private.notizzeile_zeit('06.12.2026 25:00 · Uwe Engel: x'), null::timestamptz,
    'eine unmögliche Uhrzeit auch');
  return next is(private.notizzeile_zeit('Zahlt künftig bar'), null::timestamptz,
    'Freitext hat keine Zeit');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Forderungen im Stapel und Notizen sind eingespielt');
select * from extensions.finish();
