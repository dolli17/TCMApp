-- ===========================================================================
-- Rückgaben, Läufe, Lesen, Ergänzungen (Spezifikation Paket 4, Abschnitte
-- 2.7, 3, 7, 8 und 9)
--
-- Pflichtpunkte aus Abschnitt 10:
--    1  Stand, die Zeilen zur_klaerung und ruecklaeufer und die jüngste
--       Rückgabe: test_stand_rueckgabe
--    3  Von Hand bei ruecklaeufer und zur_klaerung: test_von_hand_rueckgabe
--    4  Eine Zahlung aus einer Lastschrift lässt sich nicht zurücknehmen:
--       test_lastschrift_zahlung_nicht_zuruecknehmen
--    9  Erlöschen: test_mandat_erloeschen
--   16  Eingezogen nach fünf Bankarbeitstagen: test_eingezogen_nach_fuenf_tagen
--   17  Rückgabe: test_rueckgabe_folgen_eingezogen,
--       test_rueckgabe_folgen_eingereicht, test_rueckgabe_gebuehr_und_sperre,
--       test_rueckgabe_abgewiesen, test_klaerung_aufloesen,
--       test_rueckgabe_unveraenderlich
--   18  Rückläufer im nächsten Einzug: test_ruecklaeufer_naechster_einzug
--   19  Monatslauf: test_monatslauf, test_monatslauf_ohne_glaeubiger,
--       test_monatslauf_erinnerung, test_monatslauf_schritt_scheitert
--   21  Lesen: test_lesen_zahler_und_fremder, test_rueckgaben_lesen
--   22  Rechte: test_geld_rpcs_nur_volle_rechte, test_laeufe_nicht_fuer_clients,
--       test_anon_ruft_keine_geld_rpcs
--   23  Ergänzungen: test_onboarding_schritt_mandat,
--       test_konto_loeschen_hindernisse_geld, test_konto_loeschen_geld,
--       test_ich_mandat, test_beitraege_vorschau_ohne_mandat
--
-- Entscheidungen von Lucas zu PR #220: test_ruecklastschrift_grund_nicht_beim_mitglied (1),
-- test_forderung_betrag_fest (2), test_korrektur_bezahlt,
-- test_korrektur_im_einzug, test_korrektur_gemischt (4),
-- test_mandat_gesperrt_nicht_selbst_ersetzen (5),
-- test_minderjaehrig_ohne_zahler, test_ich_kind_ohne_zahler (6),
-- test_zuletzt_genutzt_erst_eingezogen (7); dazu aus der zweiten Prüfung
-- test_korrektur_zweimal und test_erloeschen_nicht_waehrend_einzug.
-- Befunde der Prüfer vor dem PR: test_posten_nur_einziehbar,
-- test_einreichen_prueft_mandat, test_geld_nicht_leeren,
-- test_aufgeloest_von_nur_mit_aufloesung, test_einziehen_je_lastschrift,
-- test_herausgenommen_nicht_in_klaerung.
--
-- Übernommen aus alt/14_ruecklaeufer.sql (Rücklastschrift mit Gebühr,
-- erneut einziehen, Sperre), alt/48_einzug_automatisch.sql (Monatslauf
-- legt einen Einzug an, kein zweiter, eingezogen nach Tagen, Erinnerung
-- ohne Mandat), alt/23_onboarding.sql (Schritt Mandat) und
-- alt/31 Teil B1 (Zahler sieht Lastschriften). Gestrichen: "Per
-- Überweisung anfordern" (entfällt seit 06.12.2026) und Mahnstufen (keine,
-- Abschnitt 13).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Eingereicht, Einzugstag p_tage zurück, alle Lastschriften eingezogen. */
create or replace function tests.eingezogen(p_einzug uuid, p_tage integer default 10)
returns void
language plpgsql as $f$
declare v_l uuid;
begin
  perform tests.einreichen(p_einzug);
  perform tests.zurueckdatieren(p_einzug, p_tage);
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'eingereicht' loop
    perform private.lastschrift_schalten(v_l, 'eingezogen');
  end loop;
end; $f$;

/** Eine Rückgabe, wie die Verwaltung sie erfasst (als postgres mit einer Person mit vollen Rechten). */
create or replace function tests.rueckgabe(p_lastschrift uuid, p_angaben jsonb)
returns uuid
language plpgsql as $f$
declare v record; v_id uuid;
begin
  select * into v from tests.person('Kassenwart', 'vorstand') limit 1;
  perform tests.act_as(v.auth_id);
  v_id := public.rueckgabe_erfassen(p_lastschrift, p_angaben);
  perform set_config('role', 'postgres', true);
  return v_id;
end; $f$;

-- ---------------------------------------------------------------------------
-- 7.3 Rückgabe (Pflichtpunkt 17)
-- ---------------------------------------------------------------------------

create or replace function tests.test_rueckgabe_folgen_eingezogen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v_e uuid; v_tag date; v_r uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  select * into c from tests.zahler('Cora', 3);
  select * into d from tests.zahler('Dora', 4);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  v_tag := (select einzugstag from public.einzuege where id = v_e);

  v_r := tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut", "grund": "Konto gedeckt?"}');
  return next is(private.forderung_stand(a.forderung_id), 'ruecklaeufer', 'erneut: Rückläufer');
  return next is((select array[betrag_cent::text, quelle::text, rueckgabe_id::text] from public.zahlungen
                   where forderung_id = a.forderung_id and betrag_cent < 0),
    array['-1000', 'rueckgabe', v_r::text], 'nach "eingezogen" mit Gegenzahlung');
  return next is((select text from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'lastschrift_zurueck'),
    format('Die Lastschrift über 10,00 Euro vom %s kam zurück. Wir ziehen den Betrag mit dem nächsten Einzug erneut ein. Bitte sorge für Deckung.',
           to_char(v_tag, 'DD.MM.YYYY')), 'Nachricht an den Zahler (erneut)');
  return next ok((select text not like '%gedeckt%' from public.benachrichtigungen where empfaenger_id = a.person_id
                   and art = 'lastschrift_zurueck'), 'ohne den Grund');

  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "bezahlt", "weg": "bar"}');
  return next is(private.forderung_stand(b.forderung_id), 'bezahlt', 'bezahlt: bezahlt');
  return next is((select array[weg::text, quelle::text] from public.zahlungen where forderung_id = b.forderung_id
                   order by angelegt_am desc limit 1), array['bar', 'hand'], 'mit dem gewählten Weg, Quelle hand');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = b.person_id and art = 'lastschrift_zurueck'),
    0, 'keine Nachricht');

  perform tests.rueckgabe(tests.lastschrift(v_e, c.person_id), '{"folge": "storniert", "grund": "Kulanz"}');
  return next is((select array[private.forderung_stand(id), storno_grund] from public.forderungen where id = c.forderung_id),
    array['storniert', 'Rücklastschrift'], 'storniert: Storno-Grund ohne den Freitext der Rückgabe (Entscheidung 1)');

  perform tests.rueckgabe(tests.lastschrift(v_e, d.person_id), '{"folge": "melden"}');
  return next is(private.forderung_stand(d.forderung_id), 'zur_klaerung', 'melden: zur Klärung');
  return next is((select text from public.benachrichtigungen where empfaenger_id = d.person_id and art = 'lastschrift_zurueck'),
    format('Die Lastschrift über 10,00 Euro vom %s kam zurück. Der Vorstand meldet sich bei dir.', to_char(v_tag, 'DD.MM.YYYY')),
    'Nachricht an den Zahler (melden)');
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand = 'zurueckgegeben'), 4,
    'alle vier zurückgegeben');
end; $f$;

create or replace function tests.test_rueckgabe_folgen_eingereicht()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);

  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  return next is((select count(*)::integer from public.zahlungen where forderung_id = a.forderung_id), 0,
    'vor "eingezogen": keine Gegenzahlung');
  return next is(private.forderung_stand(a.forderung_id), 'ruecklaeufer', 'Rückläufer');
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "bezahlt", "weg": "ueberweisung"}');
  return next is(private.forderung_stand(b.forderung_id), 'bezahlt', 'bezahlt vor "eingezogen"');
  return next is((select stand::text from public.einzuege where id = v_e), 'abgeschlossen', 'Der Einzug ist abgeschlossen');
end; $f$;

