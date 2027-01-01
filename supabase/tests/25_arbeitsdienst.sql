-- ===========================================================================
-- Arbeitsdienst (Spezifikation Paket 7, Abschnitte 2.3 bis 2.5, 7 und 8;
-- Entscheidungen 6 bis 9)
--
-- Pflichtpunkte aus Abschnitt 9:
--   1  Rechte und Sichtbarkeit: test_arbeitsdienst_rechte
--   13 Soll: test_arbeitsdienst_soll
--   14 Bestätigen: test_einsatz_bestaetigen, test_einsatz_abgewiesen,
--      test_einsatz_nachtragen
--   15 Abmelden bei bestätigten Stunden: test_einsatz_abmelden_gesperrt
--   16 Stunden ohne Einsatz: test_arbeitsstunden_eintragen
--   17 Abrechnung: test_arbeitsdienst_abrechnen
--   18 Nach der Abrechnung gesperrt: test_arbeitsdienst_nach_der_abrechnung
--   19 mein_arbeitsdienst, meine_arbeitsstunden: test_mein_arbeitsdienst
--   20 Austritt und Konto löschen: test_austritt_meldet_ab,
--      test_konto_loeschen_arbeitsdienst
--
-- Übernommen aus alt/15_arbeitsdienst.sql, alt/29 (Archivieren meldet ab),
-- alt/38 (Protokoll der Arbeitsstunden), alt/43 (Austritt räumt die
-- Warteliste), alt/46 (Regel entfernen, Vorschau der Abrechnung).
-- ===========================================================================

/** Eine Beitragsart mit Regel ab 2000: p_stunden, im ersten Jahr p_erstes. */
create or replace function tests.dienstart(p_stunden numeric default 8, p_erstes numeric default 4)
returns uuid
language plpgsql as $f$
declare v_art uuid := tests.beitragsart(10000, '{"name": "Dienstart"}');
begin
  insert into public.arbeitsdienst_regeln (beitragsart_id, gueltig_ab_jahr, pflichtstunden, pflichtstunden_erstes_jahr)
  values (v_art, 2000, p_stunden, p_erstes);
  return v_art;
end; $f$;

/** Eine Person mit Zugang, Mitglied ab p_beginn, der Art p_art zugeordnet. */
create or replace function tests.pflichtig(p_art uuid, p_beginn date, p_rolle public.rolle default null)
returns table (person_id uuid, auth_id uuid)
language plpgsql as $f$
#variable_conflict use_column
declare v record;
begin
  select * into v from tests.person('Dienst', p_rolle) limit 1;
  update public.mitgliedschaften set beginn = p_beginn where person_id = v.person_id;
  perform tests.zuordnen(v.person_id, p_art);
  return query select v.person_id, v.auth_id;
end; $f$;

/**
 * Ein Arbeitseinsatz, der schon begonnen hat (3 Stunden), veröffentlicht.
 * Vorgabe: am 1. Januar um 0 Uhr, denn die Stunden zählen für das Jahr des
 * Beginns. „Gestern“ läge am 1. Januar im Vorjahr.
 */
create or replace function tests.einsatz(p_beginn timestamptz default make_timestamptz(tests.jahr(), 1, 1, 0, 0, 0, 'Europe/Berlin'))
returns uuid
language plpgsql as $f$
declare v uuid := tests.veranstaltung('arbeitseinsatz', p_beginn => now() + interval '7 days');
begin
  update public.veranstaltungen set beginn = p_beginn, ende = p_beginn + interval '3 hours' where id = v;
  return v;
end; $f$;

/** Meldet eine Person direkt an (als postgres). */
create or replace function tests.anmeldung_direkt(p_veranstaltung uuid, p_person uuid, p_stand public.anmeldestand default 'angemeldet')
returns uuid
language sql as $f$
  insert into public.anmeldungen (veranstaltung_id, person_id, stand, wartend_seit)
  values (p_veranstaltung, p_person, p_stand, case when p_stand = 'wartend' then clock_timestamp() end)
  returning id;
$f$;

-- ---------------------------------------------------------------------------
-- 1. Rechte
-- ---------------------------------------------------------------------------

