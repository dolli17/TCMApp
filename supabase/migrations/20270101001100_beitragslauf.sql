-- ===========================================================================
-- Umbau Paket 3: Beiträge nachziehen
--
-- Spezifikation: docs/umbau/03-beitraege.md, Abschnitt 6.
--
--   Berechnung   private.beitrag_berechnen: die einzige Stelle, die einen
--                Beitrag ausrechnet (Preis des Jahres, Staffel im Jahr des
--                Beginns, kaufmännisch auf volle Euro). Lauf, Vorschau,
--                Übersichten und Nachrichten benutzen sie.
--   Wechsel      private.wechsel_faellig, private.beitragsarten_wechsel:
--                mit dem Alter und nach der Laufzeit zum 01.01., Nachricht ab
--                dem 01.12. vorher
--   Lauf         private.beitraege_nachziehen (täglich über pg_cron, Paket 4
--                ruft ihn am 1. des Monats vor dem Ankündigen),
--                beitraege_nachziehen_jetzt (von Hand)
--   Vorschau     beitraege_vorschau: führt den Lauf in einem
--                Sicherungspunkt aus und rollt ihn zurück. Vorschau und Lauf
--                können so nicht auseinanderlaufen.
--
-- Der Lauf ist beliebig oft wiederholbar: Getragen wird das von berechnet_bis
-- und dem eindeutigen Index forderungen_eine_je_zuordnung_und_zeitraum. Eine
-- stornierte Forderung entsteht nicht von selbst neu, weil berechnet_bis
-- gesetzt bleibt; nur die Korrektur (beitragsart_zuordnen) leert es.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Berechnung
-- ---------------------------------------------------------------------------

/**
 * Der Beitrag einer Zuordnung im Jahr von p_stichtag.
 *
 *   ohne_preis   für das Jahr gibt es keinen Preis; betrag_cent ist leer
 *   anteilig     die Mitgliedschaft beginnt in diesem Jahr und eine Zeile
 *                der Staffel deckt den Monat des Beginns: Preis × Anteil,
 *                kaufmännisch gerundet auf volle Euro
 *   voll         sonst der Preis
 */
