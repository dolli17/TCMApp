-- ===========================================================================
-- Umbau Paket 1: RPCs zu Personen und Rollen
--
-- Spezifikation: docs/umbau/01-grundlagen-personen-rechte.md, Abschnitt 4.
--
--   für die Person        ich, mein_profil, person_aendern, verzeichnis
--   für die Verwaltung    personen_uebersicht, person_akte, person_anlegen,
--                         person_aendern_verwaltung, person_sperren,
--                         mitgliedschaft_aendern, rolle_setzen
--   für member-login      anmeldung_verknuepfen, person_fuer_anmeldung,
--                         anmeldung_stand (nur service_role)
--
-- Alle sind security definer mit leerem search_path und prüfen die Rechte in
-- der ersten Anweisung. Wer handelt und für wen, kommt aus den Funktionen in
-- 20270101000300_rechte.sql.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Hilfen zum Schreiben von Stammdaten
-- ---------------------------------------------------------------------------

/**
 * Prüft und bereinigt eine Änderung an den Stammdaten einer Person.
 * Unbekannte Schlüssel werden abgewiesen, Werte müssen Text oder null sein.
 * Leerer Text wird null, Text wird getrimmt, die E-Mail-Adresse klein, die
 * Staatsangehörigkeit groß geschrieben.
 */
create function private.person_eingabe(p_aenderung jsonb, p_mit_email boolean)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_erlaubt text[] := array[
    'vorname', 'nachname', 'titel', 'geschlecht', 'anrede', 'geburtsdatum',
    'telefon', 'mobil', 'strasse', 'plz', 'ort', 'land', 'staatsangehoerigkeit',
    'notfall_name', 'notfall_telefon', 'notfall_beziehung', 'lk', 'nuliga_id'];
  v_feld text;
  v_wert jsonb;
  v_text text;
  v_neu  jsonb := '{}'::jsonb;