create or replace function tests.test_arbeitsdienst_rechte()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; vs record; v_art uuid := tests.dienstart(); v_e uuid; v_rpc text; v_s uuid;
begin
  select * into a from tests.pflichtig(v_art, make_date(tests.jahr() - 3, 1, 1)) limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  v_e := tests.einsatz();
  perform tests.anmeldung_direkt(v_e, a.person_id);
  v_s := tests.stunden_direkt(a.person_id);

  foreach v_rpc in array array[
    'arbeitseinsatz_bestaetigen(uuid, numeric)', 'arbeitseinsatz_bestaetigung_zuruecknehmen(uuid)',
    'arbeitseinsatz_nachtragen(uuid, uuid, numeric)', 'arbeitseinsaetze(integer)',
    'arbeitsstunden_eintragen(uuid, numeric, date, text)', 'arbeitsstunden_loeschen(uuid)',
    'arbeitsdienst_regel_speichern(uuid, integer, numeric, numeric)', 'arbeitsdienst_regel_entfernen(uuid, integer)',
    'arbeitsdienst_uebersicht(integer)', 'arbeitsdienst_abrechnen(integer)', 'mein_arbeitsdienst(integer)',
    'meine_arbeitsstunden(integer)']
  loop
    return next ok(not has_function_privilege('anon', ('public.' || v_rpc)::regprocedure, 'execute'), 'anon: ' || v_rpc);
  end loop;

  -- Volle Rechte: Mitglied und Platzwart werfen.
  foreach v_rpc in array array[
    format('select public.arbeitsstunden_eintragen(%L, 2, %L)', b.person_id, private.heute()),
    format('select public.arbeitsstunden_loeschen(%L)', v_s),
    format('select public.arbeitsdienst_regel_speichern(%L, 2100, 8, 4)', v_art),
    format('select public.arbeitsdienst_regel_entfernen(%L, 2100)', v_art),
    'select * from public.arbeitsdienst_uebersicht()',
    format('select * from public.arbeitsdienst_abrechnen(%s)', tests.jahr() - 1)]
  loop
    return next tests.als_wirft(a.auth_id, v_rpc, '42501', 'Das dürfen nur Vorstand und App Admin.', 'Mitglied: ' || left(v_rpc, 50));
    return next tests.als_wirft(pw.auth_id, v_rpc, '42501', 'Das dürfen nur Vorstand und App Admin.', 'Platzwart: ' || left(v_rpc, 50));
  end loop;

  -- Platzverwaltung: das Mitglied wirft.
  foreach v_rpc in array array[
    format('select public.arbeitseinsatz_bestaetigen(%L)', (select id from public.anmeldungen where veranstaltung_id = v_e)),
    format('select public.arbeitseinsatz_bestaetigung_zuruecknehmen(%L)', (select id from public.anmeldungen where veranstaltung_id = v_e)),
    format('select public.arbeitseinsatz_nachtragen(%L, %L)', v_e, b.person_id),
    'select * from public.arbeitseinsaetze()']
  loop
    return next tests.als_wirft(a.auth_id, v_rpc, '42501', 'Das ist Platzwart, Vorstand und App Admins vorbehalten.', 'Mitglied: ' || left(v_rpc, 50));
  end loop;
  return next tests.als_lebt(pw.auth_id, 'select * from public.arbeitseinsaetze()', 'Der Platzwart liest die Arbeitseinsätze');

  -- Kein Schreibrecht, Sichtbarkeit nach 2.8.
  return next tests.als_wirft(vs.auth_id, format('insert into public.arbeitsstunden (person_id, tag, stunden) values (%L, now(), 1)', a.person_id),
    '42501', null, 'Auch der Vorstand schreibt nicht direkt in arbeitsstunden');
  return next tests.als_wirft(vs.auth_id, format('delete from public.arbeitsdienst_regeln where beitragsart_id = %L', v_art),
    '42501', null, 'und nicht in die Regeln');
  perform tests.act_as(b.auth_id);
  return next is((select count(*)::integer from public.arbeitsstunden where person_id = a.person_id), 0, 'Ein Mitglied liest keine fremden Stunden');
  return next is((select count(*)::integer from public.arbeitsdienst_regeln where beitragsart_id = v_art), 1, 'aber die Regeln');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.arbeitsstunden where person_id = a.person_id), 1, 'die eigenen schon');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.arbeitsstunden where person_id = a.person_id), 1, 'Die Platzverwaltung liest alle Stunden');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select count(*) from public.arbeitsstunden', '42501', null, 'anon liest nichts');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Stunden ohne Einsatz, direkt (für die Rechte-Tests): gestern, 2 Stunden. */
create or replace function tests.stunden_direkt(p_person uuid)
returns uuid
language sql as $f$
  insert into public.arbeitsstunden (person_id, tag, stunden) values (p_person, private.heute() - 1, 2) returning id;
$f$;

-- ---------------------------------------------------------------------------
-- 13. Soll
-- ---------------------------------------------------------------------------

create or replace function tests.test_arbeitsdienst_soll()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_a uuid := tests.dienstart(8, 4); v_b uuid := tests.dienstart(12, 6);
        v_ohne uuid := tests.beitragsart(); p uuid; q uuid; r uuid; s uuid; o uuid; v_m uuid;
begin
  insert into public.arbeitsdienst_regeln values (v_a, j - 1, 10, 5);
  -- p: seit Jahren Mitglied
  select person_id into p from tests.pflichtig(v_a, make_date(j - 3, 1, 1)) limit 1;
  return next is(private.arbeitsdienst_soll(p, j - 2), 8.00, 'Die jüngste Regel bis zum Jahr (ab 2000)');
  return next is(private.arbeitsdienst_soll(p, j - 1), 10.00, 'Die jüngste Regel bis zum Jahr (ab dem Vorjahr)');
  return next is(private.arbeitsdienst_soll(p, j), 10.00, 'und danach weiter');
  return next is(private.arbeitsdienst_soll(p, j - 4), 0.00, 'Vor der Mitgliedschaft 0');
  -- q: Beginn im Vorjahr
  select person_id into q from tests.pflichtig(v_a, make_date(j - 1, 3, 1)) limit 1;
  return next is(private.arbeitsdienst_soll(q, j - 1), 5.00, 'Im ersten Jahr pflichtstunden_erstes_jahr');
  return next is(private.arbeitsdienst_soll(q, j), 10.00, 'danach die vollen');
  -- r: Wiedereintritt
  select person_id into r from tests.pflichtig(v_a, make_date(j - 5, 1, 1)) limit 1;
  update public.mitgliedschaften set ende = make_date(j - 3, 12, 31) where person_id = r;
  update public.beitragszuordnungen set gueltig_bis = make_date(j - 3, 12, 31) where mitgliedschaft_id = tests.mitgliedschaft(r);
  insert into public.mitgliedschaften (person_id, nummer, beginn) values (r, 'T-W' || substr(gen_random_uuid()::text, 1, 6), make_date(j - 1, 6, 1))
  returning id into v_m;
  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab) values (v_m, v_a, make_date(j - 1, 6, 1));
  return next is(private.arbeitsdienst_soll(r, j - 2), 0.00, 'Zwischen den Mitgliedschaften 0');
  return next is(private.arbeitsdienst_soll(r, j - 1), 5.00, 'Wiedereintritt: wieder das erste Jahr');
  -- s: Wechsel der Beitragsart im Vorjahr
  select person_id into s from tests.pflichtig(v_a, make_date(j - 3, 1, 1)) limit 1;
  update public.beitragszuordnungen set gueltig_bis = make_date(j - 1, 6, 30) where mitgliedschaft_id = tests.mitgliedschaft(s);
  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab) values (tests.mitgliedschaft(s), v_b, make_date(j - 1, 7, 1));
  return next is(private.arbeitsdienst_soll(s, j - 1), 12.00, 'Wechsel im Jahr: die höhere Zahl');
  -- o: ohne Regel
  select person_id into o from tests.pflichtig(v_ohne, make_date(j - 3, 1, 1)) limit 1;
  return next is(private.arbeitsdienst_soll(o, j - 1), 0.00, 'Ohne Regel 0');
  -- ohne Mitgliedschaft
  return next is(private.arbeitsdienst_soll((select person_id from tests.person('Frei', null, false, false) limit 1), j - 1), 0.00, 'Ohne Mitgliedschaft 0');
  -- Ist
  insert into public.arbeitsstunden (person_id, tag, stunden) values (p, make_date(j - 1, 12, 31), 2), (p, make_date(j, 1, 1), 3);
  return next is(private.arbeitsdienst_ist(p, j - 1), 2.00, 'Ist: die Stunden mit Tag im Jahr');
  return next is(private.stunden_text(2.5), '2,5', 'stunden_text 2,5');
  return next is(private.stunden_text(8), '8', 'stunden_text 8');
