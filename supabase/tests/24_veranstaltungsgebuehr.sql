-- ===========================================================================
-- Gebühr der Veranstaltungen (Spezifikation Paket 7, Abschnitt 5,
-- Entscheidungen 1 bis 3)
--
-- Pflichtpunkte aus Abschnitt 9:
--   5  vor dem Schluss keine Forderung, auch nach Ändern, Abmelden und
--      Absage: test_gebuehr_vor_dem_schluss_keine
--   6  Lauf: je Anmeldung genau eine Forderung mit Betrag, Bezeichnung,
--      Mitgliedschaft und Fälligkeit; zweimal ohne Doppel; Wartende und
--      Abgemeldete keine; ohne Gebühr fasst der Lauf nichts an (Entscheidung
--      von Lucas zu PR 226): test_gebuehr_lauf, test_gebuehr_lauf_ohne_gebuehr
--   7  nach dem Schluss jede Zeile aus 5.3, Bankdatei, erlassen:
--      test_gebuehr_nach_dem_schluss, test_gebuehr_in_der_bankdatei,
--      test_gebuehr_bezahlt_und_erlassen; bezahlt und geänderte
--      Begleitpersonen nur mit dem Unterschied (PR 226):
--      test_gebuehr_bezahlt_nur_differenz
--   8  Absage nach dem Schluss: test_gebuehr_absage
--   9  Punkt 3 der Liste in 4.2: test_gebuehr_steht_fest,
--      test_gebuehr_steht_fest_ohne_gebuehr
--
-- Übernommen aus alt/25_veranstaltungen.sql (Forderung, Schluss, Einzug,
-- Absage), alt/42_app_rpcs.sql (test_app_events_meine_forderung) und
-- alt/37_umlaute.sql (Bezeichnung).
-- ===========================================================================

/** Die nicht stornierten Gebühren einer Anmeldung. */
create or replace function tests.gebuehren(p_veranstaltung uuid, p_person uuid)
returns integer
language sql as $f$
  select count(*)::integer from public.forderungen f join public.anmeldungen a on a.id = f.anmeldung_id
   where a.veranstaltung_id = p_veranstaltung and a.person_id = p_person and f.art = 'veranstaltung' and f.storniert_am is null;
$f$;

/** Die jüngste nicht stornierte Gebühr einer Anmeldung. */
create or replace function tests.gebuehr(p_veranstaltung uuid, p_person uuid)
returns public.forderungen
language sql as $f$
  select f.* from public.forderungen f join public.anmeldungen a on a.id = f.anmeldung_id
   where a.veranstaltung_id = p_veranstaltung and a.person_id = p_person and f.art = 'veranstaltung' and f.storniert_am is null
   order by f.angelegt_am desc, f.id desc limit 1;
$f$;

/** Der Schluss ist vorbei: legt Schluss und Beginn in die Vergangenheit bzw. nach vorn. */
create or replace function tests.schluss_vorbei(p_veranstaltung uuid)
returns void
language sql as $f$
  update public.veranstaltungen set anmeldeschluss = now() - interval '1 minute' where id = p_veranstaltung;
$f$;

/** Der Lauf der Gebühren, wie pg_cron ihn startet. */
create or replace function tests.gebuehrenlauf()
returns integer
language sql as $f$
  select private.veranstaltungsgebuehren_erzeugen();
$f$;

-- ---------------------------------------------------------------------------
-- 5. Vor dem Schluss
-- ---------------------------------------------------------------------------

