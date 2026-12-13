-- ===========================================================================
-- Gastgebühr (Spezifikation Paket 5, Abschnitt 7)
--
-- Entscheidung von Lucas vom 09.12.2026: Die Gastgebühr entsteht erst mit
-- Spielbeginn, durch den Lauf private.gastgebuehren_erzeugen (pg_cron alle
-- 15 Minuten), einmal je Buchung. Bis dahin berührt keine Änderung eine
-- Forderung. Danach gleicht private.gastgebuehr_abgleichen nur noch ab, wenn
-- jemand mit vollen Rechten die Besetzung berichtigt.
--
-- Pflichtpunkte aus Abschnitt 8 und der Entscheidung:
--   vor Spielbeginn keine Forderung: test_gastgebuehr_vor_spielbeginn_keine
--   Gast vor Beginn ausgetragen, Buchung storniert, danach keine:
--       test_gastgebuehr_vor_beginn_geaendert
--   Lauf je Gast genau eine, zweimal ohne Doppel: test_gastgebuehr_lauf_je_gast,
--       test_gastgebuehr_doppelt_nie
--   vom Vorstand storniert, entsteht nicht neu: test_gastgebuehr_storniert_nicht_neu
--   Gebühr 0: test_gastgebuehr_null
--   Berichtigung durch den Vorstand nach dem Lauf (Gast dazu, Gast weg,
--       Bankdatei): test_gastgebuehr_berichtigung, test_gastgebuehr_im_einzug,
--       test_gastgebuehr_im_entwurf_und_in_der_datei, test_gastgebuehr_bezahlt
--   Platzwart ändert nach Beginn nichts: test_gastgebuehr_platzwart_nach_beginn
--   Zahler: test_gastgebuehr_kind_zahlt_elternteil
--
-- Übernommen aus alt/06_mitspieler_gesucht.sql (Gastgebühr),
-- alt/05_meine_buchungen.sql (Austragen), alt/31_forderungen_doppelt.sql und
-- alt/37_umlaute.sql (Umlaut).
-- ===========================================================================

/** Die nicht stornierten Gastgebühren einer Belegung. */
create or replace function tests.gastgebuehren(p_belegung uuid)
returns integer
language sql as $f$
  select count(*)::integer from public.forderungen
   where belegung_id = p_belegung and art = 'gastgebuehr' and storniert_am is null;
$f$;

/** Alle Forderungen einer Belegung, auch stornierte. */
create or replace function tests.forderungen_der_belegung(p_belegung uuid)
returns integer
language sql as $f$
  select count(*)::integer from public.forderungen where belegung_id = p_belegung;
$f$;

/** Lässt eine Buchung vor 10 Minuten beginnen; eine Stunde lang. */
create or replace function tests.spielbeginn(p_belegung uuid)
returns void
language sql as $f$
  update public.belegungen
     set zeit = tstzrange(date_trunc('minute', now()) - interval '10 minutes',
                          date_trunc('minute', now()) + interval '50 minutes', '[)')
   where id = p_belegung;
$f$;

/** Der Lauf, wie pg_cron ihn startet. */
create or replace function tests.lauf()
returns integer
language plpgsql as $f$
begin
  return private.gastgebuehren_erzeugen();
end; $f$;

-- ---------------------------------------------------------------------------
-- Vor Spielbeginn
-- ---------------------------------------------------------------------------

create or replace function tests.test_gastgebuehr_vor_spielbeginn_keine()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  return next is(tests.forderungen_der_belegung(v_id), 0, 'Beim Buchen mit Gästen entsteht keine Forderung');
  perform tests.lauf();
  return next is(tests.forderungen_der_belegung(v_id), 0, 'auch der Lauf erzeugt vor Spielbeginn nichts');
  return next ok((select gastgebuehr_am is null from public.belegungen where id = v_id), 'gastgebuehr_am bleibt leer');
  return next is((select r.gastgebuehr_cent from public.buchungsregeln() r), 1000, 'Den Hinweis beim Buchen gibt buchungsregeln');