end; $f$;

-- ---------------------------------------------------------------------------
-- 14. Bestätigen
-- ---------------------------------------------------------------------------

create or replace function tests.test_einsatz_bestaetigen()
returns setof text language plpgsql as $f$
declare a record; pw record; v uuid := tests.einsatz(); v_a uuid; v_tag date; v_titel text;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  v_a := tests.anmeldung_direkt(v, a.person_id);
  select (beginn at time zone 'Europe/Berlin')::date, titel into v_tag, v_titel from public.veranstaltungen where id = v;

  return next tests.als_lebt(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', v_a), 'Der Platzwart bestätigt');
  return next is((select stunden from public.anmeldungen where id = v_a), 3.00, 'Vorgabe: die Stunden der Veranstaltung');
  return next is((select bestaetigt_von from public.anmeldungen where id = v_a), pw.person_id, 'bestaetigt_von');
  return next ok((select tag = v_tag and stunden = 3 and beschreibung = v_titel and eingetragen_von = pw.person_id
                    from public.arbeitsstunden where anmeldung_id = v_a), 'Die Zeile in arbeitsstunden: Tag, Stunden, Titel');

  return next tests.als_lebt(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 2)', v_a), 'Ein zweiter Aufruf berichtigt');
  return next is((select array_agg(stunden) from public.arbeitsstunden where anmeldung_id = v_a), array[2.00]::numeric[], 'eine Zeile mit den neuen Stunden');
  return next is((select stunden from public.anmeldungen where id = v_a), 2.00, 'auch in der Anmeldung');
  perform tests.act_as(pw.auth_id);
  return next is((select x.bestaetigt from public.arbeitseinsaetze() x where x.id = v), 1, 'arbeitseinsaetze zählt die Bestätigung');
  return next is((select x.stunden from public.veranstaltung_teilnehmer(v) x where x.anmeldung_id = v_a), 2.00, 'die Teilnehmerliste zeigt die Stunden');
  perform set_config('role', 'postgres', true);

  return next tests.als_lebt(pw.auth_id, format('select public.arbeitseinsatz_bestaetigung_zuruecknehmen(%L)', v_a), 'zurücknehmen');
  return next ok(not exists (select 1 from public.arbeitsstunden where anmeldung_id = v_a), 'Die Zeile ist weg');
  return next ok((select stunden is null and bestaetigt_am is null and bestaetigt_von is null from public.anmeldungen where id = v_a), 'Die Anmeldung ist leer');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigung_zuruecknehmen(%L)', v_a), '22023',
    'Diese Anmeldung ist nicht bestätigt.', 'zweimal zurücknehmen');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and zeile_id = v_a
                   and ereignis in ('stunden_bestaetigt', 'bestaetigung_zurueckgenommen')), 3, 'Bestätigen für andere steht im Protokoll');
end; $f$;

create or replace function tests.test_einsatz_abgewiesen()
returns setof text language plpgsql as $f$
declare a record; pw record; v_zukunft uuid := tests.veranstaltung('arbeitseinsatz'); v_abgesagt uuid := tests.einsatz();
        v_fest uuid := tests.veranstaltung(); v uuid := tests.einsatz(); v_w uuid; v_ab uuid;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = v_abgesagt;
  update public.veranstaltungen set beginn = now() - interval '1 hour', ende = null where id = v_fest;
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', tests.anmeldung_direkt(v_zukunft, a.person_id)), '22023',
    'Die Veranstaltung hat noch nicht begonnen.', 'vor Beginn');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', tests.anmeldung_direkt(v_abgesagt, a.person_id)), '22023',
    'Die Veranstaltung ist abgesagt.', 'abgesagt');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', tests.anmeldung_direkt(v_fest, a.person_id)), '22023',
    'Stunden gibt es nur beim Arbeitseinsatz.', 'bei einem Fest');
  v_w := tests.anmeldung_direkt(v, a.person_id, 'wartend');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', v_w), '22023',
    'Bestätigt wird nur, wer angemeldet ist.', 'wartend');
  update public.anmeldungen set stand = 'angemeldet', wartend_seit = null where id = v_w;
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 25)', v_w), '22023',
    'Die Stundenzahl muss zwischen 1 und 24 liegen.', 'zu viele Stunden');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 2.5)', v_w), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', 'keine ganzen Stunden (Sammel 2, S5)');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L)', gen_random_uuid()), 'P0002',
    'Diese Anmeldung gibt es nicht.', 'unbekannt');
  return next throws_ok(format('update public.anmeldungen set stunden = 2, bestaetigt_am = now() where veranstaltung_id = %L', v_fest),
    '23514', 'Stunden gibt es nur beim Arbeitseinsatz.', 'Auch die Tabelle nimmt bei einem Fest keine Stunden');
end; $f$;

create or replace function tests.test_einsatz_nachtragen()
returns setof text language plpgsql as $f$
declare a record; b record; g record; vs record; v uuid := tests.einsatz(); v_id uuid; v_w uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into g from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  v_w := tests.anmeldung_direkt(v, b.person_id, 'wartend');
  perform tests.act_as(vs.auth_id);
  v_id := public.arbeitseinsatz_nachtragen(v, a.person_id, 4);
  return next is(public.arbeitseinsatz_nachtragen(v, b.person_id), v_w, 'Eine wartende Anmeldung wird angemeldet und bestätigt');
  perform set_config('role', 'postgres', true);
  return next ok((select stand = 'angemeldet' and stunden = 4 from public.anmeldungen where id = v_id), 'Nachgetragen: angemeldet mit 4 Stunden');
  return next is((select stunden from public.arbeitsstunden where anmeldung_id = v_w), 3.00, 'mit der Vorgabe der Veranstaltung');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitseinsatz_nachtragen(%L, %L)', v, a.person_id), '23505',
    'Dieses Mitglied ist schon angemeldet.', 'schon angemeldet');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitseinsatz_nachtragen(%L, %L)', v, g.person_id), '22023',
    'Kein aktives Mitglied.', 'gesperrt');
end; $f$;

