-- ===========================================================================
-- Beiträge: Tabellen, Beitragsarten, Preise, Staffel, Zuordnung, Antrag,
-- Rechte (Spezifikation Paket 3, Abschnitte 2 bis 4)
--
-- Pflichtpunkte aus Abschnitt 8: 6 (eine Art je Zeitraum), 7 (Wechsel, die
-- Zuordnung; der Lauf in 10_beitragslauf.sql), 8 (Korrektur), 12
-- (Preissperre), 14 (Antrag), 16 (Rechte).
--
-- Übernommen aus alt/11_forderungen.sql (Code nur einmal, Preissperre,
-- Übersicht mit Folgejahr), alt/46_ungetestete_rpcs.sql (Beitragsart
-- stilllegen, Rechte und Fehler) und alt/23_onboarding.sql (Beitragswahl im
-- Antrag). Bewusst geändert: Die Preissperre meldet check_violation statt
-- invalid_parameter_value (Spezifikation Paket 1, 1.5: Regel verletzt), sie
-- gilt nur für die betroffene Art und auch für einen Preis aus einem früheren
-- Jahr, der in ein berechnetes hineinwirkt. Codes bestehen aus Kleinbuchstaben,
-- Ziffern und Unterstrichen.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Das laufende Jahr in Europe/Berlin. */
create or replace function tests.jahr()
returns integer
language sql as $f$
  select extract(year from private.heute())::integer;
$f$;

/**
 * Eine Beitragsart für einen Test, direkt angelegt. p_preis gilt ab 1970,
 * also in jedem Jahr; null heißt ohne Preis. p_angaben: name, gemeinschaft,
 * alter_hoechstens, laufzeit_jahre, nachfolge_id, im_antrag, aktiv.
 */
create or replace function tests.beitragsart(p_preis integer default 10000, p_angaben jsonb default '{}'::jsonb)
returns uuid
language plpgsql as $f$
declare v_id uuid;
begin
  insert into public.beitragsarten
    (code, name, gemeinschaft, alter_hoechstens, laufzeit_jahre, nachfolge_id, im_antrag, aktiv)
  values (
    't_' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12),
    coalesce(p_angaben ->> 'name', 'Testart'),
    coalesce(p_angaben ->> 'gemeinschaft', 'keine')::public.gemeinschaftsart,
    (p_angaben ->> 'alter_hoechstens')::integer,
    (p_angaben ->> 'laufzeit_jahre')::integer,
    (p_angaben ->> 'nachfolge_id')::uuid,
    coalesce((p_angaben ->> 'im_antrag')::boolean, true),
    coalesce((p_angaben ->> 'aktiv')::boolean, true))
  returning id into v_id;
  if p_preis is not null then
    insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent) values (v_id, 1970, p_preis);
  end if;
  return v_id;
end; $f$;

/** Die jüngste Mitgliedschaft einer Person. */
create or replace function tests.mitgliedschaft(p_person uuid)
returns uuid
language sql as $f$
  select id from public.mitgliedschaften where person_id = p_person order by beginn desc limit 1;
$f$;

/** Ordnet der jüngsten Mitgliedschaft eine Art ab ihrem Beginn zu, direkt. */
create or replace function tests.zuordnen(p_person uuid, p_art uuid)
returns uuid
language sql as $f$
  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab)
  select m.id, p_art, m.beginn from public.mitgliedschaften m where m.id = tests.mitgliedschaft(p_person)
  returning id;
$f$;

/** Der Lauf zum Stichtag, wie ihn pg_cron startet. */
create or replace function tests.lauf(p_tag date)
returns table (erzeugt integer, summe_cent integer, uebersprungen integer)
language sql as $f$
  select * from private.beitraege_nachziehen(p_tag);
$f$;

/** Betrag der nicht stornierten Beitragsforderung einer Person im Jahr, sonst null. */
create or replace function tests.beitrag(p_person uuid, p_jahr integer)
returns integer
language sql as $f$
  select max(betrag_cent) from public.forderungen
  where person_id = p_person and art = 'beitrag' and zeitraum = p_jahr::text and storniert_am is null;
$f$;

/** Zahl der nicht stornierten Beitragsforderungen einer Person im Jahr. */
create or replace function tests.beitraege(p_person uuid, p_jahr integer)
returns integer
language sql as $f$
  select count(*)::integer from public.forderungen
  where person_id = p_person and art = 'beitrag' and zeitraum = p_jahr::text and storniert_am is null;
$f$;

/** Die Art der Zuordnung, die an p_tag gilt. */
create or replace function tests.art_am(p_person uuid, p_tag date)
returns uuid
language sql as $f$
  select z.beitragsart_id from public.beitragszuordnungen z
  where z.id = private.zuordnung_am(tests.mitgliedschaft(p_person), p_tag);
$f$;

-- ---------------------------------------------------------------------------
-- Tabellen und Stammdaten
-- ---------------------------------------------------------------------------

/** Die Beitragsarten aus der Spezifikation, 2.1, mit Preisen für 2026 und 2027. */
create or replace function tests.test_beitragsarten_stammdaten()
returns setof text language plpgsql as $f$
declare v_erw uuid := (select id from public.beitragsarten where code = 'erwachsener');
begin
  return next is((select string_agg(code, ', ' order by reihenfolge) from public.beitragsarten where code !~ '^t_'),
    'erwachsener, erwachsener_passiv, jugend, student, paare, schnuppern, beitragsbefreit, ehrenmitglied, trainer',
    'Die neun Beitragsarten der Spezifikation');
  return next is((select array[alter_hoechstens::text, nachfolge_id::text] from public.beitragsarten where code = 'jugend'),
    array['17', v_erw::text], 'Jugend bis 17, dann Erwachsener');
  return next is((select array[laufzeit_jahre::text, nachfolge_id::text] from public.beitragsarten where code = 'schnuppern'),
    array['1', v_erw::text], 'Schnuppern ein Jahr, dann Erwachsener');
  return next is((select array[gemeinschaft::text, nachfolge_id::text] from public.beitragsarten where code = 'paare'),
    array['paar', v_erw::text], 'Paare mit Gemeinschaft, danach Erwachsener');
  return next is((select string_agg(code, ', ' order by code) from public.beitragsarten where not im_antrag and code !~ '^t_'),
    'beitragsbefreit, ehrenmitglied, trainer', 'Nicht im Antrag: beitragsbefreit, ehrenmitglied, trainer');
  return next is(private.beitragspreis(v_erw, 2026), 19000, 'Erwachsener 2026: 190,00');
  return next is(private.beitragspreis(v_erw, 2027), 19000, 'und 2027 ebenso');
  return next is(private.beitragspreis((select id from public.beitragsarten where code = 'ehrenmitglied'), 2027), 0,
    'Ehrenmitglied kostet 0');
  return next is(private.beitragspreis(v_erw, 2025), null, 'Vor 2026 gibt es keinen Preis');
  return next ok(not exists (select 1 from public.beitragsarten where code = 'schluesselpfand'),
    'Das Schlüsselpfand ist keine Beitragsart mehr');
  return next is((select wert from public.einstellungen where schluessel = 'schluessel.pfand_cent'), '5000'::jsonb,
    'Das Pfand ist eingestellt');
end; $f$;

