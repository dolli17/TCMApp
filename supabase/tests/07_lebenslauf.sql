-- ===========================================================================
-- Lebenslauf der Mitgliedschaft (Spezifikation Paket 2, Abschnitte 2.7 und 7)
--
-- Pflichtpunkte aus Abschnitt 8: 11 (Kündigung), 12 (Austritt),
-- 13 (Konto löschen).
--
-- Übernommen aus alt/04_mitglieder.sql (Archivieren, Anonymisieren: jetzt
-- mitgliedschaft_beenden und konto_loeschen_verwaltung) und
-- alt/29_zugang_ausgeschiedene.sql (nach dem Austritt bleibt der Zugang zu
-- den eigenen Daten).
-- ===========================================================================

/** Nur p_person hat noch volle Rechte. */
create or replace function tests.nur_noch(p_person uuid)
returns void
language sql as $f$
  delete from public.rollen where person_id <> p_person and rolle in ('vorstand', 'app_admin');
$f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 11: Kündigung
-- ---------------------------------------------------------------------------
create or replace function tests.test_kuendigen()
returns setof text language plpgsql as $f$
declare a record; vs record; v_m uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  v_m := (select id from public.mitgliedschaften where person_id = a.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  perform public.kuendigen('Umzug');
  return next throws_ok($$ select public.kuendigen() $$, '23514', null, 'Zweimal kündigen geht nicht');
  perform set_config('role', 'postgres', true);
  return next is((select ende from public.mitgliedschaften where id = v_m),
    make_date(extract(year from private.heute())::integer, 12, 31), 'Das Ende ist der 31.12.');
  return next ok((select count(*) from public.benachrichtigungen
                   where empfaenger_id = vs.person_id and art = 'kuendigung_eingegangen') = 1,
    'Der Vorstand erfährt davon');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  perform public.kuendigung_zuruecknehmen();
  perform set_config('role', 'postgres', true);
  return next is((select ende from public.mitgliedschaften where id = v_m), null, 'Vor der Bestätigung zurückgenommen');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  perform public.kuendigen();
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.kuendigung_bestaetigen(v_m);
  return next throws_ok(format($$ select public.kuendigung_bestaetigen(%L) $$, v_m), '23514', null,
    'Zweimal bestätigen geht nicht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok($$ select public.kuendigung_zuruecknehmen() $$, '23514',
    'Die Kündigung ist schon bestätigt. Bitte wende dich an den Vorstand.', 'Nach der Bestätigung nicht mehr');
  return next throws_ok(format($$ select public.kuendigung_bestaetigen(%L) $$, v_m), '42501', null,
    'Ein Mitglied bestätigt nicht');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.kuendigen() $$, '42501', null, 'kuendigen unangemeldet');
  return next throws_ok($$ select public.kuendigung_zuruecknehmen() $$, '42501', null, 'zurücknehmen unangemeldet');
  return next throws_ok(format($$ select public.kuendigung_bestaetigen(%L) $$, v_m), '42501', null,
    'bestätigen unangemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_kuendigen_kind()
returns setof text language plpgsql as $f$
declare e record; k record; f record; v_kopf text;
begin
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  v_kopf := k.person_id::text;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next throws_ok($$ select public.kuendigen() $$, '42501', 'Die Kündigung reicht dein Elternteil ein.',
    'Ein Kind kündigt nicht selbst');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, v_kopf);
  return next throws_ok($$ select public.kuendigen() $$, '42501', null, 'Ein Fremder kündigt nicht für das Kind');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  return next lives_ok($$ select public.kuendigen() $$, 'Der Elternteil kündigt für das Kind');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_kuendigen_letzte_volle_rechte()
