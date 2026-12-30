-- ===========================================================================
-- Stand der Forderungen mengenweise
--
-- Migration 20270101003600_forderungen_stand_mengenweise.sql: Die View
-- private.forderungen_mit_stand rechnet denselben Stand wie die bisherige
-- Funktion, und die umgestellten Lesewege liefern, was sie sollen. Die Regeln
-- je Stand stehen in 12 bis 14, getraenkemonate in 22.
-- ===========================================================================

/** Die Regel aus 20270101001400_einzug.sql, wortgleich, als Vergleich. */
create or replace function tests.stand_bisher(p_id uuid)
returns text
language sql as $f$
  select case
           when f.storniert_am is not null then 'storniert'
           when z.erlass = f.betrag_cent then 'erlassen'
           when z.summe = f.betrag_cent then 'bezahlt'
           when exists (select 1 from public.lastschrift_posten p
                          join public.lastschriften l on l.id = p.lastschrift_id
                         where p.forderung_id = f.id and p.gilt and l.stand = 'eingereicht') then 'im_einzug'
           when exists (select 1 from public.lastschrift_posten p
                          join public.lastschriften l on l.id = p.lastschrift_id
                         where p.forderung_id = f.id and p.gilt and l.stand = 'geplant') then 'angekuendigt'
           when r.folge = 'melden' and r.aufloesung is null then 'zur_klaerung'
           when r.folge = 'erneut' or (r.folge = 'melden' and r.aufloesung = 'erneut') then 'ruecklaeufer'
           else 'offen'
         end
  from public.forderungen f
  cross join lateral (
    select coalesce(sum(x.betrag_cent), 0) as summe,
           coalesce(sum(x.betrag_cent) filter (where x.weg = 'erlass'), 0) as erlass
    from public.zahlungen x where x.forderung_id = f.id) z
  left join lateral (
    select g.folge, g.aufloesung
    from public.rueckgaben g
    join public.lastschrift_posten p on p.lastschrift_id = g.lastschrift_id
    where p.forderung_id = f.id and not p.herausgenommen
    order by g.angelegt_am desc
    limit 1) r on true
  where f.id = p_id;
$f$;

/**
 * Forderungen in allen acht Ständen und in den Mischungen, bei denen die
 * Reihenfolge der Regel zählt. einzugstag nur, solange eine Lastschrift läuft.
 */
create or replace function tests.alle_staende()
returns table (fall text, forderung_id uuid, person_id uuid, erwartet text, einziehbar boolean, laeuft boolean)
language plpgsql as $f$
#variable_conflict use_column
declare
  o record; m record; e record; k record; g record; h record; s record; b record; r record; n record;
  v_e uuid; v_f uuid; v_r uuid;
