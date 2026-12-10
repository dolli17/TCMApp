-- ===========================================================================
-- Umbau Teil 21: Zweite Sammel-Migration
--
-- Spezifikation: docs/umbau/21-sammel-2.md, Abschnitt 2. Gesammelt aus den
-- Entscheidungen von Lucas vom 10.12.2026 (Fragen aus den PRs #245 bis #254).
--
--   S1   Wiederaufnahme: neu mitgliedschaft_anlegen. Eine neue Mitgliedschaft
--        mit neuer Nummer an einer Person ohne laufende oder künftige; das
--        Onboarding ist danach wieder offen. Zustimmungen zu Rechtstexten
--        für Mitglieder, die bis zum Ende einer früheren Mitgliedschaft
--        erteilt wurden, zählen nicht mehr (private.offene_rechtstexte,
--        neu private.zustimmung_gilt_ab); rechtstexte_zustimmen erneuert sie.
--   S2   Kinderzugang pausieren: neu kinderzugang_pausieren(p_person_id, …)
--        für den Vertreter (und volle Rechte), mit derselben Logik wie
--        kind_zugang_pausieren (neu private.zugang_pausieren);
--        mein_profil liefert zugang_pausiert_am
--   S3   personen_uebersicht: Filter ohne_mandat
--   S4   neu forderungen_summen: Anzahl und Summe je Stand für Finanzen und
--        Akte
--   S5   Arbeitsstunden nur in ganzen Stunden ab 1 (neu
--        private.stunden_pruefen): arbeitsstunden_eintragen,
--        arbeitseinsatz_bestaetigen (und darüber arbeitseinsatz_nachtragen),
--        veranstaltung_speichern
--   S6   neu zugang_versand_gescheitert: member-login setzt eingeladen_am
--        zurück und hält den gescheiterten Versand im Protokoll fest
--   S7   mein_beitrag: zahler mit Stand des Mandats (neu private.zahler_angabe)
--   S8   mein_onboarding: kein Schritt mandat für vertretene oder
--        minderjährige Personen
--   S9   getraenkekarte: storno_minuten
--   S10  neu sperrungen_uebersicht, belegungsarten_uebersicht,
--        arbeitsstunden_verwaltung; arbeitsdienst_uebersicht liefert
--        stundensatz_cent
--   S11  tagesplan: Mitspieler in fester Reihenfolge
--   S12  Meldungen mit deutschen Anführungszeichen („…“ statt "…")
--
-- Abwärtskompatibel: Neue RPCs und neue Felder in jsonb-Antworten. Zwei
-- Rückgabetypen bekommen eine Spalte dazu (getraenkekarte,
-- arbeitsdienst_uebersicht): drop und neu anlegen, Rechte wie zuvor. Alte
-- Clients lesen die Spalten, die sie kennen. Geänderte Sätze ändern nur den
-- Wortlaut von Meldungen. create or replace behält die Grants.
--
-- Strenger als bisher, ohne alte Clients zu brechen:
--   - S5 lehnt Stunden ab, die keine ganze Zahl ab 1 sind. Der Seed hat nur
--     ganze Stunden; das Web nimmt im selben PR nur noch ganze Zahlen an.
--   - S8 nennt den Schritt mandat für Kinder nicht mehr; er war für sie nie
--     Pflicht (private.braucht_mandat).
--   - S1: Wer nach einer Wiederaufnahme den Texten für Mitglieder erneut
--     zustimmen muss, sieht sie im Onboarding.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- S1 Wiederaufnahme
-- ---------------------------------------------------------------------------

/**
 * Ab welchem Tag (ausschließlich) Zustimmungen zu Rechtstexten für
 * Mitglieder zählen: das Ende der jüngsten früheren Mitgliedschaft, wenn die
 * Person wieder eine laufende oder künftige hat. Sonst null, dann zählt jede
 * Zustimmung. So gilt nach einer Wiederaufnahme nicht, was jemand in der
 * alten Mitgliedschaft bestätigt hat (Sammel 2, S1).
 */
create function private.zustimmung_gilt_ab(p_person uuid)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select max(m.ende)
  from public.mitgliedschaften m
  where m.person_id = p_person
    and m.ende < private.heute()
    and private.hat_mitgliedschaft_ab_heute(p_person);
$$;

revoke execute on function private.zustimmung_gilt_ab(uuid) from public, anon, authenticated;

/**
 * Die Codes der aktiven Rechtstexte, denen p_person noch zustimmen muss.
 *
 * Es gelten alle aktiven Texte mit gilt_fuer = 'alle', dazu die mit
 * 'mitglieder', wenn die Person eine laufende oder künftige Mitgliedschaft
 * hat. Offen ist ein Text ohne Zustimmung zur aktiven Fassung. Ab dem 18.
 * Geburtstag zählen nur Zustimmungen, die die Person selbst erteilt hat.
 * Sammel 2, S1: Bei Texten für Mitglieder zählen nur Zustimmungen nach dem
 * Ende einer früheren Mitgliedschaft (private.zustimmung_gilt_ab).
 */
create or replace function private.offene_rechtstexte(p_person uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(r.code order by r.angelegt_am, r.code), '{}'::text[])
  from public.rechtstexte r
  cross join lateral (select private.zustimmung_gilt_ab(p_person) as ab) g
  where r.aktiv
    and (r.gilt_fuer = 'alle' or private.hat_mitgliedschaft_ab_heute(p_person))
    and not exists (
      select 1 from public.zustimmungen z
      where z.person_id = p_person
        and z.code = r.code
        and z.fassung = r.fassung
        and (private.ist_minderjaehrig(p_person) or z.erteilt_von = p_person)
        and (r.gilt_fuer = 'alle' or g.ab is null
             or (z.erteilt_am at time zone 'Europe/Berlin')::date > g.ab));
$$;

/**
 * Nimmt eine Person ohne laufende oder künftige Mitgliedschaft wieder auf:
 * eine neue Mitgliedschaft mit neuer Mitgliedsnummer, ab p_beginn, mit
 * Beitragsart und, wenn genannt, Zahler. Frühere Mitgliedschaften bleiben,
 * wie sie sind. Das Onboarding ist danach wieder offen; Zustimmungen aus
 * der alten Mitgliedschaft zählen nicht (private.offene_rechtstexte). Das
 * Protokoll hält die neue Mitgliedschaft über den Trigger fest. Nur volle
 * Rechte. Gibt die Kennung der neuen Mitgliedschaft zurück.
 *
 * Wie antragsperson_annehmen: Eine Beitragsart für Paare ordnet erst die
 * Beitragsgemeinschaft zu, die die Verwaltung danach bildet.
 */
create function public.mitgliedschaft_anlegen(
  p_person_id      uuid,
  p_beginn         date,
  p_beitragsart_id uuid,
  p_zahler_id      uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich   uuid;
  v_p     public.personen;
  v_art   public.beitragsarten;
  v_id    uuid;
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  select * into v_p from public.personen where id = p_person_id for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_p.geloescht_am is not null then
    raise exception 'Ein gelöschtes Konto lässt sich nicht aufnehmen.' using errcode = 'check_violation';
  end if;
  if v_p.gesperrt_am is not null then
    raise exception 'Diese Person ist gesperrt. Bitte zuerst die Sperre aufheben.' using errcode = 'check_violation';
  end if;
  if p_beginn is null then
    raise exception 'Es fehlt der Beginn.' using errcode = 'invalid_parameter_value';
  end if;
  if private.hat_mitgliedschaft_ab_heute(p_person_id) then
    raise exception 'Diese Person hat bereits eine laufende Mitgliedschaft.' using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.mitgliedschaften m where m.person_id = p_person_id and m.ende >= p_beginn) then
    raise exception 'Der Beginn liegt vor dem Ende der letzten Mitgliedschaft.' using errcode = 'check_violation';
  end if;

  if p_beitragsart_id is null then
    raise exception 'Es fehlt die Beitragsart.' using errcode = 'invalid_parameter_value';
  end if;
  select * into v_art from public.beitragsarten where id = p_beitragsart_id;
  if not found or not v_art.aktiv then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'check_violation';
  end if;
  if private.zu_alt_fuer(v_art.id, v_p.geburtsdatum, p_beginn) then
    raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
  end if;

  begin
    insert into public.mitgliedschaften (person_id, nummer, beginn)
    values (p_person_id, private.naechste_mitgliedsnummer(), p_beginn)
    returning id into v_id;
  exception
    when unique_violation then
      raise exception 'Diese Mitgliedsnummer ist schon vergeben.' using errcode = 'unique_violation';
    when exclusion_violation then
      raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
        using errcode = 'check_violation';
  end;

  if v_art.gemeinschaft = 'keine' then
    insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, angelegt_von)
    values (v_id, v_art.id, p_beginn, v_ich);
  end if;

  -- Dieselben Regeln wie beim Ändern des Zahlers.
  if p_zahler_id is not null then
    perform public.zahler_setzen(v_id, p_zahler_id);
  end if;

  update public.personen set onboarding_abgeschlossen_am = null where id = p_person_id;

  return v_id;
