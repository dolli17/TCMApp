-- ===========================================================================
-- Umbau Paket 4: Bankverbindungen und Mandate
--
-- Spezifikation: docs/umbau/04-geld.md, Abschnitte 2 (Typen, 2.1, 2.2, 2.8
-- Einstellungen) und 4.
--
--   Typen          mandatsstand, zahlungsweg, zahlungsquelle, einzugsstand,
--                  lastschriftstand, rueckgabefolge (alle sechs hier, die
--                  übrigen Dateien des Pakets nutzen sie)
--   Tabellen       bankverbindungen (bisher bank_accounts), mandate (bisher
--                  sepa_mandates)
--   Hilfen         iban_gueltig, iban_verschluesseln, iban_entschluesseln,
--                  iban_fingerabdruck, mandatstext, gueltiges_mandat,
--                  braucht_mandat, forderung_anlegen, forderung_zahler,
--                  forderung_einziehbar
--   Konto          mandat_vorschau, mandat_erteilen, mein_mandat,
--                  zahlen_beenden
--   Verwaltung     mandat_erfassen, mandat_widerrufen, mandat_sperren,
--                  mandat_entsperren, zahler_setzen
--
-- Die IBAN liegt verschlüsselt in bankverbindungen (pgp_sym_encrypt mit dem
-- Vault-Secret iban_schluessel), daneben ein HMAC als Fingerabdruck, um
-- dieselbe IBAN wiederzuerkennen. authenticated liest keine der beiden
-- Spalten, auch nicht mit vollen Rechten. Im Klartext verlässt die IBAN die
-- Datenbank nur über einzug_datei_daten (20270101001400_einzug.sql).
--
-- Stand einer Forderung: private.forderung_stand ist die einzige Stelle, die
-- ihn kennt. Er hängt an Zahlungen und Lastschriften, die erst in den
-- folgenden Dateien entstehen. Deshalb wächst die Funktion mit: Hier kennt
-- sie nur storniert und offen, 20270101001300_zahlungen.sql ergänzt
-- erlassen und bezahlt, 20270101001400_einzug.sql die übrigen Stände. Jede
-- Fassung ist für den Stand ihrer Datei vollständig.
--
-- Erweiterungsstellen für 20270101001400_einzug.sql (hier ohne Wirkung, weil
-- es noch keine Lastschriften gibt):
--   private.mandat_ersetzt           geplante Lastschriften des alten
--                                    Mandats im Entwurf wechseln auf das neue
--   private.mandat_lastschriften_beenden
--                                    Widerruf und Sperre: geplante
--                                    Lastschriften verwerfen oder abweisen
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Typen (Spezifikation 2)
-- ---------------------------------------------------------------------------
create type public.mandatsstand as enum ('aktiv', 'gesperrt', 'widerrufen', 'erloschen');
create type public.zahlungsweg as enum ('lastschrift', 'ueberweisung', 'bar', 'erlass');
create type public.zahlungsquelle as enum ('lastschrift', 'rueckgabe', 'hand');
create type public.einzugsstand as enum ('entwurf', 'datei_erzeugt', 'eingereicht', 'abgeschlossen', 'abgebrochen');
create type public.lastschriftstand as enum ('geplant', 'eingereicht', 'eingezogen', 'zurueckgegeben', 'verworfen');
create type public.rueckgabefolge as enum ('erneut', 'bezahlt', 'storniert', 'melden');

-- ---------------------------------------------------------------------------
-- Schlüssel für die IBAN (wie ip_hash_pepper in Paket 2)
--
-- Der Schlüssel liegt im Vault, nicht im Code. Fehlt er, legt die Migration
-- einen zufälligen an. In Dev und Prod wird er einmal erzeugt und nie
-- gewechselt: Mit einem neuen Schlüssel ließe sich keine gespeicherte IBAN
-- mehr lesen.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'iban_schluessel') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'base64'),
      'iban_schluessel',
      'Schlüssel für die IBANs in bankverbindungen (Verschlüsselung und Fingerabdruck)');
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Einstellungen (Spezifikation 2.8)
-- ---------------------------------------------------------------------------
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('sepa.glaeubiger_id', '""'::jsonb, 'text',
   'Gläubiger-Identifikationsnummer',
   'Die Gläubiger-ID des Vereins bei der Bundesbank. Ohne sie gibt es kein Mandat und keinen Einzug.'),
  ('sepa.glaeubiger_name', '"TC Muckensturm e.V."'::jsonb, 'text',
   'Name des Gläubigers',
   'Erscheint im Mandat und auf dem Kontoauszug der Mitglieder.'),
  ('sepa.glaeubiger_iban', '""'::jsonb, 'text',
   'IBAN des Vereins',
   'Das Konto, auf das die Lastschriften gehen.'),
  ('sepa.glaeubiger_bic', '""'::jsonb, 'text',
   'BIC des Vereins',
   'Fehlt sie, trägt die Bankdatei NOTPROVIDED.'),
  ('sepa.pain_version', '"pain.008.001.08"'::jsonb, 'text',
   'Format der Bankdatei',
   'Die Fassung von pain.008, die die Bank annimmt.'),
  ('einzug.automatisch', 'true'::jsonb, 'wahrheitswert',
   'Einzug automatisch anlegen',
   'Der Monatslauf am 1. legt den Einzug an und kündigt ihn an.'),
  ('einzug.tag', '15'::jsonb, 'ganzzahl',
   'Einzugstag im Monat',
   'Tag der Abbuchung, 1 bis 28. Fällt er nicht auf einen Bankarbeitstag, gilt der nächste.'),
  ('einzug.vorlauf_tage', '14'::jsonb, 'ganzzahl',
   'Tage zwischen Ankündigung und Abbuchung',
   'So viele Tage liegen mindestens zwischen der Vorabankündigung und dem Einzugstag.'),
  ('einzug.mindestbetrag_cent', '500'::jsonb, 'ganzzahl',
   'Mindestbetrag je Zahler in Cent',
   'Darunter wartet der Betrag auf den nächsten Einzug.'),
  ('einzug.eingezogen_nach_tagen', '5'::jsonb, 'ganzzahl',
   'Eingezogen nach Bankarbeitstagen',
   'So viele Bankarbeitstage nach dem Einzugstag gilt eine Lastschrift als eingezogen.');

