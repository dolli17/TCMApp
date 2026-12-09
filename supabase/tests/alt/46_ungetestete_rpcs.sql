-- ===========================================================================
-- Funktionen, die bisher kein Test im Normalfall aufrief
--
-- Gemessen über pg_stat_user_functions: ein Aufruf zählt dort nur, wenn die
-- Funktion ohne Fehler zurückkehrt. Was die Suite nur über throws_ok kannte,
-- stand deshalb bei 0.
--
--   1. deactivate_bank_account: Konto stilllegen, nicht mit aktivem Mandat.
--   2. disable_push_token: Gerät stilllegen, nur Versanddienst oder Admin.
--   3. release_notification_pushes: Push wieder freigeben, nur Versanddienst
--      oder Admin; der Mailversand bleibt unberührt.
--   4. event_admin_abmelden: übernommen nach 23_veranstaltungen.sql (Paket 7).
--   5. remove_work_duty_rule: übernommen nach 25_arbeitsdienst.sql (Paket 7).
--   6. set_fee_type_active: Beitragsart stilllegen und zurückholen, nennt die
--      Zuordnungen des laufenden Jahres.
--   7. submit_membership_application: die alte Einreichung nimmt nichts mehr
--      an, für niemanden.
--   8. guard_closed_billing_period: übernommen nach 21_entnahmen.sql
--      (Paket 6), das Herausschieben ist dort kein todo mehr.
--   9. Lesefunktionen: iban_check_digits (work_duty_settlement_preview:
--      übernommen nach 25_arbeitsdienst.sql; drink_price_history und my_drink_summary: übernommen nach
--      20_getraenkekarte.sql und 21_entnahmen.sql).
--
-- Wie in den anderen Dateien werden hier nur Funktionen definiert; ausgeführt
-- werden sie in 99_runtests.sql.
--
-- Fixtures aus 01_constraints.sql (fixture_login, fixture_member), 02_rls.sql
-- (fixture_user, act_as, act_as_anon), 11_forderungen.sql (fixture_beitragsart,
-- fixture_beitragszahler), 13_lastschrift.sql (fixture_mandat),
-- 16_benachrichtigungs_pushes.sql (fixture_user_mit_geraet,
-- lege_push_nachricht_an), 25_veranstaltungen.sql (fixture_event,
-- schluss_vorbei, event_forderung).
--
-- Merke: nach tests.act_as() besteht kein Zugriff mehr auf das Schema tests.
-- Die Rolle wird deshalb inline mit set_config zurückgesetzt.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Bankverbindung stilllegen
-- ---------------------------------------------------------------------------

create or replace function tests.test_konto_stilllegen()
returns setof text language plpgsql as $f$
declare adm record; a record; v_konto uuid; v_zweit uuid; v_mandat uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into a from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  v_konto := public.add_bank_account(a.member_id, 'DE89370400440532013000');
  v_zweit := public.add_bank_account(a.member_id, 'DE02120300000000202051');
  perform public.deactivate_bank_account(v_konto);
  perform set_config('role', 'postgres', true);

  return next is((select active from public.bank_accounts where id = v_konto), false,
    'Das Konto ist stillgelegt');
  return next is((select active from public.bank_accounts where id = v_zweit), true,
    'Das zweite Konto des Mitglieds bleibt aktiv');
  return next is((select count(*)::integer from public.bank_accounts where member_id = a.member_id), 2,
    'Gelöscht wird nichts');

  perform tests.act_as(adm.auth_id);
  return next lives_ok(format('select public.deactivate_bank_account(%L)', v_konto),
    'Ein zweites Stilllegen ist folgenlos');

  -- Mit aktivem Mandat nicht, nach dem Widerruf schon.
  perform public.create_sepa_mandate(a.member_id, v_zweit);
  return next throws_ok(format('select public.deactivate_bank_account(%L)', v_zweit),
    '23514', null, 'Mit aktivem Mandat bleibt das Konto bestehen');
  perform set_config('role', 'postgres', true);
  return next is((select active from public.bank_accounts where id = v_zweit), true,
    'und ist weiter aktiv');
  select id into v_mandat from public.sepa_mandates
   where bank_account_id = v_zweit and status = 'active';

  perform tests.act_as(adm.auth_id);
  perform public.revoke_sepa_mandate(v_mandat);
  return next lives_ok(format('select public.deactivate_bank_account(%L)', v_zweit),
    'Nach dem Widerruf des Mandats lässt es sich stilllegen');
  perform set_config('role', 'postgres', true);
  return next is((select active from public.bank_accounts where id = v_zweit), false,
    'und ist dann stillgelegt');