returns setof text language plpgsql as $f$
declare vs record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.nur_noch(vs.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next throws_ok($$ select public.kuendigen() $$, '23514', null,
    'Die letzte Person mit vollen Rechten kann nicht kündigen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Beenden durch den Vorstand
-- ---------------------------------------------------------------------------
create or replace function tests.test_mitgliedschaft_beenden()
returns setof text language plpgsql as $f$
declare vs record; a record; b record; v_m uuid; v_b uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna', 'platzwart') limit 1;
  select * into b from tests.person('Berta') limit 1;
  v_m := (select id from public.mitgliedschaften where person_id = a.person_id);
  v_b := (select id from public.mitgliedschaften where person_id = b.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.mitgliedschaft_beenden(v_m, private.heute() + 30, 'Wegzug');
  return next throws_ok(format($$ select public.mitgliedschaft_beenden(%L, '1900-01-01') $$, v_m), '23514', null,
    'Ein Ende vor dem Beginn wird abgewiesen');
  perform set_config('role', 'postgres', true);
  return next ok((select kuendigung_bestaetigt_am is not null from public.mitgliedschaften where id = v_m),
    'Das Ende ist gleich bestätigt');
  return next is((select count(*)::integer from public.rollen where person_id = a.person_id), 1,
    'Mit künftigem Ende bleiben die Rollen');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.mitgliedschaft_ende_aufheben(v_m);
  perform public.mitgliedschaft_beenden(v_b, private.heute() - 1);
  return next throws_ok(format($$ select public.mitgliedschaft_ende_aufheben(%L) $$, v_b), '23514', null,
    'Nach dem Austritt lässt sich das Ende nicht aufheben');
  perform set_config('role', 'postgres', true);
  return next is((select ende from public.mitgliedschaften where id = v_m), null, 'Das Ende ist aufgehoben');
  return next ok((select austritt_vollzogen_am is not null from public.mitgliedschaften where id = v_b),
    'Ein Ende in der Vergangenheit vollzieht den Austritt sofort');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok(format($$ select public.mitgliedschaft_beenden(%L, '2030-12-31') $$, v_b), '42501', null,
    'Ein Mitglied beendet keine Mitgliedschaft');
  return next throws_ok(format($$ select public.mitgliedschaft_ende_aufheben(%L) $$, v_b), '42501', null,
    'und hebt kein Ende auf');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.mitgliedschaft_beenden(%L, '2030-12-31') $$, v_b), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 12: Austritt
-- ---------------------------------------------------------------------------
create or replace function tests.test_austritt()
returns setof text language plpgsql as $f$
declare a record; k record; v_m uuid;
begin
  select * into a from tests.person('Anna', 'platzwart') limit 1;
  select * into k from tests.kind(a.person_id) limit 1;
  v_m := (select id from public.mitgliedschaften where person_id = a.person_id);

  -- Letzter Tag
  update public.mitgliedschaften set ende = private.heute(), gekuendigt_am = now() where id = v_m;
  perform private.austritte_lauf();
  return next is(private.ist_mitglied(a.person_id), true, 'Am letzten Tag noch Mitglied');
  return next is((select count(*)::integer from public.rollen where person_id = a.person_id), 1, 'mit Rollen');

  -- Folgetag: Das Ende liegt nun gestern.
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_m;
  perform private.austritte_lauf();
  return next is(private.ist_mitglied(a.person_id), false, 'Am Folgetag kein Mitglied mehr');
  return next is((select count(*)::integer from public.rollen where person_id = a.person_id), 0, 'ohne Rollen');
  return next ok((select austritt_vollzogen_am is not null from public.mitgliedschaften where id = v_m),
    'Der Austritt ist vollzogen');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'austritt'), 1,
    'mit einer Nachricht');
  perform private.austritte_lauf();
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'austritt'), 1,
    'Ein zweiter Lauf tut nichts mehr');

  return next is((select count(*)::integer from public.vertretungen
                   where vertreter_id = a.person_id and beendet_am is null), 1, 'Die Vertretung des Kindes besteht weiter');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next is(private.handelnde_person(), a.person_id, 'Der Zugang bleibt');
  return next is((public.mein_profil() ->> 'id')::uuid, a.person_id, 'mit den eigenen Daten');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from cron.job where jobname = 'austritte'), 1, 'Der Lauf ist eingeplant');
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 13: Konto löschen
-- ---------------------------------------------------------------------------
create or replace function tests.test_konto_loeschen_hindernisse()
returns setof text language plpgsql as $f$
declare a record; e record; k record; z record; t record; v_kind_m uuid;
begin
  -- 1. laufende Mitgliedschaft
  select * into a from tests.person('Anna') limit 1;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next is(public.konto_loeschen_pruefen(), array['Die Mitgliedschaft läuft noch. Bitte zuerst kündigen.'],
    'Hindernis: laufende Mitgliedschaft');
  return next throws_ok(format($$ select public.konto_loeschen(%L) $$,
      (select nachname from public.personen where id = a.person_id)), '23514', null, 'Löschen scheitert');
  perform set_config('role', 'postgres', true);

  -- 2. vertritt jemanden
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  update public.mitgliedschaften set zahler_id = null where person_id = k.person_id;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(e.auth_id);
  return next is(public.konto_loeschen_pruefen(), array['Du vertrittst noch jemanden.'], 'Hindernis: Vertretung');
  perform set_config('role', 'postgres', true);

  -- 3. zahlt für jemanden
  select * into z from tests.person('Zahler', null, true, false) limit 1;
  select * into t from tests.person('Teenager') limit 1;
  v_kind_m := (select id from public.mitgliedschaften where person_id = t.person_id);
  update public.mitgliedschaften set zahler_id = z.person_id where id = v_kind_m;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(z.auth_id);
  return next is(public.konto_loeschen_pruefen(), array['Du zahlst noch für jemanden.'], 'Hindernis: Zahler');
  perform set_config('role', 'postgres', true);

  -- 4. offener Antrag
  update public.mitgliedschaften set zahler_id = null where id = v_kind_m;
  update public.personen set strasse = 'W', plz = '1', ort = 'O', mobil = '1' where id = z.person_id;
  perform set_config('role', 'postgres', true);
  perform tests.act_as(z.auth_id);
  perform public.antrag_aus_konto('{"ich":true}');
  return next is(public.konto_loeschen_pruefen(), array['Es ist noch ein Antrag offen.'], 'Hindernis: offener Antrag');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.konto_loeschen_pruefen() $$, '42501', null, 'Prüfen unangemeldet');
  return next throws_ok($$ select public.konto_loeschen('x') $$, '42501', null, 'Löschen unangemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_konto_loeschen()
returns setof text language plpgsql as $f$
declare a record; vs record; v_nachname text; v_nummer text; v_p public.personen; v_antrag uuid;
begin
  perform tests.texte();
  perform tests.merkmalsarten();
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Loeschbar') limit 1;
  update public.personen set telefon = '07222 9', mobil = '0170 8', strasse = 'Geheimweg 1', plz = '77777',
                             ort = 'Geheimstadt', land = 'DE', titel = 'Dr.', geschlecht = 'weiblich', anrede = 'frau',
                             staatsangehoerigkeit = 'DE', notfall_name = 'Notfall', notfall_telefon = '0170 9',
                             notfall_beziehung = 'Bruder', lk = 'LK 10', nuliga_id = '123', ebusy_person_id = 4711,
                             altdaten = '{"x":1}', import_hinweise = 'Hinweis', eingeladen_am = now()
   where id = a.person_id;
  v_nachname := (select nachname from public.personen where id = a.person_id);
  v_nummer := (select nummer from public.mitgliedschaften where person_id = a.person_id);
  update public.mitgliedschaften set ende = private.heute() - 10, notizen = 'intern' where person_id = a.person_id;
  perform private.austritte_lauf();
  perform tests.zustimmen(a.person_id);
  insert into public.merkmale (person_id, merkmalsart_id, textwert, gesetzt_von)
  select a.person_id, id, 'ja', a.person_id from public.merkmalsarten where code = 't_foto';

  -- Ein erledigter Antrag des Antragstellers
  v_antrag := tests.antrag_bestaetigt(jsonb_build_array(
    tests.antrag_erwachsen('Loeschbar', 'loeschbar-antrag@example.com', true)));
  update public.mitgliedsantraege set antragsteller_id = a.person_id where id = v_antrag;
  update public.antragspersonen set person_id = a.person_id, stand = 'abgelehnt' where antrag_id = v_antrag;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.notiz_anlegen(a.person_id, 'Über die Person');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok($$ select public.konto_loeschen('Falsch') $$, '22023',
    'Zur Bestätigung bitte den Nachnamen eingeben.', 'Ohne Nachnamen nicht');
  perform public.konto_loeschen(upper(v_nachname));
  perform set_config('role', 'postgres', true);

  select * into v_p from public.personen where id = a.person_id;
  return next ok(v_p.geloescht_am is not null, 'Die Person ist gelöscht');
  return next ok(v_p.vorname = 'Gelöscht' and v_p.nachname like 'Person %', 'Der Name ist ersetzt');
  return next ok(num_nonnulls(v_p.email, v_p.telefon, v_p.mobil, v_p.strasse, v_p.plz, v_p.ort, v_p.land, v_p.titel,
                              v_p.geburtsdatum, v_p.geschlecht, v_p.anrede, v_p.staatsangehoerigkeit,
                              v_p.notfall_name, v_p.notfall_telefon, v_p.notfall_beziehung, v_p.lk, v_p.nuliga_id,
                              v_p.ebusy_person_id, v_p.altdaten, v_p.import_hinweise, v_p.eingeladen_am,
                              v_p.auth_user_id) = 0,
    'Alle genannten Felder sind leer');
  return next is((select count(*)::integer from auth.users where id = a.auth_id), 0, 'Die Anmeldung ist weg');
  return next is((select nummer from public.mitgliedschaften where person_id = a.person_id), v_nummer,
    'Die Mitgliedschaft mit Nummer besteht');
  return next is((select notizen from public.mitgliedschaften where person_id = a.person_id), null,
    'ohne Notizen');
  return next is((select count(*)::integer from public.merkmale where person_id = a.person_id)
               + (select count(*)::integer from public.notizen where person_id = a.person_id)
               + (select count(*)::integer from public.zustimmungen where person_id = a.person_id)
               + (select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id), 0,
    'Merkmale, Notizen, Zustimmungen und Benachrichtigungen sind weg');
  return next is((select count(*)::integer from public.antragspersonen
                   where person_id = a.person_id and (email is not null or vorname <> 'Gelöscht')), 0,
    'Die Zeilen im Antrag sind geleert');
  return next ok((select email::text from public.mitgliedsantraege where id = v_antrag) like 'geloescht-%',
    'Die Adresse im Kopf des Antrags ist ersetzt');
  return next is((select count(*)::integer from public.protokoll
                   where betrifft_id = a.person_id
                     and (aenderung::text ilike '%' || v_nachname || '%' or coalesce(kennung::text, '') ilike '%' || v_nachname || '%'
                          or aenderung::text ilike '%Geheimweg%')), 0,
    'Das Protokoll enthält keinen Namen mehr');
  return next is((select kennung ->> 'grund' from public.protokoll
                   where betrifft_id = a.person_id and ereignis = 'konto_geloescht'), 'selbst',
    'Das Ereignis steht mit Grund im Protokoll');
end; $f$;

create or replace function tests.test_konto_loeschen_verwaltung()
returns setof text language plpgsql as $f$
declare vs record; a record; m record; v_verfasst uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Ausgetreten', null, true, false) limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.konto_loeschen_verwaltung(%L) $$, a.person_id), '42501', null,
    'Ein Mitglied löscht keine Konten');
  perform set_config('role', 'postgres', true);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next throws_ok(format($$ select public.konto_loeschen_verwaltung(%L) $$, m.person_id), '23514', null,
    'Mit laufender Mitgliedschaft nicht');
  return next throws_ok(format($$ select public.konto_loeschen_verwaltung(%L) $$, vs.person_id), '23514', null,
    'Das eigene Konto nicht über die Verwaltung');
  v_verfasst := public.notiz_anlegen(m.person_id, 'Notiz des Vorstands');
  perform public.konto_loeschen_verwaltung(a.person_id, 'Auf Wunsch per Brief');
  return next throws_ok(format($$ select public.konto_loeschen_verwaltung(%L) $$, a.person_id), '23514', null,
    'Zweimal löschen geht nicht');
  perform set_config('role', 'postgres', true);

  return next is((select kennung ->> 'grund' from public.protokoll
                   where betrifft_id = a.person_id and ereignis = 'konto_geloescht'), 'Auf Wunsch per Brief',
    'Der Grund steht im Protokoll');
  return next is((select gehandelt_von from public.protokoll
                   where betrifft_id = a.person_id and ereignis = 'konto_geloescht'), vs.person_id, 'mit Urheber');

  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.konto_loeschen_verwaltung(%L) $$, a.person_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Notizen, die die gelöschte Person über andere geschrieben hat, verlieren den Verfasser. */
