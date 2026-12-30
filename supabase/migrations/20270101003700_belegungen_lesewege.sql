-- ===========================================================================
-- Belegungen schneller lesen: Plan, eigene Buchungen, offene Spiele, Kontingent
--
-- Problem: Beim Start eines Mitglieds laufen tagesplan, meine_buchungen und
-- offene_spiele. Mit den Daten eines Vereins (300 Mitglieder, 33.000
-- Belegungen) brauchten sie 130 bis 260 ms je Aufruf. Drei Ursachen:
--   1. Die Rechte wurden je Zeile neu geprüft (belegung_sichtbar,
--      belegung_namen_sichtbar, suche_sichtbar), rund 2 ms je Zeile, obwohl
--      Rolle und Einstellung für alle Zeilen gleich sind.
--   2. Grenzen über upper(zeit) und lower(zeit) nutzen den GiST-Index auf
--      zeit nicht. Gelesen wurden alle Belegungen seit Vereinsbeginn.
--   3. offene_spiele las je Treffer alle Mitspieler.
--
-- Lösung:
--   Neu         private.belegungen_sicht: die drei Sichtbarkeitsregeln für
--               viele Belegungen auf einmal, Rolle und Einstellung einmal je
--               Aufruf. Die Regeln stehen nur noch dort.
--   Umgestellt  private.belegung_sichtbar und belegung_namen_sichtbar
--               (Policies auf belegungen und mitspieler) fragen
--               belegungen_sicht für eine Belegung, tagesplan und
--               offene_spiele einmal für alle. passt_zur_suche behält ihre
--               Regel und plant nicht mehr je Suche neu.
--   Entfernt    private.suche_sichtbar; nur tagesplan nutzte sie.
--   Gelesen     wird über die vorhandenen Indizes: zeit && ... (GiST),
--               belegungen_person_idx, mitspieler_person_idx. Kein neuer
--               Index.
--   Ebenso      private.offene_buchungen (mein_kontingent, Buchen),
--               person_belegungen und plaetze_uebersicht.
--
-- Wer was sieht, ändert sich nicht. Einziger Unterschied: Bei gleicher
-- Anfangszeit (und in meine_buchungen und offene_spiele bei Mitspielern mit
-- gleichem Nachnamen) war die Reihenfolge zufällig, jetzt entscheidet die
-- Kennung.
--
-- Abwärtskompatibel: Signaturen, Spalten und Rechte aller RPCs bleiben.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Die Regeln, für viele Belegungen auf einmal
-- ---------------------------------------------------------------------------

/**
 * Passt die Person zur Suche? Ohne LK passt sie nur, wenn die Obergrenze
 * offen ist. „Für“ kennt weiblich und männlich; divers passt zu beiden.
 * Regel wie bisher; plpgsql statt sql, damit der Plan je Verbindung bleibt
 * und nicht je Suche neu entsteht.
 */
