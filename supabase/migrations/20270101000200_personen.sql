-- ===========================================================================
-- Umbau Paket 1: Personen, Mitgliedschaften, Rollen, Vertretungen
--
-- Spezifikation: docs/umbau/01-grundlagen-personen-rechte.md, Abschnitt 2.
--
-- personen ersetzt members, ohne Stand: Ob jemand Mitglied ist, sagt die
-- laufende Mitgliedschaft. Eine Person darf ohne Anmeldung und ohne E-Mail-
-- Adresse sein (Kind ohne Zugang); mit Anmeldung ist die Adresse Pflicht.
-- mitgliedschaften ersetzt memberships, ebenfalls ohne Stand. rollen ersetzt
-- member_roles ohne die Rolle "Mitglied". vertretungen ist neu und ersetzt die
-- guardian_*-Spalten.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- personen (bisher members)
-- ---------------------------------------------------------------------------
create table public.personen (
  id                          uuid primary key default gen_random_uuid(),
  auth_user_id                uuid unique references auth.users (id) on delete set null,
  vorname                     text not null,
  nachname                    text not null,
  titel                       text,
  geschlecht                  public.geschlecht,
  anrede                      public.anrede,
  geburtsdatum                date,
  email                       extensions.citext,
  telefon                     text,
  mobil                       text,
  strasse                     text,
  plz                         text,
  ort                         text,
  land                        text,
  staatsangehoerigkeit        text,
  notfall_name                text,
  notfall_telefon             text,
  notfall_beziehung           text,
  lk                          text,
  nuliga_id                   text,
  eingeladen_am               timestamptz,
  onboarding_stammdaten_am    timestamptz,
  onboarding_abgeschlossen_am timestamptz,
  gesperrt_am                 timestamptz,
  gesperrt_von                uuid,
  zugang_pausiert_am          timestamptz,
  geloescht_am                timestamptz,
  ebusy_person_id             bigint unique,
  herkunft                    public.herkunft not null default 'app',
  importiert_am               timestamptz,
  import_hinweise             text,
  altdaten                    jsonb,
  angelegt_am                 timestamptz not null default now(),
  geaendert_am                timestamptz not null default now(),

  constraint personen_vorname_laenge check (btrim(vorname) <> '' and char_length(vorname) <= 100),
  constraint personen_nachname_laenge check (btrim(nachname) <> '' and char_length(nachname) <= 100),
  constraint personen_titel_laenge check (char_length(titel) <= 100),
  constraint personen_geburtsdatum_vergangen check (
    geburtsdatum is null or geburtsdatum <= (now() at time zone 'Europe/Berlin')::date),
  constraint personen_email_laenge check (email is null or (btrim(email::text) <> '' and char_length(email::text) <= 254)),
  constraint personen_email_bei_anmeldung check (auth_user_id is null or email is not null),
  constraint personen_telefon_laenge check (char_length(telefon) <= 50 and char_length(mobil) <= 50),
  constraint personen_adresse_laenge check (
    char_length(strasse) <= 200 and char_length(plz) <= 20 and char_length(ort) <= 200 and char_length(land) <= 100),
  constraint personen_staatsangehoerigkeit_format check (
    staatsangehoerigkeit is null or staatsangehoerigkeit ~ '^[A-Z]{2}$'),
  constraint personen_notfall_laenge check (
    char_length(notfall_name) <= 100 and char_length(notfall_telefon) <= 50 and char_length(notfall_beziehung) <= 100),
  constraint personen_notfall_paarweise check (notfall_telefon is null or notfall_name is not null),
  constraint personen_lk_laenge check (char_length(lk) <= 20),
  constraint personen_nuliga_id_laenge check (char_length(nuliga_id) <= 40),
  constraint personen_import_hinweise_laenge check (char_length(import_hinweise) <= 2000)
);

comment on table public.personen is
  'Eine Person: Mitglied, Elternteil oder ehemaliges Mitglied. Kein Stand; Mitglied ist, wer eine laufende Mitgliedschaft hat. Clients schreiben nicht direkt, sondern über RPCs.';