create or replace function tests.test_gebuehr_vor_dem_schluss_keine()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; vs record; v uuid := tests.veranstaltung(p_plaetze => 4, p_gebuehr => 1500, p_begl => true,
                                                                              p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v);
  perform tests.act_as(a.auth_id);
  perform public.anmeldung_aendern(v, 1);
  perform set_config('role', 'postgres', true);
  perform tests.anmelden(d.auth_id, v);   -- voll: wartet
  perform tests.act_as(b.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.anmeldestand(v, d.person_id), 'angemeldet'::public.anmeldestand, 'd rückt nach');
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen((select id from public.anmeldungen where veranstaltung_id = v and person_id = c.person_id), 0);
  perform public.anmeldung_abmelden((select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id));
  perform public.anmeldung_anlegen(v, b.person_id);
  perform set_config('role', 'postgres', true);
  perform tests.gebuehrenlauf();
  return next is((select count(*)::integer from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id
                   where x.veranstaltung_id = v), 0, 'Vor dem Schluss: Anmelden, Ändern, Abmelden und Nachrücken erzeugen keine Forderung');
  perform tests.act_as(c.auth_id);
  return next is((select x.meine_gebuehr_cent from public.veranstaltungen_fuer_mich() x where x.id = v), 1500, 'Das Mitglied sieht die erwartete Gebühr');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(vs.auth_id);
  perform public.veranstaltung_absagen(v);
  perform set_config('role', 'postgres', true);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  return next is((select count(*)::integer from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id
                   where x.veranstaltung_id = v), 0, 'Auch nach der Absage und dem Schluss nicht');
  return next ok((select gebuehren_am is null from public.veranstaltungen where id = v), 'Eine abgesagte Veranstaltung erfasst der Lauf nicht');
end; $f$;

-- ---------------------------------------------------------------------------
-- 6. Der Lauf
-- ---------------------------------------------------------------------------

