-- ===========================================================================
-- Getränkekarte (Spezifikation Paket 6, Abschnitte 2.1, 2.2, 2.6, 3.1, 3.2
-- getraenkekarte und 5 ohne getraenkemonate)
--
-- Pflichtpunkte aus Abschnitt 7:
--    1  (Teil) Rechte der Verwaltungs-RPCs und der Karte, kein Schreibrecht,
--       Mitglied und Theke lesen getraenkepreise nicht:
--       test_getraenkepflege_nur_volle_rechte, test_getraenke_tabellen_lesen,
--       test_getraenke_kein_schreibrecht, test_getraenkekarte_rechte
--    2  Karte: nur aktive mit geltendem Preis, geplanter Preis erst ab seinem
--       Tag (Berliner Datum): test_getraenkekarte_aktiv_mit_preis,
--       test_geplanter_preis_gilt_erst_ab_datum,
--       test_getraenkepreis_berliner_datum
--   20  getraenk_speichern: Kategorie bleibt, doppelter Name, ohne Preis:
--       test_getraenk_speichern_kategorie_bleibt, test_getraenkename_nur_einmal,
--       test_getraenk_ohne_preis_wird_abgewiesen
--
-- Übernommen aus alt/10_getraenkekarte.sql (ganz), alt/35_haertung_welle5.sql
-- (B15, Berliner Datum), alt/46_ungetestete_rpcs.sql (Preisverlauf),
-- alt/23_onboarding.sql (Karte mit offenem Onboarding, Theke sieht die
-- Karte) und alt/02_rls.sql (Theke liest keine Preise).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Ein Getränk mit Preis seit 30 Tagen, direkt in die Tabellen. */
create or replace function tests.getraenk(p_name text default null, p_preis integer default 200,
                                          p_kategorie public.getraenkekategorie default 'getraenk')
returns uuid
language plpgsql as $f$
declare v_id uuid;
begin
  insert into public.getraenke (name, kategorie, position)
  values (coalesce(p_name, 'T-Getränk ' || substr(gen_random_uuid()::text, 1, 8)), p_kategorie, 100)
  returning id into v_id;
  if p_preis is not null then
    insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent)
    values (v_id, private.heute() - 30, p_preis);
  end if;
  return v_id;
end; $f$;

/**
 * Ein Thekengerät: eine Anmeldung ohne Person mit einer aktiven Zeile in
 * kiosk_geraete (Paket 8). Liefert das Konto.
 */
create or replace function tests.theke(p_name text default null)
returns uuid
language plpgsql as $f$
declare v_theke uuid := tests.anmeldung();
begin
  insert into public.kiosk_geraete (anmeldung_id, name)
  values (v_theke, coalesce(p_name, 'T-Theke ' || substr(v_theke::text, 1, 8)));
  return v_theke;
end; $f$;

/** Ein neues Thekengerät und gleich als dieses handeln. Liefert das Konto. */
create or replace function tests.als_theke(p_name text default null)
returns uuid
language plpgsql as $f$
declare v_theke uuid := tests.theke(p_name);
begin
  perform tests.act_as(v_theke);
  return v_theke;
end; $f$;

-- ---------------------------------------------------------------------------
-- Preise
-- ---------------------------------------------------------------------------

/**
 * Der Kern (alt/10): Die Entnahme behält ihren Preis, die Karte zeigt den
 * neuen. einzelpreis_cent wird beim Buchen kopiert und nie nachgeschlagen.
 */
