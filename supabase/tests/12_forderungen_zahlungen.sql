-- ===========================================================================
-- Zahlungen, Stand einer Forderung, Forderungen von Hand (Spezifikation
-- Paket 4, Abschnitte 2.3, 3 und 5)
--
-- Pflichtpunkte aus Abschnitt 10:
--    1  Stand: test_stand_ohne_lastschrift (storniert, erlassen, bezahlt,
--       offen und die Reihenfolge); die Stände aus Lastschrift und Rückgabe
--       in 13_einzug.sql (test_stand_lastschrift) und
--       14_rueckgaben_laeufe.sql (test_stand_rueckgabe)
--    2  Zahlungen nur anlegen: test_zahlungen_nur_anlegen,
--       test_keine_teilzahlung
--    3  Von Hand je Stand: test_von_hand_bezahlt_erlassen_storniert,
--       test_von_hand_offen, test_stapel_alles_oder_nichts; angekuendigt und
--       im_einzug in 13_einzug.sql (test_von_hand_lastschrift),
--       ruecklaeufer und zur_klaerung in 14_rueckgaben_laeufe.sql
--       (test_von_hand_rueckgabe)
--    4  Zurücknehmen: test_zahlung_zuruecknehmen; die Zahlung aus einer
--       Lastschrift in 14_rueckgaben_laeufe.sql
--       (test_lastschrift_zahlung_nicht_zuruecknehmen)
--   21  Kein Mitglied liest zahlungen: test_zahlungen_lesen
--   22  Rechte der RPCs dieser Datei: test_forderung_rpcs_nur_volle_rechte
--   24  Paket 3 bleibt grün: 09_beitragsgemeinschaft_schluessel.sql zahlt
--       das Pfand jetzt wirklich (tests.bezahlen)
--
-- Übernommen aus alt/11_forderungen.sql: Forderung von Hand geht an die
-- Person, braucht eine Bezeichnung; eingereichte Forderung nicht erlassbar
-- (jetzt 13_einzug.sql). Aus alt/49_forderungen_stapel_notizen.sql: Stapel
-- abhaken und erlassen, Rechte der Stapel. Gestrichen: "erlassene Forderung
-- kann neu entstehen" (ein Erlass ist jetzt eine Zahlung; die Forderung
-- bleibt und belegt ihren Zeitraum, nur ein Storno gibt ihn frei, Paket 3),
-- die Tests zu Getränken und Monaten (Paket 5) und zum Beitragslauf
-- (Paket 3).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Eine Forderung ohne Mitgliedschaft, fällig heute. */
create or replace function tests.forderung(p_person uuid, p_betrag integer default 1000,
                                           p_faellig date default null, p_art public.forderungsart default 'sonstiges')
returns uuid
language sql as $f$
  select private.forderung_anlegen(p_person, null, p_art, p_betrag, 'Testforderung', null,
                                   coalesce(p_faellig, private.heute()));
$f$;

/** Bezahlt eine Forderung per Überweisung, wie es die Verwaltung täte. */
create or replace function tests.bezahlen(p_forderung uuid, p_weg public.zahlungsweg default 'ueberweisung')
returns uuid
language sql as $f$
  select private.zahlung_buchen(p_forderung, (select betrag_cent from public.forderungen where id = p_forderung),
                                p_weg, 'hand', private.heute(), null);
$f$;

-- ---------------------------------------------------------------------------
-- Stand (Pflichtpunkt 1, ohne Lastschrift)
-- ---------------------------------------------------------------------------

