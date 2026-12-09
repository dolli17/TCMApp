-- ===========================================================================
-- Umbau Paket 8: Benachrichtigungen, Arten, Kanäle, Lesen und Geräte
--
-- Spezifikation: docs/umbau/08-uebriges.md, Abschnitte 4 und 5.
--
--   Katalog     benachrichtigungsarten mit Gruppe, Kanälen, Pflichtmail und
--               Rang; Fremdschlüssel von benachrichtigungen.art;
--               benachrichtigungsart_setzen; private.pflichtmail_arten liest
--               den Katalog
--   Zustellung  Merkmal mailbenachrichtigung, private.mail_vorliebe,
--               private.mail_zustellbar, private.push_zustellbar,
--               public.ist_testadresse
--   Vertreter   private.nachricht_empfaenger: ohne eigenen Zugang geht die
--               Nachricht an den Vertreter (4.4). private.benachrichtigen,
--               belegung_melden, veranstaltung_melden und
--               veranstaltung_rundnachricht nutzen sie
--   Lesen       meine_benachrichtigungen, meine_ungelesenen,
--               benachrichtigungen_gelesen
--   Geräte      push_geraete, push_geraet_anmelden, push_geraet_abmelden,
--               push_geraet_aktiv; Konto löschen räumt die Geräte
--   Onboarding  Schritt einstellungen (nie Pflicht)
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 4.1 Katalog
-- ---------------------------------------------------------------------------
create table public.benachrichtigungsarten (
  art         text primary key
              constraint benachrichtigungsarten_art_form check (art ~ '^[a-z0-9_]+$' and char_length(art) <= 100),
  gruppe      text not null
              constraint benachrichtigungsarten_gruppe
              check (gruppe in ('buchung', 'veranstaltung', 'geld', 'mitgliedschaft', 'verwaltung')),
  bezeichnung text not null
              constraint benachrichtigungsarten_bezeichnung_laenge
              check (btrim(bezeichnung) <> '' and char_length(bezeichnung) <= 100),
  mail        boolean not null default false,
  push        boolean not null default false,
  pflichtmail boolean not null default false,
  rang        integer not null default 2
              constraint benachrichtigungsarten_rang check (rang between 0 and 9),
  constraint benachrichtigungsarten_pflichtmail check (not pflichtmail or mail)
);

comment on table public.benachrichtigungsarten is
  'Katalog der Benachrichtigungen: Gruppe, Kanäle in der Vorgabe, Pflichtmail und Rang beim Abholen. Lesen alle Angemeldeten, ändern nur über benachrichtigungsart_setzen.';