end; $f$;

/** Pflichtpunkt: Gast vor Beginn ausgetragen oder Buchung storniert, danach keine Forderung (alt/06, alt/05). */
create or replace function tests.test_gastgebuehr_vor_beginn_geaendert()
returns setof text language plpgsql as $f$
declare a1 record; a2 record; a3 record; a4 record; b record; pw record; v_tausch uuid; v_storno uuid; v_aus uuid; v_laeuft uuid;
        v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz(); v_p4 uuid := tests.platz();
        x_0 timestamptz := tests.slot(2, 10);
begin
  select * into a1 from tests.person() limit 1;
  select * into a2 from tests.person() limit 1;
  select * into a3 from tests.person() limit 1;
  select * into a4 from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(a1.auth_id);
  v_tausch := public.buchung_anlegen(v_p1, x_0, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform public.buchung_mitspieler_setzen(v_tausch, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a2.auth_id);
  v_storno := public.buchung_anlegen(v_p2, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  perform public.buchung_stornieren(v_storno);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a3.auth_id);
  v_aus := public.buchung_anlegen(v_p3, x_0, 'doppel', array[b.person_id], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  perform public.buchung_austragen(v_aus);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a4.auth_id);
  v_laeuft := public.buchung_anlegen(v_p4, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_tausch);
  perform tests.spielbeginn(v_storno);
  perform tests.spielbeginn(v_aus);
  perform tests.spielbeginn(v_laeuft);
  -- Eine laufende Buchung, storniert, bevor der Lauf sie erfasst.
  perform tests.act_as(pw.auth_id);
  perform public.buchung_stornieren(v_laeuft, 'Platz unbespielbar');
  perform set_config('role', 'postgres', true);

  perform tests.lauf();
  return next is(tests.gastgebuehren(v_tausch), 2, 'Ein Gast vor Beginn ausgetragen: eine Forderung weniger');
  return next is(tests.forderungen_der_belegung(v_tausch), 2, 'und keine stornierte');
  return next is(tests.forderungen_der_belegung(v_storno), 0, 'Wer vor Spielbeginn storniert, zahlt keine Gastgebühr');
  return next is(tests.forderungen_der_belegung(v_aus), 0, 'Trägt sich ein Mitspieler aus, entsteht keine');
  return next is(tests.forderungen_der_belegung(v_laeuft), 0, 'Eine laufende Buchung, storniert vor dem Lauf, bekommt keine');
end; $f$;

-- ---------------------------------------------------------------------------
-- Der Lauf
-- ---------------------------------------------------------------------------

/** Pflichtpunkte 16 und 19 (Teil), alt/06: je Gast eine, zweimal ohne Doppel. */
create or replace function tests.test_gastgebuehr_lauf_je_gast()
returns setof text language plpgsql as $f$
declare a record; a2 record; c record; v_id uuid; v_ohne uuid; v_f record; v_tag date; v_vorher timestamptz;
        x_0 uuid := tests.platz(); x_1 uuid := tests.platz(); s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into a2 from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, s1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a2.auth_id);
  v_ohne := public.buchung_anlegen(x_1, s1, 'einzel', '{}'::uuid[], array['Gast']);
  perform public.buchung_mitspieler_setzen(v_ohne, array[c.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.spielbeginn(v_ohne);
  v_tag := (select (lower(zeit) at time zone 'Europe/Berlin')::date from public.belegungen where id = v_id);

  perform tests.lauf();
  return next is(tests.gastgebuehren(v_id), 3, 'Der Lauf legt je Gast eine Forderung an');
  return next is((select sum(betrag_cent)::integer from public.forderungen where belegung_id = v_id), 3000,
    'zusammen 30,00 Euro bei 10,00 Euro Gastgebühr');
  select * into v_f from public.forderungen where belegung_id = v_id limit 1;
  return next is(row(v_f.person_id, v_f.mitgliedschaft_id, v_f.faellig_ab, v_f.zeitraum, v_f.bezeichnung)::text,
    row(a.person_id, private.mitgliedschaft_am(a.person_id, v_tag), v_tag, null::text,
        'Gastgebühr ' || private.belegung_text(v_id))::text,
    'für den Bucher und seine Mitgliedschaft vom Spieltag, fällig am Spieltag, ohne Zeitraum, mit dem Termin in der Bezeichnung');
  return next ok((select gastgebuehr_am is not null from public.belegungen where id = v_id), 'gastgebuehr_am ist gesetzt');
  return next ok((select gastgebuehr_am is not null from public.belegungen where id = v_ohne), 'auch bei einer Buchung ohne Gäste');
  return next is(tests.forderungen_der_belegung(v_ohne), 0, 'die keine Forderung hat');

  v_vorher := (select gastgebuehr_am from public.belegungen where id = v_id);
  perform tests.lauf();
  return next is(tests.forderungen_der_belegung(v_id), 3, 'Ein zweiter Lauf legt nichts doppelt an');
  return next is((select gastgebuehr_am from public.belegungen where id = v_id), v_vorher, 'und lässt gastgebuehr_am stehen');
end; $f$;

/** Der Lauf ist eingeplant, nur für den Server, und gastgebuehr_am liest kein Mitglied. */
create or replace function tests.test_gastgebuehr_lauf_cron()
returns setof text language plpgsql as $f$
begin
  return next is((select row(schedule, command)::text from cron.job where jobname = 'gastgebuehren'),
    row('*/15 * * * *', 'select private.gastgebuehren_erzeugen()')::text, 'Der Lauf ist alle 15 Minuten eingeplant');
  return next ok(not has_function_privilege('authenticated', 'private.gastgebuehren_erzeugen()', 'execute'),
    'authenticated startet den Lauf nicht');
  return next ok(not has_function_privilege('anon', 'private.gastgebuehren_erzeugen()', 'execute'), 'anon ebenso wenig');
  return next ok(not has_function_privilege('authenticated', 'private.gastgebuehren_anlegen(uuid, integer)', 'execute')
                 and not has_function_privilege('anon', 'private.gastgebuehren_anlegen(uuid, integer)', 'execute'),
    'gastgebuehren_anlegen führt niemand von außen aus');
  return next ok(not has_column_privilege('authenticated', 'public.belegungen', 'gastgebuehr_am', 'select'),
    'authenticated liest gastgebuehr_am nicht');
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
  perform tests.spielbeginn(v_id);
  perform tests.lauf();

  select id into v_f from public.forderungen where belegung_id = v_id;
  return next is((select person_id from public.forderungen where id = v_f), k.person_id, 'Die Forderung steht beim Kind');
  return next is(private.forderung_zahler(v_f), el.person_id, 'zahlbar vom Zahler der Mitgliedschaft, dem Elternteil');
end; $f$;

/** Pflichtpunkt: Eine vom Vorstand stornierte Gebühr entsteht nicht neu. */
create or replace function tests.test_gastgebuehr_storniert_nicht_neu()
returns setof text language plpgsql as $f$
declare a record; b record; v record; v_id uuid; v_f uuid; v_beginn timestamptz;
        x_0 uuid := tests.platz(); x_2 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', array[b.person_id], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  select id into v_f from public.forderungen where belegung_id = v_id;

  perform tests.act_as(v.auth_id);
  perform public.forderung_stornieren(v_f, 'Gast war Probetraining');
  perform set_config('role', 'postgres', true);
  perform tests.lauf();
  return next is(tests.gastgebuehren(v_id), 0, 'Der nächste Lauf legt sie nicht neu an');
  return next is(tests.forderungen_der_belegung(v_id), 1, 'es bleibt die stornierte');

  -- Befund migrations-pruefer: auch eine spätere Berichtigung nicht.
  v_beginn := (select lower(zeit) from public.belegungen where id = v_id);
  perform tests.act_as(v.auth_id);
  perform public.buchung_umsetzen(v_id, x_2, v_beginn, 'Regen');
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast', 'Gast 2']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Umsetzen und Berichtigung legen die stornierte nicht neu an, nur die für den neuen Gast');
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[b.person_id], array['Gast']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 0, 'Ein Gast weniger baut die für ihn angelegte wieder ab');
  return next is(tests.forderungen_der_belegung(v_id), 2, 'nichts entsteht doppelt');