create or replace function tests.test_konto_loeschen_verfasser()
returns setof text language plpgsql as $f$
declare v1 record; v2 record; m record; v_notiz uuid;
begin
  select * into v1 from tests.person('Erster', 'vorstand') limit 1;
  select * into v2 from tests.person('Zweiter', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v1.auth_id);
  v_notiz := public.notiz_anlegen(m.person_id, 'Hinweis');
  perform set_config('role', 'postgres', true);
  delete from public.rollen where person_id = v1.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = v1.person_id;

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v2.auth_id);
  perform public.konto_loeschen_verwaltung(v1.person_id);
  perform set_config('role', 'postgres', true);

  return next is((select verfasst_von from public.notizen where id = v_notiz), null, 'Der Verfasser ist geleert');
  return next is((select text from public.notizen where id = v_notiz), 'Hinweis', 'Die Notiz bleibt');
end; $f$;

/** Der Elternteil löscht das Konto seines Kindes; das Kind selbst nicht. */
create or replace function tests.test_konto_loeschen_kind()
returns setof text language plpgsql as $f$
declare e record; k record; v_kopf text; v_nachname text;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  update public.mitgliedschaften set ende = private.heute() - 1, zahler_id = null where person_id = k.person_id;
  perform private.austritte_lauf();
  v_kopf := k.person_id::text;
  v_nachname := (select nachname from public.personen where id = k.person_id);

  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next throws_ok(format($$ select public.konto_loeschen(%L) $$, v_nachname), '42501', null,
    'Ein Kind löscht sein Konto nicht selbst');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, v_kopf);
  perform public.konto_loeschen(v_nachname);
  perform set_config('role', 'postgres', true);
  return next ok((select geloescht_am is not null from public.personen where id = k.person_id),
    'Der Elternteil löscht es');
  return next is((select count(*)::integer from public.vertretungen where vertretene_id = k.person_id), 1,
    'Die gültige Vertretung bleibt; gelöscht werden nur beendete (7.5)');
  return next is((select kennung ->> 'grund' from public.protokoll
                   where betrifft_id = k.person_id and ereignis = 'konto_geloescht'), 'vertreter',
    'Grund: durch den Vertreter');