insert into public.benachrichtigungsarten (art, gruppe, bezeichnung, mail, push, pflichtmail, rang) values
  ('lastschrift_angekuendigt',       'geld',           'Lastschrift angekündigt',             true,  false, true,  0),
  ('lastschrift_zurueck',            'geld',           'Lastschrift zurückgegeben',           true,  true,  false, 1),
  ('lastschrift_entfaellt',          'geld',           'Lastschrift entfällt',                true,  true,  false, 1),
  ('mandat_gesperrt',                'geld',           'Mandat gesperrt',                     true,  true,  false, 1),
  ('mandat_erloschen',               'geld',           'Mandat erloschen',                    true,  true,  false, 1),
  ('mandat_fehlt',                   'geld',           'Mandat fehlt',                        true,  true,  false, 1),
  ('zahlt_selbst',                   'geld',           'Zahlt jetzt selbst',                  true,  true,  false, 1),
  ('zahlen_beendet',                 'geld',           'Zahlen für andere beendet',           true,  true,  false, 1),
  ('buchung_verdraengt',             'buchung',        'Buchung verdrängt',                   true,  true,  false, 1),
  ('buchung_storniert',              'buchung',        'Buchung storniert',                   true,  true,  false, 1),
  ('buchung_ausgetragen',            'buchung',        'Aus Buchung ausgetragen',             true,  true,  false, 2),
  ('buchung_verlegt',                'buchung',        'Buchung verlegt',                     true,  true,  false, 2),
  ('buchung_eingetragen',            'buchung',        'In Buchung eingetragen',              false, true,  false, 2),
  ('mitspieler_dazu',                'buchung',        'Mitspieler dazugekommen',             false, true,  false, 2),
  ('mitspieler_weg',                 'buchung',        'Mitspieler abgesprungen',             false, true,  false, 2),
  ('veranstaltung_abgesagt',         'veranstaltung',  'Veranstaltung abgesagt',              true,  true,  false, 1),
  ('veranstaltung_geaendert',        'veranstaltung',  'Veranstaltung geändert',              true,  true,  false, 2),
  ('veranstaltung_nachgerueckt',     'veranstaltung',  'Von der Warteliste nachgerückt',      true,  true,  false, 2),
  ('veranstaltung_neu',              'veranstaltung',  'Neue Veranstaltung',                  false, true,  false, 2),
  ('veranstaltung_erinnerung',       'veranstaltung',  'Erinnerung an eine Veranstaltung',    false, true,  false, 2),
  ('antrag_angenommen',              'mitgliedschaft', 'Antrag angenommen',                   true,  true,  false, 2),
  ('austritt',                       'mitgliedschaft', 'Austritt',                            true,  true,  false, 2),
  ('kuendigung_bestaetigt',          'mitgliedschaft', 'Kündigung bestätigt',                 true,  true,  false, 2),
  ('volljaehrig_bald',               'mitgliedschaft', 'Bald volljährig',                     true,  true,  false, 2),
  ('volljaehrig',                    'mitgliedschaft', 'Volljährig',                          true,  true,  false, 2),
  ('beitragsart_wechsel',            'mitgliedschaft', 'Beitragsart gewechselt',              true,  true,  false, 2),
  ('beitragsgemeinschaft',           'mitgliedschaft', 'Beitragsgemeinschaft gebildet',       true,  true,  false, 2),
  ('beitragsgemeinschaft_aufgeloest','mitgliedschaft', 'Beitragsgemeinschaft aufgelöst',      true,  true,  false, 2),
  ('antrag_neu',                     'verwaltung',     'Neuer Mitgliedsantrag',               true,  true,  false, 1),
  ('kuendigung_eingegangen',         'verwaltung',     'Kündigung eingegangen',               true,  true,  false, 1),
  ('lauf_gescheitert',               'verwaltung',     'Lauf gescheitert',                    true,  true,  false, 1),
  ('bankdatei_pruefen',              'verwaltung',     'Bankdatei prüfen',                    true,  true,  false, 1),
  ('glaeubiger_fehlen',              'verwaltung',     'Gläubigerdaten fehlen',               true,  true,  false, 1),
  ('storno_offen',                   'verwaltung',     'Storno offen',                        false, true,  false, 2),
  ('veranstaltung_erstatten',        'verwaltung',     'Veranstaltung erstatten',             false, true,  false, 2),
  ('gastgebuehr_pruefen',            'verwaltung',     'Gastgebühr prüfen',                   false, true,  false, 2),
  ('beitrag_korrektur',              'verwaltung',     'Beitrag korrigieren',                 false, true,  false, 2),
  ('geburtsdatum_geaendert',         'verwaltung',     'Geburtsdatum geändert',               false, true,  false, 2),
  ('konto_ungenutzt',                'verwaltung',     'Konto ungenutzt',                     false, true,  false, 2),
  ('beitragslauf',                   'verwaltung',     'Beitragslauf',                        false, true,  false, 2);

alter table public.benachrichtigungen
  add constraint benachrichtigungen_art_fkey
  foreign key (art) references public.benachrichtigungsarten (art) on update cascade on delete restrict;

alter table public.benachrichtigungsarten enable row level security;
grant select on public.benachrichtigungsarten to authenticated;
create policy benachrichtigungsarten_lesen on public.benachrichtigungsarten
  for select to authenticated using (true);

