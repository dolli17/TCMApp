-- ===========================================================================
-- Umbau Paket 3: Beiträge (Tabellen, Beitragsarten, Zuordnung, Antrag)
--
-- Spezifikation: docs/umbau/03-beitraege.md, Abschnitte 2, 3 und 4.
--
--   Tabellen      beitragsarten (bisher fee_types), beitragspreise (fee_prices),
--                 beitragsstaffeln (neu), beitragszuordnungen (member_fees),
--                 beitragsgemeinschaften (neu), forderungen (charges,
--                 vorgezogen aus Paket 4)
--   Beitragsarten beitragsart_speichern, beitragsart_aktiv_setzen,
--                 beitragspreis_setzen, beitragsstaffel_setzen,
--                 beitragsarten_uebersicht
--   Zuordnung     beitragsart_zuordnen, beitragszuordnung_aendern,
--                 beitragszuordnung_entfernen, beitragszuordnungen,
--                 mein_beitrag
--   Antrag        antrag_optionen (auch unangemeldet); ersetzt per
--                 create or replace: private.antragsperson_pruefen (prüft die
--                 gewünschte Beitragsart für antrag_beginnen und
--                 antrag_aus_konto) und public.antragsperson_annehmen (legt
--                 die erste Zuordnung an)
--
-- Erweiterungsstellen für Paket 4:
--   private.forderung_bezahlt     liefert in Paket 3 immer false. Paket 4
--                                 ersetzt den Körper durch den berechneten
--                                 Stand aus Zahlungen.
--   private.forderung_stornieren  setzt storniert_*. Paket 4 ergänzt die
--                                 Sperre "nicht, solange die Forderung in einer
--                                 eingereichten Lastschrift steckt".
--
-- private.beitrag_berechnen entsteht erst in 20270101001100_beitragslauf.sql.
-- PL/pgSQL löst Namen beim Aufruf auf, nicht beim Anlegen.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create type public.gemeinschaftsart as enum ('keine', 'paar');
create type public.forderungsart as enum (
  'beitrag', 'schluesselpfand', 'getraenke', 'gastgebuehr', 'veranstaltung',
  'arbeitsdienst', 'bankgebuehr', 'sonstiges');

-- ---------------------------------------------------------------------------
-- 2.1 beitragsarten (bisher fee_types)
-- ---------------------------------------------------------------------------
create table public.beitragsarten (
  id               uuid primary key default gen_random_uuid(),
  code             text not null unique,
  name             text not null,
  beschreibung     text,
  gemeinschaft     public.gemeinschaftsart not null default 'keine',
  alter_hoechstens integer,
  laufzeit_jahre   integer,
  nachfolge_id     uuid references public.beitragsarten (id) on delete restrict,
  im_antrag        boolean not null default true,
  aktiv            boolean not null default true,
  reihenfolge      integer not null default 0,
  angelegt_am      timestamptz not null default now(),
  geaendert_am     timestamptz not null default now(),
  constraint beitragsarten_code_format check (code ~ '^[a-z0-9_]+$' and char_length(code) <= 50),
  constraint beitragsarten_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  constraint beitragsarten_beschreibung_laenge check (char_length(beschreibung) <= 500),
  constraint beitragsarten_alter_bereich check (alter_hoechstens between 0 and 120),
  constraint beitragsarten_laufzeit_bereich check (laufzeit_jahre between 1 and 10),
  constraint beitragsarten_nachfolge_pflicht check (
    nachfolge_id is not null
    or (alter_hoechstens is null and laufzeit_jahre is null and gemeinschaft = 'keine')),
  constraint beitragsarten_nachfolge_nicht_selbst check (nachfolge_id <> id)
);

comment on table public.beitragsarten is
  'Beitragsarten. Wer nichts zahlt, hat eine Art mit Preis 0. Lesen: jede angemeldete Person die aktiven, volle Rechte alle. Geschrieben über beitragsart_speichern.';
comment on column public.beitragsarten.alter_hoechstens is
  'Die Art gilt bis zu diesem Alter. Wer am 01.01. älter ist, wechselt zur Nachfolge. Leer: keine Grenze.';
comment on column public.beitragsarten.laufzeit_jahre is
  'Die Art gilt so viele Kalenderjahre, gezählt ab dem Jahr von gueltig_ab der Zuordnung. Danach Nachfolge. Leer: unbegrenzt.';
comment on column public.beitragsarten.nachfolge_id is
  'Wohin gewechselt wird, wenn Altersgrenze, Laufzeit oder Gemeinschaft enden. Die Nachfolge hat selbst weder Gemeinschaft noch Grenze noch Laufzeit.';

create index beitragsarten_nachfolge_idx on public.beitragsarten (nachfolge_id);

create trigger beitragsarten_geaendert_am
  before update on public.beitragsarten
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger beitragsarten_protokollieren
  after insert or update or delete on public.beitragsarten
  for each row execute function private.protokollieren('', 'geaendert_am', 'code,name');

/**
 * Regeln über zwei Zeilen: Die Nachfolge hat weder Gemeinschaft noch
 * Altersgrenze noch Laufzeit, und eine Art, die Nachfolge einer anderen ist,
 * bekommt keine davon.
 */
create function private.beitragsart_nachfolge_pruefen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.nachfolge_id is not null and exists (
       select 1 from public.beitragsarten n
        where n.id = new.nachfolge_id
          and (n.gemeinschaft <> 'keine' or n.alter_hoechstens is not null or n.laufzeit_jahre is not null)) then
    raise exception 'Die Nachfolge braucht eine Beitragsart ohne Gemeinschaft, Altersgrenze und Laufzeit.'
      using errcode = 'check_violation', constraint = 'beitragsarten_nachfolge_schlicht';
  end if;

  if (new.gemeinschaft <> 'keine' or new.alter_hoechstens is not null or new.laufzeit_jahre is not null)
     and exists (select 1 from public.beitragsarten a where a.nachfolge_id = new.id and a.id <> new.id) then
    raise exception 'Diese Beitragsart ist Nachfolge einer anderen und bleibt deshalb ohne Gemeinschaft, Altersgrenze und Laufzeit.'
      using errcode = 'check_violation', constraint = 'beitragsarten_nachfolge_schlicht';
  end if;

  return new;
end;
$$;

create trigger beitragsarten_nachfolge_pruefen
  before insert or update on public.beitragsarten
  for each row execute function private.beitragsart_nachfolge_pruefen();

alter table public.beitragsarten enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 beitragspreise (bisher fee_prices)
-- ---------------------------------------------------------------------------
create table public.beitragspreise (
  beitragsart_id  uuid not null references public.beitragsarten (id) on delete cascade,
  gueltig_ab_jahr integer not null,
  betrag_cent     integer not null,
  angelegt_am     timestamptz not null default now(),
  primary key (beitragsart_id, gueltig_ab_jahr),
  constraint beitragspreise_jahr_bereich check (gueltig_ab_jahr between 1970 and 2200),
  constraint beitragspreise_betrag_bereich check (betrag_cent between 0 and 500000)
);

comment on table public.beitragspreise is
  'Preis je Beitragsart ab einem Jahr. Maßgeblich ist der jüngste mit gueltig_ab_jahr <= Jahr (private.beitragspreis).';

create trigger beitragspreise_protokollieren
  after insert or update or delete on public.beitragspreise
  for each row execute function private.protokollieren('', '', 'beitragsart_id,gueltig_ab_jahr');

alter table public.beitragspreise enable row level security;

-- ---------------------------------------------------------------------------
-- 2.3 beitragsstaffeln (neu)
-- ---------------------------------------------------------------------------
create table public.beitragsstaffeln (
  id             uuid primary key default gen_random_uuid(),
  beitragsart_id uuid not null references public.beitragsarten (id) on delete cascade,
  monat_von      integer not null,
  monat_bis      integer not null,
  anteil_prozent integer not null,
  angelegt_am    timestamptz not null default now(),
  constraint beitragsstaffeln_monate check (monat_von between 1 and 12 and monat_bis between 1 and 12 and monat_von <= monat_bis),
  constraint beitragsstaffeln_anteil_bereich check (anteil_prozent between 0 and 100),
  constraint beitragsstaffeln_ohne_ueberschneidung exclude using gist (
    beitragsart_id with =,
    int4range(monat_von, monat_bis, '[]') with &&)
);

comment on table public.beitragsstaffeln is
  'Anteil des Jahresbeitrags nach dem Monat, in dem die Mitgliedschaft beginnt. Deckt keine Zeile den Monat, gilt 100 %. Gilt nur im Jahr des Beginns.';

create index beitragsstaffeln_art_idx on public.beitragsstaffeln (beitragsart_id);

create trigger beitragsstaffeln_protokollieren
  after insert or update or delete on public.beitragsstaffeln
  for each row execute function private.protokollieren('', '', 'beitragsart_id,monat_von,monat_bis,anteil_prozent');

alter table public.beitragsstaffeln enable row level security;

-- ---------------------------------------------------------------------------
-- 2.5 beitragsgemeinschaften (neu)
-- ---------------------------------------------------------------------------
create table public.beitragsgemeinschaften (
  id            uuid primary key default gen_random_uuid(),
  art           public.gemeinschaftsart not null,
  angelegt_am   timestamptz not null default now(),
  angelegt_von  uuid references public.personen (id) on delete set null,
  aufgeloest_am timestamptz,
  constraint beitragsgemeinschaften_art check (art <> 'keine')
);

comment on table public.beitragsgemeinschaften is
  'Paar, später Familie. Die Mitgliedschaften verweisen über beitragsgemeinschaft_id hierher. Eine Gemeinschaft der Art paar hat genau zwei Mitgliedschaften verschiedener Personen; das prüfen die RPCs.';

create index beitragsgemeinschaften_angelegt_von_idx on public.beitragsgemeinschaften (angelegt_von);

create trigger beitragsgemeinschaften_protokollieren
  after insert or update or delete on public.beitragsgemeinschaften
  for each row execute function private.protokollieren('', '', 'art');

alter table public.beitragsgemeinschaften enable row level security;