create or replace function tests.test_rueckgabe_gebuehr_und_sperre()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid; v_r uuid; r public.rueckgaben; v_heute text := to_char(private.heute(), 'DD.MM.YYYY');
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);

  v_r := tests.rueckgabe(tests.lastschrift(v_e, a.person_id),
    '{"folge": "erneut", "bankgebuehr_cent": 350, "gebuehr_weitergeben": true, "mandat_sperren": true, "grund": "MD06"}');
  select * into r from public.rueckgaben where id = v_r;
  return next is((select array[person_id::text, art::text, betrag_cent::text, bezeichnung, faellig_ab::text]
                   from public.forderungen where id = r.gebuehr_forderung_id),
    array[a.person_id::text, 'bankgebuehr', '350', 'Bankgebühr zur Rücklastschrift vom ' || v_heute, private.heute()::text],
    'Gebühr weitergeben: eine Forderung an den Zahler, sofort fällig');
  return next is((select array[stand::text, sperrgrund] from public.mandate where id = a.mandat_id),
    array['gesperrt', 'Rücklastschrift vom ' || v_heute], 'Mandat gesperrt mit Grund');
  return next ok(r.mandat_gesperrt, 'an der Rückgabe vermerkt');
  return next is(array[r.bankgebuehr_cent::text, r.grund], array['350', 'MD06'], 'Gebühr und Grund stehen an der Rückgabe');

  v_r := tests.rueckgabe(tests.lastschrift(v_e, b.person_id),
    '{"folge": "erneut", "bankgebuehr_cent": 0, "gebuehr_weitergeben": true}');
  return next is((select gebuehr_forderung_id from public.rueckgaben where id = v_r), null, 'Ohne Gebühr keine Forderung');
  return next is((select stand::text from public.mandate where id = b.mandat_id), 'aktiv', 'Ohne Haken bleibt das Mandat aktiv');
end; $f$;

create or replace function tests.test_rueckgabe_abgewiesen()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_l uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{"folge": "erneut"}') $$, v_l), '23514',
    'Zurückgeben lässt sich nur eine eingereichte oder eingezogene Lastschrift.', 'Eine geplante nicht');
  perform set_config('role', 'postgres', true);
  perform tests.einreichen(v_e);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{}') $$, v_l), '22023',
    'Bitte die Folge der Rückgabe wählen.', 'Folge Pflicht');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{"folge": "bezahlt"}') $$, v_l), '22023',
    'Bei der Folge „bezahlt“ bitte den Weg angeben: Überweisung oder bar.', 'bezahlt braucht den Weg');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, %L) $$, v_l,
                               jsonb_build_object('folge', 'erneut', 'datum', private.heute() + 1)), '22023',
    'Das Datum der Rückgabe darf nicht in der Zukunft liegen.', 'Nicht in der Zukunft');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, %L) $$, v_l,
                               jsonb_build_object('folge', 'erneut', 'datum', private.heute() - 1)), '22023', null,
    'Nicht vor dem Einreichen');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{"folge": "erneut", "bankgebuehr_cent": -1}') $$, v_l),
    '22023', 'Die Bankgebühr darf nicht negativ sein.', 'Gebühr nicht negativ');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{"folge": "erneut", "x": 1}') $$, v_l),
    '22023', 'Unbekannte Angabe: x.', 'Unbekannte Angabe');
  perform public.rueckgabe_erfassen(v_l, '{"folge": "erneut"}');
  return next throws_ok(format($$ select public.rueckgabe_erfassen(%L, '{"folge": "erneut"}') $$, v_l), '23514',
    'Zurückgeben lässt sich nur eine eingereichte oder eingezogene Lastschrift.', 'Eine zweite Rückgabe derselben Lastschrift scheitert');
  perform set_config('role', 'postgres', true);
  return next throws_ok(format($$ insert into public.rueckgaben (lastschrift_id, datum, folge) values (%L, current_date, 'erneut') $$, v_l),
    '23505', null, 'auch an der RPC vorbei');
end; $f$;

create or replace function tests.test_klaerung_aufloesen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; c record; v_e uuid; v_ra uuid; v_rb uuid; v_rc uuid; r public.rueckgaben;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  select * into c from tests.zahler('Cora', 3);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  v_ra := tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "melden"}');
  v_rb := tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "melden"}');
  v_rc := tests.rueckgabe(tests.lastschrift(v_e, c.person_id), '{"folge": "erneut"}');

  perform tests.act_as(v.auth_id);
  return next is(jsonb_array_length(public.klaerungen()), 2, 'klaerungen() zeigt die beiden offenen');
  return next throws_ok(format($$ select public.rueckgabe_aufloesen(%L, 'bezahlt') $$, v_ra), '22023',
    'Bei der Folge „bezahlt“ bitte den Weg angeben: Überweisung oder bar.', 'bezahlt braucht den Weg');
  return next throws_ok(format($$ select public.rueckgabe_aufloesen(%L, 'melden') $$, v_ra), '22023', null, 'Nicht mit melden');
  return next throws_ok(format($$ select public.rueckgabe_aufloesen(%L, 'erneut') $$, v_rc), '23514',
    'Auflösen lässt sich nur eine Rückgabe mit der Folge „melden“.', 'Nur eine Klärung');
  perform public.rueckgabe_aufloesen(v_ra, 'bezahlt', 'ueberweisung');
  return next throws_ok(format($$ select public.rueckgabe_aufloesen(%L, 'erneut') $$, v_ra), '23514',
    'Diese Rückgabe ist schon aufgelöst.', 'Einmalig');
  perform public.rueckgabe_aufloesen(v_rb, 'erneut');
  return next is(jsonb_array_length(public.klaerungen()), 0, 'keine offene Klärung mehr');
  perform set_config('role', 'postgres', true);

  select * into r from public.rueckgaben where id = v_ra;
  return next is(array[r.aufloesung::text, r.aufgeloest_von::text], array['bezahlt', v.person_id::text],
    'Die Auflösung steht an der Rückgabe');
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'bezahlt: die Forderung ist bezahlt');
  return next is(private.forderung_stand(b.forderung_id), 'ruecklaeufer', 'erneut: die Forderung ist ein Rückläufer');
end; $f$;

create or replace function tests.test_rueckgabe_unveraenderlich()
returns setof text language plpgsql as $f$
declare a record; v_e uuid; v_r uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  v_r := tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "melden"}');

  return next throws_ok(format($$ update public.rueckgaben set grund = 'anders' where id = %L $$, v_r), '23514',
    'Eine Rückgabe wird nicht geändert. Nur eine Klärung wird einmal aufgelöst.', 'Ändern scheitert');
  return next throws_ok(format($$ update public.rueckgaben set folge = 'erneut' where id = %L $$, v_r), '23514', null,
    'auch die Folge');
  return next throws_ok(format($$ delete from public.rueckgaben where id = %L $$, v_r), '23514',
    'Eine Rückgabe wird nie gelöscht.', 'Löschen scheitert');
  return next throws_ok($$ truncate public.rueckgaben cascade $$, '23514', null, 'Leeren scheitert');
  update public.rueckgaben set aufloesung = 'erneut', aufgeloest_am = now() where id = v_r;
  return next throws_ok(format($$ update public.rueckgaben set aufloesung = 'storniert' where id = %L $$, v_r), '23514', null,
    'Die Auflösung wird nur einmal gesetzt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Stand und von Hand (Pflichtpunkte 1, 3 und 4)
-- ---------------------------------------------------------------------------

create or replace function tests.test_stand_rueckgabe()
returns setof text language plpgsql as $f$
declare a record; v_e1 uuid; v_e2 uuid; v_r uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  v_e1 := tests.einzug();
  perform tests.einreichen(v_e1);
  v_r := tests.rueckgabe(tests.lastschrift(v_e1, a.person_id), '{"folge": "erneut"}');
  return next is(private.forderung_stand(a.forderung_id), 'ruecklaeufer', 'Folge erneut: ruecklaeufer');
  return next ok(private.forderung_einziehbar(a.forderung_id), 'einziehbar');

  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));
  return next is(private.forderung_stand(a.forderung_id), 'angekuendigt', 'Im nächsten Einzug: angekuendigt geht vor ruecklaeufer');
  perform tests.einreichen(v_e2);
  -- Die jüngste Rückgabe zählt.
  perform tests.rueckgabe(tests.lastschrift(v_e2, a.person_id), '{"folge": "melden"}');
  return next is(private.forderung_stand(a.forderung_id), 'zur_klaerung', 'Die jüngste Rückgabe zählt: melden, zur_klaerung');
  return next ok(not private.forderung_einziehbar(a.forderung_id), 'nicht einziehbar');
  update public.rueckgaben set aufloesung = 'erneut', aufgeloest_am = now()
   where lastschrift_id = (select x.lastschrift_id from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
                            where x.forderung_id = a.forderung_id and l.einzug_id = v_e2);
  return next is(private.forderung_stand(a.forderung_id), 'ruecklaeufer', 'melden, aufgelöst mit erneut: ruecklaeufer');
end; $f$;