/** Regeln der Tabelle beitragsarten: Nachfolge Pflicht und schlicht. */
create or replace function tests.test_beitragsarten_regeln()
returns setof text language plpgsql as $f$
declare v_erw uuid := tests.beitragsart(); v_jug uuid;
begin
  return next throws_ok(
    $$ insert into public.beitragsarten (code, name, alter_hoechstens) values ('t_ohne_nachfolge', 'X', 17) $$,
    '23514', null, 'Mit Altersgrenze braucht die Art eine Nachfolge');
  return next throws_ok(
    $$ insert into public.beitragsarten (code, name, gemeinschaft) values ('t_paar_ohne', 'X', 'paar') $$,
    '23514', null, 'Mit Gemeinschaft ebenso');
  v_jug := tests.beitragsart(9000, jsonb_build_object('alter_hoechstens', 17, 'nachfolge_id', v_erw));
  return next throws_ok(format(
    $$ insert into public.beitragsarten (code, name, nachfolge_id) values ('t_nachfolge_jugend', 'X', %L) $$, v_jug),
    '23514', null, 'Die Nachfolge hat selbst keine Altersgrenze');
  return next throws_ok(format($$ update public.beitragsarten set laufzeit_jahre = 2, nachfolge_id = %L where id = %L $$,
      v_jug, v_erw),
    '23514', null, 'Eine Art, die Nachfolge ist, bekommt keine Laufzeit');
  return next throws_ok($$ insert into public.beitragsarten (code, name) values ('T-Gross', 'X') $$,
    '23514', null, 'Der Code besteht aus Kleinbuchstaben, Ziffern und Unterstrichen');
end; $f$;

/** Pflichtpunkt 6: Zu jedem Tag höchstens eine Beitragsart je Mitgliedschaft. */
create or replace function tests.test_eine_art_je_zeitraum()
returns setof text language plpgsql as $f$
declare a record; v_art uuid := tests.beitragsart(); v_m uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  perform tests.zuordnen(a.person_id, v_art);

  return next throws_ok(format(
    $$ insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab)
       values (%L, %L, %L) $$, v_m, tests.beitragsart(), make_date(tests.jahr() + 1, 1, 1)),
    '23P01', null, 'Eine zweite, überschneidende Zuordnung wird abgewiesen');

  update public.beitragszuordnungen set gueltig_bis = make_date(tests.jahr(), 12, 31) where mitgliedschaft_id = v_m;
  return next lives_ok(format(
    $$ insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab)
       values (%L, %L, %L) $$, v_m, tests.beitragsart(), make_date(tests.jahr() + 1, 1, 1)),
    'Eine anschließende geht');
  return next throws_ok(format(
    $$ insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, gueltig_bis)
       values (%L, %L, %L, %L) $$, v_m, v_art, '2030-01-01', '2029-12-31'),
    '23514', null, 'gueltig_bis liegt nicht vor gueltig_ab');
end; $f$;

/** Aus alt/01_constraints.sql: Dieselbe Beitragsforderung gibt es nur einmal, solange sie nicht storniert ist. */
create or replace function tests.test_doppelte_forderung_wird_verhindert()
returns setof text language plpgsql as $f$
declare a record; v_z uuid; v_f uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_z := tests.zuordnen(a.person_id, tests.beitragsart());
  insert into public.forderungen (person_id, mitgliedschaft_id, art, zeitraum, betrag_cent, bezeichnung, faellig_ab, beitragszuordnung_id)
  values (a.person_id, tests.mitgliedschaft(a.person_id), 'beitrag', '2026', 19000, 'Mitgliedsbeitrag 2026', '2026-01-01', v_z)
  returning id into v_f;

  return next throws_ok(format(
    $$ insert into public.forderungen (person_id, art, zeitraum, betrag_cent, bezeichnung, faellig_ab, beitragszuordnung_id)
       values (%L, 'beitrag', '2026', 19000, 'Mitgliedsbeitrag 2026', '2026-01-01', %L) $$, a.person_id, v_z),
    '23505', null, 'Ein zweiter Beitrag zu Zuordnung und Jahr wird abgewiesen');

  perform private.forderung_stornieren(v_f, 'Test');
  return next lives_ok(format(
    $$ insert into public.forderungen (person_id, art, zeitraum, betrag_cent, bezeichnung, faellig_ab, beitragszuordnung_id)
       values (%L, 'beitrag', '2026', 19000, 'Mitgliedsbeitrag 2026', '2026-01-01', %L) $$, a.person_id, v_z),
    'Nach dem Storno ist der Zeitraum wieder frei');
  return next throws_ok(format(
    $$ insert into public.forderungen (person_id, art, betrag_cent, bezeichnung, faellig_ab)
       values (%L, 'sonstiges', 0, 'Null', '2026-01-01') $$, a.person_id),
    '23514', null, 'Forderungen über 0 gibt es nicht');
  return next throws_ok(format($$ select private.forderung_stornieren(%L, 'noch mal') $$, v_f),
    '23514', null, 'Zweimal stornieren geht nicht');
  return next is(private.forderung_bezahlt(v_f), false, 'In Paket 3 ist keine Forderung bezahlt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 3. Beitragsarten pflegen
-- ---------------------------------------------------------------------------

create or replace function tests.test_beitragsart_speichern()
returns setof text language plpgsql as $f$
declare v record; v_id uuid; v_erw uuid := tests.beitragsart(19000); v_jug uuid;
        v_still uuid := tests.beitragsart(1, '{"aktiv": false}');
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(v.auth_id);

  v_id := public.beitragsart_speichern(null, '{"code": "t_neu", "name": "Neu", "beschreibung": "Für Tests"}');
  return next is((select array[code, name, beschreibung, gemeinschaft::text, im_antrag::text, aktiv::text]
                    from public.beitragsarten where id = v_id),
    array['t_neu', 'Neu', 'Für Tests', 'keine', 'true', 'true'], 'Anlegen mit Vorgaben');

  perform public.beitragsart_speichern(v_id, '{"name": "Neuer Name", "im_antrag": false, "reihenfolge": 5}');
  return next is((select array[code, name, beschreibung, im_antrag::text, reihenfolge::text]
                    from public.beitragsarten where id = v_id),
    array['t_neu', 'Neuer Name', 'Für Tests', 'false', '5'], 'Ändern lässt die übrigen Werte stehen');

  v_jug := public.beitragsart_speichern(null, jsonb_build_object(
    'code', 't_jug', 'name', 'Jugend', 'alter_hoechstens', 17, 'laufzeit_jahre', null, 'nachfolge_id', v_erw));
  return next is((select alter_hoechstens from public.beitragsarten where id = v_jug), 17, 'mit Altersgrenze und Nachfolge');

  return next throws_ok($$ select public.beitragsart_speichern(null, '{"code": "t_neu", "name": "Zweite"}') $$,
    '23505', 'Eine Beitragsart mit diesem Code gibt es schon.', 'Denselben Code gibt es nur einmal (aus alt/11)');
  return next throws_ok(format($$ select public.beitragsart_speichern(%L, '{"code": "t_anders"}') $$, v_id),
    '23514', 'Der Code lässt sich nach dem Anlegen nicht ändern.', 'Der Code bleibt');
  return next throws_ok($$ select public.beitragsart_speichern(null, '{"code": "t_x"}') $$,
    '22023', 'Der Name ist Pflicht.', 'Der Name ist Pflicht');
  return next throws_ok($$ select public.beitragsart_speichern(null, '{"name": "X"}') $$,
    '22023', 'Der Code ist Pflicht.', 'Der Code ist Pflicht');
  return next throws_ok(format($$ select public.beitragsart_speichern(%L, '{"farbe": "rot"}') $$, v_id),
    '22023', 'Unbekanntes Feld: farbe.', 'Unbekannte Schlüssel werden abgewiesen');
  return next throws_ok($$ select public.beitragsart_speichern(gen_random_uuid(), '{"name": "X"}') $$,
    'P0002', 'Diese Beitragsart gibt es nicht.', 'Eine unbekannte Art wird gemeldet');
  return next throws_ok($$ select public.beitragsart_speichern(null, '{"code": "t_a", "name": "A", "alter_hoechstens": 17}') $$,
    '22023', null, 'Mit Altersgrenze ohne Nachfolge abgewiesen');
  return next throws_ok(format($$ select public.beitragsart_speichern(null, '{"code": "t_b", "name": "B", "nachfolge_id": "%s"}') $$, v_jug),
    '23514', null, 'Eine Nachfolge mit Altersgrenze abgewiesen');
  return next throws_ok(format($$ select public.beitragsart_speichern(null, jsonb_build_object('code', 't_e', 'name', 'E',
      'alter_hoechstens', 17, 'nachfolge_id', %L)) $$, v_still),
    '23514', 'Die Nachfolge ist stillgelegt.', 'Eine stillgelegte Art ist keine Nachfolge (Befund der Prüfung)');
  return next throws_ok($$ select public.beitragsart_speichern(null, '{"code": "t_c", "name": "C", "gemeinschaft": "familie"}') $$,
    '22023', null, 'Eine unbekannte Gemeinschaft abgewiesen');
  return next throws_ok($$ select public.beitragsart_speichern(null, '{"code": "t_d", "name": "D", "alter_hoechstens": "17"}') $$,
    '22023', null, 'Die Altersgrenze ist eine Zahl');
  perform set_config('role', 'postgres', true);

  -- Gemeinschaft nicht mehr änderbar, sobald es Zuordnungen gibt.
  perform tests.zuordnen((select person_id from tests.person() limit 1), v_id);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_speichern(%L, jsonb_build_object('gemeinschaft', 'paar', 'nachfolge_id', %L)) $$,
      v_id, v_erw),
    '23514', null, 'Die Gemeinschaft lässt sich mit Zuordnungen nicht mehr ändern');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Aus alt/46_ungetestete_rpcs.sql: Beitragsart stilllegen und zurückholen. */
