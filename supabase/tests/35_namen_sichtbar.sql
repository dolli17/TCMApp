-- ===========================================================================
-- Namen im Belegungsplan abschaltbar (TCM-120)
--
-- Regel: private.belegung_namen_sichtbar, Migration
-- 20270101003300_namen_sichtbar.sql. Geprüft wird über tagesplan,
-- offene_spiele und die Tabellen direkt, jeweils als die Rolle, die es
-- betrifft; dazu die Einstellung und person_belegungen für die Akte.
-- ===========================================================================

/** Die Zeile des Tagesplans mit den Namensfeldern, wie das Konto sie sieht. */
create or replace function tests.plan_namen(p_auth uuid, p_belegung uuid, p_kopf text default null)
returns table (
  da boolean, bucher_name text, bucher_id uuid, spieler text[], spieler_ids uuid[], gaeste text[],
  art text, frei integer, sucht boolean, sorte public.belegungssorte, titel text, beginn timestamptz
)
language plpgsql as $f$
declare v_tag date;
begin
  select (lower(zeit) at time zone 'Europe/Berlin')::date into v_tag from public.belegungen where id = p_belegung;
  if p_kopf is null then
    perform tests.act_as(p_auth);
  else
    perform tests.act_as_fuer(p_auth, p_kopf);
  end if;
  return query
    select true, t.bucher_name, t.bucher_id, t.spieler, t.spieler_ids, t.gaeste,
           t.art_schluessel, t.frei, t.sucht_mitspieler, t.sorte, t.titel, t.beginn
    from public.tagesplan(v_tag) t where t.belegung_id = p_belegung;
  perform set_config('role', 'postgres', true);
end; $f$;

/** Sieht das Konto im Plan die Namen der Belegung? */
create or replace function tests.sieht_namen(p_auth uuid, p_belegung uuid, p_kopf text default null)
returns boolean language plpgsql as $f$
declare v record;
begin
  select * into v from tests.plan_namen(p_auth, p_belegung, p_kopf);
  -- Fehlt die Zeile im Plan ganz, ist das kein „Namen verborgen“: null,
  -- damit ok(not …) dann scheitert.
  if v.da is not true then
    return null;
  end if;
  return v.bucher_id is not null and v.bucher_name is not null;
end; $f$;

/** Namen aus und eine Buchung mit Mitspieler und Gast. */
create or replace function tests.namen_aus()
returns void language sql as $f$
  select tests.setze('buchung.namen_sichtbar', 'false'::jsonb);
$f$;

-- ---------------------------------------------------------------------------
-- Einstellung
-- ---------------------------------------------------------------------------

create or replace function tests.test_namen_einstellung()
returns setof text language plpgsql as $f$
declare m record; pw record; vs record;
begin
  return next is((select row(wert, art, nur_verwaltung)::text from public.einstellungen where schluessel = 'buchung.namen_sichtbar'),
    row('true'::jsonb, 'wahrheitswert', false)::text, 'Die Einstellung steht an und ist für Mitglieder lesbar');

  select * into m from tests.person() limit 1;
  perform tests.act_as(m.auth_id);
  return next is((select wert from public.einstellungen where schluessel = 'buchung.namen_sichtbar'), 'true'::jsonb,
    'Ein Mitglied liest sie');
  perform set_config('role', 'postgres', true);

  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  perform tests.act_as(pw.auth_id);
  return next throws_ok($$select public.einstellungen_setzen('{"buchung.namen_sichtbar": false}'::jsonb)$$,
    '42501', null, 'Der Platzwart darf sie nicht ändern');
  perform set_config('role', 'postgres', true);

  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(vs.auth_id);
  return next is(public.einstellungen_setzen('{"buchung.namen_sichtbar": false}'::jsonb), 1, 'Der Vorstand schon');
  return next throws_ok($$select public.einstellungen_setzen('{"buchung.namen_sichtbar": "nein"}'::jsonb)$$,
    '22023', null, 'nur mit einem Wahrheitswert');
  perform set_config('role', 'postgres', true);
  return next is((select wert from public.einstellungen where schluessel = 'buchung.namen_sichtbar'), 'false'::jsonb,
    'Danach steht sie auf aus');
end; $f$;