end; $f$;

create or replace function tests.test_konto_stilllegen_rechte_und_fehler()
returns setof text language plpgsql as $f$
declare adm record; vorstand record; platzwart record; a record; v_konto uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into vorstand from tests.fixture_user('board', 'Vorstand') limit 1;
  select * into platzwart from tests.fixture_user('groundskeeper', 'Platzwart') limit 1;
  select * into a from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  v_konto := public.add_bank_account(a.member_id, 'DE89370400440532013000');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.deactivate_bank_account(%L)', v_konto),
    '42501', null, 'Ein Mitglied legt auch das eigene Konto nicht still');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(platzwart.auth_id);
  return next throws_ok(format('select public.deactivate_bank_account(%L)', v_konto),
    '42501', null, 'Der Platzwart nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok(format('select public.deactivate_bank_account(%L)', v_konto),
    '42501', null, 'Ohne Anmeldung nicht');
  perform set_config('role', 'postgres', true);

  return next is((select active from public.bank_accounts where id = v_konto), true,
    'Das Konto ist nach allen Versuchen aktiv');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.deactivate_bank_account(%L)', gen_random_uuid()),
    'P0002', null, 'Ein unbekanntes Konto wird gemeldet');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(vorstand.auth_id);
  return next lives_ok(format('select public.deactivate_bank_account(%L)', v_konto),
    'Der Vorstand darf');
  perform set_config('role', 'postgres', true);
  return next is((select active from public.bank_accounts where id = v_konto), false,
    'und das Konto ist stillgelegt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 2. Push-Gerät stilllegen
-- ---------------------------------------------------------------------------

create or replace function tests.test_push_geraet_stilllegen()
returns setof text language plpgsql as $f$
declare u record; x record; v_zeilen integer; v_anzahl integer;
begin
  select * into u from tests.fixture_user_mit_geraet() limit 1;
  select * into x from tests.fixture_user_mit_geraet() limit 1;
  select count(*)::integer into v_anzahl from public.push_tokens where disabled_at is not null;

  -- Der Versanddienst ruft ohne angemeldeten Nutzer, mit dem Dienstschlüssel.
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'service_role', true);
  perform public.disable_push_token('  ' || u.token || ' ');
  perform set_config('role', 'postgres', true);

  return next isnt((select disabled_at from public.push_tokens where token = u.token), null,
    'Das Gerät ist stillgelegt, Leerraum um die Marke stört nicht');
  return next is((select disabled_at from public.push_tokens where token = x.token), null,
    'Ein anderes Gerät bleibt aktiv');
  return next is((select count(*)::integer from public.push_tokens where disabled_at is not null),
    v_anzahl + 1, 'Genau ein Gerät ist dazugekommen');

  perform tests.lege_push_nachricht_an(u.member_id, 'booking_cancelled');
  select count(*)::integer into v_zeilen
  from public.claim_notification_pushes() c where c.member_id = u.member_id;
  return next is(v_zeilen, 0, 'An das stillgelegte Gerät geht nichts mehr');

  -- Der Zeitpunkt des ersten Stilllegens bleibt stehen.
  update public.push_tokens set disabled_at = '2020-01-01 12:00+00' where token = u.token;
  perform set_config('role', 'service_role', true);
  perform public.disable_push_token(u.token);
  return next lives_ok($q$select public.disable_push_token('zz-gibt-es-nicht')$q$,
    'Eine unbekannte Marke ist kein Fehler');
  return next lives_ok('select public.disable_push_token(null)', 'Eine leere auch nicht');
  perform set_config('role', 'postgres', true);
  return next is((select disabled_at from public.push_tokens where token = u.token),
    '2020-01-01 12:00+00'::timestamptz, 'Ein zweites Stilllegen überschreibt den Zeitpunkt nicht');
end; $f$;

