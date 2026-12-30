-- ===========================================================================
-- Lesewege für Mitgliederliste und Akte
--
-- Migration 20270101003800_mitglieder_lesewege.sql: anmeldungen_stand,
-- forderungen_summen_je_person und arbeitsdienst_uebersicht für eine Person.
-- Alle drei nur mit vollen Rechten; die Ergebnisse gleichen denen der
-- Funktionen, die je Zeile oder über alle rechnen.
-- ===========================================================================

create or replace function tests.test_mitglieder_lesewege_rechte()
returns setof text language plpgsql as $f$
declare
  m record; pw record; ex record; gs record; vs record; ad record;
  v_theke uuid := tests.anmeldung(); v_leer uuid := tests.anmeldung(); k record; v_rpc text;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Platzwart', 'platzwart') limit 1;
  select * into ex from tests.person('Ehemals', 'vorstand') limit 1;
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = ex.person_id;
  select * into gs from tests.person('Gesperrt', 'vorstand') limit 1;
  update public.personen set gesperrt_am = now() where id = gs.person_id;
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into ad from tests.person('Admin', 'app_admin') limit 1;
  insert into public.kiosk_geraete (anmeldung_id, name, angelegt_von) values (v_theke, 'Theke', vs.person_id);

  foreach v_rpc in array array[
    'select * from public.anmeldungen_stand()',
    -- Auch nicht über sich selbst.
    format('select * from public.anmeldungen_stand(array[%L]::uuid[])', m.person_id),
    'select public.forderungen_summen_je_person()',
    format('select * from public.arbeitsdienst_uebersicht(null, %L)', m.person_id)]
  loop
    for k in select * from (values
      ('Mitglied', m.auth_id), ('Platzwart', pw.auth_id), ('ausgetretener Vorstand', ex.auth_id),
      ('gesperrter Vorstand', gs.auth_id), ('Theke', v_theke), ('Konto ohne Person', v_leer)) x(wer, auth_id)
    loop
      return next tests.als_wirft(k.auth_id, v_rpc, '42501', 'Das dürfen nur Vorstand und App Admin.', k.wer || ': ' || v_rpc);
    end loop;
    return next tests.als_lebt(vs.auth_id, v_rpc, 'Vorstand: ' || v_rpc);
    return next tests.als_lebt(ad.auth_id, v_rpc, 'App Admin: ' || v_rpc);

    perform tests.act_as_anon();
    return next throws_ok(v_rpc, '42501', null, 'Ohne Anmeldung: ' || v_rpc);
    perform set_config('role', 'postgres', true);
  end loop;

  return next is((select array_agg(p.proname || ' ' || r order by p.proname, r) from pg_proc p, unnest(array['anon', 'public']) r
      where p.pronamespace = 'public'::regnamespace and p.proname in ('anmeldungen_stand', 'forderungen_summen_je_person', 'arbeitsdienst_uebersicht')
        and has_function_privilege(r, p.oid, 'execute')), null, 'Kein Recht für anon und public');
end; $f$;

create or replace function tests.test_anmeldungen_stand()
returns setof text language plpgsql as $f$
declare
  vs record; ein record; an record; fertig record; ohne record; gs record; weg record; v_alle uuid[];
  v_t1 timestamptz := '2027-01-02 10:00+01'; v_t2 timestamptz := '2027-01-03 11:00+01';
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into ein from tests.person('Eingeladen') limit 1;
  select * into an from tests.person('Angemeldet') limit 1;
  select * into fertig from tests.person('Fertig') limit 1;
  select * into ohne from tests.person('Ohne', null, false) limit 1;
  select * into gs from tests.person('Gesperrt') limit 1;
  select * into weg from tests.person('Weg', null, false, false) limit 1;
  update public.personen set eingeladen_am = v_t1 where id in (ein.person_id, an.person_id);
  update public.personen set onboarding_abgeschlossen_am = null where id in (ein.person_id, an.person_id, ohne.person_id);
  update public.personen set gesperrt_am = v_t1 where id = gs.person_id;
  update public.personen set geloescht_am = v_t1 where id = weg.person_id;
  update auth.users set last_sign_in_at = v_t2 where id in (an.auth_id, fertig.auth_id);
  select array_agg(id) into v_alle from public.personen;

  -- Was die Edge Function aus anmeldung_stand weitergibt, für alle Personen.
  create temp table bisher on commit drop as
    select p.id, s.hat_zugang, s.eingeladen_am, s.letzte_anmeldung, s.gesperrt_am is not null, s.grund
    from public.personen p cross join lateral public.anmeldung_stand(p.id) s;
  grant select on bisher to authenticated;

  perform tests.act_as(vs.auth_id);
  return next set_eq(format('select * from public.anmeldungen_stand(%L::uuid[])', v_alle), 'select * from bisher',
    'Mit Kennungen dasselbe wie anmeldung_stand je Person');
  return next set_eq(
    format('select * from public.anmeldungen_stand(%L::uuid[])', array[ein.person_id, an.person_id, fertig.person_id, ohne.person_id, gs.person_id, weg.person_id, gen_random_uuid()]),
    format($$ values (%L::uuid, true, %L::timestamptz, null::timestamptz, false, null::text), (%L, true, %L, %L, false, null), (%L, true, null, %L, false, null),
                     (%L, false, null, null, false, 'Ohne E-Mail-Adresse gibt es keinen Zugang.'), (%L, true, null, null, true, 'Diese Person ist gesperrt.'),
                     (%L, false, null, null, false, 'Gelöschte Konten bekommen keinen Zugang.') $$,
      ein.person_id, v_t1, an.person_id, v_t1, v_t2, fertig.person_id, v_t2, ohne.person_id, gs.person_id, weg.person_id),
    'Eine unbekannte Kennung fehlt, sonst je Person eine Zeile');
  return next is_empty('select * from public.anmeldungen_stand(array[]::uuid[])', 'Eine leere Liste ist nicht „alle offenen“');
  return next set_eq(
    format('select person_id, letzte_anmeldung from public.anmeldungen_stand() where person_id = any (%L::uuid[])',
      array[ein.person_id, an.person_id, fertig.person_id, ohne.person_id, gs.person_id, weg.person_id]),
    format('values (%L::uuid, null::timestamptz), (%L, %L)', ein.person_id, an.person_id, v_t2),
    'Ohne Kennungen nur Personen mit Zugang und offenem Onboarding');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_forderungen_summen_je_person()
