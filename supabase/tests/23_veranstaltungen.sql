-- ===========================================================================
-- Veranstaltungen (Spezifikation Paket 7, Abschnitte 2.1, 2.2, 3, 4 und 6)
--
-- Pflichtpunkte aus Abschnitt 9:
--   1  Rechte: test_veranstaltungen_rechte_rpcs, test_veranstaltungen_lesen
--   2  Anmelden: test_anmelden_pruefungen, test_anmelden_gruppe_oder_warteliste,
--      test_anmelden_sperrt_die_veranstaltung
--   3  Elternteil und Kind: test_anmelden_fuer_kind
--   4  Warteliste: test_warteliste_nachruecken, test_warteliste_nur_mitglieder,
--      test_warteliste_nach_dem_schluss
--   9  veranstaltung_speichern: test_speichern_pruefungen, test_speichern_plaetze,
--      test_speichern_art_fest (Punkt 3 der Liste in 24_veranstaltungsgebuehr.sql)
--   10 Nachrichten: test_nachricht_nachgerueckt, test_nachricht_abgesagt_geaendert,
--      test_rundnachricht_empfaenger
--   11 Erinnerung: test_erinnerung
--   12 Protokoll: test_protokoll_anmeldungen
--   21 Arbeitseinsatz ohne Gebühr: test_arbeitseinsatz_ohne_gebuehr
--
-- Übernommen aus alt/25_veranstaltungen.sql, alt/26_veranstaltungen_mitglieder.sql,
-- alt/27_veranstaltungen_nachrichten.sql, alt/28_veranstaltungen_erinnerung.sql,
-- alt/29 (Archivieren), alt/35 (Erinnerung nach Verschieben), alt/36
-- (Veröffentlichen, Löschen), alt/38 und alt/43 (Protokoll, Nachrücken),
-- alt/46 (Abmelden durch die Verwaltung).
-- ===========================================================================

/**
 * Eine veröffentlichte Veranstaltung mit Anmeldung, direkt angelegt. Beginn
 * in sieben Tagen, Schluss leer (dann gilt der Beginn).
 */
create or replace function tests.veranstaltung(
  p_art      public.veranstaltungsart default 'fest',
  p_plaetze  integer default null,
  p_gebuehr  integer default null,
  p_begl     boolean default false,
  p_beginn   timestamptz default now() + interval '7 days',
  p_schluss  timestamptz default null,
  p_stand    public.veranstaltungsstand default 'veroeffentlicht'
)
returns uuid
language sql as $f$
  insert into public.veranstaltungen
    (art, titel, ort, beginn, ende, stand, mit_anmeldung, anmeldeschluss, plaetze,
     begleitpersonen_erlaubt, gebuehr_cent, stunden, veroeffentlicht_am)
  values (p_art, 'Sommerfest Test', 'Clubhaus', p_beginn, p_beginn + interval '4 hours', p_stand, true,
          p_schluss, p_plaetze, p_begl, p_gebuehr,
          case when p_art = 'arbeitseinsatz' then 3 end,
          case when p_stand <> 'entwurf' then now() end)
  returning id;
$f$;

/** Nachrichten einer Art zu einer Veranstaltung an einen Empfänger. */
create or replace function tests.nachrichten(p_veranstaltung uuid, p_empfaenger uuid, p_art text)
returns integer
language sql as $f$
  select count(*)::integer from public.benachrichtigungen
   where veranstaltung_id = p_veranstaltung and empfaenger_id = p_empfaenger and art = p_art;
$f$;

/** Meldet als Konto an und kehrt zu postgres zurück. */
create or replace function tests.anmelden(p_auth uuid, p_veranstaltung uuid, p_begl integer default 0, p_kopf text default null)
returns public.anmeldestand
language plpgsql as $f$
declare v public.anmeldestand;
begin
  if p_kopf is null then perform tests.act_as(p_auth); else perform tests.act_as_fuer(p_auth, p_kopf); end if;
  v := public.veranstaltung_anmelden(p_veranstaltung, p_begl);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** Stand der Anmeldung einer Person. */
create or replace function tests.anmeldestand(p_veranstaltung uuid, p_person uuid)
returns public.anmeldestand
language sql as $f$
  select stand from public.anmeldungen where veranstaltung_id = p_veranstaltung and person_id = p_person;
$f$;

/** veranstaltung_speichern mit Vorgaben als SQL-Text, für throws_ok. */
create or replace function tests.speichern_sql(
  p_id uuid, p_art text default 'fest', p_plaetze integer default null, p_gebuehr integer default null,
  p_begl boolean default false, p_beginn timestamptz default now() + interval '7 days',
  p_schluss timestamptz default null, p_stunden numeric default null, p_mit_anmeldung boolean default true,
  p_titel text default 'Sommerfest Test')
returns text
language sql as $f$
  select format('select public.veranstaltung_speichern(%L, %L, %L, null, %L, %L, %L, %L, %L, %L, %L, %L, %L)',
                p_id, p_art, p_titel, 'Clubhaus', p_beginn, p_beginn + interval '4 hours', p_mit_anmeldung,
                p_schluss, p_plaetze, p_begl, p_gebuehr, p_stunden);
$f$;

/** throws_ok als ein Konto; die SQL-Zeile entsteht vorher als postgres. */
create or replace function tests.als_wirft(p_auth uuid, p_sql text, p_code text, p_meldung text, p_text text)
returns text
language plpgsql as $f$
declare v text;
begin
  perform tests.act_as(p_auth);
  v := throws_ok(p_sql, p_code, p_meldung, p_text);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** lives_ok als ein Konto. */
create or replace function tests.als_lebt(p_auth uuid, p_sql text, p_text text)
returns text
language plpgsql as $f$
declare v text;
begin
  perform tests.act_as(p_auth);
  v := lives_ok(p_sql, p_text);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

-- ---------------------------------------------------------------------------
-- 1. Rechte
-- ---------------------------------------------------------------------------

