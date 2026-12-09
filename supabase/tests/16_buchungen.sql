-- ===========================================================================
-- Buchen (Spezifikation Paket 5, Abschnitte 4.1 bis 4.3 und die Lese-RPCs)
--
-- Pflichtpunkte aus Abschnitt 8:
--    3  Elternteil bucht für sein Kind: test_buchung_fuer_kind
--    4  Elternteil storniert die Buchung seines Kindes, eine fremde Person
--       nicht: test_buchung_stornieren
--    5  Kind als Mitspieler, Nachricht an Kind und Elternteil:
--       test_benachrichtigung_beim_eintragen
--    6  p_sucht leer: test_buchung_sucht_leer
--    7  (Teil) stillgelegter Platz: test_buchung_platz_stillgelegt
--    8  Nicht-Mitglied und doppelter Eintrag: test_buchung_mitspieler_pruefen
--   10  (Teil) buchung_stornieren weist eine Sperrung ab:
--       test_stornieren_weist_sperrung_ab
--   11  jede RPC der Mitglieder ohne Onboarding:
--       test_mitglieder_rpcs_ohne_onboarding
--   22  anon und Theke: test_anon_und_theke
--
-- Übernommen aus alt/03_rpc_bookings.sql, alt/05_meine_buchungen.sql (ohne
-- my_notifications und den Zähler, Paket 8), alt/32_haertung_welle3.sql
-- (Sperre der Zeile), alt/36_pgtap_luecken.sql (mein_kontingent),
-- alt/38_verwaltungsprotokoll.sql (Buchungen), alt/43_security_audit.sql
-- (Mengengrenze beim Anlegen), alt/02_rls.sql (Theke) und
-- alt/23_onboarding.sql (offenes Onboarding sperrt).
-- ===========================================================================

/** Eine Einstellung für die Dauer des Tests. */
create or replace function tests.setze(p_schluessel text, p_wert jsonb)
returns void
language sql as $f$
  update public.einstellungen set wert = p_wert where schluessel = p_schluessel;
$f$;

/** Der Name einer Person, auch nach dem Rollenwechsel lesbar. */
create or replace function tests.name(p_person uuid)
returns text
language sql
security definer
set search_path = ''
as $f$
  select private.person_name(p_person);
$f$;
grant execute on function tests.name(uuid) to authenticated;

/** Die Sperrmodi auf der Zeile einer Belegung (aus alt/32_haertung_welle3.sql). */
create or replace function tests.sperrmodi(p_belegung uuid)
returns text[]
language plpgsql as $f$
declare v_modi text[];
begin
  create extension if not exists pgrowlocks with schema extensions;
  select coalesce(array_agg(m), '{}') into v_modi
  from extensions.pgrowlocks('public.belegungen') r, unnest(r.modes) m
  where r.locked_row = (select ctid from public.belegungen where id = p_belegung);
  return v_modi;
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.1 buchung_anlegen
-- ---------------------------------------------------------------------------

create or replace function tests.test_buchung_anlegen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v_platz uuid := tests.platz(); v_id uuid; v_doppel uuid;
        s1 timestamptz := tests.slot(2, 10); s2 timestamptz := tests.slot(2, 13); s3 timestamptz := tests.slot(2, 15);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;

  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'einzel', array[b.person_id]);
  v_doppel := public.buchung_anlegen(v_platz, s2, 'doppel', array[b.person_id, c.person_id, d.person_id]);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'')', v_platz, s3),
    '22023', 'Für "Einzel" musst du mindestens einen Mitspieler angeben.', 'Eine Buchung ohne Mitspieler wird abgelehnt');
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast vom Nachbarverein''])',
                              v_platz, s3),
    'Ein Gast erfüllt die Mitspielerpflicht');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''doppel'', array[%L]::uuid[])', v_platz, s3 + interval '2 hours', b.person_id),
    '22023', '"Doppel" braucht mindestens 3 Spieler.', 'Ein Doppel mit einem Mitspieler wird abgewiesen');
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''doppel'', array[%L]::uuid[], ''{}''::text[], true)',
                              v_platz, s3 + interval '2 hours', b.person_id),
    'mit Suche ist es erlaubt');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_platz, s3 + interval '4 hours', a.person_id),
    '22023', 'Du bist als Bucher schon dabei und musst dich nicht als Mitspieler eintragen.', 'Der Bucher steht nicht in der Liste');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''  ''])', v_platz, s3 + interval '4 hours'),
    '22023', 'Gastname darf nicht leer sein.', 'Ein Gastname ist nicht leer');
  perform set_config('role', 'postgres', true);

  return next isnt(v_id, null, 'Eine Buchung mit Mitspieler wird angelegt');
  return next is((select row(person_id, angelegt_von, sorte, sucht_mitspieler)::text from public.belegungen where id = v_id),
    row(a.person_id, a.person_id, 'buchung', false)::text, 'Bucher und Anleger sind das Mitglied');
  return next is((select array_agg(person_id) from public.mitspieler where belegung_id = v_id), array[b.person_id],
    'Der Mitspieler ist eingetragen');
  return next is((select upper(zeit) - lower(zeit) from public.belegungen where id = v_doppel), interval '1 hour',
    'Auch das Doppel dauert 60 Minuten');
end; $f$;