-- ---------------------------------------------------------------------------
-- tagesplan
-- ---------------------------------------------------------------------------

create or replace function tests.test_namen_an_wie_bisher()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; v_id uuid; v record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id, 'doppel', array[b.person_id], array['Gast Eins']);

  select * into v from tests.plan_namen(fremd.auth_id, v_id);
  return next is(v.bucher_name, tests.name(a.person_id), 'Einstellung an: Ein fremdes Mitglied sieht den Bucher');
  return next is(v.bucher_id, a.person_id, 'samt Id');
  return next is(v.spieler_ids, array[b.person_id], 'die Mitspieler');
  return next is(v.gaeste, array['Gast Eins'], 'und die Gäste');
  return next is(cardinality(v.spieler), 2, 'spieler nennt Mitspieler und Gast');
end; $f$;

create or replace function tests.test_namen_aus_fremdes_mitglied()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; v_id uuid; v_platz uuid := tests.platz(); v record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'doppel', array[b.person_id], array['Gast Eins']);
  perform tests.namen_aus();

  select * into v from tests.plan_namen(fremd.auth_id, v_id);
  return next is(v.da, true, 'Einstellung aus: Die Buchung steht weiter im Plan');
  return next is(v.bucher_name, null, 'ohne Bucher');
  return next is(v.bucher_id, null, 'ohne Id des Buchers');
  return next is(v.spieler, '{}'::text[], 'ohne Mitspieler');
  return next is(v.spieler_ids, '{}'::uuid[], 'ohne ihre Ids');
  return next is(v.gaeste, '{}'::text[], 'ohne Gäste');
  return next is(v.sorte, 'buchung'::public.belegungssorte, 'Die Sorte bleibt');
  return next is(v.art, 'doppel', 'die Art');
  return next is(v.beginn, tests.slot(2, 10), 'die Zeit');
  return next is(v.frei, 1, 'und die freien Plätze (vier minus Bucher, Mitspieler und Gast)');
  return next is(v.sucht, false, 'Sie sucht nicht');
end; $f$;

create or replace function tests.test_namen_aus_beteiligte_sehen_alles()
returns setof text language plpgsql as $f$
declare a record; b record; el record; k record; el2 record; k2 record; fremd record;
        v_platz uuid := tests.platz(); v_id uuid; v_kind uuid; v record;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  -- Die Eltern sind selbst Mitglied: tagesplan verlangt das ohne Kopf.
  select * into el from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(el.person_id) limit 1;
  select * into el2 from tests.person('Elternteil') limit 1;
  select * into k2 from tests.kind(el2.person_id) limit 1;
  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'doppel', array[b.person_id, k2.person_id], array['Gast Eins']);
  v_kind := tests.buchung(v_platz, tests.slot(2, 12), k.person_id, 'einzel', array[fremd.person_id]);
  perform tests.namen_aus();

  select * into v from tests.plan_namen(a.auth_id, v_id);
  return next is(v.bucher_id, a.person_id, 'Der Bucher sieht sich');
  return next is((select array_agg(x order by x) from unnest(v.spieler_ids) x),
                 (select array_agg(x order by x) from unnest(array[b.person_id, k2.person_id]) x),
    'und alle Mitspieler');
  return next is(v.gaeste, array['Gast Eins'], 'und den Gast');

  select * into v from tests.plan_namen(b.auth_id, v_id);
  return next is(v.bucher_id, a.person_id, 'Ein Mitspieler sieht den Bucher');
  return next is(cardinality(v.spieler_ids), 2, 'und die anderen Mitspieler');
  return next is(v.gaeste, array['Gast Eins'], 'und den Gast');

  return next ok(tests.sieht_namen(el2.auth_id, v_id), 'Der Elternteil eines mitspielenden Kindes sieht die Namen');
  return next ok(tests.sieht_namen(el2.auth_id, v_id, k2.person_id::text), 'auch mit dem Kopf des Kindes');
  return next ok(tests.sieht_namen(el.auth_id, v_kind), 'Der Elternteil des buchenden Kindes sieht die Namen');
  select * into v from tests.plan_namen(el.auth_id, v_kind);
  return next is(v.spieler_ids, array[fremd.person_id], 'samt Mitspieler des Kindes');
  return next ok(not tests.sieht_namen(el.auth_id, v_id), 'Die Buchung ohne sein Kind sieht er ohne Namen');
  return next ok(not tests.sieht_namen(fremd.auth_id, v_id), 'Ein fremdes Mitglied sieht keine');
