-- ===========================================================================
-- Gastgebühr (Spezifikation Paket 5, Abschnitt 7)
--
-- Pflichtpunkte aus Abschnitt 8:
--   16  je Gast eine Forderung, belegung_id, faellig_ab, Zahler:
--       test_gastgebuehr_je_gast, test_gastgebuehr_kind_zahlt_elternteil
--   17  weniger Gäste und Storno vor Spielbeginn stornieren, nach
--       Spielbeginn bleibt sie: test_gastgebuehr_folgt_der_besetzung,
--       test_gastgebuehr_nach_spielbeginn (Verdrängen: 18_platzverwaltung.sql)
--   18  im Einzug oder bezahlt bleibt sie, die Verwaltung erfährt es:
--       test_gastgebuehr_im_einzug, test_gastgebuehr_bezahlt
--   19  vor dem Spieltag nicht einziehbar: test_gastgebuehr_je_gast
--       (Umsetzen: 18_platzverwaltung.sql)
--   20  Einstellung 0: test_gastgebuehr_null
--
-- Übernommen aus alt/06_mitspieler_gesucht.sql (Gastgebühr) und
-- alt/05_meine_buchungen.sql (Austragen storniert die Gebühr).
-- ===========================================================================

/** Die nicht stornierten Gastgebühren einer Belegung. */
create or replace function tests.gastgebuehren(p_belegung uuid)
returns integer
language sql as $f$
  select count(*)::integer from public.forderungen
   where belegung_id = p_belegung and art = 'gastgebuehr' and storniert_am is null;
$f$;

/** Pflichtpunkte 16 und 19 (Teil), alt/06. */
create or replace function tests.test_gastgebuehr_je_gast()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; s1 timestamptz := tests.slot(2, 10); v_f record;
        x_0 uuid := tests.platz();
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, s1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);

  return next is(tests.gastgebuehren(v_id), 3, 'Je Gast entsteht eine Forderung');
  return next is((select sum(betrag_cent)::integer from public.forderungen where belegung_id = v_id), 3000,
    'zusammen 30,00 Euro bei 10,00 Euro Gastgebühr');
  select * into v_f from public.forderungen where belegung_id = v_id limit 1;
  return next is(row(v_f.person_id, v_f.mitgliedschaft_id, v_f.faellig_ab, v_f.zeitraum, v_f.bezeichnung)::text,
    row(a.person_id, private.mitgliedschaft_am(a.person_id), private.heute() + 2, null::text,
        'Gastgebühr ' || private.belegung_text(v_id))::text,
    'für den Bucher und seine Mitgliedschaft, fällig am Spieltag, ohne Zeitraum, mit dem Termin in der Bezeichnung');
  return next ok(not private.forderung_einziehbar(v_f.id), 'Vor dem Spieltag ist sie nicht einziehbar');
end; $f$;

/** Pflichtpunkt 16: Bucht ein Kind mit Gast, zahlt der Elternteil. */
create or replace function tests.test_gastgebuehr_kind_zahlt_elternteil()
returns setof text language plpgsql as $f$
declare el record; k record; v_id uuid; v_f uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id) limit 1;
  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);

  select id into v_f from public.forderungen where belegung_id = v_id;
  return next is((select person_id from public.forderungen where id = v_f), k.person_id, 'Die Forderung steht beim Kind');
  return next is(private.forderung_zahler(v_f), el.person_id, 'zahlbar vom Zahler der Mitgliedschaft, dem Elternteil');
end; $f$;

