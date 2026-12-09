-- ===========================================================================
-- Rechtstexte, Zustimmungen, Merkmale, Notizen (Spezifikation Paket 2,
-- Abschnitte 2.1 bis 2.4 und 3)
--
-- Pflichtpunkte aus Abschnitt 8: 8 (gilt_fuer) und 14 (Merkmale).
--
-- Übernommen aus alt/04_mitglieder.sql (Merkmale), alt/23_onboarding.sql
-- (Rechtstexte, Zustimmung), alt/35_haertung_welle5.sql (Schutz einer Fassung)
-- und alt/49_forderungen_stapel_notizen.sql (Notizen).
--
-- Die Tests hängen nicht vom Seed ab: tests.texte() legt die Seed-Texte
-- still und eigene an, tests.merkmalsarten() eigene Merkmale.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer für Paket 2 (auch von 05 bis 07 benutzt)
-- ---------------------------------------------------------------------------

/**
 * Legt alle vorhandenen Rechtstexte still und zwei eigene an: t_satzung
 * (mitglieder) und t_datenschutz (alle), je Fassung 1.
 */
create or replace function tests.texte()
returns void
language plpgsql as $f$
begin
  update public.rechtstexte set aktiv = false where aktiv;
  insert into public.rechtstexte (code, fassung, titel, text_md, gilt_fuer) values
    ('t_satzung', 1, 'Testsatzung', 'Text der Satzung', 'mitglieder'),
    ('t_datenschutz', 1, 'Testdatenschutz', 'Text zum Datenschutz', 'alle');
end; $f$;

/** Zustimmung zu allen aktiven Texten, erteilt von p_von (Vorgabe: die Person). */
create or replace function tests.zustimmen(p_person uuid, p_von uuid default null)
returns void
language plpgsql as $f$
begin
  insert into public.zustimmungen (person_id, code, fassung, erteilt_von)
  select p_person, r.code, r.fassung, coalesce(p_von, p_person)
  from public.rechtstexte r where r.aktiv
  on conflict do nothing;
end; $f$;

/**
 * Eigene Merkmale: t_foto (ja_nein, Einwilligung, selbst änderbar), t_mail
 * (Liste, selbst änderbar), t_intern (Text, nur Vorstand).
 */
create or replace function tests.merkmalsarten()
returns void
language plpgsql as $f$
declare v_id uuid;
begin
  update public.merkmalsarten set aktiv = false where aktiv;
  insert into public.merkmalsarten (code, name, beschreibung, wertart, selbst_aenderbar, einwilligung)
  values ('t_foto', 'Testfoto', 'Einwilligung zu Fotos', 'ja_nein', true, true);
  insert into public.merkmalsarten (code, name, beschreibung, wertart, selbst_aenderbar, einwilligung)
  values ('t_mail', 'Testmail', 'Wie viele Mails', 'liste', true, false)
  returning id into v_id;
  insert into public.merkmalsoptionen (merkmalsart_id, wert, bezeichnung, reihenfolge) values
    (v_id, 'alle', 'Alle', 1), (v_id, 'keine', 'Keine', 2);
  insert into public.merkmalsarten (code, name, beschreibung, wertart, selbst_aenderbar, einwilligung)
  values ('t_intern', 'Testintern', 'Nur für den Vorstand', 'text', false, false);
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

