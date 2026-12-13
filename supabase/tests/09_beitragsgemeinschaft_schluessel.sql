-- ===========================================================================
-- Beitragsgemeinschaft (Paar) und Schlüssel mit Pfand
-- (Spezifikation Paket 3, Abschnitte 5 und 7)
--
-- Pflichtpunkte aus Abschnitt 8: 11 (Paar), 13 (Schlüssel).
--
-- Paket 4 (Pflichtpunkt 24): Die drei Tests mit bezahltem Pfand stellten die
-- Zahlung nach, indem sie private.forderung_bezahlt ersetzten. Jetzt zahlen
-- sie wirklich (tests.bezahlen aus 12_forderungen_zahlungen.sql).
-- Die Helfer tests.beitragsart, tests.mitgliedschaft, tests.lauf,
-- tests.beitrag und tests.art_am stehen in 08_beitraege.sql.
-- ===========================================================================

/** Ein Mitglied ohne Zugang, dessen Mitgliedschaft an p_beginn beginnt. */
create or replace function tests.mitglied_ab(p_vorname text, p_beginn date, p_geburtsdatum date default '1980-01-01')
returns uuid
language plpgsql as $f$
declare v_id uuid;
begin
  select person_id into v_id from tests.person(p_vorname, null, false, false, p_geburtsdatum) limit 1;
  insert into public.mitgliedschaften (person_id, nummer, beginn)
  values (v_id, 'T-' || substr(gen_random_uuid()::text, 1, 8), p_beginn);
  return v_id;
end; $f$;

/** Eine Paar-Art mit Nachfolge, beide mit Preis ab 1970. */
create or replace function tests.paarart(p_preis integer default 15000, p_nachfolge_preis integer default 19000)
returns table (paar uuid, nachfolge uuid)
language plpgsql as $f$
declare v_nachfolge uuid := tests.beitragsart(p_nachfolge_preis, '{"name": "Einzeln"}');
begin
  return query select tests.beitragsart(p_preis, jsonb_build_object('name', 'Paar', 'gemeinschaft', 'paar',
                                                                    'nachfolge_id', v_nachfolge)),
                      v_nachfolge;
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 11: Paar
-- ---------------------------------------------------------------------------

