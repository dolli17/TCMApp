-- ===========================================================================
-- Plätze, Arten, Tabellen der Belegungen und ihre Sichtbarkeit (Spezifikation
-- Paket 5, Abschnitte 2 und 3, Stammdaten- und Lese-RPCs für Plätze und Arten)
--
-- Pflichtpunkte aus Abschnitt 8:
--    1  keine Überschneidung, auch per insert als Tabellenbesitzer:
--       test_keine_ueberschneidung
--    2  Sorte der Belegung ist die Sorte der Art: test_sorte_der_art
--   12  Sichtbarkeit nach 7 Tagen: test_sichtbarkeit_alter_belegungen
--   13  (Teil) Stammdaten-RPCs weisen den Platzwart ab:
--       test_stammdaten_nur_volle_rechte
--   22  (Teil) anon liest keine Tabelle: test_tabellen_anon_und_schreiben
--
-- Übernommen aus alt/01_constraints.sql (Doppelbuchung, Form des Zeitraums,
-- Buchung ohne Mitglied, Mitspieler oder Gast), alt/07_platzverwaltung.sql
-- (Plätze, Arten), alt/34_haertung_welle4.sql (Spalten und Zeitraum),
-- alt/43_security_audit.sql (alte Buchungen nur für Beteiligte, Teil
-- Mitspieler) und alt/42_app_rpcs.sql (Plätze und Arten).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer für die Pakete-5-Dateien 15 bis 19
-- ---------------------------------------------------------------------------

/** Ein eigener Platz, aktiv oder stillgelegt. */
create or replace function tests.platz(p_aktiv boolean default true)
returns uuid
language plpgsql as $f$
declare v_id uuid; v_kurz text := substr(gen_random_uuid()::text, 1, 6);
begin
  insert into public.plaetze (name, kurzname, zusatz, position, aktiv)
  values ('Testplatz ' || v_kurz, 'T' || v_kurz, 'Sandplatz', 100, p_aktiv)
  returning id into v_id;
  return v_id;
end; $f$;

/** Id einer Art über den Schlüssel. */
create or replace function tests.art(p_schluessel text)
returns uuid
language sql as $f$
  select id from public.belegungsarten where schluessel = p_schluessel;
$f$;

/** Ein Zeitpunkt in Europe/Berlin: heute plus p_tage, zur vollen Stunde p_stunde. */
create or replace function tests.slot(p_tage integer, p_stunde integer)
returns timestamptz
language sql as $f$
  select ((private.heute() + p_tage)::timestamp + make_interval(hours => p_stunde)) at time zone 'Europe/Berlin';
$f$;

/** Eine Buchung direkt in der Tabelle, an den RPCs vorbei. */
create or replace function tests.buchung(
  p_platz uuid, p_beginn timestamptz, p_person uuid,
  p_art text default 'einzel', p_mitspieler uuid[] default '{}', p_gaeste text[] default '{}'
)
returns uuid
language plpgsql as $f$
declare v_id uuid; v_p uuid; v_g text;
begin
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, person_id, angelegt_von)
  values (p_platz, tstzrange(p_beginn, p_beginn + interval '1 hour', '[)'), 'buchung',
          tests.art(p_art), p_person, p_person)
  returning id into v_id;
  foreach v_p in array p_mitspieler loop
    insert into public.mitspieler (belegung_id, person_id) values (v_id, v_p);
  end loop;
  foreach v_g in array p_gaeste loop
    insert into public.mitspieler (belegung_id, gast_name) values (v_id, v_g);
  end loop;
  return v_id;
end; $f$;

/** Eine Sperrung direkt in der Tabelle. */
create or replace function tests.sperrung(
  p_platz uuid, p_von timestamptz, p_bis timestamptz, p_art text default 'platzpflege'
)
returns uuid
language plpgsql as $f$
declare v_id uuid;
begin
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel)
  values (p_platz, tstzrange(p_von, p_bis, '[)'), 'sperrung', tests.art(p_art), 'Testsperrung')
  returning id into v_id;
  return v_id;