create or replace function tests.test_gebuehr_lauf()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v uuid := tests.veranstaltung(p_plaetze => 5, p_gebuehr => 1250, p_begl => true,
                                                                              p_schluss => now() + interval '1 day');
        v_f public.forderungen; v_beginn timestamptz;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  update public.veranstaltungen set titel = 'Grillfest für Groß & Klein' where id = v;
  perform tests.anmelden(a.auth_id, v, 2);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v, 1);   -- wartet
  perform tests.anmelden(d.auth_id, v);      -- angemeldet, dann ab
  perform tests.act_as(d.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  perform tests.schluss_vorbei(v);
  select beginn into v_beginn from public.veranstaltungen where id = v;

  return next ok(tests.gebuehrenlauf() >= 1, 'Der Lauf erfasst die Veranstaltung');
  v_f := tests.gebuehr(v, a.person_id);
  return next is(v_f.betrag_cent, 3750, 'Drei Personen: dreimal die Gebühr');
  return next is(v_f.bezeichnung, 'Grillfest für Groß & Klein am ' || to_char(v_beginn at time zone 'Europe/Berlin', 'DD.MM.YYYY') || ' (3 Personen)', 'Bezeichnung wie bisher');
  return next isnt(v_f.mitgliedschaft_id, null::uuid, 'Die Forderung hat eine Mitgliedschaft');
  return next is(v_f.mitgliedschaft_id, private.mitgliedschaft_am(a.person_id, (v_beginn at time zone 'Europe/Berlin')::date), 'Mitgliedschaft am Tag der Veranstaltung');
  return next is(v_f.faellig_ab, private.heute(), 'fällig ab dem Tag des Laufs');
  return next is(v_f.art, 'veranstaltung'::public.forderungsart, 'Art veranstaltung');
  return next is((tests.gebuehr(v, b.person_id)).bezeichnung, 'Grillfest für Groß & Klein am ' || to_char(v_beginn at time zone 'Europe/Berlin', 'DD.MM.YYYY'), 'Eine Person: ohne Zusatz');
  return next is(tests.gebuehren(v, c.person_id), 0, 'Wartende bekommen keine');
  return next is(tests.gebuehren(v, d.person_id), 0, 'Abgemeldete bekommen keine');
  return next ok((select gebuehren_am is not null from public.veranstaltungen where id = v), 'gebuehren_am ist gesetzt');

  -- Zweiter Lauf, auch nach einem Storno von Hand: nichts neu.
  perform private.forderung_stornieren((tests.gebuehr(v, b.person_id)).id, 'von Hand');
  perform tests.gebuehrenlauf();
  return next is(tests.gebuehren(v, a.person_id), 1, 'Ein zweiter Lauf erzeugt kein Doppel');
  return next is(tests.gebuehren(v, b.person_id), 0, 'Eine von Hand stornierte Gebühr entsteht nicht neu');

  -- Das Mitglied sieht seine Forderung (aus alt/42).
  perform tests.act_as(a.auth_id);
  return next is((select x.meine_forderung_id from public.veranstaltungen_fuer_mich() x where x.id = v), v_f.id, 'meine_forderung_id');
  return next is((select x.meine_forderung_stand from public.veranstaltungen_fuer_mich() x where x.id = v), 'offen', 'meine_forderung_stand');
  -- Nach dem Schluss meldet es sich ab: die Gebühr bleibt (Entscheidung 2).
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is(tests.gebuehren(v, a.person_id), 1, 'Mitglied meldet sich nach dem Schluss ab: die Gebühr bleibt');
  return next is(tests.anmeldestand(v, c.person_id), 'wartend'::public.anmeldestand, 'und niemand rückt nach');
  return next ok(exists (select 1 from cron.job where jobname = 'veranstaltungsgebuehren' and schedule = '*/15 * * * *'), 'Der Lauf ist alle 15 Minuten eingeplant');
end; $f$;

create or replace function tests.test_gebuehr_lauf_ohne_gebuehr()
returns setof text language plpgsql as $f$
declare a record; v uuid := tests.veranstaltung(p_schluss => now() + interval '1 day'); v_ohne uuid; v_gesperrt uuid;
begin
  select * into a from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  return next ok((select gebuehren_am is null from public.veranstaltungen where id = v), 'Ohne Gebühr fasst der Lauf die Veranstaltung nicht an');
  return next is(tests.gebuehren(v, a.person_id), 0, 'keine Forderung');

  -- Wessen Zeile gerade gesperrt ist, den nimmt der nächste Lauf (skip locked).
  return next ok(pg_get_functiondef('private.veranstaltungsgebuehren_erzeugen()'::regprocedure) ~ 'for update skip locked',
    'Der Lauf überspringt gesperrte Zeilen');
  return next ok(pg_get_functiondef('private.veranstaltungsgebuehren_erzeugen()'::regprocedure) ~ 'lauf_fehler',
    'Jede Veranstaltung in einem eigenen Ausnahmeblock');
end; $f$;

-- ---------------------------------------------------------------------------
-- 7. Nach dem Schluss
-- ---------------------------------------------------------------------------

create or replace function tests.test_gebuehr_nach_dem_schluss()
returns setof text language plpgsql as $f$
declare a record; b record; c record; vs record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_begl => true, p_schluss => now() + interval '1 day');
        v_alt uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  v_alt := (tests.gebuehr(v, a.person_id)).id;

  perform tests.act_as(vs.auth_id);
  -- Verwaltung ändert die Begleitpersonen: storniert und neu.
  perform public.anmeldung_setzen((select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id), 2);
  -- Verwaltung meldet ab: storniert.
  perform public.anmeldung_abmelden((select id from public.anmeldungen where veranstaltung_id = v and person_id = b.person_id));
  -- Verwaltung meldet nachträglich an: neu.
  perform public.anmeldung_anlegen(v, c.person_id, 1);
  perform set_config('role', 'postgres', true);

  return next is((tests.gebuehr(v, a.person_id)).betrag_cent, 3000, 'Neue Begleitpersonen: neuer Betrag');
  return next is((select storno_grund from public.forderungen where id = v_alt), 'Begleitpersonen geändert', 'die alte ist storniert');
  return next is(tests.gebuehren(v, a.person_id), 1, 'genau eine gilt');
  return next is(tests.gebuehren(v, b.person_id), 0, 'Abgemeldet durch die Verwaltung: keine');
  return next is((select storno_grund from public.forderungen f where f.anmeldung_id = (select id from public.anmeldungen where veranstaltung_id = v and person_id = b.person_id)), 'Abgemeldet', 'Grund „Abgemeldet“');
  return next is((tests.gebuehr(v, c.person_id)).betrag_cent, 2000, 'Nachträglich angemeldet: eine Forderung');

  -- Unverändert speichern lässt alles stehen.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen((select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id), 2, 'nur die Bemerkung');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.forderungen where anmeldung_id = (select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id)), 2, 'Nur die Bemerkung: keine neue Forderung');