create or replace function tests.test_buchung_zeitregeln()
returns setof text language plpgsql as $f$
declare a record; b record; v_platz uuid := tests.platz();
        s_weit timestamptz := tests.slot(30, 10); s_alt timestamptz := tests.slot(-1, 10);
        s_frueh timestamptz := tests.slot(2, 6); s_spaet timestamptz := tests.slot(2, 21);
        s_krumm timestamptz := tests.slot(2, 10) + interval '17 minutes';
        s_halb timestamptz := tests.slot(2, 18) + interval '30 minutes';
        s_viertel timestamptz := tests.slot(3, 18) + interval '15 minutes';
        v_sql text := 'select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])';
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;

  perform tests.act_as(a.auth_id);
  return next throws_ok(format(v_sql, v_platz, s_weit, b.person_id),
    '22023', 'Es kann höchstens 7 Tage im Voraus gebucht werden.', 'Weiter als 7 Tage im Voraus wird abgelehnt');
  return next throws_ok(format(v_sql, v_platz, s_alt, b.person_id),
    '22023', 'Dieser Zeitpunkt liegt in der Vergangenheit.', 'in der Vergangenheit ebenso');
  return next throws_ok(format(v_sql, v_platz, s_frueh, b.person_id),
    '22023', 'Vor 08:00 Uhr wird nicht gespielt.', 'vor der Öffnung ebenso, Meldung mit „Uhr“');
  return next throws_ok(format(v_sql, v_platz, s_spaet, b.person_id),
    '22023', 'Die Buchung endet nach 21:00 Uhr.', 'und was nach Schluss endet');
  return next throws_ok(format(v_sql, v_platz, s_krumm, b.person_id),
    '22023', 'Startzeit muss auf ein 30-Minuten-Raster fallen.', 'Eine Startzeit neben dem Raster wird abgelehnt');
  return next lives_ok(format(v_sql, v_platz, s_halb, b.person_id), 'Start um :30 wird angenommen');
  return next throws_ok(format(v_sql, v_platz, s_viertel, b.person_id), '22023', null, 'Start um :15 nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Kontingent über Mitspieler, eigenes, Storno gibt frei, 0 ist unbegrenzt; aus alt/03 und alt/36. */
create or replace function tests.test_buchung_kontingent()
returns setof text language plpgsql as $f$
declare n_b text;
        a record; b record; c record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid;
        s1 timestamptz := tests.slot(1, 10); s2 timestamptz := tests.slot(2, 10); s3 timestamptz := tests.slot(3, 10);
        s4 timestamptz := tests.slot(4, 10); s5 timestamptz := tests.slot(5, 10);
        v_sql text := 'select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])';
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  n_b := tests.name(b.person_id);

  -- 0 heißt unbegrenzt.
  perform tests.act_as(a.auth_id);
  perform public.buchung_anlegen(v_p1, s1, 'einzel', array[b.person_id]);
  perform public.buchung_anlegen(v_p1, s2, 'einzel', array[b.person_id]);
  return next lives_ok(format(v_sql, v_p1, s3, b.person_id), 'Bei Kontingent 0 geht die dritte Buchung');
  return next is((select row(k.belegt, k.erlaubt)::text from public.mein_kontingent() k), '(3,0)',
    'mein_kontingent: drei belegt, 0 erlaubt (unbegrenzt)');
  perform set_config('role', 'postgres', true);

  perform tests.setze('buchung.max_offen', '3');
  perform tests.act_as(c.auth_id);
  return next throws_ok(format(v_sql, v_p2, s4, b.person_id),
    '23514', format('%s hat bereits 3 offene Buchungen und kann nicht mitspielen.', n_b),
    'Mitspielen zählt aufs eigene Kontingent');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format(v_sql, v_p2, s4, c.person_id),
    '23514', 'Du hast bereits 3 offene Buchungen. Mehr sind nicht möglich.', 'Das eigene Kontingent ist voll');
  v_id := (select x.belegung_id from public.meine_buchungen() x order by x.beginn limit 1);
  perform public.buchung_stornieren(v_id);
  return next lives_ok(format(v_sql, v_p2, s5, c.person_id), 'Nach dem Storno geht es wieder');
  return next is((select row(k.belegt, k.erlaubt)::text from public.mein_kontingent() k), '(3,3)',
    'mein_kontingent zählt nur Geltendes');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_buchung_platz_belegt()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(2, 16);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.sperrung(v_platz, tests.slot(2, 18), tests.slot(2, 20));

  perform tests.act_as(a.auth_id);
  perform public.buchung_anlegen(v_platz, s1, 'einzel', array[b.person_id]);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(c.auth_id);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_platz, s1),
    '23P01', 'Dieser Platz ist zu der Zeit bereits belegt.', 'Ein belegter Platz wird mit Meldung abgelehnt');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_platz, s1 + interval '150 minutes'),
    '23P01', 'Dieser Platz ist zu der Zeit bereits belegt.', 'eine Sperrung ebenso');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 7 (Teil). */
