-- ===========================================================================
-- Umbau Paket 7: Arbeitsdienst
--
-- Spezifikation: docs/umbau/07-veranstaltungen-arbeitsdienst.md, Abschnitte
-- 2.3 bis 2.5, 2.7, 7 und 8; Entscheidungen 6 bis 9.
--
--   Tabellen      arbeitsdienst_regeln (bisher work_duty_rules),
--                 arbeitsstunden (work_duty_entries),
--                 arbeitsdienst_abrechnungen (work_duty_settlements)
--   Einstellung   arbeitsdienst.stundensatz_cent
--   Soll und Ist  private.arbeitsdienst_soll, private.arbeitsdienst_ist (die
--                 einen Stellen)
--   Einsatz       arbeitseinsatz_bestaetigen,
--                 arbeitseinsatz_bestaetigung_zuruecknehmen,
--                 arbeitseinsatz_nachtragen, arbeitseinsaetze
--                 (Platzverwaltung)
--   Verwaltung    arbeitsstunden_eintragen, arbeitsstunden_loeschen,
--                 arbeitsdienst_regel_speichern, arbeitsdienst_regel_entfernen,
--                 arbeitsdienst_uebersicht, arbeitsdienst_abrechnen
--   Mitglieder    mein_arbeitsdienst, meine_arbeitsstunden
--   Beitragsarten beitragsarten_uebersicht neu angelegt (drop und create,
--                 Fassung aus 20270101000900_beitraege.sql) mit den
--                 Pflichtstunden (Entscheidung von Lucas zu PR 226)
--   Ergänzt       private.austritt_vollziehen per create or replace (Fassung
--                 aus 20270101001800_platzverwaltung.sql, dazu die
--                 Anmeldungen), private.konto_loeschen_hindernisse per create
--                 or replace (Fassung aus 20270101002000_getraenkemonat.sql,
--                 dazu der Arbeitsdienst; nichts fällt weg)
--
-- Nach der Abrechnung ist das Jahr einer Person gesperrt: keine Stunden
-- eintragen, löschen, bestätigen oder zurücknehmen; korrigiert wird an der
-- Forderung (Entscheidung 8).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 2.3 arbeitsdienst_regeln
-- ---------------------------------------------------------------------------
create table public.arbeitsdienst_regeln (
  beitragsart_id             uuid not null references public.beitragsarten (id) on delete restrict,
  gueltig_ab_jahr            integer not null,
  pflichtstunden             numeric(6, 2) not null,
  pflichtstunden_erstes_jahr numeric(6, 2) not null,
  angelegt_am                timestamptz not null default now(),
  primary key (beitragsart_id, gueltig_ab_jahr),
  constraint arbeitsdienst_regeln_jahr check (gueltig_ab_jahr between 2000 and 2200),
  constraint arbeitsdienst_regeln_pflicht check (pflichtstunden between 0 and 200),
  constraint arbeitsdienst_regeln_erstes_jahr check (pflichtstunden_erstes_jahr between 0 and 200)
);

comment on table public.arbeitsdienst_regeln is
  'Pflichtstunden je Beitragsart ab einem Jahr. Es gilt die jüngste Regel bis zum gefragten Jahr; ohne Regel 0. Schreiben nur über RPCs.';

create trigger arbeitsdienst_regeln_protokollieren
  after insert or update or delete on public.arbeitsdienst_regeln
  for each row execute function private.protokollieren(
    '', 'angelegt_am', 'beitragsart_id,gueltig_ab_jahr,pflichtstunden,pflichtstunden_erstes_jahr');

alter table public.arbeitsdienst_regeln enable row level security;

-- ---------------------------------------------------------------------------
-- 2.4 arbeitsstunden
-- ---------------------------------------------------------------------------
create table public.arbeitsstunden (
  id              uuid primary key default gen_random_uuid(),
  person_id       uuid not null references public.personen (id) on delete restrict,
  tag             date not null,
  stunden         numeric(6, 2) not null,
  beschreibung    text,
  anmeldung_id    uuid unique references public.anmeldungen (id) on delete restrict,
  eingetragen_von uuid references public.personen (id) on delete set null,
  angelegt_am     timestamptz not null default now(),
  constraint arbeitsstunden_stunden check (stunden > 0 and stunden <= 24),
  constraint arbeitsstunden_beschreibung_laenge check (char_length(beschreibung) <= 500)
);

comment on table public.arbeitsstunden is
  'Geleistete Stunden: aus einem bestätigten Arbeitseinsatz (anmeldung_id) oder von der Verwaltung ohne Einsatz eingetragen. Das Jahr ergibt sich aus tag. Schreiben nur über RPCs.';

create index arbeitsstunden_person_tag_idx on public.arbeitsstunden (person_id, tag);
create index arbeitsstunden_eingetragen_von_idx on public.arbeitsstunden (eingetragen_von);

-- Eintragen und Löschen durch die Verwaltung für eine andere Person, wie
-- bisher. Stunden aus einem Einsatz stehen über anmeldungen im Protokoll
-- (stunden_bestaetigt), nicht doppelt.
create trigger arbeitsstunden_protokollieren_neu
  after insert on public.arbeitsstunden
  for each row when (new.anmeldung_id is null)
  execute function private.protokollieren('person_id', 'angelegt_am', 'tag,stunden', 'fremd');
create trigger arbeitsstunden_protokollieren_weg
  after delete on public.arbeitsstunden
  for each row when (old.anmeldung_id is null)
  execute function private.protokollieren('person_id', 'angelegt_am', 'tag,stunden', 'fremd');

alter table public.arbeitsstunden enable row level security;

-- ---------------------------------------------------------------------------
-- 2.5 arbeitsdienst_abrechnungen
-- ---------------------------------------------------------------------------
create table public.arbeitsdienst_abrechnungen (
  person_id        uuid not null references public.personen (id) on delete restrict,
  jahr             integer not null,
  soll             numeric(6, 2) not null,
  ist              numeric(6, 2) not null,
  stundensatz_cent integer not null,
  betrag_cent      integer not null,
  forderung_id     uuid references public.forderungen (id) on delete set null,
  abgerechnet_am   timestamptz not null default now(),
  abgerechnet_von  uuid references public.personen (id) on delete set null,
  primary key (person_id, jahr),
  constraint arbeitsdienst_abrechnungen_soll check (soll >= 0),
  constraint arbeitsdienst_abrechnungen_ist check (ist >= 0),
  constraint arbeitsdienst_abrechnungen_satz check (stundensatz_cent >= 0),
  constraint arbeitsdienst_abrechnungen_betrag check (betrag_cent >= 0),
  constraint arbeitsdienst_abrechnungen_forderung check (betrag_cent > 0 or forderung_id is null)
);

comment on table public.arbeitsdienst_abrechnungen is
  'Je Person und Jahr die eingefrorenen Werte der Abrechnung. Fehlende Stunden: greatest(soll - ist, 0). Eine Zeile wird nie geändert oder gelöscht.';