end; $f$;

-- ---------------------------------------------------------------------------
-- Stammdaten der Migration
-- ---------------------------------------------------------------------------

create or replace function tests.test_stammdaten_der_migration()
returns setof text language plpgsql as $f$
begin
  return next is(
    (select array_agg(schluessel || ':' || sorte order by position) from public.belegungsarten
      where schluessel in ('einzel', 'doppel', 'training', 'verbandsspiel', 'platzpflege')),
    array['einzel:buchung', 'doppel:buchung', 'training:sperrung', 'verbandsspiel:sperrung', 'platzpflege:sperrung'],
    'Die fünf Arten stehen in der Migration');
  return next is(
    (select row(dauer_minuten, min_spieler, max_spieler, mitspieler_pflicht, zaehlt_kontingent)::text
       from public.belegungsarten where schluessel = 'einzel'),
    '(60,2,2,t,t)', 'Einzel: 60 Minuten, 2 bis 2, Mitspieler Pflicht, zählt');
  return next is(
    (select row(dauer_minuten, min_spieler, max_spieler, mitspieler_pflicht, zaehlt_kontingent)::text
       from public.belegungsarten where schluessel = 'doppel'),
    '(60,3,4,t,t)', 'Doppel: 60 Minuten, 3 bis 4, Mitspieler Pflicht, zählt');
  return next is(
    (select jsonb_object_agg(schluessel, wert) from public.einstellungen
      where schluessel like 'buchung.%' and schluessel <> 'buchung.namen_sichtbar'),
    '{"buchung.max_offen": 0, "buchung.vorlauf_tage": 7, "buchung.oeffnung": "08:00", "buchung.schluss": "21:00",
      "buchung.raster_minuten": 30, "buchung.anzeige_minuten": 60, "buchung.gastgebuehr_cent": 1000}'::jsonb,
    'Die sieben Einstellungen mit ihren Vorgaben');
end; $f$;

-- ---------------------------------------------------------------------------
-- Regeln der Tabellen
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 1, aus alt/01_constraints.sql. */
create or replace function tests.test_keine_ueberschneidung()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); v_anderer uuid := tests.platz();
        s timestamptz := tests.slot(30, 10); v_id uuid;
begin
  select * into a from tests.person() limit 1;
  v_id := tests.buchung(v_platz, s, a.person_id);

  return next throws_ok(
    format('select tests.buchung(%L, %L, %L)', v_platz, s, a.person_id),
    '23P01', null, 'Dieselbe Zeit auf demselben Platz wird abgelehnt');
  return next throws_ok(
    format('select tests.buchung(%L, %L, %L)', v_platz, s + interval '30 minutes', a.person_id),
    '23P01', null, 'eine teilweise Überlappung auch');
  return next throws_ok(
    format('select tests.sperrung(%L, %L, %L)', v_platz, s - interval '2 hours', s + interval '15 minutes'),
    '23P01', null, 'Eine Sperrung schneidet eine Buchung nicht, auch als Tabellenbesitzer');
  return next lives_ok(
    format('select tests.buchung(%L, %L, %L)', v_platz, s + interval '1 hour', a.person_id),
    'Ein direkt angrenzender Zeitraum geht (halboffen)');
  return next lives_ok(
    format('select tests.buchung(%L, %L, %L)', v_anderer, s, a.person_id),
    'Dieselbe Zeit auf einem anderen Platz geht');

  -- Eine Sperrung zuerst, dann die Buchung.
  perform tests.sperrung(v_anderer, s + interval '3 hours', s + interval '5 hours');
  return next throws_ok(
    format('select tests.buchung(%L, %L, %L)', v_anderer, s + interval '4 hours', a.person_id),
    '23P01', null, 'Eine Buchung schneidet eine Sperrung nicht');

  update public.belegungen set storniert_am = now() where id = v_id;
  return next lives_ok(
    format('select tests.sperrung(%L, %L, %L)', v_platz, s, s + interval '1 hour'),
    'Nach dem Storno ist die Zeit wieder frei');
