-- ===========================================================================
-- Beiträge nachziehen: Lauf, Berechnung, Wechsel, Vorschau
-- (Spezifikation Paket 3, Abschnitt 6)
--
-- Pflichtpunkte aus Abschnitt 8: 1 (Lauf), 2 (Neueintritt), 3 (Staffel),
-- 4 (Preis 0), 5 (fehlender Preis), 7 (Wechsel im Lauf), 9 (Laufzeit),
-- 10 (Alter), 15 (Vorschau gleich Lauf).
--
-- Übernommen aus alt/11_forderungen.sql (Lauf, zweiter Lauf ohne Wirkung),
-- alt/36_pgtap_luecken.sql (Vorschau), alt/38_verwaltungsprotokoll.sql
-- (Sammeleintrag) und alt/04_mitglieder.sql (Beitrag nach Eintritt). Bewusst
-- geändert: Ein fehlender Preis bricht den Lauf nicht mehr ab, er überspringt
-- die Zuordnung; eine stornierte Forderung entsteht nicht von selbst neu.
--
-- Helfer aus 08_beitraege.sql und 09_beitragsgemeinschaft_schluessel.sql.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 1: Lauf
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_je_mitgliedschaft_eine_forderung()
returns setof text language plpgsql as $f$
declare v_art uuid := tests.beitragsart(12300, '{"name": "Lauftest"}'); v_a uuid; v_b uuid; v_spaet uuid; v_weg uuid;
        r record; v_j integer := tests.jahr(); v_f public.forderungen;
begin
  v_a := tests.mitglied_ab('Anna', make_date(v_j - 1, 1, 1));
  v_b := tests.mitglied_ab('Bert', make_date(v_j - 1, 1, 1));
  v_spaet := tests.mitglied_ab('Spaet', make_date(v_j, 3, 1));
  v_weg := tests.mitglied_ab('Weg', make_date(v_j - 1, 1, 1));
  update public.mitgliedschaften set ende = make_date(v_j, 1, 31) where id = tests.mitgliedschaft(v_weg);
  perform tests.zuordnen(p, v_art) from unnest(array[v_a, v_b, v_spaet, v_weg]) p;

  select * into r from tests.lauf(make_date(v_j, 2, 15));
  return next is(tests.beitraege(v_a, v_j), 1, 'Anna hat eine Forderung');
  return next is(tests.beitraege(v_b, v_j), 1, 'Bert auch');
  return next is(tests.beitraege(v_spaet, v_j), 0, 'Wer am Stichtag noch nicht Mitglied ist, bekommt nichts');
  return next is(tests.beitraege(v_weg, v_j), 0, 'wer schon ausgetreten ist, auch nicht');

  select * into v_f from public.forderungen where person_id = v_a and zeitraum = v_j::text;
  return next is(array[v_f.art::text, v_f.betrag_cent::text, v_f.bezeichnung, v_f.faellig_ab::text],
    array['beitrag', '12300', format('Mitgliedsbeitrag %s (Lauftest)', v_j), make_date(v_j, 2, 15)::text],
    'Art, Betrag, Bezeichnung und Fälligkeit');
  return next ok(v_f.mitgliedschaft_id = tests.mitgliedschaft(v_a) and v_f.beitragszuordnung_id is not null,
    'mit Mitgliedschaft und Zuordnung');
  return next is((select berechnet_bis from public.beitragszuordnungen where id = v_f.beitragszuordnung_id),
    make_date(v_j, 12, 31), 'berechnet_bis ist der 31.12.');

  select * into r from tests.lauf(make_date(v_j, 2, 16));
  return next is(r.erzeugt, 0, 'Der zweite Lauf erzeugt nichts');
  return next is(tests.beitraege(v_a, v_j), 1, 'Anna hat weiter eine');

  -- Eine stornierte Forderung entsteht nicht von selbst neu.
  perform private.forderung_stornieren(v_f.id, 'Erlass');
  perform tests.lauf(make_date(v_j, 2, 17));
  return next is(tests.beitraege(v_a, v_j), 0, 'Nach dem Storno entsteht sie nicht neu');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 2: Neueintritt im Jahr
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_neueintritt()
returns setof text language plpgsql as $f$
declare v record; v_art uuid := tests.beitragsart(7700); v_antrag uuid; v_zeile uuid; r record; v_person uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_antrag := tests.antrag_bestaetigt(jsonb_build_array(
    tests.antrag_erwachsen('Neu', 'neu-lauf@example.com', true) || jsonb_build_object('gewuenschte_beitragsart_id', v_art::text)));
  v_zeile := tests.antragszeile(v_antrag, 'Neu');
  perform tests.act_as(v.auth_id);
  select * into r from public.antragsperson_annehmen(v_zeile);
  perform set_config('role', 'postgres', true);
  v_person := (select person_id from public.mitgliedschaften where id = r.mitgliedschaft_id);

  perform tests.lauf(private.heute() + 1);
  return next is(tests.beitrag(v_person, extract(year from private.heute() + 1)::integer), 7700,
    'Der Lauf am Tag nach der Annahme erzeugt die Forderung des Jahres');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 3: Staffel
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_staffel()
returns setof text language plpgsql as $f$
declare v_art uuid := tests.beitragsart(19500, '{"name": "Erwachsen"}'); v_juli uuid; v_okt uuid; v_m uuid;
        v_j integer := tests.jahr() + 1; v_f public.forderungen;
