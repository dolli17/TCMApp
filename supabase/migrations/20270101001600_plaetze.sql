-- ===========================================================================
-- Umbau Paket 5: Plätze, Belegungen, Hilfen
--
-- Spezifikation: docs/umbau/05-belegungen.md, Abschnitte 2 und 3, dazu die
-- Stammdaten-RPCs und die Lese-RPCs für Plätze und Arten.
--
--   Tabellen      plaetze (bisher courts), belegungsarten (booking_types),
--                 serien (booking_series), belegungen (bookings, Buchungen
--                 und Sperrungen in einer Tabelle), mitspieler
--                 (booking_players), private.besetzung_aenderungen
--   Ergänzt       forderungen.belegung_id, benachrichtigungen.belegung_id,
--                 Einstellungen buchung.*
--   Hilfen        darf_plaetze, pruefe_platzverwaltung, belegung_text,
--                 spielt_schon, pruefe_spielt_schon (mit Trigger),
--                 offene_buchungen, lk_zahl, passt_zur_suche,
--                 suchfilter_pruefen, suchfilter_leeren (Trigger),
--                 belegung_sichtbar (Policies), belegung_melden,
--                 belegung_stornieren, belegungen_verdraengen
--   Stammdaten    platz_speichern, platz_aktiv_setzen, plaetze_sortieren,
--                 belegungsart_speichern (volle Rechte)
--   Lesen         plaetze_aktiv, belegungsarten_aktiv (Mitglieder)
--   Ersetzt       private.protokollieren per create or replace: Der Modus
--                 fremd_oder_sperre liest die Sorte aus der Spalte sorte
--                 und zählt, was ein Elternteil für sein Kind tut, als
--                 "für sich" (Spezifikation 5.3).
--
-- Erweiterungsstelle für 20270101001700_buchungen.sql:
--   private.gastgebuehr_abgleichen  hier ohne Wirkung. belegung_stornieren
--                                   ruft sie schon; die Buchungen ersetzen
--                                   den Körper (Spezifikation 7).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create type public.belegungssorte as enum ('buchung', 'sperrung');

-- ---------------------------------------------------------------------------
-- 2.1 plaetze (bisher courts)
-- ---------------------------------------------------------------------------
create table public.plaetze (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  kurzname     text not null,
  zusatz       text,
  position     integer not null default 1,
  aktiv        boolean not null default true,
  ebusy_id     bigint unique,
  angelegt_am  timestamptz not null default now(),
  geaendert_am timestamptz not null default now(),
  constraint plaetze_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  constraint plaetze_kurzname_laenge check (btrim(kurzname) <> '' and char_length(kurzname) <= 20),
  constraint plaetze_zusatz_laenge check (char_length(zusatz) <= 100),
  constraint plaetze_position_ab_eins check (position >= 1)
);

comment on table public.plaetze is
  'Tennisplätze. Lesen: Mitglieder. Pflege nur mit vollen Rechten (platz_speichern, platz_aktiv_setzen, plaetze_sortieren). Was aus dem Import stammt, hat eine ebusy_id.';

create unique index plaetze_name_eindeutig on public.plaetze (lower(name));

create trigger plaetze_geaendert_am
  before update on public.plaetze
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger plaetze_protokollieren
  after insert or update or delete on public.plaetze
  for each row execute function private.protokollieren('', 'angelegt_am,geaendert_am', 'name');

alter table public.plaetze enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 belegungsarten (bisher booking_types)
-- ---------------------------------------------------------------------------
create table public.belegungsarten (
  id                 uuid primary key default gen_random_uuid(),
  schluessel         text not null unique,
  name               text not null,
  sorte              public.belegungssorte not null,
  dauer_minuten      integer,
  min_spieler        integer,
  max_spieler        integer,
  mitspieler_pflicht boolean,
  zaehlt_kontingent  boolean,
  aktiv              boolean not null default true,
  position           integer not null default 0,
  angelegt_am        timestamptz not null default now(),
  geaendert_am       timestamptz not null default now(),
  constraint belegungsarten_schluessel_form check (schluessel ~ '^[a-z][a-z0-9_]*$' and char_length(schluessel) <= 50),
  constraint belegungsarten_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  constraint belegungsarten_dauer check (dauer_minuten between 15 and 1440),
  constraint belegungsarten_spieler check (min_spieler >= 1 and max_spieler >= min_spieler),
  -- Eine Sperrung hat weder Dauer noch Spieler; eine Buchung braucht alles.
  constraint belegungsarten_regeln_je_sorte check (
    case sorte
      when 'buchung' then dauer_minuten is not null and min_spieler is not null and max_spieler is not null
                          and mitspieler_pflicht is not null and zaehlt_kontingent is not null
      else dauer_minuten is null and min_spieler is null and max_spieler is null
           and mitspieler_pflicht is null and zaehlt_kontingent is null
    end),
  -- Ziel des zusammengesetzten Fremdschlüssels aus belegungen: Die Sorte der
  -- Art ist die Sorte der Belegung.
  constraint belegungsarten_id_sorte unique (id, sorte)
);

comment on table public.belegungsarten is
  'Arten von Buchungen (einzel, doppel) und Sperrungen (training, verbandsspiel, platzpflege). Lesen: Mitglieder. Pflege nur mit vollen Rechten (belegungsart_speichern).';

create trigger belegungsarten_geaendert_am
  before update on public.belegungsarten
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger belegungsarten_protokollieren
  after insert or update or delete on public.belegungsarten
  for each row execute function private.protokollieren('', 'angelegt_am,geaendert_am', 'name');