create or replace function tests.test_buchung_platz_stillgelegt()
returns setof text language plpgsql as $f$
declare a record; v_still uuid := tests.platz(false); s1 timestamptz := tests.slot(2, 10); v_fremd uuid := gen_random_uuid();
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_still, s1),
    '23514', 'Dieser Platz ist stillgelegt.', 'Ein stillgelegter Platz lässt sich nicht buchen');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_fremd, s1),
    'P0002', 'Diesen Platz gibt es nicht.', 'ein unbekannter auch nicht');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''quatsch'')', v_still, s1),
    '22023', 'Die Buchungsart "quatsch" gibt es nicht.', 'Eine unbekannte Art wird abgewiesen, mit Punkt, damit die Oberfläche sie zeigt');
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''training'')', v_still, s1),
    '22023', 'Die Art "Training" ist eine Sperrung und kann nicht regulär gebucht werden.', 'eine Sperrungsart ebenso');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 6. */
create or replace function tests.test_buchung_sucht_leer()
returns setof text language plpgsql as $f$
declare a record; b record; v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  return next throws_ok(
    format('select public.buchung_anlegen(%L, %L, ''doppel'', array[%L]::uuid[], ''{}''::text[], null)', v_platz, s1, b.person_id),
    '22023', '"Doppel" braucht mindestens 3 Spieler.', 'p_sucht leer umgeht die Mindestbesetzung nicht');
  return next throws_ok(
    format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], ''{}''::text[], null)', v_platz, s1),
    '22023', 'Für "Einzel" musst du mindestens einen Mitspieler angeben.', 'auch nicht die Mitspielerpflicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 8. */
create or replace function tests.test_buchung_mitspieler_pruefen()
returns setof text language plpgsql as $f$
declare n_b text; n_ohne text; n_ex text;
        a record; b record; c record; ohne record; ex record; gesperrt record; offen record;
        v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(2, 10); v_id uuid;
        v_sql text := 'select public.buchung_anlegen(%L, %L, ''doppel'', array[%L, %L]::uuid[])';
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into ohne from tests.person('Ohne', null, true, false) limit 1;
  select * into ex from tests.person('Ex') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = ex.person_id;
  select * into gesperrt from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = gesperrt.person_id;
  select * into offen from tests.person('Offen') limit 1;
  update public.personen set onboarding_abgeschlossen_am = null where id = offen.person_id;
  n_b := tests.name(b.person_id);
  n_ohne := tests.name(ohne.person_id);
  n_ex := tests.name(ex.person_id);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format(v_sql, v_platz, s1, b.person_id, b.person_id),
    '22023', format('%s steht doppelt in der Liste.', n_b), 'Ein doppelter Eintrag wird abgewiesen');
  return next throws_ok(format(v_sql, v_platz, s1, b.person_id, ohne.person_id),
    '22023', format('%s kann nicht mitspielen.', n_ohne), 'Eine Person ohne Mitgliedschaft spielt nicht mit');
  return next throws_ok(format(v_sql, v_platz, s1, b.person_id, ex.person_id),
    '22023', format('%s kann nicht mitspielen.', n_ex), 'ein Ausgetretener auch nicht');
  return next throws_ok(format(v_sql, v_platz, s1, b.person_id, gesperrt.person_id),
    '22023', null, 'ein Gesperrter nicht');
  return next throws_ok(format(v_sql, v_platz, s1, b.person_id, offen.person_id),
    '22023', null, 'und niemand mit offenem Onboarding');
  v_id := public.buchung_anlegen(v_platz, s1, 'doppel', array[b.person_id, c.person_id]);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[])', v_id, b.person_id, b.person_id),
    '22023', format('%s steht doppelt in der Liste.', n_b), 'Beim Ändern ebenso: doppelt');
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[])', v_id, b.person_id, ohne.person_id),
    '22023', format('%s kann nicht mitspielen.', n_ohne), 'und Nicht-Mitglied');
  perform set_config('role', 'postgres', true);

  -- Wer schon dabei ist, bleibt, auch wenn er inzwischen kein Mitglied mehr ist.
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = c.person_id;
  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[], array[''Gast''])', v_id, b.person_id, c.person_id),
    'Bisherige Mitspieler werden nicht erneut geprüft');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 3. */
create or replace function tests.test_buchung_fuer_kind()
returns setof text language plpgsql as $f$
declare el record; k record; b record; fremd record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid;
        s1 timestamptz := tests.slot(2, 10); s2 timestamptz := tests.slot(3, 10);