create or replace function tests.test_preisaenderung_laesst_altbuchung_unberuehrt()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(null, 200); v_kauf uuid; v_betroffen integer;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;

  perform tests.act_as(a.auth_id);
  v_kauf := public.entnahme_buchen(v_id, 2);
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  v_betroffen := public.getraenkepreis_setzen(v_id, 300);
  perform set_config('role', 'postgres', true);

  return next is((select einzelpreis_cent from public.entnahmen where id = v_kauf), 200,
    'Die gebuchte Entnahme behält ihren Preis');
  return next is((select summe_cent from public.entnahmen where id = v_kauf), 400, 'und damit ihre Summe');
  return next is(private.getraenkepreis(v_id), 300, 'Die Karte zeigt ab jetzt den neuen Preis');
  return next is(v_betroffen, 1, 'getraenkepreis_setzen nennt die nicht abgerechneten Entnahmen');
  return next is((select count(*)::integer from public.getraenkepreise where getraenk_id = v_id and gueltig_ab = private.heute()), 1,
    'Ein zweiter Preis am selben Tag überschreibt, statt eine Zeile anzuhängen');
  perform tests.act_as(adm.auth_id);
  perform public.getraenkepreis_setzen(v_id, 350);
  perform set_config('role', 'postgres', true);
  return next is(private.getraenkepreis(v_id), 350, 'derselbe Tag überschreibt den Preis');
end; $f$;

create or replace function tests.test_preis_nicht_rueckwirkend()
returns setof text language plpgsql as $f$
declare adm record; v_id uuid := tests.getraenk(null, 150); v_gestern date := private.heute() - 1;
begin
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.act_as(adm.auth_id);
  return next throws_ok(format('select public.getraenkepreis_setzen(%L, 200, %L)', v_id, v_gestern),
    '22023', 'Ein Preis kann nicht rückwirkend gelten. Bereits gebuchte Getränke behalten ohnehin ihren Preis.',
    'Ein rückwirkender Preis wird abgewiesen');
  return next throws_ok(format('select public.getraenkepreis_setzen(%L, 0)', v_id),
    '22023', 'Der Preis muss zwischen 0,01 und 100,00 Euro liegen.', 'Preis 0 nicht');
  return next throws_ok(format('select public.getraenkepreis_setzen(%L, 10001)', v_id),
    '22023', 'Der Preis muss zwischen 0,01 und 100,00 Euro liegen.', 'über 100 Euro nicht');
  return next throws_ok(format('select public.getraenkepreis_setzen(%L, null)', v_id),
    '22023', 'Der Preis muss zwischen 0,01 und 100,00 Euro liegen.', 'ohne Preis nicht');
  return next lives_ok(format('select public.getraenkepreis_setzen(%L, 10000)', v_id), '100 Euro gehen');
  return next throws_ok(format('select public.getraenkepreis_setzen(%L, 200)', gen_random_uuid()),
    'P0002', 'Dieses Getränk gibt es nicht.', 'Ein unbekanntes Getränk');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Ein geplanter Preis liegt bereit, wirkt aber noch nicht (alt/10). */
create or replace function tests.test_geplanter_preis_gilt_erst_ab_datum()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(null, 200); v_kauf uuid;
        v_morgen date := private.heute() + 1; v_geplant integer; v_ab date; v_karte integer;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;

  perform tests.act_as(adm.auth_id);
  perform public.getraenkepreis_setzen(v_id, 250, v_morgen);
  select o.naechster_preis_cent, o.naechster_preis_ab into v_geplant, v_ab
  from public.getraenke_uebersicht() o where o.id = v_id;
  perform set_config('role', 'postgres', true);

  return next is(private.getraenkepreis(v_id), 200, 'Heute gilt noch der alte Preis');
  return next is(v_geplant, 250, 'Die Übersicht zeigt den geplanten Preis');
  return next is(v_ab, v_morgen, 'samt seinem Tag');

  perform tests.act_as(a.auth_id);
  v_kauf := public.entnahme_buchen(v_id, 1);
  select k.preis_cent into v_karte from public.getraenkekarte() k where k.id = v_id;
  perform set_config('role', 'postgres', true);
  return next is((select einzelpreis_cent from public.entnahmen where id = v_kauf), 200,
    'Eine Entnahme von heute friert den heutigen Preis ein');
  return next is(v_karte, 200, 'Die Karte zeigt den heutigen Preis');

  -- Ab morgen gilt er: das Berliner Datum eines Tages später.
  update public.getraenkepreise set gueltig_ab = private.heute() where getraenk_id = v_id and gueltig_ab = v_morgen;
  return next is(private.getraenkepreis(v_id), 250, 'Ist sein Tag erreicht, gilt der geplante Preis');
