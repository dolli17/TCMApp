-- ===========================================================================
-- Umbau Paket 4: Einzug, Lastschriften, Rückgaben
--
-- Spezifikation: docs/umbau/04-geld.md, Abschnitte 2.4 bis 2.8 (Bucket), 3,
-- 4.4 (laufende Lastschriften), 6 und 7.3.
--
--   Tabellen    einzuege (bisher debit_batches), lastschriften (neu),
--               lastschrift_posten (bisher debit_items), rueckgaben (neu)
--   Bucket      sepa: privat, Lesen und Anlegen nur mit vollen Rechten
--   Stand       private.forderung_stand, letzte Fassung mit allen Ständen
--   Tage        ist_bankarbeitstag, naechster_bankarbeitstag,
--               bankarbeitstage_nach, einzugstag_im_monat
--   Einzug      private.einzug_anlegen, naechster_einzugstag,
--               einzug_vorschau, einzug_vorbereiten, lastschrift_verwerfen,
--               einzug_datei_daten, einzug_datei_vermerken,
--               einzug_datei_verwerfen, einzug_eingereicht, einzug_abbrechen,
--               einzug_abgelehnt
--   Stände      private.lastschrift_schalten, die einzige Stelle, die den
--               Stand einer Lastschrift ändert
--   Rückgabe    rueckgabe_erfassen, rueckgabe_aufloesen
--   Ersetzt     die Erweiterungsstellen private.mandat_ersetzt und
--               private.mandat_lastschriften_beenden aus
--               20270101001200_mandate.sql; dazu die Fremdschlüssel von
--               zahlungen auf lastschriften und rueckgaben
--
-- Die IBAN im Klartext liefert nur einzug_datei_daten, mit vollen Rechten.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 2.4 einzuege
-- ---------------------------------------------------------------------------
create table public.einzuege (
  id               uuid primary key default gen_random_uuid(),
  einzugstag       date not null,
  bezeichnung      text not null,
  automatisch      boolean not null default false,
  stand            public.einzugsstand not null default 'entwurf',
  arten            public.forderungsart[] not null default '{}',
  datei_pfad       text,
  glaeubiger_id    text,
  pain_version     text,
  summe_cent       integer not null default 0,
  anzahl           integer not null default 0,
  eingereicht_am   date,
  abgeschlossen_am timestamptz,
  abgebrochen_am   timestamptz,
  abbruch_grund    text,
  angelegt_am      timestamptz not null default now(),
  angelegt_von     uuid references public.personen (id) on delete set null,
  constraint einzuege_bezeichnung_laenge check (btrim(bezeichnung) <> '' and char_length(bezeichnung) <= 200),
  constraint einzuege_pfad_laenge check (char_length(datei_pfad) <= 300),
  constraint einzuege_abbruch_grund_laenge check (char_length(abbruch_grund) <= 500),
  constraint einzuege_summe_nicht_negativ check (summe_cent >= 0 and anzahl >= 0),
  constraint einzuege_datei_bei_stand check ((datei_pfad is not null) = (stand in ('datei_erzeugt', 'eingereicht', 'abgeschlossen'))
                                             or stand = 'abgebrochen')
);

comment on table public.einzuege is
  'Ein Einzug mit Abbuchungstag. Wird nie gelöscht; abgebrochen bleibt er stehen.';
comment on column public.einzuege.arten is 'Leer heißt alle Arten.';
comment on column public.einzuege.summe_cent is 'Summe der Lastschriften, die nicht verworfen sind.';

-- Je Monat höchstens ein automatischer Einzug, der nicht abgebrochen ist.
create unique index einzuege_ein_automatischer_je_monat
  on public.einzuege ((date_trunc('month', einzugstag::timestamp)))
  where automatisch and stand <> 'abgebrochen';
create index einzuege_tag_idx on public.einzuege (einzugstag desc);
create index einzuege_angelegt_von_idx on public.einzuege (angelegt_von);

/** Nie löschen; der Stand folgt den Schritten aus 6.3. */
create function private.einzug_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    raise exception 'Ein Einzug wird nie gelöscht.' using errcode = 'check_violation';
  end if;
  if new.id <> old.id or new.automatisch <> old.automatisch or new.angelegt_am <> old.angelegt_am then
    raise exception 'Dieser Teil eines Einzugs wird nicht geändert.' using errcode = 'check_violation';
  end if;
  if new.stand <> old.stand and not (
       (old.stand = 'entwurf' and new.stand in ('datei_erzeugt', 'abgebrochen'))
    or (old.stand = 'datei_erzeugt' and new.stand in ('entwurf', 'eingereicht', 'abgebrochen'))
    or (old.stand = 'eingereicht' and new.stand in ('abgeschlossen', 'abgebrochen'))) then
    raise exception 'Ein Einzug im Stand % lässt sich nicht auf % setzen.', old.stand, new.stand
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger einzuege_schuetzen
  before update or delete on public.einzuege
  for each row execute function private.einzug_schuetzen();

create trigger einzuege_nicht_leeren
  before truncate on public.einzuege
  for each statement execute function private.nicht_leeren();

create trigger einzuege_protokollieren
  after insert or update or delete on public.einzuege
  for each row execute function private.protokollieren('', '=stand,datei_pfad,eingereicht_am,abbruch_grund', 'einzugstag,bezeichnung');

alter table public.einzuege enable row level security;

-- ---------------------------------------------------------------------------
-- 2.5 lastschriften
-- ---------------------------------------------------------------------------
create table public.lastschriften (
  id                uuid primary key default gen_random_uuid(),
  einzug_id         uuid not null references public.einzuege (id) on delete restrict,
  person_id         uuid not null references public.personen (id) on delete restrict,
  betrag_cent       integer not null,
  kennung           text not null,
  mandat_id         uuid not null references public.mandate (id) on delete restrict,
  mandatsreferenz   text not null,
  mandat_erteilt_am date not null,
  bankverbindung_id uuid not null references public.bankverbindungen (id) on delete restrict,
  stand             public.lastschriftstand not null default 'geplant',
  angekuendigt_am   timestamptz,
  angekuendigt_cent integer,
  eingezogen_am     date,
  angelegt_am       timestamptz not null default now(),
  constraint lastschriften_kennung_eindeutig unique (kennung),
  constraint lastschriften_betrag_positiv check (betrag_cent > 0),
  constraint lastschriften_nicht_ueber_ankuendigung check (angekuendigt_cent is null or betrag_cent <= angekuendigt_cent),
  constraint lastschriften_eingezogen_bei_stand check ((eingezogen_am is not null) = (stand = 'eingezogen')
                                                       or (stand = 'zurueckgegeben'))
);

comment on table public.lastschriften is
  'Eine Abbuchung je Person und Einzug, über alle ihre Arten. Den Stand ändert nur private.lastschrift_schalten.';
comment on column public.lastschriften.kennung is 'EndToEndId der Bankdatei: TCM- + 12 Hex des Einzugs + - + 12 Hex der Lastschrift.';
comment on column public.lastschriften.person_id is 'Die Person, deren Forderungen die Lastschrift einzieht, über ihr eigenes Mandat.';

create unique index lastschriften_eine_je_einzug_und_person
  on public.lastschriften (einzug_id, person_id) where stand <> 'verworfen';
create index lastschriften_person_idx on public.lastschriften (person_id, angelegt_am desc);
create index lastschriften_mandat_idx on public.lastschriften (mandat_id);
create index lastschriften_bankverbindung_idx on public.lastschriften (bankverbindung_id);
create index lastschriften_stand_idx on public.lastschriften (stand) where stand in ('geplant', 'eingereicht');

/**
 * Nie löschen. Fest bleiben Einzug, Person, Kennung und Ankündigung. Der
 * Betrag sinkt nur, und Betrag und Mandat ändern sich nur im Stand geplant.
 * Der Stand folgt der Liste aus 6.3.
 */