end; $f$;

/** Steckt die Forderung in einer Bankdatei, bleibt sie, die Aktion gelingt (5.3; bisher scheiterte sie). */
create or replace function tests.test_gebuehr_in_der_bankdatei()
returns setof text language plpgsql as $f$
declare a record; b record; vs record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_begl => true, p_schluss => now() + interval '1 day');
        v_fa uuid; v_fb uuid; v_einzug uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.mandat(a.person_id);
  perform tests.mandat(b.person_id);
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  v_fa := (tests.gebuehr(v, a.person_id)).id;
  v_fb := (tests.gebuehr(v, b.person_id)).id;
  v_einzug := tests.einzug(null, array['veranstaltung']::public.forderungsart[]);
  perform tests.einreichen(v_einzug);
  return next is(private.forderung_stand(v_fa), 'im_einzug', 'Die Gebühr steckt in einer eingereichten Lastschrift');

  perform tests.act_as(vs.auth_id);
  return next lives_ok(format('select public.anmeldung_abmelden(%L)', (select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id)), 'Abmelden gelingt trotzdem');
  return next lives_ok(format('select public.anmeldung_setzen(%L, 1)', (select id from public.anmeldungen where veranstaltung_id = v and person_id = b.person_id)), 'Ändern gelingt trotzdem');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is null from public.forderungen where id = v_fa), 'Die Gebühr in der Bankdatei bleibt stehen');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = a.person_id), 'Die Verwaltung bekommt storno_offen');
  return next is(tests.gebuehren(v, b.person_id), 2, 'Bei geänderten Begleitpersonen stehen die alte (in der Datei) und die neue nebeneinander');
  return next is((select array_agg(f.betrag_cent order by f.betrag_cent) from public.forderungen f
                    join public.anmeldungen x on x.id = f.anmeldung_id
                   where x.veranstaltung_id = v and x.person_id = b.person_id and f.storniert_am is null),
                 array[1000, 1000], 'Die neue ist ein Nachtrag über den Unterschied (PR 226)');
  return next ok(exists (select 1 from public.forderungen f join public.anmeldungen x on x.id = f.anmeldung_id
                          where x.veranstaltung_id = v and x.person_id = b.person_id and f.storniert_am is null
                            and f.bezeichnung like '% (Nachtrag, 1 Person)'), 'Bezeichnung als Nachtrag');
  return next ok(not exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = b.person_id),
    'Die Forderung in der Datei bleibt ohne storno_offen, sie zählt mit');
end; $f$;

create or replace function tests.test_gebuehr_bezahlt_und_erlassen()
returns setof text language plpgsql as $f$
declare a record; b record; vs record; v2 record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_begl => true, p_schluss => now() + interval '1 day');
        v_fa uuid; v_fb uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into v2 from tests.person('Adam', 'app_admin') limit 1;
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  v_fa := (tests.gebuehr(v, a.person_id)).id;
  v_fb := (tests.gebuehr(v, b.person_id)).id;
  perform tests.bezahlen(v_fa);
  perform tests.bezahlen(v_fb, 'erlass');

  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_abmelden((select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id));
  perform public.anmeldung_setzen((select id from public.anmeldungen where veranstaltung_id = v and person_id = b.person_id), 2);
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(v_fa), 'bezahlt', 'Die bezahlte Gebühr bleibt');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'veranstaltung_erstatten' and veranstaltung_id = v and empfaenger_id = v2.person_id and betrifft_id = a.person_id), 1,
    'Die Verwaltung bekommt veranstaltung_erstatten');
  return next is(tests.gebuehren(v, b.person_id), 1, 'Eine erlassene Gebühr bleibt erlassen, keine neue entsteht');
  return next is(private.forderung_stand(v_fb), 'erlassen', 'und bleibt erlassen');

  -- Ein zweiter Abgleich schickt nicht noch einmal, solange die Nachricht ungelesen ist.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_anlegen(v, a.person_id);
  perform public.anmeldung_abmelden((select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id));
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'veranstaltung_erstatten' and veranstaltung_id = v and empfaenger_id = v2.person_id and betrifft_id = a.person_id), 1,
    'nicht doppelt, solange ungelesen');
