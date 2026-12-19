-- ===========================================================================
-- Paket 8: Theke (docs/umbau/08-uebriges.md, Abschnitt 2)
--
-- Pflichtpunkte aus Abschnitt 10:
--    1  Gerät anlegen (Konto einer Person abgewiesen), stilllegen (danach
--       keine Theke), ich() als Theke, theke_melden, Rechte je RPC:
--       test_theke_geraet_anlegen, test_theke_stilllegen, test_theke_ich,
--       test_theke_melden, test_theke_rechte, test_kiosk_geraete_lesen,
--       test_kiosk_geraete_liste
--    2  Die Theke bucht und storniert (Gerät an der Entnahme,
--       zuletzt_gesehen_am, Protokoll); verzeichnis, buchungsregeln,
--       getraenkekarte mit echtem Gerät: test_theke_bucht_und_storniert,
--       test_theke_liest
--    3  anmeldung_verknuepfen weist ein Konto der Theke ab:
--       test_anmeldung_verknuepfen_weist_theke_ab
--
-- Übernommen aus alt/02_rls.sql (Theke liest Getränke und Verzeichnis, nicht
-- das Protokoll) und alt/42_app_rpcs.sql (ich() als Theke).
-- ===========================================================================

create or replace function tests.test_theke_geraet_anlegen()
returns setof text language plpgsql as $f$
declare a record; m record; v_konto uuid := tests.anmeldung(); v_zweit uuid := tests.anmeldung(); v_id uuid;
        v_g public.kiosk_geraete;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person() limit 1;

  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, 'Theke')$$, m.auth_id),
    '23514', 'Dieses Konto gehört zu einer Person und kann kein Thekengerät sein.', 'Das Konto einer Person wird kein Thekengerät');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, 'Theke')$$, gen_random_uuid()),
    'P0002', 'Dieses Konto gibt es nicht.', 'Ein unbekanntes Konto auch nicht');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, '  ')$$, v_konto),
    '22023', 'Der Name ist Pflicht.', 'Ohne Namen kein Gerät');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, %L)$$, v_konto, repeat('x', 101)),
    '22023', 'Der Name hat höchstens 100 Zeichen.', 'Der Name hat höchstens 100 Zeichen');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, 'Theke', %L)$$, v_konto, repeat('x', 101)),
    '22023', 'Der Ort hat höchstens 100 Zeichen.', 'Der Ort auch');

  perform tests.act_as(a.auth_id);
  v_id := public.kiosk_geraet_anlegen(v_konto, ' Theke Clubheim ', ' Clubheim ');
  perform set_config('role', 'postgres', true);
  select * into v_g from public.kiosk_geraete where id = v_id;
  return next is(array[v_g.name, v_g.ort, v_g.aktiv::text, v_g.angelegt_von::text, v_g.anmeldung_id::text],
    array['Theke Clubheim', 'Clubheim', 'true', a.person_id::text, v_konto::text],
    'Der Vorstand legt ein Gerät an, getrimmt und aktiv');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'kiosk_geraete' and zeile_id = v_id
                           and aktion = 'angelegt' and kennung ->> 'name' = 'Theke Clubheim'),
    'Das Anlegen steht im Protokoll');

  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_anlegen(%L, 'Zweite')$$, v_konto),
    '23505', 'Dieses Konto ist schon ein Thekengerät.', 'Ein Konto ist höchstens ein Gerät');

  perform tests.act_as(a.auth_id);
  perform public.kiosk_geraet_speichern(v_id, 'Theke Halle', null);
  perform set_config('role', 'postgres', true);
  select * into v_g from public.kiosk_geraete where id = v_id;
  return next is(array[v_g.name, v_g.ort], array['Theke Halle', null], 'Name und Ort lassen sich ändern');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'kiosk_geraete' and zeile_id = v_id
                           and aktion = 'geaendert' and aenderung -> 'name' ->> 'neu' = 'Theke Halle'),
    'auch das steht im Protokoll');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_speichern(%L, 'X')$$, gen_random_uuid()),
    'P0002', 'Dieses Thekengerät gibt es nicht.', 'Ein unbekanntes Gerät lässt sich nicht speichern');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_aktiv_setzen(%L, false)$$, gen_random_uuid()),
    'P0002', 'Dieses Thekengerät gibt es nicht.', 'und nicht stilllegen');
  return next tests.als_wirft(a.auth_id, format($$select public.kiosk_geraet_aktiv_setzen(%L, null)$$, v_id),
    '22023', 'Es fehlt, ob das Gerät aktiv sein soll.', 'Ohne Angabe nichts');

  -- Das Konto eines Geräts lässt sich danach keiner Person zuordnen; der
  -- umgekehrte Fall (erst Person, dann Gerät) ist oben abgewiesen.
  return next is((select count(*)::integer from public.personen where auth_user_id in (v_konto, v_zweit)), 0,
    'Die Konten gehören keiner Person');
