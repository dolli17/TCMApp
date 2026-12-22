-- ===========================================================================
-- Lesewege der Verwaltung (TCM-134)
--
-- Migration 20270101003500_verwaltung_lesewege.sql: rechtstexte_uebersicht,
-- die neuen Felder von person_akte (pfand_cent, partner, pfand_stand) und
-- forderung_akte.zahlung_zuruecknehmbar, dazu die Berichtigungen an Pfand,
-- Zustimmung und Rücknahme. Die übrigen Regeln der schreibenden RPCs stehen
-- in 04, 09 und 12.
-- ===========================================================================

/** Die erste Mitgliedschaft der Akte, gelesen als das Konto. */
create or replace function tests.akte_mitgliedschaft(p_auth uuid, p_person uuid)
returns jsonb language plpgsql as $f$
declare v jsonb;
begin
  perform tests.act_as(p_auth);
  v := public.person_akte(p_person) -> 'mitgliedschaften' -> 0;
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_rechtstexte()
returns setof text language plpgsql as $f$
declare v record; m record; z record; v_id uuid;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  perform tests.zustimmen(m.person_id);

  perform tests.act_as(v.auth_id);
  select * into z from public.rechtstexte_uebersicht() where code = 't_satzung';
  return next is(array[z.fassung::text, z.aktiv::text, z.zustimmungen::text, z.aenderbar::text],
    array['1', 'true', '1', 'false'], 'Mit einer Zustimmung ist die Fassung nicht mehr änderbar');
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'Neu', 'Neu') $$, z.id),
    '23514', null, 'rechtstext_aendern sieht das genauso');

  v_id := public.rechtstext_anlegen('t_satzung', 'Testsatzung', 'Zweite Fassung');
  return next is(
    (select array_agg(array[r.fassung::text, r.aktiv::text, r.zustimmungen::text, r.aenderbar::text] order by r.reihe)
       from (select u.*, row_number() over () as reihe from public.rechtstexte_uebersicht() u) r
      where r.code = 't_satzung'),
    array[array['2', 'true', '0', 'true'], array['1', 'false', '1', 'false']],
    'Die neue Fassung steht vor der alten, ist aktiv und änderbar');
  return next lives_ok(format($$ select public.rechtstext_aendern(%L, 'Testsatzung', 'Ohne Tippfehler') $$, v_id),
    'Solange niemand zugestimmt hat, geht Ändern');
  return next is((select array[text_md, fassung::text] from public.rechtstexte_uebersicht() where id = v_id),
    array['Ohne Tippfehler', '3'], 'Der berichtigte Text bekommt eine neue Nummer');
  perform public.rechtstext_aendern(v_id, 'Testsatzung', 'Ohne Tippfehler');
  return next is((select fassung from public.rechtstexte_uebersicht() where id = v_id), 3, 'Ohne Änderung bleibt die Nummer');
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'Testsatzung', 'Auf altem Stand', 2) $$, v_id), '23514',
    'Diesen Text hat inzwischen jemand anderes geändert. Bitte öffne ihn neu und trage deine Änderung dort ein.',
    'Ein altes Blatt überschreibt keine neuere Berichtigung');
  perform public.rechtstext_anlegen('t_satzung', 'Testsatzung', 'Vierte Fassung');
  return next is((select aenderbar from public.rechtstexte_uebersicht() where id = v_id), false, 'Abgelöst ist nicht mehr änderbar');
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'Testsatzung', 'Zu spät') $$, v_id), '23514',
    'Diese Fassung gilt nicht mehr. Bearbeiten lässt sich nur die geltende.', 'Eine abgelöste Fassung bleibt, wie sie war');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_lesewege_rechtstexte_rechte()