/** Pflichtpunkt 17 (Teil), alt/06 und alt/05. */
create or replace function tests.test_gastgebuehr_folgt_der_besetzung()
returns setof text language plpgsql as $f$
declare a record; b record; v_tausch uuid; v_storno uuid; v_aus uuid; v_platz uuid := tests.platz();
        x_0 timestamptz := tests.slot(2, 10); x_1 timestamptz := tests.slot(2, 12); x_2 timestamptz := tests.slot(2, 14);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_tausch := public.buchung_anlegen(v_platz, x_0, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  v_storno := public.buchung_anlegen(v_platz, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  v_aus := public.buchung_anlegen(v_platz, x_2, 'doppel', array[b.person_id], array['Gast']);
  perform public.buchung_mitspieler_setzen(v_tausch, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform public.buchung_stornieren(v_storno);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  perform public.buchung_austragen(v_aus);
  perform set_config('role', 'postgres', true);

  return next is(tests.gastgebuehren(v_tausch), 2, 'Ein Gast weniger heißt eine Forderung weniger');
  return next is((select storno_grund from public.forderungen where belegung_id = v_tausch and storniert_am is not null),
    'Gast ausgetragen', 'mit Grund');
  return next is(tests.gastgebuehren(v_storno), 0, 'Wer vor Spielbeginn storniert, zahlt die Gastgebühr nicht');
  return next is((select storno_grund from public.forderungen where belegung_id = v_storno), 'Buchung storniert', 'mit Grund');
  return next is(tests.gastgebuehren(v_aus), 0, 'Trägt sich ein Mitspieler aus, ist die Gastgebühr storniert');

  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_tausch, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast D']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_tausch), 3, 'Mehr Gäste, mehr Forderungen');
end; $f$;

/** Pflichtpunkt 17 (Teil): nach Spielbeginn bleibt sie, außer volle Rechte ändern die Besetzung. */
create or replace function tests.test_gastgebuehr_nach_spielbeginn()
returns setof text language plpgsql as $f$
declare a record; pw record; v record; v_storno uuid; v_tausch uuid; v_platz uuid := tests.platz();
        v_beginn timestamptz := date_trunc('minute', now()) - interval '10 minutes';
        x_0 timestamptz := tests.slot(2, 10); x_1 timestamptz := tests.slot(2, 12);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  -- Angelegt vor Spielbeginn, also mit Gebühr; danach ist der Beginn vorbei.
  perform tests.act_as(a.auth_id);
  v_storno := public.buchung_anlegen(v_platz, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  v_tausch := public.buchung_anlegen(v_platz, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  update public.belegungen set zeit = tstzrange(v_beginn, v_beginn + interval '1 hour', '[)') where id = v_storno;
  update public.belegungen set zeit = tstzrange(v_beginn - interval '1 hour', v_beginn, '[)') where id = v_tausch;

  perform tests.act_as(pw.auth_id);
  perform public.buchung_stornieren(v_storno, 'Platz unbespielbar');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_storno), 1, 'Nach Spielbeginn bleibt die Gastgebühr stehen, auch beim Storno der Verwaltung');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_tausch, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_tausch), 2, 'Ändert der Vorstand die Besetzung nach Spielbeginn, folgt die Gebühr');
end; $f$;

/** Pflichtpunkt 18: im Einzug. */
create or replace function tests.test_gastgebuehr_im_einzug()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_f uuid; v_einzug uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  perform tests.mandat(a.person_id);
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  -- Für den Test schon fällig, damit sie in einen Einzug kommt.
  select id into v_f from public.forderungen where belegung_id = v_id;
  update public.forderungen set faellig_ab = private.heute() where id = v_f;
  v_einzug := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  perform tests.einreichen(v_einzug);
  return next is(private.forderung_stand(v_f), 'im_einzug', 'Die Gebühr steckt in einer eingereichten Lastschrift');

  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_stornieren(%L)', v_id), 'Das Storno gelingt trotzdem');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die Gebühr bleibt stehen');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = a.person_id) > 0,
    true, 'Die Verwaltung bekommt storno_offen');
end; $f$;

/** Pflichtpunkt 18: bezahlt. */
create or replace function tests.test_gastgebuehr_bezahlt()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_f uuid; v_text text;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  -- Die älteste bezahlt, die übrigen offen: abgebaut wird eine offene.
  select id into v_f from public.forderungen where belegung_id = v_id order by angelegt_am, id limit 1;
  perform tests.bezahlen(v_f);

  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, ''{}''::uuid[], array[''Gast A'', ''Gast B''])', v_id),
    'Einen Gast austragen gelingt');
  perform set_config('role', 'postgres', true);
  return next is((select storniert_am is null from public.forderungen where id = v_f), true, 'Erst wird die offene storniert, die bezahlte bleibt');

  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_stornieren(%L)', v_id), 'Auch das Storno gelingt');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die bezahlte Gebühr bleibt stehen');
  select text into v_text from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and betrifft_id = a.person_id limit 1;
  return next is(v_text, format('Die Gastgebühr von %s für %s ist bezahlt, der Gast spielt aber nicht mit. Bitte von Hand ausgleichen.',
                                private.person_name(a.person_id), private.belegung_text(v_id)),
    'Die Verwaltung bekommt gastgebuehr_pruefen');