create trigger benachrichtigungsarten_protokollieren
  after insert or update or delete on public.benachrichtigungsarten
  for each row execute function private.protokollieren('', '', 'art,bezeichnung');

/** Kanäle einer Art in der Vorgabe ändern; null heißt unverändert. */
create function public.benachrichtigungsart_setzen(p_art text, p_mail boolean, p_push boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a public.benachrichtigungsarten;
begin
  perform private.pruefe_volle_rechte();

  select * into v_a from public.benachrichtigungsarten where art = p_art for update;
  if not found then
    raise exception 'Diese Benachrichtigung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_a.pflichtmail and p_mail is not null and not p_mail then
    raise exception 'Diese Benachrichtigung geht immer per E-Mail.' using errcode = 'check_violation';
  end if;

  update public.benachrichtigungsarten
     set mail = coalesce(p_mail, mail),
         push = coalesce(p_push, push)
   where art = p_art
     and (mail, push) is distinct from (coalesce(p_mail, mail), coalesce(p_push, push));
end;
$$;

/** Paket 4: Arten, die immer als Mail gehen. Liest jetzt den Katalog. */
create or replace function private.pflichtmail_arten()
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(a.art order by a.art), '{}'::text[])
  from public.benachrichtigungsarten a where a.pflichtmail;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Mail-Vorliebe
-- ---------------------------------------------------------------------------
insert into public.merkmalsarten (code, name, beschreibung, wertart, mehrfach, selbst_aenderbar, einwilligung, reihenfolge)
values ('mailbenachrichtigung', 'E-Mail-Benachrichtigungen',
        'Welche Benachrichtigungen zusätzlich per E-Mail kommen. In der App stehen alle. '
        'Die Ankündigung einer Lastschrift kommt immer per E-Mail.',
        'liste', false, true, false, 40);

insert into public.merkmalsoptionen (merkmalsart_id, wert, bezeichnung, reihenfolge)
select a.id, o.wert, o.bezeichnung, o.reihenfolge
from public.merkmalsarten a
cross join (values
  ('alle',     'Alle Benachrichtigungen', 1),
  ('wichtige', 'Nur Wichtiges',           2),
  ('keine',    'Keine E-Mails',           3)
) as o (wert, bezeichnung, reihenfolge)
where a.code = 'mailbenachrichtigung';

/** Mail-Vorliebe einer Person: alle, wichtige (Vorgabe) oder keine. */
create function private.mail_vorliebe(p_person uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select o.wert
       from public.merkmale m
       join public.merkmalsarten a on a.id = m.merkmalsart_id and a.code = 'mailbenachrichtigung'
       join public.merkmalsoptionen o on o.id = m.option_id
      where m.person_id = p_person
      limit 1),
    'wichtige');
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Wer was bekommt
-- ---------------------------------------------------------------------------

/** Adressen, an die nie eine Mail geht (Domains example.*, Endungen .test, .local …). */
create function public.ist_testadresse(p_email text)
returns boolean
language sql
immutable
security definer   -- alle RPCs in public (01 test_funktionen_mit_search_path)
set search_path = ''
as $$
  select coalesce(
    lower(split_part(p_email, '@', 2)) ~ '(^|[.])example[.](org|com|net)$'
    or lower(split_part(p_email, '@', 2)) ~ '[.](test|example|invalid|localhost|local)$',
    false);
$$;

/** Geht diese Benachrichtigung als Mail an die Person? (4.3, die eine Stelle) */
create function private.mail_zustellbar(p_empfaenger uuid, p_art text, p_angelegt_am timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select p.email is not null
       and p.email::text ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
       and not public.ist_testadresse(p.email::text)
       and p.geloescht_am is null
       and (a.pflichtmail
            or (p_angelegt_am > now() - interval '1 day'
                and p.gesperrt_am is null
                and private.mail_vorliebe(p.id) <> 'keine'
                and (a.mail or private.mail_vorliebe(p.id) = 'alle')))
    from public.personen p
    join public.benachrichtigungsarten a on a.art = p_art
    where p.id = p_empfaenger), false);