create or replace function tests.test_rechtstext_anlegen()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid; v_id2 uuid;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  v_id := public.rechtstext_anlegen('t_satzung', 'Neue Satzung', 'Neuer Text');
  perform set_config('role', 'postgres', true);

  return next is((select fassung from public.rechtstexte where id = v_id), 2, 'Die nächste Fassung ist 2');
  return next is((select count(*)::integer from public.rechtstexte where code = 't_satzung' and aktiv), 1,
    'Je Code eine aktive Fassung');
  return next is((select gilt_fuer from public.rechtstexte where id = v_id), 'mitglieder'::public.rechtstext_kreis,
    'Ohne Angabe bleibt gilt_fuer');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  v_id2 := public.rechtstext_anlegen('t_neu', 'Neu', 'Text', 'alle');
  return next throws_ok($$ select public.rechtstext_anlegen('Groß!', 'x', 'y') $$, '22023', null,
    'Ein Code mit Großbuchstaben wird abgewiesen');
  perform set_config('role', 'postgres', true);
  return next is((select fassung from public.rechtstexte where id = v_id2), 1, 'Ein neuer Code beginnt mit 1');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select public.rechtstext_anlegen('t_x', 'x', 'y') $$, '42501', null,
    'Ein Mitglied legt keinen Rechtstext an');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.rechtstext_anlegen('t_x', 'x', 'y') $$, '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Aus alt/35_rechtstexte.sql: Eine Fassung mit Zustimmung bleibt, wie sie ist. */
create or replace function tests.test_rechtstext_aendern_geschuetzt()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  v_id := (select id from public.rechtstexte where code = 't_satzung' and aktiv);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format($$ select public.rechtstext_aendern(%L, 'Satzung', 'Tippfehler behoben') $$, v_id),
    'Ohne Zustimmung lässt sich die Fassung ändern');
  perform set_config('role', 'postgres', true);

  perform tests.zustimmen(m.person_id);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'Satzung', 'Anders') $$, v_id),
    '23514',
    'Dieser Fassung haben Mitglieder bereits zugestimmt. Für einen neuen Text bitte eine neue Fassung anlegen.',
    'Mit Zustimmung nicht mehr');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'x', 'y') $$, v_id), '42501', null,
    'Ein Mitglied ändert keinen Rechtstext');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'x', 'y') $$, v_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rechtstexte_sichtbarkeit()
returns setof text language plpgsql as $f$
declare v record; m record;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next is((select count(*)::integer from public.rechtstexte where code like 't\_%'), 2,
    'Besucher lesen die aktiven Texte');
  return next is((select count(*)::integer from public.rechtstexte where not aktiv), 0,
    'Besucher lesen keine stillgelegten');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.rechtstexte where not aktiv), 0,
    'Mitglieder lesen keine stillgelegten');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next ok((select count(*) from public.rechtstexte where not aktiv) > 0,
    'Der Vorstand liest auch stillgelegte');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 8: Ein Elternteil ohne Mitgliedschaft braucht nur den Datenschutz. */
create or replace function tests.test_gilt_fuer()
returns setof text language plpgsql as $f$
declare e record; m record;
begin
  perform tests.texte();
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  return next is(private.offene_rechtstexte(e.person_id), array['t_datenschutz'],
    'Ohne Mitgliedschaft ist nur der Datenschutz offen');
  return next is(private.offene_rechtstexte(m.person_id), array['t_datenschutz', 't_satzung'],
    'Mitglieder stimmen allen Texten zu');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  perform public.rechtstexte_zustimmen(array['t_datenschutz']);
  return next is((select count(*)::integer from public.meine_zustimmungen() z where z.offen), 0,
    'Danach ist für den Elternteil nichts mehr offen');
  return next is((select count(*)::integer from public.meine_zustimmungen()), 1,
    'Der Elternteil sieht nur den Datenschutz');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_rechtstexte_zustimmen()