end; $f$;

/** Pflichtpunkt 20. */
create or replace function tests.test_gastgebuehr_null()
returns setof text language plpgsql as $f$
declare a record; v_alt uuid; v_neu uuid; v_platz uuid := tests.platz();
        x_0 timestamptz := tests.slot(2, 10); x_1 timestamptz := tests.slot(2, 12);
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_alt := public.buchung_anlegen(v_platz, x_0, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);

  update public.einstellungen set wert = '0' where schluessel = 'buchung.gastgebuehr_cent';
  perform tests.act_as(a.auth_id);
  v_neu := public.buchung_anlegen(v_platz, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform public.buchung_mitspieler_setzen(v_alt, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.forderungen where belegung_id = v_neu), 0, 'Bei Gebühr 0 entsteht nichts');
  return next is(tests.gastgebuehren(v_alt), 2, 'bestehende werden beim Austragen trotzdem storniert');
end; $f$;

/** Die Gastgebühr hängt nur an Buchungen; eine Sperrung hat keine. */
create or replace function tests.test_gastgebuehr_doppelt_nie()
returns setof text language plpgsql as $f$
declare a record; v_id uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform private.gastgebuehr_abgleichen(v_id);
  perform private.gastgebuehr_abgleichen(v_id);
  return next is(tests.gastgebuehren(v_id), 3, 'Wiederholter Abgleich legt nichts doppelt an');
  return next is((select count(*)::integer from public.forderungen where belegung_id = v_id), 3, 'und storniert nichts');
end; $f$;

/**
 * alt/31_forderungen_doppelt.sql: eine Gastgebühr in einer Lastschrift im
 * Entwurf wird storniert und herausgenommen; in einer erzeugten Bankdatei
 * bleibt sie stehen, die übrigen werden storniert.
 */
create or replace function tests.test_gastgebuehr_im_entwurf_und_in_der_datei()
returns setof text language plpgsql as $f$
declare a record; b record; v_entwurf uuid; v_datei uuid; v_f1 uuid; v_f2 uuid; v_e1 uuid; v_e2 uuid;
        x_p uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10); x_2 timestamptz := tests.slot(2, 12);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.mandat(a.person_id);
  perform tests.act_as(a.auth_id);
  v_entwurf := public.buchung_anlegen(x_p, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  v_datei := public.buchung_anlegen(x_p, x_2, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);

  -- Je eine Gebühr schon fällig und in einem Einzug.
  select id into v_f1 from public.forderungen where belegung_id = v_entwurf;
  update public.forderungen set faellig_ab = private.heute() where id = v_f1;
  v_e1 := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  select id into v_f2 from public.forderungen where belegung_id = v_datei order by angelegt_am, id limit 1;
  update public.forderungen set faellig_ab = private.heute() where id = v_f2;
  v_e2 := tests.einzug(private.fruehester_einzugstag() + 7, array['gastgebuehr']::public.forderungsart[]);
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/' || v_e2 || '.xml' where id = v_e2;
  return next is(array[private.forderung_stand(v_f1), private.forderung_stand(v_f2)], array['angekuendigt', 'angekuendigt'],
    'Beide Gebühren sind angekündigt');

  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_datei, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_datei), 3, 'Angekündigte Gebühren entstehen beim Speichern nicht noch einmal');
  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_entwurf, array[b.person_id], '{}'::text[]);
  perform public.buchung_stornieren(v_datei, 'Regen');
  perform set_config('role', 'postgres', true);

  return next ok((select storniert_am is not null from public.forderungen where id = v_f1), 'Die Gebühr im Entwurf ist storniert');
  return next ok(not exists (select 1 from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
                             where x.forderung_id = v_f1 and x.gilt and l.stand <> 'verworfen'),
    'und steckt in keiner Lastschrift mehr (die einzige ist verworfen)');
  return next ok((select storniert_am is null from public.forderungen where id = v_f2), 'Eine Gebühr in der Bankdatei bleibt stehen');
  return next is(tests.gastgebuehren(v_datei), 1, 'die beiden übrigen sind storniert');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = a.person_id),
    'Die Verwaltung bekommt storno_offen');