begin
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id) limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;

  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  v_id := public.buchung_anlegen(v_p1, s1, 'einzel', array[b.person_id]);
  perform set_config('role', 'postgres', true);

  return next is((select row(person_id, angelegt_von)::text from public.belegungen where id = v_id),
    row(k.person_id, el.person_id)::text, 'Bucher ist das Kind, angelegt hat der Elternteil');

  -- „spielt schon“ zählt für das Kind.
  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_p2, s1, fremd.person_id),
    '23514', format('Du spielst zu dieser Zeit schon auf %s.', (select name from public.plaetze where id = v_p1)),
    '„spielt schon“ gilt für das Kind');
  perform set_config('role', 'postgres', true);

  -- Das Kontingent auch.
  perform tests.setze('buchung.max_offen', '1');
  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_p2, s2, fremd.person_id),
    '23514', 'Du hast bereits 1 offene Buchungen. Mehr sind nicht möglich.', 'Das Kontingent zählt für das Kind');
  return next is((select x.belegt from public.mein_kontingent() x), 1, 'mein_kontingent nennt das des Kindes');
  return next is((select count(*)::integer from public.meine_buchungen() x where x.belegung_id = v_id and x.bin_bucher), 1,
    'meine_buchungen zeigt die Buchung des Kindes');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(el.auth_id);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_p2, s2, fremd.person_id),
    '42501', 'Das geht nur für Mitglieder.', 'Ohne Kopf bucht der Elternteil ohne Mitgliedschaft nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(fremd.auth_id, k.person_id::text);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_p2, s2, b.person_id),
    '42501', null, 'Eine fremde Person bucht nicht für das Kind');
  perform set_config('role', 'postgres', true);
  perform tests.setze('buchung.max_offen', '0');

  -- Das Kind mit eigenem Zugang bucht weiterhin selbst (Entscheidung 1).
  update public.personen set auth_user_id = tests.anmeldung(), email = 'kind-' || substr(k.person_id::text, 1, 8) || '@example.com'
   where id = k.person_id;
  perform tests.act_as((select auth_user_id from public.personen where id = k.person_id));
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_p2, s2 + interval '1 day', b.person_id),
    'Das Kind mit eigenem Zugang bucht selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Mengengrenze beim Anlegen (alt/43_security_audit.sql): die handelnde Person, außer der Platzverwaltung. */
create or replace function tests.test_buchung_mengengrenze()
returns setof text language plpgsql as $f$
declare a record; v1 record; pw record; v_platz uuid := tests.platz(); v_alt uuid;
        s1 timestamptz := tests.slot(3, 10); s2 timestamptz := tests.slot(3, 12);
begin
  select * into a from tests.person() limit 1;
  select * into v1 from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;

  v_alt := tests.buchung(v_platz, tests.slot(6, 10), a.person_id);
  insert into private.besetzung_aenderungen (belegung_id, geaendert_von, angelegt)
  select v_alt, a.person_id, true from generate_series(1, 20);
  insert into private.besetzung_aenderungen (belegung_id, geaendert_von, angelegt)
  select v_alt, pw.person_id, true from generate_series(1, 20);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_platz, s1, v1.person_id),
    '23514', 'Du hast in der letzten Stunde zu viele Buchungen mit Mitspielern angelegt. Bitte versuche es später noch einmal.',
    'Die 21. Buchung mit Mitspielern in einer Stunde wird abgelehnt');
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''doppel'', ''{}''::uuid[], ''{}''::text[], true)', v_platz, s1),
    'Ohne Mitspieler bucht man weiter');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])', v_platz, s2, v1.person_id),
    'Die Platzverwaltung ist ausgenommen, auch der Platzwart');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.2 buchung_stornieren
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 4, dazu alt/03 (fremdes Storno, Admin) und alt/05 (Nachricht mit Grund). */
create or replace function tests.test_buchung_stornieren()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; pw record; el record; k record; v_platz uuid := tests.platz();
        v_id uuid; v_kind uuid; v_lauf uuid; v_text text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id) limit 1;

  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'einzel', array[b.person_id]);
  v_kind := tests.buchung(v_platz, tests.slot(2, 12), k.person_id, 'einzel', array[b.person_id]);
  v_lauf := tests.buchung(v_platz, date_trunc('minute', now()) - interval '10 minutes', a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(fremd.auth_id);
  return next throws_ok(format('select public.buchung_stornieren(%L)', v_id),
    '42501', 'Du kannst nur deine eigenen Buchungen stornieren.', 'Eine fremde Buchung storniert niemand');
  return next throws_ok(format('select public.buchung_stornieren(%L)', gen_random_uuid()),
    'P0002', 'Diese Buchung gibt es nicht.', 'eine unbekannte auch nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(fremd.auth_id, k.person_id::text);
  return next throws_ok(format('select public.buchung_stornieren(%L)', v_kind),
    '42501', null, 'Eine fremde Person storniert die Buchung des Kindes nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(el.auth_id, k.person_id::text);
  return next lives_ok(format('select public.buchung_stornieren(%L, ''Krank'')', v_kind),
    'Der Elternteil storniert die Buchung seines Kindes');
  perform set_config('role', 'postgres', true);
  return next is((select storniert_von from public.belegungen where id = v_kind), el.person_id,
    'storniert von der handelnden Person');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_kind and art = 'buchung_storniert'
                   and empfaenger_id in (k.person_id, el.person_id)), 0,
    'Kind und Elternteil bekommen keine Nachricht über die eigene Tat');

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_stornieren(%L)', v_lauf),
    '23514', 'Die Spielzeit hat bereits begonnen.', 'Nach Spielbeginn storniert der Bucher nicht');
  perform public.buchung_stornieren(v_id, 'Regen');
  return next lives_ok(format('select public.buchung_stornieren(%L)', v_id), 'Ein zweites Storno tut nichts');
  perform set_config('role', 'postgres', true);

  select text into v_text from public.benachrichtigungen
   where belegung_id = v_id and empfaenger_id = b.person_id and art = 'buchung_storniert';
  return next is(v_text, format('Die Buchung am %s wurde storniert. Grund: Regen', private.belegung_text(v_id)),
    'Der Mitspieler erfährt vom Storno, mit Grund');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and empfaenger_id = a.person_id), 0,
    'der Bucher nicht');
  return next is((select row(storniert_von = a.person_id, storno_grund, sucht_mitspieler)::text from public.belegungen where id = v_id),
    '(t,Regen,f)', 'Storno mit Grund, ohne Suche');

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.buchung_stornieren(%L, ''Platz nass'')', v_lauf),
    'Die Platzverwaltung storniert auch nach Spielbeginn eine fremde Buchung');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is not null from public.belegungen where id = v_lauf), 'Die Buchung ist storniert');