returns setof text language plpgsql as $f$
declare m record; pw record;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht für Mitglieder');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(pw.auth_id);
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht für den Platzwart');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht ohne Anmeldung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Wer noch die alte Fassung vor sich hat, stimmt nicht der neuen zu. */
create or replace function tests.test_zustimmen_nur_der_gelesenen_fassung()
returns setof text language plpgsql as $f$
declare v record; m record;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  perform tests.act_as(v.auth_id);
  perform public.rechtstext_anlegen('t_satzung', 'Testsatzung', 'Zweite Fassung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['t_datenschutz', 't_satzung'], array[1, 1]) $$, '23514',
    'Für „Testsatzung“ gilt inzwischen eine neue Fassung. Bitte lies sie und stimme dann zu.', 'Fassung 1 gilt nicht mehr');
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz'], array[2]) $$, '22023', null,
    'Je Text eine Fassung');
  return next lives_ok($$ select public.rechtstexte_zustimmen(array['t_datenschutz', 't_satzung'], array[1, 2]) $$,
    'Mit den geltenden Fassungen geht es');
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(z.code || z.fassung order by z.code) from public.zustimmungen z where z.person_id = m.person_id),
    array['t_datenschutz1', 't_satzung2'], 'Gespeichert ist genau das Gelesene');
end; $f$;

-- ---------------------------------------------------------------------------
-- Akte: Partner und Pfand
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_akte_partner()
returns setof text language plpgsql as $f$
declare v record; a record; b record; t record; v_ma uuid; v_mb uuid; v_g uuid;
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);

  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner', 'null'::jsonb,
    'Ohne Gemeinschaft kein Partner');

  perform tests.act_as(v.auth_id);
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner',
    jsonb_build_object('person_id', b.person_id, 'mitgliedschaft_id', v_mb, 'name', private.person_name(b.person_id)),
    'Die Akte nennt die andere Person');
  return next is(tests.akte_mitgliedschaft(v.auth_id, b.person_id) -> 'partner' ->> 'person_id', a.person_id::text,
    'und umgekehrt');

  perform tests.act_as(v.auth_id);
  perform public.beitragsgemeinschaft_aufloesen(v_g);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner', 'null'::jsonb,
    'Nach dem Auflösen kein Partner mehr');
end; $f$;

create or replace function tests.test_lesewege_akte_pfand()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_f uuid;
begin
  perform tests.setze('schluessel.pfand_cent', '3500'::jsonb);
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  return next is(public.person_akte(a.person_id) ->> 'pfand_cent', '3500', 'Die Akte nennt den Betrag aus der Einstellung');
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'pfand_stand', 'null'::jsonb,
    'Ohne Pfandforderung kein Stand');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, true);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) ->> 'pfand_stand', 'offen',
    'Mit dem Schlüssel entsteht ein offenes Pfand');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, false);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'pfand_stand', 'null'::jsonb,
    'Storniertes Pfand zählt nicht');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, true);
  perform set_config('role', 'postgres', true);
  select id into v_f from public.forderungen
   where mitgliedschaft_id = v_m and art = 'schluesselpfand' and storniert_am is null;
  perform tests.bezahlen(v_f);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) ->> 'pfand_stand', 'bezahlt',
    'Bezahltes Pfand steht als bezahlt in der Akte');
end; $f$;

/** Der offene Hinweis einer Mitgliedschaft als Text, gelesen als das Konto. */
create or replace function tests.pfand_hinweis(p_auth uuid, p_mitgliedschaft uuid)
returns text language plpgsql as $f$
declare v text;
begin
  perform tests.act_as(p_auth);
  select concat_ws(' ', h.art, h.betrag_cent, case when h.schluessel then 'draußen' else 'zurück' end) into v
    from public.pfand_hinweise() h where h.mitgliedschaft_id = p_mitgliedschaft;
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** Setzt den Schlüssel als das Konto und liefert die Pfandforderung, die danach zählt. */
create or replace function tests.schluessel(p_auth uuid, p_mitgliedschaft uuid, p_ja boolean)
returns uuid language plpgsql as $f$
begin
  perform tests.act_as(p_auth);
  perform public.schluessel_setzen(p_mitgliedschaft, p_ja);
  perform set_config('role', 'postgres', true);
  -- Im Test ist now() überall gleich; die nächste Forderung soll die letzte sein.
  update public.forderungen set angelegt_am = angelegt_am - interval '1 hour' where mitgliedschaft_id = p_mitgliedschaft;
  return private.pfand_forderung(p_mitgliedschaft);
end; $f$;