end; $f$;

/** Befund migrations-pruefer: Umsetzen ändert eine Gebühr in einer erzeugten Bankdatei nicht mehr. */
create or replace function tests.test_umsetzen_gebuehr_in_der_datei_bleibt()
returns setof text language plpgsql as $f$
declare a record; pw record; v_b uuid; v_f uuid; v_e uuid; v_vorher record;
        x_p uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10); x_2 timestamptz := tests.slot(9, 10);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.mandat(a.person_id);
  perform tests.act_as(a.auth_id);
  v_b := public.buchung_anlegen(x_p, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  select id into v_f from public.forderungen where belegung_id = v_b;
  update public.forderungen set faellig_ab = private.heute() where id = v_f;
  v_e := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/' || v_e || '.xml' where id = v_e;
  select bezeichnung, faellig_ab into v_vorher from public.forderungen where id = v_f;
  perform tests.act_as(pw.auth_id);
  perform public.buchung_umsetzen(v_b, x_p, x_2, 'Regen');
  perform set_config('role', 'postgres', true);
  return next is((select bezeichnung from public.forderungen where id = v_f), v_vorher.bezeichnung,
    'Die Bezeichnung einer Gebühr in der Bankdatei bleibt');
  return next is((select faellig_ab from public.forderungen where id = v_f), v_vorher.faellig_ab, 'ebenso ihre Fälligkeit');
end; $f$;

/** Befund pruefer: gastgebuehr_pruefen kennt seine Belegung und kommt je Belegung einmal. */
create or replace function tests.test_gastgebuehr_pruefen_einmal()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_id uuid; v_f uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  select id into v_f from public.forderungen where belegung_id = v_id;
  perform tests.bezahlen(v_f);
  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[b.person_id], '{}'::text[]);
  perform public.buchung_mitspieler_setzen(v_id, array[c.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and betrifft_id = a.person_id),
    'Die Verwaltung bekommt gastgebuehr_pruefen');
  return next ok(not exists (select 1 from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and betrifft_id = a.person_id
                              and belegung_id is distinct from v_id), 'mit der Belegung');
  return next is((select max(n)::integer from (select count(*) n from public.benachrichtigungen
                   where art = 'gastgebuehr_pruefen' and belegung_id = v_id group by empfaenger_id) x), 1,
    'Ein weiterer Abgleich meldet dieselbe Gebühr nicht noch einmal');
end; $f$;

/** Frage 3: Eine erlassene überzählige Gastgebühr bleibt still. */
create or replace function tests.test_gastgebuehr_erlassen_bleibt_still()
returns setof text language plpgsql as $f$
declare a record; b record; v_id uuid; v_f uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  select id into v_f from public.forderungen where belegung_id = v_id;
  perform tests.bezahlen(v_f, 'erlass');

  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[b.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die erlassene Gebühr bleibt stehen');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and belegung_id = v_id), 0,
    'die Verwaltung bekommt kein gastgebuehr_pruefen, es ist nichts auszugleichen');
end; $f$;

/** Frage 5: Nach einem Austritt gilt die Mitgliedschaft vom Spieltag. */
create or replace function tests.test_gastgebuehr_mitgliedschaft_vom_spieltag()
returns setof text language plpgsql as $f$
declare x record; v record; v_id uuid; v_mitgl uuid;
begin
  select * into x from tests.person('Ausgetreten') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(-3, 10), x.person_id, 'einzel', array[v.person_id]);
  select id into v_mitgl from public.mitgliedschaften where person_id = x.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_mitgl;

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  return next is((select mitgliedschaft_id from public.forderungen where belegung_id = v_id and art = 'gastgebuehr'), v_mitgl,
    'Die Gastgebühr gehört zur Mitgliedschaft vom Spieltag, nicht zu der von heute');
end; $f$;

/** Frage 6, aus alt/37_umlaute.sql (d): die Bezeichnung der Gastgebühr schreibt den Umlaut. */
create or replace function tests.test_gastgebuehr_umlaut()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  return next ok((select bezeichnung from public.forderungen where belegung_id = v_id and art = 'gastgebuehr') like 'Gastgebühr %',
    'Gastgebühr mit Umlaut');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Gastgebühr sind eingespielt');
select * from extensions.finish();
