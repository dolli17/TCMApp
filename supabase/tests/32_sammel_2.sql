-- ===========================================================================
-- Zweite Sammel-Migration (docs/umbau/21-sammel-2.md, 20270101003000_sammel_2.sql)
--
--   S1   test_sammel2_wiederaufnahme, test_sammel2_wiederaufnahme_abgewiesen,
--        test_sammel2_wiederaufnahme_zahler
--   S2   test_sammel2_kinderzugang_pausieren
--   S3   test_sammel2_ohne_mandat
--   S4   test_sammel2_forderungen_summen
--   S5   test_sammel2_ganze_stunden
--   S6   test_sammel2_versand_gescheitert
--   S7   test_sammel2_beitrag_zahler
--   S8   test_sammel2_onboarding_ohne_mandat_fuer_kinder
--   S9   test_sammel2_getraenkekarte_storno_minuten
--   S10  test_sammel2_sperrungen_uebersicht, test_sammel2_belegungsarten_uebersicht,
--        test_sammel2_arbeitsdienst_verwaltung
--   S11  test_sammel2_tagesplan_reihenfolge
--   S12  test_sammel2_anfuehrungszeichen
--
-- Die Hilfen tests.person, tests.kind, tests.act_as, tests.act_as_fuer (01),
-- tests.texte, tests.zustimmen (04), tests.beitragsart (08), tests.mandat
-- (11), tests.forderung (12), tests.platz, tests.art, tests.slot,
-- tests.buchung, tests.sperrung (15), tests.setze (16), tests.getraenk (20),
-- tests.als_wirft, tests.als_lebt, tests.speichern_sql (23), tests.einsatz,
-- tests.anmeldung_direkt, tests.pflichtig (25) stehen in den Dateien davor.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- S1 Wiederaufnahme
-- ---------------------------------------------------------------------------

/** Eine Person, deren Mitgliedschaft vor einem Monat endete, mit Zustimmung zu allen Texten. */
create or replace function tests.ausgetreten(p_vorname text default 'Ausgetreten')
returns table (person_id uuid, auth_id uuid)
language plpgsql as $f$
#variable_conflict use_column
declare v record;
begin
  select * into v from tests.person(p_vorname) limit 1;
  update public.mitgliedschaften set beginn = private.heute() - 800, ende = private.heute() - 30
   where person_id = v.person_id;
  perform tests.zustimmen(v.person_id);
  update public.zustimmungen set erteilt_am = now() - interval '400 days' where person_id = v.person_id;
  return query select v.person_id, v.auth_id;
end; $f$;

create or replace function tests.test_sammel2_wiederaufnahme()
returns setof text language plpgsql as $f$
declare a record; p record; v_art uuid; v_alt public.mitgliedschaften; v_id uuid; v_neu public.mitgliedschaften;
begin
  perform tests.texte();
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into p from tests.ausgetreten() limit 1;
  v_art := tests.beitragsart();
  select * into v_alt from public.mitgliedschaften where person_id = p.person_id;

  return next is(private.offene_rechtstexte(p.person_id), '{}'::text[], 'Vorher ist nichts offen');

  perform tests.act_as(a.auth_id);
  v_id := public.mitgliedschaft_anlegen(p.person_id, private.heute(), v_art);
  perform set_config('role', 'postgres', true);

  select * into v_neu from public.mitgliedschaften where id = v_id;
  return next ok(v_neu.person_id = p.person_id and v_neu.beginn = private.heute() and v_neu.ende is null,
    'Eine neue Mitgliedschaft an derselben Person, ab dem Beginn');
  return next isnt(v_neu.nummer, v_alt.nummer, 'mit neuer Mitgliedsnummer');
  return next ok((select m.nummer = v_alt.nummer and m.beginn = v_alt.beginn and m.ende = v_alt.ende
                    from public.mitgliedschaften m where m.id = v_alt.id), 'Die alte bleibt unverändert');
  return next is((select count(*)::integer from public.mitgliedschaften where person_id = p.person_id), 2, 'Zwei Mitgliedschaften');
  return next is((select beitragsart_id from public.beitragszuordnungen where mitgliedschaft_id = v_id and gueltig_ab = private.heute()),
    v_art, 'Die Beitragsart gilt ab dem Beginn');
  return next is(private.mitgliedschaft_am(p.person_id), v_id, 'Die neue Mitgliedschaft läuft ab heute');
  return next is((select onboarding_abgeschlossen_am from public.personen where id = p.person_id), null, 'Das Onboarding ist wieder offen');
  return next is(private.offene_rechtstexte(p.person_id), array['t_satzung'],
    'Die Zustimmung der alten Mitgliedschaft zählt nicht für Texte der Mitglieder; Texte für alle bleiben erledigt');
  return next ok('rechtliches' = any (private.onboarding_fehlt(p.person_id)), 'Das Onboarding verlangt die Rechtstexte');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'mitgliedschaften' and zeile_id = v_id
                           and aktion = 'angelegt' and gehandelt_von = a.person_id), 'Im Protokoll');

  -- Die Person stimmt erneut zu: Die Zustimmung wird erneuert.
  perform tests.act_as(p.auth_id);
  perform public.rechtstexte_zustimmen(array['t_satzung']);
  perform set_config('role', 'postgres', true);
  return next is(private.offene_rechtstexte(p.person_id), '{}'::text[], 'Nach erneuter Zustimmung ist nichts mehr offen');
  return next is((select count(*)::integer from public.zustimmungen where person_id = p.person_id and code = 't_satzung'), 1,
    'eine Zeile je Fassung, erneuert');