/** Die Zahlung war ein Irrtum: Dann gibt es nichts zurückzuzahlen. */
create or replace function tests.test_pfand_zahlung_zurueckgenommen()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_f uuid; v_neu uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_f := tests.schluessel(v.auth_id, v_m, true);
  perform tests.bezahlen(v_f);
  perform tests.schluessel(v.auth_id, v_m, false);
  return next is(tests.pfand_hinweis(v.auth_id, v_m), 'zurueckzahlen 5000 zurück', 'Bezahlt und zurückgegeben: auszahlen');

  perform tests.act_as(v.auth_id);
  perform public.zahlung_zuruecknehmen(v_f, 'Falsche Person');
  perform set_config('role', 'postgres', true);
  return next is(tests.pfand_hinweis(v.auth_id, v_m), null, 'Zahlung zurückgenommen: nichts auszuzahlen, kein Hinweis');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.pfand_erledigen(%L) $$, v_m), '23514', null, 'und nichts abzuhaken');
  perform set_config('role', 'postgres', true);

  return next is(private.forderung_stand(v_f), 'storniert', 'Ohne Schlüssel gilt auch die Forderung nicht mehr');
  v_neu := tests.schluessel(v.auth_id, v_m, true);
  return next is(array[(v_neu <> v_f)::text, private.forderung_stand(v_neu)], array['true', 'offen'],
    'Der nächste Schlüssel braucht ein neues Pfand');
end; $f$;

/** Ausgezahltes Pfand zählt beim nächsten Schlüssel nicht noch einmal. */
create or replace function tests.test_pfand_nur_einmal_auszahlen()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_alt uuid; v_neu uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_alt := tests.schluessel(v.auth_id, v_m, true);
  perform tests.bezahlen(v_alt);
  perform tests.schluessel(v.auth_id, v_m, false);
  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_m);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'pfand_stand', 'null'::jsonb,
    'Ausgezahltes Pfand steht nicht mehr in der Akte');
  perform tests.act_as(v.auth_id);
  return next is(public.forderung_akte(v_alt) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Seine Zahlung lässt sich nicht zurücknehmen');
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Irrtum') $$, v_alt), '23514',
    'Dieses Pfand ist abgeschlossen. Die Buchung bleibt stehen.', 'auch nicht an der Oberfläche vorbei');
  perform set_config('role', 'postgres', true);

  v_neu := tests.schluessel(v.auth_id, v_m, true);
  return next is(array[(v_neu <> v_alt)::text, private.forderung_stand(v_neu)], array['true', 'offen'],
    'Der nächste Schlüssel bekommt ein neues, offenes Pfand');
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  return next is(tests.pfand_hinweis(v.auth_id, v_m), 'zurueckfordern 0 draußen',
    'Austritt mit unbezahltem zweiten Pfand: nur den Schlüssel zurückfordern');
end; $f$;

/** Pfand im Einzug: Forderung über einen Einzug bis zur Bank bringen. */
create or replace function tests.pfand_im_einzug(p_auth uuid, p_person uuid, p_mitgliedschaft uuid, p_iban bigint default 1)
returns uuid language plpgsql as $f$
declare v_e uuid;
begin
  perform tests.mandat(p_person, p_iban, private.heute() - 30);
  perform tests.schluessel(p_auth, p_mitgliedschaft, true);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  return v_e;
end; $f$;

/** Und der Einzug kommt an (tests.eingezogen reicht selbst ein, hier ist das schon geschehen). */
create or replace function tests.pfand_eingezogen(p_einzug uuid)
returns void language plpgsql as $f$
begin
  perform tests.zurueckdatieren(p_einzug);
  perform private.lastschrift_schalten(l.id, 'eingezogen') from public.lastschriften l where l.einzug_id = p_einzug;
end; $f$;

/** Schlüssel zurück, während das Pfand eingezogen wird: kein zweites Pfand, und das bezahlte gibt es zurück. */
create or replace function tests.test_pfand_rueckgabe_im_einzug()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_e uuid; v_f uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, a.person_id, v_m);
  v_f := private.pfand_forderung(v_m);

  perform tests.schluessel(v.auth_id, v_m, false);
  return next is(private.forderung_stand(v_f), 'im_einzug', 'Die Forderung bleibt bei der Bank');
  return next is(tests.pfand_hinweis(v.auth_id, v_m), null, 'Noch ist nichts auszuzahlen');
  return next is(tests.schluessel(v.auth_id, v_m, true), v_f, 'Ein neuer Schlüssel braucht kein zweites Pfand');
  perform tests.schluessel(v.auth_id, v_m, false);

  perform tests.pfand_eingezogen(v_e);
  return next is(tests.pfand_hinweis(v.auth_id, v_m), 'zurueckzahlen 5000 zurück', 'Eingezogen: Jetzt steht der Hinweis');
