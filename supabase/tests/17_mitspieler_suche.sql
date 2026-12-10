-- ===========================================================================
-- Mitspieler und Suche (Spezifikation Paket 5, Abschnitte 4.4 und 4.5,
-- buchung_mitspielen, offene_spiele, „spielt schon“)
--
-- Pflichtpunkte aus Abschnitt 8:
--    9  Suche ausschalten bei zu wenigen Spielern: test_suche_ausschalten_mindestbesetzung
--
-- Übernommen aus alt/03_rpc_bookings.sql (Mitspieler tauschen),
-- alt/05_meine_buchungen.sql (Nachricht beim Tausch), alt/06_mitspieler_gesucht.sql
-- (ohne Gastgebühr, die steht in 19), alt/19_doppelbelegung.sql (ohne
-- Verschieben, das steht in 18), alt/43_security_audit.sql (Mengengrenze der
-- Besetzung) und alt/44_suche_filter.sql.
-- ===========================================================================

/** Ein Mitglied mit LK und Geschlecht. */
create or replace function tests.spieler(
  p_lk text default null, p_geschlecht public.geschlecht default null, p_rolle public.rolle default null
)
returns table (person_id uuid, auth_id uuid)
language plpgsql as $f$
#variable_conflict use_column
declare v record;
begin
  select * into v from tests.person('Spieler', p_rolle) limit 1;
  update public.personen set lk = p_lk, geschlecht = p_geschlecht where id = v.person_id;
  return query select v.person_id, v.auth_id;
end; $f$;

/** Ein Doppel mit Suche, angelegt über die RPC. */
create or replace function tests.suche(
  p_auth uuid, p_platz uuid, p_beginn timestamptz,
  p_von numeric, p_bis numeric, p_fuer text, p_mitspieler uuid[] default '{}'
)
returns uuid language plpgsql as $f$
declare v uuid;
begin
  perform tests.act_as(p_auth);
  v := public.buchung_anlegen(p_platz, p_beginn, 'doppel', p_mitspieler, '{}'::text[], true, p_von, p_bis, p_fuer);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** Ob die Person die Suche unter offene_spiele sieht. */
create or replace function tests.sieht(p_auth uuid, p_belegung uuid)
returns boolean language plpgsql as $f$
declare v boolean;
begin
  perform tests.act_as(p_auth);
  select exists (select 1 from public.offene_spiele() o where o.belegung_id = p_belegung) into v;
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** Die Zeile des Tagesplans, wie die Person sie sieht. */
create or replace function tests.plan_zeile(p_auth uuid, p_belegung uuid)
returns table (da boolean, sucht boolean, lk_von numeric, lk_bis numeric, fuer public.geschlecht, frei integer, bin_dabei boolean)
language plpgsql as $f$
declare v_tag date;
begin
  select (lower(zeit) at time zone 'Europe/Berlin')::date into v_tag from public.belegungen where id = p_belegung;
  perform tests.act_as(p_auth);
  return query
    select true, t.sucht_mitspieler, t.suche_lk_von, t.suche_lk_bis, t.suche_fuer, t.frei, t.bin_dabei
    from public.tagesplan(v_tag) t where t.belegung_id = p_belegung;
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- buchung_mitspielen (alt/06_mitspieler_gesucht.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mitspielen_traegt_ein_und_meldet()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_id uuid; n_c text; v_text text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  n_c := tests.name(c.person_id);
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), null, null, null, array[b.person_id]);

  perform tests.act_as(c.auth_id);
  return next lives_ok(format('select public.buchung_mitspielen(%L)', v_id), 'Ein anderes Mitglied kann beitreten');
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_id), '22023', 'Du bist schon dabei.', 'Ein zweites Mal geht nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_id), '22023', 'Es ist deine eigene Buchung.', 'Der Bucher tritt nicht bei');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id and person_id = c.person_id), 1,
    'Er steht danach in der Besetzung');
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), true, 'Mit drei von vier bleibt die Suche');
  select text into v_text from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'mitspieler_dazu';
  return next is(v_text, format('%s hat sich für %s eingetragen.', n_c, private.belegung_text(v_id)), 'Der Bucher wird benachrichtigt');
end; $f$;

create or replace function tests.test_mitspielen_nur_wenn_gesucht()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; e record; v_id uuid; v_voll uuid; v_lauf uuid; v_platz uuid := tests.platz();
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into e from tests.person() limit 1;
  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'einzel', array[b.person_id]);
  v_voll := tests.suche(a.auth_id, v_platz, tests.slot(2, 12), null, null, null, array[b.person_id, c.person_id]);
  v_lauf := tests.buchung(v_platz, date_trunc('minute', now()) - interval '10 minutes', a.person_id, 'doppel', array[b.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_lauf;

  perform tests.act_as(c.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_id),
    '23514', 'Für diese Buchung werden keine Mitspieler gesucht.', 'Ohne Suche kommt niemand in eine fremde Buchung');
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_lauf),
    '23514', 'Die Spielzeit hat bereits begonnen.', 'nach Spielbeginn auch nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(d.auth_id);
  perform public.buchung_mitspielen(v_voll);
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_voll), false,
    'Die volle Buchung sucht von selbst keine Mitspieler mehr');
  perform tests.act_as(e.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_voll), '23514', null, 'In eine volle Buchung kommt niemand mehr');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.4 buchung_suche_setzen
