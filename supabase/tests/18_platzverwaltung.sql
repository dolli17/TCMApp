-- ===========================================================================
-- Platzverwaltung und Austritt (Spezifikation Paket 5, Abschnitte 5 und 6)
--
-- Pflichtpunkte aus Abschnitt 8:
--    7  (Teil) stillgelegter Platz: nicht sperren, keine Serie:
--       test_stillgelegt_nicht_sperren_keine_serie
--   10  (Teil) sperrung_aufheben weist Buchung und Serientermin ab:
--       test_sperrung_aufheben
--   13  jede RPC aus Abschnitt 5 weist ein Mitglied mit dem einen Text ab:
--       test_platzverwaltung_rechte (die Stammdaten in 15_plaetze.sql)
--   14  Verdrängen: derselbe Text bei Sperrung und Serie, die Suche endet,
--       die Gastgebühr ist storniert: test_verdraengen_gleich_bei_sperrung_und_serie
--   15  serie_beenden mit einem Tag in der Vergangenheit: test_serie_beenden
--   17  (Teil) Verdrängen vor Spielbeginn storniert die Gastgebühr, danach
--       bleibt sie: test_verdraengen_gleich_bei_sperrung_und_serie,
--       test_verdraengen_nach_spielbeginn
--   19  (Teil) Umsetzen ändert Bezeichnung und faellig_ab:
--       test_umsetzen_benachrichtigt_und_gastgebuehr
--   21  Austritt: test_austritt
--
-- Übernommen aus alt/07_platzverwaltung.sql (Platzpflege und Arten stehen in
-- 15), alt/08_serien_aendern.sql, alt/20_platzwart.sql, alt/21_umsetzen.sql
-- (ohne Mail und Push, Paket 8), alt/30_sperrungen.sql, alt/19_doppelbelegung.sql
-- (Verschieben) und alt/38_verwaltungsprotokoll.sql (Sperrung, Serie).
-- ===========================================================================

/** Der Wochentag eines Tages ab heute, wie serien.wochentag ihn zählt. */
create or replace function tests.wochentag(p_tage integer)
returns integer
language sql stable as $f$
  select extract(dow from private.heute() + p_tage)::integer;
$f$;

-- ---------------------------------------------------------------------------
-- Rechte (Pflichtpunkt 13, alt/20_platzwart.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_platzverwaltung_rechte()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_id uuid; v_sperre uuid; v_serie uuid; v_termin uuid;
        v_heute date := private.heute(); s1 timestamptz := tests.slot(3, 10); v_aufruf text;
        v_wt integer := tests.wochentag(2); v_neu record; v_serie_pw uuid;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_platz, s1, a.person_id, 'einzel', array[(select person_id from tests.person() limit 1)]);
  v_sperre := tests.sperrung(v_platz, tests.slot(3, 14), tests.slot(3, 16));
  insert into public.serien (platz_id, belegungsart_id, wochentag, beginn, ende, gueltig_ab, gueltig_bis, titel)
  values (v_platz, tests.art('training'), v_wt, '18:00', '20:00', v_heute, v_heute + 20, 'Training')
  returning id into v_serie;
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_platz, tstzrange(tests.slot(2, 18), tests.slot(2, 20), '[)'), 'sperrung', tests.art('training'), v_serie, 'Training')
  returning id into v_termin;

  perform tests.act_as(a.auth_id);
  foreach v_aufruf in array array[
    format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_platz, s1 + interval '1 hour'),
    format('select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, ''platzpflege'')', v_platz, s1, s1 + interval '1 hour'),
    format('select * from public.sperrung_aendern(%L, array[%L]::uuid[], %L, %L, ''platzpflege'')', v_sperre, v_platz, s1, s1 + interval '1 hour'),
    format('select public.sperrung_aufheben(%L)', v_sperre),
    format('select * from public.serie_vorschau(%L, 1, ''10:00'', ''11:00'', %L, %L)', v_platz, v_heute, v_heute + 7),
    format('select * from public.serie_anlegen(%L, ''training'', 1, ''10:00'', ''11:00'', %L, %L, ''T'')', v_platz, v_heute, v_heute + 7),
    format('select * from public.serie_aendern(%L, ''10:00'', ''11:00'', ''T'')', v_serie),
    format('select public.serie_beenden(%L)', v_serie),
    format('select public.serientermin_absagen(%L)', v_termin),
    'select * from public.serien_uebersicht()',
    'select * from public.plaetze_uebersicht()'] loop
    return next throws_ok(v_aufruf, '42501', 'Das ist Platzwart, Vorstand und App Admins vorbehalten.', 'Ein Mitglied nicht: ' || v_aufruf);
  end loop;
  perform set_config('role', 'postgres', true);

  -- Der Platzwart darf alles aus Abschnitt 5.
  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.serie_vorschau(v_platz, v_wt, '10:00', '11:00', v_heute, v_heute + 13)), 2,
    'Der Platzwart sieht die Vorschau einer Serie');
  select * into v_neu from public.serie_anlegen(v_platz, 'training', v_wt, '10:00', '11:00', v_heute, v_heute + 13, 'Jugend');
  v_serie_pw := v_neu.serie_id;
  return next is(v_neu.angelegt, 2, 'und legt eine Serie an');
  return next ok(exists (select 1 from public.serien_uebersicht() s where s.id = v_serie_pw), 'sieht die Serienübersicht');
  return next ok(exists (select 1 from public.plaetze_uebersicht() p where p.id = v_platz), 'und die Platzübersicht');
  return next lives_ok(format('select * from public.serie_aendern(%L, ''11:00'', ''12:00'', ''Jugend neu'')', v_serie_pw), 'ändert die Serie');
  return next lives_ok(format('select public.serientermin_absagen(%L)', v_termin), 'sagt einen Termin ab');
  return next lives_ok(format('select public.serie_beenden(%L)', v_serie_pw), 'beendet die Serie');
  return next is((select s.kuenftige from public.serien_uebersicht() s where s.id = v_serie_pw), 0, 'Danach steht kein Termin mehr aus');
  return next lives_ok(format('select public.sperrung_aufheben(%L)', v_sperre), 'hebt eine Sperrung auf');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.1 Sperrungen (alt/07, alt/20, alt/30)
-- ---------------------------------------------------------------------------

create or replace function tests.test_sperrung_anlegen_und_verdraengen()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid; v_r record;
        s1 timestamptz := tests.slot(2, 10); v_text text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_p1, s1, a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select * from public.sperrung_anlegen(array[%L, %L]::uuid[], %L, %L, ''platzpflege'', ''Regen'')',
                               v_p1, v_p2, s1 - interval '1 hour', s1 + interval '2 hours'),
    '23P01', '1 Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.', 'Ohne Bestätigung wird nicht verdrängt');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is null from public.belegungen where id = v_id), 'Die Buchung steht danach unverändert da');

  perform tests.act_as(pw.auth_id);
  select * into v_r from public.sperrung_anlegen(array[v_p1, v_p2, v_p1], s1 - interval '1 hour', s1 + interval '2 hours',
                                                 'platzpflege', '  Regen ', true);
  perform set_config('role', 'postgres', true);
  return next is(row(v_r.angelegt, v_r.verdraengt)::text, '(2,1)', 'Eine Sperrung je Platz, doppelte zählen einmal; eine Buchung verdrängt');
  return next is((select row(storno_grund, storniert_von = pw.person_id)::text from public.belegungen where id = v_id),
    '("Verdrängt: Regen",t)', 'Die Buchung ist storniert, mit dem Grund');
  select text into v_text from public.benachrichtigungen where empfaenger_id = a.person_id and belegung_id = v_id;
  return next is(v_text, format('Die Buchung am %s fällt aus: Regen.', private.belegung_text(v_id)), 'Der Bucher erfährt es');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and art = 'buchung_verdraengt'), 2,
    'Bucher und Mitspieler werden benachrichtigt, je einmal');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and art = 'buchung_storniert'), 0,
    'keine zusätzliche Storno-Nachricht');
  return next is((select array_agg(distinct titel) from public.belegungen where sorte = 'sperrung' and platz_id in (v_p1, v_p2)),
    array['Regen'], 'Der Titel ohne Leerzeichen');
