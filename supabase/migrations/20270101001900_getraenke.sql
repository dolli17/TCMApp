-- ===========================================================================
-- Umbau Paket 6: Getränke
--
-- Spezifikation: docs/umbau/06-getraenke.md, Abschnitte 2, 3 und 5 (ohne
-- getraenkemonate; der Getränkemonat steht in 20270101002000_getraenkemonat.sql).
--
--   Tabellen      getraenke (bisher drink_items), getraenkepreise
--                 (drink_prices), abrechnungsmonate (billing_periods, nur
--                 noch abgerechnete Monate), entnahmen (drink_purchases)
--   Einstellung   getraenke.storno_minuten (bisher drinks.void_window_minutes)
--   Hilfen        private.getraenkepreis (current_drink_price),
--                 private.monat_text, private.getraenkemonat_sperren,
--                 private.entnahme_anlegen (record_purchase; die eine
--                 Stelle für eine Entnahme), private.entnahme_pruefen
--                 (Trigger; assign_billing_period und
--                 guard_closed_billing_period), private.entnahme_protokollieren,
--                 private.getraenke_storno_minuten
--   Entnahmen     entnahme_buchen (record_drink_purchase),
--                 entnahme_buchen_fuer (record_drink_purchase_for),
--                 entnahme_stornieren (void_drink_purchase), getraenkekarte
--                 (drink_menu), meine_entnahmen (my_drink_purchases,
--                 drink_void_window_minutes), meine_getraenke_summe
--                 (my_drink_summary), entnahmen_zur_forderung (neu)
--   Verwaltung    getraenk_speichern (upsert_drink_item),
--                 getraenk_aktiv_setzen (set_drink_item_active),
--                 getraenke_sortieren (reorder_drink_items),
--                 getraenkepreis_setzen (set_drink_price),
--                 getraenkepreis_entfernen (remove_drink_price),
--                 getraenke_uebersicht (drink_item_overview),
--                 getraenkepreis_verlauf (drink_price_history)
--
-- Gehandelt wird für die betroffene Person (private.betroffene_person): Ein
-- Elternteil bucht und storniert über den Umschalter für sein Kind.
--
-- Schreiben und Abrechnen schließen sich aus: Jedes Schreiben an entnahmen
-- hält eine geteilte Sperre auf seinen Monat (pg_advisory_xact_lock_shared),
-- die Abrechnung eine ausschließliche (20270101002000_getraenkemonat.sql).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create type public.getraenkekategorie as enum ('getraenk', 'speise', 'sonstiges');
create type public.entnahmequelle as enum ('app', 'theke', 'verwaltung');

-- ---------------------------------------------------------------------------
-- 2.1 getraenke (bisher drink_items)
-- ---------------------------------------------------------------------------
create table public.getraenke (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  beschreibung text,
  kategorie    public.getraenkekategorie not null default 'getraenk',
  aktiv        boolean not null default true,
  position     integer not null default 0,
  angelegt_am  timestamptz not null default now(),
  geaendert_am timestamptz not null default now(),
  constraint getraenke_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  constraint getraenke_beschreibung_laenge check (char_length(beschreibung) <= 200)
);

comment on table public.getraenke is
  'Getränkekarte (auch Speisen). Wird nie gelöscht, nur stillgelegt. Lesen: Mitglieder, Theke, volle Rechte. Pflege über getraenk_speichern und Co.';

create unique index getraenke_name_eindeutig on public.getraenke (lower(name));

create trigger getraenke_geaendert_am
  before update on public.getraenke
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger getraenke_protokollieren
  after insert or update or delete on public.getraenke
  for each row execute function private.protokollieren('', 'angelegt_am,geaendert_am', 'name');

alter table public.getraenke enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 getraenkepreise (bisher drink_prices)
-- ---------------------------------------------------------------------------
create table public.getraenkepreise (
  getraenk_id uuid not null references public.getraenke (id) on delete restrict,
  gueltig_ab  date not null,
  preis_cent  integer not null,
  angelegt_am timestamptz not null default now(),
  primary key (getraenk_id, gueltig_ab),
  constraint getraenkepreise_preis_bereich check (preis_cent between 1 and 10000)
);

comment on table public.getraenkepreise is
  'Preise je Getränk. Ein Preis gilt ab gueltig_ab bis zum nächsten. Lesen: nur volle Rechte; Mitglieder und Theke bekommen den geltenden Preis über getraenkekarte().';

create trigger getraenkepreise_protokollieren
  after insert or update or delete on public.getraenkepreise
  for each row execute function private.protokollieren('', 'angelegt_am', 'getraenk_id,gueltig_ab,preis_cent');

alter table public.getraenkepreise enable row level security;

