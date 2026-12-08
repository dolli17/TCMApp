-- ===========================================================================
-- Umbau Paket 1: Grundlagen
--
-- Neue Grundlinie des Datenmodells (docs/datenmodell-zielbild.md,
-- docs/umbau/01-grundlagen-personen-rechte.md). Diese Datei legt an, was jeder
-- Bereich braucht: Erweiterungen, Schemas, Rechte-Härtung, die Aufzählungen
-- von Paket 1, private.heute(), einstellungen, protokoll mit dem Trigger
-- private.protokollieren() und benachrichtigungen mit private.benachrichtigen().
--
-- Nicht abwärtskompatibel, und das ist gewollt: Für den Umbau gelten die zwei
-- Ausnahmen aus dem Zielbild ("Abweichung von den Projektregeln"). Die alten
-- Migrationen sind auf dem Branch umbau gelöscht und bleiben in der
-- Git-Geschichte von main.
--
-- Die Fremdschlüssel auf personen kommen in 20270101000200_personen.sql dazu,
-- weil personen erst dort entsteht.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Erweiterungen
-- ---------------------------------------------------------------------------
-- btree_gist: Ausschluss überschneidender Zeiträume (mitgliedschaften,
-- später belegungen). citext: E-Mail-Adressen. moddatetime: geaendert_am.
-- pg_trgm: Namenssuche. pgtap: nur für die Testsuite.
create extension if not exists btree_gist  with schema extensions;
create extension if not exists citext      with schema extensions;
create extension if not exists moddatetime with schema extensions;
create extension if not exists pg_trgm     with schema extensions;
create extension if not exists pgtap       with schema extensions;

-- ---------------------------------------------------------------------------
-- Schemas
-- ---------------------------------------------------------------------------
-- private: Hilfsfunktionen. Clients rufen sie nur dort auf, wo eine Policy es
-- braucht; jede solche Funktion bekommt ihr eigenes grant.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to postgres, authenticated;

-- tests: pgTAP. Für Clients unerreichbar.
create schema if not exists tests;
revoke all on schema tests from public, anon, authenticated;
grant usage on schema tests to postgres;

-- ---------------------------------------------------------------------------
-- Rechte-Härtung
--
-- Supabase vergibt auf neue Tabellen in public von selbst Rechte an anon und
-- authenticated. Das ist hier abgeschaltet: Jede Tabelle bekommt ihr
-- ausdrückliches, minimales grant. Eine vergessene Freigabe fällt so sofort
-- auf, statt still Daten herauszugeben.
--
-- Funktionen sind für PUBLIC nicht ausführbar, auch künftige nicht. Jede RPC
-- vergibt execute ausdrücklich.
-- ---------------------------------------------------------------------------
revoke all on schema public from public;
grant usage on schema public to anon, authenticated, service_role;

alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;
alter default privileges for role postgres revoke execute on functions from public;

-- ---------------------------------------------------------------------------
-- Aufzählungen von Paket 1
-- ---------------------------------------------------------------------------
create type public.herkunft as enum ('app', 'ebusy');
create type public.geschlecht as enum ('weiblich', 'maennlich', 'divers');
create type public.anrede as enum ('frau', 'herr', 'keine');
create type public.spielrecht as enum ('keins', 'eigener_verein', 'zweitverein');
-- Die Rolle "Mitglied" gibt es nicht mehr: Mitglied ist, wer eine laufende
-- Mitgliedschaft hat.
create type public.rolle as enum ('vorstand', 'app_admin', 'platzwart');
create type public.vertretungsart as enum ('erziehungsberechtigt');

-- ---------------------------------------------------------------------------
-- Vereinszeit
-- ---------------------------------------------------------------------------

/** Das heutige Datum in Europe/Berlin. Nie current_date: Das rechnet in UTC. */
create function private.heute()
returns date
language sql
stable
set search_path = ''
as $$
  select (now() at time zone 'Europe/Berlin')::date;
$$;

grant execute on function private.heute() to authenticated;

-- ---------------------------------------------------------------------------
-- einstellungen (bisher settings)
-- ---------------------------------------------------------------------------
create table public.einstellungen (
  schluessel    text primary key,
  wert          jsonb not null,
  art           text not null,
  bezeichnung   text not null,
  beschreibung  text,
  geaendert_am  timestamptz not null default now(),
  geaendert_von uuid,
  constraint einstellungen_schluessel_laenge check (btrim(schluessel) <> '' and char_length(schluessel) <= 100),
  constraint einstellungen_art_bekannt check (art in ('ganzzahl', 'text', 'wahrheitswert', 'uhrzeit', 'datum', 'dezimal', 'liste')),
  constraint einstellungen_bezeichnung_laenge check (btrim(bezeichnung) <> '' and char_length(bezeichnung) <= 200),
  constraint einstellungen_beschreibung_laenge check (char_length(beschreibung) <= 2000)
);