create or replace function tests.test_paar_bilden()
returns setof text language plpgsql as $f$
declare v record; a record; b record; c record; t record; v_ma uuid; v_mb uuid; v_mc uuid; v_g uuid; v_name text;
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into c from tests.person('Cleo') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);
  v_mc := tests.mitgliedschaft(c.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_ma, t.paar),
    '23514', null, 'Eine Paar-Art einzeln zuordnen wird abgewiesen');
  return next throws_ok(format($$ select public.beitragsgemeinschaft_bilden(%L, %L, %L) $$, v_ma, v_mb, t.nachfolge),
    '23514', 'Für eine Beitragsgemeinschaft braucht es eine Beitragsart für Paare.', 'Ohne Paar-Art keine Gemeinschaft');
  return next throws_ok(format($$ select public.beitragsgemeinschaft_bilden(%L, %L, %L) $$, v_ma, v_ma, t.paar),
    '23514', 'Eine Beitragsgemeinschaft bilden zwei verschiedene Personen.', 'Nicht mit sich selbst');
  return next throws_ok(format($$ select public.beitragsgemeinschaft_bilden(%L, gen_random_uuid(), %L) $$, v_ma, t.paar),
    'P0002', null, 'Eine unbekannte Mitgliedschaft wird gemeldet');
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  return next throws_ok(format($$ select public.beitragsgemeinschaft_bilden(%L, %L, %L) $$, v_ma, v_mc, t.paar),
    '23514', 'Eine der Mitgliedschaften ist schon in einer Beitragsgemeinschaft.', 'Nur eine Gemeinschaft je Mitgliedschaft');
  return next throws_ok(format($$ select public.beitragsart_zuordnen(%L, %L) $$, v_ma, t.nachfolge),
    '23514', null, 'In einer Gemeinschaft ändert sich die Art nur über die Gemeinschaft');
  perform set_config('role', 'postgres', true);

  return next is((select array_agg(beitragsgemeinschaft_id) from public.mitgliedschaften where id in (v_ma, v_mb)),
    array[v_g, v_g], 'Beide Mitgliedschaften gehören zur Gemeinschaft');
  return next is(tests.art_am(a.person_id, private.heute()), t.paar, 'Anna hat die Paar-Art ab Beginn');
  return next is(tests.art_am(b.person_id, private.heute()), t.paar, 'Bert auch');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'beitragsgemeinschaft' and empfaenger_id in (a.person_id, b.person_id)), 2,
    'Beide bekommen eine Nachricht');

  perform tests.lauf(private.heute());
  return next is(tests.beitrag(a.person_id, tests.jahr()), 15000, 'Der Lauf rechnet für Anna den Paarbeitrag');
  return next is(tests.beitrag(b.person_id, tests.jahr()), 15000, 'und für Bert');

  -- Lesen: Anna sieht in mein_beitrag den Partner.
  v_name := private.person_name(b.person_id);
  perform tests.act_as(a.auth_id);
  return next is(public.mein_beitrag() #>> '{partner,name}', v_name, 'mein_beitrag nennt den Partner');
  return next is((select count(*)::integer from public.beitragsgemeinschaften), 0, 'Die Gemeinschaft selbst liest nur die Verwaltung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Austritt eines Partners zum 30.06.: Der andere zahlt im Jahr weiter den Paarbeitrag, ab dem 01.01. die Nachfolge. */
create or replace function tests.test_paar_austritt_zum_30_06()
returns setof text language plpgsql as $f$
declare v record; t record; v_a uuid; v_b uuid; v_ma uuid; v_mb uuid; v_g uuid; v_j integer := tests.jahr();
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Anna', make_date(v_j - 1, 3, 1));
  v_b := tests.mitglied_ab('Bert', make_date(v_j - 1, 3, 1));
  v_ma := tests.mitgliedschaft(v_a);
  v_mb := tests.mitgliedschaft(v_b);
  perform tests.act_as(v.auth_id);
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform set_config('role', 'postgres', true);
  perform tests.lauf(make_date(v_j, 1, 2));

  update public.mitgliedschaften set ende = make_date(v_j, 6, 30) where id = v_mb;
  perform private.austritt_vollziehen(v_mb);

  return next ok((select aufgeloest_am is not null from public.beitragsgemeinschaften where id = v_g),
    'Die Gemeinschaft ist aufgelöst');
  return next is((select beitragsgemeinschaft_id from public.mitgliedschaften where id = v_ma), null,
    'Anna gehört keiner Gemeinschaft mehr an');
  return next is(tests.art_am(v_a, make_date(v_j, 12, 31)), t.paar, 'Anna hat bis zum 31.12. die Paar-Art');
  return next is(tests.art_am(v_a, make_date(v_j + 1, 1, 1)), t.nachfolge, 'ab dem 01.01. die Nachfolge');
  return next is(tests.art_am(v_b, make_date(v_j, 6, 30)), t.paar, 'Berts Zuordnung gilt bis zum Austritt');
  return next is(tests.art_am(v_b, make_date(v_j, 7, 1)), null, 'und endet mit ihm');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'beitragsgemeinschaft_aufgeloest' and empfaenger_id = v_a), 1,
    'Anna bekommt eine Nachricht');
  return next ok(exists (select 1 from public.benachrichtigungen
                   where art = 'beitragsgemeinschaft_aufgeloest' and empfaenger_id = v.person_id and betrifft_id = v_a),
    'die Verwaltung auch');
  return next ok((select text from public.benachrichtigungen
                   where art = 'beitragsgemeinschaft_aufgeloest' and empfaenger_id = v_a) like '%190,00 €%',
    'mit dem neuen Beitrag');

  perform tests.lauf(make_date(v_j, 7, 1));
  return next is(tests.beitrag(v_a, v_j), 15000, 'Im laufenden Jahr bleibt Annas Paarbeitrag');
  return next is(tests.beitraege(v_a, v_j), 1, 'ohne zweite Forderung');
  perform tests.lauf(make_date(v_j + 1, 1, 1));
  return next is(tests.beitrag(v_a, v_j + 1), 19000, 'Im neuen Jahr zahlt Anna die Nachfolge');
  return next is(tests.beitraege(v_b, v_j + 1), 0, 'Bert nichts mehr');

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.beitragsgemeinschaft_aufloesen(%L) $$, v_g),
    '23514', 'Diese Beitragsgemeinschaft ist schon aufgelöst.', 'Zweimal auflösen geht nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Austritt zum 31.12.: Die Nachfolge gilt schon am Folgetag. */