-- ---------------------------------------------------------------------------
-- 2.3 abrechnungsmonate (bisher billing_periods)
--
-- Eine Zeile entsteht nur durch die Abrechnung. Ohne Zeile ist ein Monat
-- offen. Kein Protokoll-Trigger: Die Abrechnung schreibt ihren Sammeleintrag
-- selbst.
-- ---------------------------------------------------------------------------
create table public.abrechnungsmonate (
  monat          date primary key,
  abgerechnet_am timestamptz not null default now(),
  entnahmen      integer not null default 0,
  forderungen    integer not null default 0,
  summe_cent     integer not null default 0,
  constraint abrechnungsmonate_monatserster check (extract(day from monat) = 1),
  constraint abrechnungsmonate_zahlen check (entnahmen >= 0 and forderungen >= 0 and summe_cent >= 0)
);

comment on table public.abrechnungsmonate is
  'Abgerechnete Getränkemonate. Eine Zeile entsteht nur durch private.getraenke_abrechnen und sperrt die Entnahmen des Monats. Lesen: volle Rechte.';

alter table public.abrechnungsmonate enable row level security;

/**
 * Ein abgerechneter Monat bleibt abgerechnet: Ändern und Löschen einer
 * Zeile, auch als Tabellenbesitzer, scheitern. Sonst ließe sich ein Monat
 * wieder öffnen und ein zweites Mal abrechnen.
 */
create function private.abrechnungsmonat_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'Ein abgerechneter Monat bleibt abgerechnet.'
    using errcode = 'check_violation';
end;
$$;

revoke execute on function private.abrechnungsmonat_schuetzen() from public, anon, authenticated;

create trigger abrechnungsmonate_schuetzen
  before update or delete on public.abrechnungsmonate
  for each row execute function private.abrechnungsmonat_schuetzen();

create trigger abrechnungsmonate_nicht_leeren
  before truncate on public.abrechnungsmonate
  for each statement execute function private.nicht_leeren();

-- ---------------------------------------------------------------------------
-- 2.4 entnahmen (bisher drink_purchases)
-- ---------------------------------------------------------------------------
create table public.entnahmen (
  id               uuid primary key default gen_random_uuid(),
  person_id        uuid not null references public.personen (id) on delete restrict,
  getraenk_id      uuid not null references public.getraenke (id) on delete restrict,
  menge            integer not null,
  -- Beim Buchen kopiert, nie nachgeschlagen: Eine Preisänderung ändert
  -- keine gebuchte Entnahme.
  einzelpreis_cent integer not null,
  summe_cent       integer generated always as (menge * einzelpreis_cent) stored,
  quelle           public.entnahmequelle not null,
  eingetragen_von  uuid references public.personen (id) on delete set null,
  monat            date not null,
  forderung_id     uuid references public.forderungen (id) on delete set null,
  storniert_am     timestamptz,
  storniert_von    uuid references public.personen (id) on delete set null,
  storno_grund     text,
  angelegt_am      timestamptz not null default now(),
  constraint entnahmen_menge_bereich check (menge between 1 and 50),
  constraint entnahmen_einzelpreis_positiv check (einzelpreis_cent > 0),
  constraint entnahmen_monatserster check (extract(day from monat) = 1),
  constraint entnahmen_storno_grund_laenge check (char_length(storno_grund) <= 200),
  -- Die Theke storniert ohne Person: storniert_von darf leer sein.
  constraint entnahmen_storno_stimmig
    check (storniert_am is not null or (storniert_von is null and storno_grund is null)),
  constraint entnahmen_storniert_ohne_forderung
    check (storniert_am is null or forderung_id is null)
);

comment on table public.entnahmen is
  'Getränke-Entnahmen. Lesen: die betroffene Person ihre eigenen, volle Rechte alle, die Theke keine. Geschrieben nur über private.entnahme_anlegen und entnahme_stornieren; ein abgerechneter Monat ist gesperrt (private.entnahme_pruefen).';
comment on column public.entnahmen.eingetragen_von is
  'Die handelnde Person; bei einem Elternteil für sein Kind der Elternteil. Leer bei der Theke.';
comment on column public.entnahmen.monat is
  'Monatserster des Berliner Tags von angelegt_am. Setzt der Trigger private.entnahme_pruefen, kein Client.';
comment on column public.entnahmen.forderung_id is
  'Die Forderung, in der die Entnahme abgerechnet wurde. Leer: noch nicht abgerechnet.';
comment on column public.entnahmen.storniert_von is
  'Wer storniert hat; leer, wenn die Theke storniert.';

create index entnahmen_person_monat_idx on public.entnahmen (person_id, monat);
create index entnahmen_offen_idx on public.entnahmen (monat) where storniert_am is null and forderung_id is null;
create index entnahmen_forderung_idx on public.entnahmen (forderung_id);
create index entnahmen_getraenk_idx on public.entnahmen (getraenk_id);
create index entnahmen_eingetragen_von_idx on public.entnahmen (eingetragen_von);
create index entnahmen_storniert_von_idx on public.entnahmen (storniert_von);