comment on table public.einstellungen is
  'Einstellungen des Vereins. Lesen: Mitglieder und Theke. Schreiben nur über RPC mit vollen Rechten (Paket 8).';

create index einstellungen_geaendert_von_idx on public.einstellungen (geaendert_von);

create trigger einstellungen_geaendert_am
  before update on public.einstellungen
  for each row execute function extensions.moddatetime(geaendert_am);

alter table public.einstellungen enable row level security;

-- ---------------------------------------------------------------------------
-- protokoll (bisher change_log)
-- ---------------------------------------------------------------------------
create table public.protokoll (
  id            bigint generated always as identity primary key,
  tabelle       text not null,
  zeile_id      uuid,
  betrifft_id   uuid,
  aktion        text not null,
  aenderung     jsonb not null default '{}'::jsonb,
  ereignis      text,
  kennung       jsonb,
  gehandelt_von uuid,
  gehandelt_als uuid,
  geaendert_am  timestamptz not null default now(),
  constraint protokoll_aktion_bekannt check (aktion in ('angelegt', 'geaendert', 'geloescht', 'gelesen', 'ereignis')),
  constraint protokoll_tabelle_laenge check (btrim(tabelle) <> '' and char_length(tabelle) <= 100),
  constraint protokoll_ereignis_laenge check (char_length(ereignis) <= 100),
  constraint protokoll_ereignis_bei_ereignis check (aktion <> 'ereignis' or ereignis is not null)
);

comment on table public.protokoll is
  'Anhängetabelle. Geschrieben vom Trigger private.protokollieren() und von RPCs, die ein Ereignis festhalten. authenticated schreibt nicht, das Protokoll ist nicht fälschbar.';
comment on column public.protokoll.betrifft_id is
  'Betroffene Person, ohne Fremdschlüssel: Der Eintrag überlebt das Löschen der Person.';
comment on column public.protokoll.aenderung is
  'Format {"feld": {"alt": …, "neu": …}}. Beim Löschen zusätzlich "_aktion": "geloescht".';
comment on column public.protokoll.kennung is
  'Kennfelder der Zeile zum Zeitpunkt der Aktion (Name, Betrag, Titel). Bei Sammeleinträgen Anzahl, Summe und die Angaben des Laufs.';
comment on column public.protokoll.gehandelt_von is
  'Die handelnde Person (private.handelnde_person()).';
comment on column public.protokoll.gehandelt_als is
  'Das Konto in auth.users, mit dem gehandelt wurde.';

create index protokoll_betrifft_idx on public.protokoll (betrifft_id, geaendert_am desc);
create index protokoll_zeile_idx on public.protokoll (tabelle, zeile_id, geaendert_am desc);
create index protokoll_gehandelt_von_idx on public.protokoll (gehandelt_von);
create index protokoll_zeit_idx on public.protokoll (geaendert_am desc, tabelle, gehandelt_von);

alter table public.protokoll enable row level security;

/**
 * Schreibt eine Änderung ins Protokoll. Ersetzt private.log_change().
 *
 * Argumente des Triggers:
 *   0  Spalte mit der betroffenen Person ('' für keine)
 *   1  Spalten, die nicht ins Protokoll gehören, mit Komma getrennt. Beginnt
 *      die Liste mit '=', gilt sie umgekehrt: nur diese Spalten.
 *   2  Kennfelder, mit Komma getrennt. Sie stehen in jedem Eintrag, beim
 *      Löschen als Einziges.
 *   3  Modus: '' (immer), 'fremd' (nur was jemand mit einer Rolle für eine
 *      andere Person tut), 'fremd_oder_sperre' (wie fremd, Sperrungen immer).
 *   4  'sammeln': Setzt ein Lauf tcm.protokoll_sammel, entsteht je Tabelle und
 *      Transaktion ein Sammeleintrag mit Anzahl und Summe von betrag_cent.
 */