end; $f$;

create or replace function tests.test_konto_erinnerung()
returns setof text language plpgsql as $f$
declare vs record; alt record; e record; v_vorher integer;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into alt from tests.person('Alt') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  update public.mitgliedschaften set beginn = private.heute() - 2000, ende = private.heute() - 400
   where person_id = alt.person_id;
  v_vorher := (select count(*) from public.benachrichtigungen where empfaenger_id = vs.person_id and art = 'konto_ungenutzt');

  perform private.konto_erinnerung_lauf();
  perform private.konto_erinnerung_lauf();
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = vs.person_id and art = 'konto_ungenutzt' and betrifft_id = alt.person_id), 1,
    'Erinnerung an das ungenutzte Konto, genau einmal');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'konto_ungenutzt' and betrifft_id = e.person_id), 0,
    'Wer nie Mitglied war, wird nicht gemeldet');
  return next is((select geloescht_am from public.personen where id = alt.person_id), null, 'Gelöscht wird nichts');
  return next is((select count(*)::integer from cron.job where jobname = 'konto-erinnerung'), 1, 'Der Lauf ist eingeplant');
end; $f$;

/** Nach dem Löschen steht der Name in keiner Benachrichtigung an andere. */
create or replace function tests.test_konto_loeschen_benachrichtigungen_anderer()
returns setof text language plpgsql as $f$
declare vs record; a record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Kuendigt') limit 1;
  perform tests.act_as(a.auth_id);
  perform public.kuendigen();
  perform set_config('role', 'postgres', true);
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;
  perform tests.act_as(vs.auth_id);
  perform public.konto_loeschen_verwaltung(a.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen where betrifft_id = a.person_id), 0,
    'Benachrichtigungen über die Person sind weg');