create or replace function tests.test_veranstaltungen_rechte_rpcs()
returns setof text language plpgsql as $f$
declare a record; pw record; vs record; v_fest uuid := tests.veranstaltung(); v_ae uuid := tests.veranstaltung('arbeitseinsatz');
        v_a uuid; v_rpc text;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v_fest);
  v_a := (select id from public.anmeldungen where veranstaltung_id = v_fest and person_id = a.person_id);

  -- anon ruft keine RPC auf.
  foreach v_rpc in array array[
    'veranstaltungen_fuer_mich()', 'mein_wartelistenplatz(uuid)', 'veranstaltung_anmelden(uuid, integer, text)',
    'anmeldung_aendern(uuid, integer, text)', 'veranstaltung_abmelden(uuid)',
    'veranstaltung_speichern(uuid, public.veranstaltungsart, text, text, text, timestamptz, timestamptz, boolean, timestamptz, integer, boolean, integer, numeric, boolean)',
    'veranstaltung_veroeffentlichen(uuid)', 'veranstaltung_absagen(uuid)', 'veranstaltung_loeschen(uuid)',
    'veranstaltung_ankuendigen(uuid)', 'veranstaltungen_uebersicht()', 'veranstaltung_teilnehmer(uuid)',
    'anmeldung_anlegen(uuid, uuid, integer, text)', 'anmeldung_setzen(uuid, integer, text)', 'anmeldung_abmelden(uuid)']
  loop
    return next ok(not has_function_privilege('anon', ('public.' || v_rpc)::regprocedure, 'execute'), 'anon: ' || v_rpc);
  end loop;

  -- Mitglied und Platzwart: alle RPCs der Verwaltung werfen.
  foreach v_rpc in array array[
    tests.speichern_sql(null),
    format('select public.veranstaltung_veroeffentlichen(%L)', v_fest),
    format('select * from public.veranstaltung_absagen(%L)', v_fest),
    format('select public.veranstaltung_loeschen(%L)', v_fest),
    format('select public.veranstaltung_ankuendigen(%L)', v_fest),
    'select * from public.veranstaltungen_uebersicht()',
    format('select * from public.veranstaltung_teilnehmer(%L)', v_fest),
    format('select public.anmeldung_anlegen(%L, %L)', v_fest, pw.person_id),
    format('select public.anmeldung_setzen(%L, 0)', v_a),
    format('select public.anmeldung_abmelden(%L)', v_a)]
  loop
    perform tests.act_as(a.auth_id);
    return next throws_ok(v_rpc, '42501', 'Das dürfen nur Vorstand und App Admin.', 'Mitglied: ' || left(v_rpc, 60));
    perform set_config('role', 'postgres', true);
    perform tests.act_as(pw.auth_id);
    return next throws_ok(v_rpc, '42501', 'Das dürfen nur Vorstand und App Admin.', 'Platzwart: ' || left(v_rpc, 60));
    perform set_config('role', 'postgres', true);
  end loop;

  -- Teilnehmer eines Arbeitseinsatzes liest auch die Platzverwaltung, ein Mitglied nicht.
  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select * from public.veranstaltung_teilnehmer(%L)', v_ae), 'Platzwart liest die Teilnehmer eines Arbeitseinsatzes');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select * from public.veranstaltung_teilnehmer(%L)', v_ae), '42501',
    'Das ist Platzwart, Vorstand und App Admins vorbehalten.', 'Mitglied liest keine Teilnehmer');

  -- Kein Schreibrecht auf den Tabellen.
  return next throws_ok(format('insert into public.anmeldungen (veranstaltung_id, person_id) values (%L, %L)', v_fest, a.person_id),
    '42501', null, 'Mitglied schreibt nicht in anmeldungen');
  return next throws_ok(format('update public.veranstaltungen set titel = ''x'' where id = %L', v_fest),
    '42501', null, 'Mitglied ändert keine Veranstaltung');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next throws_ok(format('delete from public.anmeldungen where id = %L', v_a), '42501', null, 'Auch der Vorstand löscht keine Anmeldung direkt');
  perform set_config('role', 'postgres', true);

  -- Nicht-Mitglieder: die RPCs der Mitglieder werfen.
  perform tests.act_as((select auth_id from tests.person('Ohne', null, true, false) limit 1));
  return next throws_ok('select * from public.veranstaltungen_fuer_mich()', null, 'Das geht nur für Mitglieder.', 'Ohne Mitgliedschaft keine Liste');
  return next throws_ok(format('select public.mein_wartelistenplatz(%L)', v_fest), null, 'Das geht nur für Mitglieder.', 'Ohne Mitgliedschaft kein Wartelistenplatz');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_fest), null, 'Das geht nur für Mitglieder.', 'Ohne Mitgliedschaft keine Anmeldung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Mitglieder lesen keine Entwürfe und keine fremden Anmeldungen (aus alt/25 Sichtbarkeit). */