end; $f$;

-- ---------------------------------------------------------------------------
-- 8. Absage nach dem Schluss
-- ---------------------------------------------------------------------------

create or replace function tests.test_gebuehr_absage()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; vs record; v2 record; v_r record; v_einzug uuid; v_text text;
        v uuid := tests.veranstaltung(p_gebuehr => 1000, p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;   -- offen
  select * into b from tests.person() limit 1;   -- in der Bankdatei
  select * into c from tests.person() limit 1;   -- bezahlt
  select * into d from tests.person() limit 1;   -- erlassen
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into v2 from tests.person('Adam', 'app_admin') limit 1;
  perform tests.mandat(b.person_id);
  perform tests.anmelden(a.auth_id, v);
  perform tests.anmelden(b.auth_id, v);
  perform tests.anmelden(c.auth_id, v);
  perform tests.anmelden(d.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  v_einzug := tests.einzug(null, array['veranstaltung']::public.forderungsart[]);
  perform tests.einreichen(v_einzug);
  perform tests.bezahlen((tests.gebuehr(v, c.person_id)).id);
  perform tests.bezahlen((tests.gebuehr(v, d.person_id)).id, 'erlass');

  perform tests.act_as(vs.auth_id);
  select * into v_r from public.veranstaltung_absagen(v);
  perform set_config('role', 'postgres', true);
  return next is(v_r.storniert, 1, 'Die offene wird storniert');
  return next is(v_r.verbleibend, 2, 'In der Bankdatei und bezahlt bleiben; erlassen zählt nicht');
  return next is(tests.gebuehren(v, a.person_id), 0, 'offen: storniert');
  return next is((select storno_grund from public.forderungen f where f.anmeldung_id = (select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id)), 'Veranstaltung abgesagt', 'Grund');
  return next is(tests.gebuehren(v, b.person_id), 1, 'Bankdatei: bleibt');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'storno_offen' and betrifft_id = b.person_id), 'mit storno_offen');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'veranstaltung_erstatten' and veranstaltung_id = v and empfaenger_id = v2.person_id), 1,
    'Für die bezahlte eine Nachricht an die Verwaltung');
  return next ok((select text from public.benachrichtigungen where art = 'veranstaltung_erstatten' and veranstaltung_id = v and empfaenger_id = v2.person_id)
                   ~ '1 bezahlte Gebühr über zusammen 10,00 € ist von Hand zu erstatten\.$', 'mit Zahl und Summe');

  -- Text an die Angemeldeten
  select text into v_text from public.benachrichtigungen where art = 'veranstaltung_abgesagt' and veranstaltung_id = v and empfaenger_id = a.person_id;
  return next ok(v_text ~ 'fällt aus\. Die Gebühr entfällt\.$', 'offen: „Die Gebühr entfällt.“');
  select text into v_text from public.benachrichtigungen where art = 'veranstaltung_abgesagt' and veranstaltung_id = v and empfaenger_id = b.person_id;
  return next ok(v_text ~ 'der Verein meldet sich wegen der Erstattung\.$', 'Bankdatei: Erstattung');
  select text into v_text from public.benachrichtigungen where art = 'veranstaltung_abgesagt' and veranstaltung_id = v and empfaenger_id = c.person_id;
  return next ok(v_text ~ 'der Verein meldet sich wegen der Erstattung\.$', 'bezahlt: Erstattung');
  select text into v_text from public.benachrichtigungen where art = 'veranstaltung_abgesagt' and veranstaltung_id = v and empfaenger_id = d.person_id;
  return next ok(v_text ~ 'fällt aus\.$', 'erlassen: kein Zusatz');
  return next is((select count(*)::integer from public.anmeldungen where veranstaltung_id = v and stand = 'angemeldet'), 4, 'Die Anmeldungen bleiben, wie sie sind');
end; $f$;

-- ---------------------------------------------------------------------------
-- 9. Gebühr und Schluss stehen fest
-- ---------------------------------------------------------------------------

