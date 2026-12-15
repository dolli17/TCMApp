-- ===========================================================================
-- Ideen & Fehler (TCM-100; 20270101003200_rueckmeldungen.sql)
--
--   test_rueckmeldung_idee_anlegen             Idee mit eigener Stimme, Werte getrimmt
--   test_rueckmeldung_anlegen_abgewiesen       Titel, Beschreibung, Plattform, Version, Art
--   test_rueckmeldung_leerraum                 Tab, Zeilenumbruch und Wagenrücklauf zählen nicht
--   test_rueckmeldung_wer_darf                 ohne Mitgliedschaft, minderjährig, Kopf wirkt nicht,
--                                              Theke, unangemeldet, gesperrt
--   test_rueckmeldung_limit                    höchstens 5 in 24 Stunden
--   test_ideen_liste                           ohne Namen, ohne Fehler, Sortierung, eigene, abgewiesen
--   test_idee_stimme_setzen                    setzen, doppelt, zurücknehmen, abgewiesene Fälle
--   test_rueckmeldungen_uebersicht             nur volle Rechte, Namen und Stimmen, Filter
--   test_rueckmeldung_entfernen                nur volle Rechte, wirkt auf ideen, Protokoll
--   test_rueckmeldungen_tabellen               Mitglied liest und schreibt nicht direkt
--   test_rueckmeldung_konto_loeschen           Konto löschen löst die Person, Stimmen fallen weg
--   test_rueckmeldung_konto_loeschen_entfernt_von  … und wer entfernt hat
--
-- Die Hilfen tests.person, tests.kind, tests.act_as (01), tests.theke (20),
-- tests.als_wirft und tests.als_lebt (23) stehen in den Dateien davor.
-- ===========================================================================

create or replace function tests.test_rueckmeldung_idee_anlegen()
returns setof text language plpgsql as $f$
declare m record; v_id uuid; v_r public.rueckmeldungen; v_f uuid;
begin
  select * into m from tests.person('Ideenreich') limit 1;

  perform tests.act_as(m.auth_id);
  v_id := public.rueckmeldung_anlegen('idee', '  Licht auf Platz 3  ', '  Bitte heller.  ', 'IOS', ' 1.2.3 ');
  v_f := public.rueckmeldung_anlegen('fehler', 'Knopf reagiert nicht');
  perform set_config('role', 'postgres', true);

  select * into v_r from public.rueckmeldungen where id = v_id;
  return next is(v_r.titel, 'Licht auf Platz 3', 'Der Titel ist getrimmt');
  return next is(v_r.beschreibung, 'Bitte heller.', 'Die Beschreibung ist getrimmt');
  return next is(v_r.plattform, 'ios', 'Die Plattform steht klein');
  return next is(v_r.app_version, '1.2.3', 'Die Version ist getrimmt');
  return next is(v_r.person_id, m.person_id, 'Die Person ist vermerkt');
  return next is((select array_agg(person_id) from public.rueckmeldung_stimmen where rueckmeldung_id = v_id),
    array[m.person_id], 'Die eigene Idee hat sofort die Stimme der Person');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen where rueckmeldung_id = v_f), 0,
    'Ein Fehler bekommt keine Stimme');
  return next ok((select beschreibung is null and plattform is null and app_version is null
                    from public.rueckmeldungen where id = v_f), 'Ohne Angaben bleibt alles Freiwillige leer');
end; $f$;