returns setof text language plpgsql as $f$
declare e record; k record; f record;
begin
  perform tests.texte();
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  select * into f from tests.person('Fremd') limit 1;

  -- Der Elternteil stimmt für das Kind zu.
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform set_config('role', 'postgres', true);
  return next is(
    (select array_agg(distinct erteilt_von) from public.zustimmungen where person_id = k.person_id),
    array[e.person_id], 'erteilt_von ist der Elternteil');

  -- Das Kind selbst nicht.
  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['t_satzung']) $$, '42501',
    'Den Rechtstexten stimmt dein Elternteil für dich zu.', 'Ein Kind stimmt nicht selbst zu');
  -- Der Fremde nicht für das Kind.
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(f.auth_id, k.person_id::text);
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['t_satzung']) $$, '42501', null,
    'Ein Fremder stimmt nicht für das Kind zu');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(f.auth_id);
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['gibt_es_nicht']) $$, '22023', null,
    'Ein unbekannter Code wird abgewiesen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.rechtstexte_zustimmen(array['t_satzung']) $$, '42501', null,
    'Unangemeldet abgewiesen');
  return next throws_ok($$ select * from public.meine_zustimmungen() $$, '42501', null,
    'meine_zustimmungen unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Zustimmungen sieht, wer für die Person handeln darf, und der Vorstand. */
create or replace function tests.test_zustimmungen_sichtbarkeit()
returns setof text language plpgsql as $f$
declare a record; b record;
begin
  perform tests.texte();
  select * into a from tests.person('A') limit 1;
  select * into b from tests.person('B') limit 1;
  perform tests.zustimmen(a.person_id);

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.zustimmungen where person_id = a.person_id), 2,
    'Die eigenen Zustimmungen');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  return next is((select count(*)::integer from public.zustimmungen where person_id = a.person_id), 0,
    'Keine fremden');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Merkmale
-- ---------------------------------------------------------------------------

/** Pflichtpunkt 14: Ein Kind setzt keine Einwilligung, der Elternteil schon. */
create or replace function tests.test_merkmal_einwilligung_kind()
returns setof text language plpgsql as $f$
declare e record; k record;
begin
  perform tests.merkmalsarten();
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(k.auth_id);
  return next throws_ok($$ select public.merkmal_setzen('t_foto', null, 'ja') $$, '42501',
    'Einwilligungen erteilt dein Elternteil für dich.', 'Ein Kind setzt keine Einwilligung');
  return next lives_ok($$ select public.merkmal_setzen('t_mail', 'keine') $$,
    'Ein selbst änderbares Merkmal ohne Einwilligung setzt das Kind selbst');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.merkmal_setzen('t_foto', null, 'ja');
  return next is((select m.gesetzt_von from public.meine_merkmale() m where m.code = 't_foto'), e.person_id,
    'gesetzt_von ist der Elternteil');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_merkmal_setzen()
returns setof text language plpgsql as $f$
declare a record; b record;
begin
  perform tests.merkmalsarten();
  select * into a from tests.person('A') limit 1;
  select * into b from tests.person('B') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.merkmal_setzen('t_mail', 'alle');
  perform public.merkmal_setzen('t_mail', 'keine');
  return next is((select array_agg(m.option_wert) from public.meine_merkmale() m where m.code = 't_mail'),
    array['keine'], 'Ein einzelnes Merkmal wird ersetzt');
  return next throws_ok($$ select public.merkmal_setzen('t_mail', 'falsch') $$, '22023', null,
    'Ein unbekannter Wert wird abgewiesen');
  perform public.merkmal_setzen('t_foto');
  return next is((select m.textwert from public.meine_merkmale() m where m.code = 't_foto'), 'ja',
    'Bei ja_nein ist die Zeile die Zustimmung');
  return next throws_ok($$ select public.merkmal_setzen('t_intern', null, 'x') $$, '42501', null,
    'Ein Merkmal des Vorstands setzt das Mitglied nicht');
  return next throws_ok($$ select public.merkmal_setzen('gibt_es_nicht', 'x') $$, 'P0002', null,
    'Ein unbekanntes Merkmal');
  perform public.merkmal_entfernen('t_mail');
  return next is((select count(*)::integer from public.meine_merkmale() m where m.code = 't_mail' and m.option_wert is not null), 0,
    'merkmal_entfernen nimmt den Wert weg');

  -- Fremde sehen die Merkmale nicht.
  perform public.merkmal_setzen('t_mail', 'alle');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(b.auth_id);
  return next is((select count(*)::integer from public.merkmale where person_id = a.person_id), 0,
    'Keine fremden Merkmale');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(b.auth_id, a.person_id::text);
  return next throws_ok($$ select public.merkmal_setzen('t_mail', 'alle') $$, '42501', null,
    'Ein Fremder setzt kein Merkmal für andere');

  perform set_config('role', 'postgres', true);

  perform tests.act_as_anon();
  return next throws_ok($$ select public.merkmal_setzen('t_mail', 'alle') $$, '42501', null, 'Unangemeldet abgewiesen');
  return next throws_ok($$ select * from public.meine_merkmale() $$, '42501', null, 'meine_merkmale unangemeldet');
  return next throws_ok($$ select public.merkmal_entfernen('t_mail') $$, '42501', null, 'merkmal_entfernen unangemeldet');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_merkmale_verwaltung()