end; $f$;

create or replace function tests.test_sammel2_wiederaufnahme_abgewiesen()
returns setof text language plpgsql as $f$
declare a record; m record; p record; pw record; v_art uuid; v_still uuid;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into m from tests.person('Mia') limit 1;
  select * into p from tests.ausgetreten() limit 1;
  v_art := tests.beitragsart();
  v_still := tests.beitragsart();
  update public.beitragsarten set aktiv = false where id = v_still;

  return next tests.als_wirft(pw.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', p.person_id, private.heute(), v_art),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Platzwart darf nicht');
  return next tests.als_wirft(p.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', p.person_id, private.heute(), v_art),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'die Person selbst auch nicht');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', m.person_id, private.heute(), v_art),
    '23514', 'Diese Person hat bereits eine laufende Mitgliedschaft.', 'mit laufender Mitgliedschaft');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', p.person_id, private.heute() - 60, v_art),
    '23514', 'Der Beginn liegt vor dem Ende der letzten Mitgliedschaft.', 'Beginn vor dem alten Ende');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, null)', p.person_id, private.heute()),
    '22023', 'Es fehlt die Beitragsart.', 'ohne Beitragsart');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, null, %L)', p.person_id, v_art),
    '22023', 'Es fehlt der Beginn.', 'ohne Beginn');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', p.person_id, private.heute(), v_still),
    '23514', 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.', 'stillgelegte Beitragsart');
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', gen_random_uuid(), private.heute(), v_art),
    'P0002', 'Diese Person gibt es nicht.', 'unbekannte Person');
  update public.personen set gesperrt_am = now() where id = p.person_id;
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L)', p.person_id, private.heute(), v_art),
    '23514', 'Diese Person ist gesperrt. Bitte zuerst die Sperre aufheben.', 'gesperrt');
  return next is((select count(*)::integer from public.mitgliedschaften where person_id = p.person_id), 1, 'Nichts angelegt');
end; $f$;

create or replace function tests.test_sammel2_wiederaufnahme_zahler()
returns setof text language plpgsql as $f$
declare a record; e record; k record; v_art uuid; v_id uuid; v_kind uuid;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  update public.mitgliedschaften set beginn = private.heute() - 800, ende = private.heute() - 30 where person_id = k.person_id;
  v_art := tests.beitragsart();

  perform tests.act_as(a.auth_id);
  v_id := public.mitgliedschaft_anlegen(k.person_id, private.heute() + 10, v_art, e.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select zahler_id from public.mitgliedschaften where id = v_id), e.person_id, 'Der Zahler steht an der neuen Mitgliedschaft');
  return next ok(private.hat_mitgliedschaft_ab_heute(k.person_id), 'eine künftige Mitgliedschaft');

  -- Ein minderjähriger Zahler wird wie in zahler_setzen abgewiesen.
  select person_id into v_kind from tests.kind(e.person_id) limit 1;
  update public.mitgliedschaften set ende = private.heute() - 30, beginn = private.heute() - 800 where person_id = v_kind;
  return next tests.als_wirft(a.auth_id, format('select public.mitgliedschaft_anlegen(%L, %L, %L, %L)', v_kind, private.heute(), v_art, k.person_id),
    '23514', 'Der Zahler muss volljährig sein.', 'Zahler wie in zahler_setzen geprüft');
  return next is((select count(*)::integer from public.mitgliedschaften where person_id = v_kind), 1, 'und nichts angelegt');
