-- ===========================================================================
-- Stand der Forderungen mengenweise
--
-- Was: Die Regel für den Stand einer Forderung steht jetzt in der View
-- private.forderungen_mit_stand. private.forderung_stand(id) und
-- private.forderung_einziehbar(id) lesen aus ihr, die Listen und Läufe lesen
-- sie direkt: einzug_gruppen (Vorschau, Einzug, Monatslauf), ohne_mandat,
-- forderungen_uebersicht, forderungen_summen, monatslauf_erinnerung,
-- braucht_mandat, meine_forderungen und getraenkemonate. einzug_anlegen holt
-- die Gruppen nur noch einmal.
--
-- Warum: Die Listen riefen den Stand je Forderung als Funktion auf, meist in
-- einer zweiten Funktion verschachtelt. Postgres plante die Abfrage dann je
-- Zeile neu: 1 bis 2 ms, auch für längst bezahlte Forderungen. Mit den
-- Forderungen von drei Jahren brachen Verwaltungs-Startseite, Finanzen,
-- Mitgliederliste und "Einzug ankündigen" nach 8 s ab (statement_timeout).
--
-- Regeln, Signaturen, Ergebnisse und Rechte bleiben gleich. Neu ist nur, dass
-- bei Gleichstand die id die Reihenfolge festlegt; vorher war sie zufällig.
-- Der Trigger lastschrift_posten_einziehbar prüft weiter jeden Posten einzeln
-- unter Sperre. Was selbst "for update" sperrt, liest weiter die Tabelle und
-- ruft private.forderung_stand auf; auf die View geht "for update" nicht.
--
-- Abwärtskompatibel: nur create or replace mit gleicher Signatur und eine
-- neue View ohne Rechte für die Clients.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Die View
-- ---------------------------------------------------------------------------

/*
 * DIE EINZIGE STELLE, die den Stand einer Forderung kennt (Spezifikation 3).
 * Die erste zutreffende Zeile gilt.
 *
 * laufend: die geplante oder eingereichte Lastschrift, höchstens eine
 * (lastschrift_posten_forderung_gilt). Eine Bedingung auf id, person_id, art,
 * zeitraum oder faellig_ab wirkt schon vor dem Gruppieren: Eine einzelne
 * Forderung liest nur ihre eigenen Zahlungen. Was niemand abfragt (zeile),
 * kostet nichts.
 */
create view private.forderungen_mit_stand as
select s.id, s.person_id, s.art, s.zeitraum, s.betrag_cent, s.faellig_ab, s.angelegt_am, s.storniert_am, s.stand,
       -- Einziehbar: Stand offen oder Rückläufer, und fällig.
       s.stand in ('offen', 'ruecklaeufer') and s.faellig_ab <= (select private.heute()) as einziehbar,
       -- Eine Zeile wie in 8.1 für meine_forderungen, forderungen_uebersicht und forderung_akte.
       jsonb_build_object(
         'id', s.id,
         'person_id', s.person_id,
         'person', s.vorname,
         'art', s.art,
         'zeitraum', s.zeitraum,
         'bezeichnung', s.bezeichnung,
         'betrag_cent', s.betrag_cent,
         'faellig_ab', s.faellig_ab,
         'stand', s.stand,
         'storno_grund', s.storno_grund,
         'einzugstag', s.einzugstag) as zeile