end; $f$;

/** Protokolleinträge zu Antragszeilen der Person, entstanden vor ihrer Verknüpfung, enthalten keinen Namen mehr. */
create or replace function tests.test_konto_loeschen_protokoll_antrag()
returns setof text language plpgsql as $f$
declare vs record; v_antrag uuid; z_anna uuid; z_kind uuid; v_person uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  v_antrag := tests.antrag_bestaetigt(jsonb_build_array(
    tests.antrag_erwachsen('Annalena', 'annalena@example.com', true, true), tests.antrag_kind('Kind')));
  z_anna := tests.antragszeile(v_antrag, 'Annalena');
  z_kind := tests.antragszeile(v_antrag, 'Kind');
  perform tests.act_as(vs.auth_id);
  perform public.antragsperson_ablehnen(z_anna);
  perform public.antragsperson_annehmen(z_kind);
  perform set_config('role', 'postgres', true);
  v_person := (select antragsteller_id from public.mitgliedsantraege where id = v_antrag);
  -- Das Kind wird vertreten; für das Löschen des Elternteils endet das.
  update public.vertretungen set beendet_am = now() where vertreter_id = v_person;
  update public.mitgliedschaften set zahler_id = null where zahler_id = v_person;
  perform tests.act_as(vs.auth_id);
  perform public.konto_loeschen_verwaltung(v_person);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll
                   where (aenderung::text || coalesce(kennung::text, '')) like '%Annalena%'), 0,
    'Kein Protokolleintrag nennt den Namen');