-- ---------------------------------------------------------------------------

create or replace function tests.test_suche_setzen_nur_der_bucher()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v_id uuid; v_lauf uuid; v_platz uuid := tests.platz();
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  v_id := tests.buchung(v_platz, tests.slot(2, 10), a.person_id, 'doppel', array[b.person_id, c.person_id]);
  v_lauf := tests.buchung(v_platz, date_trunc('minute', now()) - interval '10 minutes', a.person_id, 'doppel', array[b.person_id, c.person_id]);

  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.buchung_suche_setzen(%L, true)', v_id),
    '42501', 'Nur der Bucher kann Mitspieler suchen.', 'Ein Mitspieler kann die Buchung nicht ausschreiben');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_suche_setzen(%L, true)', v_id), 'Der Bucher schon');
  return next throws_ok(format('select public.buchung_suche_setzen(%L, true)', v_lauf),
    '23514', 'Die Spielzeit hat bereits begonnen.', 'nach Spielbeginn nicht mehr');
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), true, 'Die Buchung sucht danach');

  perform tests.act_as(d.auth_id);
  return next is((select count(*)::integer from public.offene_spiele() o where o.belegung_id = v_id), 1,
    'und steht in den offenen Spielen');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Pflichtpunkt 9. */
create or replace function tests.test_suche_ausschalten_mindestbesetzung()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_id uuid; v_sperre uuid;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), null, null, null, array[b.person_id]);
  v_sperre := tests.sperrung(tests.platz(), tests.slot(2, 10), tests.slot(2, 12));

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_suche_setzen(%L, false)', v_id),
    '23514', 'Ohne Suche braucht „Doppel“ mindestens 3 Spieler. Trage Mitspieler ein oder storniere die Buchung.',
    'Suche ausschalten bei zu wenigen Spielern wird abgewiesen');
  perform public.buchung_mitspieler_setzen(v_id, array[b.person_id, c.person_id]);
  return next lives_ok(format('select public.buchung_suche_setzen(%L, false)', v_id), 'Mit drei Spielern geht es');
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), false, 'Die Suche ist aus');

  perform tests.act_as((select auth_id from tests.person('Platzwart', 'platzwart') limit 1));
  return next throws_ok(format('select public.buchung_suche_setzen(%L, true)', v_sperre),
    '22023', 'Eine Sperrung sucht keine Mitspieler.', 'Eine Sperrung sucht nicht');
  perform set_config('role', 'postgres', true);
end; $f$;

/** offene_spiele zeigt nur Offenes, mit freien Plätzen (alt/06). */
create or replace function tests.test_offene_spiele()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_offen uuid; v_zu uuid; v_platz uuid := tests.platz(); v_frei integer;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  v_offen := tests.suche(a.auth_id, v_platz, tests.slot(2, 10), null, null, null, array[b.person_id]);
  v_zu := tests.buchung(v_platz, tests.slot(2, 12), a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(c.auth_id);
  return next is((select count(*)::integer from public.offene_spiele() o where o.belegung_id = v_offen), 1,
    'Die Buchung mit Suche steht in den offenen Spielen');
  return next is((select count(*)::integer from public.offene_spiele() o where o.belegung_id = v_zu), 0, 'die ohne nicht');
  select o.frei into v_frei from public.offene_spiele() o where o.belegung_id = v_offen;
  return next is(v_frei, 2, 'Im Doppel sind nach Bucher und Mitspieler zwei Plätze frei');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Suchfilter (alt/44_suche_filter.sql)
-- ---------------------------------------------------------------------------

create or replace function tests.test_suche_lk_zahl()
returns setof text language plpgsql as $f$
begin
  return next is(private.lk_zahl('LK12,3'), 12.3, '„LK12,3“');
  return next is(private.lk_zahl('LK 12.3'), 12.3, '„LK 12.3“');
  return next is(private.lk_zahl('lk7'), 7::numeric, 'klein geschrieben');
  return next is(private.lk_zahl(' 12 '), 12::numeric, 'ganze Zahl mit Leerzeichen');
  return next is(private.lk_zahl('12.3'), 12.3, 'Punkt');
  return next is(private.lk_zahl('1'), 1::numeric, 'Untergrenze 1');
  return next is(private.lk_zahl('25,0'), 25::numeric, 'Obergrenze 25');
  return next is(private.lk_zahl('25,1'), null, 'über 25 ist nicht lesbar');
  return next is(private.lk_zahl('0,9'), null, 'unter 1 ist nicht lesbar');
  return next is(private.lk_zahl('12,34'), null, 'zwei Nachkommastellen sind nicht lesbar');
  return next is(private.lk_zahl('keine'), null, 'Text ist nicht lesbar');
  return next is(private.lk_zahl(''), null, 'leer');
  return next is(private.lk_zahl(null), null, 'null');
end; $f$;

create or replace function tests.test_suche_lk_bereich()
returns setof text language plpgsql as $f$
declare a record; m12 record; m16 record; m10 record; m99 record; m20 record; ohne record; kaputt record; v_id uuid;
begin
  select * into a from tests.spieler('LK14') limit 1;
  select * into m12 from tests.spieler('LK12') limit 1;
  select * into m16 from tests.spieler('LK16') limit 1;
  select * into m10 from tests.spieler('LK10') limit 1;
  select * into m99 from tests.spieler('LK9,9') limit 1;
  select * into m20 from tests.spieler('LK20') limit 1;
  select * into ohne from tests.spieler(null) limit 1;
  select * into kaputt from tests.spieler('weiß nicht') limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), 10, 16, null);

  return next ok(tests.sieht(m12.auth_id, v_id), 'LK im Bereich sieht die Suche');
  return next ok(tests.sieht(m16.auth_id, v_id), 'Obergrenze gehört dazu');
  return next ok(tests.sieht(m10.auth_id, v_id), 'Untergrenze gehört dazu');
  return next ok(not tests.sieht(m99.auth_id, v_id), 'Bessere LK als von sieht sie nicht');
  return next ok(not tests.sieht(m20.auth_id, v_id), 'Schwächere LK als bis sieht sie nicht');
  return next ok(not tests.sieht(ohne.auth_id, v_id), 'Ohne LK und bis < 25 nicht sichtbar');
  return next ok(not tests.sieht(kaputt.auth_id, v_id), 'Nicht lesbare LK zählt wie ohne LK');