create or replace function tests.test_paar_austritt_zum_31_12()
returns setof text language plpgsql as $f$
declare v record; t record; v_a uuid; v_b uuid; v_ma uuid; v_mb uuid; v_j integer := tests.jahr();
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

  update public.mitgliedschaften set ende = make_date(v_j - 1, 12, 31) where id = v_mb;
  perform private.austritt_vollziehen(v_mb);

  return next is(tests.art_am(v_a, make_date(v_j - 1, 12, 31)), t.paar, 'Am 31.12. noch die Paar-Art');
  return next is(tests.art_am(v_a, make_date(v_j, 1, 1)), t.nachfolge, 'am Folgetag die Nachfolge');
  perform tests.lauf(make_date(v_j, 1, 1));
  return next is(tests.beitrag(v_a, v_j), 19000, 'und der Lauf rechnet sie');
end; $f$;

/**
 * Befund der Prüfung: Ein Austritt, der nach dem Lauf des neuen Jahres
 * rückwirkend zum 31.12. eingetragen wird. Der verbleibende Partner zahlt im
 * neuen Jahr nur die Nachfolge, der Ausgetretene nichts.
 */
create or replace function tests.test_paar_austritt_rueckwirkend_nach_dem_lauf()
returns setof text language plpgsql as $f$
declare v record; t record; v_a uuid; v_b uuid; v_ma uuid; v_mb uuid; v_j integer := tests.jahr() + 1;
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_a := tests.mitglied_ab('Anna', make_date(v_j - 2, 3, 1));
  v_b := tests.mitglied_ab('Bert', make_date(v_j - 2, 3, 1));
  v_ma := tests.mitgliedschaft(v_a);
  v_mb := tests.mitgliedschaft(v_b);
  perform tests.act_as(v.auth_id);
  perform public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform set_config('role', 'postgres', true);
  perform tests.lauf(make_date(v_j, 1, 1));
  return next is(tests.beitrag(v_a, v_j), 15000, 'Erst entsteht für Anna der Paarbeitrag des neuen Jahres');

  update public.mitgliedschaften set ende = make_date(v_j - 1, 12, 31) where id = v_mb;
  perform private.austritt_vollziehen(v_mb);
  perform tests.lauf(make_date(v_j, 1, 10));

  return next is(tests.beitraege(v_a, v_j), 1, 'Anna hat danach genau eine Beitragsforderung im neuen Jahr');
  return next is(tests.beitrag(v_a, v_j), 19000, 'über die Nachfolge');
  return next is(tests.beitraege(v_b, v_j), 0, 'Bert hat im Jahr nach seinem Austritt keine');
end; $f$;

/** Befund der Prüfung: Ein später geplanter Paar-Wechsel hinterlässt beim Auflösen keine Lücke. */
create or replace function tests.test_paar_aufloesen_spaeter_geplant()
returns setof text language plpgsql as $f$
declare v record; t record; a record; b record; v_erw uuid := tests.beitragsart(19000); v_ma uuid; v_mb uuid; v_g uuid;
        v_j integer := tests.jahr();
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  perform tests.zuordnen(a.person_id, v_erw);
  perform tests.zuordnen(b.person_id, v_erw);
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);

  perform tests.act_as(v.auth_id);
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar, jsonb_build_object('ab', make_date(v_j + 2, 1, 1)));
  perform public.beitragsgemeinschaft_aufloesen(v_g);
  perform set_config('role', 'postgres', true);

  return next is(tests.art_am(a.person_id, make_date(v_j + 2, 1, 1)), v_erw, 'Nach dem Auflösen gilt die bisherige Art weiter');
  return next is((select gueltig_bis from public.beitragszuordnungen where mitgliedschaft_id = v_ma), null,
    'bis auf Weiteres');