create or replace function tests.test_beitragsart_aktiv_setzen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; c record; v_art uuid := tests.beitragsart(); v_andere uuid := tests.beitragsart();
        v_nachfolge uuid := tests.beitragsart(); v_anzahl integer; v_mc uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.zuordnen(a.person_id, v_art);
  perform tests.zuordnen(b.person_id, v_art);
  perform tests.beitragsart(1, jsonb_build_object('alter_hoechstens', 17, 'nachfolge_id', v_nachfolge));

  v_mc := tests.mitgliedschaft(c.person_id);
  perform tests.act_as(v.auth_id);
  v_anzahl := public.beitragsart_aktiv_setzen(v_art, false);
  return next is(v_anzahl, 2, 'Die Funktion nennt die heute gültigen Zuordnungen');
  perform set_config('role', 'postgres', true);
  return next is((select aktiv from public.beitragsarten where id = v_art), false, 'Die Art ist stillgelegt');
  return next is((select aktiv from public.beitragsarten where id = v_andere), true, 'Eine andere bleibt aktiv');
  return next is((select count(*)::integer from public.beitragszuordnungen where beitragsart_id = v_art), 2,
    'Die bestehenden Zuordnungen bleiben');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_mc, v_art),
    '23514', 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.', 'Eine stillgelegte Art lässt sich nicht neu vergeben');
  return next is(public.beitragsart_aktiv_setzen(v_art, true), 2, 'Zurückholen nennt dieselbe Zahl');
  return next lives_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_mc, v_art),
    'Danach lässt sie sich wieder vergeben');
  perform public.beitragsart_aktiv_setzen(v_art, false);
  perform public.beitragsart_aktiv_setzen(v_art, null);
  return next is((select aktiv from public.beitragsarten where id = v_art), true, 'Ohne Angabe gilt die Art als aktiv');

  return next throws_ok(format($$ select public.beitragsart_aktiv_setzen(%L, false) $$, v_nachfolge),
    '23514', null, 'Eine Art, die Nachfolge einer anderen ist, lässt sich nicht stilllegen');
  return next throws_ok($$ select public.beitragsart_aktiv_setzen(gen_random_uuid(), false) $$,
    'P0002', null, 'Eine unbekannte Art wird gemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * Pflichtpunkt 12: Die Preissperre gilt nur für die betroffene Art und auch
 * für einen Preis aus einem früheren Jahr, der in ein berechnetes Jahr
 * hineinwirkt (aus alt/11_forderungen.sql, mit beiden Fehlern von damals).
 */
create or replace function tests.test_preissperre()
returns setof text language plpgsql as $f$
declare v record; a record; v_art uuid := tests.beitragsart(null); v_andere uuid := tests.beitragsart(null);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  perform tests.zuordnen(a.person_id, v_art);
  insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent) values
    (v_art, 2030, 8000), (v_andere, 2030, 5000);
  perform tests.lauf('2031-02-01');
  return next is(tests.beitrag(a.person_id, 2031), 8000, 'Der Lauf rechnet 2031 mit dem Preis von 2030');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragspreis_setzen(%L, 2031, 9999) $$, v_art),
    '23514', 'Für 2031 wurden mit dieser Beitragsart bereits Forderungen erzeugt. Der Preis lässt sich nicht mehr ändern.',
    'Ein berechnetes Jahr lässt keinen Preis mehr zu');
  return next throws_ok(format($$ select public.beitragspreis_setzen(%L, 2030, 9999) $$, v_art),
    '23514', null, 'Auch nicht der Preis von 2030, der in 2031 hineinwirkt');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Fortsetzung Pflichtpunkt 12: was erlaubt bleibt. */