create function private.protokollieren()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alt     jsonb := case when TG_OP = 'INSERT' then '{}'::jsonb else to_jsonb(old) end;
  v_neu     jsonb := case when TG_OP = 'DELETE' then '{}'::jsonb else to_jsonb(new) end;
  v_zeile   jsonb := case when TG_OP = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_liste   text  := case when TG_NARGS > 1 then TG_ARGV[1] else '' end;
  v_nur     boolean := left(v_liste, 1) = '=';
  v_aus     text[] := case when ltrim(v_liste, '=') <> ''
                           then string_to_array(ltrim(v_liste, '='), ',') else '{}'::text[] end;
  v_kenn    text[] := case when TG_NARGS > 2 and TG_ARGV[2] <> ''
                           then string_to_array(TG_ARGV[2], ',') else '{}'::text[] end;
  v_modus   text  := case when TG_NARGS > 3 then TG_ARGV[3] else '' end;
  v_sammelbar boolean := TG_NARGS > 4 and TG_ARGV[4] = 'sammeln';
  v_person  uuid  := case when TG_ARGV[0] <> ''
                          then nullif(v_zeile ->> TG_ARGV[0], '')::uuid end;
  v_ich     uuid  := private.handelnde_person();
  v_konto   uuid  := private.anmeldung();
  v_sammel  text  := nullif(current_setting('tcm.protokoll_sammel', true), '');
  v_aktion  text  := case TG_OP when 'INSERT' then 'angelegt'
                                when 'UPDATE' then 'geaendert'
                                else 'geloescht' end;
  v_kennw   jsonb;
  v_diff    jsonb := '{}'::jsonb;
  v_feld    text;
  v_lauf    jsonb;
  v_id      bigint;
begin
  -- Nur Verwaltung: was jemand für sich selbst tut, nicht; ebenso wenig, was
  -- jemand ohne Rolle nebenbei an fremden Zeilen ändert; und keine reinen
  -- Systemänderungen ohne jedes Konto (Seed, Wartung). Ein Konto ohne Person
  -- (Theke) handelt immer für jemand anderen.
  if v_modus in ('fremd', 'fremd_oder_sperre')
     and not (v_modus = 'fremd_oder_sperre' and v_zeile ->> 'art' = 'sperrung') then
    if v_ich is null then
      if v_konto is null then
        return null;
      end if;
    elsif v_person = v_ich
       or not exists (select 1 from public.rollen r where r.person_id = v_ich) then
      return null;
    end if;
  end if;

  v_kennw := (select jsonb_object_agg(k, v_zeile -> k) from unnest(v_kenn) as k where v_zeile ? k);

  -- Beim Löschen bleibt nur, was ausdrücklich Kennfeld ist: genug, um
  -- nachzuvollziehen, wen es traf, zu wenig, um die Person wiederherzustellen.
  if TG_OP = 'DELETE' then
    v_alt := coalesce(v_kennw, '{}'::jsonb);
  end if;

  for v_feld in select jsonb_object_keys(v_alt || v_neu) loop
    if TG_OP <> 'DELETE' and (v_feld = any (v_aus)) <> v_nur then continue; end if;
    if v_alt -> v_feld is distinct from v_neu -> v_feld then
      v_diff := v_diff || jsonb_build_object(
        v_feld, jsonb_build_object('alt', v_alt -> v_feld, 'neu', v_neu -> v_feld));
    end if;
  end loop;

  -- IBANs in den Einstellungen (Gläubigerkonto): dass sie sich geändert
  -- haben, ja, der Wert selbst nicht.
  if TG_TABLE_NAME = 'einstellungen' and v_zeile ->> 'schluessel' ilike '%iban%' and v_diff ? 'wert' then
    v_diff := v_diff || '{"wert": {"alt": "***", "neu": "***"}}'::jsonb;
  end if;

  if TG_OP = 'DELETE' then
    v_diff := v_diff || jsonb_build_object('_aktion', to_jsonb('geloescht'::text));
  elsif v_diff = '{}'::jsonb then
    -- Nichts Protokollierbares geändert. Ohne diesen Ausstieg erzeugte jeder
    -- Lauf des moddatetime-Triggers einen leeren Eintrag.
    return null;
  end if;

  if v_sammel is not null and v_sammelbar then
    v_lauf := case when left(v_sammel, 1) = '{' then v_sammel::jsonb
                   else jsonb_build_object('ereignis', v_sammel) end;

    update public.protokoll p
       set kennung = p.kennung || jsonb_build_object(
             'anzahl', (p.kennung ->> 'anzahl')::integer + 1,
             'betrag_cent', (p.kennung ->> 'betrag_cent')::bigint
                            + coalesce((v_zeile ->> 'betrag_cent')::bigint, 0))
     where p.geaendert_am = now()
       and p.tabelle = TG_TABLE_NAME
       and p.aktion = 'ereignis'
       and p.ereignis = v_lauf ->> 'ereignis'
       and p.kennung ->> 'txid' = txid_current()::text
       and p.kennung ->> 'aktion' = v_aktion
    returning p.id into v_id;

    if v_id is null then
      insert into public.protokoll
        (tabelle, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
      values (
        TG_TABLE_NAME, 'ereignis', v_lauf ->> 'ereignis', '{}'::jsonb,
        (v_lauf - 'ereignis') || jsonb_build_object(
          'aktion', v_aktion,
          'anzahl', 1,
          'betrag_cent', coalesce((v_zeile ->> 'betrag_cent')::bigint, 0),
          'txid', txid_current()::text),
        v_ich, v_konto);
    end if;
    return null;
  end if;

  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, aenderung, kennung, gehandelt_von, gehandelt_als)
  values (
    TG_TABLE_NAME,
    case when v_zeile ? 'id' and jsonb_typeof(v_zeile -> 'id') = 'string'
              and (v_zeile ->> 'id') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         then (v_zeile ->> 'id')::uuid end,
    v_person,
    v_aktion,
    v_diff,
    v_kennw,
    v_ich,
    v_konto
  );

  return null;