create or replace function tests.test_push_geraet_stilllegen_nur_dienst_oder_admin()
returns setof text language plpgsql as $f$
declare u record; adm record; platzwart record;
begin
  select * into u from tests.fixture_user_mit_geraet() limit 1;
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into platzwart from tests.fixture_user('groundskeeper', 'Platzwart') limit 1;

  perform tests.act_as(u.auth_id);
  return next throws_ok(format('select public.disable_push_token(%L)', u.token),
    '42501', null, 'Ein Mitglied legt über diese Funktion kein Gerät still, auch nicht das eigene');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(platzwart.auth_id);
  return next throws_ok(format('select public.disable_push_token(%L)', u.token),
    '42501', null, 'Der Platzwart nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok(format('select public.disable_push_token(%L)', u.token),
    '42501', null, 'Ohne Anmeldung nicht');
  perform set_config('role', 'postgres', true);

  return next is((select disabled_at from public.push_tokens where token = u.token), null,
    'Das Gerät ist nach allen Versuchen aktiv');

  perform tests.act_as(adm.auth_id);
  return next lives_ok(format('select public.disable_push_token(%L)', u.token),
    'Ein Admin darf');
  perform set_config('role', 'postgres', true);
  return next isnt((select disabled_at from public.push_tokens where token = u.token), null,
    'und das Gerät ist stillgelegt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 3. Push-Benachrichtigungen freigeben
-- ---------------------------------------------------------------------------

create or replace function tests.test_push_freigeben_erlaubt_neuen_versuch()
returns setof text language plpgsql as $f$
declare u record; x record; v_id uuid; v_fremd uuid; v_zeilen integer; v_anzahl integer;
begin
  select * into u from tests.fixture_user_mit_geraet() limit 1;
  select * into x from tests.fixture_user_mit_geraet() limit 1;
  v_id := tests.lege_push_nachricht_an(u.member_id, 'booking_cancelled');
  v_fremd := tests.lege_push_nachricht_an(x.member_id, 'booking_cancelled');
  -- Die Mail ist schon raus: das Freigeben des Pushs darf sie nicht anfassen.
  update public.notifications set mailed_at = '2020-01-01 12:00+00' where id = v_id;

  perform public.claim_notification_pushes();
  return next isnt((select pushed_at from public.notifications where id = v_id), null,
    'Vorher: die Nachricht ist abgehakt');

  -- Der Versanddienst ruft ohne angemeldeten Nutzer, mit dem Dienstschlüssel.
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'service_role', true);
  v_anzahl := public.release_notification_pushes(array[v_id, gen_random_uuid()]);
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 1, 'Eine Nachricht wird freigegeben, die unbekannte Id zählt nicht');
  return next is((select pushed_at from public.notifications where id = v_id), null,
    'Der Haken ist wieder weg');
  return next is((select mailed_at from public.notifications where id = v_id),
    '2020-01-01 12:00+00'::timestamptz, 'Der Haken der Mail bleibt');
  return next isnt((select pushed_at from public.notifications where id = v_fremd), null,
    'Eine nicht genannte Nachricht bleibt abgehakt');

  select count(*)::integer into v_zeilen
  from public.claim_notification_pushes() c where c.member_id = u.member_id;
  return next is(v_zeilen, 1, 'und der nächste Lauf nimmt sie wieder mit');

  perform set_config('role', 'service_role', true);
  return next is(public.release_notification_pushes('{}'::uuid[]), 0, 'Eine leere Liste gibt nichts frei');
  return next is(public.release_notification_pushes(null), 0, 'Keine Liste auch nicht');
  perform set_config('role', 'postgres', true);
  return next isnt((select pushed_at from public.notifications where id = v_fremd), null,
    'und die übrigen Nachrichten bleiben abgehakt');
end; $f$;

create or replace function tests.test_push_freigeben_nur_dienst_oder_admin()
returns setof text language plpgsql as $f$
declare u record; adm record; platzwart record; v_id uuid; v_anzahl integer;
begin
  select * into u from tests.fixture_user_mit_geraet() limit 1;
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into platzwart from tests.fixture_user('groundskeeper', 'Platzwart') limit 1;
  v_id := tests.lege_push_nachricht_an(u.member_id, 'booking_cancelled');
  update public.notifications set pushed_at = now() where id = v_id;

  perform tests.act_as(u.auth_id);
  return next throws_ok(format('select public.release_notification_pushes(array[%L]::uuid[])', v_id),
    '42501', null, 'Ein Mitglied gibt keine Pushes frei, auch nicht die eigenen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(platzwart.auth_id);
  return next throws_ok(format('select public.release_notification_pushes(array[%L]::uuid[])', v_id),
    '42501', null, 'Der Platzwart nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok(format('select public.release_notification_pushes(array[%L]::uuid[])', v_id),
    '42501', null, 'Ohne Anmeldung nicht');
  perform set_config('role', 'postgres', true);

  return next isnt((select pushed_at from public.notifications where id = v_id), null,
    'Die Nachricht ist nach allen Versuchen abgehakt');

  perform tests.act_as(adm.auth_id);
  v_anzahl := public.release_notification_pushes(array[v_id]);
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 1, 'Ein Admin darf den Versand neu anstoßen');
end; $f$;