end; $f$;

create or replace function tests.test_namen_aus_platzverwaltung_sieht_alles()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; vs record; aa record; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into aa from tests.person('Admin', 'app_admin') limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id, 'einzel', array[b.person_id]);
  perform tests.namen_aus();

  return next ok(tests.sieht_namen(pw.auth_id, v_id), 'Der Platzwart sieht die Namen');
  return next ok(tests.sieht_namen(vs.auth_id, v_id), 'der Vorstand');
  return next ok(tests.sieht_namen(aa.auth_id, v_id), 'ein App Admin');
  return next is((select spieler_ids from tests.plan_namen(pw.auth_id, v_id)), array[b.person_id], 'samt Mitspielern');
end; $f$;

create or replace function tests.test_namen_aus_sperrung_und_training()
returns setof text language plpgsql as $f$
declare m record; v_platz uuid := tests.platz(); v_sp uuid; v_tr uuid; v record;
begin
  select * into m from tests.person() limit 1;
  v_sp := tests.sperrung(v_platz, tests.slot(2, 8), tests.slot(2, 9));
  v_tr := tests.sperrung(v_platz, tests.slot(2, 9), tests.slot(2, 10), 'training');
  update public.belegungen set titel = 'Training Jugend' where id = v_tr;
  perform tests.namen_aus();

  select * into v from tests.plan_namen(m.auth_id, v_sp);
  return next is(row(v.sorte, v.art, v.titel)::text, row('sperrung'::public.belegungssorte, 'platzpflege', 'Testsperrung')::text,
    'Einstellung aus: Eine Sperrung behält Art und Titel');
  select * into v from tests.plan_namen(m.auth_id, v_tr);
  return next is(row(v.sorte, v.art, v.titel)::text, row('sperrung'::public.belegungssorte, 'training', 'Training Jugend')::text,
    'ein Training auch');
  perform tests.act_as(m.auth_id);
  return next ok(private.belegung_namen_sichtbar(v_tr), 'Keine Buchung: Die Regel lässt sie durch');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Suche nach Mitspielern
-- ---------------------------------------------------------------------------

create or replace function tests.test_namen_aus_suche()
returns setof text language plpgsql as $f$
declare a record; b record; passt record; zu_schwach record; dritter record; vierter record; v_id uuid; v record;
        n_a text; n_b text; v_zeit tstzrange;