begin
  insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent)
  values (v_art, 7, 9, 50), (v_art, 10, 12, 0);
  v_juli := tests.mitglied_ab('Juli', make_date(v_j, 7, 15));
  v_okt := tests.mitglied_ab('Oktober', make_date(v_j, 10, 1));
  perform tests.zuordnen(v_juli, v_art);
  perform tests.zuordnen(v_okt, v_art);

  perform tests.lauf(make_date(v_j, 10, 2));
  select * into v_f from public.forderungen where person_id = v_juli and zeitraum = v_j::text;
  return next is(v_f.betrag_cent, 9800, '195,00 € × 50 % sind 97,50 €, kaufmännisch 98,00 €');
  return next is(v_f.bezeichnung, format('Mitgliedsbeitrag %s (Erwachsen, anteilig 50 %%)', v_j), 'Die Bezeichnung nennt den Anteil');
  return next is(tests.beitraege(v_okt, v_j), 0, '0 % ergibt keine Forderung');
  return next is((select berechnet_bis from public.beitragszuordnungen
                   where mitgliedschaft_id = tests.mitgliedschaft(v_okt)), make_date(v_j, 12, 31),
    'und trotzdem berechnet_bis');
  return next is((select b.anteil_prozent from private.beitrag_berechnen(
                   (select id from public.beitragszuordnungen where mitgliedschaft_id = tests.mitgliedschaft(v_juli)),
                   make_date(v_j, 10, 2)) b), 50, 'beitrag_berechnen nennt den Anteil');

  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.beitrag(v_juli, v_j + 1), 19500, 'Im Folgejahr der volle Preis');
  return next is(tests.beitrag(v_okt, v_j + 1), 19500, 'auch nach 0 % im ersten Jahr');

  -- Wiedereintritt: neue Mitgliedschaft im August, die Staffel gilt erneut.
  update public.mitgliedschaften set ende = make_date(v_j + 1, 3, 31) where id = tests.mitgliedschaft(v_juli);
  update public.beitragszuordnungen set gueltig_bis = make_date(v_j + 1, 3, 31)
   where mitgliedschaft_id = (select id from public.mitgliedschaften where person_id = v_juli);
  insert into public.mitgliedschaften (person_id, nummer, beginn)
  values (v_juli, 'T-' || substr(gen_random_uuid()::text, 1, 8), make_date(v_j + 2, 8, 1)) returning id into v_m;
  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab) values (v_m, v_art, make_date(v_j + 2, 8, 1));
  perform tests.lauf(make_date(v_j + 2, 8, 1));
  return next is(tests.beitrag(v_juli, v_j + 2), 9800, 'Beim Wiedereintritt gilt die Staffel erneut');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 4: Preis 0
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_preis_null()
returns setof text language plpgsql as $f$
declare v record; v_ehren uuid := (select id from public.beitragsarten where code = 'ehrenmitglied');
        v_erw uuid := tests.beitragsart(19000); v_e uuid; v_w uuid; v_m uuid; r record;
        v_j integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_e := tests.mitglied_ab('Ehre', make_date(v_j - 1, 5, 1));
  v_w := tests.mitglied_ab('Wechsel', make_date(v_j - 1, 5, 1));
  perform tests.zuordnen(v_e, v_ehren);
  perform tests.zuordnen(v_w, v_erw);
  v_m := tests.mitgliedschaft(v_w);

  select * into r from tests.lauf(private.heute());
  return next is((select count(*)::integer from public.forderungen where person_id = v_e), 0,
    'Ehrenmitglied: keine Forderung');
  return next is((select berechnet_bis from public.beitragszuordnungen where mitgliedschaft_id = tests.mitgliedschaft(v_e)),
    make_date(v_j, 12, 31), 'berechnet_bis trotzdem gesetzt');
  return next is(tests.beitrag(v_w, v_j), 19000, 'Erwachsener zahlt im laufenden Jahr');

  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(v_m, v_ehren);
  perform set_config('role', 'postgres', true);
  perform tests.lauf(make_date(v_j + 1, 1, 1));
  perform tests.lauf(make_date(v_j + 2, 1, 1));
  return next is(tests.beitraege(v_w, v_j + 1), 0, 'Nach dem Wechsel auf Ehrenmitglied entsteht im neuen Jahr nichts');
  return next is((select count(*)::integer from public.forderungen where person_id = v_e), 0, 'und in keinem Jahr');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 5: Fehlender Preis
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_fehlender_preis()
returns setof text language plpgsql as $f$
declare v record; v_ohne uuid := tests.beitragsart(null); v_mit uuid := tests.beitragsart(5000);
        v_a uuid; v_b uuid; r record; v_j integer := tests.jahr() + 3;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Ohne', make_date(v_j - 1, 1, 1));
  v_b := tests.mitglied_ab('Mit', make_date(v_j - 1, 1, 1));
  perform tests.zuordnen(v_a, v_ohne);
  perform tests.zuordnen(v_b, v_mit);

  select * into r from tests.lauf(make_date(v_j, 1, 1));
  return next ok(r.uebersprungen >= 1, 'Die Zuordnung ohne Preis wird übersprungen und gezählt');
  return next is(tests.beitraege(v_a, v_j), 0, 'ohne Forderung');
  return next is((select berechnet_bis from public.beitragszuordnungen where mitgliedschaft_id = tests.mitgliedschaft(v_a)),
    null, 'und ohne berechnet_bis');
  return next is(tests.beitrag(v_b, v_j), 5000, 'Die anderen entstehen');

  perform tests.act_as(v.auth_id);
  perform public.beitragspreis_setzen(v_ohne, v_j, 6100);
  perform set_config('role', 'postgres', true);
  perform tests.lauf(make_date(v_j, 1, 2));
  return next is(tests.beitrag(v_a, v_j), 6100, 'Nach dem Setzen des Preises holt der nächste Lauf sie nach');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 7: Wechsel im Lauf
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_wechsel()
returns setof text language plpgsql as $f$
declare v record; v_alt uuid := tests.beitragsart(10000); v_neu uuid := tests.beitragsart(20000); v_a uuid; v_m uuid;
        v_j integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Anna', make_date(v_j - 1, 1, 1));
  perform tests.zuordnen(v_a, v_alt);
  v_m := tests.mitgliedschaft(v_a);
  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(v_m, v_neu);
  perform set_config('role', 'postgres', true);

  perform tests.lauf(make_date(v_j, 12, 31));
  return next is(tests.beitrag(v_a, v_j), 10000, 'Der Lauf im alten Jahr rechnet die alte Art');
  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.beitrag(v_a, v_j + 1), 20000, 'der im neuen Jahr die neue');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 9: Wechsel nach der Laufzeit
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_wechsel_nach_laufzeit()
returns setof text language plpgsql as $f$
declare v_erw uuid := tests.beitragsart(19000, '{"name": "Erwachsen"}'); v_schnupper uuid;
        v_aug uuid; v_jan uuid; v_j integer := tests.jahr() + 1;