-- ---------------------------------------------------------------------------
-- 6. Beitragsart stilllegen und zurückholen
-- ---------------------------------------------------------------------------

create or replace function tests.test_beitragsart_stilllegen()
returns setof text language plpgsql as $f$
declare adm record; x record; v_art uuid; v_andere uuid; v_anzahl integer;
        v_jahr integer := extract(year from (now() at time zone 'Europe/Berlin'))::integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into x from tests.fixture_user() limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Stilllegen', v_jahr, 10000);
  v_andere := tests.fixture_beitragsart('ZZTest Bleibt', v_jahr, 5000);
  -- Zwei Zuordnungen im laufenden Jahr, eine im nächsten: gezählt wird nur das laufende.
  perform tests.fixture_beitragszahler(v_art, v_jahr);
  perform tests.fixture_beitragszahler(v_art, v_jahr);
  perform tests.fixture_beitragszahler(v_art, v_jahr + 1);

  perform tests.act_as(adm.auth_id);
  v_anzahl := public.set_fee_type_active(v_art, false);
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 2, 'Die Funktion nennt die Zuordnungen des laufenden Jahres');
  return next is((select active from public.fee_types where id = v_art), false, 'Die Beitragsart ist stillgelegt');
  return next is((select active from public.fee_types where id = v_andere), true, 'Eine andere bleibt aktiv');
  return next is((select count(*)::integer from public.member_fees where fee_type_id = v_art), 3,
    'Die bestehenden Zuordnungen bleiben');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.set_member_fee(%L, %L, %L)', x.member_id, v_art, v_jahr),
    'P0002', null, 'Eine stillgelegte Beitragsart lässt sich nicht mehr zuordnen');
  v_anzahl := public.set_fee_type_active(v_art, true);
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 2, 'Zurückholen nennt dieselbe Zahl');
  return next is((select active from public.fee_types where id = v_art), true, 'und die Beitragsart ist wieder aktiv');

  perform tests.act_as(adm.auth_id);
  return next lives_ok(format('select public.set_member_fee(%L, %L, %L)', x.member_id, v_art, v_jahr),
    'Danach lässt sie sich wieder zuordnen');
  perform public.set_fee_type_active(v_art, false);
  perform public.set_fee_type_active(v_art, null);
  perform set_config('role', 'postgres', true);
  return next is((select active from public.fee_types where id = v_art), true,
    'Ohne Angabe gilt die Beitragsart als aktiv');
end; $f$;