end; $f$;

-- ---------------------------------------------------------------------------
-- S2 Kinderzugang pausieren
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_kinderzugang_pausieren()
returns setof text language plpgsql as $f$
declare a record; e record; k record; f record; v_profil jsonb;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into e from tests.person('Eva') limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;

  -- mein_profil nennt den Stand, auch über den Umschalter.
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v_profil := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next ok(v_profil ? 'zugang_pausiert_am' and v_profil ->> 'zugang_pausiert_am' is null, 'mein_profil: zugang_pausiert_am, leer');

  return next tests.als_wirft(k.auth_id, format('select public.kinderzugang_pausieren(%L, true)', k.person_id),
    '42501', 'Den eigenen Zugang pausiert der Elternteil.', 'nicht die Person selbst');
  return next tests.als_wirft(f.auth_id, format('select public.kinderzugang_pausieren(%L, true)', k.person_id),
    '42501', 'Für diese Person darfst du nicht handeln.', 'nicht ein Fremder');
  return next tests.als_wirft(e.auth_id, format('select public.kinderzugang_pausieren(%L, null)', k.person_id),
    '22023', 'Es fehlt, ob pausiert werden soll.', 'ohne Angabe');

  return next tests.als_lebt(e.auth_id, format('select public.kinderzugang_pausieren(%L, true)', k.person_id), 'Der Elternteil pausiert');
  return next isnt((select zugang_pausiert_am from public.personen where id = k.person_id), null, 'pausiert');
  return next is(tests.zugangsgrund(k.auth_id), 'pausiert', 'ich() nennt den Grund pausiert');

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v_profil := public.mein_profil();
  perform set_config('role', 'postgres', true);
  return next isnt(v_profil ->> 'zugang_pausiert_am', null, 'mein_profil zeigt die Pause');

  return next tests.als_lebt(a.auth_id, format('select public.kinderzugang_pausieren(%L, false)', k.person_id), 'Der Vorstand hebt die Pause auf');
  return next is((select zugang_pausiert_am from public.personen where id = k.person_id), null, 'nicht mehr pausiert');

  return next tests.als_wirft(a.auth_id, format('select public.kinderzugang_pausieren(%L, true)', f.person_id),
    '23514', 'Pausieren lässt sich nur der Zugang einer minderjährigen Person.', 'keine Erwachsenen');

  -- kind_zugang_pausieren (Kopf) teilt dieselbe Logik.
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.kind_zugang_pausieren(true);
  perform set_config('role', 'postgres', true);
  return next isnt((select zugang_pausiert_am from public.personen where id = k.person_id), null, 'kind_zugang_pausieren wirkt weiter');
end; $f$;

/** Der Grund aus ich() für ein Konto. */
create or replace function tests.zugangsgrund(p_auth uuid)
returns text
language plpgsql as $f$
declare v text;
begin
  perform tests.act_as(p_auth);
  v := public.ich() ->> 'grund';
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

-- ---------------------------------------------------------------------------
-- S3 Ohne Mandat
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_ohne_mandat()
returns setof text language plpgsql as $f$
declare a record; ohne record; mit record; e record; k record; aus record; leer record; v_ids uuid[];
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into ohne from tests.person('Ohne') limit 1;
  select * into mit from tests.person('Mit') limit 1;
  perform tests.mandat(mit.person_id);
  select * into e from tests.person('Eva', null, true, false) limit 1;   -- ohne eigene Mitgliedschaft
  select * into k from tests.kind(e.person_id) limit 1;
  select * into aus from tests.ausgetreten() limit 1;
  select * into leer from tests.person('Leer', null, true, false) limit 1;

  perform tests.act_as(a.auth_id);
  select array_agg(x.id) into v_ids from public.personen_uebersicht('ohne_mandat', null, 1000) x;
  perform set_config('role', 'postgres', true);

  return next ok(ohne.person_id = any (v_ids), 'Eigene laufende Mitgliedschaft ohne Mandat: drin');
  return next ok(not mit.person_id = any (v_ids), 'mit Mandat: nicht');
  return next ok(e.person_id = any (v_ids), 'Zahler für ein Kind ohne Mandat: drin, auch ohne eigene Mitgliedschaft');
  return next ok(not k.person_id = any (v_ids), 'das Kind selbst zahlt nicht: nicht');
  return next ok(not aus.person_id = any (v_ids), 'ausgetreten: nicht');
  return next ok(not leer.person_id = any (v_ids), 'ohne Mitgliedschaft und ohne Kind: nicht');

  return next tests.als_wirft(ohne.auth_id, $$ select * from public.personen_uebersicht('ohne_mandat') $$, '42501',
    'Das dürfen nur Vorstand und App Admin.', 'nur volle Rechte');