create or replace function tests.test_stand_ohne_lastschrift()
returns setof text language plpgsql as $f$
declare a record; v_f uuid;
begin
  select * into a from tests.person('Anna') limit 1;

  v_f := tests.forderung(a.person_id);
  return next is(private.forderung_stand(v_f), 'offen', 'Ohne Zahlung offen');
  return next ok(not private.forderung_bezahlt(v_f), 'und nicht bezahlt');

  perform tests.bezahlen(v_f);
  return next is(private.forderung_stand(v_f), 'bezahlt', 'Mit Zahlung über den Betrag bezahlt');
  return next ok(private.forderung_bezahlt(v_f), 'forderung_bezahlt ist wahr');

  -- storniert vor bezahlt: an den RPCs vorbei, nur um die Reihenfolge zu zeigen.
  update public.forderungen set storniert_am = now() where id = v_f;
  return next is(private.forderung_stand(v_f), 'storniert', 'storniert geht vor bezahlt');
  return next ok(not private.forderung_bezahlt(v_f), 'eine stornierte ist nicht bezahlt');

  v_f := tests.forderung(a.person_id);
  perform tests.bezahlen(v_f, 'erlass');
  return next is(private.forderung_stand(v_f), 'erlassen', 'Ein Erlass über den Betrag: erlassen, nicht bezahlt');
  return next ok(private.forderung_bezahlt(v_f), 'forderung_bezahlt ist auch bei erlassen wahr');

  -- Zurückgenommen ist die Forderung wieder offen.
  perform private.zahlung_buchen(v_f, -1000, 'erlass', 'hand', private.heute(), 'zurück');
  return next is(private.forderung_stand(v_f), 'offen', 'Nach der Gegenzahlung wieder offen');
  perform tests.bezahlen(v_f);
  return next is(private.forderung_stand(v_f), 'bezahlt', 'und danach per Überweisung bezahlt');
end; $f$;

-- ---------------------------------------------------------------------------
-- Zahlungen nur anlegen (Pflichtpunkt 2)
-- ---------------------------------------------------------------------------

create or replace function tests.test_zahlungen_nur_anlegen()
returns setof text language plpgsql as $f$
declare a record; v_f uuid; v_z uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);
  v_z := tests.bezahlen(v_f);

  -- Als Eigentümer der Tabelle, an jeder RPC vorbei.
  return next throws_ok(format($$ update public.zahlungen set notiz = 'anders' where id = %L $$, v_z),
    '23514', 'Zahlungen werden nie geändert. Eine falsche Zahlung hebt eine Gegenzahlung auf.', 'Ändern scheitert');
  return next throws_ok(format($$ update public.zahlungen set gebucht_von = %L where id = %L $$, a.person_id, v_z),
    '23514', null, 'auch gebucht_von, außer auf leer bei einer gelöschten Person');
  return next throws_ok(format($$ delete from public.zahlungen where id = %L $$, v_z),
    '23514', 'Zahlungen werden nie gelöscht. Eine falsche Zahlung hebt eine Gegenzahlung auf.', 'Löschen scheitert');
  return next throws_ok($$ truncate public.zahlungen cascade $$, '23514', null, 'Leeren scheitert');
  return next throws_ok(format($$ delete from public.forderungen where id = %L $$, v_f),
    '23503', null, 'Eine Forderung mit Zahlung lässt sich nicht löschen');
  return next throws_ok(format($$ select private.zahlung_buchen(%L, 1000, 'bar', 'hand', %L, null) $$,
                               tests.forderung(a.person_id), private.heute() + 1),
    '23514', null, 'Kein Datum in der Zukunft');
end; $f$;

create or replace function tests.test_keine_teilzahlung()
returns setof text language plpgsql as $f$
declare a record; v_f uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id, 1000);

  return next throws_ok(format($$ select private.zahlung_buchen(%L, 500, 'bar', 'hand', current_date, null) $$, v_f),
    '23514', 'Eine Zahlung lautet immer über den vollen Betrag der Forderung.', 'Eine Teilzahlung scheitert');
  return next throws_ok(format($$ select private.zahlung_buchen(%L, -1000, 'bar', 'hand', current_date, null) $$, v_f),
    '23514', 'Die Forderung wäre damit nicht genau einmal bezahlt.', 'Eine Gegenzahlung ohne Zahlung scheitert');
  perform tests.bezahlen(v_f, 'bar');
  return next throws_ok(format($$ select private.zahlung_buchen(%L, 1000, 'bar', 'hand', current_date, null) $$, v_f),
    '23514', 'Die Forderung wäre damit nicht genau einmal bezahlt.', 'Eine zweite Zahlung über den Betrag scheitert');
  return next throws_ok(format($$ select private.zahlung_buchen(%L, -1000, 'erlass', 'hand', current_date, null) $$, v_f),
    '23514', 'Die Forderung wäre damit nicht genau einmal bezahlt.', 'Eine Gegenzahlung hebt nur denselben Weg auf');
  perform private.zahlung_buchen(v_f, -1000, 'bar', 'hand', private.heute(), null);
  perform private.zahlung_buchen(v_f, 1000, 'ueberweisung', 'hand', private.heute(), null);
  return next throws_ok(format($$ select private.zahlung_buchen(%L, 1000, 'bar', 'hand', current_date, null) $$, v_f),
    '23514', null, 'Nach Zahlung, Gegenzahlung und neuer Zahlung scheitert eine dritte über den Betrag');
  return next is((select sum(betrag_cent)::integer from public.zahlungen where forderung_id = v_f), 1000,
    'Die Summe ist der Betrag');
  return next throws_ok(format($$ insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle)
                                  values (%L, 1000, current_date, 'lastschrift', 'hand') $$, tests.forderung(a.person_id)),
    '23514', null, 'Weg lastschrift nur aus einer Lastschrift');
  return next throws_ok(format($$ insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle)
                                  values (%L, 1000, current_date, 'lastschrift', 'lastschrift') $$, tests.forderung(a.person_id)),
    '23514', null, 'Quelle lastschrift braucht die Lastschrift');