create function private.lastschrift_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    raise exception 'Eine Lastschrift wird nie gelöscht.' using errcode = 'check_violation';
  end if;
  if new.id <> old.id or new.einzug_id <> old.einzug_id or new.person_id <> old.person_id
     or new.kennung <> old.kennung or new.angelegt_am <> old.angelegt_am
     or (old.angekuendigt_am is not null and new.angekuendigt_am is distinct from old.angekuendigt_am)
     or (old.angekuendigt_cent is not null and new.angekuendigt_cent is distinct from old.angekuendigt_cent)
     or new.betrag_cent > old.betrag_cent
     or (old.stand <> 'geplant'
         and (new.betrag_cent, new.mandat_id, new.mandatsreferenz, new.mandat_erteilt_am, new.bankverbindung_id)
             is distinct from (old.betrag_cent, old.mandat_id, old.mandatsreferenz, old.mandat_erteilt_am, old.bankverbindung_id)) then
    raise exception 'Dieser Teil einer Lastschrift wird nicht geändert.' using errcode = 'check_violation';
  end if;
  if new.stand <> old.stand and not (
       (old.stand = 'geplant' and new.stand in ('eingereicht', 'verworfen'))
    or (old.stand = 'eingereicht' and new.stand in ('eingezogen', 'zurueckgegeben', 'verworfen'))
    or (old.stand = 'eingezogen' and new.stand = 'zurueckgegeben')) then
    raise exception 'Dieser Schritt ist für die Lastschrift nicht möglich.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger lastschriften_schuetzen
  before update or delete on public.lastschriften
  for each row execute function private.lastschrift_schuetzen();

create trigger lastschriften_nicht_leeren
  before truncate on public.lastschriften
  for each statement execute function private.nicht_leeren();

-- Ein Einzug schreibt einen Sammeleintrag mit Zahl und Summe (6.2, Schritt 6).
create trigger lastschriften_protokollieren
  after insert or update or delete on public.lastschriften
  for each row execute function private.protokollieren(
    'person_id', '=stand,betrag_cent,mandat_id', 'kennung,betrag_cent', '', 'sammeln');

alter table public.lastschriften enable row level security;

-- ---------------------------------------------------------------------------
-- 2.6 lastschrift_posten
-- ---------------------------------------------------------------------------
create table public.lastschrift_posten (
  id             uuid primary key default gen_random_uuid(),
  lastschrift_id uuid not null references public.lastschriften (id) on delete restrict,
  forderung_id   uuid not null references public.forderungen (id) on delete restrict,
  betrag_cent    integer not null,
  gilt           boolean not null default true,
  -- Die Forderung hat die Lastschrift vor dem Einreichen verlassen (Zahlung,
  -- Erlass oder Storno im Entwurf). Ein solcher Posten gehört nicht zu einer
  -- späteren Rückgabe der Lastschrift.
  herausgenommen boolean not null default false,
  constraint lastschrift_posten_betrag_positiv check (betrag_cent > 0),
  constraint lastschrift_posten_herausgenommen_gilt_nicht check (not (herausgenommen and gilt))
);

comment on table public.lastschrift_posten is
  'Welche Forderung in welcher Lastschrift steckt. Nie gelöscht; gilt wird false, wenn die Forderung die Lastschrift verlässt.';

-- Eine Forderung steckt in höchstens einer lebenden Lastschrift.
create unique index lastschrift_posten_forderung_gilt on public.lastschrift_posten (forderung_id) where gilt;
create index lastschrift_posten_lastschrift_idx on public.lastschrift_posten (lastschrift_id);
create index lastschrift_posten_forderung_idx on public.lastschrift_posten (forderung_id);

/** Nie löschen; nur gilt von true auf false, herausgenommen von false auf true. */
create function private.posten_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    raise exception 'Ein Posten einer Lastschrift wird nie gelöscht.' using errcode = 'check_violation';
  end if;
  if (to_jsonb(new) - 'gilt' - 'herausgenommen') <> (to_jsonb(old) - 'gilt' - 'herausgenommen')
     or (new.gilt and not old.gilt) or (old.herausgenommen and not new.herausgenommen) then
    raise exception 'Ein Posten einer Lastschrift verliert nur seine Geltung.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger lastschrift_posten_schuetzen
  before update or delete on public.lastschrift_posten
  for each row execute function private.posten_schuetzen();

create trigger lastschrift_posten_nicht_leeren
  before truncate on public.lastschrift_posten
  for each statement execute function private.nicht_leeren();

/**
 * Ein Posten entsteht nur für eine Forderung, die jetzt noch einziehbar
 * ist. Die Sperre wartet auf eine gleichzeitige Zahlung, einen Erlass oder
 * ein Storno von Hand (private.forderung_hand_pruefen sperrt dieselbe
 * Zeile); die Prüfung danach sieht deren Ergebnis.
 */
create function private.posten_einziehbar()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1 from public.forderungen where id = new.forderung_id for update;
  if not private.forderung_einziehbar(new.forderung_id) then
    raise exception 'Diese Forderung lässt sich nicht mehr einziehen.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger lastschrift_posten_einziehbar
  before insert on public.lastschrift_posten
  for each row execute function private.posten_einziehbar();

alter table public.lastschrift_posten enable row level security;

/**
 * Der Betrag einer Forderung ist fest, sobald es eine Zahlung oder einen
 * Posten in einer Lastschrift gibt (Entscheidung Lucas zu PR #220, Frage 2).
 * Sonst stimmte der berechnete Stand nicht mehr.
 */
create function private.forderung_betrag_fest()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.betrag_cent is distinct from old.betrag_cent
     and (exists (select 1 from public.zahlungen z where z.forderung_id = old.id)
          or exists (select 1 from public.lastschrift_posten x where x.forderung_id = old.id)) then
    raise exception 'Der Betrag einer Forderung lässt sich nicht mehr ändern, sobald gezahlt oder eingezogen wird.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger forderungen_betrag_fest
  before update of betrag_cent on public.forderungen
  for each row execute function private.forderung_betrag_fest();

-- ---------------------------------------------------------------------------
-- 2.7 rueckgaben
-- ---------------------------------------------------------------------------
create table public.rueckgaben (
  id                   uuid primary key default gen_random_uuid(),
  lastschrift_id       uuid not null references public.lastschriften (id) on delete restrict,
  datum                date not null,
  grund                text,
  bankgebuehr_cent     integer not null default 0,
  gebuehr_forderung_id uuid references public.forderungen (id) on delete restrict,
  folge                public.rueckgabefolge not null,
  mandat_gesperrt      boolean not null default false,
  aufgeloest_am        timestamptz,
  aufgeloest_von       uuid references public.personen (id) on delete set null,
  aufloesung           public.rueckgabefolge,
  erfasst_von          uuid references public.personen (id) on delete set null,
  -- clock_timestamp: "die jüngste Rückgabe" (Stand der Forderung) ist auch
  -- innerhalb einer Transaktion eindeutig.
  angelegt_am          timestamptz not null default clock_timestamp(),
  constraint rueckgaben_eine_je_lastschrift unique (lastschrift_id),
  constraint rueckgaben_datum_nicht_kuenftig check (datum <= (now() at time zone 'Europe/Berlin')::date),
  constraint rueckgaben_grund_laenge check (char_length(grund) <= 500),
  constraint rueckgaben_gebuehr_nicht_negativ check (bankgebuehr_cent >= 0),
  constraint rueckgaben_aufloesung_nur_bei_melden check (aufloesung is null or (folge = 'melden' and aufloesung <> 'melden')),
  constraint rueckgaben_aufloesung_vollstaendig check ((aufloesung is null) = (aufgeloest_am is null)),
  constraint rueckgaben_aufgeloest_von_nur_mit_aufloesung check (aufgeloest_von is null or aufloesung is not null)
);

comment on table public.rueckgaben is
  'Eine Rücklastschrift mit ihrer Folge für die ganze Lastschrift. Nur anlegen; die Auflösung einer Klärung wird einmal gesetzt.';
comment on column public.rueckgaben.grund is 'Intern, geht nicht an Mitglieder.';

create index rueckgaben_gebuehr_forderung_idx on public.rueckgaben (gebuehr_forderung_id);
create index rueckgaben_erfasst_von_idx on public.rueckgaben (erfasst_von);
create index rueckgaben_aufgeloest_von_idx on public.rueckgaben (aufgeloest_von);
create index rueckgaben_offen_idx on public.rueckgaben (angelegt_am) where folge = 'melden' and aufloesung is null;

/**
 * Nur anlegen. Ausgenommen: die drei Felder der Auflösung einmal von leer
 * auf gesetzt, und die Personenverweise auf leer, wenn die Person gelöscht
 * ist.
 */