create or replace function tests.test_gebuehr_steht_fest()
returns setof text language plpgsql as $f$
declare vs record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_schluss => now() + interval '1 day'); v_v public.veranstaltungen;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  select * into v_v from public.veranstaltungen where id = v;
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_gebuehr => 2000, p_beginn => v_v.beginn, p_schluss => v_v.anmeldeschluss), '22023',
    'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.', 'Die Gebühr steht fest');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_gebuehr => 1000, p_beginn => v_v.beginn, p_schluss => v_v.anmeldeschluss + interval '1 hour'), '22023',
    'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.', 'Der Schluss steht fest');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(v, p_gebuehr => 1000, p_beginn => v_v.beginn + interval '1 hour', p_schluss => v_v.anmeldeschluss),
    'Der Beginn lässt sich verschieben, solange der Schluss bleibt');
end; $f$;

/** Befund der Prüfung: Abmelden zwischen Schluss und Lauf, die Gebühr bleibt (Entscheidung 2). */
create or replace function tests.test_abmelden_zwischen_schluss_und_lauf()
returns setof text language plpgsql as $f$
declare a record; b record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_begl => true, p_schluss => now() + interval '1 day');
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  perform tests.anmelden(a.auth_id, v, 1);
  perform tests.anmelden(b.auth_id, v);
  perform tests.schluss_vorbei(v);
  perform tests.act_as(a.auth_id);
  perform public.veranstaltung_abmelden(v);
  perform set_config('role', 'postgres', true);
  return next is((tests.gebuehr(v, a.person_id)).betrag_cent, 2000, 'Die Gebühr des Abgemeldeten entsteht sofort');
  return next is(tests.gebuehren(v, b.person_id), 1, 'die der anderen auch');
  return next ok((select gebuehren_am is not null from public.veranstaltungen where id = v), 'Die Veranstaltung ist erfasst');
  perform tests.gebuehrenlauf();
  return next ok(tests.gebuehren(v, a.person_id) = 1 and tests.gebuehren(v, b.person_id) = 1, 'Der Lauf danach legt nichts doppelt an');
end; $f$;

/** Entscheidung von Lucas zu PR 226, Punkt 5: bezahlt bleibt, nur der Unterschied. */
create or replace function tests.test_gebuehr_bezahlt_nur_differenz()
returns setof text language plpgsql as $f$
declare a record; vs record; v2 record; v uuid := tests.veranstaltung(p_gebuehr => 1000, p_begl => true, p_schluss => now() + interval '1 day');
        v_an uuid; v_f1 uuid; v_n uuid;