end; $f$;

-- ---------------------------------------------------------------------------
-- S4 Summen der Forderungen
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_forderungen_summen()
returns setof text language plpgsql as $f$
declare a record; p record; v_r record; v_f uuid; v_alle bigint; v_zeilen bigint;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into p from tests.person('Zahlt') limit 1;
  perform tests.forderung(p.person_id, 1000);
  perform tests.forderung(p.person_id, 2500);
  perform tests.forderung(p.person_id, 700, make_date(extract(year from private.heute())::integer - 1, 3, 1));
  v_f := tests.forderung(p.person_id, 400);
  perform tests.bezahlen(v_f);

  perform tests.act_as(a.auth_id);
  select * into v_r from public.forderungen_summen(jsonb_build_object('person_id', p.person_id)) x where x.stand = 'offen';
  perform set_config('role', 'postgres', true);
  return next ok(v_r.anzahl = 3 and v_r.summe_cent = 4200 and v_r.ohne_mandat = 3 and v_r.zahler = 1,
    'Offen: drei Forderungen, 42 Euro, alle ohne Mandat, ein Zahler');

  perform tests.act_as(a.auth_id);
  select * into v_r from public.forderungen_summen(jsonb_build_object('person_id', p.person_id, 'jahr', extract(year from private.heute())))
   x where x.stand = 'offen';
  perform set_config('role', 'postgres', true);
  return next is(v_r.summe_cent, 3500::bigint, 'Mit Jahr nur die Fälligkeiten dieses Jahres');

  perform tests.act_as(a.auth_id);
  return next is((select x.summe_cent from public.forderungen_summen(jsonb_build_object('person_id', p.person_id)) x where x.stand = 'bezahlt'),
    400::bigint, 'Bezahlt steht als eigener Stand');
  -- Dieselben Summen wie aus den Zeilen von forderungen_uebersicht.
  select sum(x.summe_cent) into v_alle from public.forderungen_summen() x;
  select sum((z ->> 'betrag_cent')::bigint) into v_zeilen from jsonb_array_elements(public.forderungen_uebersicht('{"grenze": 5000}')) z;
  perform set_config('role', 'postgres', true);
  return next is(v_alle, v_zeilen, 'Ohne Filter: dieselbe Summe wie alle Zeilen');

  return next tests.als_wirft(a.auth_id, $$ select * from public.forderungen_summen('{"grenze": 5}') $$, '22023',
    'Unbekannter Filter: grenze.', 'unbekannter Filter');
  return next tests.als_wirft(a.auth_id, $$ select * from public.forderungen_summen('{"art": "gibtsnicht"}') $$, '22023',
    'Ein Filter ist ungültig.', 'ungültiger Wert');
  return next tests.als_wirft(p.auth_id, $$ select * from public.forderungen_summen() $$, '42501',
    'Das dürfen nur Vorstand und App Admin.', 'nur volle Rechte');
end; $f$;