end; $f$;

create or replace function tests.test_theke_stilllegen()
returns setof text language plpgsql as $f$
declare a record; m record; v_theke uuid := tests.theke('Theke Test'); v_id uuid := tests.getraenk(); v_g uuid;
begin
  select * into a from tests.person('Admin', 'app_admin') limit 1;
  select * into m from tests.person() limit 1;
  select id into v_g from public.kiosk_geraete where anmeldung_id = v_theke;

  perform tests.act_as(v_theke);
  return next ok(private.ist_theke(), 'Ein aktives Gerät ist die Theke');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.kiosk_geraet_aktiv_setzen(v_g, false);
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.protokoll where tabelle = 'kiosk_geraete' and zeile_id = v_g
                           and aenderung -> 'aktiv' ->> 'neu' = 'false'),
    'Das Stilllegen steht im Protokoll');

  perform tests.act_as(v_theke);
  return next ok(not private.ist_theke(), 'Ein stillgelegtes Gerät ist keine Theke mehr');
  return next is((public.ich() ->> 'zugang')::boolean, false, 'ich(): kein Zugang');
  return next is((public.ich() ->> 'theke')::boolean, false, 'ich(): keine Theke');
  return next throws_ok('select * from public.getraenkekarte()', '42501', null, 'keine Karte');
  return next throws_ok(format('select public.entnahme_buchen_fuer(%L, %L)', m.person_id, v_id), '42501',
    'Das ist der Theke, Vorstand und App Admins vorbehalten.', 'kein Buchen');
  return next throws_ok('select public.theke_melden()', '42501', 'Das geht nur an der Theke.', 'kein Melden');
  return next throws_ok('select * from public.verzeichnis()', '42501', null, 'kein Verzeichnis');
  return next is((select count(*)::integer from public.kiosk_geraete), 1, 'Die eigene Zeile liest es weiter');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.kiosk_geraet_aktiv_setzen(v_g, true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next ok(private.ist_theke(), 'Wieder eingeschaltet ist es wieder die Theke');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/42_app_rpcs.sql: ich() als Theke. */
create or replace function tests.test_theke_ich()
returns setof text language plpgsql as $f$
declare v_theke uuid := tests.theke(); v_ich jsonb;
begin
  perform tests.act_as(v_theke);
  v_ich := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(v_ich ->> 'zugang', 'true', 'ich(): die Theke hat Zugang');
  return next is(v_ich ->> 'theke', 'true', 'ist die Theke');
  return next ok(v_ich -> 'person' = 'null'::jsonb and v_ich ->> 'grund' is null, 'ohne Person und ohne Grund');
  return next is(array[v_ich ->> 'mitglied', v_ich ->> 'volle_rechte'], array['false', 'false'], 'ist kein Mitglied und hat keine Rechte');
end; $f$;

create or replace function tests.test_theke_melden()
returns setof text language plpgsql as $f$
declare m record; v_theke uuid := tests.theke(); v_vorher bigint;
begin
  select * into m from tests.person() limit 1;
  select count(*) into v_vorher from public.protokoll where tabelle = 'kiosk_geraete';

  return next is((select zuletzt_gesehen_am from public.kiosk_geraete where anmeldung_id = v_theke), null,
    'Ein neues Gerät war noch nicht zu sehen');
  perform tests.act_as(v_theke);
  perform public.theke_melden();
  perform set_config('role', 'postgres', true);
  return next is((select zuletzt_gesehen_am from public.kiosk_geraete where anmeldung_id = v_theke), now(),
    'theke_melden setzt zuletzt_gesehen_am');
  return next is((select count(*) from public.protokoll where tabelle = 'kiosk_geraete'), v_vorher,
    'ohne Eintrag im Protokoll');

  return next tests.als_wirft(m.auth_id, 'select public.theke_melden()', '42501', 'Das geht nur an der Theke.',
    'Ein Mitglied ist keine Theke');
end; $f$;

create or replace function tests.test_theke_rechte()
returns setof text language plpgsql as $f$
declare m record; pw record; v_theke uuid := tests.theke(); v_konto uuid := tests.anmeldung(); v_g uuid; v_aufruf text;
        v_wer record;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select id into v_g from public.kiosk_geraete where anmeldung_id = v_theke;

  for v_wer in select * from (values ('Mitglied', m.auth_id), ('Platzwart', pw.auth_id), ('Theke', v_theke)) x(wer, konto) loop
    foreach v_aufruf in array array[
      format($$select public.kiosk_geraet_anlegen(%L, 'X')$$, v_konto),
      format($$select public.kiosk_geraet_speichern(%L, 'X')$$, v_g),
      format($$select public.kiosk_geraet_aktiv_setzen(%L, false)$$, v_g),
      'select * from public.kiosk_geraete()'] loop
      return next tests.als_wirft(v_wer.konto, v_aufruf, '42501', 'Das dürfen nur Vorstand und App Admin.',
        v_wer.wer || ' nicht: ' || v_aufruf);
    end loop;
  end loop;

  perform tests.act_as_anon();
  foreach v_aufruf in array array[
    format($$select public.kiosk_geraet_anlegen(%L, 'X')$$, v_konto),
    format($$select public.kiosk_geraet_speichern(%L, 'X')$$, v_g),
    format($$select public.kiosk_geraet_aktiv_setzen(%L, false)$$, v_g),
    'select * from public.kiosk_geraete()', 'select public.theke_melden()'] loop
    return next throws_ok(v_aufruf, '42501', null, 'anon nicht: ' || v_aufruf);
  end loop;
  perform set_config('role', 'postgres', true);
  return next ok((select name like 'T-Theke %' from public.kiosk_geraete where id = v_g), 'Nichts wurde geändert');
  return next ok((select aktiv from public.kiosk_geraete where id = v_g), 'Das Gerät ist weiter aktiv');
end; $f$;

create or replace function tests.test_kiosk_geraete_lesen()
returns setof text language plpgsql as $f$
declare a record; m record; v_eins uuid := tests.theke('Eins'); v_zwei uuid := tests.theke('Zwei');
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person() limit 1;

  perform tests.act_as(v_eins);
  return next is((select array_agg(name) from public.kiosk_geraete), array['Eins'], 'Ein Gerät liest nur seine Zeile');
  return next throws_ok($$update public.kiosk_geraete set name = 'X'$$, '42501', null, 'und schreibt nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.kiosk_geraete), 0, 'Ein Mitglied liest keine Geräte');
  return next throws_ok($$insert into public.kiosk_geraete (anmeldung_id, name) values (gen_random_uuid(), 'X')$$,
    '42501', null, 'und legt keins an');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.kiosk_geraete where name in ('Eins', 'Zwei')), 2, 'Der Vorstand liest alle');
  return next throws_ok($$delete from public.kiosk_geraete$$, '42501', null, 'und löscht nicht direkt');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_kiosk_geraete_liste()