from (
  select f.*, p.vorname, e.einzugstag,
         case
           when f.storniert_am is not null then 'storniert'
           when f.erlassen_cent = f.betrag_cent then 'erlassen'
           when f.gezahlt_cent = f.betrag_cent then 'bezahlt'
           when laufend.stand = 'eingereicht' then 'im_einzug'
           when laufend.stand = 'geplant' then 'angekuendigt'
           -- Die jüngste Rückgabe zählt.
           else coalesce((
             select case
                      when g.folge = 'melden' and g.aufloesung is null then 'zur_klaerung'
                      when g.folge = 'erneut' or (g.folge = 'melden' and g.aufloesung = 'erneut') then 'ruecklaeufer'
                    end
             from public.rueckgaben g
             join public.lastschrift_posten x on x.lastschrift_id = g.lastschrift_id
             where x.forderung_id = f.id and not x.herausgenommen
             order by g.angelegt_am desc, g.id desc
             limit 1), 'offen')
         end as stand
  from (
    select o.id, o.person_id, o.art, o.zeitraum, o.bezeichnung, o.betrag_cent, o.faellig_ab, o.angelegt_am,
           o.storniert_am, o.storno_grund,
           coalesce(sum(z.betrag_cent), 0) as gezahlt_cent,
           coalesce(sum(z.betrag_cent) filter (where z.weg = 'erlass'), 0) as erlassen_cent
    from public.forderungen o
    left join public.zahlungen z on z.forderung_id = o.id
    group by o.id
  ) f
  left join public.lastschrift_posten y on y.forderung_id = f.id and y.gilt
  left join public.lastschriften laufend on laufend.id = y.lastschrift_id and laufend.stand in ('geplant', 'eingereicht')
  left join public.einzuege e on e.id = laufend.einzug_id
  left join public.personen p on p.id = f.person_id
) s;

comment on view private.forderungen_mit_stand is
  'Forderungen mit ihrem berechneten Stand. Nur für Funktionen mit eigener Rechteprüfung: Die View umgeht RLS.';

revoke all on private.forderungen_mit_stand from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Eine einzelne Forderung
--
-- plpgsql statt sql: Der Plan bleibt in der Sitzung liegen. Eine SQL-Funktion
-- plant neu, sobald eine andere Funktion sie je Zeile aufruft.
-- ---------------------------------------------------------------------------