begin
  if p_mit_email then
    v_erlaubt := array_append(v_erlaubt, 'email');
  end if;

  if p_aenderung is null or jsonb_typeof(p_aenderung) <> 'object' then
    raise exception 'Es fehlt, was geändert werden soll.'
      using errcode = 'invalid_parameter_value';
  end if;

  for v_feld, v_wert in select e.key, e.value from jsonb_each(p_aenderung) e loop
    if not (v_feld = any (v_erlaubt)) then
      raise exception 'Unbekanntes Feld: %.', v_feld
        using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_typeof(v_wert) not in ('string', 'null') then
      raise exception 'Das Feld % braucht einen Text.', v_feld
        using errcode = 'invalid_parameter_value';
    end if;

    v_text := nullif(btrim(v_wert #>> '{}'), '');
    v_text := case v_feld
                when 'email' then lower(v_text)
                when 'staatsangehoerigkeit' then upper(v_text)
                else v_text
              end;
    v_neu := v_neu || jsonb_build_object(v_feld, v_text);
  end loop;

  return v_neu;
end;
$$;

/** Übersetzt einen Fehler beim Schreiben einer Person in einen Satz für die Oberfläche. */
create function private.person_fehler(p_sqlstate text, p_regel text)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_sqlstate = '23505' then
    if p_regel = 'personen_email_key' then
      raise exception 'Diese E-Mail-Adresse ist schon vergeben.' using errcode = 'unique_violation';
    elsif p_regel = 'personen_nuliga_id_key' then
      raise exception 'Diese nuLiga-ID ist schon vergeben.' using errcode = 'unique_violation';
    end if;
    raise exception 'Diese Angabe ist schon vergeben.' using errcode = 'unique_violation';
  end if;

  raise exception '%', case p_regel
      when 'personen_vorname_laenge' then 'Der Vorname fehlt oder ist zu lang.'
      when 'personen_nachname_laenge' then 'Der Nachname fehlt oder ist zu lang.'
      when 'personen_geburtsdatum_vergangen' then 'Das Geburtsdatum liegt in der Zukunft.'
      when 'personen_email_bei_anmeldung' then 'Wer einen Zugang hat, braucht eine E-Mail-Adresse.'
      when 'personen_notfall_paarweise' then 'Zur Notfallnummer gehört auch ein Name.'
      when 'personen_staatsangehoerigkeit_format' then 'Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.'
      else 'Eine Angabe ist zu lang oder hat das falsche Format.'
    end
    using errcode = 'invalid_parameter_value';
end;
$$;

/**
 * Meldet eine Änderung des Geburtsdatums: Eintrag im Protokoll und eine
 * Benachrichtigung an alle mit vollen Rechten, weil daran Volljährigkeit und
 * Vertretung hängen.
 */
create function private.geburtsdatum_melden(p_person uuid, p_alt date, p_neu date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_empfaenger uuid;
begin
  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, gehandelt_von, gehandelt_als)
  values (
    'personen', p_person, p_person, 'ereignis', 'geburtsdatum_geaendert',
    jsonb_build_object('geburtsdatum', jsonb_build_object('alt', p_alt, 'neu', p_neu)),
    private.handelnde_person(), private.anmeldung());

  for v_empfaenger in
    -- Nur wer volle Rechte ausüben kann, und nicht, wer geändert hat
    -- (Entscheidung Lucas zu Frage 6, 08.12.2026).
    select distinct v.person_id
    from private.personen_mit_vollen_rechten() v
    where v.person_id is distinct from private.handelnde_person()
  loop
    perform private.benachrichtigen(
      v_empfaenger, p_person, 'geburtsdatum_geaendert',
      'Geburtsdatum geändert',
      format('Bei %s steht jetzt der %s als Geburtsdatum (vorher: %s). Daran hängen Volljährigkeit und Vertretung.',
             private.person_name(p_person),
             coalesce(to_char(p_neu, 'DD.MM.YYYY'), 'keins'),
             coalesce(to_char(p_alt, 'DD.MM.YYYY'), 'keins')));
  end loop;
end;
$$;

/** Schreibt eine geprüfte Änderung in die Stammdaten einer Person. */
create function private.person_schreiben(p_person uuid, p_aenderung jsonb, p_mit_email boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_eingabe jsonb := private.person_eingabe(p_aenderung, p_mit_email);
  v_alt     public.personen;
  v_neu     public.personen;
  v_sqlstate text;
  v_regel    text;
begin
  select * into v_alt from public.personen where id = p_person for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  begin
    v_neu := jsonb_populate_record(v_alt, v_eingabe);

    update public.personen p set
      vorname              = v_neu.vorname,
      nachname             = v_neu.nachname,
      titel                = v_neu.titel,
      geschlecht           = v_neu.geschlecht,
      anrede               = v_neu.anrede,
      geburtsdatum         = v_neu.geburtsdatum,
      email                = v_neu.email,
      telefon              = v_neu.telefon,
      mobil                = v_neu.mobil,
      strasse              = v_neu.strasse,
      plz                  = v_neu.plz,
      ort                  = v_neu.ort,
      land                 = v_neu.land,
      staatsangehoerigkeit = v_neu.staatsangehoerigkeit,
      notfall_name         = v_neu.notfall_name,
      notfall_telefon      = v_neu.notfall_telefon,
      notfall_beziehung    = v_neu.notfall_beziehung,
      lk                   = v_neu.lk,
      nuliga_id            = v_neu.nuliga_id
    where p.id = p_person;
  exception
    when not_null_violation then
      raise exception 'Vor- und Nachname sind Pflicht.' using errcode = 'invalid_parameter_value';
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
      raise exception 'Ein Wert hat das falsche Format.' using errcode = 'invalid_parameter_value';
    when check_violation or unique_violation then
      get stacked diagnostics v_sqlstate = returned_sqlstate, v_regel = constraint_name;
      perform private.person_fehler(v_sqlstate, v_regel);
  end;

  if v_neu.geburtsdatum is distinct from v_alt.geburtsdatum then
    perform private.geburtsdatum_melden(p_person, v_alt.geburtsdatum, v_neu.geburtsdatum);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.1 Für die Person
-- ---------------------------------------------------------------------------

/**
 * Wer bin ich: die handelnde Person, ihre wirksamen Rollen, ob sie Mitglied
 * ist, der Stand des Onboardings und die Personen, für die sie handeln darf
 * oder zahlt. Grundlage des Umschalters. Ersetzt ich, mein_zugang und
 * am_i_admin.
 *
 * Ein Konto ohne Zugang (gesperrt, pausiert, gelöscht, ohne Person) bekommt
 * zugang = false und den Grund.
 */
create function public.ich()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_konto uuid := private.anmeldung();
  v_ich   uuid;
  v_p     public.personen;
begin
  if v_konto is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  v_ich := private.handelnde_person();

  if v_ich is null then
    select * into v_p from public.personen where auth_user_id = v_konto;
    return jsonb_build_object(
      'zugang', private.ist_theke(),
      'grund', case
                 when v_p.id is null then case when private.ist_theke() then null else 'keine_person' end
                 when v_p.geloescht_am is not null then 'geloescht'
                 when v_p.gesperrt_am is not null then 'gesperrt'
                 when v_p.zugang_pausiert_am is not null then 'pausiert'
               end,
      'theke', private.ist_theke(),
      'person', null,
      'rollen', '[]'::jsonb,
      'volle_rechte', false,
      'mitglied', false,
      'onboarding_offen', false,
      'personen', '[]'::jsonb);
  end if;

  select * into v_p from public.personen where id = v_ich;

  return jsonb_build_object(
    'zugang', true,
    'grund', null,
    'theke', private.ist_theke(),
    'person', jsonb_build_object('id', v_p.id, 'vorname', v_p.vorname, 'nachname', v_p.nachname),
    'rollen', coalesce((
        select jsonb_agg(r.rolle order by r.rolle)
        from public.rollen r
        where r.person_id = v_ich and private.hat_rolle(r.rolle)), '[]'::jsonb),
    'volle_rechte', private.hat_volle_rechte(),
    'mitglied', private.ist_mitglied(v_ich),
    'onboarding_offen', v_p.onboarding_abgeschlossen_am is null,
    'personen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', p.id,
                 'vorname', p.vorname,
                 'nachname', p.nachname,
                 'minderjaehrig', private.ist_minderjaehrig(p.id),
                 'mitglied', private.ist_mitglied(p.id),
                 'art', z.art)
               order by z.reihe, lower(p.nachname), lower(p.vorname))
        from (
          select v_ich as id, 'selbst' as art, 0 as reihe
          union all
          select v.vertretene_id, 'vertretung', 1
          from public.vertretungen v
          where v.vertreter_id = v_ich
            and v.beendet_am is null
            and private.heute() < v.gueltig_bis
          union
          select m.person_id, 'zahler', 2
          from public.mitgliedschaften m
          where m.zahler_id = v_ich
            and private.zahler_von(m.person_id) = v_ich
            and not private.darf_handeln_fuer(m.person_id)
        ) z
        join public.personen p on p.id = z.id
        -- Gelöschte Personen stehen nicht im Umschalter.
        where p.geloescht_am is null), '[]'::jsonb));