create or replace function tests.test_veranstaltungen_lesen()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; vs record;
        v_fest uuid := tests.veranstaltung(); v_entwurf uuid := tests.veranstaltung(p_stand => 'entwurf');
        v_ae_entwurf uuid := tests.veranstaltung('arbeitseinsatz', p_stand => 'entwurf');
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v_fest);
  perform tests.anmelden(b.auth_id, v_fest);
  update public.veranstaltungen set gebuehren_am = now() where id = v_fest;

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.veranstaltungen where id in (v_fest, v_entwurf, v_ae_entwurf)), 1, 'Mitglied sieht keine Entwürfe');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v_fest), 1, 'Mitglied sieht nur die eigene Anmeldung');
  return next is((select person_id from public.anmeldungen where veranstaltung_id = v_fest), a.person_id, 'und zwar die eigene');
  return next throws_ok('select gebuehren_am from public.veranstaltungen limit 1', '42501', null, 'gebuehren_am liest das Mitglied nicht');
  return next throws_ok('select angelegt_von from public.veranstaltungen limit 1', '42501', null, 'angelegt_von liest das Mitglied nicht');
  return next ok((select count(*) from public.veranstaltungen_fuer_mich() x where x.id = v_entwurf) = 0, 'veranstaltungen_fuer_mich zeigt keine Entwürfe');
  return next is((select x.personen from public.veranstaltungen_fuer_mich() x where x.id = v_fest), 2, 'aber die Zahl der Angemeldeten');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.veranstaltungen where id in (v_fest, v_entwurf, v_ae_entwurf)), 2, 'Platzwart sieht auch Entwürfe von Arbeitseinsätzen');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v_fest), 0, 'aber keine Anmeldungen zu Festen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(vs.auth_id);
  return next is((select count(*)::integer from public.veranstaltungen where id in (v_fest, v_entwurf, v_ae_entwurf)), 3, 'Vorstand sieht alles');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v_fest), 2, 'und alle Anmeldungen');
  return next ok((select gebuehren_am is not null from public.veranstaltungen_uebersicht() x where x.id = v_fest), 'gebuehren_am liest er über die Übersicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok('select count(*) from public.veranstaltungen', '42501', null, 'anon liest nichts');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 2. Anmelden
-- ---------------------------------------------------------------------------

create or replace function tests.test_anmelden_pruefungen()
returns setof text language plpgsql as $f$
declare a record;
        v_ok uuid := tests.veranstaltung(p_plaetze => 10, p_begl => true);
        v_ohne_begl uuid := tests.veranstaltung();
        v_entwurf uuid := tests.veranstaltung(p_stand => 'entwurf');
        v_abgesagt uuid := tests.veranstaltung(p_stand => 'abgesagt');
        v_vorbei uuid := tests.veranstaltung(p_schluss => now() - interval '1 hour');
        v_ohne uuid;
begin
  v_ohne := tests.veranstaltung();
  update public.veranstaltungen set mit_anmeldung = false where id = v_ohne;
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', gen_random_uuid()), 'P0002', 'Diese Veranstaltung gibt es nicht.', 'unbekannt');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_entwurf), 'P0002', 'Diese Veranstaltung gibt es nicht.', 'Entwurf gilt als unbekannt');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_abgesagt), '22023', 'Diese Veranstaltung ist abgesagt.', 'abgesagt');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_ohne), '22023', 'Für diese Veranstaltung gibt es keine Anmeldung.', 'ohne Anmeldung');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_vorbei), '22023', 'Der Anmeldeschluss ist vorbei.', 'nach dem Schluss');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L, 21)', v_ok), '22023', 'Begleitpersonen: zwischen 0 und 20.', 'zu viele Begleitpersonen');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L, -1)', v_ok), '22023', 'Begleitpersonen: zwischen 0 und 20.', 'negative Begleitpersonen');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L, 1)', v_ohne_begl), '22023', 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.', 'Begleitpersonen nicht vorgesehen');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L, 0, %L)', v_ok, repeat('x', 501)), '22023', 'Die Bemerkung ist zu lang (höchstens 500 Zeichen).', 'Bemerkung zu lang');
  return next is(public.veranstaltung_anmelden(v_ok, 2, 'Bringe Kuchen'), 'angemeldet'::public.anmeldestand, 'Anmelden mit zwei Begleitpersonen');
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v_ok), '23505', 'Du bist schon angemeldet.', 'doppelt');

  -- Ändern und abmelden, mit ihren Wortlauten.
  return next throws_ok(format('select public.anmeldung_aendern(%L, 0)', v_ohne_begl), 'P0002', 'Du bist nicht angemeldet.', 'ändern ohne Anmeldung');
  return next is(public.anmeldung_aendern(v_ok, 1, null), 'angemeldet'::public.anmeldestand, 'ändern geht');
  perform public.veranstaltung_abmelden(v_ok);
  return next throws_ok(format('select public.veranstaltung_abmelden(%L)', v_ok), 'P0002', 'Du bist nicht angemeldet.', 'zweimal abmelden');
  return next is(public.veranstaltung_anmelden(v_ok), 'angemeldet'::public.anmeldestand, 'nach dem Abmelden erneut anmelden');
  perform set_config('role', 'postgres', true);
  return next is((select begleitpersonen from public.anmeldungen where veranstaltung_id = v_ok and person_id = a.person_id), 0, 'die neue Anmeldung hat ihre eigenen Begleitpersonen');

  -- Abgesagt: ändern und abmelden werfen.
  update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = v_ok;
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.veranstaltung_abmelden(%L)', v_ok), '22023', 'Diese Veranstaltung ist abgesagt.', 'abmelden bei Absage');
  return next throws_ok(format('select public.anmeldung_aendern(%L, 0)', v_ok), '22023', 'Diese Veranstaltung ist abgesagt.', 'ändern bei Absage');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_anmelden_gruppe_oder_warteliste()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v uuid := tests.veranstaltung(p_plaetze => 4, p_begl => true);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  return next is(tests.anmelden(a.auth_id, v, 2), 'angemeldet'::public.anmeldestand, 'drei Personen passen in vier Plätze');
  return next is(tests.anmelden(b.auth_id, v, 1), 'wartend'::public.anmeldestand, 'zwei weitere passen nicht: die ganze Gruppe wartet');
  return next is(tests.anmelden(c.auth_id, v), 'angemeldet'::public.anmeldestand, 'eine Person passt noch');
  return next is(private.veranstaltung_belegt(v), 4, 'belegt sind vier Plätze');
  perform tests.act_as(b.auth_id);
  return next is(public.mein_wartelistenplatz(v), 1, 'der Wartende hat Platz 1');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.anmeldung_aendern(%L, 3)', v), '22023', 'Für so viele Personen sind keine Plätze mehr frei.', 'mehr Begleitpersonen ohne Platz');
  return next is(public.mein_wartelistenplatz(v), null::integer, 'wer angemeldet ist, hat keinen Wartelistenplatz');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Gleichzeitige Anmeldungen auf den letzten Platz: Die RPC sperrt die Zeile der Veranstaltung, bevor sie zählt. */
create or replace function tests.test_anmelden_sperrt_die_veranstaltung()
returns setof text language plpgsql as $f$
declare a record; v uuid := tests.veranstaltung(p_plaetze => 1); v_modi text[]; v_rpc text;
begin
  select * into a from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  create extension if not exists pgrowlocks with schema extensions;
  select coalesce(array_agg(m), '{}') into v_modi
  from extensions.pgrowlocks('public.veranstaltungen') r, unnest(r.modes) m
  where r.locked_row = (select ctid from public.veranstaltungen where id = v);
  return next ok('For Update' = any(v_modi), 'Die Anmeldung hält die Zeile der Veranstaltung mit for update');

  foreach v_rpc in array array['veranstaltung_anmelden(uuid, integer, text)', 'anmeldung_aendern(uuid, integer, text)',
                               'veranstaltung_abmelden(uuid)']
  loop
    return next ok(pg_get_functiondef(('public.' || v_rpc)::regprocedure)
                     ~ 'from public\.veranstaltungen where id = p_veranstaltung for update',
      v_rpc || ' sperrt die Veranstaltung, bevor es prüft');
  end loop;
  foreach v_rpc in array array['anmeldung_setzen(uuid, integer, text)', 'anmeldung_abmelden(uuid)']
  loop
    return next ok(pg_get_functiondef(('public.' || v_rpc)::regprocedure) ~ 'for update;\s+select \* into v_a',
      v_rpc || ' sperrt erst die Veranstaltung, dann liest es die Anmeldung');
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- 3. Elternteil und Kind
-- ---------------------------------------------------------------------------

create or replace function tests.test_anmelden_fuer_kind()
returns setof text language plpgsql as $f$
declare e record; k record; kz record; f record; v uuid := tests.veranstaltung();
begin
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into f from tests.person() limit 1;
  return next is(tests.anmelden(e.auth_id, v, 0, k.person_id::text), 'angemeldet'::public.anmeldestand, 'Elternteil meldet sein Kind an');
  return next is((select angelegt_von from public.anmeldungen where veranstaltung_id = v and person_id = k.person_id), e.person_id, 'angelegt_von ist der Elternteil');
  return next is(tests.anmeldestand(v, e.person_id), null::public.anmeldestand, 'der Elternteil selbst ist nicht angemeldet');
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next is((select x.mein_stand from public.veranstaltungen_fuer_mich() x where x.id = v), 'angemeldet'::public.anmeldestand, 'Über den Umschalter sieht er den Stand des Kindes');
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, k.person_id), 'abgemeldet'::public.anmeldestand, 'und meldet es ab');

  -- Fremde Person
  perform tests.act_as_fuer(e.auth_id, f.person_id::text);
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v), null, 'Für diese Person darfst du nicht handeln.', 'Für eine fremde Person nicht');
  perform set_config('role', 'postgres', true);

  -- Kind mit eigenem Zugang ohne Erlaubnis veranstaltungen
  select * into kz from tests.kind(e.person_id, true) limit 1;
  perform tests.setze('minderjaehrige.erlaubt', '["plaetze_buchen"]'::jsonb);
  perform tests.act_as(kz.auth_id);
  return next throws_ok(format('select public.veranstaltung_anmelden(%L)', v), '42501', 'Zu Veranstaltungen meldet dich dein Elternteil an.', 'Kind ohne Erlaubnis');
  return next throws_ok(format('select public.veranstaltung_abmelden(%L)', v), '42501', 'Zu Veranstaltungen meldet dich dein Elternteil an.', 'auch nicht abmelden');
  return next lives_ok('select * from public.veranstaltungen_fuer_mich()', 'lesen darf es');
  perform set_config('role', 'postgres', true);
  perform tests.setze('minderjaehrige.erlaubt', '["plaetze_buchen", "veranstaltungen"]'::jsonb);
  return next is(tests.anmelden(kz.auth_id, v), 'angemeldet'::public.anmeldestand, 'mit Erlaubnis meldet sich das Kind selbst an');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4. Warteliste