end; $f$;

create or replace function tests.test_suche_ohne_lk()
returns setof text language plpgsql as $f$
declare a record; ohne record; v_bis25 uuid; v_offen uuid; v_ab uuid; v_bis uuid; v_platz uuid := tests.platz();
begin
  select * into a from tests.spieler('LK14') limit 1;
  select * into ohne from tests.spieler(null) limit 1;
  v_bis25 := tests.suche(a.auth_id, v_platz, tests.slot(2, 9), 10, 25, null);
  v_offen := tests.suche(a.auth_id, v_platz, tests.slot(2, 11), null, null, null);
  v_ab := tests.suche(a.auth_id, v_platz, tests.slot(2, 13), 10, null, null);
  v_bis := tests.suche(a.auth_id, v_platz, tests.slot(2, 15), null, 20, null);

  return next ok(tests.sieht(ohne.auth_id, v_bis25), 'Ohne LK: bis = 25 ist sichtbar');
  return next ok(tests.sieht(ohne.auth_id, v_offen), 'Ohne LK: ohne Filter sichtbar');
  return next ok(tests.sieht(ohne.auth_id, v_ab), 'Ohne LK: nur von, kein bis, sichtbar');
  return next ok(not tests.sieht(ohne.auth_id, v_bis), 'Ohne LK: bis < 25 nicht sichtbar');
  return next is((select array[suche_lk_von, suche_lk_bis] from public.belegungen where id = v_bis25),
    array[10, null]::numeric[], 'bis = 25 wird als keine Grenze gespeichert');
  return next ok(private.passt_zur_suche(ohne.person_id, null, 25, null), 'passt_zur_suche: ohne LK und bis = 25');
  return next ok(not private.passt_zur_suche(ohne.person_id, null, 24.9, null), 'passt_zur_suche: ohne LK und bis 24,9');
end; $f$;

create or replace function tests.test_suche_geschlecht()
returns setof text language plpgsql as $f$
declare a record; d record; h record; dv record; o record; v_damen uuid; v_herren uuid; v_alle uuid; v_platz uuid := tests.platz();
begin
  select * into a from tests.spieler(null, 'maennlich') limit 1;
  select * into d from tests.spieler(null, 'weiblich') limit 1;
  select * into h from tests.spieler(null, 'maennlich') limit 1;
  select * into dv from tests.spieler(null, 'divers') limit 1;
  select * into o from tests.spieler(null, null) limit 1;
  v_damen := tests.suche(a.auth_id, v_platz, tests.slot(2, 9), null, null, 'weiblich');
  v_herren := tests.suche(a.auth_id, v_platz, tests.slot(2, 11), null, null, 'maennlich');
  v_alle := tests.suche(a.auth_id, v_platz, tests.slot(2, 13), null, null, null);

  return next ok(tests.sieht(d.auth_id, v_damen), 'Damen-Suche: Dame sieht sie');
  return next ok(tests.sieht(dv.auth_id, v_damen), 'Damen-Suche: divers sieht sie');
  return next ok(not tests.sieht(h.auth_id, v_damen), 'Damen-Suche: Herr sieht sie nicht');
  return next ok(not tests.sieht(o.auth_id, v_damen), 'Damen-Suche: ohne Angabe sieht sie nicht');
  return next ok(tests.sieht(h.auth_id, v_herren), 'Herren-Suche: Herr sieht sie');
  return next ok(tests.sieht(dv.auth_id, v_herren), 'Herren-Suche: divers sieht sie');
  return next ok(not tests.sieht(d.auth_id, v_herren), 'Herren-Suche: Dame sieht sie nicht');
  return next ok(not tests.sieht(o.auth_id, v_herren), 'Herren-Suche: ohne Angabe sieht sie nicht');
  return next ok(tests.sieht(o.auth_id, v_alle), 'Für alle: auch ohne Angabe sichtbar');
  return next ok(tests.sieht(d.auth_id, v_alle), 'Für alle: Dame sieht sie');