create function private.beitrag_berechnen(p_zuordnung_id uuid, p_stichtag date)
returns table (betrag_cent integer, anteil_prozent integer, grund text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_jahr   integer := extract(year from p_stichtag)::integer;
  v_z      public.beitragszuordnungen;
  v_beginn date;
  v_preis  integer;
  v_anteil integer := 100;
begin
  select * into v_z from public.beitragszuordnungen where id = p_zuordnung_id;
  if not found then
    return;
  end if;

  v_preis := private.beitragspreis(v_z.beitragsart_id, v_jahr);
  if v_preis is null then
    return query select null::integer, null::integer, 'ohne_preis'::text;
    return;
  end if;

  select m.beginn into v_beginn from public.mitgliedschaften m where m.id = v_z.mitgliedschaft_id;
  if extract(year from v_beginn)::integer = v_jahr then
    select s.anteil_prozent into v_anteil
    from public.beitragsstaffeln s
    where s.beitragsart_id = v_z.beitragsart_id
      and extract(month from v_beginn)::integer between s.monat_von and s.monat_bis;
    v_anteil := coalesce(v_anteil, 100);
  end if;

  if v_anteil = 100 then
    return query select v_preis, 100, 'voll'::text;
  else
    -- round() auf numeric rundet halbe Werte von null weg: kaufmännisch.
    return query select (round(v_preis * v_anteil / 10000.0) * 100)::integer, v_anteil, 'anteilig'::text;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6.2 Wechsel mit dem Alter und nach der Laufzeit
-- ---------------------------------------------------------------------------

/**
 * Die Wechsel, die zum 01.01. von p_jahr anstehen: Zuordnungen ohne
 * gueltig_bis, die vor dem 01.01. beginnen und noch nicht für das Jahr
 * berechnet sind, an einer Mitgliedschaft, die am 01.01. läuft, und deren Art
 *
 *   alter      eine Altersgrenze hat, die die Person am 31.12. des
 *              Vorjahres überschritten hat (Grenze 17: wer im Vorjahr 18
 *              geworden ist; wer am 01.01. 18 wird, wechselt ein Jahr
 *              später). Ohne Geburtsdatum kein Wechsel.
 *   laufzeit   eine Laufzeit hat, die mit dem Vorjahr endet
 *              (Jahr >= Jahr von gueltig_ab + laufzeit_jahre).
 *
 * Ein vom Vorstand geplanter Wechsel geht vor: Die Zuordnung hat dann ein
 * gueltig_bis und erscheint hier nicht.
 */
create function private.wechsel_faellig(p_jahr integer)
returns table (
  zuordnung_id uuid, mitgliedschaft_id uuid, person_id uuid,
  alte_art_id uuid, neue_art_id uuid, grund text, wechsel_gemeldet_am timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select z.id, m.id, m.person_id, a.id, a.nachfolge_id,
         case when a.alter_hoechstens is not null and p.geburtsdatum is not null
                   and extract(year from age(make_date(p_jahr - 1, 12, 31), p.geburtsdatum)) > a.alter_hoechstens
              then 'alter' else 'laufzeit' end,
         z.wechsel_gemeldet_am
  from public.beitragszuordnungen z
  join public.beitragsarten a on a.id = z.beitragsart_id
  join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
  join public.personen p on p.id = m.person_id
  where z.gueltig_bis is null
    and z.gueltig_ab < make_date(p_jahr, 1, 1)
    and (z.berechnet_bis is null or z.berechnet_bis < make_date(p_jahr, 1, 1))
    and m.beginn <= make_date(p_jahr, 1, 1)
    and (m.ende is null or m.ende >= make_date(p_jahr, 1, 1))
    and a.nachfolge_id is not null
    and ((a.alter_hoechstens is not null and p.geburtsdatum is not null
          and extract(year from age(make_date(p_jahr - 1, 12, 31), p.geburtsdatum)) > a.alter_hoechstens)
         or (a.laufzeit_jahre is not null
             and p_jahr >= extract(year from z.gueltig_ab)::integer + a.laufzeit_jahre));
$$;

/**
 * Führt die Wechsel aus, die am Stichtag fällig sind: Die Zuordnung endet am
 * 31.12. des Vorjahres, ab dem 01.01. gilt die Nachfolge. Ab dem 01.12.
 * meldet sie zudem jeden Wechsel zum kommenden 01.01. einmal an die Person,
 * ihren Vertreter und Zahler und an alle mit vollen Rechten. Liefert die
 * Zahl der Wechsel.
 */
create function private.beitragsarten_wechsel(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_jahr   integer := extract(year from p_stichtag)::integer;
  v_w      record;
  v_anzahl integer := 0;
  v_text   text;
  v_preis  integer;
  v_empfaenger uuid;
begin
  for v_w in
    select w.* from private.wechsel_faellig(v_jahr) w
    join public.mitgliedschaften m on m.id = w.mitgliedschaft_id
    where m.beginn <= p_stichtag and (m.ende is null or m.ende >= p_stichtag)
  loop
    update public.beitragszuordnungen set gueltig_bis = make_date(v_jahr - 1, 12, 31) where id = v_w.zuordnung_id;
    insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis)
    values (v_w.mitgliedschaft_id, v_w.neue_art_id, make_date(v_jahr, 1, 1),
            case v_w.grund when 'alter' then 'Wechsel mit dem Alter' else 'Wechsel nach der Laufzeit' end);
    v_anzahl := v_anzahl + 1;
  end loop;

  -- Nachricht vorher, ab dem 01.12., je Wechsel einmal.
  if p_stichtag >= make_date(v_jahr, 12, 1) then
    for v_w in
      select w.* from private.wechsel_faellig(v_jahr + 1) w
      join public.mitgliedschaften m on m.id = w.mitgliedschaft_id
      where m.beginn <= p_stichtag and (m.ende is null or m.ende >= p_stichtag)
        and w.wechsel_gemeldet_am is null
    loop
      v_preis := private.beitragspreis(v_w.neue_art_id, v_jahr + 1);
      v_text := format('Ab dem 01.01.%s gilt für %s die Beitragsart %s statt %s (%s), %s im Jahr.',
        v_jahr + 1, private.person_name(v_w.person_id),
        (select a.name from public.beitragsarten a where a.id = v_w.neue_art_id),
        (select a.name from public.beitragsarten a where a.id = v_w.alte_art_id),
        case v_w.grund when 'alter' then 'Wechsel mit dem Alter' else 'Ende der Laufzeit' end,
        coalesce(private.euro(v_preis), 'Preis noch offen'));

      for v_empfaenger in
        select distinct e.id from (
          select v_w.person_id as id
          union select private.vertreter_von(v_w.person_id)
          union select m.zahler_id from public.mitgliedschaften m where m.id = v_w.mitgliedschaft_id
          union select v.person_id from private.personen_mit_vollen_rechten() v
        ) e where e.id is not null
      loop
        perform private.benachrichtigen(v_empfaenger, v_w.person_id, 'beitragsart_wechsel',
          'Neue Beitragsart ab dem 01.01.', v_text);
      end loop;

      update public.beitragszuordnungen set wechsel_gemeldet_am = now() where id = v_w.zuordnung_id;
    end loop;
  end if;

  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6.1 Der Lauf
-- ---------------------------------------------------------------------------

/**
 * Vollzieht die Austritte, deren Ende vor p_stichtag liegt; wie
 * private.austritte_lauf (Paket 2), aber zum Stichtag des Laufs. So rechnen
 * die Vorschau im Dezember und der Lauf am 01.01. mit derselben aufgelösten
 * Gemeinschaft. Mit heute als Stichtag tut sie dasselbe wie austritte_lauf.
 */
create function private.austritte_bis(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     uuid;
  v_anzahl integer := 0;
begin
  for v_id in
    select m.id from public.mitgliedschaften m
    where m.ende < p_stichtag and m.austritt_vollzogen_am is null
    order by m.ende
  loop
    perform private.austritt_vollziehen(v_id);
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

/**
 * Beiträge nachziehen (Spezifikation 6.1), in dieser Reihenfolge:
 *
 *   1. Austritte bis zum Stichtag und aufgelöste Gemeinschaften
 *      (private.austritte_bis)
 *   2. Wechsel mit dem Alter und nach der Laufzeit
 *   3. je Zuordnung, die am Stichtag gilt, an einer Mitgliedschaft, die am
 *      Stichtag läuft, und die für das Jahr noch nicht berechnet ist: die
 *      Forderung des Jahres. Ohne Preis übersprungen, berechnet_bis bleibt.
 *      Betrag 0 ergibt keine Forderung, berechnet_bis wird trotzdem gesetzt.
 *   4. ein Sammeleintrag im Protokoll, wenn etwas entstanden ist
 *   5. am 01.01. eine Nachricht an alle mit vollen Rechten
 */
create function private.beitraege_nachziehen(p_stichtag date default private.heute())
returns table (erzeugt integer, summe_cent integer, uebersprungen integer)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_stichtag date := coalesce(p_stichtag, private.heute());
  v_jahr     integer := extract(year from coalesce(p_stichtag, private.heute()))::integer;
  v_ende     date;
  v_z        record;
  v_b        record;
  v_art      text;
  v_id       uuid;
  v_erzeugt  integer := 0;
  v_summe    integer := 0;
  v_ueber    integer := 0;
begin
  v_ende := make_date(v_jahr, 12, 31);

  -- Zwei Läufe zugleich (Cron und Knopf) warten aufeinander.
  perform pg_advisory_xact_lock(hashtext('beitraege_nachziehen'));

  -- 1. und 2.
  perform private.austritte_bis(v_stichtag);
  perform private.beitragsarten_wechsel(v_stichtag);

  -- 3.
  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'beitragslauf', 'jahr', v_jahr)::text, true);

  for v_z in
    select z.id, z.beitragsart_id, m.id as mitgliedschaft_id, m.person_id
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    where z.gueltig_ab <= v_stichtag
      and (z.gueltig_bis is null or z.gueltig_bis >= v_stichtag)
      and m.beginn <= v_stichtag
      and (m.ende is null or m.ende >= v_stichtag)
      and (z.berechnet_bis is null or z.berechnet_bis < v_ende)
    order by m.nummer
    for update of z
  loop
    select * into v_b from private.beitrag_berechnen(v_z.id, v_stichtag);

    if v_b.grund = 'ohne_preis' then
      v_ueber := v_ueber + 1;
      continue;
    end if;

    if v_b.betrag_cent > 0 then
      select a.name into v_art from public.beitragsarten a where a.id = v_z.beitragsart_id;
      v_id := null;
      insert into public.forderungen
        (person_id, mitgliedschaft_id, art, zeitraum, betrag_cent, bezeichnung, faellig_ab, beitragszuordnung_id)
      values (
        v_z.person_id, v_z.mitgliedschaft_id, 'beitrag', v_jahr::text, v_b.betrag_cent,
        format('Mitgliedsbeitrag %s (%s%s)', v_jahr, v_art,
               case when v_b.anteil_prozent < 100 then format(', anteilig %s %%', v_b.anteil_prozent) else '' end),
        v_stichtag, v_z.id)
      on conflict (beitragszuordnung_id, zeitraum) where storniert_am is null and beitragszuordnung_id is not null
      do nothing
      returning id into v_id;

      if v_id is not null then
        v_erzeugt := v_erzeugt + 1;
        v_summe := v_summe + v_b.betrag_cent;
      end if;
    end if;

    update public.beitragszuordnungen set berechnet_bis = v_ende where id = v_z.id;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);

  -- 4. Den Sammeleintrag beginnt der Trigger, aber nicht vollständig: Im
  -- Modus fremd übergeht er die eigene Forderung dessen, der den Lauf von
  -- Hand startet, und über pg_cron ohne Anmeldung alle. Anzahl und Summe
  -- setzt deshalb der Lauf selbst. Danach schließt er den Eintrag ab: Die
  -- txid bekommt das Jahr angehängt, damit der Trigger einen weiteren Lauf
  -- in derselben Transaktion (etwa für das nächste Jahr) nicht in diesen
  -- Eintrag zählt und nicht an zwei Einträgen scheitert.
  if v_erzeugt > 0 then
    update public.protokoll p
       set kennung = p.kennung || jsonb_build_object('jahr', v_jahr, 'anzahl', v_erzeugt, 'betrag_cent', v_summe,
                                                     'txid', txid_current()::text || '/' || v_jahr)
     where p.tabelle = 'forderungen' and p.aktion = 'ereignis' and p.ereignis = 'beitragslauf'
       and p.kennung ->> 'txid' = txid_current()::text
       and p.geaendert_am = now();
    if not found then
      insert into public.protokoll (tabelle, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
      values ('forderungen', 'ereignis', 'beitragslauf', '{}'::jsonb,
              jsonb_build_object('jahr', v_jahr, 'aktion', 'angelegt', 'anzahl', v_erzeugt,
                                 'betrag_cent', v_summe, 'txid', txid_current()::text || '/' || v_jahr),
              private.handelnde_person(), private.anmeldung());
    end if;
  end if;

  -- 5. Am 01.01. einmal die Nachricht an die Verwaltung.
  if v_stichtag = make_date(v_jahr, 1, 1)
     and not exists (select 1 from public.benachrichtigungen b
                      where b.art = 'beitragslauf' and b.titel = format('Beitragslauf %s', v_jahr)) then
    perform private.verwaltung_benachrichtigen(null, 'beitragslauf', format('Beitragslauf %s', v_jahr),
      format('Der Beitragslauf für %s hat %s Forderungen über %s erzeugt.%s', v_jahr, v_erzeugt, private.euro(v_summe),
             case when v_ueber > 0
                  then format(' %s Zuordnungen sind ohne Preis übersprungen; sie entstehen, sobald der Preis eingetragen ist.', v_ueber)
                  else '' end));
  end if;

  return query select v_erzeugt, v_summe, v_ueber;
end;
$$;

-- Täglich um 3:00 UTC, in Berlin 4:00 oder 5:00: nach den Austritten
-- (23:10 UTC) und vor dem Morgen.
select cron.schedule('beitraege', '0 3 * * *', 'select private.beitraege_nachziehen()');

/** Beiträge nachziehen von Hand (ersetzt fee_run_execute). */
create function public.beitraege_nachziehen_jetzt()
returns table (erzeugt integer, summe_cent integer, uebersprungen integer)
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query select * from private.beitraege_nachziehen(private.heute());
end;
$$;

-- ---------------------------------------------------------------------------
-- 6.3 Vorschau
-- ---------------------------------------------------------------------------

/**
 * Was der Lauf für p_jahr erzeugen würde: für den 01.01. oder, im laufenden
 * Jahr, für heute. Die Vorschau führt den Lauf selbst aus und rollt ihn
 * zurück; Lauf und Vorschau rechnen so immer gleich.
 *
 *   forderungen          Anzahl und Summe dessen, was entstehen würde
 *   ohne_beitragsart     laufende Mitgliedschaften ohne gültige Zuordnung
 *   ohne_preis           Zuordnungen, für die der Preis fehlt
 *   wechsel              anstehende Wechsel mit dem Alter, nach der Laufzeit
 *                        und durch aufgelöste Gemeinschaften
 *   ohne_geburtsdatum    Zuordnungen mit Altersgrenze ohne Geburtsdatum
 *   paar_unvollstaendig  Paar-Art ohne Gemeinschaft mit zwei laufenden
 *                        Mitgliedschaften
 */
create function public.beitraege_vorschau(p_jahr integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute    date := private.heute();
  v_jahr     integer := coalesce(p_jahr, extract(year from private.heute())::integer);
  v_tag      date;
  v_lauf     record;
  v_wechsel  jsonb;
  v_ohne_art jsonb;
  v_ohne_preis jsonb;
  v_ohne_geb jsonb;
  v_paar     jsonb;
begin
  perform private.pruefe_volle_rechte();

  if v_jahr < extract(year from v_heute)::integer or v_jahr > 2200 then
    raise exception 'Die Vorschau gibt es für das laufende und die kommenden Jahre.' using errcode = 'invalid_parameter_value';
  end if;
  v_tag := case when v_jahr = extract(year from v_heute)::integer then v_heute else make_date(v_jahr, 1, 1) end;

  begin
    -- Austritte bis zum Stichtag, wie der Lauf sie vollzieht; danach steht
    -- fest, welche Gemeinschaften sich auflösen.
    perform private.austritte_bis(v_tag);

    -- Vor dem Lauf: was er wechseln wird, und die Wechsel durch aufgelöste
    -- Gemeinschaften zum 01.01. des Jahres.
    select coalesce(jsonb_agg(x.zeile order by x.name), '[]'::jsonb) into v_wechsel
    from (
      select private.person_name(w.person_id) as name,
             jsonb_build_object('mitgliedschaft_id', w.mitgliedschaft_id, 'person_id', w.person_id,
               'name', private.person_name(w.person_id),
               'alte_art', (select a.name from public.beitragsarten a where a.id = w.alte_art_id),
               'neue_art', (select a.name from public.beitragsarten a where a.id = w.neue_art_id),
               'grund', w.grund) as zeile
      from private.wechsel_faellig(v_jahr) w
      join public.mitgliedschaften m on m.id = w.mitgliedschaft_id
      where m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      union all
      select private.person_name(m.person_id),
             jsonb_build_object('mitgliedschaft_id', m.id, 'person_id', m.person_id,
               'name', private.person_name(m.person_id),
               'alte_art', alt_a.name, 'neue_art', neu_a.name, 'grund', 'gemeinschaft')
      from public.beitragszuordnungen neu
      join public.beitragszuordnungen alt
        on alt.mitgliedschaft_id = neu.mitgliedschaft_id and alt.gueltig_bis = neu.gueltig_ab - 1
      join public.beitragsarten alt_a on alt_a.id = alt.beitragsart_id and alt_a.gemeinschaft <> 'keine'
      join public.beitragsarten neu_a on neu_a.id = neu.beitragsart_id and neu_a.gemeinschaft = 'keine'
      join public.mitgliedschaften m on m.id = neu.mitgliedschaft_id
      where neu.gueltig_ab = make_date(v_jahr, 1, 1)
        and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
    ) x;

    -- Der Lauf selbst, danach zurückgerollt.
    select * into v_lauf from private.beitraege_nachziehen(v_tag);

    select coalesce(jsonb_agg(jsonb_build_object(
             'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id)) order by m.nummer), '[]'::jsonb)
      into v_ohne_art
    from public.mitgliedschaften m
    where m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and private.zuordnung_am(m.id, v_tag) is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'zuordnung_id', z.id, 'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_ohne_preis
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and private.beitragspreis(z.beitragsart_id, v_jahr) is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'zuordnung_id', z.id, 'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_ohne_geb
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    join public.personen p on p.id = m.person_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and a.alter_hoechstens is not null and p.geburtsdatum is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_paar
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and a.gemeinschaft = 'paar'
      and (select count(*) from public.mitgliedschaften x
            join public.beitragsgemeinschaften g on g.id = x.beitragsgemeinschaft_id and g.aufgeloest_am is null
            where x.beitragsgemeinschaft_id = m.beitragsgemeinschaft_id
              and x.beginn <= v_tag and (x.ende is null or x.ende >= v_tag)) <> 2;

    raise exception 'Vorschau zurückrollen' using errcode = 'TV001';
  exception when sqlstate 'TV001' then
    null;
  end;

  return jsonb_build_object(
    'jahr', v_jahr,
    'stichtag', v_tag,
    'forderungen', jsonb_build_object('anzahl', v_lauf.erzeugt, 'summe_cent', v_lauf.summe_cent),
    'uebersprungen', v_lauf.uebersprungen,
    'ohne_beitragsart', v_ohne_art,
    'ohne_preis', v_ohne_preis,
    'wechsel', v_wechsel,
    'ohne_geburtsdatum', v_ohne_geb,
    'paar_unvollstaendig', v_paar);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.beitraege_nachziehen_jetzt() from public, anon, authenticated;
revoke execute on function public.beitraege_vorschau(integer) from public, anon, authenticated;

-- Was Policies aufrufen (Pakete 1 und 3, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;
grant execute on function private.sieht_abrechnung_von(uuid) to authenticated;
grant execute on function private.sieht_abrechnung_der_mitgliedschaft(uuid) to authenticated;

grant execute on function public.beitraege_nachziehen_jetzt() to authenticated;
grant execute on function public.beitraege_vorschau(integer) to authenticated;
