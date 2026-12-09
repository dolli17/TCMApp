-- ===========================================================================
-- Paket 8: Benachrichtigungen, Arten, Kanäle, Lesen und Geräte
-- (docs/umbau/08-uebriges.md, Abschnitte 4 und 5)
--
-- Pflichtpunkte aus Abschnitt 10:
--    6  Katalog: test_katalog_*, test_jede_art_im_katalog
--    7  mail_zustellbar, push_zustellbar: test_mail_zustellbar, test_push_zustellbar
--    9  Vertreter: test_vertreter_*
--   10  Lesen, Zählen, Abhaken: test_meine_benachrichtigungen, test_gelesen
--   11  Push-Geräte: test_push_geraet_*
--   15  Onboarding: test_onboarding_einstellungen
-- Punkt 8 (unzustellbare Pflichtmail) steht in 29_versand.sql.
--
-- Übernommen aus alt/09_benachrichtigungs_mails.sql (Testadressen, Wahl
-- alle/wichtige/keine), alt/16_benachrichtigungs_pushes.sql (Umzug, RLS),
-- alt/05_meine_buchungen.sql (nur eigene, Zähler), alt/12 und alt/14
-- (Vorabankündigung und Rücklastschrift sind Mail-Arten), alt/21_umsetzen.sql
-- (Verlegung als Mail und Push), alt/23_onboarding.sql (offenes Onboarding
-- liest Benachrichtigungen), alt/34, alt/36 und alt/42 (Push-Geräte).
-- ===========================================================================

/**
 * Gibt der Person eine Adresse, an die Mails gehen dürfen (keine Testadresse).
 * Die Domain ist erfunden; ein Versand findet in den Tests nie statt.
 */
create or replace function tests.mailadresse(p_person uuid)
returns void
language sql as $f$
  update public.personen set email = 'zztest-' || substr(p_person::text, 1, 8) || '@zztest-verein.de'
  where id = p_person;
$f$;

/** Setzt die Mail-Vorliebe (alle, wichtige, keine) direkt. */
create or replace function tests.mailwahl(p_person uuid, p_wert text)
returns void
language plpgsql as $f$
begin
  delete from public.merkmale m using public.merkmalsarten a
   where a.id = m.merkmalsart_id and a.code = 'mailbenachrichtigung' and m.person_id = p_person;
  insert into public.merkmale (person_id, merkmalsart_id, option_id, gesetzt_von)
  select p_person, a.id, o.id, p_person
  from public.merkmalsarten a join public.merkmalsoptionen o on o.merkmalsart_id = a.id
  where a.code = 'mailbenachrichtigung' and o.wert = p_wert;
end; $f$;

/** Meldet ein Push-Gerät direkt an. */
create or replace function tests.geraet(p_person uuid, p_token text default null, p_anbieter text default 'apns')
returns text
language plpgsql as $f$
declare v_token text := coalesce(p_token, 'tok-' || gen_random_uuid()::text);
begin
  insert into public.push_geraete (person_id, token, plattform, anbieter)
  values (p_person, v_token, case p_anbieter when 'fcm' then 'android' else 'ios' end, p_anbieter);
  return v_token;
end; $f$;

/**
 * Die Arten, die eine Funktion in public oder private an die Melde-Hilfen
 * gibt: In jedem Aufruf wird das Argument mit der Art herausgegriffen
 * (Klammern und Zeichenketten beachtet) und jede Zeichenkette darin
 * geliefert. Arten in Variablen sieht der Test nicht; die fängt der
 * Fremdschlüssel.
 */
create or replace function tests.art_argumente()
returns table (funktion text, art text)
language plpgsql as $f$
declare
  r record; v_s text; v_ziel text; v_pos int; v_i int; v_tiefe int; v_args text[]; v_arg text; v_c text;
  v_in_str boolean; v_index int; v_m text[];