end; $f$;

create or replace function tests.test_suche_beteiligte_und_verwaltung()
returns setof text language plpgsql as $f$
declare a record; c record; adm record; pw record; x record; v_id uuid; v_z record;
begin
  select * into a from tests.spieler(null, 'maennlich') limit 1;
  select * into c from tests.spieler(null, 'maennlich') limit 1;
  select * into adm from tests.spieler(null, 'maennlich', 'app_admin') limit 1;
  select * into pw from tests.spieler(null, 'maennlich', 'platzwart') limit 1;
  select * into x from tests.spieler(null, 'maennlich') limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(4, 10), 1.5, 5, 'weiblich', array[c.person_id]);

  return next ok(tests.sieht(a.auth_id, v_id), 'Der Bucher sieht seine Suche');
  return next ok(tests.sieht(c.auth_id, v_id), 'Ein Eingetragener sieht sie');
  return next ok(tests.sieht(adm.auth_id, v_id), 'Ein App Admin sieht sie');
  return next ok(tests.sieht(pw.auth_id, v_id), 'Ein Platzwart sieht sie');
  return next ok(not tests.sieht(x.auth_id, v_id), 'Ein anderes Mitglied, das nicht passt, nicht');

  perform tests.act_as(a.auth_id);
  select * into v_z from public.offene_spiele() o where o.belegung_id = v_id;
  perform set_config('role', 'postgres', true);
  return next is(array[v_z.lk_von, v_z.lk_bis], array[1.5, 5]::numeric[], 'offene_spiele liefert den LK-Bereich');
  return next is(v_z.fuer, 'weiblich'::public.geschlecht, 'und für wen');
end; $f$;

create or replace function tests.test_suche_tagesplan()
returns setof text language plpgsql as $f$
declare a record; c record; adm record; pw record; x record; passt record; v_id uuid; v_offen uuid; v_ohne uuid; z record;
        v_platz uuid := tests.platz();
begin
  select * into a from tests.spieler(null, 'maennlich') limit 1;
  select * into c from tests.spieler(null, 'maennlich') limit 1;
  select * into adm from tests.spieler(null, 'maennlich', 'app_admin') limit 1;
  select * into pw from tests.spieler(null, 'maennlich', 'platzwart') limit 1;
  select * into x from tests.spieler(null, 'maennlich') limit 1;
  select * into passt from tests.spieler('LK3', 'weiblich') limit 1;
  v_id := tests.suche(a.auth_id, v_platz, tests.slot(4, 10), 1.5, 5, 'weiblich', array[c.person_id]);
  v_offen := tests.suche(a.auth_id, v_platz, tests.slot(4, 14), null, null, null);
  v_ohne := tests.buchung(v_platz, tests.slot(4, 16), a.person_id, 'einzel', array[c.person_id]);

  select * into z from tests.plan_zeile(x.auth_id, v_id);
  return next ok(z.da, 'Wer nicht passt, sieht die Buchung weiter im Plan');
  return next is(z.sucht, false, 'ohne Suche');
  return next ok(z.lk_von is null and z.lk_bis is null and z.fuer is null, 'und ohne Filter');
  return next is(z.frei, 2, 'frei bleibt unverändert');
  return next is(z.bin_dabei, false, 'bin_dabei bleibt unverändert');

  select * into z from tests.plan_zeile(passt.auth_id, v_id);
  return next ok(z.sucht and z.lk_von = 1.5 and z.lk_bis = 5 and z.fuer = 'weiblich', 'Wer passt, sieht Suche und Filter');
  select * into z from tests.plan_zeile(a.auth_id, v_id);
  return next ok(z.sucht and z.fuer = 'weiblich', 'Bucher: Suche und Filter');
  select * into z from tests.plan_zeile(c.auth_id, v_id);
  return next ok(z.sucht and z.fuer = 'weiblich' and z.bin_dabei, 'Eingetragener: Suche und Filter');
  select * into z from tests.plan_zeile(adm.auth_id, v_id);
  return next ok(z.sucht and z.fuer = 'weiblich', 'App Admin: Suche und Filter');
  select * into z from tests.plan_zeile(pw.auth_id, v_id);
  return next ok(z.sucht and z.fuer = 'weiblich', 'Platzwart: Suche und Filter');
  select * into z from tests.plan_zeile(x.auth_id, v_offen);
  return next ok(z.sucht, 'Suche ohne Filter: jeder sieht sie');
  select * into z from tests.plan_zeile(a.auth_id, v_ohne);
  return next is(z.sucht, false, 'Ohne Suche: false, auch für den Bucher');
