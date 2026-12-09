-- ===========================================================================
-- Forderungen entstehen
--
-- Der wichtigste Test steht ganz oben: ein zweiter Beitragslauf darf keine
-- doppelte Forderung erzeugen. Wer im Januar zweimal auf den Knopf drueckt,
-- wuerde sonst jedem Mitglied den Beitrag zweimal abbuchen - der teuerste
-- denkbare Fehler in dieser App.
--
-- Wie in den anderen Dateien werden hier nur Funktionen definiert; ausgefuehrt
-- werden sie in 99_runtests.sql.
-- ===========================================================================

/** Eine Beitragsart mit Preis, ueber die RPCs angelegt. */
create or replace function tests.fixture_beitragsart(
  p_name text, p_jahr integer, p_cents integer
)
returns uuid language plpgsql as $f$
declare adm record; v_id uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  perform tests.act_as(adm.auth_id);
  select public.upsert_fee_type(null, 'zztest-' || substr(gen_random_uuid()::text, 1, 8),
                                p_name) into v_id;
  perform public.set_fee_price(v_id, p_jahr, p_cents);
  perform set_config('role', 'postgres', true);
  return v_id;
end; $f$;

/** Ein Mitglied mit zugewiesener Beitragsart. */
create or replace function tests.fixture_beitragszahler(p_art uuid, p_jahr integer)
returns table (member_id uuid, auth_id uuid) language plpgsql as $f$
declare u record; adm record;
begin
  select * into u from tests.fixture_user() limit 1;
  select * into adm from tests.fixture_user('admin') limit 1;
  perform tests.act_as(adm.auth_id);
  perform public.set_member_fee(u.member_id, p_art, p_jahr);
  perform set_config('role', 'postgres', true);
  return query select u.member_id, u.auth_id;
end; $f$;

-- ---------------------------------------------------------------------------
-- Der Beitragslauf
-- ---------------------------------------------------------------------------

/**
 * Der Kern: zweimal starten erzeugt nicht zweimal.
 *
 * Getragen wird das vom Teilindex charges_one_per_member_kind_period, nicht
 * von einer Pruefung im Code - ein zweiter Aufruf im selben Moment kann
 * deshalb auch nicht durchschluepfen.
 */
create or replace function tests.test_zweiter_beitragslauf_erzeugt_nichts()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; u record;
        v1 record; v2 record; v_anzahl integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Erwachsene', 2031, 12000);
  select * into u from tests.fixture_beitragszahler(v_art, 2031) limit 1;

  perform tests.act_as(adm.auth_id);
  select * into v1 from public.fee_run_execute(2031);
  select * into v2 from public.fee_run_execute(2031);
  perform set_config('role', 'postgres', true);

  select count(*)::integer into v_anzahl
  from public.charges where member_id = u.member_id and kind = 'fee' and period_label = '2031';

  return next ok(v1.erzeugt >= 1, 'Der erste Lauf erzeugt Forderungen');
  return next is(v2.erzeugt, 0, 'Der zweite Lauf erzeugt keine einzige mehr');
  return next is(v_anzahl, 1, 'Das Mitglied hat genau eine Beitragsforderung');
  return next is(
    (select amount_cents from public.charges
      where member_id = u.member_id and kind = 'fee' and period_label = '2031'),
    12000, 'mit dem Betrag der Beitragsart');
end; $f$;

/**
 * Die Forderung geht immer an das Mitglied selbst, auch bei Kindern.
 *
 * Jeder zahlt fuer sich: payer_id ist gleich member_id. Bei einem Kind liegt
 * am Kind ein eigenes Mandat, dessen Konto den Eltern gehoert.
 */
create or replace function tests.test_beitragsforderung_geht_an_das_mitglied()
returns setof text language plpgsql as $f$
-- "kind" waere als Variablenname mehrdeutig: charges hat eine Spalte kind.
declare adm record; sohn record; v_art uuid; v_payer uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Jugend', 2032, 6000);
  select * into sohn from tests.fixture_beitragszahler(v_art, 2032) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.fee_run_execute(2032);
  perform set_config('role', 'postgres', true);

  select c.payer_id into v_payer from public.charges c
   where c.member_id = sohn.member_id and c.kind = 'fee' and c.period_label = '2032';

  return next is(v_payer, sohn.member_id, 'Der Zahler ist das Mitglied selbst');