-- ---------------------------------------------------------------------------
-- S5 Ganze Stunden
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_ganze_stunden()
returns setof text language plpgsql as $f$
declare vs record; pw record; m record; n record; v uuid; v_a uuid;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into m from tests.person('Mia') limit 1;
  select * into n from tests.person('Nils') limit 1;
  v := tests.einsatz();
  v_a := tests.anmeldung_direkt(v, m.person_id);

  -- arbeitsstunden_eintragen
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2.5, %L)', m.person_id, private.heute()),
    '22023', 'Arbeitsstunden sind immer ganze Stunden.', 'eintragen: 2,5 abgewiesen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 0.25, %L)', m.person_id, private.heute()),
    '22023', 'Arbeitsstunden sind immer ganze Stunden.', 'eintragen: eine Viertelstunde abgewiesen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, -1, %L)', m.person_id, private.heute()),
    '22023', 'Arbeitsstunden sind immer ganze Stunden.', 'eintragen: negativ abgewiesen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 25, %L)', m.person_id, private.heute()),
    '22023', 'Die Stundenzahl muss zwischen 1 und 24 liegen.', 'eintragen: über 24 abgewiesen');
  return next tests.als_lebt(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 1, %L)', m.person_id, private.heute()), 'eintragen: 1 geht');
  return next tests.als_lebt(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2.0, %L)', m.person_id, private.heute()), 'eintragen: 2,0 geht');

  -- arbeitseinsatz_bestaetigen
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 1.5)', v_a),
    '22023', 'Arbeitsstunden sind immer ganze Stunden.', 'bestätigen: 1,5 abgewiesen');
  return next tests.als_lebt(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 4)', v_a), 'bestätigen: 4 geht');

  -- arbeitseinsatz_nachtragen läuft über arbeitseinsatz_bestaetigen
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_nachtragen(%L, %L, 0.5)', v, n.person_id),
    '22023', 'Arbeitsstunden sind immer ganze Stunden.', 'nachtragen: 0,5 abgewiesen');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v and person_id = n.person_id), 0,
    'und keine Anmeldung bleibt zurück');
  return next tests.als_lebt(pw.auth_id, format('select public.arbeitseinsatz_nachtragen(%L, %L, 3)', v, n.person_id), 'nachtragen: 3 geht');

  -- veranstaltung_speichern
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 2.5), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', 'speichern: 2,5 abgewiesen');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 4), 'speichern: 4 geht');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => null, p_titel => 'Ohne Stunden'),
    'speichern: ohne Stunden geht weiter');
end; $f$;

