-- ===========================================================================
-- Namen im Belegungsplan abschaltbar (TCM-120, Teil 1: Datenbank)
--
-- Bisher sieht jedes Mitglied im Plan, wer einen Platz gebucht hat und wer
-- mitspielt. Der Verein will das abschalten können. Das ist eine Frage des
-- Datenschutzes: Die Namen dürfen dann auf keinem Weg mehr beim Mitglied
-- ankommen, weder über die RPCs noch über die Tabellen direkt.
--
-- Regel (abgestimmt mit Lucas, 16.12.2026): Die Namen einer Belegung
-- (Bucher, Mitspieler, Gäste, samt ihren IDs) sieht, wenn eines gilt:
--   1. buchung.namen_sichtbar ist an,
--   2. private.darf_plaetze() (Platzwart, Vorstand, App Admin),
--   3. die Belegung ist keine Buchung (Sperrung, Training, Serientermin),
--   4. Bucher oder ein Mitspieler ist eine Person, für die die handelnde
--      Person handeln darf (sie selbst oder etwa ihr Kind; die betroffene
--      Person gehört immer dazu). Wer beteiligt ist, sieht alle Namen,
--   5. die Buchung sucht Mitspieler, hat noch nicht begonnen, es ist noch
--      ein Platz frei, und der Betrachter darf die Suche sehen (wie
--      offene_spiele).
-- Sonst sieht das Mitglied nur, dass der Platz gebucht ist: Zeit, Platz,
-- Art, frei und sucht_mitspieler bleiben.
--
-- Neu:
--   Einstellung buchung.namen_sichtbar (wahrheitswert, an, für Mitglieder
--               lesbar; ändern wie alle über einstellungen_setzen)
--   Funktion    private.belegung_namen_sichtbar (die Regel, für RPCs und
--               Policy), private.suche_sichtbar (Punkt 5, wie bisher
--               s.sichtbar in tagesplan)
--   RPC         person_belegungen für die Akte (nur Platzverwaltung)
-- Geändert:
--   tagesplan   bei verborgenen Namen: bucher_name und bucher_id null,
--               spieler, spieler_ids und gaeste leer
--   Policy      mitspieler_lesen zusätzlich mit belegung_namen_sichtbar
--   Rechte      belegungen.person_id ist für authenticated nicht mehr lesbar,
--               unabhängig von der Einstellung. Eine Zeilen-Policy kann keine
--               Spalte verbergen, und die Zeilen müssen sichtbar bleiben,
--               damit Realtime weiter meldet (realtime.apply_rls lässt Spalten
--               ohne Recht weg).
-- offene_spiele liefert nur Spiele mit freiem Platz an Betrachter, die die
-- Suche sehen; dort gilt Punkt 5 in jedem Zweig. Neu ist dort nur die Grenze
-- Spielbeginn: Eine Suche gilt, solange man noch mitspielen kann. Das gilt
-- auch für Punkt 5 (private.suche_sichtbar).
--
-- Abwärtskompatibel: Die Einstellung steht nach dem Ausrollen auf an, der
-- Plan sieht also aus wie bisher. tagesplan behält Signatur und Spalten;
-- verborgene Namen kommen als null und leere Felder, die alte App-Versionen
-- schon kennen (bucher_name ist nullbar, die Felder können leer sein).
-- person_id auf belegungen und mitspieler direkt liest keine App; einzig die
-- Akte im Web (MitgliedAkte.tsx) las sie, sie wechselt im selben PR auf
-- person_belegungen. Während des Deploys fehlen dem alten Web in der Akte
-- kurz die Buchungen.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Einstellung
-- ---------------------------------------------------------------------------
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung, nur_verwaltung) values
  ('buchung.namen_sichtbar', 'true'::jsonb, 'wahrheitswert', 'Namen in der Belegung',
   'An: Jedes Mitglied sieht in der Belegung, wer gebucht hat und wer mitspielt. Aus: Nur Beteiligte, ihre Eltern '
   || 'und die Platzverwaltung sehen die Namen; die anderen sehen nur, dass der Platz gebucht ist. Sucht '
   || 'eine Buchung Mitspieler, sehen die Namen weiter alle, die mitspielen könnten.', false);

-- ---------------------------------------------------------------------------
-- 2. Die Regel
-- ---------------------------------------------------------------------------

/**
 * Darf die betroffene Person die Suche nach Mitspielern dieser Belegung
 * sehen? Bucher, Mitspieler, die Platzverwaltung und wer zum Filter passt.
 * Dieselbe Bedingung steht in offene_spiele; tagesplan nimmt sie von hier.
 * Ob noch ein Platz frei ist, prüft die Funktion nicht.
 *
 * Eine Suche gilt nur bis zum Spielbeginn: Danach kann niemand mehr
 * mitspielen (buchung_mitspielen lehnt ab), und sucht_mitspieler bleibt an
 * der Buchung stehen. Ohne diese Grenze blieben die Namen noch eine Woche
 * nach dem Spiel für alle sichtbar, die zur Suche gepasst hätten.
 */
