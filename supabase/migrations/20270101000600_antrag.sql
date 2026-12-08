-- ===========================================================================
-- Umbau Paket 2: Mitgliedsantrag
--
-- Spezifikation: docs/umbau/02-antrag-onboarding-lebenslauf.md, Abschnitte
-- 2.5, 2.6 und 4.
--
--   mitgliedsantraege   bisher membership_applications, nur noch der Kopf:
--                       Antragsteller, Bestätigung, Schutz gegen Missbrauch
--   antragspersonen     neu: jede Person des Antrags eine Zeile, auch der
--                       Elternteil, der selbst nicht Mitglied wird
--
--   aus dem Formular    antrag_beginnen, antrag_mail_freigeben (service_role),
--                       antrag_bestaetigung_stand, antrag_bestaetigen (anon)
--   aus dem Konto       antrag_aus_konto, meine_antraege, antrag_zurueckziehen
--   Verwaltung          antraege_uebersicht, antrag_akte,
--                       antragsperson_annehmen, antragsperson_ablehnen,
--                       antrag_als_spam, zugang_protokollieren
--   Läufe               private.unbestaetigte_antraege_loeschen (stündlich),
--                       private.antraege_aufraeumen_lauf (monatlich)
--
-- antragsperson_annehmen ruft private.onboarding_schritte auf, die erst in
-- 20270101000700_onboarding.sql entsteht. PL/pgSQL löst Namen beim Aufruf
-- auf, nicht beim Anlegen.
--
-- Die Einstellung antrag.personen_hoechstens entsteht hier und nicht mit den
-- übrigen Einstellungen in 20270101000800_lebenslauf.sql, weil
-- antrag_beginnen sie braucht.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_cron;

create type public.antragsstand as enum ('neu', 'angenommen', 'abgelehnt');

-- ---------------------------------------------------------------------------
-- Pfeffer für den IP-Hash (wie bisher)
--
-- Eine bloße Prüfsumme der IP-Adresse wäre in Minuten rückrechenbar. Mit
-- einem geheimen Zusatz aus dem Vault ist sie das nicht. Gebraucht wird der
-- Hash nur, um mehrere Zusendungen derselben Herkunft zu erkennen.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'ip_hash_pepper') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'base64'),
      'ip_hash_pepper',
      'Zusatz für den IP-Hash der Mitgliedsanträge');
  end if;
end $$;

insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('antrag.personen_hoechstens', '8'::jsonb, 'ganzzahl',
   'Personen je Mitgliedsantrag',
   'So viele Personen darf ein Antrag höchstens nennen, den Antragsteller eingeschlossen.'),
  ('antrag.spam_tage', '30'::jsonb, 'ganzzahl',
   'Spam löschen nach Tagen',
   'So viele Tage nach der Markierung als Spam löscht der monatliche Lauf den Antrag samt Protokoll.'),
  ('antrag.abgelehnt_monate', '12'::jsonb, 'ganzzahl',
   'Abgelehnte Anträge löschen nach Monaten',
   'So viele Monate nach der letzten Entscheidung löscht der monatliche Lauf Anträge, deren Personen alle abgelehnt sind, samt Protokoll.');

-- ---------------------------------------------------------------------------
-- 2.5 mitgliedsantraege (bisher membership_applications)
-- ---------------------------------------------------------------------------
create table public.mitgliedsantraege (
  id               uuid primary key default gen_random_uuid(),
  email            extensions.citext not null,
  antragsteller_id uuid references public.personen (id) on delete set null,
  nachricht        text,
  eingegangen_am   timestamptz not null default now(),
  bestaetigt_am    timestamptz,
  token_hash       text unique,
  mail_gesendet_am timestamptz,
  mails            smallint not null default 0,
  spam_am          timestamptz,
  spam_von         uuid references public.personen (id) on delete set null,
  ip_hash          text,
  user_agent       text,
  offen            boolean not null default true,
  constraint mitgliedsantraege_email_laenge check (btrim(email::text) <> '' and char_length(email::text) <= 254),
  constraint mitgliedsantraege_nachricht_laenge check (char_length(nachricht) <= 2000),
  constraint mitgliedsantraege_user_agent_laenge check (char_length(user_agent) <= 300),
  constraint mitgliedsantraege_ip_hash_laenge check (char_length(ip_hash) <= 128),
  constraint mitgliedsantraege_mails_nicht_negativ check (mails >= 0)
);

comment on table public.mitgliedsantraege is
  'Kopf eines Mitgliedsantrags. Die Personen stehen in antragspersonen. Die Verwaltung sieht nur bestätigte Anträge.';
comment on column public.mitgliedsantraege.token_hash is
  'SHA-256 des Bestätigungstokens als Hex. Das Token selbst wird nirgends abgelegt.';
comment on column public.mitgliedsantraege.offen is
  'Kein Spam und mindestens eine Person, die Mitglied werden soll, mit Stand neu. Geführt von Triggern, Grundlage des eindeutigen Index auf email.';

-- Je Adresse höchstens ein offener Antrag.
create unique index mitgliedsantraege_offen_je_email on public.mitgliedsantraege (email) where offen;
create index mitgliedsantraege_antragsteller_idx on public.mitgliedsantraege (antragsteller_id);
create index mitgliedsantraege_spam_von_idx on public.mitgliedsantraege (spam_von);
create index mitgliedsantraege_ip_idx on public.mitgliedsantraege (ip_hash, eingegangen_am);
create index mitgliedsantraege_bestaetigt_idx on public.mitgliedsantraege (bestaetigt_am);

-- Im Protokoll nur, was die Verwaltung entscheidet: Spam und Antragsteller.
-- Was Besucher im Formular tun, gehört nicht hinein (Modus fremd).
create trigger mitgliedsantraege_protokollieren
  after insert or update or delete on public.mitgliedsantraege
  for each row execute function private.protokollieren(
    'antragsteller_id', '=spam_am,antragsteller_id', '', 'fremd');

alter table public.mitgliedsantraege enable row level security;

-- ---------------------------------------------------------------------------
-- 2.6 antragspersonen (neu)
-- ---------------------------------------------------------------------------
create table public.antragspersonen (
  id                         uuid primary key default gen_random_uuid(),
  antrag_id                  uuid not null references public.mitgliedsantraege (id) on delete cascade,
  ist_antragsteller          boolean not null default false,
  wird_mitglied              boolean not null default true,
  person_id                  uuid references public.personen (id) on delete set null,
  vorname                    text not null,
  nachname                   text not null,
  titel                      text,
  geschlecht                 public.geschlecht,
  anrede                     public.anrede,
  -- Pflicht im Antrag (geprüft in den RPCs). In der Tabelle darf es leer
  -- sein, weil "Konto löschen" die Personendaten leert.
  geburtsdatum               date,
  email                      extensions.citext,
  telefon                    text,
  mobil                      text,
  strasse                    text,
  plz                        text,
  ort                        text,
  land                       text,
  gewuenschte_beitragsart_id uuid,
  moegliches_duplikat        boolean not null default false,
  stand                      public.antragsstand not null default 'neu',
  entschieden_am             timestamptz,
  entschieden_von            uuid references public.personen (id) on delete set null,
  hinweis                    text,
  mitgliedschaft_id          uuid references public.mitgliedschaften (id) on delete set null,
  angelegt_am                timestamptz not null default now(),
  constraint antragspersonen_nur_antragsteller_ohne_mitgliedschaft check (wird_mitglied or ist_antragsteller),
  constraint antragspersonen_vorname_laenge check (btrim(vorname) <> '' and char_length(vorname) <= 100),
  constraint antragspersonen_nachname_laenge check (btrim(nachname) <> '' and char_length(nachname) <= 100),
  constraint antragspersonen_titel_laenge check (char_length(titel) <= 100),
  constraint antragspersonen_geburtsdatum_vergangen check (
    geburtsdatum is null or geburtsdatum <= (now() at time zone 'Europe/Berlin')::date),
  constraint antragspersonen_geburtsdatum_plausibel check (
    geburtsdatum is null or geburtsdatum >= (now() at time zone 'Europe/Berlin')::date - interval '120 years'),
  constraint antragspersonen_email_laenge check (email is null or (btrim(email::text) <> '' and char_length(email::text) <= 254)),
  constraint antragspersonen_telefon_laenge check (char_length(telefon) <= 50 and char_length(mobil) <= 50),
  constraint antragspersonen_adresse_laenge check (
    char_length(strasse) <= 200 and char_length(plz) <= 20 and char_length(ort) <= 200 and char_length(land) <= 100),
  constraint antragspersonen_hinweis_laenge check (char_length(hinweis) <= 500)
);