/** Pflichtpunkt 15. */
create or replace function tests.test_einsatz_abmelden_gesperrt()
returns setof text language plpgsql as $f$
declare a record; pw record; vs record; v uuid := tests.einsatz(); v_a uuid;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  v_a := tests.anmeldung_direkt(v, a.person_id);
  perform tests.act_as(pw.auth_id);
  perform public.arbeitseinsatz_bestaetigen(v_a);
  perform set_config('role', 'postgres', true);
  -- Der Beginn wird nachträglich verschoben: Das Mitglied könnte sich sonst abmelden.
  update public.veranstaltungen set beginn = now() + interval '1 day', ende = null where id = v;
  return next tests.als_wirft(a.auth_id, format('select public.veranstaltung_abmelden(%L)', v), '22023',
    'Die Stunden sind schon bestätigt.', 'Mitglied: abmelden mit bestätigten Stunden');
  return next tests.als_wirft(vs.auth_id, format('select public.anmeldung_abmelden(%L)', v_a), '22023',
    'Die Stunden sind schon bestätigt. Erst die Bestätigung zurücknehmen.', 'Verwaltung: ebenso');
end; $f$;

-- ---------------------------------------------------------------------------
-- 16. Stunden ohne Einsatz
-- ---------------------------------------------------------------------------

create or replace function tests.test_arbeitsstunden_eintragen()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); a record; vs record; pw record; v uuid := tests.einsatz(); v_id uuid; v_ein uuid; v_neu uuid;
begin
  select * into a from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  v_neu := tests.mitglied_ab('Neu', make_date(j, 1, 1));

  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 0, %L)', a.person_id, private.heute()), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', '0 Stunden');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 25, %L)', a.person_id, private.heute()), '22023',
    'Die Stundenzahl muss zwischen 1 und 24 liegen.', 'mehr als 24');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2.5, %L)', a.person_id, private.heute()), '22023',
    'Arbeitsstunden sind immer ganze Stunden.', 'keine ganzen Stunden (Sammel 2, S5)');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, null)', a.person_id), '22023',
    'Ohne Einsatztag lässt sich nichts eintragen.', 'ohne Tag');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, %L)', a.person_id, private.heute() + 1), '22023',
    'Ein Einsatz in der Zukunft lässt sich nicht eintragen.', 'Zukunft');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, %L)', gen_random_uuid(), private.heute()), 'P0002',
    'Dieses Mitglied gibt es nicht.', 'unbekannt');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, %L)', v_neu, make_date(j - 1, 6, 1)), '22023',
    format('%s war %s kein Mitglied.', private.person_name(v_neu), j - 1), 'ohne Mitgliedschaft im Jahr');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, %L, %L)', a.person_id, private.heute(), repeat('x', 501)), '22023',
    'Die Beschreibung ist zu lang (höchstens 500 Zeichen).', 'Beschreibung zu lang');

  perform tests.act_as(vs.auth_id);
  v_id := public.arbeitsstunden_eintragen(a.person_id, 2, private.heute(), 'Hecke geschnitten');
  perform set_config('role', 'postgres', true);
  return next ok((select stunden = 2 and tag = private.heute() and beschreibung = 'Hecke geschnitten' and eingetragen_von = vs.person_id
                    from public.arbeitsstunden where id = v_id), 'Eingetragen');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'arbeitsstunden' and zeile_id = v_id), 1, 'Für eine andere Person im Protokoll');

  -- Löschen; Stunden aus einem Einsatz nicht.
  v_ein := tests.anmeldung_direkt(v, a.person_id);
  perform tests.act_as(pw.auth_id);
  perform public.arbeitseinsatz_bestaetigen(v_ein);
  perform set_config('role', 'postgres', true);
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_loeschen(%L)', (select id from public.arbeitsstunden where anmeldung_id = v_ein)), '22023',
    'Diese Stunden gehören zu einem Arbeitseinsatz. Nimm dort die Bestätigung zurück.', 'Einsatz-Stunden nicht löschen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_loeschen(%L)', gen_random_uuid()), 'P0002',
    'Diesen Eintrag gibt es nicht.', 'unbekannter Eintrag');
  return next tests.als_lebt(vs.auth_id, format('select public.arbeitsstunden_loeschen(%L)', v_id), 'löschen');
  return next ok(not exists (select 1 from public.arbeitsstunden where id = v_id), 'gelöscht');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'arbeitsstunden' and zeile_id = v_id), 2, 'auch das Löschen im Protokoll');

  -- Eigene Stunden: kein Eintrag (aus alt/38).
  perform tests.act_as(vs.auth_id);
  v_id := public.arbeitsstunden_eintragen(vs.person_id, 1, private.heute());
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'arbeitsstunden' and zeile_id = v_id), 0, 'Eigene Stunden: kein Eintrag');
end; $f$;

-- ---------------------------------------------------------------------------
-- 17. und 18. Abrechnung
-- ---------------------------------------------------------------------------

create or replace function tests.test_arbeitsdienst_abrechnen()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; p1 record; p2 record; p3 record; p4 record;
        v_r record; v_f public.forderungen; v_e uuid;