end; $f$;

/** Zieht die Bank nicht ein, nachdem der Schlüssel zurück ist, schuldet das Pfand niemand mehr. */
create or replace function tests.test_pfand_bank_zieht_nicht_ein()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_m uuid; v_e uuid; v_f uuid; v_g uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, a.person_id, v_m);
  v_f := private.pfand_forderung(v_m);
  perform tests.schluessel(v.auth_id, v_m, false);
  perform tests.act_as(v.auth_id);
  perform public.einzug_abgelehnt(v_e, 'Datei fehlerhaft');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_f), 'storniert', 'Bank lehnt die Datei ab: Das Pfand fällt weg');

  select * into b from tests.person('Bruno') limit 1;
  v_m := tests.mitgliedschaft(b.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, b.person_id, v_m, 2);
  v_g := private.pfand_forderung(v_m);
  perform tests.schluessel(v.auth_id, v_m, false);
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "erneut"}');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_g), 'storniert', 'Lastschrift kommt zurück: Es wird nicht erneut eingezogen');
end; $f$;

/** Verwirft der Verein die Datei oder bricht er den Einzug ab, gilt dasselbe. */
create or replace function tests.test_pfand_datei_verworfen()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_e uuid; v_f uuid; v_weg text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  perform tests.mandat(a.person_id, 1, private.heute() - 30);
  v_m := tests.mitgliedschaft(a.person_id);
  foreach v_weg in array array['public.einzug_datei_verwerfen(%L)', 'public.einzug_abbrechen(%L, null)'] loop
    v_f := tests.schluessel(v.auth_id, v_m, true);
    v_e := tests.einzug();
    update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e;
    perform tests.schluessel(v.auth_id, v_m, false);
    return next is(private.forderung_stand(v_f), 'angekuendigt', 'In der Bankdatei bleibt das Pfand stehen: ' || v_weg);
    perform tests.act_as(v.auth_id);
    execute 'select ' || format(v_weg, v_e);
    perform set_config('role', 'postgres', true);
    return next is(private.forderung_stand(v_f), 'storniert', 'danach fällt es weg: ' || v_weg);
    return next is((select count(*)::integer from public.lastschrift_posten where forderung_id = v_f and gilt), 0,
      'und steht in keiner Lastschrift mehr');
  end loop;
end; $f$;

/** Nach dem Austritt schuldet das Pfand niemand mehr, auch wenn der Schlüssel noch draußen ist. */
create or replace function tests.test_pfand_austritt_bank_zieht_nicht_ein()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_e uuid; v_f uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, a.person_id, v_m);
  v_f := private.pfand_forderung(v_m);
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  perform set_config('role', 'postgres', true);
  return next is((select array[private.forderung_stand(id), storno_grund] from public.forderungen where id = v_f),
    array['storniert', 'Austritt'], 'Es wird nicht erneut eingezogen');
  return next is(tests.pfand_hinweis(v.auth_id, v_m), 'zurueckfordern 0 draußen', 'Der Schlüssel ist noch zurückzufordern');
end; $f$;

/** Ist das Pfand schon ausgezahlt und die Bank holt das Geld zurück, steht es dem Verein zu. */
create or replace function tests.test_pfand_ausgezahlt_und_zurueckgegeben()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_e uuid; v_f uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, a.person_id, v_m);
  v_f := private.pfand_forderung(v_m);
  perform tests.pfand_eingezogen(v_e);
  perform tests.schluessel(v.auth_id, v_m, false);
  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_m, 'zurueckzahlen');
  perform set_config('role', 'postgres', true);
  perform tests.rueckgabe(tests.lastschrift(v_e, a.person_id), '{"folge": "erneut"}');
  perform set_config('role', 'postgres', true);
  return next is(array[private.forderung_stand(v_f), private.forderung_einziehbar(v_f)::text], array['ruecklaeufer', 'true'],
    'Es geht in den nächsten Einzug');

  perform tests.bezahlen(v_f);
  perform tests.act_as(v.auth_id);
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'true'::jsonb, 'Danach falsch verbucht: zurücknehmbar');
  perform public.zahlung_zuruecknehmen(v_f, 'Falsche Person');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_einziehbar(v_f), true, 'und das Geld steht dem Verein weiter zu');