create index arbeitsdienst_abrechnungen_jahr_idx on public.arbeitsdienst_abrechnungen (jahr);
create index arbeitsdienst_abrechnungen_forderung_idx on public.arbeitsdienst_abrechnungen (forderung_id);
create index arbeitsdienst_abrechnungen_von_idx on public.arbeitsdienst_abrechnungen (abgerechnet_von);

/**
 * Eine Abrechnung bleibt, wie sie ist (wie abrechnungsmonate in Paket 6).
 * Erlaubt ist nur, was die Fremdschlüssel selbst tun: forderung_id und
 * abgerechnet_von auf leer.
 */
create function private.arbeitsdienst_abrechnung_schuetzen()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
     and (new.person_id, new.jahr, new.soll, new.ist, new.stundensatz_cent, new.betrag_cent, new.abgerechnet_am)
         is not distinct from (old.person_id, old.jahr, old.soll, old.ist, old.stundensatz_cent, old.betrag_cent, old.abgerechnet_am)
     and (new.forderung_id is not distinct from old.forderung_id or new.forderung_id is null)
     and (new.abgerechnet_von is not distinct from old.abgerechnet_von or new.abgerechnet_von is null) then
    return new;
  end if;
  raise exception 'Eine Abrechnung des Arbeitsdiensts bleibt, wie sie ist.' using errcode = 'check_violation';
end;
$$;

create trigger arbeitsdienst_abrechnungen_schuetzen
  before update or delete on public.arbeitsdienst_abrechnungen
  for each row execute function private.arbeitsdienst_abrechnung_schuetzen();

create trigger arbeitsdienst_abrechnungen_nicht_leeren
  before truncate on public.arbeitsdienst_abrechnungen
  for each statement execute function private.nicht_leeren();

alter table public.arbeitsdienst_abrechnungen enable row level security;

-- ---------------------------------------------------------------------------
-- 2.7 Einstellung
-- ---------------------------------------------------------------------------
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('arbeitsdienst.stundensatz_cent', '1500'::jsonb, 'ganzzahl', 'Stundensatz Arbeitsdienst in Cent',
   'So viel kostet eine nicht geleistete Stunde Arbeitsdienst bei der Abrechnung.');

-- ---------------------------------------------------------------------------
-- 7.1 Soll und Ist
-- ---------------------------------------------------------------------------

/** „2,5“ statt „2.50“, „8“ statt „8.00“. Wie bisher. */
create function private.stunden_text(p_stunden numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(rtrim(trim(to_char(coalesce(p_stunden, 0), 'FM999990.99')), '.'), '.', ',');
$$;

/**
 * DIE EINE STELLE für das Soll einer Person im Jahr (7.1):
 *
 *   1. ohne Mitgliedschaft im Jahr (kein Tag zwischen Beginn und Ende): 0
 *   2. die Beitragsarten, die einer Mitgliedschaft im Jahr zugeordnet sind;
 *      bei mehreren gilt die höchste Zahl (Entscheidung 7)
 *   3. je Beitragsart die jüngste Regel bis zum Jahr; ohne Regel 0
 *   4. beginnt die Mitgliedschaft im Jahr (auch ein Wiedereintritt), gilt
 *      pflichtstunden_erstes_jahr
 *
 * Wer im Lauf des Jahres austritt, hat das volle Soll (Entscheidung 7).
 */
create function private.arbeitsdienst_soll(p_person uuid, p_jahr integer)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(max(
           case when extract(year from m.beginn)::integer = p_jahr then r.pflichtstunden_erstes_jahr
                else r.pflichtstunden end), 0)::numeric(6, 2)
  from public.mitgliedschaften m
  join public.beitragszuordnungen z on z.mitgliedschaft_id = m.id
  join lateral (
    select x.pflichtstunden, x.pflichtstunden_erstes_jahr
    from public.arbeitsdienst_regeln x
    where x.beitragsart_id = z.beitragsart_id and x.gueltig_ab_jahr <= p_jahr
    order by x.gueltig_ab_jahr desc
    limit 1) r on true
  where m.person_id = p_person
    and m.beginn <= make_date(p_jahr, 12, 31)
    and (m.ende is null or m.ende >= make_date(p_jahr, 1, 1))
    and z.gueltig_ab <= make_date(p_jahr, 12, 31)
    and (z.gueltig_bis is null or z.gueltig_bis >= make_date(p_jahr, 1, 1))
    -- Eine Zuordnung zählt nur, soweit sie in die Mitgliedschaft fällt.
    and z.gueltig_ab <= coalesce(m.ende, make_date(p_jahr, 12, 31))
    and (z.gueltig_bis is null or z.gueltig_bis >= m.beginn);
$$;

/** Die geleisteten Stunden einer Person im Jahr: alle arbeitsstunden mit Tag im Jahr. */
create function private.arbeitsdienst_ist(p_person uuid, p_jahr integer)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(s.stunden), 0)::numeric(6, 2)
  from public.arbeitsstunden s
  where s.person_id = p_person and s.tag between make_date(p_jahr, 1, 1) and make_date(p_jahr, 12, 31);
$$;

/** Ob das Jahr der Person abgerechnet ist. */
create function private.arbeitsdienst_abgerechnet(p_person uuid, p_jahr integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.arbeitsdienst_abrechnungen a where a.person_id = p_person and a.jahr = p_jahr);
$$;

/**
 * Die Sperre eines Jahres: die Abrechnung exklusiv, jede schreibende RPC
 * des Arbeitsdiensts vor ihrer Prüfung. Sonst könnte eine Transaktion
 * Stunden schreiben, während die Abrechnung das Ist schon gelesen hat und
 * ihre Zeile noch nicht sichtbar ist.
 */
create function private.arbeitsdienst_jahr_sperren(p_jahr integer)
returns void
language sql
set search_path = ''
as $$
  select pg_advisory_xact_lock(hashtext('arbeitsdienst_abrechnen'), p_jahr);
$$;

/** Die jüngste Mitgliedschaft der Person, die in das Jahr fällt. */
create function private.mitgliedschaft_im_jahr(p_person uuid, p_jahr integer)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id from public.mitgliedschaften m
  where m.person_id = p_person
    and m.beginn <= make_date(p_jahr, 12, 31)
    and (m.ende is null or m.ende >= make_date(p_jahr, 1, 1))
  order by m.beginn desc
  limit 1;
$$;

/** Das laufende Jahr in Europe/Berlin. */
create function private.dieses_jahr()
returns integer
language sql
stable
set search_path = ''
as $$
  select extract(year from private.heute())::integer;
$$;

-- ---------------------------------------------------------------------------
-- 7.2 Einsatz bestätigen (Platzverwaltung)
-- ---------------------------------------------------------------------------