comment on table public.antragspersonen is
  'Je Person eines Antrags eine Zeile. Entschieden wird je Person. Die Zeile des Antragstellers ohne Mitgliedschaft wird nicht entschieden, sondern mit der ersten Annahme angenommen.';
comment on column public.antragspersonen.gewuenschte_beitragsart_id is
  'Der Fremdschlüssel auf die Beitragsarten kommt in Paket 3.';

create unique index antragspersonen_ein_antragsteller on public.antragspersonen (antrag_id) where ist_antragsteller;
create index antragspersonen_antrag_idx on public.antragspersonen (antrag_id);
create index antragspersonen_person_idx on public.antragspersonen (person_id);
create index antragspersonen_mitgliedschaft_idx on public.antragspersonen (mitgliedschaft_id);
create index antragspersonen_entschieden_von_idx on public.antragspersonen (entschieden_von);

-- Im Protokoll die Entscheidung, nicht die Angaben aus dem Formular.
create trigger antragspersonen_protokollieren
  after insert or update or delete on public.antragspersonen
  for each row execute function private.protokollieren(
    'person_id', '=stand,entschieden_am,entschieden_von,person_id,mitgliedschaft_id',
    'vorname,nachname', 'fremd');

alter table public.antragspersonen enable row level security;

-- ---------------------------------------------------------------------------
-- "offen" nachführen
-- ---------------------------------------------------------------------------

/** Berechnet offen für einen Antrag neu. */
create function private.antrag_offen_nachfuehren(p_antrag uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.mitgliedsantraege a
     set offen = a.spam_am is null
                 and exists (select 1 from public.antragspersonen p
                              where p.antrag_id = a.id and p.wird_mitglied and p.stand = 'neu')
   where a.id = p_antrag
     and a.offen is distinct from (
           a.spam_am is null
           and exists (select 1 from public.antragspersonen p
                        where p.antrag_id = a.id and p.wird_mitglied and p.stand = 'neu'));
$$;

create function private.antragspersonen_offen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP in ('UPDATE', 'DELETE') then
    perform private.antrag_offen_nachfuehren(old.antrag_id);
  end if;
  if TG_OP in ('INSERT', 'UPDATE') and (TG_OP = 'INSERT' or new.antrag_id <> old.antrag_id) then
    perform private.antrag_offen_nachfuehren(new.antrag_id);
  end if;
  return null;
end;
$$;

create trigger antragspersonen_offen
  after insert or update of stand, wird_mitglied, antrag_id or delete on public.antragspersonen
  for each row execute function private.antragspersonen_offen();

create function private.antrag_spam_offen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.antrag_offen_nachfuehren(new.id);
  return null;
end;
$$;

create trigger mitgliedsantraege_spam_offen
  after update of spam_am on public.mitgliedsantraege
  for each row
  when (old.spam_am is distinct from new.spam_am)
  execute function private.antrag_spam_offen();

-- ---------------------------------------------------------------------------
-- Hilfsfunktionen
-- ---------------------------------------------------------------------------

/** HMAC der IP-Adresse mit dem Pfeffer aus dem Vault (bisher private.hash_ip). */
create function private.ip_hash(p_ip text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pfeffer text;
begin
  if p_ip is null or btrim(p_ip) = '' then return null; end if;

  select s.decrypted_secret into v_pfeffer
  from vault.decrypted_secrets s where s.name = 'ip_hash_pepper';

  if v_pfeffer is null then return null; end if;

  return encode(extensions.hmac(btrim(p_ip), v_pfeffer, 'sha256'), 'hex');
end;
$$;

/** Anrede aus dem Geschlecht: divers ergibt keine. */
create function private.anrede_aus_geschlecht(p_geschlecht public.geschlecht)
returns public.anrede
language sql
immutable
set search_path = ''
as $$
  select case p_geschlecht
    when 'weiblich'  then 'frau'::public.anrede
    when 'maennlich' then 'herr'::public.anrede
    when 'divers'    then 'keine'::public.anrede
  end;
$$;

/** Welche Stammdaten fehlen (wie heute): Geburtsdatum, Geschlecht, Adresse, Telefon. */
create function private.fehlende_stammdaten(
  p_geburtsdatum date, p_geschlecht public.geschlecht,
  p_strasse text, p_plz text, p_ort text, p_telefon text, p_mobil text
)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array_remove(array[
    case when p_geburtsdatum is null then 'Geburtsdatum' end,
    case when p_geschlecht is null then 'Geschlecht' end,
    case when btrim(coalesce(p_strasse, '')) = '' then 'Straße' end,
    case when btrim(coalesce(p_plz, '')) = '' then 'PLZ' end,
    case when btrim(coalesce(p_ort, '')) = '' then 'Ort' end,
    case when btrim(coalesce(p_telefon, '')) = '' and btrim(coalesce(p_mobil, '')) = ''
         then 'Telefon' end
  ], null);
$$;

/** Eine Ganzzahl aus den Einstellungen, sonst die Vorgabe. */
create function private.einstellung_zahl(p_schluessel text, p_vorgabe integer)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select case when jsonb_typeof(e.wert) = 'number' then (e.wert #>> '{}')::integer end
       from public.einstellungen e where e.schluessel = p_schluessel),
    p_vorgabe);
$$;

/** Ist jemand mit diesem Geburtsdatum am Tag p_tag volljährig? */
create function private.volljaehrig_am(p_geburtsdatum date, p_tag date default private.heute())
returns boolean
language sql
stable
set search_path = ''
as $$
  select p_geburtsdatum is not null and (p_geburtsdatum + interval '18 years')::date <= p_tag;
$$;

/** Stand einer Person zur Mitgliedschaft, wie in personen_uebersicht. */
create function private.mitgliedsstand(p_person uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select case
             when m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute()) then 'mitglied'
             when m.beginn > private.heute() then 'kuenftig'
             else 'ausgetreten'
           end
    from public.mitgliedschaften m
    where m.person_id = p_person
    order by (m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute())) desc,
             m.beginn desc
    limit 1), 'ohne_mitgliedschaft');
$$;

/** Meldet einen Fehler zu einer Person des Antrags, mit ihrem Namen davor, wenn es mehrere gibt. */
create function private.antrag_fehler(p_praefix text, p_meldung text, p_errcode text default 'invalid_parameter_value')
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  raise exception '%', coalesce(p_praefix || ': ', '') || p_meldung using errcode = p_errcode;
end;
$$;