end; $f$;

/** Pflichtpunkt 10 (Teil). */
create or replace function tests.test_stornieren_weist_sperrung_ab()
returns setof text language plpgsql as $f$
declare pw record; v_id uuid := tests.sperrung(tests.platz(), tests.slot(2, 10), tests.slot(2, 12));
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select public.buchung_stornieren(%L)', v_id),
    '22023', 'Eine Sperrung hebst du in der Platzverwaltung auf.', 'buchung_stornieren weist eine Sperrung ab');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is null from public.belegungen where id = v_id), 'Die Sperrung gilt weiter');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.3 buchung_austragen (aus alt/05_meine_buchungen.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_buchung_austragen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; fremd record; v_platz uuid := tests.platz(); v_id uuid; v_lauf uuid;
        s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;

  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'doppel', array[b.person_id, c.person_id], array['Gast']);
  return next throws_ok(format('select public.buchung_austragen(%L)', v_id),
    '22023', 'Als Bucher kannst du dich nicht austragen. Storniere die Buchung stattdessen.', 'Der Bucher trägt sich nicht aus');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(fremd.auth_id);
  return next throws_ok(format('select public.buchung_austragen(%L)', v_id),
    '22023', 'Du bist bei dieser Buchung nicht als Mitspieler eingetragen.', 'Wer nicht dabei ist, trägt sich nicht aus');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  return next lives_ok(format('select public.buchung_austragen(%L)', v_id), 'Ein Mitspieler trägt sich aus');
  return next throws_ok(format('select public.buchung_austragen(%L)', v_id),
    '23514', 'Diese Buchung ist storniert.', 'Danach ist die Buchung storniert');
  perform set_config('role', 'postgres', true);

  return next is((select row(storniert_von = b.person_id, sucht_mitspieler)::text from public.belegungen where id = v_id),
    '(t,f)', 'storniert von dem, der sich ausgetragen hat');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id and person_id = b.person_id), 1,
    'Seine Zeile in mitspieler bleibt');
  return next is((select array_agg(art order by art) from public.benachrichtigungen where empfaenger_id = c.person_id),
    array['buchung_storniert'], 'Unverschicktes „eingetragen“ ist weg, der übrige Mitspieler bekommt nur das Storno');
  return next is((select text from public.benachrichtigungen where empfaenger_id = a.person_id and belegung_id = v_id),
    format('%s hat sich ausgetragen. Die Buchung am %s ist storniert.', tests.name(b.person_id), private.belegung_text(v_id)),
    'Der Bucher erfährt, wer sich ausgetragen hat');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = b.person_id), 0,
    'Der Austragende bekommt keine Nachricht');

  v_lauf := tests.buchung(v_platz, date_trunc('minute', now()) - interval '10 minutes', a.person_id, 'einzel', array[b.person_id]);
  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.buchung_austragen(%L)', v_lauf),
    '23514', 'Die Spielzeit hat bereits begonnen.', 'Nach Spielbeginn trägt sich niemand aus');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * Jede ändernde RPC sperrt die Zeile (alt/32_haertung_welle3.sql,
 * Spezifikation 3). pgrowlocks sieht die Sperre nur, solange die Zeile selbst
 * unverändert bleibt; das gilt für Mitspielen und Besetzung ändern, solange die
 * Buchung nicht voll wird. Für die übrigen belegt es der Quelltext.
 */