end; $f$;

/** B15 (alt/35): Der Preis gilt nach dem Berliner Datum, nicht nach der Zeitzone der Sitzung. */
create or replace function tests.test_getraenkepreis_berliner_datum()
returns setof text language plpgsql as $f$
declare v_item uuid := tests.getraenk(null, 100); v_tz text;
begin
  insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent) values
    (v_item, private.heute(), 200),
    (v_item, private.heute() + 1, 300);
  -- UTC+14 ist ab Berliner Mittag schon morgen, UTC-12 bis Berliner 14 Uhr
  -- noch gestern. Zusammen fallen sie zu jeder Uhrzeit auf.
  foreach v_tz in array array['Etc/GMT-14', 'Etc/GMT+12'] loop
    perform set_config('timezone', v_tz, true);
    return next is(private.getraenkepreis(v_item), 200, 'Es gilt der Preis ab dem Berliner Heute (' || v_tz || ')');
  end loop;
  perform set_config('timezone', 'UTC', true);
end; $f$;

create or replace function tests.test_geplanten_preis_zuruecknehmen()
returns setof text language plpgsql as $f$
declare adm record; v_id uuid := tests.getraenk(null, 200); v_morgen date := private.heute() + 1;
begin
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.act_as(adm.auth_id);
  perform public.getraenkepreis_setzen(v_id, 250, v_morgen);
  return next lives_ok(format('select public.getraenkepreis_entfernen(%L, %L)', v_id, v_morgen),
    'Ein geplanter Preis lässt sich zurücknehmen');
  return next throws_ok(format('select public.getraenkepreis_entfernen(%L, %L)', v_id, private.heute()),
    '22023', 'Nur ein geplanter Preis lässt sich zurücknehmen. Vergangene Preise bleiben als Beleg stehen.',
    'Ein geltender Preis nicht');
  return next throws_ok(format('select public.getraenkepreis_entfernen(%L, %L)', v_id, v_morgen),
    'P0002', 'Diesen Preis gibt es nicht.', 'Einen Preis, den es nicht gibt, meldet sie (neu)');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.getraenkepreise where getraenk_id = v_id and gueltig_ab = v_morgen),
    0, 'Die geplante Zeile ist weg');
end; $f$;

/** alt/46: Preisverlauf, neueste zuerst, höchstens zehn. */
create or replace function tests.test_getraenkepreis_verlauf()
returns setof text language plpgsql as $f$
declare adm record; x record; v_id uuid := tests.getraenk(null, null); v_heute date := private.heute();
        v_zeilen text[]; v_anzahl integer; v_aelteste date;