begin
  -- Nur die Regel dieses Tests: Personen aus dem Seed haben dann kein Soll.
  delete from public.arbeitsdienst_regeln where beitragsart_id <> v_art;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into p1 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;   -- 5 von 8
  select * into p2 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;   -- erfüllt
  select * into p3 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;   -- ausgetreten zum 30.06.
  select * into p4 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;   -- gesperrt
  update public.mitgliedschaften set ende = make_date(j - 1, 6, 30) where person_id = p3.person_id;
  update public.personen set gesperrt_am = now() where id = p4.person_id;
  v_e := tests.einsatz(make_timestamptz(j - 1, 7, 1, 10, 0, 0, 'Europe/Berlin'));
  perform tests.act_as(vs.auth_id);
  perform public.arbeitseinsatz_nachtragen(v_e, p1.person_id);
  perform public.arbeitsstunden_eintragen(p1.person_id, 2, make_date(j - 1, 5, 1));
  perform public.arbeitsstunden_eintragen(p2.person_id, 8, make_date(j - 1, 5, 1));
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(vs.auth_id, format('select * from public.arbeitsdienst_abrechnen(%s)', j), '22023',
    format('Nur ein abgeschlossenes Jahr lässt sich abrechnen. Solange %s läuft, können noch Stunden dazukommen.', j), 'laufendes Jahr');
  perform tests.act_as(vs.auth_id);
  return next is((select x.betrag_cent from public.arbeitsdienst_uebersicht(j - 1) x where x.person_id = p1.person_id), 4500, 'Vorschau: 3 Stunden mal 15 Euro');
  select * into v_r from public.arbeitsdienst_abrechnen(j - 1);
  perform set_config('role', 'postgres', true);
  return next is(v_r.abgerechnet, 4, 'Vier Personen abgerechnet, auch die ausgetretene und die gesperrte');
  return next is(v_r.forderungen, 3, 'Drei Forderungen: das erfüllte Soll hat keine');
  return next is(v_r.summe_cent, 4500 + 12000 + 12000, 'Summe');

  select * into v_f from public.forderungen where id = (select forderung_id from public.arbeitsdienst_abrechnungen where person_id = p1.person_id and jahr = j - 1);
  return next is(v_f.betrag_cent, 4500, 'Betrag');
  return next is(v_f.bezeichnung, format('Arbeitsdienst %s: 3 von 8 Stunden nicht geleistet', j - 1), 'Bezeichnung wie bisher');
  return next ok(v_f.art = 'arbeitsdienst' and v_f.zeitraum = (j - 1)::text and v_f.faellig_ab = private.heute()
                 and v_f.mitgliedschaft_id = tests.mitgliedschaft(p1.person_id), 'Art, Zeitraum, Fälligkeit, Mitgliedschaft');
  return next ok((select soll = 8 and ist = 5 and stundensatz_cent = 1500 and abgerechnet_von = vs.person_id
                    from public.arbeitsdienst_abrechnungen where person_id = p1.person_id and jahr = j - 1), 'Die eingefrorenen Werte');
  return next ok((select forderung_id is null and betrag_cent = 0 from public.arbeitsdienst_abrechnungen where person_id = p2.person_id and jahr = j - 1),
    'Erfülltes Soll: Zeile ohne Forderung');
  return next is((select betrag_cent from public.arbeitsdienst_abrechnungen where person_id = p3.person_id and jahr = j - 1), 12000, 'Ausgetreten: volles Soll');
  return next ok(exists (select 1 from public.protokoll where ereignis = 'arbeitsdienst_abgerechnet' and (kennung ->> 'jahr')::integer = j - 1
                          and (kennung ->> 'anzahl')::integer = 3), 'Ein Sammeleintrag im Protokoll');

  perform tests.act_as(vs.auth_id);
  select * into v_r from public.arbeitsdienst_abrechnen(j - 1);
  perform set_config('role', 'postgres', true);
  return next ok(v_r.abgerechnet = 0 and v_r.forderungen = 0 and v_r.summe_cent = 0, 'Ein zweiter Lauf erzeugt nichts');

  -- Eingefroren: ein neuer Stundensatz ändert nichts an der Abrechnung.
  perform tests.setze('arbeitsdienst.stundensatz_cent', '2000'::jsonb);
  perform tests.act_as(vs.auth_id);
  return next ok((select x.betrag_cent = 4500 and x.abgerechnet and x.soll = 8 from public.arbeitsdienst_uebersicht(j - 1) x where x.person_id = p1.person_id),
    'Die Übersicht zeigt die eingefrorenen Werte');
  return next ok((select x.ausgetreten from public.arbeitsdienst_uebersicht(j - 1) x where x.person_id = p3.person_id), 'und wer ausgetreten ist');
  perform set_config('role', 'postgres', true);
  return next throws_ok(format('update public.arbeitsdienst_abrechnungen set betrag_cent = 1 where person_id = %L', p1.person_id),
    '23514', 'Eine Abrechnung des Arbeitsdiensts bleibt, wie sie ist.', 'Eine Abrechnung lässt sich nicht ändern');
  return next throws_ok(format('delete from public.arbeitsdienst_abrechnungen where person_id = %L', p1.person_id),
    '23514', 'Eine Abrechnung des Arbeitsdiensts bleibt, wie sie ist.', 'und nicht löschen');
end; $f$;

create or replace function tests.test_arbeitsdienst_nach_der_abrechnung()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; pw record; p1 record; v_e uuid; v_a uuid; v_s uuid;
begin
  delete from public.arbeitsdienst_regeln where beitragsart_id <> v_art;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into p1 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;
  v_e := tests.einsatz(make_timestamptz(j - 1, 7, 1, 10, 0, 0, 'Europe/Berlin'));
  perform tests.act_as(vs.auth_id);
  v_a := public.arbeitseinsatz_nachtragen(v_e, p1.person_id);
  v_s := public.arbeitsstunden_eintragen(p1.person_id, 1, make_date(j - 1, 5, 1));
  perform public.arbeitsdienst_abrechnen(j - 1);
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_eintragen(%L, 2, %L)', p1.person_id, make_date(j - 1, 8, 1)), '22023',
    format('Für %s ist der Arbeitsdienst dieses Mitglieds bereits abgerechnet. Eine Nachmeldung ginge ins Leere.', j - 1), 'eintragen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsstunden_loeschen(%L)', v_s), '22023',
    format('Für %s ist bereits abgerechnet. Der Eintrag steckt in der Abrechnung und bleibt stehen.', j - 1), 'löschen');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 5)', v_a), '22023',
    format('Für %s ist der Arbeitsdienst dieses Mitglieds bereits abgerechnet. Eine Nachmeldung ginge ins Leere.', j - 1), 'bestätigen');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigung_zuruecknehmen(%L)', v_a), '22023',
    format('Für %s ist bereits abgerechnet. Der Eintrag steckt in der Abrechnung und bleibt stehen.', j - 1), 'zurücknehmen');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsdienst_regel_speichern(%L, %s, 10, 5)', v_art, j - 1), '22023',
    format('Für %s ist der Arbeitsdienst bereits abgerechnet. Lege die Regel ab einem späteren Jahr an.', j - 1), 'Regel ab dem abgerechneten Jahr');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsdienst_regel_entfernen(%L, 2000)', v_art), '22023',
    format('Für %s ist der Arbeitsdienst bereits abgerechnet. Lege die Regel ab einem späteren Jahr an.', j - 1), 'Regel entfernen');
  return next tests.als_lebt(vs.auth_id, format('select public.arbeitsdienst_regel_speichern(%L, %s, 10, 5)', v_art, j), 'Regel ab dem laufenden Jahr geht');
  return next is((select pflichtstunden from public.arbeitsdienst_regeln where beitragsart_id = v_art and gueltig_ab_jahr = j), 10.00, 'und gilt');
  return next tests.als_lebt(vs.auth_id, format('select public.arbeitsdienst_regel_entfernen(%L, %s)', v_art, j), 'und lässt sich entfernen');
  return next is(private.arbeitsdienst_soll(p1.person_id, j), 8.00, 'Danach gilt wieder die ältere Regel');
  return next is((select count(*)::integer from public.arbeitsdienst_regeln where beitragsart_id = v_art and gueltig_ab_jahr = j), 0, 'Die Regel ist weg');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsdienst_regel_speichern(%L, %s, 201, 5)', v_art, j), '22023',
    'Die Stundenzahl muss zwischen 0 und 200 liegen.', 'Stunden über 200');
  return next tests.als_wirft(vs.auth_id, format('select public.arbeitsdienst_regel_speichern(%L, %s, 8, 4)', gen_random_uuid(), j), 'P0002',
    'Diese Beitragsart gibt es nicht.', 'unbekannte Beitragsart');