create or replace function tests.test_aendernde_rpcs_sperren_die_zeile()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_platz uuid := tests.platz(); v_id uuid; v_rpc text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;

  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'doppel', array[c.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_id;
  return next ok(not 'For Update' = any (tests.sperrmodi(v_id)), 'Vorher ist die Zeile nicht gesperrt');
  perform tests.act_as(b.auth_id);
  perform public.buchung_mitspielen(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), true, 'Drei von vier: die Zeile bleibt unverändert');
  return next ok('For Update' = any (tests.sperrmodi(v_id)), 'buchung_mitspielen sperrt die Buchung, bevor es zählt');

  v_id := tests.buchung(v_platz, tests.slot(2, 12), a.person_id, 'doppel', array[c.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_id;
  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[c.person_id], array['Gast']);
  perform set_config('role', 'postgres', true);
  return next ok('For Update' = any (tests.sperrmodi(v_id)), 'buchung_mitspieler_setzen sperrt die Buchung');

  foreach v_rpc in array array['buchung_stornieren(uuid,text)', 'buchung_austragen(uuid)', 'buchung_mitspielen(uuid)',
                               'buchung_suche_setzen(uuid,boolean,numeric,numeric,text)',
                               'buchung_mitspieler_setzen(uuid,uuid[],text[])'] loop
    return next ok(pg_get_functiondef(('public.' || v_rpc)::regprocedure)
                     ~ 'from public\.belegungen where id = p_id for update',
      v_rpc || ' liest die Belegung mit for update');
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- Nachrichten
-- ---------------------------------------------------------------------------

/** alt/05 und Pflichtpunkt 5. */
create or replace function tests.test_benachrichtigung_beim_eintragen()
returns setof text language plpgsql as $f$
declare a record; b record; el record; k record; v_platz uuid := tests.platz(); v_id uuid; s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into el from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(el.person_id) limit 1;

  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'doppel', array[b.person_id, k.person_id]);
  perform set_config('role', 'postgres', true);

  return next is((select row(titel, text)::text from public.benachrichtigungen where empfaenger_id = b.person_id),
    row('Du bist als Mitspieler eingetragen',
        format('%s hat dich für %s eingetragen.', tests.name(a.person_id), private.belegung_text(v_id)))::text,
    'Der eingetragene Mitspieler wird benachrichtigt');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id), 0,
    'Der Bucher bekommt keine Nachricht über die eigene Tat');
  return next is(
    (select array_agg(empfaenger_id::text order by empfaenger_id::text) from public.benachrichtigungen
      where belegung_id = v_id and art = 'buchung_eingetragen' and betrifft_id = k.person_id),
    (select array_agg(x::text order by x::text) from unnest(array[k.person_id, el.person_id]) x),
    'Wird ein Kind eingetragen, bekommen Kind und Elternteil die Nachricht, betrifft ist das Kind');
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen
-- ---------------------------------------------------------------------------

create or replace function tests.test_meine_buchungen()
returns setof text language plpgsql as $f$
declare n_b text;
        a record; b record; c record; v_platz uuid := tests.platz(); v_id uuid; v_storno uuid;
        s1 timestamptz := tests.slot(2, 10); s2 timestamptz := tests.slot(2, 12); v_z record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  n_b := tests.name(b.person_id);

  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'einzel', array[b.person_id]);
  v_storno := public.buchung_anlegen(v_platz, s2, 'einzel', array[b.person_id]);
  perform public.buchung_stornieren(v_storno);
  select * into v_z from public.meine_buchungen() x where x.belegung_id = v_id;
  return next is(v_z.bin_bucher, true, 'Der Bucher findet seine Buchung, als Bucher gekennzeichnet');
  return next is(v_z.spieler, array[n_b], 'mit den Mitspielern');
  return next is((select count(*)::integer from public.meine_buchungen() x where x.belegung_id = v_storno), 0,
    'Eine stornierte Buchung steht nicht in der Liste');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  return next is((select x.bin_bucher from public.meine_buchungen() x where x.belegung_id = v_id), false,
    'Der Mitspieler findet dieselbe Buchung, nicht als Bucher');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(c.auth_id);
  return next is((select count(*)::integer from public.meine_buchungen()), 0, 'Ein Unbeteiligter sieht sie nicht in seiner Liste');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/03 (day_schedule kennt den Bucher), ist_eigene, bin_dabei, frei nie negativ. */