end; $f$;

-- ---------------------------------------------------------------------------
-- Von Hand je Stand (Pflichtpunkt 3)
-- ---------------------------------------------------------------------------

create or replace function tests.test_von_hand_offen()
returns setof text language plpgsql as $f$
declare v record; a record; v_f1 uuid; v_f2 uuid; v_f3 uuid; v_f4 uuid; z public.zahlungen;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f1 := tests.forderung(a.person_id);
  v_f2 := tests.forderung(a.person_id);
  v_f3 := tests.forderung(a.person_id);
  v_f4 := tests.forderung(a.person_id);

  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(v_f1, 'bar', private.heute() - 3, 'Kasse');
  perform public.forderung_erlassen(v_f2, 'Härtefall');
  perform public.forderung_stornieren(v_f3, 'Doppelt angelegt');
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'erlass') $$, v_f4),
    '22023', 'Eine Zahlung von Hand geht per Überweisung oder bar.', 'Weg erlass über zahlung_erfassen nicht');
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'lastschrift') $$, v_f1),
    '22023', 'Eine Zahlung von Hand geht per Überweisung oder bar.', 'Weg lastschrift von Hand nicht');
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar', %L) $$, v_f1, private.heute() + 1),
    '22023', 'Das Datum der Zahlung darf nicht in der Zukunft liegen.', 'Kein Datum in der Zukunft');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, ' ') $$, v_f1),
    '22023', 'Bitte einen Grund angeben.', 'Erlass braucht einen Grund');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, null) $$, v_f1),
    '22023', 'Bitte einen Grund angeben.', 'Storno braucht einen Grund');
  return next throws_ok($$ select public.zahlung_erfassen(gen_random_uuid(), 'bar') $$,
    'P0002', 'Diese Forderung gibt es nicht.', 'Unbekannte Forderung');
  perform set_config('role', 'postgres', true);

  select * into z from public.zahlungen where forderung_id = v_f1;
  return next is(array[private.forderung_stand(v_f1), z.weg::text, z.quelle::text, z.datum::text, z.notiz],
    array['bezahlt', 'bar', 'hand', (private.heute() - 3)::text, 'Kasse'], 'Zahlung: bezahlt, bar, mit Datum und Notiz');
  return next is(z.gebucht_von, v.person_id, 'gebucht von der Verwaltung');
  return next is(z.betrag_cent, 1000, 'über den vollen Betrag');
  return next is((select array[private.forderung_stand(v_f2), notiz] from public.zahlungen where forderung_id = v_f2),
    array['erlassen', 'Härtefall'], 'Erlass: der Grund steht in der Notiz');
  return next is((select array[private.forderung_stand(id), storno_grund, storniert_von::text] from public.forderungen where id = v_f3),
    array['storniert', 'Doppelt angelegt', v.person_id::text], 'Storno mit Grund und Person');
end; $f$;