end; $f$;

create or replace function tests.test_suche_mitspielen_mit_filter()
returns setof text language plpgsql as $f$
declare a record; falsch record; herr record; passt record; adm record; v_id uuid;
begin
  select * into a from tests.spieler(null, 'maennlich') limit 1;
  select * into falsch from tests.spieler('LK20', 'weiblich') limit 1;
  select * into herr from tests.spieler('LK3', 'maennlich') limit 1;
  select * into passt from tests.spieler('LK3', 'weiblich') limit 1;
  select * into adm from tests.spieler(null, 'maennlich', 'app_admin') limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), 1, 5, 'weiblich');

  perform tests.act_as(falsch.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_id),
    '23514', 'Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren).', 'Falsche LK: Beitritt abgelehnt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(herr.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_id), '23514', null, 'Herr bei Damen-Suche: abgelehnt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(passt.auth_id);
  return next lives_ok(format('select public.buchung_mitspielen(%L)', v_id), 'Wer passt, kann beitreten');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm.auth_id);
  return next lives_ok(format('select public.buchung_mitspielen(%L)', v_id), 'Die Platzverwaltung sieht jede Suche und tritt bei');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_id), 2, 'Nur die beiden stehen in der Besetzung');
end; $f$;

create or replace function tests.test_suche_bucher_traegt_frei_ein()
returns setof text language plpgsql as $f$
declare a record; herr record; herr2 record; v_id uuid;
begin
  select * into a from tests.spieler(null, 'maennlich') limit 1;
  select * into herr from tests.spieler('LK20', 'maennlich') limit 1;
  select * into herr2 from tests.spieler('LK20', 'maennlich') limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), 1, 5, 'weiblich', array[herr.person_id]);
  return next isnt(v_id, null, 'buchung_anlegen: der Bucher trägt ein, wen er will');
  perform tests.act_as(a.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[])', v_id, herr.person_id, herr2.person_id),
    'buchung_mitspieler_setzen: ebenso');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_suche_anlegen_speichert()
returns setof text language plpgsql as $f$
declare a record; b record; v_id uuid; v_ohne uuid; v_b record; s2 timestamptz := tests.slot(2, 20); v_platz uuid := tests.platz();
begin
  select * into a from tests.spieler('LK14', 'maennlich') limit 1;
  select * into b from tests.spieler('LK14', 'maennlich') limit 1;
  v_id := tests.suche(a.auth_id, v_platz, tests.slot(2, 18), 8.5, 15.5, ' Maennlich ');
  select * into v_b from public.belegungen where id = v_id;
  return next is(array[v_b.suche_lk_von, v_b.suche_lk_bis], array[8.5, 15.5]::numeric[], 'buchung_anlegen speichert den LK-Bereich');
  return next is(v_b.suche_fuer, 'maennlich'::public.geschlecht, 'und für wen, normalisiert');

  perform tests.act_as(a.auth_id);
  v_ohne := public.buchung_anlegen(v_platz, s2, 'einzel', array[b.person_id], '{}'::text[], false, 1, 25, 'weiblich');
  perform set_config('role', 'postgres', true);
  select * into v_b from public.belegungen where id = v_ohne;
  return next ok(v_b.suche_lk_von is null and v_b.suche_lk_bis is null and v_b.suche_fuer is null,
    'Ohne Suche werden Filter nicht gespeichert');
end; $f$;

create or replace function tests.test_suche_abschalten_leert_filter()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v_aus uuid; v_voll uuid; v_storno uuid; v_b record; v_platz uuid := tests.platz();
begin
  select * into a from tests.spieler('LK3', 'weiblich') limit 1;
  select * into b from tests.spieler('LK3', 'weiblich') limit 1;
  select * into c from tests.spieler('LK3', 'weiblich') limit 1;
  select * into d from tests.spieler('LK3', 'weiblich') limit 1;
  v_aus := tests.suche(a.auth_id, v_platz, tests.slot(2, 9), 1, 5, 'weiblich', array[b.person_id, c.person_id]);
  v_voll := tests.suche(a.auth_id, v_platz, tests.slot(2, 11), 1, 5, 'weiblich', array[b.person_id, c.person_id]);
  v_storno := tests.suche(a.auth_id, v_platz, tests.slot(2, 13), 1, 5, 'weiblich', array[b.person_id]);

  perform tests.act_as(a.auth_id);
  perform public.buchung_suche_setzen(v_aus, false);
  perform public.buchung_stornieren(v_storno);
  perform set_config('role', 'postgres', true);
  perform tests.act_as(d.auth_id);
  perform public.buchung_mitspielen(v_voll);
  perform set_config('role', 'postgres', true);

  select * into v_b from public.belegungen where id = v_aus;
  return next ok(not v_b.sucht_mitspieler and v_b.suche_lk_von is null and v_b.suche_lk_bis is null and v_b.suche_fuer is null,
    'buchung_suche_setzen(false) leert die Filter');
  select * into v_b from public.belegungen where id = v_voll;
  return next ok(not v_b.sucht_mitspieler and v_b.suche_fuer is null, 'Voll: Suche und Filter sind weg');
  select * into v_b from public.belegungen where id = v_storno;
  return next ok(not v_b.sucht_mitspieler and v_b.suche_fuer is null, 'Storno: Filter sind weg');
  update public.belegungen set suche_lk_von = 3 where id = v_aus;
  return next is((select suche_lk_von from public.belegungen where id = v_aus), null,
    'Ohne Suche bleiben die Filter leer, auch bei direktem update');