alter table public.entnahmen enable row level security;

-- Die Sperre des abgerechneten Monats gilt auch für truncate.
create trigger entnahmen_nicht_leeren
  before truncate on public.entnahmen
  for each statement execute function private.nicht_leeren();

-- ---------------------------------------------------------------------------
-- 2.5 Einstellung
-- ---------------------------------------------------------------------------
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('getraenke.storno_minuten', '15'::jsonb, 'ganzzahl', 'Storno-Fenster Getränke',
   'So lange lässt sich eine Fehlbuchung selbst zurücknehmen, in Minuten. 0 heißt: gar nicht.');

-- ---------------------------------------------------------------------------
-- 3.1 Hilfen
-- ---------------------------------------------------------------------------

/** Der geltende Preis: der jüngste mit gueltig_ab bis heute (Berliner Datum), sonst null. */
create function private.getraenkepreis(p_getraenk uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select gp.preis_cent
  from public.getraenkepreise gp
  where gp.getraenk_id = p_getraenk
    and gp.gueltig_ab <= private.heute()
  order by gp.gueltig_ab desc
  limit 1;
$$;

/** Ein Monat als Text, etwa "November 2026". */
create function private.monat_text(p_monat date)
returns text
language sql
immutable
set search_path = ''
as $$
  select (array['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August',
                'September', 'Oktober', 'November', 'Dezember'])[extract(month from p_monat)::integer]
         || ' ' || extract(year from p_monat)::integer;
$$;

/** Das Storno-Fenster in Minuten; fehlt die Einstellung, 15. */
create function private.getraenke_storno_minuten()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(private.einstellung_zahl('getraenke.storno_minuten', 15), 0);
$$;

/**
 * Sperre eines Getränkemonats. Jedes Schreiben an entnahmen nimmt sie
 * geteilt, die Abrechnung ausschließlich. So überholt weder eine Entnahme
 * noch ein Storno die Abrechnung: Wer schreibt, wartet auf eine laufende
 * Abrechnung und sieht danach ihre Zeile in abrechnungsmonate; die
 * Abrechnung wartet auf alle, die schreiben, und sieht danach ihre
 * Entnahmen. Gilt bis zum Ende der Transaktion.
 */
create function private.getraenkemonat_sperren(p_monat date, p_ausschliesslich boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schluessel integer := (extract(year from p_monat) * 100 + extract(month from p_monat))::integer;
begin
  if p_ausschliesslich then
    perform pg_advisory_xact_lock(hashtext('getraenkemonat'), v_schluessel);
  else
    perform pg_advisory_xact_lock_shared(hashtext('getraenkemonat'), v_schluessel);
  end if;
end;
$$;

/**
 * Trigger vor jedem Schreiben an entnahmen:
 *   1. monat aus angelegt_am (Berliner Tag), bei insert und update; ein
 *      Client setzt ihn nicht.
 *   2. die geteilte Sperre auf den alten und den neuen Monat, in fester
 *      Reihenfolge.
 *   3. Ist einer der beiden Monate abgerechnet, wird abgewiesen, auch das
 *      Verschieben heraus. Die Abrechnung setzt forderung_id, bevor sie die
 *      Zeile in abrechnungsmonate anlegt; eine Ausnahme für sie braucht es
 *      deshalb nicht.
 */
create function private.entnahme_pruefen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alt   date;
  v_neu   date;
  v_monat date;
begin
  if TG_OP <> 'DELETE' then
    new.monat := date_trunc('month', new.angelegt_am at time zone 'Europe/Berlin')::date;
    v_neu := new.monat;
  end if;
  if TG_OP <> 'INSERT' then
    v_alt := old.monat;
  end if;

  for v_monat in
    select distinct m from unnest(array[v_alt, v_neu]) m where m is not null order by m
  loop
    perform private.getraenkemonat_sperren(v_monat, false);
  end loop;

  select a.monat into v_monat
  from public.abrechnungsmonate a
  where a.monat in (v_alt, v_neu)
  order by a.monat
  limit 1;
  if found then
    raise exception 'Der Monat % ist abgerechnet. Entnahmen lassen sich nicht mehr ändern.',
      private.monat_text(v_monat)
      using errcode = 'check_violation';
  end if;

  if TG_OP = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger entnahmen_pruefen
  before insert or update or delete on public.entnahmen
  for each row execute function private.entnahme_pruefen();

/**
 * Die eine Stelle für eine Entnahme. Prüft in dieser Reihenfolge: Menge,
 * Getränk, aktiv, Person (laufende Mitgliedschaft, nicht gesperrt; das
 * Onboarding spielt keine Rolle), Preis. Friert den Preis von jetzt ein;
 * eingetragen_von ist die handelnde Person.
 */
create function private.entnahme_anlegen(
  p_person   uuid,
  p_getraenk uuid,
  p_menge    integer,
  p_quelle   public.entnahmequelle
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_g     public.getraenke;
  v_preis integer;
  v_id    uuid;
begin
  if p_menge is null or p_menge < 1 or p_menge > 50 then
    raise exception 'Menge muss zwischen 1 und 50 liegen.'
      using errcode = 'invalid_parameter_value';
  end if;

  select * into v_g from public.getraenke where id = p_getraenk;
  if not found then
    raise exception 'Unbekannter Artikel.' using errcode = 'no_data_found';
  end if;
  if not v_g.aktiv then
    raise exception '"%" wird nicht mehr geführt.', v_g.name
      using errcode = 'invalid_parameter_value';
  end if;

  -- Belastet werden kann jede Person mit laufender Mitgliedschaft, die nicht
  -- gesperrt ist, auch mit offenem Onboarding und ohne eigenen Zugang.
  if not exists (select 1 from public.personen p
                  where p.id = p_person and p.gesperrt_am is null and p.geloescht_am is null
                    and private.mitgliedschaft_am(p.id) is not null) then
    raise exception 'Kein aktives Mitglied.' using errcode = 'no_data_found';
  end if;

  v_preis := private.getraenkepreis(p_getraenk);
  if v_preis is null then
    raise exception 'Für "%" ist kein Preis hinterlegt.', v_g.name
      using errcode = 'no_data_found';
  end if;

  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, eingetragen_von)
  values (p_person, p_getraenk, p_menge, v_preis, p_quelle,
          case when p_quelle = 'theke' then null else private.handelnde_person() end)
  returning id into v_id;
  return v_id;
end;
$$;

/**
 * Ein Eintrag im Verwaltungsprotokoll zu einer Entnahme: Nachtrag der
 * Verwaltung oder Storno einer fremden Entnahme (3.4). Was jemand für sich
 * oder ein Elternteil für sein Kind tut und was die Theke tut, ruft das
 * nicht; entnahmen hat deshalb keinen Protokoll-Trigger.
 */
create function private.entnahme_protokollieren(p_entnahme uuid, p_ereignis text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  select 'entnahmen', e.id, e.person_id, 'ereignis', p_ereignis, '{}'::jsonb,
         jsonb_build_object('getraenk', g.name, 'getraenk_id', e.getraenk_id, 'menge', e.menge,
                            'summe_cent', e.summe_cent, 'monat', to_char(e.monat, 'YYYY-MM'),
                            'grund', e.storno_grund),
         private.handelnde_person(), private.anmeldung()
  from public.entnahmen e join public.getraenke g on g.id = e.getraenk_id
  where e.id = p_entnahme;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3.2 RPCs
-- ---------------------------------------------------------------------------

/** Selbst buchen, für die betroffene Person (Elternteil über den Umschalter für sein Kind). */
create function public.entnahme_buchen(p_getraenk uuid, p_menge integer default 1)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  if not private.darf_selbst('getraenke') then
    raise exception 'Getränke bucht für dich dein Elternteil.'
      using errcode = 'insufficient_privilege';
  end if;
  return private.entnahme_anlegen(private.betroffene_person(), p_getraenk, p_menge, 'app');
end;
$$;

/**
 * Buchen auf eine andere Person: die Theke (Quelle theke, ohne Nachweis und
 * ohne Benachrichtigung) oder volle Rechte (Quelle verwaltung, Nachtrag).
 * Der Nachtrag für eine andere Person steht im Protokoll.
 */
create function public.entnahme_buchen_fuer(p_person uuid, p_getraenk uuid, p_menge integer default 1)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quelle public.entnahmequelle;
  v_id     uuid;
begin
  if private.ist_theke() then
    v_quelle := 'theke';
  elsif private.hat_volle_rechte() then
    v_quelle := 'verwaltung';
  else
    raise exception 'Das ist der Theke, Vorstand und App Admins vorbehalten.'
      using errcode = 'insufficient_privilege';
  end if;

  v_id := private.entnahme_anlegen(p_person, p_getraenk, p_menge, v_quelle);

  if v_quelle = 'verwaltung'
     and p_person is distinct from private.handelnde_person()
     and not private.darf_handeln_fuer(p_person) then
    perform private.entnahme_protokollieren(v_id, 'entnahme_nachgetragen');
  end if;
  return v_id;
end;
$$;

/**
 * Storno (3.3). Sperrt erst den Monat geteilt, dann die Zeile, und prüft
 * danach. Die Reihenfolge der Sperren ist die der Abrechnung; so warten sie
 * aufeinander, statt sich zu verklemmen. Eine schon stornierte Entnahme
 * bleibt, wie sie ist.
 *
 *   Theke          nur Entnahmen der Theke, im Fenster
 *   volle Rechte   jede, solange der Monat offen ist; Grund Pflicht bei
 *                  einer fremden Entnahme, dann auch im Protokoll
 *   die Person     ihre eigenen (Elternteil über den Umschalter), im Fenster
 */
create function public.entnahme_stornieren(p_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich     uuid := private.handelnde_person();
  v_monat   date;
  v_e       public.entnahmen;
  v_fenster integer := private.getraenke_storno_minuten();
  v_grund   text := nullif(btrim(coalesce(p_grund, '')), '');
  v_fremd   boolean := false;
  v_theke   boolean := private.ist_theke();
begin
  if private.anmeldung() is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select e.monat into v_monat from public.entnahmen e where e.id = p_id;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  perform private.getraenkemonat_sperren(v_monat, false);
  select * into v_e from public.entnahmen e where e.id = p_id for update;

  if v_theke then
    if v_e.quelle <> 'theke' then
      raise exception 'An der Theke lassen sich nur Buchungen der Theke zurücknehmen.'
        using errcode = 'insufficient_privilege';
    end if;
    if v_fenster = 0 or v_e.angelegt_am < now() - make_interval(mins => v_fenster) then
      raise exception
        'An der Theke lässt sich eine Buchung nur innerhalb von % Minuten zurücknehmen. Bitte beim Vorstand melden.',
        v_fenster using errcode = 'check_violation';
    end if;
  elsif private.hat_volle_rechte() then
    v_fremd := v_e.person_id is distinct from v_ich and not private.darf_handeln_fuer(v_e.person_id);
    if v_fremd and v_grund is null then
      raise exception 'Bitte einen Grund angeben.' using errcode = 'invalid_parameter_value';
    end if;
  elsif v_ich is not null and v_e.person_id = private.betroffene_person() then
    if not private.darf_selbst('getraenke') then
      raise exception 'Getränke bucht für dich dein Elternteil.'
        using errcode = 'insufficient_privilege';
    end if;
    if v_fenster = 0 or v_e.angelegt_am < now() - make_interval(mins => v_fenster) then
      raise exception
        'Eigene Buchungen können nur innerhalb von % Minuten zurückgenommen werden. Bitte beim Vorstand melden.',
        v_fenster using errcode = 'check_violation';
    end if;
  else
    raise exception 'Du kannst nur eigene Buchungen zurückgeben.' using errcode = 'insufficient_privilege';
  end if;

  -- Erst nach den Rechten: Wer nicht darf, erfährt auch nicht, dass sie schon zurückgenommen ist.
  if v_e.storniert_am is not null then
    return;
  end if;

  update public.entnahmen
     set storniert_am = now(),
         storniert_von = case when v_theke then null else v_ich end,
         storno_grund = v_grund
   where id = p_id;

  if v_fremd then
    perform private.entnahme_protokollieren(p_id, 'entnahme_storniert');
  end if;
end;
$$;

/** Die Karte: aktive Getränke mit geltendem Preis. Mitglied oder Theke. */
create function public.getraenkekarte()
returns table (
  id           uuid,
  name         text,
  beschreibung text,
  kategorie    public.getraenkekategorie,
  preis_cent   integer,
  "position"   integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.ist_mitglied() or private.ist_theke()) then
    raise exception 'Das geht nur für Mitglieder.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select g.id, g.name, g.beschreibung, g.kategorie, x.preis, g.position
    from public.getraenke g
    cross join lateral (select private.getraenkepreis(g.id) as preis) x
    where g.aktiv and x.preis is not null
    order by g.position, g.name;
end;
$$;

/**
 * Die betroffene Person, für die gelesen wird. Verlangt eine Anmeldung und
 * eine Person, aber kein Mitglied: Auch wer ausgetreten ist, sieht, was
 * abgerechnet wird.
 */
create function private.entnahmen_leser()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid;
begin
  if private.anmeldung() is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  v_person := private.betroffene_person();
  if v_person is null then
    raise exception 'Das geht nur mit einem eigenen Konto.' using errcode = 'insufficient_privilege';
  end if;
  return v_person;
end;
$$;

/**
 * Entnahmen eines Monats (Vorgabe: der laufende), auch stornierte, neueste
 * zuerst. stornierbar_bis ist leer, wenn die Person die Entnahme nicht
 * (mehr) selbst zurücknehmen kann.
 */
create function public.meine_entnahmen(p_monat date default null)
returns table (
  id               uuid,
  getraenk_name    text,
  menge            integer,
  einzelpreis_cent integer,
  summe_cent       integer,
  quelle           public.entnahmequelle,
  angelegt_am      timestamptz,
  storniert_am     timestamptz,
  stornierbar_bis  timestamptz,
  forderung_id     uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person  uuid := private.entnahmen_leser();
  v_monat   date := date_trunc('month', coalesce(p_monat, private.heute()))::date;
  v_fenster integer := private.getraenke_storno_minuten();
  v_selbst  boolean := private.handelnde_person() is not null and private.darf_selbst('getraenke');
  v_offen   boolean;
begin
  v_offen := not exists (select 1 from public.abrechnungsmonate a where a.monat = v_monat);
  return query
    select e.id, g.name, e.menge, e.einzelpreis_cent, e.summe_cent, e.quelle,
           e.angelegt_am, e.storniert_am,
           case when v_selbst and v_offen and v_fenster > 0 and e.storniert_am is null
                     and e.angelegt_am + make_interval(mins => v_fenster) > now()
                then e.angelegt_am + make_interval(mins => v_fenster) end,
           e.forderung_id
    from public.entnahmen e
    join public.getraenke g on g.id = e.getraenk_id
    where e.person_id = v_person and e.monat = v_monat
    order by e.angelegt_am desc, e.id;
end;
$$;

/** Nicht stornierte Entnahmen eines Monats je Getränk, nach Name. */
create function public.meine_getraenke_summe(p_monat date default null)
returns table (
  getraenk_name text,
  menge         integer,
  summe_cent    integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.entnahmen_leser();
  v_monat  date := date_trunc('month', coalesce(p_monat, private.heute()))::date;
begin
  return query
    select g.name, sum(e.menge)::integer, sum(e.summe_cent)::integer
    from public.entnahmen e
    join public.getraenke g on g.id = e.getraenk_id
    where e.person_id = v_person and e.monat = v_monat and e.storniert_am is null
    group by g.name
    order by g.name;
end;
$$;

/**
 * Die Entnahmen hinter einer Getränkeforderung. Lesen darf, wer die
 * Forderung sehen darf (wie die Policy auf forderungen: Person, Zahler,
 * volle Rechte). Für alle anderen gibt es die Forderung nicht.
 */
create function public.entnahmen_zur_forderung(p_forderung uuid)
returns table (
  id               uuid,
  getraenk_name    text,
  menge            integer,
  einzelpreis_cent integer,
  summe_cent       integer,
  quelle           public.entnahmequelle,
  angelegt_am      timestamptz,
  storniert_am     timestamptz,
  forderung_id     uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.forderungen f
                  where f.id = p_forderung
                    and (private.hat_volle_rechte() or private.sieht_abrechnung_von(f.person_id))) then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  return query
    select e.id, g.name, e.menge, e.einzelpreis_cent, e.summe_cent, e.quelle,
           e.angelegt_am, e.storniert_am, e.forderung_id
    from public.entnahmen e
    join public.getraenke g on g.id = e.getraenk_id
    where e.forderung_id = p_forderung
    order by e.angelegt_am desc, e.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Verwaltung (volle Rechte)
-- ---------------------------------------------------------------------------

/** Nicht abgerechnete, nicht stornierte Entnahmen eines Getränks. */
create function private.entnahmen_offen(p_getraenk uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.entnahmen e
   where e.getraenk_id = p_getraenk and e.storniert_am is null and e.forderung_id is null;
$$;

/**
 * Preis setzen: nicht rückwirkend, 1 bis 10000 Cent, derselbe Tag
 * überschreibt. Liefert die nicht abgerechneten Entnahmen des Getränks; sie
 * behalten ihren Preis.
 */
create function public.getraenkepreis_setzen(p_getraenk uuid, p_preis_cent integer, p_gueltig_ab date default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ab date := coalesce(p_gueltig_ab, private.heute());
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.getraenke g where g.id = p_getraenk) then
    raise exception 'Dieses Getränk gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_ab < private.heute() then
    raise exception
      'Ein Preis kann nicht rückwirkend gelten. Bereits gebuchte Getränke behalten ohnehin ihren Preis.'
      using errcode = 'invalid_parameter_value';
  end if;
  -- Obergrenze: Ein Tippfehler soll nicht als 300-Euro-Bier in der Karte landen.
  if p_preis_cent is null or p_preis_cent < 1 or p_preis_cent > 10000 then
    raise exception 'Der Preis muss zwischen 0,01 und 100,00 Euro liegen.'
      using errcode = 'invalid_parameter_value';
  end if;

  insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent)
  values (p_getraenk, v_ab, p_preis_cent)
  on conflict (getraenk_id, gueltig_ab) do update set preis_cent = excluded.preis_cent;

  return private.entnahmen_offen(p_getraenk);
end;
$$;

/**
 * Legt ein Getränk an (p_id leer) oder ändert es. Die Kategorie ist Pflicht,
 * damit ein Ändern ohne Kategorie sie nicht zurücksetzt. Ein neues Getränk
 * braucht einen Preis. Nur ein doppelter Name wird als solcher gemeldet.
 */
create function public.getraenk_speichern(
  p_id           uuid,
  p_name         text,
  p_beschreibung text,
  p_kategorie    public.getraenkekategorie,
  p_preis_cent   integer default null,
  p_position     integer default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id         uuid;
  v_pos        integer;
  v_constraint text;
begin
  perform private.pruefe_volle_rechte();

  if btrim(coalesce(p_name, '')) = '' then
    raise exception 'Der Name ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if p_kategorie is null then
    raise exception 'Bitte eine Kategorie wählen.' using errcode = 'invalid_parameter_value';
  end if;
  if p_id is null and p_preis_cent is null then
    raise exception 'Ein neues Getränk braucht einen Preis, sonst taucht es in der Karte nicht auf.'
      using errcode = 'invalid_parameter_value';
  end if;

  begin
    if p_id is null then
      -- Neue Getränke landen hinten, damit die bestehende Karte bleibt.
      select coalesce(max(g.position), 0) + 1 into v_pos from public.getraenke g;
      insert into public.getraenke (name, beschreibung, kategorie, position)
      values (btrim(p_name), nullif(btrim(coalesce(p_beschreibung, '')), ''), p_kategorie,
              coalesce(p_position, v_pos))
      returning id into v_id;
    else
      update public.getraenke
         set name = btrim(p_name),
             beschreibung = nullif(btrim(coalesce(p_beschreibung, '')), ''),
             kategorie = p_kategorie,
             position = coalesce(p_position, position)
       where id = p_id
      returning id into v_id;
      if v_id is null then
        raise exception 'Dieses Getränk gibt es nicht.' using errcode = 'no_data_found';
      end if;
    end if;
  exception when unique_violation then
    get stacked diagnostics v_constraint = constraint_name;
    if v_constraint = 'getraenke_name_eindeutig' then
      raise exception 'Ein Getränk mit diesem Namen gibt es schon.' using errcode = 'unique_violation';
    end if;
    raise;
  end;

  if p_preis_cent is not null then
    perform public.getraenkepreis_setzen(v_id, p_preis_cent, null);
  end if;

  return v_id;
end;
$$;

/** Stilllegen oder wieder aufnehmen. Liefert die nicht abgerechneten Entnahmen des Getränks. */
create function public.getraenk_aktiv_setzen(p_id uuid, p_aktiv boolean)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  update public.getraenke set aktiv = coalesce(p_aktiv, true) where id = p_id;
  if not found then
    raise exception 'Dieses Getränk gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return private.entnahmen_offen(p_id);
end;
$$;

/** Neue Reihenfolge der Karte. Doppelte Einträge zählen einmal, an ihrer ersten Stelle. */
create function public.getraenke_sortieren(p_ids uuid[])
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

  update public.getraenke g
     set position = x.pos
    from (select y.id, row_number() over (order by y.erste)::integer as pos
            from (select t.id, min(t.ord) as erste
                    from unnest(p_ids) with ordinality as t(id, ord)
                   where t.id is not null
                   group by t.id) y) x
   where g.id = x.id;
  get diagnostics v_anzahl = row_count;

  return v_anzahl;
end;
$$;

/** Einen geplanten Preis zurücknehmen. Geltende und vergangene bleiben als Beleg. */
create function public.getraenkepreis_entfernen(p_getraenk uuid, p_gueltig_ab date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if p_gueltig_ab <= private.heute() then
    raise exception
      'Nur ein geplanter Preis lässt sich zurücknehmen. Vergangene Preise bleiben als Beleg stehen.'
      using errcode = 'invalid_parameter_value';
  end if;

  delete from public.getraenkepreise
   where getraenk_id = p_getraenk and gueltig_ab = p_gueltig_ab;
  if not found then
    raise exception 'Diesen Preis gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/** Alle Getränke mit geltendem und nächstem Preis, Entnahmen gesamt und nicht abgerechnet. */
create function public.getraenke_uebersicht()
returns table (
  id                   uuid,
  name                 text,
  beschreibung         text,
  kategorie            public.getraenkekategorie,
  "position"           integer,
  aktiv                boolean,
  preis_cent           integer,
  preis_ab             date,
  naechster_preis_cent integer,
  naechster_preis_ab   date,
  entnahmen            integer,
  entnahmen_offen      integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    select g.id, g.name, g.beschreibung, g.kategorie, g.position, g.aktiv,
           aktuell.preis_cent, aktuell.gueltig_ab,
           geplant.preis_cent, geplant.gueltig_ab,
           (select count(*)::integer from public.entnahmen e
             where e.getraenk_id = g.id and e.storniert_am is null),
           private.entnahmen_offen(g.id)
    from public.getraenke g
    left join lateral (
      select gp.preis_cent, gp.gueltig_ab from public.getraenkepreise gp
       where gp.getraenk_id = g.id and gp.gueltig_ab <= private.heute()
       order by gp.gueltig_ab desc limit 1
    ) aktuell on true
    left join lateral (
      select gp.preis_cent, gp.gueltig_ab from public.getraenkepreise gp
       where gp.getraenk_id = g.id and gp.gueltig_ab > private.heute()
       order by gp.gueltig_ab limit 1
    ) geplant on true
    order by g.position, g.name;
end;
$$;

/** Die zehn jüngsten Preise eines Getränks, neueste zuerst. */
create function public.getraenkepreis_verlauf(p_getraenk uuid)
returns table (
  gueltig_ab date,
  preis_cent integer,
  aktuell    boolean,
  geplant    boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_heute date := private.heute();
begin
  perform private.pruefe_volle_rechte();
  return query
    select gp.gueltig_ab, gp.preis_cent,
           gp.gueltig_ab = (select max(x.gueltig_ab) from public.getraenkepreise x
                             where x.getraenk_id = p_getraenk and x.gueltig_ab <= v_heute),
           gp.gueltig_ab > v_heute
    from public.getraenkepreise gp
    where gp.getraenk_id = p_getraenk
    order by gp.gueltig_ab desc
    limit 10;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.6 Sichtbarkeit
-- ---------------------------------------------------------------------------
grant select on public.getraenke to authenticated;
create policy getraenke_lesen on public.getraenke
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.ist_theke()) or (select private.hat_volle_rechte()));

grant select on public.getraenkepreise to authenticated;
create policy getraenkepreise_lesen on public.getraenkepreise
  for select to authenticated
  using ((select private.hat_volle_rechte()));

grant select on public.entnahmen to authenticated;
create policy entnahmen_lesen on public.entnahmen
  for select to authenticated
  using (person_id = (select private.betroffene_person()) or (select private.hat_volle_rechte()));

grant select on public.abrechnungsmonate to authenticated;
create policy abrechnungsmonate_lesen on public.abrechnungsmonate
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.getraenkepreis(uuid) from public, anon, authenticated;
revoke execute on function private.monat_text(date) from public, anon, authenticated;
revoke execute on function private.getraenke_storno_minuten() from public, anon, authenticated;
revoke execute on function private.getraenkemonat_sperren(date, boolean) from public, anon, authenticated;
revoke execute on function private.entnahme_pruefen() from public, anon, authenticated;
revoke execute on function private.entnahme_anlegen(uuid, uuid, integer, public.entnahmequelle) from public, anon, authenticated;
revoke execute on function private.entnahme_protokollieren(uuid, text) from public, anon, authenticated;
revoke execute on function private.entnahmen_leser() from public, anon, authenticated;
revoke execute on function private.entnahmen_offen(uuid) from public, anon, authenticated;

revoke execute on function public.entnahme_buchen(uuid, integer) from public, anon;
revoke execute on function public.entnahme_buchen_fuer(uuid, uuid, integer) from public, anon;
revoke execute on function public.entnahme_stornieren(uuid, text) from public, anon;
revoke execute on function public.getraenkekarte() from public, anon;
revoke execute on function public.meine_entnahmen(date) from public, anon;
revoke execute on function public.meine_getraenke_summe(date) from public, anon;
revoke execute on function public.entnahmen_zur_forderung(uuid) from public, anon;
revoke execute on function public.getraenkepreis_setzen(uuid, integer, date) from public, anon;
revoke execute on function public.getraenk_speichern(uuid, text, text, public.getraenkekategorie, integer, integer) from public, anon;
revoke execute on function public.getraenk_aktiv_setzen(uuid, boolean) from public, anon;
revoke execute on function public.getraenke_sortieren(uuid[]) from public, anon;
revoke execute on function public.getraenkepreis_entfernen(uuid, date) from public, anon;
revoke execute on function public.getraenke_uebersicht() from public, anon;
revoke execute on function public.getraenkepreis_verlauf(uuid) from public, anon;

grant execute on function public.entnahme_buchen(uuid, integer) to authenticated;
grant execute on function public.entnahme_buchen_fuer(uuid, uuid, integer) to authenticated;
grant execute on function public.entnahme_stornieren(uuid, text) to authenticated;
grant execute on function public.getraenkekarte() to authenticated;
grant execute on function public.meine_entnahmen(date) to authenticated;
grant execute on function public.meine_getraenke_summe(date) to authenticated;
grant execute on function public.entnahmen_zur_forderung(uuid) to authenticated;
grant execute on function public.getraenkepreis_setzen(uuid, integer, date) to authenticated;
grant execute on function public.getraenk_speichern(uuid, text, text, public.getraenkekategorie, integer, integer) to authenticated;
grant execute on function public.getraenk_aktiv_setzen(uuid, boolean) to authenticated;
grant execute on function public.getraenke_sortieren(uuid[]) to authenticated;
grant execute on function public.getraenkepreis_entfernen(uuid, date) to authenticated;
grant execute on function public.getraenke_uebersicht() to authenticated;
grant execute on function public.getraenkepreis_verlauf(uuid) to authenticated;