end;
$$;

revoke execute on function private.protokollieren() from public, anon, authenticated;

create trigger einstellungen_protokollieren
  after insert or update or delete on public.einstellungen
  for each row execute function private.protokollieren(
    '', 'geaendert_am,geaendert_von,beschreibung,art', 'schluessel,bezeichnung');

-- ---------------------------------------------------------------------------
-- benachrichtigungen (bisher notifications)
-- ---------------------------------------------------------------------------
create table public.benachrichtigungen (
  id                uuid primary key default gen_random_uuid(),
  empfaenger_id     uuid not null,
  betrifft_id       uuid,
  art               text not null,
  titel             text not null,
  text              text not null,
  gelesen_am        timestamptz,
  gemailt_am        timestamptz,
  gepusht_am        timestamptz,
  mail_verworfen_am timestamptz,
  push_verworfen_am timestamptz,
  angelegt_am       timestamptz not null default now(),
  constraint benachrichtigungen_art_laenge check (btrim(art) <> '' and char_length(art) <= 100),
  constraint benachrichtigungen_titel_laenge check (btrim(titel) <> '' and char_length(titel) <= 200),
  constraint benachrichtigungen_text_laenge check (btrim(text) <> '' and char_length(text) <= 4000)
);

comment on table public.benachrichtigungen is
  'Nachrichten an eine Person (Glocke, Mail, Push). Angelegt nur über private.benachrichtigen(). Lesen: der Empfänger.';
comment on column public.benachrichtigungen.betrifft_id is
  'Die Person, um die es geht. Ein Elternteil sieht so, welches Kind gemeint ist.';
comment on column public.benachrichtigungen.gemailt_am is
  'Abgehakt, nicht zwingend verschickt (siehe mail_verworfen_am).';
comment on column public.benachrichtigungen.gepusht_am is
  'Abgehakt, nicht zwingend zugestellt (siehe push_verworfen_am).';

create index benachrichtigungen_empfaenger_idx on public.benachrichtigungen (empfaenger_id, angelegt_am desc);
create index benachrichtigungen_betrifft_idx on public.benachrichtigungen (betrifft_id);
create index benachrichtigungen_ungelesen_idx on public.benachrichtigungen (empfaenger_id) where gelesen_am is null;
create index benachrichtigungen_ungemailt_idx on public.benachrichtigungen (angelegt_am) where gemailt_am is null;
create index benachrichtigungen_ungepusht_idx on public.benachrichtigungen (angelegt_am) where gepusht_am is null;

alter table public.benachrichtigungen enable row level security;

/** Legt eine Benachrichtigung an. Der einzige Weg in die Tabelle. */
create function private.benachrichtigen(
  p_empfaenger uuid,
  p_betrifft   uuid,
  p_art        text,
  p_titel      text,
  p_text       text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.benachrichtigungen (empfaenger_id, betrifft_id, art, titel, text)
  values (p_empfaenger, p_betrifft, p_art, p_titel, p_text)
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function private.benachrichtigen(uuid, uuid, text, text, text) from public, anon, authenticated;