create function private.suche_sichtbar(p_belegung uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select b.sucht_mitspieler
       and i.ich is not null
       and lower(b.zeit) > now()
       and (b.person_id = i.ich
            or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = i.ich)
            or private.darf_plaetze()
            or private.passt_zur_suche(i.ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer))
    from public.belegungen b
    cross join (select private.betroffene_person() as ich) i
    where b.id = p_belegung), false);
$$;

/**
 * Sieht der Betrachter die Namen dieser Belegung (Bucher, Mitspieler, Gäste
 * und ihre IDs)? Die ganze Regel aus TCM-120 an einer Stelle; tagesplan und
 * die Policy auf mitspieler fragen hier. Ob die Belegung überhaupt sichtbar
 * ist, sagt weiter private.belegung_sichtbar.
 *
 * Punkt 4 fragt private.darf_handeln_fuer: Das gilt für die handelnde Person
 * selbst und jede Person, die sie vertritt, also auch für die betroffene
 * Person aus dem Kopf x-tcm-person.
 */
create function private.belegung_namen_sichtbar(p_belegung uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.einstellung_wahr('buchung.namen_sichtbar', true)
      or private.darf_plaetze()
      or coalesce((
           select b.sorte <> 'buchung'
               or private.darf_handeln_fuer(b.person_id)
               or exists (select 1 from public.mitspieler m
                           where m.belegung_id = b.id and private.darf_handeln_fuer(m.person_id))
               or (private.suche_sichtbar(b.id)
                   and a.max_spieler - 1
                       - (select count(*) from public.mitspieler m where m.belegung_id = b.id) > 0)
           from public.belegungen b
           join public.belegungsarten a on a.id = b.belegungsart_id
           where b.id = p_belegung), false);
$$;

revoke execute on function
  private.suche_sichtbar(uuid),
  private.belegung_namen_sichtbar(uuid)
from public, anon, authenticated;

-- Die Policy auf mitspieler braucht sie.
grant execute on function private.belegung_namen_sichtbar(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Tabellen: Policy und Spaltenrecht
-- ---------------------------------------------------------------------------

alter policy mitspieler_lesen on public.mitspieler
  using (private.belegung_sichtbar(belegung_id) and private.belegung_namen_sichtbar(belegung_id));

-- Wer gebucht hat, liest kein Mitglied mehr aus der Tabelle; tagesplan,
-- meine_buchungen, offene_spiele und person_belegungen liefern es, wo es
-- gezeigt werden darf.
revoke select (person_id) on public.belegungen from authenticated;

comment on column public.belegungen.person_id is
  'Der Bucher; leer bei einer Sperrung. Nicht für authenticated lesbar (TCM-120), nur über RPCs.';

-- ---------------------------------------------------------------------------
-- 4. tagesplan
-- ---------------------------------------------------------------------------

/**
 * Alle geltenden Belegungen eines Tages für den Plan. Bisher day_schedule.
 * Sammel 2, S11: Der Bucher steht nicht unter den Mitspielern (bucher_id);
 * die Mitspieler kommen immer in derselben Reihenfolge, Personen vor Gästen,
 * nach Nachname, Vorname und Kennung. spieler_ids[i] gehört so zu
 * spieler[i].
 *
 * TCM-120: Sieht der Betrachter die Namen nicht
 * (private.belegung_namen_sichtbar), sind bucher_name und bucher_id null und
 * spieler, spieler_ids und gaeste leer. Die Clients erkennen das an
 * sorte = 'buchung' und bucher_id is null. sucht_mitspieler ist dann immer
 * falsch, und nach Spielbeginn für alle (private.suche_sichtbar).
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
as $$
declare
  v_ich     uuid;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();

  return query
    select b.id, b.platz_id, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           case when n.sichtbar and b.person_id is not null then private.person_name(b.person_id) end,
           case when n.sichtbar then b.person_id end,
           b.person_id = v_ich,
           case when n.sichtbar then
             coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                         m.gast_name)
                                order by m.person_id is null, lower(mp.nachname), lower(mp.vorname), lower(m.gast_name), m.id)
                        filter (where m.id is not null), '{}'::text[])
           else '{}'::text[] end,
           case when n.sichtbar then
             coalesce(array_agg(m.person_id order by lower(mp.nachname), lower(mp.vorname), m.id)
                        filter (where m.person_id is not null),
                      '{}'::uuid[])
           else '{}'::uuid[] end,
           case when n.sichtbar then
             coalesce(array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null), '{}'::text[])
           else '{}'::text[] end,
           s.sichtbar,
           coalesce(greatest(a.max_spieler - 1 - count(m.id)::integer, 0), 0),
           bool_or(m.person_id = v_ich) is true,
           b.serie_id,
           case when s.sichtbar then b.suche_lk_von end,
           case when s.sichtbar then b.suche_lk_bis end,
           case when s.sichtbar then b.suche_fuer end
    from public.belegungen b
    -- Eine eingeschränkte Suche sehen nur Bucher, Mitspieler, die
    -- Platzverwaltung und wer passt; wie in offene_spiele.
    -- Sind die Namen verborgen, zeigt der Plan auch die Suche nicht: Sonst
    -- stünde „Mitspieler gesucht“ an einer Buchung ohne Namen (volles Spiel,
    -- an dem die Suche stehen blieb).
    cross join lateral (select private.belegung_namen_sichtbar(b.id) as sichtbar) n
    cross join lateral (select n.sichtbar and private.suche_sichtbar(b.id) as sichtbar) s
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and b.zeit && tstzrange((p_tag::timestamp) at time zone 'Europe/Berlin',
                              ((p_tag + 1)::timestamp) at time zone 'Europe/Berlin', '[)')
      and private.belegung_sichtbar(b.id)
    group by b.id, b.platz_id, b.zeit, b.sorte, a.schluessel, a.name, a.max_spieler, b.titel,
             b.person_id, b.serie_id, s.sichtbar, n.sichtbar
    order by lower(b.zeit);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. person_belegungen (Akte in der Verwaltung)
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
create function public.person_belegungen(p_person uuid)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz, sorte public.belegungssorte,
  art_schluessel text, art_name text, titel text, ist_bucher boolean, bucher_name text,
  spieler text[], gaeste text[], angelegt_am timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();

  return query
    select b.id, p.name, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           b.person_id = p_person,
           private.person_name(b.person_id),
           (case when b.person_id is distinct from p_person then array_remove(array[private.person_name(b.person_id)], null)
                 else '{}'::text[] end)
           || coalesce(array_agg(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), '')
                                 order by lower(mp.nachname), lower(mp.vorname), m.id)
                         filter (where m.person_id is not null and m.person_id <> p_person
                                   and btrim(coalesce(mp.vorname, '') || coalesce(mp.nachname, '')) <> ''),
                       '{}'::text[]),
           coalesce(array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null), '{}'::text[]),
           b.angelegt_am
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and (b.person_id = p_person
           or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = p_person))
    group by b.id, p.name, b.zeit, b.sorte, a.schluessel, a.name, b.titel, b.person_id, b.angelegt_am
    order by lower(b.zeit) desc
    limit 120;
end;
$$;

revoke execute on function public.person_belegungen(uuid) from public, anon, authenticated;
grant execute on function public.person_belegungen(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. offene_spiele: nur bis zum Spielbeginn
-- ---------------------------------------------------------------------------

/**
 * Buchungen, die Mitspieler suchen, im Fenster p_von bis p_bis (Vorgabe:
 * ab jetzt, Vorlauf). Eine eingeschränkte Suche sehen Bucher, Mitspieler, die
 * Platzverwaltung und wer passt. Bisher open_matches.
 *
 * TCM-120: Begonnene Spiele fehlen, auch wenn p_von in der Vergangenheit
 * liegt. Signatur und Spalten sind unverändert.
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
as $$
declare
  v_ich    uuid;
  v_plaetze boolean := private.darf_plaetze();
  v_von    timestamptz;
  v_bis    timestamptz;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();
  v_von := coalesce((p_von::timestamp) at time zone 'Europe/Berlin', now());
  v_bis := coalesce(((p_bis + 1)::timestamp) at time zone 'Europe/Berlin',
                    now() + make_interval(days => private.einstellung_zahl('buchung.vorlauf_tage', 7)));

  return query
    select b.id, p.name, lower(b.zeit), upper(b.zeit), a.schluessel, a.name,
           private.person_name(b.person_id), b.person_id,
           coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                       m.gast_name)
                              order by mp.nachname nulls last, m.gast_name)
                      filter (where m.id is not null), '{}'::text[]),
           greatest(a.max_spieler - 1 - count(m.id)::integer, 0),
           b.person_id = v_ich,
           bool_or(m.person_id = v_ich) is true,
           b.suche_lk_von, b.suche_lk_bis, b.suche_fuer
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and b.sucht_mitspieler
      and lower(b.zeit) >= v_von
      and lower(b.zeit) < v_bis
      -- TCM-120: Was schon begonnen hat, ist kein offenes Spiel mehr; sonst
      -- lieferte ein p_von in der Vergangenheit die Namen vergangener Suchen.
      and lower(b.zeit) > now()
      -- Was länger als eine Woche vorbei ist, sehen nur Beteiligte.
      and private.belegung_sichtbar(b.id)
      and (b.person_id = v_ich
           or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = v_ich)
           or v_plaetze
           or private.passt_zur_suche(v_ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer))
    group by b.id, p.name, b.zeit, a.schluessel, a.name, a.max_spieler, b.person_id
    having a.max_spieler - 1 - count(m.id) > 0
    order by lower(b.zeit);
end;
$$;