begin
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  select * into x from tests.person() limit 1;
  insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent) values
    (v_id, v_heute - 30, 150), (v_id, v_heute, 200);

  perform tests.act_as(adm.auth_id);
  perform public.getraenkepreis_setzen(v_id, 250, v_heute + 1);
  select array_agg(h.gueltig_ab || ' ' || h.preis_cent || ' ' || h.aktuell || ' ' || h.geplant)
    into v_zeilen from public.getraenkepreis_verlauf(v_id) h;
  perform set_config('role', 'postgres', true);
  return next is(v_zeilen, array[
      (v_heute + 1) || ' 250 false true',
      v_heute || ' 200 true false',
      (v_heute - 30) || ' 150 false false'],
    'Neueste zuerst: geplant, aktuell, früher');

  insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent)
  select v_id, v_heute - 100 - n, 100 + n from generate_series(1, 10) n;
  perform tests.act_as(adm.auth_id);
  select count(*)::integer, min(h.gueltig_ab) into v_anzahl, v_aelteste from public.getraenkepreis_verlauf(v_id) h;
  return next is(v_anzahl, 10, 'Von dreizehn Preisen kommen zehn');
  return next is(v_aelteste, v_heute - 107, 'und zwar die jüngsten');
  return next is((select count(*)::integer from public.getraenkepreis_verlauf(gen_random_uuid())), 0,
    'Ein unbekanntes Getränk hat keinen Verlauf');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(x.auth_id);
  return next throws_ok(format('select * from public.getraenkepreis_verlauf(%L)', v_id),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Mitglieder sehen den Verlauf nicht (bisher leer, jetzt ein Fehler)');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Die Karte
-- ---------------------------------------------------------------------------

create or replace function tests.test_getraenkekarte_aktiv_mit_preis()
returns setof text language plpgsql as $f$
declare a record; v_aktiv uuid := tests.getraenk('T-Karte Aktiv', 180, 'speise');
        v_still uuid := tests.getraenk('T-Karte Still', 180); v_ohne uuid := tests.getraenk('T-Karte Ohne', null);
        v_geplant uuid := tests.getraenk('T-Karte Geplant', null); v_k record;
begin
  select * into a from tests.person() limit 1;
  update public.getraenke set aktiv = false where id = v_still;
  insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent) values (v_geplant, private.heute() + 1, 300);
  update public.getraenke set beschreibung = '0,5 l', position = 7 where id = v_aktiv;

  perform tests.act_as(a.auth_id);
  select * into v_k from public.getraenkekarte() k where k.id = v_aktiv;
  return next is(array[v_k.name, v_k.beschreibung, v_k.kategorie::text, v_k.preis_cent::text, v_k.position::text],
    array['T-Karte Aktiv', '0,5 l', 'speise', '180', '7'], 'Die Karte: Name, Beschreibung, Kategorie, Preis, Position');
  return next ok(not exists (select 1 from public.getraenkekarte() k where k.id = v_still), 'Ein stillgelegtes Getränk nicht');
  return next ok(not exists (select 1 from public.getraenkekarte() k where k.id = v_ohne), 'eins ohne Preis nicht');
  return next ok(not exists (select 1 from public.getraenkekarte() k where k.id = v_geplant), 'eins mit erst geplantem Preis nicht');
  return next ok(exists (select 1 from public.getraenke g where g.id = v_still),
    'Die Tabelle getraenke liest ein Mitglied, auch Stillgelegtes');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/10: Stillgelegt verschwindet aus der Karte, lässt sich nicht buchen, die Entnahme bleibt. */
create or replace function tests.test_stillgelegtes_getraenk_verschwindet_aus_der_karte()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk('T-Apfelsaft', 180); v_kauf uuid; v_offen integer;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;

  perform tests.act_as(a.auth_id);
  v_kauf := public.entnahme_buchen(v_id, 1);
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  v_offen := public.getraenk_aktiv_setzen(v_id, false);
  perform set_config('role', 'postgres', true);
  return next is(v_offen, 1, 'getraenk_aktiv_setzen nennt die nicht abgerechneten Entnahmen');

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.getraenkekarte() m where m.id = v_id), 0,
    'Das stillgelegte Getränk steht nicht mehr in der Karte');
  return next throws_ok(format('select public.entnahme_buchen(%L, 1)', v_id),
    '22023', '„T-Apfelsaft“ wird nicht mehr geführt.', 'und lässt sich nicht mehr buchen');
  return next is((select count(*)::integer from public.meine_entnahmen() p where p.id = v_kauf), 1,
    'Die bisherige Entnahme bleibt');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  perform public.getraenk_aktiv_setzen(v_id, true);
  return next throws_ok(format('select public.getraenk_aktiv_setzen(%L, true)', gen_random_uuid()),
    'P0002', 'Dieses Getränk gibt es nicht.', 'Ein unbekanntes Getränk');
  perform set_config('role', 'postgres', true);
  return next ok((select aktiv from public.getraenke where id = v_id), 'Wieder aufgenommen');
end; $f$;