create or replace function tests.test_von_hand_rueckgabe()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_r uuid; v_f2 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  v_f2 := tests.forderung(b.person_id, 2000);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  v_r := tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "melden"}');

  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(a.forderung_id, 'ueberweisung');
  perform public.zahlung_erfassen(b.forderung_id, 'bar');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'ruecklaeufer: Zahlung von Hand erlaubt');
  return next is(private.forderung_stand(b.forderung_id), 'bezahlt', 'zur_klaerung: Zahlung von Hand erlaubt');
  return next is((select aufloesung from public.rueckgaben where id = v_r), null,
    'Die Rückgabe bleibt offen, solange eine Forderung der Lastschrift in Klärung ist');

  perform tests.act_as(v.auth_id);
  perform public.forderung_stornieren(v_f2, 'Doppelt');
  perform set_config('role', 'postgres', true);
  return next is((select array[aufloesung::text, (aufgeloest_von = v.person_id)::text] from public.rueckgaben where id = v_r),
    array['storniert', 'true'], 'Die letzte löst die Klärung auf, mit dem Stand der letzten');
end; $f$;

create or replace function tests.test_lastschrift_zahlung_nicht_zuruecknehmen()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Irrtum') $$, a.forderung_id), '23514',
    'Eine Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.', 'Eine Lastschrift nimmt nur die Rückgabe zurück');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'Die Forderung bleibt bezahlt');
end; $f$;

-- ---------------------------------------------------------------------------
-- 7.2 Täglicher Lauf (Pflichtpunkte 9 und 16)
-- ---------------------------------------------------------------------------

create or replace function tests.test_eingezogen_nach_fuenf_tagen()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid; v_tag date;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2, 2500);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);

  -- Vor dem Einzugstag nichts.
  perform private.geld_taeglich(private.heute());
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand = 'eingereicht'), 2,
    'Vor dem Einzugstag bleibt alles eingereicht');

  -- Einzugstag gestern: noch keine fünf Bankarbeitstage.
  v_tag := private.heute() - 1;
  update public.einzuege set einzugstag = v_tag, eingereicht_am = v_tag - 3 where id = v_e;
  perform private.geld_taeglich(private.heute());
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand = 'eingereicht'), 2,
    'Vor fünf Bankarbeitstagen nicht');

  -- Genau am fünften Bankarbeitstag.
  v_tag := private.heute() - 30;
  update public.einzuege set einzugstag = v_tag, eingereicht_am = v_tag - 3 where id = v_e;
  perform private.geld_taeglich(private.bankarbeitstage_nach(v_tag, 5) - 1);
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand = 'eingereicht'), 2,
    'Am Tag vor dem fünften Bankarbeitstag noch nicht');
  perform private.geld_taeglich(private.bankarbeitstage_nach(v_tag, 5));
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand = 'eingezogen'), 2,
    'Am fünften Bankarbeitstag eingezogen');
  return next is((select array_agg(betrag_cent order by betrag_cent) from public.zahlungen
                   where forderung_id in (a.forderung_id, b.forderung_id)), array[1000, 2500], 'Eine Zahlung je Forderung');
  return next is((select array[stand::text, (abgeschlossen_am is not null)::text] from public.einzuege where id = v_e),
    array['abgeschlossen', 'true'], 'Der Einzug ist abgeschlossen');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'lastschriften' and ereignis = 'lastschriften_eingezogen'),
    'Ein Sammeleintrag im Protokoll');
end; $f$;

create or replace function tests.test_mandat_erloeschen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_ma uuid; v_mb uuid; v_mc uuid; v_iban text := tests.iban(77);
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into c from tests.person('Cora', null, true, false) limit 1;
  v_ma := tests.mandat(a.person_id, 1, (private.heute() - interval '37 months')::date);
  v_mb := tests.mandat(b.person_id, 2, (private.heute() - interval '40 months')::date);
  update public.mandate set zuletzt_genutzt_am = (private.heute() - interval '20 months')::date where id = v_mb;
  v_mc := tests.mandat(c.person_id, 3, (private.heute() - interval '36 months')::date);

  perform private.geld_taeglich(private.heute());
  return next is((select array[stand::text, beendet_am::text] from public.mandate where id = v_ma),
    array['erloschen', private.heute()::text], 'Nach 36 Monaten ohne Nutzung erloschen');
  return next is((select stand::text from public.mandate where id = v_mb), 'aktiv', 'Eine Nutzung dazwischen verschiebt die Frist');
  return next is((select stand::text from public.mandate where id = v_mc), 'erloschen', 'Genau 36 Monate: erloschen');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'mandat_erloschen'),
    'Wer ein Mandat braucht, erfährt es');
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id = c.person_id and art = 'mandat_erloschen'),
    'wer keins braucht, nicht');

  perform tests.glaeubiger();
  perform tests.act_as(a.auth_id);
  return next lives_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban), 'Danach lässt sich ein neues erteilen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Rückläufer und Monatslauf (Pflichtpunkte 18 und 19)
-- ---------------------------------------------------------------------------

create or replace function tests.test_ruecklaeufer_naechster_einzug()
returns setof text language plpgsql as $f$
declare a record; v_e uuid; v_e2 uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'lastschrift_zurueck'
                           and text like '%mit dem nächsten Einzug erneut ein%'), 'Der Zahler bekommt die Nachricht aus 7.3');

  v_e2 := tests.einzug();
  return next is((select array_agg(x.forderung_id) from public.lastschrift_posten x
                   join public.lastschriften l on l.id = x.lastschrift_id where l.einzug_id = v_e2),
    array[a.forderung_id], 'Der Rückläufer geht in den nächsten Einzug');
  perform tests.eingezogen(v_e2);
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'und ist danach bezahlt');
  return next is((select sum(betrag_cent)::integer from public.zahlungen where forderung_id = a.forderung_id), 1000,
    'Zahlung, Gegenzahlung, Zahlung');
end; $f$;

create or replace function tests.test_monatslauf()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_tag date;
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_tag := greatest(private.einzugstag_im_monat(private.heute()), private.fruehester_einzugstag());

  perform private.monatslauf(private.heute());
  select id into v_e from public.einzuege where automatisch and stand <> 'abgebrochen';
  return next is((select array[einzugstag::text, stand::text] from public.einzuege where id = v_e),
    array[v_tag::text, 'entwurf'], 'Der Monatslauf legt einen automatischen Einzug an');
  return next ok(exists (select 1 from public.lastschriften where einzug_id = v_e and zahler_id = a.person_id), 'mit Annas Lastschrift');
  return next is((select angelegt_von from public.einzuege where id = v_e), null, 'angelegt_von leer beim Lauf');

  perform tests.forderung(a.person_id, 2000);
  perform tests.act_as(v.auth_id);
  perform public.monatslauf_jetzt();
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.einzuege where automatisch and stand <> 'abgebrochen'), 1,
    'Ein zweiter Lauf im selben Monat legt keinen weiteren an');

  update public.einstellungen set wert = 'false' where schluessel = 'einzug.automatisch';
  update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now() where id = v_e;
  perform private.monatslauf(private.heute());
  return next is((select count(*)::integer from public.einzuege where automatisch and stand <> 'abgebrochen'), 0,
    'Ist einzug.automatisch aus, entsteht keiner');
end; $f$;

create or replace function tests.test_monatslauf_ohne_glaeubiger()
returns setof text language plpgsql as $f$
declare v record; a record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  update public.einstellungen set wert = '""' where schluessel = 'sepa.glaeubiger_id';

  perform private.monatslauf(private.heute());
  return next is((select count(*)::integer from public.einzuege where automatisch), 0, 'Ohne Gläubigerdaten kein Einzug');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'glaeubiger_fehlen'),
    'dafür eine Nachricht an die Verwaltung');
end; $f$;

create or replace function tests.test_monatslauf_erinnerung()
returns setof text language plpgsql as $f$
declare e record; k record; g record; v_text text;
begin
  perform tests.glaeubiger();
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  perform private.forderung_anlegen(k.person_id, tests.mitgliedschaft(k.person_id), 'beitrag', 4050, 'Beitrag', '2027', private.heute());
  select * into g from tests.zahler('Gesperrt', 3);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), sperrgrund = 'x' where id = g.mandat_id;

  perform private.monatslauf(private.heute());
  select text into v_text from public.benachrichtigungen where empfaenger_id = e.person_id and art = 'mandat_fehlt';
  return next is(v_text, 'Für 40,50 Euro fehlt uns dein SEPA-Mandat. Bitte hinterlege es in deinem Konto.',
    'Die Erinnerung geht an den Zahler');
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id = k.person_id and art = 'mandat_fehlt'),
    'nicht an das Kind');
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id = g.person_id and art = 'mandat_fehlt'),
    'Bei gesperrtem Mandat geht nichts raus');

  perform private.monatslauf(private.heute());
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = e.person_id and art = 'mandat_fehlt'), 1,
    'Ein zweiter Lauf im Monat erinnert nicht noch einmal');
end; $f$;