returns setof text language plpgsql as $f$
declare a record; m record; v_theke uuid := tests.theke('Liste'); v_still uuid := tests.theke('Alt'); v_id uuid := tests.getraenk();
        v_g uuid; v_alt uuid; v_z record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person() limit 1;
  select id into v_g from public.kiosk_geraete where anmeldung_id = v_theke;
  update public.kiosk_geraete set aktiv = false where anmeldung_id = v_still;

  perform tests.act_as(v_theke);
  perform public.entnahme_buchen_fuer(m.person_id, v_id, 1);
  perform public.entnahme_buchen_fuer(m.person_id, v_id, 2);
  v_alt := public.entnahme_buchen_fuer(m.person_id, v_id, 1);
  perform public.entnahme_stornieren(v_alt);
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  select * into v_z from public.kiosk_geraete() k where k.id = v_g;
  return next is(v_z.entnahmen_30_tage, 2, 'kiosk_geraete zählt die nicht stornierten Entnahmen der letzten 30 Tage');
  return next is(v_z.zuletzt_gesehen_am, now(), 'und nennt, wann das Gerät zuletzt zu sehen war');
  return next ok((select k.aktiv from public.kiosk_geraete() k where k.id = v_g)
                 and not (select k.aktiv from public.kiosk_geraete() k where k.name = 'Alt'),
    'und ob es aktiv ist');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 2. Die Theke bucht und storniert