begin
  select * into o from tests.person('Ohne') limit 1;

  -- Ein eingereichter Einzug, aus dem Rückgaben mit jeder Folge kommen.
  select * into e from tests.mit_mandat('Eingereicht', 1);
  select * into k from tests.mit_mandat('Klaerung', 2);
  select * into g from tests.mit_mandat('Geloest', 3);
  select * into r from tests.mit_mandat('Ruecklaeufer', 4);
  select * into n from tests.mit_mandat('Nochmal', 5);
  select * into h from tests.mit_mandat('Heraus', 6);
  select * into s from tests.mit_mandat('Storno', 7);
  select * into b from tests.mit_mandat('Beglichen', 8);
  v_e := tests.einzug();
  -- Vor dem Einreichen herausgenommen, danach wieder offen.
  perform tests.bezahlen(h.forderung_id);
  update public.lastschrift_posten set gilt = false, herausgenommen = true where forderung_id = h.forderung_id;
  perform private.zahlung_buchen(h.forderung_id, -1000, 'ueberweisung', 'hand', private.heute(), 'zurück');
  perform tests.einreichen(v_e);
  perform tests.rueckgabe(tests.lastschrift(v_e, k.person_id), '{"folge": "melden"}');
  v_r := tests.rueckgabe(tests.lastschrift(v_e, g.person_id), '{"folge": "melden"}');
  perform public.rueckgabe_aufloesen(v_r, 'erneut');
  perform tests.rueckgabe(tests.lastschrift(v_e, r.person_id), '{"folge": "erneut"}');
  perform tests.rueckgabe(tests.lastschrift(v_e, n.person_id), '{"folge": "erneut"}');
  perform tests.rueckgabe(tests.lastschrift(v_e, b.person_id), '{"folge": "bezahlt", "weg": "bar"}');
  -- An den RPCs vorbei, nur um die Reihenfolge zu zeigen: storniert geht vor im_einzug.
  update public.forderungen set storniert_am = now(), storno_grund = 'Test' where id = s.forderung_id;

  -- Ein zweiter Einzug im Entwurf, nur Getränke. Ein Rückläufer geht wieder mit.
  update public.forderungen set art = 'getraenke' where id = n.forderung_id;
  select * into m from tests.person('Angekuendigt') limit 1;
  perform tests.mandat(m.person_id, 9, private.heute() - 30);
  v_f := tests.forderung(m.person_id, 1000, null, 'getraenke');
  perform tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7),
                       array['getraenke']::public.forderungsart[]);

  return query values
    ('angekündigt', v_f, m.person_id, 'angekuendigt', false, true),
    ('Rückläufer, wieder angekündigt', n.forderung_id, n.person_id, 'angekuendigt', false, true),
    ('eingereicht', e.forderung_id, e.person_id, 'im_einzug', false, true),
    ('storniert im Einzug', s.forderung_id, s.person_id, 'storniert', false, true),
    ('zur Klärung', k.forderung_id, k.person_id, 'zur_klaerung', false, false),
    ('Klärung mit erneut gelöst', g.forderung_id, g.person_id, 'ruecklaeufer', true, false),
    ('Rückläufer', r.forderung_id, r.person_id, 'ruecklaeufer', true, false),
    ('Rückgabe bar beglichen', b.forderung_id, b.person_id, 'bezahlt', false, false),
    ('herausgenommen, Zahlung zurück', h.forderung_id, h.person_id, 'offen', true, false);

  v_f := tests.forderung(o.person_id);
  return query values ('offen', v_f, o.person_id, 'offen', true, false);
  v_f := tests.forderung(o.person_id, 1000, private.heute() + 1);
  return query values ('offen, noch nicht fällig', v_f, o.person_id, 'offen', false, false);
  v_f := tests.forderung(o.person_id);
  perform tests.bezahlen(v_f);
  return query values ('bezahlt', v_f, o.person_id, 'bezahlt', false, false);
  v_f := tests.forderung(o.person_id);
  perform tests.bezahlen(v_f, 'erlass');
  return query values ('erlassen', v_f, o.person_id, 'erlassen', false, false);
  v_f := tests.forderung(o.person_id);
  perform tests.bezahlen(v_f);
  update public.forderungen set storniert_am = now(), storno_grund = 'Test' where id = v_f;
  return query values ('storniert und bezahlt', v_f, o.person_id, 'storniert', false, false);

  -- Teilzahlungen lässt zahlung_pruefen nicht zu; gerechnet werden sie trotzdem gleich.
  alter table public.zahlungen disable trigger zahlungen_pruefen;
  v_f := tests.forderung(o.person_id);
  insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle)
  values (v_f, 400, private.heute(), 'bar', 'hand');
  return query values ('Teilzahlung', v_f, o.person_id, 'offen', true, false);
  v_f := tests.forderung(o.person_id);
  insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle)
  values (v_f, 400, private.heute(), 'bar', 'hand'), (v_f, 600, private.heute(), 'erlass', 'hand');
  return query values ('teils gezahlt, teils erlassen', v_f, o.person_id, 'bezahlt', false, false);
  alter table public.zahlungen enable trigger zahlungen_pruefen;
end; $f$;