begin
  v_schnupper := tests.beitragsart(8000, jsonb_build_object('name', 'Schnuppern', 'laufzeit_jahre', 1, 'nachfolge_id', v_erw));
  insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent) values (v_schnupper, 7, 12, 50);
  v_aug := tests.mitglied_ab('August', make_date(v_j, 8, 1));
  v_jan := tests.mitglied_ab('Januar', make_date(v_j, 1, 10));
  perform tests.zuordnen(v_aug, v_schnupper);
  perform tests.zuordnen(v_jan, v_schnupper);

  perform tests.lauf(make_date(v_j, 8, 2));
  return next is(tests.beitrag(v_aug, v_j), 4000, 'Eintritt im August: im Eintrittsjahr der Schnupperbeitrag mit Staffel');
  return next is(tests.beitrag(v_jan, v_j), 8000, 'Eintritt im Januar: der volle Schnupperbeitrag');

  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.art_am(v_aug, make_date(v_j, 12, 31)), v_schnupper, 'Bis zum 31.12. Schnuppern');
  return next is(tests.art_am(v_aug, make_date(v_j + 1, 1, 1)), v_erw, 'ab dem 01.01. die Nachfolge');
  return next is(tests.beitrag(v_aug, v_j + 1), 19000, 'zum vollen Preis');
  return next is(tests.beitrag(v_jan, v_j + 1), 19000, 'Eintritt im Januar ebenso');
  return next is((select hinweis from public.beitragszuordnungen
                   where mitgliedschaft_id = tests.mitgliedschaft(v_aug) and gueltig_ab = make_date(v_j + 1, 1, 1)),
    'Wechsel nach der Laufzeit', 'Die neue Zuordnung sagt, woher sie kommt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 10: Wechsel mit dem Alter
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_wechsel_mit_dem_alter()
returns setof text language plpgsql as $f$
declare v record; e record; v_erw uuid := tests.beitragsart(19000, '{"name": "Erwachsen"}'); v_jug uuid; v_dritte uuid;
        v_vorjahr uuid; v_dieses uuid; v_geplant uuid; v_ohne uuid; v_j integer := tests.jahr();
        v_m uuid; v_n integer;
begin
  v_jug := tests.beitragsart(9000, jsonb_build_object('name', 'Jugend', 'alter_hoechstens', 17, 'nachfolge_id', v_erw));
  v_dritte := tests.beitragsart(5000, '{"name": "Student"}');
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  -- Wird in diesem Jahr 18: am 01.01. des nächsten Jahres der Wechsel.
  v_vorjahr := tests.mitglied_ab('Vorjahr', make_date(v_j - 3, 1, 1), make_date(v_j - 18, 6, 1));
  -- Wird erst im nächsten Jahr 18: noch nicht.
  v_dieses := tests.mitglied_ab('Dieses', make_date(v_j - 3, 1, 1), make_date(v_j - 17, 2, 1));
  -- Geplanter Wechsel durch den Vorstand.
  v_geplant := tests.mitglied_ab('Geplant', make_date(v_j - 3, 1, 1), make_date(v_j - 18, 6, 1));
  -- Ohne Geburtsdatum kein Wechsel.
  v_ohne := tests.mitglied_ab('Ohne', make_date(v_j - 3, 1, 1), null);
  perform tests.zuordnen(p, v_jug) from unnest(array[v_vorjahr, v_dieses, v_geplant, v_ohne]) p;
  -- Ein Elternteil zahlt für „Vorjahr“.
  select * into e from tests.person('Zahler', null, true, false) limit 1;
  update public.mitgliedschaften set zahler_id = e.person_id where person_id = v_vorjahr;

  v_m := tests.mitgliedschaft(v_geplant);
  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(v_m, v_dritte);
  perform set_config('role', 'postgres', true);

  -- Vor dem 01.12. keine Nachricht.
  perform tests.lauf(make_date(v_j, 11, 30));
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'beitragsart_wechsel' and betrifft_id = v_vorjahr),
    0, 'Vor dem 01.12. keine Nachricht');
  perform tests.lauf(make_date(v_j, 12, 1));
  perform tests.lauf(make_date(v_j, 12, 2));
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'beitragsart_wechsel' and betrifft_id = v_vorjahr and empfaenger_id = v_vorjahr),
    1, 'Ab dem 01.12. kommt die Nachricht genau einmal');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'beitragsart_wechsel' and betrifft_id = v_vorjahr and empfaenger_id = e.person_id),
    1, 'auch an den Zahler');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'beitragsart_wechsel' and betrifft_id = v_vorjahr and empfaenger_id = v.person_id),
    1, 'und an die Verwaltung');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'beitragsart_wechsel'
                   and betrifft_id in (v_dieses, v_geplant, v_ohne)), 0, 'Die anderen bekommen keine');

  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.art_am(v_vorjahr, make_date(v_j + 1, 1, 1)), v_erw, 'Wer im Vorjahr 18 wurde, hat am 01.01. die Nachfolge');
  return next is(tests.beitrag(v_vorjahr, v_j + 1), 19000, 'und zahlt sie');
  return next is(tests.art_am(v_dieses, make_date(v_j + 1, 1, 1)), v_jug, 'wer erst im laufenden Jahr 18 wird, noch nicht');
  return next is(tests.art_am(v_geplant, make_date(v_j + 1, 1, 1)), v_dritte, 'Ein vom Vorstand geplanter Wechsel bleibt');
  return next is(tests.art_am(v_ohne, make_date(v_j + 1, 1, 1)), v_jug, 'Ohne Geburtsdatum kein Wechsel');

  perform tests.lauf(make_date(v_j + 1, 1, 2));
  v_n := (select count(*)::integer from public.beitragszuordnungen where mitgliedschaft_id = tests.mitgliedschaft(v_vorjahr));
  return next is(v_n, 2, 'Ein weiterer Lauf wechselt nicht noch einmal');
