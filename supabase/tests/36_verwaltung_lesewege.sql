-- ===========================================================================
-- Lesewege der Verwaltung (TCM-134)
--
-- Migration 20270101003500_verwaltung_lesewege.sql: rechtstexte_uebersicht,
-- die neuen Felder von person_akte (pfand_cent, partner, pfand_stand) und
-- forderung_akte.zahlung_zuruecknehmbar. Die Regeln der schreibenden RPCs
-- stehen in 04, 09 und 12; hier geht es darum, dass die Oberfläche vorher
-- weiß, was möglich ist.
-- ===========================================================================

/** Die erste Mitgliedschaft der Akte, gelesen als das Konto. */
create or replace function tests.akte_mitgliedschaft(p_auth uuid, p_person uuid)
returns jsonb language plpgsql as $f$
declare v jsonb;
begin
  perform tests.act_as(p_auth);
  v := public.person_akte(p_person) -> 'mitgliedschaften' -> 0;
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_rechtstexte()
returns setof text language plpgsql as $f$
declare v record; m record; z record; v_id uuid;
begin
  perform tests.texte();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person('Mitglied') limit 1;
  perform tests.zustimmen(m.person_id);

  perform tests.act_as(v.auth_id);
  select * into z from public.rechtstexte_uebersicht() where code = 't_satzung';
  return next is(array[z.fassung::text, z.aktiv::text, z.zustimmungen::text, z.aenderbar::text],
    array['1', 'true', '1', 'false'], 'Mit einer Zustimmung ist die Fassung nicht mehr änderbar');
  return next throws_ok(format($$ select public.rechtstext_aendern(%L, 'Neu', 'Neu') $$, z.id),
    '23514', null, 'rechtstext_aendern sieht das genauso');

  v_id := public.rechtstext_anlegen('t_satzung', 'Testsatzung', 'Zweite Fassung');
  return next is(
    (select array_agg(array[r.fassung::text, r.aktiv::text, r.zustimmungen::text, r.aenderbar::text] order by r.reihe)
       from (select u.*, row_number() over () as reihe from public.rechtstexte_uebersicht() u) r
      where r.code = 't_satzung'),
    array[array['2', 'true', '0', 'true'], array['1', 'false', '1', 'false']],
    'Die neue Fassung steht vor der alten, ist aktiv und änderbar');
  return next lives_ok(format($$ select public.rechtstext_aendern(%L, 'Testsatzung', 'Ohne Tippfehler') $$, v_id),
    'Solange niemand zugestimmt hat, geht Ändern');
  return next is((select text_md from public.rechtstexte_uebersicht() where id = v_id), 'Ohne Tippfehler',
    'Die Übersicht liefert den geänderten Text');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_lesewege_rechtstexte_rechte()
returns setof text language plpgsql as $f$
declare m record; pw record;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;

  perform tests.act_as(m.auth_id);
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht für Mitglieder');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(pw.auth_id);
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht für den Platzwart');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select * from public.rechtstexte_uebersicht() $$, '42501', null, 'Nicht ohne Anmeldung');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Akte: Partner und Pfand
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_akte_partner()
returns setof text language plpgsql as $f$
declare v record; a record; b record; t record; v_ma uuid; v_mb uuid; v_g uuid;
begin
  select * into t from tests.paarart() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_ma := tests.mitgliedschaft(a.person_id);
  v_mb := tests.mitgliedschaft(b.person_id);

  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner', 'null'::jsonb,
    'Ohne Gemeinschaft kein Partner');

  perform tests.act_as(v.auth_id);
  v_g := public.beitragsgemeinschaft_bilden(v_ma, v_mb, t.paar);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner',
    jsonb_build_object('person_id', b.person_id, 'mitgliedschaft_id', v_mb, 'name', private.person_name(b.person_id)),
    'Die Akte nennt die andere Person');
  return next is(tests.akte_mitgliedschaft(v.auth_id, b.person_id) -> 'partner' ->> 'person_id', a.person_id::text,
    'und umgekehrt');

  perform tests.act_as(v.auth_id);
  perform public.beitragsgemeinschaft_aufloesen(v_g);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'partner', 'null'::jsonb,
    'Nach dem Auflösen kein Partner mehr');
end; $f$;

create or replace function tests.test_lesewege_akte_pfand()
returns setof text language plpgsql as $f$
declare v record; a record; v_m uuid; v_f uuid;
begin
  perform tests.setze('schluessel.pfand_cent', '3500'::jsonb);
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_m := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  return next is(public.person_akte(a.person_id) ->> 'pfand_cent', '3500', 'Die Akte nennt den Betrag aus der Einstellung');
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'pfand_stand', 'null'::jsonb,
    'Ohne Pfandforderung kein Stand');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, true);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) ->> 'pfand_stand', 'offen',
    'Mit dem Schlüssel entsteht ein offenes Pfand');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, false);
  perform set_config('role', 'postgres', true);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) -> 'pfand_stand', 'null'::jsonb,
    'Storniertes Pfand zählt nicht');

  perform tests.act_as(v.auth_id);
  perform public.schluessel_setzen(v_m, true);
  perform set_config('role', 'postgres', true);
  select id into v_f from public.forderungen
   where mitgliedschaft_id = v_m and art = 'schluesselpfand' and storniert_am is null;
  perform tests.bezahlen(v_f);
  return next is(tests.akte_mitgliedschaft(v.auth_id, a.person_id) ->> 'pfand_stand', 'bezahlt',
    'Bezahltes Pfand steht als bezahlt in der Akte');
end; $f$;

-- ---------------------------------------------------------------------------
-- Forderung: zahlung_zuruecknehmbar
-- ---------------------------------------------------------------------------

create or replace function tests.test_lesewege_zahlung_zuruecknehmbar()
returns setof text language plpgsql as $f$
declare v record; a record; v_f uuid; v_e uuid; v_s uuid; v_l uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_f := tests.forderung(a.person_id);
  v_e := tests.forderung(a.person_id);
  v_s := tests.forderung(a.person_id);
  select forderung_id into v_l from tests.mit_mandat('Bert', 1);
  perform tests.eingezogen(tests.einzug());

  perform tests.act_as(v.auth_id);
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Offen: nichts zurückzunehmen');
  perform public.zahlung_erfassen(v_f, 'bar');
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'true'::jsonb, 'Von Hand bezahlt: ja');
  perform public.zahlung_zuruecknehmen(v_f, 'Verklickt');
  return next is(public.forderung_akte(v_f) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Danach ist sie wieder offen: nein');
  perform public.forderung_erlassen(v_e, 'Härtefall');
  return next is(public.forderung_akte(v_e) -> 'zahlung_zuruecknehmbar', 'true'::jsonb, 'Erlassen: ja');
  perform public.forderung_stornieren(v_s, 'Falsch');
  return next is(public.forderung_akte(v_s) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Storniert: nein');
  return next is(public.forderung_akte(v_l) -> 'zahlung_zuruecknehmbar', 'false'::jsonb, 'Aus einer Lastschrift: nein');
  return next throws_ok(format($$ select public.zahlung_zuruecknehmen(%L, 'x') $$, v_l),
    '23514', null, 'zahlung_zuruecknehmen sieht das genauso');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu den Lesewegen der Verwaltung sind eingespielt');
select * from extensions.finish();