end; $f$;

/** Pflichtpunkt 20: Gebühr 0. */
create or replace function tests.test_gastgebuehr_null()
returns setof text language plpgsql as $f$
declare a record; a2 record; v record; v_alt uuid; v_neu uuid; v_platz uuid := tests.platz(); v_p2 uuid := tests.platz();
        x_0 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into a2 from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_alt := public.buchung_anlegen(v_platz, x_0, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a2.auth_id);
  v_neu := public.buchung_anlegen(v_p2, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_alt);
  perform tests.lauf();
  update public.einstellungen set wert = '0' where schluessel = 'buchung.gastgebuehr_cent';
  perform tests.spielbeginn(v_neu);
  perform tests.lauf();
  return next is(tests.forderungen_der_belegung(v_neu), 0, 'Bei Gebühr 0 entsteht nichts');
  return next ok((select gastgebuehr_am is not null from public.belegungen where id = v_neu), 'die Buchung ist trotzdem erfasst');

  update public.einstellungen set wert = '1000' where schluessel = 'buchung.gastgebuehr_cent';
  perform tests.lauf();
  return next is(tests.forderungen_der_belegung(v_neu), 0, 'Steigt die Gebühr danach, entsteht für die erfasste Buchung nichts');

  update public.einstellungen set wert = '0' where schluessel = 'buchung.gastgebuehr_cent';
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_alt, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_alt), 2, 'Bestehende werden bei einer Berichtigung trotzdem storniert');
end; $f$;