returns setof text language plpgsql as $f$
declare v record; m record;
begin
  perform tests.merkmalsarten();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  perform public.merkmal_setzen_verwaltung(m.person_id, 't_intern', null, 'Hinweis');
  return next is((select x.textwert from public.merkmale_verwaltung(m.person_id) x where x.code = 't_intern'),
    'Hinweis', 'Der Vorstand setzt ein Merkmal des Vorstands');
  perform public.merkmal_entfernen_verwaltung(m.person_id, 't_intern');
  return next is((select x.textwert from public.merkmale_verwaltung(m.person_id) x where x.code = 't_intern'),
    null, 'und entfernt es');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok(format($$ select * from public.merkmale_verwaltung(%L) $$, m.person_id), '42501', null,
    'Ein Mitglied liest nicht die Verwaltungsansicht');
  return next throws_ok(format($$ select public.merkmal_setzen_verwaltung(%L, 't_intern', null, 'x') $$, m.person_id),
    '42501', null, 'Ein Mitglied setzt nicht über die Verwaltung');
  return next throws_ok(format($$ select public.merkmal_entfernen_verwaltung(%L, 't_intern') $$, m.person_id),
    '42501', null, 'und entfernt nicht über die Verwaltung');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select * from public.merkmale_verwaltung(%L) $$, m.person_id), '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_merkmalsarten_pflegen()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid;