create or replace function private.passt_zur_suche(
  p_person uuid, p_lk_von numeric, p_lk_bis numeric, p_fuer public.geschlecht
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_lk_text    text;
  v_geschlecht public.geschlecht;
  v_lk         numeric;
begin
  select p.lk, p.geschlecht into v_lk_text, v_geschlecht from public.personen p where p.id = p_person;
  v_lk := private.lk_zahl(v_lk_text);
  return case when v_lk is null then p_lk_bis is null or p_lk_bis >= 25
              else (p_lk_von is null or v_lk >= p_lk_von)
               and (p_lk_bis is null or v_lk <= p_lk_bis)
         end
     and (p_fuer is null or v_geschlecht = p_fuer or v_geschlecht = 'divers') is true;
end;
$$;

/**
 * Was die handelnde Person von diesen Belegungen sieht. Die einzige Stelle
 * für die drei Regeln; Policies und RPCs fragen hier. Eine Zeile je
 * gefundener Belegung.
 *
 * sichtbar        Die Belegung überhaupt (Spezifikation 2.8): Die
 *                 Platzverwaltung sieht alle, Mitglieder was vor weniger als
 *                 7 Tagen endete oder wo sie Bucher oder Mitspieler sind.
 * suche_sichtbar  Die Suche nach Mitspielern: Bucher, Mitspieler, die
 *                 Platzverwaltung und wer zum Filter passt. Nur bis zum
 *                 Spielbeginn: Danach kann niemand mehr mitspielen, und
 *                 sucht_mitspieler bleibt an der Buchung stehen. Ohne diese
 *                 Grenze blieben die Namen noch eine Woche nach dem Spiel für
 *                 alle sichtbar, die zur Suche gepasst hätten. Ob noch ein
 *                 Platz frei ist, prüft diese Spalte nicht.
 * namen_sichtbar  Bucher, Mitspieler, Gäste und ihre IDs (TCM-120): wenn
 *                 buchung.namen_sichtbar an ist, für die Platzverwaltung, bei
 *                 allem außer Buchungen, für Beteiligte, und bei einer
 *                 sichtbaren Suche, solange ein Platz frei ist. Sagt nichts
 *                 darüber, ob die Belegung überhaupt sichtbar ist.
 * bin_dabei       Die handelnde Person ist Mitspieler (nicht Bucher).
 * frei            Freie Plätze; null bei einer Art ohne Spielerzahl.
 */
create function private.belegungen_sicht(p_belegungen uuid[])
returns table (
  belegung_id uuid, sichtbar boolean, namen_sichtbar boolean, suche_sichtbar boolean,
  bin_dabei boolean, frei integer
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_ich        uuid    := private.handelnde_person();
  v_mitglied   boolean := private.ist_mitglied(v_ich);
  v_plaetze    boolean := private.darf_plaetze();
  v_alle_namen boolean := v_plaetze or private.einstellung_wahr('buchung.namen_sichtbar', true);
begin
  return query
    with besetzung as materialized (
      select m.belegung_id, count(*)::integer as anzahl, bool_or(m.person_id = v_ich) is true as dabei
      from public.mitspieler m
      where m.belegung_id = any (p_belegungen)
      group by m.belegung_id)
    select b.id,
           v_plaetze or (v_mitglied and (upper(b.zeit) > now() - interval '7 days' or s.beteiligt)),
           v_alle_namen or b.sorte <> 'buchung' or s.beteiligt
             or (s.suche and coalesce(a.max_spieler - 1 - m.anzahl > 0, false)),
           s.suche,
           m.dabei,
           a.max_spieler - 1 - m.anzahl
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join besetzung g on g.belegung_id = b.id
    cross join lateral (select coalesce(g.anzahl, 0) as anzahl, coalesce(g.dabei, false) as dabei) m
    -- offset 0: Der Planer soll passt_zur_suche nicht je Verwendung von suche
    -- erneut aufrufen.
    cross join lateral (
      select t.beteiligt,
             b.sucht_mitspieler and v_ich is not null and lower(b.zeit) > now()
               and (t.beteiligt or v_plaetze
                    or private.passt_zur_suche(v_ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer)) as suche
      from (select coalesce(b.person_id = v_ich, false) or m.dabei as beteiligt) t
      offset 0) s
    where b.id = any (p_belegungen);
end;
$$;

revoke execute on function private.belegungen_sicht(uuid[]) from public, anon, authenticated;

/**
 * Sieht die handelnde Person die Belegung? Grundlage der Policies auf
 * belegungen und mitspieler. Regel: private.belegungen_sicht.
 */
create or replace function private.belegung_sichtbar(p_belegung uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce((select s.sichtbar from private.belegungen_sicht(array[p_belegung]) s), false);
end;
$$;

/**
 * Sieht die handelnde Person die Namen dieser Belegung (Bucher, Mitspieler,
 * Gäste und ihre IDs)? Für die Policy auf mitspieler. Regel:
 * private.belegungen_sicht.
 */
create or replace function private.belegung_namen_sichtbar(p_belegung uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce((select s.namen_sichtbar from private.belegungen_sicht(array[p_belegung]) s), false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. tagesplan
-- ---------------------------------------------------------------------------

/**
 * Alle geltenden Belegungen eines Tages für den Plan. Bisher day_schedule.
 * Sammel 2, S11: Der Bucher steht nicht unter den Mitspielern (bucher_id);
 * die Mitspieler kommen immer in derselben Reihenfolge, Personen vor Gästen,
 * nach Nachname, Vorname und Kennung. spieler_ids[i] gehört so zu
 * spieler[i].
 *
 * TCM-120: Sieht der Betrachter die Namen nicht (private.belegungen_sicht),
 * sind bucher_name und bucher_id null und spieler, spieler_ids und gaeste
 * leer. Die Clients erkennen das an sorte = 'buchung' und bucher_id is null.
 * sucht_mitspieler ist dann immer falsch, und nach Spielbeginn für alle.
 */
create or replace function public.tagesplan(p_tag date)
returns table (
  belegung_id uuid, platz_id uuid, beginn timestamptz, ende timestamptz, sorte public.belegungssorte,
  art_schluessel text, art_name text, titel text, bucher_name text, bucher_id uuid,
  ist_eigene boolean, spieler text[], spieler_ids uuid[], gaeste text[], sucht_mitspieler boolean,
  frei integer, bin_dabei boolean, serie_id uuid,
  suche_lk_von numeric, suche_lk_bis numeric, suche_fuer public.geschlecht
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_ich uuid;
  v_ids uuid[];
begin
  perform private.pruefe_mitglied();
  v_ich := private.handelnde_person();
  v_ids := array(
    select b.id from public.belegungen b
    where b.storniert_am is null
      and b.zeit && tstzrange((p_tag::timestamp) at time zone 'Europe/Berlin',
                              ((p_tag + 1)::timestamp) at time zone 'Europe/Berlin', '[)'));

  return query
    with spieler as materialized (
      select m.belegung_id,
             array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                m.gast_name)
                       order by m.person_id is null, lower(mp.nachname), lower(mp.vorname), lower(m.gast_name), m.id)
               as spieler,
             array_agg(m.person_id order by lower(mp.nachname), lower(mp.vorname), m.id)
               filter (where m.person_id is not null) as spieler_ids,
             array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null) as gaeste
      from public.mitspieler m
      left join public.personen mp on mp.id = m.person_id
      where m.belegung_id = any (v_ids)
      group by m.belegung_id)
    select b.id, b.platz_id, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           case when n.sichtbar and b.person_id is not null then private.person_name(b.person_id) end,
           case when n.sichtbar then b.person_id end,
           b.person_id = v_ich,
           coalesce(case when n.sichtbar then sp.spieler end, '{}'::text[]),
           coalesce(case when n.sichtbar then sp.spieler_ids end, '{}'::uuid[]),
           coalesce(case when n.sichtbar then sp.gaeste end, '{}'::text[]),
           n.suche,
           coalesce(greatest(s.frei, 0), 0),
           s.bin_dabei,
           b.serie_id,
           case when n.suche then b.suche_lk_von end,
           case when n.suche then b.suche_lk_bis end,
           case when n.suche then b.suche_fuer end
    from private.belegungen_sicht(v_ids) s
    -- Sind die Namen verborgen, zeigt der Plan auch die Suche nicht: Sonst
    -- stünde „Mitspieler gesucht“ an einer Buchung ohne Namen (volles Spiel,
    -- an dem die Suche stehen blieb).
    cross join lateral (select s.namen_sichtbar as sichtbar, s.namen_sichtbar and s.suche_sichtbar as suche) n
    join public.belegungen b on b.id = s.belegung_id
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join spieler sp on sp.belegung_id = b.id
    -- v_ids noch einmal: Der Planer weiß sonst nicht, dass es wenige sind.
    where b.id = any (v_ids)
      and s.sichtbar
    order by lower(b.zeit), b.id;
end;
$$;

-- suche_sichtbar brauchte nur tagesplan; der fragt jetzt belegungen_sicht.
drop function private.suche_sichtbar(uuid);

-- ---------------------------------------------------------------------------
-- 3. offene_spiele
-- ---------------------------------------------------------------------------

/**
 * Buchungen, die Mitspieler suchen, im Fenster p_von bis p_bis (Vorgabe:
 * ab jetzt, Vorlauf), mit freiem Platz. Eine eingeschränkte Suche sehen
 * Bucher, Mitspieler, die Platzverwaltung und wer passt; begonnene Spiele
 * fehlen, auch wenn p_von in der Vergangenheit liegt (beides
 * private.belegungen_sicht). Bisher open_matches.
 */
create or replace function public.offene_spiele(p_von date default null, p_bis date default null)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz,
  art_schluessel text, art_name text, bucher_name text, bucher_id uuid, spieler text[],
  frei integer, ist_eigene boolean, bin_dabei boolean,
  lk_von numeric, lk_bis numeric, fuer public.geschlecht
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_ich uuid;
  v_von timestamptz;
  v_bis timestamptz;
  v_ids uuid[];
begin
  perform private.pruefe_mitglied();
  v_ich := private.handelnde_person();
  v_von := greatest(coalesce((p_von::timestamp) at time zone 'Europe/Berlin', now()), now());
  v_bis := coalesce(((p_bis + 1)::timestamp) at time zone 'Europe/Berlin',
                    now() + make_interval(days => private.einstellung_zahl('buchung.vorlauf_tage', 7)));
  -- Ein leeres Fenster hat keine Spiele; tstzrange würde werfen.
  if v_bis <= v_von then
    return;
  end if;

  v_ids := array(
    select b.id from public.belegungen b
    where b.storniert_am is null
      and b.sucht_mitspieler
      and b.zeit && tstzrange(v_von, v_bis, '[)')
      -- Das Fenster gilt für den Beginn; && findet auch, was vorher begann.
      and lower(b.zeit) >= v_von);

  return query
    with spieler as materialized (
      select m.belegung_id,
             array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                m.gast_name)
                       order by mp.nachname nulls last, m.gast_name, m.id) as spieler
      from public.mitspieler m
      left join public.personen mp on mp.id = m.person_id
      where m.belegung_id = any (v_ids)
      group by m.belegung_id)
    select b.id, p.name, lower(b.zeit), upper(b.zeit), a.schluessel, a.name,
           private.person_name(b.person_id), b.person_id,
           coalesce(sp.spieler, '{}'::text[]),
           s.frei,
           b.person_id = v_ich,
           s.bin_dabei,
           b.suche_lk_von, b.suche_lk_bis, b.suche_fuer
    from private.belegungen_sicht(v_ids) s
    join public.belegungen b on b.id = s.belegung_id
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join spieler sp on sp.belegung_id = b.id
    where b.id = any (v_ids)
      and s.sichtbar and s.suche_sichtbar and s.frei > 0
    order by lower(b.zeit), b.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. meine_buchungen
-- ---------------------------------------------------------------------------

/**
 * Die geltenden Belegungen einer Person, als Bucher oder Mitspieler. Mit p_ab
 * nur, was dann oder später endet: einschließlich, damit zählt, was genau um
 * Mitternacht endet.
 *
 * Sucht je Weg über einen Index; ein „oder“ über beide läse alle Belegungen.
 */
create function private.belegungen_von(p_person uuid, p_ab timestamptz default '-infinity')
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_dabei uuid[] := array(select m.belegung_id from public.mitspieler m where m.person_id = p_person);
begin
  return array(
    select b.id from public.belegungen b
    where b.person_id = p_person and b.storniert_am is null and upper(b.zeit) >= p_ab
    union
    select b.id from public.belegungen b
    where b.id = any (v_dabei) and b.storniert_am is null and upper(b.zeit) >= p_ab);
end;
$$;

revoke execute on function private.belegungen_von(uuid, timestamptz) from public, anon, authenticated;

/** Geltende Buchungen der handelnden Person als Bucher oder Mitspieler, ab p_ab (Vorgabe heute). Bisher my_bookings. */
create or replace function public.meine_buchungen(p_ab date default null)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz,
  art_schluessel text, art_name text, titel text, sorte public.belegungssorte,
  bucher_name text, spieler text[], bin_bucher boolean
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_ich uuid;
  v_ab  timestamptz;
  v_ids uuid[];
begin
  perform private.pruefe_mitglied();
  v_ich := private.handelnde_person();
  v_ab := (coalesce(p_ab, private.heute())::timestamp) at time zone 'Europe/Berlin';

  v_ids := private.belegungen_von(v_ich, v_ab);

  return query
    with spieler as materialized (
      select m.belegung_id,
             array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                m.gast_name)
                       order by mp.nachname nulls last, m.gast_name, m.id) as spieler
      from public.mitspieler m
      left join public.personen mp on mp.id = m.person_id
      where m.belegung_id = any (v_ids)
      group by m.belegung_id)
    select b.id, p.name, lower(b.zeit), upper(b.zeit), a.schluessel, a.name, b.titel, b.sorte,
           private.person_name(b.person_id),
           coalesce(sp.spieler, '{}'::text[]),
           b.person_id = v_ich
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join spieler sp on sp.belegung_id = b.id
    where b.id = any (v_ids)
    order by lower(b.zeit), b.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Kontingent