create or replace function tests.test_monatslauf_schritt_scheitert()
returns setof text language plpgsql as $f$
declare v record; a record;
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  -- Nur in dieser Transaktion: Der erste Schritt scheitert.
  create or replace function private.monatslauf_vorab(p_stichtag date)
  returns void language plpgsql security definer set search_path = '' as $b$
  begin
    raise exception 'Getränkemonat kaputt';
  end; $b$;

  perform private.monatslauf(private.heute());
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'lauf_gescheitert'
                           and text like '%Vorab%Getränkemonat kaputt%'), 'Die Verwaltung erfährt, welcher Schritt scheiterte');
  return next is((select count(*)::integer from public.einzuege where automatisch), 1, 'Die übrigen Schritte laufen');
end; $f$;

-- ---------------------------------------------------------------------------
-- 8. Lesen (Pflichtpunkt 21)
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesen_zahler_und_fremder()
returns setof text language plpgsql as $f$
declare z record; x record; f record; v_fx uuid; v_e uuid; v_r jsonb; v_l jsonb;
begin
  -- Zahler ohne Vertretung für eine erwachsene Person.
  select * into z from tests.person('Zahler', null, true, false) limit 1;
  select * into x from tests.person('Xaver') limit 1;
  select * into f from tests.person('Fremd') limit 1;
  update public.mitgliedschaften set zahler_id = z.person_id where person_id = x.person_id;
  perform tests.mandat(z.person_id, 1, private.heute() - 30);
  v_fx := private.forderung_anlegen(x.person_id, tests.mitgliedschaft(x.person_id), 'beitrag', 19000, 'Beitrag 2027', '2027', private.heute());
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, z.person_id), '{"folge": "erneut", "grund": "Geheimer Grund", "bankgebuehr_cent": 300}');

  perform tests.act_as(z.auth_id);
  v_r := public.meine_forderungen();
  v_l := public.meine_lastschriften();
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(e ->> 'id') from jsonb_array_elements(v_r) e), array[v_fx::text],
    'Der Zahler sieht die Forderung, die er zahlt');
  return next is(v_r -> 0 ->> 'stand', 'ruecklaeufer', 'mit Stand');
  return next is(v_r -> 0 ->> 'person', (select vorname from public.personen where id = x.person_id), 'und Person');
  return next is(jsonb_array_length(v_l), 1, 'und seine Lastschrift');
  return next is(v_l -> 0 -> 'posten' -> 0 ->> 'bezeichnung', 'Beitrag 2027', 'mit Posten');
  return next ok(v_l -> 0 ->> 'rueckgabe_datum' is not null, 'und dem Datum der Rückgabe');
  return next ok(v_l::text not like '%Geheimer%' and v_l::text not like '%bankgebuehr%', 'ohne Grund und Gebühr der Rückgabe');

  perform tests.act_as(x.auth_id);
  v_r := public.meine_forderungen();
  v_l := public.meine_lastschriften();
  perform set_config('role', 'postgres', true);
  return next is(v_r -> 0 ->> 'zahlt', private.person_name(z.person_id), 'Die Person sieht, wer zahlt');
  return next is(jsonb_array_length(v_l), 0, 'aber keine Lastschrift, die sie nicht zahlt');

  perform tests.act_as(f.auth_id);
  return next is(public.meine_forderungen(), '[]'::jsonb, 'Ein Fremder sieht keine Forderungen');
  return next is(public.meine_lastschriften(), '[]'::jsonb, 'und keine Lastschriften');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, x.person_id::text);
  return next throws_ok($$ select public.meine_forderungen() $$, '42501', null, 'auch nicht mit dem Kopf');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckgaben_lesen()
returns setof text language plpgsql as $f$
declare a record; v_e uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.rueckgaben), 0, 'Ein Mitglied liest keine Rückgabe direkt');
  return next throws_ok($$ delete from public.rueckgaben $$, '42501', null, 'und schreibt nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_lesen_verwaltung()
returns setof text language plpgsql as $f$
declare v record; a record; o record; v_e uuid; v_r uuid; d jsonb; v_name text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  select * into o from tests.person('Ohne') limit 1;
  perform tests.forderung(o.person_id, 1500, private.heute() - 3);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  v_r := tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "melden", "grund": "MS03"}');
  v_name := private.person_name(a.person_id);

  perform tests.act_as(v.auth_id);
  d := public.forderungen_uebersicht(jsonb_build_object('person_id', a.person_id));
  return next is(array[d -> 0 ->> 'stand', d -> 0 ->> 'hat_mandat', d -> 0 ->> 'zahler'],
    array['zur_klaerung', 'true', v_name], 'Übersicht mit Stand, Zahler und hat_mandat');
  return next is(jsonb_array_length(public.forderungen_uebersicht('{"stand": "zur_klaerung", "grenze": 1}')), 1,
    'Filter nach Stand und Grenze');
  return next throws_ok($$ select public.forderungen_uebersicht('{"x": 1}') $$, '22023', 'Unbekannter Filter: x.', 'Unbekannter Filter');

  d := public.person_finanzen(a.person_id);
  return next is(d -> 'bankverbindungen' -> 0 ->> 'iban_ende', '0001', 'Finanzen: Bankverbindung mit iban_ende');
  return next ok(d::text not like '%DE17%' and not (d -> 'bankverbindungen' -> 0 ? 'iban_verschluesselt'), 'ohne IBAN');
  return next is(d -> 'mandate' -> 0 ->> 'stand', 'aktiv', 'mit Mandat');

  d := public.forderung_akte(a.forderung_id);
  -- In einer Transaktion haben Forderung, Lastschrift und Rückgabe dieselbe
  -- Zeit; geprüft wird, dass alles darin steht und die Anlage zuerst.
  return next is((select array_agg(e ->> 'art' order by e ->> 'art') from jsonb_array_elements(d -> 'verlauf') e),
    array['angelegt', 'lastschrift', 'rueckgabe', 'zahlung', 'zahlung'], 'Akte mit Zahlungen, Lastschrift und Rückgabe');
  return next is(d -> 'verlauf' -> 0 ->> 'art', 'angelegt', 'in zeitlicher Folge, die Anlage zuerst');

  d := public.einzuege_uebersicht();
  return next is((select (e ->> 'rueckgaben')::integer from jsonb_array_elements(d) e where e ->> 'id' = v_e::text), 1,
    'Einzüge mit der Zahl der Rückgaben');
  d := public.einzug(v_e);
  return next is(d -> 'lastschriften' -> 0 -> 'rueckgabe' ->> 'folge', 'melden', 'Einzug mit Lastschriften und Rückgabe');

  d := public.ohne_mandat();
  return next is((select e ->> 'mandat' from jsonb_array_elements(d) e where e ->> 'zahler_id' = o.person_id::text), 'keins',
    'ohne_mandat: der Zahler ohne Mandat');
  return next is((select (e ->> 'summe_cent')::integer from jsonb_array_elements(d) e where e ->> 'zahler_id' = o.person_id::text), 1500,
    'mit Summe');
  d := public.klaerungen();
  return next is(d -> 0 ->> 'grund', 'MS03', 'klaerungen mit Grund');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechte (Pflichtpunkt 22)
-- ---------------------------------------------------------------------------