end; $f$;

/** Pflichtpunkt 2. */
create or replace function tests.test_sorte_der_art()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); s timestamptz := tests.slot(30, 12);
begin
  select * into a from tests.person() limit 1;

  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, person_id)
              values (%L, tstzrange(%L, %L, '[)'), 'buchung', %L, %L)$q$,
           v_platz, s, s + interval '1 hour', tests.art('training'), a.person_id),
    '23503', null, 'Eine Buchung mit einer Art der Sorte Sperrung wird abgelehnt');
  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel)
              values (%L, tstzrange(%L, %L, '[)'), 'sperrung', %L, 'X')$q$,
           v_platz, s, s + interval '1 hour', tests.art('einzel')),
    '23503', null, 'eine Sperrung mit einer Buchungsart ebenso');

  perform tests.buchung(v_platz, s, a.person_id);
  return next throws_ok(
    $q$update public.belegungsarten set sorte = 'sperrung', dauer_minuten = null, min_spieler = null,
         max_spieler = null, mitspieler_pflicht = null, zaehlt_kontingent = null where schluessel = 'einzel'$q$,
    '23503', null, 'Die Sorte einer benutzten Art lässt sich nicht wechseln');
end; $f$;

/** Form des Zeitraums, Bucher und Mitspieler; aus alt/01_constraints.sql. */
create or replace function tests.test_regeln_der_belegung()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); s timestamptz := tests.slot(30, 14); v_id uuid;
begin
  select * into a from tests.person() limit 1;

  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, person_id)
              values (%L, tstzrange(%L, %L, '[]'), 'buchung', %L, %L)$q$,
           v_platz, s, s + interval '1 hour', tests.art('einzel'), a.person_id),
    '23514', null, 'Ein nicht halboffener Zeitraum wird abgelehnt');
  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id)
              values (%L, tstzrange(%L, %L, '[)'), 'buchung', %L)$q$,
           v_platz, s, s + interval '1 hour', tests.art('einzel')),
    '23514', null, 'Eine Buchung ohne Bucher wird abgelehnt');
  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, person_id)
              values (%L, tstzrange(%L, %L, '[)'), 'sperrung', %L, %L)$q$,
           v_platz, s, s + interval '1 hour', tests.art('training'), a.person_id),
    '23514', null, 'Eine Sperrung hat keinen Bucher');
  return next throws_ok(
    format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, person_id, titel)
              values (%L, tstzrange(%L, %L, '[)'), 'buchung', %L, %L, 'Titel')$q$,
           v_platz, s, s + interval '1 hour', tests.art('einzel'), a.person_id),
    '23514', null, 'Eine Buchung hat keinen Titel');

  v_id := tests.buchung(v_platz, s, a.person_id);
  return next throws_ok(
    format('insert into public.mitspieler (belegung_id) values (%L)', v_id),
    '23514', null, 'Ein Mitspieler ist eine Person oder ein Gast');
  return next throws_ok(
    format('insert into public.mitspieler (belegung_id, person_id, gast_name) values (%L, %L, %L)',
           v_id, a.person_id, 'Gast'),
    '23514', null, 'nicht beides');
  return next throws_ok(
    format('insert into public.mitspieler (belegung_id, gast_name) values (%L, %L)', v_id, '  '),
    '23514', null, 'Ein Gastname ist nicht leer');
  insert into public.mitspieler (belegung_id, person_id) values (v_id, a.person_id);
  return next throws_ok(
    format('insert into public.mitspieler (belegung_id, person_id) values (%L, %L)', v_id, a.person_id),
    '23505', null, 'Eine Person steht je Belegung höchstens einmal');

  return next throws_ok(
    format('update public.belegungen set storniert_am = now(), sucht_mitspieler = true where id = %L', v_id),
    '23514', null, 'Eine stornierte Buchung sucht nicht');
  update public.belegungen set sucht_mitspieler = true, suche_lk_von = 5, suche_lk_bis = 15, suche_fuer = 'weiblich'
   where id = v_id;
  update public.belegungen set sucht_mitspieler = false where id = v_id;
  return next is(
    (select row(suche_lk_von, suche_lk_bis, suche_fuer)::text from public.belegungen where id = v_id),
    '(,,)', 'Endet die Suche, leert der Trigger die Filter');
  return next throws_ok(
    format($q$update public.belegungen set sucht_mitspieler = true, suche_fuer = 'divers' where id = %L$q$, v_id),
    '23514', null, 'Die Suche „für“ kennt nur weiblich und maennlich');
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen und Schreiben der Tabellen
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 22 (Teil): anon liest keine Tabelle; kein Client schreibt. */
create or replace function tests.test_tabellen_anon_und_schreiben()
returns setof text language plpgsql as $f$
declare m record; v record; v_tabelle text; v_konto uuid; v_wer text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;

  foreach v_wer in array array['Mitglied', 'Vorstand'] loop
    v_konto := case v_wer when 'Mitglied' then m.auth_id else v.auth_id end;
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_konto);
    foreach v_tabelle in array array['plaetze', 'belegungsarten', 'serien', 'belegungen', 'mitspieler'] loop
      return next throws_ok(format('insert into public.%I default values', v_tabelle),
        '42501', null, format('%s: kein insert in %s', v_wer, v_tabelle));
      return next throws_ok(format('update public.%I set id = id', v_tabelle),
        '42501', null, format('%s: kein update in %s', v_wer, v_tabelle));
      return next throws_ok(format('delete from public.%I', v_tabelle),
        '42501', null, format('%s: kein delete in %s', v_wer, v_tabelle));
    end loop;
  end loop;
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  foreach v_tabelle in array array['plaetze', 'belegungsarten', 'serien', 'belegungen', 'mitspieler'] loop
    return next throws_ok(format('select count(*) from public.%I', v_tabelle),
      '42501', null, format('anon liest %s nicht', v_tabelle));
  end loop;
  perform set_config('role', 'postgres', true);