/** Nichts entsteht doppelt: Lauf, Lauf, Berichtigung, Abgleich. */
create or replace function tests.test_gastgebuehr_doppelt_nie()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  perform tests.lauf();
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform private.gastgebuehr_abgleichen(v_id);
  return next is(tests.gastgebuehren(v_id), 3, 'Lauf, Lauf und Berichtigung legen nichts doppelt an');
  return next is(tests.forderungen_der_belegung(v_id), 3, 'und stornieren nichts');
end; $f$;

-- ---------------------------------------------------------------------------
-- Nach Spielbeginn: Berichtigung nur mit vollen Rechten
-- ---------------------------------------------------------------------------

/** Pflichtpunkt: Berichtigung durch den Vorstand nach dem Lauf, Gast dazu und Gast weg. */
create or replace function tests.test_gastgebuehr_berichtigung()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid; x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  -- Vor dem Lauf ändert auch der Vorstand keine Forderung.
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  return next is(tests.forderungen_der_belegung(v_id), 0, 'Vor dem Lauf entsteht auch durch den Vorstand keine');
  perform tests.lauf();
  return next is(tests.gastgebuehren(v_id), 3, 'Der Lauf nimmt die Besetzung, die dann gilt');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 2, 'Gast weg: eine weniger');
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast E']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 3, 'Gast dazu: eine mehr');
  return next is((select array_agg(distinct storno_grund) from public.forderungen where belegung_id = v_id and storniert_am is not null),
    array['Gast ausgetragen'], 'mit Grund');

  perform tests.act_as(v.auth_id);
  perform public.buchung_stornieren(v_id, 'falsch eingetragen');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 3, 'Ein Storno nach Spielbeginn lässt die Gebühr stehen, auch durch den Vorstand');
end; $f$;

/** Pflichtpunkt: Der Platzwart ändert nach Beginn nichts an der Gebühr. */
create or replace function tests.test_gastgebuehr_platzwart_nach_beginn()
returns setof text language plpgsql as $f$
declare a1 record; a2 record; a3 record; pw record; v record; v_storno uuid; v_um uuid; v_ende uuid; v_text text; v_beginn timestamptz;
        v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz(); v_p4 uuid := tests.platz();
        x_0 timestamptz := tests.slot(2, 10);