alter table public.belegungsarten enable row level security;

insert into public.belegungsarten
  (schluessel, name, sorte, dauer_minuten, min_spieler, max_spieler, mitspieler_pflicht, zaehlt_kontingent, position)
values
  ('einzel',        'Einzel',        'buchung',  60,   2,    2,    true, true, 1),
  ('doppel',        'Doppel',        'buchung',  60,   3,    4,    true, true, 2),
  ('training',      'Training',      'sperrung', null, null, null, null, null, 3),
  ('verbandsspiel', 'Verbandsspiel', 'sperrung', null, null, null, null, null, 4),
  ('platzpflege',   'Platzpflege',   'sperrung', null, null, null, null, null, 5);

-- ---------------------------------------------------------------------------
-- 2.3 serien (bisher booking_series)
-- ---------------------------------------------------------------------------
create table public.serien (
  id              uuid primary key default gen_random_uuid(),
  platz_id        uuid not null references public.plaetze (id) on delete restrict,
  belegungsart_id uuid not null references public.belegungsarten (id) on delete restrict,
  wochentag       integer not null,
  beginn          time not null,
  ende            time not null,
  gueltig_ab      date not null,
  gueltig_bis     date not null,
  titel           text not null,
  angelegt_von    uuid references public.personen (id) on delete set null,
  angelegt_am     timestamptz not null default now(),
  constraint serien_wochentag check (wochentag between 0 and 6),
  constraint serien_zeit check (ende > beginn),
  constraint serien_gueltigkeit check (gueltig_bis >= gueltig_ab),
  constraint serien_titel_laenge check (btrim(titel) <> '' and char_length(titel) <= 200)
);

comment on table public.serien is
  'Wiederkehrende Sperrungen. Die Termine stehen als Sperrungen mit serie_id in belegungen. Eine Serie wird nie gelöscht.';
comment on column public.serien.wochentag is '0 = Sonntag, 1 = Montag … wie extract(dow).';

create index serien_platz_idx on public.serien (platz_id);
create index serien_art_idx on public.serien (belegungsart_id);
create index serien_angelegt_von_idx on public.serien (angelegt_von);

create trigger serien_protokollieren
  after insert or update or delete on public.serien
  for each row execute function private.protokollieren(
    '', 'angelegt_am', 'titel,platz_id,wochentag,beginn,ende');

alter table public.serien enable row level security;

-- ---------------------------------------------------------------------------
-- 2.4 belegungen (bisher bookings)
-- ---------------------------------------------------------------------------
create table public.belegungen (
  id               uuid primary key default gen_random_uuid(),
  platz_id         uuid not null references public.plaetze (id) on delete restrict,
  zeit             tstzrange not null,
  sorte            public.belegungssorte not null,
  belegungsart_id  uuid not null,
  person_id        uuid references public.personen (id) on delete restrict,
  serie_id         uuid references public.serien (id) on delete restrict,
  titel            text,
  storniert_am     timestamptz,
  storniert_von    uuid references public.personen (id) on delete set null,
  storno_grund     text,
  sucht_mitspieler boolean not null default false,
  suche_lk_von     numeric(3,1),
  suche_lk_bis     numeric(3,1),
  suche_fuer       public.geschlecht,
  angelegt_von     uuid references public.personen (id) on delete set null,
  angelegt_am      timestamptz not null default now(),
  ebusy_id         bigint unique,
  gastgebuehr_am   timestamptz,
  -- Die Sorte der Art ist die Sorte der Belegung (Spezifikation 2.4). Ein
  -- Fremdschlüssel statt eines Triggers: Er gilt auch für den Tabellenbesitzer
  -- und lässt die Sorte einer benutzten Art nicht mehr wechseln.
  constraint belegungen_art_sorte foreign key (belegungsart_id, sorte)
    references public.belegungsarten (id, sorte) on update restrict on delete restrict,
  -- Halboffen [), damit 10 bis 11 Uhr und 11 bis 12 Uhr sich nicht schneiden.
  constraint belegungen_zeit_nicht_leer check (not isempty(zeit)),
  constraint belegungen_zeit_halboffen check (lower_inc(zeit) and not upper_inc(zeit)),
  constraint belegungen_zeit_begrenzt check (lower(zeit) is not null and upper(zeit) is not null),
  -- Eine Buchung hat einen Bucher und keinen Titel; eine Sperrung gehört dem
  -- Verein, nur sie hat Titel und Serie.
  constraint belegungen_je_sorte check (
    case sorte
      when 'buchung' then person_id is not null and serie_id is null and titel is null
      else person_id is null and not sucht_mitspieler
    end),
  constraint belegungen_titel_laenge check (btrim(titel) <> '' and char_length(titel) <= 200),
  constraint belegungen_storno check (storniert_am is not null or (storniert_von is null and storno_grund is null)),
  constraint belegungen_storno_grund_laenge check (char_length(storno_grund) <= 500),
  constraint belegungen_suche_nur_geltend check (not sucht_mitspieler or storniert_am is null),
  constraint belegungen_suche_lk check (suche_lk_von between 1 and 25 and suche_lk_bis between 1 and 25),
  constraint belegungen_suche_lk_reihe check (suche_lk_von <= suche_lk_bis),
  constraint belegungen_suche_fuer check (suche_fuer in ('weiblich', 'maennlich')),
  constraint belegungen_filter_nur_mit_suche check (
    sucht_mitspieler or (suche_lk_von is null and suche_lk_bis is null and suche_fuer is null)),
  -- Keine Überschneidung auf einem Platz, zwischen Buchung, Sperrung und
  -- Serientermin. Auch bei gleichzeitigen Transaktionen: Postgres prüft über
  -- den GiST-Index, eine der beiden scheitert. Stornierte zählen nicht.
  constraint belegungen_keine_ueberschneidung
    exclude using gist (platz_id with =, zeit with &&) where (storniert_am is null)
);