-- ---------------------------------------------------------------------------

/** Reihenfolge, ganze Gruppen, kleinere überholen größere (aus alt/25). */
create or replace function tests.test_warteliste_nachruecken()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; vs record; v uuid := tests.veranstaltung(p_plaetze => 3, p_begl => true);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v, 2);
  perform tests.anmelden(b.auth_id, v, 2);   -- wartet, Gruppe von 3
  perform tests.anmelden(c.auth_id, v);      -- passt nicht mehr? 3 belegt: wartet, Gruppe von 1
  perform tests.anmelden(d.auth_id, v);      -- wartet, Gruppe von 1
  return next is(tests.anmeldestand(v, c.person_id), 'wartend'::public.anmeldestand, 'voll: auch einzelne warten');
  perform tests.act_as(d.auth_id);
  return next is(public.mein_wartelistenplatz(v), 3, 'd ist Dritter');
  perform set_config('role', 'postgres', true);

  -- a verkleinert auf eine Person: zwei Plätze frei. b (3) passt nicht, c und d überholen.
  perform tests.act_as(a.auth_id);
  perform public.anmeldung_aendern(v, 0);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'wartend'::public.anmeldestand, 'die große Gruppe passt nicht und wartet weiter');
  return next is(tests.anmeldestand(v, c.person_id), 'angemeldet'::public.anmeldestand, 'c überholt');
  return next is(tests.anmeldestand(v, d.person_id), 'angemeldet'::public.anmeldestand, 'd überholt');

  -- Mehr Plätze: b rückt als ganze Gruppe nach.
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_speichern(v, 'fest', 'Sommerfest Test', null, 'Clubhaus',
    (select beginn from public.veranstaltungen where id = v), (select ende from public.veranstaltungen where id = v),
    true, null, 6, true, null, null);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'angemeldet'::public.anmeldestand, 'mit mehr Plätzen rückt die Gruppe nach');
  return next ok((select wartend_seit is null from public.anmeldungen where veranstaltung_id = v and person_id = b.person_id), 'wartend_seit ist geleert');
end; $f$;

/** Nicht-Mitglieder rücken nicht nach und zählen nicht beim Wartelistenplatz (aus alt/26, alt/29, alt/43). */
create or replace function tests.test_warteliste_nur_mitglieder()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v uuid := tests.veranstaltung(p_plaetze => 1);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v);
  perform tests.act_as(c.auth_id);
  return next is(public.mein_wartelistenplatz(v), 2, 'c ist Zweiter');
  perform set_config('role', 'postgres', true);

  update public.personen set gesperrt_am = now() where id = b.person_id;
  perform tests.act_as(c.auth_id);
  return next is(public.mein_wartelistenplatz(v), 1, 'Ein gesperrter Wartender zählt nicht mit');
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  -- c hat sich abgemeldet; a meldet sich ab, b ist gesperrt: niemand rückt nach.
  perform tests.act_as(a.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'wartend'::public.anmeldestand, 'Ein Gesperrter rückt nicht nach');
  return next is(private.veranstaltung_belegt(v), 0, 'der Platz bleibt frei');
end; $f$;

/** Nach dem Schluss rückt niemand nach; die Abmeldung bleibt möglich bis zum Beginn. */
create or replace function tests.test_warteliste_nach_dem_schluss()
returns setof text language plpgsql as $f$
declare a record; b record; v uuid := tests.veranstaltung(p_plaetze => 1, p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  update public.veranstaltungen set anmeldeschluss = now() - interval '1 minute' where id = v;
  perform tests.act_as(a.auth_id);
  perform public.veranstaltung_abmelden(v);
  return next throws_ok(format('select public.anmeldung_aendern(%L, 0)', v), 'P0002', 'Du bist nicht angemeldet.', 'abgemeldet: ändern geht nicht');
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'wartend'::public.anmeldestand, 'nach dem Schluss rückt niemand nach');
  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.anmeldung_aendern(%L, 0)', v), '22023',
    'Der Anmeldeschluss ist vorbei. Änderungen bitte beim Vorstand melden.', 'nach dem Schluss keine Änderung');
  perform set_config('role', 'postgres', true);
  update public.veranstaltungen set beginn = now() - interval '1 minute', anmeldeschluss = now() - interval '2 minutes',
         ende = now() + interval '2 hours' where id = v;
  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.veranstaltung_abmelden(%L)', v), '22023', 'Die Veranstaltung hat schon begonnen.', 'nach Beginn keine Abmeldung');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.2 Verwaltung
-- ---------------------------------------------------------------------------

create or replace function tests.test_speichern_pruefungen()
returns setof text language plpgsql as $f$
declare vs record; v_id uuid; v_abgesagt uuid := tests.veranstaltung(p_stand => 'abgesagt');
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_titel => '  '), '22023', 'Der Titel ist Pflicht.', 'Titel');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_titel => repeat('x', 201)), '22023', 'Titel, Beschreibung oder Ort sind zu lang.', 'Titel zu lang');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_beginn => null), '22023', 'Der Beginn ist Pflicht.', 'Beginn');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_schluss => now() + interval '8 days'), '22023', 'Der Anmeldeschluss liegt nach dem Beginn.', 'Schluss nach Beginn');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_plaetze => 0), '22023', 'Mindestens ein Platz.', 'Plätze');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_gebuehr => 100001), '22023', 'Die Gebühr muss zwischen 0,00 und 1000,00 Euro liegen.', 'Gebühr');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_gebuehr => 500, p_mit_anmeldung => false), '22023', 'Eine Gebühr gibt es nur mit Anmeldung.', 'Gebühr ohne Anmeldung');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, p_stunden => 2), '22023', 'Stunden gibt es nur beim Arbeitseinsatz.', 'Stunden beim Fest');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 25), '22023', 'Die Stundenzahl muss zwischen 0,25 und 24 liegen.', 'Stunden zu viele');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v_abgesagt), '22023', 'Eine abgesagte Veranstaltung lässt sich nicht mehr bearbeiten.', 'abgesagt');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(gen_random_uuid()), 'P0002', 'Diese Veranstaltung gibt es nicht.', 'unbekannt');

  perform tests.act_as(vs.auth_id);
  -- Ohne Anmeldung werden Schluss, Plätze und Begleitpersonen geleert.
  v_id := public.veranstaltung_speichern(null, 'termin', 'Mitgliederversammlung', null, null, now() + interval '9 days', null,
                                         false, now() + interval '8 days', 20, true, null, null);
  perform set_config('role', 'postgres', true);
  return next ok((select anmeldeschluss is null and plaetze is null and not begleitpersonen_erlaubt and stand = 'entwurf'
                    from public.veranstaltungen where id = v_id), 'Ein Termin ohne Anmeldung ist ein Entwurf ohne Schluss und Plätze');

  -- Veröffentlichen und Löschen (aus alt/36)
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_veroeffentlichen(v_id);
  return next throws_ok(format('select public.veranstaltung_veroeffentlichen(%L)', v_id), '22023', 'Nur ein Entwurf lässt sich veröffentlichen.', 'zweimal veröffentlichen');
  return next throws_ok(format('select public.veranstaltung_loeschen(%L)', v_id), '22023', 'Nur ein Entwurf ohne Anmeldungen lässt sich löschen.', 'Veröffentlichtes nicht löschen');
  v_id := public.veranstaltung_speichern(null, 'fest', 'Entwurf', null, null, now() + interval '9 days', null, true, null, null, false, null, null);
  perform public.veranstaltung_loeschen(v_id);
  perform set_config('role', 'postgres', true);
  return next ok(not exists (select 1 from public.veranstaltungen where id = v_id), 'Ein Entwurf ohne Anmeldungen lässt sich löschen');