-- ---------------------------------------------------------------------------
-- S6 Gescheiterter Versand
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_versand_gescheitert()
returns setof text language plpgsql as $f$
declare a record; p record; e record; k record; f record; v_vorher timestamptz := now() - interval '20 days'; v_p record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into p from tests.person('Neu', null, false) limit 1;
  update public.personen set email = 'neu-' || substr(gen_random_uuid()::text, 1, 6) || '@example.com', eingeladen_am = v_vorher
   where id = p.person_id;
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into f from tests.person('Fremd') limit 1;

  perform tests.act_as(a.auth_id);
  perform public.zugang_protokollieren(p.person_id, 'einladung_erneut');
  perform set_config('role', 'postgres', true);
  return next ok((select eingeladen_am > v_vorher from public.personen where id = p.person_id), 'zugang_protokollieren setzt eingeladen_am auf jetzt');

  perform tests.act_as(a.auth_id);
  perform public.zugang_versand_gescheitert(p.person_id, 'einladung_erneut', v_vorher, 'Brevo antwortet nicht');
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = p.person_id), v_vorher, 'Nach dem Scheitern wieder der vorherige Wert');
  select * into v_p from public.protokoll where betrifft_id = p.person_id and ereignis = 'versand_gescheitert';
  return next ok(v_p.aktion = 'ereignis' and v_p.kennung ->> 'versand' = 'einladung_erneut'
                 and v_p.kennung ->> 'grund' = 'Brevo antwortet nicht' and v_p.gehandelt_von = a.person_id,
    'Im Protokoll: Versand gescheitert, mit Ereignis, Grund und Urheber');

  -- Der Zeitpunkt geht nur zurück, nie vor.
  perform tests.act_as(a.auth_id);
  perform public.zugang_versand_gescheitert(p.person_id, 'einladung', now() + interval '1 day');
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = p.person_id), v_vorher, 'Ein späterer Zeitpunkt wird nicht übernommen');

  -- Ohne frühere Einladung wird eingeladen_am wieder leer.
  update public.personen set eingeladen_am = now() where id = p.person_id;
  perform tests.act_as(a.auth_id);
  perform public.zugang_versand_gescheitert(p.person_id, 'einladung', null);
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = p.person_id), null, 'Erste Einladung gescheitert: wieder leer');

  -- passwort_zuruecksetzen: nur das Protokoll.
  update public.personen set eingeladen_am = v_vorher where id = p.person_id;
  perform tests.act_as(a.auth_id);
  perform public.zugang_versand_gescheitert(p.person_id, 'passwort_zuruecksetzen', null);
  perform set_config('role', 'postgres', true);
  return next is((select eingeladen_am from public.personen where id = p.person_id), v_vorher, 'Zurücksetzen ändert eingeladen_am nicht');

  -- Der Vertreter für die Einladung seines Kindes ohne Konto, sonst niemand.
  return next tests.als_lebt(e.auth_id, format('select public.zugang_versand_gescheitert(%L, %L, null)', k.person_id, 'einladung'),
    'Der Vertreter darf es für sein Kind');
  return next tests.als_wirft(e.auth_id, format('select public.zugang_versand_gescheitert(%L, %L, null)', k.person_id, 'einladung_erneut'),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'aber nicht für einladung_erneut');
  return next tests.als_wirft(f.auth_id, format('select public.zugang_versand_gescheitert(%L, %L, null)', p.person_id, 'einladung'),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein Mitglied nicht');
  return next tests.als_wirft(a.auth_id, format('select public.zugang_versand_gescheitert(%L, %L, null)', p.person_id, 'mail'),
    '22023', 'Unbekanntes Ereignis: mail.', 'unbekanntes Ereignis');
  return next tests.als_wirft(a.auth_id, format('select public.zugang_versand_gescheitert(%L, %L, null)', gen_random_uuid(), 'einladung'),
    'P0002', 'Diese Person gibt es nicht.', 'unbekannte Person');
end; $f$;

-- ---------------------------------------------------------------------------
-- S7 Zahler in mein_beitrag
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_beitrag_zahler()
returns setof text language plpgsql as $f$
declare e record; k record; m record; v jsonb;
begin
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into m from tests.person('Mia') limit 1;

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v := public.mein_beitrag() -> 'zahler';
  perform set_config('role', 'postgres', true);
  return next ok((v ->> 'person_id')::uuid = e.person_id and not (v ->> 'selbst')::boolean and not (v ->> 'hat_mandat')::boolean
                 and v ->> 'vorname' = 'Eva', 'Für das Kind: Eva zahlt, ohne Mandat');
  return next ok(not v ? 'iban' and not v ? 'iban_ende' and not v ? 'referenz', 'ohne Bankdaten');

  perform tests.mandat(e.person_id);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v := public.mein_beitrag() -> 'zahler';
  perform set_config('role', 'postgres', true);
  return next ok((v ->> 'hat_mandat')::boolean, 'mit Mandat des Zahlers');

  perform tests.act_as(m.auth_id);
  v := public.mein_beitrag() -> 'zahler';
  perform set_config('role', 'postgres', true);
  return next ok((v ->> 'person_id')::uuid = m.person_id and (v ->> 'selbst')::boolean, 'Wer selbst zahlt: selbst');

  -- Abgelehnt: ein Fremder mit dem Kopf des Kindes sieht weder Zahler noch Mandat.
  perform tests.act_as_fuer(m.auth_id, k.person_id::text);
  return next throws_ok('select public.mein_beitrag()', null, 'Für diese Person darfst du nicht handeln.',
    'Ein Fremder mit dem Kopf des Kindes: abgelehnt');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- S8 Mandatsschritt nur für die eigene, volljährige Person
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_onboarding_ohne_mandat_fuer_kinder()
returns setof text language plpgsql as $f$
declare e record; k record; j record; m record; v jsonb;
  schritte text := $$ select coalesce(jsonb_agg(s ->> 'schluessel'), '[]') from jsonb_array_elements(public.mein_onboarding() -> 'schritte') s $$;
begin
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into j from tests.kind(e.person_id, true) limit 1;

  perform tests.act_as(e.auth_id);
  execute schritte into v;
  perform set_config('role', 'postgres', true);
  return next ok(v ? 'mandat', 'Für sich selbst: der Schritt mandat');

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  execute schritte into v;
  perform set_config('role', 'postgres', true);
  return next ok(not v ? 'mandat' and v ? 'rechtliches', 'Für das Kind: kein Schritt mandat, die anderen bleiben');

  perform tests.act_as(j.auth_id);
  execute schritte into v;
  perform set_config('role', 'postgres', true);
  return next ok(not v ? 'mandat', 'Das Kind mit eigenem Zugang: kein Schritt mandat');

  -- Abgelehnt: wer das Kind nicht vertritt, liest sein Onboarding nicht.
  select * into m from tests.person('Mia') limit 1;
  perform tests.act_as_fuer(m.auth_id, k.person_id::text);
  return next throws_ok(schritte, null, 'Für diese Person darfst du nicht handeln.', 'Ein Fremder mit dem Kopf des Kindes: abgelehnt');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- S9 Storno-Frist der Getränke
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_getraenkekarte_storno_minuten()
returns setof text language plpgsql as $f$
declare m record; f record;
begin
  select * into m from tests.person('Mia') limit 1;
  select * into f from tests.person('Frei', null, true, false) limit 1;
  perform tests.getraenk();
  perform tests.setze('getraenke.storno_minuten', '20'::jsonb);
  perform tests.act_as(m.auth_id);
  return next is((select array_agg(distinct x.storno_minuten) from public.getraenkekarte() x), array[20],
    'Jede Zeile nennt die Minuten aus den Einstellungen');
  perform set_config('role', 'postgres', true);

  -- Abgelehnt: ohne Mitgliedschaft keine Karte.
  perform tests.act_as(f.auth_id);
  return next throws_ok('select * from public.getraenkekarte()', null, 'Das geht nur für Mitglieder.', 'Ohne Mitgliedschaft: abgelehnt');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- S10 Lesen für die Verwaltung
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_sperrungen_uebersicht()
returns setof text language plpgsql as $f$
declare pw record; m record; v_a uuid; v_b uuid; v_r record; v_zeilen integer;
  v_3 timestamptz := tests.slot(3, 10); v_3e timestamptz := tests.slot(3, 12); v_10 timestamptz := tests.slot(10, 0);
begin
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into m from tests.person('Mia') limit 1;
  v_a := tests.platz();
  v_b := tests.platz();
  update public.plaetze set position = 1 where id = v_b;
  update public.plaetze set position = 2 where id = v_a;
  -- Eine Sperrung über zwei Plätze, eine in 40 Tagen, eine vergangene, ein Serientermin.
  perform tests.sperrung(v_a, tests.slot(3, 10), tests.slot(3, 12));
  perform tests.sperrung(v_b, tests.slot(3, 10), tests.slot(3, 12));
  perform tests.sperrung(v_a, tests.slot(40, 10), tests.slot(40, 12));
  perform tests.sperrung(v_a, tests.slot(-3, 10), tests.slot(-3, 12));

  perform tests.act_as(pw.auth_id);
  select * into v_r from public.sperrungen_uebersicht() x where v_a = any (x.platz_ids) and x.beginn = v_3;
  select count(*)::integer into v_zeilen from public.sperrungen_uebersicht(v_10) x where v_a = any (x.platz_ids);
  perform set_config('role', 'postgres', true);

  return next is(cardinality(v_r.ids), 2, 'Eine Zeile je Sperrung über zwei Plätze');
  return next is(v_r.platz_ids, array[v_b, v_a], 'Plätze nach ihrer Reihenfolge');
  return next ok(v_r.titel = 'Testsperrung' and v_r.art_schluessel = 'platzpflege' and v_r.ende = v_3e,
    'mit Titel, Art und Zeit');
  return next is(v_zeilen, 1, 'p_bis schneidet ab; Vergangenes fehlt');

  return next tests.als_wirft(m.auth_id, $$ select * from public.sperrungen_uebersicht() $$, '42501',
    'Das ist Platzwart, Vorstand und App Admins vorbehalten.', 'Ein Mitglied nicht');
end; $f$;

create or replace function tests.test_sammel2_belegungsarten_uebersicht()
returns setof text language plpgsql as $f$
declare a record; pw record;
begin
  select * into a from tests.person('Admin', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  update public.belegungsarten set aktiv = false where schluessel = 'platzpflege';

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.belegungsarten_uebersicht()), (select count(*)::integer from public.belegungsarten),
    'Alle Arten');
  return next ok((select not x.aktiv from public.belegungsarten_uebersicht() x where x.schluessel = 'platzpflege'), 'auch stillgelegte');
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(pw.auth_id, $$ select * from public.belegungsarten_uebersicht() $$, '42501',
    'Das dürfen nur Vorstand und App Admin.', 'nur volle Rechte');