create or replace function tests.test_stand_view_wie_bisher()
returns setof text language plpgsql as $f$
declare v record; f record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.als(v.auth_id);
  create temp table staende on commit drop as select * from tests.alle_staende();

  for f in select s.*, w.stand, w.einziehbar as ist_einziehbar, w.zeile
           from staende s left join private.forderungen_mit_stand w on w.id = s.forderung_id loop
    return next is(
      array[f.stand, tests.stand_bisher(f.forderung_id), private.forderung_stand(f.forderung_id), f.zeile ->> 'stand'],
      array[f.erwartet, f.erwartet, f.erwartet, f.erwartet], f.fall || ': ' || f.erwartet || ', überall gleich');
    return next is(array[f.ist_einziehbar, private.forderung_einziehbar(f.forderung_id), f.zeile ->> 'einzugstag' is not null],
      array[f.einziehbar, f.einziehbar, f.laeuft], f.fall || ': einziehbar und Einzugstag');
  end loop;
  return next is((select count(distinct erwartet) from staende), 8::bigint, 'Alle acht Stände kommen vor');

  return next is((select count(*) from public.forderungen x
                    left join private.forderungen_mit_stand w on w.id = x.id
                   where w.stand is distinct from tests.stand_bisher(x.id)), 0::bigint,
    'Auch über den ganzen Bestand kein Unterschied');
  return next is(array[private.forderung_stand(gen_random_uuid()), private.forderung_einziehbar(gen_random_uuid())::text],
    array[null, 'false'], 'Eine unbekannte Forderung hat keinen Stand und ist nicht einziehbar');
end; $f$;

create or replace function tests.test_stand_view_nicht_fuer_clients()
returns setof text language plpgsql as $f$
declare v record;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.act_as(v.auth_id);
  return next throws_ok($$ select 1 from private.forderungen_mit_stand $$, '42501', null, 'Auch der Vorstand liest die View nicht direkt');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok($$ select 1 from private.forderungen_mit_stand $$, '42501', null, 'Nicht ohne Anmeldung');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Die Listen über alle Stände, jede gegen die erwarteten Forderungen. */