end; $f$;

create or replace function tests.test_suche_filter_aendern()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_b record;
begin
  select * into a from tests.spieler('LK3', 'weiblich') limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 9), 1, 5, 'maennlich');
  perform tests.act_as(a.auth_id);
  perform public.buchung_suche_setzen(v_id, true, 7, 12.5, 'weiblich');
  perform set_config('role', 'postgres', true);
  select * into v_b from public.belegungen where id = v_id;
  return next is(array[v_b.suche_lk_von, v_b.suche_lk_bis], array[7, 12.5]::numeric[], 'buchung_suche_setzen ändert den LK-Bereich');
  return next is(v_b.suche_fuer, 'weiblich'::public.geschlecht, 'und für wen');
end; $f$;

create or replace function tests.test_suche_ungueltige_filter()
returns setof text language plpgsql as $f$
declare a record; v_platz uuid := tests.platz(); v_id uuid; s1 timestamptz := tests.slot(3, 18);
        v_sql text := $q$select public.buchung_anlegen(%L, %L, 'doppel', '{}'::uuid[], '{}'::text[], true, %s, %s, %L)$q$;
begin
  select * into a from tests.spieler('LK14', 'maennlich') limit 1;
  v_id := tests.suche(a.auth_id, v_platz, tests.slot(3, 20), null, null, null);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format(v_sql, v_platz, s1, '0.9', 'null', null), '22023', 'Die LK muss zwischen 1 und 25 liegen.', 'von unter 1');
  return next throws_ok(format(v_sql, v_platz, s1, 'null', '25.1', null), '22023', 'Die LK muss zwischen 1 und 25 liegen.', 'bis über 25');
  return next throws_ok(format(v_sql, v_platz, s1, '16', '10', null), '22023', 'Beim LK-Bereich darf „von“ nicht größer sein als „bis“.', 'von > bis');
  return next throws_ok(format(v_sql, v_platz, s1, '10.25', 'null', null), '22023', 'Die LK hat höchstens eine Nachkommastelle.', 'zwei Nachkommastellen');
  return next throws_ok(format(v_sql, v_platz, s1, 'null', 'null', 'kids'), '22023', 'Die Suche kann nur auf Damen oder Herren eingeschränkt werden.', 'für unbekannt');
  return next throws_ok(format('select public.buchung_suche_setzen(%L, true, 20, 5, null)', v_id),
    '22023', 'Beim LK-Bereich darf „von“ nicht größer sein als „bis“.', 'buchung_suche_setzen prüft ebenso');
  return next throws_ok(format('select public.buchung_suche_setzen(%L, true, null, null, %L)', v_id, 'divers'),
    '22023', 'Die Suche kann nur auf Damen oder Herren eingeschränkt werden.', 'divers ist keine Einschränkung');
  perform set_config('role', 'postgres', true);

  return next throws_ok(format('update public.belegungen set suche_lk_bis = 30 where id = %L', v_id), '23514', null, 'Constraint: bis außerhalb 1–25');
  return next throws_ok(format('update public.belegungen set suche_lk_von = 12, suche_lk_bis = 11 where id = %L', v_id), '23514', null, 'Constraint: von > bis');
  return next throws_ok(format('update public.belegungen set suche_fuer = %L where id = %L', 'divers', v_id), '23514', null, 'Constraint: nur Damen oder Herren');
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.5 buchung_mitspieler_setzen (alt/03, alt/05, alt/43)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mitspieler_tauschen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; fremd record; v_id uuid; v_doppel uuid; v_platz uuid := tests.platz(); n_a text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into fremd from tests.person() limit 1;
  n_a := tests.name(a.person_id);
  v_id := tests.buchung(v_platz, tests.slot(2, 15), a.person_id, 'einzel', array[b.person_id]);
  v_doppel := tests.buchung(v_platz, tests.slot(2, 17), a.person_id, 'doppel', array[b.person_id, c.person_id]);

  perform tests.act_as(fremd.auth_id);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_id, fremd.person_id),
    '42501', 'Du kannst nur deine eigenen Buchungen ändern.', 'Ein Fremder tauscht nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, array[c.person_id]);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, ''{}''::uuid[])', v_id),
    '22023', 'Für „Einzel“ musst du mindestens einen Mitspieler angeben.', 'Der letzte Mitspieler lässt sich nicht einfach entfernen');
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_doppel, b.person_id),
    '22023', '„Doppel“ braucht mindestens 3 Spieler.', 'Ein Doppel lässt sich nicht auf zwei Spieler zusammenstreichen');
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_id, a.person_id),
    '22023', 'Der Bucher ist schon dabei und muss nicht als Mitspieler eingetragen werden.', 'Der Bucher steht nicht in der Liste');
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[])', v_doppel, b.person_id, c.person_id),
    'Mit drei Spielern bleibt es erlaubt');
  perform set_config('role', 'postgres', true);

  return next is((select array_agg(person_id) from public.mitspieler where belegung_id = v_id), array[c.person_id],
    'Der neue Mitspieler ist eingetragen, der alte ausgetragen');
  return next is((select row(titel, text)::text from public.benachrichtigungen where empfaenger_id = b.person_id and belegung_id = v_id),
    row('Du bist nicht mehr dabei', format('%s hat dich von %s ausgetragen.', n_a, private.belegung_text(v_id)))::text,
    'Wer ausgetauscht wird, erfährt es');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = c.person_id and belegung_id = v_id
                    and art = 'buchung_eingetragen'), 1, 'Wer neu dazukommt, ebenso');
  return next is((select count(*)::integer from public.benachrichtigungen where belegung_id = v_doppel), 0,
    'Gleiche Besetzung neu gespeichert: keine Nachricht');