comment on table public.belegungen is
  'Buchungen und Sperrungen in einer Tabelle; ein Serientermin ist eine Sperrung mit serie_id. Storniert heißt storniert_am gesetzt, es gibt keinen Stand. Schreiben nur über RPCs.';
comment on column public.belegungen.person_id is 'Der Bucher; leer bei einer Sperrung.';
comment on column public.belegungen.angelegt_von is 'Die handelnde Person; bei einem Elternteil für sein Kind der Elternteil.';
comment on column public.belegungen.storno_grund is 'Nur über RPCs lesbar, nicht als Spalte für authenticated.';
comment on column public.belegungen.gastgebuehr_am is
  'Wann der Lauf private.gastgebuehren_erzeugen die Gastgebühren dieser Buchung erzeugt hat, auch ohne Gäste. Leer: noch nicht. Nicht für authenticated lesbar.';

create index belegungen_platz_idx on public.belegungen (platz_id);
create index belegungen_art_idx on public.belegungen (belegungsart_id, sorte);
create index belegungen_person_idx on public.belegungen (person_id, zeit) where storniert_am is null;
create index belegungen_serie_idx on public.belegungen (serie_id);
create index belegungen_storniert_von_idx on public.belegungen (storniert_von);
create index belegungen_angelegt_von_idx on public.belegungen (angelegt_von);
create index belegungen_zeit_idx on public.belegungen using gist (zeit);
-- Für den Lauf der Gastgebühr: geltende Buchungen, die er noch nicht erfasst hat.
create index belegungen_gastgebuehr_offen_idx on public.belegungen (lower(zeit))
  where sorte = 'buchung' and storniert_am is null and gastgebuehr_am is null;

-- Sperrungen immer; Buchungen nur, wenn die Platzverwaltung eine fremde
-- anfasst (Spezifikation 5.3). Serie und Sperrung schreiben Sammeleinträge.
create trigger belegungen_protokollieren
  after insert or update or delete on public.belegungen
  for each row execute function private.protokollieren(
    'person_id', 'angelegt_am,storno_grund', 'platz_id,zeit,sorte,titel', 'fremd_oder_sperre', 'sammeln');

alter table public.belegungen enable row level security;

-- Wie bisher: Der Belegungsplan hört auf Änderungen.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.belegungen;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2.5 mitspieler (bisher booking_players)
-- ---------------------------------------------------------------------------
create table public.mitspieler (
  id          uuid primary key default gen_random_uuid(),
  belegung_id uuid not null references public.belegungen (id) on delete cascade,
  person_id   uuid references public.personen (id) on delete restrict,
  gast_name   text,
  angelegt_am timestamptz not null default now(),
  constraint mitspieler_person_oder_gast check ((person_id is null) <> (gast_name is null)),
  constraint mitspieler_gast_name_laenge check (btrim(gast_name) <> '' and char_length(gast_name) <= 100)
);

comment on table public.mitspieler is
  'Mitspieler einer Buchung: eine Person oder ein Gast. Der Bucher steht nicht darin; Spielerzahl = 1 + Zeilen.';

create unique index mitspieler_person_einmal on public.mitspieler (belegung_id, person_id) where person_id is not null;
create index mitspieler_belegung_idx on public.mitspieler (belegung_id);
create index mitspieler_person_idx on public.mitspieler (person_id);

alter table public.mitspieler enable row level security;

-- ---------------------------------------------------------------------------
-- 2.6 Ergänzungen an bestehenden Tabellen
-- ---------------------------------------------------------------------------
alter table public.forderungen
  add column belegung_id uuid references public.belegungen (id) on delete set null;
comment on column public.forderungen.belegung_id is 'Die Belegung einer Gastgebühr.';
create index forderungen_belegung_idx on public.forderungen (belegung_id) where belegung_id is not null;

alter table public.benachrichtigungen
  add column belegung_id uuid references public.belegungen (id) on delete set null;
comment on column public.benachrichtigungen.belegung_id is
  'Gesetzt bei allen Benachrichtigungen zu einer Belegung (private.belegung_melden).';
create index benachrichtigungen_belegung_idx
  on public.benachrichtigungen (belegung_id, empfaenger_id, art) where belegung_id is not null;

-- Mengengrenze (Audit 3.1): wer wie oft die Besetzung ändert. Nur für die
-- RPCs, Clients sehen die Tabelle nicht.
create table private.besetzung_aenderungen (
  id            bigint generated always as identity primary key,
  belegung_id   uuid not null references public.belegungen (id) on delete cascade,
  geaendert_von uuid not null references public.personen (id) on delete cascade,
  angelegt      boolean not null default false,
  geaendert_am  timestamptz not null default now()
);

create index besetzung_aenderungen_belegung_idx on private.besetzung_aenderungen (belegung_id, geaendert_am);
create index besetzung_aenderungen_von_idx on private.besetzung_aenderungen (geaendert_von, geaendert_am) where angelegt;
create index besetzung_aenderungen_alt_idx on private.besetzung_aenderungen (geaendert_am);