end; $f$;

/** Der Erlass galt der letzten Ausgabe: Ist der nächste Schlüssel ausgegeben, lebt jenes Pfand nicht wieder auf. */
create or replace function tests.test_pfand_alter_erlass_zurueckgenommen()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_alt uuid; v_neu uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_alt := tests.schluessel(v.auth_id, v_m, true);
  perform tests.act_as(v.auth_id);
  perform public.forderung_erlassen(v_alt, 'Kulanz');
  perform set_config('role', 'postgres', true);
  perform tests.schluessel(v.auth_id, v_m, false);
  perform tests.setze('schluessel.pfand_cent', '0'::jsonb);
  v_neu := tests.schluessel(v.auth_id, v_m, true);
  return next is(v_neu, null, 'Der nächste Schlüssel kostet kein Pfand');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Irrtum') $$, v_alt), '23514',
    'Dieses Pfand ist abgeschlossen. Die Buchung bleibt stehen.', 'Der alte Erlass bleibt');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Abgehakt wird nur, was der Bildschirm verlangt hat. */
create or replace function tests.test_pfand_erledigen_nur_das_gezeigte()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid; v_e uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, a.person_id, v_ma);
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_ma;
  perform private.austritte_lauf();
  return next is(tests.pfand_hinweis(v.auth_id, v_ma), 'zurueckfordern 0 draußen', 'Austritt im Einzug: Schlüssel zurückfordern');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.pfand_erledigen(%L, 'zurueckzahlen') $$, v_ma), '23514',
    'Der Hinweis zum Pfand hat sich inzwischen geändert. Bitte sieh ihn dir noch einmal an.', 'Ein anderer Hinweis als gezeigt');
  perform public.pfand_erledigen(v_ma, 'zurueckfordern');
  perform set_config('role', 'postgres', true);
  return next is((select schluessel from public.mitgliedschaften where id = v_ma), false, 'Der Schlüssel ist zurück');
  return next is(tests.pfand_hinweis(v.auth_id, v_ma), null, 'und bis zum Einzug ist nichts zu tun');

  perform tests.pfand_eingezogen(v_e);
  return next is(tests.pfand_hinweis(v.auth_id, v_ma), 'zurueckzahlen 5000 zurück', 'Eingezogen: Das Pfand ist noch auszuzahlen');
end; $f$;

/** Austritt, dann war die Zahlung ein Irrtum oder die Rückgabe ist ungeklärt: Spätestens mit dem Schlüssel fällt die Forderung weg. */
create or replace function tests.test_pfand_erledigen_storniert_offenes()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_m uuid; v_f uuid; v_e uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  v_f := tests.schluessel(v.auth_id, v_m, true);
  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(v_f, 'bar');
  perform set_config('role', 'postgres', true);
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  perform tests.act_as(v.auth_id);
  perform public.zahlung_zuruecknehmen(v_f, 'Falsche Person');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_f), 'storniert', 'Zahlung zurückgenommen: Die Forderung fällt weg');
  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_m, 'zurueckfordern');
  perform set_config('role', 'postgres', true);
  return next is((select pfand_erledigt_am is not null and not schluessel from public.mitgliedschaften where id = v_m), true,
    'Der Hinweis ist erledigt');

  select * into b from tests.person('Bruno') limit 1;
  v_m := tests.mitgliedschaft(b.person_id);
  v_e := tests.pfand_im_einzug(v.auth_id, b.person_id, v_m, 2);
  v_f := private.pfand_forderung(v_m);
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "melden"}');
  return next is(private.forderung_stand(v_f), 'zur_klaerung', 'Rückgabe zur Klärung');
  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_m, 'zurueckfordern');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_f), 'storniert', 'Mit dem Schlüssel fällt auch sie weg');
