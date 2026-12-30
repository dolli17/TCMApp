-- ===========================================================================
-- Lesewege der Belegungen (Migration 20270101003700_belegungen_lesewege.sql)
--
-- Die Regeln selbst prüfen 16_buchungen, 17_mitspieler_suche und
-- 35_namen_sichtbar. Hier steht, was beim Beschleunigen leicht kippt:
-- Plan, offene Spiele und die Helfer der Policies sagen dasselbe, und die Grenzen der
-- Zeiträume (Mitternacht, jetzt, leeres Fenster, Zeitumstellung).
-- ===========================================================================

/**
 * Plan und offene Spiele zeigen genau das, was die Policies erlauben:
 * dieselben Belegungen, Namen und Suchen. Alle fragen heute
 * private.belegungen_sicht; der Test fällt, wenn jemand eine Stelle allein
 * ändert. Ob die Regel selbst stimmt, prüfen 16, 17 und 35.
 */
create or replace function tests.test_plan_wie_policies()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; stark record; pw record; vs record; v_platz uuid := tests.platz();
        v_ids uuid[]; v_suche uuid; v_voll uuid; v_namen boolean; v_wer record; v_falsch text; v_storno uuid;
begin
  select * into a from tests.spieler('LK 10', 'weiblich') limit 1;
  select * into b from tests.spieler('LK 10', 'maennlich') limit 1;
  select * into fremd from tests.spieler(null, 'maennlich') limit 1;
  select * into stark from tests.spieler('LK 6', 'weiblich') limit 1;
  select * into pw from tests.spieler(null, null, 'platzwart') limit 1;
  select * into vs from tests.spieler(null, null, 'vorstand') limit 1;
  v_suche := tests.suche(a.auth_id, v_platz, tests.slot(2, 8), 5, 8, 'weiblich', array[b.person_id]);
  v_voll := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'einzel', array[b.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_voll;
  v_storno := tests.buchung(v_platz, tests.slot(2, 12), a.person_id, 'einzel', array[b.person_id]);
  update public.belegungen set storniert_am = now() where id = v_storno;
  v_ids := array[v_suche, v_voll, v_storno,
    tests.suche(a.auth_id, v_platz, tests.slot(2, 14), null, null, null),
    tests.buchung(v_platz, tests.slot(2, 16), a.person_id, 'doppel', array[b.person_id], array['Gast Eins']),
    tests.sperrung(v_platz, tests.slot(2, 18), tests.slot(2, 20), 'training'),
    tests.buchung(v_platz, tests.slot(-20, 10), a.person_id, 'einzel', array[b.person_id]),
    tests.buchung(v_platz, tests.slot(-3, 10), a.person_id, 'einzel', array[b.person_id])];

  foreach v_namen in array array[true, false] loop
    perform tests.setze('buchung.namen_sichtbar', to_jsonb(v_namen));
    for v_wer in select * from (values ('Bucher', a.auth_id), ('Mitspieler', b.auth_id), ('Fremder', fremd.auth_id),
                                       ('Passende', stark.auth_id), ('Platzwart', pw.auth_id), ('Vorstand', vs.auth_id)) w(name, auth_id) loop
      perform tests.als(v_wer.auth_id);
      select string_agg(g.id::text, ', ') into v_falsch
      from public.belegungen g
      left join (select t.* from (values (2), (-3), (-20)) d(tag)
                 cross join lateral public.tagesplan(private.heute() + d.tag) t) p on p.belegung_id = g.id
      left join public.offene_spiele() o on o.belegung_id = g.id
      where g.id = any (v_ids)
        and ((p.belegung_id is not null) is distinct from (g.storniert_am is null and private.belegung_sichtbar(g.id))
             or (o.belegung_id is not null) is distinct from coalesce(p.sucht_mitspieler and p.frei > 0, false)
             or (p.belegung_id is not null
                 and (coalesce(p.bucher_id is not null, false)
                        is distinct from (g.person_id is not null and private.belegung_namen_sichtbar(g.id))
                      or (p.bucher_id is null and (p.bucher_name is not null or cardinality(p.spieler) > 0
                                                   or cardinality(p.spieler_ids) > 0 or cardinality(p.gaeste) > 0)))));
      return next is(v_falsch, null, format('Plan, offene Spiele und Policies stimmen überein (%s, Namen %s)',
        v_wer.name, case when v_namen then 'an' else 'aus' end));
    end loop;
  end loop;
end; $f$;

/** Was genau um Mitternacht endet, gehört zum Vortag; meine_buchungen zählt es am neuen Tag noch dazu. */
create or replace function tests.test_belegung_endet_um_mitternacht()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_heute date := private.heute();
begin
  select * into a from tests.person() limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(-1, 23), a.person_id);
  perform tests.act_as(a.auth_id);
  return next ok(exists (select 1 from public.tagesplan(v_heute - 1) where belegung_id = v_id),
    'Der Plan zeigt sie am Tag, an dem sie beginnt');
  return next ok(not exists (select 1 from public.tagesplan(v_heute) where belegung_id = v_id),
    'nicht am nächsten');
  return next ok(exists (select 1 from public.meine_buchungen() where belegung_id = v_id),
    'meine_buchungen ab heute enthält sie noch');
  return next ok(not exists (select 1 from public.meine_buchungen(v_heute + 1) where belegung_id = v_id),
    'ab morgen nicht mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Was genau jetzt endet, ist nicht mehr offen: Kontingent und Platzübersicht. */
create or replace function tests.test_belegung_endet_jetzt()
returns setof text language plpgsql as $f$
declare a record; b record; vs record; v_platz uuid := tests.platz(); v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  v_id := tests.buchung(v_platz, now() - interval '1 hour', a.person_id, 'einzel', array[b.person_id]);
  perform tests.als(vs.auth_id);
  return next is(private.offene_buchungen(a.person_id), 0, 'Endet jetzt: zählt beim Bucher nicht');
  return next is((select offene_belegungen from public.plaetze_uebersicht() where id = v_platz), 0, 'und nicht am Platz');
  update public.belegungen set zeit = tstzrange(lower(zeit), now() + interval '1 second', '[)') where id = v_id;
  return next is(private.offene_buchungen(a.person_id), 1, 'Endet gleich: zählt beim Bucher');
  return next is(private.offene_buchungen(b.person_id), 1, 'beim Mitspieler');
  return next is((select offene_belegungen from public.plaetze_uebersicht() where id = v_platz), 1, 'und am Platz');
end; $f$;

/** Ein leeres Fenster ist kein Fehler, und ein Beginn in der Vergangenheit bringt nichts Vergangenes. */
create or replace function tests.test_offene_spiele_fenster()
returns setof text language plpgsql as $f$
declare a record; m record; v_id uuid; v_nacht uuid; v_heute date := private.heute();
begin
  select * into a from tests.person() limit 1;
  select * into m from tests.person() limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), null, null, null);
  v_nacht := tests.buchung(tests.platz(), tests.slot(3, 23) + interval '30 minutes', a.person_id, 'doppel');
  update public.belegungen set sucht_mitspieler = true where id = v_nacht;
  perform tests.act_as(m.auth_id);
  return next is((select count(*)::integer from public.offene_spiele(v_heute + 5, v_heute + 1)), 0, 'Ende vor Beginn: keine Zeile, kein Fehler');
  return next is((select count(*)::integer from public.offene_spiele(null, v_heute - 1)), 0, 'Ende gestern: ebenso');
  return next ok(exists (select 1 from public.offene_spiele(v_heute - 10, v_heute + 2) where belegung_id = v_id),
    'Beginn in der Vergangenheit: das künftige Spiel ist dabei');
  return next ok(not exists (select 1 from public.offene_spiele(v_heute, v_heute + 1) where belegung_id = v_id), 'Das Ende begrenzt den Spielbeginn');
  return next ok(not exists (select 1 from public.offene_spiele(v_heute + 3) where belegung_id = v_id), 'der Beginn auch');
  return next ok(exists (select 1 from public.offene_spiele(v_heute + 3, v_heute + 3) where belegung_id = v_nacht), 'Ein Spiel über Mitternacht zählt am Tag, an dem es beginnt');
  return next ok(not exists (select 1 from public.offene_spiele(v_heute + 4, v_heute + 4) where belegung_id = v_nacht), 'nicht am nächsten');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Tage mit 25 und 23 Stunden: Der Plan reicht von Mitternacht bis Mitternacht in Berlin. */