create or replace function tests.test_getraenkekarte_rechte()
returns setof text language plpgsql as $f$
declare n record; adm record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(null, 150);
begin
  select * into n from tests.person('Neu') limit 1;
  perform tests.onboarding_offen(n.person_id);
  select * into adm from tests.person('Admin', 'vorstand') limit 1;

  -- alt/23: Wer das Onboarding nicht abgeschlossen hat, sieht keine Karte.
  perform tests.act_as(n.auth_id);
  return next throws_ok('select * from public.getraenkekarte()', '42501', 'Das geht nur für Mitglieder.',
    'Ohne abgeschlossenes Onboarding keine Karte (bisher leer, jetzt ein Fehler)');
  return next is((select count(*)::integer from public.getraenke), 0, 'und keine Zeile aus getraenke');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v_theke);
  return next ok(exists (select 1 from public.getraenkekarte() k where k.id = v_id), 'Die Theke sieht die Karte');
  return next ok(exists (select 1 from public.getraenke g where g.id = v_id), 'und liest getraenke');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select * from public.getraenkekarte()', '42501', null, 'anon ruft die Karte nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Spezifikation 2.6: getraenkepreise nur volle Rechte; abrechnungsmonate auch. */
create or replace function tests.test_getraenke_tabellen_lesen()
returns setof text language plpgsql as $f$
declare a record; adm record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(null, 150);
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  insert into public.abrechnungsmonate (monat) values ('2019-01-01');

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.getraenkepreise), 0, 'Ein Mitglied liest keine Preise (auch keine geplanten)');
  return next is((select count(*)::integer from public.abrechnungsmonate), 0, 'und keine Abrechnungsmonate');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v_theke);
  return next is((select count(*)::integer from public.getraenkepreise), 0, 'Die Theke liest keine Preise');
  return next is((select count(*)::integer from public.abrechnungsmonate), 0, 'und keine Abrechnungsmonate');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(adm.auth_id);
  return next ok(exists (select 1 from public.getraenkepreise p where p.getraenk_id = v_id), 'Volle Rechte lesen die Preise');
  return next ok(exists (select 1 from public.abrechnungsmonate m where m.monat = '2019-01-01'), 'und die Abrechnungsmonate');
  return next ok(exists (select 1 from public.getraenke g where g.id = v_id), 'und die Getränke');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select count(*) from public.getraenke', '42501', null, 'anon liest keine Getränke');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Spezifikation 1.4: Clients schreiben in keine der vier Tabellen, auch nicht mit vollen Rechten. */
create or replace function tests.test_getraenke_kein_schreibrecht()
returns setof text language plpgsql as $f$
declare m record; adm record; v_tabelle text; v_konto uuid; v_wer text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  foreach v_wer in array array['Mitglied', 'Vorstand'] loop
    v_konto := case v_wer when 'Mitglied' then m.auth_id else adm.auth_id end;
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_konto);
    foreach v_tabelle in array array['getraenke', 'getraenkepreise', 'entnahmen', 'abrechnungsmonate'] loop
      return next throws_ok(format('insert into public.%I default values', v_tabelle), '42501', null,
        format('%s: kein insert in %s', v_wer, v_tabelle));
      return next throws_ok(format('update public.%I set %I = %2$I', v_tabelle,
                                   case v_tabelle when 'getraenke' then 'name' when 'getraenkepreise' then 'preis_cent'
                                                  when 'entnahmen' then 'menge' else 'summe_cent' end),
        '42501', null, format('%s: kein update in %s', v_wer, v_tabelle));
      return next throws_ok(format('delete from public.%I', v_tabelle), '42501', null,
        format('%s: kein delete in %s', v_wer, v_tabelle));
    end loop;
  end loop;
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- getraenk_speichern
-- ---------------------------------------------------------------------------