$$;

-- ---------------------------------------------------------------------------
-- 5.1 Push-Geräte
-- ---------------------------------------------------------------------------
create table public.push_geraete (
  id                 uuid primary key default gen_random_uuid(),
  person_id          uuid not null references public.personen (id) on delete cascade,
  token              text not null unique
                     constraint push_geraete_token_laenge check (btrim(token) <> '' and char_length(token) <= 500),
  plattform          text not null constraint push_geraete_plattform check (plattform in ('ios', 'android')),
  anbieter           text not null constraint push_geraete_anbieter check (anbieter in ('apns', 'fcm')),
  geraetename        text constraint push_geraete_geraetename_laenge check (char_length(geraetename) <= 100),
  angelegt_am        timestamptz not null default now(),
  zuletzt_gesehen_am timestamptz not null default now(),
  stillgelegt_am     timestamptz
);

create index push_geraete_person_idx on public.push_geraete (person_id);

comment on table public.push_geraete is
  'Geräte für Push-Nachrichten. Lesen nur die eigene Person; schreiben nur über die RPCs.';

alter table public.push_geraete enable row level security;
grant select on public.push_geraete to authenticated;
create policy push_geraete_lesen on public.push_geraete
  for select to authenticated using (person_id = (select private.handelnde_person()));

/** Geht diese Benachrichtigung als Push an die Person? */
create function private.push_zustellbar(p_empfaenger uuid, p_art text, p_angelegt_am timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select a.push
       and p_angelegt_am > now() - interval '1 day'
       and p.gesperrt_am is null
       and p.geloescht_am is null
       and exists (select 1 from public.push_geraete g where g.person_id = p.id and g.stillgelegt_am is null)
    from public.personen p
    join public.benachrichtigungsarten a on a.art = p_art
    where p.id = p_empfaenger), false);
$$;

/** Meldet ein Gerät für Push an. Ein fremdes Gerät zieht nur um, wenn es stillgelegt ist oder der bisherige Besitzer keinen Zugang mehr hat. */
create function public.push_geraet_anmelden(p_token text, p_plattform text, p_anbieter text, p_geraetename text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich   uuid := private.handelnde_person();
  v_token text := nullif(btrim(coalesce(p_token, '')), '');
  v_name  text := nullif(btrim(coalesce(p_geraetename, '')), '');
  v_alt   public.push_geraete;
begin
  p_anbieter := btrim(p_anbieter);
  p_plattform := btrim(p_plattform);
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  if v_token is null then
    raise exception 'Ohne Marke lässt sich kein Gerät anmelden.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_token) > 500 then
    raise exception 'Die Marke hat höchstens 500 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;
  if nullif(btrim(coalesce(p_anbieter, '')), '') is null then
    raise exception 'Ohne Push-Anbieter (apns oder fcm) lässt sich kein Gerät anmelden.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_anbieter not in ('apns', 'fcm') then
    raise exception 'Unbekannter Push-Anbieter "%".', p_anbieter using errcode = 'invalid_parameter_value';
  end if;
  if p_plattform is null or p_plattform not in ('ios', 'android') then
    raise exception 'Unbekannte Plattform "%".', coalesce(p_plattform, '') using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_name) > 100 then
    raise exception 'Der Gerätename hat höchstens 100 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_alt from public.push_geraete where token = v_token for update;
  if found and v_alt.person_id <> v_ich and v_alt.stillgelegt_am is null
     and exists (select 1 from public.personen p
                  where p.id = v_alt.person_id and p.auth_user_id is not null
                    and p.gesperrt_am is null and p.zugang_pausiert_am is null and p.geloescht_am is null) then
    raise exception 'Dieses Gerät ist noch für ein anderes Mitglied angemeldet. Bitte dort zuerst abmelden.'
      using errcode = 'check_violation';
  end if;

  insert into public.push_geraete (person_id, token, plattform, anbieter, geraetename)
  values (v_ich, v_token, p_plattform, p_anbieter, v_name)
  on conflict (token) do update
     set person_id = excluded.person_id,
         plattform = excluded.plattform,
         anbieter = excluded.anbieter,
         geraetename = excluded.geraetename,
         zuletzt_gesehen_am = now(),
         stillgelegt_am = null,
         angelegt_am = case when public.push_geraete.person_id = excluded.person_id
                            then public.push_geraete.angelegt_am else now() end;