-- ---------------------------------------------------------------------------

/** Künftige geltende Buchungen einer Person, die aufs Kontingent zählen. Bisher open_booking_count. */
create or replace function private.offene_buchungen(p_person uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct b.id)::integer
  from public.belegungen b
  join public.belegungsarten a on a.id = b.belegungsart_id
  where b.storniert_am is null
    and b.sorte = 'buchung'
    and a.zaehlt_kontingent
    -- Endet nach jetzt; so geschrieben nutzt es den Index auf zeit.
    and b.zeit && tstzrange(now(), null, '[)')
    and (b.person_id = p_person
         or exists (select 1 from public.mitspieler m
                     where m.belegung_id = b.id and m.person_id = p_person));
$$;

-- ---------------------------------------------------------------------------
-- 6. Verwaltung: Akte und Platzübersicht
-- ---------------------------------------------------------------------------

/**
 * Die geltenden Buchungen einer Person, als Bucher oder Mitspieler, die
 * jüngsten zuerst (höchstens 120). Für die Akte in der Verwaltung; ersetzt
 * dort das direkte Lesen von belegungen.person_id und mitspieler. Nur für die
 * Platzverwaltung (Platzwart, Vorstand, App Admin).
 *
 * spieler nennt die anderen Personen der Buchung ohne p_person, den Bucher
 * zuerst; gaeste die Gäste.
 */