create or replace function tests.test_geld_rpcs_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare m record; p record; v_aufruf text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;

  foreach v_aufruf in array array[
    $$ select public.monatslauf_jetzt() $$,
    $$ select public.forderungen_uebersicht() $$,
    format($$ select public.person_finanzen(%L) $$, m.person_id),
    $$ select public.forderung_akte(gen_random_uuid()) $$,
    $$ select public.einzuege_uebersicht() $$,
    $$ select public.einzug(gen_random_uuid()) $$,
    $$ select public.ohne_mandat() $$,
    $$ select public.klaerungen() $$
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

create or replace function tests.test_laeufe_nicht_fuer_clients()
returns setof text language plpgsql as $f$
declare v_f text;
begin
  foreach v_f in array array['private.monatslauf(date)', 'private.geld_taeglich(date)', 'private.einzug_anlegen(date, public.forderungsart[], boolean, text)',
                             'private.lastschrift_schalten(uuid, public.lastschriftstand)', 'private.monatslauf_vorab(date)'] loop
    return next ok(not has_function_privilege('authenticated', v_f, 'execute')
                   and not has_function_privilege('anon', v_f, 'execute'), 'Für Clients nicht ausführbar: ' || v_f);
  end loop;
  return next is((select array_agg(jobname order by jobname) from cron.job where jobname in ('monatslauf', 'geld-taeglich')),
    array['geld-taeglich', 'monatslauf'], 'Beide Läufe stehen in pg_cron');
  return next is((select schedule from cron.job where jobname = 'monatslauf'), '0 4 1 * *', 'Monatslauf am 1. um 04:00 UTC');
  return next is((select schedule from cron.job where jobname = 'geld-taeglich'), '30 4 * * *', 'täglich um 04:30 UTC');
end; $f$;

create or replace function tests.test_anon_ruft_keine_geld_rpcs()
returns setof text language plpgsql as $f$
declare v_liste text;
begin
  select string_agg(p.proname, ', ' order by p.proname) into v_liste
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('anon', p.oid, 'execute')
    and p.proname = any (array[
      'mandat_vorschau', 'mandat_erteilen', 'mein_mandat', 'zahlen_beenden', 'mandat_erfassen', 'mandat_widerrufen',
      'mandat_sperren', 'mandat_entsperren', 'zahler_setzen', 'forderung_anlegen', 'zahlung_erfassen', 'forderung_erlassen',
      'forderung_stornieren', 'zahlungen_erfassen', 'forderungen_erlassen', 'zahlung_zuruecknehmen', 'naechster_einzugstag',
      'einzug_vorschau', 'einzug_vorbereiten', 'lastschrift_verwerfen', 'einzug_datei_daten', 'einzug_datei_vermerken',
      'einzug_datei_verwerfen', 'einzug_eingereicht', 'einzug_abbrechen', 'einzug_abgelehnt', 'rueckgabe_erfassen',
      'rueckgabe_aufloesen', 'monatslauf_jetzt', 'meine_forderungen', 'meine_lastschriften', 'forderungen_uebersicht',
      'person_finanzen', 'forderung_akte', 'einzuege_uebersicht', 'einzug', 'ohne_mandat', 'klaerungen']);
  return next is(v_liste, null, 'anon ruft keine der neuen RPCs');

  perform tests.act_as_anon();
  return next throws_ok($$ select public.meine_forderungen() $$, '42501', null, 'anon: meine_forderungen');
  return next throws_ok($$ select public.meine_lastschriften() $$, '42501', null, 'anon: meine_lastschriften');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 9. Ergänzungen (Pflichtpunkt 23)
-- ---------------------------------------------------------------------------

create or replace function tests.test_onboarding_schritt_mandat()
returns setof text language plpgsql as $f$
declare e record; k record; v jsonb;
begin
  perform tests.glaeubiger();
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;

  return next is((select pflicht from private.onboarding_schritte(e.person_id) where schluessel = 'mandat'), true,
    'Für den Zahler ist das Mandat Pflicht');
  return next is((select pflicht from private.onboarding_schritte(k.person_id) where schluessel = 'mandat'), false,
    'für das Kind nicht');
  perform tests.mandat(e.person_id, 1);
  return next is((select erledigt from private.onboarding_schritte(e.person_id) where schluessel = 'mandat'), true,
    'Mit aktivem Mandat erledigt');

  perform tests.act_as(e.auth_id);
  v := public.mein_onboarding();
  perform set_config('role', 'postgres', true);
  return next is(v -> 'mandat_vorschau' ->> 'glaeubiger_id', 'DE13ZZZ00000012345', 'mein_onboarding liefert mandat_vorschau');
end; $f$;

create or replace function tests.test_konto_loeschen_hindernisse_geld()
returns setof text language plpgsql as $f$
declare a record; e record; k record; v_f uuid;
begin
  select * into a from tests.person('Ohne Mitgliedschaft', null, true, false) limit 1;
  v_f := tests.forderung(a.person_id);
  return next is(private.konto_loeschen_hindernisse(a.person_id), array['Es sind noch Forderungen offen.'],
    'Eine offene Forderung hindert');
  perform tests.bezahlen(v_f);
  return next is(private.konto_loeschen_hindernisse(a.person_id), '{}'::text[], 'bezahlt nicht mehr');

  select * into e from tests.person('Zahler', null, true, false) limit 1;
  select * into k from tests.person('Erwachsen') limit 1;
  update public.mitgliedschaften set zahler_id = e.person_id where person_id = k.person_id;
  perform private.forderung_anlegen(k.person_id, tests.mitgliedschaft(k.person_id), 'beitrag', 1000, 'Beitrag', '2027', private.heute());
  return next is(private.konto_loeschen_hindernisse(e.person_id),
    array['Du zahlst noch für jemanden.', 'Es sind noch Forderungen offen.'], 'Zahlerschaft und Forderungen, die er zahlt, hindern');
end; $f$;

create or replace function tests.test_konto_loeschen_geld()
returns setof text language plpgsql as $f$
declare a record; v_e uuid; v_nachname text; b public.bankverbindungen; m public.mandate;
begin
  select * into a from tests.person('Loeschbar', null, true, false) limit 1;
  perform tests.mandat(a.person_id, 1, private.heute() - 30);
  perform tests.forderung(a.person_id);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  v_nachname := (select nachname from public.personen where id = a.person_id);

  perform tests.act_as(a.auth_id);
  perform public.konto_loeschen(v_nachname);
  perform set_config('role', 'postgres', true);

  select * into b from public.bankverbindungen where person_id = a.person_id;
  select * into m from public.mandate where person_id = a.person_id;
  return next ok(num_nonnulls(b.iban_verschluesselt, b.iban_fingerabdruck, b.iban_ende, b.inhaber, b.bank_name) = 0 and not b.aktiv,
    'Nach dem Löschen ist die IBAN weg');
  return next is(array[m.stand::text, m.mandatstext, m.inhaber_bestaetigt], array['widerrufen', null, null],
    'Das Mandat ist widerrufen, ohne Text und Inhaber');
  return next is((select count(*)::integer from public.forderungen where person_id = a.person_id), 1, 'Die Forderung steht noch');
  return next is((select count(*)::integer from public.zahlungen z join public.forderungen f on f.id = z.forderung_id
                   where f.person_id = a.person_id), 1, 'die Zahlung auch');
  return next is((select count(*)::integer from public.lastschriften where zahler_id = a.person_id), 1, 'und die Lastschrift');
  return next is((select referenz from public.mandate where person_id = a.person_id), m.referenz, 'Die Referenz bleibt als Beleg');
end; $f$;

create or replace function tests.test_ich_mandat()
returns setof text language plpgsql as $f$
declare a record; v jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.act_as(a.auth_id);
  v := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(array[v ->> 'braucht_mandat', v ->> 'hat_mandat'], array['true', 'false'], 'ich(): braucht ein Mandat, hat keins');

  perform tests.mandat(a.person_id, 1);
  perform tests.act_as(a.auth_id);
  v := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(v ->> 'hat_mandat', 'true', 'mit Mandat');
end; $f$;

create or replace function tests.test_beitraege_vorschau_ohne_mandat()
returns setof text language plpgsql as $f$
declare v record; o record; m record; v_vor jsonb; v_jahr integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into o from tests.person('Ohne') limit 1;
  select * into m from tests.person('Mit') limit 1;
  perform tests.mandat(m.person_id, 1);
  perform tests.zuordnen(o.person_id, tests.beitragsart(19000));
  perform tests.zuordnen(m.person_id, tests.beitragsart(19000));

  perform tests.act_as(v.auth_id);
  v_vor := public.beitraege_vorschau(v_jahr);
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from jsonb_array_elements(v_vor -> 'ohne_mandat') e
                          where e ->> 'zahler_id' = o.person_id::text and (e ->> 'summe_cent')::integer > 0),
    'ohne_mandat nennt den Zahler ohne Mandat mit Summe');
  return next ok(not exists (select 1 from jsonb_array_elements(v_vor -> 'ohne_mandat') e where e ->> 'zahler_id' = m.person_id::text),
    'nicht den mit Mandat');
  return next is((select count(*)::integer from public.forderungen where person_id in (o.person_id, m.person_id)), 0,
    'Die Vorschau legt nichts an');
end; $f$;

create or replace function tests.test_pflichtmail_arten()
returns setof text language plpgsql as $f$
begin
  return next is(private.pflichtmail_arten(), array['lastschrift_angekuendigt'], 'Pflicht-Art der Mail: die Vorabankündigung');
end; $f$;

-- ---------------------------------------------------------------------------
-- Befunde des migrations-pruefer (vor dem PR)
-- ---------------------------------------------------------------------------

/** S1: Ein Posten entsteht nur für eine einziehbare Forderung (Wettlauf mit einer Zahlung von Hand). */
create or replace function tests.test_posten_nur_einziehbar()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_e uuid; v_l uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  select * into c from tests.zahler('Cora', 3);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);
  -- Bert bezahlt, Cora storniert, nachdem der Lauf sie ausgewählt hätte.
  perform tests.bezahlen(b.forderung_id);
  update public.forderungen set storniert_am = now(), storno_grund = 'Test' where id = c.forderung_id;

  return next throws_ok(format($$ insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent)
                                  values (%L, %L, 1000) $$, v_l, b.forderung_id), '23514',
    'Diese Forderung lässt sich nicht mehr einziehen.', 'Kein Posten für eine bezahlte Forderung');
  return next throws_ok(format($$ insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent)
                                  values (%L, %L, 1000) $$, v_l, c.forderung_id), '23514',
    'Diese Forderung lässt sich nicht mehr einziehen.', 'und keiner für eine stornierte');