create or replace function tests.test_von_hand_bezahlt_erlassen_storniert()
returns setof text language plpgsql as $f$
declare v record; a record; v_bez uuid; v_erl uuid; v_sto uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_bez := tests.forderung(a.person_id);
  v_erl := tests.forderung(a.person_id);
  v_sto := tests.forderung(a.person_id);
  perform tests.bezahlen(v_bez);
  perform tests.bezahlen(v_erl, 'erlass');
  perform private.forderung_stornieren(v_sto, 'weg');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar') $$, v_bez),
    '23514', 'Diese Forderung ist bereits bezahlt.', 'bezahlt: Zahlung');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, 'x') $$, v_bez),
    '23514', 'Diese Forderung ist bereits bezahlt.', 'bezahlt: Erlass');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, 'x') $$, v_bez),
    '23514', 'Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.', 'bezahlt: Storno');
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar') $$, v_erl),
    '23514', 'Diese Forderung ist bereits erlassen.', 'erlassen: Zahlung');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, 'x') $$, v_erl),
    '23514', 'Diese Forderung ist bereits erlassen.', 'erlassen: Erlass');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, 'x') $$, v_erl),
    '23514', 'Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.', 'erlassen: Storno');
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar') $$, v_sto),
    '23514', 'Diese Forderung ist bereits storniert.', 'storniert: Zahlung');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, 'x') $$, v_sto),
    '23514', 'Diese Forderung ist bereits storniert.', 'storniert: Erlass');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, 'x') $$, v_sto),
    '23514', 'Diese Forderung ist bereits storniert.', 'storniert: Storno');
  perform set_config('role', 'postgres', true);

  -- Auch der interne Storno aus Paket 3 weist eine bezahlte Forderung ab.
  return next throws_ok(format($$ select private.forderung_stornieren(%L, 'x') $$, v_bez),
    '23514', 'Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.',
    'private.forderung_stornieren prüft ebenso');
end; $f$;

create or replace function tests.test_stapel_alles_oder_nichts()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_1 uuid; v_2 uuid; v_3 uuid; v_n integer; v_name text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_name := private.person_name(b.person_id);
  v_1 := tests.forderung(a.person_id);
  v_2 := tests.forderung(b.person_id);
  v_3 := tests.forderung(b.person_id);
  perform tests.bezahlen(v_2);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlungen_erfassen(array[%L, %L]::uuid[], 'ueberweisung') $$, v_1, v_2),
    '23514', v_name || ': Diese Forderung ist bereits bezahlt.',
    'Stapel Zahlung: die Meldung nennt die Person');
  return next throws_ok(format($$ select public.forderungen_erlassen(array[%L, %L]::uuid[], 'Härte') $$, v_1, v_2),
    '23514', v_name || ': Diese Forderung ist bereits bezahlt.',
    'Stapel Erlass: die Meldung nennt die Person');
  return next throws_ok($$ select public.zahlungen_erfassen(array[gen_random_uuid()], 'bar') $$,
    'P0002', 'Unbekannte Forderung: Diese Forderung gibt es nicht.', 'Unbekannte Forderung im Stapel');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_1), 'offen', 'Alles oder nichts: die erste ist nicht bezahlt');

  perform tests.act_as(v.auth_id);
  v_n := public.zahlungen_erfassen(array[v_1, v_3], 'ueberweisung', private.heute(), 'Sammelüberweisung');
  perform set_config('role', 'postgres', true);
  return next is(v_n, 2, 'Der Stapel nennt die Zahl');
  return next is(array[private.forderung_stand(v_1), private.forderung_stand(v_3)], array['bezahlt', 'bezahlt'],
    'beide bezahlt');

  v_1 := tests.forderung(a.person_id);
  v_2 := tests.forderung(b.person_id);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.forderungen_erlassen(array[%L, %L]::uuid[], ' ') $$, v_1, v_2),
    '22023', 'Bitte einen Grund angeben.', 'Stapel Erlass braucht einen Grund');
  v_n := public.forderungen_erlassen(array[v_1, v_2], 'Vereinsjubiläum');
  perform set_config('role', 'postgres', true);
  return next is(v_n, 2, 'Erlass im Stapel');
  return next is(array[private.forderung_stand(v_1), private.forderung_stand(v_2)], array['erlassen', 'erlassen'],
    'beide erlassen');
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.1 Anlegen
-- ---------------------------------------------------------------------------