end; $f$;

/**
 * Ein fehlender Preis bricht den ganzen Lauf ab.
 *
 * Ein Teilergebnis waere hier gefaehrlicher als ein Fehler: wer nicht in der
 * Datei steht, faellt niemandem auf, und das Mitglied waere stillschweigend
 * beitragsfrei gestellt.
 */
create or replace function tests.test_fehlender_preis_bricht_den_lauf_ab()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; v_ohne uuid; u record; v record; v_anzahl integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Aktiv', 2033, 10000);
  select * into u from tests.fixture_beitragszahler(v_art, 2033) limit 1;

  -- Eine zweite Art ohne Preis, demselben Mitglied zugewiesen
  perform tests.act_as(adm.auth_id);
  select public.upsert_fee_type(null, 'zztest-ohnepreis', 'ZZTest Ohne Preis') into v_ohne;
  perform public.set_member_fee(u.member_id, v_ohne, 2033);

  return next throws_ok(
    format('select public.fee_run_execute(%L)', 2033),
    '22023',
    null,
    'Der Lauf bricht ab, wenn zu einer Beitragsart der Preis fehlt');
  perform set_config('role', 'postgres', true);

  select count(*)::integer into v_anzahl
  from public.charges where period_label = '2033' and kind = 'fee';
  return next is(v_anzahl, 0, 'und hinterlaesst keine einzige halbe Forderung');
end; $f$;

/** Ein Sonderbetrag ersetzt den Preis der Beitragsart. */
create or replace function tests.test_sonderbetrag_gilt_im_beitragslauf()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; u record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Ehren', 2034, 12000);
  select * into u from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.set_member_fee(u.member_id, v_art, 2034, 1);
  perform public.fee_run_execute(2034);
  perform set_config('role', 'postgres', true);

  return next is(
    (select amount_cents from public.charges
      where member_id = u.member_id and period_label = '2034' and kind = 'fee'),
    1, 'Der Sonderbetrag ersetzt den Preis der Beitragsart');
end; $f$;

/** Nur Administratoren starten den Lauf. */
create or replace function tests.test_beitragslauf_nur_admin()
returns setof text language plpgsql as $f$
declare u record;
begin
  select * into u from tests.fixture_user() limit 1;
  perform tests.act_as(u.auth_id);
  return next throws_ok(
    'select public.fee_run_execute(2035)', '42501', null,
    'Ein normales Mitglied startet keinen Beitragslauf');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Eine erlassene Forderung gibt den Idempotenz-Index frei. */
