-- ===========================================================================
-- Umbau Paket 7: Veranstaltungen
--
-- Spezifikation: docs/umbau/07-veranstaltungen-arbeitsdienst.md, Abschnitte
-- 2.1, 2.2, 2.6, 3, 4 und 6.
--
--   Tabellen      veranstaltungen (bisher events), anmeldungen
--                 (event_registrations)
--   Ergänzt       forderungen.anmeldung_id, benachrichtigungen.veranstaltung_id
--   Hilfen        veranstaltung_schluss, veranstaltung_belegt,
--                 veranstaltung_wann, pruefe_darf_veranstaltungen,
--                 anmeldung_person_pruefen, veranstaltung_nachruecken (die
--                 eine Stelle für die Warteliste), veranstaltung_melden (die
--                 eine Stelle für Nachrichten an eine Person),
--                 veranstaltung_rundnachricht (Rundnachrichten),
--                 anmeldung_protokollieren, veranstaltung_erinnern (Lauf)
--   Mitglieder    veranstaltungen_fuer_mich, mein_wartelistenplatz,
--                 veranstaltung_anmelden, anmeldung_aendern,
--                 veranstaltung_abmelden
--   Verwaltung    veranstaltung_speichern, veranstaltung_veroeffentlichen,
--                 veranstaltung_absagen, veranstaltung_loeschen,
--                 veranstaltung_ankuendigen, veranstaltungen_uebersicht,
--                 veranstaltung_teilnehmer, anmeldung_anlegen,
--                 anmeldung_setzen, anmeldung_abmelden
--
-- Erweiterungsstellen für 20270101002200_veranstaltungsgebuehr.sql:
--   private.anmeldung_gebuehr_abgleichen     hier ohne Wirkung; die RPCs der
--                                            Verwaltung rufen sie schon
--   private.veranstaltung_gebuehren_absagen  hier ohne Wirkung; die Absage
--                                            ruft sie schon
--   private.veranstaltung_gebuehren_nachholen hier ohne Wirkung; das Abmelden
--                                            des Mitglieds ruft sie schon
--
-- Alle RPCs der Mitglieder handeln für die betroffene Person
-- (private.betroffene_person): Ein Elternteil meldet über den Umschalter sein
-- Kind an, angemeldet ist dann das Kind. Jede ändernde RPC sperrt die Zeile
-- der Veranstaltung, bevor sie prüft.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create type public.veranstaltungsart as enum ('fest', 'termin', 'arbeitseinsatz');
create type public.veranstaltungsstand as enum ('entwurf', 'veroeffentlicht', 'abgesagt');
create type public.anmeldestand as enum ('angemeldet', 'wartend', 'abgemeldet');

-- ---------------------------------------------------------------------------
-- 2.1 veranstaltungen (bisher events)
-- ---------------------------------------------------------------------------
create table public.veranstaltungen (
  id                      uuid primary key default gen_random_uuid(),
  art                     public.veranstaltungsart not null,
  titel                   text not null,
  beschreibung            text,
  ort                     text,
  beginn                  timestamptz not null,
  ende                    timestamptz,
  stand                   public.veranstaltungsstand not null default 'entwurf',
  mit_anmeldung           boolean not null default false,
  anmeldeschluss          timestamptz,
  plaetze                 integer,
  begleitpersonen_erlaubt boolean not null default false,
  gebuehr_cent            integer,
  stunden                 numeric(6, 2),
  gebuehren_am            timestamptz,
  veroeffentlicht_am      timestamptz,
  abgesagt_am             timestamptz,
  angekuendigt_am         timestamptz,
  erinnert_am             timestamptz,
  angelegt_von            uuid references public.personen (id) on delete set null,
  angelegt_am             timestamptz not null default now(),
  geaendert_am            timestamptz not null default now(),
  constraint veranstaltungen_titel_laenge check (btrim(titel) <> '' and char_length(titel) <= 200),
  constraint veranstaltungen_beschreibung_laenge check (char_length(beschreibung) <= 4000),
  constraint veranstaltungen_ort_laenge check (char_length(ort) <= 200),
  constraint veranstaltungen_ende_nach_beginn check (ende is null or ende >= beginn),
  constraint veranstaltungen_schluss_vor_beginn check (anmeldeschluss is null or anmeldeschluss <= beginn),
  constraint veranstaltungen_plaetze_positiv check (plaetze is null or plaetze >= 1),
  constraint veranstaltungen_gebuehr_bereich check (gebuehr_cent is null or gebuehr_cent between 1 and 100000),
  constraint veranstaltungen_stunden_bereich check (stunden is null or (stunden > 0 and stunden <= 24)),
  constraint veranstaltungen_stunden_nur_arbeitseinsatz check (stunden is null or art = 'arbeitseinsatz'),
  -- Ohne Anmeldung: kein Schluss, keine Plätze, keine Gebühr, keine Begleitpersonen.
  constraint veranstaltungen_ohne_anmeldung check (
    mit_anmeldung
    or (anmeldeschluss is null and plaetze is null and gebuehr_cent is null and not begleitpersonen_erlaubt)),
  -- Neu: Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.
  constraint veranstaltungen_arbeitseinsatz_ohne_gebuehr check (
    art <> 'arbeitseinsatz' or (gebuehr_cent is null and not begleitpersonen_erlaubt))
);

comment on table public.veranstaltungen is
  'Feste, Termine und Arbeitseinsätze. Schreiben nur über RPCs. Mitglieder lesen alles außer Entwürfen, ohne angelegt_von, angekuendigt_am, erinnert_am und gebuehren_am.';
comment on column public.veranstaltungen.anmeldeschluss is 'Leer: Es gilt der Beginn (private.veranstaltung_schluss).';
comment on column public.veranstaltungen.plaetze is 'Personen samt Begleitpersonen. Leer: unbegrenzt.';
comment on column public.veranstaltungen.gebuehr_cent is 'Je Person, auch je Begleitperson. Leer: keine Gebühr.';
comment on column public.veranstaltungen.stunden is 'Nur beim Arbeitseinsatz: Vorgabe der Stunden je Person beim Bestätigen.';
comment on column public.veranstaltungen.gebuehren_am is
  'Wann die Gebühren erzeugt wurden (Lauf oder private.veranstaltung_gebuehren_nachholen). Nur bei Veranstaltungen mit Gebühr; ohne Gebühr bleibt es leer.';

create index veranstaltungen_beginn_idx on public.veranstaltungen (beginn);
create index veranstaltungen_angelegt_von_idx on public.veranstaltungen (angelegt_von);

create trigger veranstaltungen_geaendert_am
  before update on public.veranstaltungen
  for each row execute function extensions.moddatetime(geaendert_am);

-- Wie bisher: alles außer den technischen Zeitstempeln.
create trigger veranstaltungen_protokollieren
  after insert or update or delete on public.veranstaltungen
  for each row execute function private.protokollieren(
    '', 'angelegt_am,geaendert_am,angekuendigt_am,erinnert_am,gebuehren_am', 'titel,beginn');

alter table public.veranstaltungen enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 anmeldungen (bisher event_registrations)
-- ---------------------------------------------------------------------------
create table public.anmeldungen (
  id               uuid primary key default gen_random_uuid(),
  veranstaltung_id uuid not null references public.veranstaltungen (id) on delete restrict,
  person_id        uuid not null references public.personen (id) on delete restrict,
  begleitpersonen  integer not null default 0,
  bemerkung        text,
  stand            public.anmeldestand not null default 'angemeldet',
  stunden          numeric(6, 2),
  bestaetigt_am    timestamptz,
  bestaetigt_von   uuid references public.personen (id) on delete set null,
  angemeldet_am    timestamptz not null default now(),
  wartend_seit     timestamptz,
  abgemeldet_am    timestamptz,
  angelegt_von     uuid references public.personen (id) on delete set null,
  geaendert_am     timestamptz not null default now(),
  constraint anmeldungen_eine_je_person unique (veranstaltung_id, person_id),
  constraint anmeldungen_begleitpersonen_bereich check (begleitpersonen between 0 and 20),
  constraint anmeldungen_bemerkung_laenge check (char_length(bemerkung) <= 500),
  constraint anmeldungen_stunden_bereich check (stunden is null or (stunden > 0 and stunden <= 24)),
  -- Stunden nur mit Bestätigung, Bestätigung nur bei angemeldet.
  constraint anmeldungen_stunden_nur_bestaetigt check ((stunden is null) = (bestaetigt_am is null)),
  constraint anmeldungen_bestaetigt_nur_angemeldet check (bestaetigt_am is null or stand = 'angemeldet'),
  constraint anmeldungen_bestaetigt_von check (bestaetigt_von is null or bestaetigt_am is not null),
  constraint anmeldungen_wartend_seit check ((stand = 'wartend') = (wartend_seit is not null)),
  constraint anmeldungen_abgemeldet_am check ((stand = 'abgemeldet') = (abgemeldet_am is not null))
);