begin
  select * into a1 from tests.person() limit 1;
  select * into a2 from tests.person() limit 1;
  select * into a3 from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a1.auth_id);
  v_storno := public.buchung_anlegen(v_p1, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a2.auth_id);
  v_um := public.buchung_anlegen(v_p2, x_0, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a3.auth_id);
  v_ende := public.buchung_anlegen(v_p4, x_0, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_storno);
  perform tests.spielbeginn(v_um);
  -- Schon gespielt.
  update public.belegungen set zeit = tstzrange(tests.slot(-3, 10), tests.slot(-3, 11), '[)') where id = v_ende;
  perform tests.lauf();
  v_text := (select bezeichnung from public.forderungen where belegung_id = v_um);
  v_beginn := (select lower(zeit) from public.belegungen where id = v_um);

  perform tests.act_as(pw.auth_id);
  perform public.buchung_stornieren(v_storno, 'Platz unbespielbar');
  perform public.buchung_umsetzen(v_um, v_p3, v_beginn, 'Regen');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_storno), 1, 'Storniert der Platzwart nach Beginn, bleibt die Gebühr stehen');
  return next is((select bezeichnung from public.forderungen where belegung_id = v_um), v_text,
    'setzt er eine laufende Buchung um, bleibt die Bezeichnung');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_ende, '{}'::uuid[], array['Gast A', 'Gast B']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_ende), 2, 'Der Vorstand berichtigt auch eine vergangene Buchung');
end; $f$;

/** Umsetzen durch den Vorstand nach dem Lauf: die Bezeichnung folgt dem Platz (Pflichtpunkt 19, Teil). */
create or replace function tests.test_gastgebuehr_umsetzen_nach_lauf()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid; v_beginn timestamptz; x_0 uuid := tests.platz(); x_1 uuid := tests.platz();
        s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, s1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  v_beginn := (select lower(zeit) from public.belegungen where id = v_id);
  perform tests.act_as(v.auth_id);
  perform public.buchung_umsetzen(v_id, x_1, v_beginn, 'Regen');
  perform set_config('role', 'postgres', true);
  return next is((select bezeichnung from public.forderungen where belegung_id = v_id), 'Gastgebühr ' || private.belegung_text(v_id),
    'Die Bezeichnung nennt den neuen Platz');
end; $f$;

/** Pflichtpunkt 18: im Einzug; die Berichtigung gelingt, die Verwaltung bekommt storno_offen. */
create or replace function tests.test_gastgebuehr_im_einzug()
returns setof text language plpgsql as $f$
declare a record; v record; b record; v_id uuid; v_f uuid; v_einzug uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into b from tests.person() limit 1;
  perform tests.mandat(a.person_id);
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  select id into v_f from public.forderungen where belegung_id = v_id;
  v_einzug := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  perform tests.einreichen(v_einzug);
  return next is(private.forderung_stand(v_f), 'im_einzug', 'Die Gebühr steckt in einer eingereichten Lastschrift');

  perform tests.act_as(v.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[], ''{}''::text[])', v_id, b.person_id),
    'Die Berichtigung gelingt trotzdem');
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die Gebühr bleibt stehen');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = a.person_id),
    'Die Verwaltung bekommt storno_offen');
end; $f$;