create or replace function tests.test_erlassene_forderung_kann_neu_entstehen()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; u record; v_id uuid; v record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Neu', 2036, 9000);
  select * into u from tests.fixture_beitragszahler(v_art, 2036) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.fee_run_execute(2036);
  select id into v_id from public.charges
   where member_id = u.member_id and period_label = '2036' and kind = 'fee';
  perform public.waive_charge(v_id, 'Falscher Preis');
  select * into v from public.fee_run_execute(2036);
  perform set_config('role', 'postgres', true);

  return next ok(v.erzeugt >= 1, 'Nach dem Erlass entsteht die Forderung neu');
  return next is(
    (select count(*)::integer from public.charges
      where member_id = u.member_id and period_label = '2036' and kind = 'fee'),
    2, 'Die erlassene bleibt als Beleg stehen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Beitragsarten und Preise
-- ---------------------------------------------------------------------------

/**
 * Ein Preis laesst sich nicht mehr aendern, wenn das Jahr schon berechnet ist.
 *
 * Anders als bei den Getraenken gibt es hier keine eingefrorene Kopie an der
 * Buchung - Historie und gestellte Betraege wuerden auseinanderlaufen.
 */
create or replace function tests.test_preis_nach_berechnung_gesperrt()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; u record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Gesperrt', 2037, 8000);
  select * into u from tests.fixture_beitragszahler(v_art, 2037) limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.fee_run_execute(2037);

  return next throws_ok(
    format('select public.set_fee_price(%L, %L, 9999)', v_art, 2037),
    '22023', null,
    'Ein bereits berechnetes Jahr laesst keine Preisaenderung mehr zu');

  -- Das Folgejahr dagegen schon: eine beschlossene Erhoehung muss eintragbar sein
  perform public.set_fee_price(v_art, 2038, 9000);
  perform set_config('role', 'postgres', true);

  return next is(
    (select amount_cents from public.fee_prices
      where fee_type_id = v_art and valid_from_year = 2038),
    9000, 'Der Preis fuers Folgejahr laesst sich eintragen');
end; $f$;

/** Die Uebersicht nennt den Preis des Folgejahrs. */
create or replace function tests.test_fee_type_overview_zeigt_folgejahr()
returns setof text language plpgsql as $f$
declare adm record; v_art uuid; v record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  v_art := tests.fixture_beitragsart('ZZTest Vorschau', 2040, 10000);

  perform tests.act_as(adm.auth_id);
  perform public.set_fee_price(v_art, 2041, 11000);
  select * into v from public.fee_type_overview(2040) o where o.id = v_art;
  perform set_config('role', 'postgres', true);

  return next is(v.preis_cents, 10000, 'Die Uebersicht zeigt den geltenden Preis');
  return next is(v.naechster_preis_cents, 11000, 'und den beschlossenen fuers Folgejahr');
  return next is(v.naechster_preis_ab_jahr, 2041, 'mit dem Jahr, ab dem er gilt');
end; $f$;

/** Ein doppelter Code wird abgewiesen. */
create or replace function tests.test_beitragsart_code_nur_einmal()
returns setof text language plpgsql as $f$
declare adm record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  perform tests.act_as(adm.auth_id);
  perform public.upsert_fee_type(null, 'zztest-doppelt', 'ZZTest Erste');

  return next throws_ok(
    'select public.upsert_fee_type(null, ''zztest-doppelt'', ''ZZTest Zweite'')',
    '23505', null,
    'Denselben Code gibt es nur einmal');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Forderungen einzeln
-- ---------------------------------------------------------------------------

/** Eine eingereichte Forderung laesst sich nicht mehr erlassen. */
create or replace function tests.test_eingereichte_forderung_nicht_erlassbar()
returns setof text language plpgsql as $f$
declare adm record; u record; v_id uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into u from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  select public.create_manual_charge(u.member_id, 'misc', 500, 'ZZTest Schluessel') into v_id;
  perform set_config('role', 'postgres', true);

  update public.charges set status = 'submitted' where id = v_id;

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    format('select public.waive_charge(%L, ''Versehen'')', v_id),
    '22023', null,
    'Was in einem eingereichten Lauf steckt, laesst sich nicht erlassen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Eine Forderung von Hand geht ebenfalls an das Mitglied selbst. */
create or replace function tests.test_manuelle_forderung_geht_an_das_mitglied()
returns setof text language plpgsql as $f$
declare adm record; sohn record; v_id uuid;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into sohn from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  select public.create_manual_charge(sohn.member_id, 'misc', 1500, 'ZZTest Trikot') into v_id;
  perform set_config('role', 'postgres', true);

  return next is(
    (select payer_id from public.charges where id = v_id), sohn.member_id,
    'Auch eine Forderung von Hand geht an das Mitglied selbst');
end; $f$;

/** Ohne Beschreibung keine Forderung. */
create or replace function tests.test_manuelle_forderung_braucht_beschreibung()
returns setof text language plpgsql as $f$
declare adm record; u record;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into u from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    format('select public.create_manual_charge(%L, ''misc'', 500, '' '')', u.member_id),
    '22023', null,
    'Ohne Beschreibung weiss spaeter niemand mehr, wofuer die Forderung war');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Das Mitglied sieht seine Forderung. */
create or replace function tests.test_mitglied_sieht_eigene_forderung()
returns setof text language plpgsql as $f$
declare adm record; u record; v_anzahl integer;
begin
  select * into adm from tests.fixture_user('admin') limit 1;
  select * into u from tests.fixture_user() limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.create_manual_charge(u.member_id, 'misc', 700, 'ZZTest Ball');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(u.auth_id);
  select count(*)::integer into v_anzahl from public.my_charges();
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 1, 'Die Forderung taucht im eigenen Konto auf');
end; $f$;

-- Diese Datei definiert nur Testfunktionen; ausgefuehrt werden sie in
-- 99_runtests.sql. Ohne Plan haelt pg_prove die Datei fuer kaputt.
select extensions.plan(1);
select extensions.pass('Tests fuer die Forderungen sind eingespielt');
select * from extensions.finish();