create or replace function tests.test_preissperre_erlaubt()
returns setof text language plpgsql as $f$
declare v record; a record; v_art uuid := tests.beitragsart(null); v_andere uuid := tests.beitragsart(null);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  perform tests.zuordnen(a.person_id, v_art);
  insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent) values
    (v_art, 2030, 8000), (v_andere, 2030, 5000);
  perform tests.lauf('2031-02-01');

  perform tests.act_as(v.auth_id);
  return next lives_ok(format($$ select public.beitragspreis_setzen(%L, 2031, 6000) $$, v_andere),
    'Eine andere Art ist nicht gesperrt');
  return next lives_ok(format($$ select public.beitragspreis_setzen(%L, 2032, 9000) $$, v_art),
    'Das Folgejahr lässt sich eintragen');
  return next lives_ok(format($$ select public.beitragspreis_setzen(%L, 2029, 7000) $$, v_art),
    'Ein früheres Jahr, das nur bis vor 2030 wirkt, auch');
  return next throws_ok(format($$ select public.beitragspreis_setzen(%L, 2033, 500001) $$, v_art),
    '22023', 'Der Betrag muss zwischen 0,00 und 5000,00 Euro liegen.', 'Der Betrag hat Grenzen');
  return next throws_ok(format($$ select public.beitragspreis_setzen(%L, 2033, -1) $$, v_art),
    '22023', null, 'auch nach unten');
  return next lives_ok(format($$ select public.beitragspreis_setzen(%L, 2033, 0) $$, v_art), 'Null ist erlaubt');
  perform set_config('role', 'postgres', true);

  return next is((select betrag_cent from public.beitragspreise where beitragsart_id = v_art and gueltig_ab_jahr = 2032),
    9000, 'Der Preis für 2032 steht');

  -- Nach dem Storno der Forderung ist 2031 wieder frei.
  perform private.forderung_stornieren(
    (select id from public.forderungen where person_id = a.person_id and zeitraum = '2031'), 'Test');
  perform tests.act_as(v.auth_id);
  return next lives_ok(format($$ select public.beitragspreis_setzen(%L, 2031, 8500) $$, v_art),
    'Eine stornierte Forderung sperrt nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_beitragsstaffel_setzen()
returns setof text language plpgsql as $f$
declare v record; v_art uuid := tests.beitragsart(); v_zwei jsonb; v_neu jsonb; v_nach jsonb; v_leer jsonb;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(v.auth_id);
  perform public.beitragsstaffel_setzen(v_art,
    '[{"monat_von": 7, "monat_bis": 9, "anteil_prozent": 50}, {"monat_von": 10, "monat_bis": 12, "anteil_prozent": 0}]');
  perform set_config('role', 'postgres', true);
  v_zwei := private.staffel_von(v_art);

  perform tests.act_as(v.auth_id);
  perform public.beitragsstaffel_setzen(v_art, '[{"monat_von": 5, "monat_bis": 12, "anteil_prozent": 60}]');
  perform set_config('role', 'postgres', true);
  v_neu := private.staffel_von(v_art);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsstaffel_setzen(%L,
      '[{"monat_von": 7, "monat_bis": 9, "anteil_prozent": 50}, {"monat_von": 9, "monat_bis": 12, "anteil_prozent": 0}]') $$, v_art),
    '22023', 'Die Zeilen der Staffel überschneiden sich.', 'Überschneidende Zeilen werden abgewiesen');
  return next throws_ok(format($$ select public.beitragsstaffel_setzen(%L, '[{"monat_von": 9, "monat_bis": 7, "anteil_prozent": 50}]') $$, v_art),
    '22023', null, 'von nach bis wird abgewiesen');
  return next throws_ok(format($$ select public.beitragsstaffel_setzen(%L, '[{"monat_von": 1, "monat_bis": 2, "anteil_prozent": 101}]') $$, v_art),
    '22023', null, 'mehr als 100 % auch');
  return next throws_ok(format($$ select public.beitragsstaffel_setzen(%L, '[{"monat_von": 1, "monat_bis": 2}]') $$, v_art),
    '22023', null, 'eine Zeile ohne Anteil auch');
  return next throws_ok(format($$ select public.beitragsstaffel_setzen(%L, '[{"monat_von": 1, "monat_bis": 2, "anteil_prozent": 5, "x": 1}]') $$, v_art),
    '22023', 'Unbekanntes Feld: x.', 'und unbekannte Schlüssel');
  perform set_config('role', 'postgres', true);
  v_nach := private.staffel_von(v_art);

  perform tests.act_as(v.auth_id);
  perform public.beitragsstaffel_setzen(v_art, '[]');
  perform set_config('role', 'postgres', true);
  v_leer := private.staffel_von(v_art);

  return next is(v_zwei,
    '[{"monat_von": 7, "monat_bis": 9, "anteil_prozent": 50}, {"monat_von": 10, "monat_bis": 12, "anteil_prozent": 0}]'::jsonb,
    'Die Staffel steht');
  return next is(v_neu, '[{"monat_von": 5, "monat_bis": 12, "anteil_prozent": 60}]'::jsonb, 'Eine neue Staffel ersetzt die alte');
  return next is(v_nach, v_neu, 'Nach den Fehlern bleibt die bisherige');
  return next is(v_leer, '[]'::jsonb, 'Leer löscht die Staffel');
end; $f$;

/** Aus alt/11_forderungen.sql: Die Übersicht nennt den Preis und den des Folgejahrs. */
create or replace function tests.test_beitragsarten_uebersicht()
returns setof text language plpgsql as $f$
declare v record; a record; v_art uuid := tests.beitragsart(null); z record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent) values
    (v_art, 2039, 10000), (v_art, 2041, 11000);
  insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent) values (v_art, 7, 12, 50);
  perform tests.zuordnen(a.person_id, v_art);

  perform tests.act_as(v.auth_id);
  select * into z from public.beitragsarten_uebersicht(2040) u where u.id = v_art;
  return next is(array[z.preis_cent, z.preis_ab_jahr, z.naechster_preis_cent, z.naechster_preis_ab_jahr],
    array[10000, 2039, 11000, 2041], 'Preis des Jahres mit seinem Jahr und der nächste mit seinem');
  return next is(z.staffel, '[{"monat_von": 7, "monat_bis": 12, "anteil_prozent": 50}]'::jsonb, 'mit der Staffel');
  return next is(z.zuordnungen, 1, 'und der Zahl der Zuordnungen am 31.12.');
  return next throws_ok($$ select * from public.beitragsarten_uebersicht(-1) $$,
    '22023', 'Das Jahr ist ungültig.', 'Ein ungültiges Jahr wird abgewiesen');
  return next is((select u.zuordnungen from public.beitragsarten_uebersicht(extract(year from private.heute())::integer) u where u.id = v_art), 1,
    'im laufenden Jahr heute');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 4. Zuordnung
-- ---------------------------------------------------------------------------

/** Erste Zuordnung ab dem Beginn der Mitgliedschaft. */
create or replace function tests.test_zuordnen_erste()
returns setof text language plpgsql as $f$
declare v record; a record; v_art uuid := tests.beitragsart(); v_m uuid; v_z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  v_m := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"ab": "2040-01-01"}') $$, v_m, v_art),
    '22023', null, 'Bei der ersten Zuordnung gibt es kein ab');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"farbe": "rot"}') $$, v_m, v_art),
    '22023', 'Unbekanntes Feld: farbe.', 'Unbekannte Schlüssel werden abgewiesen');
  v_z := public.beitragsart_zuordnen(v_m, v_art, '{"hinweis": "Erste"}');
  perform set_config('role', 'postgres', true);

  return next is((select array[gueltig_ab::text, coalesce(gueltig_bis::text, '-'), hinweis, angelegt_von::text]
                    from public.beitragszuordnungen where id = v_z),
    array[(select beginn::text from public.mitgliedschaften where id = v_m), '-', 'Erste', v.person_id::text],
    'gilt ab dem Beginn, bis auf Weiteres, mit Hinweis und wer zugeordnet hat');

  perform tests.act_as(v.auth_id);
  perform public.beitragszuordnung_aendern(v_z, 'Geändert');
  perform set_config('role', 'postgres', true);
  return next is((select hinweis from public.beitragszuordnungen where id = v_z), 'Geändert', 'Der Hinweis lässt sich ändern');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragszuordnung_aendern(%L, repeat('x', 501)) $$, v_z),
    '22023', null, 'höchstens 500 Zeichen');
  return next throws_ok($$ select public.beitragszuordnung_aendern(gen_random_uuid(), 'x') $$,
    'P0002', null, 'Eine unbekannte Zuordnung wird gemeldet');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(gen_random_uuid(), %L) $$, v_art),
    'P0002', 'Diese Mitgliedschaft gibt es nicht.', 'Eine unbekannte Mitgliedschaft wird gemeldet');
  perform set_config('role', 'postgres', true);

  -- Eine beendete Mitgliedschaft bekommt nichts mehr.
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  v_art := tests.beitragsart();
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_m, v_art),
    '23514', 'Die Mitgliedschaft ist beendet.', 'Eine beendete Mitgliedschaft bekommt keine Art mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 7 (Zuordnung): Wechsel endet am 31.12. und beginnt am 01.01.; ein geplanter wird ersetzt und lässt sich entfernen. */