end; $f$;

/** alt/30: Sperren geht ohne Grund; dann nennt das Verdrängen die Art. */
create or replace function tests.test_sperrung_ohne_grund()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid;
        s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_p2, s1, a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, ''platzpflege'', '''')', v_p1, s1, s1 + interval '1 hour'),
    'Sperren geht ohne Grund (leerer Text)');
  return next lives_ok(format('select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, ''platzpflege'')', v_p1, s1 + interval '1 hour', s1 + interval '2 hours'),
    'und mit null');
  perform public.sperrung_anlegen(array[v_p2], s1, s1 + interval '1 hour', 'platzpflege', null, true);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.belegungen where platz_id = v_p1 and sorte = 'sperrung' and titel is null), 2,
    'Ohne Grund steht kein Titel an der Sperrung');
  return next is((select storno_grund from public.belegungen where id = v_id), 'Verdrängt: Platzpflege', 'Ohne Grund nennt der Storno die Art');
  return next is((select text from public.benachrichtigungen where empfaenger_id = a.person_id and belegung_id = v_id),
    format('Die Buchung am %s fällt aus: Platzpflege.', private.belegung_text(v_id)), 'und die Nachricht auch');
end; $f$;

/** Pflichtpunkte 14 und 17 (Teil): derselbe Text bei Sperrung und Serie. */
create or replace function tests.test_verdraengen_gleich_bei_sperrung_und_serie()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_sp uuid; v_se uuid;
        s1 timestamptz := tests.slot(2, 10); v_heute date := private.heute(); v_wt integer := tests.wochentag(2);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(a.auth_id);
  v_sp := public.buchung_anlegen(v_p1, s1, 'doppel', array[b.person_id], array['Gast'], true);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  v_se := public.buchung_anlegen(v_p2, s1 + interval '2 hours', 'doppel', array[a.person_id], array['Gast'], true);
  perform set_config('role', 'postgres', true);
  return next is(tests.gastgebuehren(v_sp) + tests.gastgebuehren(v_se), 2, 'Vorher sind die Gastgebühren offen');

  perform tests.act_as(pw.auth_id);
  perform public.sperrung_anlegen(array[v_p1], s1, s1 + interval '1 hour', 'platzpflege', 'Walzen', true);
  return next is((select x.verdraengt from public.serie_anlegen(v_p2, 'training', v_wt, '12:00', '13:00', v_heute, v_heute + 6,
                                                                'Training', true) x), 1, 'Die Serie verdrängt die Buchung');
  perform set_config('role', 'postgres', true);

  return next is((select text from public.benachrichtigungen where empfaenger_id = b.person_id and belegung_id = v_sp and art = 'buchung_verdraengt'),
    format('Die Buchung am %s fällt aus: Walzen.', private.belegung_text(v_sp)), 'Sperrung: „fällt aus: <Grund>“');
  return next is((select text from public.benachrichtigungen where empfaenger_id = a.person_id and belegung_id = v_se and art = 'buchung_verdraengt'),
    format('Die Buchung am %s fällt aus: Training.', private.belegung_text(v_se)), 'Serie: derselbe Wortlaut');
  return next is((select array_agg(storno_grund order by storno_grund) from public.belegungen where id in (v_sp, v_se)),
    array['Verdrängt: Training', 'Verdrängt: Walzen'], 'Storno-Grund „Verdrängt: <Grund>“');
  return next is((select bool_or(sucht_mitspieler) from public.belegungen where id in (v_sp, v_se)), false, 'Die Suche endet');
  return next is(tests.gastgebuehren(v_sp) + tests.gastgebuehren(v_se), 0, 'Die Gastgebühren sind storniert');
end; $f$;

/** Pflichtpunkt 17 (Teil): Verdrängen nach Spielbeginn lässt die Gebühr stehen. */
create or replace function tests.test_verdraengen_nach_spielbeginn()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_id uuid; v_beginn timestamptz := date_trunc('minute', now()) - interval '10 minutes';
        s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_platz, s1, 'einzel', '{}'::uuid[], array['Gast']);
  perform set_config('role', 'postgres', true);
  update public.belegungen set zeit = tstzrange(v_beginn, v_beginn + interval '1 hour', '[)') where id = v_id;

  perform tests.act_as(pw.auth_id);
  perform public.sperrung_anlegen(array[v_platz], now(), now() + interval '2 hours', 'platzpflege', 'Gewitter', true);
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is not null from public.belegungen where id = v_id), 'Die laufende Buchung ist verdrängt');
  return next is(tests.gastgebuehren(v_id), 1, 'die Gastgebühr bleibt stehen');
end; $f$;

create or replace function tests.test_sperrung_aendern()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz();
        v_sp uuid; v_eigen uuid; v_id uuid; v_r record; s1 timestamptz := tests.slot(3, 10);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_sp := tests.sperrung(v_p1, s1, s1 + interval '1 hour');
  v_eigen := tests.sperrung(v_p3, s1, s1 + interval '1 hour');
  v_id := tests.buchung(v_p3, s1 + interval '3 hours', a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  select * into v_r from public.sperrung_aendern(v_sp, array[v_p2, v_p3], s1 + interval '1 hour', s1 + interval '2 hours',
                                                 'verbandsspiel', '  Heimspiel ');
  perform set_config('role', 'postgres', true);
  return next is(row(v_r.angelegt, v_r.verdraengt)::text, '(1,0)', 'Für den zweiten Platz entsteht eine weitere Sperrung, nichts verdrängt');
  return next is((select row(platz_id = v_p2, lower(zeit) = s1 + interval '1 hour', titel, belegungsart_id = tests.art('verbandsspiel'))::text
                    from public.belegungen where id = v_sp),
    '(t,t,Heimspiel,t)', 'Die Sperrung wandert auf den ersten gewählten Platz, mit neuer Zeit, Art und Titel');
  return next is((select count(*)::integer from public.belegungen where platz_id = v_p1 and storniert_am is null), 0, 'Der alte Platz ist frei');

  perform tests.act_as(pw.auth_id);
  perform public.sperrung_aendern(v_eigen, array[v_p1, v_p3], s1, s1 + interval '1 hour', 'platzpflege', null);
  return next is((select platz_id from public.belegungen where id = v_eigen), v_p3, 'Liegt der eigene Platz in der Auswahl, bleibt die Sperrung dort');
  return next is((select titel from public.belegungen where id = v_eigen), null, 'Den Grund entfernen geht');
  return next lives_ok(format('select * from public.sperrung_aendern(%L, array[%L]::uuid[], %L, %L, ''platzpflege'')',
                              v_eigen, v_p3, s1 - interval '30 minutes', s1 + interval '30 minutes'),
    'Die Sperrung überschneidet sich nicht mit sich selbst');
  return next throws_ok(format('select * from public.sperrung_aendern(%L, array[%L]::uuid[], %L, %L, ''platzpflege'', ''Regen'')',
                               v_eigen, v_p3, s1, s1 + interval '4 hours'),
    '23P01', '2 Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.', 'Ohne Bestätigung wird nicht verdrängt (die Buchung und die zweite Sperrung)');
  return next is((select x.verdraengt from public.sperrung_aendern(v_eigen, array[v_p3], s1, s1 + interval '4 hours',
                                                                   'platzpflege', 'Regen', true) x), 2, 'Mit Bestätigung schon');
  perform set_config('role', 'postgres', true);
  return next is((select storno_grund from public.belegungen where id = v_id), 'Verdrängt: Regen', 'mit dem Grund der Sperrung');
end; $f$;

create or replace function tests.test_sperrung_aendern_nur_sperrungen()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_id uuid; v_sp uuid; v_weg uuid; v_termin uuid; v_serie uuid;
        s1 timestamptz := tests.slot(3, 10); v_heute date := private.heute(); v_sql text;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_platz, s1, a.person_id, 'einzel', '{}', array['Gast']);
  v_sp := tests.sperrung(v_platz, s1 + interval '2 hours', s1 + interval '3 hours');
  v_weg := tests.sperrung(v_platz, s1 + interval '4 hours', s1 + interval '5 hours');
  update public.belegungen set storniert_am = now() where id = v_weg;
  insert into public.serien (platz_id, belegungsart_id, wochentag, beginn, ende, gueltig_ab, gueltig_bis, titel)
  values (v_platz, tests.art('training'), 1, '18:00', '20:00', v_heute, v_heute + 7, 'Training') returning id into v_serie;
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_platz, tstzrange(s1 + interval '7 hours', s1 + interval '8 hours', '[)'), 'sperrung', tests.art('training'), v_serie, 'Training')
  returning id into v_termin;
  v_sql := 'select * from public.sperrung_aendern(%L, array[%L]::uuid[], %L, %L, %L)';

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format(v_sql, v_id, v_platz, s1, s1 + interval '1 hour', 'platzpflege'), '22023', 'Das ist keine Sperrung.', 'Eine Buchung ist keine Sperrung');
  return next throws_ok(format(v_sql, v_termin, v_platz, s1, s1 + interval '1 hour', 'platzpflege'), '22023', 'Serientermine änderst du über die Serie.', 'Serientermine über die Serie');
  return next throws_ok(format(v_sql, v_weg, v_platz, s1, s1 + interval '1 hour', 'platzpflege'), '22023', 'Diese Sperrung ist schon aufgehoben.', 'Eine aufgehobene nicht');
  return next throws_ok(format(v_sql, v_sp, v_platz, s1, s1 + interval '1 hour', 'einzel'), '22023', '"Einzel" ist keine Art für Sperrungen.', 'Die Art muss eine für Sperrungen sein');
  return next throws_ok(format(v_sql, v_sp, v_platz, s1, s1, 'platzpflege'), '22023', 'Das Ende muss nach dem Beginn liegen.', 'Das Ende nach dem Beginn');
  return next throws_ok(format('select * from public.sperrung_aendern(%L, ''{}''::uuid[], %L, %L, ''platzpflege'')', v_sp, s1, s1 + interval '1 hour'),
    '22023', 'Bitte mindestens einen Platz auswählen.', 'Mindestens ein Platz');
  return next throws_ok(format(v_sql, gen_random_uuid(), v_platz, s1, s1 + interval '1 hour', 'platzpflege'), 'P0002', 'Diese Sperrung gibt es nicht.', 'Eine unbekannte nicht');
  perform set_config('role', 'postgres', true);
  return next is((select row(sorte, storniert_am is null)::text from public.belegungen where id = v_id), '(buchung,t)', 'Die Buchung bleibt unberührt');
end; $f$;

/** Pflichtpunkt 10 (Teil). */
create or replace function tests.test_sperrung_aufheben()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_id uuid; v_sp uuid; v_termin uuid; v_serie uuid;
        s1 timestamptz := tests.slot(3, 10); v_heute date := private.heute();
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_platz, s1, a.person_id, 'einzel', '{}', array['Gast']);
  v_sp := tests.sperrung(v_platz, s1 + interval '2 hours', s1 + interval '3 hours');
  insert into public.serien (platz_id, belegungsart_id, wochentag, beginn, ende, gueltig_ab, gueltig_bis, titel)
  values (v_platz, tests.art('training'), 1, '18:00', '20:00', v_heute, v_heute + 7, 'Training') returning id into v_serie;
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_platz, tstzrange(s1 + interval '7 hours', s1 + interval '8 hours', '[)'), 'sperrung', tests.art('training'), v_serie, 'Training')
  returning id into v_termin;

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select public.sperrung_aufheben(%L)', v_id), '22023', 'Das ist keine Sperrung.', 'sperrung_aufheben weist eine Buchung ab');
  return next throws_ok(format('select public.sperrung_aufheben(%L)', v_termin), '22023', 'Einen Serientermin sagst du über die Serie ab.',
    'und einen Serientermin');
  return next lives_ok(format('select public.sperrung_aufheben(%L, ''Doch trocken'')', v_sp), 'Eine Sperrung hebt sie auf');
  return next lives_ok(format('select public.sperrung_aufheben(%L)', v_sp), 'ein zweites Mal tut nichts');
  perform set_config('role', 'postgres', true);
  return next is((select row(storniert_am is not null, storno_grund)::text from public.belegungen where id = v_sp), '(t,"Doch trocken")',
    'Die Sperrung ist aufgehoben');
  return next ok((select storniert_am is null from public.belegungen where id = v_id), 'Die Buchung bleibt');
  return next ok((select storniert_am is null from public.belegungen where id = v_termin), 'der Serientermin auch');
end; $f$;

/** Pflichtpunkt 7 (Teil). */
create or replace function tests.test_stillgelegt_nicht_sperren_keine_serie()
returns setof text language plpgsql as $f$
declare pw record; v_still uuid := tests.platz(false); v_aktiv uuid := tests.platz(); s1 timestamptz := tests.slot(3, 10);
        v_heute date := private.heute();
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select * from public.sperrung_anlegen(array[%L, %L]::uuid[], %L, %L, ''platzpflege'')', v_aktiv, v_still, s1, s1 + interval '1 hour'),
    '23514', 'Dieser Platz ist stillgelegt.', 'Ein stillgelegter Platz lässt sich nicht sperren');
  return next throws_ok(format('select * from public.serie_anlegen(%L, ''training'', 1, ''10:00'', ''11:00'', %L, %L, ''T'')', v_still, v_heute, v_heute + 7),
    '23514', 'Dieser Platz ist stillgelegt.', 'und bekommt keine Serie');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.belegungen where platz_id in (v_still, v_aktiv)), 0, 'Es entsteht nichts');
end; $f$;

-- ---------------------------------------------------------------------------
-- 5.2 Serien (alt/07, alt/08, alt/20)
-- ---------------------------------------------------------------------------

create or replace function tests.test_serie_anlegen_pruefungen()
returns setof text language plpgsql as $f$
declare pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2); v_r record;
        v_sql text := 'select * from public.serie_anlegen(%L, %L, %s, %L, %L, %L, %L, %L)';
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format(v_sql, v_platz, 'training', 1, '10:00', '11:00', v_heute, v_heute + 7, ' '),
    '22023', 'Bitte einen Titel angeben.', 'Ein Titel ist Pflicht');
  return next throws_ok(format(v_sql, v_platz, 'training', 7, '10:00', '11:00', v_heute, v_heute + 7, 'T'),
    '22023', 'Der Wochentag liegt zwischen 0 (Sonntag) und 6 (Samstag).', 'Der Wochentag liegt zwischen 0 und 6');
  return next throws_ok(format(v_sql, v_platz, 'training', 1, '10:00', '11:00', v_heute, v_heute - 1, 'T'),
    '22023', 'Das Ende darf nicht vor dem Beginn der Serie liegen.', 'gueltig_bis nicht vor gueltig_ab');
  return next throws_ok(format(v_sql, v_platz, 'training', 1, '11:00', '10:00', v_heute, v_heute + 7, 'T'),
    '22023', 'Die Endzeit muss nach der Startzeit liegen.', 'Endzeit nach Startzeit');
  return next throws_ok(format(v_sql, v_platz, 'einzel', 1, '10:00', '11:00', v_heute, v_heute + 7, 'T'),
    '22023', '"Einzel" ist keine Art für Sperrungen.', 'Eine Art für Sperrungen');
  return next throws_ok(format(v_sql, v_platz, 'quatsch', 1, '10:00', '11:00', v_heute, v_heute + 7, 'T'),
    '22023', 'Die Buchungsart "quatsch" gibt es nicht.', 'Eine unbekannte Art wird abgewiesen, mit Punkt');
  select * into v_r from public.serie_anlegen(v_platz, 'training', v_wt, '10:00', '11:00', v_heute - 30, v_heute + 13, 'Training');
  perform set_config('role', 'postgres', true);
  return next is(v_r.angelegt, 2, 'gueltig_ab darf zurückliegen, Termine entstehen erst ab heute');
  return next is((select gueltig_ab from public.serien where id = v_r.serie_id), v_heute - 30, 'gueltig_ab bleibt wie gewählt');
  return next is((select min(lower(zeit)) from public.belegungen where serie_id = v_r.serie_id), tests.slot(2, 10), 'Der erste Termin liegt nach heute');
end; $f$;

/** Pflichtpunkt 15 und alt/07. */
create or replace function tests.test_serie_beenden()
returns setof text language plpgsql as $f$
declare pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2); v_r record;
        v_alt uuid; v_anzahl integer;
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_platz, 'training', v_wt, '10:00', '11:00', v_heute - 14, v_heute + 13, 'Training');
  perform set_config('role', 'postgres', true);
  -- Ein vergangener Termin, wie ihn die Serie vor zwei Wochen gelegt hätte.
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_platz, tstzrange(tests.slot(-5, 10), tests.slot(-5, 11), '[)'), 'sperrung', tests.art('training'), v_r.serie_id, 'Training')
  returning id into v_alt;

  perform tests.act_as(pw.auth_id);
  v_anzahl := public.serie_beenden(v_r.serie_id, v_heute - 10);
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 2, 'Ein Tag vor heute gilt als heute: genau die künftigen Termine werden abgesagt');
  return next is((select storno_grund from public.belegungen where serie_id = v_r.serie_id and storniert_am is not null limit 1),
    'Serie beendet', 'mit Grund');
  return next ok((select storniert_am is null from public.belegungen where id = v_alt), 'Der vergangene bleibt als Geschichte stehen');
  return next is((select gueltig_bis from public.serien where id = v_r.serie_id), v_heute - 1, 'gueltig_bis endet gestern');
end; $f$;

create or replace function tests.test_serientermin_absagen()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2); v_r record;
        v_termin uuid; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_platz, tests.slot(3, 10), a.person_id, 'einzel', '{}', array['Gast']);
  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_platz, 'training', v_wt, '15:00', '16:00', v_heute, v_heute + 6, 'Training');
  perform set_config('role', 'postgres', true);
  select id into v_termin from public.belegungen where serie_id = v_r.serie_id;

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.serientermin_absagen(%L)', v_termin), 'Ein einzelner Serientermin lässt sich absagen');
  return next throws_ok(format('select public.serientermin_absagen(%L)', v_id), '22023', 'Dieser Termin gehört zu keiner Serie.',
    'Eine Buchung gehört nicht hierher');
  perform set_config('role', 'postgres', true);
  return next is((select storno_grund from public.belegungen where id = v_termin), 'Fällt aus', 'Der Termin ist abgesagt, ohne Grund „Fällt aus“');
end; $f$;

/** alt/08_serien_aendern.sql. */
create or replace function tests.test_serie_aendern()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2);
        v_r record; v_a record; v_alt uuid; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_platz, 'training', v_wt, '15:00', '16:00', v_heute - 14, v_heute + 6, 'Training');
  perform set_config('role', 'postgres', true);
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_platz, tstzrange(tests.slot(-5, 15), tests.slot(-5, 16), '[)'), 'sperrung', tests.art('training'), v_r.serie_id, 'Training')
  returning id into v_alt;

  -- Über die eigene alte Lage hinweg braucht es keine Bestätigung.
  perform tests.act_as(pw.auth_id);
  select * into v_a from public.serie_aendern(v_r.serie_id, '15:30', '16:30', ' Training neu ');
  perform set_config('role', 'postgres', true);
  return next is(row(v_a.angelegt, v_a.abgesagt, v_a.verdraengt)::text, '(1,1,0)', 'Ein künftiger Termin abgesagt, einer neu, nichts verdrängt');
  return next ok((select storniert_am is null from public.belegungen where id = v_alt), 'Der vergangene Termin bleibt stehen');
  return next is((select row(beginn, titel)::text from public.serien where id = v_r.serie_id), '(15:30:00,"Training neu")',
    'Die Serie trägt die neue Zeit und den neuen Titel');

  v_id := tests.buchung(v_platz, tests.slot(2, 17), a.person_id, 'einzel', array[b.person_id]);
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select * from public.serie_aendern(%L, ''17:00'', ''18:00'', ''Training'')', v_r.serie_id),
    '23P01', '1 Termine kollidieren mit bestehenden Buchungen. Vorschau ansehen und Verdrängen bestätigen.',
    'Ohne Bestätigung wird eine fremde Buchung nicht verdrängt');
  return next lives_ok(format('select * from public.serie_aendern(%L, ''17:00'', ''18:00'', ''Training'', null, true)', v_r.serie_id),
    'mit Bestätigung schon');
  return next throws_ok(format('select * from public.serie_aendern(%L, ''18:00'', ''17:00'', ''Training'')', v_r.serie_id),
    '22023', 'Die Endzeit muss nach der Startzeit liegen.', 'Endzeit vor Startzeit wird abgewiesen');
  return next throws_ok(format('select * from public.serie_aendern(%L, ''17:00'', ''18:00'', '' '')', v_r.serie_id),
    '22023', 'Bitte einen Titel angeben.', 'ein leerer Titel ebenso');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and art = 'buchung_verdraengt'), 2,
    'Bucher und Mitspieler werden benachrichtigt');
end; $f$;

/** alt/08: der Tagesplan nennt die Serie; die Vorschau zeigt, was im Weg liegt. */
create or replace function tests.test_serie_im_tagesplan_und_vorschau()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2);
        v_r record; v_id uuid; n_a text; v_v record;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  n_a := tests.name(a.person_id);
  v_id := tests.buchung(v_platz, tests.slot(9, 10), a.person_id, 'einzel', '{}', array['Gast']);
  perform tests.act_as(pw.auth_id);
  select * into v_v from public.serie_vorschau(v_platz, v_wt, '10:00', '11:00', v_heute, v_heute + 13) x where x.belegung_id is not null;
  select * into v_r from public.serie_anlegen(v_platz, 'training', v_wt, '15:00', '16:00', v_heute, v_heute + 6, 'Training');
  perform set_config('role', 'postgres', true);
  return next is(row(v_v.belegt_von, v_v.sorte)::text, row(n_a, 'buchung')::text, 'Die Vorschau nennt, wer im Weg liegt');

  perform tests.act_as(a.auth_id);
  return next is((select t.serie_id from public.tagesplan(v_heute + 2) t where t.platz_id = v_platz), v_r.serie_id,
    'Ein Serientermin nennt seine Serie');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Protokoll (alt/38_verwaltungsprotokoll.sql, Spezifikation 5.2.4). */
create or replace function tests.test_protokoll_sperrung_und_serie()
returns setof text language plpgsql as $f$
declare pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2);
        s1 timestamptz := tests.slot(4, 8); v_r record; v_e record;
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  perform public.sperrung_anlegen(array[v_p1, v_p2], s1, s1 + interval '2 hours', 'platzpflege', 'Walzen');
  perform set_config('role', 'postgres', true);
  select * into v_e from public.protokoll where tabelle = 'belegungen' and ereignis = 'sperrung_anlegen' and kennung ->> 'titel' = 'Walzen';
  return next is(row((v_e.kennung ->> 'anzahl')::integer, v_e.gehandelt_von = pw.person_id)::text, '(2,t)',
    'Sperrungen stehen im Protokoll, gesammelt mit Anzahl');

  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_p1, 'training', v_wt, '07:00', '08:00', v_heute, v_heute + 20, 'Protokolltraining');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.protokoll where tabelle = 'serien' and zeile_id = v_r.serie_id), 1,
    'Die Serie selbst steht einzeln im Protokoll');
  return next is((select (kennung ->> 'anzahl')::integer from public.protokoll
                   where tabelle = 'belegungen' and ereignis = 'serie_anlegen' and kennung ->> 'titel' = 'Protokolltraining'),
    v_r.angelegt, 'ihre Termine in einem Sammeleintrag mit Anzahl');
  return next is((select count(*)::integer from public.protokoll p join public.belegungen b on b.id = p.zeile_id where b.serie_id = v_r.serie_id), 0,
    'und nicht einzeln');
end; $f$;

-- ---------------------------------------------------------------------------
-- buchung_umsetzen (alt/21_umsetzen.sql, alt/19_doppelbelegung.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_umsetzen_platz_und_zeit()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid;
        s1 timestamptz := tests.slot(2, 10); s_weit timestamptz := tests.slot(10, 14);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_p1, s1, a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, s1), 'Der Platzwart setzt auf einen anderen Platz');
  return next lives_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, s1 + interval '30 minutes'),
    'Eine halbe Stunde nach hinten überschneidet sich nur mit der eigenen alten Lage');
  return next lives_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, s_weit), 'Der Vorlauf gilt beim Umsetzen nicht');
  perform set_config('role', 'postgres', true);
  return next is((select row(platz_id = v_p2, zeit = tstzrange(s_weit, s_weit + interval '1 hour', '[)'))::text from public.belegungen where id = v_id),
    '(t,t)', 'Platz und Zeit sind neu, die Dauer bleibt');

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p1, s1), '42501', null, 'Auch der Bucher setzt nicht um');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_umsetzen_laufende_buchung()
returns setof text language plpgsql as $f$
declare a record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid;
        v_beginn timestamptz := date_trunc('minute', now()) - interval '10 minutes'; s1 timestamptz := tests.slot(2, 10);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_p1, v_beginn, a.person_id, 'einzel', '{}', array['Gast']);
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p1, s1),
    '22023', 'Die Buchung läuft schon - sie kann nur noch den Platz wechseln.', 'Eine laufende Buchung bekommt keine neue Zeit');
  return next lives_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, v_beginn), 'aber einen neuen Platz');
  perform set_config('role', 'postgres', true);
  return next is((select platz_id from public.belegungen where id = v_id), v_p2, 'Sie liegt auf dem neuen Platz');
end; $f$;

create or replace function tests.test_umsetzen_belegt()
returns setof text language plpgsql as $f$
declare a record; b record; c record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz(); v_id uuid;
        s1 timestamptz := tests.slot(2, 10); n_b text; n_p3 text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  n_b := tests.name(b.person_id);
  select name into n_p3 from public.plaetze where id = v_p3;
  v_id := tests.buchung(v_p1, s1, a.person_id, 'einzel', array[b.person_id]);
  perform tests.buchung(v_p2, s1, c.person_id, 'einzel', '{}', array['Gast']);
  perform tests.buchung(v_p3, s1 + interval '3 hours', c.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, s1), '23P01', 'Dieser Platz ist zu der Zeit bereits belegt.',
    'Auf einen belegten Platz wird nicht umgesetzt');
  return next throws_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p2, s1 + interval '30 minutes'), '23P01', null,
    'Auch eine teilweise Überschneidung zählt');
  return next throws_ok(format('select public.buchung_umsetzen(%L, %L, %L)', v_id, v_p1, s1 + interval '3 hours'),
    '23514', format('%s spielt zu dieser Zeit schon auf %s.', n_b, n_p3), 'Ein Mitspieler, der zur neuen Zeit woanders spielt, verhindert das Umsetzen');
  perform set_config('role', 'postgres', true);
  return next is((select zeit from public.belegungen where id = v_id), tstzrange(s1, s1 + interval '1 hour', '[)'), 'Die Buchung liegt unverändert');
end; $f$;

create or replace function tests.test_umsetzen_zeitregeln_und_was_nicht_geht()
returns setof text language plpgsql as $f$
declare a record; pw record; v_p1 uuid := tests.platz(); v_still uuid := tests.platz(false); v_id uuid; v_sp uuid; v_alt uuid; v_storno uuid;
        v_termin uuid; v_serie uuid; s1 timestamptz := tests.slot(2, 10); v_heute date := private.heute();
        v_sql text := 'select public.buchung_umsetzen(%L, %L, %L)';
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_id := tests.buchung(v_p1, s1, a.person_id, 'einzel', '{}', array['Gast']);
  v_sp := tests.sperrung(v_p1, s1 + interval '4 hours', s1 + interval '5 hours');
  v_alt := tests.buchung(v_p1, tests.slot(-2, 10), a.person_id, 'einzel', '{}', array['Gast']);
  v_storno := tests.buchung(v_p1, s1 + interval '6 hours', a.person_id, 'einzel', '{}', array['Gast']);
  update public.belegungen set storniert_am = now() where id = v_storno;
  insert into public.serien (platz_id, belegungsart_id, wochentag, beginn, ende, gueltig_ab, gueltig_bis, titel)
  values (v_p1, tests.art('training'), 1, '18:00', '20:00', v_heute, v_heute + 7, 'Training') returning id into v_serie;
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_p1, tstzrange(s1 + interval '8 hours', s1 + interval '9 hours', '[)'), 'sperrung', tests.art('training'), v_serie, 'Training')
  returning id into v_termin;

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format(v_sql, v_id, v_p1, s1 + interval '17 minutes'), '22023', 'Startzeit muss auf ein 30-Minuten-Raster fallen.', 'Das Raster gilt');
  return next throws_ok(format(v_sql, v_id, v_p1, s1 - interval '4 hours'), '22023', 'Vor 08:00 Uhr wird nicht gespielt.', 'die Öffnungszeit');
  return next throws_ok(format(v_sql, v_id, v_p1, s1 + interval '11 hours'), '22023', 'Die Buchung endet nach 21:00 Uhr.', 'die Schließzeit');
  return next throws_ok(format(v_sql, v_id, v_p1, s1 - interval '3 days'), '22023', 'Dieser Zeitpunkt liegt in der Vergangenheit.', 'keine Vergangenheit');
  return next throws_ok(format(v_sql, v_id, v_p1, s1), '22023', 'Die Buchung liegt schon dort.', 'Ohne Änderung wird abgewiesen');
  return next throws_ok(format(v_sql, v_id, v_still, s1), '22023', 'Auf diesen Platz kann nicht umgesetzt werden, er ist stillgelegt.',
    'Nicht auf einen stillgelegten Platz');
  return next throws_ok(format(v_sql, v_sp, v_p1, s1 + interval '1 hour'), '22023', 'Eine Sperrung lässt sich nicht umsetzen.', 'Keine Sperrung');
  return next throws_ok(format(v_sql, v_termin, v_p1, s1 + interval '1 hour'), '22023', 'Ein Serientermin lässt sich nicht einzeln umsetzen.', 'kein Serientermin');
  return next throws_ok(format(v_sql, v_alt, v_p1, s1 + interval '1 hour'), '23514', 'Die Buchung ist schon vorbei.', 'nichts Vergangenes');
  return next throws_ok(format(v_sql, v_storno, v_p1, s1 + interval '1 hour'), '23514', 'Diese Buchung ist storniert.', 'nichts Storniertes');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/21 und Pflichtpunkt 19. */
create or replace function tests.test_umsetzen_benachrichtigt_und_gastgebuehr()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_id uuid; v_alt text; v_f record;
        s1 timestamptz := tests.slot(2, 10); s_neu timestamptz := tests.slot(5, 11);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(a.auth_id);
  v_id := public.buchung_anlegen(v_p1, s1, 'doppel', array[b.person_id], array['Gast'], true);
  perform set_config('role', 'postgres', true);
  v_alt := private.belegung_text(v_id);

  perform tests.act_as(pw.auth_id);
  perform public.buchung_umsetzen(v_id, v_p2, s_neu, '  Platz 1 unter Wasser ');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_id and art = 'buchung_verlegt'
                    and empfaenger_id in (a.person_id, b.person_id)), 2, 'Bucher und Mitspieler werden benachrichtigt');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = pw.person_id), 0, 'wer umsetzt, nicht');
  return next is((select row(titel, text)::text from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'buchung_verlegt'),
    row('Deine Platzbuchung wurde verlegt',
        format('Die Buchung am %s wurde verlegt: neu am %s. Grund: Platz 1 unter Wasser', v_alt, private.belegung_text(v_id)))::text,
    'Titel und Text nennen alten und neuen Ort und den Grund');
  select * into v_f from public.forderungen where belegung_id = v_id;
  return next is(row(v_f.bezeichnung, v_f.faellig_ab, v_f.storniert_am is null)::text,
    row('Gastgebühr ' || private.belegung_text(v_id), private.heute() + 5, true)::text,
    'Die Gastgebühr bleibt, nennt den neuen Termin und wird an seinem Tag fällig');
  return next ok(not private.forderung_einziehbar(v_f.id), 'vor dem Spieltag ist sie nicht einziehbar');
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), true, 'Die Suche bleibt bestehen');
end; $f$;

-- ---------------------------------------------------------------------------
-- plaetze_uebersicht (alt/07)
-- ---------------------------------------------------------------------------

create or replace function tests.test_plaetze_uebersicht()
returns setof text language plpgsql as $f$
declare a record; pw record; v_platz uuid := tests.platz(); v_still uuid := tests.platz(false);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'einzel', '{}', array['Gast']);
  perform tests.buchung(v_platz, tests.slot(-2, 10), a.person_id, 'einzel', '{}', array['Gast']);
  perform tests.act_as(pw.auth_id);
  return next is((select p.offene_belegungen from public.plaetze_uebersicht() p where p.id = v_platz), 1, 'Die Übersicht zählt die künftige Belegung');
  return next is((select p.aktiv from public.plaetze_uebersicht() p where p.id = v_still), false, 'und zeigt auch stillgelegte Plätze');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 6. Austritt (Pflichtpunkt 21)
-- ---------------------------------------------------------------------------

create or replace function tests.test_austritt()
returns setof text language plpgsql as $f$
declare x record; y record; z record; v_platz uuid := tests.platz(); v_eigen uuid; v_fremd uuid; v_alt_eigen uuid; v_alt_fremd uuid;
        n_x text; v_mitgl uuid;
begin
  select * into x from tests.person('Austretend') limit 1;
  select * into y from tests.person() limit 1;
  select * into z from tests.person() limit 1;
  n_x := tests.name(x.person_id);
  v_eigen := tests.buchung(v_platz, tests.slot(2, 10), x.person_id, 'einzel', array[y.person_id]);
  insert into public.mitspieler (belegung_id, gast_name) values (v_eigen, 'Gast');
  perform private.gastgebuehr_abgleichen(v_eigen);
  v_fremd := tests.buchung(v_platz, tests.slot(2, 12), z.person_id, 'doppel', array[x.person_id, y.person_id]);
  v_alt_eigen := tests.buchung(v_platz, tests.slot(-3, 10), x.person_id, 'einzel', array[y.person_id]);
  v_alt_fremd := tests.buchung(v_platz, tests.slot(-3, 12), z.person_id, 'einzel', array[x.person_id]);

  select id into v_mitgl from public.mitgliedschaften where person_id = x.person_id;
  update public.mitgliedschaften set ende = private.heute() - 1 where id = v_mitgl;
  perform private.austritt_vollziehen(v_mitgl);

  return next is((select row(storniert_am is not null, storno_grund)::text from public.belegungen where id = v_eigen),
    '(t,"Mitgliedschaft beendet")', 'Eigene künftige Buchungen sind storniert');
  return next is(tests.gastgebuehren(v_eigen), 0, 'mit ihnen die Gastgebühr');
  return next is((select text from public.benachrichtigungen where empfaenger_id = y.person_id and belegung_id = v_eigen),
    format('Die Buchung am %s ist storniert, weil %s nicht mehr Mitglied ist.', private.belegung_text(v_eigen), n_x),
    'Die Mitspieler erfahren es');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = x.person_id and belegung_id is not null), 0,
    'die austretende Person bekommt keine Storno-Nachricht');

  return next ok((select storniert_am is null from public.belegungen where id = v_fremd), 'Fremde künftige Buchungen bleiben');
  return next is((select array_agg(person_id) from public.mitspieler where belegung_id = v_fremd and person_id is not null), array[y.person_id],
    'ohne die Person');
  return next is((select row(art, titel, text)::text from public.benachrichtigungen where empfaenger_id = z.person_id and belegung_id = v_fremd),
    row('mitspieler_weg', 'Ein Mitspieler fällt weg', format('%s spielt am %s nicht mit.', n_x, private.belegung_text(v_fremd)))::text,
    'Der Bucher erfährt es');

  return next ok((select storniert_am is null from public.belegungen where id = v_alt_eigen), 'Vergangene eigene bleiben unberührt');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_alt_fremd and person_id = x.person_id), 1,
    'in vergangenen fremden bleibt die Person eingetragen');
end; $f$;

/** Eine Sperre der Person storniert nichts (Spezifikation 6). */
create or replace function tests.test_sperre_der_person_storniert_nichts()
returns setof text language plpgsql as $f$
declare x record; y record; v_id uuid;
begin
  select * into x from tests.person() limit 1;
  select * into y from tests.person() limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), x.person_id, 'einzel', array[y.person_id]);
  update public.personen set gesperrt_am = now() where id = x.person_id;
  return next ok((select storniert_am is null from public.belegungen where id = v_id), 'Die Buchung bleibt');
end; $f$;

/** alt/29_zugang_ausgeschiedene.sql: Ein gesperrter Platzwart hat keine Platzrechte. */
create or replace function tests.test_gesperrter_platzwart()
returns setof text language plpgsql as $f$
declare pw record; v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(3, 9);
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  update public.personen set gesperrt_am = now() where id = pw.person_id;
  perform tests.act_as(pw.auth_id);
  return next ok(not private.darf_plaetze(), 'Gesperrt: keine Platzrechte');
  return next throws_ok(format('select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, ''platzpflege'')', v_platz, s1, s1 + interval '1 hour'),
    '42501', null, 'Ein gesperrter Platzwart sperrt nicht');
  return next throws_ok(format($q$select public.buchung_anlegen(%L, %L, 'einzel', '{}'::uuid[], array['Gast'])$q$, v_platz, s1),
    '42501', null, 'und bucht nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/38_verwaltungsprotokoll.sql: Den Sammelmodus setzen die RPCs erst nach der Prüfung der Rechte. */
create or replace function tests.test_sammelmodus_erst_nach_rechten()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); s1 timestamptz := tests.slot(3, 9); v_heute date := private.heute();
begin
  select * into a from tests.person() limit 1;
  perform set_config('tcm.protokoll_sammel', '', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, ''platzpflege'')', v_platz, s1, s1 + interval '1 hour'),
    '42501', null, 'Ein Mitglied sperrt nicht');
  return next throws_ok(format('select * from public.serie_anlegen(%L, ''training'', 1, ''10:00'', ''11:00'', %L, %L, ''T'')', v_platz, v_heute, v_heute + 7),
    '42501', null, 'und legt keine Serie an');
  perform set_config('role', 'postgres', true);
  return next is(nullif(current_setting('tcm.protokoll_sammel', true), ''), null, 'Nach dem abgewiesenen Aufruf ist kein Sammelmodus gesetzt');
end; $f$;

/** Befund migrations-pruefer: auch serie_aendern legt keine Termine auf einen stillgelegten Platz. */
create or replace function tests.test_serie_aendern_stillgelegt()
returns setof text language plpgsql as $f$
declare pw record; v_platz uuid := tests.platz(); v_heute date := private.heute(); v_serie uuid; v_wt integer := tests.wochentag(2);
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  select s.serie_id into v_serie from public.serie_anlegen(v_platz, 'training', v_wt, '10:00', '11:00', v_heute, v_heute + 20, 'T') s;
  perform set_config('role', 'postgres', true);
  update public.plaetze set aktiv = false where id = v_platz;
  perform tests.act_as(pw.auth_id);
  return next throws_ok(format('select * from public.serie_aendern(%L, ''12:00'', ''13:00'', ''T'')', v_serie),
    '23514', 'Dieser Platz ist stillgelegt.', 'Eine Serie auf einem stillgelegten Platz lässt sich nicht ändern');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.belegungen where serie_id = v_serie and storniert_am is null
                   and (lower(zeit) at time zone 'Europe/Berlin')::time = '12:00'), 0, 'Es entstehen keine neuen Termine');
end; $f$;

/** Befund migrations-pruefer: ein sehr langer Grund lässt Storno und Umsetzen nicht scheitern. */
create or replace function tests.test_langer_grund()
returns setof text language plpgsql as $f$
declare a record; pw record; v_b1 uuid; v_b2 uuid; x_p uuid := tests.platz(); x_1 timestamptz := tests.slot(2, 10); x_2 timestamptz := tests.slot(2, 12); x_3 timestamptz := tests.slot(3, 12);
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_b1 := tests.buchung(x_p, x_1, a.person_id, 'einzel', array[pw.person_id]);
  v_b2 := tests.buchung(x_p, x_2, a.person_id, 'einzel', array[pw.person_id]);
  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.buchung_umsetzen(%L, %L, %L, %L)', v_b2, x_p, x_3, repeat('r', 5000)), 'Umsetzen mit sehr langem Grund geht');
  return next lives_ok(format('select public.buchung_stornieren(%L, %L)', v_b1, repeat('r', 5000)), 'Stornieren mit sehr langem Grund geht');
  perform set_config('role', 'postgres', true);
  return next ok((select max(char_length(text)) from public.benachrichtigungen where belegung_id in (v_b1, v_b2)) < 700, 'Die Nachricht nennt den Grund gekürzt');
end; $f$;

/** Befund pruefer (alt/38 test_protokoll_sperre_immer): auch Ändern, Aufheben und Beenden stehen im Protokoll, Serientermine gesammelt. */
create or replace function tests.test_protokoll_aendern_und_beenden()
returns setof text language plpgsql as $f$
declare pw record; v_p uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(2);
        s1 timestamptz := tests.slot(4, 8); v_sp uuid; v_r record;
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  perform public.sperrung_anlegen(array[v_p], s1, s1 + interval '1 hour', 'platzpflege', 'Walzen');
  perform set_config('role', 'postgres', true);
  select id into v_sp from public.belegungen where platz_id = v_p and sorte = 'sperrung';
  perform tests.act_as(pw.auth_id);
  perform public.sperrung_aendern(v_sp, array[v_p], s1, s1 + interval '2 hours', 'platzpflege', 'Walzen länger');
  perform public.sperrung_aufheben(v_sp, 'fertig');
  select * into v_r from public.serie_anlegen(v_p, 'training', v_wt, '07:00', '08:00', v_heute, v_heute + 20, 'Protokollserie');
  perform public.serie_aendern(v_r.serie_id, '07:30', '08:30', 'Protokollserie');
  perform public.serie_beenden(v_r.serie_id, v_heute);
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.protokoll where tabelle = 'belegungen' and ereignis = 'sperrung_aendern'
                          and kennung ->> 'belegung_id' = v_sp::text and gehandelt_von = pw.person_id), 'Das Ändern einer Sperrung steht im Protokoll');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'belegungen' and zeile_id = v_sp and gehandelt_von = pw.person_id),
    'das Aufheben auch');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'belegungen' and ereignis = 'serie_aendern'), 'Das Ändern der Serie steht gesammelt im Protokoll');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'belegungen' and ereignis = 'serie_beenden'), 'das Beenden auch');
  return next is((select count(*)::integer from public.protokoll p join public.belegungen b on b.id = p.zeile_id where b.serie_id = v_r.serie_id), 0,
    'Serientermine nie einzeln');
  return next ok((select count(*) from public.protokoll where tabelle = 'serien' and zeile_id = v_r.serie_id) >= 2, 'Die Serie selbst steht einzeln drin');
end; $f$;

-- ---------------------------------------------------------------------------
-- Entscheidungen von Lucas zu PR 222 (09.12.2026)
-- ---------------------------------------------------------------------------

/**
 * Ein heutiger Termin der Serie, der schon begonnen hat, so wie ihn die Serie
 * gestern gelegt hätte: heute 00:00 bis 23:59.
 */
create or replace function tests.heutiger_serientermin(p_serie uuid)
returns uuid
language plpgsql as $f$
declare v_s public.serien; v_id uuid;
begin
  select * into v_s from public.serien where id = p_serie;
  update public.serien set gueltig_ab = private.heute() where id = p_serie;
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel)
  values (v_s.platz_id, tstzrange(tests.slot(0, 0), tests.slot(0, 0) + interval '23 hours 59 minutes', '[)'), 'sperrung',
          v_s.belegungsart_id, p_serie, v_s.titel)
  returning id into v_id;
  return v_id;
end; $f$;

/** Frage 4: serie_anlegen und serie_vorschau rechnen ab jetzt, nicht ab heute 00:00. */
create or replace function tests.test_serie_anlegen_ab_jetzt()
returns setof text language plpgsql as $f$
declare a record; pw record; v_p uuid := tests.platz(); v_p2 uuid := tests.platz(); v_heute date := private.heute();
        v_wt integer := tests.wochentag(0); v_r record; v_gespielt uuid; v_vorschau integer;
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  -- Heute schon gespielt.
  v_gespielt := tests.buchung(v_p, date_trunc('minute', now()) - interval '62 minutes', a.person_id);
  perform tests.act_as(pw.auth_id);
  select count(*)::integer into v_vorschau from public.serie_vorschau(v_p2, v_wt, '00:00', '23:59', v_heute, v_heute + 7);
  return next lives_ok(format($$ select * from public.serie_anlegen(%L, 'training', %s, '00:00', '23:59', %L, %L, 'Heute') $$,
                              v_p, v_wt, v_heute, v_heute + 7),
    'Eine schon gespielte Buchung von heute liegt einer Serie ab heute nicht im Weg');
  perform set_config('role', 'postgres', true);
  select id into v_r from public.serien where platz_id = v_p;
  return next is((select count(*)::integer from public.belegungen where serie_id = v_r.id), 1,
    'Der heutige Termin hat schon begonnen und entsteht nicht, nur der nächste');
  return next ok((select lower(zeit) > now() from public.belegungen where serie_id = v_r.id), 'der nächste liegt in der Zukunft');
  return next ok((select storniert_am is null from public.belegungen where id = v_gespielt), 'Die gespielte Buchung bleibt');
  return next is(v_vorschau, 1, 'Die Vorschau zeigt den heutigen, schon begonnenen Termin nicht');
end; $f$;

/** Frage 4: serie_aendern lässt einen heutigen Termin, der schon begonnen hat, stehen. */
create or replace function tests.test_serie_aendern_ab_jetzt()
returns setof text language plpgsql as $f$
declare pw record; v_p uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(0);
        v_r record; v_a record; v_laeuft uuid; v_spaet boolean := (now() at time zone 'Europe/Berlin')::time >= '22:30';
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_p, 'training', v_wt, '00:00', '23:59', v_heute + 1, v_heute + 7, 'Training');
  perform set_config('role', 'postgres', true);
  v_laeuft := tests.heutiger_serientermin(v_r.serie_id);

  perform tests.act_as(pw.auth_id);
  select * into v_a from public.serie_aendern(v_r.serie_id, '00:00', '23:58', 'Training');
  perform set_config('role', 'postgres', true);
  return next is(row(v_a.angelegt, v_a.abgesagt)::text, '(1,1)', 'Nur der künftige Termin wird abgesagt und neu gelegt');
  return next ok((select storniert_am is null from public.belegungen where id = v_laeuft), 'Der laufende Termin bleibt');

  -- Eine neue Lage, die heute noch beginnt, verdrängt den laufenden eigenen Termin nicht.
  if v_spaet then
    return next pass('Nach 22:30 Uhr gibt es heute keine spätere Lage mehr');
    return next pass('übersprungen');
  else
    perform tests.act_as(pw.auth_id);
    select * into v_a from public.serie_aendern(v_r.serie_id, '23:00', '23:59', 'Training');
    perform set_config('role', 'postgres', true);
    return next ok((select storniert_am is null from public.belegungen where id = v_laeuft),
      'Eine neue Lage später am Tag verdrängt den laufenden Termin nicht');
    return next is((select count(*)::integer from public.belegungen where serie_id = v_r.serie_id and storniert_am is null), 2,
      'heute entsteht kein zweiter Termin, nur der nächste');
  end if;
end; $f$;

/** Frage 4: serie_beenden lässt einen heutigen Termin, der schon begonnen hat, stehen. */
create or replace function tests.test_serie_beenden_ab_jetzt()
returns setof text language plpgsql as $f$
declare pw record; v_p uuid := tests.platz(); v_heute date := private.heute(); v_wt integer := tests.wochentag(0);
        v_r record; v_laeuft uuid; v_anzahl integer;
begin
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  select * into v_r from public.serie_anlegen(v_p, 'training', v_wt, '00:00', '23:59', v_heute + 1, v_heute + 7, 'Training');
  perform set_config('role', 'postgres', true);
  v_laeuft := tests.heutiger_serientermin(v_r.serie_id);

  perform tests.act_as(pw.auth_id);
  v_anzahl := public.serie_beenden(v_r.serie_id, v_heute);
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 1, 'Nur der künftige Termin wird abgesagt');
  return next ok((select storniert_am is null from public.belegungen where id = v_laeuft), 'Der laufende Termin bleibt');
end; $f$;

/** Befund 7: Eine Sperrung über schon gespielte Buchungen wird abgewiesen, laufende werden verdrängt. */
create or replace function tests.test_sperrung_ueber_gespielte_buchungen()
returns setof text language plpgsql as $f$
declare a record; pw record; v_p uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz();
        v_jetzt timestamptz := date_trunc('minute', now()); v_gespielt uuid; v_laeuft uuid; v_eigen uuid;
        v_text text := 'Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später.';
begin
  select * into a from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  v_gespielt := tests.buchung(v_p, v_jetzt - interval '2 hours', a.person_id);
  v_laeuft := tests.buchung(v_p2, v_jetzt - interval '10 minutes', a.person_id);
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel)
  values (v_p3, tstzrange(v_jetzt - interval '3 hours', v_jetzt - interval '2 hours', '[)'), 'sperrung', tests.art('platzpflege'), 'Walzen')
  returning id into v_eigen;

  perform tests.act_as(pw.auth_id);
  return next throws_ok(format($$ select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, 'platzpflege', 'Gewitter', true) $$,
                               v_p, v_jetzt - interval '3 hours', v_jetzt + interval '1 hour'),
    '23514', v_text, 'sperrung_anlegen weist eine schon gespielte Buchung ab, auch mit Verdrängen');
  return next lives_ok(format($$ select * from public.sperrung_anlegen(array[%L]::uuid[], %L, %L, 'platzpflege', 'Gewitter', true) $$,
                              v_p2, v_jetzt - interval '3 hours', v_jetzt + interval '1 hour'),
    'Eine laufende Buchung wird weiter verdrängt');
  return next lives_ok(format($$ select * from public.sperrung_aendern(%L, array[%L]::uuid[], %L, %L, 'platzpflege', 'Walzen länger') $$,
                              v_eigen, v_p3, v_jetzt - interval '3 hours', v_jetzt + interval '1 hour'),
    'sperrung_aendern: die geänderte Sperrung selbst zählt nicht');
  return next throws_ok(format($$ select * from public.sperrung_aendern(%L, array[%L, %L]::uuid[], %L, %L, 'platzpflege', 'Walzen', true) $$,
                               v_eigen, v_p3, v_p, v_jetzt - interval '3 hours', v_jetzt + interval '1 hour'),
    '23514', v_text, 'sperrung_aendern weist eine schon gespielte Buchung ab, auch mit Verdrängen');
  perform set_config('role', 'postgres', true);
  return next ok((select storniert_am is null from public.belegungen where id = v_gespielt), 'Die gespielte Buchung bleibt');
  return next ok((select storniert_am is not null from public.belegungen where id = v_laeuft), 'die laufende ist verdrängt');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_gespielt), 0,
    'Niemand bekommt für die gespielte Buchung „fällt aus“');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Platzverwaltung sind eingespielt');
select * from extensions.finish();