create or replace function tests.test_getraenk_ohne_preis_wird_abgewiesen()
returns setof text language plpgsql as $f$
declare adm record;
begin
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  perform tests.act_as(adm.auth_id);
  -- Ohne Preis wäre das Getränk in der Karte unsichtbar und unbuchbar.
  return next throws_ok($$select public.getraenk_speichern(null, 'T-Ohne Preis', null, 'getraenk')$$,
    '22023', 'Ein neues Getränk braucht einen Preis, sonst taucht es in der Karte nicht auf.',
    'Ein neues Getränk ohne Preis wird abgewiesen');
  return next throws_ok($$select public.getraenk_speichern(null, '  ', null, 'getraenk', 100)$$,
    '22023', 'Der Name ist Pflicht.', 'ohne Namen auch');
  return next throws_ok($$select public.getraenk_speichern(null, 'T-Ohne Kategorie', null, null, 100)$$,
    '22023', 'Bitte eine Kategorie wählen.', 'ohne Kategorie auch (neu)');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_getraenkename_nur_einmal()
returns setof text language plpgsql as $f$
declare adm record; v_id uuid := tests.getraenk('T-Radler', 200); v_zwei uuid := tests.getraenk('T-Zweites', 200);
begin
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.act_as(adm.auth_id);
  -- Der eindeutige Index steht auf lower(name).
  return next throws_ok($$select public.getraenk_speichern(null, 't-radler', null, 'getraenk', 200)$$,
    '23505', 'Ein Getränk mit diesem Namen gibt es schon.', 'Denselben Namen gibt es nicht zweimal');
  return next throws_ok(format($$select public.getraenk_speichern(%L, 'T-RADLER', null, 'getraenk')$$, v_zwei),
    '23505', 'Ein Getränk mit diesem Namen gibt es schon.', 'auch nicht durch Umbenennen');
  -- Nur der doppelte Name wird so gemeldet; anderes kommt, wie es ist.
  return next throws_ok(format($$select public.getraenk_speichern(null, %L, null, 'getraenk', 200)$$, repeat('x', 101)),
    '23514', null, 'Ein zu langer Name ist kein doppelter Name');
  return next throws_ok(format($$select public.getraenk_speichern(%L, 'T-Neu', null, 'getraenk')$$, gen_random_uuid()),
    'P0002', 'Dieses Getränk gibt es nicht.', 'Ein unbekanntes Getränk lässt sich nicht ändern');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_getraenk_speichern_kategorie_bleibt()
returns setof text language plpgsql as $f$
declare adm record; v_id uuid; v_zweit uuid; v_g public.getraenke;
begin
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  perform tests.act_as(adm.auth_id);
  v_id := public.getraenk_speichern(null, ' T-Brezel ', ' frisch ', 'speise', 130);
  v_zweit := public.getraenk_speichern(null, 'T-Hinten', null, 'getraenk', 100);
  perform public.getraenk_speichern(v_id, 'T-Laugenbrezel', '', 'speise');
  return next throws_ok(format('select public.getraenk_speichern(%L, %L, null, null)', v_id, 'T-Laugenbrezel'), '22023',
    'Bitte eine Kategorie wählen.', 'Ändern ohne Kategorie wird abgewiesen (bisher wurde sie zurückgesetzt)');
  perform set_config('role', 'postgres', true);

  select * into v_g from public.getraenke where id = v_id;
  return next is(array[v_g.name, coalesce(v_g.beschreibung, '(leer)'), v_g.kategorie::text],
    array['T-Laugenbrezel', '(leer)', 'speise'], 'Ändern ohne Preis behält die Kategorie, leert die Beschreibung');
  return next is(private.getraenkepreis(v_id), 130, 'und den Preis');
  return next ok((select position from public.getraenke where id = v_zweit) > v_g.position,
    'Ein neues Getränk landet hinten');
  return next ok(exists (select 1 from public.protokoll p where p.tabelle = 'getraenke' and p.zeile_id = v_id
                           and p.kennung ->> 'name' = 'T-Laugenbrezel'), 'Das Ändern steht im Protokoll, Kennfeld name');
  return next ok(exists (select 1 from public.protokoll p where p.tabelle = 'getraenkepreise'
                           and p.kennung ->> 'getraenk_id' = v_id::text and (p.kennung ->> 'preis_cent')::integer = 130),
    'der Preis auch');
end; $f$;