revoke all on private.besetzung_aenderungen from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2.7 Einstellungen
-- ---------------------------------------------------------------------------
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('buchung.max_offen', '0'::jsonb, 'ganzzahl', 'Offene Buchungen je Mitglied',
   'So viele künftige Buchungen darf ein Mitglied haben, als Bucher oder Mitspieler. 0 heißt unbegrenzt.'),
  ('buchung.vorlauf_tage', '7'::jsonb, 'ganzzahl', 'Vorlauf in Tagen',
   'So viele Tage im Voraus lässt sich buchen.'),
  ('buchung.oeffnung', '"08:00"'::jsonb, 'uhrzeit', 'Spielbeginn am Morgen',
   'Vor dieser Uhrzeit wird nicht gespielt.'),
  ('buchung.schluss', '"21:00"'::jsonb, 'uhrzeit', 'Spielschluss am Abend',
   'Bis zu dieser Uhrzeit muss eine Buchung enden.'),
  ('buchung.raster_minuten', '30'::jsonb, 'ganzzahl', 'Raster der Startzeiten',
   'Eine Buchung beginnt auf diesem Raster, in Minuten.'),
  ('buchung.anzeige_minuten', '60'::jsonb, 'ganzzahl', 'Raster der Anzeige',
   'In diesem Raster zeigt der Belegungsplan die Zeilen, in Minuten.'),
  ('buchung.gastgebuehr_cent', '1000'::jsonb, 'ganzzahl', 'Gastgebühr in Cent',
   'So viel kostet ein Gast. Die Forderung trägt der Bucher; bei 0 entsteht keine.');

/** Eine Uhrzeit aus den Einstellungen, sonst die Vorgabe. */
create function private.einstellung_uhrzeit(p_schluessel text, p_vorgabe time)
returns time
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce(private.einstellung_text(p_schluessel)::time, p_vorgabe);
exception when invalid_datetime_format or datetime_field_overflow then
  return p_vorgabe;
end;
$$;

revoke execute on function private.einstellung_uhrzeit(text, time) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5.3 Protokoll: Modus fremd_oder_sperre für belegungen
--
-- Wie in 20270101000100_grundlagen.sql, zwei Änderungen im Modus
-- fremd_oder_sperre, den nur belegungen nutzt: Die Sorte steht in der Spalte
-- sorte, und was ein Elternteil für sein Kind tut, steht nicht im Protokoll
-- (Spezifikation 5.3).
-- ---------------------------------------------------------------------------
create or replace function private.protokollieren()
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
     and not (v_modus = 'fremd_oder_sperre' and v_zeile ->> 'sorte' = 'sperrung') then
    if v_ich is null then
      if v_konto is null then
        return null;
      end if;
    elsif v_person = v_ich
       -- Paket 5: Was ein Elternteil für sein Kind tut, gehört zu "für sich".
       or (v_modus = 'fremd_oder_sperre' and v_person is not null
           and private.darf_handeln_fuer(v_person))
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

-- ---------------------------------------------------------------------------
-- 3. Rechte und Hilfen
-- ---------------------------------------------------------------------------

/** Platzverwaltung: Platzwart oder volle Rechte (der handelnden Person). */
create function private.darf_plaetze()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.hat_rolle('platzwart') or private.hat_volle_rechte();
$$;

/** Wirft, wenn die handelnde Person nicht zur Platzverwaltung gehört. */
create function private.pruefe_platzverwaltung()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.darf_plaetze() then
    raise exception 'Das ist Platzwart, Vorstand und App Admins vorbehalten.'
      using errcode = 'insufficient_privilege';
  end if;
end;
$$;

/**
 * Sieht die betroffene Person die Belegung? Grundlage der Policies auf
 * belegungen und mitspieler (Spezifikation 2.8): Die Platzverwaltung sieht
 * alle, Mitglieder was vor weniger als 7 Tagen endete oder wo sie Bucher oder
 * Mitspieler sind. Bisher private.buchung_sichtbar.
 */