-- ---------------------------------------------------------------------------
-- 2.4 beitragszuordnungen (bisher member_fees)
-- ---------------------------------------------------------------------------
create table public.beitragszuordnungen (
  id                  uuid primary key default gen_random_uuid(),
  mitgliedschaft_id   uuid not null references public.mitgliedschaften (id) on delete cascade,
  beitragsart_id      uuid not null references public.beitragsarten (id) on delete restrict,
  gueltig_ab          date not null,
  gueltig_bis         date,
  hinweis             text,
  berechnet_bis       date,
  wechsel_gemeldet_am timestamptz,
  angelegt_am         timestamptz not null default now(),
  geaendert_am        timestamptz not null default now(),
  angelegt_von        uuid references public.personen (id) on delete set null,
  constraint beitragszuordnungen_zeitraum check (gueltig_bis is null or gueltig_bis >= gueltig_ab),
  constraint beitragszuordnungen_hinweis_laenge check (char_length(hinweis) <= 500),
  -- Zu jedem Tag höchstens eine Beitragsart je Mitgliedschaft.
  constraint beitragszuordnungen_ohne_ueberschneidung exclude using gist (
    mitgliedschaft_id with =,
    daterange(gueltig_ab, coalesce(gueltig_bis, 'infinity'::date), '[]') with &&)
);

comment on table public.beitragszuordnungen is
  'Welche Beitragsart eine Mitgliedschaft von wann bis wann hat. gueltig_ab ist der Beginn der Mitgliedschaft oder ein 01.01., gueltig_bis ein 31.12. oder das Ende der Mitgliedschaft (geprüft in den RPCs).';
comment on column public.beitragszuordnungen.hinweis is
  'Interner Vermerk des Vorstands. authenticated liest die Spalte nicht; die Verwaltung liest sie über beitragszuordnungen().';
comment on column public.beitragszuordnungen.berechnet_bis is
  'Bis zu diesem Tag ist die Zuordnung abgerechnet. Der Lauf setzt es auf den 31.12., auch wenn keine Forderung entsteht.';
comment on column public.beitragszuordnungen.wechsel_gemeldet_am is
  'Die Nachricht zum Wechsel mit dem Alter oder nach der Laufzeit ist hinausgegangen.';

create index beitragszuordnungen_mitgliedschaft_idx on public.beitragszuordnungen (mitgliedschaft_id, gueltig_ab);
create index beitragszuordnungen_art_idx on public.beitragszuordnungen (beitragsart_id);
create index beitragszuordnungen_angelegt_von_idx on public.beitragszuordnungen (angelegt_von);

create trigger beitragszuordnungen_geaendert_am
  before update on public.beitragszuordnungen
  for each row execute function extensions.moddatetime(geaendert_am);

-- berechnet_bis und wechsel_gemeldet_am schreibt der tägliche Lauf; das
-- gehört nicht ins Protokoll.
create trigger beitragszuordnungen_protokollieren
  after insert or update or delete on public.beitragszuordnungen
  for each row execute function private.protokollieren(
    '', 'geaendert_am,berechnet_bis,wechsel_gemeldet_am', 'mitgliedschaft_id,beitragsart_id,gueltig_ab');

alter table public.beitragszuordnungen enable row level security;

-- ---------------------------------------------------------------------------
-- 2.6 forderungen (bisher charges), vorgezogen aus Paket 4
-- ---------------------------------------------------------------------------
create table public.forderungen (
  id                   uuid primary key default gen_random_uuid(),
  person_id            uuid not null references public.personen (id) on delete restrict,
  mitgliedschaft_id    uuid references public.mitgliedschaften (id) on delete restrict,
  art                  public.forderungsart not null,
  zeitraum             text,
  betrag_cent          integer not null,
  bezeichnung          text not null,
  faellig_ab           date not null,
  beitragszuordnung_id uuid references public.beitragszuordnungen (id) on delete set null,
  storniert_am         timestamptz,
  storniert_von        uuid references public.personen (id) on delete set null,
  storno_grund         text,
  angelegt_am          timestamptz not null default now(),
  geaendert_am         timestamptz not null default now(),
  constraint forderungen_zeitraum_laenge check (char_length(zeitraum) <= 20),
  constraint forderungen_betrag_positiv check (betrag_cent > 0),
  constraint forderungen_bezeichnung_laenge check (btrim(bezeichnung) <> '' and char_length(bezeichnung) <= 200),
  constraint forderungen_storno_grund_laenge check (char_length(storno_grund) <= 500)
);

comment on table public.forderungen is
  'Was eine Person schuldet. Kein Stand und kein Zahler: Der Stand wird in Paket 4 aus Zahlungen und Lastschriften berechnet, der Zahler ist private.zahler_von(person_id) zum Zeitpunkt des Einzugs.';
comment on column public.forderungen.zeitraum is 'Beim Beitrag das Jahr, etwa 2027.';
comment on column public.forderungen.beitragszuordnung_id is 'Herkunft einer Beitragsforderung.';
comment on column public.forderungen.storno_grund is
  'Auskunft an das Mitglied: Person und Zahler lesen den Grund mit. Kein interner Vermerk.';

-- Je Zuordnung und Jahr eine Beitragsforderung, solange sie nicht storniert
-- ist. Das trägt die Wiederholbarkeit des Laufs.
create unique index forderungen_eine_je_zuordnung_und_zeitraum
  on public.forderungen (beitragszuordnung_id, zeitraum)
  where storniert_am is null and beitragszuordnung_id is not null;
create index forderungen_person_idx on public.forderungen (person_id, angelegt_am desc);
create index forderungen_mitgliedschaft_idx on public.forderungen (mitgliedschaft_id);
create index forderungen_zuordnung_idx on public.forderungen (beitragszuordnung_id);
create index forderungen_storniert_von_idx on public.forderungen (storniert_von);

create trigger forderungen_geaendert_am
  before update on public.forderungen
  for each row execute function extensions.moddatetime(geaendert_am);

-- Wie heute: Bezeichnung, Betrag, Zeitraum; was jemand für sich selbst tut,
-- nicht (fremd); ein Lauf schreibt einen Sammeleintrag.
create trigger forderungen_protokollieren
  after insert or update or delete on public.forderungen
  for each row execute function private.protokollieren(
    'person_id', 'geaendert_am', 'bezeichnung,betrag_cent,zeitraum', 'fremd', 'sammeln');

alter table public.forderungen enable row level security;

-- ---------------------------------------------------------------------------
-- 2.7 Änderungen an bestehenden Tabellen
-- ---------------------------------------------------------------------------
alter table public.mitgliedschaften
  add constraint mitgliedschaften_beitragsgemeinschaft_id_fkey
  foreign key (beitragsgemeinschaft_id) references public.beitragsgemeinschaften (id) on delete set null;
create index mitgliedschaften_beitragsgemeinschaft_idx
  on public.mitgliedschaften (beitragsgemeinschaft_id) where beitragsgemeinschaft_id is not null;

alter table public.mitgliedschaften add column pfand_rueckgabe_am date;
alter table public.mitgliedschaften add column pfand_vor_app boolean not null default false;
comment on column public.mitgliedschaften.pfand_rueckgabe_am is
  'Hinweis zum Pfand (zurückzahlen oder Schlüssel zurückfordern, siehe pfand_hinweise). Offen, solange pfand_erledigt_am leer ist.';
comment on column public.mitgliedschaften.pfand_vor_app is
  'Altbestand: Das Pfand ist vor der App bezahlt (schluessel_setzen mit p_ohne_forderung) und wird bei der Rückgabe in Höhe von schluessel.pfand_cent zurückgezahlt.';
comment on column public.mitgliedschaften.schluessel is
  'Schlüssel ja/nein. Auf ja entsteht die Pfandforderung (schluessel_setzen).';
comment on column public.mitgliedschaften.beitragsgemeinschaft_id is 'Paar, später Familie.';
grant select (pfand_rueckgabe_am, pfand_vor_app) on public.mitgliedschaften to authenticated;

alter table public.antragspersonen
  add constraint antragspersonen_gewuenschte_beitragsart_id_fkey
  foreign key (gewuenschte_beitragsart_id) references public.beitragsarten (id) on delete set null;
create index antragspersonen_beitragsart_idx on public.antragspersonen (gewuenschte_beitragsart_id);
comment on column public.antragspersonen.gewuenschte_beitragsart_id is
  'Die im Antrag gewählte Beitragsart. Aktiv und im Antrag wählbar (geprüft in den RPCs).';

insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('schluessel.pfand_cent', '5000'::jsonb, 'ganzzahl',
   'Schlüsselpfand in Cent',
   'So viel kostet das Pfand für einen Schlüssel. Die Forderung entsteht, wenn der Vorstand den Schlüssel einträgt.');

-- ---------------------------------------------------------------------------
-- Stammdaten: Beitragsarten und Preise (Spezifikation 2.1)
--
-- Wie die Einstellungen in der Migration und nicht im Seed: Ohne sie gibt es
-- keinen Beitrag. Die Preise von 2026 stehen auch für 2027; die echten trägt
-- der Vorstand ein.
-- ---------------------------------------------------------------------------
insert into public.beitragsarten (code, name, gemeinschaft, im_antrag, reihenfolge) values
  ('erwachsener',        'Erwachsener',            'keine', true,  10),
  ('erwachsener_passiv', 'Erwachsener Passiv',     'keine', true,  20),
  ('student',            'Student',                'keine', true,  40),
  ('beitragsbefreit',    'Beitragsbefreit',        'keine', false, 70),
  ('ehrenmitglied',      'Ehrenmitglied',          'keine', false, 80),
  ('trainer',            'Trainer',                'keine', false, 90);

insert into public.beitragsarten
  (code, name, gemeinschaft, alter_hoechstens, laufzeit_jahre, nachfolge_id, im_antrag, reihenfolge)
select v.code, v.name, v.gemeinschaft::public.gemeinschaftsart, v.alter_hoechstens, v.laufzeit_jahre,
       (select a.id from public.beitragsarten a where a.code = 'erwachsener'), true, v.reihenfolge