create or replace function tests.test_tagesplan()
returns setof text language plpgsql as $f$
declare n_a text;
        a record; b record; c record; d record; e record; v_platz uuid := tests.platz(); v_id uuid; v_sperre uuid;
        s1 timestamptz := tests.slot(2, 10); v_tag date := private.heute() + 2; v_z record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into e from tests.person() limit 1;
  n_a := tests.name(a.person_id);
  -- Altbestand mit mehr Spielern, als die Art erlaubt: frei bleibt 0.
  v_id := tests.buchung(v_platz, s1, a.person_id, 'einzel', array[b.person_id, c.person_id], array['Gast']);
  v_sperre := tests.sperrung(v_platz, tests.slot(2, 14), tests.slot(2, 16));

  perform tests.act_as(a.auth_id);
  select * into v_z from public.tagesplan(v_tag) x where x.belegung_id = v_id;
  return next is(row(v_z.bucher_id, v_z.ist_eigene, v_z.bin_dabei)::text, row(a.person_id, true, false)::text,
    'Der Bucher: mit seiner Id, ist_eigene, nicht bin_dabei');
  return next is(v_z.frei, 0, 'frei ist nie negativ');
  return next is(v_z.gaeste, array['Gast'], 'Gäste stehen getrennt');
  return next is((select x.sorte::text || '/' || x.frei from public.tagesplan(v_tag) x where x.belegung_id = v_sperre), 'sperrung/0',
    'Die Sperrung steht im Plan');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  select * into v_z from public.tagesplan(v_tag) x where x.belegung_id = v_id;
  return next is(row(v_z.ist_eigene, v_z.bin_dabei)::text, '(f,t)', 'Der Mitspieler: bin_dabei');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  select * into v_z from public.tagesplan(v_tag) x where x.belegung_id = v_id;
  return next is(row(v_z.ist_eigene, v_z.bin_dabei)::text, '(f,f)', 'Ein Unbeteiligter: weder noch');
  return next is(row(v_z.bucher_name, (select array_agg(x order by x) from unnest(v_z.spieler_ids) x))::text, row(n_a,
                 (select array_agg(x order by x) from unnest(array[b.person_id, c.person_id]) x))::text,
    'sieht aber Bucher und Besetzung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Protokoll der Buchungen (alt/38_verwaltungsprotokoll.sql, Spezifikation 5.3). */
create or replace function tests.test_protokoll_buchungen()
returns setof text language plpgsql as $f$
declare a record; b record; v record; vk record; k record; v_platz uuid := tests.platz(); v_id uuid; v_kind uuid; v_fremd uuid;
        s1 timestamptz := tests.slot(2, 10); s2 timestamptz := tests.slot(2, 12); s3 timestamptz := tests.slot(2, 14);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into vk from tests.person('Vorstand mit Kind', 'vorstand') limit 1;
  select * into k from tests.kind(vk.person_id) limit 1;

  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'einzel', array[b.person_id]);
  perform public.buchung_stornieren(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'belegungen' and zeile_id = v_id), 0,
    'Was ein Mitglied für sich tut, steht nicht im Protokoll');

  perform tests.act_as_fuer(vk.auth_id, k.person_id::text);
  v_kind := public.buchung_anlegen(v_platz, s2, 'einzel', array[b.person_id]);
  perform public.buchung_stornieren(v_kind);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'belegungen' and zeile_id = v_kind), 0,
    'was ein Vorstand für sein Kind tut, auch nicht');

  perform tests.act_as(a.auth_id);
  v_fremd := public.buchung_anlegen(v_platz, s3, 'einzel', array[b.person_id]);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  perform public.buchung_stornieren(v_fremd, 'Platz nass');
  perform set_config('role', 'postgres', true);
  return next is((select row(aktion, betrifft_id, gehandelt_von, aenderung ? 'storniert_am', aenderung ? 'storno_grund')::text
                    from public.protokoll where tabelle = 'belegungen' and zeile_id = v_fremd),
    row('geaendert', a.person_id, v.person_id, true, false)::text,
    'Storniert der Vorstand eine fremde Buchung, steht es im Protokoll, ohne den Grund');
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechte
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 11 und alt/23_onboarding.sql. */
create or replace function tests.test_mitglieder_rpcs_ohne_onboarding()
returns setof text language plpgsql as $f$
declare a record; n record; v_id uuid; v_aufruf text; v_tag date := private.heute() + 2;
begin
  select * into a from tests.person() limit 1;
  select * into n from tests.person('Neu') limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id, 'doppel', array[n.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_id;
  update public.personen set onboarding_abgeschlossen_am = null where id = n.person_id;

  perform tests.act_as(n.auth_id);
  foreach v_aufruf in array array[
    format('select public.buchung_anlegen(%L, now(), ''einzel'')', gen_random_uuid()),
    format('select public.buchung_stornieren(%L)', v_id),
    format('select public.buchung_austragen(%L)', v_id),
    format('select public.buchung_mitspielen(%L)', v_id),
    format('select public.buchung_suche_setzen(%L, false)', v_id),
    format('select public.buchung_mitspieler_setzen(%L)', v_id),
    'select * from public.mein_kontingent()',
    'select * from public.meine_buchungen()',
    'select * from public.offene_spiele()',
    format('select * from public.tagesplan(%L)', v_tag),
    'select * from public.buchungsregeln()',
    'select * from public.plaetze_aktiv()',
    'select * from public.belegungsarten_aktiv(''buchung'')'] loop
    return next throws_ok(v_aufruf, '42501', 'Das geht nur für Mitglieder.', 'Ohne Onboarding: ' || v_aufruf);
  end loop;
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 22: anon führt keine RPC aus; die Theke liest nur buchungsregeln (alt/02_rls.sql). */
create or replace function tests.test_anon_und_theke()
returns setof text language plpgsql as $f$
declare v_theke uuid := tests.anmeldung(); v_liste text; v_aufruf text; v_tag date := private.heute();
begin
  select string_agg(p.proname, ', ') into v_liste
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('anon', p.oid, 'execute')
    and (p.proname like 'buchung%' or p.proname like 'belegung%' or p.proname like 'platz%' or p.proname like 'plaetze%'
         or p.proname like 'sperrung%' or p.proname like 'serie%' or p.proname in
           ('mein_kontingent', 'meine_buchungen', 'offene_spiele', 'tagesplan', 'buchungsregeln'));
  return next is(v_liste, null, 'anon führt keine RPC des Pakets aus');

  -- Die Theke kommt erst mit Paket 8; bis dahin steht sie hier für die Dauer
  -- des Tests.
  execute format($q$create or replace function private.ist_theke() returns boolean language sql stable
                    security definer set search_path = '' as $b$ select private.anmeldung() = %L::uuid $b$$q$, v_theke);

  perform tests.act_as(v_theke);
  return next is((select r.gastgebuehr_cent from public.buchungsregeln() r), 1000, 'Die Theke liest buchungsregeln');
  foreach v_aufruf in array array[
    format('select * from public.tagesplan(%L)', v_tag), 'select * from public.offene_spiele()',
    'select * from public.plaetze_aktiv()', 'select * from public.mein_kontingent()'] loop
    return next throws_ok(v_aufruf, '42501', null, 'Die Theke nicht: ' || v_aufruf);
  end loop;
  return next is((select count(*)::integer from public.belegungen) + (select count(*)::integer from public.plaetze)
                 + (select count(*)::integer from public.mitspieler), 0, 'und sieht keine Zeile');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/43_security_audit.sql: wer ungefragt eingetragen wurde, kommt raus und bucht selbst. */
create or replace function tests.test_ungefragt_eingetragen_kommt_raus()
returns setof text language plpgsql as $f$
declare a record; opfer record; c record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid; s1 timestamptz := tests.slot(2, 14);
begin
  select * into a from tests.person() limit 1;
  select * into opfer from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_p1, s1, 'doppel', array[opfer.person_id, c.person_id]);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(opfer.auth_id);
  return next lives_ok(format('select public.buchung_austragen(%L)', v_id), 'Wer ungefragt eingetragen wurde, trägt sich aus, auch unter der Untergrenze');
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''doppel'', ''{}''::uuid[], ''{}''::text[], true)', v_p2, s1),
    'und bucht danach zur selben Zeit selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/36_pgtap_luecken.sql: wer nur mitspielt, hat eine offene Buchung. */