end; $f$;

/** S4: Einreichen prüft das Mandat wie die Bankdatei. */
create or replace function tests.test_einreichen_prueft_mandat()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_name text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/x.xml' where id = v_e;
  perform private.mandat_sperren(a.mandat_id, 'Rücklastschrift', false);
  v_name := private.person_name(a.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_eingereicht(%L) $$, v_e), '23514',
    format('Das Mandat von %s ist nicht mehr gültig. Bitte die Lastschrift verwerfen.', v_name),
    'Mit gesperrtem Mandat lässt sich nicht einreichen');
  perform set_config('role', 'postgres', true);
  return next is((select stand::text from public.einzuege where id = v_e), 'datei_erzeugt', 'Der Einzug bleibt, wo er war');
end; $f$;

/** H2: Die Tabellen des Pakets lassen sich nicht leeren. */
create or replace function tests.test_geld_nicht_leeren()
returns setof text language plpgsql as $f$
declare v_t text;
begin
  foreach v_t in array array['lastschrift_posten', 'lastschriften', 'einzuege', 'mandate', 'bankverbindungen'] loop
    return next throws_ok(format('truncate public.%I cascade', v_t), '23514', null, 'Leeren scheitert: ' || v_t);
  end loop;
end; $f$;

/** H3: aufgeloest_von nur mit einer Auflösung. */
create or replace function tests.test_aufgeloest_von_nur_mit_aufloesung()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_r uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  v_r := tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  return next throws_ok(format($$ update public.rueckgaben set aufgeloest_von = %L where id = %L $$, v.person_id, v_r),
    '23514', null, 'aufgeloest_von ohne Auflösung scheitert');
end; $f$;

/** H4: Eine fehlerhafte Lastschrift hält die anderen nicht auf. */
create or replace function tests.test_einziehen_je_lastschrift()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_tag date;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  v_tag := private.heute() - 30;
  update public.einzuege set einzugstag = v_tag, eingereicht_am = v_tag - 3 where id = v_e;
  -- An allen Regeln vorbei: Annas Forderung ist schon bezahlt, ihre Lastschrift kann nicht eingezogen werden.
  perform private.zahlung_buchen(a.forderung_id, 1000, 'ueberweisung', 'hand', v_tag, null);

  perform private.geld_taeglich(private.heute());
  return next is((select stand::text from public.lastschriften where id = tests.lastschrift(v_e, b.person_id)), 'eingezogen',
    'Berts Lastschrift ist eingezogen');
  return next is((select stand::text from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)), 'eingereicht',
    'Annas bleibt eingereicht');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'lauf_gescheitert'),
    'und die Verwaltung erfährt es');
end; $f$;

-- ---------------------------------------------------------------------------
-- Befund des pruefer: herausgenommene Posten gehören nicht zur Rückgabe
-- ---------------------------------------------------------------------------

create or replace function tests.test_herausgenommen_nicht_in_klaerung()
returns setof text language plpgsql as $f$
declare v record; a record; v_f2 uuid; v_e uuid; v_l uuid; v_r uuid; d jsonb;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_f2 := tests.forderung(a.person_id, 2000);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);
  perform tests.act_as(v.auth_id);
  -- Die erste Forderung verlässt die Lastschrift im Entwurf.
  perform public.zahlung_erfassen(a.forderung_id, 'bar');
  perform set_config('role', 'postgres', true);
  perform tests.einreichen(v_e);
  v_r := tests.rueckgabe(v_l, '{"folge": "melden"}');

  perform tests.act_as(v.auth_id);
  perform public.zahlung_zuruecknehmen(a.forderung_id, 'Irrtum');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(a.forderung_id), 'offen',
    'Eine herausgenommene Forderung gerät nicht in die Klärung der Lastschrift');

  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(v_f2, 'bar');
  perform set_config('role', 'postgres', true);
  return next is((select aufloesung::text from public.rueckgaben where id = v_r), 'bezahlt',
    'Die Klärung löst sich mit der letzten Forderung, die wirklich zurückkam');

  return next ok(not exists (select 1 from jsonb_array_elements(public.forderung_akte(a.forderung_id) -> 'verlauf') e
                              where e ->> 'art' = 'rueckgabe'), 'Die Akte der herausgenommenen Forderung zeigt keine Rückgabe');
end; $f$;

-- ---------------------------------------------------------------------------
-- Entscheidungen von Lucas zu PR #220 (08.12.2026)
-- ---------------------------------------------------------------------------

/** 1: Der Grund der Rückgabe erreicht das Mitglied nicht. */
create or replace function tests.test_ruecklastschrift_grund_nicht_beim_mitglied()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid; v_ra jsonb; v_rb jsonb;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "storniert", "grund": "Insolvenz laut Bank"}');
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "erneut", "grund": "Insolvenz laut Bank"}');

  perform tests.act_as(a.auth_id);
  v_ra := public.meine_forderungen();
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  v_rb := public.meine_forderungen() || public.meine_lastschriften();
  perform set_config('role', 'postgres', true);
  return next is(v_ra -> 0 ->> 'storno_grund', 'Rücklastschrift', 'Das Mitglied sieht nur „Rücklastschrift“');
  return next ok(v_ra::text not like '%Insolvenz%' and v_rb::text not like '%Insolvenz%',
    'Der Freitext der Rückgabe steht in keiner Antwort an das Mitglied');
end; $f$;

/** 2: Der Betrag einer Forderung ist fest, sobald gezahlt oder eingezogen wird. */
create or replace function tests.test_forderung_betrag_fest()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_e uuid;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2);
  select * into c from tests.person('Cora') limit 1;
  perform tests.forderung(c.person_id);

  update public.forderungen set betrag_cent = 1200 where person_id = c.person_id;
  return next is((select betrag_cent from public.forderungen where person_id = c.person_id), 1200,
    'Ohne Zahlung und Lastschrift lässt sich der Betrag ändern');

  perform tests.bezahlen(a.forderung_id);
  return next throws_ok(format($$ update public.forderungen set betrag_cent = 1200 where id = %L $$, a.forderung_id), '23514',
    'Der Betrag einer Forderung lässt sich nicht mehr ändern, sobald gezahlt oder eingezogen wird.', 'Nach einer Zahlung nicht');

  v_e := tests.einzug();
  return next throws_ok(format($$ update public.forderungen set betrag_cent = 1200 where id = %L $$, b.forderung_id), '23514',
    'Der Betrag einer Forderung lässt sich nicht mehr ändern, sobald gezahlt oder eingezogen wird.', 'In einer Lastschrift nicht');
  return next lives_ok(format($$ update public.forderungen set bezeichnung = 'Neu' where id = %L $$, b.forderung_id),
    'Andere Spalten bleiben änderbar');
end; $f$;

/** Helfer: Mitglied ab dem 01.01. (oder p_beginn) mit Beitragsart und der Forderung des laufenden Jahres. */
create or replace function tests.beitragsmitglied(p_vorname text, p_art uuid, p_beginn date default null)
returns table (person_id uuid, mitgliedschaft_id uuid, forderung_id uuid)
language plpgsql as $f$
begin
  person_id := tests.mitglied_ab(p_vorname, coalesce(p_beginn, make_date(tests.jahr(), 1, 1)));
  mitgliedschaft_id := tests.mitgliedschaft(person_id);
  perform tests.zuordnen(person_id, p_art);
  perform tests.lauf(private.heute());
  select f.id into forderung_id from public.forderungen f
   where f.person_id = beitragsmitglied.person_id and f.art = 'beitrag' and f.zeitraum = tests.jahr()::text
     and f.storniert_am is null;
  return next;
end; $f$;

/** 4: Korrektur bei bezahltem Beitrag: Er bleibt, keine neue Forderung, Nachricht mit beiden Beträgen. */
create or replace function tests.test_korrektur_bezahlt()
returns setof text language plpgsql as $f$
declare v record; a record; v_alt uuid := tests.beitragsart(19000); v_neu uuid := tests.beitragsart(12000); v_text text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.beitragsmitglied('Anna', v_alt);
  perform tests.bezahlen(a.forderung_id);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format($$ select public.beitragsart_zuordnen(%L, %L, '{"korrektur": true}') $$, a.mitgliedschaft_id, v_neu),
    'Die Korrektur scheitert nicht mehr');
  perform set_config('role', 'postgres', true);
  return next is((select storniert_am from public.forderungen where id = a.forderung_id), null, 'Der bezahlte Beitrag bleibt stehen');
  perform tests.lauf(private.heute());
  return next is((select count(*)::integer from public.forderungen
                   where person_id = a.person_id and art = 'beitrag' and zeitraum = tests.jahr()::text and storniert_am is null), 1,
    'Für das Jahr entsteht keine neue Forderung');
  select text into v_text from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'beitrag_korrektur';
  return next ok(v_text like '%' || private.person_name(a.person_id) || '%' and v_text like '%' || tests.jahr() || '%'
                 and v_text like '%190,00 €%' and v_text like '%120,00 €%',
    'Die Verwaltung erfährt Person, Zeitraum, alten und neuen Betrag');