begin
  for r in select p.oid::regprocedure::text as name, p.prosrc from pg_proc p
           where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prolang <> 13 loop
    foreach v_ziel in array array['private.benachrichtigen(', 'private.belegung_melden(', 'private.veranstaltung_melden(',
                                   'private.veranstaltung_rundnachricht(', 'private.verwaltung_benachrichtigen('] loop
      v_index := case v_ziel when 'private.veranstaltung_rundnachricht(' then 2
                             when 'private.verwaltung_benachrichtigen(' then 2 else 3 end;
      v_s := r.prosrc;
      loop
        v_pos := strpos(v_s, v_ziel);
        exit when v_pos = 0;
        v_s := substr(v_s, v_pos + length(v_ziel));
        v_args := '{}'; v_arg := ''; v_tiefe := 0; v_in_str := false; v_i := 1;
        while v_i <= length(v_s) loop
          v_c := substr(v_s, v_i, 1);
          if v_c = '''' then v_in_str := not v_in_str; v_arg := v_arg || v_c;
          elsif v_in_str then v_arg := v_arg || v_c;
          elsif v_c = '(' then v_tiefe := v_tiefe + 1; v_arg := v_arg || v_c;
          elsif v_c = ')' and v_tiefe = 0 then v_args := v_args || v_arg; exit;
          elsif v_c = ')' then v_tiefe := v_tiefe - 1; v_arg := v_arg || v_c;
          elsif v_c = ',' and v_tiefe = 0 then v_args := v_args || v_arg; v_arg := '';
          else v_arg := v_arg || v_c; end if;
          v_i := v_i + 1;
        end loop;
        if cardinality(v_args) >= v_index then
          for v_m in select regexp_matches(v_args[v_index], '''([^'']*)''', 'g') loop
            funktion := r.name; art := v_m[1]; return next;
          end loop;
        end if;
      end loop;
    end loop;
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.1 und 4.2 Katalog
-- ---------------------------------------------------------------------------

create or replace function tests.test_jede_art_im_katalog()
returns setof text language plpgsql as $f$
begin
  return next is((select string_agg(distinct art || ' (' || funktion || ')', ', ') from tests.art_argumente()
                   where art not in (select a.art from public.benachrichtigungsarten a)), null,
    'Jede Art, die eine Funktion an die Melde-Hilfen gibt, steht im Katalog');
  return next is((select string_agg(a.art, ', ') from public.benachrichtigungsarten a
                   where a.art not in (select x.art from tests.art_argumente() x)), null,
    'und jede Art im Katalog wird irgendwo gemeldet');
  return next is((select count(*)::integer from public.benachrichtigungsarten), 40, 'Zum Start 40 Arten');
end; $f$;

create or replace function tests.test_katalog_kanaele()
returns setof text language plpgsql as $f$
begin
  return next is((select row(mail, push, pflichtmail, rang)::text from public.benachrichtigungsarten
                   where art = 'lastschrift_angekuendigt'), '(t,f,t,0)',
    'Die Vorabankündigung ist Pflichtmail mit Rang 0 (alt/12)');
  return next is((select row(gruppe, mail, push, pflichtmail, rang)::text from public.benachrichtigungsarten
                   where art = 'lastschrift_zurueck'), '(geld,t,t,f,1)',
    'Die Rücklastschrift geht als Mail und Push (alt/14)');
  return next is((select row(gruppe, mail, push, rang)::text from public.benachrichtigungsarten
                   where art = 'buchung_verlegt'), '(buchung,t,t,2)',
    'Die Verlegung geht als Mail und Push (alt/21)');
  return next is((select row(mail, push)::text from public.benachrichtigungsarten
                   where art = 'mitspieler_dazu'), '(f,t)', 'Ein neuer Mitspieler nur als Push');
  return next is(private.pflichtmail_arten(), array['lastschrift_angekuendigt'], 'pflichtmail_arten liest den Katalog');
  return next throws_ok($$insert into public.benachrichtigungsarten (art, gruppe, bezeichnung, mail, pflichtmail)
                          values ('x_test', 'geld', 'X', false, true)$$, '23514', null,
    'Eine Pflichtmail ohne Mail kann es nicht geben');
end; $f$;

create or replace function tests.test_katalog_fremdschluessel()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person() limit 1;
  return next throws_ok(format($$select private.benachrichtigen(%L, null, 'gibtsnicht', 'T', 'X')$$, a.person_id),
    '23503', null, 'Eine Benachrichtigung mit unbekannter Art entsteht nicht');
  perform private.benachrichtigen(a.person_id, null, 'austritt', 'T', 'X');
  return next throws_ok($$delete from public.benachrichtigungsarten where art = 'austritt'$$, '23503', null,
    'Eine benutzte Art lässt sich nicht löschen');
end; $f$;

create or replace function tests.test_katalog_setzen()
returns setof text language plpgsql as $f$
declare m record; v record; pw record; v_vorher bigint;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into v from tests.person('Vera', 'vorstand') limit 1;

  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.benachrichtigungsarten), 40, 'Mitglieder lesen den Katalog');
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(m.auth_id, $$select public.benachrichtigungsart_setzen('buchung_verlegt', false, null)$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein Mitglied ändert den Katalog nicht');
  return next tests.als_wirft(pw.auth_id, $$select public.benachrichtigungsart_setzen('buchung_verlegt', false, null)$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Der Platzwart auch nicht');
  perform tests.act_as_anon();
  return next throws_ok($$select public.benachrichtigungsart_setzen('buchung_verlegt', false, null)$$, '42501', null,
    'anon auch nicht');
  perform set_config('role', 'postgres', true);

  select count(*) into v_vorher from public.protokoll where tabelle = 'benachrichtigungsarten';
  perform tests.act_as(v.auth_id);
  perform public.benachrichtigungsart_setzen('buchung_verlegt', false, null);
  perform set_config('role', 'postgres', true);
  return next is((select row(mail, push)::text from public.benachrichtigungsarten where art = 'buchung_verlegt'),
    '(f,t)', 'Der Vorstand schaltet die Mail ab; null lässt den Push stehen');
  return next is((select count(*) from public.protokoll where tabelle = 'benachrichtigungsarten'), v_vorher + 1,
    'Die Änderung steht im Protokoll');

  return next tests.als_wirft(v.auth_id, $$select public.benachrichtigungsart_setzen('lastschrift_angekuendigt', false, true)$$,
    '23514', 'Diese Benachrichtigung geht immer per E-Mail.', 'Die Pflichtmail lässt sich nicht abschalten');
  return next tests.als_lebt(v.auth_id, $$select public.benachrichtigungsart_setzen('lastschrift_angekuendigt', null, true)$$,
    'Den Push einer Pflichtmail schon');
  return next tests.als_wirft(v.auth_id, $$select public.benachrichtigungsart_setzen('gibtsnicht', true, true)$$,
    'P0002', 'Diese Benachrichtigung gibt es nicht.', 'Unbekannte Art');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.3 Wer was bekommt
-- ---------------------------------------------------------------------------

create or replace function tests.test_ist_testadresse()
returns setof text language plpgsql as $f$
begin
  return next ok(public.ist_testadresse('anna.meier12@example.org'), 'example.org ist eine Testadresse');
  return next ok(public.ist_testadresse('x@Example.COM'), 'auch example.com, groß geschrieben');
  return next ok(public.ist_testadresse('x@mail.example.net'), 'und Unterdomains von example.net');
  return next ok(public.ist_testadresse('admin@tcm.local'), '.local ist eine Testadresse');
  return next ok(public.ist_testadresse('a@b.test') and public.ist_testadresse('a@b.invalid')
                 and public.ist_testadresse('a@b.localhost') and public.ist_testadresse('a@b.example'),
    '.test, .invalid, .localhost, .example');
  return next ok(not public.ist_testadresse('kontakt@firma.com'), 'gewöhnliches .com ist keine');
  return next ok(not public.ist_testadresse('info@myexample.org'), 'myexample.org ist keine');
  return next ok(not public.ist_testadresse(null), 'leer ist keine');
  return next ok(has_function_privilege('service_role', 'public.ist_testadresse(text)', 'execute')
                 and has_function_privilege('authenticated', 'public.ist_testadresse(text)', 'execute')
                 and not has_function_privilege('anon', 'public.ist_testadresse(text)', 'execute'),
    'für authenticated und service_role, nicht für anon');
end; $f$;

create or replace function tests.test_mail_zustellbar()
returns setof text language plpgsql as $f$
declare a record; e record; v_alt timestamptz := now() - interval '25 hours';
begin
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;

  return next ok(not private.mail_zustellbar(a.person_id, 'buchung_storniert', now()), '1. Testadresse: nie');
  return next ok(not private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '1. auch keine Pflichtmail');
  perform tests.mailadresse(a.person_id);
  return next ok(private.mail_zustellbar(a.person_id, 'buchung_storniert', now()),
    'Frisch, Art mit Mail, Vorgabe wichtige: ja');
  return next is(private.mail_vorliebe(a.person_id), 'wichtige', 'Ohne Wahl gilt wichtige');
  return next ok(not private.mail_zustellbar(a.person_id, 'mitspieler_dazu', now()), '3. Art ohne Mail bei wichtige: nein');
  return next ok(not private.mail_zustellbar(a.person_id, 'gibtsnicht', now()), 'Unbekannte Art: nein');
  return next ok(not private.mail_zustellbar(a.person_id, 'buchung_storniert', v_alt), '3. älter als ein Tag: nein');
  return next ok(private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now() - interval '30 days'),
    '2. Die Pflichtmail verfällt nicht');

  perform tests.mailwahl(a.person_id, 'alle');
  return next ok(private.mail_zustellbar(a.person_id, 'mitspieler_dazu', now()), '3. alle: auch Arten ohne Mail');
  perform tests.mailwahl(a.person_id, 'keine');
  return next ok(not private.mail_zustellbar(a.person_id, 'buchung_storniert', now()), '3. keine: nein');
  return next ok(private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '2. Pflichtmail trotz keine');
  perform tests.mailwahl(a.person_id, 'wichtige');

  update public.personen set gesperrt_am = now() where id = a.person_id;
  return next ok(not private.mail_zustellbar(a.person_id, 'buchung_storniert', now()), '3. gesperrt: nein');
  return next ok(private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '2. Pflichtmail an Gesperrte');
  update public.personen set gesperrt_am = null where id = a.person_id;

  update public.mitgliedschaften set ende = private.heute() - 10 where person_id = a.person_id;
  return next ok(private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '2. Pflichtmail an Ausgetretene');
  return next ok(private.mail_zustellbar(a.person_id, 'austritt', now()), 'Ausgetretene bekommen auch sonst Mails');

  perform tests.mailadresse(e.person_id);
  return next ok(private.mail_zustellbar(e.person_id, 'buchung_storniert', now()),
    'Ein Elternteil ohne Mitgliedschaft bekommt Mail');

  select * into e from tests.person('Ohne', null, false, true) limit 1;
  update public.personen set email = null where id = e.person_id;
  return next ok(not private.mail_zustellbar(e.person_id, 'lastschrift_angekuendigt', now()), '1. ohne Adresse: nie');

  update public.personen set email = 'anna@verein' where id = a.person_id;
  return next ok(not private.mail_zustellbar(a.person_id, 'buchung_storniert', now()), '1. Adresse in ungültiger Form: nie');
  return next ok(not private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '1. auch keine Pflichtmail');
  perform tests.mailadresse(a.person_id);

  update public.personen set geloescht_am = now() where id = a.person_id;
  return next ok(not private.mail_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), '1. gelöscht: nie');
end; $f$;

create or replace function tests.test_push_zustellbar()
returns setof text language plpgsql as $f$
declare a record; v_token text;
begin
  select * into a from tests.person('Anna') limit 1;
  return next ok(not private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'Ohne Gerät: nein');
  v_token := tests.geraet(a.person_id);
  return next ok(private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'Mit Gerät, frisch, Art mit Push: ja');
  return next ok(private.push_zustellbar(a.person_id, 'mitspieler_dazu', now()), 'auch Arten nur mit Push');
  return next ok(not private.push_zustellbar(a.person_id, 'lastschrift_angekuendigt', now()), 'Art ohne Push: nein');
  return next ok(not private.push_zustellbar(a.person_id, 'buchung_storniert', now() - interval '25 hours'),
    'älter als ein Tag: nein');
  perform tests.mailwahl(a.person_id, 'keine');
  return next ok(private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'Die Mail-Vorliebe gilt für Push nicht');
  update public.personen set gesperrt_am = now() where id = a.person_id;
  return next ok(not private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'gesperrt: nein');
  update public.personen set gesperrt_am = null where id = a.person_id;
  update public.benachrichtigungsarten set push = false where art = 'buchung_storniert';
  return next ok(not private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'Push im Katalog abgeschaltet: nein (alt/16)');
  update public.benachrichtigungsarten set push = true where art = 'buchung_storniert';
  update public.push_geraete set stillgelegt_am = now() where token = v_token;
  return next ok(not private.push_zustellbar(a.person_id, 'buchung_storniert', now()), 'nur ein stillgelegtes Gerät: nein');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.4 Personen ohne eigenen Zugang
-- ---------------------------------------------------------------------------

create or replace function tests.test_vertreter_umleitung()
returns setof text language plpgsql as $f$
declare e record; k record; kz record; w record; v record; v_id uuid;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;          -- ohne Zugang
  select * into kz from tests.kind(e.person_id, true) limit 1;   -- mit Zugang
  select * into w from tests.person('Waise', null, false, true) limit 1; -- ohne Zugang, ohne Vertreter
  select * into v from tests.person('Vera', 'vorstand') limit 1;

  v_id := private.benachrichtigen(k.person_id, k.person_id, 'austritt', 'Austritt', 'Die Mitgliedschaft endet.');
  return next is((select array[empfaenger_id, betrifft_id] from public.benachrichtigungen where id = v_id),
    array[e.person_id, k.person_id], 'Ohne Zugang geht die Nachricht an den Vertreter; betrifft ist das Kind');

  v_id := private.benachrichtigen(kz.person_id, kz.person_id, 'austritt', 'Austritt', 'Die Mitgliedschaft endet.');
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), kz.person_id,
    'Mit eigenem Zugang bleibt sie beim Kind');

  update public.personen set zugang_pausiert_am = now() where id = kz.person_id;
  v_id := private.benachrichtigen(kz.person_id, kz.person_id, 'volljaehrig_bald', 'Bald', 'Bald volljährig.');
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), e.person_id,
    'Mit pausiertem Zugang an den Vertreter');

  v_id := private.benachrichtigen(w.person_id, w.person_id, 'austritt', 'Austritt', 'Die Mitgliedschaft endet.');
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), w.person_id,
    'Ohne Zugang und ohne Vertreter bleibt sie bei der Person');

  -- Eine Stufe: Ist der Vertreter selbst ohne Zugang, geht es nicht weiter.
  update public.personen set zugang_pausiert_am = now() where id = e.person_id;
  return next is(private.nachricht_empfaenger(k.person_id), e.person_id, 'Eine Stufe, keine Kette');
  update public.personen set zugang_pausiert_am = null where id = e.person_id;

  -- Handelt der Vertreter selbst, entsteht über die Umleitung nichts.
  perform tests.als(e.auth_id);
  v_id := private.benachrichtigen(k.person_id, k.person_id, 'zahlen_beendet', 'Z', 'Eigene Handlung.');
  perform tests.als(null);
  return next is(v_id, null, 'Der handelnde Vertreter bekommt keine Nachricht über die eigene Handlung');
  return next is((select count(*)::integer from public.benachrichtigungen where text = 'Eigene Handlung.'), 0, 'auch keine Zeile');

  -- Die Pflichtmail entsteht trotzdem (Vorabankündigung).
  perform tests.als(e.auth_id);
  v_id := private.benachrichtigen(k.person_id, k.person_id, 'lastschrift_angekuendigt', 'L', 'Ankündigung.');
  perform tests.als(null);
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), e.person_id,
    'Die Pflichtmail kommt auch beim handelnden Vertreter an');

  -- Handelt der Vorstand, kommt sie an.
  perform tests.als(v.auth_id);
  v_id := private.benachrichtigen(k.person_id, k.person_id, 'zahlen_beendet', 'Z', 'Vom Vorstand.');
  perform tests.als(null);
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), e.person_id,
    'Handelt ein anderer, kommt sie beim Vertreter an');
end; $f$;

create or replace function tests.test_vertreter_keine_doppel()
returns setof text language plpgsql as $f$
declare e record; k record; m record; v_id1 uuid; v_id2 uuid; v_rund integer; v_bel uuid;
begin
  select * into e from tests.person('Eva') limit 1;                 -- Mitglied
  select * into k from tests.kind(e.person_id) limit 1;            -- ohne Zugang
  select * into m from tests.person('Max') limit 1;

  -- Kind und Vertreter einzeln benachrichtigt: dieselbe Nachricht, eine Zeile.
  v_id1 := private.benachrichtigen(k.person_id, k.person_id, 'austritt', 'Austritt', 'Text');
  v_id2 := private.benachrichtigen(e.person_id, k.person_id, 'austritt', 'Austritt', 'Text');
  return next is(v_id2, v_id1, 'Dieselbe Nachricht in einer Transaktion: die vorhandene Id');
  return next is((select count(*)::integer from public.benachrichtigungen where text = 'Text'), 1, 'eine Zeile');

  -- belegung_melden (Paket 5) mit Kind ohne Zugang: eine Nachricht an den Vertreter.
  v_bel := tests.buchung(tests.platz(), tests.slot(2, 10), m.person_id);
  perform tests.als(m.auth_id);
  perform private.belegung_melden(v_bel, k.person_id, 'buchung_eingetragen', 'Eingetragen', 'Belegung');
  perform tests.als(null);
  return next is((select array_agg(array[empfaenger_id, betrifft_id]) from public.benachrichtigungen where text = 'Belegung'),
    array[array[e.person_id, k.person_id]], 'belegung_melden: eine Nachricht beim Vertreter, betrifft das Kind');

  -- ... und das Gegenstück hebt sie auf.
  perform tests.als(m.auth_id);
  perform private.belegung_melden(v_bel, k.person_id, 'buchung_ausgetragen', 'Ausgetragen', 'Belegung zurück');
  perform tests.als(null);
  return next is((select count(*)::integer from public.benachrichtigungen where text in ('Belegung', 'Belegung zurück')), 0,
    'Das Gegenstück hebt die Nachricht beim Vertreter auf');

  -- Handelt der Vertreter selbst, bekommt er nichts.
  perform tests.als(e.auth_id);
  perform private.belegung_melden(null, k.person_id, 'buchung_storniert', 'Storniert', 'Selbst');
  perform private.veranstaltung_melden(null, k.person_id, 'veranstaltung_nachgerueckt', 'Nachgerückt', 'Selbst');
  perform tests.als(null);
  return next is((select count(*)::integer from public.benachrichtigungen where text = 'Selbst'), 0,
    'Wer selbst für das Kind handelt, bekommt keine Nachricht');

  perform tests.als(m.auth_id);
  perform private.veranstaltung_melden(null, k.person_id, 'veranstaltung_nachgerueckt', 'Nachgerückt', 'Veranstaltung');
  perform tests.als(null);
  return next is((select array_agg(empfaenger_id) from public.benachrichtigungen where text = 'Veranstaltung'),
    array[e.person_id], 'veranstaltung_melden: eine Nachricht beim Vertreter');

  -- Rundnachricht (Paket 7): Eva bekommt eine, nicht eine für sich und eine für das Kind.
  perform tests.als(m.auth_id);
  v_rund := private.veranstaltung_rundnachricht(null, 'veranstaltung_neu', 'Neu', 'Rund', false);
  perform tests.als(null);
  return next is((select count(*)::integer from public.benachrichtigungen where text = 'Rund' and empfaenger_id = e.person_id), 1,
    'Rundnachricht: eine an den Elternteil');
  return next is((select betrifft_id from public.benachrichtigungen where text = 'Rund' and empfaenger_id = e.person_id),
    e.person_id, 'über sich selbst');
  return next is((select count(*)::integer from public.benachrichtigungen where text = 'Rund' and empfaenger_id = k.person_id), 0,
    'keine beim Kind ohne Zugang');
end; $f$;

-- ---------------------------------------------------------------------------
-- 5. Lesen
-- ---------------------------------------------------------------------------

create or replace function tests.test_meine_benachrichtigungen()
returns setof text language plpgsql as $f$
declare e record; k record; f record; n record; v_alt uuid; v_neu uuid; v_kind uuid; v_r record; v_name text;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  select * into n from tests.person('Neu') limit 1;

  v_alt := private.benachrichtigen(e.person_id, e.person_id, 'austritt', 'Alt', 'alt');
  update public.benachrichtigungen set angelegt_am = now() - interval '2 days', gelesen_am = now() - interval '1 day' where id = v_alt;
  v_neu := private.benachrichtigen(e.person_id, null, 'buchung_storniert', 'Neu', 'neu');
  update public.benachrichtigungen set angelegt_am = now() - interval '1 day' where id = v_neu;
  v_kind := private.benachrichtigen(e.person_id, k.person_id, 'veranstaltung_nachgerueckt', 'Kind', 'kind');
  v_name := private.person_name(k.person_id);
  perform private.benachrichtigen(f.person_id, f.person_id, 'austritt', 'Fremd', 'fremd');

  perform tests.act_as(e.auth_id);
  return next is((select array_agg(id) from public.meine_benachrichtigungen()), array[v_kind, v_neu, v_alt],
    'Nur eigene; ungelesene zuerst, dann neueste');
  select * into v_r from public.meine_benachrichtigungen() where id = v_kind;
  return next is(array[v_r.art, v_r.gruppe, v_r.betrifft_name], array['veranstaltung_nachgerueckt', 'veranstaltung', v_name],
    'Art, Gruppe und der Name des Kindes');
  return next is((select betrifft_name from public.meine_benachrichtigungen() where id = v_alt), null,
    'Über sich selbst: kein Name');
  return next is((select count(*)::integer from public.meine_benachrichtigungen(1)), 1, 'p_limit 1');
  return next is(public.meine_ungelesenen(), 2, 'Zwei ungelesene');
  return next throws_ok($$select * from public.meine_benachrichtigungen(0)$$, '22023',
    'Es lassen sich 1 bis 200 Benachrichtigungen abrufen.', 'p_limit 0');
  return next throws_ok($$select * from public.meine_benachrichtigungen(201)$$, '22023',
    'Es lassen sich 1 bis 200 Benachrichtigungen abrufen.', 'p_limit 201');
  return next is((select count(*)::integer from public.benachrichtigungen), 3, 'Die Tabelle zeigt auch nur eigene');
  perform set_config('role', 'postgres', true);

  -- Mit offenem Onboarding (alt/23): die eigenen Benachrichtigungen bleiben erreichbar.
  perform tests.onboarding_offen(n.person_id);
  perform private.benachrichtigen(n.person_id, n.person_id, 'antrag_angenommen', 'Willkommen', 'w');
  perform tests.act_as(n.auth_id);
  return next is((select count(*)::integer from public.meine_benachrichtigungen()), 1, 'Auch mit offenem Onboarding');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok($$select * from public.meine_benachrichtigungen()$$, '42501', null, 'anon: abgewiesen');
  perform set_config('role', 'postgres', true);
  perform tests.anmeldung('ohne-person@example.com');
  perform tests.act_as((select id from auth.users where email = 'ohne-person@example.com'));
  return next throws_ok($$select public.meine_ungelesenen()$$, '42501', 'Bitte melde dich an.',
    'Angemeldet ohne Person: Bitte melde dich an.');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_gelesen()
returns setof text language plpgsql as $f$
declare a record; f record; v1 uuid; v2 uuid; v3 uuid; vf uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into f from tests.person('Fremd') limit 1;
  v1 := private.benachrichtigen(a.person_id, null, 'austritt', 'Eins', 'eins');
  v2 := private.benachrichtigen(a.person_id, null, 'austritt', 'Zwei', 'zwei');
  v3 := private.benachrichtigen(a.person_id, null, 'austritt', 'Drei', 'drei');
  vf := private.benachrichtigen(f.person_id, null, 'austritt', 'Fremd', 'fremd');

  perform tests.act_as(a.auth_id);
  return next is(public.benachrichtigungen_gelesen(array[v1, vf]), 1, 'Nur eigene werden abgehakt');
  return next is(public.benachrichtigungen_gelesen(array[v1]), 0, 'Schon gelesene zählen nicht');
  return next is(public.meine_ungelesenen(), 2, 'Zwei bleiben');
  return next is(public.benachrichtigungen_gelesen(), 2, 'Ohne Liste alle');
  return next is(public.meine_ungelesenen(), 0, 'Keine mehr');
  return next throws_ok(format($$update public.benachrichtigungen set gelesen_am = null where id = %L$$, v1), '42501', null,
    'Direkt schreiben geht nicht');
  perform set_config('role', 'postgres', true);
  return next is((select gelesen_am from public.benachrichtigungen where id = vf), null, 'Die fremde ist ungelesen');

  perform tests.act_as_anon();
  return next throws_ok($$select public.benachrichtigungen_gelesen()$$, '42501', null, 'anon: abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.1 Push-Geräte
-- ---------------------------------------------------------------------------

create or replace function tests.test_push_geraet_anmelden()
returns setof text language plpgsql as $f$
declare a record; b record; g record; e record; v_g public.push_geraete;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into g from tests.person('Gesperrt') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;

  return next tests.als_lebt(a.auth_id, $$select public.push_geraet_anmelden('  tok-a  ', 'ios', 'apns', 'Annas Telefon')$$,
    'Anmelden');
  select * into v_g from public.push_geraete where token = 'tok-a';
  return next is(array[v_g.person_id::text, v_g.plattform, v_g.anbieter, v_g.geraetename],
    array[a.person_id::text, 'ios', 'apns', 'Annas Telefon'], 'Gespeichert mit Person, Plattform, Anbieter und Name');
  return next tests.als_lebt(a.auth_id, $$select public.push_geraet_anmelden('tok-a', 'ios', 'apns')$$,
    'Das eigene Gerät erneut anmelden lebt');
  return next tests.als_lebt(e.auth_id, $$select public.push_geraet_anmelden('tok-e', 'android', 'fcm')$$,
    'Auch ohne Mitgliedschaft');

  return next tests.als_wirft(a.auth_id, $$select public.push_geraet_anmelden('  ', 'ios', 'apns')$$,
    '22023', 'Ohne Marke lässt sich kein Gerät anmelden.', 'Ohne Marke');
  return next tests.als_wirft(a.auth_id, $$select public.push_geraet_anmelden('tok-x', 'ios', null)$$,
    '22023', 'Ohne Push-Anbieter (apns oder fcm) lässt sich kein Gerät anmelden.', 'Ohne Anbieter');
  return next tests.als_wirft(a.auth_id, $$select public.push_geraet_anmelden('tok-x', 'ios', 'gcm')$$,
    '22023', 'Unbekannter Push-Anbieter "gcm".', 'Unbekannter Anbieter');
  return next tests.als_wirft(a.auth_id, $$select public.push_geraet_anmelden('tok-x', 'windows', 'fcm')$$,
    '22023', 'Unbekannte Plattform "windows".', 'Unbekannte Plattform');
  return next tests.als_wirft(a.auth_id, format($$select public.push_geraet_anmelden(%L, 'ios', 'apns')$$, repeat('x', 501)),
    '22023', 'Die Marke hat höchstens 500 Zeichen.', 'Marke zu lang');
  return next tests.als_wirft(a.auth_id, format($$select public.push_geraet_anmelden('tok-x', 'ios', 'apns', %L)$$, repeat('x', 101)),
    '22023', 'Der Gerätename hat höchstens 100 Zeichen.', 'Name zu lang');

  -- Umzug (alt/16, alt/34)
  return next tests.als_wirft(b.auth_id, $$select public.push_geraet_anmelden('tok-a', 'ios', 'apns')$$,
    '23514', 'Dieses Gerät ist noch für ein anderes Mitglied angemeldet. Bitte dort zuerst abmelden.',
    'Ein fremdes aktives Gerät zieht nicht um');
  update public.push_geraete set stillgelegt_am = now() where token = 'tok-a';
  return next tests.als_lebt(b.auth_id, $$select public.push_geraet_anmelden('tok-a', 'ios', 'apns')$$,
    'Ein stillgelegtes schon');
  select * into v_g from public.push_geraete where token = 'tok-a';
  return next is(array[v_g.person_id::text, coalesce(v_g.stillgelegt_am::text, 'leer'), coalesce(v_g.geraetename, 'leer')],
    array[b.person_id::text, 'leer', 'leer'], 'Neue Person, nicht mehr stillgelegt, der alte Name ist weg');

  perform tests.act_as(g.auth_id);
  perform public.push_geraet_anmelden('tok-g', 'ios', 'apns');
  perform set_config('role', 'postgres', true);
  update public.personen set gesperrt_am = now() where id = g.person_id;
  return next tests.als_lebt(a.auth_id, $$select public.push_geraet_anmelden('tok-g', 'ios', 'apns')$$,
    'Das Gerät einer gesperrten Person zieht um');

  perform tests.act_as_anon();
  return next throws_ok($$select public.push_geraet_anmelden('tok-z', 'ios', 'apns')$$, '42501', null, 'anon: abgewiesen');
  perform set_config('role', 'postgres', true);
  return next throws_ok($$insert into public.push_geraete (person_id, token, plattform, anbieter)
                          select id, 'tok-y', 'ios', 'gcm' from public.personen limit 1$$, '23514', null,
    'Die Tabelle kennt nur apns und fcm');
end; $f$;

create or replace function tests.test_push_geraet_abmelden_und_aktiv()
returns setof text language plpgsql as $f$
declare a record; b record; v record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into v from tests.person('Vera', 'vorstand') limit 1;
  perform tests.geraet(a.person_id, 'tok-a');
  perform tests.geraet(b.person_id, 'tok-b');
  perform tests.geraet(b.person_id, 'tok-b2');
  update public.push_geraete set stillgelegt_am = now() where token = 'tok-b2';

  perform tests.act_as(a.auth_id);
  return next ok(public.push_geraet_aktiv('tok-a'), 'Eigenes Gerät: aktiv');
  return next ok(not public.push_geraet_aktiv('tok-b'), 'Fremdes: nein');
  return next ok(not public.push_geraet_abmelden('tok-b'), 'Ein fremdes Gerät abmelden: false');
  return next ok(public.push_geraet_abmelden('  tok-a '), 'Das eigene, mit Leerraum: true');
  return next ok(not public.push_geraet_aktiv('tok-a'), 'danach nicht mehr aktiv');
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.push_geraete where token = 'tok-b'), 'Das fremde ist noch da');
  return next ok(not exists (select 1 from public.push_geraete where token = 'tok-a'), 'Das eigene ist gelöscht');

  perform tests.act_as(b.auth_id);
  return next ok(not public.push_geraet_aktiv('tok-b2'), 'Stillgelegt: nicht aktiv');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next ok(not public.push_geraet_aktiv('tok-b'), 'Auch für den Vorstand ist ein fremdes Gerät nicht aktiv');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok($$select public.push_geraet_aktiv('tok-b')$$, '42501', null, 'anon: aktiv abgewiesen');
  return next throws_ok($$select public.push_geraet_abmelden('tok-b')$$, '42501', null, 'anon: abmelden abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_push_geraete_lesen()
returns setof text language plpgsql as $f$
declare a record; b record; v record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into v from tests.person('Vera', 'vorstand') limit 1;
  perform tests.geraet(a.person_id, 'tok-a');
  perform tests.geraet(b.person_id, 'tok-b');

  perform tests.act_as(a.auth_id);
  return next is((select array_agg(token) from public.push_geraete), array['tok-a'], 'Jeder liest nur seine Geräte');
  return next throws_ok($$update public.push_geraete set stillgelegt_am = now()$$, '42501', null, 'und schreibt nicht direkt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next is((select count(*)::integer from public.push_geraete), 0, 'Der Vorstand liest keine fremden Token');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_push_geraete_beim_konto_loeschen()
returns setof text language plpgsql as $f$
declare a record; g record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into g from tests.person('Gesperrt') limit 1;
  perform tests.geraet(a.person_id, 'tok-a');
  perform tests.geraet(g.person_id, 'tok-g');

  update public.personen set gesperrt_am = now() where id = g.person_id;
  return next ok(exists (select 1 from public.push_geraete where token = 'tok-g'), 'Die Sperre lässt die Geräte stehen');

  perform private.konto_loeschen_ausfuehren(a.person_id, 'Test');
  return next ok(not exists (select 1 from public.push_geraete where person_id = a.person_id),
    'Konto löschen räumt die Push-Geräte');
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.2 Onboarding
-- ---------------------------------------------------------------------------

create or replace function tests.test_onboarding_einstellungen()
returns setof text language plpgsql as $f$
declare a record; b record; v_o jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;

  return next is((select row(pflicht, erledigt)::text from private.onboarding_schritte(a.person_id) where schluessel = 'einstellungen'),
    '(f,f)', 'Der Schritt einstellungen ist nie Pflicht und anfangs offen');
  return next ok(not ('einstellungen' = any (private.onboarding_fehlt(a.person_id))), 'und fehlt nie');

  perform tests.act_as(a.auth_id);
  perform public.merkmal_setzen('mailbenachrichtigung', 'alle', null);
  v_o := public.mein_onboarding();
  perform set_config('role', 'postgres', true);
  return next is((select erledigt from private.onboarding_schritte(a.person_id) where schluessel = 'einstellungen'), true,
    'Erledigt, wenn die Mail-Vorliebe gewählt ist (über die RPC für Merkmale)');
  return next is(v_o ->> 'mailbenachrichtigung', 'alle', 'mein_onboarding liefert die Wahl');
  return next is(private.mail_vorliebe(a.person_id), 'alle', 'und der Versand liest sie');

  perform tests.geraet(b.person_id);
  perform tests.act_as(b.auth_id);
  v_o := public.mein_onboarding();
  perform set_config('role', 'postgres', true);
  return next is((select erledigt from private.onboarding_schritte(b.person_id) where schluessel = 'einstellungen'), true,
    'oder ein Push-Gerät angemeldet ist');
  return next is(array[v_o ->> 'mailbenachrichtigung', v_o ->> 'push_geraet'], array[null, 'true'],
    'mein_onboarding: noch keine Wahl, aber ein Gerät');

  update public.push_geraete set stillgelegt_am = now() where person_id = b.person_id;
  return next is((select erledigt from private.onboarding_schritte(b.person_id) where schluessel = 'einstellungen'), false,
    'Ein stillgelegtes Gerät zählt nicht, wie in mein_onboarding');
end; $f$;

/**
 * Durchsicht Lucas (09.12.2026): Wer bekommt die umgeleitete Nachricht bei zwei
 * Vertretern? Zwei laufende Vertretungen eines Kindes verhindert der Index
 * vertretungen_eine_je_person; vertreter_von sortiert trotzdem fest.
 */
create or replace function tests.test_vertreter_reihenfolge()
returns setof text language plpgsql as $f$
declare e1 record; e2 record; k record; v_id uuid;
begin
  select * into e1 from tests.person('Erster', null, true, false) limit 1;
  select * into e2 from tests.person('Zweiter', null, true, false) limit 1;
  select * into k from tests.kind(e1.person_id) limit 1;      -- ohne Zugang
  return next throws_ok(format($$insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
                                 values (%L, %L, private.heute() + 100)$$, e2.person_id, k.person_id),
    '23505', null, 'Ein Kind hat höchstens eine laufende Vertretung');
  return next ok(pg_get_functiondef('private.vertreter_von(uuid)'::regprocedure) ~ 'order by v\.angelegt_am, v\.id',
    'vertreter_von sortiert nach dem Eintrag, dann der Id');

  update public.vertretungen set beendet_am = now() where vertretene_id = k.person_id;
  insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis)
  values (e2.person_id, k.person_id, private.heute() + 100);
  return next is(private.vertreter_von(k.person_id), e2.person_id, 'Nach dem Wechsel der neue Vertreter');
  v_id := private.benachrichtigen(k.person_id, k.person_id, 'austritt', 'Austritt', 'Reihenfolge');
  return next is((select empfaenger_id from public.benachrichtigungen where id = v_id), e2.person_id,
    'und er bekommt die umgeleitete Nachricht');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Benachrichtigungen sind eingespielt');
select * from extensions.finish();