create or replace function tests.test_zuordnen_wechsel()
returns setof text language plpgsql as $f$
declare v record; a record; v_alt uuid := tests.beitragsart(10000); v_neu uuid := tests.beitragsart(20000);
        v_dritte uuid := tests.beitragsart(30000); v_m uuid; v_z1 uuid; v_z2 uuid; v_z3 uuid; v_jan date;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_z1 := tests.zuordnen(a.person_id, v_alt);
  v_jan := make_date(tests.jahr() + 1, 1, 1);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"ab": "%s"}') $$, v_m, v_neu, v_jan + 31),
    '22023', 'Ein Wechsel gilt ab einem 01.01. nach heute.', 'Ein Wechsel geht nur zum 01.01.');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"ab": "%s"}') $$, v_m, v_neu,
      v_jan - 365),
    '22023', null, 'und nicht rückwirkend');
  v_z2 := public.beitragsart_zuordnen(v_m, v_neu);
  perform set_config('role', 'postgres', true);

  return next is((select gueltig_bis from public.beitragszuordnungen where id = v_z1), v_jan - 1,
    'Die bisherige endet am 31.12.');
  return next is((select gueltig_ab from public.beitragszuordnungen where id = v_z2), v_jan,
    'die neue beginnt am 01.01.');
  return next is(tests.art_am(a.person_id, v_jan - 1), v_alt, 'Am 31.12. gilt die alte Art');
  return next is(tests.art_am(a.person_id, v_jan), v_neu, 'am 01.01. die neue');

  -- Eine geplante spätere Zuordnung wird ersetzt.
  perform tests.act_as(v.auth_id);
  v_z3 := public.beitragsart_zuordnen(v_m, v_dritte, jsonb_build_object('ab', v_jan));
  perform set_config('role', 'postgres', true);
  return next ok(not exists (select 1 from public.beitragszuordnungen where id = v_z2), 'Die geplante wird ersetzt');
  return next is(tests.art_am(a.person_id, v_jan), v_dritte, 'durch die neue');

  -- Entfernen: nur, was in der Zukunft beginnt; die vorige gilt wieder.
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragszuordnung_entfernen(%L) $$, v_z1),
    '23514', null, 'Eine Zuordnung, die schon gilt, lässt sich nicht entfernen');
  perform public.beitragszuordnung_entfernen(v_z3);
  perform set_config('role', 'postgres', true);
  return next ok(not exists (select 1 from public.beitragszuordnungen where id = v_z3), 'Die geplante ist entfernt');
  return next is((select gueltig_bis from public.beitragszuordnungen where id = v_z1), null,
    'Die vorige gilt wieder bis auf Weiteres');

  -- Dieselbe Art wie bisher hebt einen Plan auf.
  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(v_m, v_neu);
  perform public.beitragsart_zuordnen(v_m, v_alt);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = v_m), 1,
    'Dieselbe Art wie bisher hebt den Plan auf');

  -- Nicht nach dem Ende der Mitgliedschaft.
  update public.mitgliedschaften set ende = v_jan - 1 where id = v_m;
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_m, v_neu),
    '23514', 'Die Mitgliedschaft endet vorher.', 'Ein Wechsel nach dem Ende wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * Pflichtpunkt 8 (Zuordnung): Die Korrektur gilt ab dem laufenden Jahr
 * (Entscheidung von Lucas zu Frage 3). Beginnt die Zuordnung früher, wird sie
 * geteilt: Die alte behält ihre Art bis zum 31.12. des Vorjahres, die neue
 * gilt ab dem 01.01. Storniert wird nur die Forderung des laufenden Jahres.
 */
create or replace function tests.test_zuordnen_korrektur()
returns setof text language plpgsql as $f$
declare v record; v_alt uuid := tests.beitragsart(10000); v_neu uuid := tests.beitragsart(20000);
        v_p uuid; v_m uuid; v_z uuid; v_z2 uuid; v_f uuid; v_j integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_p := tests.mitglied_ab('Korrektur', make_date(v_j - 2, 3, 1));
  v_m := tests.mitgliedschaft(v_p);
  v_z := tests.zuordnen(v_p, v_alt);
  perform tests.lauf(make_date(v_j - 1, 6, 1));
  perform tests.lauf(private.heute());
  v_f := (select id from public.forderungen where beitragszuordnung_id = v_z and zeitraum = v_j::text);
  return next is(tests.beitrag(v_p, v_j), 10000, 'Erst mit der falschen Art berechnet');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"korrektur": true, "ab": "2040-01-01"}') $$, v_m, v_neu),
    '22023', null, 'Eine Korrektur hat kein ab');
  v_z2 := public.beitragsart_zuordnen(v_m, v_neu, '{"korrektur": true}');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"korrektur": true}') $$, v_m, v_neu),
    '23514', 'Die Mitgliedschaft hat diese Beitragsart schon.', 'Dieselbe Art noch einmal korrigieren geht nicht');
  perform set_config('role', 'postgres', true);

  return next ok(v_z2 <> v_z, 'Die Korrektur teilt die Zuordnung aus einem früheren Jahr');
  return next is((select array[beitragsart_id::text, gueltig_bis::text] from public.beitragszuordnungen where id = v_z),
    array[v_alt::text, make_date(v_j - 1, 12, 31)::text], 'Die alte behält ihre Art bis zum 31.12. des Vorjahres');
  return next is((select array[beitragsart_id::text, gueltig_ab::text, coalesce(gueltig_bis::text, '-'), coalesce(berechnet_bis::text, '-')]
                    from public.beitragszuordnungen where id = v_z2),
    array[v_neu::text, make_date(v_j, 1, 1)::text, '-', '-'], 'die neue gilt ab dem 01.01. mit der richtigen Art');
  return next ok((select storniert_am is not null and storno_grund = 'Korrektur der Beitragsart'
                    from public.forderungen where id = v_f),
    'Die Forderung des Jahres ist storniert');
  return next is(tests.beitraege(v_p, v_j - 1), 1, 'die des Vorjahres bleibt');
  perform tests.lauf(private.heute());
  return next is(tests.beitrag(v_p, v_j), 20000, 'Der Lauf erzeugt sie mit der neuen Art');
  return next is(tests.beitraege(v_p, v_j), 1, 'genau einmal');
end; $f$;

/** Korrektur einer Zuordnung, die im laufenden Jahr beginnt: ohne Teilung. */
create or replace function tests.test_zuordnen_korrektur_im_selben_jahr()
returns setof text language plpgsql as $f$
declare v record; v_alt uuid := tests.beitragsart(10000); v_neu uuid := tests.beitragsart(20000);
        v_p uuid; v_m uuid; v_z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_p := tests.mitglied_ab('Neu', make_date(tests.jahr(), 1, 1));
  v_m := tests.mitgliedschaft(v_p);
  v_z := tests.zuordnen(v_p, v_alt);
  perform tests.act_as(v.auth_id);
  return next is(public.beitragsart_zuordnen(v_m, v_neu, '{"korrektur": true}'), v_z, 'Dieselbe Zuordnung');
  perform set_config('role', 'postgres', true);
  return next is((select beitragsart_id from public.beitragszuordnungen where id = v_z), v_neu, 'mit der neuen Art');
  return next is((select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = v_m), 1, 'ohne Teilung');
end; $f$;

/** Entscheidung von Lucas zu Frage 4: Die Altersgrenze gilt auch beim Zuordnen. */
create or replace function tests.test_zuordnen_altersgrenze()
returns setof text language plpgsql as $f$
declare v record; v_erw uuid := tests.beitragsart(19000); v_jug uuid; v_alt uuid; v_jung uuid; v_ohne uuid; v_wird18 uuid;
        v_ma uuid; v_mj uuid; v_mo uuid; v_mw uuid; v_j integer := tests.jahr();