end; $f$;

create or replace function tests.test_sammel2_arbeitsdienst_verwaltung()
returns setof text language plpgsql as $f$
declare vs record; m record; v_e uuid; j integer := extract(year from private.heute())::integer; v_name text;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into m from tests.person('Mia') limit 1;
  v_e := tests.einsatz();
  v_name := private.person_name(vs.person_id);
  perform tests.setze('arbeitsdienst.stundensatz_cent', '1800'::jsonb);

  perform tests.act_as(vs.auth_id);
  perform public.arbeitsstunden_eintragen(m.person_id, 2, private.heute(), 'Hecke');
  perform public.arbeitseinsatz_nachtragen(v_e, m.person_id, 3);
  return next is((select distinct x.stundensatz_cent from public.arbeitsdienst_uebersicht(j) x), 1800,
    'arbeitsdienst_uebersicht nennt den Stundensatz');
  return next is((select count(*)::integer from public.arbeitsstunden_verwaltung(m.person_id, j)), 2, 'Beide Einträge des Jahres');
  return next is((select x.veranstaltung_id from public.arbeitsstunden_verwaltung(m.person_id) x where x.veranstaltung_id is not null), v_e,
    'mit dem Einsatz');
  return next is((select x.eingetragen_von from public.arbeitsstunden_verwaltung(m.person_id) x where x.beschreibung = 'Hecke'),
    v_name, 'und wer eingetragen hat');
  return next is((select count(*)::integer from public.arbeitsstunden_verwaltung(m.person_id, j - 1)), 0, 'Ein anderes Jahr: nichts');
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(m.auth_id, format('select * from public.arbeitsstunden_verwaltung(%L)', m.person_id), '42501',
    'Das dürfen nur Vorstand und App Admin.', 'Auch die eigenen nur über meine_arbeitsstunden');
  return next tests.als_wirft(vs.auth_id, format('select * from public.arbeitsstunden_verwaltung(%L)', gen_random_uuid()), 'P0002',
    'Diese Person gibt es nicht.', 'unbekannte Person');