create function private.rueckgabe_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_frei text[] := array['aufgeloest_am', 'aufgeloest_von', 'aufloesung', 'erfasst_von'];
begin
  if TG_OP in ('DELETE', 'TRUNCATE') then
    raise exception 'Eine Rückgabe wird nie gelöscht.' using errcode = 'check_violation';
  end if;
  if (to_jsonb(new) - v_frei) <> (to_jsonb(old) - v_frei)
     or (old.aufloesung is not null and (new.aufloesung, new.aufgeloest_am) is distinct from (old.aufloesung, old.aufgeloest_am))
     or (old.aufloesung is not null and new.aufgeloest_von is distinct from old.aufgeloest_von
         and not (new.aufgeloest_von is null
                  and exists (select 1 from public.personen p where p.id = old.aufgeloest_von and p.geloescht_am is not null)))
     or (new.erfasst_von is distinct from old.erfasst_von
         and not (new.erfasst_von is null
                  and exists (select 1 from public.personen p where p.id = old.erfasst_von and p.geloescht_am is not null))) then
    raise exception 'Eine Rückgabe wird nicht geändert. Nur eine Klärung wird einmal aufgelöst.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger rueckgaben_schuetzen
  before update or delete on public.rueckgaben
  for each row execute function private.rueckgabe_schuetzen();

create trigger rueckgaben_nicht_leeren
  before truncate on public.rueckgaben
  for each statement execute function private.rueckgabe_schuetzen();

create trigger rueckgaben_protokollieren
  after insert or update or delete on public.rueckgaben
  for each row execute function private.protokollieren('', 'grund', 'lastschrift_id,folge');

alter table public.rueckgaben enable row level security;

-- Fremdschlüssel aus 20270101001300_zahlungen.sql
alter table public.zahlungen
  add constraint zahlungen_lastschrift_fk foreign key (lastschrift_id) references public.lastschriften (id) on delete restrict,
  add constraint zahlungen_rueckgabe_fk foreign key (rueckgabe_id) references public.rueckgaben (id) on delete restrict;