end; $f$;

/** Punkt 1 der Liste in 4.2: Überbuchung sperrt das Speichern nicht. */
create or replace function tests.test_speichern_plaetze()
returns setof text language plpgsql as $f$
declare vs record; a record; b record; c record; v uuid := tests.veranstaltung(p_plaetze => 2); v_beginn timestamptz;
begin
  select beginn into v_beginn from public.veranstaltungen where id = v;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_anlegen(v, c.person_id);   -- über die Plätze hinaus
  perform set_config('role', 'postgres', true);
  return next is(private.veranstaltung_belegt(v), 3, 'Die Verwaltung bucht über');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(v, p_plaetze => 2, p_beginn => v_beginn), 'Speichern mit gleichen Plätzen geht trotz Überbuchung');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_plaetze => 1, p_beginn => v_beginn), '22023', 'Es sind schon 3 Personen angemeldet. Weniger Plätze gehen nicht.', 'Weniger Plätze nicht');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_plaetze => 2, p_beginn => v_beginn, p_mit_anmeldung => false), '22023',
    'Es gibt schon Anmeldungen. Die Anmeldung lässt sich nicht mehr abschalten.', 'Anmeldung nicht abschalten');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Punkt 2 der Liste in 4.2 und Pflichtpunkt 21. */
create or replace function tests.test_speichern_art_fest()
returns setof text language plpgsql as $f$
declare vs record; a record; v uuid := tests.veranstaltung(p_begl => true); v_leer uuid := tests.veranstaltung(); v_beginn timestamptz;
begin
  select beginn into v_beginn from public.veranstaltungen where id = v;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v, 1);
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, 'termin', p_begl => true, p_beginn => v_beginn), '22023',
    'Es gibt schon Anmeldungen. Die Art lässt sich nicht mehr ändern.', 'Mit Anmeldungen bleibt die Art');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_begl => false, p_beginn => v_beginn), '22023',
    'Es sind schon Begleitpersonen angemeldet. Begleitpersonen lassen sich nicht mehr verbieten.', 'Begleitpersonen bleiben erlaubt');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(v_leer, 'termin', p_beginn => v_beginn), 'Ohne Anmeldungen lässt sich die Art ändern');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_arbeitseinsatz_ohne_gebuehr()
returns setof text language plpgsql as $f$
declare vs record;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_gebuehr => 500), '22023',
    'Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.', 'Arbeitseinsatz mit Gebühr');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_begl => true), '22023',
    'Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.', 'Arbeitseinsatz mit Begleitpersonen');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(null, 'arbeitseinsatz', p_stunden => 3), 'Arbeitseinsatz mit Stunden');
  perform set_config('role', 'postgres', true);
  return next throws_ok($q$insert into public.veranstaltungen (art, titel, beginn, mit_anmeldung, gebuehr_cent)
                           values ('arbeitseinsatz', 'x', now(), true, 100)$q$, '23514', null, 'Auch die Tabelle weist es ab');
end; $f$;

/** Die Verwaltung meldet an, ändert und meldet ab (aus alt/46). */
create or replace function tests.test_verwaltung_anmeldungen()
returns setof text language plpgsql as $f$
declare vs record; a record; g record; o record; v uuid := tests.veranstaltung(p_plaetze => 1, p_schluss => now() + interval '1 day');
        v_a uuid; v_entwurf uuid := tests.veranstaltung(p_stand => 'entwurf');
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  select * into g from tests.person() limit 1;
  select * into o from tests.person('Ohne', null, false, false) limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  update public.veranstaltungen set anmeldeschluss = now() - interval '1 minute' where id = v;
  perform tests.act_as(vs.auth_id);
  return next throws_ok(format('select public.anmeldung_anlegen(%L, %L)', v, gen_random_uuid()), 'P0002', 'Dieses Mitglied gibt es nicht.', 'unbekannte Person');
  return next throws_ok(format('select public.anmeldung_anlegen(%L, %L)', v, o.person_id), '22023', 'Kein aktives Mitglied.', 'ohne Mitgliedschaft');
  return next throws_ok(format('select public.anmeldung_anlegen(%L, %L)', v, g.person_id), '22023', 'Kein aktives Mitglied.', 'gesperrt');
  return next throws_ok(format('select public.anmeldung_anlegen(%L, %L)', v_entwurf, a.person_id), '22023', 'Anmelden geht nur bei einer veröffentlichten Veranstaltung.', 'Entwurf');
  v_a := public.anmeldung_anlegen(v, a.person_id);
  return next ok(v_a is not null, 'nach dem Schluss meldet die Verwaltung an');
  return next throws_ok(format('select public.anmeldung_anlegen(%L, %L)', v, a.person_id), '23505', 'Dieses Mitglied ist schon angemeldet.', 'doppelt');
  return next throws_ok(format('select public.anmeldung_setzen(%L, 1)', v_a), '22023', 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.', 'Begleitpersonen');
  return next throws_ok(format('select public.anmeldung_setzen(%L, 0)', gen_random_uuid()), 'P0002', 'Diese Anmeldung gibt es nicht.', 'unbekannte Anmeldung');
  perform public.anmeldung_abmelden(v_a);
  return next throws_ok(format('select public.anmeldung_abmelden(%L)', v_a), '22023', 'Diese Anmeldung ist schon abgemeldet.', 'zweimal abmelden');
  return next throws_ok(format('select public.anmeldung_setzen(%L, 0)', v_a), '22023', 'Diese Anmeldung ist abgemeldet. Bitte neu anmelden.', 'abgemeldet ändern');
  return next is(public.anmeldung_anlegen(v, a.person_id), v_a, 'Neu anmelden nutzt dieselbe Zeile');
  return next is((select x.anmeldungen from public.veranstaltungen_uebersicht() x where x.id = v), 1, 'Die Übersicht zählt die Anmeldung');
  return next is((select count(*)::integer from public.veranstaltung_teilnehmer(v)), 1, 'und die Teilnehmerliste');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 6. Nachrichten
-- ---------------------------------------------------------------------------

create or replace function tests.test_nachricht_nachgerueckt()
returns setof text language plpgsql as $f$
declare a record; e record; k record; v uuid := tests.veranstaltung(p_plaetze => 1, p_gebuehr => 1200);
begin
  select * into a from tests.person() limit 1;
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(e.auth_id, v, 0, k.person_id::text);
  perform tests.act_as(a.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, k.person_id), 'angemeldet'::public.anmeldestand, 'Das Kind rückt nach');
  return next is(tests.nachrichten(v, k.person_id, 'veranstaltung_nachgerueckt'), 1, 'Das Kind bekommt die Nachricht');
  return next is(tests.nachrichten(v, e.person_id, 'veranstaltung_nachgerueckt'), 1, 'und der Elternteil');
  return next is((select betrifft_id from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = e.person_id), k.person_id, 'betrifft ist das Kind');
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_nachgerueckt'), 0, 'wer sich abmeldet, bekommt nichts');
  return next ok((select text from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = k.person_id)
                   ~ 'Die Gebühr von 12,00 € kommt mit dem Anmeldeschluss in dein Konto\.$', 'Der Text nennt die Gebühr');