end; $f$;

/** Von Hand auflösen: Ab dem nächsten 01.01. die Nachfolge, beide bekommen sie. */
create or replace function tests.test_paar_aufloesen_von_hand()
returns setof text language plpgsql as $f$
declare v record; t record; a record; b record; v_ma uuid; v_mb uuid; v_g uuid;
        v_jan date := make_date(tests.jahr() + 1, 1, 1);
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);

  perform tests.act_as(v.auth_id);
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform public.beitragsgemeinschaft_aufloesen(v_g);
  return next throws_ok($$ select public.beitragsgemeinschaft_aufloesen(gen_random_uuid()) $$,
    'P0002', null, 'Eine unbekannte Gemeinschaft wird gemeldet');
  perform set_config('role', 'postgres', true);

  return next is(tests.art_am(a.person_id, private.heute()), t.paar, 'Im laufenden Jahr bleibt die Paar-Art');
  return next is(tests.art_am(a.person_id, v_jan), t.nachfolge, 'Anna hat ab dem 01.01. die Nachfolge');
  return next is(tests.art_am(b.person_id, v_jan), t.nachfolge, 'Bert auch');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 13: Schlüssel
-- ---------------------------------------------------------------------------

create or replace function tests.test_schluessel_ja_und_nein()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_ma uuid; v_mb uuid; v_f record; v_h record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform public.schluessel_setzen(v_mb, true, true);
  return next throws_ok(format($$ select public.schluessel_setzen(%L, true) $$, v_ma),
    '23514', 'Die Mitgliedschaft hat schon einen Schlüssel.', 'Zweimal ja geht nicht');
  return next throws_ok(format($$ select public.schluessel_setzen(%L, null) $$, v_ma),
    '22023', null, 'Ohne Angabe geht nicht');
  perform set_config('role', 'postgres', true);

  select * into v_f from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand';
  return next is(array[v_f.betrag_cent::text, v_f.bezeichnung, v_f.person_id::text],
    array['5000', 'Schlüsselpfand', a.person_id::text], '„ja“ erzeugt die Pfandforderung über 50,00 €');
  return next is((select count(*)::integer from public.forderungen where mitgliedschaft_id = v_mb), 0,
    'mit p_ohne_forderung keine');
  return next ok((select schluessel from public.mitgliedschaften where id = v_mb), 'Der Schlüssel steht trotzdem');

  -- „nein“ bei unbezahltem Pfand: Storno, kein Hinweis.
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, false);
  return next throws_ok(format($$ select public.schluessel_setzen(%L, false) $$, v_ma),
    '23514', 'Die Mitgliedschaft hat keinen Schlüssel.', 'Zweimal nein geht nicht');
  return next is((select count(*)::integer from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma), 0,
    'Kein Hinweis bei unbezahltem Pfand');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is not null from public.forderungen where id = v_f.id),
    '„nein“ storniert das unbezahlte Pfand');
  return next is((select array[schluessel::text, coalesce(pfand_rueckgabe_am::text, '-')]
                    from public.mitgliedschaften where id = v_ma), array['false', '-'],
    'Der Schlüssel ist zurück, ohne Hinweis');

  -- „nein“ im Altbestand (p_ohne_forderung): Das Pfand ist vor der App
  -- bezahlt und wird zurückgezahlt (Berichtigung von Lucas zu Frage 1).
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_mb, false);
  select * into v_h from public.pfand_hinweise() x where x.mitgliedschaft_id = v_mb;
  perform set_config('role', 'postgres', true);
  return next is(array[v_h.art, v_h.betrag_cent::text], array['zurueckzahlen', '5000'],
    'Altbestand gibt den Schlüssel zurück: Hinweis zurückzahlen in Höhe der Einstellung');
  return next ok((select pfand_vor_app from public.mitgliedschaften where id = v_mb),
    'p_ohne_forderung hat sich gemerkt: Pfand vor der App bezahlt');
  return next ok(not (select pfand_vor_app from public.mitgliedschaften where id = v_ma),
    'ein „ja“ mit Forderung nicht');

  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_mb);
  perform set_config('role', 'postgres', true);
  return next ok(not (select pfand_vor_app from public.mitgliedschaften where id = v_mb),
    'Abhaken leert pfand_vor_app');