end;
$$;

revoke execute on function public.mitgliedschaft_anlegen(uuid, date, uuid, uuid) from public, anon, authenticated;
grant execute on function public.mitgliedschaft_anlegen(uuid, date, uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- S2 Kinderzugang pausieren
-- ---------------------------------------------------------------------------

/**
 * Pausiert den Zugang einer minderjährigen Person oder hebt die Pause auf.
 * Gemeinsam für kind_zugang_pausieren (Kopf) und kinderzugang_pausieren
 * (Kennung); die Rechte prüfen die beiden selbst.
 */
create function private.zugang_pausieren(p_person uuid, p_pausiert boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_pausiert is null then
    raise exception 'Es fehlt, ob pausiert werden soll.' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.personen p where p.id = p_person and p.geloescht_am is null) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if not private.ist_minderjaehrig(p_person) then
    raise exception 'Pausieren lässt sich nur der Zugang einer minderjährigen Person.'
      using errcode = 'check_violation';
  end if;

  update public.personen p
     set zugang_pausiert_am = case when p_pausiert then coalesce(p.zugang_pausiert_am, now()) end
   where p.id = p_person;
end;
$$;

revoke execute on function private.zugang_pausieren(uuid, boolean) from public, anon, authenticated;

/** Pausiert den Zugang des Kindes (Kopf x-tcm-person) oder hebt die Pause auf. */
create or replace function public.kind_zugang_pausieren(p_pausiert boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kind uuid := private.pruefe_vertreter();
begin
  perform private.zugang_pausieren(v_kind, p_pausiert);
end;
$$;

/**
 * Pausiert den Zugang einer minderjährigen Person oder hebt die Pause auf.
 * Für ihren Vertreter und für volle Rechte, nie für die Person selbst. Ohne
 * Kopf: Die Person steht im Parameter (Sammel 2, S2).
 */
create function public.kinderzugang_pausieren(p_person_id uuid, p_pausiert boolean)
returns void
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
  if p_person_id = v_ich then
    raise exception 'Den eigenen Zugang pausiert der Elternteil.' using errcode = 'insufficient_privilege';
  end if;
  if not (private.hat_volle_rechte() or private.darf_handeln_fuer(p_person_id)) then
    raise exception 'Für diese Person darfst du nicht handeln.' using errcode = 'insufficient_privilege';
  end if;

  perform private.zugang_pausieren(p_person_id, p_pausiert);
end;
$$;

revoke execute on function public.kinderzugang_pausieren(uuid, boolean) from public, anon, authenticated;
grant execute on function public.kinderzugang_pausieren(uuid, boolean) to authenticated;

/**
 * Stammdaten und laufende oder letzte Mitgliedschaft der betroffenen Person.
 * Sammel 2, S2: dazu zugang_pausiert_am.
 */
create or replace function public.mein_profil()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_p      public.personen;
  v_m      public.mitgliedschaften;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = v_person;

  select * into v_m
  from public.mitgliedschaften m
  where m.person_id = v_person
  order by (m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute())) desc,
           m.beginn desc
  limit 1;

  return jsonb_build_object(
    'id', v_p.id,
    'vorname', v_p.vorname,
    'nachname', v_p.nachname,
    'titel', v_p.titel,
    'geschlecht', v_p.geschlecht,
    'anrede', v_p.anrede,
    'geburtsdatum', v_p.geburtsdatum,
    'email', v_p.email,
    'telefon', v_p.telefon,
    'mobil', v_p.mobil,
    'strasse', v_p.strasse,
    'plz', v_p.plz,
    'ort', v_p.ort,
    'land', v_p.land,
    'staatsangehoerigkeit', v_p.staatsangehoerigkeit,
    'notfall_name', v_p.notfall_name,
    'notfall_telefon', v_p.notfall_telefon,
    'notfall_beziehung', v_p.notfall_beziehung,
    'lk', v_p.lk,
    'nuliga_id', v_p.nuliga_id,
    'hat_zugang', v_p.auth_user_id is not null,
    -- Sammel 2, S2: Stand der Pause, für den Schalter des Elternteils.
    'zugang_pausiert_am', v_p.zugang_pausiert_am,
    'minderjaehrig', private.ist_minderjaehrig(v_person),
    'mitglied', private.ist_mitglied(v_person),
    'mitgliedschaft', case when v_m.id is null then null else jsonb_build_object(
      'nummer', v_m.nummer,
      'beginn', v_m.beginn,
      'ende', v_m.ende,
      'gekuendigt_am', v_m.gekuendigt_am,
      'kuendigung_bestaetigt_am', v_m.kuendigung_bestaetigt_am,
      'spielrecht', v_m.spielrecht,
      'spielrecht_seit', v_m.spielrecht_seit) end);
end;
$$;

-- ---------------------------------------------------------------------------
-- S3 Ohne Mandat
-- ---------------------------------------------------------------------------

/**
 * Liste der Personen mit Mitgliedsstand. Filter: mitglieder, ausgetreten,
 * ohne_mitgliedschaft, gesperrt, ohne_mandat (Sammel 2, S3), alle.
 *
 * stand: mitglied (laufende Mitgliedschaft), kuenftig (beginnt später),
 * ausgetreten (letzte ist beendet), ohne_mitgliedschaft.
 */
create or replace function public.personen_uebersicht(
  p_filter text default 'mitglieder',
  p_suche  text default null,
  p_limit  integer default 500
)
returns table (
  id uuid, vorname text, nachname text, email text, geburtsdatum date,
  stand text, nummer text, beginn date, ende date,
  hat_zugang boolean, gesperrt boolean, volle_rechte boolean, rollen public.rolle[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_suche text := lower(nullif(btrim(coalesce(p_suche, '')), ''));
begin
  perform private.pruefe_volle_rechte();

  if coalesce(p_filter, '') not in ('mitglieder', 'ausgetreten', 'ohne_mitgliedschaft', 'gesperrt', 'ohne_mandat', 'alle') then
    raise exception 'Unbekannter Filter: %.', p_filter using errcode = 'invalid_parameter_value';
  end if;

  return query
    with aktuelle as (
      -- Die laufende Mitgliedschaft, sonst die jüngste.
      select distinct on (m.person_id)
             m.person_id, m.nummer, m.beginn, m.ende
      from public.mitgliedschaften m
      order by m.person_id,
               (m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute())) desc,
               m.beginn desc
    ),
    zeilen as (
      select p.id, p.vorname, p.nachname, p.email::text as email, p.geburtsdatum,
             case
               when a.person_id is null then 'ohne_mitgliedschaft'
               when a.beginn <= private.heute() and (a.ende is null or a.ende >= private.heute()) then 'mitglied'
               when a.beginn > private.heute() then 'kuenftig'
               else 'ausgetreten'
             end as stand,
             a.nummer, a.beginn, a.ende,
             p.auth_user_id is not null as hat_zugang,
             p.gesperrt_am is not null as gesperrt,
             coalesce((select array_agg(r.rolle order by r.rolle)
                         from public.rollen r where r.person_id = p.id), '{}'::public.rolle[]) as rollen
      from public.personen p
      left join aktuelle a on a.person_id = p.id
      where v_suche is null
         or strpos(lower(p.vorname || ' ' || p.nachname), v_suche) > 0
         or strpos(lower(p.nachname || ' ' || p.vorname), v_suche) > 0
         or strpos(lower(coalesce(p.email::text, '')), v_suche) > 0
    )
    select z.id, z.vorname, z.nachname, z.email, z.geburtsdatum, z.stand,
           z.nummer, z.beginn, z.ende, z.hat_zugang, z.gesperrt,
           -- Wie hat_volle_rechte(): Rolle und laufende Mitgliedschaft.
           z.rollen && array['vorstand', 'app_admin']::public.rolle[]
             and private.mitgliedschaft_am(z.id) is not null,
           z.rollen
    from zeilen z
    where case p_filter
            when 'mitglieder' then z.stand = 'mitglied'
            when 'ausgetreten' then z.stand = 'ausgetreten'
            when 'ohne_mitgliedschaft' then z.stand = 'ohne_mitgliedschaft'
            when 'gesperrt' then z.gesperrt
            -- Sammel 2, S3: wer für eine laufende Mitgliedschaft zahlt (die eigene
            -- ohne Zahler oder eine, für die die Person Zahler ist) und kein
            -- gültiges Mandat hat.
            when 'ohne_mandat' then
              private.gueltiges_mandat(z.id, private.heute()) is null
              and exists (select 1 from public.mitgliedschaften m
                           where (m.person_id = z.id and m.zahler_id is null or m.zahler_id = z.id)
                             and m.beginn <= private.heute()
                             and (m.ende is null or m.ende >= private.heute()))
            else true
          end
    order by lower(z.nachname), lower(z.vorname)
    limit least(greatest(coalesce(p_limit, 500), 0), 1000);
end;
$$;

-- ---------------------------------------------------------------------------
-- S4 Summen der Forderungen
-- ---------------------------------------------------------------------------

/**
 * Summen der Forderungen je Stand, für die Kennzahlen der Verwaltung
 * (Finanzen, Start, Akte). Bisher addierte das Web bis zu 5000 Zeilen von
 * forderungen_uebersicht selbst. Filter wie dort: art, person_id, zeitraum;
 * dazu jahr (Jahr der Fälligkeit). Je Stand: Anzahl, Summe, wie viele davon
 * einen Zahler ohne gültiges Mandat haben, und wie viele Zahler es sind.
 * Ein Stand ohne Forderung fehlt in der Liste. Nur volle Rechte.
 */
create function public.forderungen_summen(p_filter jsonb default '{}'::jsonb)
returns table (
  stand       text,
  anzahl      integer,
  summe_cent  bigint,
  ohne_mandat integer,
  zahler      integer
)
language plpgsql
stable
security definer
set search_path = ''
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
    select x.stand, count(*)::integer, sum(x.betrag_cent)::bigint,
           (count(*) filter (where not x.hat_mandat))::integer,
           count(distinct x.zahler)::integer
    from (
      select private.forderung_stand(f.id) as stand, f.betrag_cent, z.zahler,
             private.gueltiges_mandat(z.zahler, private.heute()) is not null as hat_mandat
      from public.forderungen f
      cross join lateral (select private.forderung_zahler(f.id) as zahler) z
      where (v_art is null or f.art = v_art)
        and (v_person is null or f.person_id = v_person)
        and (v_zeit is null or f.zeitraum = v_zeit)
        and (v_jahr is null or extract(year from f.faellig_ab)::integer = v_jahr)
    ) x
    group by x.stand
    order by x.stand;
end;
$$;

revoke execute on function public.forderungen_summen(jsonb) from public, anon, authenticated;
grant execute on function public.forderungen_summen(jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- S5 Ganze Stunden
-- ---------------------------------------------------------------------------

/**
 * Prüft eine Stundenzahl des Arbeitsdienstes: ganze Stunden von 1 bis 24
 * (Entscheidung Lucas, 10.12.2026). Die Spalten bleiben numeric.
 */
create function private.stunden_pruefen(p_stunden numeric)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_stunden is null or p_stunden < 1 or p_stunden <> trunc(p_stunden) then
    raise exception 'Arbeitsstunden sind immer ganze Stunden.' using errcode = 'invalid_parameter_value';
  end if;
  if p_stunden > 24 then
    raise exception 'Die Stundenzahl muss zwischen 1 und 24 liegen.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

revoke execute on function private.stunden_pruefen(numeric) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- S6 Gescheiterter Versand einer Einladung
-- ---------------------------------------------------------------------------

/**
 * Hält fest, dass der Versand nach zugang_protokollieren gescheitert ist,
 * und setzt bei einladung und einladung_erneut personen.eingeladen_am auf
 * den Wert vor dem Versuch zurück (p_eingeladen_am, aus anmeldung_stand).
 * Nur member-login ruft sie, mit dem Token des Aufrufers: dieselben Rechte
 * wie zugang_protokollieren. Der Zeitpunkt geht nur zurück, nie vor.
 */
create function public.zugang_versand_gescheitert(
  p_person_id     uuid,
  p_ereignis      text,
  p_eingeladen_am timestamptz,
  p_grund         text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
begin
  if not private.hat_volle_rechte() then
    if not (p_ereignis = 'einladung'
            and p_person_id is distinct from v_ich
            and private.darf_handeln_fuer(p_person_id)
            and private.ist_minderjaehrig(p_person_id)
            and exists (select 1 from public.personen p
                         where p.id = p_person_id and p.auth_user_id is null)) then
      perform private.pruefe_volle_rechte();
    end if;
  end if;

  if p_ereignis is null or p_ereignis not in ('einladung', 'einladung_erneut', 'passwort_zuruecksetzen') then
    raise exception 'Unbekanntes Ereignis: %.', p_ereignis using errcode = 'invalid_parameter_value';
  end if;

  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  select 'personen', p.id, p.id, 'ereignis', 'versand_gescheitert', '{}'::jsonb,
         jsonb_build_object('vorname', p.vorname, 'nachname', p.nachname, 'versand', p_ereignis)
           || case when nullif(btrim(coalesce(p_grund, '')), '') is not null
                   then jsonb_build_object('grund', left(btrim(p_grund), 500)) else '{}'::jsonb end,
         v_ich, private.anmeldung()
  from public.personen p
  where p.id = p_person_id;

  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_ereignis in ('einladung', 'einladung_erneut') then
    update public.personen p
       set eingeladen_am = p_eingeladen_am
     where p.id = p_person_id
       and (p_eingeladen_am is null or p.eingeladen_am is null or p_eingeladen_am <= p.eingeladen_am);
  end if;
end;
$$;

revoke execute on function public.zugang_versand_gescheitert(uuid, text, timestamptz, text) from public, anon, authenticated;
grant execute on function public.zugang_versand_gescheitert(uuid, text, timestamptz, text) to authenticated;

-- ---------------------------------------------------------------------------
-- S7 Zahler und Mandat in mein_beitrag
-- ---------------------------------------------------------------------------

/**
 * Wer für p_person zahlt und ob er ein gültiges Mandat hat, ohne Bankdaten:
 * {person_id, vorname, nachname, selbst, hat_mandat}.
 */
create function private.zahler_angabe(p_person uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'person_id', z.id,
    'vorname', p.vorname,
    'nachname', p.nachname,
    'selbst', z.id = p_person,
    'hat_mandat', private.gueltiges_mandat(z.id, private.heute()) is not null)
  from (select private.zahler_von(p_person) as id) z
  join public.personen p on p.id = z.id;
$$;

revoke execute on function private.zahler_angabe(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- S10 Lesen für die Verwaltung
-- ---------------------------------------------------------------------------

/**
 * Die kommenden Sperrungen bis p_bis (ohne: alle), ohne Termine von Serien.
 * Eine Zeile je Sperrung, auch über mehrere Plätze: Belegungen mit gleicher
 * Art, gleichem Titel und gleicher Zeit. Plätze nach ihrer Reihenfolge.
 * Für die Platzverwaltung.
 */
create function public.sperrungen_uebersicht(p_bis timestamptz default null)
returns table (
  ids           uuid[],
  beginn        timestamptz,
  ende          timestamptz,
  titel         text,
  art_schluessel text,
  art_name      text,
  art_position  integer,
  platz_ids     uuid[],
  plaetze       text[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();
  return query
    select array_agg(b.id order by pl.position, pl.name),
           lower(b.zeit), upper(b.zeit), b.titel, a.schluessel, a.name, a.position,
           array_agg(pl.id order by pl.position, pl.name),
           array_agg(pl.name order by pl.position, pl.name)
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    join public.plaetze pl on pl.id = b.platz_id
    where b.sorte = 'sperrung'
      and b.storniert_am is null
      and b.serie_id is null
      and b.zeit && tstzrange(now(), coalesce(p_bis, 'infinity'::timestamptz), '[)')
    group by b.zeit, b.titel, a.id, a.schluessel, a.name, a.position
    order by lower(b.zeit), a.position, b.titel;
end;
$$;

revoke execute on function public.sperrungen_uebersicht(timestamptz) from public, anon, authenticated;
grant execute on function public.sperrungen_uebersicht(timestamptz) to authenticated;

/** Alle Belegungsarten, auch stillgelegte, für die Einstellungen. Nur volle Rechte. */
create function public.belegungsarten_uebersicht()
returns table (
  id                 uuid,
  schluessel         text,
  name               text,
  sorte              public.belegungssorte,
  dauer_minuten      integer,
  min_spieler        integer,
  max_spieler        integer,
  mitspieler_pflicht boolean,
  zaehlt_kontingent  boolean,
  aktiv              boolean,
  "position"         integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    select a.id, a.schluessel, a.name, a.sorte, a.dauer_minuten, a.min_spieler, a.max_spieler,
           a.mitspieler_pflicht, a.zaehlt_kontingent, a.aktiv, a.position
    from public.belegungsarten a
    order by a.position, a.name;
end;
$$;

revoke execute on function public.belegungsarten_uebersicht() from public, anon, authenticated;
grant execute on function public.belegungsarten_uebersicht() to authenticated;

/**
 * Die Arbeitsstunden einer Person, im Jahr oder (ohne Jahr) alle, neueste
 * zuerst, mit dem Einsatz, aus dem sie stammen. Für die Verwaltung; wie
 * meine_arbeitsstunden. Nur volle Rechte.
 */
create function public.arbeitsstunden_verwaltung(p_person uuid, p_jahr integer default null)
returns table (
  id                 uuid,
  tag                date,
  stunden            numeric,
  beschreibung       text,
  veranstaltung_id   uuid,
  eingetragen_von    text,
  angelegt_am        timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  if not exists (select 1 from public.personen p where p.id = p_person) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  return query
    select s.id, s.tag, s.stunden, s.beschreibung, a.veranstaltung_id,
           case when s.eingetragen_von is not null then private.person_name(s.eingetragen_von) end,
           s.angelegt_am
    from public.arbeitsstunden s
    left join public.anmeldungen a on a.id = s.anmeldung_id
    where s.person_id = p_person
      and (p_jahr is null or s.tag between make_date(p_jahr, 1, 1) and make_date(p_jahr, 12, 31))
    order by s.tag desc, s.angelegt_am desc;
end;
$$;

revoke execute on function public.arbeitsstunden_verwaltung(uuid, integer) from public, anon, authenticated;
grant execute on function public.arbeitsstunden_verwaltung(uuid, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- S5 Ganze Stunden in den RPCs (arbeitseinsatz_nachtragen läuft über arbeitseinsatz_bestaetigen)
-- ---------------------------------------------------------------------------

/**
 * Stunden ohne Einsatz. Wie record_work_duty; neu: Die Person braucht im
 * Jahr eine Mitgliedschaft. Sammel 2, S5: nur ganze Stunden.
 */
create or replace function public.arbeitsstunden_eintragen(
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

  perform private.stunden_pruefen(p_stunden);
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


/**
 * Bestätigt die Stunden einer Anmeldung zu einem Arbeitseinsatz. Vorgabe
 * sind die Stunden der Veranstaltung. Legt die Zeile in arbeitsstunden an
 * (Tag = Berliner Tag des Beginns, Beschreibung = Titel) oder berichtigt
 * ihre Stunden. Sammel 2, S5: nur ganze Stunden.
 */
create or replace function public.arbeitseinsatz_bestaetigen(p_anmeldung uuid, p_stunden numeric default null)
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
  perform private.stunden_pruefen(v_stunden);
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


/**
 * Legt eine Veranstaltung an oder ändert sie. Wie bisher; die Stunden eines
 * Arbeitseinsatzes sind ganze Stunden ab 1 (Sammel 2, S5).
 */
create or replace function public.veranstaltung_speichern(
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
  if p_stunden is not null then
    perform private.stunden_pruefen(p_stunden);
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

-- ---------------------------------------------------------------------------
-- S7 mein_beitrag
-- ---------------------------------------------------------------------------

/**
 * Der Beitrag der betroffenen Person: laufende Beitragsart, Betrag des
 * Jahres, die nächste Zuordnung, falls eine geplant ist, und der Partner der
 * Beitragsgemeinschaft (nur der Name). Auch für den Zahler (Kopf
 * x-tcm-person, private.abrechnung_fuer). Sammel 2, S7: dazu der Zahler
 * mit dem Stand seines Mandats (private.zahler_angabe).
 */
create or replace function public.mein_beitrag()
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
                              'naechste', null, 'partner', null, 'zahler', private.zahler_angabe(v_person));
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
    'partner', case when v_partner is not null then jsonb_build_object('name', private.person_name(v_partner)) end,
    -- Sammel 2, S7: wer zahlt und ob er ein gültiges Mandat hat, ohne Bankdaten.
    'zahler', private.zahler_angabe(v_person));
end;
$$;

-- ---------------------------------------------------------------------------
-- S8 mein_onboarding
-- ---------------------------------------------------------------------------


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
      from private.onboarding_schritte(v_p.id) s
      -- Sammel 2, S8: Für eine vertretene oder minderjährige Person gibt es
      -- keinen Mandatsschritt. Für Kinder zahlt der Elternteil über sein
      -- eigenes Mandat, und mandat_erteilen lehnt den Kopf ab.
      where not (s.schluessel = 'mandat' and (v_p.id is distinct from v_ich or private.ist_minderjaehrig(v_p.id)))), '[]'::jsonb),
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
-- S9 getraenkekarte
-- ---------------------------------------------------------------------------

drop function public.getraenkekarte();

/**
 * Die Karte: aktive Getränke mit geltendem Preis. Mitglied oder Theke.
 * Sammel 2, S9: je Zeile die Minuten, in denen sich eine Entnahme selbst
 * zurücknehmen lässt (getraenke.storno_minuten).
 */
create function public.getraenkekarte()
returns table (
  id           uuid,
  name         text,
  beschreibung text,
  kategorie    public.getraenkekategorie,
  preis_cent   integer,
  "position"   integer,
  storno_minuten integer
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
    select g.id, g.name, g.beschreibung, g.kategorie, x.preis, g.position, private.getraenke_storno_minuten()
    from public.getraenke g
    cross join lateral (select private.getraenkepreis(g.id) as preis) x
    where g.aktiv and x.preis is not null
    order by g.position, g.name;
end;
$$;


revoke execute on function public.getraenkekarte() from public, anon, authenticated;
grant execute on function public.getraenkekarte() to authenticated;

-- ---------------------------------------------------------------------------
-- S10 arbeitsdienst_uebersicht mit Stundensatz
-- ---------------------------------------------------------------------------

drop function public.arbeitsdienst_uebersicht(integer);

/**
 * Je Person mit Soll größer 0 im Jahr oder mit einer Abrechnung. Für
 * abgerechnete Personen die eingefrorenen Werte, sonst Soll und Ist von
 * jetzt mit dem Stundensatz von jetzt. Auch ausgetretene und gesperrte
 * Personen (Zielbild). Bisher work_duty_overview und
 * work_duty_settlement_preview. Sammel 2, S10: dazu der Stundensatz von
 * jetzt (stundensatz_cent), damit die Verwaltung die Einstellung nicht liest.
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
  ausgetreten   boolean,
  stundensatz_cent integer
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
           private.mitgliedschaft_am(w.person_id) is null,
           v_satz
    from werte w
    join public.personen p on p.id = w.person_id
    where w.soll > 0 or w.abgerechnet
    order by greatest(w.soll - w.ist, 0) desc, 2;
end;
$$;


revoke execute on function public.arbeitsdienst_uebersicht(integer) from public, anon, authenticated;
grant execute on function public.arbeitsdienst_uebersicht(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- S11 tagesplan
-- ---------------------------------------------------------------------------

/**
 * Alle geltenden Belegungen eines Tages für den Plan. Bisher day_schedule.
 * Sammel 2, S11: Der Bucher steht nicht unter den Mitspielern (bucher_id);
 * die Mitspieler kommen immer in derselben Reihenfolge, Personen vor Gästen,
 * nach Nachname, Vorname und Kennung. spieler_ids[i] gehört so zu
 * spieler[i].
 */
create or replace function public.tagesplan(p_tag date)
returns table (
  belegung_id uuid, platz_id uuid, beginn timestamptz, ende timestamptz, sorte public.belegungssorte,
  art_schluessel text, art_name text, titel text, bucher_name text, bucher_id uuid,
  ist_eigene boolean, spieler text[], spieler_ids uuid[], gaeste text[], sucht_mitspieler boolean,
  frei integer, bin_dabei boolean, serie_id uuid,
  suche_lk_von numeric, suche_lk_bis numeric, suche_fuer public.geschlecht
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich     uuid;
  v_plaetze boolean := private.darf_plaetze();
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();

  return query
    select b.id, b.platz_id, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           case when b.person_id is not null then private.person_name(b.person_id) end,
           b.person_id,
           b.person_id = v_ich,
           coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                       m.gast_name)
                              order by m.person_id is null, lower(mp.nachname), lower(mp.vorname), lower(m.gast_name), m.id)
                      filter (where m.id is not null), '{}'::text[]),
           coalesce(array_agg(m.person_id order by lower(mp.nachname), lower(mp.vorname), m.id)
                      filter (where m.person_id is not null),
                    '{}'::uuid[]),
           coalesce(array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null), '{}'::text[]),
           s.sichtbar,
           coalesce(greatest(a.max_spieler - 1 - count(m.id)::integer, 0), 0),
           bool_or(m.person_id = v_ich) is true,
           b.serie_id,
           case when s.sichtbar then b.suche_lk_von end,
           case when s.sichtbar then b.suche_lk_bis end,
           case when s.sichtbar then b.suche_fuer end
    from public.belegungen b
    -- Eine eingeschränkte Suche sehen nur Bucher, Mitspieler, die
    -- Platzverwaltung und wer passt; wie in offene_spiele.
    cross join lateral (
      select (b.sucht_mitspieler
              and (b.person_id = v_ich
                   or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = v_ich)
                   or v_plaetze
                   or private.passt_zur_suche(v_ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer))) is true
             as sichtbar
    ) s
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and b.zeit && tstzrange((p_tag::timestamp) at time zone 'Europe/Berlin',
                              ((p_tag + 1)::timestamp) at time zone 'Europe/Berlin', '[)')
      and private.belegung_sichtbar(b.id)
    group by b.id, b.platz_id, b.zeit, b.sorte, a.schluessel, a.name, a.max_spieler, b.titel,
             b.person_id, b.serie_id, s.sichtbar
    order by lower(b.zeit);
end;
$$;

-- ---------------------------------------------------------------------------
-- S12 Deutsche Anführungszeichen in Meldungen
-- ---------------------------------------------------------------------------

/**
 * Prüft einen Wert für eine Einstellung (Schritte 2 bis 4 der
 * Spezifikation) und liefert ihn so, wie er gespeichert wird. Bei Beträgen
 * (Schlüssel auf _cent) nennen die Grenzen Euro (Paket 5, S2).
 */
create or replace function private.einstellung_pruefen(p_e public.einstellungen, p_wert jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_typ   text := coalesce(jsonb_typeof(p_wert), 'null');
  v_text  text := case when jsonb_typeof(p_wert) = 'string' then p_wert #>> '{}' else coalesce(p_wert::text, 'null') end;
  v_zahl  numeric;
  v_iban  text;
  v_ok    boolean;
  v_betrag boolean := p_e.schluessel like '%\_cent';
  v_min   text := case when v_betrag then private.euro_anzeige(p_e.minimum) else p_e.minimum::text end;
  v_max   text := case when v_betrag then private.euro_anzeige(p_e.maximum) else p_e.maximum::text end;
begin
  -- 2. Der Wert passt zur Art.
  v_ok := case p_e.art
    when 'ganzzahl' then case when v_typ = 'number'
                              then (p_wert #>> '{}')::numeric = trunc((p_wert #>> '{}')::numeric)
                                   and abs((p_wert #>> '{}')::numeric) <= 2147483647
                              else false end
    when 'dezimal' then v_typ = 'number'
    when 'wahrheitswert' then v_typ = 'boolean'
    when 'text' then v_typ = 'string'
    when 'uhrzeit' then v_typ = 'string' and v_text ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    when 'datum' then v_typ = 'string' and v_text ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    when 'liste' then case when v_typ = 'array'
                           then not exists (select 1 from jsonb_array_elements(p_wert) x where jsonb_typeof(x) <> 'string')
                           else false end
    else false
  end;
  if v_ok and p_e.art = 'datum' then
    begin
      v_ok := to_char(v_text::date, 'YYYY-MM-DD') = v_text;
    exception when others then
      v_ok := false;
    end;
  end if;
  if not coalesce(v_ok, false) then
    raise exception '„%“ ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  if p_e.art = 'text' and char_length(v_text) > 200 then
    raise exception '% darf höchstens 200 Zeichen lang sein.', p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  -- 3. Grenzen.
  if p_e.art = 'ganzzahl' then
    v_zahl := (p_wert #>> '{}')::numeric;
    if p_e.minimum is not null and p_e.maximum is not null
       and (v_zahl < p_e.minimum or v_zahl > p_e.maximum) then
      raise exception '% muss zwischen % und % liegen.', p_e.bezeichnung, v_min, v_max
        using errcode = 'invalid_parameter_value';
    elsif p_e.minimum is not null and v_zahl < p_e.minimum then
      raise exception '% muss mindestens % sein.', p_e.bezeichnung, v_min
        using errcode = 'invalid_parameter_value';
    elsif p_e.maximum is not null and v_zahl > p_e.maximum then
      raise exception '% darf höchstens % sein.', p_e.bezeichnung, v_max
        using errcode = 'invalid_parameter_value';
    end if;
    return to_jsonb(v_zahl::integer);
  end if;

  -- 4. Regeln einzelner Schlüssel.
  if p_e.schluessel = 'sepa.glaeubiger_iban' then
    v_iban := private.iban_normalisieren(v_text);
    if v_iban is null then
      return to_jsonb(''::text);
    end if;
    if not private.iban_gueltig(v_iban) then
      raise exception 'Die IBAN des Vereins ist ungültig.' using errcode = 'invalid_parameter_value';
    end if;
    return to_jsonb(v_iban);
  end if;

  if p_e.schluessel = 'sepa.pain_version' and v_text not in ('pain.008.001.08', 'pain.008.001.02') then
    raise exception '„%“ ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  if p_e.schluessel = 'minderjaehrige.erlaubt' then
    select x into v_text
    from jsonb_array_elements_text(p_wert) x
    where x not in ('plaetze_buchen', 'getraenke', 'veranstaltungen')
    limit 1;
    if found then
      raise exception '„%“ ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
        using errcode = 'invalid_parameter_value';
    end if;
    -- Jeder Eintrag einmal, in fester Reihenfolge.
    return coalesce((select jsonb_agg(distinct x order by x) from jsonb_array_elements_text(p_wert) x), '[]'::jsonb);
  end if;

  return p_wert;
end;
$$;


/**
 * Paket 6, dazu: Bucht die Theke, steht das Gerät an der Entnahme, und das
 * Gerät gilt als gesehen.
 */
create or replace function private.entnahme_anlegen(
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
  v_g      public.getraenke;
  v_preis  integer;
  v_id     uuid;
  v_geraet uuid := case when p_quelle = 'theke' then private.theke_geraet() end;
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
    raise exception '„%“ wird nicht mehr geführt.', v_g.name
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
    raise exception 'Für „%“ ist kein Preis hinterlegt.', v_g.name
      using errcode = 'no_data_found';
  end if;

  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, eingetragen_von,
                                kiosk_geraet_id)
  values (p_person, p_getraenk, p_menge, v_preis, p_quelle,
          case when p_quelle = 'theke' then null else private.handelnde_person() end,
          v_geraet)
  returning id into v_id;

  if v_geraet is not null then
    update public.kiosk_geraete set zuletzt_gesehen_am = now() where id = v_geraet;
  end if;
  return v_id;
end;
$$;


/** Ein Wert je Merkmal, wo mehrfach aus ist (bisher guard_single_attribute_value). */
create or replace function private.merkmal_einzeln()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art public.merkmalsarten;
begin
  select * into v_art from public.merkmalsarten where id = new.merkmalsart_id;

  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if not v_art.mehrfach and exists (
    select 1 from public.merkmale m
    where m.person_id = new.person_id
      and m.merkmalsart_id = new.merkmalsart_id
      and m.id is distinct from new.id
  ) then
    raise exception 'Für „%“ ist nur ein Wert vorgesehen.', v_art.name
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;


/** Entfernt Werte. Ohne Option alle Werte des Merkmals. Rechte wie beim Setzen. */
create or replace function private.merkmal_loeschen(
  p_person uuid, p_code text, p_option text, p_verwaltung boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art public.merkmalsarten;
begin
  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  -- Neu gegenüber remove_member_attribute: auch hier gilt die Stilllegung.
  if not v_art.aktiv then
    raise exception 'Das Merkmal „%“ ist stillgelegt.', v_art.name using errcode = 'check_violation';
  end if;

  if not p_verwaltung then
    if not v_art.selbst_aenderbar then
      raise exception 'Dieses Merkmal kann nur der Vorstand ändern.' using errcode = 'insufficient_privilege';
    end if;
    if v_art.einwilligung and not private.darf_selbst('einwilligungen') then
      raise exception 'Einwilligungen widerruft dein Elternteil für dich.' using errcode = 'insufficient_privilege';
    end if;
  end if;

  if p_option is null then
    delete from public.merkmale m
    where m.person_id = p_person and m.merkmalsart_id = v_art.id;
  else
    delete from public.merkmale m
    using public.merkmalsoptionen o
    where m.person_id = p_person
      and m.merkmalsart_id = v_art.id
      and o.id = m.option_id
      and o.wert = btrim(p_option);
  end if;
end;
$$;


/**
 * Setzt einen Wert. p_verwaltung: volle Rechte, jedes Merkmal. Sonst nur
 * selbst änderbare und Einwilligungen nicht als Minderjähriger.
 */
create or replace function private.merkmal_schreiben(
  p_person uuid, p_code text, p_option text, p_textwert text, p_verwaltung boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art    public.merkmalsarten;
  v_option uuid;
  v_text   text;
begin
  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if not v_art.aktiv then
    raise exception 'Das Merkmal „%“ ist stillgelegt.', v_art.name using errcode = 'check_violation';
  end if;

  if not p_verwaltung then
    if not v_art.selbst_aenderbar then
      raise exception 'Dieses Merkmal kann nur der Vorstand setzen.' using errcode = 'insufficient_privilege';
    end if;
    if v_art.einwilligung and not private.darf_selbst('einwilligungen') then
      raise exception 'Einwilligungen erteilt dein Elternteil für dich.' using errcode = 'insufficient_privilege';
    end if;
  end if;

  if not exists (select 1 from public.personen where id = p_person) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_art.wertart = 'ja_nein' then
    -- Die Zeile selbst ist die Aussage.
    v_text := 'ja';

  elsif v_art.wertart = 'liste' then
    select o.id into v_option
    from public.merkmalsoptionen o
    where o.merkmalsart_id = v_art.id
      and o.wert = btrim(coalesce(p_option, ''))
      and o.aktiv;

    if v_option is null then
      raise exception '„%“ ist kein gültiger Wert für %.', coalesce(p_option, ''), v_art.name
        using errcode = 'invalid_parameter_value';
    end if;

  else
    v_text := nullif(btrim(coalesce(p_textwert, '')), '');
    if v_text is null then
      raise exception 'Für % fehlt der Wert.', v_art.name using errcode = 'invalid_parameter_value';
    end if;
    if char_length(v_text) > 500 then
      raise exception 'Der Wert für % ist zu lang (höchstens 500 Zeichen).', v_art.name
        using errcode = 'invalid_parameter_value';
    end if;

    -- Datum und Zahl vorab prüfen, damit die Meldung das Merkmal nennt.
    begin
      if v_art.wertart = 'datum' then perform v_text::date; end if;
      if v_art.wertart = 'zahl'  then perform v_text::numeric; end if;
    exception when others then
      raise exception '„%“ passt nicht zu %.', v_text, v_art.name using errcode = 'invalid_parameter_value';
    end;
  end if;

  -- Ohne mehrfach ersetzt der neue Wert den alten.
  if not v_art.mehrfach then
    delete from public.merkmale m
    where m.person_id = p_person and m.merkmalsart_id = v_art.id
      and (m.option_id is distinct from v_option or m.textwert is distinct from v_text);
  end if;

  insert into public.merkmale (person_id, merkmalsart_id, option_id, textwert, gesetzt_von)
  values (p_person, v_art.id, v_option, v_text, private.handelnde_person())
  on conflict do nothing;
end;
$$;


/** Löscht eine Merkmalsart, die niemand hat (bisher delete_member_attribute_type). */
create or replace function public.merkmalsart_loeschen(p_code text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art     public.merkmalsarten;
  v_benutzt integer;
begin
  perform private.pruefe_volle_rechte();

  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select count(*)::integer into v_benutzt
  from public.merkmale where merkmalsart_id = v_art.id;

  if v_benutzt > 0 then
    raise exception '% Personen haben einen Wert zu „%“. Das Merkmal lässt sich deshalb nur stilllegen, nicht löschen.',
      v_benutzt, v_art.name using errcode = 'check_violation';
  end if;

  delete from public.merkmalsarten where id = v_art.id;
end;
$$;


/** Meldet ein Gerät für Push an. Ein fremdes Gerät zieht nur um, wenn es stillgelegt ist oder der bisherige Besitzer keinen Zugang mehr hat. */
create or replace function public.push_geraet_anmelden(p_token text, p_plattform text, p_anbieter text, p_geraetename text default null)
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
    raise exception 'Unbekannter Push-Anbieter „%“.', p_anbieter using errcode = 'invalid_parameter_value';
  end if;
  if p_plattform is null or p_plattform not in ('ios', 'android') then
    raise exception 'Unbekannte Plattform „%“.', coalesce(p_plattform, '') using errcode = 'invalid_parameter_value';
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


/**
 * Stimmt für die betroffene Person den aktiven Fassungen der genannten Texte
 * zu (bisher onboarding_accept_documents). erteilt_von ist die handelnde
 * Person. Minderjährige stimmen nicht selbst zu, das tut der Elternteil.
 *
 * Gibt es zur Fassung schon eine Zustimmung, die jemand anderes erteilt hat
 * (der Elternteil, bevor die Person 18 wurde), tritt die eigene an ihre
 * Stelle. Die frühere steht im Protokoll. Ebenso, wenn die frühere aus einer
 * beendeten Mitgliedschaft stammt (Sammel 2, S1). Meldung mit deutschen
 * Anführungszeichen (S12).
 */
create or replace function public.rechtstexte_zustimmen(p_codes text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person  uuid := private.betroffene_person();
  v_ich     uuid := private.handelnde_person();
  v_code    text;
  v_fassung integer;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('einwilligungen') then
    raise exception 'Den Rechtstexten stimmt dein Elternteil für dich zu.'
      using errcode = 'insufficient_privilege';
  end if;

  if coalesce(cardinality(p_codes), 0) = 0 then
    raise exception 'Es wurde kein Text ausgewählt.' using errcode = 'invalid_parameter_value';
  end if;

  foreach v_code in array p_codes loop
    select r.fassung into v_fassung
    from public.rechtstexte r
    where r.code = v_code and r.aktiv;

    if v_fassung is null then
      raise exception 'Den Text „%“ gibt es nicht.', v_code using errcode = 'invalid_parameter_value';
    end if;

    insert into public.zustimmungen (person_id, code, fassung, erteilt_von)
    values (v_person, v_code, v_fassung, v_ich)
    on conflict (person_id, code, fassung) do update
      set erteilt_am = now(), erteilt_von = excluded.erteilt_von
      where public.zustimmungen.erteilt_von is distinct from excluded.erteilt_von
         -- Sammel 2, S1: eine Zustimmung aus einer früheren Mitgliedschaft
         -- wird erneuert.
         or (public.zustimmungen.erteilt_am at time zone 'Europe/Berlin')::date
            <= private.zustimmung_gilt_ab(v_person);
  end loop;
end;
$$;