comment on table public.anmeldungen is
  'Anmeldungen zu Veranstaltungen. Die betroffene Person liest ihre eigenen, volle Rechte alle, die Platzverwaltung die der Arbeitseinsätze. Schreiben nur über RPCs.';
comment on column public.anmeldungen.stunden is 'Nur beim Arbeitseinsatz, nur mit bestaetigt_am: die bestätigten Stunden.';
comment on column public.anmeldungen.wartend_seit is 'Reihenfolge der Warteliste.';
comment on column public.anmeldungen.angelegt_von is 'Die handelnde Person; bei einem Elternteil für sein Kind der Elternteil.';

create index anmeldungen_person_idx on public.anmeldungen (person_id);
create index anmeldungen_veranstaltung_stand_idx on public.anmeldungen (veranstaltung_id, stand);
create index anmeldungen_bestaetigt_von_idx on public.anmeldungen (bestaetigt_von);
create index anmeldungen_angelegt_von_idx on public.anmeldungen (angelegt_von);

create trigger anmeldungen_geaendert_am
  before update on public.anmeldungen
  for each row execute function extensions.moddatetime(geaendert_am);

alter table public.anmeldungen enable row level security;

/** Stunden nur bei einem Arbeitseinsatz (Spezifikation 2.2), auch für den Tabellenbesitzer. */
create function private.anmeldung_pruefen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.stunden is not null
     and (select v.art from public.veranstaltungen v where v.id = new.veranstaltung_id) <> 'arbeitseinsatz' then
    raise exception 'Stunden gibt es nur beim Arbeitseinsatz.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger anmeldungen_pruefen
  before insert or update of stunden, veranstaltung_id on public.anmeldungen
  for each row execute function private.anmeldung_pruefen();

-- ---------------------------------------------------------------------------
-- 2.6 Ergänzungen an bestehenden Tabellen
-- ---------------------------------------------------------------------------
alter table public.forderungen
  add column anmeldung_id uuid references public.anmeldungen (id) on delete set null;
comment on column public.forderungen.anmeldung_id is 'Die Anmeldung einer Veranstaltungsgebühr.';
create index forderungen_anmeldung_idx on public.forderungen (anmeldung_id) where anmeldung_id is not null;

alter table public.benachrichtigungen
  add column veranstaltung_id uuid references public.veranstaltungen (id) on delete set null;
comment on column public.benachrichtigungen.veranstaltung_id is
  'Gesetzt bei allen Benachrichtigungen zu einer Veranstaltung (private.veranstaltung_melden, Rundnachrichten, veranstaltung_erstatten).';
create index benachrichtigungen_veranstaltung_idx
  on public.benachrichtigungen (veranstaltung_id, empfaenger_id, art) where veranstaltung_id is not null;

-- ---------------------------------------------------------------------------
-- Hilfen
-- ---------------------------------------------------------------------------

/** Ab wann eine Anmeldung feststeht: Anmeldeschluss, sonst Beginn. Bisher event_schluss. */
create function private.veranstaltung_schluss(v public.veranstaltungen)
returns timestamptz
language sql
immutable
set search_path = ''
as $$
  select coalesce(v.anmeldeschluss, v.beginn);
$$;

/** Angemeldete Personen samt Begleitpersonen. Bisher event_belegt. */
create function private.veranstaltung_belegt(p_veranstaltung uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(1 + a.begleitpersonen), 0)::integer
  from public.anmeldungen a
  where a.veranstaltung_id = p_veranstaltung and a.stand = 'angemeldet';
$$;

/** „am 06.11.2026, 18:00-22:00 Uhr, Clubhaus“ in Europe/Berlin. Bisher event_wann. */
create function private.veranstaltung_wann(p_beginn timestamptz, p_ende timestamptz, p_ort text)
returns text
language sql
stable
set search_path = ''
as $$
  select 'am ' || to_char(p_beginn at time zone 'Europe/Berlin', 'DD.MM.YYYY') || ', '
      || to_char(p_beginn at time zone 'Europe/Berlin', 'HH24:MI')
      || case
           when p_ende is null then ' Uhr'
           when (p_ende at time zone 'Europe/Berlin')::date = (p_beginn at time zone 'Europe/Berlin')::date
             then '-' || to_char(p_ende at time zone 'Europe/Berlin', 'HH24:MI') || ' Uhr'
           else ' Uhr bis ' || to_char(p_ende at time zone 'Europe/Berlin', 'DD.MM.YYYY, HH24:MI') || ' Uhr'
         end
      || coalesce(', ' || p_ort, '');
$$;

/** Vor jeder Aktion eines Mitglieds (Spezifikation 3). */
create function private.pruefe_darf_veranstaltungen()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  if not private.darf_selbst('veranstaltungen') then
    raise exception 'Zu Veranstaltungen meldet dich dein Elternteil an.' using errcode = 'insufficient_privilege';
  end if;
end;
$$;

/**
 * Wen die Verwaltung anmelden darf (4.2): eine Person mit laufender
 * Mitgliedschaft, nicht gesperrt. Ein offenes Onboarding hindert nicht
 * (Entscheidung 5).
 */
create function private.anmeldung_person_pruefen(p_person uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.personen p where p.id = p_person) then
    raise exception 'Dieses Mitglied gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if private.mitgliedschaft_am(p_person) is null
     or exists (select 1 from public.personen p where p.id = p_person and (p.gesperrt_am is not null or p.geloescht_am is not null)) then
    raise exception 'Kein aktives Mitglied.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/**
 * DIE EINE STELLE für Benachrichtigungen an eine Person zu einer
 * Veranstaltung (Spezifikation 6). Empfänger sind die Person und ihr
 * Vertreter, betrifft ist die Person; wer selbst handelt, bekommt nichts.
 */