from (values
  ('jugend',     'Kinder und Jugendliche',  'keine', 17,   null, 30),
  ('paare',      'Erwachsener Paare',       'paar',  null, null, 50),
  ('schnuppern', 'Erwachsener-Schnuppern',  'keine', null, 1,    60)
) as v (code, name, gemeinschaft, alter_hoechstens, laufzeit_jahre, reihenfolge);

insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent)
select a.id, j.jahr, p.betrag_cent
from (values
  ('erwachsener', 19000), ('erwachsener_passiv', 7000), ('jugend', 9000), ('student', 11000),
  ('paare', 15000), ('schnuppern', 8000), ('beitragsbefreit', 0), ('ehrenmitglied', 0), ('trainer', 0)
) as p (code, betrag_cent)
join public.beitragsarten a on a.code = p.code
cross join (values (2026), (2027)) as j (jahr);

-- ---------------------------------------------------------------------------
-- Hilfen
-- ---------------------------------------------------------------------------

/** Der Preis einer Beitragsart in einem Jahr: der jüngste mit gueltig_ab_jahr <= Jahr. Leer, wenn es keinen gibt. */
create function private.beitragspreis(p_beitragsart uuid, p_jahr integer)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select p.betrag_cent
  from public.beitragspreise p
  where p.beitragsart_id = p_beitragsart and p.gueltig_ab_jahr <= p_jahr
  order by p.gueltig_ab_jahr desc
  limit 1;
$$;

/** Ein Betrag in Cent als Text für Nachrichten, etwa "190,00 €". */
create function private.euro(p_cent integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(to_char(p_cent / 100.0, 'FM9999990.00'), '.', ',') || ' €';
$$;

/** Die Beitragszuordnung einer Mitgliedschaft, die an p_tag gilt, oder null. */
create function private.zuordnung_am(p_mitgliedschaft uuid, p_tag date)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select z.id from public.beitragszuordnungen z
  where z.mitgliedschaft_id = p_mitgliedschaft
    and z.gueltig_ab <= p_tag
    and (z.gueltig_bis is null or z.gueltig_bis >= p_tag);
$$;

/**
 * Sieht die handelnde Person die Abrechnung der Person dieser
 * Mitgliedschaft? Für die Policy auf beitragszuordnungen: Der Zahler eines
 * volljährigen Kindes sieht dessen Mitgliedschaft nicht, über RLS käme die
 * Policy also nicht an die Person.
 */
create function private.sieht_abrechnung_der_mitgliedschaft(p_mitgliedschaft uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select private.sieht_abrechnung_von(m.person_id)
                     from public.mitgliedschaften m where m.id = p_mitgliedschaft), false);
$$;

/**
 * Für wen eine Abrechnung gelesen wird (mein_beitrag, später
 * meine_forderungen). Wie betroffene_person(), nur darf der Kopf
 * x-tcm-person auch eine Person nennen, für die die handelnde Person zahlt
 * (sieht_abrechnung_von). Kein stiller Rückfall auf die eigene Person.
 */
create function private.abrechnung_fuer()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_kopf text := nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-tcm-person';
  v_person uuid;
begin
  if v_kopf is null then
    return private.handelnde_person();
  end if;

  begin
    v_person := v_kopf::uuid;
  exception when invalid_text_representation then
    raise exception 'Für diese Person darfst du nicht handeln.' using errcode = 'insufficient_privilege';
  end;

  if not private.sieht_abrechnung_von(v_person) then
    raise exception 'Für diese Person darfst du nicht handeln.' using errcode = 'insufficient_privilege';
  end if;
  return v_person;
end;
$$;