create or replace function tests.test_getraenke_sortieren()
returns setof text language plpgsql as $f$
declare adm record; v_a uuid := tests.getraenk(); v_b uuid := tests.getraenk(); v_anzahl integer;
begin
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.act_as(adm.auth_id);
  v_anzahl := public.getraenke_sortieren(array[v_b, v_a, v_b]::uuid[]);
  return next is(public.getraenke_sortieren('{}'::uuid[]), 0, 'Eine leere Liste ändert nichts');
  perform set_config('role', 'postgres', true);

  return next is(v_anzahl, 2, 'Beide Getränke wurden neu einsortiert, das doppelte einmal');
  return next is(array[(select position from public.getraenke where id = v_b), (select position from public.getraenke where id = v_a)],
    array[1, 2], 'Die Reihenfolge folgt der Liste, ein doppelter Eintrag zählt an seiner ersten Stelle');
end; $f$;

/** alt/10: Die Übersicht zählt stornierte nicht und nicht abgerechnete getrennt. */
create or replace function tests.test_getraenke_uebersicht_zaehlt()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(null, 220); v_kauf uuid; v_o record;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;

  perform tests.act_as(a.auth_id);
  v_kauf := public.entnahme_buchen(v_id, 1);
  perform public.entnahme_stornieren(v_kauf, 'Vertippt');
  perform public.entnahme_buchen(v_id, 2);
  perform set_config('role', 'postgres', true);
  -- Eine abgerechnete Entnahme eines früheren Monats.
  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, angelegt_am, forderung_id)
  values (a.person_id, v_id, 1, 220, 'app', '2019-05-10 12:00+02',
          private.forderung_anlegen(a.person_id, null, 'getraenke', 220, 'Getränke Mai 2019', '2019-05', null));

  perform tests.act_as(adm.auth_id);
  select * into v_o from public.getraenke_uebersicht() o where o.id = v_id;
  perform set_config('role', 'postgres', true);
  return next is(array[v_o.entnahmen, v_o.entnahmen_offen], array[2, 1],
    'Gesamt ohne Storniertes, nicht abgerechnet ohne die abgerechnete');
  return next is(array[v_o.preis_cent, v_o.naechster_preis_cent], array[220, null], 'mit geltendem Preis');
end; $f$;

/** Jede RPC der Verwaltung weist ein Mitglied, die Theke und anon ab. */
create or replace function tests.test_getraenkepflege_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare a record; pw record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk(null, 200);
        v_aufruf text; v_wer text; v_konto uuid;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  foreach v_wer in array array['Mitglied', 'Platzwart', 'Theke', 'anon'] loop
    foreach v_aufruf in array array[
      $$select public.getraenk_speichern(null, 'T-Fremd', null, 'getraenk', 200)$$,
      format('select public.getraenkepreis_setzen(%L, 300)', v_id),
      format('select public.getraenk_aktiv_setzen(%L, false)', v_id),
      format('select public.getraenke_sortieren(array[%L]::uuid[])', v_id),
      format('select public.getraenkepreis_entfernen(%L, %L)', v_id, private.heute() + 5),
      'select * from public.getraenke_uebersicht()',
      format('select * from public.getraenkepreis_verlauf(%L)', v_id)] loop
      perform set_config('role', 'postgres', true);
      if v_wer = 'anon' then
        perform tests.act_as_anon();
      else
        v_konto := case v_wer when 'Mitglied' then a.auth_id when 'Platzwart' then pw.auth_id else v_theke end;
        perform set_config('role', 'postgres', true);
        perform tests.act_as(v_konto);
      end if;
      return next throws_ok(v_aufruf, '42501', case when v_wer = 'anon' then null else 'Das dürfen nur Vorstand und App Admin.' end,
        v_wer || ': ' || v_aufruf);
    end loop;
  end loop;
  perform set_config('role', 'postgres', true);
  return next ok((select aktiv from public.getraenke where id = v_id) and private.getraenkepreis(v_id) = 200,
    'Das Getränk ist unverändert');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Getränkekarte sind eingespielt');
select * from extensions.finish();