end; $f$;

/** Bezahltes Pfand: Hinweis statt Storno; Abhaken schließt ihn. */
create or replace function tests.test_schluessel_bezahltes_pfand()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid; v_f uuid; h record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform set_config('role', 'postgres', true);
  v_f := (select id from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand');
  -- Paket 4: eine echte Zahlung statt des nachgestellten forderung_bezahlt.
  perform tests.bezahlen(v_f);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.pfand_erledigen(%L) $$, v_ma),
    '23514', 'Zu dieser Mitgliedschaft gibt es keinen offenen Hinweis zum Pfand.', 'Ohne Hinweis nichts abzuhaken');
  perform public.schluessel_setzen(v_ma, false);
  select * into h from public.pfand_hinweise() x where x.mitgliedschaft_id = v_ma;
  perform set_config('role', 'postgres', true);

  return next ok((select storniert_am is null from public.forderungen where id = v_f), 'Das bezahlte Pfand bleibt');
  return next is(array[h.person_id::text, h.betrag_cent::text, h.seit::text],
    array[a.person_id::text, '5000', private.heute()::text], 'Der Hinweis zum Auszahlen steht');

  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_ma);
  return next is((select count(*)::integer from public.pfand_hinweise() x where x.mitgliedschaft_id = v_ma), 0,
    'Abhaken schließt den Hinweis');
  perform set_config('role', 'postgres', true);
  return next ok((select pfand_erledigt_am is not null and not schluessel from public.mitgliedschaften where id = v_ma),
    'mit Zeitpunkt');
end; $f$;

/**
 * Entscheidung von Lucas zu Frage 1 mit Berichtigung: Austritt mit Schlüssel
 * ergibt immer einen Hinweis. Altbestand (Pfand vor der App bezahlt):
 * zurückzahlen. Gefordert, nie bezahlt, storniert: zurückfordern mit 0.
 */