begin
  select * into a from tests.person() limit 1;
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  select * into v2 from tests.person('Adam', 'app_admin') limit 1;
  perform tests.anmelden(a.auth_id, v);
  v_an := (select id from public.anmeldungen where veranstaltung_id = v and person_id = a.person_id);
  perform tests.schluss_vorbei(v);
  perform tests.gebuehrenlauf();
  v_f1 := (tests.gebuehr(v, a.person_id)).id;
  perform tests.bezahlen(v_f1);

  -- Mehr: Nachtrag über den Mehrbetrag.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen(v_an, 2);
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is null from public.forderungen where id = v_f1), 'Die bezahlte Gebühr bleibt stehen');
  select id into v_n from public.forderungen where anmeldung_id = v_an and storniert_am is null and id <> v_f1;
  return next ok((select betrag_cent = 2000 and bezeichnung like '% (Nachtrag, 2 Personen)' from public.forderungen where id = v_n),
    'Ein Nachtrag über 20 Euro (zwei Begleitpersonen)');

  -- Ein zweiter Abgleich mit demselben Soll legt nichts an.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen(v_an, 2, 'Bringt Salat');
  perform set_config('role', 'postgres', true);
  return next is(tests.gebuehren(v, a.person_id), 2, 'Gleiches Soll: nichts Neues');

  -- Weniger, der Nachtrag ist offen: er wird ersetzt.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen(v_an, 1);
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is not null from public.forderungen where id = v_n), 'Der offene Nachtrag wird storniert');
  return next is((select array_agg(betrag_cent order by betrag_cent) from public.forderungen where anmeldung_id = v_an and storniert_am is null),
    array[1000, 1000], 'und durch einen über den neuen Unterschied ersetzt');
  perform tests.bezahlen(f.id) from public.forderungen f where f.anmeldung_id = v_an and f.storniert_am is null and f.id <> v_f1;

  -- Weniger als bezahlt: keine neue Forderung, Erstatten mit dem Unterschied.
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_setzen(v_an, 0);
  perform set_config('role', 'postgres', true);
  return next is(tests.gebuehren(v, a.person_id), 2, 'Weniger als bezahlt: keine neue Forderung');
  return next ok((select text from public.benachrichtigungen where art = 'veranstaltung_erstatten' and veranstaltung_id = v
                    and empfaenger_id = v2.person_id and betrifft_id = a.person_id) like '%Bitte 10,00 € von Hand erstatten.',
    'Die Verwaltung erstattet den Unterschied');

  -- Ganz abgemeldet: der volle bezahlte Betrag.
  update public.benachrichtigungen set gelesen_am = now() where art = 'veranstaltung_erstatten' and veranstaltung_id = v;
  perform tests.act_as(vs.auth_id);
  perform public.anmeldung_abmelden(v_an);
  perform set_config('role', 'postgres', true);
  return next ok((select text from public.benachrichtigungen where art = 'veranstaltung_erstatten' and veranstaltung_id = v
                    and empfaenger_id = v2.person_id and betrifft_id = a.person_id and gelesen_am is null) like '%Bitte 20,00 € von Hand erstatten.',
    'Abgemeldet: der volle bezahlte Betrag');
end; $f$;

/** Entscheidung von Lucas zu PR 226, Punkt 6: kostenlose Veranstaltungen. */
create or replace function tests.test_gebuehr_steht_fest_ohne_gebuehr()
returns setof text language plpgsql as $f$
declare vs record; v uuid := tests.veranstaltung(p_schluss => now() + interval '1 day');
        w uuid := tests.veranstaltung(p_gebuehr => 1000, p_schluss => now() + interval '1 day'); v_v public.veranstaltungen; v_w public.veranstaltungen;
begin
  select * into vs from tests.person('Vera', 'vorstand') limit 1;
  perform tests.schluss_vorbei(v);
  perform tests.schluss_vorbei(w);
  select * into v_v from public.veranstaltungen where id = v;
  select * into v_w from public.veranstaltungen where id = w;
  -- Ohne Gebühr: keine Gebühr nachträglich, der Schluss bleibt änderbar.
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(v, p_gebuehr => 500, p_beginn => v_v.beginn, p_schluss => v_v.anmeldeschluss), '22023',
    'Der Anmeldeschluss ist vorbei. Die Gebühr steht fest.', 'Ohne Gebühr: keine Gebühr nachträglich');
  return next tests.als_lebt(vs.auth_id, tests.speichern_sql(v, p_beginn => v_v.beginn, p_schluss => now() + interval '2 days'),
    'Ohne Gebühr: der Schluss lässt sich verlängern');
  return next ok((select anmeldeschluss > now() from public.veranstaltungen where id = v), 'verlängert');
  -- Mit Gebühr: fest, auch wenn der Lauf noch aussteht.
  return next ok(v_w.gebuehren_am is null, 'Der Lauf steht noch aus');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(w, p_gebuehr => 2000, p_beginn => v_w.beginn, p_schluss => v_w.anmeldeschluss), '22023',
    'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.', 'Mit Gebühr: Gebühr fest vor dem Lauf');
  return next tests.als_wirft(vs.auth_id, tests.speichern_sql(w, p_gebuehr => 1000, p_beginn => v_w.beginn, p_schluss => now() + interval '2 days'), '22023',
    'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.', 'Mit Gebühr: Schluss fest vor dem Lauf');
  perform tests.gebuehrenlauf();
  return next ok((select gebuehren_am is null from public.veranstaltungen where id = v), 'Ohne Gebühr bleibt gebuehren_am leer');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Veranstaltungsgebühr sind eingespielt');
select * from extensions.finish();