create or replace function tests.test_listen_nach_stand()
returns setof text language plpgsql as $f$
declare v record; o uuid; v_auth uuid; v_ids uuid[]; d jsonb; v_stand text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.als(v.auth_id);
  create temp table staende on commit drop as select * from tests.alle_staende();
  grant select on staende to authenticated;
  select person_id into o from staende where fall = 'offen';
  select auth_user_id into v_auth from public.personen where id = o;
  -- Alle Forderungen dieser Person sind gleich fällig und gleich alt, bis auf die künftige: dann zählt die id.
  select array_agg(f.id order by f.faellig_ab desc, f.id) into v_ids from public.forderungen f where f.person_id = o;

  perform tests.act_as(v.auth_id);
  foreach v_stand in array array['offen', 'angekuendigt', 'im_einzug', 'zur_klaerung', 'ruecklaeufer', 'bezahlt', 'erlassen', 'storniert'] loop
    d := public.forderungen_uebersicht(jsonb_build_object('stand', v_stand, 'grenze', 5000));
    return next is(
      (select array_agg(s.forderung_id order by s.forderung_id) from staende s
        where exists (select 1 from jsonb_array_elements(d) e where e ->> 'id' = s.forderung_id::text)),
      (select array_agg(s.forderung_id order by s.forderung_id) from staende s where s.erwartet = v_stand),
      'forderungen_uebersicht, Filter ' || v_stand);
  end loop;
  d := public.forderungen_uebersicht(jsonb_build_object('person_id', o));
  return next is((select array_agg((e ->> 'id')::uuid order by i) from jsonb_array_elements(d) with ordinality x(e, i)), v_ids,
    'Bei Gleichstand legt die id die Reihenfolge fest');
  return next is((select array_agg(distinct e ->> 'hat_mandat') from jsonb_array_elements(d) e), array['false'], 'ohne Mandat');
  d := public.forderungen_uebersicht(jsonb_build_object('person_id', o, 'grenze', 3));
  return next is((select array_agg((e ->> 'id')::uuid order by i) from jsonb_array_elements(d) with ordinality x(e, i)), v_ids[1:3],
    'Die Grenze schneidet in derselben Reihenfolge ab');
  return next is(jsonb_array_length(public.forderungen_uebersicht(jsonb_build_object('person_id', o, 'art', 'beitrag'))), 0, 'Filter nach Art');
  return next is(public.forderungen_uebersicht('{"zeitraum": "gibt es nicht"}'), '[]'::jsonb, 'Ohne Treffer eine leere Liste');

  return next results_eq(
    format($$ select stand, anzahl, summe_cent, ohne_mandat from public.forderungen_summen('{"person_id": "%s"}') $$, o),
    $$ values ('bezahlt', 2, 2000::bigint, 2), ('erlassen', 1, 1000::bigint, 1), ('offen', 3, 3000::bigint, 3), ('storniert', 1, 1000::bigint, 1) $$,
    'forderungen_summen je Stand, ohne Mandat');
  return next is((select array[anzahl, ohne_mandat] from public.forderungen_summen(
      jsonb_build_object('person_id', (select person_id from staende where fall = 'zur Klärung')))), array[1, 0],
    'mit Mandat zählt ohne_mandat nicht');

  select e into d from jsonb_array_elements(public.ohne_mandat()) e where e ->> 'person_id' = o::text;
  return next is(array[d ->> 'anzahl', d ->> 'summe_cent', d ->> 'mandat', d ->> 'aelteste_faelligkeit'],
    array['2', '2000', 'keins', private.heute()::text], 'ohne_mandat zählt nur Einziehbares');
  return next is((select count(*) from jsonb_array_elements(public.ohne_mandat()) e
                   join staende s on s.person_id::text = e ->> 'person_id' where s.person_id <> o), 0::bigint,
    'und niemanden mit gültigem Mandat');

  return next is(
    (select array_agg(array[g.person_id::text, g.anzahl::text, g.summe_cent::text, coalesce(g.grund, 'geht mit')] order by g.person_id)
       from public.einzug_vorschau(private.heute() + 30) g where g.person_id in (select person_id from staende)),
    (select array_agg(array[s.person_id::text, s.n::text, (s.n * 1000)::text,
                            case when s.person_id = o then 'Kein gültiges Mandat hinterlegt.' else 'geht mit' end] order by s.person_id)
       from (select person_id, count(*) as n from staende where einziehbar group by person_id) s),
    'einzug_vorschau nennt genau die Einziehbaren');

  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_auth);
  d := public.meine_forderungen();
  return next is((select array_agg((e ->> 'id')::uuid order by i) from jsonb_array_elements(d) with ordinality x(e, i)), v_ids,
    'meine_forderungen: dieselben, in derselben Reihenfolge');
  return next is((select array_agg(distinct e ->> 'person') from jsonb_array_elements(d) e), array['Ohne'], 'nur mit Vornamen');
  return next is((select jsonb_object_agg(e ->> 'id', e ->> 'stand') from jsonb_array_elements(d) e),
    (select jsonb_object_agg(forderung_id, erwartet) from staende where person_id = o), 'mit dem richtigen Stand');
  perform set_config('role', 'postgres', true);

  return next is((select array_agg(p.fall || ' ' || private.braucht_mandat(p.person_id)::text)
                    from (select 'Mitglied' as fall, o as person_id) p), array['Mitglied true'], 'Ein Mitglied braucht ein Mandat');
  update public.mitgliedschaften set beginn = private.heute() - 400, ende = private.heute() - 1 where person_id in (select person_id from staende);
  return next is((select array_agg(distinct s.person_id order by s.person_id) from staende s where private.braucht_mandat(s.person_id)),
    (select array_agg(distinct s.person_id order by s.person_id) from staende s where s.einziehbar),
    'Ausgetreten braucht es nur, wer noch Einziehbares hat');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests zum Stand der Forderungen sind eingespielt');
select * from extensions.finish();