/** Pflichtpunkt 18: bezahlt; erst wird die offene storniert, dann kommt gastgebuehr_pruefen. */
create or replace function tests.test_gastgebuehr_bezahlt()
returns setof text language plpgsql as $f$
declare a record; c record; d record; v record; v_id uuid; v_f uuid; v_text text;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  -- Die älteste bezahlt, die übrigen offen: abgebaut wird eine offene.
  select id into v_f from public.forderungen where belegung_id = v_id order by angelegt_am, id limit 1;
  perform tests.bezahlen(v_f);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, ''{}''::uuid[], array[''Gast A'', ''Gast B''])', v_id),
    'Einen Gast austragen gelingt');
  perform set_config('role', 'postgres', true);
  return next is((select storniert_am is null from public.forderungen where id = v_f), true, 'Erst wird die offene storniert, die bezahlte bleibt');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[c.person_id, d.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die bezahlte Gebühr bleibt stehen');
  select text into v_text from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and betrifft_id = a.person_id limit 1;
  return next is(v_text, format('Die Gastgebühr von %s für %s ist bezahlt, der Gast spielt aber nicht mit. Bitte von Hand ausgleichen.',
                                private.person_name(a.person_id), private.belegung_text(v_id)),
    'Die Verwaltung bekommt gastgebuehr_pruefen');
end; $f$;

/**
 * alt/31_forderungen_doppelt.sql: eine Gastgebühr in einer Lastschrift im
 * Entwurf wird storniert und herausgenommen; in einer erzeugten Bankdatei
 * bleibt sie stehen, die übrigen werden storniert.
 */
create or replace function tests.test_gastgebuehr_im_entwurf_und_in_der_datei()
returns setof text language plpgsql as $f$
declare a record; a2 record; b record; c record; d record; v record; v_entwurf uuid; v_datei uuid; v_f1 uuid; v_f2 uuid; v_e1 uuid; v_e2 uuid;
        x_p uuid := tests.platz(); x_q uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into a2 from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.mandat(a.person_id);
  perform tests.mandat(a2.person_id);
  perform tests.act_as(a.auth_id);
  v_entwurf := public.buchung_anlegen(x_p, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a2.auth_id);
  v_datei := public.buchung_anlegen(x_q, x_1, 'doppel', '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);

  -- Die Gebühr der ersten in einem Einzug im Entwurf ...
  perform tests.spielbeginn(v_entwurf);
  perform tests.lauf();
  select id into v_f1 from public.forderungen where belegung_id = v_entwurf;
  v_e1 := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  -- ... eine der zweiten in einer erzeugten Bankdatei, die übrigen noch nicht fällig.
  perform tests.spielbeginn(v_datei);
  perform tests.lauf();
  select id into v_f2 from public.forderungen where belegung_id = v_datei order by angelegt_am, id limit 1;
  update public.forderungen set faellig_ab = private.heute() + 60 where belegung_id = v_datei and id <> v_f2;
  v_e2 := tests.einzug(private.fruehester_einzugstag() + 7, array['gastgebuehr']::public.forderungsart[]);
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/' || v_e2 || '.xml' where id = v_e2;
  return next is(array[private.forderung_stand(v_f1), private.forderung_stand(v_f2)], array['angekuendigt', 'angekuendigt'],
    'Beide Gebühren sind angekündigt');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_datei, '{}'::uuid[], array['Gast A', 'Gast B', 'Gast C']);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_datei), 3, 'Angekündigte Gebühren entstehen beim Speichern nicht noch einmal');
  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_entwurf, array[b.person_id], '{}'::text[]);
  perform public.buchung_mitspieler_setzen(v_datei, array[c.person_id, d.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);

  return next ok((select storniert_am is not null from public.forderungen where id = v_f1), 'Die Gebühr im Entwurf ist storniert');
  return next ok(not exists (select 1 from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
                             where x.forderung_id = v_f1 and x.gilt and l.stand <> 'verworfen'),
    'und steckt in keiner Lastschrift mehr (die einzige ist verworfen)');
  return next ok((select storniert_am is null from public.forderungen where id = v_f2), 'Eine Gebühr in der Bankdatei bleibt stehen');
  return next is(tests.gastgebuehren(v_datei), 1, 'die beiden übrigen sind storniert');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = a2.person_id),
    'Die Verwaltung bekommt storno_offen');
end; $f$;