end; $f$;

/** Befund der Prüfung: Wer genau am 01.01. 18 wird, ist im Vorjahr noch nicht 18 geworden. */
create or replace function tests.test_lauf_wechsel_alter_am_01_01()
returns setof text language plpgsql as $f$
declare v_erw uuid := tests.beitragsart(19000); v_jug uuid; v_p uuid; v_j integer := tests.jahr() + 1;
begin
  v_jug := tests.beitragsart(9000, jsonb_build_object('alter_hoechstens', 17, 'nachfolge_id', v_erw));
  v_p := tests.mitglied_ab('Neujahr', make_date(v_j - 3, 1, 1), make_date(v_j - 18, 1, 1));
  perform tests.zuordnen(v_p, v_jug);
  perform tests.lauf(make_date(v_j, 1, 1));
  return next is(tests.art_am(v_p, make_date(v_j, 1, 1)), v_jug, 'Am 18. Geburtstag selbst noch kein Wechsel');
  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.art_am(v_p, make_date(v_j + 1, 1, 1)), v_erw, 'ein Jahr später schon');
end; $f$;

/** Befund der Prüfung: Ein nachgetragenes Ende im Vorjahr storniert den Beitrag des neuen Jahres. */
create or replace function tests.test_lauf_austritt_rueckwirkend()
returns setof text language plpgsql as $f$
declare v_art uuid := tests.beitragsart(10000); v_p uuid; v_j integer := tests.jahr() + 1;
begin
  v_p := tests.mitglied_ab('Spaet', make_date(v_j - 3, 1, 1));
  perform tests.zuordnen(v_p, v_art);
  perform tests.lauf(make_date(v_j - 1, 6, 1));
  perform tests.lauf(make_date(v_j, 1, 1));
  update public.mitgliedschaften set ende = make_date(v_j - 1, 12, 31) where id = tests.mitgliedschaft(v_p);
  perform private.austritt_vollziehen(tests.mitgliedschaft(v_p));
  return next is(tests.beitraege(v_p, v_j), 0, 'Der Beitrag des Jahres nach dem Austritt ist storniert');
  return next is(tests.beitraege(v_p, v_j - 1), 1, 'der des Austrittsjahres bleibt');
  return next is((select storno_grund from public.forderungen where person_id = v_p and zeitraum = v_j::text),
    'Austritt', 'mit Grund');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 15: Vorschau gleich Lauf