end;
$$;

/** Meldet das eigene Gerät ab. false, wenn es kein eigenes Gerät mit dieser Marke gab. */
create function public.push_geraet_abmelden(p_token text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  delete from public.push_geraete where token = btrim(coalesce(p_token, '')) and person_id = v_ich;
  return found;
end;
$$;

/** Ist das eigene Gerät mit dieser Marke angemeldet und nicht stillgelegt? */
create function public.push_geraet_aktiv(p_token text)
returns boolean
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
  return exists (select 1 from public.push_geraete
                  where token = btrim(coalesce(p_token, '')) and person_id = v_ich and stillgelegt_am is null);
end;
$$;

-- Konto löschen (private.konto_loeschen_ausfuehren) setzt geloescht_am; dann
-- gehen die Geräte mit. Die Sperre lässt sie stehen.
create function private.push_geraete_beim_loeschen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.push_geraete where person_id = new.id;
  return null;
end;
$$;

create trigger personen_push_geraete_loeschen
  after update of geloescht_am on public.personen
  for each row when (old.geloescht_am is null and new.geloescht_am is not null)
  execute function private.push_geraete_beim_loeschen();

-- ---------------------------------------------------------------------------
-- 4.4 Personen ohne eigenen Zugang
-- ---------------------------------------------------------------------------

/**
 * Wer eine Nachricht an p_person liest: die Person selbst, oder, wenn sie
 * keinen eigenen Zugang hat (keine Anmeldung oder pausiert), ihr Vertreter.
 * Eine Stufe, keine Kette. Ohne Vertreter bleibt es die Person.
 */
create function private.nachricht_empfaenger(p_person uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case
           when p.auth_user_id is null or p.zugang_pausiert_am is not null
             then coalesce(private.vertreter_von(p.id), p.id)
           else p.id
         end
  from public.personen p where p.id = p_person;
$$;

/**
 * Legt eine Benachrichtigung an (die eine Stelle). Leitet an den Vertreter um
 * (4.4). Wird umgeleitet und ist der Vertreter die handelnde Person, entsteht
 * nichts: Wer selbst handelt, bekommt keine Nachricht über die eigene
 * Handlung (wie in Paket 5). Dieselbe Nachricht entsteht in einer
 * Transaktion nur einmal; dann kommt die vorhandene Id zurück.
 */
create or replace function private.benachrichtigen(p_empfaenger uuid, p_betrifft uuid, p_art text, p_titel text, p_text text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_an uuid := coalesce(private.nachricht_empfaenger(p_empfaenger), p_empfaenger);
  v_id uuid;
begin
  -- Die Pflichtmail (Vorabankündigung) entsteht immer, auch wenn der
  -- Vertreter selbst gehandelt hat.
  if v_an is distinct from p_empfaenger and v_an = private.handelnde_person()
     and not (p_art = any (private.pflichtmail_arten())) then
    return null;
  end if;

  select n.id into v_id
  from public.benachrichtigungen n
  where n.empfaenger_id = v_an
    and n.betrifft_id is not distinct from p_betrifft
    and n.art = p_art and n.titel = p_titel and n.text = p_text
    and n.angelegt_am = now()
  limit 1;
  if found then
    return v_id;
  end if;

  insert into public.benachrichtigungen (empfaenger_id, betrifft_id, art, titel, text)
  values (v_an, p_betrifft, p_art, p_titel, p_text)
  returning id into v_id;
  return v_id;
end;
$$;

-- Paket 5: Empfänger sind die Person und ihr Vertreter, beide nach
-- nachricht_empfaenger aufgelöst, ohne die handelnde Person. So greifen das
-- Aufheben der Gegenstücke und die Doppelprüfung auch nach der Umleitung.
create or replace function private.belegung_melden(p_belegung uuid, p_person uuid, p_art text, p_titel text, p_text text)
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
    select distinct private.nachricht_empfaenger(e)
    from unnest(array[p_person, private.vertreter_von(p_person)]) e
    where e is not null
  loop
    continue when v_empfaenger is null or v_empfaenger = v_ich;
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

    insert into public.benachrichtigungen (empfaenger_id, betrifft_id, art, titel, text, belegung_id)
    values (v_empfaenger, p_person, p_art, p_titel, p_text, p_belegung);
  end loop;
end;
$$;

-- Paket 7: wie belegung_melden.
create or replace function private.veranstaltung_melden(p_veranstaltung uuid, p_person uuid, p_art text, p_titel text, p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich        uuid := private.handelnde_person();
  v_empfaenger uuid;
begin
  if p_person is null then
    return;
  end if;
  for v_empfaenger in
    select distinct private.nachricht_empfaenger(e)
    from unnest(array[p_person, private.vertreter_von(p_person)]) e
    where e is not null
  loop
    continue when v_empfaenger is null or v_empfaenger = v_ich;
    insert into public.benachrichtigungen (empfaenger_id, betrifft_id, art, titel, text, veranstaltung_id)
    values (v_empfaenger, p_person, p_art, p_titel, p_text, p_veranstaltung);
  end loop;
end;
$$;

-- Paket 7: Rundnachricht. Die Empfänger werden vor dem Bündeln aufgelöst;
-- so bekommt ein Elternteil eine Nachricht, nicht eine für sich und eine für
-- das Kind ohne Zugang.
create or replace function private.veranstaltung_rundnachricht(
  p_veranstaltung uuid, p_art text, p_titel text, p_text text, p_ohne_anmeldung boolean,
  p_nicht_seit timestamptz default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich    uuid := private.handelnde_person();
  v_e      record;
  v_anzahl integer := 0;
begin
  for v_e in
    with mitglieder as (
      select p.id
      from public.personen p
      where p.geloescht_am is null
        and private.ist_mitglied(p.id)
        and (not p_ohne_anmeldung or not exists (
              select 1 from public.anmeldungen a
               where a.veranstaltung_id = p_veranstaltung and a.person_id = p.id))
    ), paare as (
      select private.nachricht_empfaenger(m.id) as empfaenger, m.id as betrifft from mitglieder m
      union
      select private.nachricht_empfaenger(private.vertreter_von(m.id)), m.id from mitglieder m
    )
    select x.empfaenger,
           case when bool_or(x.empfaenger = x.betrifft) then x.empfaenger
                when count(distinct x.betrifft) = 1 then (array_agg(x.betrifft))[1] end as betrifft
    from paare x
    where x.empfaenger is not null and x.empfaenger is distinct from v_ich
      and (p_nicht_seit is null or not exists (
            select 1 from public.benachrichtigungen n
             where n.veranstaltung_id = p_veranstaltung and n.empfaenger_id = x.empfaenger
               and n.art = 'veranstaltung_neu' and n.angelegt_am > p_nicht_seit))
    group by x.empfaenger
    order by x.empfaenger
  loop
    insert into public.benachrichtigungen (empfaenger_id, betrifft_id, art, titel, text, veranstaltung_id)
    values (v_e.empfaenger, v_e.betrifft, p_art, p_titel, p_text, p_veranstaltung);
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Lesen
-- ---------------------------------------------------------------------------

/** Die eigenen Benachrichtigungen: ungelesene zuerst, dann neueste. */
create function public.meine_benachrichtigungen(p_limit integer default 30)
returns table (
  id uuid, art text, gruppe text, titel text, text text, gelesen_am timestamptz, angelegt_am timestamptz,
  betrifft_id uuid, betrifft_name text, veranstaltung_id uuid, belegung_id uuid)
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
  if p_limit is null or p_limit < 1 or p_limit > 200 then
    raise exception 'Es lassen sich 1 bis 200 Benachrichtigungen abrufen.' using errcode = 'invalid_parameter_value';
  end if;

  return query
  select n.id, n.art, a.gruppe, n.titel, n.text, n.gelesen_am, n.angelegt_am,
         n.betrifft_id,
         case when n.betrifft_id is not null and n.betrifft_id <> v_ich then private.person_name(n.betrifft_id) end,
         n.veranstaltung_id, n.belegung_id
  from public.benachrichtigungen n
  join public.benachrichtigungsarten a on a.art = n.art
  where n.empfaenger_id = v_ich
  order by n.gelesen_am is null desc, n.angelegt_am desc, n.id
  limit p_limit;
end;
$$;

/** Zahl der eigenen ungelesenen Benachrichtigungen. */
create function public.meine_ungelesenen()
returns integer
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
  return (select count(*)::integer from public.benachrichtigungen
           where empfaenger_id = v_ich and gelesen_am is null);
end;
$$;

/** Hakt eigene ungelesene Benachrichtigungen ab; ohne Liste alle. Liefert die Zahl. */
create function public.benachrichtigungen_gelesen(p_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich    uuid := private.handelnde_person();
  v_anzahl integer;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  update public.benachrichtigungen
     set gelesen_am = now()
   where empfaenger_id = v_ich and gelesen_am is null
     and (p_ids is null or id = any (p_ids));
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.2 Onboarding-Schritt einstellungen
-- ---------------------------------------------------------------------------
create or replace function private.onboarding_schritte(p_person uuid)
returns table (schluessel text, pflicht boolean, erledigt boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select s.schluessel, s.pflicht, s.erledigt
  from public.personen p
  cross join lateral (values
    (1, 'passwort',
        p.auth_user_id is not null,
        exists (select 1 from auth.users u
                 where u.id = p.auth_user_id and coalesce(u.encrypted_password, '') <> '')),
    (2, 'stammdaten',
        true,
        p.onboarding_stammdaten_am is not null
        and cardinality(private.fehlende_stammdaten(p.geburtsdatum, p.geschlecht, p.strasse, p.plz,
                                                    p.ort, p.telefon, p.mobil)) = 0),
    (3, 'rechtliches',
        true,
        cardinality(private.offene_rechtstexte(p.id)) = 0),
    (4, 'notfallkontakt',
        private.ist_minderjaehrig(p.id),
        p.notfall_name is not null and p.notfall_telefon is not null),
    -- Paket 4: das SEPA-Mandat, Pflicht für jeden, der eins braucht.
    (4.5, 'mandat',
        private.braucht_mandat(p.id),
        exists (select 1 from public.mandate m where m.person_id = p.id and m.stand = 'aktiv')),
    (5, 'einwilligungen',
        false,
        exists (select 1 from public.merkmale m
                 join public.merkmalsarten a on a.id = m.merkmalsart_id
                 where m.person_id = p.id and a.einwilligung)),
    (6, 'tennis',
        false,
        p.lk is not null or p.nuliga_id is not null),
    -- Paket 8: Benachrichtigungen, nie Pflicht.
    (7, 'einstellungen',
        false,
        exists (select 1 from public.merkmale m
                 join public.merkmalsarten a on a.id = m.merkmalsart_id
                 where m.person_id = p.id and a.code = 'mailbenachrichtigung')
        or exists (select 1 from public.push_geraete g where g.person_id = p.id and g.stillgelegt_am is null))
  ) as s(reihe, schluessel, pflicht, erledigt)
  where p.id = p_person
  order by s.reihe;
$$;

create or replace function public.mein_onboarding()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_ich    uuid := private.handelnde_person();
  v_p      public.personen;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = v_person;

  return jsonb_build_object(
    'person_id', v_p.id,
    'abgeschlossen_am', v_p.onboarding_abgeschlossen_am,
    'minderjaehrig', private.ist_minderjaehrig(v_p.id),
    'schritte', coalesce((
      select jsonb_agg(jsonb_build_object('schluessel', s.schluessel, 'pflicht', s.pflicht, 'erledigt', s.erledigt))
      from private.onboarding_schritte(v_p.id) s), '[]'::jsonb),
    'fehlende_stammdaten', to_jsonb(private.fehlende_stammdaten(
      v_p.geburtsdatum, v_p.geschlecht, v_p.strasse, v_p.plz, v_p.ort, v_p.telefon, v_p.mobil)),
    'offene_rechtstexte', to_jsonb(private.offene_rechtstexte(v_p.id)),
    -- Paket 4: was der Schritt mandat zeigt.
    'mandat_vorschau', public.mandat_vorschau(),
    -- Paket 8: was der Schritt einstellungen zeigt. Leer heißt: noch nicht
    -- gewählt, es gilt "wichtige".
    'mailbenachrichtigung', (
      select o.wert from public.merkmale m
        join public.merkmalsarten a on a.id = m.merkmalsart_id and a.code = 'mailbenachrichtigung'
        join public.merkmalsoptionen o on o.id = m.option_id
       where m.person_id = v_p.id limit 1),
    'push_geraet', exists (select 1 from public.push_geraete g
                            where g.person_id = v_p.id and g.stillgelegt_am is null),
    'personen', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', x.id, 'vorname', x.vorname, 'nachname', x.nachname,
               'onboarding_offen', x.onboarding_abgeschlossen_am is null)
             order by x.id <> v_ich, lower(x.nachname), lower(x.vorname))
      from public.personen x
      where (x.id = v_ich
             or x.id in (select v.vertretene_id from public.vertretungen v
                          where v.vertreter_id = v_ich and v.beendet_am is null
                            and private.heute() < v.gueltig_bis))
        and x.geloescht_am is null), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.mail_vorliebe(uuid) from public, anon, authenticated;
revoke execute on function private.mail_zustellbar(uuid, text, timestamptz) from public, anon, authenticated;
revoke execute on function private.push_zustellbar(uuid, text, timestamptz) from public, anon, authenticated;
revoke execute on function private.nachricht_empfaenger(uuid) from public, anon, authenticated;
revoke execute on function private.push_geraete_beim_loeschen() from public, anon, authenticated;
revoke execute on function private.pflichtmail_arten() from public, anon, authenticated;

revoke execute on function public.ist_testadresse(text) from public, anon;
grant execute on function public.ist_testadresse(text) to authenticated, service_role;

revoke execute on function public.benachrichtigungsart_setzen(text, boolean, boolean) from public, anon;
revoke execute on function public.meine_benachrichtigungen(integer) from public, anon;
revoke execute on function public.meine_ungelesenen() from public, anon;
revoke execute on function public.benachrichtigungen_gelesen(uuid[]) from public, anon;
revoke execute on function public.push_geraet_anmelden(text, text, text, text) from public, anon;
revoke execute on function public.push_geraet_abmelden(text) from public, anon;
revoke execute on function public.push_geraet_aktiv(text) from public, anon;
grant execute on function public.benachrichtigungsart_setzen(text, boolean, boolean) to authenticated;
grant execute on function public.meine_benachrichtigungen(integer) to authenticated;
grant execute on function public.meine_ungelesenen() to authenticated;
grant execute on function public.benachrichtigungen_gelesen(uuid[]) to authenticated;
grant execute on function public.push_geraet_anmelden(text, text, text, text) to authenticated;
grant execute on function public.push_geraet_abmelden(text) to authenticated;
grant execute on function public.push_geraet_aktiv(text) to authenticated;