create or replace function tests.test_tagesplan_zeitumstellung()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); v_tag date; v_erste uuid; v_letzte uuid; v_danach uuid;
begin
  select * into a from tests.person() limit 1;
  foreach v_tag in array array[date '2030-10-27', date '2030-03-31'] loop
    v_erste := tests.buchung(v_platz, v_tag::timestamp at time zone 'Europe/Berlin', a.person_id);
    v_letzte := tests.buchung(v_platz, (v_tag + time '23:00') at time zone 'Europe/Berlin', a.person_id);
    v_danach := tests.buchung(v_platz, (v_tag + 1)::timestamp at time zone 'Europe/Berlin', a.person_id);
    perform tests.act_as(a.auth_id);
    return next is((select array_agg(belegung_id order by beginn) from public.tagesplan(v_tag) where platz_id = v_platz),
      array[v_erste, v_letzte], format('%s: erste und letzte Stunde, nicht der nächste Tag', v_tag));
    perform set_config('role', 'postgres', true);
  end loop;
end; $f$;

/** Die Akte zeigt höchstens 120 Buchungen, und zwar die jüngsten. */
create or replace function tests.test_person_belegungen_hoechstens_120()
returns setof text language plpgsql as $f$
declare a record; b record; vs record; v_platz uuid := tests.platz(); v_alt uuid; v_neu uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  v_alt := tests.buchung(v_platz, tests.slot(-200, 10), a.person_id);
  perform tests.buchung(v_platz, tests.slot(-g, 10), a.person_id) from generate_series(1, 119) g;
  v_neu := tests.buchung(v_platz, tests.slot(1, 10), b.person_id, 'einzel', array[a.person_id]);
  perform tests.act_as(vs.auth_id);
  return next is((select row(count(*), bool_or(belegung_id = v_neu), bool_or(belegung_id = v_alt))::text
                    from public.person_belegungen(a.person_id)), '(120,t,f)', '120 Zeilen: die jüngste ist dabei, die älteste nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu den Lesewegen der Belegungen sind eingespielt');
select * from extensions.finish();