end; $f$;

create or replace function tests.test_mitspieler_verwaltung_und_spielbeginn()
returns setof text language plpgsql as $f$
declare a record; b record; c record; pw record; v record; v_id uuid; v_lauf uuid; v_platz uuid := tests.platz();
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  v_id := tests.buchung(v_platz, tests.slot(4, 16), a.person_id, 'einzel', array[b.person_id]);
  v_lauf := tests.buchung(v_platz, date_trunc('minute', now()) - interval '10 minutes', a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(pw.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_id, c.person_id),
    'Die Platzverwaltung tauscht die Mitspieler einer fremden Buchung');
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_lauf, c.person_id),
    '42501', 'Nach Spielbeginn ändern nur Vorstand und App Admins die Besetzung.', 'nach Spielbeginn nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_lauf, c.person_id),
    '23514', 'Die Spielzeit hat bereits begonnen.', 'Der Bucher nach Spielbeginn auch nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_lauf, c.person_id),
    'Der Vorstand ändert die Besetzung auch nach Spielbeginn');
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(person_id) from public.mitspieler where belegung_id = v_id), array[c.person_id], 'Die Besetzung ist geändert');
end; $f$;

create or replace function tests.test_mitspieler_flut_begrenzt()
returns setof text language plpgsql as $f$
declare a record; v1 record; v2 record; v_id uuid := null; v_offen integer;
begin
  select * into a from tests.person() limit 1;
  select * into v1 from tests.person() limit 1;
  select * into v2 from tests.person() limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 10), null, null, null);

  perform tests.act_as(a.auth_id);
  for i in 1..10 loop
    perform public.buchung_mitspieler_setzen(v_id, array[v1.person_id, v2.person_id]);
    perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[]);
  end loop;
  perform set_config('role', 'postgres', true);

  select count(*)::integer into v_offen from public.benachrichtigungen
   where empfaenger_id in (v1.person_id, v2.person_id) and art in ('buchung_eingetragen', 'buchung_ausgetragen');
  return next is(v_offen, 0, 'Ein- und Austragen vor dem Versand hebt sich auf: keine Nachricht bleibt');

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L, %L]::uuid[])', v_id, v1.person_id, v2.person_id),
    '23514', 'Die Mitspieler dieser Buchung wurden in der letzten Stunde zu oft geändert. Bitte versuche es später noch einmal.',
    'Die 21. Änderung in einer Stunde wird abgelehnt');
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, ''{}''::uuid[], array[''Gast''])', v_id),
    'Gäste ändern bleibt möglich, das benachrichtigt niemanden');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- „spielt schon“ (alt/19_doppelbelegung.sql, ohne Verschieben: das steht in 18)
-- ---------------------------------------------------------------------------