create function private.belegung_sichtbar(p_belegung uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.darf_plaetze()
      or (private.ist_mitglied() and exists (
            select 1 from public.belegungen b
            where b.id = p_belegung
              and (upper(b.zeit) > now() - interval '7 days'
                   or b.person_id = private.betroffene_person()
                   or exists (select 1 from public.mitspieler m
                               where m.belegung_id = b.id
                                 and m.person_id = private.betroffene_person()))));
$$;

/** „DD.MM.YYYY um HH:MI Uhr auf <Platz>“ in Europe/Berlin. Bisher booking_label. */
create function private.belegung_text(p_belegung uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select format('%s um %s Uhr auf %s',
                to_char(lower(b.zeit) at time zone 'Europe/Berlin', 'DD.MM.YYYY'),
                to_char(lower(b.zeit) at time zone 'Europe/Berlin', 'HH24:MI'),
                coalesce(p.name, 'dem Platz'))
  from public.belegungen b
  left join public.plaetze p on p.id = b.platz_id
  where b.id = p_belegung;
$$;

/**
 * Spielt die Person zu dieser Zeit schon, als Bucher oder Mitspieler einer
 * geltenden Buchung? Liefert den Platz oder null. Wie bisher.
 */
create function private.spielt_schon(p_person uuid, p_zeit tstzrange, p_ausser uuid default null)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.name
  from public.belegungen b
  join public.plaetze p on p.id = b.platz_id
  where b.storniert_am is null
    and b.sorte = 'buchung'
    and b.zeit && p_zeit
    and b.id is distinct from p_ausser
    and (b.person_id = p_person
         or exists (select 1 from public.mitspieler m
                     where m.belegung_id = b.id and m.person_id = p_person))
  order by lower(b.zeit), p.position
  limit 1;
$$;

/**
 * Wirft, wenn eine der Personen zu dieser Zeit schon spielt. Die
 * Advisory-Locks je Person reihen gleichzeitige Buchungen derselben Person
 * hintereinander; ohne sie sähen zwei Transaktionen je die andere nicht.
 */
create function private.pruefe_spielt_schon(p_personen uuid[], p_zeit tstzrange, p_ausser uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich   uuid := private.betroffene_person();
  v_id    uuid;
  v_platz text;
begin
  perform pg_advisory_xact_lock(hashtextextended('spielt_schon:' || x::text, 0))
  from (select distinct unnest(p_personen) as x order by 1) s
  where x is not null;

  foreach v_id in array coalesce(p_personen, '{}') loop
    continue when v_id is null;
    v_platz := private.spielt_schon(v_id, p_zeit, p_ausser);
    if v_platz is not null then
      if v_id = v_ich then
        raise exception 'Du spielst zu dieser Zeit schon auf %.', v_platz
          using errcode = 'check_violation';
      end if;
      raise exception '% spielt zu dieser Zeit schon auf %.', private.person_name(v_id), v_platz
        using errcode = 'check_violation';
    end if;
  end loop;
end;
$$;

/** Trigger: Zeit, Bucher oder Storno einer Buchung ändern sich. */
create function private.belegung_spielt_schon()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_spielt_schon(
    array[new.person_id] || coalesce(
      (select array_agg(m.person_id order by m.angelegt_am)
         from public.mitspieler m
        where m.belegung_id = new.id and m.person_id is not null),
      '{}'::uuid[]),
    new.zeit, new.id);
  return new;
end;
$$;

create trigger belegungen_spielt_schon
  before update of zeit, person_id, storniert_am on public.belegungen
  for each row
  when (new.storniert_am is null and new.sorte = 'buchung'
        and (old.zeit is distinct from new.zeit
             or old.person_id is distinct from new.person_id
             or old.storniert_am is distinct from new.storniert_am))
  execute function private.belegung_spielt_schon();

/** Künftige geltende Buchungen einer Person, die aufs Kontingent zählen. Bisher open_booking_count. */
create function private.offene_buchungen(p_person uuid)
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
    and upper(b.zeit) > now()
    and (b.person_id = p_person
         or exists (select 1 from public.mitspieler m
                     where m.belegung_id = b.id and m.person_id = p_person));
$$;

/** Die LK als Zahl aus dem Freitext („LK 12,5“, „12.5“), sonst null. Wie bisher. */
create function private.lk_zahl(p_text text)
returns numeric
language sql
immutable
set search_path = ''
as $$
  select case when z between 1 and 25 then z end
  from (
    select replace(substring(p_text from '^\s*(?:[Ll][Kk])?\s*([0-9]{1,2}(?:[.,][0-9])?)\s*$'),
                   ',', '.')::numeric as z
  ) t;
$$;

/**
 * Passt die Person zur Suche? Ohne LK passt sie nur, wenn die Obergrenze
 * offen ist. „Für“ kennt weiblich und männlich; divers passt zu beiden.
 */
create function private.passt_zur_suche(
  p_person uuid, p_lk_von numeric, p_lk_bis numeric, p_fuer public.geschlecht
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    case when lk is null then p_lk_bis is null or p_lk_bis >= 25
         else (p_lk_von is null or lk >= p_lk_von)
          and (p_lk_bis is null or lk <= p_lk_bis)
    end
    and (p_fuer is null or geschlecht = p_fuer or geschlecht = 'divers') is true
  from (
    select private.lk_zahl(p.lk) as lk, p.geschlecht
    from (select 1) eins
    left join public.personen p on p.id = p_person
  ) t;
$$;

/**
 * Prüft die Filter einer Suche und liefert sie zum Speichern: 1 und 25 sind
 * keine Grenze und werden leer. Wie bisher; „für“ heißt weiblich oder
 * maennlich.
 */
create function private.suchfilter_pruefen(
  p_lk_von numeric, p_lk_bis numeric, p_fuer text,
  out lk_von numeric, out lk_bis numeric, out nur_fuer public.geschlecht
)
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_fuer text := lower(nullif(btrim(p_fuer), ''));
begin
  if (p_lk_von is not null and (p_lk_von < 1 or p_lk_von > 25))
     or (p_lk_bis is not null and (p_lk_bis < 1 or p_lk_bis > 25)) then
    raise exception 'Die LK muss zwischen 1 und 25 liegen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_lk_von <> round(p_lk_von, 1) or p_lk_bis <> round(p_lk_bis, 1) then
    raise exception 'Die LK hat höchstens eine Nachkommastelle.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_lk_von > p_lk_bis then
    raise exception 'Beim LK-Bereich darf „von“ nicht größer sein als „bis“.'
      using errcode = 'invalid_parameter_value';
  end if;
  if v_fuer is not null and v_fuer not in ('weiblich', 'maennlich') then
    raise exception 'Die Suche kann nur auf Damen oder Herren eingeschränkt werden.'
      using errcode = 'invalid_parameter_value';
  end if;

  nur_fuer := v_fuer::public.geschlecht;
  lk_von := nullif(p_lk_von, 1);
  lk_bis := nullif(p_lk_bis, 25);
end;
$$;

/** Trigger: Endet die Suche, werden ihre Filter leer. Wie bisher. */
create function private.suchfilter_leeren()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not coalesce(new.sucht_mitspieler, false) then
    new.suche_lk_von := null;
    new.suche_lk_bis := null;
    new.suche_fuer := null;
  end if;
  return new;
end;
$$;

create trigger belegungen_suchfilter_leeren
  before insert or update of sucht_mitspieler, suche_lk_von, suche_lk_bis, suche_fuer
  on public.belegungen
  for each row execute function private.suchfilter_leeren();

/**
 * DIE EINE STELLE für Benachrichtigungen zu Belegungen. Empfänger sind die
 * Person und ihr Vertreter, betrifft ist die Person; wer selbst handelt,
 * bekommt nichts.
 *
 * Wie bisher heben sich noch nicht verschickte Gegenstücke auf: Wer
 * eingetragen und gleich wieder ausgetragen wird (oder umgekehrt), bekommt
 * gar nichts, und Gleiches liegt nicht doppelt bereit. Noch nicht verschickt
 * heißt: weder gemailt noch gepusht noch gelesen.
 */
create function private.belegung_melden(
  p_belegung uuid, p_person uuid, p_art text, p_titel text, p_text text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich        uuid := private.handelnde_person();
  v_gegen      text := case p_art when 'buchung_eingetragen' then 'buchung_ausgetragen'
                              when 'buchung_ausgetragen' then 'buchung_eingetragen' end;
  v_empfaenger uuid;
  v_id         uuid;
begin
  if p_person is null then
    return;
  end if;

  for v_empfaenger in
    select distinct e from unnest(array[p_person, private.vertreter_von(p_person)]) e
    where e is not null and e is distinct from v_ich
  loop
    if v_gegen is not null then
      delete from public.benachrichtigungen n
       where n.belegung_id = p_belegung and n.empfaenger_id = v_empfaenger and n.art = v_gegen
         and n.gemailt_am is null and n.gepusht_am is null and n.gelesen_am is null;
      if found then
        continue;
      end if;
      continue when exists (
        select 1 from public.benachrichtigungen n
         where n.belegung_id = p_belegung and n.empfaenger_id = v_empfaenger and n.art = p_art
           and n.gemailt_am is null and n.gepusht_am is null and n.gelesen_am is null);
    end if;

    v_id := private.benachrichtigen(v_empfaenger, p_person, p_art, p_titel, p_text);
    update public.benachrichtigungen set belegung_id = p_belegung where id = v_id;
  end loop;
end;
$$;

/**
 * ERWEITERUNGSSTELLE. Berichtigt die Gastgebühren einer Belegung
 * (Spezifikation 7). Hier ohne Wirkung; 20270101001700_buchungen.sql ersetzt
 * den Körper.
 */
create function private.gastgebuehr_abgleichen(p_belegung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  null;
end;
$$;

/**
 * DIE EINE STELLE für ein Storno. Setzt storniert_*, beendet die Suche,
 * gleicht die Gastgebühr ab und meldet einer Buchung buchung_storniert an
 * Bucher und Mitspieler, außer an die betroffene Person des Aufrufs und an
 * p_ohne. Ohne p_text meldet sie nichts; das Verdrängen meldet selbst. Bei
 * einer Sperrung meldet sie nie. Eine schon stornierte Belegung bleibt, wie
 * sie ist.
 */
create function private.belegung_stornieren(
  p_id uuid, p_grund text, p_text text, p_ohne uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b      public.belegungen;
  v_betr   uuid := private.betroffene_person();
  v_person uuid;
begin
  select * into v_b from public.belegungen where id = p_id for update;
  if not found or v_b.storniert_am is not null then
    return;
  end if;

  update public.belegungen
     set storniert_am     = now(),
         storniert_von    = private.handelnde_person(),
         storno_grund     = left(nullif(btrim(coalesce(p_grund, '')), ''), 500),
         sucht_mitspieler = false
   where id = p_id;

  perform private.gastgebuehr_abgleichen(p_id);

  if v_b.sorte = 'buchung' and p_text is not null then
    for v_person in
      select v_b.person_id
      union
      select m.person_id from public.mitspieler m where m.belegung_id = p_id and m.person_id is not null
    loop
      continue when v_person is not distinct from v_betr or v_person is not distinct from p_ohne;
      perform private.belegung_melden(p_id, v_person, 'buchung_storniert', 'Eine Buchung wurde storniert', p_text);
    end loop;
  end if;
end;
$$;

/**
 * DIE EINE STELLE für das Verdrängen. Storniert jede geltende Belegung auf
 * dem Platz, die die Zeit schneidet, außer p_ausser, mit dem Grund
 * „Verdrängt: <Grund>“. Bucher und Mitspieler einer Buchung bekommen
 * buchung_verdraengt. Liefert die Zahl.
 */
create function private.belegungen_verdraengen(
  p_platz uuid, p_zeit tstzrange, p_ausser uuid, p_grund text
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b      record;
  v_text   text;
  v_person uuid;
  v_zahl   integer := 0;
begin
  for v_b in
    select b.id, b.sorte, b.person_id
    from public.belegungen b
    where b.platz_id = p_platz
      and b.storniert_am is null
      and b.zeit && p_zeit
      and b.id is distinct from p_ausser
    order by lower(b.zeit)
    for update
  loop
    v_text := format('Die Buchung am %s fällt aus: %s.', private.belegung_text(v_b.id), p_grund);
    perform private.belegung_stornieren(v_b.id, 'Verdrängt: ' || p_grund, null);
    v_zahl := v_zahl + 1;

    if v_b.sorte = 'buchung' then
      for v_person in
        select v_b.person_id
        union
        select m.person_id from public.mitspieler m where m.belegung_id = v_b.id and m.person_id is not null
      loop
        perform private.belegung_melden(v_b.id, v_person, 'buchung_verdraengt',
          'Deine Platzbuchung wurde aufgehoben', v_text);
      end loop;
    end if;
  end loop;

  return v_zahl;
end;
$$;

revoke execute on function
  private.darf_plaetze(),
  private.pruefe_platzverwaltung(),
  private.belegung_sichtbar(uuid),
  private.belegung_text(uuid),
  private.spielt_schon(uuid, tstzrange, uuid),
  private.pruefe_spielt_schon(uuid[], tstzrange, uuid),
  private.belegung_spielt_schon(),
  private.offene_buchungen(uuid),
  private.lk_zahl(text),
  private.passt_zur_suche(uuid, numeric, numeric, public.geschlecht),
  private.suchfilter_pruefen(numeric, numeric, text),
  private.suchfilter_leeren(),
  private.belegung_melden(uuid, uuid, text, text, text),
  private.gastgebuehr_abgleichen(uuid),
  private.belegung_stornieren(uuid, text, text, uuid),
  private.belegungen_verdraengen(uuid, tstzrange, uuid, text)
from public, anon, authenticated;

-- Die Policies brauchen diese beiden.
grant execute on function private.darf_plaetze(), private.belegung_sichtbar(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2.8 Sichtbarkeit
-- ---------------------------------------------------------------------------
grant select on public.plaetze to authenticated;
create policy plaetze_lesen on public.plaetze
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.darf_plaetze()));

grant select on public.belegungsarten to authenticated;
create policy belegungsarten_lesen on public.belegungsarten
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.darf_plaetze()));

grant select on public.serien to authenticated;
create policy serien_lesen on public.serien
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.darf_plaetze()));

-- Storno-Grund, Filter der Suche, angelegt_von und gastgebuehr_am nur über RPCs.
grant select (id, platz_id, zeit, sorte, belegungsart_id, person_id, serie_id, titel,
              storniert_am, sucht_mitspieler, angelegt_am)
  on public.belegungen to authenticated;
create policy belegungen_lesen on public.belegungen
  for select to authenticated
  using (private.belegung_sichtbar(id));

grant select on public.mitspieler to authenticated;
create policy mitspieler_lesen on public.mitspieler
  for select to authenticated
  using (private.belegung_sichtbar(belegung_id));

-- ---------------------------------------------------------------------------
-- Stammdaten (nur volle Rechte)
-- ---------------------------------------------------------------------------

/** Legt einen Platz an (p_id leer) oder ändert ihn. Bisher upsert_court. */
create function public.platz_speichern(
  p_id uuid, p_name text, p_kurzname text, p_zusatz text default null, p_position integer default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name     text := nullif(btrim(coalesce(p_name, '')), '');
  v_kurzname text := nullif(btrim(coalesce(p_kurzname, '')), '');
  v_zusatz   text := nullif(btrim(coalesce(p_zusatz, '')), '');
  v_id       uuid;
begin
  perform private.pruefe_volle_rechte();

  if v_name is null or v_kurzname is null then
    raise exception 'Name und Kurzname sind Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_name) > 100 or char_length(v_kurzname) > 20 or char_length(v_zusatz) > 100 then
    raise exception 'Der Name hat höchstens 100 Zeichen, der Kurzname 20, der Zusatz 100.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_position < 1 then
    raise exception 'Die Position beginnt bei 1.' using errcode = 'invalid_parameter_value';
  end if;

  begin
    if p_id is null then
      -- Neue Plätze landen hinten, damit die bestehende Reihenfolge bleibt.
      insert into public.plaetze (name, kurzname, zusatz, position)
      values (v_name, v_kurzname, v_zusatz,
              coalesce(p_position, (select coalesce(max(position), 0) + 1 from public.plaetze)))
      returning id into v_id;
    else
      update public.plaetze
         set name = v_name, kurzname = v_kurzname, zusatz = v_zusatz,
             position = coalesce(p_position, position)
       where id = p_id
      returning id into v_id;
      if v_id is null then
        raise exception 'Diesen Platz gibt es nicht.' using errcode = 'no_data_found';
      end if;
    end if;
  exception when unique_violation then
    raise exception 'Einen Platz mit diesem Namen gibt es schon.' using errcode = 'unique_violation';
  end;

  return v_id;
end;
$$;

/** Legt einen Platz still oder nimmt ihn wieder auf. Liefert die künftigen Belegungen darauf. Bisher set_court_active. */
create function public.platz_aktiv_setzen(p_id uuid, p_aktiv boolean)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_offen integer;
begin
  perform private.pruefe_volle_rechte();

  update public.plaetze set aktiv = coalesce(p_aktiv, true) where id = p_id;
  if not found then
    raise exception 'Diesen Platz gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select count(*)::integer into v_offen
  from public.belegungen
  where platz_id = p_id and storniert_am is null and upper(zeit) > now();

  return v_offen;
end;
$$;

/** Ordnet die Plätze in der Reihenfolge der Liste. Bisher reorder_courts. */
create function public.plaetze_sortieren(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_anzahl integer;
begin
  perform private.pruefe_volle_rechte();
  if p_ids is null or array_length(p_ids, 1) is null then
    return 0;
  end if;

  update public.plaetze p
     set position = x.ord
  from (select id, min(ord) as ord from unnest(p_ids) with ordinality as t(id, ord) group by id) x
  where p.id = x.id;
  get diagnostics v_anzahl = row_count;

  return v_anzahl;
end;
$$;

/**
 * Legt eine Belegungsart an oder ändert sie, über den Schlüssel. Eine
 * Sperrung hat weder Dauer noch Spieler; die Angaben dazu werden leer.
 * Bisher upsert_booking_type.
 */
create function public.belegungsart_speichern(
  p_schluessel text, p_name text, p_sorte public.belegungssorte,
  p_dauer_minuten integer default null, p_min_spieler integer default null, p_max_spieler integer default null,
  p_mitspieler_pflicht boolean default null, p_zaehlt_kontingent boolean default null,
  p_aktiv boolean default true, p_position integer default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schluessel text := btrim(coalesce(p_schluessel, ''));
  v_name       text := btrim(coalesce(p_name, ''));
  v_buchung    boolean := p_sorte = 'buchung';
  v_id         uuid;
begin
  perform private.pruefe_volle_rechte();

  if v_schluessel = '' or v_name = '' or p_sorte is null then
    raise exception 'Schlüssel, Name und Sorte sind Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if v_schluessel !~ '^[a-z][a-z0-9_]*$' or char_length(v_schluessel) > 50 then
    raise exception 'Der Schlüssel besteht aus Kleinbuchstaben, Ziffern und Unterstrich und beginnt mit einem Buchstaben.'
      using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_name) > 100 then
    raise exception 'Der Name hat höchstens 100 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;

  if v_buchung then
    if p_dauer_minuten is null or p_min_spieler is null or p_max_spieler is null
       or p_mitspieler_pflicht is null or p_zaehlt_kontingent is null then
      raise exception 'Eine Buchungsart braucht Dauer, Spielerzahlen, Mitspielerpflicht und Kontingent.'
        using errcode = 'invalid_parameter_value';
    end if;
    if p_min_spieler < 1 then
      raise exception 'Es spielt mindestens ein Spieler.' using errcode = 'invalid_parameter_value';
    end if;
    if p_max_spieler < p_min_spieler then
      raise exception 'Die Obergrenze darf nicht unter der Untergrenze liegen.'
        using errcode = 'invalid_parameter_value';
    end if;
    if p_dauer_minuten < 15 or p_dauer_minuten > 1440 then
      raise exception 'Die Dauer muss zwischen 15 und 1440 Minuten liegen.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  begin
    insert into public.belegungsarten
      (schluessel, name, sorte, dauer_minuten, min_spieler, max_spieler,
       mitspieler_pflicht, zaehlt_kontingent, aktiv, position)
    values
      (v_schluessel, v_name, p_sorte,
       case when v_buchung then p_dauer_minuten end,
       case when v_buchung then p_min_spieler end,
       case when v_buchung then p_max_spieler end,
       case when v_buchung then p_mitspieler_pflicht end,
       case when v_buchung then p_zaehlt_kontingent end,
       coalesce(p_aktiv, true),
       coalesce(p_position, (select coalesce(max(position), 0) + 1 from public.belegungsarten)))
    on conflict (schluessel) do update set
      name               = excluded.name,
      sorte              = excluded.sorte,
      dauer_minuten      = excluded.dauer_minuten,
      min_spieler        = excluded.min_spieler,
      max_spieler        = excluded.max_spieler,
      mitspieler_pflicht = excluded.mitspieler_pflicht,
      zaehlt_kontingent  = excluded.zaehlt_kontingent,
      aktiv              = excluded.aktiv,
      position           = coalesce(p_position, public.belegungsarten.position)
    returning id into v_id;
  exception when foreign_key_violation then
    raise exception 'Die Sorte einer Art, die schon belegt wurde, lässt sich nicht ändern.'
      using errcode = 'check_violation';
  end;

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Lesen (Mitglieder)
-- ---------------------------------------------------------------------------

/** Die aktiven Plätze in ihrer Reihenfolge. Bisher courts_aktiv, zusätzlich zusatz. */
create function public.plaetze_aktiv()
returns table (id uuid, name text, kurzname text, zusatz text, "position" integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  return query
    select p.id, p.name, p.kurzname, p.zusatz, p.position
    from public.plaetze p
    where p.aktiv
    order by p.position, p.name;
end;
$$;

/** Die aktiven Arten einer Sorte. Bisher booking_types_aktiv. */
create function public.belegungsarten_aktiv(p_sorte public.belegungssorte)
returns table (
  schluessel text, name text, dauer_minuten integer, mitspieler_pflicht boolean,
  min_spieler integer, max_spieler integer, "position" integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  return query
    select a.schluessel, a.name, a.dauer_minuten, a.mitspieler_pflicht,
           a.min_spieler, a.max_spieler, a.position
    from public.belegungsarten a
    where a.aktiv and a.sorte = p_sorte
    order by a.position, a.name;
end;
$$;

revoke execute on function
  public.platz_speichern(uuid, text, text, text, integer),
  public.platz_aktiv_setzen(uuid, boolean),
  public.plaetze_sortieren(uuid[]),
  public.belegungsart_speichern(text, text, public.belegungssorte, integer, integer, integer, boolean, boolean, boolean, integer),
  public.plaetze_aktiv(),
  public.belegungsarten_aktiv(public.belegungssorte)
from public, anon;

grant execute on function
  public.platz_speichern(uuid, text, text, text, integer),
  public.platz_aktiv_setzen(uuid, boolean),
  public.plaetze_sortieren(uuid[]),
  public.belegungsart_speichern(text, text, public.belegungssorte, integer, integer, integer, boolean, boolean, boolean, integer),
  public.plaetze_aktiv(),
  public.belegungsarten_aktiv(public.belegungssorte)
to authenticated;