-- ---------------------------------------------------------------------------
create or replace function tests.test_vorschau_gleich_lauf()
returns setof text language plpgsql as $f$
declare v record; v_ohne uuid := tests.beitragsart(null, '{"name": "Ohne Preis"}'); v_a uuid; v_b uuid;
        v_vor jsonb; v_vor2 jsonb; r record; v_vorher integer; v_j integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Ohne Art', make_date(v_j - 1, 1, 1));
  v_b := tests.mitglied_ab('Ohne Preis', make_date(v_j - 1, 1, 1));
  perform tests.zuordnen(v_b, v_ohne);
  v_vorher := (select count(*)::integer from public.forderungen);

  perform tests.act_as(v.auth_id);
  v_vor := public.beitraege_vorschau(v_j);
  v_vor2 := public.beitraege_vorschau(v_j + 1);
  return next throws_ok($$ select public.beitraege_vorschau(2000) $$, '22023', null, 'Vergangene Jahre gibt es nicht');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.forderungen), v_vorher, 'Die Vorschau hinterlässt nichts');
  return next ok(jsonb_path_exists(v_vor, '$.ohne_beitragsart[*] ? (@.person_id == $p)', jsonb_build_object('p', v_a)),
    'Sie nennt die Mitgliedschaft ohne Beitragsart');
  return next ok(jsonb_path_exists(v_vor, '$.ohne_preis[*] ? (@.person_id == $p)', jsonb_build_object('p', v_b)),
    'und die Zuordnung ohne Preis');
  return next ok(v_vor ? 'wechsel' and v_vor ? 'ohne_geburtsdatum' and v_vor ? 'paar_unvollstaendig',
    'mit allen Listen');

  select * into r from tests.lauf(private.heute());
  return next is(array[r.erzeugt, r.summe_cent],
    array[(v_vor #>> '{forderungen,anzahl}')::integer, (v_vor #>> '{forderungen,summe_cent}')::integer],
    'Anzahl und Summe der Vorschau entsprechen dem Lauf danach');
  select * into r from tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(array[r.erzeugt, r.summe_cent],
    array[(v_vor2 #>> '{forderungen,anzahl}')::integer, (v_vor2 #>> '{forderungen,summe_cent}')::integer],
    'auch für das nächste Jahr zum 01.01.');
end; $f$;

/**
 * Befund der Prüfung: Austritt eines Partners zum 31.12. Vorschau im Dezember
 * und Lauf am 01.01. vollziehen den Austritt beide zum Stichtag und rechnen
 * gleich: der Partner mit der Nachfolge.
 */
create or replace function tests.test_vorschau_gleich_lauf_paar_austritt()
returns setof text language plpgsql as $f$
declare v record; t record; v_a uuid; v_b uuid; v_ma uuid; v_mb uuid; v_vor jsonb; r record; v_j integer := tests.jahr();
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Anna', make_date(v_j - 1, 3, 1));
  v_b := tests.mitglied_ab('Bert', make_date(v_j - 1, 3, 1));
  v_ma := tests.mitgliedschaft(v_a);
  v_mb := tests.mitgliedschaft(v_b);
  perform tests.act_as(v.auth_id);
  perform public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform set_config('role', 'postgres', true);
  update public.mitgliedschaften set ende = make_date(v_j, 12, 31) where id = v_mb;

  perform tests.act_as(v.auth_id);
  v_vor := public.beitraege_vorschau(v_j + 1);
  perform set_config('role', 'postgres', true);
  return next ok(jsonb_path_exists(v_vor, '$.wechsel[*] ? (@.person_id == $p && @.grund == "gemeinschaft")',
                   jsonb_build_object('p', v_a)),
    'Die Vorschau nennt Annas Wechsel durch die aufgelöste Gemeinschaft');

  select * into r from tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.beitrag(v_a, v_j + 1), 19000, 'Der Lauf am 01.01. rechnet für Anna die Nachfolge');
  return next is(array[r.erzeugt, r.summe_cent],
    array[(v_vor #>> '{forderungen,anzahl}')::integer, (v_vor #>> '{forderungen,summe_cent}')::integer],
    'Vorschau und Lauf stimmen überein');
end; $f$;

/** Die Vorschau nennt die anstehenden Wechsel. */
create or replace function tests.test_vorschau_wechsel()
returns setof text language plpgsql as $f$
declare v record; v_erw uuid := tests.beitragsart(19000, '{"name": "Erwachsen"}'); v_jug uuid; v_p uuid; v_vor jsonb;
        v_j integer := tests.jahr();
begin
  v_jug := tests.beitragsart(9000, jsonb_build_object('name', 'Jugend', 'alter_hoechstens', 17, 'nachfolge_id', v_erw));
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_p := tests.mitglied_ab('Wird18', make_date(v_j - 3, 1, 1), make_date(v_j - 18, 6, 1));
  perform tests.zuordnen(v_p, v_jug);

  perform tests.act_as(v.auth_id);
  v_vor := public.beitraege_vorschau(v_j + 1);
  perform set_config('role', 'postgres', true);
  return next ok(jsonb_path_exists(v_vor,
      '$.wechsel[*] ? (@.person_id == $p && @.grund == "alter" && @.neue_art == "Erwachsen")', jsonb_build_object('p', v_p)),
    'Der Wechsel mit dem Alter steht in der Vorschau');
end; $f$;

-- ---------------------------------------------------------------------------
-- Sammeleintrag und Nachricht (aus alt/38_verwaltungsprotokoll.sql)
-- ---------------------------------------------------------------------------
create or replace function tests.test_lauf_sammeleintrag()
returns setof text language plpgsql as $f$
declare v record; v_art uuid := tests.beitragsart(1000); r record; v_p public.protokoll;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.zuordnen(v.person_id, v_art);
  perform tests.zuordnen(tests.mitglied_ab('Anna', private.heute() - 30), v_art);

  perform tests.act_as(v.auth_id);
  select * into r from public.beitraege_nachziehen_jetzt();
  perform set_config('role', 'postgres', true);

  return next ok(r.erzeugt >= 2, 'Der Lauf von Hand erzeugt Forderungen');
  -- Nur Einträge dieser Transaktion: Der Seed legt seit Paket 4 Forderungen an.
  return next is((select count(*)::integer from public.protokoll where tabelle = 'forderungen' and aktion <> 'ereignis'
                   and geaendert_am >= now()), 0,
    'Die einzelnen Forderungen stehen nicht im Protokoll');
  return next is((select count(*)::integer from public.protokoll where ereignis = 'beitragslauf'), 1,
    'sondern ein Sammeleintrag');
  select * into v_p from public.protokoll where ereignis = 'beitragslauf';
  return next is(array[(v_p.kennung ->> 'anzahl')::integer, (v_p.kennung ->> 'betrag_cent')::integer,
                       (v_p.kennung ->> 'jahr')::integer],
    array[r.erzeugt, r.summe_cent, tests.jahr()], 'mit Anzahl, Summe und Jahr');
  return next is(v_p.gehandelt_von, v.person_id, 'und wer ihn ausgelöst hat');
end; $f$;

/** Zwei Läufe für verschiedene Jahre in einer Transaktion: je ein Sammeleintrag. */
create or replace function tests.test_lauf_zwei_jahre_in_einer_transaktion()
returns setof text language plpgsql as $f$
declare v_art uuid := tests.beitragsart(1000); v_j integer := tests.jahr();
begin
  perform tests.zuordnen(tests.mitglied_ab('Anna', make_date(v_j - 1, 1, 1)), v_art);
  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next lives_ok(format('select tests.lauf(%L)', make_date(v_j + 2, 1, 1)), 'Der zweite Lauf scheitert nicht');
  return next is((select array_agg((kennung ->> 'jahr')::integer order by kennung ->> 'jahr')
                    from public.protokoll where ereignis = 'beitragslauf' and (kennung ->> 'jahr')::integer > v_j),
    array[v_j + 1, v_j + 2], 'Je Jahr ein Sammeleintrag');
end; $f$;

/** Der Lauf über pg_cron, ohne Anmeldung, schreibt den Sammeleintrag selbst. */
create or replace function tests.test_lauf_sammeleintrag_ohne_anmeldung()
returns setof text language plpgsql as $f$
declare v_art uuid := tests.beitragsart(1000); r record;
begin
  perform tests.zuordnen(tests.mitglied_ab('Anna', private.heute() - 30), v_art);
  select * into r from tests.lauf(private.heute());
  return next is((select count(*)::integer from public.protokoll where ereignis = 'beitragslauf'), 1,
    'Auch ohne Anmeldung ein Sammeleintrag');
  return next is((select (kennung ->> 'anzahl')::integer from public.protokoll where ereignis = 'beitragslauf'), r.erzeugt,
    'mit der Anzahl');
  select * into r from tests.lauf(private.heute());
  return next is((select count(*)::integer from public.protokoll where ereignis = 'beitragslauf'), 1,
    'Ein Lauf ohne neue Forderungen schreibt keinen');
end; $f$;

/** Am 01.01. einmal eine Nachricht an die Verwaltung. */
create or replace function tests.test_lauf_nachricht_am_01_01()
returns setof text language plpgsql as $f$
declare v record; v_jan date := make_date(tests.jahr() + 1, 1, 1);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.lauf(v_jan - 1);
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'beitragslauf' and empfaenger_id = v.person_id),
    0, 'Am 31.12. keine Nachricht');
  perform tests.lauf(v_jan);
  perform tests.lauf(v_jan);
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'beitragslauf' and empfaenger_id = v.person_id),
    1, 'Am 01.01. genau eine');
end; $f$;

/** Der Cron-Auftrag ist eingetragen. */
create or replace function tests.test_lauf_cron()
returns setof text language plpgsql as $f$
begin
  return next is((select command from cron.job where jobname = 'beitraege'), 'select private.beitraege_nachziehen()',
    'Der Lauf ist täglich eingeplant');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Beitragslaufs sind eingespielt');
select * from extensions.finish();