/** Ein Text aus den Einstellungen; leer oder fehlend ergibt null. */
create function private.einstellung_text(p_schluessel text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(btrim(e.wert #>> '{}'), '')
  from public.einstellungen e
  where e.schluessel = p_schluessel and jsonb_typeof(e.wert) = 'string';
$$;

/** Ein Wahrheitswert aus den Einstellungen, sonst die Vorgabe. */
create function private.einstellung_wahr(p_schluessel text, p_vorgabe boolean)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select case when jsonb_typeof(e.wert) = 'boolean' then (e.wert #>> '{}')::boolean end
       from public.einstellungen e where e.schluessel = p_schluessel),
    p_vorgabe);
$$;

-- ---------------------------------------------------------------------------
-- 2.1 bankverbindungen (bisher bank_accounts)
-- ---------------------------------------------------------------------------
create table public.bankverbindungen (
  id                  uuid primary key default gen_random_uuid(),
  person_id           uuid not null references public.personen (id) on delete restrict,
  iban_verschluesselt bytea,
  iban_fingerabdruck  bytea,
  iban_ende           text,
  inhaber             text,
  bank_name           text,
  aktiv               boolean not null default true,
  angelegt_am         timestamptz not null default now(),
  angelegt_von        uuid references public.personen (id) on delete set null,
  constraint bankverbindungen_iban_paarweise check ((iban_verschluesselt is null) = (iban_fingerabdruck is null)),
  constraint bankverbindungen_iban_ende_format check (iban_ende is null or iban_ende ~ '^[A-Z0-9]{4}$'),
  constraint bankverbindungen_inhaber_laenge check (inhaber is null or (btrim(inhaber) <> '' and char_length(inhaber) <= 70)),
  constraint bankverbindungen_bank_name_laenge check (char_length(bank_name) <= 100),
  -- Für den zusammengesetzten Fremdschlüssel aus mandate: Mandat und
  -- Bankverbindung gehören derselben Person.
  constraint bankverbindungen_id_person_key unique (id, person_id)
);

comment on table public.bankverbindungen is
  'Bankverbindung einer Person. Wird nie geändert, nur ersetzt (neues Mandat). Die IBAN liegt verschlüsselt; authenticated liest weder sie noch den Fingerabdruck.';
comment on column public.bankverbindungen.iban_verschluesselt is
  'pgp_sym_encrypt mit dem Vault-Secret iban_schluessel. Leer nach "Konto löschen".';
comment on column public.bankverbindungen.iban_fingerabdruck is
  'HMAC-SHA256 der IBAN mit demselben Schlüssel, um dieselbe IBAN wiederzuerkennen. Leer nach "Konto löschen".';
comment on column public.bankverbindungen.iban_ende is 'Die letzten vier Zeichen der IBAN, für die Anzeige.';

create index bankverbindungen_person_idx on public.bankverbindungen (person_id, angelegt_am desc);
create index bankverbindungen_angelegt_von_idx on public.bankverbindungen (angelegt_von);

/**
 * Eine Bankverbindung wird nie geändert und nie gelöscht. Erlaubt sind nur:
 * aktiv auf false, und das Leeren der IBAN, des Fingerabdrucks, der letzten
 * vier Zeichen, des Inhabers und der Bank durch "Konto löschen" (die Person
 * ist dann schon als gelöscht markiert).
 */
create function private.bankverbindung_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    raise exception 'Eine Bankverbindung wird nie gelöscht.' using errcode = 'check_violation';
  end if;

  if new.id <> old.id or new.person_id <> old.person_id or new.angelegt_am <> old.angelegt_am
     or new.angelegt_von is distinct from old.angelegt_von
     or (new.aktiv and not old.aktiv) then
    raise exception 'Eine Bankverbindung wird nie geändert, nur ersetzt.' using errcode = 'check_violation';
  end if;

  if (new.iban_verschluesselt, new.iban_fingerabdruck, new.iban_ende, new.inhaber, new.bank_name)
     is distinct from (old.iban_verschluesselt, old.iban_fingerabdruck, old.iban_ende, old.inhaber, old.bank_name) then
    if not (new.iban_verschluesselt is null and new.iban_fingerabdruck is null and new.iban_ende is null
            and new.inhaber is null and new.bank_name is null
            and exists (select 1 from public.personen p where p.id = new.person_id and p.geloescht_am is not null)) then
      raise exception 'Eine Bankverbindung wird nie geändert, nur ersetzt.' using errcode = 'check_violation';
    end if;
  end if;

  return new;
end;
$$;

create trigger bankverbindungen_schuetzen
  before update or delete on public.bankverbindungen
  for each row execute function private.bankverbindung_schuetzen();

/**
 * Für die Tabellen des Pakets, die nie gelöscht werden: auch nicht als
 * Ganzes (truncate, auch nicht als Tabellenbesitzer).
 */
create function private.nicht_leeren()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Die Tabelle % wird nie geleert.', TG_TABLE_NAME using errcode = 'check_violation';
end;
$$;

create trigger bankverbindungen_nicht_leeren
  before truncate on public.bankverbindungen
  for each statement execute function private.nicht_leeren();

-- Ohne IBAN und Fingerabdruck ins Protokoll; die letzten vier Zeichen als
-- Kennfeld.
create trigger bankverbindungen_protokollieren
  after insert or update or delete on public.bankverbindungen
  for each row execute function private.protokollieren(
    'person_id', 'iban_verschluesselt,iban_fingerabdruck', 'iban_ende');

alter table public.bankverbindungen enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 mandate (bisher sepa_mandates)
-- ---------------------------------------------------------------------------
create sequence private.mandatsreferenz_folge;

create table public.mandate (
  id                 uuid primary key default gen_random_uuid(),
  person_id          uuid not null references public.personen (id) on delete restrict,
  bankverbindung_id  uuid not null,
  referenz           text not null unique,
  erteilt_am         date not null,
  stand              public.mandatsstand not null default 'aktiv',
  zuletzt_genutzt_am date,
  erteilt_online_am  timestamptz,
  mandatstext        text,
  inhaber_bestaetigt text,
  gesperrt_am        timestamptz,
  gesperrt_von       uuid references public.personen (id) on delete set null,
  sperrgrund         text,
  beendet_am         date,
  angelegt_am        timestamptz not null default now(),
  angelegt_von       uuid references public.personen (id) on delete set null,
  constraint mandate_bankverbindung_derselben_person
    foreign key (bankverbindung_id, person_id) references public.bankverbindungen (id, person_id) on delete restrict,
  constraint mandate_referenz_laenge check (btrim(referenz) <> '' and char_length(referenz) <= 35),
  constraint mandate_erteilt_nicht_kuenftig check (erteilt_am <= (now() at time zone 'Europe/Berlin')::date),
  -- Online erteilt: Text und bestätigter Inhaber sind der Nachweis. "Konto
  -- löschen" leert beides; das Mandat ist dann widerrufen oder erloschen.
  constraint mandate_online_nachweis check (
    erteilt_online_am is null or stand in ('widerrufen', 'erloschen')
    or (mandatstext is not null and inhaber_bestaetigt is not null)),
  constraint mandate_mandatstext_laenge check (char_length(mandatstext) <= 4000),
  constraint mandate_inhaber_laenge check (char_length(inhaber_bestaetigt) <= 70),
  constraint mandate_sperrgrund_laenge check (char_length(sperrgrund) <= 500),
  constraint mandate_gesperrt_mit_grund check (stand <> 'gesperrt' or (gesperrt_am is not null and sperrgrund is not null)),
  constraint mandate_beendet_mit_tag check ((stand in ('widerrufen', 'erloschen')) = (beendet_am is not null))
);

comment on table public.mandate is
  'SEPA-Basislastschriftmandat einer Person. Stand aktiv, gesperrt, widerrufen, erloschen. Kein Sequenztyp: Jede Lastschrift ist RCUR.';
comment on column public.mandate.referenz is 'TCM-<Jahr>-<laufende Nummer, fünfstellig>.';
comment on column public.mandate.zuletzt_genutzt_am is
  'Einzugstag der letzten eingezogenen Lastschrift. 36 Monate danach (sonst nach erteilt_am) erlischt das Mandat.';
comment on column public.mandate.erteilt_online_am is 'Leer: vom Vorstand erfasst (Mandat auf Papier).';
comment on column public.mandate.sperrgrund is 'Intern. Geht nicht an Mitglieder.';

-- Je Person höchstens ein Mandat, das aktiv oder gesperrt ist.
create unique index mandate_eines_je_person on public.mandate (person_id) where stand in ('aktiv', 'gesperrt');
create index mandate_person_idx on public.mandate (person_id, angelegt_am desc);
create index mandate_bankverbindung_idx on public.mandate (bankverbindung_id);
create index mandate_gesperrt_von_idx on public.mandate (gesperrt_von);
create index mandate_angelegt_von_idx on public.mandate (angelegt_von);

/**
 * Wächter für mandate: kein Löschen; was ein Mandat ausmacht (Person,
 * Bankverbindung, Referenz, erteilt am, Online-Nachweis) ändert sich nie;
 * der Stand nur über die erlaubten Übergänge:
 *
 *   aktiv ↔ gesperrt
 *   aktiv, gesperrt → widerrufen
 *   aktiv, gesperrt → erloschen
 *
 * Text und bestätigten Inhaber leert nur "Konto löschen".
 */
create function private.mandat_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    raise exception 'Ein Mandat wird nie gelöscht.' using errcode = 'check_violation';
  end if;

  if new.id <> old.id or new.person_id <> old.person_id or new.bankverbindung_id <> old.bankverbindung_id
     or new.referenz <> old.referenz or new.erteilt_am <> old.erteilt_am
     or new.erteilt_online_am is distinct from old.erteilt_online_am
     or new.angelegt_am <> old.angelegt_am or new.angelegt_von is distinct from old.angelegt_von then
    raise exception 'Ein erteiltes Mandat wird nicht geändert.' using errcode = 'check_violation';
  end if;

  if (new.mandatstext, new.inhaber_bestaetigt) is distinct from (old.mandatstext, old.inhaber_bestaetigt)
     and not (new.mandatstext is null and new.inhaber_bestaetigt is null
              and exists (select 1 from public.personen p where p.id = new.person_id and p.geloescht_am is not null)) then
    raise exception 'Ein erteiltes Mandat wird nicht geändert.' using errcode = 'check_violation';
  end if;

  if new.stand <> old.stand and not (
       (old.stand = 'aktiv' and new.stand in ('gesperrt', 'widerrufen', 'erloschen'))
    or (old.stand = 'gesperrt' and new.stand in ('aktiv', 'widerrufen', 'erloschen'))) then
    raise exception 'Ein Mandat im Stand % lässt sich nicht auf % setzen.', old.stand, new.stand
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger mandate_schuetzen
  before update or delete on public.mandate
  for each row execute function private.mandat_schuetzen();

create trigger mandate_nicht_leeren
  before truncate on public.mandate
  for each statement execute function private.nicht_leeren();

create trigger mandate_protokollieren
  after insert or update or delete on public.mandate
  for each row execute function private.protokollieren('person_id', 'mandatstext', 'referenz');

alter table public.mandate enable row level security;

-- ---------------------------------------------------------------------------
-- 4.1 Hilfsfunktionen: IBAN
-- ---------------------------------------------------------------------------

/** Großbuchstaben, ohne Leerzeichen: die Form, in der eine IBAN geprüft und gespeichert wird. */
create function private.iban_normalisieren(p_iban text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g')), '');
$$;

/**
 * Ist die IBAN gültig? Erwartet die normalisierte Form (Großbuchstaben, ohne
 * Leerzeichen). Prüft die Länge je Land für die SEPA-Länder und die
 * Prüfziffer (mod 97). Ein Land ohne bekannte Länge wird abgewiesen.
 */
create function private.iban_gueltig(p_iban text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_laenge integer;
  v_text   text;
  v_rest   integer := 0;
  v_z      text;
  i        integer;
begin
  if p_iban is null or p_iban !~ '^[A-Z]{2}[0-9]{2}[A-Z0-9]+$' then
    return false;
  end if;

  v_laenge := case left(p_iban, 2)
    when 'AD' then 24 when 'AL' then 28 when 'AT' then 20 when 'BE' then 16 when 'BG' then 22
    when 'CH' then 21 when 'CY' then 28 when 'CZ' then 24 when 'DE' then 22 when 'DK' then 18
    when 'EE' then 20 when 'ES' then 24 when 'FI' then 18 when 'FR' then 27 when 'GB' then 22
    when 'GI' then 23 when 'GR' then 27 when 'HR' then 21 when 'HU' then 28 when 'IE' then 22
    when 'IS' then 26 when 'IT' then 27 when 'LI' then 21 when 'LT' then 20 when 'LU' then 20
    when 'LV' then 21 when 'MC' then 27 when 'MD' then 24 when 'ME' then 22 when 'MK' then 19
    when 'MT' then 31 when 'NL' then 18 when 'NO' then 15 when 'PL' then 28 when 'PT' then 25
    when 'RO' then 24 when 'SE' then 24 when 'SI' then 19 when 'SK' then 24 when 'SM' then 27
    when 'VA' then 22
  end;

  if v_laenge is null or char_length(p_iban) <> v_laenge then
    return false;
  end if;

  -- Die ersten vier Zeichen ans Ende, Buchstaben als Zahl (A = 10 … Z = 35),
  -- der Rest der Division durch 97 muss 1 sein.
  v_text := substr(p_iban, 5) || left(p_iban, 4);
  for i in 1 .. char_length(v_text) loop
    v_z := substr(v_text, i, 1);
    if v_z between '0' and '9' then
      v_rest := (v_rest * 10 + v_z::integer) % 97;
    else
      v_rest := (v_rest * 100 + ascii(v_z) - 55) % 97;
    end if;
  end loop;

  return v_rest = 1;
end;
$$;

/** Der Schlüssel aus dem Vault. Fehlt er, lässt sich keine IBAN speichern. */
create function private.iban_schluessel()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_schluessel text;
begin
  select s.decrypted_secret into v_schluessel from vault.decrypted_secrets s where s.name = 'iban_schluessel';
  if v_schluessel is null then
    raise exception 'Der Schlüssel für die IBAN fehlt im Vault (iban_schluessel).' using errcode = 'no_data_found';
  end if;
  return v_schluessel;
end;
$$;

create function private.iban_verschluesseln(p_iban text)
returns bytea
language sql
volatile
security definer
set search_path = ''
as $$
  select extensions.pgp_sym_encrypt(p_iban, private.iban_schluessel());
$$;

create function private.iban_entschluesseln(p_wert bytea)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when p_wert is not null then extensions.pgp_sym_decrypt(p_wert, private.iban_schluessel()) end;
$$;

create function private.iban_fingerabdruck(p_iban text)
returns bytea
language sql
stable
security definer
set search_path = ''
as $$
  select extensions.hmac(private.iban_normalisieren(p_iban), private.iban_schluessel(), 'sha256');
$$;

-- ---------------------------------------------------------------------------
-- 4.1 Hilfsfunktionen: Mandat
-- ---------------------------------------------------------------------------

/**
 * Der Text des SEPA-Basislastschriftmandats, wie bisher
 * private.sepa_mandatstext. Ohne Referenz (Vorschau vor dem Erteilen) steht
 * an ihrer Stelle, dass sie mit dem Erteilen vergeben wird.
 */
create function private.mandatstext(p_name text, p_glaeubiger_id text, p_referenz text)
returns text
language sql
immutable
set search_path = ''
as $$
  select concat_ws(chr(10),
    'SEPA-Lastschriftmandat (SEPA-Basislastschrift)',
    '',
    'Zahlungsempfänger: ' || p_name,
    'Gläubiger-Identifikationsnummer: ' || p_glaeubiger_id,
    'Mandatsreferenz: ' || coalesce(p_referenz, 'wird mit dem Erteilen vergeben'),
    'Zahlungsart: Wiederkehrende Zahlungen',
    '',
    'Ich ermächtige ' || p_name
      || ', Zahlungen von meinem Konto mittels Lastschrift einzuziehen. '
      || 'Zugleich weise ich mein Kreditinstitut an, die von ' || p_name
      || ' auf mein Konto gezogenen Lastschriften einzulösen.',
    '',
    'Hinweis: Ich kann innerhalb von acht Wochen, beginnend mit dem Belastungsdatum, '
      || 'die Erstattung des belasteten Betrages verlangen. Es gelten dabei die mit '
      || 'meinem Kreditinstitut vereinbarten Bedingungen.'
  );
$$;

/** Die nächste Mandatsreferenz: TCM-<Jahr>-<laufende Nummer, fünfstellig>. */
create function private.naechste_mandatsreferenz()
returns text
language sql
volatile
security definer
set search_path = ''
as $$
  select format('TCM-%s-%s', extract(year from private.heute())::integer,
                lpad(nextval('private.mandatsreferenz_folge')::text, 5, '0'));
$$;

/**
 * Das Mandat, über das am Tag p_tag von p_person eingezogen werden darf:
 * Stand aktiv und nicht nach dem Tag erteilt. Sonst null.
 */
create function private.gueltiges_mandat(p_person uuid, p_tag date)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id from public.mandate m
  where m.person_id = p_person and m.stand = 'aktiv' and m.erteilt_am <= p_tag;
$$;

/** Das aktive oder gesperrte Mandat einer Person (höchstens eins) oder null. */
create function private.laufendes_mandat(p_person uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id from public.mandate m where m.person_id = p_person and m.stand in ('aktiv', 'gesperrt');
$$;

/** Sind Name und Gläubiger-ID des Vereins eingetragen, mit p_iban auch seine IBAN? */
create function private.glaeubiger_vollstaendig(p_iban boolean default false)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.einstellung_text('sepa.glaeubiger_name') is not null
     and private.einstellung_text('sepa.glaeubiger_id') is not null
     and (not p_iban or private.einstellung_text('sepa.glaeubiger_iban') is not null);
$$;

-- ---------------------------------------------------------------------------
-- 3 und 4.1: Forderungen
-- ---------------------------------------------------------------------------

/**
 * DIE EINZIGE STELLE, die den Stand einer Forderung kennt (Spezifikation 3).
 * Diese Fassung kennt storniert und offen; 20270101001300_zahlungen.sql und
 * 20270101001400_einzug.sql ersetzen sie mit den übrigen Ständen.
 */
create function private.forderung_stand(p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when f.storniert_am is not null then 'storniert' else 'offen' end
  from public.forderungen f where f.id = p_id;
$$;

/** Einziehbar: Stand offen oder Rückläufer, und fällig. */
create function private.forderung_einziehbar(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select private.forderung_stand(f.id) in ('offen', 'ruecklaeufer') and f.faellig_ab <= private.heute()
    from public.forderungen f where f.id = p_id), false);
$$;

/**
 * Wer eine Forderung zahlt (Spezifikation 3): der Zahler ihrer
 * Mitgliedschaft; ohne Mitgliedschaft private.zahler_von(person_id); sonst
 * die Person selbst. Gebraucht beim Anlegen einer Lastschrift; danach gilt
 * der Zahler der Lastschrift.
 */
create function private.forderung_zahler(p_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case when f.mitgliedschaft_id is not null
              then coalesce((select m.zahler_id from public.mitgliedschaften m where m.id = f.mitgliedschaft_id),
                            f.person_id)
              else private.zahler_von(f.person_id) end
  from public.forderungen f where f.id = p_id;
$$;

/**
 * Braucht die Person ein Mandat? Sie hat eine laufende oder künftige
 * Mitgliedschaft ohne Zahler, oder sie zahlt für eine solche, oder sie hat
 * einziehbare Forderungen als Zahler.
 */
create function private.braucht_mandat(p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  -- Eine minderjährige Person braucht nie selbst ein Mandat; ohne Zahler
  -- warten ihre Forderungen (Entscheidung Lucas zu PR #220, Frage 6).
  select not private.ist_minderjaehrig(p_person) and (
         exists (select 1 from public.mitgliedschaften m
                  where m.person_id = p_person and m.zahler_id is null
                    and (m.ende is null or m.ende >= private.heute()))
      or exists (select 1 from public.mitgliedschaften m
                  where m.zahler_id = p_person
                    and (m.ende is null or m.ende >= private.heute()))
      or exists (select 1 from public.forderungen f
                  where f.storniert_am is null
                    and (f.person_id = p_person
                         or f.person_id in (select m.person_id from public.mitgliedschaften m where m.zahler_id = p_person))
                    and private.forderung_zahler(f.id) = p_person
                    and private.forderung_einziehbar(f.id)));
$$;

/**
 * Legt eine Forderung an. Die eine Stelle, über die die Pakete 5 bis 7 und
 * die Rückgabe (Bankgebühr) Forderungen anlegen; Paket 3 legt seine weiter
 * selbst an.
 */
create function private.forderung_anlegen(
  p_person      uuid,
  p_mitgliedschaft uuid,
  p_art         public.forderungsart,
  p_betrag_cent integer,
  p_bezeichnung text,
  p_zeitraum    text,
  p_faellig_ab  date
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.forderungen (person_id, mitgliedschaft_id, art, betrag_cent, bezeichnung, zeitraum, faellig_ab)
  values (p_person, p_mitgliedschaft, p_art, p_betrag_cent, btrim(p_bezeichnung),
          nullif(btrim(coalesce(p_zeitraum, '')), ''), coalesce(p_faellig_ab, private.heute()))
  returning id into v_id;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Erweiterungsstellen für 20270101001400_einzug.sql
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Ein Mandat ersetzt ein anderes (4.3, Schritt 9):
 * geplante Lastschriften des alten Mandats in einem Einzug im Entwurf
 * wechseln auf das neue. Hier ohne Wirkung, es gibt noch keine Lastschriften.
 */
create function private.mandat_ersetzt(p_alt uuid, p_neu uuid)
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
 * ERWEITERUNGSSTELLE. Widerruf und Sperre (4.4, "Laufende Lastschriften"):
 * geplante Lastschriften im Entwurf verwerfen, nach der Datei abweisen,
 * eingereichte laufen weiter. Hier ohne Wirkung.
 */
create function private.mandat_lastschriften_beenden(p_mandat uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Mandat anlegen (gemeinsam für mandat_erteilen und mandat_erfassen)
-- ---------------------------------------------------------------------------

/**
 * Prüft die Eingaben von 4.3 ab Schritt 3 und legt Bankverbindung und Mandat
 * an (Schritte 6 bis 9). Mit p_online ein online erteiltes Mandat mit Text
 * und bestätigtem Inhaber, sonst eines auf Papier.
 */
create function private.mandat_anlegen(
  p_person     uuid,
  p_iban       text,
  p_inhaber    text,
  p_erteilt_am date,
  p_online     boolean
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_iban    text := private.iban_normalisieren(p_iban);
  v_inhaber text := nullif(btrim(coalesce(p_inhaber, '')), '');
  v_fp      bytea;
  v_konto   uuid;
  v_alt     uuid;
  v_neu     uuid;
  v_ref     text;
  v_ich     uuid := private.handelnde_person();
begin
  -- 3.
  if not private.glaeubiger_vollstaendig() then
    raise exception 'Die Gläubigerdaten des Vereins fehlen noch. Bitte wende dich an den Vorstand.'
      using errcode = 'check_violation';
  end if;

  -- 4.
  if not private.iban_gueltig(v_iban) then
    raise exception 'Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.' using errcode = 'invalid_parameter_value';
  end if;

  -- 5.
  v_inhaber := coalesce(v_inhaber, private.person_name(p_person));
  if char_length(v_inhaber) > 70 then
    raise exception 'Der Kontoinhaber darf höchstens 70 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  if p_erteilt_am is null or p_erteilt_am > private.heute() then
    raise exception 'Das Datum des Mandats darf nicht in der Zukunft liegen.' using errcode = 'invalid_parameter_value';
  end if;

  perform 1 from public.personen p where p.id = p_person for update;

  -- 6. Bankverbindung: dieselbe aktive mit demselben Inhaber wird genommen.
  v_fp := private.iban_fingerabdruck(v_iban);
  select b.id into v_konto from public.bankverbindungen b
   where b.person_id = p_person and b.aktiv and b.iban_fingerabdruck = v_fp and b.inhaber = v_inhaber
   order by b.angelegt_am desc limit 1;

  if v_konto is null then
    insert into public.bankverbindungen (person_id, iban_verschluesselt, iban_fingerabdruck, iban_ende, inhaber, angelegt_von)
    values (p_person, private.iban_verschluesseln(v_iban), v_fp, right(v_iban, 4), v_inhaber, v_ich)
    returning id into v_konto;
  end if;
  update public.bankverbindungen set aktiv = false where person_id = p_person and aktiv and id <> v_konto;

  -- 7. Das bisherige Mandat wird widerrufen: Das ist das Ersetzen.
  v_alt := private.laufendes_mandat(p_person);
  if v_alt is not null then
    update public.mandate set stand = 'widerrufen', beendet_am = private.heute() where id = v_alt;
  end if;

  -- 8.
  v_ref := private.naechste_mandatsreferenz();
  insert into public.mandate (person_id, bankverbindung_id, referenz, erteilt_am, erteilt_online_am,
                              mandatstext, inhaber_bestaetigt, angelegt_von)
  values (p_person, v_konto, v_ref, p_erteilt_am,
          case when p_online then now() end,
          case when p_online then private.mandatstext(private.einstellung_text('sepa.glaeubiger_name'),
                                                      private.einstellung_text('sepa.glaeubiger_id'), v_ref) end,
          case when p_online then v_inhaber end,
          v_ich)
  returning id into v_neu;

  -- 9.
  if v_alt is not null then
    perform private.mandat_ersetzt(v_alt, v_neu);
  end if;

  return v_neu;
end;
$$;

/** Wirft, wenn ein Kopf x-tcm-person eine andere Person nennt: Für Kinder zahlt der Elternteil über sein eigenes Mandat. */
create function private.pruefe_ohne_kopf(p_ich uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.betroffene_person() is distinct from p_ich then
    raise exception 'Für Kinder zahlst du über dein eigenes Mandat.' using errcode = 'insufficient_privilege';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.2 RPCs im Konto
-- ---------------------------------------------------------------------------

/**
 * Was die handelnde Person vor dem Erteilen sieht: Mandatstext, Gläubiger,
 * Vorschlag für den Kontoinhaber und ob es möglich ist (Gläubigerdaten
 * vorhanden). Die Referenz steht erst im erteilten Mandat.
 */
create function public.mandat_vorschau()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich  uuid := private.handelnde_person();
  v_name text := private.einstellung_text('sepa.glaeubiger_name');
  v_gid  text := private.einstellung_text('sepa.glaeubiger_id');
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  return jsonb_build_object(
    'moeglich', private.glaeubiger_vollstaendig(),
    'glaeubiger_name', v_name,
    'glaeubiger_id', v_gid,
    'inhaber', private.person_name(v_ich),
    'volljaehrig', (select private.volljaehrig_am(p.geburtsdatum) from public.personen p where p.id = v_ich),
    'mandatstext', case when private.glaeubiger_vollstaendig() then private.mandatstext(v_name, v_gid, null) end);
end;
$$;

/**
 * Die handelnde Person erteilt ein Mandat für sich (4.3). Ersetzt ein
 * bestehendes und damit die Bankverbindung. Hat die Person einen Zahler,
 * zahlt sie danach selbst.
 */
create function public.mandat_erteilen(p_iban text, p_inhaber text, p_zustimmung boolean)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich    uuid := private.handelnde_person();
  v_id     uuid;
  v_zahler uuid;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  perform private.pruefe_ohne_kopf(v_ich);

  -- 1.
  if not coalesce((select private.volljaehrig_am(p.geburtsdatum) from public.personen p where p.id = v_ich), false) then
    raise exception 'Ein Mandat erteilen Erwachsene. Für Kinder zahlt der Elternteil.' using errcode = 'check_violation';
  end if;

  -- 2.
  if not coalesce(p_zustimmung, false) then
    raise exception 'Bitte bestätige das Mandat ausdrücklich.' using errcode = 'invalid_parameter_value';
  end if;

  -- Ein gesperrtes Mandat ersetzt nur die Verwaltung (mandat_erfassen),
  -- sonst hebelte ein neues Mandat die Sperre aus (Entscheidung Lucas zu
  -- PR #220, Frage 5).
  if exists (select 1 from public.mandate m where m.person_id = v_ich and m.stand = 'gesperrt') then
    raise exception 'Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand.' using errcode = 'check_violation';
  end if;

  -- 3. bis 9.
  v_id := private.mandat_anlegen(v_ich, p_iban, p_inhaber, private.heute(), true);

  -- 10. Ein eigenes Mandat beendet den Zahler.
  for v_zahler in
    select distinct m.zahler_id from public.mitgliedschaften m
    where m.person_id = v_ich and m.zahler_id is not null
  loop
    perform private.benachrichtigen(v_zahler, v_ich, 'zahlt_selbst',
      format('%s zahlt jetzt selbst', private.person_name(v_ich)),
      format('%s hat ein eigenes SEPA-Mandat erteilt und zahlt ab jetzt selbst. Was dir schon angekündigt ist, ziehen wir noch von deinem Konto ein.',
             private.person_name(v_ich)));
  end loop;
  update public.mitgliedschaften set zahler_id = null where person_id = v_ich and zahler_id is not null;

  return v_id;
end;
$$;

/**
 * Das Mandat der handelnden Person (das aktive oder gesperrte, sonst das
 * jüngste), ob sie eines braucht, und für wen sie zahlt. Ohne Sperrgrund.
 */
create function public.mein_mandat()
returns jsonb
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

  return jsonb_build_object(
    'mandat', (
      select jsonb_build_object(
               'id', m.id, 'referenz', m.referenz, 'erteilt_am', m.erteilt_am, 'stand', m.stand,
               'beendet_am', m.beendet_am, 'inhaber', b.inhaber, 'bank', b.bank_name, 'iban_ende', b.iban_ende)
      from public.mandate m
      join public.bankverbindungen b on b.id = m.bankverbindung_id
      where m.person_id = v_ich
      order by m.stand in ('aktiv', 'gesperrt') desc, m.angelegt_am desc
      limit 1),
    'braucht_mandat', private.braucht_mandat(v_ich),
    'zahlt_fuer', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'vorname', p.vorname, 'nachname', p.nachname)
                       order by lower(p.nachname), lower(p.vorname))
      from public.personen p
      where p.geloescht_am is null
        and exists (select 1 from public.mitgliedschaften m
                     where m.person_id = p.id and m.zahler_id = v_ich
                       and (m.ende is null or m.ende >= private.heute()))), '[]'::jsonb));
end;
$$;

/**
 * Der Zahler beendet das Zahlen für eine volljährige Person (4.5). Der Zahler
 * an allen Mitgliedschaften der Person wird leer; sie wird gebeten, ein
 * eigenes Mandat zu hinterlegen. Was schon in einer Lastschrift steckt, wird
 * noch beim bisherigen Zahler eingezogen (der Zahler steht an der
 * Lastschrift).
 */
create function public.zahlen_beenden(p_person uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
  v_p   public.personen;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  perform private.pruefe_ohne_kopf(v_ich);

  if not exists (select 1 from public.mitgliedschaften m where m.person_id = p_person and m.zahler_id = v_ich) then
    raise exception 'Für diese Person zahlst du nicht.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = p_person for update;
  if not private.volljaehrig_am(v_p.geburtsdatum) then
    raise exception 'Das Zahlen kannst du beenden, wenn % 18 ist.', v_p.vorname using errcode = 'check_violation';
  end if;

  update public.mitgliedschaften set zahler_id = null where person_id = p_person and zahler_id is not null;

  perform private.benachrichtigen(p_person, p_person, 'zahlen_beendet', 'Bitte eigenes SEPA-Mandat hinterlegen',
    format('%s zahlt deine Beiträge nicht mehr. Bitte hinterlege in deinem Konto ein eigenes SEPA-Mandat. Bis dahin warten deine offenen Forderungen.',
           private.person_name(v_ich)));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.4 RPCs der Verwaltung
-- ---------------------------------------------------------------------------

/** Ein Mandat auf Papier erfassen, auch für eine Person ohne Zugang (4.3 ab Schritt 3, ohne Schritt 10). */
create function public.mandat_erfassen(p_person uuid, p_iban text, p_inhaber text, p_erteilt_am date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.personen p where p.id = p_person and p.geloescht_am is null) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return private.mandat_anlegen(p_person, p_iban, p_inhaber, p_erteilt_am, false);
end;
$$;

/** Ein aktives oder gesperrtes Mandat laden und sperren, sonst die Fehler der Verwaltung. */
create function private.mandat_zum_aendern(p_id uuid)
returns public.mandate
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mandate;
begin
  select * into v_m from public.mandate where id = p_id for update;
  if not found then
    raise exception 'Dieses Mandat gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.stand in ('widerrufen', 'erloschen') then
    raise exception 'Das Mandat ist bereits beendet.' using errcode = 'check_violation';
  end if;
  return v_m;
end;
$$;

/** Widerruft ein Mandat, auf Wunsch zu einem früheren Tag. Laufende Lastschriften siehe 4.4. */
create function public.mandat_widerrufen(p_id uuid, p_am date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m  public.mandate;
  v_am date := coalesce(p_am, private.heute());
begin
  perform private.pruefe_volle_rechte();
  v_m := private.mandat_zum_aendern(p_id);

  if v_am > private.heute() or v_am < v_m.erteilt_am then
    raise exception 'Der Tag des Widerrufs liegt zwischen der Erteilung und heute.' using errcode = 'invalid_parameter_value';
  end if;

  perform private.mandat_lastschriften_beenden(p_id);
  update public.mandate set stand = 'widerrufen', beendet_am = v_am where id = p_id;
end;
$$;

/**
 * Sperrt ein Mandat (auch aus der Rückgabe heraus). Laufende Lastschriften
 * siehe 4.4. Die Person bekommt eine Nachricht, ohne den Grund.
 */
create function private.mandat_sperren(p_id uuid, p_grund text)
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

  perform private.mandat_lastschriften_beenden(p_id);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), gesperrt_von = private.handelnde_person(),
                            sperrgrund = p_grund
   where id = p_id;

  perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'mandat_gesperrt', 'SEPA-Mandat gesperrt',
    format('Über dein SEPA-Mandat %s ziehen wir vorerst nichts ein. Der Vorstand meldet sich bei dir.', v_m.referenz));
end;
$$;

create function public.mandat_sperren(p_id uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
begin
  perform private.pruefe_volle_rechte();
  if v_grund is null then
    raise exception 'Bitte einen Grund für die Sperre angeben.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.mandat_sperren(p_id, v_grund);
end;
$$;

create function public.mandat_entsperren(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mandate;
begin
  perform private.pruefe_volle_rechte();
  v_m := private.mandat_zum_aendern(p_id);
  if v_m.stand <> 'gesperrt' then
    raise exception 'Das Mandat ist nicht gesperrt.' using errcode = 'check_violation';
  end if;
  update public.mandate set stand = 'aktiv', gesperrt_am = null, gesperrt_von = null, sperrgrund = null
   where id = p_id;
end;
$$;

/** Setzt oder leert den Zahler einer Mitgliedschaft. Der Zahler ist volljährig und nicht die Person selbst. */
create function public.zahler_setzen(p_mitgliedschaft uuid, p_zahler uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
  v_z public.personen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_zahler is not null then
    select * into v_z from public.personen where id = p_zahler;
    if not found or v_z.geloescht_am is not null then
      raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
    end if;
    if p_zahler = v_m.person_id then
      raise exception 'Wer selbst zahlt, braucht keinen Zahler.' using errcode = 'check_violation';
    end if;
    if not private.volljaehrig_am(v_z.geburtsdatum) then
      raise exception 'Der Zahler muss volljährig sein.' using errcode = 'check_violation';
    end if;
  elsif v_m.zahler_id is not null and private.ist_minderjaehrig(v_m.person_id) then
    -- Entscheidung Lucas zu PR #220, Frage 6: ersetzen ja, leeren nein.
    raise exception 'Für eine minderjährige Person muss jemand zahlen. Der Zahler lässt sich nur ersetzen.'
      using errcode = 'check_violation';
  end if;

  update public.mitgliedschaften set zahler_id = p_zahler where id = v_m.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sichtbarkeit (Spezifikation 2): Lesen nur mit vollen Rechten, ohne IBAN
-- und Fingerabdruck. Personen und Zahler lesen über die RPCs.
-- ---------------------------------------------------------------------------
grant select (id, person_id, iban_ende, inhaber, bank_name, aktiv, angelegt_am, angelegt_von)
  on public.bankverbindungen to authenticated;
create policy bankverbindungen_lesen on public.bankverbindungen
  for select to authenticated
  using ((select private.hat_volle_rechte()));

grant select on public.mandate to authenticated;
create policy mandate_lesen on public.mandate
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke all on sequence private.mandatsreferenz_folge from public, anon, authenticated;
revoke execute on function public.mandat_vorschau() from public, anon, authenticated;
revoke execute on function public.mandat_erteilen(text, text, boolean) from public, anon, authenticated;
revoke execute on function public.mein_mandat() from public, anon, authenticated;
revoke execute on function public.zahlen_beenden(uuid) from public, anon, authenticated;
revoke execute on function public.mandat_erfassen(uuid, text, text, date) from public, anon, authenticated;
revoke execute on function public.mandat_widerrufen(uuid, date) from public, anon, authenticated;
revoke execute on function public.mandat_sperren(uuid, text) from public, anon, authenticated;
revoke execute on function public.mandat_entsperren(uuid) from public, anon, authenticated;
revoke execute on function public.zahler_setzen(uuid, uuid) from public, anon, authenticated;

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

grant execute on function public.mandat_vorschau() to authenticated;
grant execute on function public.mandat_erteilen(text, text, boolean) to authenticated;
grant execute on function public.mein_mandat() to authenticated;
grant execute on function public.zahlen_beenden(uuid) to authenticated;
grant execute on function public.mandat_erfassen(uuid, text, text, date) to authenticated;
grant execute on function public.mandat_widerrufen(uuid, date) to authenticated;
grant execute on function public.mandat_sperren(uuid, text) to authenticated;
grant execute on function public.mandat_entsperren(uuid) to authenticated;
grant execute on function public.zahler_setzen(uuid, uuid) to authenticated;