create or replace function tests.test_schluessel_austritt_immer_hinweis()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_ma uuid; v_mb uuid; ha record; hb record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Unbezahlt') limit 1;
  select * into b from tests.person('Altbestand') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform public.schluessel_setzen(v_mb, true, true);
  perform set_config('role', 'postgres', true);
  update public.mitgliedschaften set ende = private.heute() - 1 where id in (v_ma, v_mb);
  perform private.austritte_lauf();

  perform tests.act_as(v.auth_id);
  select * into ha from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma;
  select * into hb from public.pfand_hinweise() h where h.mitgliedschaft_id = v_mb;
  perform set_config('role', 'postgres', true);
  return next is(array[ha.art, ha.betrag_cent::text], array['zurueckfordern', '0'],
    'Gefordert und unbezahlt: storniert, Hinweis den Schlüssel zurückzufordern, Betrag 0');
  return next ok((select storniert_am is not null from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand'),
    'das Pfand ist storniert');
  return next is(array[hb.art, hb.betrag_cent::text], array['zurueckzahlen', '5000'],
    'Altbestand tritt aus: Hinweis zurückzahlen in Höhe der Einstellung (Berichtigung von Lucas)');

  perform tests.act_as(v.auth_id);
  perform public.pfand_erledigen(v_ma);
  perform set_config('role', 'postgres', true);
  return next is((select schluessel from public.mitgliedschaften where id = v_ma), false,
    'Abhaken setzt den Schlüssel auch nach dem Ende auf nein');
end; $f$;

/** Austritt mit bezahltem Pfand: Hinweis zurückzahlen mit Betrag. */
create or replace function tests.test_schluessel_austritt_bezahlt()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid; h record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Bezahlt') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform set_config('role', 'postgres', true);
  -- Paket 4: eine echte Zahlung statt des nachgestellten forderung_bezahlt.
  perform tests.bezahlen((select id from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand'));
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_ma;
  perform private.austritte_lauf();
  perform tests.act_as(v.auth_id);
  select * into h from public.pfand_hinweise() x where x.mitgliedschaft_id = v_ma;
  perform set_config('role', 'postgres', true);
  return next is(array[h.art, h.betrag_cent::text], array['zurueckzahlen', '5000'], 'Hinweis: 50,00 € zurückzahlen');
end; $f$;

/** Entscheidung von Lucas zu Frage 2: Wieder ein Schlüssel bei offenem Hinweis, ohne neue Forderung. */
create or replace function tests.test_schluessel_wieder_ja_bei_offenem_hinweis()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Wieder') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform set_config('role', 'postgres', true);
  -- Paket 4: eine echte Zahlung statt des nachgestellten forderung_bezahlt.
  perform tests.bezahlen((select id from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand'));
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, false);
  return next is((select count(*)::integer from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma), 1,
    'Nach der Rückgabe ist der Hinweis offen');
  perform public.schluessel_setzen(v_ma, true);
  return next is((select count(*)::integer from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma), 0,
    'Wieder ein Schlüssel: Der Hinweis entfällt');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.forderungen where mitgliedschaft_id = v_ma and art = 'schluesselpfand'), 1,
    'und es entsteht kein zweites Pfand');
  return next ok((select schluessel from public.mitgliedschaften where id = v_ma), 'Der Schlüssel steht auf ja');
end; $f$;

/** Austritt mit Schlüssel erzeugt den Hinweis; Abhaken schließt ihn und nimmt den Schlüssel. */
create or replace function tests.test_schluessel_austritt()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  update public.mitgliedschaften set schluessel = true, ende = private.heute() - 1 where id = v_ma;
  perform private.austritte_lauf();

  perform tests.act_as(v.auth_id);
  return next is((select count(*)::integer from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma), 1,
    'Der Austritt mit Schlüssel erzeugt den Hinweis');
  return next throws_ok(format($$ select public.schluessel_setzen(%L, false) $$, v_ma),
    '23514', null, 'Nach dem Ende nur noch abhaken');
  perform public.pfand_erledigen(v_ma);
  return next is((select count(*)::integer from public.pfand_hinweise() h where h.mitgliedschaft_id = v_ma), 0,
    'Abhaken schließt ihn');
  perform set_config('role', 'postgres', true);
  return next is((select schluessel from public.mitgliedschaften where id = v_ma), false, 'und der Schlüssel ist zurück');
end; $f$;

/** Aus alt/38_verwaltungsprotokoll.sql: Eine Forderung von Hand steht im Protokoll, wenn sie eine andere Person betrifft, die eigene nicht. */
create or replace function tests.test_forderung_protokoll_fremd_und_eigen()
returns setof text language plpgsql as $f$
declare v record; a record; v_ma uuid; v_mv uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mv := tests.mitgliedschaft(v.person_id);
  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_ma, true);
  perform public.schluessel_setzen(v_mv, true);
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.protokoll
                   where tabelle = 'forderungen' and betrifft_id = a.person_id and aktion = 'angelegt'), 1,
    'Das Pfand für Anna steht im Protokoll');
  return next is((select count(*)::integer from public.protokoll
                   where tabelle = 'forderungen' and betrifft_id = v.person_id), 0,
    'das eigene des Vorstands nicht');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Beitragsgemeinschaft und des Schlüssels sind eingespielt');
select * from extensions.finish();