-- Lesen: nur die Verwaltung direkt; Mitglieder über die RPCs aus 8.
grant select on public.einzuege, public.lastschriften, public.lastschrift_posten, public.rueckgaben to authenticated;
create policy einzuege_lesen on public.einzuege for select to authenticated using ((select private.hat_volle_rechte()));
create policy lastschriften_lesen on public.lastschriften for select to authenticated using ((select private.hat_volle_rechte()));
create policy lastschrift_posten_lesen on public.lastschrift_posten for select to authenticated using ((select private.hat_volle_rechte()));
create policy rueckgaben_lesen on public.rueckgaben for select to authenticated using ((select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- 2.8 Bucket sepa: privat, Lesen und Anlegen nur mit vollen Rechten, kein
-- Ändern, kein Löschen
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('sepa', 'sepa', false)
on conflict (id) do nothing;

create policy sepa_lesen on storage.objects
  for select to authenticated
  using (bucket_id = 'sepa' and (select private.hat_volle_rechte()));

create policy sepa_anlegen on storage.objects
  for insert to authenticated
  with check (bucket_id = 'sepa' and (select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- 3. Stand einer Forderung (letzte Fassung)
-- ---------------------------------------------------------------------------

/**
 * DIE EINZIGE STELLE, die den Stand einer Forderung kennt (Spezifikation 3).
 * Die erste zutreffende Zeile gilt.
 */
create or replace function private.forderung_stand(p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- 6.1 Bankarbeitstage
-- ---------------------------------------------------------------------------

/** Ostersonntag nach der Gaußschen Osterformel (gregorianisch). */
create function private.ostersonntag(p_jahr integer)
returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  a integer := p_jahr % 19;
  b integer := p_jahr / 100;
  c integer := p_jahr % 100;
  d integer := b / 4;
  e integer := b % 4;
  f integer := (b + 8) / 25;
  g integer := (b - f + 1) / 3;
  h integer := (19 * a + b - d - g + 15) % 30;
  i integer := c / 4;
  k integer := c % 4;
  l integer := (32 + 2 * e + 2 * i - h - k) % 7;
  m integer := (a + 11 * h + 22 * l) / 451;
begin
  return make_date(p_jahr, (h + l - 7 * m + 114) / 31, (h + l - 7 * m + 114) % 31 + 1);
end;
$$;

/** Montag bis Freitag ohne die TARGET-Feiertage. */
create function private.ist_bankarbeitstag(p_tag date)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select extract(isodow from p_tag) < 6
     and to_char(p_tag, 'MM-DD') not in ('01-01', '05-01', '12-25', '12-26')
     and p_tag <> private.ostersonntag(extract(year from p_tag)::integer) - 2
     and p_tag <> private.ostersonntag(extract(year from p_tag)::integer) + 1;
$$;

/** Der Tag selbst, wenn er ein Bankarbeitstag ist, sonst der nächste. */
create function private.naechster_bankarbeitstag(p_tag date)
returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_tag date := p_tag;
begin
  while not private.ist_bankarbeitstag(v_tag) loop
    v_tag := v_tag + 1;
  end loop;
  return v_tag;
end;
$$;

/** Der p_anzahl-te Bankarbeitstag nach p_tag. */
create function private.bankarbeitstage_nach(p_tag date, p_anzahl integer)
returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_tag date := p_tag;
begin
  for i in 1 .. coalesce(p_anzahl, 0) loop
    v_tag := private.naechster_bankarbeitstag(v_tag + 1);
  end loop;
  return v_tag;
end;
$$;

/** Der nächste Bankarbeitstag ab dem einzug.tag des Monats von p_tag. */
create function private.einzugstag_im_monat(p_tag date)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select private.naechster_bankarbeitstag(
    make_date(extract(year from p_tag)::integer, extract(month from p_tag)::integer,
              least(greatest(private.einstellung_zahl('einzug.tag', 15), 1), 28)));
$$;

/** Frühester Abbuchungstag ab heute: Vorlauf, dann der nächste Bankarbeitstag. */
create function private.fruehester_einzugstag()
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select private.naechster_bankarbeitstag(private.heute() + private.einstellung_zahl('einzug.vorlauf_tage', 14));
$$;

-- ---------------------------------------------------------------------------
-- Kleine Hilfen
-- ---------------------------------------------------------------------------

/** Ein Tag wie in der Oberfläche: TT.MM.JJJJ. */
create function private.tag_text(p_tag date)
returns text
language sql
immutable
set search_path = ''
as $$
  select to_char(p_tag, 'DD.MM.YYYY');
$$;

/** Ein Betrag ohne Zeichen, für "<Betrag> Euro": 190,00. */
create function private.betrag_text(p_cent bigint)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(to_char(p_cent / 100.0, 'FM9999990.00'), '.', ',');
$$;

/** Das Wort der Oberfläche für den Stand eines Einzugs (docs/begriffe.md). */
create function private.einzugsstand_wort(p_stand public.einzugsstand)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_stand
           when 'entwurf' then 'Angekündigt'
           when 'datei_erzeugt' then 'Datei erzeugt'
           when 'eingereicht' then 'Eingereicht'
           when 'abgeschlossen' then 'Abgeschlossen'
           when 'abgebrochen' then 'Abgebrochen'
         end;
$$;

/** Lädt einen Einzug zum Ändern und prüft seinen Stand. */
create function private.einzug_im_stand(p_id uuid, p_staende public.einzugsstand[])
returns public.einzuege
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_e public.einzuege;
begin
  select * into v_e from public.einzuege where id = p_id for update;
  if not found then
    raise exception 'Diesen Einzug gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if not (v_e.stand = any (p_staende)) then
    raise exception 'Das geht im Stand % nicht.', private.einzugsstand_wort(v_e.stand) using errcode = 'check_violation';
  end if;
  return v_e;
end;
$$;

/** Summe und Zahl der Lastschriften eines Einzugs, die nicht verworfen sind. */
create function private.einzug_summen(p_einzug uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.einzuege e set
    summe_cent = coalesce((select sum(l.betrag_cent) from public.lastschriften l
                            where l.einzug_id = e.id and l.stand <> 'verworfen'), 0),
    anzahl = (select count(*) from public.lastschriften l where l.einzug_id = e.id and l.stand <> 'verworfen')
  where e.id = p_einzug;
$$;

/** Text der Posten einer Lastschrift für die Person: "<Bezeichnung>; …". */
create function private.lastschrift_posten_text(p_lastschrift uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select string_agg(f.bezeichnung, '; ' order by f.faellig_ab, f.angelegt_am)
  from public.lastschrift_posten x
  join public.forderungen f on f.id = x.forderung_id
  where x.lastschrift_id = p_lastschrift and x.gilt;
$$;

-- ---------------------------------------------------------------------------
-- 6.3 Stände schalten
-- ---------------------------------------------------------------------------

/**
 * DIE EINZIGE STELLE, die den Stand einer Lastschrift ändert. Prüft den
 * Übergang (6.3) und führt seine Folge aus. Danach: Ein eingereichter Einzug
 * ohne geplante und eingereichte Lastschriften ist abgeschlossen; ein Einzug
 * im Entwurf ohne Lastschrift ist abgebrochen.
 */
create function private.lastschrift_schalten(p_id uuid, p_stand public.lastschriftstand)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_l   public.lastschriften;
  v_e   public.einzuege;
  v_r   public.rueckgaben;
  v_p   record;
begin
  select * into v_l from public.lastschriften where id = p_id for update;
  if not found then
    raise exception 'Diese Lastschrift gibt es nicht.' using errcode = 'no_data_found';
  end if;
  select * into v_e from public.einzuege where id = v_l.einzug_id for update;

  if not ((v_l.stand = 'geplant' and p_stand in ('eingereicht', 'verworfen'))
       or (v_l.stand = 'eingereicht' and p_stand in ('eingezogen', 'zurueckgegeben', 'verworfen'))
       or (v_l.stand = 'eingezogen' and p_stand = 'zurueckgegeben')) then
    raise exception 'Dieser Schritt ist für die Lastschrift nicht möglich.' using errcode = 'check_violation';
  end if;

  if p_stand = 'eingereicht' then
    update public.lastschriften set stand = 'eingereicht' where id = p_id;

  elsif p_stand = 'verworfen' then
    update public.lastschrift_posten set gilt = false where lastschrift_id = p_id and gilt;
    update public.lastschriften set stand = 'verworfen' where id = p_id;

  elsif p_stand = 'eingezogen' then
    update public.lastschriften set stand = 'eingezogen', eingezogen_am = private.heute() where id = p_id;
    -- Genutzt ist das Mandat erst, wenn eingezogen ist; eine abgelehnte
    -- Datei verlängert die Frist nicht (Entscheidung Lucas zu PR #220, Frage 7).
    update public.mandate set zuletzt_genutzt_am = greatest(coalesce(zuletzt_genutzt_am, v_e.einzugstag), v_e.einzugstag)
     where id = v_l.mandat_id;
    for v_p in select x.forderung_id, x.betrag_cent from public.lastschrift_posten x where x.lastschrift_id = p_id and x.gilt loop
      perform private.zahlung_buchen(v_p.forderung_id, v_p.betrag_cent, 'lastschrift', 'lastschrift',
                                     v_e.einzugstag, null, p_id);
    end loop;

  elsif p_stand = 'zurueckgegeben' then
    if v_l.stand = 'eingezogen' then
      select * into v_r from public.rueckgaben where lastschrift_id = p_id;
      for v_p in select x.forderung_id, x.betrag_cent from public.lastschrift_posten x where x.lastschrift_id = p_id and x.gilt loop
        perform private.zahlung_buchen(v_p.forderung_id, -v_p.betrag_cent, 'lastschrift', 'rueckgabe',
                                       coalesce(v_r.datum, private.heute()), null, p_id, v_r.id);
      end loop;
    end if;
    update public.lastschrift_posten set gilt = false where lastschrift_id = p_id and gilt;
    update public.lastschriften set stand = 'zurueckgegeben' where id = p_id;
  end if;

  perform private.einzug_summen(v_e.id);

  if v_e.stand = 'eingereicht'
     and not exists (select 1 from public.lastschriften l where l.einzug_id = v_e.id and l.stand in ('geplant', 'eingereicht')) then
    update public.einzuege set stand = 'abgeschlossen', abgeschlossen_am = now() where id = v_e.id;
  elsif v_e.stand = 'entwurf'
     and not exists (select 1 from public.lastschriften l where l.einzug_id = v_e.id and l.stand <> 'verworfen') then
    update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now(),
                               abbruch_grund = 'Keine Lastschrift mehr übrig.'
     where id = v_e.id;
  end if;
end;
$$;

/** Der Stand des Einzugs, in dessen geplanter Lastschrift die Forderung steckt, oder null. */
create function private.forderung_einzugsstand(p_forderung uuid)
returns public.einzugsstand
language sql
stable
security definer
set search_path = ''
as $$
  select e.stand
  from public.lastschrift_posten x
  join public.lastschriften l on l.id = x.lastschrift_id
  join public.einzuege e on e.id = l.einzug_id
  where x.forderung_id = p_forderung and x.gilt and l.stand = 'geplant';
$$;

/**
 * Nimmt eine Forderung aus ihrer geplanten Lastschrift (6.3). Nur im
 * Entwurf. Der Betrag der Lastschrift sinkt; bleibt kein Posten, wird sie
 * verworfen. Keine neue Nachricht an die Person.
 */
create function private.forderung_aus_lastschrift(p_forderung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_x public.lastschrift_posten;
  v_l public.lastschriften;
  v_e public.einzuege;
begin
  select x.* into v_x
  from public.lastschrift_posten x
  join public.lastschriften l on l.id = x.lastschrift_id
  where x.forderung_id = p_forderung and x.gilt and l.stand = 'geplant';
  if not found then
    return;
  end if;
  select * into v_l from public.lastschriften where id = v_x.lastschrift_id for update;
  select * into v_e from public.einzuege where id = v_l.einzug_id for update;
  if v_e.stand <> 'entwurf' then
    raise exception 'Für diese Forderung ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.'
      using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.lastschrift_posten x
              where x.lastschrift_id = v_l.id and x.gilt and x.id <> v_x.id) then
    update public.lastschrift_posten set gilt = false, herausgenommen = true where id = v_x.id;
    update public.lastschriften set betrag_cent = betrag_cent - v_x.betrag_cent where id = v_l.id;
    perform private.einzug_summen(v_e.id);
  else
    perform private.lastschrift_schalten(v_l.id, 'verworfen');
  end if;
end;
$$;

/**
 * Nach Zahlung, Erlass oder Storno einer Forderung in Klärung: Ist keine
 * Forderung der Lastschrift mehr in Klärung, bekommt die Rückgabe die
 * Auflösung (5.2).
 */
create function private.klaerung_nach_hand(p_forderung uuid, p_aufloesung public.rueckgabefolge)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_r public.rueckgaben;
begin
  select g.* into v_r
  from public.rueckgaben g
  join public.lastschrift_posten x on x.lastschrift_id = g.lastschrift_id
  where x.forderung_id = p_forderung and not x.herausgenommen
  order by g.angelegt_am desc
  limit 1;

  if v_r.id is null or v_r.folge <> 'melden' or v_r.aufloesung is not null then
    return;
  end if;
  if exists (select 1 from public.lastschrift_posten x
              where x.lastschrift_id = v_r.lastschrift_id and not x.herausgenommen
                and private.forderung_stand(x.forderung_id) = 'zur_klaerung') then
    return;
  end if;
  update public.rueckgaben set aufloesung = p_aufloesung, aufgeloest_am = now(),
                               aufgeloest_von = private.handelnde_person()
   where id = v_r.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.4 und 4.3: Lastschriften bei Widerruf, Sperre und neuem Mandat
-- ---------------------------------------------------------------------------

/** Nachricht an die Person, dass eine angekündigte Lastschrift entfällt. */
create function private.lastschrift_entfaellt(p_lastschrift uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_l public.lastschriften;
  v_tag date;
begin
  select * into v_l from public.lastschriften where id = p_lastschrift;
  select einzugstag into v_tag from public.einzuege where id = v_l.einzug_id;
  perform private.benachrichtigen(v_l.person_id, v_l.person_id, 'lastschrift_entfaellt',
    format('Lastschrift am %s entfällt', private.tag_text(v_tag)),
    format('Die angekündigte Lastschrift über %s Euro am %s entfällt. Wir ziehen nichts ein.',
           private.betrag_text(coalesce(v_l.angekuendigt_cent, v_l.betrag_cent)), private.tag_text(v_tag)));
end;
$$;

/**
 * Laufende Lastschriften eines Mandats bei Widerruf und Sperre (4.4):
 * geplant im Entwurf wird verworfen (die Person erfährt es), geplant nach
 * der Datei wird abgewiesen, eingereicht läuft weiter. p_streng = false
 * (Sperre aus einer Rückgabe): Statt abzuweisen bekommt die Verwaltung eine
 * Nachricht, damit die Rückgabe sich erfassen lässt.
 */
create function private.mandat_lastschriften_beenden(p_mandat uuid, p_streng boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_l record;
begin
  for v_l in
    select l.id, l.person_id, e.stand as einzugsstand
    from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
    where l.mandat_id = p_mandat and l.stand = 'geplant'
    order by l.angelegt_am
  loop
    if v_l.einzugsstand = 'datei_erzeugt' then
      if p_streng then
        raise exception 'Für diese Person ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.'
          using errcode = 'check_violation';
      end if;
      perform private.verwaltung_benachrichtigen(v_l.person_id, 'bankdatei_pruefen', 'Bankdatei prüfen',
        format('Das SEPA-Mandat von %s gilt nicht mehr, eine schon erzeugte Bankdatei enthält aber noch eine Lastschrift über dieses Mandat. Bitte die Datei verwerfen und die Lastschrift herausnehmen.',
               private.person_name(v_l.person_id)));
    else
      perform private.lastschrift_schalten(v_l.id, 'verworfen');
      perform private.lastschrift_entfaellt(v_l.id);
    end if;
  end loop;
end;
$$;

/** ERWEITERUNGSSTELLE aus 20270101001200_mandate.sql, jetzt mit Inhalt. */
create or replace function private.mandat_lastschriften_beenden(p_mandat uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.mandat_lastschriften_beenden(p_mandat, true);
end;
$$;

/** Sperre mit Wahl, wie streng laufende Lastschriften behandelt werden (siehe oben). */
create function private.mandat_sperren(p_id uuid, p_grund text, p_streng boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mandate;
begin
  v_m := private.mandat_zum_aendern(p_id);
  if v_m.stand = 'gesperrt' then
    raise exception 'Das Mandat ist schon gesperrt.' using errcode = 'check_violation';
  end if;

  perform private.mandat_lastschriften_beenden(p_id, p_streng);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), gesperrt_von = private.handelnde_person(),
                            sperrgrund = p_grund
   where id = p_id;

  perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'mandat_gesperrt', 'SEPA-Mandat gesperrt',
    format('Über dein SEPA-Mandat %s ziehen wir vorerst nichts ein. Der Vorstand meldet sich bei dir.', v_m.referenz));
end;
$$;

/** Ersetzt die Fassung aus 20270101001200_mandate.sql: streng. */
create or replace function private.mandat_sperren(p_id uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.mandat_sperren(p_id, p_grund, true);
end;
$$;

/**
 * ERWEITERUNGSSTELLE aus 20270101001200_mandate.sql, jetzt mit Inhalt: Ein
 * neues Mandat ersetzt das alte. Geplante Lastschriften im Entwurf wechseln
 * auf das neue Mandat; eingereichte behalten das alte. Steckt eine geplante
 * schon in einer Bankdatei, bekommt die Verwaltung eine Nachricht: Die Datei
 * trägt das alte Mandat und muss verworfen werden.
 */
create or replace function private.mandat_ersetzt(p_alt uuid, p_neu uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mandate;
  v_l record;
begin
  select * into v_m from public.mandate where id = p_neu;

  for v_l in
    select l.id, l.person_id, e.stand as einzugsstand
    from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
    where l.mandat_id = p_alt and l.stand = 'geplant'
  loop
    if v_l.einzugsstand = 'entwurf' then
      update public.lastschriften set mandat_id = v_m.id, mandatsreferenz = v_m.referenz,
                                      mandat_erteilt_am = v_m.erteilt_am, bankverbindung_id = v_m.bankverbindung_id
       where id = v_l.id;
    else
      perform private.verwaltung_benachrichtigen(v_l.person_id, 'bankdatei_pruefen', 'Bankdatei prüfen',
        format('%s hat ein neues SEPA-Mandat erteilt. Die erzeugte Bankdatei trägt noch das alte, das nicht mehr gilt. Bitte die Datei verwerfen und die Lastschrift herausnehmen; die Forderungen gehen in den nächsten Einzug.',
               private.person_name(v_l.person_id)));
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6.2 Anlegen und ankündigen
-- ---------------------------------------------------------------------------

/**
 * Je Person die einziehbaren Forderungen (auf Wunsch nur bestimmter Arten)
 * und ob für sie eine Lastschrift entsteht. grund leer heißt: wird
 * eingezogen. Der Mindestbetrag gilt je Person.
 */
create function private.einzug_gruppen(p_einzugstag date, p_arten public.forderungsart[])
returns table (person_id uuid, forderungen uuid[], anzahl integer, summe_cent bigint,
               mandat_id uuid, grund text)
language sql
stable
security definer
set search_path = ''
as $$
  with k as (
    select f.id, f.person_id, f.betrag_cent
    from public.forderungen f
    where f.storniert_am is null
      and f.faellig_ab <= private.heute()
      and (coalesce(cardinality(p_arten), 0) = 0 or f.art = any (p_arten))
      and private.forderung_einziehbar(f.id)
  ), g as (
    select k.person_id, array_agg(k.id order by k.id) as forderungen,
           count(*)::integer as anzahl, sum(k.betrag_cent) as summe
    from k group by k.person_id
  )
  select g.person_id, g.forderungen, g.anzahl, g.summe, m.id,
         case
           when m.id is null and exists (select 1 from public.mandate x where x.person_id = g.person_id and x.stand = 'gesperrt')
             then 'Das Mandat ist gesperrt.'
           when m.id is null and exists (select 1 from public.mandate x where x.person_id = g.person_id and x.stand = 'aktiv')
             then 'Das Mandat ist erst nach dem Abbuchungstag erteilt.'
           when m.id is null then 'Kein gültiges Mandat hinterlegt.'
           when g.summe < private.einstellung_zahl('einzug.mindestbetrag_cent', 500)
             then 'Unter dem Mindestbetrag. Der Betrag geht beim nächsten Einzug mit.'
         end
  from g
  left join public.mandate m on m.id = private.gueltiges_mandat(g.person_id, p_einzugstag)
  order by private.person_name(g.person_id);
$$;

/** Prüft den Abbuchungstag (6.2, Schritt 1). */
create function private.einzugstag_pruefen(p_einzugstag date)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_vorlauf integer := private.einstellung_zahl('einzug.vorlauf_tage', 14);
begin
  if p_einzugstag is null then
    raise exception 'Bitte einen Abbuchungstag angeben.' using errcode = 'invalid_parameter_value';
  end if;
  if not private.ist_bankarbeitstag(p_einzugstag) then
    raise exception 'Der % ist kein Bankarbeitstag. Der nächste ist der %.',
      private.tag_text(p_einzugstag), private.tag_text(private.naechster_bankarbeitstag(p_einzugstag))
      using errcode = 'invalid_parameter_value';
  end if;
  if p_einzugstag < private.heute() + v_vorlauf then
    raise exception 'Zwischen Ankündigung und Abbuchung müssen % Tage liegen. Frühester Abbuchungstag ist der %.',
      v_vorlauf, private.tag_text(private.fruehester_einzugstag())
      using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/**
 * Legt einen Einzug an (6.2), von Hand und vom Monatslauf genutzt. Entsteht
 * keine Lastschrift, entsteht kein Einzug: von Hand mit Meldung, automatisch
 * mit null.
 */
create function private.einzug_anlegen(
  p_einzugstag  date,
  p_arten       public.forderungsart[],
  p_automatisch boolean,
  p_bezeichnung text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_e      uuid;
  v_l      uuid;
  v_g      record;
  v_gid    text := private.einstellung_text('sepa.glaeubiger_id');
  v_m      public.mandate;
  v_bez    text := coalesce(nullif(btrim(coalesce(p_bezeichnung, '')), ''), 'Einzug ' || private.tag_text(p_einzugstag));
  v_anzahl integer := 0;
  v_summe  bigint := 0;
begin
  if not private.glaeubiger_vollstaendig() then
    raise exception 'Die Gläubigerdaten des Vereins sind unvollständig.' using errcode = 'check_violation';
  end if;
  perform private.einzugstag_pruefen(p_einzugstag);
  if char_length(v_bez) > 200 then
    raise exception 'Die Bezeichnung darf höchstens 200 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  -- Zwei Einzüge zugleich (Knopf und Lauf) warten aufeinander. Dass eine
  -- Forderung nie in zwei lebenden Lastschriften steckt, sichert zusätzlich
  -- der eindeutige Index lastschrift_posten_forderung_gilt.
  perform pg_advisory_xact_lock(hashtext('einzug_anlegen'));

  if not exists (select 1 from private.einzug_gruppen(p_einzugstag, p_arten) g where g.grund is null) then
    if p_automatisch then
      return null;
    end if;
    raise exception 'Es gibt nichts einzuziehen. Die Gründe stehen in der Vorschau.' using errcode = 'no_data_found';
  end if;

  insert into public.einzuege (einzugstag, bezeichnung, automatisch, arten, angelegt_von)
  values (p_einzugstag, v_bez, coalesce(p_automatisch, false), coalesce(p_arten, '{}'),
          case when not coalesce(p_automatisch, false) then private.handelnde_person() end)
  returning id into v_e;

  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'einzug_angelegt', 'einzug_id', v_e)::text, true);

  for v_g in select * from private.einzug_gruppen(p_einzugstag, p_arten) g where g.grund is null loop
    select * into v_m from public.mandate where id = v_g.mandat_id;
    v_l := gen_random_uuid();
    insert into public.lastschriften (id, einzug_id, person_id, betrag_cent, kennung, mandat_id, mandatsreferenz,
                                      mandat_erteilt_am, bankverbindung_id, angekuendigt_am, angekuendigt_cent)
    values (v_l, v_e, v_g.person_id, v_g.summe_cent,
            'TCM-' || upper(left(replace(v_e::text, '-', ''), 12)) || '-' || upper(left(replace(v_l::text, '-', ''), 12)),
            v_m.id, v_m.referenz, v_m.erteilt_am, v_m.bankverbindung_id, now(), v_g.summe_cent);

    insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent)
    select v_l, f.id, f.betrag_cent from public.forderungen f where f.id = any (v_g.forderungen);

    -- 5. Vorabankündigung
    perform private.benachrichtigen(v_g.person_id, v_g.person_id, 'lastschrift_angekuendigt',
      'Lastschrift am ' || private.tag_text(p_einzugstag),
      format('Am %s ziehen wir %s Euro von deinem Konto ein: %s. Mandat %s, Gläubiger-ID %s. Bitte sorge für Deckung.',
             private.tag_text(p_einzugstag), private.betrag_text(v_g.summe_cent), private.lastschrift_posten_text(v_l),
             v_m.referenz, v_gid));

    v_anzahl := v_anzahl + 1;
    v_summe := v_summe + v_g.summe_cent;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  perform private.einzug_summen(v_e);

  -- 6. Der Sammeleintrag: Anzahl und Summe setzt der Einzug selbst, wie der
  -- Beitragslauf (Paket 3).
  update public.protokoll p
     set kennung = p.kennung || jsonb_build_object('anzahl', v_anzahl, 'betrag_cent', v_summe,
                                                   'txid', txid_current()::text || '/' || v_e)
   where p.tabelle = 'lastschriften' and p.aktion = 'ereignis' and p.ereignis = 'einzug_angelegt'
     and p.kennung ->> 'einzug_id' = v_e::text and p.kennung ->> 'txid' = txid_current()::text;
  if not found then
    insert into public.protokoll (tabelle, zeile_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
    values ('lastschriften', v_e, 'ereignis', 'einzug_angelegt', '{}'::jsonb,
            jsonb_build_object('einzug_id', v_e, 'aktion', 'angelegt', 'anzahl', v_anzahl, 'betrag_cent', v_summe,
                               'txid', txid_current()::text || '/' || v_e),
            private.handelnde_person(), private.anmeldung());
  end if;

  return v_e;
end;
$$;

/** Frühester Einzugstag nach einzug.tag, Vorlauf und Bankarbeitstagen. */
create function public.naechster_einzugstag()
returns date
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_monat date := date_trunc('month', private.heute())::date;
  v_tag   date;
begin
  perform private.pruefe_volle_rechte();
  loop
    v_tag := private.einzugstag_im_monat(v_monat);
    exit when v_tag >= private.heute() + private.einstellung_zahl('einzug.vorlauf_tage', 14);
    v_monat := (v_monat + interval '1 month')::date;
  end loop;
  return v_tag;
end;
$$;

/** Je Person: Name, Zahl, Summe und warum (nicht) eingezogen wird. */
create function public.einzug_vorschau(p_einzugstag date, p_arten public.forderungsart[] default null)
returns table (person_id uuid, name text, anzahl integer, summe_cent bigint, grund text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  if p_einzugstag is null then
    raise exception 'Bitte einen Abbuchungstag angeben.' using errcode = 'invalid_parameter_value';
  end if;
  return query
    select g.person_id, private.person_name(g.person_id), g.anzahl, g.summe_cent, g.grund
    from private.einzug_gruppen(p_einzugstag, p_arten) g;
end;
$$;

/** Einzug von Hand: Tag und auf Wunsch Arten. */
create function public.einzug_vorbereiten(p_einzugstag date, p_arten public.forderungsart[] default null,
                                          p_bezeichnung text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return private.einzug_anlegen(p_einzugstag, p_arten, false, p_bezeichnung);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6.3 RPCs
-- ---------------------------------------------------------------------------

/** Nimmt eine Lastschrift aus einem Einzug im Entwurf. Die Person erfährt es. */
create function public.lastschrift_verwerfen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_l public.lastschriften;
begin
  perform private.pruefe_volle_rechte();
  select * into v_l from public.lastschriften where id = p_id;
  if not found then
    raise exception 'Diese Lastschrift gibt es nicht.' using errcode = 'no_data_found';
  end if;
  perform private.einzug_im_stand(v_l.einzug_id, array['entwurf']::public.einzugsstand[]);
  perform private.lastschrift_schalten(p_id, 'verworfen');
  perform private.lastschrift_entfaellt(p_id);
end;
$$;

/**
 * Verwendungszweck einer Lastschrift (6.4), höchstens 140 Zeichen. Gehört
 * das Konto jemand anderem (etwa einem Elternteil), steht der Name der Person
 * davor: Zahlen zwei Geschwister vom selben Konto, unterscheidet der
 * Kontoinhaber die Abbuchungen daran (TCM-129).
 */
create function private.verwendungszweck(p_lastschrift uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when char_length(n.vor || v.text) <= 140 then n.vor || v.text
              else n.vor || v.anzahl || ' Posten, Einzelheiten in der App' end
  from (select string_agg(f.bezeichnung, ', ' order by f.faellig_ab, f.angelegt_am) as text, count(*) as anzahl
        from public.lastschrift_posten x join public.forderungen f on f.id = x.forderung_id
        where x.lastschrift_id = p_lastschrift and x.gilt) v,
       -- Der Name höchstens 70 Zeichen wie der Inhaber: So bleibt auch der
       -- Rückfall mit der Zahl der Posten unter 140.
       (select case when lower(coalesce(b.inhaber, m.inhaber_bestaetigt, private.person_name(l.person_id)))
                           is distinct from lower(private.person_name(l.person_id))
                    then left(private.person_name(l.person_id), 70) || ': ' else '' end as vor
        from public.lastschriften l
        join public.bankverbindungen b on b.id = l.bankverbindung_id
        join public.mandate m on m.id = l.mandat_id
        where l.id = p_lastschrift) n;
$$;

/**
 * Die Daten für die Bankdatei (6.4). Die einzige Stelle, an der die IBAN
 * die Datenbank im Klartext verlässt. Jeder Aufruf steht im Protokoll, ohne
 * IBAN.
 */
create function public.einzug_datei_daten(p_einzug uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_e      public.einzuege;
  v_name   text;
  v_l      record;
  v_liste  jsonb := '[]'::jsonb;
begin
  perform private.pruefe_volle_rechte();
  v_e := private.einzug_im_stand(p_einzug, array['entwurf']::public.einzugsstand[]);

  if not private.glaeubiger_vollstaendig(true) then
    raise exception 'Die Gläubigerdaten des Vereins sind unvollständig.' using errcode = 'check_violation';
  end if;

  select private.person_name(l.person_id) into v_name
  from public.lastschriften l join public.mandate m on m.id = l.mandat_id
  where l.einzug_id = p_einzug and l.stand = 'geplant' and m.stand <> 'aktiv'
  order by private.person_name(l.person_id) limit 1;
  if v_name is not null then
    raise exception 'Das Mandat von % ist nicht mehr gültig. Bitte die Lastschrift verwerfen.', v_name
      using errcode = 'check_violation';
  end if;

  for v_l in
    select l.id, l.kennung, l.betrag_cent, l.mandatsreferenz, l.mandat_erteilt_am, b.iban_verschluesselt,
           left(coalesce(b.inhaber, m.inhaber_bestaetigt, private.person_name(l.person_id)), 70) as inhaber
    from public.lastschriften l
    join public.bankverbindungen b on b.id = l.bankverbindung_id
    join public.mandate m on m.id = l.mandat_id
    where l.einzug_id = p_einzug and l.stand = 'geplant'
    order by l.kennung
  loop
    v_liste := v_liste || jsonb_build_object(
      'kennung', v_l.kennung,
      'inhaber', v_l.inhaber,
      'iban', private.iban_entschluesseln(v_l.iban_verschluesselt),
      'betrag_cent', v_l.betrag_cent,
      'mandatsreferenz', v_l.mandatsreferenz,
      'mandat_erteilt_am', v_l.mandat_erteilt_am,
      'verwendungszweck', private.verwendungszweck(v_l.id));
  end loop;

  insert into public.protokoll (tabelle, zeile_id, aktion, ereignis, kennung, gehandelt_von, gehandelt_als)
  values ('einzuege', p_einzug, 'ereignis', 'bankdatei_erzeugt',
          jsonb_build_object('anzahl', jsonb_array_length(v_liste), 'betrag_cent', v_e.summe_cent),
          private.handelnde_person(), private.anmeldung());

  return jsonb_build_object(
    'kopf', jsonb_build_object(
      'glaeubiger_name', private.einstellung_text('sepa.glaeubiger_name'),
      'glaeubiger_id', private.einstellung_text('sepa.glaeubiger_id'),
      'iban', private.einstellung_text('sepa.glaeubiger_iban'),
      'bic', coalesce(private.einstellung_text('sepa.glaeubiger_bic'), 'NOTPROVIDED'),
      'einzugstag', v_e.einzugstag,
      'pain_version', private.einstellung_text('sepa.pain_version'),
      'bezeichnung', v_e.bezeichnung,
      'nachrichtenkennung', 'TCM-' || upper(left(replace(v_e.id::text, '-', ''), 24)),
      'summe_cent', v_e.summe_cent,
      'anzahl', v_e.anzahl),
    'lastschriften', v_liste);
end;
$$;

/** Die Bankdatei ist erzeugt: Stand datei_erzeugt, Summe und Zahl müssen stimmen. */
create function public.einzug_datei_vermerken(p_einzug uuid, p_pfad text, p_summe_cent integer, p_anzahl integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_e    public.einzuege;
  v_pfad text := nullif(btrim(coalesce(p_pfad, '')), '');
begin
  perform private.pruefe_volle_rechte();
  v_e := private.einzug_im_stand(p_einzug, array['entwurf']::public.einzugsstand[]);
  if v_pfad is null or char_length(v_pfad) > 300 then
    raise exception 'Bitte den Pfad der Datei angeben.' using errcode = 'invalid_parameter_value';
  end if;
  if p_summe_cent is distinct from v_e.summe_cent or p_anzahl is distinct from v_e.anzahl then
    raise exception 'Die erzeugte Datei passt nicht zum Einzug: % Lastschriften über % stehen hier, gemeldet wurden % über %.',
      v_e.anzahl, private.euro(v_e.summe_cent), coalesce(p_anzahl::text, '?'),
      coalesce(private.euro(p_summe_cent), '?')
      using errcode = 'check_violation';
  end if;
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = v_pfad,
                             glaeubiger_id = private.einstellung_text('sepa.glaeubiger_id'),
                             pain_version = private.einstellung_text('sepa.pain_version')
   where id = p_einzug;
end;
$$;

/** Datei erzeugt, aber falsch: zurück in den Entwurf. Die Datei bleibt im Bucket. */
create function public.einzug_datei_verwerfen(p_einzug uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['datei_erzeugt']::public.einzugsstand[]);
  update public.einzuege set stand = 'entwurf', datei_pfad = null, glaeubiger_id = null, pain_version = null
   where id = p_einzug;
end;
$$;

/** Bei der Bank eingereicht: alle geplanten Lastschriften eingereicht. */
create function public.einzug_eingereicht(p_einzug uuid, p_am date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_am   date := coalesce(p_am, private.heute());
  v_l    uuid;
  v_name text;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['datei_erzeugt']::public.einzugsstand[]);
  if v_am > private.heute() then
    raise exception 'Der Tag des Einreichens darf nicht in der Zukunft liegen.' using errcode = 'invalid_parameter_value';
  end if;
  -- Wie beim Erzeugen der Datei: Seitdem kann ein Mandat gesperrt, erloschen
  -- oder ersetzt sein (dann nur eine Nachricht an die Verwaltung).
  select private.person_name(l.person_id) into v_name
  from public.lastschriften l join public.mandate m on m.id = l.mandat_id
  where l.einzug_id = p_einzug and l.stand = 'geplant' and m.stand <> 'aktiv'
  order by private.person_name(l.person_id) limit 1;
  if v_name is not null then
    raise exception 'Das Mandat von % ist nicht mehr gültig. Bitte die Lastschrift verwerfen.', v_name
      using errcode = 'check_violation';
  end if;

  update public.einzuege set stand = 'eingereicht', eingereicht_am = v_am where id = p_einzug;
  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'einzug_eingereicht', 'einzug_id', p_einzug)::text, true);
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'geplant' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'eingereicht');
  end loop;
  perform set_config('tcm.protokoll_sammel', '', true);
end;
$$;

/** Abbrechen vor dem Einreichen: alle Lastschriften verworfen, jede Person erfährt es. */
create function public.einzug_abbrechen(p_einzug uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
  v_l     uuid;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['entwurf', 'datei_erzeugt']::public.einzugsstand[]);
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now(), abbruch_grund = v_grund
   where id = p_einzug;
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'geplant' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'verworfen');
    perform private.lastschrift_entfaellt(v_l);
  end loop;
end;
$$;

/** "Bank hat die Datei abgelehnt": nur solange nichts eingezogen oder zurückgegeben ist. Keine Nachricht. */
create function public.einzug_abgelehnt(p_einzug uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
  v_l     uuid;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['eingereicht']::public.einzugsstand[]);
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from public.lastschriften where einzug_id = p_einzug and stand in ('eingezogen', 'zurueckgegeben')) then
    raise exception 'Das geht nicht mehr: Eine Lastschrift ist schon eingezogen oder zurückgegeben.'
      using errcode = 'check_violation';
  end if;

  update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now(), abbruch_grund = v_grund
   where id = p_einzug;
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'eingereicht' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'verworfen');
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.3 Rückgabe
-- ---------------------------------------------------------------------------

/**
 * Wendet eine Folge auf Forderungen an (7.3): bezahlt mit dem Weg, storniert
 * mit dem Grund "Rücklastschrift", erneut und melden ohne Buchung.
 */
create function private.rueckgabe_folge_anwenden(p_rueckgabe uuid, p_forderungen uuid[],
                                                 p_folge public.rueckgabefolge, p_weg public.zahlungsweg, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f uuid;
begin
  foreach v_f in array coalesce(p_forderungen, '{}'::uuid[]) loop
    if p_folge = 'bezahlt' then
      perform private.zahlung_buchen(v_f, (select betrag_cent from public.forderungen where id = v_f),
                                     p_weg, 'hand', private.heute(), 'Nach Rücklastschrift', null, p_rueckgabe);
    elsif p_folge = 'storniert' then
      perform private.forderung_stornieren(v_f,
        'Rücklastschrift');
    end if;
  end loop;
end;
$$;

/** Prüft den Weg für die Folge bezahlt. */
create function private.rueckgabe_weg_pruefen(p_folge public.rueckgabefolge, p_weg public.zahlungsweg)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_folge = 'bezahlt' and (p_weg is null or p_weg not in ('ueberweisung', 'bar')) then
    raise exception 'Bei der Folge „bezahlt“ bitte den Weg angeben: Überweisung oder bar.'
      using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/** Eine Rücklastschrift erfassen (7.3). */
create function public.rueckgabe_erfassen(p_lastschrift uuid, p_angaben jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_angaben  jsonb := coalesce(p_angaben, '{}'::jsonb);
  v_schl     text;
  v_l        public.lastschriften;
  v_e        public.einzuege;
  v_datum    date;
  v_grund    text;
  v_gebuehr  integer;
  v_folge    public.rueckgabefolge;
  v_weg      public.zahlungsweg;
  v_weiter   boolean;
  v_sperren  boolean;
  v_gf       uuid;
  v_gesperrt boolean := false;
  v_r        uuid;
  v_ford     uuid[];
  v_betrag   text;
begin
  perform private.pruefe_volle_rechte();

  if jsonb_typeof(v_angaben) <> 'object' then
    raise exception 'Die Angaben sind kein Objekt.' using errcode = 'invalid_parameter_value';
  end if;
  for v_schl in select jsonb_object_keys(v_angaben) loop
    if v_schl not in ('datum', 'grund', 'bankgebuehr_cent', 'folge', 'gebuehr_weitergeben', 'mandat_sperren', 'weg') then
      raise exception 'Unbekannte Angabe: %.', v_schl using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  begin
    v_datum   := coalesce((v_angaben ->> 'datum')::date, private.heute());
    v_gebuehr := coalesce((v_angaben ->> 'bankgebuehr_cent')::integer, 0);
    v_folge   := (v_angaben ->> 'folge')::public.rueckgabefolge;
    v_weg     := (v_angaben ->> 'weg')::public.zahlungsweg;
    v_weiter  := coalesce((v_angaben ->> 'gebuehr_weitergeben')::boolean, false);
    v_sperren := coalesce((v_angaben ->> 'mandat_sperren')::boolean, false);
  exception when invalid_text_representation or invalid_datetime_format or datetime_field_overflow
                 or numeric_value_out_of_range then
    raise exception 'Eine Angabe der Rückgabe ist ungültig.' using errcode = 'invalid_parameter_value';
  end;
  v_grund := nullif(btrim(coalesce(v_angaben ->> 'grund', '')), '');

  if v_folge is null then
    raise exception 'Bitte die Folge der Rückgabe wählen.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.rueckgabe_weg_pruefen(v_folge, v_weg);
  if v_gebuehr < 0 then
    raise exception 'Die Bankgebühr darf nicht negativ sein.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_l from public.lastschriften where id = p_lastschrift for update;
  if not found then
    raise exception 'Diese Lastschrift gibt es nicht.' using errcode = 'no_data_found';
  end if;
  -- 1.
  if v_l.stand not in ('eingereicht', 'eingezogen') then
    raise exception 'Zurückgeben lässt sich nur eine eingereichte oder eingezogene Lastschrift.'
      using errcode = 'check_violation';
  end if;
  select * into v_e from public.einzuege where id = v_l.einzug_id;
  if v_datum > private.heute() then
    raise exception 'Das Datum der Rückgabe darf nicht in der Zukunft liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_datum < v_e.eingereicht_am then
    raise exception 'Die Rückgabe kann nicht vor dem Einreichen am % liegen.', private.tag_text(v_e.eingereicht_am)
      using errcode = 'invalid_parameter_value';
  end if;

  select array_agg(x.forderung_id order by x.id) into v_ford
  from public.lastschrift_posten x where x.lastschrift_id = p_lastschrift and x.gilt;

  -- 4. Die Gebühr zuerst, damit die Rückgabe auf sie zeigt.
  if v_weiter and v_gebuehr > 0 then
    v_gf := private.forderung_anlegen(v_l.person_id, null, 'bankgebuehr', v_gebuehr,
                                      'Bankgebühr zur Rücklastschrift vom ' || private.tag_text(v_datum), null,
                                      private.heute());
  end if;

  -- 5. Sperre vor dem Anlegen, damit mandat_gesperrt stimmt. Nicht streng:
  -- Eine schon erzeugte Bankdatei mit diesem Mandat verhindert die
  -- Rückgabe nicht, die Verwaltung bekommt eine Nachricht.
  if v_sperren and exists (select 1 from public.mandate where id = v_l.mandat_id and stand = 'aktiv') then
    perform private.mandat_sperren(v_l.mandat_id, 'Rücklastschrift vom ' || private.tag_text(v_datum), false);
    v_gesperrt := true;
  end if;

  insert into public.rueckgaben (lastschrift_id, datum, grund, bankgebuehr_cent, gebuehr_forderung_id, folge,
                                 mandat_gesperrt, erfasst_von)
  values (p_lastschrift, v_datum, v_grund, v_gebuehr, v_gf, v_folge, v_gesperrt, private.handelnde_person())
  returning id into v_r;

  -- 2.
  perform private.lastschrift_schalten(p_lastschrift, 'zurueckgegeben');

  -- 3.
  perform private.rueckgabe_folge_anwenden(v_r, v_ford, v_folge, v_weg, v_grund);

  v_betrag := private.betrag_text(v_l.betrag_cent);
  if v_folge = 'erneut' then
    perform private.benachrichtigen(v_l.person_id, v_l.person_id, 'lastschrift_zurueck', 'Lastschrift kam zurück',
      format('Die Lastschrift über %s Euro vom %s kam zurück. Wir ziehen den Betrag mit dem nächsten Einzug erneut ein. Bitte sorge für Deckung.',
             v_betrag, private.tag_text(v_e.einzugstag)));
  elsif v_folge = 'melden' then
    perform private.benachrichtigen(v_l.person_id, v_l.person_id, 'lastschrift_zurueck', 'Lastschrift kam zurück',
      format('Die Lastschrift über %s Euro vom %s kam zurück. Der Vorstand meldet sich bei dir.',
             v_betrag, private.tag_text(v_e.einzugstag)));
  end if;

  return v_r;
end;
$$;

/** Eine Klärung auflösen: einmalig, wirkt auf alle Forderungen, die noch in Klärung sind. */
create function public.rueckgabe_aufloesen(p_id uuid, p_folge public.rueckgabefolge, p_weg public.zahlungsweg default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_r    public.rueckgaben;
  v_ford uuid[];
begin
  perform private.pruefe_volle_rechte();
  select * into v_r from public.rueckgaben where id = p_id for update;
  if not found then
    raise exception 'Diese Rückgabe gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_r.folge <> 'melden' then
    raise exception 'Auflösen lässt sich nur eine Rückgabe mit der Folge „melden“.' using errcode = 'check_violation';
  end if;
  if v_r.aufloesung is not null then
    raise exception 'Diese Rückgabe ist schon aufgelöst.' using errcode = 'check_violation';
  end if;
  if p_folge is null or p_folge = 'melden' then
    raise exception 'Aufgelöst wird mit erneut, bezahlt oder storniert.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.rueckgabe_weg_pruefen(p_folge, p_weg);

  select array_agg(x.forderung_id order by x.id) into v_ford
  from public.lastschrift_posten x
  where x.lastschrift_id = v_r.lastschrift_id and not x.herausgenommen
    and private.forderung_stand(x.forderung_id) = 'zur_klaerung';

  -- Erst die Auflösung, dann die Buchungen: So sind die Forderungen nicht
  -- mehr in Klärung, und Storno und Zahlung lösen nichts ein zweites Mal auf.
  update public.rueckgaben set aufloesung = p_folge, aufgeloest_am = now(), aufgeloest_von = private.handelnde_person()
   where id = p_id;
  perform private.rueckgabe_folge_anwenden(p_id, v_ford, p_folge, p_weg, v_r.grund);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.naechster_einzugstag() from public, anon, authenticated;
revoke execute on function public.einzug_vorschau(date, public.forderungsart[]) from public, anon, authenticated;
revoke execute on function public.einzug_vorbereiten(date, public.forderungsart[], text) from public, anon, authenticated;
revoke execute on function public.lastschrift_verwerfen(uuid) from public, anon, authenticated;
revoke execute on function public.einzug_datei_daten(uuid) from public, anon, authenticated;
revoke execute on function public.einzug_datei_vermerken(uuid, text, integer, integer) from public, anon, authenticated;
revoke execute on function public.einzug_datei_verwerfen(uuid) from public, anon, authenticated;
revoke execute on function public.einzug_eingereicht(uuid, date) from public, anon, authenticated;
revoke execute on function public.einzug_abbrechen(uuid, text) from public, anon, authenticated;
revoke execute on function public.einzug_abgelehnt(uuid, text) from public, anon, authenticated;
revoke execute on function public.rueckgabe_erfassen(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.rueckgabe_aufloesen(uuid, public.rueckgabefolge, public.zahlungsweg) from public, anon, authenticated;

-- Was Policies aufrufen (Pakete 1 und 3, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.naechster_einzugstag() to authenticated;
grant execute on function public.einzug_vorschau(date, public.forderungsart[]) to authenticated;
grant execute on function public.einzug_vorbereiten(date, public.forderungsart[], text) to authenticated;
grant execute on function public.lastschrift_verwerfen(uuid) to authenticated;
grant execute on function public.einzug_datei_daten(uuid) to authenticated;
grant execute on function public.einzug_datei_vermerken(uuid, text, integer, integer) to authenticated;
grant execute on function public.einzug_datei_verwerfen(uuid) to authenticated;
grant execute on function public.einzug_eingereicht(uuid, date) to authenticated;
grant execute on function public.einzug_abbrechen(uuid, text) to authenticated;
grant execute on function public.einzug_abgelehnt(uuid, text) to authenticated;
grant execute on function public.rueckgabe_erfassen(uuid, jsonb) to authenticated;
grant execute on function public.rueckgabe_aufloesen(uuid, public.rueckgabefolge, public.zahlungsweg) to authenticated;