create or replace function tests.test_spielt_schon()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; e record; f record;
        v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); v_p3 uuid := tests.platz(); v_p4 uuid := tests.platz();
        v_id uuid; n_a text; n_b text; n_p1 text; s1 timestamptz := tests.slot(2, 10);
        v_sql text := 'select public.buchung_anlegen(%L, %L, ''einzel'', array[%L]::uuid[])';
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into e from tests.person() limit 1;
  select * into f from tests.person() limit 1;
  n_a := tests.name(a.person_id);
  n_b := tests.name(b.person_id);
  select name into n_p1 from public.plaetze where id = v_p1;
  v_id := tests.buchung(v_p1, s1, a.person_id, 'einzel', array[b.person_id]);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format(v_sql, v_p2, s1, c.person_id),
    '23514', format('Du spielst zu dieser Zeit schon auf %s.', n_p1), 'Wer schon bucht, bucht zur selben Zeit keinen zweiten Platz');
  return next lives_ok(format(v_sql, v_p3, s1 + interval '1 hour', c.person_id), 'Direkt im Anschluss auf einem anderen Platz geht');
  return next lives_ok(format(v_sql, v_p3, s1 - interval '1 hour', c.person_id), 'direkt davor auch');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(c.auth_id);
  return next throws_ok(format(v_sql, v_p2, s1, b.person_id),
    '23514', format('%s spielt zu dieser Zeit schon auf %s.', n_b, n_p1), 'Ein Mitspieler, der schon woanders spielt, wird abgewiesen');
  return next throws_ok(format(v_sql, v_p2, s1, a.person_id),
    '23514', format('%s spielt zu dieser Zeit schon auf %s.', n_a, n_p1), 'auch der Bucher einer anderen Buchung');
  return next throws_ok(format(v_sql, v_p2, s1 + interval '30 minutes', b.person_id),
    '23514', null, 'Teilweise Überschneidung ebenso');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(d.auth_id);
  return next lives_ok(format(v_sql, v_p2, s1, e.person_id), 'Andere buchen den zweiten Platz zur selben Zeit');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  perform public.buchung_stornieren(v_id);
  return next lives_ok(format(v_sql, v_p4, s1, c.person_id), 'Nach dem Storno ist die Zeit wieder frei');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_spielt_schon_beim_aendern_und_mitspielen()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; e record; f record; v_w uuid; v_suche uuid;
        v_p1 uuid := tests.platz(); v_p2 uuid := tests.platz(); s1 timestamptz := tests.slot(3, 13); n_c text; n_p2 text;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  select * into e from tests.person() limit 1;
  select * into f from tests.person() limit 1;
  n_c := tests.name(c.person_id);
  select name into n_p2 from public.plaetze where id = v_p2;
  v_w := tests.buchung(v_p1, s1, a.person_id, 'einzel', array[f.person_id]);
  perform tests.buchung(v_p2, s1, e.person_id, 'einzel', array[c.person_id]);
  v_suche := tests.buchung(v_p1, s1 + interval '2 hours', d.person_id, 'doppel', array[e.person_id]);
  update public.belegungen set sucht_mitspieler = true where id = v_suche;
  perform tests.buchung(v_p2, s1 + interval '2 hours', b.person_id, 'einzel', array[f.person_id]);

  perform tests.act_as(a.auth_id);
  return next throws_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_w, c.person_id),
    '23514', format('%s spielt zu dieser Zeit schon auf %s.', n_c, n_p2), 'Wer schon woanders spielt, lässt sich nicht nachtragen');
  return next lives_ok(format('select public.buchung_mitspieler_setzen(%L, array[%L]::uuid[])', v_w, f.person_id),
    'Die eigene Besetzung erneut speichern kollidiert nicht mit sich selbst');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(b.auth_id);
  return next throws_ok(format('select public.buchung_mitspielen(%L)', v_suche),
    '23514', format('Du spielst zu dieser Zeit schon auf %s.', n_p2), 'Wer schon woanders spielt, kann nicht mitspielen');
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.mitspieler where belegung_id = v_suche and person_id = b.person_id), 0,
    'Er steht danach nicht in der Besetzung');
end; $f$;

/** alt/43_security_audit.sql: Verschicktes hebt sich nicht auf. */
create or replace function tests.test_verschicktes_hebt_sich_nicht_auf()
returns setof text language plpgsql as $f$
declare a record; v1 record; v_id uuid := null;
begin
  select * into a from tests.person() limit 1;
  select * into v1 from tests.person() limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(2, 11), null, null, null, array[v1.person_id]);
  return next is((select belegung_id from public.benachrichtigungen where empfaenger_id = v1.person_id and art = 'buchung_eingetragen'),
    v_id, 'Die Nachricht kennt ihre Belegung');
  update public.benachrichtigungen set gepusht_am = now() where empfaenger_id = v1.person_id and art = 'buchung_eingetragen';
  perform tests.act_as(a.auth_id);
  perform public.buchung_mitspieler_setzen(v_id, '{}'::uuid[]);
  perform set_config('role', 'postgres', true);
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = v1.person_id and art in ('buchung_eingetragen', 'buchung_ausgetragen')), 2,
    'Nach dem Push bleibt die Eintragung stehen, die Austragung kommt dazu');
end; $f$;

/** alt/38_verwaltungsprotokoll.sql: Wer einsteigt und damit die Suche beendet, steht nicht im Protokoll. */
create or replace function tests.test_protokoll_mitspielen_ohne_eintrag()
returns setof text language plpgsql as $f$
declare a record; b record; c record; d record; v_id uuid := null;
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into c from tests.person() limit 1;
  select * into d from tests.person() limit 1;
  v_id := tests.suche(a.auth_id, tests.platz(), tests.slot(3, 17), null, null, null, array[c.person_id, d.person_id]);
  perform tests.act_as(b.auth_id);
  perform public.buchung_mitspielen(v_id);
  perform set_config('role', 'postgres', true);
  return next is((select sucht_mitspieler from public.belegungen where id = v_id), false, 'Der Einstieg hat die Buchung geändert');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'belegungen' and zeile_id = v_id), 0,
    'Ein Mitglied, das einsteigt, steht nicht im Protokoll');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu Mitspielern und Suche sind eingespielt');
select * from extensions.finish();