end; $f$;

-- ---------------------------------------------------------------------------
-- 19. Mitglieder
-- ---------------------------------------------------------------------------

create or replace function tests.test_mein_arbeitsdienst()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; p1 record; o record; k record; v_x record; v_e uuid;
begin
  delete from public.arbeitsdienst_regeln where beitragsart_id <> v_art;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into p1 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;
  select * into o from tests.person('Ohne Mitgliedschaft', null, true, false) limit 1;
  select * into k from tests.kind(true) limit 1;
  -- Seit dem Vorjahr dabei: „seit 365 Tagen“ ist am 31.12. eines Schaltjahrs der 1. Januar, also das Eintrittsjahr.
  update public.mitgliedschaften set beginn = make_date(j - 1, 1, 1) where person_id = k.person_id;
  perform tests.zuordnen(k.person_id, v_art);
  v_e := tests.einsatz(make_timestamptz(j - 1, 7, 1, 10, 0, 0, 'Europe/Berlin'));
  perform tests.act_as(vs.auth_id);
  perform public.arbeitseinsatz_nachtragen(v_e, p1.person_id);
  perform public.arbeitsstunden_eintragen(p1.person_id, 2, make_date(j - 1, 5, 1));
  perform public.arbeitsstunden_eintragen(k.person_id, 1, private.heute());
  perform public.arbeitsdienst_abrechnen(j - 1);
  perform set_config('role', 'postgres', true);
  -- p1 tritt aus.
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = p1.person_id;
  perform private.austritt_vollziehen(tests.mitgliedschaft(p1.person_id));
  perform tests.setze('arbeitsdienst.stundensatz_cent', '2000'::jsonb);

  perform tests.act_as(p1.auth_id);
  select * into v_x from public.mein_arbeitsdienst(j - 1);
  return next ok(v_x.soll = 8 and v_x.ist = 5 and v_x.fehlend = 3 and v_x.abgerechnet and v_x.betrag_cent = 4500 and v_x.forderung_id is not null,
    'Nach dem Austritt lesbar, mit den eingefrorenen Werten');
  return next is((select count(*)::integer from public.meine_arbeitsstunden(j - 1)), 2, 'meine_arbeitsstunden im Jahr');
  return next is((select x.veranstaltung_id from public.meine_arbeitsstunden(j - 1) x where x.veranstaltung_id is not null), v_e, 'mit der Veranstaltung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  select * into v_x from public.mein_arbeitsdienst();
  return next ok(v_x.jahr = j and v_x.soll = 8 and v_x.ist = 1 and not v_x.abgerechnet and v_x.betrag_cent = round(7 * 2000),
    'Ein Kind liest seinen Arbeitsdienst selbst: laufendes Jahr mit dem Satz von jetzt');
  return next is((select count(*)::integer from public.meine_arbeitsstunden()), 1, 'und ihre Stunden');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(o.auth_id);
  return next is((select x.soll from public.mein_arbeitsdienst() x), 0.00, 'Eine Person ohne Mitgliedschaft liest nur den eigenen');
  return next is((select count(*)::integer from public.meine_arbeitsstunden()), 0, 'und keine fremden Stunden');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select * from public.mein_arbeitsdienst()', '42501', null, 'anon nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 20. Austritt und Konto löschen
-- ---------------------------------------------------------------------------

create or replace function tests.test_austritt_meldet_ab()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_fest uuid := tests.veranstaltung(p_plaetze => 1); v_w uuid := tests.veranstaltung(p_plaetze => 1);
        v_alt uuid := tests.einsatz(); v_abgesagt uuid := tests.veranstaltung(); c record; v_ae uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  perform tests.anmelden(a.auth_id, v_fest);
  perform tests.anmelden(b.auth_id, v_fest);   -- wartet
  perform tests.anmelden(c.auth_id, v_w);
  perform tests.anmelden(a.auth_id, v_w);      -- wartet
  perform tests.anmelden(a.auth_id, v_abgesagt);
  update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = v_abgesagt;
  v_ae := tests.anmeldung_direkt(v_alt, a.person_id);
  perform tests.act_as(pw.auth_id);
  perform public.arbeitseinsatz_bestaetigen(v_ae);
  perform set_config('role', 'postgres', true);

  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;
  perform private.austritt_vollziehen(tests.mitgliedschaft(a.person_id));
  return next is(tests.anmeldestand(v_fest, a.person_id), 'abgemeldet'::public.anmeldestand, 'Von der künftigen Veranstaltung abgemeldet');
  return next is(tests.anmeldestand(v_fest, b.person_id), 'angemeldet'::public.anmeldestand, 'und der Wartende rückt nach');
  return next is(tests.anmeldestand(v_w, a.person_id), 'abgemeldet'::public.anmeldestand, 'Von der Warteliste gestrichen');
  return next is(tests.anmeldestand(v_abgesagt, a.person_id), 'angemeldet'::public.anmeldestand, 'Eine abgesagte bleibt, wie sie ist');
  return next ok((select stand = 'angemeldet' and stunden = 3 from public.anmeldungen where id = v_ae), 'Vergangene Anmeldung und bestätigte Stunden bleiben');
  return next ok(exists (select 1 from public.arbeitsstunden where anmeldung_id = v_ae), 'auch in arbeitsstunden');
end; $f$;

/** Eine Sperre ändert nichts an Anmeldungen; der Gesperrte rückt nicht nach (aus alt/43). */
create or replace function tests.test_sperre_laesst_anmeldungen()
returns setof text language plpgsql as $f$
declare a record; b record; v uuid := tests.veranstaltung(p_plaetze => 1);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  update public.personen set gesperrt_am = now() where id = a.person_id;
  return next is(tests.anmeldestand(v, a.person_id), 'angemeldet'::public.anmeldestand, 'Die Sperre ändert nichts an der Anmeldung');
end; $f$;

create or replace function tests.test_konto_loeschen_arbeitsdienst()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; p record;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into p from tests.pflichtig(v_art, make_date(j - 1, 1, 1)) limit 1;
  update public.mitgliedschaften set ende = make_date(j - 1, 12, 31) where person_id = p.person_id;
  perform private.austritt_vollziehen(tests.mitgliedschaft(p.person_id));
  return next ok(format('Der Arbeitsdienst für %s ist noch nicht abgerechnet.', j - 1) = any(private.konto_loeschen_hindernisse(p.person_id)),
    'Offener Arbeitsdienst hindert das Löschen');
  perform tests.act_as(vs.auth_id);
  perform public.arbeitsstunden_eintragen(p.person_id, 4, make_date(j - 1, 5, 1));
  perform set_config('role', 'postgres', true);
  return next ok(not exists (select 1 from unnest(private.konto_loeschen_hindernisse(p.person_id)) x where x like 'Der Arbeitsdienst%'),
    'Erfülltes Soll hindert nicht');
end; $f$;

/** Befund der Prüfung: Verschieben eines Einsatzes umgeht die Sperre nicht. */
create or replace function tests.test_einsatz_verschoben_nach_abrechnung()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; pw record; p1 record; v_e uuid; v_a uuid;
begin
  delete from public.arbeitsdienst_regeln where beitragsart_id <> v_art;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into p1 from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;
  v_e := tests.einsatz(make_timestamptz(j - 1, 12, 20, 10, 0, 0, 'Europe/Berlin'));
  perform tests.act_as(vs.auth_id);
  v_a := public.arbeitseinsatz_nachtragen(v_e, p1.person_id, 4);
  perform public.arbeitsdienst_abrechnen(j - 1);
  perform set_config('role', 'postgres', true);
  -- Der Vorstand verlegt den Einsatz ins laufende Jahr (ohne Anmeldeschluss frei).
  update public.veranstaltungen set beginn = now() - interval '1 hour', ende = null where id = v_e;

  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigung_zuruecknehmen(%L)', v_a), '22023',
    format('Für %s ist bereits abgerechnet. Der Eintrag steckt in der Abrechnung und bleibt stehen.', j - 1),
    'Zurücknehmen prüft das Jahr der gutgeschriebenen Stunden');
  return next tests.als_wirft(pw.auth_id, format('select public.arbeitseinsatz_bestaetigen(%L, 4)', v_a), '22023',
    format('Für %s ist der Arbeitsdienst dieses Mitglieds bereits abgerechnet. Eine Nachmeldung ginge ins Leere.', j - 1),
    'Berichtigen verschiebt die Stunden nicht aus dem abgerechneten Jahr');
  return next is((select tag from public.arbeitsstunden where anmeldung_id = v_a), make_date(j - 1, 12, 20), 'Die Zeile bleibt im Vorjahr');
  return next is(private.arbeitsdienst_ist(p1.person_id, j), 0.00, 'und zählt nicht im laufenden Jahr');