end; $f$;

/** Plätze, Arten und Serien lesen Mitglieder, nicht Ehemalige oder Unfertige. */
create or replace function tests.test_stammdaten_lesen()
returns setof text language plpgsql as $f$
declare m record; e record; n record; v_platz uuid := tests.platz();
begin
  select * into m from tests.person() limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into n from tests.person('Neu') limit 1;
  update public.personen set onboarding_abgeschlossen_am = null where id = n.person_id;

  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.plaetze where id = v_platz), 1, 'Ein Mitglied liest die Plätze');
  return next ok((select count(*) from public.belegungsarten) >= 5, 'und die Arten');
  return next lives_ok('select count(*) from public.serien', 'und die Serien');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  return next is((select count(*)::integer from public.plaetze), 0, 'Ohne Mitgliedschaft keine Plätze');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(n.auth_id);
  return next is((select count(*)::integer from public.belegungsarten), 0, 'Mit offenem Onboarding keine Arten');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * Pflichtpunkt 12 und die Spalten für authenticated; aus
 * alt/34_haertung_welle4.sql und alt/43_security_audit.sql.
 */
create or replace function tests.test_sichtbarkeit_alter_belegungen()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; pw record; el record; k record;
        v_platz uuid := tests.platz();
        v_alt uuid; v_eigen uuid; v_neu uuid; v_kind uuid; v_drei uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id) limit 1;

  v_alt := tests.buchung(v_platz, tests.slot(-30, 10), b.person_id, 'doppel', array[fremd.person_id]);
  update public.belegungen set storniert_am = now(), storno_grund = 'privat' where id = v_alt;
  v_eigen := tests.buchung(v_platz, tests.slot(-31, 10), a.person_id);
  v_kind := tests.buchung(v_platz, tests.slot(-32, 10), k.person_id);
  v_drei := tests.buchung(v_platz, tests.slot(-3, 10), b.person_id, 'doppel', array[fremd.person_id]);
  v_neu := tests.buchung(v_platz, tests.slot(2, 10), b.person_id);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.belegungen where id = v_neu), 1,
    'Eine künftige fremde Buchung steht im Plan');
  return next lives_ok(
    'select id, platz_id, zeit, sorte, belegungsart_id, serie_id, titel, storniert_am, sucht_mitspieler, angelegt_am from public.belegungen',
    'mit allen Spalten, die der Plan braucht');
  return next throws_ok('select person_id from public.belegungen', '42501', null, 'Den Bucher liest ein Mitglied nicht (TCM-120)');
  return next throws_ok('select storno_grund from public.belegungen', '42501', null, 'Den Storno-Grund liest ein Mitglied nicht');
  return next throws_ok('select angelegt_von from public.belegungen', '42501', null, 'wer angelegt hat, nicht');
  return next throws_ok('select storniert_von from public.belegungen', '42501', null, 'wer storniert hat, nicht');
  return next throws_ok('select suche_lk_von from public.belegungen', '42501', null, 'die Filter der Suche nicht');
  return next is((select count(*)::integer from public.belegungen where id = v_alt), 0,
    'Eine fremde Buchung von vor einem Monat nicht');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_alt), 0,
    'und nicht ihre Mitspieler');
  return next is((select count(*)::integer from public.belegungen where id = v_drei), 1,
    'Die von vor drei Tagen schon');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_drei), 1,
    'samt Mitspielern');
  return next is((select count(*)::integer from public.belegungen where id = v_eigen), 1, 'Die eigene alte schon');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(fremd.auth_id);
  return next is((select count(*)::integer from public.belegungen where id = v_alt), 1,
    'Der Mitspieler sieht die alte Buchung');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_alt), 1,
    'samt Besetzung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.belegungen where id in (v_alt, v_eigen, v_kind)), 3,
    'Der Platzwart sieht auch alte Buchungen');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_alt), 1,
    'samt Besetzung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(el.auth_id);
  return next is((select count(*)::integer from public.belegungen where id = v_kind), 0,
    'Der Elternteil ohne Mitgliedschaft sieht ohne Kopf nichts');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  return next is((select count(*)::integer from public.belegungen where id = v_kind), 1,
    'mit dem Kopf des Kindes dessen alte Buchung');
  return next is((select count(*)::integer from public.belegungen where id = v_eigen), 0,
    'aber keine fremde alte');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Stammdaten-RPCs (aus alt/07_platzverwaltung.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_platz_anlegen_und_stilllegen()
returns setof text language plpgsql as $f$
declare adm record; a record; v_id uuid; v_offen integer;
begin
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  select * into a from tests.person() limit 1;

  perform tests.act_as(adm.auth_id);
  v_id := public.platz_speichern(null, ' Platz ZZTest ', 'ZZ', 'Sandplatz');
  return next isnt(v_id, null, 'Ein Platz lässt sich anlegen');
  return next is((select position from public.plaetze where id = v_id),
    (select max(position) from public.plaetze), 'Er landet hinten');
  return next throws_ok('select public.platz_speichern(null, ''platz zztest'', ''ZZ2'')',
    '23505', 'Einen Platz mit diesem Namen gibt es schon.', 'Denselben Namen gibt es nicht zweimal');
  return next throws_ok('select public.platz_speichern(null, '''', ''ZZ'')',
    '22023', 'Name und Kurzname sind Pflicht.', 'Ohne Namen geht es nicht');
  return next throws_ok('select public.platz_speichern(null, ''Platz Lang'', ''ZZZZZZZZZZZZZZZZZZZZZ'')',
    '22023', null, 'Ein Kurzname über 20 Zeichen wird abgewiesen');
  return next throws_ok(format('select public.platz_speichern(%L, ''Platz Y'', ''Y'')', gen_random_uuid()),
    'P0002', 'Diesen Platz gibt es nicht.', 'Einen unbekannten Platz ändert niemand');
  perform public.platz_speichern(v_id, 'Platz ZZTest', 'ZZ', 'Hartplatz');
  perform set_config('role', 'postgres', true);
  return next is((select zusatz from public.plaetze where id = v_id), 'Hartplatz', 'Der Zusatz ist geändert');

  perform tests.buchung(v_id, tests.slot(2, 10), a.person_id);
  perform tests.act_as(adm.auth_id);
  v_offen := public.platz_aktiv_setzen(v_id, false);
  perform set_config('role', 'postgres', true);
  return next is(v_offen, 1, 'Beim Stilllegen nennt die RPC die künftigen Belegungen');
  return next is((select aktiv from public.plaetze where id = v_id), false, 'Der Platz ist stillgelegt');

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.plaetze_aktiv() p where p.id = v_id), 0,
    'plaetze_aktiv kennt ihn nicht mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_plaetze_sortieren()
returns setof text language plpgsql as $f$
declare adm record; v_a uuid := tests.platz(); v_b uuid := tests.platz(); v_anzahl integer;
begin
  select * into adm from tests.person('Admin', 'vorstand') limit 1;

  perform tests.act_as(adm.auth_id);
  v_anzahl := public.plaetze_sortieren(array[v_b, v_a]);
  return next is(public.plaetze_sortieren(null), 0, 'Eine leere Liste ändert nichts');
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 2, 'Beide Plätze wurden neu einsortiert');
  return next ok((select position from public.plaetze where id = v_b) < (select position from public.plaetze where id = v_a),
    'Die Reihenfolge folgt der Liste');
end; $f$;

create or replace function tests.test_belegungsart_speichern()
returns setof text language plpgsql as $f$
declare adm record; a record; v_id uuid; v_zweite uuid; v_sperre uuid;
begin
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  select * into a from tests.person() limit 1;

  perform tests.act_as(adm.auth_id);
  v_id := public.belegungsart_speichern('zztest', 'ZZ Test', 'buchung', 60, 2, 4, true, true);
  return next isnt(v_id, null, 'Eine Buchungsart lässt sich anlegen');
  v_zweite := public.belegungsart_speichern('zztest', 'ZZ Test neu', 'buchung', 90, 2, 4, true, false);
  return next is(v_zweite, v_id, 'Derselbe Schlüssel trifft dieselbe Art');
  return next throws_ok(
    'select public.belegungsart_speichern(''zzbad'', ''Kaputt'', ''buchung'', 60, 4, 2, true, true)',
    '22023', 'Die Obergrenze darf nicht unter der Untergrenze liegen.', 'Obergrenze unter Untergrenze wird abgewiesen');
  return next throws_ok(
    'select public.belegungsart_speichern(''zzbad'', ''Kaputt'', ''buchung'', 10, 2, 2, true, true)',
    '22023', 'Die Dauer muss zwischen 15 und 1440 Minuten liegen.', 'eine Dauer unter 15 Minuten ebenso');
  return next throws_ok(
    'select public.belegungsart_speichern(''zzbad'', ''Kaputt'', ''buchung'', 60, 0, 2, true, true)',
    '22023', 'Es spielt mindestens ein Spieler.', 'und null Spieler');
  return next throws_ok(
    'select public.belegungsart_speichern(''ZZ-Bad'', ''Kaputt'', ''buchung'', 60, 2, 2, true, true)',
    '22023', null, 'Der Schlüssel folgt der Form');
  return next throws_ok(
    'select public.belegungsart_speichern(''zzbad'', ''Kaputt'', ''buchung'')',
    '22023', 'Eine Buchungsart braucht Dauer, Spielerzahlen, Mitspielerpflicht und Kontingent.',
    'Eine Buchungsart ohne Regeln wird abgewiesen');
  v_sperre := public.belegungsart_speichern('zzsperre', 'ZZ Sperre', 'sperrung', 60, 2, 2, true, true);
  perform set_config('role', 'postgres', true);

  return next is((select row(name, dauer_minuten, zaehlt_kontingent)::text from public.belegungsarten where id = v_id),
    '("ZZ Test neu",90,f)', 'Die Änderung ist angekommen');
  return next is((select row(dauer_minuten, min_spieler, mitspieler_pflicht)::text from public.belegungsarten where id = v_sperre),
    '(,,)', 'Eine Sperrung hat weder Dauer noch Spieler');

  perform tests.buchung(tests.platz(), tests.slot(3, 10), a.person_id, 'zztest');
  perform tests.act_as(adm.auth_id);
  return next throws_ok(
    'select public.belegungsart_speichern(''zztest'', ''ZZ Test'', ''sperrung'')',
    '23514', 'Die Sorte einer Art, die schon belegt wurde, lässt sich nicht ändern.',
    'Die Sorte einer belegten Art bleibt');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 13 (Teil): Die vier Stammdaten-RPCs weisen Platzwart und Mitglied ab. */
create or replace function tests.test_stammdaten_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare pw record; a record; v_wer record; v_platz uuid := tests.platz();
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into a from tests.person() limit 1;

  for v_wer in select * from (values ('Der Platzwart', pw.auth_id), ('Ein Mitglied', a.auth_id)) w(name, konto) loop
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_wer.konto);
    return next throws_ok('select public.platz_speichern(null, ''Platz X'', ''X'')',
      '42501', 'Das dürfen nur Vorstand und App Admin.', v_wer.name || ' legt keinen Platz an');
    return next throws_ok(format('select public.platz_aktiv_setzen(%L, false)', v_platz),
      '42501', 'Das dürfen nur Vorstand und App Admin.', v_wer.name || ' legt keinen still');
    return next throws_ok(format('select public.plaetze_sortieren(array[%L]::uuid[])', v_platz),
      '42501', 'Das dürfen nur Vorstand und App Admin.', v_wer.name || ' sortiert nicht');
    return next throws_ok('select public.belegungsart_speichern(''zz'', ''ZZ'', ''sperrung'')',
      '42501', 'Das dürfen nur Vorstand und App Admin.', v_wer.name || ' pflegt keine Arten');
  end loop;
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select public.platz_speichern(null, ''Platz X'', ''X'')',
    '42501', null, 'anon ruft die Stammdaten-RPCs nicht');
  return next throws_ok('select * from public.plaetze_aktiv()', '42501', null, 'und nicht plaetze_aktiv');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Lese-RPCs der Mitglieder; aus alt/42_app_rpcs.sql. */
create or replace function tests.test_plaetze_und_arten_aktiv()
returns setof text language plpgsql as $f$
declare a record; n record; v_platz uuid := tests.platz(); v_still uuid := tests.platz(false);
begin
  select * into a from tests.person() limit 1;
  select * into n from tests.person('Neu') limit 1;
  update public.personen set onboarding_abgeschlossen_am = null where id = n.person_id;

  perform tests.act_as(a.auth_id);
  return next is((select p.zusatz from public.plaetze_aktiv() p where p.id = v_platz), 'Sandplatz',
    'plaetze_aktiv liefert den Platz mit Zusatz');
  return next is((select count(*)::integer from public.plaetze_aktiv() p where p.id = v_still), 0,
    'einen stillgelegten nicht');
  return next is((select array_agg(x.schluessel order by x.position) from public.belegungsarten_aktiv('buchung') x
                   where x.schluessel in ('einzel', 'doppel')),
    array['einzel', 'doppel'], 'belegungsarten_aktiv liefert die Buchungsarten');
  return next is((select count(*)::integer from public.belegungsarten_aktiv('sperrung') x where x.schluessel = 'einzel'), 0,
    'nach Sorte getrennt');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(n.auth_id);
  return next throws_ok('select * from public.plaetze_aktiv()', '42501', 'Das geht nur für Mitglieder.',
    'Ohne abgeschlossenes Onboarding keine Plätze');
  return next throws_ok('select * from public.belegungsarten_aktiv(''buchung'')', '42501', 'Das geht nur für Mitglieder.',
    'und keine Arten');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Hilfen
-- ---------------------------------------------------------------------------

create or replace function tests.test_belegung_text()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); v_id uuid;
begin
  select * into a from tests.person() limit 1;
  v_id := tests.buchung(v_platz, ('2030-07-04 18:30'::timestamp at time zone 'Europe/Berlin'), a.person_id);
  return next is(private.belegung_text(v_id),
    '04.07.2030 um 18:30 Uhr auf ' || (select name from public.plaetze where id = v_platz),
    'belegung_text nennt Tag, Uhrzeit in Berlin und Platz');
end; $f$;

/** belegung_melden: Person und Vertreter, betrifft die Person, nicht wer handelt. */
create or replace function tests.test_belegung_melden()
returns setof text language plpgsql as $f$
declare a record; el record; k record; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id, true) limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id);

  perform tests.als(a.auth_id);
  perform private.belegung_melden(v_id, k.person_id, 'buchung_eingetragen', 'T', 'Text');
  perform private.belegung_melden(v_id, a.person_id, 'buchung_eingetragen', 'T', 'Text');
  perform tests.als(null);

  return next is(
    (select array_agg(empfaenger_id::text order by empfaenger_id) from public.benachrichtigungen
      where belegung_id = v_id and betrifft_id = k.person_id),
    (select array_agg(x::text order by x) from unnest(array[k.person_id, el.person_id]) x),
    'Kind und Elternteil bekommen die Nachricht, betrifft ist das Kind');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id), 0,
    'Wer selbst handelt, bekommt nichts');

  perform tests.als(a.auth_id);
  perform private.belegung_melden(v_id, k.person_id, 'buchung_eingetragen', 'T', 'Text');
  perform tests.als(null);
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and empfaenger_id = k.person_id), 1,
    'Gleiches liegt nicht doppelt bereit');
  perform tests.als(a.auth_id);
  perform private.belegung_melden(v_id, k.person_id, 'buchung_ausgetragen', 'T', 'Text');
  perform tests.als(null);
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id), 0,
    'Ein- und gleich wieder austragen hebt sich auf');
end; $f$;

/** Freitexte haben Grenzen (alt/34_haertung_welle4.sql). */
create or replace function tests.test_freitext_grenzen()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := null;
begin
  select * into a from tests.person() limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(30, 10), a.person_id, 'einzel');
  return next throws_ok(format($q$insert into public.mitspieler (belegung_id, gast_name) values (%L, repeat('g', 101))$q$, v_id),
    '23514', null, 'Ein Gastname hat höchstens 100 Zeichen');
  return next lives_ok(format($q$insert into public.mitspieler (belegung_id, gast_name) values (%L, repeat('g', 100))$q$, v_id), '100 gehen');
  return next throws_ok(format($q$update public.belegungen set storniert_am = now(), storniert_von = %L, storno_grund = repeat('r', 501) where id = %L$q$,
                               a.person_id, v_id),
    '23514', null, 'Ein Storno-Grund hat höchstens 500 Zeichen');
  return next throws_ok(format($q$insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel)
                                  values (%L, tstzrange(%L, %L, '[)'), 'sperrung', %L, repeat('t', 201))$q$,
                               tests.platz(), tests.slot(31, 10), tests.slot(31, 11), tests.art('platzpflege')),
    '23514', null, 'Ein Titel höchstens 200');
  perform private.belegung_stornieren(v_id, repeat('r', 600), null);
  return next is((select char_length(storno_grund) from public.belegungen where id = v_id), 500,
    'Die eine Stelle für das Storno kürzt einen zu langen Grund, statt zu scheitern');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Plätze und Belegungen sind eingespielt');
select * from extensions.finish();