/** Stand einer Forderung. Die Regel steht in private.forderungen_mit_stand. */
create or replace function private.forderung_stand(p_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return (select f.stand from private.forderungen_mit_stand f where f.id = p_id);
end;
$$;

/** Einziehbar: Stand offen oder Rückläufer, und fällig. */
create or replace function private.forderung_einziehbar(p_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce((select f.einziehbar from private.forderungen_mit_stand f where f.id = p_id), false);
end;
$$;

/** Eine Zeile wie in 8.1: Person, Art, Zeitraum, Bezeichnung, Betrag, fällig ab, Stand, Storno-Grund, Einzugstag. */
create or replace function private.forderung_zeile(p_forderung uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return (select f.zeile from private.forderungen_mit_stand f where f.id = p_forderung);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Mandat, Einzug und Monatslauf
-- ---------------------------------------------------------------------------

/**
 * Braucht die Person ein Mandat? Sie hat eine laufende oder künftige
 * Mitgliedschaft oder eigene einziehbare Forderungen. Jede Person zahlt über
 * ihr eigenes Mandat, das Konto darf auch jemand anderem gehören.
 */
create or replace function private.braucht_mandat(p_person uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.mitgliedschaften m
              where m.person_id = p_person
                and (m.ende is null or m.ende >= private.heute())) then
    return true;
  end if;
  return exists (select 1 from private.forderungen_mit_stand f
                  where f.person_id = p_person and f.einziehbar);
end;
$$;

/**
 * Je Person die einziehbaren Forderungen (auf Wunsch nur bestimmter Arten)
 * und ob für sie eine Lastschrift entsteht. grund leer heißt: wird
 * eingezogen. Der Mindestbetrag gilt je Person.
 */
create or replace function private.einzug_gruppen(p_einzugstag date, p_arten public.forderungsart[])
returns table (person_id uuid, forderungen uuid[], anzahl integer, summe_cent bigint,
               mandat_id uuid, grund text)
language sql
stable
security definer
set search_path = ''
as $$
  with g as (
    select f.person_id, array_agg(f.id order by f.id) as forderungen,
           count(*)::integer as anzahl, sum(f.betrag_cent) as summe
    from private.forderungen_mit_stand f
    where f.einziehbar
      and (coalesce(cardinality(p_arten), 0) = 0 or f.art = any (p_arten))
    group by f.person_id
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
  order by private.person_name(g.person_id), g.person_id;
$$;

/**
 * Legt einen Einzug an (6.2), von Hand und vom Monatslauf genutzt. Entsteht
 * keine Lastschrift, entsteht kein Einzug: von Hand mit Meldung, automatisch
 * mit null.
 */
create or replace function private.einzug_anlegen(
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

  for v_g in select * from private.einzug_gruppen(p_einzugstag, p_arten) g where g.grund is null loop
    -- Der Einzug entsteht mit der ersten Lastschrift.
    if v_e is null then
      insert into public.einzuege (einzugstag, bezeichnung, automatisch, arten, angelegt_von)
      values (p_einzugstag, v_bez, coalesce(p_automatisch, false), coalesce(p_arten, '{}'),
              case when not coalesce(p_automatisch, false) then private.handelnde_person() end)
      returning id into v_e;

      perform set_config('tcm.protokoll_sammel',
        jsonb_build_object('ereignis', 'einzug_angelegt', 'einzug_id', v_e)::text, true);
    end if;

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

  if v_e is null then
    if p_automatisch then
      return null;
    end if;
    raise exception 'Es gibt nichts einzuziehen. Die Gründe stehen in der Vorschau.' using errcode = 'no_data_found';
  end if;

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

/**
 * Schritt 4 des Monatslaufs: Erinnerung "ohne Mandat" an jede Person mit
 * einziehbaren Forderungen und ohne gültiges Mandat, auch an ein Kind;
 * nicht bei gesperrtem Mandat, und höchstens einmal im Monat.
 */
create or replace function private.monatslauf_erinnerung(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_z      record;
  v_anzahl integer := 0;
begin
  for v_z in
    with x as materialized (
      -- Materialisiert: sonst sucht Postgres das Mandat je Forderung statt je Person.
      select f.person_id, sum(f.betrag_cent) as summe
      from private.forderungen_mit_stand f
      where f.einziehbar
      group by f.person_id
    )
    select x.person_id, x.summe
    from x
    join public.personen p on p.id = x.person_id and p.geloescht_am is null
    where private.gueltiges_mandat(x.person_id, private.heute()) is null
      and not exists (select 1 from public.mandate m where m.person_id = x.person_id and m.stand = 'gesperrt')
      and not exists (select 1 from public.benachrichtigungen b
                       where b.empfaenger_id = x.person_id and b.art = 'mandat_fehlt'
                         and b.angelegt_am >= date_trunc('month', p_stichtag::timestamp) at time zone 'Europe/Berlin')
    order by x.person_id
  loop
    perform private.benachrichtigen(v_z.person_id, v_z.person_id, 'mandat_fehlt', 'SEPA-Mandat fehlt',
      format('Für %s Euro fehlt uns dein SEPA-Mandat. Bitte hinterlege es in deinem Konto.', private.betrag_text(v_z.summe)));
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Lesen
--
-- force_custom_plan bei den beiden Funktionen mit wahlfreien Filtern: Ein Plan
-- für alle Filter zugleich schätzt eine Zeile, wo tausende kommen, und ist
-- doppelt so langsam.
-- ---------------------------------------------------------------------------

/** Forderungen der handelnden Person (8.1). */
create or replace function public.meine_forderungen()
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

  return coalesce((
    select jsonb_agg(f.zeile order by f.faellig_ab desc, f.angelegt_am desc, f.id)
    from private.forderungen_mit_stand f
    where f.person_id = v_ich), '[]'::jsonb);
end;
$$;

/** Übersicht der Forderungen für die Verwaltung (8.2). */
create or replace function public.forderungen_uebersicht(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = 'force_custom_plan'
as $$
declare
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_schl   text;
  v_stand  text;
  v_art    public.forderungsart;
  v_person uuid;
  v_zeit   text;
  v_grenze integer;
begin
  perform private.pruefe_volle_rechte();
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'Der Filter ist kein Objekt.' using errcode = 'invalid_parameter_value';
  end if;
  for v_schl in select jsonb_object_keys(v_filter) loop
    if v_schl not in ('stand', 'art', 'person_id', 'zeitraum', 'grenze') then
      raise exception 'Unbekannter Filter: %.', v_schl using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  begin
    v_stand  := v_filter ->> 'stand';
    v_art    := (v_filter ->> 'art')::public.forderungsart;
    v_person := (v_filter ->> 'person_id')::uuid;
    v_zeit   := v_filter ->> 'zeitraum';
    v_grenze := least(greatest(coalesce((v_filter ->> 'grenze')::integer, 500), 1), 5000);
  exception when invalid_text_representation or numeric_value_out_of_range then
    raise exception 'Ein Filter ist ungültig.' using errcode = 'invalid_parameter_value';
  end;

  return coalesce((
    with x as (
      select f.id, f.person_id, f.faellig_ab, f.angelegt_am, f.zeile
      from private.forderungen_mit_stand f
      where (v_art is null or f.art = v_art)
        and (v_person is null or f.person_id = v_person)
        and (v_zeit is null or f.zeitraum = v_zeit)
        and (v_stand is null or f.stand = v_stand)
      order by f.faellig_ab desc, f.angelegt_am desc, f.id
      limit v_grenze
    ), p as materialized (
      -- Name und Mandat einmal je Person, nicht je Forderung.
      select q.person_id, private.person_name(q.person_id) as name,
             private.gueltiges_mandat(q.person_id, private.heute()) is not null as hat_mandat
      from (select distinct x.person_id from x) q
    )
    select jsonb_agg(x.zeile || jsonb_build_object('person', p.name, 'hat_mandat', p.hat_mandat)
                     order by x.faellig_ab desc, x.angelegt_am desc, x.id)
    from x join p on p.person_id = x.person_id), '[]'::jsonb);
end;
$$;

/**
 * Summen der Forderungen je Stand, für die Kennzahlen der Verwaltung
 * (Finanzen, Start, Akte). Bisher addierte das Web bis zu 5000 Zeilen von
 * forderungen_uebersicht selbst. Filter wie dort: art, person_id, zeitraum;
 * dazu jahr (Jahr der Fälligkeit). Je Stand: Anzahl, Summe und wie viele
 * davon einer Person ohne gültiges Mandat gehören.
 * Ein Stand ohne Forderung fehlt in der Liste. Nur volle Rechte.
 */
create or replace function public.forderungen_summen(p_filter jsonb default '{}'::jsonb)
returns table (
  stand       text,
  anzahl      integer,
  summe_cent  bigint,
  ohne_mandat integer
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = 'force_custom_plan'
as $$
declare
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_schl   text;
  v_art    public.forderungsart;
  v_person uuid;
  v_zeit   text;
  v_jahr   integer;
begin
  perform private.pruefe_volle_rechte();
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'Der Filter ist kein Objekt.' using errcode = 'invalid_parameter_value';
  end if;
  for v_schl in select jsonb_object_keys(v_filter) loop
    if v_schl not in ('art', 'person_id', 'zeitraum', 'jahr') then
      raise exception 'Unbekannter Filter: %.', v_schl using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  begin
    v_art    := (v_filter ->> 'art')::public.forderungsart;
    v_person := (v_filter ->> 'person_id')::uuid;
    v_zeit   := v_filter ->> 'zeitraum';
    v_jahr   := (v_filter ->> 'jahr')::integer;
  exception when invalid_text_representation or numeric_value_out_of_range then
    raise exception 'Ein Filter ist ungültig.' using errcode = 'invalid_parameter_value';
  end;

  return query
    select x.stand, sum(x.n)::integer, sum(x.summe)::bigint,
           coalesce(sum(x.n) filter (where private.gueltiges_mandat(x.person_id, private.heute()) is null), 0)::integer
    from (
      -- Erst je Person zählen, dann das Mandat einmal je Person nachsehen.
      select f.stand, f.person_id, count(*) as n, sum(f.betrag_cent) as summe
      from private.forderungen_mit_stand f
      where (v_art is null or f.art = v_art)
        and (v_person is null or f.person_id = v_person)
        and (v_zeit is null or f.zeitraum = v_zeit)
        and (v_jahr is null or extract(year from f.faellig_ab)::integer = v_jahr)
      group by f.stand, f.person_id
    ) x
    group by x.stand
    order by x.stand;
end;
$$;

/** Je Person ohne gültiges Mandat mit einziehbaren Forderungen (8.2). */
create or replace function public.ohne_mandat()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return coalesce((
    with x as materialized (
      -- Materialisiert: sonst sucht Postgres das Mandat je Forderung statt je Person.
      select f.person_id, sum(f.betrag_cent) as summe, count(*)::integer as anzahl, min(f.faellig_ab) as aelteste
      from private.forderungen_mit_stand f
      where f.einziehbar
      group by f.person_id
    ), n as materialized (
      select x.*, private.person_name(x.person_id) as name
      from x
      where private.gueltiges_mandat(x.person_id, private.heute()) is null
    )
    select jsonb_agg(jsonb_build_object(
             'person_id', n.person_id, 'name', n.name, 'summe_cent', n.summe, 'anzahl', n.anzahl,
             'aelteste_faelligkeit', n.aelteste,
             'mandat', coalesce((select m.stand::text from public.mandate m where m.person_id = n.person_id
                                 order by (m.stand in ('aktiv', 'gesperrt')) desc, m.angelegt_am desc, m.id limit 1), 'keins'))
           order by n.name, n.person_id)
    from n), '[]'::jsonb);
end;
$$;

/**
 * Je Monat, neueste zuerst: abgerechnete Monate und offene mit Entnahmen.
 * Die Forderungen findet sie über entnahmen.forderung_id. Offen heißt Stand
 * offen, ruecklaeufer oder zur_klaerung nach Teil 4.
 */
create or replace function public.getraenkemonate(p_anzahl integer default 12)
returns table (
  monat          date,
  abgerechnet_am timestamptz,
  entnahmen      integer,
  personen       integer,
  summe_cent     integer,
  forderungen    integer,
  offen          integer,
  offen_cent     integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    with monate as (
      -- Die Entnahmen einmal lesen, nicht je Monat und Zahl.
      select coalesce(e.m, a.monat) as m, a.abgerechnet_am, e.anzahl, e.personen, e.summe
      from (select n.monat as m,
                   count(*) filter (where n.storniert_am is null) as anzahl,
                   count(distinct n.person_id) filter (where n.storniert_am is null) as personen,
                   sum(n.summe_cent) filter (where n.storniert_am is null) as summe
            from public.entnahmen n group by n.monat) e
      full join public.abrechnungsmonate a on a.monat = e.m
      order by 1 desc
      limit greatest(coalesce(p_anzahl, 12), 1)
    ), je_monat as (
      select fm.m,
             count(*) filter (where f.storniert_am is null) as anzahl,
             count(*) filter (where f.stand in ('offen', 'ruecklaeufer', 'zur_klaerung')) as offen,
             sum(f.betrag_cent) filter (where f.stand in ('offen', 'ruecklaeufer', 'zur_klaerung')) as offen_cent
      from (select distinct n.monat as m, n.forderung_id as f
            from public.entnahmen n
            where n.forderung_id is not null and n.monat in (select monate.m from monate)) fm
      join private.forderungen_mit_stand f on f.id = fm.f
      group by fm.m
    )
    select x.m, x.abgerechnet_am,
           coalesce(x.anzahl, 0)::integer, coalesce(x.personen, 0)::integer, coalesce(x.summe, 0)::integer,
           coalesce(j.anzahl, 0)::integer, coalesce(j.offen, 0)::integer, coalesce(j.offen_cent, 0)::integer
    from monate x
    left join je_monat j on j.m = x.m
    order by x.m desc;
end;
$$;