end; $f$;

/** Befund der Prüfung: alle schreibenden RPCs nehmen die Sperre des Jahres. */
create or replace function tests.test_arbeitsdienst_sperre_des_jahres()
returns setof text language plpgsql as $f$
declare v_rpc text;
begin
  foreach v_rpc in array array[
    'public.arbeitseinsatz_bestaetigen(uuid, numeric)', 'public.arbeitseinsatz_bestaetigung_zuruecknehmen(uuid)',
    'public.arbeitsstunden_eintragen(uuid, numeric, date, text)', 'public.arbeitsstunden_loeschen(uuid)',
    'public.arbeitsdienst_abrechnen(integer)', 'private.arbeitsdienst_regel_pruefen(integer)']
  loop
    return next ok(pg_get_functiondef(v_rpc::regprocedure) like '%private.arbeitsdienst_jahr_sperren(%',
      v_rpc || ' nimmt die Sperre des Jahres');
  end loop;
  -- Die Regel nimmt sie über regel_pruefen; die Sperre selbst gilt für die Transaktion.
  perform private.arbeitsdienst_jahr_sperren(1999);
  return next ok(exists (select 1 from pg_locks l where l.locktype = 'advisory' and l.pid = pg_backend_pid()
                          and l.classid = hashtext('arbeitsdienst_abrechnen')::oid and l.objid = 1999 and l.mode = 'ExclusiveLock'),
    'arbeitsdienst_jahr_sperren hält eine ausschließliche Advisory-Sperre');
end; $f$;

/** Befund der Prüfung: Ein Einsatz ohne Anmeldung bleibt nach dem Nachtragen speicherbar. */
create or replace function tests.test_einsatz_ohne_anmeldung_nachtragen()
returns setof text language plpgsql as $f$
declare a record; vs record; v uuid := tests.einsatz(); v_beginn timestamptz;
begin
  select * into a from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  update public.veranstaltungen set mit_anmeldung = false where id = v returning beginn into v_beginn;
  perform tests.act_as(vs.auth_id);
  perform public.arbeitseinsatz_nachtragen(v, a.person_id);
  perform set_config('role', 'postgres', true);
  return next tests.als_lebt(vs.auth_id,
    tests.speichern_sql(v, 'arbeitseinsatz', p_beginn => v_beginn, p_stunden => 3, p_mit_anmeldung => false, p_titel => 'Hecke neu'),
    'Titel ändern geht weiter ohne Anmeldung');
  return next is((select titel from public.veranstaltungen where id = v), 'Hecke neu', 'gespeichert');
end; $f$;