comment on column public.personen.auth_user_id is
  'Anmeldung der Person. Leer bei einem Kind ohne eigenen Zugang.';
comment on column public.personen.email is
  'Leer erlaubt; Pflicht, sobald eine Anmeldung verknüpft ist. Eine bestätigte neue Adresse in auth.users übernimmt der Trigger private.email_uebernehmen().';
comment on column public.personen.gesperrt_am is
  'Sperre durch den Vorstand. Ersetzt den früheren Stand "archiviert" und login_disabled_at.';
comment on column public.personen.zugang_pausiert_am is
  'Der Elternteil hat den Zugang des Kindes gesperrt (Paket 2).';
comment on column public.personen.geloescht_am is
  'Gesetzt durch "Konto löschen" (Paket 2).';

create unique index personen_email_key on public.personen (email) where email is not null;
create unique index personen_nuliga_id_key on public.personen (nuliga_id) where nuliga_id is not null;
create index personen_name_idx on public.personen (lower(nachname), lower(vorname));
create index personen_vorname_trgm_idx on public.personen using gin (vorname extensions.gin_trgm_ops);
create index personen_nachname_trgm_idx on public.personen using gin (nachname extensions.gin_trgm_ops);
create index personen_gesperrt_von_idx on public.personen (gesperrt_von);

alter table public.personen
  add constraint personen_gesperrt_von_fkey
  foreign key (gesperrt_von) references public.personen (id) on delete set null;

create trigger personen_geaendert_am
  before update on public.personen
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger personen_protokollieren
  after insert or update or delete on public.personen
  for each row execute function private.protokollieren(
    'id', 'geaendert_am,altdaten,import_hinweise', 'vorname,nachname');

alter table public.personen enable row level security;

-- Die Verweise aus den Grundlagen, jetzt wo es personen gibt.
alter table public.einstellungen
  add constraint einstellungen_geaendert_von_fkey
  foreign key (geaendert_von) references public.personen (id) on delete set null;
alter table public.benachrichtigungen
  add constraint benachrichtigungen_empfaenger_id_fkey
  foreign key (empfaenger_id) references public.personen (id) on delete cascade;
alter table public.benachrichtigungen
  add constraint benachrichtigungen_betrifft_id_fkey
  foreign key (betrifft_id) references public.personen (id) on delete set null;
alter table public.protokoll
  add constraint protokoll_gehandelt_von_fkey
  foreign key (gehandelt_von) references public.personen (id) on delete set null;

-- ---------------------------------------------------------------------------
-- mitgliedschaften (bisher memberships)
-- ---------------------------------------------------------------------------
create table public.mitgliedschaften (
  id                        uuid primary key default gen_random_uuid(),
  person_id                 uuid not null references public.personen (id) on delete restrict,
  nummer                    text not null unique,
  beginn                    date not null,
  ende                      date,
  gekuendigt_am             timestamptz,
  kuendigung_grund          text,
  kuendigung_bestaetigt_am  timestamptz,
  kuendigung_bestaetigt_von uuid references public.personen (id) on delete set null,
  spielrecht                public.spielrecht not null default 'keins',
  spielrecht_seit           date,
  schluessel                boolean not null default false,
  pfand_erledigt_am         timestamptz,
  zahler_id                 uuid references public.personen (id) on delete restrict,
  beitragsgemeinschaft_id   uuid,
  ebusy_id                  bigint unique,
  herkunft                  public.herkunft not null default 'app',
  importiert_am             timestamptz,
  import_hinweise           text,
  altdaten                  jsonb,
  notizen                   text,
  angelegt_am               timestamptz not null default now(),
  geaendert_am              timestamptz not null default now(),

  constraint mitgliedschaften_nummer_laenge check (btrim(nummer) <> '' and char_length(nummer) <= 20),
  constraint mitgliedschaften_zeitraum check (ende is null or ende >= beginn),
  constraint mitgliedschaften_kuendigung_grund_laenge check (char_length(kuendigung_grund) <= 500),
  constraint mitgliedschaften_zahler_nicht_selbst check (zahler_id <> person_id),
  constraint mitgliedschaften_import_hinweise_laenge check (char_length(import_hinweise) <= 2000),
  constraint mitgliedschaften_notizen_laenge check (char_length(notizen) <= 2000),
  -- Je Person überschneiden sich keine zwei Mitgliedschaften. Ein
  -- Wiedereintritt nach dem Ende ist eine neue Zeile.
  constraint mitgliedschaften_ohne_ueberschneidung exclude using gist (
    person_id with =,
    daterange(beginn, coalesce(ende, 'infinity'::date), '[]') with &&)
);