end; $f$;

create or replace function tests.test_nachricht_abgesagt_geaendert()
returns setof text language plpgsql as $f$
declare a record; b record; c record; vs record; v uuid := tests.veranstaltung(p_plaetze => 1); v_beginn timestamptz; v_r record;
begin
  select beginn into v_beginn from public.veranstaltungen where id = v;
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v);
  perform tests.act_as(c.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);

  -- Gleicher Termin, anderer Titel: keine Nachricht.
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_speichern(v, 'fest', 'Neuer Titel', null, 'Clubhaus', v_beginn, v_beginn + interval '4 hours', true, null, 1, false, null, null);
  perform set_config('role', 'postgres', true);
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_geaendert'), 0, 'Nur ein neuer Titel: keine Nachricht');
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_speichern(v, 'fest', 'Neuer Titel', null, 'Halle', v_beginn, v_beginn + interval '4 hours', true, null, 1, false, null, null);
  perform set_config('role', 'postgres', true);
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_geaendert'), 1, 'Neuer Ort: Angemeldete erfahren es');
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_geaendert'), 1, 'Wartende auch');
  return next is(tests.nachrichten(v, c.person_id, 'veranstaltung_geaendert'), 0, 'Abgemeldete nicht');
  return next ok((select text from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = a.person_id and art = 'veranstaltung_geaendert')
                   ~ ', Halle statt \(bisher .*, Clubhaus\)\.$', 'Der Text nennt neu und bisher');
  return next is(tests.nachrichten(v, vs.person_id, 'veranstaltung_geaendert'), 0, 'wer handelt, bekommt nichts');

  perform tests.act_as(vs.auth_id);
  select * into v_r from public.veranstaltung_absagen(v);
  return next throws_ok(format('select * from public.veranstaltung_absagen(%L)', v), '22023', 'Diese Veranstaltung ist schon abgesagt.', 'zweimal absagen');
  perform set_config('role', 'postgres', true);
  return next is(v_r.storniert + v_r.verbleibend, 0, 'Vor dem Schluss gibt es nichts zu stornieren');
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_abgesagt'), 1, 'Angemeldete erfahren die Absage');
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_abgesagt'), 1, 'Wartende auch');
  return next is(tests.nachrichten(v, c.person_id, 'veranstaltung_abgesagt'), 0, 'Abgemeldete nicht');
  return next is((select text from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = a.person_id and art = 'veranstaltung_abgesagt'),
    'Neuer Titel ' || private.veranstaltung_wann(v_beginn, v_beginn + interval '4 hours', 'Halle') || ' fällt aus.', 'Ohne Gebühr kein Zusatz');
end; $f$;

/** Rundnachricht: je Empfänger eine, betrifft nach 6, wer handelt, nichts (aus alt/27). */
create or replace function tests.test_rundnachricht_empfaenger()
returns setof text language plpgsql as $f$
declare vs record; e record; k1 record; k2 record; p record; pk1 record; pk2 record; q record; qk record; n record;
        v uuid := tests.veranstaltung(p_schluss => now() + interval '5 days'); v_anzahl integer;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into e from tests.person('Eva') limit 1;                       -- Mitglied mit zwei Kindern
  select * into k1 from tests.kind(e.person_id, true) limit 1;
  select * into k2 from tests.kind(e.person_id, true) limit 1;
  select * into p from tests.person('Petra', null, true, false) limit 1;   -- kein Mitglied, zwei Kinder
  select * into pk1 from tests.kind(p.person_id, true) limit 1;
  select * into pk2 from tests.kind(p.person_id, true) limit 1;
  select * into q from tests.person('Quirin', null, true, false) limit 1; -- kein Mitglied, ein Kind
  select * into qk from tests.kind(q.person_id, true) limit 1;
  select * into n from tests.person('Nicht', null, true, false) limit 1;

  perform tests.act_as(vs.auth_id);
  v_anzahl := public.veranstaltung_ankuendigen(v);
  return next is(public.veranstaltung_ankuendigen(v), 0, 'Ein zweites Mal kündigt nichts an');
  perform set_config('role', 'postgres', true);
  return next ok(v_anzahl > 0, 'Die Ankündigung zählt die Nachrichten');
  return next is(tests.nachrichten(v, e.person_id, 'veranstaltung_neu'), 1, 'Ein Elternteil mit zwei Kindern bekommt eine Nachricht');
  return next is((select betrifft_id from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = e.person_id), e.person_id, 'betrifft ihn selbst');
  return next is(tests.nachrichten(v, p.person_id, 'veranstaltung_neu'), 1, 'Ein Elternteil ohne Mitgliedschaft mit zwei Kindern: eine');
  return next is((select betrifft_id from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = p.person_id), null::uuid, 'betrifft bleibt leer');
  return next is((select betrifft_id from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = q.person_id), qk.person_id, 'Mit einem Kind betrifft es das Kind');
  return next is(tests.nachrichten(v, k1.person_id, 'veranstaltung_neu'), 1, 'Das Kind bekommt seine eigene');
  return next is(tests.nachrichten(v, n.person_id, 'veranstaltung_neu'), 0, 'Wer kein Mitglied ist, bekommt nichts');
  return next is(tests.nachrichten(v, vs.person_id, 'veranstaltung_neu'), 0, 'Wer ankündigt, bekommt nichts');
  return next ok((select text from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = e.person_id)
                   ~ '^Fest am .*, Clubhaus\. Anmeldung bis \d\d\.\d\d\.\d{4}\.$', 'Text der Ankündigung');
  return next is((select titel from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = e.person_id), 'Neu im Verein: Sommerfest Test', 'Titel');
end; $f$;