/** Befund migrations-pruefer: Umsetzen ändert eine Gebühr in einer erzeugten Bankdatei nicht. */
create or replace function tests.test_umsetzen_gebuehr_in_der_datei_bleibt()
returns setof text language plpgsql as $f$
declare a record; v record; v_b uuid; v_f uuid; v_e uuid; v_vorher record; v_beginn timestamptz;
        x_p uuid := tests.platz(); x_q uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.mandat(a.person_id);
  perform tests.act_as(a.auth_id);
  v_b := public.buchung_anlegen(x_p, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_b);
  perform tests.lauf();
  select id into v_f from public.forderungen where belegung_id = v_b;
  v_e := tests.einzug(null, array['gastgebuehr']::public.forderungsart[]);
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/' || v_e || '.xml' where id = v_e;
  select bezeichnung, faellig_ab into v_vorher from public.forderungen where id = v_f;
  v_beginn := (select lower(zeit) from public.belegungen where id = v_b);
  perform tests.act_as(v.auth_id);
  perform public.buchung_umsetzen(v_b, x_q, v_beginn, 'Regen');
  perform set_config('role', 'postgres', true);
  return next is((select bezeichnung from public.forderungen where id = v_f), v_vorher.bezeichnung,
    'Die Bezeichnung einer Gebühr in der Bankdatei bleibt');
  return next is((select faellig_ab from public.forderungen where id = v_f), v_vorher.faellig_ab, 'ebenso ihre Fälligkeit');
end; $f$;

/** Befund pruefer: gastgebuehr_pruefen kennt seine Belegung und kommt je Belegung einmal. */
create or replace function tests.test_gastgebuehr_pruefen_einmal()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v record; v_id uuid; v_f uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  select id into v_f from public.forderungen where belegung_id = v_id;
  perform tests.bezahlen(v_f);
  perform tests.act_as(v.auth_id);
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
declare a record; b record; v record; v_id uuid; v_f uuid;
        x_0 uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(x_0, x_1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  select id into v_f from public.forderungen where belegung_id = v_id;
  perform tests.bezahlen(v_f, 'erlass');

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[b.person_id], '{}'::text[]);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_id), 1, 'Die erlassene Gebühr bleibt stehen');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'gastgebuehr_pruefen' and belegung_id = v_id), 0,
    'die Verwaltung bekommt kein gastgebuehr_pruefen, es ist nichts auszugleichen');
end; $f$;

/** Frage 5: Nach einem Austritt gilt die Mitgliedschaft vom Spieltag, im Lauf wie in der Berichtigung. */
create or replace function tests.test_gastgebuehr_mitgliedschaft_vom_spieltag()
returns setof text language plpgsql as $f$
declare x record; v record; v_lauf uuid; v_ber uuid; v_mitgl uuid; v_platz uuid := tests.platz();
begin
  select * into x from tests.person('Ausgetreten') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_lauf := tests.buchung(v_platz, tests.slot(-3, 10), x.person_id, 'einzel', '{}', array['Gast']);
  v_ber := tests.buchung(v_platz, tests.slot(-3, 12), x.person_id, 'einzel', array[v.person_id]);
  select id into v_mitgl from public.mitgliedschaften where person_id = x.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_mitgl;
  perform tests.lauf();

  perform tests.act_as(v.auth_id);
  perform public.buchung_mitspieler_setzen(v_ber, '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  return next is((select mitgliedschaft_id from public.forderungen where belegung_id = v_lauf and art = 'gastgebuehr'), v_mitgl,
    'Der Lauf nimmt die Mitgliedschaft vom Spieltag');
  return next is((select mitgliedschaft_id from public.forderungen where belegung_id = v_ber and art = 'gastgebuehr'), v_mitgl,
    'die Berichtigung durch den Vorstand ebenso');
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
  perform tests.spielbeginn(v_id);
  perform tests.lauf();
  return next ok((select bezeichnung from public.forderungen where belegung_id = v_id and art = 'gastgebuehr') like 'Gastgebühr %',
    'Gastgebühr mit Umlaut');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Gastgebühr sind eingespielt');
select * from extensions.finish();