-- ---------------------------------------------------------------------------

create or replace function tests.test_theke_bucht_und_storniert()
returns setof text language plpgsql as $f$
declare a record; m record; oz record; v_theke uuid := tests.theke('Theke Clubheim'); v_andere uuid := tests.theke('Andere');
        v_id uuid := tests.getraenk(null, 150); v_g uuid; v_kauf uuid; v_ohne uuid; v_e public.entnahmen; v_protokoll bigint;
        v_f uuid; v_name text;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into m from tests.person() limit 1;
  select * into oz from tests.person('Zugangslos', null, false) limit 1;
  select id into v_g from public.kiosk_geraete where anmeldung_id = v_theke;
  select count(*) into v_protokoll from public.protokoll where tabelle in ('entnahmen', 'kiosk_geraete');

  perform tests.act_as(v_theke);
  v_kauf := public.entnahme_buchen_fuer(m.person_id, v_id, 2);
  v_ohne := public.entnahme_buchen_fuer(oz.person_id, v_id, 1);
  perform set_config('role', 'postgres', true);

  select * into v_e from public.entnahmen where id = v_kauf;
  return next is(array[v_e.kiosk_geraet_id::text, v_e.quelle::text, v_e.eingetragen_von::text],
    array[v_g::text, 'theke', null], 'An der Entnahme steht das Gerät, Quelle theke, ohne Person');
  return next is((select kiosk_geraet_id from public.entnahmen where id = v_ohne), v_g,
    'auch bei einem Mitglied ohne Zugang');
  return next is((select zuletzt_gesehen_am from public.kiosk_geraete where id = v_g), now(),
    'Beim Buchen gilt das Gerät als gesehen');

  -- Ein anderes Gerät storniert im Fenster; das Gerät an der Entnahme bleibt.
  update public.kiosk_geraete set zuletzt_gesehen_am = null where anmeldung_id in (v_theke, v_andere);
  perform tests.act_as(v_andere);
  perform public.entnahme_stornieren(v_kauf);
  perform set_config('role', 'postgres', true);
  select * into v_e from public.entnahmen where id = v_kauf;
  return next ok(v_e.storniert_am is not null and v_e.storniert_von is null, 'Die Theke storniert ohne Person');
  return next is(v_e.kiosk_geraet_id, v_g, 'Das Gerät an der Entnahme bleibt das, das gebucht hat');
  return next is((select zuletzt_gesehen_am from public.kiosk_geraete where anmeldung_id = v_andere), now(),
    'Das stornierende Gerät gilt als gesehen');

  return next is((select count(*) from public.protokoll where tabelle in ('entnahmen', 'kiosk_geraete')), v_protokoll,
    'Buchen, Stornieren und Sehen an der Theke stehen nicht im Protokoll');

  -- Ein Mitglied bucht selbst: kein Gerät.
  perform tests.act_as(m.auth_id);
  v_kauf := public.entnahme_buchen(v_id, 1);
  perform set_config('role', 'postgres', true);
  return next is((select kiosk_geraet_id from public.entnahmen where id = v_kauf), null, 'Selbst gebucht steht kein Gerät daran');

  -- entnahmen_zur_forderung nennt das Gerät.
  v_f := private.forderung_anlegen(oz.person_id, null, 'getraenke', 150, 'Getränke', null, null);
  update public.entnahmen set forderung_id = v_f where id = v_ohne;
  perform tests.act_as(a.auth_id);
  select z.kiosk_geraet into v_name from public.entnahmen_zur_forderung(v_f) z;
  perform set_config('role', 'postgres', true);
  return next is(v_name, 'Theke Clubheim', 'Die Verwaltung sieht in entnahmen_zur_forderung, welches Gerät gebucht hat');

  -- Wird das Gerät gelöscht, bleibt die Entnahme ohne Gerät.
  delete from public.kiosk_geraete where id = v_g;
  return next is((select kiosk_geraet_id from public.entnahmen where id = v_ohne), null,
    'Ein gelöschtes Gerät verschwindet von der Entnahme, die Entnahme bleibt');