create or replace function tests.test_forderung_anlegen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_m uuid; v_f uuid; f public.forderungen;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert', null, true, false) limit 1;
  v_m := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  v_f := public.forderung_anlegen(a.person_id, 'sonstiges', 2500, ' Ballmaschine ',
                                  jsonb_build_object('zeitraum', '2027', 'faellig_ab', private.heute() + 7));
  perform set_config('role', 'postgres', true);
  select * into f from public.forderungen where id = v_f;
  return next is(array[f.person_id::text, f.art::text, f.betrag_cent::text, f.bezeichnung, f.zeitraum, f.faellig_ab::text],
    array[a.person_id::text, 'sonstiges', '2500', 'Ballmaschine', '2027', (private.heute() + 7)::text],
    'Die Forderung geht an die Person, mit Angaben');
  return next is(f.mitgliedschaft_id, v_m, 'mit der laufenden Mitgliedschaft');
  return next is(private.forderung_stand(v_f), 'offen', 'offen');

  perform tests.act_as(v.auth_id);
  v_f := public.forderung_anlegen(b.person_id, 'veranstaltung', 1500, 'Sommerfest');
  return next is((select array[mitgliedschaft_id::text, faellig_ab::text] from public.forderungen where id = v_f),
    array[null, private.heute()::text], 'Ohne Mitgliedschaft leer, fällig heute');
  v_f := public.forderung_anlegen(v.person_id, 'sonstiges', 100, 'Für mich');
  return next ok(v_f is not null, 'Eine Forderung für sich selbst ist erlaubt');

  return next throws_ok(format($$ select public.forderung_anlegen(%L, 'schluesselpfand', 2000, 'Pfand') $$, a.person_id),
    '23514', 'Das Schlüsselpfand entsteht über den Schlüssel der Mitgliedschaft.', 'Kein Schlüsselpfand von Hand');
  return next throws_ok(format($$ select public.forderung_anlegen(%L, 'sonstiges', 0, 'Null') $$, a.person_id),
    '22023', 'Der Betrag muss größer als 0 sein.', 'Betrag größer 0');
  return next throws_ok(format($$ select public.forderung_anlegen(%L, 'sonstiges', 100, '  ') $$, a.person_id),
    '22023', 'Bitte eine Bezeichnung angeben.', 'Bezeichnung Pflicht');
  return next throws_ok(format($$ select public.forderung_anlegen(%L, 'sonstiges', 100, 'x', '{"betrag": 5}') $$, a.person_id),
    '22023', 'Unbekannte Angabe: betrag.', 'Unbekannte Angabe');
  return next throws_ok(format($$ select public.forderung_anlegen(%L, 'sonstiges', 100, 'x', %L) $$,
                               b.person_id, jsonb_build_object('mitgliedschaft_id', v_m)),
    '22023', 'Die Mitgliedschaft gehört nicht zu dieser Person.', 'Fremde Mitgliedschaft');
  return next throws_ok($$ select public.forderung_anlegen(gen_random_uuid(), 'sonstiges', 100, 'x') $$,
    'P0002', 'Diese Person gibt es nicht.', 'Unbekannte Person');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.3 Zurücknehmen (Pflichtpunkt 4, Zahlung von Hand)
-- ---------------------------------------------------------------------------

create or replace function tests.test_zahlung_zuruecknehmen()
returns setof text language plpgsql as $f$
declare v record; a record; v_f uuid; v_e uuid; z public.zahlungen;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);
  v_e := tests.forderung(a.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Irrtum') $$, v_f),
    '23514', 'Zurücknehmen lässt sich nur eine Zahlung an einer bezahlten oder erlassenen Forderung.',
    'Eine offene Forderung hat nichts zurückzunehmen');
  perform public.zahlung_erfassen(v_f, 'ueberweisung');
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, '') $$, v_f),
    '22023', 'Bitte einen Grund angeben.', 'Grund Pflicht');
  perform public.zahlung_zuruecknehmen(v_f, 'Falsch zugeordnet');
  perform public.forderung_erlassen(v_e, 'Härte');
  perform public.zahlung_zuruecknehmen(v_e, 'Doch nicht');
  perform set_config('role', 'postgres', true);

  select * into z from public.zahlungen where forderung_id = v_f order by angelegt_am desc limit 1;
  return next is(array[z.betrag_cent::text, z.weg::text, z.notiz, z.quelle::text],
    array['-1000', 'ueberweisung', 'Falsch zugeordnet', 'hand'], 'Die Gegenzahlung: gleicher Weg, negativ, Grund in der Notiz');
  return next is(private.forderung_stand(v_f), 'offen', 'Die Forderung ist wieder offen');
  return next is((select count(*)::integer from public.zahlungen where forderung_id = v_f), 2, 'Beide Zahlungen bleiben stehen');
  return next is(private.forderung_stand(v_e), 'offen', 'Auch ein Erlass lässt sich zurücknehmen');
  return next is((select weg::text from public.zahlungen where forderung_id = v_e and betrag_cent < 0), 'erlass',
    'mit dem Weg erlass');

  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(v_f, 'bar');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_f), 'bezahlt', 'Danach lässt sich neu bezahlen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen und Rechte
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 21 für zahlungen. */
create or replace function tests.test_zahlungen_lesen()
returns setof text language plpgsql as $f$
declare a record; v record; v_f uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.bezahlen(tests.forderung(a.person_id));
  v_f := tests.forderung(a.person_id);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.zahlungen), 0, 'Ein Mitglied liest keine Zahlung direkt, auch die eigene nicht');
  return next throws_ok(format($$ insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle)
                                  values (%L, 1000, current_date, 'bar', 'hand') $$, v_f),
    '42501', null, 'und legt keine an');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next cmp_ok((select count(*)::integer from public.zahlungen), '>=', 1, 'Der Vorstand liest Zahlungen');
  return next throws_ok($$ update public.zahlungen set notiz = 'x' $$, '42501', null, 'schreibt aber nicht direkt');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_zahlung_protokoll()