/** Erinnerung (aus alt/28 und alt/35). */
create or replace function tests.test_erinnerung()
returns setof text language plpgsql as $f$
declare a record; b record; c record; vs record;
        v uuid := tests.veranstaltung(p_plaetze => 1, p_beginn => now() + interval '5 days', p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v);
  -- c bekam vor kurzem die Ankündigung.
  perform private.benachrichtigen(c.person_id, c.person_id, 'veranstaltung_neu', 'x', 'y');
  update public.benachrichtigungen set veranstaltung_id = v where empfaenger_id = c.person_id and art = 'veranstaltung_neu';

  perform private.veranstaltungen_erinnern();
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_erinnerung'), 1, 'Wer nicht angemeldet ist, wird erinnert');
  return next is(tests.nachrichten(v, a.person_id, 'veranstaltung_erinnerung'), 0, 'Wer angemeldet ist, nicht');
  return next is(tests.nachrichten(v, c.person_id, 'veranstaltung_erinnerung'), 0, 'Wer in den letzten 24 Stunden die Ankündigung bekam, nicht');
  return next ok((select text from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = b.person_id and art = 'veranstaltung_erinnerung')
                   ~ 'Uhr\. Gerade ausgebucht - du kämst auf die Warteliste\.$', 'Ausgebucht steht im Text');
  perform private.veranstaltungen_erinnern();
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_erinnerung'), 1, 'Ein zweiter Lauf erinnert nicht doppelt');

  -- Schluss nach hinten: erneut erinnern.
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_speichern(v, 'fest', 'Sommerfest Test', null, 'Clubhaus',
    (select beginn from public.veranstaltungen where id = v), (select ende from public.veranstaltungen where id = v),
    true, now() + interval '3 days', 1, false, null, null);
  perform set_config('role', 'postgres', true);
  return next ok((select erinnert_am is null from public.veranstaltungen where id = v), 'Der neue Schluss setzt die Erinnerung zurück');
  perform private.veranstaltungen_erinnern(now() + interval '1 day 12 hours');
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_erinnerung'), 2, 'Vor dem neuen Schluss wird erneut erinnert');
  return next ok(exists (select 1 from cron.job where jobname = 'veranstaltungen-erinnern' and schedule = '7 * * * *'), 'Der Lauf ist stündlich eingeplant');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.4 Protokoll
-- ---------------------------------------------------------------------------

create or replace function tests.test_protokoll_anmeldungen()
returns setof text language plpgsql as $f$
declare vs record; a record; b record; k record; v uuid := tests.veranstaltung(p_plaetze => 3); v_a uuid;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into k from tests.kind(vs.person_id) limit 1;

  perform tests.act_as(vs.auth_id);
  v_a := public.anmeldung_anlegen(v, a.person_id);
  perform public.anmeldung_anlegen(v, vs.person_id);
  perform public.anmeldung_anlegen(v, k.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and ereignis = 'anmeldung_angelegt' and betrifft_id = a.person_id), 1,
    'Die Verwaltung meldet eine andere Person an: Eintrag');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and betrifft_id in (vs.person_id, k.person_id)), 0,
    'für sich selbst und das eigene Kind: kein Eintrag');

  perform tests.anmelden(b.auth_id, v);
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen(v_a, 0, 'Bringt Salat');
  perform public.anmeldung_abmelden(v_a);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and betrifft_id = a.person_id
                   and ereignis in ('anmeldung_geaendert', 'anmeldung_abgemeldet')), 2, 'ändern und abmelden: je ein Eintrag');
  return next is(tests.anmeldestand(v, b.person_id), 'angemeldet'::public.anmeldestand, 'b ist nachgerückt');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'anmeldungen' and betrifft_id = b.person_id), 0,
    'Anmelden selbst und Nachrücken: kein Eintrag');
  return next is((select gehandelt_von from public.protokoll where tabelle = 'anmeldungen' and betrifft_id = a.person_id order by id limit 1), vs.person_id, 'gehandelt_von ist der Vorstand');
end; $f$;

-- ---------------------------------------------------------------------------
-- Ergänzt nach der Prüfung (Pflichtpunkte 10 und 11, alte Tests)
-- ---------------------------------------------------------------------------

/** Geändert und abgesagt: Kind und Vertreter, betrifft das Kind. */
create or replace function tests.test_nachricht_kind_vertreter()
returns setof text language plpgsql as $f$
declare e record; k record; vs record; v uuid := tests.veranstaltung(); v_beginn timestamptz;
begin
  select beginn into v_beginn from public.veranstaltungen where id = v;
  select * into e from tests.person('Eva') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(e.auth_id, v, 0, k.person_id::text);
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_speichern(v, 'fest', 'Sommerfest Test', null, 'Halle', v_beginn, v_beginn + interval '4 hours', true, null, null, false, null, null);
  perform set_config('role', 'postgres', true);
  return next is(tests.nachrichten(v, k.person_id, 'veranstaltung_geaendert'), 1, 'Geändert: das Kind');
  return next is(tests.nachrichten(v, e.person_id, 'veranstaltung_geaendert'), 1, 'und der Elternteil');
  return next is((select array_agg(distinct betrifft_id) from public.benachrichtigungen where veranstaltung_id = v and art = 'veranstaltung_geaendert'),
    array[k.person_id], 'betrifft das Kind');
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_absagen(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.nachrichten(v, k.person_id, 'veranstaltung_abgesagt'), 1, 'Abgesagt: das Kind');
  return next is(tests.nachrichten(v, e.person_id, 'veranstaltung_abgesagt'), 1, 'und der Elternteil');
  return next is((select array_agg(distinct betrifft_id) from public.benachrichtigungen where veranstaltung_id = v and art = 'veranstaltung_abgesagt'),
    array[k.person_id], 'betrifft das Kind');
end; $f$;

/** Erinnerung an Kind und Vertreter ohne Mitgliedschaft. */
create or replace function tests.test_erinnerung_vertreter()
returns setof text language plpgsql as $f$
declare q record; qk record; v uuid := tests.veranstaltung(p_beginn => now() + interval '5 days', p_schluss => now() + interval '1 day');
begin
  select * into q from tests.person('Quirin', null, true, false) limit 1;
  select * into qk from tests.kind(q.person_id, true) limit 1;
  perform private.veranstaltungen_erinnern();
  return next is(tests.nachrichten(v, qk.person_id, 'veranstaltung_erinnerung'), 1, 'Das Kind wird erinnert');
  return next is(tests.nachrichten(v, q.person_id, 'veranstaltung_erinnerung'), 1, 'der Elternteil ohne Mitgliedschaft auch');
  return next is((select betrifft_id from public.benachrichtigungen where veranstaltung_id = v and empfaenger_id = q.person_id), qk.person_id,
    'betrifft das Kind');
end; $f$;