end; $f$;

/** Zwei Vorstände kündigen nacheinander: Der zweite darf nicht. */
create or replace function tests.test_kuendigen_beide_letzten_volle_rechte()
returns setof text language plpgsql as $f$
declare a record; b record;
begin
  select * into a from tests.person('A', 'vorstand') limit 1;
  select * into b from tests.person('B', 'vorstand') limit 1;
  delete from public.rollen where person_id not in (a.person_id, b.person_id) and rolle in ('vorstand', 'app_admin');
  perform tests.act_as(a.auth_id);
  perform public.kuendigen();
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  return next throws_ok($$ select public.kuendigen() $$, '23514', null,
    'Hat die andere Person schon gekündigt, kündigt die letzte nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Beenden durch den Vorstand schützt die letzte Person mit vollen Rechten ohne festes Ende. */
create or replace function tests.test_mitgliedschaft_beenden_letzte_volle_rechte()
returns setof text language plpgsql as $f$
declare a record; b record; v_b uuid;
begin
  select * into a from tests.person('A', 'vorstand') limit 1;
  select * into b from tests.person('B', 'vorstand') limit 1;
  delete from public.rollen where person_id not in (a.person_id, b.person_id) and rolle in ('vorstand', 'app_admin');
  v_b := (select id from public.mitgliedschaften where person_id = b.person_id);
  perform tests.act_as(a.auth_id);
  perform public.kuendigen();
  return next throws_ok(format($$ select public.mitgliedschaft_beenden(%L, %L) $$, v_b, private.heute() - 1), '23514', null,
    'A hat gekündigt und beendet B nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Ein lange zurückliegendes Ende wird still vollzogen, ohne Nachricht. */
create or replace function tests.test_austritt_alt_ohne_nachricht()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Alt') limit 1;
  update public.mitgliedschaften set beginn = private.heute() - 3000, ende = private.heute() - 700 where person_id = a.person_id;
  perform private.austritte_lauf();
  return next ok((select austritt_vollzogen_am is not null from public.mitgliedschaften where person_id = a.person_id),
    'Vollzogen');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'austritt'), 0,
    'ohne Nachricht');
end; $f$;

-- ---------------------------------------------------------------------------
-- Entscheidungen von Lucas zu PR #216
-- ---------------------------------------------------------------------------