/** Lesen der Tabellen: nur die eigenen Zeilen, auch Kinder; ein mitgeschickter Kopf x-tcm-person ändert nichts. */
create or replace function tests.test_arbeitsdienst_lesen_eigene()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); o record; k record; f record; v uuid := tests.einsatz();
begin
  delete from public.arbeitsdienst_regeln where beitragsart_id <> v_art;
  select * into o from tests.person('Ohne Mitgliedschaft', null, true, false) limit 1;
  select * into k from tests.kind(true) limit 1;
  select * into f from tests.person() limit 1;
  update public.mitgliedschaften set beginn = make_date(j - 2, 1, 1) where person_id = k.person_id;
  perform tests.zuordnen(k.person_id, v_art);
  perform tests.anmeldung_direkt(v, k.person_id);
  perform tests.anmeldung_direkt(v, f.person_id);
  perform tests.stunden_direkt(k.person_id);
  perform tests.stunden_direkt(f.person_id);
  insert into public.arbeitsdienst_abrechnungen (person_id, jahr, soll, ist, stundensatz_cent, betrag_cent)
  values (k.person_id, j - 1, 8, 8, 1500, 0), (f.person_id, j - 1, 8, 8, 1500, 0);

  perform tests.act_as(k.auth_id);
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v), 1, 'Die Person liest nur ihre Anmeldung');
  return next is((select array_agg(distinct person_id) from public.arbeitsstunden), array[k.person_id], 'nur ihre Stunden');
  return next is((select array_agg(person_id) from public.arbeitsdienst_abrechnungen), array[k.person_id], 'nur ihre Abrechnung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(o.auth_id);
  perform set_config('request.headers', json_build_object('x-tcm-person', k.person_id::text)::text, true);
  return next is((select count(*)::integer from public.arbeitsstunden), 0, 'Eine andere Person liest ihre Stunden nicht, auch nicht mit dem Kopf');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v), 0, 'und keine Anmeldungen');
  return next is((select count(*)::integer from public.arbeitsdienst_abrechnungen), 0, 'und keine Abrechnungen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Befund der Prüfung: Austritt zwischen Schluss und Lauf, die Gebühr bleibt. */
create or replace function tests.test_austritt_nach_dem_schluss_gebuehr_bleibt()
returns setof text language plpgsql as $f$
declare a record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  update public.veranstaltungen set anmeldeschluss = now() - interval '1 minute' where id = v;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;
  perform private.austritt_vollziehen(tests.mitgliedschaft(a.person_id));
  return next is(tests.anmeldestand(v, a.person_id), 'abgemeldet'::public.anmeldestand, 'abgemeldet');
  return next is((select count(*)::integer from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id
                   where x.veranstaltung_id = v and f.storniert_am is null), 1, 'Die Gebühr ist da, obwohl der Lauf noch nicht lief');
end; $f$;

/** Entscheidung von Lucas zu PR 226, Punkt 3: eigene Stunden im Protokoll. */
create or replace function tests.test_eigene_stunden_im_protokoll()
returns setof text language plpgsql as $f$
declare pw record; vs record; v uuid := tests.einsatz(); w uuid := tests.einsatz(); v_a uuid; v_s uuid;
begin
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  v_a := tests.anmeldung_direkt(v, pw.person_id);
  perform tests.act_as(pw.auth_id);
  perform public.arbeitseinsatz_bestaetigen(v_a);
  perform public.arbeitseinsatz_bestaetigen(v_a, 2);
  perform public.arbeitseinsatz_bestaetigung_zuruecknehmen(v_a);
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(ereignis::text order by geaendert_am, id) from public.protokoll
                   where tabelle = 'anmeldungen' and zeile_id = v_a and gehandelt_von = pw.person_id and betrifft_id = pw.person_id),
    array['stunden_bestaetigt', 'stunden_bestaetigt', 'bestaetigung_zurueckgenommen'], 'Der Platzwart: eigenes Bestätigen, Berichtigen und Zurücknehmen stehen im Protokoll');

  perform tests.act_as(vs.auth_id);
  v_s := public.arbeitseinsatz_nachtragen(w, vs.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and zeile_id = v_s
                   and ereignis in ('anmeldung_angelegt', 'stunden_bestaetigt')), 2, 'Der Vorstand trägt sich selbst nach: im Protokoll');
end; $f$;

/** Punkt 4: Nachtragen einer Wartenden schickt kein „nachgerückt“. */
create or replace function tests.test_nachtragen_ohne_nachgerueckt()
returns setof text language plpgsql as $f$
declare a record; vs record; v uuid := tests.einsatz();
begin
  select * into a from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmeldung_direkt(v, a.person_id, 'wartend');
  perform tests.act_as(vs.auth_id);
  perform public.arbeitseinsatz_nachtragen(v, a.person_id);
  perform set_config('role', 'postgres', true);
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_nachgerueckt'), 0, 'Nachgetragen: keine Nachricht „nachgerückt“');
end; $f$;

/** Entscheidung von Lucas zu PR 226, Frage 2: Pflichtstunden in der Übersicht der Beitragsarten. */
create or replace function tests.test_beitragsarten_uebersicht_pflichtstunden()
returns setof text language plpgsql as $f$
declare j integer := tests.jahr(); vs record; v_art uuid := tests.dienstart(8, 4); v_ohne uuid := tests.beitragsart(); u record;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  insert into public.arbeitsdienst_regeln values (v_art, j + 1, 10, 5);
  perform tests.act_as(vs.auth_id);
  select * into u from public.beitragsarten_uebersicht(null) x where x.id = v_art;
  return next ok(u.pflichtstunden = 8 and u.pflichtstunden_erstes_jahr = 4 and u.arbeitsdienst_gueltig_ab_jahr = 2000,
    'Die Regel, die im laufenden Jahr gilt');
  return next is(u.arbeitsdienst_naechste,
    jsonb_build_object('pflichtstunden', 10.00, 'pflichtstunden_erstes_jahr', 5.00, 'arbeitsdienst_gueltig_ab_jahr', j + 1),
    'und die nächste künftige');
  select * into u from public.beitragsarten_uebersicht(j + 1) x where x.id = v_art;
  return next ok(u.pflichtstunden = 10 and u.arbeitsdienst_naechste is null, 'Im Jahr der neuen Regel: sie gilt, keine weitere');
  select * into u from public.beitragsarten_uebersicht(null) x where x.id = v_ohne;
  return next ok(u.pflichtstunden is null and u.arbeitsdienst_gueltig_ab_jahr is null and u.arbeitsdienst_naechste is null, 'Ohne Regel leer');
  perform set_config('role', 'postgres', true);
  return next ok(has_function_privilege('authenticated', 'public.beitragsarten_uebersicht(integer)', 'execute')
                 and not has_function_privilege('anon', 'public.beitragsarten_uebersicht(integer)', 'execute'), 'Rechte wie bisher');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Arbeitsdiensts sind eingespielt');
select * from extensions.finish();