end;
$$;

/** Stammdaten und laufende oder letzte Mitgliedschaft der betroffenen Person. */
create function public.mein_profil()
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
    'minderjaehrig', private.ist_minderjaehrig(v_person),
    'mitglied', private.ist_mitglied(v_person),
    'mitgliedschaft', case when v_m.id is null then null else jsonb_build_object(
      'nummer', v_m.nummer,
      'beginn', v_m.beginn,
      'ende', v_m.ende,
      'gekuendigt_am', v_m.gekuendigt_am,
      'spielrecht', v_m.spielrecht,
      'spielrecht_seit', v_m.spielrecht_seit) end);
end;
$$;

/**
 * Ändert die Stammdaten der betroffenen Person. Nicht änderbar: E-Mail-Adresse
 * (läuft über Supabase Auth), Anmeldung und technische Spalten. Minderjährige
 * ändern ihre Daten nicht selbst, das tut der Elternteil.
 */
create function public.person_aendern(p_aenderung jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('daten_aendern') then
    raise exception 'Deine Daten ändert dein Elternteil.'
      using errcode = 'insufficient_privilege';
  end if;

  perform private.person_schreiben(v_person, p_aenderung, false);
end;
$$;

/**
 * Namensverzeichnis: alle Personen mit laufender Mitgliedschaft, auch ohne
 * Zugang. Für Mitglieder und die Theke.
 */
create function public.verzeichnis(p_suche text default null)
returns table (id uuid, vorname text, nachname text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_suche text := lower(nullif(btrim(coalesce(p_suche, '')), ''));
begin
  if not (private.ist_mitglied() or private.ist_theke()) then
    raise exception 'Das Verzeichnis sehen nur Mitglieder.'
      using errcode = 'insufficient_privilege';
  end if;

  return query
    select p.id, p.vorname, p.nachname
    from public.personen p
    where private.mitgliedschaft_am(p.id) is not null
      -- Gesperrte und gelöschte Personen stehen nicht darin; die Verwaltung
      -- findet sie über personen_uebersicht (Entscheidung Lucas, 08.12.2026).
      and p.gesperrt_am is null
      and p.geloescht_am is null
      and (v_suche is null
           or strpos(lower(p.vorname || ' ' || p.nachname), v_suche) > 0
           or strpos(lower(p.nachname || ' ' || p.vorname), v_suche) > 0)
    order by lower(p.nachname), lower(p.vorname);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.2 Für die Verwaltung (volle Rechte)
-- ---------------------------------------------------------------------------

/**
 * Liste der Personen mit Mitgliedsstand. Filter: mitglieder, ausgetreten,
 * ohne_mitgliedschaft, gesperrt, alle.
 *
 * stand: mitglied (laufende Mitgliedschaft), kuenftig (beginnt später),
 * ausgetreten (letzte ist beendet), ohne_mitgliedschaft.
 */
create function public.personen_uebersicht(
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

  if coalesce(p_filter, '') not in ('mitglieder', 'ausgetreten', 'ohne_mitgliedschaft', 'gesperrt', 'alle') then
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
            else true
          end
    order by lower(z.nachname), lower(z.vorname)
    limit least(greatest(coalesce(p_limit, 500), 0), 1000);
end;
$$;

/** Die Akte einer Person: Stammdaten, Mitgliedschaften, Rollen, Vertretungen. */
create function public.person_akte(p_person_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_p public.personen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_p from public.personen where id = p_person_id;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return jsonb_build_object(
    'person', to_jsonb(v_p) - 'altdaten',
    'minderjaehrig', private.ist_minderjaehrig(v_p.id),
    'mitglied', private.ist_mitglied(v_p.id),
    'mitgliedschaften', coalesce((
        select jsonb_agg(to_jsonb(m) - 'altdaten' order by m.beginn desc)
        from public.mitgliedschaften m where m.person_id = v_p.id), '[]'::jsonb),
    'rollen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'rolle', r.rolle, 'erteilt_am', r.erteilt_am, 'erteilt_von', r.erteilt_von)
               order by r.rolle)
        from public.rollen r where r.person_id = v_p.id), '[]'::jsonb),
    'vertretungen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', v.id,
                 'vertreter_id', v.vertreter_id,
                 'vertreter_name', private.person_name(v.vertreter_id),
                 'vertretene_id', v.vertretene_id,
                 'vertretene_name', private.person_name(v.vertretene_id),
                 'art', v.art,
                 'gueltig_bis', v.gueltig_bis,
                 'beendet_am', v.beendet_am,
                 'gueltig', v.beendet_am is null and private.heute() < v.gueltig_bis)
               order by v.angelegt_am desc)
        from public.vertretungen v
        where v.vertreter_id = v_p.id or v.vertretene_id = v_p.id), '[]'::jsonb));