/** Frage 4: Gesperrte löschen ihr Konto nicht selbst, das tut die Verwaltung. */
create or replace function tests.test_konto_loeschen_gesperrt()
returns setof text language plpgsql as $f$
declare g record; v_nachname text;
begin
  select * into g from tests.person('Gesperrt', null, true, false) limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  v_nachname := (select nachname from public.personen where id = g.person_id);
  perform tests.act_as(g.auth_id);
  return next throws_ok(format($$ select public.konto_loeschen(%L) $$, v_nachname), '42501', null,
    'Eine gesperrte Person löscht ihr Konto nicht selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Frage 7, aus alt/29_zugang_ausgeschiedene.sql: Wer wieder eintritt, bekommt die alten Rollen nicht zurück. */
create or replace function tests.test_zugang_wiedereintritt_ohne_alte_rollen()
returns setof text language plpgsql as $f$
declare vs record; a record; v_antrag uuid; z uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Ehemals', 'vorstand') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 10 where person_id = a.person_id;
  perform private.austritte_lauf();

  perform tests.act_as(a.auth_id);
  v_antrag := public.antrag_aus_konto('{"ich":true}');
  perform set_config('role', 'postgres', true);
  z := (select id from public.antragspersonen where antrag_id = v_antrag and ist_antragsteller);
  perform tests.act_as(vs.auth_id);
  perform public.antragsperson_annehmen(z);
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.mitgliedschaften where person_id = a.person_id), 2,
    'Wieder eingetreten, mit einer zweiten Mitgliedschaft');
  return next is((select count(*)::integer from public.rollen where person_id = a.person_id), 0,
    'ohne die alten Rollen');
end; $f$;

/** Rollen erlöschen mit dem Ende einer Mitgliedschaft, auch wenn direkt eine neue anschließt (Spezifikation 7.3). */
create or replace function tests.test_austritt_rollen_bei_anschliessender_mitgliedschaft()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Wechsel', 'platzwart') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = a.person_id;
  insert into public.mitgliedschaften (person_id, nummer, beginn)
  values (a.person_id, 'W-' || substr(gen_random_uuid()::text, 1, 8), private.heute());

  perform private.austritte_lauf();
  return next is(private.ist_mitglied(a.person_id), true, 'Die neue Mitgliedschaft läuft');
  return next is((select count(*)::integer from public.rollen where person_id = a.person_id), 0,
    'die Rollen sind trotzdem erloschen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/04 test_admin_kann_sich_nicht_selbst_archivieren, alt/29 test_zugang_austritt_nimmt_rollen (Teil). */
create or replace function tests.test_eigene_mitgliedschaft_nicht_beenden()
returns setof text language plpgsql as $f$
declare v record; w record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into w from tests.person('Zweiter', 'vorstand') limit 1;
  return next tests.als_wirft(v.auth_id,
    format($$select public.mitgliedschaft_beenden(%L, %L)$$, tests.mitgliedschaft(v.person_id), private.heute() + 30),
    '23514', 'Die eigene Mitgliedschaft beendest du über die Kündigung.', 'Die eigene Mitgliedschaft beendet der Vorstand nicht');
end; $f$;

/** alt/49 test_notizen_anonymisieren: der Name des Verfassers geht mit. */
create or replace function tests.test_konto_loeschen_verfasser_name()
returns setof text language plpgsql as $f$
declare v1 record; v2 record; m record; v_notiz uuid;
begin
  select * into v1 from tests.person('Erster', 'vorstand') limit 1;
  select * into v2 from tests.person('Zweiter', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  perform tests.act_as(v1.auth_id);
  v_notiz := public.notiz_anlegen(m.person_id, 'Hinweis');
  perform set_config('role', 'postgres', true);
  delete from public.rollen where person_id = v1.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = v1.person_id;
  perform tests.act_as(v2.auth_id);
  perform public.konto_loeschen_verwaltung(v1.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select verfasser_name from public.notizen where id = v_notiz), null, 'Auch der Name des Verfassers ist geleert');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Lebenslauf sind eingespielt');
select * from extensions.finish();