begin
  perform tests.merkmalsarten();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  v_id := public.merkmalsart_speichern('t_neu', 'Neu', 'Wofür', 'liste', false, true, false, true, 5);
  return next is(public.merkmalsoptionen_setzen(v_id, '[{"wert":"a","bezeichnung":"A"},{"wert":"b","bezeichnung":"B"}]'),
    2, 'Zwei Optionen gesetzt');
  return next throws_ok($$ select public.merkmalsart_speichern('t_neu', 'Neu', '') $$, '22023', null,
    'Ohne Beschreibung abgewiesen');
  return next lives_ok($$ select public.merkmalsart_loeschen('t_neu') $$, 'Ohne Werte lässt sich ein Merkmal löschen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  perform public.merkmal_setzen('t_mail', 'alle');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next throws_ok($$ select public.merkmalsart_loeschen('t_mail') $$, '23514', null,
    'Mit Werten nur stilllegen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select public.merkmalsart_speichern('t_x', 'X', 'Y') $$, '42501', null,
    'Ein Mitglied legt kein Merkmal an');
  return next throws_ok(format($$ select public.merkmalsoptionen_setzen(%L, '[]') $$, v_id), '42501', null,
    'und setzt keine Optionen');
  return next throws_ok($$ select public.merkmalsart_loeschen('t_mail') $$, '42501', null,
    'und löscht kein Merkmal');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select public.merkmalsart_speichern('t_x', 'X', 'Y') $$, '42501', null,
    'Unangemeldet abgewiesen');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Notizen (aus alt/49_notizen.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_notizen()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  v_id := public.notiz_anlegen(m.person_id, '  Hat angerufen  ');
  return next is((select n.text from public.notizen(m.person_id) n), 'Hat angerufen', 'Notiz angelegt, getrimmt');
  return next is((select n.verfasst_von from public.notizen(m.person_id) n), v.person_id, 'mit Verfasser');
  return next throws_ok(format($$ select public.notiz_anlegen(%L, '   ') $$, m.person_id), '22023', null,
    'Eine leere Notiz wird abgewiesen');
  perform set_config('role', 'postgres', true);

  return next is(
    (select count(*)::integer from public.protokoll
      where tabelle = 'notizen' and (aenderung ? 'text' or coalesce(kennung, '{}') ? 'text')), 0,
    'Der Text steht nicht im Protokoll');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.notizen where person_id = m.person_id), 0,
    'Das Mitglied liest keine Notizen über sich');
  return next throws_ok(format($$ select * from public.notizen(%L) $$, m.person_id), '42501', null,
    'notizen() nur für den Vorstand');
  return next throws_ok(format($$ select public.notiz_anlegen(%L, 'x') $$, m.person_id), '42501', null,
    'notiz_anlegen nur für den Vorstand');
  return next throws_ok(format($$ select public.notiz_loeschen(%L) $$, v_id), '42501', null,
    'notiz_loeschen nur für den Vorstand');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format($$ select public.notiz_anlegen(%L, 'x') $$, m.person_id), '42501', null,
    'Unangemeldet abgewiesen');

  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  perform public.notiz_loeschen(v_id);
  return next is((select count(*)::integer from public.notizen(m.person_id)), 0, 'Notiz gelöscht');
  return next throws_ok(format($$ select public.notiz_loeschen(%L) $$, v_id), 'P0002', null,
    'Eine gelöschte Notiz gibt es nicht mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Ein benutztes Merkmal wird nicht nachträglich zur Einwilligung (Befund migrations-pruefer). */
create or replace function tests.test_merkmalsart_einwilligung_nachtraeglich()
returns setof text language plpgsql as $f$
declare v record; m record;
begin
  perform tests.merkmalsarten();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  perform tests.act_as(m.auth_id);
  perform public.merkmal_setzen('t_mail', 'alle');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v.auth_id);
  return next throws_ok($$ select public.merkmalsart_speichern('t_mail', 'Testmail', 'Wie viele Mails', 'liste',
      false, true, true) $$, '23514', null, 'Mit Werten wird ein Merkmal nicht zur Einwilligung');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Rechtstexte, Merkmale und Notizen sind eingespielt');
select * from extensions.finish();

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/23 test_onboarding_rechtstexte: doppelt zustimmen schadet nicht, eine neue Fassung muss neu bestätigt werden. */
create or replace function tests.test_rechtstexte_neue_fassung()
returns setof text language plpgsql as $f$
declare a record; v record;
begin
  perform tests.texte();
  select * into a from tests.person('Anna') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;

  perform tests.act_as(a.auth_id);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform public.rechtstexte_zustimmen(array['t_satzung', 't_datenschutz']);
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(code || ':' || fassung order by code) from public.zustimmungen where person_id = a.person_id
                   and code like 't\_%'), array['t_datenschutz:1', 't_satzung:1'], 'Doppelt zugestimmt: eine Zeile je Text');
  return next is(private.offene_rechtstexte(a.person_id), '{}'::text[], 'nichts offen');

  perform tests.act_as(v.auth_id);
  perform public.rechtstext_anlegen('t_satzung', 'Testsatzung', 'Neuer Text der Satzung');
  perform set_config('role', 'postgres', true);
  return next is(private.offene_rechtstexte(a.person_id), array['t_satzung'], 'Eine neue Fassung ist wieder offen');

  perform tests.act_as(a.auth_id);
  perform public.rechtstexte_zustimmen(array['t_satzung']);
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.zustimmungen where person_id = a.person_id and code = 't_satzung' and fassung = 2),
    'Gespeichert wird die aktuelle Fassung');
end; $f$;