create or replace function public.person_belegungen(p_person uuid)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz, sorte public.belegungssorte,
  art_schluessel text, art_name text, titel text, ist_bucher boolean, bucher_name text,
  spieler text[], gaeste text[], angelegt_am timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
declare
  v_ids uuid[];
begin
  perform private.pruefe_platzverwaltung();
  v_ids := private.belegungen_von(p_person);
  v_ids := array(
    select b.id from public.belegungen b
    where b.id = any (v_ids)
    order by lower(b.zeit) desc, b.id
    limit 120);

  return query
    with spieler as materialized (
      select m.belegung_id,
             array_agg(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), '')
                       order by lower(mp.nachname), lower(mp.vorname), m.id)
               filter (where m.person_id is not null and m.person_id <> p_person
                         and btrim(coalesce(mp.vorname, '') || coalesce(mp.nachname, '')) <> '') as spieler,
             array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null) as gaeste
      from public.mitspieler m
      left join public.personen mp on mp.id = m.person_id
      where m.belegung_id = any (v_ids)
      group by m.belegung_id)
    select b.id, p.name, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           b.person_id = p_person,
           private.person_name(b.person_id),
           (case when b.person_id is distinct from p_person then array_remove(array[private.person_name(b.person_id)], null)
                 else '{}'::text[] end)
           || coalesce(sp.spieler, '{}'::text[]),
           coalesce(sp.gaeste, '{}'::text[]),
           b.angelegt_am
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join spieler sp on sp.belegung_id = b.id
    where b.id = any (v_ids)
    order by lower(b.zeit) desc, b.id;
end;
$$;

/** Alle Plätze, auch stillgelegte, mit der Zahl ihrer offenen Belegungen. */
create or replace function public.plaetze_uebersicht()
returns table (
  id uuid, name text, kurzname text, zusatz text, "position" integer, aktiv boolean, offene_belegungen integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();
  return query
    select p.id, p.name, p.kurzname, p.zusatz, p.position, p.aktiv, count(b.id)::integer
    from public.plaetze p
    left join public.belegungen b
      on b.platz_id = p.id and b.storniert_am is null and b.zeit && tstzrange(now(), null, '[)')
    group by p.id
    order by p.position, p.name;
end;
$$;