end; $f$;

/** 4: Korrektur bei einem Beitrag im Einzug; im Entwurf wird wie bisher storniert. */
create or replace function tests.test_korrektur_im_einzug()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_alt uuid := tests.beitragsart(19000); v_neu uuid := tests.beitragsart(12000);
        v_e uuid; v_e2 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.beitragsmitglied('Anna', v_alt);
  perform tests.mandat(a.person_id, 1, private.heute() - 30);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  select * into b from tests.beitragsmitglied('Bert', v_alt);
  perform tests.mandat(b.person_id, 2, private.heute() - 30);
  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));

  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(a.mitgliedschaft_id, v_neu, '{"korrektur": true}');
  perform public.beitragsart_zuordnen(b.mitgliedschaft_id, v_neu, '{"korrektur": true}');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(a.forderung_id), 'im_einzug', 'Im Einzug bleibt der Beitrag stehen');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'beitrag_korrektur'
                          and text like '%' || private.person_name(a.person_id) || '%'), 'mit Nachricht');
  return next is(private.forderung_stand(b.forderung_id), 'storniert', 'Angekündigt im Entwurf: storniert wie bisher');
  perform tests.lauf(private.heute());
  return next is((select betrag_cent from public.forderungen where person_id = b.person_id and art = 'beitrag' and storniert_am is null),
    12000, 'und mit der neuen Art neu berechnet');
end; $f$;

/**
 * 4: gemischt. Beiträge haben je Jahr genau eine Forderung; "gemischt" heißt
 * hier: Das laufende Jahr ist bezahlt und bleibt, das folgende Jahr rechnet
 * mit der neuen Art. Einmal mit Zuordnung ab diesem Jahr, einmal mit einer
 * aus dem Vorjahr (die Korrektur teilt sie).
 */
create or replace function tests.test_korrektur_gemischt()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_alt uuid := tests.beitragsart(19000); v_neu uuid := tests.beitragsart(12000);
        v_jahr integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.beitragsmitglied('Anna', v_alt);
  select * into b from tests.beitragsmitglied('Bert', v_alt, make_date(v_jahr - 1, 3, 1));
  perform tests.bezahlen(a.forderung_id);
  perform tests.bezahlen(b.forderung_id);

  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(a.mitgliedschaft_id, v_neu, '{"korrektur": true}');
  perform public.beitragsart_zuordnen(b.mitgliedschaft_id, v_neu, '{"korrektur": true}');
  perform set_config('role', 'postgres', true);

  perform tests.lauf(private.heute());
  perform tests.lauf(make_date(v_jahr + 1, 1, 1));
  return next is((select array_agg(betrag_cent order by zeitraum) from public.forderungen
                   where person_id = a.person_id and art = 'beitrag' and storniert_am is null and zeitraum >= v_jahr::text),
    array[19000, 12000], 'Ohne Teilung: dieses Jahr bleibt, das nächste mit der neuen Art');
  return next is((select array_agg(betrag_cent order by zeitraum) from public.forderungen
                   where person_id = b.person_id and art = 'beitrag' and storniert_am is null and zeitraum >= v_jahr::text),
    array[19000, 12000], 'Mit Teilung ebenso, ohne zweite Forderung für dieses Jahr');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'beitrag_korrektur'),
    2, 'Je bleibender Forderung eine Nachricht');
end; $f$;

/** 5: Ein gesperrtes Mandat ersetzt die Person nicht selbst, die Verwaltung schon. */
create or replace function tests.test_mandat_gesperrt_nicht_selbst_ersetzen()
returns setof text language plpgsql as $f$
declare v record; a record; v_iban text := tests.iban(99); v_neu uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  perform private.mandat_sperren(a.mandat_id, 'Rücklastschrift', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban), '23514',
    'Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand.', 'Die Person erteilt kein neues');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  v_neu := public.mandat_erfassen(a.person_id, v_iban, null, private.heute());
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(stand::text order by (id = v_neu)) from public.mandate where person_id = a.person_id),
    array['widerrufen', 'aktiv'], 'Die Verwaltung ersetzt auch ein gesperrtes');
end; $f$;

/** 6: Minderjährige ohne Zahler. */
create or replace function tests.test_minderjaehrig_ohne_zahler()
returns setof text language plpgsql as $f$
declare v record; e record; e2 record; k record; v_m uuid; d jsonb;
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into e2 from tests.person('Oma', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  v_m := tests.mitgliedschaft(k.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahler_setzen(%L, null) $$, v_m), '23514',
    'Für eine minderjährige Person muss jemand zahlen. Der Zahler lässt sich nur ersetzen.', 'Den Zahler eines Kindes leeren geht nicht');
  return next lives_ok(format($$ select public.zahler_setzen(%L, %L) $$, v_m, e2.person_id), 'Ersetzen geht');
  perform set_config('role', 'postgres', true);

  -- Ohne Zahler, etwa aus dem Import.
  update public.mitgliedschaften set zahler_id = null where id = v_m;
  perform private.forderung_anlegen(k.person_id, v_m, 'beitrag', 4050, 'Beitrag', '2027', private.heute());
  return next ok(not private.braucht_mandat(k.person_id), 'Das Kind braucht kein Mandat');
  return next is((select pflicht from private.onboarding_schritte(k.person_id) where schluessel = 'mandat'), false,
    'Der Schritt mandat entfällt');
  perform tests.act_as(v.auth_id);
  d := public.ohne_mandat();
  perform set_config('role', 'postgres', true);
  return next is((select x ->> 'kind_ohne_zahler' from jsonb_array_elements(d) x where x ->> 'zahler_id' = k.person_id::text), 'true',
    'In „Ohne Mandat“ als Kind ohne Zahler erkennbar');
  perform private.monatslauf_erinnerung(private.heute());
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id = k.person_id and art = 'mandat_fehlt'),
    'Das Kind bekommt keine Erinnerung');
  return next ok(private.forderung_stand((select id from public.forderungen where person_id = k.person_id)) = 'offen',
    'Die Forderung wartet');
end; $f$;

/** 7: zuletzt_genutzt_am erst mit "eingezogen", nicht beim Einreichen. */
create or replace function tests.test_zuletzt_genutzt_erst_eingezogen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_e2 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  return next is((select zuletzt_genutzt_am from public.mandate where id = a.mandat_id), null, 'Beim Einreichen noch nicht');
  perform tests.zurueckdatieren(v_e, 10);
  perform private.lastschrift_schalten(tests.lastschrift(v_e, a.person_id), 'eingezogen');
  return next is((select zuletzt_genutzt_am from public.mandate where id = a.mandat_id),
    (select einzugstag from public.einzuege where id = v_e), 'Mit „eingezogen“ der Einzugstag');

  select * into b from tests.zahler('Bert', 2);
  v_e2 := tests.einzug();
  perform tests.einreichen(v_e2);
  perform tests.act_as(v.auth_id);
  perform public.einzug_abgelehnt(v_e2, null);
  perform set_config('role', 'postgres', true);
  return next is((select zuletzt_genutzt_am from public.mandate where id = b.mandat_id), null,
    'Eine abgelehnte Datei verlängert die Frist nicht');
end; $f$;

-- ---------------------------------------------------------------------------
-- Befunde des migrations-pruefer zu den Entscheidungen
-- ---------------------------------------------------------------------------

/** B1: Zwei Korrekturen im selben Jahr nach einer Teilung ergeben keine zweite Forderung. */
create or replace function tests.test_korrektur_zweimal()
returns setof text language plpgsql as $f$
declare v record; b record; v_a uuid := tests.beitragsart(19000); v_b uuid := tests.beitragsart(12000);
        v_c uuid := tests.beitragsart(15000); v_jahr integer := tests.jahr();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into b from tests.beitragsmitglied('Bert', v_a, make_date(v_jahr - 1, 3, 1));
  perform tests.bezahlen(b.forderung_id);

  perform tests.act_as(v.auth_id);
  perform public.beitragsart_zuordnen(b.mitgliedschaft_id, v_b, '{"korrektur": true}');
  perform public.beitragsart_zuordnen(b.mitgliedschaft_id, v_c, '{"korrektur": true}');
  perform set_config('role', 'postgres', true);
  perform tests.lauf(private.heute());

  return next is((select array_agg(betrag_cent) from public.forderungen
                   where person_id = b.person_id and art = 'beitrag' and zeitraum = v_jahr::text and storniert_am is null),
    array[19000], 'Für das Jahr bleibt genau die bezahlte Forderung');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'beitrag_korrektur'),
    2, 'Beide Korrekturen melden den Unterschied');
  perform tests.lauf(make_date(v_jahr + 1, 1, 1));
  return next is((select betrag_cent from public.forderungen
                   where person_id = b.person_id and art = 'beitrag' and zeitraum = (v_jahr + 1)::text and storniert_am is null),
    15000, 'Das Folgejahr rechnet mit der zuletzt gewählten Art');