/**
 * Prüft eine Person aus p_daten: nur erlaubte Schlüssel, Werte als Text
 * (ist_antragsteller und wird_mitglied als Wahrheitswert), getrimmt, leer
 * wird null, E-Mail-Adresse klein. Liefert die bereinigte Person.
 */
create function private.antragsperson_eingabe(p_eintrag jsonb, p_erlaubt text[], p_praefix text)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_feld text;
  v_wert jsonb;
  v_text text;
  v_neu  jsonb := '{}'::jsonb;
begin
  if p_eintrag is null or jsonb_typeof(p_eintrag) <> 'object' then
    perform private.antrag_fehler(p_praefix, 'Die Angaben zur Person sind ungültig.');
  end if;

  for v_feld, v_wert in select e.key, e.value from jsonb_each(p_eintrag) e loop
    if not (v_feld = any (p_erlaubt)) then
      perform private.antrag_fehler(p_praefix, format('Unbekanntes Feld: %s.', v_feld));
    end if;

    if v_feld in ('ist_antragsteller', 'wird_mitglied') then
      if jsonb_typeof(v_wert) <> 'boolean' then
        perform private.antrag_fehler(p_praefix, format('Das Feld %s braucht ja oder nein.', v_feld));
      end if;
      v_neu := v_neu || jsonb_build_object(v_feld, v_wert);
      continue;
    end if;

    if jsonb_typeof(v_wert) not in ('string', 'null') then
      perform private.antrag_fehler(p_praefix, format('Das Feld %s braucht einen Text.', v_feld));
    end if;

    v_text := nullif(btrim(v_wert #>> '{}'), '');
    if v_feld = 'email' then
      v_text := lower(v_text);
    end if;
    v_neu := v_neu || jsonb_build_object(v_feld, v_text);
  end loop;

  return v_neu;
end;
$$;

/**
 * Regeln 4, 6 (Format) und 7 für eine neue Person des Antrags: Namen,
 * Geburtsdatum, Geschlecht, E-Mail-Format, Anrede. Liefert die Person mit
 * gesetzter Anrede.
 */
create function private.antragsperson_pruefen(p_p jsonb, p_praefix text)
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
  end if;

  return p_p || jsonb_build_object('anrede', coalesce(v_anrede, private.anrede_aus_geschlecht(v_geschlecht)));
end;
$$;

/** Name für Meldungen zu einer Person aus p_daten. */
create function private.antragsperson_praefix(p_p jsonb, p_nr integer, p_mehrere boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_mehrere then
    coalesce(nullif(btrim(coalesce(p_p ->> 'vorname', '') || ' ' || coalesce(p_p ->> 'nachname', '')), ''),
             'Person ' || p_nr) end;
$$;

/** Gibt es schon eine Person mit dieser E-Mail-Adresse oder mit Name und Geburtsdatum? */
create function private.moegliches_duplikat(p_p jsonb)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.personen x
    where x.geloescht_am is null
      and ((p_p ->> 'email' is not null and x.email = (p_p ->> 'email')::extensions.citext)
           or (lower(x.vorname) = lower(p_p ->> 'vorname')
               and lower(x.nachname) = lower(p_p ->> 'nachname')
               and x.geburtsdatum = (p_p ->> 'geburtsdatum')::date)));
$$;

/** Legt eine geprüfte Person des Antrags als Zeile an. */
create function private.antragsperson_anlegen(p_antrag uuid, p_p jsonb, p_person uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.antragspersonen (
    antrag_id, ist_antragsteller, wird_mitglied, person_id,
    vorname, nachname, titel, geschlecht, anrede, geburtsdatum, email,
    telefon, mobil, strasse, plz, ort, land, gewuenschte_beitragsart_id, moegliches_duplikat
  ) values (
    p_antrag,
    coalesce((p_p ->> 'ist_antragsteller')::boolean, false),
    coalesce((p_p ->> 'wird_mitglied')::boolean, true),
    p_person,
    p_p ->> 'vorname', p_p ->> 'nachname', p_p ->> 'titel',
    (p_p ->> 'geschlecht')::public.geschlecht, (p_p ->> 'anrede')::public.anrede,
    (p_p ->> 'geburtsdatum')::date, (p_p ->> 'email')::extensions.citext,
    p_p ->> 'telefon', p_p ->> 'mobil', p_p ->> 'strasse', p_p ->> 'plz', p_p ->> 'ort', p_p ->> 'land',
    (p_p ->> 'gewuenschte_beitragsart_id')::uuid,
    p_person is null and private.moegliches_duplikat(p_p)
  )
  returning id into v_id;
  return v_id;
end;
$$;

/** Benachrichtigt alle, die volle Rechte ausüben können, über einen neuen Antrag. */
create function private.antrag_neu_melden(p_antrag uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_empfaenger uuid;
begin
  -- Ohne Namen (Entscheidung Lucas zu PR #216, Frage 1): Die Nachricht
  -- hängt an keiner Person und bliebe sonst nach "Konto löschen" stehen.
  for v_empfaenger in select distinct v.person_id from private.personen_mit_vollen_rechten() v loop
    perform private.benachrichtigen(v_empfaenger, null, 'antrag_neu', 'Neuer Mitgliedsantrag',
      'Ein neuer Mitgliedsantrag ist eingegangen.');
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.1 Aus dem Formular
-- ---------------------------------------------------------------------------

/**
 * Nimmt das Formular an (nur service_role, über die Edge Function). Legt den
 * Antrag unbestätigt an und liefert das Token für den Link in der Mail.
 *
 * Kein Ergebnis (keine Zeile) heißt: still ausgestiegen, es geht keine Mail
 * hinaus. Das verrät nicht, ob es zur Adresse schon einen Antrag gibt.
 */
create function public.antrag_beginnen(p_daten jsonb, p_ip text default null, p_user_agent text default null)
returns table (antrag_id uuid, email text, vorname text, token text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_erlaubt constant text[] := array[
    'ist_antragsteller', 'wird_mitglied', 'vorname', 'nachname', 'titel', 'geschlecht', 'anrede',
    'geburtsdatum', 'email', 'telefon', 'mobil', 'strasse', 'plz', 'ort', 'land',
    'gewuenschte_beitragsart_id'];
  v_feld      text;
  v_personen  jsonb;
  v_liste     jsonb[] := '{}';
  v_p         jsonb;
  v_a         jsonb;
  v_nr        integer;
  v_anzahl    integer;
  v_mehrere   boolean;
  v_praefix   text;
  v_hoechstens integer := private.einstellung_zahl('antrag.personen_hoechstens', 8);
  v_fehlt     text[];
  v_emails    text[] := '{}';
  v_minder    boolean := false;
  v_nachricht text;
  v_ip        text := private.ip_hash(p_ip);
  v_email     extensions.citext;
  v_offen     public.mitgliedsantraege;
  v_token     text := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash      text;
  v_id        uuid;
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Antragsdienst.' using errcode = 'insufficient_privilege';
  end if;

  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');

  if p_daten is null or jsonb_typeof(p_daten) <> 'object' then
    raise exception 'Die Angaben fehlen.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(p_daten) loop
    if v_feld not in ('nachricht', 'personen') then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  if jsonb_typeof(p_daten -> 'nachricht') not in ('string', 'null') then
    raise exception 'Die Nachricht braucht einen Text.' using errcode = 'invalid_parameter_value';
  end if;
  v_nachricht := nullif(btrim(coalesce(p_daten ->> 'nachricht', '')), '');
  if char_length(v_nachricht) > 2000 then
    raise exception 'Die Nachricht darf höchstens 2000 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  -- Regel 1: Zahl der Personen, genau ein Antragsteller.
  v_personen := p_daten -> 'personen';
  if v_personen is null or jsonb_typeof(v_personen) <> 'array' or jsonb_array_length(v_personen) = 0 then
    raise exception 'Bitte mindestens eine Person angeben.' using errcode = 'invalid_parameter_value';
  end if;
  v_anzahl := jsonb_array_length(v_personen);
  if v_anzahl > v_hoechstens then
    raise exception 'Ein Antrag nennt höchstens % Personen.', v_hoechstens using errcode = 'invalid_parameter_value';
  end if;
  v_mehrere := v_anzahl > 1;

  v_nr := 0;
  for v_p in select x from jsonb_array_elements(v_personen) x loop
    v_nr := v_nr + 1;
    v_liste := v_liste || private.antragsperson_eingabe(v_p, v_erlaubt,
                            private.antragsperson_praefix(v_p, v_nr, v_mehrere));
  end loop;

  if (select count(*) from unnest(v_liste) x where coalesce((x ->> 'ist_antragsteller')::boolean, false)) <> 1 then
    raise exception 'Genau eine Person stellt den Antrag.' using errcode = 'invalid_parameter_value';
  end if;

  select x into v_a from unnest(v_liste) x where (x ->> 'ist_antragsteller')::boolean;
  v_praefix := private.antragsperson_praefix(v_a, 1, v_mehrere);

  -- Regel 2: Der Antragsteller ist volljährig und hat eine gültige Adresse.
  -- Ein fehlendes oder ungültiges Geburtsdatum meldet Regel 4.
  begin
    if (v_a ->> 'geburtsdatum') is not null
       and (v_a ->> 'geburtsdatum')::date <= private.heute()
       and not private.volljaehrig_am((v_a ->> 'geburtsdatum')::date) then
      perform private.antrag_fehler(v_praefix,
        'Den Antrag stellt eine volljährige Person. Für Minderjährige stellt ein Elternteil den Antrag.');
    end if;
  exception when invalid_datetime_format or datetime_field_overflow then
    null;
  end;
  if v_a ->> 'email' is null
     or v_a ->> 'email' !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
    perform private.antrag_fehler(v_praefix, 'Bitte eine gültige E-Mail-Adresse angeben.');
  end if;

  -- Regel 3: Wer Mitglied wird.
  if not exists (select 1 from unnest(v_liste) x where coalesce((x ->> 'wird_mitglied')::boolean, true)) then
    raise exception 'Mindestens eine Person muss Mitglied werden.' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from unnest(v_liste) x
              where not coalesce((x ->> 'ist_antragsteller')::boolean, false)
                and not coalesce((x ->> 'wird_mitglied')::boolean, true)) then
    raise exception 'Nur wer den Antrag stellt, kann ohne eigene Mitgliedschaft dabei sein.'
      using errcode = 'invalid_parameter_value';
  end if;

  -- Regel 4 und 7 je Person.
  for v_nr in 1 .. v_anzahl loop
    v_liste[v_nr] := private.antragsperson_pruefen(v_liste[v_nr],
                       private.antragsperson_praefix(v_liste[v_nr], v_nr, v_mehrere));
    if not private.volljaehrig_am((v_liste[v_nr] ->> 'geburtsdatum')::date) then
      v_minder := true;
    end if;
  end loop;
  select x into v_a from unnest(v_liste) x where (x ->> 'ist_antragsteller')::boolean;

  if not coalesce((v_a ->> 'wird_mitglied')::boolean, true) and not v_minder then
    perform private.antrag_fehler(v_praefix,
      'Ohne eigene Mitgliedschaft stellt ein Elternteil den Antrag nur für Minderjährige.');
  end if;

  -- Regel 5: Adresse und Telefon beim Antragsteller Pflicht, sonst von ihm.
  -- Geburtsdatum und Geschlecht hat Regel 4 schon geprüft.
  v_fehlt := private.fehlende_stammdaten(
    (v_a ->> 'geburtsdatum')::date, (v_a ->> 'geschlecht')::public.geschlecht,
    v_a ->> 'strasse', v_a ->> 'plz', v_a ->> 'ort', v_a ->> 'telefon', v_a ->> 'mobil');
  if cardinality(v_fehlt) > 0 then
    perform private.antrag_fehler(v_praefix, format('Bitte noch angeben: %s.', array_to_string(v_fehlt, ', ')));
  end if;

  for v_nr in 1 .. v_anzahl loop
    v_p := v_liste[v_nr];
    if not (v_p ->> 'ist_antragsteller')::boolean is true then
      v_p := v_p || jsonb_build_object(
        'strasse', coalesce(v_p ->> 'strasse', v_a ->> 'strasse'),
        'plz',     coalesce(v_p ->> 'plz', v_a ->> 'plz'),
        'ort',     coalesce(v_p ->> 'ort', v_a ->> 'ort'),
        'land',    coalesce(v_p ->> 'land', v_a ->> 'land'));
      if v_p ->> 'telefon' is null and v_p ->> 'mobil' is null then
        v_p := v_p || jsonb_build_object('telefon', v_a ->> 'telefon', 'mobil', v_a ->> 'mobil');
      end if;
    end if;

    -- Regel 6: Erwachsene mit eigener Adresse, keine Adresse zweimal.
    if private.volljaehrig_am((v_p ->> 'geburtsdatum')::date) and v_p ->> 'email' is null then
      perform private.antrag_fehler(private.antragsperson_praefix(v_p, v_nr, v_mehrere),
        'Jede erwachsene Person braucht eine eigene E-Mail-Adresse.');
    end if;
    if v_p ->> 'email' is not null then
      if (v_p ->> 'email') = any (v_emails) then
        perform private.antrag_fehler(private.antragsperson_praefix(v_p, v_nr, v_mehrere),
          'Jede erwachsene Person braucht eine eigene E-Mail-Adresse.');
      end if;
      v_emails := v_emails || (v_p ->> 'email');
    end if;
    v_liste[v_nr] := v_p;
  end loop;

  v_email := (v_a ->> 'email')::extensions.citext;

  -- Sperre 1: dieselbe Herkunft, zehnmal in einer Stunde, bestätigt oder
  -- nicht. Hinter einem Anschluss sitzt oft mehr als eine Person.
  if v_ip is not null and (
       select count(*) from public.mitgliedsantraege a
        where a.ip_hash = v_ip and a.eingegangen_am > now() - interval '1 hour') >= 10 then
    raise exception 'Es sind gerade zu viele Anträge eingegangen. Bitte später erneut versuchen.'
      using errcode = 'check_violation';
  end if;

  -- Sperre 2: zwanzig bestätigte Anträge in einer Stunde. Unbestätigte zählen
  -- nicht, sonst ließe sich der Deckel mit erfundenen Adressen füllen.
  if (select count(*) from public.mitgliedsantraege a
       where a.bestaetigt_am > now() - interval '1 hour') >= 20 then
    raise exception 'Es sind gerade zu viele Anträge eingegangen. Bitte später erneut versuchen.'
      using errcode = 'check_violation';
  end if;

  -- Sperre 3: schon ein offener Antrag zu dieser Adresse.
  select * into v_offen from public.mitgliedsantraege a
   where a.email = v_email and a.offen
   for update;

  if found then
    if v_offen.bestaetigt_am is not null then
      return;
    end if;

    -- Unbestätigt: neuer Link, aber mit zehn Minuten Abstand und höchstens
    -- fünf Mails, damit sich kein fremdes Postfach füllen lässt.
    if (v_offen.mail_gesendet_am is not null and v_offen.mail_gesendet_am > now() - interval '10 minutes')
       or v_offen.mails >= 5 then
      return;
    end if;

    -- Die neuen Angaben ersetzen die alten. Wer den Link bestätigt, bestätigt
    -- so, was er zuletzt abgeschickt hat, und nicht den Inhalt eines Dritten.
    update public.mitgliedsantraege a set
      nachricht        = v_nachricht,
      ip_hash          = v_ip,
      user_agent       = nullif(left(coalesce(p_user_agent, ''), 300), ''),
      token_hash       = v_hash,
      mail_gesendet_am = now(),
      mails            = a.mails + 1
    where a.id = v_offen.id;

    delete from public.antragspersonen p where p.antrag_id = v_offen.id;
    foreach v_p in array v_liste loop
      perform private.antragsperson_anlegen(v_offen.id, v_p);
    end loop;

    return query select v_offen.id, v_offen.email::text, v_a ->> 'vorname', v_token;
    return;
  end if;

  begin
    insert into public.mitgliedsantraege (
      email, nachricht, ip_hash, user_agent, token_hash, mail_gesendet_am, mails
    ) values (
      v_email, v_nachricht, v_ip, nullif(left(coalesce(p_user_agent, ''), 300), ''), v_hash, now(), 1
    )
    returning id into v_id;
  exception when unique_violation then
    -- Zwei Absendungen derselben Adresse im selben Augenblick: Die andere
    -- hat gewonnen und verschickt die Mail.
    return;
  end;

  foreach v_p in array v_liste loop
    perform private.antragsperson_anlegen(v_id, v_p);
  end loop;

  return query select v_id, v_email::text, v_a ->> 'vorname', v_token;
end;
$$;

/** Gibt die Mail eines unbestätigten Antrags frei, wenn sie nicht verschickt werden konnte. */
create function public.antrag_mail_freigeben(p_antrag_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Antragsdienst.' using errcode = 'insufficient_privilege';
  end if;

  update public.mitgliedsantraege set
    token_hash       = null,
    mail_gesendet_am = null,
    mails            = greatest(mails - 1, 0)
  where id = p_antrag_id and bestaetigt_am is null;
end;
$$;

/** Stand eines Bestätigungslinks: bestaetigt, offen oder abgelaufen. Ändert nichts. */
create function public.antrag_bestaetigung_stand(p_token text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select case
      when a.bestaetigt_am is not null then 'bestaetigt'
      when a.mail_gesendet_am > now() - interval '24 hours' then 'offen'
      else 'abgelaufen'
    end
    from public.mitgliedsantraege a
    where a.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  ), 'abgelaufen');
$$;

/**
 * Bestätigt einen Antrag über den Link: bestaetigt, schon_bestaetigt oder
 * abgelaufen. Erst jetzt erfährt die Verwaltung von ihm.
 */
create function public.antrag_bestaetigen(p_token text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a public.mitgliedsantraege;
begin
  select * into v_a from public.mitgliedsantraege a
   where a.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
   for update;

  if not found then
    return 'abgelaufen';
  end if;

  if v_a.bestaetigt_am is not null then
    return 'schon_bestaetigt';
  end if;

  if v_a.mail_gesendet_am is null or v_a.mail_gesendet_am <= now() - interval '24 hours' then
    return 'abgelaufen';
  end if;

  update public.mitgliedsantraege set bestaetigt_am = now() where id = v_a.id;
  perform private.antrag_neu_melden(v_a.id);

  return 'bestaetigt';
end;
$$;

/** Löscht unbestätigte Anträge nach 24 Stunden (stündlich über pg_cron). */
create function private.unbestaetigte_antraege_loeschen()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_anzahl integer;
begin
  delete from public.mitgliedsantraege
   where bestaetigt_am is null
     and coalesce(mail_gesendet_am, eingegangen_am) <= now() - interval '24 hours';
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

-- Stündlich zur 23. Minute. Ein Name, den es schon gibt, ersetzt den Job.
select cron.schedule('unbestaetigte-antraege', '23 * * * *',
                     'select private.unbestaetigte_antraege_loeschen()');

/**
 * Monatlich (Entscheidung Lucas zu PR #216, Frage 2): löscht Spam nach
 * antrag.spam_tage und Anträge, deren Personen alle abgelehnt sind, nach
 * antrag.abgelehnt_monate seit der letzten Entscheidung, samt ihren
 * Protokollzeilen. Anträge mit einer angenommenen Person bleiben.
 */
create function private.antraege_aufraeumen_lauf()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_spam   interval := make_interval(days => private.einstellung_zahl('antrag.spam_tage', 30));
  v_abgel  interval := make_interval(months => private.einstellung_zahl('antrag.abgelehnt_monate', 12));
  v_ids    uuid[];
  v_zeilen uuid[];
begin
  select coalesce(array_agg(a.id), '{}') into v_ids
  from public.mitgliedsantraege a
  where (a.spam_am is not null and a.spam_am <= now() - v_spam)
     or (a.spam_am is null
         and exists (select 1 from public.antragspersonen p where p.antrag_id = a.id and p.wird_mitglied)
         and not exists (select 1 from public.antragspersonen p
                          where p.antrag_id = a.id and p.wird_mitglied and p.stand <> 'abgelehnt')
         and (select max(p.entschieden_am) from public.antragspersonen p
               where p.antrag_id = a.id and p.wird_mitglied) <= now() - v_abgel);

  if cardinality(v_ids) = 0 then
    return 0;
  end if;

  select coalesce(array_agg(p.id), '{}') into v_zeilen
  from public.antragspersonen p where p.antrag_id = any (v_ids);

  delete from public.mitgliedsantraege where id = any (v_ids);

  -- Erst danach: Das Löschen selbst schreibt Protokollzeilen.
  delete from public.protokoll
   where (tabelle = 'mitgliedsantraege' and zeile_id = any (v_ids))
      or (tabelle = 'antragspersonen' and zeile_id = any (v_zeilen));

  return cardinality(v_ids);
end;
$$;

-- Am 2. jedes Monats um 5:00 UTC.
select cron.schedule('antraege-aufraeumen', '0 5 2 * *', 'select private.antraege_aufraeumen_lauf()');

-- ---------------------------------------------------------------------------
-- 4.2 Aus dem Konto
-- ---------------------------------------------------------------------------

/**
 * Antrag einer angemeldeten, volljährigen Person, ohne Bestätigung per Mail.
 * p_daten: {"nachricht": …, "ich": true|false, "personen": [ … ]}.
 *
 *   ich: true      die handelnde Person wird selbst Mitglied (Erst- oder
 *                  Wiedereintritt)
 *   personen       neue Minderjährige wie im Formular, oder bestehende als
 *                  {"person_id": …}: minderjährig, von der handelnden Person
 *                  vertreten, ohne laufende oder künftige Mitgliedschaft
 */
create function public.antrag_aus_konto(p_daten jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_erlaubt constant text[] := array[
    'vorname', 'nachname', 'titel', 'geschlecht', 'anrede', 'geburtsdatum', 'email',
    'telefon', 'mobil', 'strasse', 'plz', 'ort', 'land', 'gewuenschte_beitragsart_id'];
  v_ich       uuid := private.handelnde_person();
  v_i         public.personen;
  v_feld      text;
  v_selbst    boolean;
  v_personen  jsonb;
  v_p         jsonb;
  v_nr        integer := 0;
  v_anzahl    integer;
  v_kind      public.personen;
  v_kind_id   uuid;
  v_kinder    uuid[] := '{}';
  v_neue      jsonb[] := '{}';
  v_emails    text[];
  v_praefix   text;
  v_nachricht text;
  v_id        uuid;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_i from public.personen where id = v_ich;

  if v_i.geburtsdatum is null then
    raise exception 'Bitte trage zuerst dein Geburtsdatum ein.' using errcode = 'check_violation';
  end if;
  if not private.volljaehrig_am(v_i.geburtsdatum) then
    raise exception 'Den Antrag stellt eine volljährige Person. Für Minderjährige stellt ein Elternteil den Antrag.'
      using errcode = 'insufficient_privilege';
  end if;

  if p_daten is null or jsonb_typeof(p_daten) <> 'object' then
    raise exception 'Die Angaben fehlen.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(p_daten) loop
    if v_feld not in ('nachricht', 'ich', 'personen') then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  if jsonb_typeof(coalesce(p_daten -> 'ich', 'false'::jsonb)) <> 'boolean' then
    raise exception 'Das Feld ich braucht ja oder nein.' using errcode = 'invalid_parameter_value';
  end if;
  v_selbst := coalesce((p_daten ->> 'ich')::boolean, false);

  if jsonb_typeof(p_daten -> 'nachricht') not in ('string', 'null') then
    raise exception 'Die Nachricht braucht einen Text.' using errcode = 'invalid_parameter_value';
  end if;
  v_nachricht := nullif(btrim(coalesce(p_daten ->> 'nachricht', '')), '');
  if char_length(v_nachricht) > 2000 then
    raise exception 'Die Nachricht darf höchstens 2000 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  v_personen := coalesce(p_daten -> 'personen', '[]'::jsonb);
  if jsonb_typeof(v_personen) <> 'array' then
    raise exception 'Die Personen müssen eine Liste sein.' using errcode = 'invalid_parameter_value';
  end if;
  v_anzahl := jsonb_array_length(v_personen);

  if not v_selbst and v_anzahl = 0 then
    raise exception 'Mindestens eine Person muss Mitglied werden.' using errcode = 'invalid_parameter_value';
  end if;
  if v_anzahl + 1 > private.einstellung_zahl('antrag.personen_hoechstens', 8) then
    raise exception 'Ein Antrag nennt höchstens % Personen.',
      private.einstellung_zahl('antrag.personen_hoechstens', 8) using errcode = 'invalid_parameter_value';
  end if;

  if v_selbst and private.hat_mitgliedschaft_ab_heute(v_ich) then
    raise exception 'Du hast bereits eine laufende Mitgliedschaft.' using errcode = 'check_violation';
  end if;

  -- Der Antrag aus dem Konto geht vor (Entscheidung Lucas zu PR #216,
  -- Frage 5): Ein unbestätigter Formularantrag mit derselben Adresse wird
  -- gelöscht. Ihn kann ein Dritter angelegt haben.
  delete from public.mitgliedsantraege a
   where a.email = v_i.email and a.bestaetigt_am is null and a.antragsteller_id is null;

  -- Höchstens ein offener Antrag je Antragsteller.
  if exists (select 1 from public.mitgliedsantraege a
              where a.offen and (a.antragsteller_id = v_ich or a.email = v_i.email)) then
    raise exception 'Es ist noch ein Antrag offen.' using errcode = 'check_violation';
  end if;

  v_emails := array[lower(v_i.email::text)];

  for v_p in select x from jsonb_array_elements(v_personen) x loop
    v_nr := v_nr + 1;
    v_praefix := private.antragsperson_praefix(v_p, v_nr, true);

    if jsonb_typeof(v_p) = 'object' and v_p ? 'person_id' then
      -- Eine bestehende Person.
      if (select count(*) from jsonb_object_keys(v_p)) <> 1 then
        perform private.antrag_fehler(v_praefix, 'Zu einer bestehenden Person gehört nur ihre person_id.');
      end if;
      begin
        v_kind_id := (v_p ->> 'person_id')::uuid;
      exception when invalid_text_representation then
        perform private.antrag_fehler(v_praefix, 'Für diese Person darfst du nicht handeln.', 'insufficient_privilege');
      end;
      if v_kind_id = v_ich
         or not private.darf_handeln_fuer(v_kind_id) then
        raise exception 'Für diese Person darfst du nicht handeln.' using errcode = 'insufficient_privilege';
      end if;
      select * into v_kind from public.personen where id = v_kind_id;
      if not private.ist_minderjaehrig(v_kind_id) then
        raise exception '%: Erwachsene stellen ihren eigenen Antrag.', private.person_name(v_kind_id)
          using errcode = 'check_violation';
      end if;
      if private.hat_mitgliedschaft_ab_heute(v_kind_id) then
        raise exception '%: Diese Person hat bereits eine laufende Mitgliedschaft.', private.person_name(v_kind_id)
          using errcode = 'check_violation';
      end if;
      if v_kind_id = any (v_kinder) then
        raise exception '%: Diese Person steht schon im Antrag.', private.person_name(v_kind_id)
          using errcode = 'invalid_parameter_value';
      end if;
      v_kinder := v_kinder || v_kind_id;
    else
      -- Eine neue Person: nur Minderjährige.
      v_p := private.antragsperson_eingabe(v_p, v_erlaubt, v_praefix);
      v_p := private.antragsperson_pruefen(v_p, v_praefix);
      if private.volljaehrig_am((v_p ->> 'geburtsdatum')::date) then
        perform private.antrag_fehler(v_praefix, 'Erwachsene stellen ihren eigenen Antrag.', 'check_violation');
      end if;
      v_p := v_p || jsonb_build_object(
        'strasse', coalesce(v_p ->> 'strasse', v_i.strasse),
        'plz',     coalesce(v_p ->> 'plz', v_i.plz),
        'ort',     coalesce(v_p ->> 'ort', v_i.ort),
        'land',    coalesce(v_p ->> 'land', v_i.land));
      if v_p ->> 'telefon' is null and v_p ->> 'mobil' is null then
        v_p := v_p || jsonb_build_object('telefon', v_i.telefon, 'mobil', v_i.mobil);
      end if;
      if v_p ->> 'email' is not null then
        if (v_p ->> 'email') = any (v_emails) then
          perform private.antrag_fehler(v_praefix, 'Jede erwachsene Person braucht eine eigene E-Mail-Adresse.');
        end if;
        v_emails := v_emails || (v_p ->> 'email');
      end if;
      v_neue := v_neue || v_p;
    end if;
  end loop;

  begin
    insert into public.mitgliedsantraege (email, antragsteller_id, nachricht, bestaetigt_am)
    values (v_i.email, v_ich, v_nachricht, now())
    returning id into v_id;
  exception when unique_violation then
    raise exception 'Es ist noch ein Antrag offen.' using errcode = 'check_violation';
  end;

  -- Die Zeile des Antragstellers aus seinen Daten.
  insert into public.antragspersonen (
    antrag_id, ist_antragsteller, wird_mitglied, person_id,
    vorname, nachname, titel, geschlecht, anrede, geburtsdatum, email,
    telefon, mobil, strasse, plz, ort, land
  ) values (
    v_id, true, v_selbst, v_ich,
    v_i.vorname, v_i.nachname, v_i.titel, v_i.geschlecht, v_i.anrede, v_i.geburtsdatum, v_i.email,
    v_i.telefon, v_i.mobil, v_i.strasse, v_i.plz, v_i.ort, v_i.land
  );

  foreach v_kind_id in array v_kinder loop
    insert into public.antragspersonen (
      antrag_id, ist_antragsteller, wird_mitglied, person_id,
      vorname, nachname, titel, geschlecht, anrede, geburtsdatum, email,
      telefon, mobil, strasse, plz, ort, land
    )
    select v_id, false, true, p.id,
           p.vorname, p.nachname, p.titel, p.geschlecht, p.anrede, p.geburtsdatum, p.email,
           p.telefon, p.mobil, p.strasse, p.plz, p.ort, p.land
    from public.personen p where p.id = v_kind_id;
  end loop;

  foreach v_p in array v_neue loop
    perform private.antragsperson_anlegen(v_id, v_p);
  end loop;

  perform private.antrag_neu_melden(v_id);

  return v_id;
end;
$$;

/** Die eigenen Anträge der handelnden Person, je Person eine Zeile. */
create function public.meine_antraege()
returns table (
  antrag_id uuid, eingegangen_am timestamptz, nachricht text,
  antragsperson_id uuid, person_id uuid, vorname text, nachname text,
  ist_antragsteller boolean, wird_mitglied boolean, stand public.antragsstand,
  entschieden_am timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  return query
    select a.id, a.eingegangen_am, a.nachricht,
           p.id, p.person_id, p.vorname, p.nachname,
           p.ist_antragsteller, p.wird_mitglied, p.stand, p.entschieden_am
    from public.mitgliedsantraege a
    join public.antragspersonen p on p.antrag_id = a.id
    where a.antragsteller_id = v_ich
      and a.spam_am is null
    order by a.eingegangen_am desc, p.ist_antragsteller desc, p.geburtsdatum, p.vorname;
end;
$$;

/** Zieht den eigenen Antrag zurück, solange keine Person entschieden ist. */
create function public.antrag_zurueckziehen(p_antrag_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
  v_a   public.mitgliedsantraege;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_a from public.mitgliedsantraege
   where id = p_antrag_id and antragsteller_id = v_ich
   for update;
  if not found then
    raise exception 'Diesen Antrag gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_a.spam_am is not null
     or exists (select 1 from public.antragspersonen p
                 where p.antrag_id = p_antrag_id and p.wird_mitglied and p.stand <> 'neu') then
    raise exception 'Dieser Antrag wurde bereits bearbeitet.' using errcode = 'check_violation';
  end if;

  delete from public.mitgliedsantraege where id = p_antrag_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Verwaltung: lesen
-- ---------------------------------------------------------------------------

/** Bestätigte Anträge. Filter: offen, erledigt, spam. */
create function public.antraege_uebersicht(p_filter text default 'offen')
returns table (
  antrag_id uuid, antragsteller text, email text, antragsteller_id uuid,
  eingegangen_am timestamptz, bestaetigt_am timestamptz,
  personen integer, offene integer, spam boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if coalesce(p_filter, '') not in ('offen', 'erledigt', 'spam') then
    raise exception 'Unbekannter Filter: %.', p_filter using errcode = 'invalid_parameter_value';
  end if;

  return query
    select a.id,
           (select btrim(p.vorname || ' ' || p.nachname) from public.antragspersonen p
             where p.antrag_id = a.id and p.ist_antragsteller),
           a.email::text, a.antragsteller_id, a.eingegangen_am, a.bestaetigt_am,
           (select count(*)::integer from public.antragspersonen p where p.antrag_id = a.id),
           (select count(*)::integer from public.antragspersonen p
             where p.antrag_id = a.id and p.wird_mitglied and p.stand = 'neu'),
           a.spam_am is not null
    from public.mitgliedsantraege a
    where a.bestaetigt_am is not null
      and case p_filter
            when 'offen' then a.offen
            when 'erledigt' then not a.offen and a.spam_am is null
            else a.spam_am is not null
          end
    order by a.eingegangen_am desc;
end;
$$;

/** Kopf und Personen eines bestätigten Antrags, je Person die möglichen Dubletten. */
create function public.antrag_akte(p_antrag_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_a public.mitgliedsantraege;
begin
  perform private.pruefe_volle_rechte();

  select * into v_a from public.mitgliedsantraege
   where id = p_antrag_id and bestaetigt_am is not null;
  if not found then
    raise exception 'Diesen Antrag gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return jsonb_build_object(
    'antrag', jsonb_build_object(
      'id', v_a.id, 'email', v_a.email, 'antragsteller_id', v_a.antragsteller_id,
      'nachricht', v_a.nachricht, 'eingegangen_am', v_a.eingegangen_am,
      'bestaetigt_am', v_a.bestaetigt_am, 'spam_am', v_a.spam_am, 'offen', v_a.offen),
    'personen', coalesce((
      select jsonb_agg(
               (to_jsonb(p) - 'antrag_id')
               || jsonb_build_object(
                    'minderjaehrig', not private.volljaehrig_am(p.geburtsdatum),
                    'dubletten', coalesce((
                      select jsonb_agg(jsonb_build_object(
                               'person_id', x.id, 'vorname', x.vorname, 'nachname', x.nachname,
                               'geburtsdatum', x.geburtsdatum, 'email', x.email,
                               'stand', private.mitgliedsstand(x.id))
                             order by x.nachname, x.vorname)
                      from public.personen x
                      where x.geloescht_am is null
                        and x.id is distinct from p.person_id
                        and ((p.email is not null and x.email = p.email)
                             or (lower(x.vorname) = lower(p.vorname)
                                 and lower(x.nachname) = lower(p.nachname)
                                 and x.geburtsdatum = p.geburtsdatum))), '[]'::jsonb))
             order by p.ist_antragsteller desc, p.geburtsdatum, p.vorname)
      from public.antragspersonen p
      where p.antrag_id = v_a.id), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.4 Verwaltung: entscheiden
-- ---------------------------------------------------------------------------

/**
 * Lädt Zeile und Antrag für eine Entscheidung und prüft, was alle drei
 * Entscheidungen verlangen: bestätigt, kein Spam.
 */
create function private.antrag_fuer_entscheidung(p_antrag uuid)
returns public.mitgliedsantraege
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a public.mitgliedsantraege;
begin
  select * into v_a from public.mitgliedsantraege where id = p_antrag for update;
  -- Unbestätigte Anträge gibt es für die Verwaltung nicht.
  if not found or v_a.bestaetigt_am is null then
    raise exception 'Diesen Antrag gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_a.spam_am is not null then
    raise exception 'Dieser Antrag wurde bereits bearbeitet.' using errcode = 'check_violation';
  end if;
  return v_a;
end;
$$;

/** Legt aus einer Zeile des Antrags eine Person an. */
create function private.person_aus_antrag(p_zeile public.antragspersonen)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_sqlstate text;
  v_regel text;
begin
  begin
    insert into public.personen (
      vorname, nachname, titel, geschlecht, anrede, geburtsdatum, email,
      telefon, mobil, strasse, plz, ort, land
    ) values (
      p_zeile.vorname, p_zeile.nachname, p_zeile.titel, p_zeile.geschlecht,
      coalesce(p_zeile.anrede, private.anrede_aus_geschlecht(p_zeile.geschlecht)),
      p_zeile.geburtsdatum, p_zeile.email, p_zeile.telefon, p_zeile.mobil,
      p_zeile.strasse, p_zeile.plz, p_zeile.ort, p_zeile.land
    )
    returning id into v_id;
  exception when check_violation or unique_violation then
    get stacked diagnostics v_sqlstate = returned_sqlstate, v_regel = constraint_name;
    perform private.person_fehler(v_sqlstate, v_regel);
  end;
  return v_id;
end;
$$;

/**
 * Nimmt eine Person des Antrags an, in einer Transaktion (Spezifikation 4.4):
 * Antragsteller als Person sicherstellen, Person der Zeile, Mitgliedschaft,
 * bei Minderjährigen Vertretung und Zahler, Onboarding bei Bestehenden neu
 * öffnen, wenn etwas fehlt.
 *
 * p_angaben: nummer (sonst die nächste freie), beginn (sonst heute),
 * person_id (eine bestehende Person verwenden, etwa bei einer Dublette).
 *
 * einladen: wer jetzt einen Zugang braucht und keinen hat. Den Zugang legt
 * die Edge Function an; die Datenbank lädt niemanden ein.
 */
create function public.antragsperson_annehmen(p_id uuid, p_angaben jsonb default '{}'::jsonb)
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
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  -- Angaben prüfen.
  if p_angaben is not null and jsonb_typeof(p_angaben) <> 'object' then
    raise exception 'Die Angaben sind ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(coalesce(p_angaben, '{}'::jsonb)) loop
    if not (v_feld = any (array['nummer', 'beginn', 'person_id'])) then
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

/** Lehnt eine Person des Antrags ab. */
create function public.antragsperson_ablehnen(p_id uuid, p_hinweis text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_zeile   public.antragspersonen;
  v_hinweis text := nullif(btrim(coalesce(p_hinweis, '')), '');
begin
  perform private.pruefe_volle_rechte();

  if char_length(v_hinweis) > 500 then
    raise exception 'Der Hinweis darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_zeile from public.antragspersonen where id = p_id;
  if not found then
    raise exception 'Diesen Antrag gibt es nicht.' using errcode = 'no_data_found';
  end if;

  perform private.antrag_fuer_entscheidung(v_zeile.antrag_id);

  select * into v_zeile from public.antragspersonen where id = p_id for update;
  if not v_zeile.wird_mitglied then
    raise exception 'Diese Person wird nicht Mitglied und wird nicht entschieden.' using errcode = 'check_violation';
  end if;
  if v_zeile.stand <> 'neu' then
    raise exception 'Dieser Antrag wurde bereits bearbeitet.' using errcode = 'check_violation';
  end if;

  update public.antragspersonen set
    stand           = 'abgelehnt',
    entschieden_am  = now(),
    entschieden_von = private.handelnde_person(),
    hinweis         = v_hinweis
  where id = p_id;
end;
$$;

/** Markiert einen bestätigten Antrag als Spam, solange niemand angenommen ist. */
create function public.antrag_als_spam(p_antrag_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.antrag_fuer_entscheidung(p_antrag_id);

  if exists (select 1 from public.antragspersonen p
              where p.antrag_id = p_antrag_id and p.wird_mitglied and p.stand = 'angenommen') then
    raise exception 'Dieser Antrag wurde bereits bearbeitet.' using errcode = 'check_violation';
  end if;

  update public.mitgliedsantraege set
    spam_am  = now(),
    spam_von = private.handelnde_person()
  where id = p_antrag_id;
end;
$$;

/**
 * Hält fest, dass die Verwaltung einen Zugang angestoßen hat (bisher
 * protokoll_zugang): einladung, einladung_erneut, passwort_zuruecksetzen.
 */
create function public.zugang_protokollieren(p_person_id uuid, p_ereignis text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if p_ereignis is null or p_ereignis not in ('einladung', 'einladung_erneut', 'passwort_zuruecksetzen') then
    raise exception 'Unbekanntes Ereignis: %.', p_ereignis using errcode = 'invalid_parameter_value';
  end if;

  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  select 'personen', p.id, p.id, 'ereignis', p_ereignis, '{}'::jsonb,
         jsonb_build_object('vorname', p.vorname, 'nachname', p.nachname),
         private.handelnde_person(), private.anmeldung()
  from public.personen p
  where p.id = p_person_id;

  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sichtbarkeit
-- ---------------------------------------------------------------------------

-- mitgliedsantraege: volle Rechte, nur bestätigte. Token- und IP-Hash
-- braucht niemand zu lesen.
grant select (
  id, email, antragsteller_id, nachricht, eingegangen_am, bestaetigt_am,
  mail_gesendet_am, mails, spam_am, spam_von, user_agent, offen
) on public.mitgliedsantraege to authenticated;

create policy mitgliedsantraege_lesen on public.mitgliedsantraege
  for select to authenticated
  using (bestaetigt_am is not null and (select private.hat_volle_rechte()));

-- antragspersonen: volle Rechte, nur bei bestätigtem Antrag.
grant select on public.antragspersonen to authenticated;

create policy antragspersonen_lesen on public.antragspersonen
  for select to authenticated
  using ((select private.hat_volle_rechte())
         and exists (select 1 from public.mitgliedsantraege a
                      where a.id = antrag_id and a.bestaetigt_am is not null));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.antrag_beginnen(jsonb, text, text) from public, anon, authenticated;
revoke execute on function public.antrag_mail_freigeben(uuid) from public, anon, authenticated;
revoke execute on function public.antrag_bestaetigung_stand(text) from public, anon, authenticated;
revoke execute on function public.antrag_bestaetigen(text) from public, anon, authenticated;
revoke execute on function public.antrag_aus_konto(jsonb) from public, anon, authenticated;
revoke execute on function public.meine_antraege() from public, anon, authenticated;
revoke execute on function public.antrag_zurueckziehen(uuid) from public, anon, authenticated;
revoke execute on function public.antraege_uebersicht(text) from public, anon, authenticated;
revoke execute on function public.antrag_akte(uuid) from public, anon, authenticated;
revoke execute on function public.antragsperson_annehmen(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.antragsperson_ablehnen(uuid, text) from public, anon, authenticated;
revoke execute on function public.antrag_als_spam(uuid) from public, anon, authenticated;
revoke execute on function public.zugang_protokollieren(uuid, text) from public, anon, authenticated;

-- Was Policies aufrufen (aus Paket 1, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.antrag_beginnen(jsonb, text, text) to service_role;
grant execute on function public.antrag_mail_freigeben(uuid) to service_role;
grant execute on function public.antrag_bestaetigung_stand(text) to anon, authenticated;
grant execute on function public.antrag_bestaetigen(text) to anon, authenticated;
grant execute on function public.antrag_aus_konto(jsonb) to authenticated;
grant execute on function public.meine_antraege() to authenticated;
grant execute on function public.antrag_zurueckziehen(uuid) to authenticated;
grant execute on function public.antraege_uebersicht(text) to authenticated;
grant execute on function public.antrag_akte(uuid) to authenticated;
grant execute on function public.antragsperson_annehmen(uuid, jsonb) to authenticated;
grant execute on function public.antragsperson_ablehnen(uuid, text) to authenticated;
grant execute on function public.antrag_als_spam(uuid) to authenticated;
grant execute on function public.zugang_protokollieren(uuid, text) to authenticated;