create function private.veranstaltung_melden(
  p_veranstaltung uuid, p_person uuid, p_art text, p_titel text, p_text text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich        uuid := private.handelnde_person();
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
    v_id := private.benachrichtigen(v_empfaenger, p_person, p_art, p_titel, p_text);
    update public.benachrichtigungen set veranstaltung_id = p_veranstaltung where id = v_id;
  end loop;
end;
$$;

/**
 * Rundnachricht zu einer Veranstaltung (Spezifikation 6): jede Person mit
 * ist_mitglied, dazu ihr Vertreter, je Empfänger genau eine Nachricht. Ein
 * Elternteil mit drei Kindern bekommt eine, nicht vier. Betrifft ist der
 * Empfänger selbst, wenn er Mitglied ist, sonst sein einziges Kind unter den
 * Empfängern; bei mehreren Kindern bleibt es leer.
 *
 * p_ohne_anmeldung: nur Personen ohne Anmeldung (Erinnerung). p_nicht_seit:
 * wer seitdem veranstaltung_neu zu dieser Veranstaltung bekommen hat, bekommt
 * nichts. Wer selbst handelt, bekommt nichts. Liefert die Zahl der Nachrichten.
 */
create function private.veranstaltung_rundnachricht(
  p_veranstaltung  uuid,
  p_art            text,
  p_titel          text,
  p_text           text,
  p_ohne_anmeldung boolean,
  p_nicht_seit     timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich    uuid := private.handelnde_person();
  v_e      record;
  v_id     uuid;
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
      select m.id as empfaenger, m.id as betrifft from mitglieder m
      union
      select private.vertreter_von(m.id), m.id from mitglieder m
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
    v_id := private.benachrichtigen(v_e.empfaenger, v_e.betrifft, p_art, p_titel, p_text);
    update public.benachrichtigungen set veranstaltung_id = p_veranstaltung where id = v_id;
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

/**
 * Ein Eintrag im Verwaltungsprotokoll zu einer Anmeldung (Spezifikation
 * 4.4): wenn die Verwaltung für eine andere Person anmeldet, ändert,
 * abmeldet oder Stunden bestätigt. Was jemand für sich selbst oder ein
 * Elternteil für sein Kind tut, und das Nachrücken nicht; anmeldungen hat
 * deshalb keinen Protokoll-Trigger.
 *
 * p_auch_selbst (Entscheidung von Lucas zu PR 226): Eigene Stunden, also
 * bestätigen, berichtigen, zurücknehmen oder sich selbst nachtragen, stehen
 * auch dann im Protokoll, wenn die handelnde Person die betroffene ist. Für
 * das eigene Kind bleibt es ohne Eintrag.
 */
create function private.anmeldung_protokollieren(p_anmeldung uuid, p_ereignis text, p_auch_selbst boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
  v_a   public.anmeldungen;
begin
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if not found or v_ich is null then
    return;
  end if;
  if v_a.person_id = v_ich then
    if not p_auch_selbst then
      return;
    end if;
  elsif private.darf_handeln_fuer(v_a.person_id) then
    return;
  end if;
  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  select 'anmeldungen', v_a.id, v_a.person_id, 'ereignis', p_ereignis, '{}'::jsonb,
         jsonb_build_object('veranstaltung_id', v.id, 'titel', v.titel, 'beginn', v.beginn,
                            'stand', v_a.stand, 'begleitpersonen', v_a.begleitpersonen,
                            'stunden', v_a.stunden),
         v_ich, private.anmeldung()
  from public.veranstaltungen v where v.id = v_a.veranstaltung_id;
end;
$$;

/**
 * ERWEITERUNGSSTELLE. Gleicht die Gebühr einer Anmeldung nach dem
 * Anmeldeschluss ab (Spezifikation 5.3). Hier ohne Wirkung;
 * 20270101002200_veranstaltungsgebuehr.sql ersetzt den Körper.
 */
create function private.anmeldung_gebuehr_abgleichen(p_anmeldung uuid)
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
 * ERWEITERUNGSSTELLE. Ist der Schluss erreicht, der Lauf aber noch nicht da,
 * erzeugt sie die Gebühren der Veranstaltung sofort. Sonst entginge einer
 * Abmeldung zwischen Schluss und Lauf die Gebühr (Entscheidung 2). Der
 * Aufrufer hält die Zeile gesperrt. Hier ohne Wirkung;
 * 20270101002200_veranstaltungsgebuehr.sql ersetzt den Körper.
 */
create function private.veranstaltung_gebuehren_nachholen(p_veranstaltung uuid)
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
 * ERWEITERUNGSSTELLE. Die Gebühren bei einer Absage (Spezifikation 5.4).
 * Hier ohne Wirkung; 20270101002200_veranstaltungsgebuehr.sql ersetzt den
 * Körper.
 */
create function private.veranstaltung_gebuehren_absagen(p_veranstaltung uuid)
returns table (storniert integer, verbleibend integer)
language plpgsql
security definer
set search_path = ''
as $$
begin
  return query select 0, 0;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Warteliste
-- ---------------------------------------------------------------------------

/**
 * DIE EINE STELLE für das Nachrücken. Nur vor dem Schluss, in der
 * Reihenfolge wartend_seit, ganze Gruppen; eine kleinere Gruppe überholt eine
 * größere, die nicht mehr passt. Nur wer Mitglied ist (laufende
 * Mitgliedschaft, Onboarding abgeschlossen, nicht gesperrt), rückt nach. Der
 * Aufrufer hält die Zeile der Veranstaltung gesperrt. Liefert die Zahl der
 * Nachgerückten.
 */
create function private.veranstaltung_nachruecken(p_veranstaltung uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v      public.veranstaltungen;
  v_w      record;
  v_belegt integer;
  v_anzahl integer := 0;
begin
  select * into v_v from public.veranstaltungen where id = p_veranstaltung;
  if not found or v_v.stand <> 'veroeffentlicht' or not v_v.mit_anmeldung
     or now() >= private.veranstaltung_schluss(v_v) then
    return 0;
  end if;

  v_belegt := private.veranstaltung_belegt(p_veranstaltung);

  for v_w in
    select a.id, a.person_id, 1 + a.begleitpersonen as personen
    from public.anmeldungen a
    where a.veranstaltung_id = p_veranstaltung and a.stand = 'wartend'
    order by a.wartend_seit, a.angemeldet_am, a.id
  loop
    continue when not private.ist_mitglied(v_w.person_id);
    if v_v.plaetze is null or v_belegt + v_w.personen <= v_v.plaetze then
      update public.anmeldungen set stand = 'angemeldet', wartend_seit = null where id = v_w.id;
      perform private.anmeldung_nachgerueckt_melden(v_w.id);
      v_belegt := v_belegt + v_w.personen;
      v_anzahl := v_anzahl + 1;
    end if;
  end loop;

  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Nachrichten
-- ---------------------------------------------------------------------------

/**
 * Nachgerückt: an die Person und ihren Vertreter. Nur aus
 * private.veranstaltung_nachruecken, also beim echten Nachrücken; meldet die
 * Verwaltung eine wartende Person an oder trägt sie nach, gibt es keine
 * Nachricht (Entscheidung von Lucas zu PR 226). Nachrücken gibt es nur vor
 * dem Schluss, eine Forderung also noch nicht; der Text nennt den Betrag,
 * der mit dem Schluss entsteht.
 */
create function private.anmeldung_nachgerueckt_melden(p_anmeldung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a      public.anmeldungen;
  v_v      public.veranstaltungen;
  v_betrag integer;
begin
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  select * into v_v from public.veranstaltungen where id = v_a.veranstaltung_id;
  v_betrag := coalesce(v_v.gebuehr_cent, 0) * (1 + v_a.begleitpersonen);
  perform private.veranstaltung_melden(v_v.id, v_a.person_id, 'veranstaltung_nachgerueckt', 'Du bist nachgerückt',
    format('Für %s %s ist ein Platz frei geworden - du bist jetzt angemeldet.',
           v_v.titel, private.veranstaltung_wann(v_v.beginn, v_v.ende, v_v.ort))
    || case when v_betrag > 0
         then format(' Die Gebühr von %s kommt mit dem Anmeldeschluss in dein Konto.', private.euro(v_betrag))
         else '' end);
end;
$$;

/**
 * Abgesagt: an Angemeldete und Wartende. Der Trigger läuft, bevor die Absage
 * die Gebühren storniert; so lässt sich je Anmeldung sagen, ob die Gebühr
 * entfällt oder der Verein sich wegen der Erstattung meldet.
 *
 * Geändert: nur wenn sich Beginn, Ende oder Ort wirklich ändern und die
 * Veranstaltung noch bevorsteht.
 */
create function private.veranstaltung_aenderung_melden()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a record;
begin
  if old.stand = 'veroeffentlicht' and new.stand = 'abgesagt' then
    for v_a in
      select a.person_id,
             (select private.forderung_stand(f.id)
                from public.forderungen f
               where f.anmeldung_id = a.id and f.art = 'veranstaltung' and f.storniert_am is null
               order by f.angelegt_am desc limit 1) as gebuehr,
             (select f.id
                from public.forderungen f
               where f.anmeldung_id = a.id and f.art = 'veranstaltung' and f.storniert_am is null
               order by f.angelegt_am desc limit 1) as forderung
      from public.anmeldungen a
      where a.veranstaltung_id = new.id and a.stand in ('angemeldet', 'wartend')
      order by a.person_id
    loop
      perform private.veranstaltung_melden(new.id, v_a.person_id, 'veranstaltung_abgesagt', 'Abgesagt: ' || new.titel,
        format('%s %s fällt aus.', new.titel, private.veranstaltung_wann(new.beginn, new.ende, new.ort))
        || case
             when v_a.gebuehr is null or v_a.gebuehr = 'erlassen' then ''
             when v_a.gebuehr in ('bezahlt', 'im_einzug')
                  or (v_a.gebuehr = 'angekuendigt' and private.forderung_einzugsstand(v_a.forderung) <> 'entwurf')
               then ' Die Gebühr ist schon im Einzug - der Verein meldet sich wegen der Erstattung.'
             else ' Die Gebühr entfällt.'
           end);
    end loop;

  elsif old.stand = 'veroeffentlicht' and new.stand = 'veroeffentlicht'
        and (old.beginn, old.ende, old.ort) is distinct from (new.beginn, new.ende, new.ort)
        and coalesce(new.ende, new.beginn) > now() then
    perform private.veranstaltung_melden(new.id, a.person_id, 'veranstaltung_geaendert', 'Geändert: ' || new.titel,
      format('%s findet jetzt %s statt (bisher %s).', new.titel,
             private.veranstaltung_wann(new.beginn, new.ende, new.ort),
             private.veranstaltung_wann(old.beginn, old.ende, old.ort)))
    from public.anmeldungen a
    where a.veranstaltung_id = new.id and a.stand in ('angemeldet', 'wartend');
  end if;
  return null;
end;
$$;

create trigger veranstaltungen_aenderung_melden
  after update of stand, beginn, ende, ort on public.veranstaltungen
  for each row execute function private.veranstaltung_aenderung_melden();

/**
 * Rückt der Schluss nach hinten, gilt die alte Erinnerung nicht mehr: Der
 * nächste Lauf erinnert vor dem neuen Schluss. Bisher
 * event_erinnerung_bei_neuem_schluss.
 */
create function private.veranstaltung_erinnerung_zuruecksetzen()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.erinnert_am is not null
     and old.erinnert_am is not distinct from new.erinnert_am
     and private.veranstaltung_schluss(new) > private.veranstaltung_schluss(old) then
    new.erinnert_am := null;
  end if;
  return new;
end;
$$;

create trigger veranstaltungen_erinnerung_zuruecksetzen
  before update of anmeldeschluss, beginn on public.veranstaltungen
  for each row execute function private.veranstaltung_erinnerung_zuruecksetzen();

/**
 * Der stündliche Lauf (pg_cron zur Minute 7): zwei Tage vor dem Schluss an
 * Mitglieder ohne Anmeldung, dazu ihre Vertreter, je Empfänger eine
 * Nachricht. Wer in den letzten 24 Stunden veranstaltung_neu bekommen hat,
 * bekommt keine. Einmal je Veranstaltung (erinnert_am). p_jetzt für die
 * Tests. Bisher event_erinnerungen.
 */
create function private.veranstaltungen_erinnern(p_jetzt timestamptz default now())
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v       public.veranstaltungen;
  v_schluss timestamptz;
  v_anzahl  integer := 0;
begin
  -- Zwei Läufe zugleich erinnern nicht doppelt.
  perform pg_advisory_xact_lock(hashtext('veranstaltungen_erinnern'));

  for v_v in
    select * from public.veranstaltungen v
    where v.stand = 'veroeffentlicht' and v.mit_anmeldung and v.erinnert_am is null
      and private.veranstaltung_schluss(v) > p_jetzt
      and private.veranstaltung_schluss(v) <= p_jetzt + interval '2 days'
    order by v.beginn
    for update
  loop
    v_schluss := private.veranstaltung_schluss(v_v);
    v_anzahl := v_anzahl + private.veranstaltung_rundnachricht(
      v_v.id, 'veranstaltung_erinnerung', 'Anmeldeschluss naht: ' || v_v.titel,
      format('%s %s. Anmeldung noch bis %s Uhr.', v_v.titel,
             private.veranstaltung_wann(v_v.beginn, v_v.ende, v_v.ort),
             to_char(v_schluss at time zone 'Europe/Berlin', 'DD.MM.YYYY, HH24:MI'))
      || case when v_v.plaetze is not null and private.veranstaltung_belegt(v_v.id) >= v_v.plaetze
              then ' Gerade ausgebucht - du kämst auf die Warteliste.' else '' end,
      true, p_jetzt - interval '1 day');
    update public.veranstaltungen set erinnert_am = p_jetzt where id = v_v.id;
  end loop;

  return v_anzahl;
end;
$$;

select cron.schedule('veranstaltungen-erinnern', '7 * * * *', 'select private.veranstaltungen_erinnern()');

-- ---------------------------------------------------------------------------
-- 4.1 Mitglieder
-- ---------------------------------------------------------------------------

/**
 * Alle Veranstaltungen außer Entwürfen, nach Beginn, mit Zahlen und dem
 * eigenen Stand der betroffenen Person. meine_gebuehr_cent: was die Anmeldung
 * kostet (die Forderung) oder vor dem Schluss kosten wird.
 * Bisher events_fuer_mitglied.
 */
create function public.veranstaltungen_fuer_mich()
returns table (
  id                      uuid,
  art                     public.veranstaltungsart,
  titel                   text,
  beschreibung            text,
  ort                     text,
  beginn                  timestamptz,
  ende                    timestamptz,
  stand                   public.veranstaltungsstand,
  mit_anmeldung           boolean,
  anmeldeschluss          timestamptz,
  plaetze                 integer,
  begleitpersonen_erlaubt boolean,
  gebuehr_cent            integer,
  stunden                 numeric,
  personen                integer,
  warteliste              integer,
  mein_stand              public.anmeldestand,
  meine_begleitpersonen   integer,
  meine_bemerkung         text,
  meine_stunden           numeric,
  meine_gebuehr_cent      integer,
  meine_forderung_id      uuid,
  meine_forderung_stand   text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich uuid;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();
  return query
    select v.id, v.art, v.titel, v.beschreibung, v.ort, v.beginn, v.ende, v.stand,
           v.mit_anmeldung, v.anmeldeschluss, v.plaetze, v.begleitpersonen_erlaubt,
           v.gebuehr_cent, v.stunden,
           private.veranstaltung_belegt(v.id),
           (select count(*)::integer from public.anmeldungen w
             where w.veranstaltung_id = v.id and w.stand = 'wartend'),
           a.stand, a.begleitpersonen, a.bemerkung, a.stunden,
           coalesce(f.betrag_cent,
                    case when a.stand = 'angemeldet' and v.gebuehren_am is null and v.stand = 'veroeffentlicht'
                         then nullif(coalesce(v.gebuehr_cent, 0) * (1 + a.begleitpersonen), 0) end),
           f.id,
           case when f.id is not null then private.forderung_stand(f.id) end
    from public.veranstaltungen v
    left join public.anmeldungen a on a.veranstaltung_id = v.id and a.person_id = v_ich
    left join lateral (
      select x.id, x.betrag_cent from public.forderungen x
       where x.anmeldung_id = a.id and x.art = 'veranstaltung' and x.storniert_am is null
       order by x.angelegt_am desc, x.id desc limit 1) f on true
    where v.stand <> 'entwurf'
    order by v.beginn, v.id;
end;
$$;

/**
 * Der eigene Platz auf der Warteliste, sonst null. Neu: Gezählt werden nur
 * Wartende, die nachrücken können (Mitglieder). Bisher
 * event_mein_wartelistenplatz.
 */
create function public.mein_wartelistenplatz(p_veranstaltung uuid)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich   uuid;
  v_mein  public.anmeldungen;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();
  select * into v_mein from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = v_ich and a.stand = 'wartend';
  if not found then
    return null;
  end if;
  return (
    select count(*)::integer from public.anmeldungen w
     where w.veranstaltung_id = p_veranstaltung and w.stand = 'wartend'
       and (w.id = v_mein.id or private.ist_mitglied(w.person_id))
       and (w.wartend_seit, w.angemeldet_am, w.id) <= (v_mein.wartend_seit, v_mein.angemeldet_am, v_mein.id));
end;
$$;

/**
 * Anmelden für die betroffene Person. Passt die ganze Gruppe, ist sie
 * angemeldet, sonst wartet sie. Prüfungen, Reihenfolge und Wortlaut wie
 * event_anmelden. Vor dem Schluss entsteht keine Forderung (5.2).
 */
create function public.veranstaltung_anmelden(
  p_veranstaltung   uuid,
  p_begleitpersonen integer default 0,
  p_bemerkung       text default null
)
returns public.anmeldestand
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v        public.veranstaltungen;
  v_person   uuid;
  v_id       uuid;
  v_alt      public.anmeldestand;
  v_begl     integer := coalesce(p_begleitpersonen, 0);
  v_bemerkung text := nullif(btrim(coalesce(p_bemerkung, '')), '');
  v_stand    public.anmeldestand;
begin
  perform private.pruefe_darf_veranstaltungen();
  v_person := private.betroffene_person();

  select * into v_v from public.veranstaltungen where id = p_veranstaltung for update;
  if not found or v_v.stand = 'entwurf' then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.stand = 'abgesagt' then
    raise exception 'Diese Veranstaltung ist abgesagt.' using errcode = 'invalid_parameter_value';
  end if;
  if not v_v.mit_anmeldung then
    raise exception 'Für diese Veranstaltung gibt es keine Anmeldung.' using errcode = 'invalid_parameter_value';
  end if;
  if now() >= private.veranstaltung_schluss(v_v) then
    raise exception 'Der Anmeldeschluss ist vorbei.' using errcode = 'invalid_parameter_value';
  end if;
  if v_begl < 0 or v_begl > 20 then
    raise exception 'Begleitpersonen: zwischen 0 und 20.' using errcode = 'invalid_parameter_value';
  end if;
  if v_begl > 0 and not v_v.begleitpersonen_erlaubt then
    raise exception 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_bemerkung) > 500 then
    raise exception 'Die Bemerkung ist zu lang (höchstens 500 Zeichen).' using errcode = 'invalid_parameter_value';
  end if;

  select a.id, a.stand into v_id, v_alt from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = v_person for update;
  if v_alt in ('angemeldet', 'wartend') then
    raise exception 'Du bist schon angemeldet.' using errcode = 'unique_violation';
  end if;

  -- clock_timestamp: Die Reihenfolge der Warteliste hält auch innerhalb
  -- einer Transaktion.
  v_stand := case
    when v_v.plaetze is null or private.veranstaltung_belegt(p_veranstaltung) + 1 + v_begl <= v_v.plaetze
      then 'angemeldet' else 'wartend'
  end;

  if v_id is null then
    insert into public.anmeldungen
      (veranstaltung_id, person_id, begleitpersonen, bemerkung, stand, angemeldet_am, wartend_seit, angelegt_von)
    values (p_veranstaltung, v_person, v_begl, v_bemerkung, v_stand, clock_timestamp(),
            case when v_stand = 'wartend' then clock_timestamp() end, private.handelnde_person());
  else
    update public.anmeldungen
       set stand = v_stand, begleitpersonen = v_begl, bemerkung = v_bemerkung,
           angemeldet_am = clock_timestamp(), abgemeldet_am = null,
           wartend_seit = case when v_stand = 'wartend' then clock_timestamp() end,
           angelegt_von = private.handelnde_person()
     where id = v_id;
  end if;

  return v_stand;
end;
$$;

/** Begleitpersonen und Bemerkung ändern, bis zum Schluss. Wie event_anmeldung_aendern. */
create function public.anmeldung_aendern(
  p_veranstaltung   uuid,
  p_begleitpersonen integer,
  p_bemerkung       text default null
)
returns public.anmeldestand
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v         public.veranstaltungen;
  v_a         public.anmeldungen;
  v_neu       integer := coalesce(p_begleitpersonen, 0);
  v_bemerkung text := nullif(btrim(coalesce(p_bemerkung, '')), '');
begin
  perform private.pruefe_darf_veranstaltungen();

  select * into v_v from public.veranstaltungen where id = p_veranstaltung for update;
  select * into v_a from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = private.betroffene_person();
  if v_a.id is null or v_a.stand = 'abgemeldet' or v_v.stand = 'entwurf' then
    raise exception 'Du bist nicht angemeldet.' using errcode = 'no_data_found';
  end if;
  if v_v.stand = 'abgesagt' then
    raise exception 'Diese Veranstaltung ist abgesagt.' using errcode = 'invalid_parameter_value';
  end if;
  if now() >= private.veranstaltung_schluss(v_v) then
    raise exception 'Der Anmeldeschluss ist vorbei. Änderungen bitte beim Vorstand melden.'
      using errcode = 'invalid_parameter_value';
  end if;
  if v_neu < 0 or v_neu > 20 then
    raise exception 'Begleitpersonen: zwischen 0 und 20.' using errcode = 'invalid_parameter_value';
  end if;
  if v_neu > 0 and not v_v.begleitpersonen_erlaubt then
    raise exception 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if v_a.stand = 'angemeldet' and v_v.plaetze is not null and v_neu > v_a.begleitpersonen
     and private.veranstaltung_belegt(p_veranstaltung) + (v_neu - v_a.begleitpersonen) > v_v.plaetze then
    raise exception 'Für so viele Personen sind keine Plätze mehr frei.'
      using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_bemerkung) > 500 then
    raise exception 'Die Bemerkung ist zu lang (höchstens 500 Zeichen).' using errcode = 'invalid_parameter_value';
  end if;

  update public.anmeldungen set begleitpersonen = v_neu, bemerkung = v_bemerkung where id = v_a.id;
  perform private.veranstaltung_nachruecken(p_veranstaltung);

  return (select a.stand from public.anmeldungen a where a.id = v_a.id);
end;
$$;

/**
 * Abmelden bis zum Beginn. Vor dem Schluss rückt nach, wer passt. Nach dem
 * Schluss bleibt die Gebühr (Entscheidung 2), und niemand rückt nach.
 * Bisher event_abmelden.
 */
create function public.veranstaltung_abmelden(p_veranstaltung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v public.veranstaltungen;
  v_a public.anmeldungen;
begin
  perform private.pruefe_darf_veranstaltungen();

  select * into v_v from public.veranstaltungen where id = p_veranstaltung for update;
  select * into v_a from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = private.betroffene_person();
  if v_a.id is null or v_a.stand = 'abgemeldet' or v_v.stand = 'entwurf' then
    raise exception 'Du bist nicht angemeldet.' using errcode = 'no_data_found';
  end if;
  if v_v.stand = 'abgesagt' then
    raise exception 'Diese Veranstaltung ist abgesagt.' using errcode = 'invalid_parameter_value';
  end if;
  if v_v.beginn <= now() then
    raise exception 'Die Veranstaltung hat schon begonnen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_a.bestaetigt_am is not null then
    raise exception 'Die Stunden sind schon bestätigt.' using errcode = 'invalid_parameter_value';
  end if;

  -- Nach dem Schluss bleibt die Gebühr, auch wenn der Lauf noch aussteht.
  perform private.veranstaltung_gebuehren_nachholen(p_veranstaltung);

  update public.anmeldungen
     set stand = 'abgemeldet', abgemeldet_am = now(), wartend_seit = null
   where id = v_a.id;

  if v_a.stand = 'angemeldet' then
    perform private.veranstaltung_nachruecken(p_veranstaltung);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.2 Verwaltung (volle Rechte)
-- ---------------------------------------------------------------------------

/**
 * Anlegen (p_id leer) oder ändern. Prüfungen und Wortlaut wie
 * event_speichern, anders (4.2): Weniger Plätze nur, wenn die Zahl sinkt;
 * die Art steht mit der ersten Anmeldung fest; ist der Schluss erreicht,
 * steht die Gebühr fest, bei einer Veranstaltung mit Gebühr auch der
 * Anmeldeschluss; ein Arbeitseinsatz hat weder
 * Gebühr noch Begleitpersonen.
 */
create function public.veranstaltung_speichern(
  p_id                      uuid,
  p_art                     public.veranstaltungsart,
  p_titel                   text,
  p_beschreibung            text,
  p_ort                     text,
  p_beginn                  timestamptz,
  p_ende                    timestamptz,
  p_mit_anmeldung           boolean,
  p_anmeldeschluss          timestamptz,
  p_plaetze                 integer,
  p_begleitpersonen_erlaubt boolean,
  p_gebuehr_cent            integer,
  p_stunden                 numeric,
  p_veroeffentlichen        boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alt          public.veranstaltungen;
  v_id           uuid;
  v_anmeldung    boolean := coalesce(p_mit_anmeldung, false);
  v_gebuehr      integer := nullif(p_gebuehr_cent, 0);
  v_begl         boolean := coalesce(p_mit_anmeldung, false) and coalesce(p_begleitpersonen_erlaubt, false);
  v_titel        text := btrim(coalesce(p_titel, ''));
  v_beschreibung text := nullif(btrim(coalesce(p_beschreibung, '')), '');
  v_ort          text := nullif(btrim(coalesce(p_ort, '')), '');
  v_schluss      timestamptz;
  v_plaetze      integer;
  v_belegt       integer;
begin
  perform private.pruefe_volle_rechte();

  if p_art is null then
    raise exception 'Bitte eine Art wählen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_titel = '' then
    raise exception 'Der Titel ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_titel) > 200 or char_length(v_beschreibung) > 4000 or char_length(v_ort) > 200 then
    raise exception 'Titel, Beschreibung oder Ort sind zu lang.' using errcode = 'invalid_parameter_value';
  end if;
  if p_beginn is null then
    raise exception 'Der Beginn ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if p_ende is not null and p_ende < p_beginn then
    raise exception 'Das Ende liegt vor dem Beginn.' using errcode = 'invalid_parameter_value';
  end if;
  if v_anmeldung and p_anmeldeschluss is not null and p_anmeldeschluss > p_beginn then
    raise exception 'Der Anmeldeschluss liegt nach dem Beginn.' using errcode = 'invalid_parameter_value';
  end if;
  if v_anmeldung and p_plaetze is not null and p_plaetze < 1 then
    raise exception 'Mindestens ein Platz.' using errcode = 'invalid_parameter_value';
  end if;
  if v_gebuehr is not null and (v_gebuehr < 0 or v_gebuehr > 100000) then
    raise exception 'Die Gebühr muss zwischen 0,00 und 1000,00 Euro liegen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not v_anmeldung and v_gebuehr is not null then
    raise exception 'Eine Gebühr gibt es nur mit Anmeldung.' using errcode = 'invalid_parameter_value';
  end if;
  if p_art = 'arbeitseinsatz' and (v_gebuehr is not null or v_begl) then
    raise exception 'Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_stunden is not null and p_art <> 'arbeitseinsatz' then
    raise exception 'Stunden gibt es nur beim Arbeitseinsatz.' using errcode = 'invalid_parameter_value';
  end if;
  if p_stunden is not null and (p_stunden <= 0 or p_stunden > 24) then
    raise exception 'Die Stundenzahl muss zwischen 0,25 und 24 liegen.'
      using errcode = 'invalid_parameter_value';
  end if;

  v_schluss := case when v_anmeldung then p_anmeldeschluss end;
  v_plaetze := case when v_anmeldung then p_plaetze end;

  if p_id is null then
    insert into public.veranstaltungen (
      art, titel, beschreibung, ort, beginn, ende, mit_anmeldung, anmeldeschluss, plaetze,
      begleitpersonen_erlaubt, gebuehr_cent, stunden, stand, veroeffentlicht_am, angelegt_von
    ) values (
      p_art, v_titel, v_beschreibung, v_ort, p_beginn, p_ende, v_anmeldung, v_schluss, v_plaetze,
      v_begl, v_gebuehr, p_stunden,
      case when coalesce(p_veroeffentlichen, false) then 'veroeffentlicht' else 'entwurf' end::public.veranstaltungsstand,
      case when coalesce(p_veroeffentlichen, false) then now() end,
      private.handelnde_person()
    )
    returning id into v_id;
    return v_id;
  end if;

  select * into v_alt from public.veranstaltungen where id = p_id for update;
  if not found then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_alt.stand = 'abgesagt' then
    raise exception 'Eine abgesagte Veranstaltung lässt sich nicht mehr bearbeiten.'
      using errcode = 'invalid_parameter_value';
  end if;

  if p_art <> v_alt.art and exists (select 1 from public.anmeldungen a where a.veranstaltung_id = p_id) then
    raise exception 'Es gibt schon Anmeldungen. Die Art lässt sich nicht mehr ändern.'
      using errcode = 'invalid_parameter_value';
  end if;

  if exists (select 1 from public.anmeldungen a where a.veranstaltung_id = p_id and a.stand <> 'abgemeldet') then
    -- Nur das Abschalten ist gesperrt. Ein Arbeitseinsatz ohne Anmeldung
    -- bekommt Anmeldungen über arbeitseinsatz_nachtragen und bleibt so.
    if not v_anmeldung and v_alt.mit_anmeldung then
      raise exception 'Es gibt schon Anmeldungen. Die Anmeldung lässt sich nicht mehr abschalten.'
        using errcode = 'invalid_parameter_value';
    end if;
    if not v_begl and exists (
      select 1 from public.anmeldungen a
       where a.veranstaltung_id = p_id and a.stand <> 'abgemeldet' and a.begleitpersonen > 0) then
      raise exception 'Es sind schon Begleitpersonen angemeldet. Begleitpersonen lassen sich nicht mehr verbieten.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  -- Neu: nur, wenn die Zahl der Plätze sinkt. Eine Überbuchung durch die
  -- Verwaltung sperrt sonst jedes weitere Speichern.
  v_belegt := private.veranstaltung_belegt(p_id);
  if v_plaetze is not null and (v_alt.plaetze is null or v_plaetze < v_alt.plaetze) and v_plaetze < v_belegt then
    raise exception 'Es sind schon % Personen angemeldet. Weniger Plätze gehen nicht.', v_belegt
      using errcode = 'invalid_parameter_value';
  end if;

  -- Ist der alte Schluss erreicht, steht die Gebühr fest, auch wenn der Lauf
  -- noch aussteht und auch bei einer bisher kostenlosen Veranstaltung. Der
  -- Schluss steht nur bei einer Veranstaltung mit Gebühr fest; ohne eigenen
  -- Schluss ist es der Beginn (Entscheidungen von Lucas zu PR 226).
  if v_alt.stand = 'veroeffentlicht' and now() >= private.veranstaltung_schluss(v_alt) then
    if coalesce(v_alt.gebuehr_cent, 0) > 0
       and (v_gebuehr is distinct from v_alt.gebuehr_cent
            or coalesce(v_schluss, p_beginn) is distinct from private.veranstaltung_schluss(v_alt)) then
      raise exception 'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.'
        using errcode = 'invalid_parameter_value';
    end if;
    if v_gebuehr is distinct from v_alt.gebuehr_cent then
      raise exception 'Der Anmeldeschluss ist vorbei. Die Gebühr steht fest.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  update public.veranstaltungen set
    art                     = p_art,
    titel                   = v_titel,
    beschreibung            = v_beschreibung,
    ort                     = v_ort,
    beginn                  = p_beginn,
    ende                    = p_ende,
    mit_anmeldung           = v_anmeldung,
    anmeldeschluss          = v_schluss,
    plaetze                 = v_plaetze,
    begleitpersonen_erlaubt = v_begl,
    gebuehr_cent            = v_gebuehr,
    stunden                 = p_stunden,
    stand = case when coalesce(p_veroeffentlichen, false) and stand = 'entwurf'
                 then 'veroeffentlicht'::public.veranstaltungsstand else stand end,
    veroeffentlicht_am = case when coalesce(p_veroeffentlichen, false) and stand = 'entwurf'
                              then now() else veroeffentlicht_am end
  where id = p_id;

  perform private.veranstaltung_nachruecken(p_id);
  return p_id;
end;
$$;

/** Einen Entwurf veröffentlichen. Bisher event_veroeffentlichen. */
create function public.veranstaltung_veroeffentlichen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  update public.veranstaltungen set stand = 'veroeffentlicht', veroeffentlicht_am = now()
   where id = p_id and stand = 'entwurf';
  if not found then
    raise exception 'Nur ein Entwurf lässt sich veröffentlichen.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/**
 * Absagen. Die Anmeldungen bleiben, wie sie sind; die Angemeldeten und
 * Wartenden erfahren es (Trigger). Die Gebühren nach 5.4
 * (private.veranstaltung_gebuehren_absagen). Liefert, wie viele Forderungen
 * storniert wurden und wie viele stehen bleiben. Bisher event_absagen.
 */
create function public.veranstaltung_absagen(p_id uuid)
returns table (storniert integer, verbleibend integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stand public.veranstaltungsstand;
begin
  perform private.pruefe_volle_rechte();

  select v.stand into v_stand from public.veranstaltungen v where v.id = p_id for update;
  if not found then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_stand = 'abgesagt' then
    raise exception 'Diese Veranstaltung ist schon abgesagt.' using errcode = 'invalid_parameter_value';
  end if;

  update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = p_id;

  return query select * from private.veranstaltung_gebuehren_absagen(p_id);
end;
$$;

/** Nur ein Entwurf ohne Anmeldungen. Bisher event_loeschen. */
create function public.veranstaltung_loeschen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform 1 from public.veranstaltungen where id = p_id for update;
  if not exists (select 1 from public.veranstaltungen where id = p_id and stand = 'entwurf')
     or exists (select 1 from public.anmeldungen where veranstaltung_id = p_id) then
    raise exception 'Nur ein Entwurf ohne Anmeldungen lässt sich löschen.'
      using errcode = 'invalid_parameter_value';
  end if;
  delete from public.veranstaltungen where id = p_id;
end;
$$;

/**
 * „Neu im Verein“ an alle Mitglieder und ihre Vertreter, je Empfänger eine
 * Nachricht, einmal je Veranstaltung. Nichts bei Entwurf, Absage, Vergangenem
 * oder schon Angekündigtem. Bisher event_mitglieder_benachrichtigen.
 */
create function public.veranstaltung_ankuendigen(p_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v      public.veranstaltungen;
  v_text   text;
  v_anzahl integer;
begin
  perform private.pruefe_volle_rechte();

  select * into v_v from public.veranstaltungen where id = p_id for update;
  if not found then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.stand <> 'veroeffentlicht' or v_v.angekuendigt_am is not null
     or coalesce(v_v.ende, v_v.beginn) < now() then
    return 0;
  end if;

  v_text := case v_v.art when 'arbeitseinsatz' then 'Arbeitseinsatz' when 'fest' then 'Fest' else 'Termin' end
         || ' ' || private.veranstaltung_wann(v_v.beginn, v_v.ende, v_v.ort) || '.'
         || case when v_v.mit_anmeldung and now() < private.veranstaltung_schluss(v_v)
                 then ' Anmeldung bis '
                      || to_char(private.veranstaltung_schluss(v_v) at time zone 'Europe/Berlin', 'DD.MM.YYYY') || '.'
                 else '' end;

  v_anzahl := private.veranstaltung_rundnachricht(p_id, 'veranstaltung_neu', 'Neu im Verein: ' || v_v.titel, v_text, false);

  update public.veranstaltungen set angekuendigt_am = now() where id = p_id;
  return v_anzahl;
end;
$$;

/**
 * Alle Veranstaltungen mit Stammdaten und Kennzahlen. Offen heißt Stand
 * offen, ruecklaeufer oder zur_klaerung nach Teil 4. Bisher event_verwaltung.
 */
create function public.veranstaltungen_uebersicht()
returns table (
  id                      uuid,
  art                     public.veranstaltungsart,
  titel                   text,
  beschreibung            text,
  ort                     text,
  beginn                  timestamptz,
  ende                    timestamptz,
  stand                   public.veranstaltungsstand,
  mit_anmeldung           boolean,
  anmeldeschluss          timestamptz,
  plaetze                 integer,
  begleitpersonen_erlaubt boolean,
  gebuehr_cent            integer,
  stunden                 numeric,
  gebuehren_am            timestamptz,
  veroeffentlicht_am      timestamptz,
  abgesagt_am             timestamptz,
  angekuendigt_am         timestamptz,
  erinnert_am             timestamptz,
  angelegt_am             timestamptz,
  anmeldungen             integer,
  personen                integer,
  begleitpersonen         integer,
  warteliste              integer,
  abgemeldet              integer,
  forderungen             integer,
  forderungen_cent        integer,
  offen                   integer,
  offen_cent              integer,
  bestaetigt              integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    select v.id, v.art, v.titel, v.beschreibung, v.ort, v.beginn, v.ende, v.stand,
           v.mit_anmeldung, v.anmeldeschluss, v.plaetze, v.begleitpersonen_erlaubt,
           v.gebuehr_cent, v.stunden, v.gebuehren_am, v.veroeffentlicht_am, v.abgesagt_am,
           v.angekuendigt_am, v.erinnert_am, v.angelegt_am,
           coalesce(a.anmeldungen, 0), coalesce(a.personen, 0), coalesce(a.begleitpersonen, 0),
           coalesce(a.warteliste, 0), coalesce(a.abgemeldet, 0),
           coalesce(f.anzahl, 0), coalesce(f.cent, 0), coalesce(f.offen, 0), coalesce(f.offen_cent, 0),
           coalesce(a.bestaetigt, 0)
    from public.veranstaltungen v
    left join lateral (
      select count(*) filter (where x.stand = 'angemeldet')::integer as anmeldungen,
             coalesce(sum(1 + x.begleitpersonen) filter (where x.stand = 'angemeldet'), 0)::integer as personen,
             coalesce(sum(x.begleitpersonen) filter (where x.stand = 'angemeldet'), 0)::integer as begleitpersonen,
             count(*) filter (where x.stand = 'wartend')::integer as warteliste,
             count(*) filter (where x.stand = 'abgemeldet')::integer as abgemeldet,
             count(*) filter (where x.bestaetigt_am is not null)::integer as bestaetigt
      from public.anmeldungen x where x.veranstaltung_id = v.id) a on true
    left join lateral (
      select count(*)::integer as anzahl,
             coalesce(sum(y.betrag_cent), 0)::integer as cent,
             count(*) filter (where y.stand in ('offen', 'ruecklaeufer', 'zur_klaerung'))::integer as offen,
             coalesce(sum(y.betrag_cent) filter (where y.stand in ('offen', 'ruecklaeufer', 'zur_klaerung')), 0)::integer as offen_cent
      from (select fo.betrag_cent, private.forderung_stand(fo.id) as stand
              from public.forderungen fo
              join public.anmeldungen an on an.id = fo.anmeldung_id
             where an.veranstaltung_id = v.id and fo.art = 'veranstaltung' and fo.storniert_am is null) y) f on true
    order by v.beginn, v.id;
end;
$$;

/**
 * Die Anmeldungen einer Veranstaltung mit Namen, Stunden und Forderung.
 * Volle Rechte bei jeder Veranstaltung, die Platzverwaltung bei einem
 * Arbeitseinsatz. Bisher event_teilnehmer.
 */
create function public.veranstaltung_teilnehmer(p_veranstaltung uuid)
returns table (
  anmeldung_id    uuid,
  person_id       uuid,
  name            text,
  begleitpersonen integer,
  bemerkung       text,
  stand           public.anmeldestand,
  angemeldet_am   timestamptz,
  wartend_seit    timestamptz,
  abgemeldet_am   timestamptz,
  stunden         numeric,
  bestaetigt_am   timestamptz,
  forderung_id    uuid,
  forderung_cent  integer,
  forderung_stand text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_art public.veranstaltungsart;
begin
  select v.art into v_art from public.veranstaltungen v where v.id = p_veranstaltung;
  if v_art = 'arbeitseinsatz' then
    perform private.pruefe_platzverwaltung();
  else
    perform private.pruefe_volle_rechte();
  end if;
  if v_art is null then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return query
    select a.id, a.person_id,
           btrim(coalesce(p.nachname, '') || ', ' || coalesce(p.vorname, ''), ', '),
           a.begleitpersonen, a.bemerkung, a.stand, a.angemeldet_am, a.wartend_seit, a.abgemeldet_am,
           a.stunden, a.bestaetigt_am,
           f.id, f.betrag_cent, case when f.id is not null then private.forderung_stand(f.id) end
    from public.anmeldungen a
    join public.personen p on p.id = a.person_id
    left join lateral (
      select x.id, x.betrag_cent from public.forderungen x
       where x.anmeldung_id = a.id and x.art = 'veranstaltung' and x.storniert_am is null
       order by x.angelegt_am desc, x.id desc limit 1) f on true
    where a.veranstaltung_id = p_veranstaltung
    order by a.stand, a.wartend_seit nulls first, p.nachname, p.vorname, a.id;
end;
$$;

/**
 * Die Verwaltung meldet eine Person an, auch nach dem Schluss und über die
 * Plätze hinaus. Neu: nur mit laufender Mitgliedschaft und ohne Sperre.
 * Bisher event_admin_anmelden.
 */
create function public.anmeldung_anlegen(
  p_veranstaltung   uuid,
  p_person          uuid,
  p_begleitpersonen integer default 0,
  p_bemerkung       text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v         public.veranstaltungen;
  v_id        uuid;
  v_stand     public.anmeldestand;
  v_begl      integer := coalesce(p_begleitpersonen, 0);
  v_bemerkung text := nullif(btrim(coalesce(p_bemerkung, '')), '');
begin
  perform private.pruefe_volle_rechte();

  select * into v_v from public.veranstaltungen where id = p_veranstaltung for update;
  if not found then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.stand <> 'veroeffentlicht' then
    raise exception 'Anmelden geht nur bei einer veröffentlichten Veranstaltung.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not v_v.mit_anmeldung then
    raise exception 'Diese Veranstaltung hat keine Anmeldung.' using errcode = 'invalid_parameter_value';
  end if;
  if v_begl < 0 or v_begl > 20 then
    raise exception 'Begleitpersonen: zwischen 0 und 20.' using errcode = 'invalid_parameter_value';
  end if;
  if v_begl > 0 and not v_v.begleitpersonen_erlaubt then
    raise exception 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_bemerkung) > 500 then
    raise exception 'Die Bemerkung ist zu lang (höchstens 500 Zeichen).' using errcode = 'invalid_parameter_value';
  end if;
  perform private.anmeldung_person_pruefen(p_person);

  select a.id, a.stand into v_id, v_stand from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = p_person for update;
  if v_stand = 'angemeldet' then
    raise exception 'Dieses Mitglied ist schon angemeldet.' using errcode = 'unique_violation';
  end if;

  if v_id is null then
    insert into public.anmeldungen (veranstaltung_id, person_id, begleitpersonen, bemerkung, angelegt_von)
    values (p_veranstaltung, p_person, v_begl, v_bemerkung, private.handelnde_person())
    returning id into v_id;
  else
    update public.anmeldungen
       set stand = 'angemeldet', begleitpersonen = v_begl,
           bemerkung = coalesce(v_bemerkung, bemerkung),
           angemeldet_am = case when stand = 'abgemeldet' then now() else angemeldet_am end,
           wartend_seit = null, abgemeldet_am = null
     where id = v_id;
  end if;

  perform private.anmeldung_gebuehr_abgleichen(v_id);
  perform private.anmeldung_protokollieren(v_id, 'anmeldung_angelegt');
  return v_id;
end;
$$;

/**
 * Begleitpersonen und Bemerkung einer Anmeldung, auch nach dem Schluss. Neu:
 * sperrt erst die Veranstaltung, dann liest sie. Bisher event_admin_aendern.
 */
create function public.anmeldung_setzen(
  p_anmeldung       uuid,
  p_begleitpersonen integer,
  p_bemerkung       text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v         public.veranstaltungen;
  v_a         public.anmeldungen;
  v_begl      integer := coalesce(p_begleitpersonen, 0);
  v_bemerkung text := nullif(btrim(coalesce(p_bemerkung, '')), '');
begin
  perform private.pruefe_volle_rechte();

  select * into v_v from public.veranstaltungen
   where id = (select a.veranstaltung_id from public.anmeldungen a where a.id = p_anmeldung)
   for update;
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if v_a.id is null then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_a.stand = 'abgemeldet' then
    raise exception 'Diese Anmeldung ist abgemeldet. Bitte neu anmelden.'
      using errcode = 'invalid_parameter_value';
  end if;
  if v_begl < 0 or v_begl > 20 then
    raise exception 'Begleitpersonen: zwischen 0 und 20.' using errcode = 'invalid_parameter_value';
  end if;
  if v_begl > 0 and not v_v.begleitpersonen_erlaubt then
    raise exception 'Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_bemerkung) > 500 then
    raise exception 'Die Bemerkung ist zu lang (höchstens 500 Zeichen).' using errcode = 'invalid_parameter_value';
  end if;

  update public.anmeldungen set begleitpersonen = v_begl, bemerkung = v_bemerkung where id = p_anmeldung;

  perform private.anmeldung_gebuehr_abgleichen(p_anmeldung);
  perform private.veranstaltung_nachruecken(v_v.id);
  perform private.anmeldung_protokollieren(p_anmeldung, 'anmeldung_geaendert');
end;
$$;

/**
 * Die Verwaltung meldet jederzeit ab; nach dem Schluss entfällt die Gebühr
 * (5.3). Mit bestätigten Stunden erst nach der Rücknahme der Bestätigung.
 * Bisher event_admin_abmelden.
 */
create function public.anmeldung_abmelden(p_anmeldung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v public.veranstaltungen;
  v_a public.anmeldungen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_v from public.veranstaltungen
   where id = (select a.veranstaltung_id from public.anmeldungen a where a.id = p_anmeldung)
   for update;
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if v_a.id is null then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_a.stand = 'abgemeldet' then
    raise exception 'Diese Anmeldung ist schon abgemeldet.' using errcode = 'invalid_parameter_value';
  end if;
  if v_a.bestaetigt_am is not null then
    raise exception 'Die Stunden sind schon bestätigt. Erst die Bestätigung zurücknehmen.'
      using errcode = 'invalid_parameter_value';
  end if;

  update public.anmeldungen
     set stand = 'abgemeldet', abgemeldet_am = now(), wartend_seit = null
   where id = p_anmeldung;

  perform private.anmeldung_gebuehr_abgleichen(p_anmeldung);
  perform private.veranstaltung_nachruecken(v_v.id);
  perform private.anmeldung_protokollieren(p_anmeldung, 'anmeldung_abgemeldet');
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.8 Sichtbarkeit
-- ---------------------------------------------------------------------------

-- Mitglieder ohne angelegt_von, angekuendigt_am, erinnert_am und
-- gebuehren_am; die Verwaltung liest sie über veranstaltungen_uebersicht.
grant select (id, art, titel, beschreibung, ort, beginn, ende, stand, mit_anmeldung, anmeldeschluss,
              plaetze, begleitpersonen_erlaubt, gebuehr_cent, stunden, veroeffentlicht_am, abgesagt_am,
              angelegt_am, geaendert_am)
  on public.veranstaltungen to authenticated;
create policy veranstaltungen_lesen on public.veranstaltungen
  for select to authenticated
  using ((select private.hat_volle_rechte())
         or ((select private.darf_plaetze()) and art = 'arbeitseinsatz')
         or ((select private.ist_mitglied()) and stand <> 'entwurf'));

-- Teilnehmerlisten sehen Mitglieder nicht, nur die eigene Anmeldung.
grant select on public.anmeldungen to authenticated;
create policy anmeldungen_lesen on public.anmeldungen
  for select to authenticated
  using (person_id = (select private.betroffene_person())
         or (select private.hat_volle_rechte())
         or ((select private.darf_plaetze())
             and exists (select 1 from public.veranstaltungen v
                          where v.id = veranstaltung_id and v.art = 'arbeitseinsatz')));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------

revoke execute on function
  private.anmeldung_pruefen(),
  private.veranstaltung_schluss(public.veranstaltungen),
  private.veranstaltung_belegt(uuid),
  private.veranstaltung_wann(timestamptz, timestamptz, text),
  private.pruefe_darf_veranstaltungen(),
  private.anmeldung_person_pruefen(uuid),
  private.veranstaltung_melden(uuid, uuid, text, text, text),
  private.veranstaltung_rundnachricht(uuid, text, text, text, boolean, timestamptz),
  private.anmeldung_protokollieren(uuid, text, boolean),
  private.anmeldung_gebuehr_abgleichen(uuid),
  private.veranstaltung_gebuehren_nachholen(uuid),
  private.veranstaltung_gebuehren_absagen(uuid),
  private.veranstaltung_nachruecken(uuid),
  private.anmeldung_nachgerueckt_melden(uuid),
  private.veranstaltung_aenderung_melden(),
  private.veranstaltung_erinnerung_zuruecksetzen(),
  private.veranstaltungen_erinnern(timestamptz)
from public, anon, authenticated;

revoke execute on function
  public.veranstaltungen_fuer_mich(),
  public.mein_wartelistenplatz(uuid),
  public.veranstaltung_anmelden(uuid, integer, text),
  public.anmeldung_aendern(uuid, integer, text),
  public.veranstaltung_abmelden(uuid),
  public.veranstaltung_speichern(uuid, public.veranstaltungsart, text, text, text, timestamptz, timestamptz,
                                 boolean, timestamptz, integer, boolean, integer, numeric, boolean),
  public.veranstaltung_veroeffentlichen(uuid),
  public.veranstaltung_absagen(uuid),
  public.veranstaltung_loeschen(uuid),
  public.veranstaltung_ankuendigen(uuid),
  public.veranstaltungen_uebersicht(),
  public.veranstaltung_teilnehmer(uuid),
  public.anmeldung_anlegen(uuid, uuid, integer, text),
  public.anmeldung_setzen(uuid, integer, text),
  public.anmeldung_abmelden(uuid)
from public, anon;

grant execute on function
  public.veranstaltungen_fuer_mich(),
  public.mein_wartelistenplatz(uuid),
  public.veranstaltung_anmelden(uuid, integer, text),
  public.anmeldung_aendern(uuid, integer, text),
  public.veranstaltung_abmelden(uuid),
  public.veranstaltung_speichern(uuid, public.veranstaltungsart, text, text, text, timestamptz, timestamptz,
                                 boolean, timestamptz, integer, boolean, integer, numeric, boolean),
  public.veranstaltung_veroeffentlichen(uuid),
  public.veranstaltung_absagen(uuid),
  public.veranstaltung_loeschen(uuid),
  public.veranstaltung_ankuendigen(uuid),
  public.veranstaltungen_uebersicht(),
  public.veranstaltung_teilnehmer(uuid),
  public.anmeldung_anlegen(uuid, uuid, integer, text),
  public.anmeldung_setzen(uuid, integer, text),
  public.anmeldung_abmelden(uuid)
to authenticated;