begin
  v_jug := tests.beitragsart(9000, jsonb_build_object('alter_hoechstens', 17, 'nachfolge_id', v_erw));
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_alt := tests.mitglied_ab('Alt', make_date(v_j, 1, 1), make_date(v_j - 30, 5, 1));
  v_jung := tests.mitglied_ab('Jung', make_date(v_j, 1, 1), make_date(v_j - 12, 5, 1));
  v_ohne := tests.mitglied_ab('Ohne', make_date(v_j, 1, 1), null);
  -- Wird im laufenden Jahr 18: dieses Jahr noch Jugend, ab dem 01.01. nicht mehr.
  v_wird18 := tests.mitglied_ab('Achtzehn', make_date(v_j, 1, 1), make_date(v_j - 18, 6, 1));
  v_ma := tests.mitgliedschaft(v_alt); v_mj := tests.mitgliedschaft(v_jung);
  v_mo := tests.mitgliedschaft(v_ohne); v_mw := tests.mitgliedschaft(v_wird18);
  perform tests.zuordnen(v_wird18, v_erw);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_ma, v_jug),
    '23514', 'Die Person ist für diese Beitragsart zu alt.', 'Über der Altersgrenze abgewiesen');
  return next lives_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_mj, v_jug), 'Darunter erlaubt');
  return next lives_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_mo, v_jug), 'Ohne Geburtsdatum erlaubt');
  return next lives_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"korrektur": true}') $$, v_mw, v_jug),
    'Wer dieses Jahr 18 wird, bekommt für dieses Jahr noch Jugend');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"ab": "%s"}') $$, v_mw, v_jug, make_date(v_j + 1, 1, 1)),
    '23514', 'Die Person ist für diese Beitragsart zu alt.', 'ab dem 01.01. danach nicht mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Entscheidung von Lucas zu Frage 4: Die Altersgrenze gilt im Antrag und bei der Annahme. */
create or replace function tests.test_antrag_altersgrenze()
returns setof text language plpgsql as $f$
declare v record; v_erw uuid := tests.beitragsart(19000); v_jug uuid; v_antrag uuid; v_zeile uuid;
begin
  v_jug := tests.beitragsart(9000, jsonb_build_object('alter_hoechstens', 17, 'nachfolge_id', v_erw));
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  return next throws_ok(format($$ select * from tests.antrag_einreichen(jsonb_build_array(
      tests.antrag_erwachsen('Alt', 'alt-jugend@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', %L::text))) $$, v_jug),
    '22023', null, 'Ein Erwachsener kann im Antrag keine Jugend wählen');
  v_antrag := tests.antrag_bestaetigt(jsonb_build_array(tests.antrag_erwachsen('Alt', 'alt-annahme@example.com', true)));
  v_zeile := tests.antragszeile(v_antrag, 'Alt');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L, jsonb_build_object('beitragsart_id', %L::text)) $$, v_zeile, v_jug),
    '23514', 'Die Person ist für diese Beitragsart zu alt.', 'und die Verwaltung bei der Annahme auch nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Die Übersicht der Zuordnungen einer Mitgliedschaft und mein_beitrag. */