create or replace function tests.test_kontingent_als_mitspieler()
returns setof text language plpgsql as $f$
declare a record; b record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id, 'einzel', array[b.person_id]);
  perform tests.buchung(tests.platz(), tests.slot(-2, 10), a.person_id, 'einzel', array[b.person_id]);
  perform tests.act_as(b.auth_id);
  return next is((select k.belegt from public.mein_kontingent() k), 1, 'Wer nur mitspielt, hat eine; Vergangenes zählt nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/38_verwaltungsprotokoll.sql: Änderungen ohne Konto (Seed, Wartung) stehen bei Belegungen nicht im Protokoll. */
create or replace function tests.test_protokoll_ohne_konto()
returns setof text language plpgsql as $f$
declare a record; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  perform set_config('request.jwt.claims', null, true);
  v_id := tests.buchung(tests.platz(), tests.slot(5, 9), a.person_id, 'einzel');
  return next is((select count(*)::integer from public.protokoll where zeile_id = v_id), 0,
    'Eine Buchung ohne Konto steht nicht im Protokoll');
end; $f$;

/** alt/43_security_audit.sql: Belegungen, die länger als eine Woche vorbei sind, sehen nur Beteiligte. */
create or replace function tests.test_tagesplan_alte_belegungen()
returns setof text language plpgsql as $f$
declare a record; b record; x record; pw record; v_platz uuid := tests.platz(); v_alt uuid; v_neu uuid;
        v_tag_alt date := private.heute() - 30; v_tag_neu date := private.heute() - 3;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into x from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_alt := tests.buchung(v_platz, tests.slot(-30, 12), a.person_id, 'einzel', array[b.person_id]);
  v_neu := tests.buchung(v_platz, tests.slot(-3, 12), a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(x.auth_id);
  return next is((select count(*)::integer from public.tagesplan(v_tag_alt) t where t.belegung_id = v_alt), 0,
    'Ein Unbeteiligter sieht die Buchung von vor einem Monat nicht im Tagesplan');
  return next is((select count(*)::integer from public.tagesplan(v_tag_neu) t where t.belegung_id = v_neu), 1,
    'die von vor drei Tagen schon');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  return next is((select count(*)::integer from public.tagesplan(v_tag_alt) t where t.belegung_id = v_alt), 1, 'Der Mitspieler sieht seine alte');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.tagesplan(v_tag_alt) t where t.belegung_id = v_alt), 1, 'der Platzwart auch');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Befund pruefer: Auch beim Ändern der Besetzung muss der Platz aktiv sein (4.5, Prüfung 2 aus 4.1). */
create or replace function tests.test_mitspieler_setzen_stillgelegt()
returns setof text language plpgsql as $f$
declare a record; b record; v_platz uuid := tests.platz(); v_id uuid; s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  v_id := tests.buchung(v_platz, s1, a.person_id, 'einzel', array[b.person_id]);
  update public.plaetze set aktiv = false where id = v_platz;
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, ''{}''::uuid[], array[''Gast''])', v_id),
    '23514', 'Dieser Platz ist stillgelegt.', 'Auf einem stillgelegten Platz ändert sich die Besetzung nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Befund pruefer: pruefe_darf_buchen hält ein Kind ab, solange plaetze_buchen nicht erlaubt ist. */
create or replace function tests.test_kind_ohne_buchrecht()
returns setof text language plpgsql as $f$
declare eltern record; k record; v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(2, 10);
begin
  select * into eltern from tests.person() limit 1;
  select * into k from tests.kind(eltern.person_id, true) limit 1;
  update public.einstellungen set wert = wert - 'plaetze_buchen' where schluessel = 'minderjaehrige.erlaubt';
  perform tests.act_as(k.auth_id);
  return next throws_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_platz, s1),
    '42501', 'Plätze bucht für dich dein Elternteil.', 'Ohne plaetze_buchen bucht ein Kind nicht selbst');
  perform set_config('role', 'postgres', true);
  update public.einstellungen set wert = wert || '["plaetze_buchen"]'::jsonb where schluessel = 'minderjaehrige.erlaubt';
  perform tests.act_as(k.auth_id);
  return next lives_ok(format('select public.buchung_anlegen(%L, %L, ''einzel'', ''{}''::uuid[], array[''Gast''])', v_platz, s1),
    'mit dem Recht schon');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Buchens sind eingespielt');
select * from extensions.finish();