begin
  select * into a from tests.spieler('LK 10') limit 1;
  select * into b from tests.spieler('LK 10') limit 1;
  select * into passt from tests.spieler('LK 12') limit 1;
  select * into zu_schwach from tests.spieler('LK 22') limit 1;
  select * into dritter from tests.spieler('LK 11') limit 1;
  select * into vierter from tests.spieler('LK 9') limit 1;
  n_a := tests.name(a.person_id);
  n_b := tests.name(b.person_id);
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), 8, 15, null, array[b.person_id]);
  perform tests.namen_aus();

  select * into v from tests.plan_namen(passt.auth_id, v_id);
  return next is(v.sucht, true, 'Ein passendes Mitglied sieht die Suche');
  return next is(v.bucher_id, a.person_id, 'und im Plan die Namen');
  return next is(v.spieler_ids, array[b.person_id], 'samt Mitspielern');
  perform tests.act_as(passt.auth_id);
  return next is((select row(o.bucher_id, o.bucher_name, o.spieler)::text from public.offene_spiele() o where o.belegung_id = v_id),
    row(a.person_id, n_a, array[n_b])::text,
    'und unter den offenen Spielen');
  perform set_config('role', 'postgres', true);

  return next ok(not tests.sieht_namen(zu_schwach.auth_id, v_id), 'Wer nicht zum Filter passt, sieht im Plan keine Namen');
  perform tests.act_as(zu_schwach.auth_id);
  return next is((select count(*)::integer from public.offene_spiele() o where o.belegung_id = v_id), 0,
    'und das Spiel nicht unter den offenen Spielen');
  perform set_config('role', 'postgres', true);

  -- Hat das Spiel begonnen, kann niemand mehr mitspielen: keine Namen mehr,
  -- auch nicht über offene_spiele mit einem Tag in der Vergangenheit.
  select zeit into v_zeit from public.belegungen where id = v_id;
  update public.belegungen set zeit = tstzrange(now() - interval '30 minutes', now() + interval '30 minutes', '[)')
   where id = v_id;
  return next ok(not tests.sieht_namen(passt.auth_id, v_id), 'Hat das Spiel begonnen, sieht das passende Mitglied keine Namen mehr');
  return next ok(tests.sieht_namen(b.auth_id, v_id), 'der Mitspieler weiter');
  perform tests.act_as(passt.auth_id);
  return next is((select count(*)::integer from public.offene_spiele(current_date - 1, current_date + 1) o where o.belegung_id = v_id), 0,
    'und offene_spiele liefert es auch mit einem Beginn in der Vergangenheit nicht');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id), 0,
    'und die Tabelle mitspieler auch nicht');
  perform set_config('role', 'postgres', true);
  update public.belegungen set zeit = v_zeit where id = v_id;

  -- Das Spiel wird voll: Die Suche endet von selbst, die Namen verschwinden.
  perform tests.act_as(dritter.auth_id);
  perform public.buchung_mitspielen(v_id);
  perform set_config('role', 'postgres', true);
  return next ok(tests.sieht_namen(passt.auth_id, v_id), 'Mit einem freien Platz sieht das passende Mitglied die Namen weiter');
  perform tests.act_as(vierter.auth_id);
  perform public.buchung_mitspielen(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), false, 'Mit vier ist das Spiel voll');
  return next ok(tests.sieht_namen(dritter.auth_id, v_id), 'Wer beigetreten ist, sieht die Namen');
  return next ok(not tests.sieht_namen(passt.auth_id, v_id), 'Ist das Spiel voll, sieht das passende Mitglied keine mehr');

  -- Auch wenn die Suche an einem vollen Spiel stehen bliebe.
  update public.belegungen set sucht_mitspieler = true where id = v_id;
  return next ok(not tests.sieht_namen(passt.auth_id, v_id), 'auch nicht, wenn die Suche an einem vollen Spiel stünde');
  select * into v from tests.plan_namen(passt.auth_id, v_id);
  return next is(v.sucht, false, 'und der Plan zeigt dort keine Suche ohne Namen');
  perform tests.act_as(passt.auth_id);
  return next is((select count(*)::integer from public.offene_spiele() o where o.belegung_id = v_id), 0,
    'Ein volles Spiel steht nicht unter den offenen Spielen');
  perform set_config('role', 'postgres', true);
end; $f$;

/**
 * offene_spiele liefert jedem Betrachter nur, was er nach der Regel mit Namen
 * sehen darf: in jedem Zweig ihrer Bedingung (Bucher, Mitspieler,
 * Platzverwaltung, passt zur Suche) gilt belegung_namen_sichtbar.
 */
create or replace function tests.test_namen_aus_offene_spiele_nur_mit_recht()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; el record; k record; m record; v_platz uuid := tests.platz();
        v_falsch integer; v_auth uuid; v_kopf text;
begin
  select * into a from tests.spieler('LK 10') limit 1;
  select * into b from tests.spieler('LK 10') limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into el from tests.person('Elternteil') limit 1;
  select * into k from tests.kind(el.person_id) limit 1;
  select * into m from tests.spieler('LK 12', 'weiblich') limit 1;
  perform tests.suche(a.auth_id, v_platz, tests.slot(2, 8), null, null, null, array[b.person_id]);
  perform tests.suche(a.auth_id, v_platz, tests.slot(2, 10), 1, 5, null, array[b.person_id]);
  perform tests.suche(a.auth_id, v_platz, tests.slot(2, 12), null, null, 'maennlich', array[k.person_id]);
  perform tests.namen_aus();

  for v_auth, v_kopf in
    select x.auth, x.kopf from (values (a.auth_id, null::text), (b.auth_id, null), (pw.auth_id, null),
                                       (el.auth_id, null), (el.auth_id, k.person_id::text), (m.auth_id, null)) x(auth, kopf)
  loop
    if v_kopf is null then perform tests.act_as(v_auth); else perform tests.act_as_fuer(v_auth, v_kopf); end if;
    select count(*)::integer into v_falsch from public.offene_spiele() o
     where not private.belegung_namen_sichtbar(o.belegung_id) or o.bucher_id is null;
    perform set_config('role', 'postgres', true);
    return next is(v_falsch, 0, format('offene_spiele zeigt nur Spiele mit sichtbaren Namen (%s)', coalesce(v_kopf, 'ohne Kopf')));
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- Tabellen direkt
-- ---------------------------------------------------------------------------