end; $f$;

/** S1: Ein Mandat erlischt nicht, solange eine Lastschrift darüber eingereicht oder in einer Datei ist. */
create or replace function tests.test_erloeschen_nicht_waehrend_einzug()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_alt date := (private.heute() - interval '40 months')::date;
        v_ma uuid; v_mb uuid; v_mc uuid; v_e uuid; v_e2 uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into c from tests.person('Cora') limit 1;
  v_ma := tests.mandat(a.person_id, 1, v_alt);
  perform tests.forderung(a.person_id);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  v_mb := tests.mandat(b.person_id, 2, v_alt);
  perform tests.forderung(b.person_id);
  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/y.xml' where id = v_e2;
  v_mc := tests.mandat(c.person_id, 3, v_alt);

  perform private.geld_taeglich(private.heute());
  return next is((select stand::text from public.mandate where id = v_ma), 'aktiv',
    'Mit eingereichter Lastschrift erlischt das Mandat nicht');
  return next is((select stand::text from public.mandate where id = v_mb), 'aktiv',
    'mit einer Lastschrift in einer erzeugten Datei auch nicht');
  return next is((select stand::text from public.mandate where id = v_mc), 'erloschen', 'ohne laufende Lastschrift schon');
  return next ok(not exists (select 1 from public.benachrichtigungen where empfaenger_id in (a.person_id, b.person_id)
                              and art = 'mandat_erloschen'), 'Wer gerade eingezogen wird, bekommt keine Nachricht');
end; $f$;

/** H6: ich() eines Kindes ohne Zahler meldet kein nötiges Mandat. */
create or replace function tests.test_ich_kind_ohne_zahler()
returns setof text language plpgsql as $f$
declare e record; k record; v jsonb;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true, (private.heute() - interval '15 years')::date) limit 1;
  update public.mitgliedschaften set zahler_id = null where person_id = k.person_id;
  perform tests.act_as(k.auth_id);
  v := public.ich();
  perform set_config('role', 'postgres', true);
  return next is(v ->> 'braucht_mandat', 'false', 'ich(): ein Kind ohne Zahler braucht kein Mandat');
end; $f$;

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/13 test_erloschenes_mandat_faellt_heraus: ein erloschenes Mandat trägt keinen Einzug. */
create or replace function tests.test_erloschenes_mandat_im_einzug()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_m uuid; v_vorschau jsonb; v_ohne jsonb; v_tag date := private.fruehester_einzugstag();
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.zahler('Bert', 2);
  v_m := tests.mandat(a.person_id, 1, (private.heute() - interval '37 months')::date);
  perform private.geld_taeglich(private.heute());
  return next is((select stand::text from public.mandate where id = v_m), 'erloschen', 'Das Mandat ist erloschen');
  perform tests.forderung(a.person_id, 1000);

  perform tests.glaeubiger();
  perform tests.act_as(v.auth_id);
  v_vorschau := to_jsonb(array(select to_jsonb(x) from public.einzug_vorschau(v_tag) x));
  v_ohne := to_jsonb(array(select to_jsonb(x) from public.ohne_mandat() x));
  perform set_config('role', 'postgres', true);
  return next ok(v_vorschau::text like '%Kein gültiges Mandat hinterlegt.%' and v_vorschau::text like '%' || a.person_id || '%',
    'Die Vorschau nennt den Grund');
  return next ok(exists (select 1 from jsonb_array_elements(v_ohne) x where x::text like '%' || a.person_id || '%' and x::text like '%erloschen%'),
    'ohne_mandat nennt Anna mit erloschenem Mandat');
  perform tests.einzug();
  return next ok(not exists (select 1 from public.lastschriften where zahler_id = a.person_id), 'Für Anna entsteht keine Lastschrift');
end; $f$;

/** alt/14 test_ruecklaeufer_trifft_alle_forderungen, test_ruecklaeufer_benachrichtigt_das_mitglied. */
create or replace function tests.test_rueckgabe_ganze_lastschrift()
returns setof text language plpgsql as $f$
declare a record; v_f2 uuid; v_f3 uuid; v_e uuid; v_l uuid;
begin
  select * into a from tests.zahler('Anna', 1, 1000);
  v_f2 := tests.forderung(a.person_id, 1000);
  v_f3 := tests.forderung(a.person_id, 1000);
  v_e := tests.einzug();
  perform tests.eingezogen(v_e);
  v_l := tests.lastschrift(v_e, a.person_id);
  perform tests.rueckgabe(v_l, '{"folge": "erneut"}');

  return next is((select array_agg(distinct private.forderung_stand(f)) from unnest(array[a.forderung_id, v_f2, v_f3]) f),
    array['ruecklaeufer'], 'Alle drei Forderungen sind Rückläufer');
  return next is((select count(*)::integer from public.lastschrift_posten where lastschrift_id = v_l and gilt), 0,
    'Kein Posten gilt mehr');
  return next is((select count(*)::integer from public.zahlungen
                   where forderung_id in (a.forderung_id, v_f2, v_f3) and betrag_cent = -1000 and quelle = 'rueckgabe'), 3,
    'Je Forderung eine Gegenzahlung');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'lastschrift_zurueck'), 1,
    'Eine Nachricht');
  return next ok((select text from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'lastschrift_zurueck') like '%30,00%',
    'über den Gesamtbetrag');
end; $f$;

/** alt/14 test_abschluss_laesst_ruecklaeufer_stehen, alt/48 test_einzug_automatisch_schliesst_nach_frist_ab. */
create or replace function tests.test_einziehen_laesst_rueckgabe_stehen()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid; v_tag date := private.heute() - 30;
begin
  select * into a from tests.zahler('Anna', 1);
  select * into b from tests.zahler('Bert', 2, 2500);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "erneut"}');
  update public.einzuege set einzugstag = v_tag, eingereicht_am = v_tag - 3 where id = v_e;
  update public.einstellungen set wert = 'false' where schluessel = 'einzug.automatisch';

  perform private.geld_taeglich(private.heute());
  return next is((select stand::text from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)), 'eingezogen',
    'Annas Lastschrift ist eingezogen, auch ohne automatischen Einzug');
  return next is((select stand::text from public.lastschriften l where l.einzug_id = v_e and l.zahler_id = b.person_id), 'zurueckgegeben',
    'Berts bleibt zurückgegeben');
  return next is(private.forderung_stand(b.forderung_id), 'ruecklaeufer', 'seine Forderung ist Rückläufer');
  return next is((select count(*)::integer from public.zahlungen where forderung_id = b.forderung_id and betrag_cent > 0), 0,
    'ohne Zahlung');
  return next is((select stand::text from public.einzuege where id = v_e), 'abgeschlossen', 'Der Einzug ist abgeschlossen');
end; $f$;

/** alt/14 test_unbekannte_kennung_abgewiesen. */
create or replace function tests.test_rueckgabe_unbekannt()
returns setof text language plpgsql as $f$
declare v record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  return next tests.als_wirft(v.auth_id, format($$select public.rueckgabe_erfassen(%L, '{"folge": "erneut"}')$$, gen_random_uuid()),
    'P0002', 'Diese Lastschrift gibt es nicht.', 'Eine unbekannte Lastschrift');
end; $f$;

/** alt/36 test_lastschrift_posten_lesen: einzug() liefert je Lastschrift die Posten. */
create or replace function tests.test_einzug_lesen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; d jsonb; x jsonb;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.zahler('Anna', 1, 1000);
  perform private.forderung_anlegen(a.person_id, null, 'getraenke', 500, 'Getränke', null, private.heute());
  select * into b from tests.zahler('Bert', 2, 2000);
  v_e := tests.einzug();

  perform tests.act_as(v.auth_id);
  d := public.einzug(v_e);
  perform set_config('role', 'postgres', true);
  return next is(jsonb_array_length(d -> 'lastschriften'), 2, 'Eine Zeile je Lastschrift');
  select y into x from jsonb_array_elements(d -> 'lastschriften') y where y::text like '%' || a.person_id || '%';
  return next is((x ->> 'betrag_cent')::integer, 1500, 'Annas Summe');
  return next tests.als_wirft(v.auth_id, format($$select public.einzug(%L)$$, gen_random_uuid()),
    'P0002', 'Diesen Einzug gibt es nicht.', 'Unbekannter Einzug');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Rückgaben und Läufe sind eingespielt');
select * from extensions.finish();