returns setof text language plpgsql as $f$
declare v record; a record; v_f uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);
  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(v_f, 'bar', null, 'Herr Nachbar hat bezahlt');
  perform set_config('role', 'postgres', true);

  return next ok(exists (select 1 from public.protokoll where tabelle = 'zahlungen' and aenderung::text like '%' || v_f || '%'),
    'Die Zahlung steht im Protokoll');
  return next ok(not exists (select 1 from public.protokoll where tabelle = 'zahlungen' and aenderung::text like '%Nachbar%'),
    'ohne Notiz');
end; $f$;

/** Pflichtpunkt 22 für die RPCs dieser Datei. */
create or replace function tests.test_forderung_rpcs_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare m record; p record; v_aufruf text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;

  foreach v_aufruf in array array[
    format($$ select public.forderung_anlegen(%L, 'sonstiges', 100, 'x') $$, m.person_id),
    $$ select public.zahlung_erfassen(gen_random_uuid(), 'bar') $$,
    $$ select public.forderung_erlassen(gen_random_uuid(), 'x') $$,
    $$ select public.forderung_stornieren(gen_random_uuid(), 'x') $$,
    $$ select public.zahlungen_erfassen(array[gen_random_uuid()], 'bar') $$,
    $$ select public.forderungen_erlassen(array[gen_random_uuid()], 'x') $$,
    $$ select public.zahlung_zuruecknehmen(gen_random_uuid(), 'x') $$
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

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/49 test_forderungen_stapel_abhaken (Teil Notiz). */
create or replace function tests.test_stapel_notiz()
returns setof text language plpgsql as $f$
declare v record; a record; v1 uuid; v2 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v1 := tests.forderung(a.person_id, 1000);
  v2 := tests.forderung(a.person_id, 2000);
  perform tests.act_as(v.auth_id);
  perform public.zahlungen_erfassen(array[v1, v2], 'bar', null, 'bar bezahlt');
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(distinct notiz) from public.zahlungen where forderung_id in (v1, v2)), array['bar bezahlt'],
    'Die Notiz steht an jeder Zahlung des Stapels');
end; $f$;

/** Entscheidung Lucas (09.12.2026): Eine doppelte Id im Stapel zählt einmal. */
create or replace function tests.test_stapel_doppelte_id()
returns setof text language plpgsql as $f$
declare v record; a record; v1 uuid; v2 uuid; v3 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v1 := tests.forderung(a.person_id, 1000);
  v2 := tests.forderung(a.person_id, 2000);
  v3 := tests.forderung(a.person_id, 3000);
  perform tests.act_as(v.auth_id);
  return next is(public.zahlungen_erfassen(array[v1, v1, v2, v1], 'bar'), 2, 'Zahlungen: zwei verschiedene Forderungen');
  return next is(public.forderungen_erlassen(array[v3, v3], 'Doppelt gewählt'), 1, 'Erlass: eine Forderung');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.zahlungen where forderung_id = v1), 1, 'Je Forderung eine Zahlung');
  return next is(private.ohne_doppel(array[v2, v1, v2]), array[v2, v1], 'Reihenfolge des ersten Auftretens');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Zahlungen sind eingespielt');
select * from extensions.finish();