end; $f$;

/** alt/02_rls.sql: was die Theke liest, mit echtem Gerät. */
create or replace function tests.test_theke_liest()
returns setof text language plpgsql as $f$
declare m record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk('T-Theke-Cola', 150);
begin
  select * into m from tests.person('Thekentest') limit 1;
  perform tests.act_as(v_theke);
  return next ok(exists (select 1 from public.verzeichnis() v where v.id = m.person_id), 'Die Theke liest das Verzeichnis');
  return next is((select r.gastgebuehr_cent from public.buchungsregeln() r), 1000, 'die Buchungsregeln');
  return next ok(exists (select 1 from public.getraenkekarte() g where g.name = 'T-Theke-Cola'), 'die Getränkekarte');
  return next ok(exists (select 1 from public.getraenke where name = 'T-Theke-Cola'), 'und die Tabelle getraenke');
  return next is((select count(*)::integer from public.protokoll), 0, 'aber nicht das Protokoll');
  return next is((select count(*)::integer from public.personen), 0, 'und keine Person');
  return next is((select count(*)::integer from public.entnahmen), 0, 'und keine Entnahme');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 3. anmeldung_verknuepfen
-- ---------------------------------------------------------------------------

create or replace function tests.test_anmeldung_verknuepfen_weist_theke_ab()
returns setof text language plpgsql as $f$
declare v_theke uuid := tests.theke(); v_p uuid;
begin
  insert into public.personen (vorname, nachname) values ('Ohne', 'Konto') returning id into v_p;
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', v_p, v_theke),
    '23514', 'Dieser Zugang gehört zu einem Thekengerät und lässt sich keiner Person zuordnen.',
    'anmeldung_verknuepfen weist ein Konto der Theke ab');
  return next is((select auth_user_id from public.personen where id = v_p), null, 'Die Person bleibt ohne Zugang');

  -- Auch ein stillgelegtes Gerät bleibt ein Gerät.
  update public.kiosk_geraete set aktiv = false where anmeldung_id = v_theke;
  return next throws_ok(format('select public.anmeldung_verknuepfen(%L, %L)', v_p, v_theke),
    '23514', 'Dieser Zugang gehört zu einem Thekengerät und lässt sich keiner Person zuordnen.',
    'auch wenn das Gerät stillgelegt ist');
end; $f$;

/** alt/32 test_welle3_austritt_kuenftig_im_verzeichnis_und_am_kiosk (Teil Theke), alt/02 test_kiosk_kann_buchen_aber_nichts_lesen. */
create or replace function tests.test_theke_verzeichnis_kuenftiger_austritt()
returns setof text language plpgsql as $f$
declare k record; w record; v_theke uuid := tests.theke();
begin
  select * into k from tests.person('Kuenftig') limit 1;
  select * into w from tests.person('Weg') limit 1;
  update public.mitgliedschaften set ende = private.heute() + 60 where person_id = k.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = w.person_id;
  perform tests.act_as(v_theke);
  return next ok(exists (select 1 from public.verzeichnis() v where v.id = k.person_id), 'An der Theke steht, wer künftig austritt');
  return next ok(not exists (select 1 from public.verzeichnis() v where v.id = w.person_id), 'wer ausgetreten ist, nicht');
  return next is((select count(*)::integer from public.mitgliedschaften), 0, 'Mitgliedschaften liest die Theke nicht');
  return next is((select count(*)::integer from public.rollen), 0, 'Rollen auch nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Theke sind eingespielt');
select * from extensions.finish();