end; $f$;

/** Ein erlassenes Pfand hat niemand bezahlt. */
create or replace function tests.test_pfand_erlassen_nicht_auszahlen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_ma uuid; v_mb uuid; v_fa uuid; v_fb uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);
  v_fa := tests.schluessel(v.auth_id, v_ma, true);
  v_fb := tests.schluessel(v.auth_id, v_mb, true);
  perform tests.act_as(v.auth_id);
  perform public.forderung_erlassen(v_fa, 'Trainer');
  perform public.forderung_erlassen(v_fb, 'Trainer');
  perform set_config('role', 'postgres', true);

  perform tests.schluessel(v.auth_id, v_ma, false);
  return next is(tests.pfand_hinweis(v.auth_id, v_ma), null, 'Rückgabe: kein Hinweis');
  return next is((select storniert_am from public.forderungen where id = v_fa), null, 'Der Erlass bleibt als Beleg');
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_mb;
  perform private.austritte_lauf();
  return next is(tests.pfand_hinweis(v.auth_id, v_mb), 'zurueckfordern 0 draußen', 'Austritt: nur den Schlüssel zurückfordern');
end; $f$;

/** Austritt mit bezahltem Pfand: Auszahlen erst, wenn der Schlüssel da ist. */
create or replace function tests.test_pfand_hinweis_nennt_schluessel()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);
  perform tests.bezahlen(tests.schluessel(v.auth_id, v_m, true));
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  return next is(tests.pfand_hinweis(v.auth_id, v_m), 'zurueckzahlen 5000 draußen', 'Der Schlüssel ist noch draußen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Forderung: zahlung_zuruecknehmbar
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_zahlung_zuruecknehmbar()
returns setof text language plpgsql as $f$
declare v record; a record; v_f uuid; v_e uuid; v_s uuid; v_l uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);
  v_e := tests.forderung(a.person_id);
  v_s := tests.forderung(a.person_id);
  select forderung_id into v_l from tests.mit_mandat('Bert', 1);
  perform tests.eingezogen(tests.einzug());

  perform tests.act_as(v.auth_id);
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Offen: nichts zurückzunehmen');
  perform public.zahlung_erfassen(v_f, 'bar');
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'true'::jsonb, 'Von Hand bezahlt: ja');
  perform public.zahlung_zuruecknehmen(v_f, 'Verklickt');
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Danach ist sie wieder offen: nein');
  perform public.forderung_erlassen(v_e, 'Härtefall');
  return next is(public.forderung_akte(v_e) -> 'zahlung_zuruecknehmbar', 'true'::jsonb, 'Erlassen: ja');
  perform public.forderung_stornieren(v_s, 'Falsch');
  return next is(public.forderung_akte(v_s) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Storniert: nein');
  return next is(public.forderung_akte(v_l) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Aus einer Lastschrift: nein');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Zurückgenommen wird nur die Buchung, die auf dem Bildschirm stand. */
create or replace function tests.test_zahlung_zuruecknehmen_nur_die_gezeigte()
returns setof text language plpgsql as $f$
declare v record; a record; v_f uuid; v_z uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);

  perform tests.act_as(v.auth_id);
  return next is(public.forderung_akte(v_f) -> 'ruecknehmbare_zahlung_id', 'null'::jsonb, 'Offen: keine Zahlung genannt');
  perform public.zahlung_erfassen(v_f, 'ueberweisung');
  -- Der Bildschirm zeigt noch eine andere Buchung, etwa den Erlass davor.
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Doch fällig', %L) $$, v_f, gen_random_uuid()), '23514',
    'Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte sieh sie dir noch einmal an.',
    'Ein veralteter Bildschirm nimmt die Überweisung nicht zurück');
  v_z := (public.forderung_akte(v_f) ->> 'ruecknehmbare_zahlung_id')::uuid;
  return next lives_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'Verklickt', %L) $$, v_f, v_z), 'die gezeigte geht');
  return next is(public.forderung_akte(v_f) ->> 'stand', 'offen', 'Danach ist die Forderung offen');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu den Lesewegen der Verwaltung sind eingespielt');
select * from extensions.finish();