comment on table public.mitgliedschaften is
  'Mitgliedschaft mit Nummer und Zeitraum. Kein Stand: Sie läuft an einem Tag, wenn beginn <= tag und (ende leer oder ende >= tag). Eine Person kann nacheinander mehrere haben.';
comment on column public.mitgliedschaften.ende is 'Letzter Tag der Mitgliedschaft.';
comment on column public.mitgliedschaften.zahler_id is
  'Wer die Forderungen dieser Mitgliedschaft zahlt. Leer: die Person selbst.';
comment on column public.mitgliedschaften.beitragsgemeinschaft_id is
  'Paar, später Familie. Der Fremdschlüssel kommt in Paket 3.';
comment on column public.mitgliedschaften.schluessel is
  'Schlüsselpfand ja/nein. Die Logik kommt in Paket 3.';

create index mitgliedschaften_zahler_idx on public.mitgliedschaften (zahler_id) where zahler_id is not null;
create index mitgliedschaften_kuendigung_bestaetigt_von_idx on public.mitgliedschaften (kuendigung_bestaetigt_von);

create trigger mitgliedschaften_geaendert_am
  before update on public.mitgliedschaften
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger mitgliedschaften_protokollieren
  after insert or update or delete on public.mitgliedschaften
  for each row execute function private.protokollieren(
    'person_id', 'geaendert_am,altdaten,import_hinweise,notizen', 'nummer');

alter table public.mitgliedschaften enable row level security;

-- ---------------------------------------------------------------------------
-- rollen (bisher member_roles)
-- ---------------------------------------------------------------------------
create table public.rollen (
  person_id   uuid not null references public.personen (id) on delete cascade,
  rolle       public.rolle not null,
  erteilt_am  timestamptz not null default now(),
  erteilt_von uuid references public.personen (id) on delete set null,
  primary key (person_id, rolle)
);

comment on table public.rollen is
  'Rollen über das Mitglied hinaus. Sie wirken nur, solange die Person eine laufende Mitgliedschaft hat (private.hat_rolle).';

create index rollen_rolle_idx on public.rollen (rolle);
create index rollen_erteilt_von_idx on public.rollen (erteilt_von);

create trigger rollen_protokollieren
  after insert or update or delete on public.rollen
  for each row execute function private.protokollieren('person_id', '', 'rolle');

alter table public.rollen enable row level security;

-- ---------------------------------------------------------------------------
-- vertretungen (neu, ersetzt guardian_*)
-- ---------------------------------------------------------------------------
create table public.vertretungen (
  id            uuid primary key default gen_random_uuid(),
  vertreter_id  uuid not null references public.personen (id) on delete restrict,
  vertretene_id uuid not null references public.personen (id) on delete restrict,
  art           public.vertretungsart not null default 'erziehungsberechtigt',
  gueltig_bis   date not null,
  beendet_am    timestamptz,
  beendet_von   uuid references public.personen (id) on delete set null,
  angelegt_am   timestamptz not null default now(),
  angelegt_von  uuid references public.personen (id) on delete set null,
  constraint vertretungen_nicht_selbst check (vertretene_id <> vertreter_id)
);