end;
$$;

/**
 * Legt eine Person an, auf Wunsch mit Mitgliedschaft. p_daten: Stammdaten wie
 * bei person_aendern_verwaltung, Vor- und Nachname sind Pflicht.
 * p_mitgliedschaft: nummer (sonst die nächste freie), beginn (sonst heute).
 */
create function public.person_anlegen(p_daten jsonb, p_mitgliedschaft jsonb default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_eingabe  jsonb;
  v_neu      public.personen;
  v_id       uuid;
  v_feld     text;
  v_nummer   text;
  v_beginn   date;
  v_sqlstate text;
  v_regel    text;
begin
  perform private.pruefe_volle_rechte();

  v_eingabe := private.person_eingabe(p_daten, true);

  if v_eingabe ->> 'vorname' is null or v_eingabe ->> 'nachname' is null then
    raise exception 'Vor- und Nachname sind Pflicht.' using errcode = 'invalid_parameter_value';
  end if;

  if p_mitgliedschaft is not null then
    if jsonb_typeof(p_mitgliedschaft) <> 'object' then
      raise exception 'Die Angaben zur Mitgliedschaft sind ungültig.'
        using errcode = 'invalid_parameter_value';
    end if;
    for v_feld in select jsonb_object_keys(p_mitgliedschaft) loop
      if not (v_feld = any (array['nummer', 'beginn'])) then
        raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
      end if;
    end loop;
    begin
      v_beginn := coalesce(nullif(btrim(p_mitgliedschaft ->> 'beginn'), '')::date, private.heute());
    exception when invalid_datetime_format or datetime_field_overflow then
      raise exception 'Der Beginn hat das falsche Format.' using errcode = 'invalid_parameter_value';
    end;
    v_nummer := coalesce(nullif(btrim(p_mitgliedschaft ->> 'nummer'), ''),
                         private.naechste_mitgliedsnummer());
  end if;

  begin
    v_neu := jsonb_populate_record(null::public.personen, v_eingabe);

    insert into public.personen (
      vorname, nachname, titel, geschlecht, anrede, geburtsdatum, email,
      telefon, mobil, strasse, plz, ort, land, staatsangehoerigkeit,
      notfall_name, notfall_telefon, notfall_beziehung, lk, nuliga_id
    ) values (
      v_neu.vorname, v_neu.nachname, v_neu.titel, v_neu.geschlecht, v_neu.anrede,
      v_neu.geburtsdatum, v_neu.email, v_neu.telefon, v_neu.mobil, v_neu.strasse,
      v_neu.plz, v_neu.ort, v_neu.land, v_neu.staatsangehoerigkeit,
      v_neu.notfall_name, v_neu.notfall_telefon, v_neu.notfall_beziehung,
      v_neu.lk, v_neu.nuliga_id
    )
    returning id into v_id;
  exception
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
      raise exception 'Ein Wert hat das falsche Format.' using errcode = 'invalid_parameter_value';
    when check_violation or unique_violation then
      get stacked diagnostics v_sqlstate = returned_sqlstate, v_regel = constraint_name;
      perform private.person_fehler(v_sqlstate, v_regel);
  end;

  if p_mitgliedschaft is not null then
    begin
      insert into public.mitgliedschaften (person_id, nummer, beginn)
      values (v_id, v_nummer, v_beginn);
    exception
      when unique_violation then
        raise exception 'Diese Mitgliedsnummer ist schon vergeben.' using errcode = 'unique_violation';
      when check_violation then
        raise exception 'Die Mitgliedsnummer ist zu lang.' using errcode = 'invalid_parameter_value';
    end;
  end if;

  return v_id;
end;
$$;

/** Wie person_aendern, für eine beliebige Person und zusätzlich mit E-Mail-Adresse. */
create function public.person_aendern_verwaltung(p_person_id uuid, p_aenderung jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.person_schreiben(p_person_id, p_aenderung, true);
end;
$$;

/** Sperrt eine Person oder hebt die Sperre auf. Nicht für sich selbst. */
create function public.person_sperren(p_person_id uuid, p_gesperrt boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if p_gesperrt is null then
    raise exception 'Es fehlt, ob gesperrt oder entsperrt werden soll.' using errcode = 'invalid_parameter_value';
  end if;

  if p_gesperrt and p_person_id = private.handelnde_person() then
    raise exception 'Du kannst dich nicht selbst sperren.' using errcode = 'check_violation';
  end if;

  update public.personen p
     set gesperrt_am  = case when p_gesperrt then coalesce(p.gesperrt_am, now()) end,
         gesperrt_von = case when p_gesperrt then coalesce(p.gesperrt_von, private.handelnde_person()) end
   where p.id = p_person_id;

  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/** Ändert Nummer, Beginn, Spielrecht und Notizen einer Mitgliedschaft. */
create function public.mitgliedschaft_aendern(p_id uuid, p_aenderung jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_erlaubt constant text[] := array['nummer', 'beginn', 'spielrecht', 'spielrecht_seit', 'notizen'];
  v_alt   public.mitgliedschaften;
  v_neu   public.mitgliedschaften;
  v_feld  text;
  v_wert  jsonb;
  v_norm  jsonb := '{}'::jsonb;
  v_regel text;
  v_admins_vorher integer;
begin
  perform private.pruefe_volle_rechte();
  v_admins_vorher := private.aktive_admins_ohne(null);

  if p_aenderung is null or jsonb_typeof(p_aenderung) <> 'object' then
    raise exception 'Es fehlt, was geändert werden soll.' using errcode = 'invalid_parameter_value';
  end if;

  for v_feld, v_wert in select e.key, e.value from jsonb_each(p_aenderung) e loop
    if not (v_feld = any (v_erlaubt)) then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_typeof(v_wert) not in ('string', 'null') then
      raise exception 'Das Feld % braucht einen Text.', v_feld using errcode = 'invalid_parameter_value';
    end if;
    v_norm := v_norm || jsonb_build_object(v_feld, nullif(btrim(v_wert #>> '{}'), ''));
  end loop;

  select * into v_alt from public.mitgliedschaften where id = p_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;

  begin
    v_neu := jsonb_populate_record(v_alt, v_norm);

    update public.mitgliedschaften m set
      nummer          = v_neu.nummer,
      beginn          = v_neu.beginn,
      spielrecht      = v_neu.spielrecht,
      spielrecht_seit = v_neu.spielrecht_seit,
      notizen         = v_neu.notizen
    where m.id = p_id;
  exception
    when not_null_violation then
      raise exception 'Nummer, Beginn und Spielrecht sind Pflicht.' using errcode = 'invalid_parameter_value';
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
      raise exception 'Ein Wert hat das falsche Format.' using errcode = 'invalid_parameter_value';
    when unique_violation then
      raise exception 'Diese Mitgliedsnummer ist schon vergeben.' using errcode = 'unique_violation';
    when exclusion_violation then
      raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
        using errcode = 'check_violation';
    when check_violation then
      get stacked diagnostics v_regel = constraint_name;
      if v_regel = 'mitgliedschaften_zeitraum' then
        raise exception 'Der Beginn liegt nach dem Ende.' using errcode = 'check_violation';
      end if;
      raise exception 'Eine Angabe ist zu lang.' using errcode = 'invalid_parameter_value';
  end;

  -- Wie bei rolle_setzen: Ein verschobener Beginn darf der letzten Person
  -- mit vollen Rechten nicht die laufende Mitgliedschaft und damit die
  -- Rechte nehmen.
  if v_admins_vorher > 0 and private.aktive_admins_ohne(null) = 0 then
    raise exception 'Dann hätte niemand mehr volle Rechte.' using errcode = 'check_violation';
  end if;
end;
$$;

/**
 * Erteilt oder entzieht eine Rolle. Volle Rechte bekommt nur, wer einen
 * Zugang hat. Die letzte Person mit vollen Rechten, die sie ausüben kann,
 * behält sie; wer Vorstand und App Admin ist, gibt eine der beiden ab.
 */
create function public.rolle_setzen(p_person_id uuid, p_rolle public.rolle, p_erteilt boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_voll boolean := p_rolle in ('vorstand', 'app_admin');
begin
  perform private.pruefe_volle_rechte();

  if p_rolle is null or p_erteilt is null then
    raise exception 'Rolle und Entscheidung fehlen.' using errcode = 'invalid_parameter_value';
  end if;

  if not exists (select 1 from public.personen where id = p_person_id) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_erteilt then
    if v_voll and not exists (select 1 from public.personen
                               where id = p_person_id and auth_user_id is not null) then
      raise exception 'Vorstand oder App Admin wird nur, wer einen Zugang hat.'
        using errcode = 'check_violation';
    end if;

    insert into public.rollen (person_id, rolle, erteilt_von)
    values (p_person_id, p_rolle, private.handelnde_person())
    on conflict do nothing;
  else
    if v_voll
       and exists (select 1 from public.rollen where person_id = p_person_id and rolle = p_rolle)
       and private.aktive_admins_ohne(p_person_id, p_rolle) = 0 then
      raise exception 'Die letzte Person mit vollen Rechten kann die Rolle nicht abgeben. '
                      'Bitte zuerst eine weitere Person zum Vorstand oder App Admin machen.'
        using errcode = 'check_violation';
    end if;

    delete from public.rollen where person_id = p_person_id and rolle = p_rolle;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Für die Edge Function member-login (nur service_role)
--
-- Die Edge Function ruft mit dem Service-Schlüssel auf, ohne angemeldete
-- Person. execute hat nur service_role; zusätzlich lehnen die Funktionen
-- jeden Aufruf mit angemeldetem Konto ab.
-- ---------------------------------------------------------------------------

/** Verknüpft eine Anmeldung mit einer Person. */
create function public.anmeldung_verknuepfen(p_person_id uuid, p_auth_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_p     public.personen;
  v_email text;
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Anmeldedienst.' using errcode = 'insufficient_privilege';
  end if;

  if p_auth_user_id is null then
    raise exception 'Die Anmeldung fehlt.' using errcode = 'invalid_parameter_value';
  end if;

  select lower(u.email) into v_email from auth.users u where u.id = p_auth_user_id;
  if not found then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select * into v_p from public.personen where id = p_person_id for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_p.geloescht_am is not null then
    raise exception 'Ein gelöschtes Konto bekommt keinen Zugang.' using errcode = 'check_violation';
  end if;

  if v_p.auth_user_id is not null and v_p.auth_user_id <> p_auth_user_id then
    raise exception 'Diese Person hat bereits einen Zugang.' using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.personen
              where auth_user_id = p_auth_user_id and id <> p_person_id) then
    raise exception 'Dieser Zugang gehört bereits zu einer anderen Person.' using errcode = 'check_violation';
  end if;

  -- Anmeldung und Person gehören zur selben Adresse. Sonst hätte jemand Zugang
  -- zu einer Person, deren Nachrichten an eine andere Adresse gehen.
  if v_email is null then
    raise exception 'Die Anmeldung hat keine E-Mail-Adresse.' using errcode = 'invalid_parameter_value';
  end if;
  if v_p.email is not null and lower(v_p.email::text) <> v_email then
    raise exception 'Die Anmeldung gehört zu einer anderen E-Mail-Adresse als die Person.'
      using errcode = 'invalid_parameter_value';
  end if;

  begin
    update public.personen p
       set auth_user_id  = p_auth_user_id,
           email         = coalesce(p.email, v_email::extensions.citext),
           eingeladen_am = coalesce(p.eingeladen_am, now())
     where p.id = p_person_id;
  exception when unique_violation then
    raise exception 'Diese E-Mail-Adresse ist schon vergeben.' using errcode = 'unique_violation';
  end;
end;
$$;

/** Was member-login über eine Person wissen muss. */
create function public.person_fuer_anmeldung(p_person_id uuid)
returns table (id uuid, email text, auth_user_id uuid, name text, gesperrt boolean, geloescht boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Anmeldedienst.' using errcode = 'insufficient_privilege';
  end if;

  return query
    select p.id, p.email::text, p.auth_user_id, p.vorname || ' ' || p.nachname,
           p.gesperrt_am is not null, p.geloescht_am is not null
    from public.personen p
    where p.id = p_person_id;
end;
$$;

/** Stand der Anmeldung einer Person, mit Grund, wenn sie keinen Zugang bekommen kann. */
create function public.anmeldung_stand(p_person_id uuid)
returns table (
  hat_zugang boolean, email text, eingeladen_am timestamptz, gesperrt_am timestamptz,
  letzte_anmeldung timestamptz, volle_rechte boolean, grund text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Anmeldedienst.' using errcode = 'insufficient_privilege';
  end if;

  return query
    select p.auth_user_id is not null,
           p.email::text,
           p.eingeladen_am,
           p.gesperrt_am,
           u.last_sign_in_at,
           -- Wie hat_volle_rechte(): Rolle und laufende Mitgliedschaft.
           exists (select 1 from public.rollen r
                    where r.person_id = p.id and r.rolle in ('vorstand', 'app_admin'))
             and private.mitgliedschaft_am(p.id) is not null,
           case
             when p.geloescht_am is not null then 'Gelöschte Konten bekommen keinen Zugang.'
             when p.email is null then 'Ohne E-Mail-Adresse gibt es keinen Zugang.'
           end
    from public.personen p
    left join auth.users u on u.id = p.auth_user_id
    where p.id = p_person_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;

grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.ich() to authenticated;
grant execute on function public.mein_profil() to authenticated;
grant execute on function public.person_aendern(jsonb) to authenticated;
grant execute on function public.verzeichnis(text) to authenticated;

grant execute on function public.personen_uebersicht(text, text, integer) to authenticated;
grant execute on function public.person_akte(uuid) to authenticated;
grant execute on function public.person_anlegen(jsonb, jsonb) to authenticated;
grant execute on function public.person_aendern_verwaltung(uuid, jsonb) to authenticated;
grant execute on function public.person_sperren(uuid, boolean) to authenticated;
grant execute on function public.mitgliedschaft_aendern(uuid, jsonb) to authenticated;
grant execute on function public.rolle_setzen(uuid, public.rolle, boolean) to authenticated;

grant execute on function public.anmeldung_verknuepfen(uuid, uuid) to service_role;
grant execute on function public.person_fuer_anmeldung(uuid) to service_role;
grant execute on function public.anmeldung_stand(uuid) to service_role;