create or replace function tests.test_rueckmeldung_anlegen_abgewiesen()
returns setof text language plpgsql as $f$
declare m record;
begin
  select * into m from tests.person('Ideenreich') limit 1;
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', ' ab ')$$,
    '22023', 'Der Titel braucht mindestens 3 Zeichen.', 'Titel zu kurz (getrimmt)');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', null)$$,
    '22023', 'Der Titel braucht mindestens 3 Zeichen.', 'Titel fehlt');
  return next tests.als_wirft(m.auth_id, format($$select public.rueckmeldung_anlegen('idee', %L)$$, repeat('x', 121)),
    '22023', 'Der Titel darf höchstens 120 Zeichen lang sein.', 'Titel zu lang');
  return next tests.als_lebt(m.auth_id, format($$select public.rueckmeldung_anlegen('idee', %L)$$, repeat('x', 120)),
    '120 Zeichen gehen');
  return next tests.als_wirft(m.auth_id,
    format($$select public.rueckmeldung_anlegen('idee', 'Titel', %L)$$, repeat('x', 2001)),
    '22023', 'Die Beschreibung darf höchstens 2000 Zeichen lang sein.', 'Beschreibung zu lang');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', 'Titel', null, 'windows')$$,
    '22023', 'Diese Plattform kennt die App nicht.', 'Unbekannte Plattform');
  return next tests.als_wirft(m.auth_id,
    format($$select public.rueckmeldung_anlegen('idee', 'Titel', null, 'web', %L)$$, repeat('1', 31)),
    '22023', 'Die Version darf höchstens 30 Zeichen lang sein.', 'Version zu lang');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen(null, 'Titel')$$,
    '22023', 'Bitte wähle, ob es eine Idee oder ein Fehler ist.', 'Ohne Art');
  return next throws_ok($$insert into public.rueckmeldungen (art, titel) values ('idee', ' x ')$$,
    '23514', null, 'Auch die Tabelle lehnt einen ungetrimmten oder zu kurzen Titel ab');
end; $f$;

create or replace function tests.test_rueckmeldung_leerraum()
returns setof text language plpgsql as $f$
declare m record; v_id uuid; v_r public.rueckmeldungen;
begin
  select * into m from tests.person('Leerraum') limit 1;
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', E'\n\n\n')$$,
    '22023', 'Der Titel braucht mindestens 3 Zeichen.', 'Titel nur aus Zeilenumbrüchen');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', E'\t\t\t')$$,
    '22023', 'Der Titel braucht mindestens 3 Zeichen.', 'Titel nur aus Tabs');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('idee', E' \r\n\t ')$$,
    '22023', 'Der Titel braucht mindestens 3 Zeichen.', 'Titel nur aus gemischtem Leerraum');

  perform tests.act_as(m.auth_id);
  v_id := public.rueckmeldung_anlegen('fehler', E'\t Licht \r\n', E'\n\n', E'\tweb\n', E'\r\n1.0\t');
  perform set_config('role', 'postgres', true);
  select * into v_r from public.rueckmeldungen where id = v_id;
  return next is(v_r.titel, 'Licht', 'Tab und Zeilenumbruch am Rand des Titels fallen weg');
  return next ok(v_r.beschreibung is null, 'Eine Beschreibung nur aus Leerraum wird leer');
  return next is(v_r.plattform, 'web', 'Leerraum um die Plattform fällt weg');
  return next is(v_r.app_version, '1.0', 'Leerraum um die Version fällt weg');

  return next throws_ok($$insert into public.rueckmeldungen (art, titel) values ('idee', E'\n\n\n')$$,
    '23514', null, 'Die Tabelle lehnt einen Titel nur aus Zeilenumbrüchen ab');
  return next throws_ok($$insert into public.rueckmeldungen (art, titel) values ('idee', E'Licht\t')$$,
    '23514', null, 'Die Tabelle lehnt einen Titel mit Tab am Rand ab');
end; $f$;