create or replace function tests.test_beitragszuordnungen_und_mein_beitrag()
returns setof text language plpgsql as $f$
declare v record; a record; v_alt uuid := tests.beitragsart(10000, '{"name": "Alt"}');
        v_neu uuid := tests.beitragsart(20000, '{"name": "Neu"}'); v_m uuid; v_b jsonb; z record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  perform tests.zuordnen(a.person_id, v_alt);

  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(v_m, v_neu);
  select * into z from public.beitragszuordnungen(v_m) x order by x.gueltig_ab limit 1;
  return next is(array[z.beitragsart_name, z.preis_cent::text, z.betrag_cent::text, z.jahr::text],
    array['Alt', '10000', '10000', extract(year from private.heute())::text], 'Die Übersicht nennt Art, Preis und Betrag des Jahres');
  return next is((select count(*)::integer from public.beitragszuordnungen(v_m)), 2, 'mit allen Zuordnungen');
  return next throws_ok($$ select * from public.beitragszuordnungen(gen_random_uuid()) $$,
    'P0002', 'Diese Mitgliedschaft gibt es nicht.', 'Eine unbekannte Mitgliedschaft wird gemeldet');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  v_b := public.mein_beitrag();
  perform set_config('role', 'postgres', true);
  return next is(v_b #>> '{beitragsart,name}', 'Alt', 'mein_beitrag nennt die laufende Art');
  return next is((v_b #>> '{beitragsart,betrag_cent}')::integer, 10000, 'mit dem Betrag des Jahres');
  return next is(v_b #>> '{naechste,name}', 'Neu', 'und die geplante nächste');
  return next is((v_b #>> '{naechste,ab}')::date, make_date(tests.jahr() + 1, 1, 1), 'ab dem 01.01.');
  return next is(v_b -> 'partner', 'null'::jsonb, 'ohne Partner');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 14: Antrag
-- ---------------------------------------------------------------------------
create or replace function tests.test_antrag_optionen()
returns setof text language plpgsql as $f$
declare v_aus uuid := tests.beitragsart(1000, '{"im_antrag": false}');
        v_still uuid := tests.beitragsart(1000, '{"aktiv": false}');
        v_ja uuid := tests.beitragsart(4200, '{"name": "Im Antrag"}');
        v_liste uuid[]; z record;
begin
  insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent) values (v_ja, 10, 12, 0);

  perform tests.act_as_anon();
  select array_agg(o.id) into v_liste from public.antrag_optionen() o;
  select * into z from public.antrag_optionen() o where o.id = v_ja;
  perform set_config('role', 'postgres', true);

  return next ok(v_ja = any (v_liste), 'Ohne Anmeldung: eine aktive Art mit im_antrag erscheint');
  return next ok(not (v_aus = any (v_liste)), 'ohne im_antrag nicht');
  return next ok(not (v_still = any (v_liste)), 'stillgelegt nicht');
  return next ok(not ((select id from public.beitragsarten where code = 'ehrenmitglied') = any (v_liste)),
    'Ehrenmitglied steht nicht im Antrag');
  return next is(array[z.name, z.preis_cent::text, z.gemeinschaft::text], array['Im Antrag', '4200', 'keine'],
    'mit Name, Preis des laufenden Jahres und Gemeinschaft');
  return next is(z.staffel, '[{"monat_von": 10, "monat_bis": 12, "anteil_prozent": 0}]'::jsonb, 'und der Staffel');
end; $f$;

/** Aus alt/23_onboarding.sql: Die Wahl im Antrag wird geprüft. */
create or replace function tests.test_antrag_beitragswahl_pruefen()
returns setof text language plpgsql as $f$
declare e record; v_aus uuid := tests.beitragsart(1000, '{"im_antrag": false}');
        v_still uuid := tests.beitragsart(1000, '{"aktiv": false}'); v_ja uuid := tests.beitragsart();
begin
  select * into e from tests.person('Elternteil') limit 1;

  return next throws_ok(format($$ select * from tests.antrag_einreichen(jsonb_build_array(
      tests.antrag_erwachsen('Wahl', 'wahl-aus@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', %L::text))) $$, v_aus),
    '22023', 'Diese Beitragsart lässt sich im Antrag nicht wählen.', 'Eine Art ohne im_antrag wird abgewiesen');
  return next throws_ok(format($$ select * from tests.antrag_einreichen(jsonb_build_array(
      tests.antrag_erwachsen('Wahl', 'wahl-still@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', %L::text))) $$, v_still),
    '22023', null, 'eine stillgelegte auch');
  return next throws_ok($$ select * from tests.antrag_einreichen(jsonb_build_array(
      tests.antrag_erwachsen('Wahl', 'wahl-fremd@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', gen_random_uuid()::text))) $$,
    '22023', null, 'eine unbekannte auch');
  return next ok((select count(*) from tests.antrag_einreichen(jsonb_build_array(
      tests.antrag_erwachsen('Wahl', 'wahl-ja@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', v_ja::text)))) = 1,
    'Eine wählbare Art geht');

  perform tests.act_as(e.auth_id);
  return next throws_ok(format($$ select public.antrag_aus_konto(jsonb_build_object('personen', jsonb_build_array(
      jsonb_build_object('vorname', 'Kai', 'nachname', 'Konto', 'geschlecht', 'maennlich',
                         'geburtsdatum', (private.heute() - interval '10 years')::date,
                         'gewuenschte_beitragsart_id', %L)))) $$, v_aus),
    '22023', null, 'Auch aus dem Konto nur eine wählbare Art');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 14: Die Annahme legt die erste Zuordnung an; bei einer Paar-Art keine. */
create or replace function tests.test_antrag_annahme_zuordnung()
returns setof text language plpgsql as $f$
declare v record; v_wunsch uuid := tests.beitragsart(); v_andere uuid := tests.beitragsart();
        v_paar uuid; v_antrag uuid; v_zeile uuid; z_wunsch uuid; z_paar uuid; z_ohne uuid; z_spaet uuid; r1 record; r2 record; r3 record; r4 record;
begin
  v_paar := tests.beitragsart(15000, jsonb_build_object('gemeinschaft', 'paar', 'nachfolge_id', v_andere));
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_antrag := tests.antrag_bestaetigt(jsonb_build_array(
    tests.antrag_erwachsen('Wunsch', 'wunsch-a@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', v_wunsch::text),
    tests.antrag_erwachsen('Anders', 'anders-a@example.com') || jsonb_build_object('gewuenschte_beitragsart_id', v_wunsch::text),
    tests.antrag_erwachsen('Paar', 'paar-a@example.com') || jsonb_build_object('gewuenschte_beitragsart_id', v_paar::text),
    tests.antrag_erwachsen('Ohne', 'ohne-a@example.com')));

  v_zeile := tests.antragszeile(v_antrag, 'Anders');
  z_wunsch := tests.antragszeile(v_antrag, 'Wunsch');
  z_paar := tests.antragszeile(v_antrag, 'Paar');
  z_ohne := tests.antragszeile(v_antrag, 'Ohne');
  z_spaet := tests.antragszeile(tests.antrag_bestaetigt(jsonb_build_array(
    tests.antrag_erwachsen('Spaet', 'spaet-a@example.com', true)
      || jsonb_build_object('gewuenschte_beitragsart_id', v_wunsch::text))), 'Spaet');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L, '{"beitragsart_id": "kaputt"}') $$,
      v_zeile),
    '22023', null, 'Eine kaputte Art wird abgewiesen');
  select * into r1 from public.antragsperson_annehmen(z_wunsch, jsonb_build_object('beginn', private.heute() + 3));
  select * into r2 from public.antragsperson_annehmen(v_zeile, jsonb_build_object('beitragsart_id', v_andere));
  select * into r3 from public.antragsperson_annehmen(z_paar);
  select * into r4 from public.antragsperson_annehmen(z_ohne);
  perform set_config('role', 'postgres', true);

  return next is((select array[beitragsart_id::text, gueltig_ab::text] from public.beitragszuordnungen
                   where mitgliedschaft_id = r1.mitgliedschaft_id),
    array[v_wunsch::text, (private.heute() + 3)::text], 'Die gewünschte Art ab dem Beginn der Mitgliedschaft');
  return next is((select beitragsart_id from public.beitragszuordnungen where mitgliedschaft_id = r2.mitgliedschaft_id),
    v_andere, 'Die Verwaltung kann eine andere wählen');
  return next is((select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = r3.mitgliedschaft_id),
    0, 'Bei einer Paar-Art entsteht keine Zuordnung');
  return next is((select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = r4.mitgliedschaft_id),
    0, 'Ohne Art auch nicht');

  -- Stillgelegt seit dem Antrag: Die Verwaltung wählt eine andere oder keine.
  update public.beitragsarten set aktiv = false where id = v_wunsch;
  v_zeile := z_spaet;
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select * from public.antragsperson_annehmen(%L) $$, v_zeile),
    '23514', 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.', 'Eine inzwischen stillgelegte Art wird gemeldet');
  select * into r1 from public.antragsperson_annehmen(v_zeile, '{"beitragsart_id": null}');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = r1.mitgliedschaft_id),
    0, 'Mit beitragsart_id null ausdrücklich ohne Art');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 16: Rechte
-- ---------------------------------------------------------------------------

/** Lesen: eigene Forderungen und Zuordnungen, der Zahler die seines Kindes, ein Fremder nichts. */
create or replace function tests.test_beitraege_lesen()
returns setof text language plpgsql as $f$
declare a record; e record; k record; z record; gross record; f record; v record;
        v_art uuid := tests.beitragsart(); v_still uuid := tests.beitragsart(1, '{"aktiv": false}');