/**
 * Bestätigt die Stunden einer Anmeldung zu einem Arbeitseinsatz. Vorgabe
 * sind die Stunden der Veranstaltung. Legt die Zeile in arbeitsstunden an
 * (Tag = Berliner Tag des Beginns, Beschreibung = Titel) oder berichtigt
 * ihre Stunden.
 */
create function public.arbeitseinsatz_bestaetigen(p_anmeldung uuid, p_stunden numeric default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v       public.veranstaltungen;
  v_a       public.anmeldungen;
  v_stunden numeric;
  v_tag     date;
  v_alt_tag date;
  v_jahr    integer;
begin
  perform private.pruefe_platzverwaltung();

  select * into v_v from public.veranstaltungen
   where id = (select a.veranstaltung_id from public.anmeldungen a where a.id = p_anmeldung)
   for update;
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if v_a.id is null then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.art <> 'arbeitseinsatz' then
    raise exception 'Stunden gibt es nur beim Arbeitseinsatz.' using errcode = 'invalid_parameter_value';
  end if;
  if v_v.stand = 'abgesagt' then
    raise exception 'Die Veranstaltung ist abgesagt.' using errcode = 'invalid_parameter_value';
  end if;
  if v_v.beginn > now() then
    raise exception 'Die Veranstaltung hat noch nicht begonnen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_a.stand <> 'angemeldet' then
    raise exception 'Bestätigt wird nur, wer angemeldet ist.' using errcode = 'invalid_parameter_value';
  end if;
  v_stunden := coalesce(p_stunden, v_v.stunden);
  if v_stunden is null or v_stunden <= 0 or v_stunden > 24 then
    raise exception 'Die Stundenzahl muss zwischen 0,25 und 24 liegen.' using errcode = 'invalid_parameter_value';
  end if;
  -- Geprüft werden das Jahr des Beginns und, bei einer Berichtigung, das
  -- Jahr der vorhandenen Zeile. Wurde der Einsatz in ein anderes Jahr
  -- verschoben, darf weder das alte abgerechnete Jahr Stunden verlieren noch
  -- das neue sie doppelt bekommen.
  v_tag := (v_v.beginn at time zone 'Europe/Berlin')::date;
  select s.tag into v_alt_tag from public.arbeitsstunden s where s.anmeldung_id = p_anmeldung;
  for v_jahr in
    select distinct j from unnest(array[extract(year from v_tag)::integer, extract(year from v_alt_tag)::integer]) j
    where j is not null order by j
  loop
    perform private.arbeitsdienst_jahr_sperren(v_jahr);
    if private.arbeitsdienst_abgerechnet(v_a.person_id, v_jahr) then
      raise exception 'Für % ist der Arbeitsdienst dieses Mitglieds bereits abgerechnet. Eine Nachmeldung ginge ins Leere.',
        v_jahr using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  update public.anmeldungen
     set stunden = v_stunden, bestaetigt_am = now(), bestaetigt_von = private.handelnde_person()
   where id = p_anmeldung;

  insert into public.arbeitsstunden (person_id, tag, stunden, beschreibung, anmeldung_id, eingetragen_von)
  values (v_a.person_id, v_tag, v_stunden, left(v_v.titel, 500), p_anmeldung, private.handelnde_person())
  on conflict (anmeldung_id) do update set stunden = excluded.stunden, tag = excluded.tag;

  perform private.anmeldung_protokollieren(p_anmeldung, 'stunden_bestaetigt', true);
end;
$$;

/** Nimmt die Bestätigung zurück, solange das Jahr der Person nicht abgerechnet ist. */
create function public.arbeitseinsatz_bestaetigung_zuruecknehmen(p_anmeldung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v public.veranstaltungen;
  v_a public.anmeldungen;
  v_jahr integer;
begin
  perform private.pruefe_platzverwaltung();

  select * into v_v from public.veranstaltungen
   where id = (select a.veranstaltung_id from public.anmeldungen a where a.id = p_anmeldung)
   for update;
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if v_a.id is null then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_a.bestaetigt_am is null then
    raise exception 'Diese Anmeldung ist nicht bestätigt.' using errcode = 'invalid_parameter_value';
  end if;
  -- Das Jahr der gutgeschriebenen Zeile, nicht des (vielleicht verschobenen)
  -- Beginns.
  v_jahr := coalesce(
    (select extract(year from s.tag)::integer from public.arbeitsstunden s where s.anmeldung_id = p_anmeldung),
    extract(year from (v_v.beginn at time zone 'Europe/Berlin'))::integer);
  perform private.arbeitsdienst_jahr_sperren(v_jahr);
  if private.arbeitsdienst_abgerechnet(v_a.person_id, v_jahr) then
    raise exception 'Für % ist bereits abgerechnet. Der Eintrag steckt in der Abrechnung und bleibt stehen.', v_jahr
      using errcode = 'invalid_parameter_value';
  end if;

  delete from public.arbeitsstunden where anmeldung_id = p_anmeldung;
  update public.anmeldungen set stunden = null, bestaetigt_am = null, bestaetigt_von = null where id = p_anmeldung;

  perform private.anmeldung_protokollieren(p_anmeldung, 'bestaetigung_zurueckgenommen', true);
end;
$$;

/**
 * Für eine Person ohne Anmeldung: legt die Anmeldung an, auch über die
 * Plätze hinaus, nach dem Schluss und ohne Anmeldung zur Veranstaltung;
 * eine abgemeldete oder wartende wird angemeldet. Dann bestätigt sie.
 * Person wie in anmeldung_anlegen.
 */
create function public.arbeitseinsatz_nachtragen(p_veranstaltung uuid, p_person uuid, p_stunden numeric default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v     public.veranstaltungen;
  v_id    uuid;
  v_stand public.anmeldestand;
begin
  perform private.pruefe_platzverwaltung();

  select * into v_v from public.veranstaltungen where id = p_veranstaltung for update;
  if not found or v_v.stand = 'entwurf' then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.art <> 'arbeitseinsatz' then
    raise exception 'Stunden gibt es nur beim Arbeitseinsatz.' using errcode = 'invalid_parameter_value';
  end if;
  if v_v.stand = 'abgesagt' then
    raise exception 'Die Veranstaltung ist abgesagt.' using errcode = 'invalid_parameter_value';
  end if;
  if v_v.beginn > now() then
    raise exception 'Die Veranstaltung hat noch nicht begonnen.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.anmeldung_person_pruefen(p_person);

  select a.id, a.stand into v_id, v_stand from public.anmeldungen a
   where a.veranstaltung_id = p_veranstaltung and a.person_id = p_person for update;
  if v_stand = 'angemeldet' then
    raise exception 'Dieses Mitglied ist schon angemeldet.' using errcode = 'unique_violation';
  end if;

  if v_id is null then
    insert into public.anmeldungen (veranstaltung_id, person_id, angelegt_von)
    values (p_veranstaltung, p_person, private.handelnde_person())
    returning id into v_id;
  else
    update public.anmeldungen
       set stand = 'angemeldet', wartend_seit = null, abgemeldet_am = null,
           angemeldet_am = case when stand = 'abgemeldet' then now() else angemeldet_am end
     where id = v_id;
  end if;
  perform private.anmeldung_protokollieren(v_id, 'anmeldung_angelegt', true);

  perform public.arbeitseinsatz_bestaetigen(v_id, p_stunden);
  return v_id;
end;
$$;

/** Die Arbeitseinsätze eines Jahres (Vorgabe: das laufende), ohne Entwürfe. */
create function public.arbeitseinsaetze(p_jahr integer default null)
returns table (
  id         uuid,
  titel      text,
  beginn     timestamptz,
  stunden    numeric,
  angemeldet integer,
  bestaetigt integer,
  abgesagt   boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_jahr integer := coalesce(p_jahr, private.dieses_jahr());
begin
  perform private.pruefe_platzverwaltung();
  return query
    select v.id, v.titel, v.beginn, v.stunden,
           (select count(*)::integer from public.anmeldungen a where a.veranstaltung_id = v.id and a.stand = 'angemeldet'),
           (select count(*)::integer from public.anmeldungen a where a.veranstaltung_id = v.id and a.bestaetigt_am is not null),
           v.stand = 'abgesagt'
    from public.veranstaltungen v
    where v.art = 'arbeitseinsatz' and v.stand <> 'entwurf'
      and extract(year from (v.beginn at time zone 'Europe/Berlin'))::integer = v_jahr
    order by v.beginn, v.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.3 Stunden ohne Einsatz und Regeln (volle Rechte)
-- ---------------------------------------------------------------------------

/** Stunden ohne Einsatz. Wie record_work_duty; neu: Die Person braucht im Jahr eine Mitgliedschaft. */
create function public.arbeitsstunden_eintragen(
  p_person       uuid,
  p_stunden      numeric,
  p_tag          date,
  p_beschreibung text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_jahr         integer;
  v_id           uuid;
  v_beschreibung text := nullif(btrim(coalesce(p_beschreibung, '')), '');
begin
  perform private.pruefe_volle_rechte();

  if p_stunden is null or p_stunden <= 0 or p_stunden > 24 then
    raise exception 'Die Stundenzahl muss zwischen 0,25 und 24 liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if p_tag is null then
    raise exception 'Ohne Einsatztag lässt sich nichts eintragen.' using errcode = 'invalid_parameter_value';
  end if;
  if p_tag > private.heute() then
    raise exception 'Ein Einsatz in der Zukunft lässt sich nicht eintragen.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_beschreibung) > 500 then
    raise exception 'Die Beschreibung ist zu lang (höchstens 500 Zeichen).' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.personen p where p.id = p_person) then
    raise exception 'Dieses Mitglied gibt es nicht.' using errcode = 'no_data_found';
  end if;

  v_jahr := extract(year from p_tag)::integer;
  perform private.arbeitsdienst_jahr_sperren(v_jahr);
  if private.mitgliedschaft_im_jahr(p_person, v_jahr) is null then
    raise exception '% war % kein Mitglied.', private.person_name(p_person), v_jahr
      using errcode = 'invalid_parameter_value';
  end if;
  if private.arbeitsdienst_abgerechnet(p_person, v_jahr) then
    raise exception 'Für % ist der Arbeitsdienst dieses Mitglieds bereits abgerechnet. Eine Nachmeldung ginge ins Leere.', v_jahr
      using errcode = 'invalid_parameter_value';
  end if;

  insert into public.arbeitsstunden (person_id, tag, stunden, beschreibung, eingetragen_von)
  values (p_person, p_tag, p_stunden, v_beschreibung, private.handelnde_person())
  returning id into v_id;
  return v_id;
end;
$$;

/** Stunden ohne Einsatz löschen, solange das Jahr nicht abgerechnet ist. */
create function public.arbeitsstunden_loeschen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s    public.arbeitsstunden;
  v_jahr integer;
begin
  perform private.pruefe_volle_rechte();

  select * into v_s from public.arbeitsstunden where id = p_id for update;
  if not found then
    raise exception 'Diesen Eintrag gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_s.anmeldung_id is not null then
    raise exception 'Diese Stunden gehören zu einem Arbeitseinsatz. Nimm dort die Bestätigung zurück.'
      using errcode = 'invalid_parameter_value';
  end if;
  v_jahr := extract(year from v_s.tag)::integer;
  perform private.arbeitsdienst_jahr_sperren(v_jahr);
  if private.arbeitsdienst_abgerechnet(v_s.person_id, v_jahr) then
    raise exception 'Für % ist bereits abgerechnet. Der Eintrag steckt in der Abrechnung und bleibt stehen.', v_jahr
      using errcode = 'invalid_parameter_value';
  end if;

  delete from public.arbeitsstunden where id = p_id;
end;
$$;

/** Wirft, wenn ein Jahr ab p_ab_jahr schon abgerechnet ist (7.3). */
create function private.arbeitsdienst_regel_pruefen(p_ab_jahr integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_jahr integer;
begin
  -- Abrechnen lässt sich nur ein abgeschlossenes Jahr: die Sperren aller
  -- abgeschlossenen Jahre ab p_ab_jahr, aufsteigend.
  for v_jahr in select generate_series(p_ab_jahr, private.dieses_jahr() - 1) loop
    perform private.arbeitsdienst_jahr_sperren(v_jahr);
  end loop;
  select max(a.jahr) into v_jahr from public.arbeitsdienst_abrechnungen a where a.jahr >= p_ab_jahr;
  if v_jahr is not null then
    raise exception 'Für % ist der Arbeitsdienst bereits abgerechnet. Lege die Regel ab einem späteren Jahr an.', v_jahr
      using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/** Anlegen oder ändern. Wie upsert_work_duty_rule, dazu das erste Jahr. */
create function public.arbeitsdienst_regel_speichern(
  p_beitragsart                uuid,
  p_gueltig_ab_jahr            integer,
  p_pflichtstunden             numeric,
  p_pflichtstunden_erstes_jahr numeric
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.beitragsarten b where b.id = p_beitragsart) then
    raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if p_gueltig_ab_jahr is null or p_gueltig_ab_jahr not between 2000 and 2200 then
    raise exception 'Das Jahr muss zwischen 2000 und 2200 liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if p_pflichtstunden is null or p_pflichtstunden < 0 or p_pflichtstunden > 200
     or p_pflichtstunden_erstes_jahr is null or p_pflichtstunden_erstes_jahr < 0 or p_pflichtstunden_erstes_jahr > 200 then
    raise exception 'Die Stundenzahl muss zwischen 0 und 200 liegen.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.arbeitsdienst_regel_pruefen(p_gueltig_ab_jahr);

  insert into public.arbeitsdienst_regeln (beitragsart_id, gueltig_ab_jahr, pflichtstunden, pflichtstunden_erstes_jahr)
  values (p_beitragsart, p_gueltig_ab_jahr, p_pflichtstunden, p_pflichtstunden_erstes_jahr)
  on conflict (beitragsart_id, gueltig_ab_jahr) do update
    set pflichtstunden = excluded.pflichtstunden,
        pflichtstunden_erstes_jahr = excluded.pflichtstunden_erstes_jahr;
end;
$$;

/** Entfernen, mit derselben Sperre. Wie remove_work_duty_rule. */
create function public.arbeitsdienst_regel_entfernen(p_beitragsart uuid, p_gueltig_ab_jahr integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.arbeitsdienst_regel_pruefen(p_gueltig_ab_jahr);
  delete from public.arbeitsdienst_regeln r
   where r.beitragsart_id = p_beitragsart and r.gueltig_ab_jahr = p_gueltig_ab_jahr;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.4 Abrechnung (volle Rechte)
-- ---------------------------------------------------------------------------

/**
 * Je Person mit Soll größer 0 im Jahr oder mit einer Abrechnung. Für
 * abgerechnete Personen die eingefrorenen Werte, sonst Soll und Ist von
 * jetzt mit dem Stundensatz von jetzt. Auch ausgetretene und gesperrte
 * Personen (Zielbild). Bisher work_duty_overview und
 * work_duty_settlement_preview.
 */
create function public.arbeitsdienst_uebersicht(p_jahr integer default null)
returns table (
  person_id     uuid,
  name          text,
  beitragsarten text,
  soll          numeric,
  ist           numeric,
  fehlend       numeric,
  eintraege     integer,
  betrag_cent   integer,
  abgerechnet   boolean,
  ausgetreten   boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_jahr integer := coalesce(p_jahr, private.dieses_jahr());
  v_satz integer := private.einstellung_zahl('arbeitsdienst.stundensatz_cent', 1500);
begin
  perform private.pruefe_volle_rechte();
  return query
    with kandidaten as (
      select distinct m.person_id
      from public.mitgliedschaften m
      where m.beginn <= make_date(v_jahr, 12, 31) and (m.ende is null or m.ende >= make_date(v_jahr, 1, 1))
      union
      select a.person_id from public.arbeitsdienst_abrechnungen a where a.jahr = v_jahr
    ), werte as (
      select k.person_id, a.person_id is not null as abgerechnet,
             coalesce(a.soll, private.arbeitsdienst_soll(k.person_id, v_jahr)) as soll,
             coalesce(a.ist, private.arbeitsdienst_ist(k.person_id, v_jahr)) as ist,
             a.betrag_cent as betrag_fest
      from kandidaten k
      left join public.arbeitsdienst_abrechnungen a on a.person_id = k.person_id and a.jahr = v_jahr
    )
    select w.person_id,
           btrim(coalesce(p.nachname, '') || ', ' || coalesce(p.vorname, ''), ', '),
           (select string_agg(distinct b.name, ', ' order by b.name)
              from public.mitgliedschaften m
              join public.beitragszuordnungen z on z.mitgliedschaft_id = m.id
              join public.beitragsarten b on b.id = z.beitragsart_id
             where m.person_id = w.person_id
               and z.gueltig_ab <= make_date(v_jahr, 12, 31)
               and (z.gueltig_bis is null or z.gueltig_bis >= make_date(v_jahr, 1, 1))),
           w.soll, w.ist, greatest(w.soll - w.ist, 0),
           (select count(*)::integer from public.arbeitsstunden s
             where s.person_id = w.person_id and s.tag between make_date(v_jahr, 1, 1) and make_date(v_jahr, 12, 31)),
           coalesce(w.betrag_fest, round(greatest(w.soll - w.ist, 0) * v_satz)::integer),
           w.abgerechnet,
           private.mitgliedschaft_am(w.person_id) is null
    from werte w
    join public.personen p on p.id = w.person_id
    where w.soll > 0 or w.abgerechnet
    order by greatest(w.soll - w.ist, 0) desc, 2;
end;
$$;

/**
 * Rechnet ein abgeschlossenes Jahr ab (7.4). Je Person mit Soll größer 0
 * ohne Abrechnung, auch ausgetretene und gesperrte: Betrag = fehlende
 * Stunden mal Stundensatz, gerundet; bei Betrag größer 0 eine Forderung,
 * fällig ab heute, mit der Mitgliedschaft im Jahr; dann die Zeile in
 * arbeitsdienst_abrechnungen. Ein Advisory-Lock je Jahr: Zwei Läufe
 * gleichzeitig rechnen nicht doppelt ab, der zweite findet die Zeilen.
 * Ein Sammeleintrag im Protokoll (arbeitsdienst_abgerechnet).
 *
 * Liefert die Zahl der Abrechnungen, der tatsächlich angelegten
 * Forderungen und ihre Summe.
 */
create function public.arbeitsdienst_abrechnen(p_jahr integer)
returns table (abgerechnet integer, forderungen integer, summe_cent integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_jetzt  integer := private.dieses_jahr();
  v_satz   integer := private.einstellung_zahl('arbeitsdienst.stundensatz_cent', 1500);
  v_p      uuid;
  v_soll   numeric;
  v_ist    numeric;
  v_fehlt  numeric;
  v_betrag integer;
  v_f      uuid;
  v_zeilen integer := 0;
  v_anzahl integer := 0;
  v_summe  integer := 0;
begin
  perform private.pruefe_volle_rechte();
  if p_jahr is null or p_jahr >= v_jetzt then
    raise exception 'Nur ein abgeschlossenes Jahr lässt sich abrechnen. Solange % läuft, können noch Stunden dazukommen.',
      coalesce(p_jahr, v_jetzt) using errcode = 'invalid_parameter_value';
  end if;

  perform private.arbeitsdienst_jahr_sperren(p_jahr);

  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'arbeitsdienst_abgerechnet', 'jahr', p_jahr)::text, true);

  for v_p in
    select distinct m.person_id
    from public.mitgliedschaften m
    where m.beginn <= make_date(p_jahr, 12, 31) and (m.ende is null or m.ende >= make_date(p_jahr, 1, 1))
      and not exists (select 1 from public.arbeitsdienst_abrechnungen a where a.person_id = m.person_id and a.jahr = p_jahr)
    order by m.person_id
  loop
    v_soll := private.arbeitsdienst_soll(v_p, p_jahr);
    continue when v_soll <= 0;
    v_ist := private.arbeitsdienst_ist(v_p, p_jahr);
    v_fehlt := greatest(v_soll - v_ist, 0);
    v_betrag := round(v_fehlt * v_satz)::integer;
    v_f := null;
    if v_betrag > 0 then
      v_f := private.forderung_anlegen(
        v_p, private.mitgliedschaft_im_jahr(v_p, p_jahr), 'arbeitsdienst', v_betrag,
        'Arbeitsdienst ' || p_jahr || ': ' || private.stunden_text(v_fehlt) || ' von '
          || private.stunden_text(v_soll) || ' Stunden nicht geleistet',
        p_jahr::text, private.heute());
      v_anzahl := v_anzahl + 1;
      v_summe := v_summe + v_betrag;
    end if;
    insert into public.arbeitsdienst_abrechnungen
      (person_id, jahr, soll, ist, stundensatz_cent, betrag_cent, forderung_id, abgerechnet_von)
    values (v_p, p_jahr, v_soll, v_ist, v_satz, v_betrag, v_f, private.handelnde_person());
    v_zeilen := v_zeilen + 1;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);

  -- Den Sammeleintrag beginnt der Trigger auf forderungen, aber nicht
  -- vollständig (Modus fremd: die eigene Forderung dessen, der abrechnet,
  -- fehlt). Zahl und Summe setzt die Abrechnung selbst, wie der
  -- Getränkemonat.
  if v_zeilen > 0 then
    update public.protokoll p
       set kennung = p.kennung || jsonb_build_object(
             'jahr', p_jahr, 'anzahl', v_anzahl, 'betrag_cent', v_summe, 'abrechnungen', v_zeilen,
             'txid', txid_current()::text || '/arbeitsdienst/' || p_jahr)
     where p.tabelle = 'forderungen' and p.aktion = 'ereignis' and p.ereignis = 'arbeitsdienst_abgerechnet'
       and p.kennung ->> 'txid' = txid_current()::text
       and p.geaendert_am = now();
    if not found then
      insert into public.protokoll (tabelle, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
      values ('forderungen', 'ereignis', 'arbeitsdienst_abgerechnet', '{}'::jsonb,
              jsonb_build_object('jahr', p_jahr, 'aktion', 'angelegt', 'anzahl', v_anzahl,
                                 'betrag_cent', v_summe, 'abrechnungen', v_zeilen,
                                 'txid', txid_current()::text || '/arbeitsdienst/' || p_jahr),
              private.handelnde_person(), private.anmeldung());
    end if;
  end if;

  return query select v_zeilen, v_anzahl, v_summe;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.5 Mitglieder
-- ---------------------------------------------------------------------------

/**
 * Der Arbeitsdienst der betroffenen Person im Jahr (Vorgabe: das laufende).
 * Ist das Jahr abgerechnet, die eingefrorenen Werte; sonst Soll und Ist von
 * jetzt und der Betrag, der mit dem Stundensatz von jetzt entstünde.
 * Verlangt eine Anmeldung, keine Mitgliedschaft: Auch wer ausgetreten ist,
 * sieht, was abgerechnet wird.
 */
create function public.mein_arbeitsdienst(p_jahr integer default null)
returns table (
  jahr         integer,
  soll         numeric,
  ist          numeric,
  fehlend      numeric,
  abgerechnet  boolean,
  betrag_cent  integer,
  forderung_id uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich  uuid := private.betroffene_person();
  v_jahr integer := coalesce(p_jahr, private.dieses_jahr());
  v_a    public.arbeitsdienst_abrechnungen;
  v_soll numeric;
  v_ist  numeric;
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  select * into v_a from public.arbeitsdienst_abrechnungen a where a.person_id = v_ich and a.jahr = v_jahr;
  if found then
    return query select v_jahr, v_a.soll, v_a.ist, greatest(v_a.soll - v_a.ist, 0), true, v_a.betrag_cent, v_a.forderung_id;
    return;
  end if;
  v_soll := private.arbeitsdienst_soll(v_ich, v_jahr);
  v_ist := private.arbeitsdienst_ist(v_ich, v_jahr);
  return query select v_jahr, v_soll, v_ist, greatest(v_soll - v_ist, 0), false,
                      round(greatest(v_soll - v_ist, 0) * private.einstellung_zahl('arbeitsdienst.stundensatz_cent', 1500))::integer,
                      null::uuid;
end;
$$;

/** Die Stunden der betroffenen Person, im Jahr oder (ohne Jahr) alle, neueste zuerst. */
create function public.meine_arbeitsstunden(p_jahr integer default null)
returns table (
  id               uuid,
  tag              date,
  stunden          numeric,
  beschreibung     text,
  veranstaltung_id uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.betroffene_person();
begin
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select s.id, s.tag, s.stunden, s.beschreibung, a.veranstaltung_id
    from public.arbeitsstunden s
    left join public.anmeldungen a on a.id = s.anmeldung_id
    where s.person_id = v_ich
      and (p_jahr is null or s.tag between make_date(p_jahr, 1, 1) and make_date(p_jahr, 12, 31))
    order by s.tag desc, s.angelegt_am desc;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.3 Pflichtstunden in der Übersicht der Beitragsarten (Entscheidung von
-- Lucas zu PR 226, Frage 2)
--
-- beitragsarten_uebersicht (20270101000900_beitraege.sql) liefert zusätzlich
-- die Regel des Arbeitsdiensts, die im Jahr der Übersicht gilt, und die
-- nächste künftige. Die übrigen Spalten bleiben, wie sie sind. Der
-- Rückgabetyp wächst, deshalb drop und create statt create or replace.
-- Gepflegt wird weiter nur über arbeitsdienst_regel_speichern und
-- arbeitsdienst_regel_entfernen.
-- ---------------------------------------------------------------------------
drop function public.beitragsarten_uebersicht(integer);

create function public.beitragsarten_uebersicht(p_jahr integer)
returns table (
  id uuid, code text, name text, beschreibung text, gemeinschaft public.gemeinschaftsart,
  alter_hoechstens integer, laufzeit_jahre integer, nachfolge_id uuid, nachfolge_name text,
  im_antrag boolean, aktiv boolean, reihenfolge integer,
  preis_cent integer, preis_ab_jahr integer, naechster_preis_cent integer, naechster_preis_ab_jahr integer,
  staffel jsonb, zuordnungen integer,
  pflichtstunden numeric, pflichtstunden_erstes_jahr numeric, arbeitsdienst_gueltig_ab_jahr integer,
  arbeitsdienst_naechste jsonb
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
               and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)),
           rj.pflichtstunden, rj.pflichtstunden_erstes_jahr, rj.gueltig_ab_jahr,
           case when rs.gueltig_ab_jahr is not null then
             jsonb_build_object('pflichtstunden', rs.pflichtstunden,
                                'pflichtstunden_erstes_jahr', rs.pflichtstunden_erstes_jahr,
                                'arbeitsdienst_gueltig_ab_jahr', rs.gueltig_ab_jahr) end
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
    left join lateral (
      select r.pflichtstunden, r.pflichtstunden_erstes_jahr, r.gueltig_ab_jahr from public.arbeitsdienst_regeln r
      where r.beitragsart_id = a.id and r.gueltig_ab_jahr <= v_jahr
      order by r.gueltig_ab_jahr desc limit 1) rj on true
    left join lateral (
      select r.pflichtstunden, r.pflichtstunden_erstes_jahr, r.gueltig_ab_jahr from public.arbeitsdienst_regeln r
      where r.beitragsart_id = a.id and r.gueltig_ab_jahr > v_jahr
      order by r.gueltig_ab_jahr limit 1) rs on true
    order by a.reihenfolge, a.name;
end;
$$;

revoke execute on function public.beitragsarten_uebersicht(integer) from public, anon;
grant execute on function public.beitragsarten_uebersicht(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- 8. Austritt und Konto löschen
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Die einzige Stelle, die einen Austritt abarbeitet.
 *
 * Paket 2: Rollen löschen, Nachricht an die Person, austritt_vollzogen_am.
 * Paket 3: Beitragszuordnungen enden mit der Mitgliedschaft, eine
 * Beitragsgemeinschaft löst sich zum Ende auf (der Partner zahlt ab dem
 * nächsten 01.01. die Nachfolge), und steht der Schlüssel auf ja, entsteht
 * immer der Hinweis zum Pfand (zurückzahlen oder zurückfordern), eine
 * unbezahlte Pfandforderung wird storniert; der Schlüssel bleibt bis zum
 * Abhaken auf ja.
 * Paket 5: Künftige eigene Buchungen werden storniert, die Mitspieler
 * erfahren es; aus künftigen fremden Buchungen wird die Person ausgetragen,
 * der Bucher erfährt es. Vergangene Belegungen bleiben unberührt.
 * Paket 7: Von allen künftigen, nicht abgesagten Veranstaltungen wird die
 * Person abgemeldet (angemeldet und wartend), danach rückt nach, wer
 * nachrücken kann. Vor dem Schluss gibt es keine Gebühr; nach dem Schluss
 * bleibt sie, wie bei der Abmeldung durch das Mitglied (steht der Lauf noch
 * aus, holt private.veranstaltung_gebuehren_nachholen sie nach). Bestätigte Stunden
 * und vergangene Anmeldungen bleiben.
 *
 * Der Austritt sperrt nicht, löscht keine Anmeldung, widerruft kein Mandat
 * und beendet weder Vertretungen noch die Rolle als Zahler.
 */
create or replace function private.austritt_vollziehen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m     public.mitgliedschaften;
  v_b     record;
  v_name  text;
  v_anm   uuid;
  v_stand public.anmeldestand;
begin
  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found or v_m.austritt_vollzogen_am is not null then
    return;
  end if;

  delete from public.rollen r where r.person_id = v_m.person_id;

  -- Paket 3: Beitragsgemeinschaft zum Ende der Mitgliedschaft auflösen.
  if v_m.beitragsgemeinschaft_id is not null and v_m.ende is not null then
    perform private.beitragsgemeinschaft_aufloesen(v_m.beitragsgemeinschaft_id, v_m.ende);
  end if;

  -- Paket 3: Die Zuordnungen enden mit der Mitgliedschaft. Was erst danach
  -- beginnen sollte, entfällt. Beiträge für Jahre nach dem Ende, die der
  -- Lauf schon erzeugt hat (Ende rückwirkend eingetragen), werden storniert.
  if v_m.ende is not null then
    perform private.forderung_stornieren(f.id, 'Austritt')
    from public.forderungen f
    where f.mitgliedschaft_id = v_m.id and f.art = 'beitrag' and f.storniert_am is null
      and f.zeitraum ~ '^[0-9]{4}$' and f.zeitraum::integer > extract(year from v_m.ende)::integer
      and not private.forderung_bezahlt(f.id);
    delete from public.beitragszuordnungen z
     where z.mitgliedschaft_id = v_m.id and z.gueltig_ab > v_m.ende;
    update public.beitragszuordnungen z set gueltig_bis = v_m.ende
     where z.mitgliedschaft_id = v_m.id and (z.gueltig_bis is null or z.gueltig_bis > v_m.ende);
  end if;

  -- Paket 3: Schlüssel. Er bleibt bis zum Abhaken auf ja.
  if v_m.schluessel then
    perform private.pfand_zurueck(v_m.id, 'Austritt', true);
  end if;

  -- Paket 5: künftige eigene Buchungen stornieren. Die Person selbst
  -- bekommt keine Storno-Nachricht, sie erfährt vom Austritt.
  v_name := private.person_name(v_m.person_id);
  for v_b in
    select b.id from public.belegungen b
    where b.person_id = v_m.person_id and b.sorte = 'buchung' and b.storniert_am is null and lower(b.zeit) > now()
    order by lower(b.zeit)
    for update
  loop
    perform private.belegung_stornieren(v_b.id, 'Mitgliedschaft beendet',
      format('Die Buchung am %s ist storniert, weil %s nicht mehr Mitglied ist.', private.belegung_text(v_b.id), v_name),
      v_m.person_id);
  end loop;

  -- Paket 5: aus künftigen fremden Buchungen austragen; die Buchung bleibt.
  for v_b in
    select b.id, b.person_id from public.belegungen b
    where b.storniert_am is null and lower(b.zeit) > now() and b.person_id is distinct from v_m.person_id
      and exists (select 1 from public.mitspieler m where m.belegung_id = b.id and m.person_id = v_m.person_id)
    order by lower(b.zeit)
    for update of b
  loop
    delete from public.mitspieler m where m.belegung_id = v_b.id and m.person_id = v_m.person_id;
    perform private.belegung_melden(v_b.id, v_b.person_id, 'mitspieler_weg', 'Ein Mitspieler fällt weg',
      format('%s spielt am %s nicht mit.', v_name, private.belegung_text(v_b.id)));
  end loop;

  -- Paket 7: von künftigen Veranstaltungen abmelden, dann nachrücken lassen.
  -- Die Gebühr bleibt, wie sie ist (vor dem Schluss gibt es keine).
  -- Erst die Veranstaltung sperren, dann den Stand lesen.
  for v_b in
    select a.veranstaltung_id
    from public.anmeldungen a
    join public.veranstaltungen v on v.id = a.veranstaltung_id
    where a.person_id = v_m.person_id and a.stand in ('angemeldet', 'wartend')
      and v.stand <> 'abgesagt' and v.beginn > now()
    order by v.beginn, a.veranstaltung_id
  loop
    perform 1 from public.veranstaltungen v where v.id = v_b.veranstaltung_id for update;
    v_anm := null;
    select a.id, a.stand into v_anm, v_stand from public.anmeldungen a
     where a.veranstaltung_id = v_b.veranstaltung_id and a.person_id = v_m.person_id
       and a.stand in ('angemeldet', 'wartend');
    continue when v_anm is null;
    perform private.veranstaltung_gebuehren_nachholen(v_b.veranstaltung_id);
    update public.anmeldungen
       set stand = 'abgemeldet', abgemeldet_am = now(), wartend_seit = null
     where id = v_anm;
    if v_stand = 'angemeldet' then
      perform private.veranstaltung_nachruecken(v_b.veranstaltung_id);
    end if;
  end loop;

  -- Nur bei frischen Austritten eine Nachricht. Liegt das Ende lange zurück
  -- (Altdaten, nachgetragenes Ende), wird still vollzogen.
  if v_m.ende >= private.heute() - 7 then
    perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'austritt', 'Mitgliedschaft beendet',
      format('Deine Mitgliedschaft endete am %s. Dein Konto bleibt: Deine Daten und deine Abrechnung erreichst du weiter.',
             to_char(v_m.ende, 'DD.MM.YYYY')));
  end if;

  update public.mitgliedschaften set austritt_vollzogen_am = now() where id = v_m.id;
end;
$$;

/**
 * Die Jahre, in denen die Person ein Soll größer 0, fehlende Stunden und
 * keine Abrechnung hat, bis zum laufenden Jahr.
 */
create function private.arbeitsdienst_offene_jahre(p_person uuid)
returns integer[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(j order by j), '{}')
  from generate_series(
         (select min(extract(year from m.beginn))::integer from public.mitgliedschaften m where m.person_id = p_person),
         private.dieses_jahr()) j
  where not private.arbeitsdienst_abgerechnet(p_person, j)
    and private.arbeitsdienst_soll(p_person, j) > private.arbeitsdienst_ist(p_person, j);
$$;

/** Paket 4 und 6, dazu der Arbeitsdienst (Paket 7, 8). */
create or replace function private.konto_loeschen_hindernisse(p_person uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select array_remove(array[
    case when private.hat_mitgliedschaft_ab_heute(p_person)
         then 'Die Mitgliedschaft läuft noch. Bitte zuerst kündigen.' end,
    case when exists (select 1 from public.vertretungen v
                       where v.vertreter_id = p_person and v.beendet_am is null
                         and private.heute() < v.gueltig_bis)
         then 'Du vertrittst noch jemanden.' end,
    case when exists (select 1 from public.mitgliedschaften m
                       where m.zahler_id = p_person and m.austritt_vollzogen_am is null)
         then 'Du zahlst noch für jemanden.' end,
    case when exists (select 1 from public.mitgliedsantraege a
                       where a.antragsteller_id = p_person and a.offen)
         then 'Es ist noch ein Antrag offen.' end,
    -- Paket 4: offene Forderungen der Person oder solche, die sie zahlt, auch
    -- in einer laufenden Lastschrift. Dass sie Zahler einer laufenden oder
    -- künftigen Mitgliedschaft ist, verhindert schon "Du zahlst noch für
    -- jemanden." (nicht vollzogener Austritt schließt beides ein).
    case when exists (select 1 from public.forderungen f
                       where f.storniert_am is null
                         and (f.person_id = p_person or private.forderung_zahler(f.id) = p_person)
                         and private.forderung_stand(f.id) in ('offen', 'ruecklaeufer', 'zur_klaerung', 'angekuendigt', 'im_einzug'))
           or exists (select 1 from public.lastschriften l
                       where l.zahler_id = p_person and l.stand in ('geplant', 'eingereicht'))
         then 'Es sind noch Forderungen offen.' end,
    -- Paket 6: Sonst entstünde später eine Forderung an eine anonymisierte
    -- Person.
    case when exists (select 1 from public.entnahmen e
                       where e.person_id = p_person and e.storniert_am is null and e.forderung_id is null)
         then 'Deine Getränke aus diesem Monat sind noch nicht abgerechnet. Das Konto lässt sich löschen, sobald sie bezahlt sind.' end,
    -- Paket 7: dasselbe für den Arbeitsdienst.
    case when cardinality(private.arbeitsdienst_offene_jahre(p_person)) > 0
         then format('Der Arbeitsdienst für %s ist noch nicht abgerechnet.',
                     array_to_string(private.arbeitsdienst_offene_jahre(p_person), ', ')) end
  ], null);
$$;

-- ---------------------------------------------------------------------------
-- 2.8 Sichtbarkeit
-- ---------------------------------------------------------------------------

grant select on public.arbeitsdienst_regeln to authenticated;
create policy arbeitsdienst_regeln_lesen on public.arbeitsdienst_regeln
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.hat_volle_rechte()));

grant select on public.arbeitsstunden to authenticated;
create policy arbeitsstunden_lesen on public.arbeitsstunden
  for select to authenticated
  using (person_id = (select private.betroffene_person())
         or (select private.hat_volle_rechte())
         or (select private.darf_plaetze()));

grant select on public.arbeitsdienst_abrechnungen to authenticated;
create policy arbeitsdienst_abrechnungen_lesen on public.arbeitsdienst_abrechnungen
  for select to authenticated
  using (person_id = (select private.betroffene_person()) or (select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------

revoke execute on function
  private.arbeitsdienst_abrechnung_schuetzen(),
  private.stunden_text(numeric),
  private.arbeitsdienst_soll(uuid, integer),
  private.arbeitsdienst_ist(uuid, integer),
  private.arbeitsdienst_abgerechnet(uuid, integer),
  private.mitgliedschaft_im_jahr(uuid, integer),
  private.dieses_jahr(),
  private.arbeitsdienst_jahr_sperren(integer),
  private.arbeitsdienst_regel_pruefen(integer),
  private.arbeitsdienst_offene_jahre(uuid)
from public, anon, authenticated;

revoke execute on function
  public.arbeitseinsatz_bestaetigen(uuid, numeric),
  public.arbeitseinsatz_bestaetigung_zuruecknehmen(uuid),
  public.arbeitseinsatz_nachtragen(uuid, uuid, numeric),
  public.arbeitseinsaetze(integer),
  public.arbeitsstunden_eintragen(uuid, numeric, date, text),
  public.arbeitsstunden_loeschen(uuid),
  public.arbeitsdienst_regel_speichern(uuid, integer, numeric, numeric),
  public.arbeitsdienst_regel_entfernen(uuid, integer),
  public.arbeitsdienst_uebersicht(integer),
  public.arbeitsdienst_abrechnen(integer),
  public.mein_arbeitsdienst(integer),
  public.meine_arbeitsstunden(integer)
from public, anon;

grant execute on function
  public.arbeitseinsatz_bestaetigen(uuid, numeric),
  public.arbeitseinsatz_bestaetigung_zuruecknehmen(uuid),
  public.arbeitseinsatz_nachtragen(uuid, uuid, numeric),
  public.arbeitseinsaetze(integer),
  public.arbeitsstunden_eintragen(uuid, numeric, date, text),
  public.arbeitsstunden_loeschen(uuid),
  public.arbeitsdienst_regel_speichern(uuid, integer, numeric, numeric),
  public.arbeitsdienst_regel_entfernen(uuid, integer),
  public.arbeitsdienst_uebersicht(integer),
  public.arbeitsdienst_abrechnen(integer),
  public.mein_arbeitsdienst(integer),
  public.meine_arbeitsstunden(integer)
to authenticated;