create or replace function tests.test_rueckmeldung_wer_darf()
returns setof text language plpgsql as $f$
declare e record; k record; o record; g record; v_id uuid; v_theke uuid;
begin
  select * into e from tests.person('Eltern', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into g from tests.person('Gesperrt') limit 1;
  update public.personen set gesperrt_am = now() where id = g.person_id;
  -- Was Minderjährige selbst dürfen, ist leer: Ideen und Fehler gehen trotzdem.
  update public.einstellungen set wert = '[]'::jsonb where schluessel = 'minderjaehrige.erlaubt';

  perform tests.act_as(e.auth_id);
  v_id := public.rueckmeldung_anlegen('idee', 'Ohne Mitgliedschaft');
  perform set_config('role', 'postgres', true);
  return next is((select person_id from public.rueckmeldungen where id = v_id), e.person_id,
    'Eine Person mit Zugang ohne Mitgliedschaft darf');

  perform tests.act_as(k.auth_id);
  v_id := public.rueckmeldung_anlegen('idee', 'Vom Kind selbst');
  perform set_config('role', 'postgres', true);
  return next is((select person_id from public.rueckmeldungen where id = v_id), k.person_id,
    'Ein minderjähriges Kind mit eigenem Zugang darf');

  -- Der Kopf x-tcm-person wirkt nicht: Es handelt die angemeldete Person.
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  v_id := public.rueckmeldung_anlegen('idee', 'Mit Kopf');
  perform public.idee_stimme_setzen(v_id, false);
  perform set_config('role', 'postgres', true);
  return next is((select person_id from public.rueckmeldungen where id = v_id), e.person_id,
    'Mit dem Kopf eines Kindes zählt die Meldung für den Elternteil');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen where person_id = k.person_id), 1,
    'Das Kind hat nur die Stimme für seine eigene Idee');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen where rueckmeldung_id = v_id), 0,
    'Mit dem Kopf nimmt der Elternteil seine eigene Stimme zurück');
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next ok((select ist_eigene and not meine_stimme from public.ideen() where id = v_id),
    'ideen() mit Kopf zeigt die Sicht des Elternteils');
  perform set_config('role', 'postgres', true);

  v_theke := tests.theke();
  return next tests.als_wirft(v_theke, $$select public.rueckmeldung_anlegen('idee', 'Von der Theke')$$,
    '42501', 'An der Theke geht das nicht.', 'Die Theke darf nicht einreichen');
  return next tests.als_wirft(v_theke, $$select * from public.ideen()$$,
    '42501', 'An der Theke geht das nicht.', 'Die Theke liest keine Ideen');
  return next tests.als_wirft(g.auth_id, $$select public.rueckmeldung_anlegen('idee', 'Gesperrt')$$,
    '42501', 'Bitte melde dich an.', 'Eine gesperrte Person darf nicht');
  return next tests.als_wirft(v_theke, format($$select public.idee_stimme_setzen(%L, true)$$, v_id),
    '42501', 'An der Theke geht das nicht.', 'Die Theke stimmt nicht ab');
  update public.personen set zugang_pausiert_am = now() where id = k.person_id;
  return next tests.als_wirft(k.auth_id, $$select * from public.ideen()$$,
    '42501', 'Bitte melde dich an.', 'Ein pausierter Zugang liest keine Ideen');

  perform tests.act_as_anon();
  return next throws_ok($$select public.rueckmeldung_anlegen('idee', 'Besuch')$$, '42501', null,
    'Unangemeldet wird abgewiesen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(gen_random_uuid());
  return next throws_ok($$select public.rueckmeldung_anlegen('idee', 'Ohne Person')$$, '42501',
    'Bitte melde dich an.', 'Ein Konto ohne Person wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldung_limit()
returns setof text language plpgsql as $f$
declare m record; n record; i integer;
begin
  select * into m from tests.person('Viel') limit 1;
  select * into n from tests.person('Nachbar') limit 1;
  -- Eine alte Meldung zählt nicht mit.
  insert into public.rueckmeldungen (art, person_id, titel, angelegt_am)
  values ('idee', m.person_id, 'Von vorgestern', now() - interval '25 hours');

  perform tests.act_as(m.auth_id);
  for i in 1..4 loop
    perform public.rueckmeldung_anlegen(case when i % 2 = 0 then 'idee' else 'fehler' end::public.rueckmeldungsart,
                                        'Meldung ' || i);
  end loop;
  perform set_config('role', 'postgres', true);
  -- Auch eine entfernte Meldung zählt.
  update public.rueckmeldungen set entfernt_am = now() where person_id = m.person_id and titel = 'Meldung 1';

  return next tests.als_lebt(m.auth_id, $$select public.rueckmeldung_anlegen('idee', 'Meldung 5')$$,
    'Die fünfte Meldung in 24 Stunden geht');
  return next tests.als_wirft(m.auth_id, $$select public.rueckmeldung_anlegen('fehler', 'Meldung 6')$$,
    '23514', 'Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal.',
    'Die sechste wird abgewiesen');
  return next tests.als_lebt(n.auth_id, $$select public.rueckmeldung_anlegen('idee', 'Andere Person')$$,
    'Das Limit gilt je Person');
end; $f$;

create or replace function tests.test_ideen_liste()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_alt uuid; v_neu uuid; v_fehler uuid; v_gleich uuid; v_ids uuid[];
begin
  select * into a from tests.person('Anton') limit 1;
  select * into b from tests.person('Berta') limit 1;
  select * into c from tests.person('Carl', 'platzwart') limit 1;
  -- Nur die Ideen dieses Tests (der Seed bringt eigene mit).
  update public.rueckmeldungen set entfernt_am = now() where entfernt_am is null;

  perform tests.act_as(a.auth_id);
  v_alt := public.rueckmeldung_anlegen('idee', 'Alte Idee mit zwei Stimmen');
  v_fehler := public.rueckmeldung_anlegen('fehler', 'Ein Fehler');
  perform set_config('role', 'postgres', true);
  update public.rueckmeldungen set angelegt_am = now() - interval '3 days' where id = v_alt;

  perform tests.act_as(b.auth_id);
  v_gleich := public.rueckmeldung_anlegen('idee', 'Gleichstand, älter');
  perform public.idee_stimme_setzen(v_alt, true);
  perform set_config('role', 'postgres', true);
  update public.rueckmeldungen set angelegt_am = now() - interval '2 days' where id = v_gleich;

  perform tests.act_as(c.auth_id);
  v_neu := public.rueckmeldung_anlegen('idee', 'Neueste Idee');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  select array_agg(id order by n) into v_ids from (select id, row_number() over () as n from public.ideen()) x;
  return next is(v_ids, array[v_alt, v_neu, v_gleich],
    '„beliebt“: meiste Stimmen zuerst, bei Gleichstand die neuere');
  select array_agg(id order by n) into v_ids from (select id, row_number() over () as n from public.ideen('neu')) x;
  return next is(v_ids, array[v_neu, v_gleich, v_alt], '„neu“: neueste zuerst');
  return next ok(not exists (select 1 from public.ideen() where id = v_fehler), 'Ein Fehler steht nicht in der Liste');
  return next is((select row(stimmen, meine_stimme, ist_eigene)::text from public.ideen() where id = v_alt),
    row(2, true, true)::text, 'Eigene Idee: zwei Stimmen, meine Stimme, eigene');
  return next is((select row(stimmen, meine_stimme, ist_eigene)::text from public.ideen() where id = v_neu),
    row(1, false, false)::text, 'Fremde Idee: eine Stimme, nicht meine, nicht eigene');
  return next throws_ok($$select * from public.ideen('alphabetisch')$$, '22023',
    'Diese Sortierung gibt es nicht.', 'Unbekannte Sortierung');
  perform set_config('role', 'postgres', true);

  return next ok(not exists (
    select 1 from unnest((select proargnames from pg_proc where oid = 'public.ideen(text)'::regprocedure)) n
     where n in ('person_id', 'person_name', 'vorname', 'nachname')),
    'Die Liste nennt keine Person');

  perform tests.act_as_anon();
  return next throws_ok($$select * from public.ideen()$$, '42501', null, 'Unangemeldet wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_idee_stimme_setzen()
returns setof text language plpgsql as $f$
declare a record; b record; v_idee uuid; v_fehler uuid; v_weg uuid;
begin
  select * into a from tests.person('Anton') limit 1;
  select * into b from tests.person('Berta') limit 1;
  perform tests.act_as(a.auth_id);
  v_idee := public.rueckmeldung_anlegen('idee', 'Abstimmen');
  v_fehler := public.rueckmeldung_anlegen('fehler', 'Kein Abstimmen');
  v_weg := public.rueckmeldung_anlegen('idee', 'Gleich entfernt');
  perform set_config('role', 'postgres', true);
  update public.rueckmeldungen set entfernt_am = now() where id = v_weg;

  perform tests.act_as(b.auth_id);
  return next is(public.idee_stimme_setzen(v_idee, true), 2, 'Stimme setzen: zwei Stimmen');
  return next is(public.idee_stimme_setzen(v_idee, true), 2, 'Doppelt setzen zählt einmal');
  return next is(public.idee_stimme_setzen(v_idee, false), 1, 'Zurücknehmen');
  return next is(public.idee_stimme_setzen(v_idee, false), 1, 'Doppelt zurücknehmen ändert nichts');
  return next throws_ok(format($$select public.idee_stimme_setzen(%L, true)$$, v_fehler), 'P0002',
    'Diese Idee gibt es nicht.', 'Für einen Fehler wird nicht abgestimmt');
  return next throws_ok(format($$select public.idee_stimme_setzen(%L, true)$$, v_weg), 'P0002',
    'Diese Idee gibt es nicht.', 'Für eine entfernte Idee nicht');
  return next throws_ok(format($$select public.idee_stimme_setzen(%L, true)$$, gen_random_uuid()), 'P0002',
    'Diese Idee gibt es nicht.', 'Für eine unbekannte nicht');
  return next throws_ok(format($$select public.idee_stimme_setzen(%L, null)$$, v_idee), '22023',
    'Bitte gib an, ob du dafür stimmst.', 'Ohne Angabe nicht');
  perform set_config('role', 'postgres', true);

  -- Die eigene Stimme lässt sich zurücknehmen.
  perform tests.act_as(a.auth_id);
  return next is(public.idee_stimme_setzen(v_idee, false), 0, 'Auch die eigene Stimme lässt sich zurücknehmen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok(format($$select public.idee_stimme_setzen(%L, true)$$, v_idee), '42501', null,
    'Unangemeldet wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldungen_uebersicht()
returns setof text language plpgsql as $f$
declare vs record; ad record; pw record; m record; v_idee uuid; v_fehler uuid; v_r record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into ad from tests.person('Admin', 'app_admin') limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into m from tests.person('Melder') limit 1;

  perform tests.act_as(m.auth_id);
  v_idee := public.rueckmeldung_anlegen('idee', 'Idee für die Verwaltung', null, 'android', '2.0');
  v_fehler := public.rueckmeldung_anlegen('fehler', 'Fehler für die Verwaltung', 'Beschreibung', 'web');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(vs.auth_id);
  perform public.idee_stimme_setzen(v_idee, true);
  select * into v_r from public.rueckmeldungen_uebersicht() where id = v_fehler;
  return next is(v_r.art, 'fehler'::public.rueckmeldungsart, 'Vorstand sieht den Fehler');
  return next is(v_r.person_id, m.person_id, 'mit Kennung der Person');
  return next is(v_r.person_name, (select vorname || ' ' || nachname from public.personen where id = m.person_id), 'und Namen');
  return next is(v_r.plattform, 'web', 'und Plattform');
  select * into v_r from public.rueckmeldungen_uebersicht() where id = v_idee;
  return next is(v_r.stimmen, 2, 'Die Idee mit ihren Stimmen');
  return next is(v_r.app_version, '2.0', 'und Version');
  return next ok(not exists (select 1 from public.rueckmeldungen_uebersicht('idee') where art <> 'idee')
                 and exists (select 1 from public.rueckmeldungen_uebersicht('idee') where id = v_idee),
    'Filter nach Art');
  return next ok((select array_agg(angelegt_am order by n) = array_agg(angelegt_am order by angelegt_am desc)
                    from (select angelegt_am, row_number() over () n from public.rueckmeldungen_uebersicht()) x),
    'Neueste zuerst');
  perform set_config('role', 'postgres', true);

  return next tests.als_lebt(ad.auth_id, $$select * from public.rueckmeldungen_uebersicht()$$,
    'App Admin bekommt die Liste');
  return next tests.als_wirft(m.auth_id, $$select * from public.rueckmeldungen_uebersicht()$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Ein Mitglied bekommt die Liste nicht, auch nicht für den eigenen Fehler');
  return next tests.als_wirft(pw.auth_id, $$select * from public.rueckmeldungen_uebersicht()$$,
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Der Platzwart bekommt die Liste nicht');

  perform tests.act_as_anon();
  return next throws_ok($$select * from public.rueckmeldungen_uebersicht()$$, '42501', null,
    'Unangemeldet wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldung_entfernen()
returns setof text language plpgsql as $f$
declare vs record; ad record; pw record; m record; v_idee uuid; v_fehler uuid; v_r public.rueckmeldungen;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into ad from tests.person('Admin', 'app_admin') limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into m from tests.person('Melder') limit 1;
  perform tests.act_as(m.auth_id);
  v_idee := public.rueckmeldung_anlegen('idee', 'Wird entfernt');
  v_fehler := public.rueckmeldung_anlegen('fehler', 'Fehler wird entfernt');
  perform set_config('role', 'postgres', true);

  return next tests.als_wirft(m.auth_id, format($$select public.rueckmeldung_entfernen(%L)$$, v_idee),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Das Mitglied entfernt nicht, auch nicht die eigene Idee');
  return next tests.als_wirft(pw.auth_id, format($$select public.rueckmeldung_entfernen(%L)$$, v_idee),
    '42501', 'Das dürfen nur Vorstand und App Admin.', 'Der Platzwart entfernt nicht');

  return next tests.als_lebt(vs.auth_id, format($$select public.rueckmeldung_entfernen(%L)$$, v_idee),
    'Vorstand entfernt die Idee');
  return next tests.als_lebt(ad.auth_id, format($$select public.rueckmeldung_entfernen(%L)$$, v_fehler),
    'App Admin entfernt den Fehler');
  select * into v_r from public.rueckmeldungen where id = v_idee;
  return next ok(v_r.entfernt_am is not null and v_r.entfernt_von = vs.person_id, 'Wann und von wem steht fest');

  perform tests.act_as(m.auth_id);
  return next ok(not exists (select 1 from public.ideen() where id = v_idee), 'Die Idee ist aus der Liste der Mitglieder');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  return next ok(not exists (select 1 from public.rueckmeldungen_uebersicht() where id in (v_idee, v_fehler)),
    'und aus der Liste der Verwaltung');
  return next throws_ok(format($$select public.rueckmeldung_entfernen(%L)$$, v_idee), 'P0002',
    'Diesen Eintrag gibt es nicht.', 'Zweimal entfernen geht nicht');
  return next throws_ok(format($$select public.rueckmeldung_entfernen(%L)$$, gen_random_uuid()), 'P0002',
    'Diesen Eintrag gibt es nicht.', 'Unbekannte Kennung');
  perform set_config('role', 'postgres', true);

  return next is(
    (select row(aktion, gehandelt_von, kennung ->> 'titel', kennung ->> 'art', aenderung ? 'entfernt_am')::text
       from public.protokoll where tabelle = 'rueckmeldungen' and zeile_id = v_idee),
    row('geaendert', vs.person_id, 'Wird entfernt', 'idee', true)::text, 'Das Entfernen steht im Protokoll');
  return next is((select count(*)::integer from public.protokoll
                   where tabelle in ('rueckmeldungen', 'rueckmeldung_stimmen') and geaendert_am = now()), 2,
    'Einreichen und Abstimmen stehen nicht im Protokoll');

  perform tests.act_as_anon();
  return next throws_ok(format($$select public.rueckmeldung_entfernen(%L)$$, v_idee), '42501', null,
    'Unangemeldet wird abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldungen_tabellen()
returns setof text language plpgsql as $f$
declare vs record; m record; pw record; v_id uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into m from tests.person('Melder') limit 1;
  perform tests.act_as(m.auth_id);
  v_id := public.rueckmeldung_anlegen('idee', 'Eigene Idee');
  return next is((select count(*)::integer from public.rueckmeldungen), 0,
    'Ein Mitglied liest rueckmeldungen nicht direkt, auch die eigene Zeile nicht');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen), 0,
    'und rueckmeldung_stimmen auch nicht');
  return next throws_ok($$insert into public.rueckmeldungen (art, titel) values ('idee', 'Direkt')$$, '42501', null,
    'Ein Mitglied schreibt nicht direkt in rueckmeldungen');
  return next throws_ok(format($$insert into public.rueckmeldung_stimmen (rueckmeldung_id, person_id) values (%L, %L)$$,
    v_id, vs.person_id), '42501', null, 'und nicht in rueckmeldung_stimmen');
  return next throws_ok(format($$update public.rueckmeldungen set entfernt_am = now() where id = %L$$, v_id), '42501', null,
    'und ändert nichts');
  return next throws_ok($$delete from public.rueckmeldung_stimmen$$, '42501', null, 'und löscht keine Stimme');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.rueckmeldungen), 0, 'Der Platzwart liest die Tabelle nicht');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen), 0, 'auch die Stimmen nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(vs.auth_id);
  return next ok(exists (select 1 from public.rueckmeldungen where id = v_id), 'Volle Rechte lesen die Tabelle');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldung_konto_loeschen()
returns setof text language plpgsql as $f$
declare a record; vs record; b record; v_eigene uuid; v_fremde uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Loeschbar', null, true, false) limit 1;
  select * into b from tests.person('Bleibt') limit 1;

  perform tests.act_as(b.auth_id);
  v_fremde := public.rueckmeldung_anlegen('idee', 'Idee von Bleibt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  v_eigene := public.rueckmeldung_anlegen('idee', 'Idee von Loeschbar');
  perform public.rueckmeldung_anlegen('fehler', 'Fehler von Loeschbar');
  perform public.idee_stimme_setzen(v_fremde, true);
  perform public.konto_loeschen((select upper(nachname) from public.personen where id = a.person_id));
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.rueckmeldungen where person_id = a.person_id), 0,
    'Keine Meldung zeigt mehr auf die gelöschte Person');
  return next ok(exists (select 1 from public.rueckmeldungen where id = v_eigene and person_id is null and entfernt_am is null),
    'Die Idee bleibt, ohne Person');
  return next is((select count(*)::integer from public.rueckmeldung_stimmen where person_id = a.person_id), 0,
    'Die Stimmen der Person fallen weg');
  perform tests.act_as(vs.auth_id);
  return next is((select stimmen from public.ideen() where id = v_fremde), 1, 'Die fremde Idee zählt eine Stimme weniger');
  return next is((select stimmen from public.ideen() where id = v_eigene), 0, 'Die eigene Idee hat keine Stimme mehr');
  return next ok((select person_id is null and person_name is null from public.rueckmeldungen_uebersicht() where id = v_eigene),
    'Die Verwaltung sieht keinen Namen mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rueckmeldung_konto_loeschen_entfernt_von()
returns setof text language plpgsql as $f$
declare ad record; m record; v_id uuid;
begin
  select * into ad from tests.person('Admin', 'app_admin') limit 1;
  select * into m from tests.person('Melder') limit 1;
  perform tests.act_as(m.auth_id);
  v_id := public.rueckmeldung_anlegen('idee', 'Wird entfernt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(ad.auth_id);
  perform public.rueckmeldung_entfernen(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select entfernt_von from public.rueckmeldungen where id = v_id), ad.person_id, 'Vorher steht, wer entfernt hat');

  -- Direkt die Anonymisierung, ohne die Hindernisse aus konto_loeschen_pruefen.
  perform private.konto_loeschen_ausfuehren(ad.person_id, 'test');
  return next ok((select entfernt_von is null and entfernt_am is not null from public.rueckmeldungen where id = v_id),
    'Nach dem Löschen des Kontos ist „entfernt von“ leer, entfernt bleibt die Idee');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Ideen & Fehler sind eingespielt');
select * from extensions.finish();