begin
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  -- Volljähriges Kind: Die Vertretung ist abgelaufen, der Elternteil zahlt weiter.
  select * into z from tests.person('Zahler', null, true, false) limit 1;
  select * into gross from tests.kind(z.person_id, true, (private.heute() - interval '19 years')::date) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.zuordnen(a.person_id, v_art);
  perform tests.zuordnen(k.person_id, v_art);
  perform tests.zuordnen(gross.person_id, v_art);
  perform tests.lauf(private.heute());

  perform tests.act_as(a.auth_id);
  return next is((select array_agg(distinct person_id) from public.forderungen), array[a.person_id],
    'Ein Mitglied liest seine eigenen Forderungen, nur die');
  return next is((select count(*)::integer from public.beitragszuordnungen), 1, 'und seine Zuordnung');
  return next ok(exists (select 1 from public.beitragsarten where id = v_art), 'Es sieht die aktiven Beitragsarten');
  return next ok(not exists (select 1 from public.beitragsarten where id = v_still), 'nicht die stillgelegten');
  return next ok(exists (select 1 from public.beitragspreise where beitragsart_id = v_art), 'und ihre Preise');
  return next is((select count(*)::integer from public.beitragsgemeinschaften), 0, 'keine Gemeinschaften');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select array_agg(distinct person_id) from public.forderungen), array[k.person_id],
    'Der Elternteil liest die Forderungen seines Kindes');
  return next is((select count(*)::integer from public.beitragszuordnungen), 1, 'und seine Zuordnung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(z.auth_id);
  return next is((select array_agg(distinct person_id) from public.forderungen), array[gross.person_id],
    'Der Zahler eines volljährigen Kindes liest dessen Forderungen');
  return next is((select count(*)::integer from public.beitragszuordnungen), 1, 'und Zuordnung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(f.auth_id);
  return next is((select count(*)::integer from public.forderungen), 0, 'Ein Fremder liest keine Forderungen');
  return next is((select count(*)::integer from public.beitragszuordnungen), 0, 'und keine Zuordnungen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next ok((select count(*) from public.forderungen where person_id in (a.person_id, k.person_id)) = 2,
    'Der Vorstand liest alle');
  return next ok(exists (select 1 from public.beitragsarten where id = v_still), 'auch stillgelegte Arten');
  perform set_config('role', 'postgres', true);
end; $f$;

/** mein_beitrag: für sich, für das Kind, als Zahler; Fremde und Unangemeldete nicht. */
create or replace function tests.test_mein_beitrag_rechte()
returns setof text language plpgsql as $f$
declare a record; e record; k record; z record; gross record; v_art uuid := tests.beitragsart(4711);
begin
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into z from tests.person('Zahler', null, true, false) limit 1;
  select * into gross from tests.kind(z.person_id, true, (private.heute() - interval '19 years')::date) limit 1;
  perform tests.zuordnen(k.person_id, v_art);
  perform tests.zuordnen(gross.person_id, v_art);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next is((public.mein_beitrag() ->> 'person_id')::uuid, k.person_id, 'Der Elternteil liest den Beitrag des Kindes');
  return next is((public.mein_beitrag() #>> '{beitragsart,betrag_cent}')::integer, 4711, 'mit Betrag');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(z.auth_id, gross.person_id::text);
  return next is((public.mein_beitrag() ->> 'person_id')::uuid, gross.person_id, 'Der Zahler auch ohne Vertretung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(a.auth_id, k.person_id::text);
  return next throws_ok('select public.mein_beitrag()', '42501', null, 'Ein Fremder nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(a.auth_id, 'unsinn');
  return next throws_ok('select public.mein_beitrag()', '42501', null, 'Unsinn im Kopf auch nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is(public.mein_beitrag() -> 'beitragsart', 'null'::jsonb, 'Ohne Zuordnung keine Art');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select public.mein_beitrag()', '42501', null, 'Unangemeldet nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * Entscheidung von Lucas zu Frage 8: Der Hinweis an der Zuordnung ist ein
 * interner Vermerk. Der Stornogrund ist eine Auskunft an das Mitglied.
 */
create or replace function tests.test_beitraege_interne_texte()
returns setof text language plpgsql as $f$
declare a record; v record; v_m uuid; v_z uuid; v_f uuid; v_b jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_z := tests.zuordnen(a.person_id, tests.beitragsart());
  update public.beitragszuordnungen set hinweis = 'Nur intern' where id = v_z;
  perform tests.lauf(private.heute());
  v_f := (select id from public.forderungen where beitragszuordnung_id = v_z);
  perform private.forderung_stornieren(v_f, 'Doppelt angelegt');

  perform tests.act_as(a.auth_id);
  return next throws_ok('select hinweis from public.beitragszuordnungen', '42501', null,
    'Das Mitglied liest den Hinweis an der Zuordnung nicht');
  return next lives_ok('select id, beitragsart_id, gueltig_ab, gueltig_bis, berechnet_bis from public.beitragszuordnungen',
    'die übrigen Spalten schon');
  return next is((select storno_grund from public.forderungen where id = v_f), 'Doppelt angelegt',
    'Den Stornogrund liest das Mitglied');
  v_b := public.mein_beitrag();
  perform set_config('role', 'postgres', true);
  return next ok(v_b::text not like '%Nur intern%', 'mein_beitrag liefert den Hinweis nicht');

  perform tests.act_as(v.auth_id);
  return next throws_ok('select hinweis from public.beitragszuordnungen', '42501', null,
    'Auch der Vorstand liest ihn nicht direkt');
  return next is((select z.hinweis from public.beitragszuordnungen(v_m) z where z.id = v_z), 'Nur intern',
    'sondern über beitragszuordnungen()');
  perform set_config('role', 'postgres', true);
  return next ok(col_description('public.forderungen'::regclass,
      (select attnum from pg_attribute where attrelid = 'public.forderungen'::regclass and attname = 'storno_grund')) like '%Auskunft%',
    'Der Spaltenkommentar hält fest, dass der Stornogrund eine Auskunft an das Mitglied ist');
end; $f$;

/** Niemand schreibt direkt; anon liest nichts. */
create or replace function tests.test_beitraege_kein_direkter_schreibzugriff()
returns setof text language plpgsql as $f$
declare m record; v record; v_tabelle text; v_konto uuid; v_wer text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into v from tests.person('Admin', 'vorstand') limit 1;

  foreach v_wer in array array['Mitglied', 'Vorstand'] loop
    v_konto := case v_wer when 'Mitglied' then m.auth_id else v.auth_id end;
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_konto);
    foreach v_tabelle in array array['beitragsarten', 'beitragspreise', 'beitragsstaffeln', 'beitragszuordnungen',
                                     'beitragsgemeinschaften', 'forderungen'] loop
      return next throws_ok(format('insert into public.%I default values', v_tabelle),
        '42501', null, format('%s: kein insert in %s', v_wer, v_tabelle));
      return next throws_ok(format('update public.%I set angelegt_am = now()', v_tabelle),
        '42501', null, format('%s: kein update in %s', v_wer, v_tabelle));
      return next throws_ok(format('delete from public.%I', v_tabelle),
        '42501', null, format('%s: kein delete in %s', v_wer, v_tabelle));
    end loop;
  end loop;
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  foreach v_tabelle in array array['beitragsarten', 'beitragspreise', 'beitragsstaffeln', 'beitragszuordnungen',
                                   'beitragsgemeinschaften', 'forderungen'] loop
    return next throws_ok(format('select count(*) from public.%I', v_tabelle),
      '42501', null, format('anon liest %s nicht', v_tabelle));
  end loop;
  perform set_config('role', 'postgres', true);
end; $f$;

/** Spezifikation 1.6: Jede RPC des Pakets weist Unangemeldete und Mitglieder ohne volle Rechte ab. */
create or replace function tests.test_beitraege_rpcs_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare m record; p record; v_aufruf text; v_m uuid; v_art uuid := tests.beitragsart();
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;
  v_m := tests.mitgliedschaft(m.person_id);

  foreach v_aufruf in array array[
    format($$ select public.beitragsart_speichern(null, '{"code": "t_x", "name": "X"}') $$),
    format($$ select public.beitragsart_aktiv_setzen(%L, false) $$, v_art),
    format($$ select public.beitragspreis_setzen(%L, 2040, 100) $$, v_art),
    format($$ select public.beitragsstaffel_setzen(%L, '[]') $$, v_art),
    $$ select * from public.beitragsarten_uebersicht(2040) $$,
    format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_m, v_art),
    format($$ select public.beitragszuordnung_aendern(gen_random_uuid(), 'x') $$),
    $$ select public.beitragszuordnung_entfernen(gen_random_uuid()) $$,
    format($$ select * from public.beitragszuordnungen(%L) $$, v_m),
    format($$ select public.beitragsgemeinschaft_bilden(%L, %L, %L) $$, v_m, v_m, v_art),
    $$ select public.beitragsgemeinschaft_aufloesen(gen_random_uuid()) $$,
    format($$ select public.schluessel_setzen(%L, true) $$, v_m),
    format($$ select public.pfand_erledigen(%L) $$, v_m),
    $$ select * from public.pfand_hinweise() $$,
    $$ select * from public.beitraege_nachziehen_jetzt() $$,
    $$ select public.beitraege_vorschau(null) $$
  ] loop
    perform tests.act_as(m.auth_id);
    return next throws_ok(v_aufruf, '42501', null, 'Mitglied: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
    perform tests.act_as(p.auth_id);
    return next throws_ok(v_aufruf, '42501', null, 'Platzwart: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
    perform tests.act_as_anon();
    return next throws_ok(v_aufruf, '42501', null, 'anon: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
  end loop;
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Beiträge sind eingespielt');
select * from extensions.finish();