returns setof text language plpgsql as $f$
declare vs record; o record; e record; k record; r record; a record; v_e uuid; v_f uuid;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into o from tests.person('Ohne') limit 1;
  select * into e from tests.mit_mandat('Eingereicht', 1);
  select * into k from tests.mit_mandat('Klaerung', 2);
  select * into r from tests.mit_mandat('Ruecklaeufer', 3);
  v_e := tests.einzug();
  perform tests.einreichen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, k.person_id), '{"folge": "melden"}');
  perform tests.rueckgabe(tests.lastschrift(v_e, r.person_id), '{"folge": "erneut"}');
  -- Dazu etwas Neues, damit eine Person zwei Stände hat.
  perform tests.forderung(r.person_id, 700);
  select * into a from tests.person('Angekuendigt') limit 1;
  perform tests.mandat(a.person_id, 4, private.heute() - 30);
  perform tests.forderung(a.person_id, 1000, null, 'getraenke');
  perform tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7), array['getraenke']::public.forderungsart[]);

  perform tests.forderung(o.person_id, 1000);
  perform tests.forderung(o.person_id, 250, private.heute() + 1);
  v_f := tests.forderung(o.person_id, 1000);
  perform tests.bezahlen(v_f);
  v_f := tests.forderung(o.person_id, 1000);
  perform tests.bezahlen(v_f, 'erlass');
  v_f := tests.forderung(o.person_id, 1000);
  update public.forderungen set storniert_am = now(), storno_grund = 'Test' where id = v_f;
  -- Eine Teilzahlung lässt zahlung_pruefen nicht zu; offen bliebe trotzdem der ganze Betrag, wie in der Liste.
  alter table public.zahlungen disable trigger zahlungen_pruefen;
  v_f := tests.forderung(o.person_id, 90);
  insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle) values (v_f, 40, private.heute(), 'bar', 'hand');
  alter table public.zahlungen enable trigger zahlungen_pruefen;

  create temp table bisher on commit drop as
    select f.person_id, private.forderung_stand(f.id) as stand, sum(f.betrag_cent)::bigint as summe from public.forderungen f group by 1, 2;
  grant select on bisher to authenticated;
  return next is((select count(distinct stand) from bisher), 8::bigint, 'Alle acht Stände kommen vor');

  perform tests.act_as(vs.auth_id);
  return next set_eq('select * from jsonb_to_recordset(public.forderungen_summen_je_person()) s(person_id uuid, stand text, summe_cent bigint)',
    $$ select * from bisher where stand not in ('bezahlt', 'erlassen', 'storniert') $$,
    'Je Person und Stand dasselbe wie forderung_stand je Forderung, ohne Ausgeglichenes und Storniertes');
  return next set_eq(
    format('select * from jsonb_to_recordset(public.forderungen_summen_je_person()) s(person_id uuid, stand text, summe_cent bigint) where person_id = any (%L::uuid[])', array[o.person_id, e.person_id, k.person_id, r.person_id, a.person_id]),
    format($$ values (%L::uuid, 'offen', 1340::bigint), (%L, 'im_einzug', 1000), (%L, 'zur_klaerung', 1000), (%L, 'ruecklaeufer', 1000), (%L, 'offen', 700), (%L, 'angekuendigt', 1000) $$,
      o.person_id, e.person_id, k.person_id, r.person_id, r.person_id, a.person_id),
    'Die erwarteten Summen');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_arbeitsdienst_uebersicht_person()
returns setof text language plpgsql as $f$
declare
  j integer := tests.jahr(); v_art uuid := tests.dienstart(8, 4); vs record; a record; b record; frei record;
begin
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;
  select * into b from tests.pflichtig(v_art, make_date(j - 3, 1, 1)) limit 1;
  select * into frei from tests.person('Frei') limit 1;
  perform tests.stunden_direkt(a.person_id);

  perform tests.act_as(vs.auth_id);
  return next results_eq(format('select * from public.arbeitsdienst_uebersicht(%s, %L)', j, a.person_id),
    format('select * from public.arbeitsdienst_uebersicht(%s) where person_id = %L', j, a.person_id), 'Eine Person: ihre Zeile aus der Übersicht');
  return next is((select count(*) from public.arbeitsdienst_uebersicht(j, a.person_id)), 1::bigint, 'und nur ihre');
  return next is_empty(format('select * from public.arbeitsdienst_uebersicht(%s, %L)', j, frei.person_id), 'Ohne Soll keine Zeile');
  perform public.arbeitsdienst_abrechnen(j - 1);
  return next results_eq(format('select * from public.arbeitsdienst_uebersicht(%s, %L)', j - 1, b.person_id),
    format('select * from public.arbeitsdienst_uebersicht(%s) where person_id = %L and abgerechnet', j - 1, b.person_id), 'Auch abgerechnet mit den eingefrorenen Werten');
  perform set_config('role', 'postgres', true);
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zu den Lesewegen der Mitgliederliste sind eingespielt');
select * from extensions.finish();