/** alt/04 test_mitglied_darf_einwilligung_selbst_setzen (Widerruf). */
create or replace function tests.test_einwilligung_widerrufen()
returns setof text language plpgsql as $f$
declare a record; e record; k record;
begin
  perform tests.merkmalsarten();
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;

  perform tests.act_as(a.auth_id);
  perform public.merkmal_setzen('t_foto');
  perform public.merkmal_entfernen('t_foto');
  return next is((select count(*)::integer from public.meine_merkmale() m where m.code = 't_foto' and m.textwert is not null), 0,
    'Ein Mitglied widerruft die eigene Einwilligung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  perform public.merkmal_setzen('t_foto');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(k.auth_id);
  return next throws_ok($$ select public.merkmal_entfernen('t_foto') $$, '42501',
    'Einwilligungen widerruft dein Elternteil für dich.', 'Ein Kind widerruft nicht selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

/** alt/04 test_merkmal_mit_multiple_haelt_beide, test_benutzte_option_wird_deaktiviert_nicht_geloescht,
    test_merkmalsart_nicht_aenderbar_wenn_benutzt, test_merkmal_braucht_beschreibung (Schlüsselform). */
create or replace function tests.test_merkmale_mehrfach_und_pflege()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid;
begin
  perform tests.merkmalsarten();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;

  perform tests.act_as(v.auth_id);
  v_id := public.merkmalsart_speichern('t_mehr', 'Mehr', 'Mehrere Werte', 'liste', true, true, false, true, 5);
  perform public.merkmalsoptionen_setzen(v_id, '[{"wert":"a","bezeichnung":"A"},{"wert":"b","bezeichnung":"B"}]');
  return next throws_ok($$ select public.merkmalsart_speichern('T Mehr', 'X', 'Y') $$, '22023',
    'Der Schlüssel darf nur Kleinbuchstaben, Ziffern und Unterstriche enthalten.', 'Schlüssel in fester Form');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  perform public.merkmal_setzen('t_mehr', 'a');
  perform public.merkmal_setzen('t_mehr', 'b');
  return next is((select array_agg(x.option_wert order by x.option_wert) from public.meine_merkmale() x where x.code = 't_mehr'),
    array['a', 'b'], 'Ein Merkmal mit mehreren Werten hält beide');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next is(public.merkmalsoptionen_setzen(v_id, '[{"wert":"b","bezeichnung":"B"}]'), 1, 'Eine Option bleibt aktiv');
  perform set_config('role', 'postgres', true);
  return next is((select aktiv from public.merkmalsoptionen where merkmalsart_id = v_id and wert = 'a'), false,
    'Die benutzte Option a ist stillgelegt, nicht gelöscht');
  return next tests.als_wirft(v.auth_id, $$ select public.merkmalsart_speichern('t_mehr', 'Mehr', 'Mehrere Werte', 'text') $$, '23514',
    'Die Art dieses Merkmals kann nicht mehr geändert werden, solange 2 Personen einen Wert dazu haben.',
    'Die Art lässt sich mit Werten nicht ändern');
end; $f$;

/** alt/49 test_notizen_eintraege: Leerraum, Verfasser, Länge, Protokoll ohne Text. */
create or replace function tests.test_notizen_einzelheiten()
returns setof text language plpgsql as $f$
declare v record; m record; v_id uuid; v_name text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  v_name := private.person_name(v.person_id);

  perform tests.act_as(v.auth_id);
  v_id := public.notiz_anlegen(m.person_id, '  Zahlt   künftig bar ');
  return next is((select array[n.text, n.verfasser_name] from public.notizen(m.person_id) n),
    array['Zahlt künftig bar', v_name], 'Leerraum bereinigt, mit Namen des Verfassers');
  return next throws_ok(format($$ select public.notiz_anlegen(%L, %L) $$, m.person_id, repeat('x', 2001)), '22023',
    'Eine Notiz darf höchstens 2000 Zeichen lang sein.', 'Höchstens 2000 Zeichen');
  perform public.notiz_loeschen(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(aktion order by id) from public.protokoll where tabelle = 'notizen' and zeile_id = v_id),
    array['angelegt', 'geloescht'], 'Anlegen und Löschen stehen im Protokoll');
end; $f$;