create or replace function tests.test_namen_aus_tabellen()
returns setof text language plpgsql as $f$
declare a record; b record; fremd record; v_id uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  v_id := tests.buchung(tests.platz(), tests.slot(2, 10), a.person_id, 'doppel', array[b.person_id], array['Gast Eins']);

  perform tests.act_as(fremd.auth_id);
  return next throws_ok('select person_id from public.belegungen', '42501', null,
    'Einstellung an: person_id auf belegungen liest kein Mitglied');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id), 2,
    'Die Mitspieler liest es bei Einstellung an');
  perform set_config('role', 'postgres', true);

  perform tests.namen_aus();
  perform tests.act_as(fremd.auth_id);
  return next throws_ok('select person_id from public.belegungen', '42501', null, 'Einstellung aus: auch nicht');
  return next is((select count(*)::integer from public.belegungen where id = v_id), 1,
    'Die Zeile der Buchung bleibt sichtbar (für Realtime)');
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id), 0,
    'Keine Zeile aus mitspieler für ein fremdes Mitglied');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id), 2,
    'Der Mitspieler liest die Besetzung weiter');
  return next throws_ok('select person_id from public.belegungen', '42501', null, 'aber auch nicht person_id');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- person_belegungen
-- ---------------------------------------------------------------------------

create or replace function tests.test_person_belegungen()
returns setof text language plpgsql as $f$
declare a record; b record; pw record; vs record; m record; v_platz uuid := tests.platz();
        v_eigen uuid; v_dabei uuid; v_storno uuid; v record; n_b text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into m from tests.person() limit 1;
  n_b := tests.name(b.person_id);
  v_eigen := tests.buchung(v_platz, tests.slot(-2, 10), a.person_id, 'einzel', array[b.person_id]);
  v_dabei := tests.buchung(v_platz, tests.slot(3, 10), b.person_id, 'doppel', array[a.person_id], array['Gast Eins']);
  v_storno := tests.buchung(v_platz, tests.slot(4, 10), a.person_id);
  update public.belegungen set storniert_am = now(), storno_grund = 'privat' where id = v_storno;
  perform tests.namen_aus();

  perform tests.act_as(vs.auth_id);
  return next is((select array_agg(belegung_id order by beginn desc) from public.person_belegungen(a.person_id)),
    array[v_dabei, v_eigen], 'Der Vorstand bekommt die geltenden Buchungen, die jüngsten zuerst');
  select * into v from public.person_belegungen(a.person_id) where belegung_id = v_eigen;
  return next is(row(v.ist_bucher, v.art_schluessel, v.spieler, v.gaeste)::text,
    row(true, 'einzel', array[n_b], '{}'::text[])::text, 'Als Bucher, mit dem Mitspieler');
  select * into v from public.person_belegungen(a.person_id) where belegung_id = v_dabei;
  return next is(row(v.ist_bucher, v.bucher_name, v.spieler, v.gaeste)::text,
    row(false, n_b, array[n_b], array['Gast Eins'])::text,
    'Als Mitspieler, mit dem Bucher unter den anderen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(pw.auth_id);
  return next is((select count(*)::integer from public.person_belegungen(a.person_id)), 2, 'Der Platzwart auch');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(m.auth_id);
  return next throws_ok(format('select * from public.person_belegungen(%L)', a.person_id), '42501', null,
    'Ein Mitglied wird abgelehnt');
  return next throws_ok(format('select * from public.person_belegungen(%L)', m.person_id), '42501', null,
    'auch für sich selbst');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu den Namen in der Belegung sind eingespielt');
select * from extensions.finish();