end; $f$;

-- ---------------------------------------------------------------------------
-- S11 Reihenfolge der Spieler im Tagesplan
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_tagesplan_reihenfolge()
returns setof text language plpgsql as $f$
declare b record; x1 record; x2 record; x3 record; v_platz uuid := tests.platz(); v_id uuid; v_r record;
begin
  select * into b from tests.person('Bucher') limit 1;
  select * into x1 from tests.person('Zora') limit 1;
  select * into x2 from tests.person('Anton') limit 1;
  select * into x3 from tests.person('Berta') limit 1;
  update public.personen set nachname = 'Gleich' where id in (x1.person_id, x2.person_id);
  update public.personen set nachname = 'Adler' where id = x3.person_id;
  v_id := tests.buchung(v_platz, tests.slot(2, 10), b.person_id, 'doppel',
                        array[x1.person_id, x2.person_id, x3.person_id], '{}');
  insert into public.mitspieler (belegung_id, gast_name) values (v_id, 'Aaron Gast');

  perform tests.act_as(b.auth_id);
  select * into v_r from public.tagesplan(private.heute() + 2) x where x.belegung_id = v_id;
  perform set_config('role', 'postgres', true);

  return next is(v_r.bucher_id, b.person_id, 'Der Bucher steht vorn, als bucher_id');
  return next is(v_r.spieler, array['Berta Adler', 'Anton Gleich', 'Zora Gleich', 'Aaron Gast'],
    'Mitspieler nach Nachname und Vorname, Gäste zuletzt');
  return next is(v_r.spieler_ids, array[x3.person_id, x2.person_id, x1.person_id],
    'spieler_ids in derselben Reihenfolge: spieler_ids[i] gehört zu spieler[i]');
end; $f$;

-- ---------------------------------------------------------------------------
-- S12 Deutsche Anführungszeichen
-- ---------------------------------------------------------------------------

create or replace function tests.test_sammel2_anfuehrungszeichen()
returns setof text language plpgsql as $f$
declare m record; v_still uuid;
begin
  return next is((select string_agg(n.nspname || '.' || p.proname, ', ' order by p.proname)
                    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                   where n.nspname in ('public', 'private')
                     and p.prosrc ~ 'raise exception ''[^'']*"'), null,
    'Keine Meldung der Datenbank enthält gerade Anführungszeichen');

  select * into m from tests.person('Mia') limit 1;
  v_still := tests.getraenk('T-Still');
  update public.getraenke set aktiv = false where id = v_still;
  return next tests.als_wirft(m.auth_id, format('select public.entnahme_buchen(%L)', v_still), '22023',
    '„T-Still“ wird nicht mehr geführt.', 'Beispiel: stillgelegtes Getränk');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der zweiten Sammel-Migration sind eingespielt');
select * from extensions.finish();