/** Keine Erinnerung bei Entwurf, Absage, ohne Anmeldung und nach dem Schluss (aus alt/28). */
create or replace function tests.test_erinnerung_nicht()
returns setof text language plpgsql as $f$
declare b record;
        v_entwurf uuid := tests.veranstaltung(p_schluss => now() + interval '1 day', p_stand => 'entwurf');
        v_abgesagt uuid := tests.veranstaltung(p_schluss => now() + interval '1 day');
        v_ohne uuid := tests.veranstaltung(p_beginn => now() + interval '1 day');
        v_vorbei uuid := tests.veranstaltung(p_schluss => now() - interval '1 hour');
begin
  select * into b from tests.person() limit 1;
  update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = v_abgesagt;
  update public.veranstaltungen set mit_anmeldung = false where id = v_ohne;
  perform private.veranstaltungen_erinnern();
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'veranstaltung_erinnerung' and veranstaltung_id in (v_entwurf, v_abgesagt, v_ohne, v_vorbei)), 0,
    'Entwurf, abgesagt, ohne Anmeldung, nach dem Schluss: keine Erinnerung');
  return next ok((select bool_and(erinnert_am is null) from public.veranstaltungen where id in (v_entwurf, v_abgesagt, v_ohne, v_vorbei)),
    'und keine wird als erinnert vermerkt');
end; $f$;

/** Wann die Erinnerung zurückgesetzt wird (aus alt/35). */
create or replace function tests.test_erinnerung_nach_verschieben()
returns setof text language plpgsql as $f$
declare v uuid := tests.veranstaltung(p_beginn => now() + interval '5 days', p_schluss => now() + interval '1 day');
        w uuid := tests.veranstaltung(p_beginn => now() + interval '1 day');
begin
  perform tests.person();
  perform private.veranstaltungen_erinnern();
  return next ok((select bool_and(erinnert_am is not null) from public.veranstaltungen where id in (v, w)), 'Beide sind erinnert');
  update public.veranstaltungen set anmeldeschluss = now() + interval '12 hours' where id = v;
  return next ok((select erinnert_am is not null from public.veranstaltungen where id = v), 'Schluss nach vorn: bleibt erinnert');
  update public.veranstaltungen set ort = 'Halle', titel = 'Anders' where id = v;
  return next ok((select erinnert_am is not null from public.veranstaltungen where id = v), 'andere Änderung: bleibt erinnert');
  update public.veranstaltungen set beginn = now() + interval '6 days', ende = null where id = w;
  return next ok((select erinnert_am is null from public.veranstaltungen where id = w), 'Beginn später ohne eigenen Schluss: zurückgesetzt');
end; $f$;

/** Entwurf: keine Ankündigung, mit Anmeldungen nicht löschbar (aus alt/27 und alt/36). */
create or replace function tests.test_entwurf_ankuendigen_loeschen()
returns setof text language plpgsql as $f$
declare a record; vs record; v uuid := tests.veranstaltung(p_stand => 'entwurf');
begin
  select * into a from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.act_as(vs.auth_id);
  return next is(public.veranstaltung_ankuendigen(v), 0, 'Ein Entwurf wird nicht angekündigt');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen where veranstaltung_id = v), 0, 'keine Nachricht');
  insert into public.anmeldungen (veranstaltung_id, person_id) values (v, a.person_id);
  return next tests.als_wirft(vs.auth_id, format('select public.veranstaltung_loeschen(%L)', v), '22023',
    'Nur ein Entwurf ohne Anmeldungen lässt sich löschen.', 'Entwurf mit Anmeldungen nicht löschen');
end; $f$;

/** veranstaltungen_fuer_mich: eigene Forderung, auch erlassen; keine fremde (aus alt/42). */
create or replace function tests.test_fuer_mich_forderung()
returns setof text language plpgsql as $f$
declare a record; b record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_schluss => now() + interval '1 day'); v_fa uuid; v_fb uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  update public.veranstaltungen set anmeldeschluss = now() - interval '1 minute' where id = v;
  perform private.veranstaltungsgebuehren_erzeugen();
  select f.id into v_fa from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id where x.veranstaltung_id = v and x.person_id = a.person_id;
  select f.id into v_fb from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id where x.veranstaltung_id = v and x.person_id = b.person_id;
  perform tests.bezahlen(v_fa, 'erlass');
  perform tests.act_as(a.auth_id);
  return next ok((select x.meine_forderung_id = v_fa and x.meine_forderung_stand = 'erlassen' and x.meine_gebuehr_cent = 1000
                    from public.veranstaltungen_fuer_mich() x where x.id = v), 'Eine erlassene Gebühr steht mit Stand erlassen da (neu)');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  return next is((select x.meine_forderung_id from public.veranstaltungen_fuer_mich() x where x.id = v), v_fb, 'b sieht nur seine eigene Forderung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Wer ausgetreten ist, aber noch nicht abgearbeitet, rückt nicht nach (aus alt/29). */
create or replace function tests.test_beendete_mitgliedschaft_rueckt_nicht_nach()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v uuid := tests.veranstaltung(p_plaetze => 1);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v);
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = b.person_id;
  perform tests.act_as(a.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'wartend'::public.anmeldestand, 'Die beendete Mitgliedschaft rückt nicht nach');
  return next is(tests.anmeldestand(v, c.person_id), 'angemeldet'::public.anmeldestand, 'der Nächste schon');
end; $f$;

/** Entscheidung von Lucas zu PR 226, Punkt 4: „nachgerückt“ nur beim echten Nachrücken. */
create or replace function tests.test_nachgerueckt_nur_beim_nachruecken()
returns setof text language plpgsql as $f$
declare a record; b record; vs record; v uuid := tests.veranstaltung(p_plaetze => 1);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);   -- wartet
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_anlegen(v, b.person_id);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, b.person_id), 'angemeldet'::public.anmeldestand, 'Die Verwaltung meldet die Wartende an');
  return next is(tests.nachrichten(v, b.person_id, 'veranstaltung_nachgerueckt'), 0, 'ohne Nachricht „nachgerückt“');
  return next ok(not exists (select 1 from pg_trigger where tgname = 'anmeldungen_nachgerueckt'), 'Es gibt keinen Trigger dafür');
end; $f$;

/** Durchsicht Lucas (09.12.2026): Erinnerung für ein Kind ohne Zugang geht an den Vertreter. */
create or replace function tests.test_erinnerung_kind_ohne_zugang()
returns setof text language plpgsql as $f$
declare q record; qk record; v uuid := tests.veranstaltung(p_beginn => now() + interval '5 days', p_schluss => now() + interval '1 day');
begin
  select * into q from tests.person('Quirin', null, true, false) limit 1;
  select * into qk from tests.kind(q.person_id) limit 1;       -- ohne Zugang
  perform private.veranstaltungen_erinnern();
  return next is(tests.nachrichten(v, qk.person_id, 'veranstaltung_erinnerung'), 0, 'Das Kind ohne Zugang bekommt nichts');
  return next is((select array_agg(betrifft_id) from public.benachrichtigungen
                   where veranstaltung_id = v and empfaenger_id = q.person_id and art = 'veranstaltung_erinnerung'),
    array[qk.person_id], 'Der Vertreter bekommt eine Erinnerung, die das Kind betrifft');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Veranstaltungen sind eingespielt');
select * from extensions.finish();