comment on table public.vertretungen is
  'Elternteil handelt für ein Kind. Gültig, solange beendet_am leer ist und heute vor gueltig_bis liegt. Anlegen und Wechseln kommen in Paket 2.';
comment on column public.vertretungen.gueltig_bis is
  '18. Geburtstag der vertretenen Person, erster Tag ohne Vertretung. Der Trigger personen_vertretung_nachfuehren folgt dem Geburtsdatum.';

-- Je vertretener Person höchstens eine nicht beendete Vertretung.
create unique index vertretungen_eine_je_person on public.vertretungen (vertretene_id) where beendet_am is null;
create index vertretungen_vertreter_idx on public.vertretungen (vertreter_id);
create index vertretungen_beendet_von_idx on public.vertretungen (beendet_von);
create index vertretungen_angelegt_von_idx on public.vertretungen (angelegt_von);

create trigger vertretungen_protokollieren
  after insert or update or delete on public.vertretungen
  for each row execute function private.protokollieren('vertretene_id', '', 'vertreter_id,gueltig_bis');

alter table public.vertretungen enable row level security;

/**
 * Führt gueltig_bis offener Vertretungen nach, wenn sich das Geburtsdatum der
 * vertretenen Person ändert. Ohne Geburtsdatum bleibt der bisherige Wert.
 * Ein späteres Geburtsdatum verlängert die Vertretung auch. Das ist gewollt
 * (Entscheidung Lucas, 08.12.2026): Die Kontrolle ist die Meldung an alle
 * mit vollen Rechten aus person_aendern.
 */
create function private.vertretung_nachfuehren()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.geburtsdatum is not null then
    update public.vertretungen v
       set gueltig_bis = (new.geburtsdatum + interval '18 years')::date
     where v.vertretene_id = new.id
       and v.beendet_am is null
       and v.gueltig_bis is distinct from (new.geburtsdatum + interval '18 years')::date;
  end if;
  return null;
end;
$$;

revoke execute on function private.vertretung_nachfuehren() from public, anon, authenticated;

create trigger personen_vertretung_nachfuehren
  after update of geburtsdatum on public.personen
  for each row
  when (old.geburtsdatum is distinct from new.geburtsdatum)
  execute function private.vertretung_nachfuehren();

-- ---------------------------------------------------------------------------
-- Hilfsfunktionen zu Personen
-- ---------------------------------------------------------------------------

/** Nächste freie Mitgliedsnummer (bisher next_membership_number). */
create function private.naechste_mitgliedsnummer()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max integer;
begin
  perform pg_advisory_xact_lock(hashtext('mitgliedsnummer'));

  select coalesce(max(nummer::integer), 0) into v_max
  from public.mitgliedschaften
  where nummer ~ '^[0-9]{1,9}$';

  return (v_max + 1)::text;
end;
$$;

revoke execute on function private.naechste_mitgliedsnummer() from public, anon, authenticated;

/** Anzeigename einer Person für Nachrichten (bisher member_label). */
create function private.person_name(p_person uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select nullif(btrim(coalesce(p.vorname, '') || ' ' || coalesce(p.nachname, '')), '')
       from public.personen p where p.id = p_person),
    'Eine Person');
$$;

revoke execute on function private.person_name(uuid) from public, anon, authenticated;

/**
 * Übernimmt eine bestätigte neue E-Mail-Adresse aus auth.users in personen.
 * Supabase Auth schreibt auth.users.email erst, wenn die neue Adresse
 * bestätigt ist; bis dahin steht sie in email_change.
 */
create function private.email_uebernehmen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.email is not null and new.email is distinct from old.email then
    update public.personen p
       set email = lower(new.email)::extensions.citext
     where p.auth_user_id = new.id
       and p.email is distinct from lower(new.email)::extensions.citext;
  end if;
  return null;
end;
$$;

revoke execute on function private.email_uebernehmen() from public, anon, authenticated;

create trigger personen_email_uebernehmen
  after update of email on auth.users
  for each row execute function private.email_uebernehmen();