/** Prüft, dass ein Wert einer jsonb-Eingabe eine ganze Zahl oder null ist, und liefert sie. */
create function private.json_ganzzahl(p_wert jsonb, p_feld text)
returns integer
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_wert is null or jsonb_typeof(p_wert) = 'null' then
    return null;
  end if;
  if jsonb_typeof(p_wert) <> 'number' or (p_wert #>> '{}')::numeric <> trunc((p_wert #>> '{}')::numeric) then
    raise exception 'Das Feld % braucht eine ganze Zahl.', p_feld using errcode = 'invalid_parameter_value';
  end if;
  return (p_wert #>> '{}')::integer;
exception when numeric_value_out_of_range then
  raise exception 'Das Feld % ist zu groß.', p_feld using errcode = 'invalid_parameter_value';
end;
$$;

-- ---------------------------------------------------------------------------
-- Erweiterungsstellen für Paket 4
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE (Paket 4). Ist die Forderung bezahlt? In Paket 3 gibt es
 * noch keine Zahlungen, die Antwort ist immer false. Paket 4 ersetzt den
 * Körper durch den berechneten Stand.
 */
create function private.forderung_bezahlt(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select false;
$$;

/**
 * ERWEITERUNGSSTELLE (Paket 4). Storniert eine Forderung: storniert_am,
 * storniert_von, storno_grund. Paket 4 ergänzt die Sperre "nicht, solange
 * die Forderung in einer eingereichten Lastschrift steckt".
 */
create function private.forderung_stornieren(p_id uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f public.forderungen;
begin
  select * into v_f from public.forderungen where id = p_id for update;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_f.storniert_am is not null then
    raise exception 'Diese Forderung ist bereits storniert.' using errcode = 'check_violation';
  end if;

  update public.forderungen set
    storniert_am  = now(),
    storniert_von = private.handelnde_person(),
    storno_grund  = left(nullif(btrim(coalesce(p_grund, '')), ''), 500)
  where id = p_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Beitragsarten pflegen (volle Rechte)
-- ---------------------------------------------------------------------------

/**
 * Legt eine Beitragsart an (p_id leer) oder ändert sie. Nur die genannten
 * Schlüssel ändern sich. Der Code lässt sich nach dem Anlegen nicht ändern,
 * die Gemeinschaft nicht mehr, sobald es Zuordnungen gibt.
 */
create function public.beitragsart_speichern(p_id uuid, p_daten jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_erlaubt constant text[] := array[
    'code', 'name', 'beschreibung', 'gemeinschaft', 'alter_hoechstens', 'laufzeit_jahre',
    'nachfolge_id', 'im_antrag', 'reihenfolge'];
  v_feld   text;
  v_wert   jsonb;
  v_alt    public.beitragsarten;
  v_neu    public.beitragsarten;
  v_id     uuid;
  v_regel  text;
  v_meldung text;
begin
  perform private.pruefe_volle_rechte();

  if p_daten is null or jsonb_typeof(p_daten) <> 'object' then
    raise exception 'Die Angaben fehlen.' using errcode = 'invalid_parameter_value';
  end if;

  if p_id is not null then
    select * into v_alt from public.beitragsarten where id = p_id for update;
    if not found then
      raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
    end if;
    v_neu := v_alt;
  else
    v_neu := jsonb_populate_record(null::public.beitragsarten, '{}'::jsonb);
    v_neu.gemeinschaft := 'keine';
    v_neu.im_antrag := true;
    v_neu.aktiv := true;
    v_neu.reihenfolge := 0;
  end if;

  for v_feld, v_wert in select e.key, e.value from jsonb_each(p_daten) e loop
    if not (v_feld = any (v_erlaubt)) then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;

    case v_feld
      when 'code', 'name', 'beschreibung', 'gemeinschaft', 'nachfolge_id' then
        if jsonb_typeof(v_wert) not in ('string', 'null') then
          raise exception 'Das Feld % braucht einen Text.', v_feld using errcode = 'invalid_parameter_value';
        end if;
      when 'im_antrag' then
        if jsonb_typeof(v_wert) <> 'boolean' then
          raise exception 'Das Feld im_antrag braucht ja oder nein.' using errcode = 'invalid_parameter_value';
        end if;
      else
        perform private.json_ganzzahl(v_wert, v_feld);
    end case;

    begin
      case v_feld
        when 'code' then
          if p_id is not null and (v_wert #>> '{}') is distinct from v_alt.code then
            raise exception 'Der Code lässt sich nach dem Anlegen nicht ändern.' using errcode = 'check_violation';
          end if;
          v_neu.code := lower(nullif(btrim(v_wert #>> '{}'), ''));
        when 'name' then v_neu.name := nullif(btrim(v_wert #>> '{}'), '');
        when 'beschreibung' then v_neu.beschreibung := nullif(btrim(v_wert #>> '{}'), '');
        when 'gemeinschaft' then
          v_neu.gemeinschaft := coalesce(nullif(btrim(v_wert #>> '{}'), ''), 'keine')::public.gemeinschaftsart;
        when 'nachfolge_id' then v_neu.nachfolge_id := nullif(btrim(v_wert #>> '{}'), '')::uuid;
        when 'alter_hoechstens' then v_neu.alter_hoechstens := private.json_ganzzahl(v_wert, v_feld);
        when 'laufzeit_jahre' then v_neu.laufzeit_jahre := private.json_ganzzahl(v_wert, v_feld);
        when 'reihenfolge' then v_neu.reihenfolge := coalesce(private.json_ganzzahl(v_wert, v_feld), 0);
        when 'im_antrag' then v_neu.im_antrag := (v_wert #>> '{}')::boolean;
      end case;
    exception when invalid_text_representation then
      raise exception 'Das Feld % hat einen unbekannten Wert.', v_feld using errcode = 'invalid_parameter_value';
    end;
  end loop;

  if v_neu.name is null then
    raise exception 'Der Name ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if v_neu.code is null then
    raise exception 'Der Code ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if v_neu.nachfolge_id is not null
     and not exists (select 1 from public.beitragsarten a where a.id = v_neu.nachfolge_id) then
    raise exception 'Die Nachfolge gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_neu.nachfolge_id is not null
     and not (select a.aktiv from public.beitragsarten a where a.id = v_neu.nachfolge_id) then
    raise exception 'Die Nachfolge ist stillgelegt.' using errcode = 'check_violation';
  end if;

  if p_id is not null and v_neu.gemeinschaft <> v_alt.gemeinschaft
     and exists (select 1 from public.beitragszuordnungen z where z.beitragsart_id = p_id) then
    raise exception 'Die Gemeinschaft lässt sich nicht mehr ändern, weil die Beitragsart schon zugeordnet ist.'
      using errcode = 'check_violation';
  end if;

  begin
    if p_id is null then
      insert into public.beitragsarten
        (code, name, beschreibung, gemeinschaft, alter_hoechstens, laufzeit_jahre, nachfolge_id, im_antrag, reihenfolge)
      values
        (v_neu.code, v_neu.name, v_neu.beschreibung, v_neu.gemeinschaft, v_neu.alter_hoechstens,
         v_neu.laufzeit_jahre, v_neu.nachfolge_id, v_neu.im_antrag, v_neu.reihenfolge)
      returning id into v_id;
    else
      update public.beitragsarten set
        name             = v_neu.name,
        beschreibung     = v_neu.beschreibung,
        gemeinschaft     = v_neu.gemeinschaft,
        alter_hoechstens = v_neu.alter_hoechstens,
        laufzeit_jahre   = v_neu.laufzeit_jahre,
        nachfolge_id     = v_neu.nachfolge_id,
        im_antrag        = v_neu.im_antrag,
        reihenfolge      = v_neu.reihenfolge
      where id = p_id;
      v_id := p_id;
    end if;
  exception
    when unique_violation then
      raise exception 'Eine Beitragsart mit diesem Code gibt es schon.' using errcode = 'unique_violation';
    when check_violation then
      get stacked diagnostics v_regel = constraint_name, v_meldung = message_text;
      raise exception '%', case v_regel
          when 'beitragsarten_code_format' then 'Der Code besteht aus Kleinbuchstaben, Ziffern und Unterstrichen, höchstens 50 Zeichen.'
          when 'beitragsarten_name_laenge' then 'Der Name darf höchstens 100 Zeichen lang sein.'
          when 'beitragsarten_beschreibung_laenge' then 'Die Beschreibung darf höchstens 500 Zeichen lang sein.'
          when 'beitragsarten_alter_bereich' then 'Die Altersgrenze liegt zwischen 0 und 120.'
          when 'beitragsarten_laufzeit_bereich' then 'Die Laufzeit liegt zwischen 1 und 10 Jahren.'
          when 'beitragsarten_nachfolge_pflicht' then 'Mit Altersgrenze, Laufzeit oder Gemeinschaft braucht die Beitragsart eine Nachfolge.'
          when 'beitragsarten_nachfolge_nicht_selbst' then 'Die Nachfolge ist eine andere Beitragsart.'
          else v_meldung
        end
        using errcode = case when v_regel = 'beitragsarten_nachfolge_schlicht' then 'check_violation'
                             else 'invalid_parameter_value' end;
  end;

  return v_id;
end;
$$;

/**
 * Legt eine Beitragsart still oder holt sie zurück. Liefert die Zahl der heute
 * gültigen Zuordnungen. Eine stillgelegte Art bleibt bei denen, die sie
 * haben, und rechnet weiter ab; neu vergeben lässt sie sich nicht. Eine Art,
 * die Nachfolge einer anderen ist, bleibt aktiv. Ohne Angabe gilt aktiv.
 */
create function public.beitragsart_aktiv_setzen(p_id uuid, p_aktiv boolean)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_aktiv boolean := coalesce(p_aktiv, true);
  v_von   text;
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.beitragsarten where id = p_id) then
    raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if not v_aktiv then
    select string_agg(a.name, ', ' order by a.name) into v_von
    from public.beitragsarten a where a.nachfolge_id = p_id and a.id <> p_id;
    if v_von is not null then
      raise exception 'Diese Beitragsart ist Nachfolge von %. Sie lässt sich nicht stilllegen.', v_von
        using errcode = 'check_violation';
    end if;
  end if;

  update public.beitragsarten set aktiv = v_aktiv where id = p_id and aktiv is distinct from v_aktiv;

  return (select count(*)::integer from public.beitragszuordnungen z
           where z.beitragsart_id = p_id
             and z.gueltig_ab <= private.heute()
             and (z.gueltig_bis is null or z.gueltig_bis >= private.heute()));
end;
$$;

/**
 * Setzt den Preis einer Beitragsart ab einem Jahr. Gesperrt, sobald es für
 * diese Art in einem Jahr, in dem der neue Preis gelten würde, eine nicht
 * stornierte Beitragsforderung gibt: von p_gueltig_ab_jahr bis vor den
 * nächsten späteren Preis.
 */
create function public.beitragspreis_setzen(p_beitragsart_id uuid, p_gueltig_ab_jahr integer, p_betrag_cent integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_bis  integer;
  v_jahr text;
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.beitragsarten where id = p_beitragsart_id) then
    raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if p_gueltig_ab_jahr is null or p_gueltig_ab_jahr not between 1970 and 2200 then
    raise exception 'Das Jahr ist ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  if p_betrag_cent is null or p_betrag_cent not between 0 and 500000 then
    raise exception 'Der Betrag muss zwischen 0,00 und 5000,00 Euro liegen.' using errcode = 'invalid_parameter_value';
  end if;

  perform 1 from public.beitragsarten where id = p_beitragsart_id for update;

  -- Bis vor den nächsten späteren Preis. Ohne späteren Preis wirkt der neue
  -- in alle folgenden Jahre.
  select min(p.gueltig_ab_jahr) - 1 into v_bis
  from public.beitragspreise p
  where p.beitragsart_id = p_beitragsart_id and p.gueltig_ab_jahr > p_gueltig_ab_jahr;

  select min(f.zeitraum) into v_jahr
  from public.forderungen f
  join public.beitragszuordnungen z on z.id = f.beitragszuordnung_id
  where z.beitragsart_id = p_beitragsart_id
    and f.art = 'beitrag'
    and f.storniert_am is null
    and f.zeitraum ~ '^[0-9]{4}$'
    and f.zeitraum::integer >= p_gueltig_ab_jahr
    and (v_bis is null or f.zeitraum::integer <= v_bis);

  if v_jahr is not null then
    raise exception 'Für % wurden mit dieser Beitragsart bereits Forderungen erzeugt. Der Preis lässt sich nicht mehr ändern.', v_jahr
      using errcode = 'check_violation';
  end if;

  insert into public.beitragspreise (beitragsart_id, gueltig_ab_jahr, betrag_cent)
  values (p_beitragsart_id, p_gueltig_ab_jahr, p_betrag_cent)
  on conflict (beitragsart_id, gueltig_ab_jahr) do update set betrag_cent = excluded.betrag_cent;
end;
$$;

/**
 * Ersetzt die Staffel einer Beitragsart. p_staffel:
 * [{"monat_von": 7, "monat_bis": 9, "anteil_prozent": 50}, …]; leer oder
 * null löscht sie. Wirkt nur auf Forderungen, die danach entstehen.
 */
create function public.beitragsstaffel_setzen(p_beitragsart_id uuid, p_staffel jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_zeile jsonb;
  v_feld  text;
  v_von   integer;
  v_bis   integer;
  v_anteil integer;
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.beitragsarten where id = p_beitragsart_id) then
    raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if p_staffel is not null and jsonb_typeof(p_staffel) not in ('array', 'null') then
    raise exception 'Die Staffel muss eine Liste sein.' using errcode = 'invalid_parameter_value';
  end if;

  delete from public.beitragsstaffeln where beitragsart_id = p_beitragsart_id;

  for v_zeile in select x from jsonb_array_elements(coalesce(nullif(p_staffel, 'null'::jsonb), '[]'::jsonb)) x loop
    if jsonb_typeof(v_zeile) <> 'object' then
      raise exception 'Jede Zeile der Staffel braucht monat_von, monat_bis und anteil_prozent.'
        using errcode = 'invalid_parameter_value';
    end if;
    for v_feld in select jsonb_object_keys(v_zeile) loop
      if v_feld not in ('monat_von', 'monat_bis', 'anteil_prozent') then
        raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
      end if;
    end loop;
    v_von := private.json_ganzzahl(v_zeile -> 'monat_von', 'monat_von');
    v_bis := private.json_ganzzahl(v_zeile -> 'monat_bis', 'monat_bis');
    v_anteil := private.json_ganzzahl(v_zeile -> 'anteil_prozent', 'anteil_prozent');
    if v_von is null or v_bis is null or v_anteil is null then
      raise exception 'Jede Zeile der Staffel braucht monat_von, monat_bis und anteil_prozent.'
        using errcode = 'invalid_parameter_value';
    end if;
    if v_von not between 1 and 12 or v_bis not between 1 and 12 or v_von > v_bis then
      raise exception 'Die Monate liegen zwischen 1 und 12, von nicht nach bis.' using errcode = 'invalid_parameter_value';
    end if;
    if v_anteil not between 0 and 100 then
      raise exception 'Der Anteil liegt zwischen 0 und 100 Prozent.' using errcode = 'invalid_parameter_value';
    end if;

    begin
      insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent)
      values (p_beitragsart_id, v_von, v_bis, v_anteil);
    exception when exclusion_violation then
      raise exception 'Die Zeilen der Staffel überschneiden sich.' using errcode = 'invalid_parameter_value';
    end;
  end loop;
end;
$$;

/** Die Staffel einer Beitragsart als Liste, nach Monaten geordnet. */
create function private.staffel_von(p_beitragsart uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'monat_von', s.monat_von, 'monat_bis', s.monat_bis, 'anteil_prozent', s.anteil_prozent)
         order by s.monat_von), '[]'::jsonb)
  from public.beitragsstaffeln s
  where s.beitragsart_id = p_beitragsart;
$$;

/**
 * Alle Beitragsarten mit Preis des Jahres, nächstem Preis, Staffel und der
 * Zahl der gültigen Zuordnungen: im laufenden Jahr heute, sonst am 31.12.
 */
create function public.beitragsarten_uebersicht(p_jahr integer)
returns table (
  id uuid, code text, name text, beschreibung text, gemeinschaft public.gemeinschaftsart,
  alter_hoechstens integer, laufzeit_jahre integer, nachfolge_id uuid, nachfolge_name text,
  im_antrag boolean, aktiv boolean, reihenfolge integer,
  preis_cent integer, preis_ab_jahr integer, naechster_preis_cent integer, naechster_preis_ab_jahr integer,
  staffel jsonb, zuordnungen integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_jahr integer := coalesce(p_jahr, extract(year from private.heute())::integer);
  v_tag  date;
begin
  perform private.pruefe_volle_rechte();

  if v_jahr not between 1970 and 2200 then
    raise exception 'Das Jahr ist ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  v_tag := case when v_jahr = extract(year from private.heute())::integer then private.heute()
                else make_date(v_jahr, 12, 31) end;

  return query
    select a.id, a.code, a.name, a.beschreibung, a.gemeinschaft,
           a.alter_hoechstens, a.laufzeit_jahre, a.nachfolge_id, n.name,
           a.im_antrag, a.aktiv, a.reihenfolge,
           jetzt.betrag_cent, jetzt.gueltig_ab_jahr, spaeter.betrag_cent, spaeter.gueltig_ab_jahr,
           private.staffel_von(a.id),
           (select count(*)::integer from public.beitragszuordnungen z
             where z.beitragsart_id = a.id and z.gueltig_ab <= v_tag
               and (z.gueltig_bis is null or z.gueltig_bis >= v_tag))
    from public.beitragsarten a
    left join public.beitragsarten n on n.id = a.nachfolge_id
    left join lateral (
      select p.betrag_cent, p.gueltig_ab_jahr from public.beitragspreise p
      where p.beitragsart_id = a.id and p.gueltig_ab_jahr <= v_jahr
      order by p.gueltig_ab_jahr desc limit 1) jetzt on true
    left join lateral (
      select p.betrag_cent, p.gueltig_ab_jahr from public.beitragspreise p
      where p.beitragsart_id = a.id and p.gueltig_ab_jahr > v_jahr
      order by p.gueltig_ab_jahr limit 1) spaeter on true
    order by a.reihenfolge, a.name;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Zuordnung
-- ---------------------------------------------------------------------------

/**
 * Ist die Person für die Art zu alt, wenn diese ab p_ab gilt? Ja, wenn die
 * Art eine Altersgrenze hat und die Person sie am 31.12. vor dem Jahr von
 * p_ab schon überschritten hat; dieselbe Regel wie beim Wechsel mit dem
 * Alter (private.wechsel_faellig). Ohne Geburtsdatum nie.
 */
create function private.zu_alt_fuer(p_beitragsart uuid, p_geburtsdatum date, p_ab date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select a.alter_hoechstens is not null and p_geburtsdatum is not null
           and extract(year from age(make_date(extract(year from p_ab)::integer - 1, 12, 31), p_geburtsdatum))
               > a.alter_hoechstens
    from public.beitragsarten a where a.id = p_beitragsart), false);
$$;

/**
 * Ordnet einer Mitgliedschaft eine Beitragsart zu (Spezifikation 4.2). Der
 * gemeinsame Kern von beitragsart_zuordnen und beitragsgemeinschaft_bilden.
 *
 *   erste Zuordnung   ab dem Beginn der Mitgliedschaft, ohne ab
 *   Wechsel           ab einem 01.01. nach heute (Vorgabe der nächste); die
 *                     bisherige endet am Tag davor, eine geplante spätere
 *                     wird ersetzt
 *   Korrektur         gilt ab dem laufenden Jahr: Die heute gültige (vor
 *                     dem Beginn: die erste) Zuordnung bekommt die neue Art.
 *                     Beginnt sie in einem früheren Jahr, wird sie geteilt:
 *                     Sie behält ihre Art bis zum 31.12. des Vorjahres, die
 *                     neue gilt ab dem 01.01. Die Forderung des laufenden
 *                     Jahres wird storniert und entsteht im nächsten Lauf
 *                     neu; frühere Jahre bleiben.
 *
 * Die Altersgrenze der Art gilt ab dem Beginn der neuen Zuordnung
 * (private.zu_alt_fuer).
 *
 * p_gemeinschaft: aufgerufen aus beitragsgemeinschaft_bilden. Dann darf die
 * Art eine Paar-Art sein und die Mitgliedschaft in einer Gemeinschaft.
 */
create function private.zuordnung_setzen(
  p_mitgliedschaft uuid, p_beitragsart uuid, p_angaben jsonb, p_gemeinschaft boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute     date := private.heute();
  v_feld      text;
  v_ab        date;
  v_hinweis   text;
  v_korrektur boolean;
  v_m         public.mitgliedschaften;
  v_art       public.beitragsarten;
  v_z         public.beitragszuordnungen;
  v_f         uuid;
  v_id        uuid;
  v_geburt    date;
  v_jan       date := make_date(extract(year from private.heute())::integer, 1, 1);
begin
  if p_angaben is not null and jsonb_typeof(p_angaben) not in ('object', 'null') then
    raise exception 'Die Angaben sind ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(coalesce(nullif(p_angaben, 'null'::jsonb), '{}'::jsonb)) loop
    if v_feld not in ('ab', 'hinweis', 'korrektur') then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if jsonb_typeof(p_angaben -> 'korrektur') not in ('boolean', 'null') then
    raise exception 'Das Feld korrektur braucht ja oder nein.' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(p_angaben -> 'hinweis') not in ('string', 'null')
     or jsonb_typeof(p_angaben -> 'ab') not in ('string', 'null') then
    raise exception 'Hinweis und ab brauchen einen Text.' using errcode = 'invalid_parameter_value';
  end if;
  v_korrektur := coalesce((p_angaben ->> 'korrektur')::boolean, false);
  v_hinweis := nullif(btrim(coalesce(p_angaben ->> 'hinweis', '')), '');
  if char_length(v_hinweis) > 500 then
    raise exception 'Der Hinweis darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  begin
    v_ab := nullif(btrim(coalesce(p_angaben ->> 'ab', '')), '')::date;
  exception when invalid_datetime_format or datetime_field_overflow then
    raise exception 'Das Datum ab hat das falsche Format.' using errcode = 'invalid_parameter_value';
  end;

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.ende < v_heute then
    raise exception 'Die Mitgliedschaft ist beendet.' using errcode = 'check_violation';
  end if;

  select * into v_art from public.beitragsarten where id = p_beitragsart;
  if not found then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'no_data_found';
  end if;
  if not v_art.aktiv then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'check_violation';
  end if;
  select p.geburtsdatum into v_geburt from public.personen p where p.id = v_m.person_id;
  if not p_gemeinschaft then
    if v_art.gemeinschaft <> 'keine' then
      raise exception 'Diese Beitragsart gibt es nur für Paare. Bitte eine Beitragsgemeinschaft bilden.'
        using errcode = 'check_violation';
    end if;
    if v_m.beitragsgemeinschaft_id is not null then
      raise exception 'Die Mitgliedschaft ist in einer Beitragsgemeinschaft. Bitte zuerst die Gemeinschaft auflösen.'
        using errcode = 'check_violation';
    end if;
  end if;

  -- Korrektur: die heute gültige Zuordnung, vor dem Beginn die erste.
  if v_korrektur then
    if v_ab is not null then
      raise exception 'Eine Korrektur gilt ab dem Beginn der Zuordnung, ohne ab.' using errcode = 'invalid_parameter_value';
    end if;
    select * into v_z from public.beitragszuordnungen
     where id = private.zuordnung_am(v_m.id, greatest(v_heute, v_m.beginn)) for update;
    if not found then
      raise exception 'Es gibt keine gültige Zuordnung, die sich korrigieren lässt.' using errcode = 'check_violation';
    end if;
    if v_z.beitragsart_id = p_beitragsart then
      raise exception 'Die Mitgliedschaft hat diese Beitragsart schon.' using errcode = 'check_violation';
    end if;
    if private.zu_alt_fuer(p_beitragsart, v_geburt, greatest(v_jan, v_z.gueltig_ab)) then
      raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
    end if;

    for v_f in
      select f.id from public.forderungen f
      where f.beitragszuordnung_id = v_z.id
        and f.art = 'beitrag'
        and f.zeitraum = extract(year from v_heute)::integer::text
        and f.storniert_am is null
    loop
      perform private.forderung_stornieren(v_f, 'Korrektur der Beitragsart');
    end loop;

    -- Beginnt die Zuordnung in einem früheren Jahr: teilen. Die früheren
    -- Jahre behalten ihre Art und ihre Forderungen.
    if v_z.gueltig_ab < v_jan then
      update public.beitragszuordnungen set gueltig_bis = v_jan - 1 where id = v_z.id;
      insert into public.beitragszuordnungen
        (mitgliedschaft_id, beitragsart_id, gueltig_ab, gueltig_bis, hinweis, angelegt_von)
      values (v_m.id, p_beitragsart, v_jan, v_z.gueltig_bis, coalesce(v_hinweis, v_z.hinweis),
              private.handelnde_person())
      returning id into v_id;
      return v_id;
    end if;

    update public.beitragszuordnungen set
      beitragsart_id      = p_beitragsart,
      berechnet_bis       = null,
      wechsel_gemeldet_am = null,
      hinweis             = coalesce(v_hinweis, hinweis)
    where id = v_z.id;
    return v_z.id;
  end if;

  -- Erste Zuordnung: ab dem Beginn.
  if not exists (select 1 from public.beitragszuordnungen z where z.mitgliedschaft_id = v_m.id) then
    if v_ab is not null then
      raise exception 'Die erste Beitragsart gilt ab dem Beginn der Mitgliedschaft, ohne ab.'
        using errcode = 'invalid_parameter_value';
    end if;
    if private.zu_alt_fuer(p_beitragsart, v_geburt, v_m.beginn) then
      raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
    end if;
    insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis, angelegt_von)
    values (v_m.id, p_beitragsart, v_m.beginn, v_hinweis, private.handelnde_person())
    returning id into v_id;
    return v_id;
  end if;

  -- Wechsel zum 01.01.
  v_ab := coalesce(v_ab, make_date(extract(year from v_heute)::integer + 1, 1, 1));
  if extract(month from v_ab) <> 1 or extract(day from v_ab) <> 1 or v_ab <= v_heute then
    raise exception 'Ein Wechsel gilt ab einem 01.01. nach heute.' using errcode = 'invalid_parameter_value';
  end if;
  if v_m.ende is not null and v_ab > v_m.ende then
    raise exception 'Die Mitgliedschaft endet vorher.' using errcode = 'check_violation';
  end if;
  if private.zu_alt_fuer(p_beitragsart, v_geburt, v_ab) then
    raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
  end if;

  select * into v_z from public.beitragszuordnungen
   where id = private.zuordnung_am(v_m.id, v_ab - 1) for update;
  if not found then
    raise exception 'Vor dem Beginn der Mitgliedschaft bitte korrigieren statt wechseln.' using errcode = 'check_violation';
  end if;

  -- Eine geplante spätere Zuordnung wird ersetzt.
  delete from public.beitragszuordnungen z where z.mitgliedschaft_id = v_m.id and z.gueltig_ab >= v_ab;

  -- Dieselbe Art wie bisher: Der Plan ist aufgehoben, die bisherige gilt
  -- wieder bis auf Weiteres.
  if v_z.beitragsart_id = p_beitragsart then
    update public.beitragszuordnungen set gueltig_bis = null, hinweis = coalesce(v_hinweis, hinweis)
     where id = v_z.id;
    return v_z.id;
  end if;

  update public.beitragszuordnungen set gueltig_bis = v_ab - 1 where id = v_z.id;

  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis, angelegt_von)
  values (v_m.id, p_beitragsart, v_ab, v_hinweis, private.handelnde_person())
  returning id into v_id;
  return v_id;
end;
$$;

/** Ordnet einer Mitgliedschaft eine Beitragsart ohne Gemeinschaft zu (Spezifikation 4.2). */
create function public.beitragsart_zuordnen(p_mitgliedschaft_id uuid, p_beitragsart_id uuid, p_angaben jsonb default '{}'::jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return private.zuordnung_setzen(p_mitgliedschaft_id, p_beitragsart_id, p_angaben, false);
end;
$$;

/** Ändert den Hinweis einer Zuordnung. */
create function public.beitragszuordnung_aendern(p_id uuid, p_hinweis text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hinweis text := nullif(btrim(coalesce(p_hinweis, '')), '');
begin
  perform private.pruefe_volle_rechte();

  if char_length(v_hinweis) > 500 then
    raise exception 'Der Hinweis darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  update public.beitragszuordnungen set hinweis = v_hinweis where id = p_id;
  if not found then
    raise exception 'Diese Zuordnung gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/**
 * Entfernt eine Zuordnung, die erst in der Zukunft beginnt. Die vorige gilt
 * wieder bis auf Weiteres.
 */
create function public.beitragszuordnung_entfernen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_z      public.beitragszuordnungen;
  v_m      public.mitgliedschaften;
  v_vorige public.beitragszuordnungen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_z from public.beitragszuordnungen where id = p_id for update;
  if not found then
    raise exception 'Diese Zuordnung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_z.gueltig_ab <= private.heute() then
    raise exception 'Nur eine Zuordnung, die erst in der Zukunft beginnt, lässt sich entfernen.'
      using errcode = 'check_violation';
  end if;

  select * into v_m from public.mitgliedschaften where id = v_z.mitgliedschaft_id;
  select * into v_vorige from public.beitragszuordnungen
   where id = private.zuordnung_am(v_z.mitgliedschaft_id, v_z.gueltig_ab - 1) for update;

  if v_m.beitragsgemeinschaft_id is not null then
    raise exception 'Die Mitgliedschaft ist in einer Beitragsgemeinschaft. Bitte zuerst die Gemeinschaft auflösen.'
      using errcode = 'check_violation';
  end if;
  if v_vorige.id is not null and exists (
       select 1 from public.beitragsarten a where a.id = v_vorige.beitragsart_id and a.gemeinschaft <> 'keine') then
    raise exception 'Die vorige Beitragsart gibt es nur in einer Gemeinschaft. Bitte stattdessen eine andere Art zuordnen.'
      using errcode = 'check_violation';
  end if;

  delete from public.beitragszuordnungen where id = v_z.id;

  if v_vorige.id is not null and v_vorige.gueltig_bis = v_z.gueltig_ab - 1
     and not exists (select 1 from public.beitragszuordnungen z
                      where z.mitgliedschaft_id = v_z.mitgliedschaft_id and z.gueltig_ab > v_z.gueltig_ab) then
    update public.beitragszuordnungen set gueltig_bis = null where id = v_vorige.id;
  end if;
end;
$$;

/**
 * Alle Zuordnungen einer Mitgliedschaft mit Art, Zeitraum, Hinweis, Preis und
 * Betrag des Jahres. Das Jahr ist das laufende, für eine Zuordnung außerhalb
 * davon ihr erstes beziehungsweise letztes.
 */
create function public.beitragszuordnungen(p_mitgliedschaft_id uuid)
returns table (
  id uuid, beitragsart_id uuid, beitragsart_name text, gemeinschaft public.gemeinschaftsart,
  gueltig_ab date, gueltig_bis date, hinweis text, berechnet_bis date,
  jahr integer, preis_cent integer, betrag_cent integer, anteil_prozent integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.mitgliedschaften m where m.id = p_mitgliedschaft_id) then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return query
    select z.id, z.beitragsart_id, a.name, a.gemeinschaft, z.gueltig_ab, z.gueltig_bis, z.hinweis, z.berechnet_bis,
           extract(year from t.tag)::integer,
           private.beitragspreis(z.beitragsart_id, extract(year from t.tag)::integer),
           b.betrag_cent, b.anteil_prozent
    from public.beitragszuordnungen z
    join public.beitragsarten a on a.id = z.beitragsart_id
    cross join lateral (
      select least(greatest(private.heute(), z.gueltig_ab), coalesce(z.gueltig_bis, 'infinity'::date)) as tag) t
    cross join lateral private.beitrag_berechnen(z.id, t.tag) b
    where z.mitgliedschaft_id = p_mitgliedschaft_id
    order by z.gueltig_ab;
end;
$$;

/**
 * Der Beitrag der betroffenen Person: laufende Beitragsart, Betrag des
 * Jahres, die nächste Zuordnung, falls eine geplant ist, und der Partner der
 * Beitragsgemeinschaft (nur der Name). Auch für den Zahler (Kopf
 * x-tcm-person, private.abrechnung_fuer).
 */
create function public.mein_beitrag()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.abrechnung_fuer();
  v_heute  date := private.heute();
  v_m      public.mitgliedschaften;
  v_tag    date;
  v_z      public.beitragszuordnungen;
  v_betrag integer;
  v_anteil integer;
  v_naechste public.beitragszuordnungen;
  v_partner uuid;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  -- Die laufende Mitgliedschaft, sonst die nächste künftige.
  select * into v_m from public.mitgliedschaften m
   where m.person_id = v_person and (m.ende is null or m.ende >= v_heute)
   order by m.beginn
   limit 1;

  if not found then
    return jsonb_build_object('person_id', v_person, 'mitgliedschaft_id', null, 'beitragsart', null,
                              'naechste', null, 'partner', null);
  end if;

  v_tag := greatest(v_heute, v_m.beginn);
  select * into v_z from public.beitragszuordnungen where id = private.zuordnung_am(v_m.id, v_tag);
  if v_z.id is not null then
    select b.betrag_cent, b.anteil_prozent into v_betrag, v_anteil from private.beitrag_berechnen(v_z.id, v_tag) b;
  end if;

  select * into v_naechste from public.beitragszuordnungen z
   where z.mitgliedschaft_id = v_m.id and z.gueltig_ab > v_tag
   order by z.gueltig_ab limit 1;

  if v_m.beitragsgemeinschaft_id is not null then
    select m.person_id into v_partner from public.mitgliedschaften m
     where m.beitragsgemeinschaft_id = v_m.beitragsgemeinschaft_id and m.id <> v_m.id
     limit 1;
  end if;

  return jsonb_build_object(
    'person_id', v_person,
    'mitgliedschaft_id', v_m.id,
    'beitragsart', case when v_z.id is not null then jsonb_build_object(
        'id', v_z.beitragsart_id,
        'name', (select a.name from public.beitragsarten a where a.id = v_z.beitragsart_id),
        'gueltig_ab', v_z.gueltig_ab,
        'gueltig_bis', v_z.gueltig_bis,
        'jahr', extract(year from v_tag)::integer,
        'betrag_cent', v_betrag,
        'anteil_prozent', v_anteil) end,
    'naechste', case when v_naechste.id is not null then jsonb_build_object(
        'id', v_naechste.beitragsart_id,
        'name', (select a.name from public.beitragsarten a where a.id = v_naechste.beitragsart_id),
        'ab', v_naechste.gueltig_ab,
        'betrag_cent', (select b.betrag_cent from private.beitrag_berechnen(v_naechste.id, v_naechste.gueltig_ab) b)) end,
    'partner', case when v_partner is not null then jsonb_build_object('name', private.person_name(v_partner)) end);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Im Antrag
-- ---------------------------------------------------------------------------

/**
 * Die Beitragsarten für das Antragsformular: aktiv und im Antrag wählbar, mit
 * dem Preis des laufenden Jahres und der Staffel. Auch unangemeldet.
 */
create function public.antrag_optionen()
returns table (
  id uuid, name text, beschreibung text, gemeinschaft public.gemeinschaftsart,
  alter_hoechstens integer, preis_cent integer, staffel jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select a.id, a.name, a.beschreibung, a.gemeinschaft, a.alter_hoechstens,
         private.beitragspreis(a.id, extract(year from private.heute())::integer),
         private.staffel_von(a.id)
  from public.beitragsarten a
  where a.aktiv and a.im_antrag
  order by a.reihenfolge, a.name;
$$;

/**
 * Regeln 4, 6 (Format) und 7 für eine neue Person des Antrags (Paket 2), dazu
 * in Paket 3: Die gewünschte Beitragsart ist aktiv und im Antrag wählbar
 * (Spezifikation Paket 3, 4.3). antrag_beginnen und antrag_aus_konto prüfen
 * jede neue Person hier; deshalb wird diese Funktion ersetzt und nicht die
 * beiden RPCs. Sonst unverändert aus 20270101000600_antrag.sql.
 */
create or replace function private.antragsperson_pruefen(p_p jsonb, p_praefix text)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_geburt date;
  v_geschlecht public.geschlecht;
  v_anrede public.anrede;
begin
  if p_p ->> 'vorname' is null or p_p ->> 'nachname' is null then
    perform private.antrag_fehler(p_praefix, 'Bitte Vor- und Nachnamen angeben.');
  end if;
  if char_length(p_p ->> 'vorname') > 100 or char_length(p_p ->> 'nachname') > 100 then
    perform private.antrag_fehler(p_praefix, 'Vor- und Nachname dürfen höchstens 100 Zeichen lang sein.');
  end if;

  if p_p ->> 'geburtsdatum' is null then
    perform private.antrag_fehler(p_praefix, 'Bitte das Geburtsdatum angeben.');
  end if;
  begin
    v_geburt := (p_p ->> 'geburtsdatum')::date;
  exception when invalid_datetime_format or datetime_field_overflow then
    perform private.antrag_fehler(p_praefix, 'Bitte ein gültiges Geburtsdatum angeben.');
  end;
  if v_geburt > private.heute() then
    perform private.antrag_fehler(p_praefix, 'Das Geburtsdatum liegt in der Zukunft.');
  end if;
  if v_geburt < (private.heute() - interval '120 years')::date then
    perform private.antrag_fehler(p_praefix, 'Bitte ein gültiges Geburtsdatum angeben.');
  end if;

  begin
    v_geschlecht := (p_p ->> 'geschlecht')::public.geschlecht;
    v_anrede := (p_p ->> 'anrede')::public.anrede;
  exception when invalid_text_representation then
    perform private.antrag_fehler(p_praefix, 'Geschlecht oder Anrede haben einen unbekannten Wert.');
  end;
  if v_geschlecht is null then
    perform private.antrag_fehler(p_praefix, 'Bitte noch angeben: Geschlecht.');
  end if;

  if char_length(p_p ->> 'titel') > 100 then
    perform private.antrag_fehler(p_praefix, 'Der Titel darf höchstens 100 Zeichen lang sein.');
  end if;
  if char_length(p_p ->> 'telefon') > 50 or char_length(p_p ->> 'mobil') > 50 then
    perform private.antrag_fehler(p_praefix, 'Telefon und Mobil dürfen höchstens 50 Zeichen lang sein.');
  end if;
  if char_length(p_p ->> 'strasse') > 200 or char_length(p_p ->> 'plz') > 20
     or char_length(p_p ->> 'ort') > 200 or char_length(p_p ->> 'land') > 100 then
    perform private.antrag_fehler(p_praefix, 'Die Adresse ist zu lang.');
  end if;

  if p_p ->> 'email' is not null
     and (p_p ->> 'email' !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
          or char_length(p_p ->> 'email') > 254) then
    perform private.antrag_fehler(p_praefix, 'Bitte eine gültige E-Mail-Adresse angeben.');
  end if;

  if (p_p ->> 'gewuenschte_beitragsart_id') is not null then
    begin
      perform (p_p ->> 'gewuenschte_beitragsart_id')::uuid;
    exception when invalid_text_representation then
      perform private.antrag_fehler(p_praefix, 'Die gewünschte Beitragsart ist ungültig.');
    end;
    -- Paket 3: nur eine aktive Art, die im Antrag wählbar ist.
    if not exists (select 1 from public.beitragsarten a
                    where a.id = (p_p ->> 'gewuenschte_beitragsart_id')::uuid
                      and a.aktiv and a.im_antrag) then
      perform private.antrag_fehler(p_praefix, 'Diese Beitragsart lässt sich im Antrag nicht wählen.');
    end if;
    -- Altersgrenze, gemessen an einem Beginn im laufenden Jahr.
    if private.zu_alt_fuer((p_p ->> 'gewuenschte_beitragsart_id')::uuid, v_geburt, private.heute()) then
      perform private.antrag_fehler(p_praefix, 'Für diese Beitragsart ist die Person zu alt.');
    end if;
  end if;

  return p_p || jsonb_build_object('anrede', coalesce(v_anrede, private.anrede_aus_geschlecht(v_geschlecht)));
end;
$$;

/**
 * Nimmt eine Person des Antrags an (Paket 2, Spezifikation 4.4). Paket 3
 * ergänzt p_angaben.beitragsart_id (Vorgabe: die gewünschte Art; null: keine)
 * und legt mit der Mitgliedschaft die erste Zuordnung an, außer bei einer
 * Paar-Art (Spezifikation Paket 3, 4.3). Sonst unverändert aus
 * 20270101000600_antrag.sql.
 *
 * p_angaben: nummer (sonst die nächste freie), beginn (sonst heute),
 * person_id (eine bestehende Person verwenden, etwa bei einer Dublette),
 * beitragsart_id.
 *
 * einladen: wer jetzt einen Zugang braucht und keinen hat. Den Zugang legt
 * die Edge Function an; die Datenbank lädt niemanden ein.
 */
create or replace function public.antragsperson_annehmen(p_id uuid, p_angaben jsonb default '{}'::jsonb)
returns table (person_id uuid, mitgliedschaft_id uuid, nummer text, einladen uuid[])
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_ich      uuid;
  v_zeile    public.antragspersonen;
  v_steller  public.antragspersonen;
  v_a        public.mitgliedsantraege;
  v_feld     text;
  v_angabe_person uuid;
  v_nummer   text;
  v_beginn   date;
  v_steller_id uuid;
  v_person   uuid;
  v_p        public.personen;
  v_bestand  boolean := false;
  v_mitgl    uuid;
  v_minder   boolean;
  v_vertretung public.vertretungen;
  v_einladen uuid[] := '{}';
  v_art      uuid;
  v_art_zeile public.beitragsarten;
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  -- Angaben prüfen.
  if p_angaben is not null and jsonb_typeof(p_angaben) <> 'object' then
    raise exception 'Die Angaben sind ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(coalesce(p_angaben, '{}'::jsonb)) loop
    if not (v_feld = any (array['nummer', 'beginn', 'person_id', 'beitragsart_id'])) then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  begin
    v_beginn := coalesce(nullif(btrim(p_angaben ->> 'beginn'), '')::date, private.heute());
  exception when invalid_datetime_format or datetime_field_overflow then
    raise exception 'Der Beginn hat das falsche Format.' using errcode = 'invalid_parameter_value';
  end;
  begin
    v_angabe_person := nullif(btrim(p_angaben ->> 'person_id'), '')::uuid;
  exception when invalid_text_representation then
    raise exception 'Die Person hat das falsche Format.' using errcode = 'invalid_parameter_value';
  end;
  if v_angabe_person is not null
     and not exists (select 1 from public.personen x where x.id = v_angabe_person) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select * into v_zeile from public.antragspersonen where id = p_id;
  if not found then
    raise exception 'Diesen Antrag gibt es nicht.' using errcode = 'no_data_found';
  end if;

  -- Paket 3: die Beitragsart. Vorgabe ist die gewünschte; null heißt
  -- ausdrücklich keine. Eine Paar-Art ordnet erst die Gemeinschaft zu.
  if p_angaben ? 'beitragsart_id' then
    if jsonb_typeof(p_angaben -> 'beitragsart_id') not in ('string', 'null') then
      raise exception 'Die Beitragsart hat das falsche Format.' using errcode = 'invalid_parameter_value';
    end if;
    begin
      v_art := nullif(btrim(p_angaben ->> 'beitragsart_id'), '')::uuid;
    exception when invalid_text_representation then
      raise exception 'Die Beitragsart hat das falsche Format.' using errcode = 'invalid_parameter_value';
    end;
  else
    v_art := v_zeile.gewuenschte_beitragsart_id;
  end if;
  if v_art is not null then
    select * into v_art_zeile from public.beitragsarten where id = v_art;
    if not found or not v_art_zeile.aktiv then
      raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'check_violation';
    end if;
  end if;

  v_a := private.antrag_fuer_entscheidung(v_zeile.antrag_id);

  select * into v_zeile from public.antragspersonen where id = p_id for update;
  if not v_zeile.wird_mitglied then
    raise exception 'Diese Person wird nicht Mitglied und wird nicht entschieden.' using errcode = 'check_violation';
  end if;
  if v_zeile.stand <> 'neu' then
    raise exception 'Dieser Antrag wurde bereits bearbeitet.' using errcode = 'check_violation';
  end if;
  if v_angabe_person is not null and v_zeile.person_id is not null
     and v_zeile.person_id <> v_angabe_person then
    raise exception 'Diese Zeile gehört schon zu einer anderen Person.' using errcode = 'check_violation';
  end if;

  -- 1. Antragsteller als Person sicherstellen.
  select * into v_steller from public.antragspersonen
   where antrag_id = v_a.id and ist_antragsteller for update;

  v_steller_id := v_a.antragsteller_id;
  if v_steller_id is null then
    if v_steller.id = v_zeile.id and v_angabe_person is not null then
      v_steller_id := v_angabe_person;
    else
      select x.id into v_steller_id from public.personen x
       where x.email = v_a.email and x.geloescht_am is null;
    end if;

    if v_steller_id is not null then
      if exists (select 1 from public.personen x where x.id = v_steller_id and x.geloescht_am is not null) then
        raise exception 'Ein gelöschtes Konto lässt sich nicht aufnehmen.' using errcode = 'check_violation';
      end if;
      -- Ein gesperrter Antragsteller würde sonst Vertreter und Zahler.
      if exists (select 1 from public.personen x where x.id = v_steller_id and x.gesperrt_am is not null) then
        raise exception 'Wer den Antrag stellt, ist gesperrt. Bitte zuerst die Sperre aufheben.'
          using errcode = 'check_violation';
      end if;
      if v_steller.id = v_zeile.id then
        v_bestand := true;
      end if;
    else
      v_steller_id := private.person_aus_antrag(v_steller);
    end if;

    update public.mitgliedsantraege set antragsteller_id = v_steller_id where id = v_a.id;
  end if;

  -- Wer den Antrag stellt, wird bei Kindern Vertreter und Zahler.
  if private.ist_minderjaehrig(v_steller_id) then
    raise exception 'Wer den Antrag stellt, ist minderjährig und kann niemanden vertreten.'
      using errcode = 'check_violation';
  end if;

  -- Die Zeile des Antragstellers: verknüpfen, und ohne eigene
  -- Mitgliedschaft mit der ersten Annahme angenommen (2.6).
  update public.antragspersonen ap
     set person_id       = v_steller_id,
         stand           = case when ap.wird_mitglied then ap.stand else 'angenommen' end,
         entschieden_am  = case when ap.wird_mitglied then ap.entschieden_am else now() end,
         entschieden_von = case when ap.wird_mitglied then ap.entschieden_von else v_ich end
   where ap.id = v_steller.id
     and (ap.person_id is null or (not ap.wird_mitglied and ap.stand = 'neu'));

  if v_steller.id = v_zeile.id then
    v_zeile.person_id := v_steller_id;
  end if;

  -- 2. Person der Zeile.
  if v_zeile.person_id is not null then
    v_person := v_zeile.person_id;
    v_bestand := true;
  elsif v_angabe_person is not null then
    v_person := v_angabe_person;
    v_bestand := true;
  else
    v_person := private.person_aus_antrag(v_zeile);
  end if;

  select * into v_p from public.personen where id = v_person for update;
  if v_p.geloescht_am is not null then
    raise exception 'Ein gelöschtes Konto lässt sich nicht aufnehmen.' using errcode = 'check_violation';
  end if;
  if v_p.gesperrt_am is not null then
    raise exception 'Diese Person ist gesperrt. Bitte zuerst die Sperre aufheben.' using errcode = 'check_violation';
  end if;

  -- 3. Mitgliedschaft.
  if private.hat_mitgliedschaft_ab_heute(v_person) then
    raise exception 'Diese Person hat bereits eine laufende Mitgliedschaft.' using errcode = 'check_violation';
  end if;

  v_nummer := coalesce(nullif(btrim(p_angaben ->> 'nummer'), ''), private.naechste_mitgliedsnummer());

  begin
    insert into public.mitgliedschaften (person_id, nummer, beginn)
    values (v_person, v_nummer, v_beginn)
    returning id into v_mitgl;
  exception
    when unique_violation then
      raise exception 'Diese Mitgliedsnummer ist schon vergeben.' using errcode = 'unique_violation';
    when exclusion_violation then
      raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
        using errcode = 'check_violation';
    when check_violation then
      raise exception 'Die Mitgliedsnummer ist zu lang.' using errcode = 'invalid_parameter_value';
  end;

  -- 4. Minderjährig am Tag der Annahme: Vertretung und Zahler, auch wenn
  -- die Person am Beginn schon 18 ist (Entscheidung Lucas zu PR #216,
  -- Frage 6). Die Vertretung endet regulär mit dem 18. Geburtstag.
  v_minder := v_p.geburtsdatum is not null and not private.volljaehrig_am(v_p.geburtsdatum);
  if v_minder and v_person <> v_steller_id then
    select * into v_vertretung from public.vertretungen v
     where v.vertretene_id = v_person and v.beendet_am is null and private.heute() < v.gueltig_bis;

    if found and v_vertretung.vertreter_id <> v_steller_id then
      raise exception 'Diese Person wird bereits von jemand anderem vertreten.' using errcode = 'check_violation';
    end if;

    if not found and private.heute() < (v_p.geburtsdatum + interval '18 years')::date then
      -- Eine abgelaufene, nicht beendete Vertretung schließt der Index aus.
      update public.vertretungen v set beendet_am = now(), beendet_von = v_ich
       where v.vertretene_id = v_person and v.beendet_am is null;
      insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis, angelegt_von)
      values (v_steller_id, v_person, (v_p.geburtsdatum + interval '18 years')::date, v_ich);
    end if;

    update public.mitgliedschaften m set zahler_id = v_steller_id where m.id = v_mitgl;
  end if;

  -- Paket 3: erste Zuordnung ab dem Beginn. Bei einer Paar-Art keine; die
  -- Verwaltung bildet danach die Gemeinschaft. Ohne Art erscheint die
  -- Mitgliedschaft in der Vorschau unter "ohne Beitragsart".
  if v_art is not null and private.zu_alt_fuer(v_art, v_p.geburtsdatum, v_beginn) then
    raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
  end if;
  if v_art is not null and v_art_zeile.gemeinschaft = 'keine' then
    insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, angelegt_von)
    values (v_mitgl, v_art, v_beginn, v_ich);
  end if;

  -- 5. Bestehende Person: Onboarding neu öffnen, wenn etwas fehlt.
  if v_bestand and v_p.onboarding_abgeschlossen_am is not null
     and exists (select 1 from private.onboarding_schritte(v_person) s where s.pflicht and not s.erledigt) then
    update public.personen x set onboarding_abgeschlossen_am = null where x.id = v_person;
  end if;

  -- 6. Zeile entscheiden.
  update public.antragspersonen ap set
    stand             = 'angenommen',
    entschieden_am    = now(),
    entschieden_von   = v_ich,
    person_id         = v_person,
    mitgliedschaft_id = v_mitgl
  where ap.id = v_zeile.id;

  -- 7. Wer einen Zugang braucht: der Antragsteller und jede erwachsene
  -- Person, nie Kinder.
  if exists (select 1 from public.personen x
              where x.id = v_steller_id and x.auth_user_id is null and x.geloescht_am is null) then
    v_einladen := v_einladen || v_steller_id;
  end if;
  if v_person <> v_steller_id and private.volljaehrig_am(v_p.geburtsdatum)
     and v_p.auth_user_id is null then
    v_einladen := v_einladen || v_person;
  end if;

  -- 8. Nachricht an den Antragsteller, wenn er schon einen Zugang hat.
  if exists (select 1 from public.personen x where x.id = v_steller_id and x.auth_user_id is not null) then
    perform private.benachrichtigen(
      v_steller_id, v_person, 'antrag_angenommen', 'Antrag angenommen',
      format('Der Mitgliedsantrag für %s ist angenommen. Willkommen im Verein!', private.person_name(v_person)));
  end if;

  return query select v_person, v_mitgl, v_nummer, v_einladen;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sichtbarkeit
-- ---------------------------------------------------------------------------

-- beitragsarten, beitragspreise, beitragsstaffeln: jede angemeldete Person
-- die aktiven, volle Rechte alle.
grant select on public.beitragsarten to authenticated;
create policy beitragsarten_lesen on public.beitragsarten
  for select to authenticated
  using (aktiv or (select private.hat_volle_rechte()));

grant select on public.beitragspreise to authenticated;
create policy beitragspreise_lesen on public.beitragspreise
  for select to authenticated
  using ((select private.hat_volle_rechte())
         or exists (select 1 from public.beitragsarten a where a.id = beitragsart_id and a.aktiv));

grant select on public.beitragsstaffeln to authenticated;
create policy beitragsstaffeln_lesen on public.beitragsstaffeln
  for select to authenticated
  using ((select private.hat_volle_rechte())
         or exists (select 1 from public.beitragsarten a where a.id = beitragsart_id and a.aktiv));

-- beitragszuordnungen: wer für die Person handeln darf, ihr Zahler, volle Rechte.
-- Ohne hinweis: Er ist ein interner Vermerk (Entscheidung von Lucas zu
-- Frage 8). Die Verwaltung liest ihn über beitragszuordnungen().
grant select (id, mitgliedschaft_id, beitragsart_id, gueltig_ab, gueltig_bis, berechnet_bis,
              wechsel_gemeldet_am, angelegt_von, angelegt_am, geaendert_am)
  on public.beitragszuordnungen to authenticated;
create policy beitragszuordnungen_lesen on public.beitragszuordnungen
  for select to authenticated
  using ((select private.hat_volle_rechte()) or private.sieht_abrechnung_der_mitgliedschaft(mitgliedschaft_id));

-- beitragsgemeinschaften: volle Rechte. Die Mitglieder lesen ihren Partner
-- über mein_beitrag.
grant select on public.beitragsgemeinschaften to authenticated;
create policy beitragsgemeinschaften_lesen on public.beitragsgemeinschaften
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- forderungen: wer die Abrechnung der Person sieht, und volle Rechte.
grant select on public.forderungen to authenticated;
create policy forderungen_lesen on public.forderungen
  for select to authenticated
  using ((select private.hat_volle_rechte()) or private.sieht_abrechnung_von(person_id));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.beitragsart_speichern(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.beitragsart_aktiv_setzen(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.beitragspreis_setzen(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.beitragsstaffel_setzen(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.beitragsarten_uebersicht(integer) from public, anon, authenticated;
revoke execute on function public.beitragsart_zuordnen(uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.beitragszuordnung_aendern(uuid, text) from public, anon, authenticated;
revoke execute on function public.beitragszuordnung_entfernen(uuid) from public, anon, authenticated;
revoke execute on function public.beitragszuordnungen(uuid) from public, anon, authenticated;
revoke execute on function public.mein_beitrag() from public, anon, authenticated;
revoke execute on function public.antrag_optionen() from public, anon, authenticated;

-- Was Policies aufrufen: aus Paket 1, dazu sieht_abrechnung_von (forderungen)
-- und sieht_abrechnung_der_mitgliedschaft (beitragszuordnungen).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;
grant execute on function private.sieht_abrechnung_von(uuid) to authenticated;
grant execute on function private.sieht_abrechnung_der_mitgliedschaft(uuid) to authenticated;

grant execute on function public.beitragsart_speichern(uuid, jsonb) to authenticated;
grant execute on function public.beitragsart_aktiv_setzen(uuid, boolean) to authenticated;
grant execute on function public.beitragspreis_setzen(uuid, integer, integer) to authenticated;
grant execute on function public.beitragsstaffel_setzen(uuid, jsonb) to authenticated;
grant execute on function public.beitragsarten_uebersicht(integer) to authenticated;
grant execute on function public.beitragsart_zuordnen(uuid, uuid, jsonb) to authenticated;
grant execute on function public.beitragszuordnung_aendern(uuid, text) to authenticated;
grant execute on function public.beitragszuordnung_entfernen(uuid) to authenticated;
grant execute on function public.beitragszuordnungen(uuid) to authenticated;
grant execute on function public.mein_beitrag() to authenticated;
grant execute on function public.antrag_optionen() to anon, authenticated;