create or replace function tests.test_beitragsart_stilllegen_rechte_und_fehler()
returns setof text language plpgsql as $f$
declare adm record; vorstand record; platzwart record; x record; v_art uuid;
        v_jahr integer := extract(year from (now() at time zone 'Europe/Berlin'))::integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into vorstand from tests.fixture_user('board', 'Vorstand') limit 1;
  select * into platzwart from tests.fixture_user('groundskeeper', 'Platzwart') limit 1;
  select * into x from tests.fixture_user() limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Rechte', v_jahr, 10000);

  perform tests.act_as(x.auth_id);
  return next throws_ok(format('select public.set_fee_type_active(%L, false)', v_art),
    '42501', null, 'Ein Mitglied legt keine Beitragsart still');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(platzwart.auth_id);
  return next throws_ok(format('select public.set_fee_type_active(%L, false)', v_art),
    '42501', null, 'Der Platzwart nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok(format('select public.set_fee_type_active(%L, false)', v_art),
    '42501', null, 'Ohne Anmeldung nicht');
  perform set_config('role', 'postgres', true);

  return next is((select active from public.fee_types where id = v_art), true,
    'Die Beitragsart ist nach allen Versuchen aktiv');

  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.set_fee_type_active(%L, false)', gen_random_uuid()),
    'P0002', null, 'Eine unbekannte Beitragsart wird gemeldet');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(vorstand.auth_id);
  return next is(public.set_fee_type_active(v_art, false), 0, 'Der Vorstand darf, ohne Zuordnung ist die Zahl 0');
  perform set_config('role', 'postgres', true);
  return next is((select active from public.fee_types where id = v_art), false, 'und die Beitragsart ist stillgelegt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 7. Die alte Einreichung des Mitgliedsantrags
--
-- submit_membership_application wirft seit S22 immer (das alte Web während
-- eines Deploys). In pg_stat_user_functions bleibt sie deshalb bei 0: dort
-- zählt nur, was ohne Fehler zurückkehrt. anon ohne weitere Angaben prüft
-- test_anon_kann_antrag_stellen in 04_mitglieder.sql.
-- ---------------------------------------------------------------------------

create or replace function tests.test_alte_antragseinreichung_nimmt_nichts_an()
returns setof text language plpgsql as $f$
declare a record; adm record; v_vorher integer;
        v_daten jsonb := tests.antrag_daten('zz.alt.eingereicht@example.org', 'Alt');
begin
  select * into a from tests.fixture_user() limit 1;
  select * into adm from tests.fixture_user('admin') limit 1;
  select count(*)::integer into v_vorher from public.membership_applications;

  perform tests.act_as_anon();
  return next throws_ok(
    format($q$select public.submit_membership_application(%L::jsonb, '203.0.113.7', 'ZZTest Browser')$q$, v_daten),
    '0A000', 'Das Formular wurde gerade erneuert. Bitte lade die Seite neu und sende den Antrag noch einmal.',
    'anon: auch mit Herkunft und Browser, mit der Bitte neu zu laden');
  return next throws_ok('select public.submit_membership_application(null)',
    '0A000', null, 'anon: ohne Daten dieselbe Antwort, kein anderer Fehler');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(
    format($q$select public.submit_membership_application(%L::jsonb)$q$, v_daten),
    '0A000', null, 'Ein angemeldetes Mitglied ebenso');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    format($q$select public.submit_membership_application(%L::jsonb)$q$, v_daten),
    '0A000', null, 'Ein Admin ebenso');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.membership_applications), v_vorher,
    'Es ist kein Antrag entstanden');
  return next ok(not exists (select 1 from public.membership_applications
                              where email = 'zz.alt.eingereicht@example.org'),
    'auch keiner mit dieser Adresse');
end; $f$;

-- ---------------------------------------------------------------------------
-- 9. Lesefunktionen
-- ---------------------------------------------------------------------------

create or replace function tests.test_iban_pruefziffern()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.fixture_user() limit 1;

  return next is(public.iban_check_digits('370400440532013000'), '89',
    'DE89 3704 0044 0532 0130 00: Deutschland ist die Vorgabe');
  return next is(public.iban_check_digits('120300000000202051', 'DE'), '02',
    'DE02 1203 0000 0000 2020 51: einstellige Prüfziffer mit führender Null');
  return next is(public.iban_check_digits('WEST12345698765432', 'GB'), '82',
    'GB82 WEST 1234 5698 7654 32: Buchstaben in der Kontonummer, anderes Land');
  return next is(public.iban_check_digits('west12345698765432', 'gb'), '82',
    'Kleinschreibung ändert nichts');
  return next ok(public.iban_is_valid('DE' || public.iban_check_digits('500105175407324931') || '500105175407324931'),
    'Eine damit gebaute IBAN besteht die Prüfung');

  -- Ein Helfer für Importe und Tests, kein Teil der API.
  perform tests.act_as(a.auth_id);
  return next throws_ok($q$select public.iban_check_digits('370400440532013000')$q$,
    '42501', null, 'Für authenticated nicht aufrufbar');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($q$select public.iban_check_digits('370400440532013000')$q$,
    '42501', null, 'Für anon auch nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

-- Diese Datei definiert nur Testfunktionen; ausgeführt werden sie in
-- 99_runtests.sql. Ohne Plan hält pg_prove die Datei für kaputt.
select extensions.plan(1);
select extensions.pass('Tests für bisher ungetestete Funktionen sind eingespielt');
select * from extensions.finish();
