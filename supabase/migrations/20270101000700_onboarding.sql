-- ===========================================================================
-- Umbau Paket 2: Onboarding, Zugang für das Kind, Vertretung, 18. Geburtstag
--
-- Spezifikation: docs/umbau/02-antrag-onboarding-lebenslauf.md, Abschnitte 5
-- und 6.
--
-- Erweiterungsstelle: private.onboarding_schritte ist die einzige Stelle, die
-- die Schritte des Onboardings kennt. Paket 4 ergänzt dort den Schritt sepa,
-- Paket 8 den Schritt einstellungen.
--
-- ich() aus Paket 1 wird ersetzt: Je Eintrag in personen kommt
-- onboarding_offen dazu (5.3). Sonst ist die Funktion unverändert.
--
-- private.volljaehrigkeit_lauf setzt personen.volljaehrig_gemeldet_am; die
-- Spalte entsteht mit den übrigen Spalten aus 2.7 in
-- 20270101000800_lebenslauf.sql. PL/pgSQL löst Namen erst beim Aufruf auf.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 5.1 Schritte
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Die Schritte des Onboardings einer Person, in ihrer
 * Reihenfolge, mit Pflicht und Stand. Die einzige Stelle, die Schritte kennt.
 *
 *   passwort        Pflicht mit eigenem Zugang; erledigt mit Passwort
 *   stammdaten      Pflicht; bestätigt und nichts fehlt
 *   rechtliches     Pflicht; keine offenen Rechtstexte
 *   notfallkontakt  Pflicht für Minderjährige; Name und Telefon
 *   einwilligungen  freiwillig; ein Wert zu einer Einwilligung
 *   tennis          freiwillig; LK oder nuLiga-ID
 *
 * Paket 4 ergänzt sepa, Paket 8 einstellungen.
 */
create function private.onboarding_schritte(p_person uuid)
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
    (5, 'einwilligungen',
        false,
        exists (select 1 from public.merkmale m
                 join public.merkmalsarten a on a.id = m.merkmalsart_id
                 where m.person_id = p.id and a.einwilligung)),
    (6, 'tennis',
        false,
        p.lk is not null or p.nuliga_id is not null)
  ) as s(reihe, schluessel, pflicht, erledigt)
  where p.id = p_person
  order by s.reihe;
$$;

/** Die Pflichtschritte, die noch fehlen, in ihrer Reihenfolge. */
create function private.onboarding_fehlt(p_person uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(s.schluessel), '{}'::text[])
  from private.onboarding_schritte(p_person) s
  where s.pflicht and not s.erledigt;
$$;

-- ---------------------------------------------------------------------------
-- 5.2 RPCs
-- ---------------------------------------------------------------------------

/**
 * Das Onboarding der betroffenen Person: Schritte, Abschluss, fehlende
 * Stammdaten, offene Rechtstexte. Dazu jede Person, für die die handelnde
 * Person handeln darf, mit onboarding_offen (bisher my_onboarding).
 */
create function public.mein_onboarding()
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

/**
 * Speichert die Stammdaten im Onboarding über private.person_schreiben und
 * bestätigt sie. Danach darf nichts fehlen. Minderjährige nicht selbst.
 */
create function public.onboarding_stammdaten_speichern(p_daten jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_p      public.personen;
  v_fehlt  text[];
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('daten_aendern') then
    raise exception 'Deine Daten ändert dein Elternteil.' using errcode = 'insufficient_privilege';
  end if;

  perform private.person_schreiben(v_person, p_daten, false);

  select * into v_p from public.personen where id = v_person;
  v_fehlt := private.fehlende_stammdaten(v_p.geburtsdatum, v_p.geschlecht, v_p.strasse, v_p.plz,
                                         v_p.ort, v_p.telefon, v_p.mobil);
  if cardinality(v_fehlt) > 0 then
    raise exception 'Bitte noch angeben: %.', array_to_string(v_fehlt, ', ')
      using errcode = 'invalid_parameter_value';
  end if;

  update public.personen p
     set onboarding_stammdaten_am = now(),
         anrede = coalesce(p.anrede, private.anrede_aus_geschlecht(p.geschlecht))
   where p.id = v_person;
end;
$$;

/**
 * Schließt das Onboarding der betroffenen Person ab. Fehlt ein Pflichtschritt:
 * "Es fehlt noch: …", im detail die Schlüssel mit Komma. Ist es schon
 * abgeschlossen, kommt der alte Zeitpunkt zurück. Minderjährige nicht selbst.
 */
create function public.onboarding_abschliessen()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_p      public.personen;
  v_fehlt  text[];
  v_namen  text[];
  v_jetzt  timestamptz := now();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('daten_aendern') then
    raise exception 'Das Onboarding schließt dein Elternteil für dich ab.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = v_person for update;

  if v_p.onboarding_abgeschlossen_am is not null then
    return v_p.onboarding_abgeschlossen_am;
  end if;

  v_fehlt := private.onboarding_fehlt(v_person);

  if cardinality(v_fehlt) > 0 then
    select array_agg(case k
             when 'passwort'       then 'Passwort'
             when 'stammdaten'     then 'Stammdaten'
             when 'rechtliches'    then 'Zustimmung zu den Rechtstexten'
             when 'notfallkontakt' then 'Notfallkontakt'
             else k
           end order by o)
      into v_namen
    from unnest(v_fehlt) with ordinality as u(k, o);

    raise exception 'Es fehlt noch: %.', array_to_string(v_namen, ', ')
      using errcode = 'check_violation', detail = array_to_string(v_fehlt, ',');
  end if;

  update public.personen set onboarding_abgeschlossen_am = v_jetzt where id = v_person;
  return v_jetzt;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.3 ich() erweitern
-- ---------------------------------------------------------------------------

/**
 * Wie in Paket 1 (20270101000400_personen_rpcs.sql), dazu je Eintrag in
 * personen das Feld onboarding_offen. Der Client führt nach der Anmeldung
 * zuerst durch die offenen Onboardings.
 */
create or replace function public.ich()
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
                 'art', z.art,
                 'onboarding_offen', p.onboarding_abgeschlossen_am is null)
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

-- ---------------------------------------------------------------------------
-- 6. Zugang für das Kind
-- ---------------------------------------------------------------------------

/**
 * Prüft, dass die handelnde Person als Vertreter für die betroffene handelt,
 * und liefert die betroffene. Das Kind selbst und die Verwaltung rufen die
 * RPCs zum Kind-Zugang nicht auf.
 */
create function private.pruefe_vertreter()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_ich    uuid := private.handelnde_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  if v_person = v_ich then
    raise exception 'Den Zugang für ein Kind richtet der Elternteil ein.' using errcode = 'insufficient_privilege';
  end if;
  return v_person;
end;
$$;

/**
 * Trägt die E-Mail-Adresse des Kindes ein, damit es einen Zugang bekommen
 * kann. Den Zugang selbst legt die Edge Function an.
 */
create function public.kind_zugang_vorbereiten(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kind  uuid := private.pruefe_vertreter();
  v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
  v_k     public.personen;
begin
  if v_email is null or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
     or char_length(v_email) > 254 then
    raise exception 'Bitte eine gültige E-Mail-Adresse angeben.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_k from public.personen where id = v_kind for update;

  if v_k.auth_user_id is not null then
    raise exception 'Dieses Kind hat schon einen Zugang.' using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.personen x
              where x.id = private.handelnde_person() and x.email = v_email::extensions.citext) then
    raise exception 'Das Kind braucht eine eigene E-Mail-Adresse, nicht deine.' using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.personen x
              where x.email = v_email::extensions.citext and x.id <> v_kind) then
    raise exception 'Diese E-Mail-Adresse ist schon vergeben.' using errcode = 'unique_violation';
  end if;

  update public.personen set email = v_email::extensions.citext where id = v_kind;
end;
$$;

/** Pausiert den Zugang des Kindes oder hebt die Pause auf. */
create function public.kind_zugang_pausieren(p_pausiert boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kind uuid := private.pruefe_vertreter();
begin
  if p_pausiert is null then
    raise exception 'Es fehlt, ob pausiert werden soll.' using errcode = 'invalid_parameter_value';
  end if;

  update public.personen p
     set zugang_pausiert_am = case when p_pausiert then coalesce(p.zugang_pausiert_am, now()) end
   where p.id = v_kind;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Vertretung durch die Verwaltung
-- ---------------------------------------------------------------------------

/**
 * Setzt den Vertreter einer minderjährigen Person: beendet eine bestehende
 * Vertretung und legt die neue an. Den Zahler ändert das nicht (Paket 4).
 */
create function public.vertretung_setzen(p_vertretene_id uuid, p_vertreter_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich        uuid;
  v_vertretene public.personen;
  v_vertreter  public.personen;
  v_id         uuid;
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  select * into v_vertretene from public.personen where id = p_vertretene_id for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  select * into v_vertreter from public.personen where id = p_vertreter_id;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_vertretene_id = p_vertreter_id then
    raise exception 'Niemand vertritt sich selbst.' using errcode = 'check_violation';
  end if;
  if v_vertretene.geloescht_am is not null or v_vertreter.geloescht_am is not null then
    raise exception 'Ein gelöschtes Konto kann weder vertreten noch vertreten werden.' using errcode = 'check_violation';
  end if;
  if v_vertretene.geburtsdatum is null then
    raise exception 'Ohne Geburtsdatum gibt es keine Vertretung.' using errcode = 'check_violation';
  end if;
  if not private.ist_minderjaehrig(p_vertretene_id) then
    raise exception 'Vertreten wird nur, wer minderjährig ist.' using errcode = 'check_violation';
  end if;
  if v_vertreter.geburtsdatum is null or private.ist_minderjaehrig(p_vertreter_id) then
    raise exception 'Vertreter ist eine volljährige Person.' using errcode = 'check_violation';
  end if;
  if v_vertreter.gesperrt_am is not null then
    raise exception 'Eine gesperrte Person kann niemanden vertreten.' using errcode = 'check_violation';
  end if;

  update public.vertretungen v
     set beendet_am = now(), beendet_von = v_ich
   where v.vertretene_id = p_vertretene_id and v.beendet_am is null;

  insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis, angelegt_von)
  values (p_vertreter_id, p_vertretene_id, (v_vertretene.geburtsdatum + interval '18 years')::date, v_ich)
  returning id into v_id;

  return v_id;
end;
$$;

/** Beendet eine Vertretung vorzeitig. */
create function public.vertretung_beenden(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v public.vertretungen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_v from public.vertretungen where id = p_id for update;
  if not found then
    raise exception 'Diese Vertretung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_v.beendet_am is not null then
    raise exception 'Diese Vertretung ist schon beendet.' using errcode = 'check_violation';
  end if;

  update public.vertretungen
     set beendet_am = now(), beendet_von = private.handelnde_person()
   where id = p_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. 18. Geburtstag (täglich über pg_cron)
-- ---------------------------------------------------------------------------

/**
 * 1. Vier Wochen vorher: Nachricht an die Person (mit Zugang) und an den
 *    Vertreter, einmal.
 * 2. Am Geburtstag: Die Vertretung endet über gueltig_bis von selbst. Die
 *    Pause fällt weg. Fehlt die eigene Zustimmung zu Rechtstexten, ist das
 *    Onboarding wieder offen. Nachricht an Person und bisherigen Vertreter.
 *    Fiel der Lauf aus, holt ihn ein späterer innerhalb von sieben Tagen
 *    nach. Erledigt ist der Schritt, sobald die Nachricht "volljaehrig" an die
 *    Person ging; sonst bliebe ein pausiertes Kind ohne Vertreter dauerhaft
 *    ausgesperrt.
 * 3. Der Zahler bleibt.
 */
create function private.volljaehrigkeit_lauf()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute  date := private.heute();
  v_p      record;
  v_anzahl integer := 0;
begin
  -- 1. Vier Wochen vorher.
  for v_p in
    select p.id, p.auth_user_id, p.email, (p.geburtsdatum + interval '18 years')::date as tag,
           (select v.vertreter_id from public.vertretungen v
             where v.vertretene_id = p.id and v.beendet_am is null and v_heute < v.gueltig_bis
             limit 1) as vertreter
    from public.personen p
    where p.geloescht_am is null
      and p.geburtsdatum is not null
      and (p.geburtsdatum + interval '18 years')::date > v_heute
      and (p.geburtsdatum + interval '18 years')::date <= v_heute + 28
      and p.volljaehrig_gemeldet_am is null
  loop
    if v_p.auth_user_id is not null then
      perform private.benachrichtigen(v_p.id, v_p.id, 'volljaehrig_bald', 'Bald volljährig',
        format('Am %s wirst du 18. Dann handelst du selbst: Bitte bestätige danach beim Anmelden die Rechtstexte. Bis dahin kannst du keine Plätze buchen.',
               to_char(v_p.tag, 'DD.MM.YYYY')));
    end if;

    if v_p.vertreter is not null then
      perform private.benachrichtigen(v_p.vertreter, v_p.id, 'volljaehrig_bald', 'Bald volljährig',
        format('%s wird am %s 18. Dann endet deine Vertretung; du bleibst Zahler.%s',
               private.person_name(v_p.id), to_char(v_p.tag, 'DD.MM.YYYY'),
               case when v_p.email is null
                    then ' Für einen eigenen Zugang braucht dein Kind jetzt eine eigene E-Mail-Adresse.'
                    else '' end));
    end if;

    update public.personen set volljaehrig_gemeldet_am = now() where id = v_p.id;
    v_anzahl := v_anzahl + 1;
  end loop;

  -- 2. Am Geburtstag.
  for v_p in
    select p.id,
           (select v.vertreter_id from public.vertretungen v
             where v.vertretene_id = p.id and v.beendet_am is null
               and v.gueltig_bis = (p.geburtsdatum + interval '18 years')::date
             limit 1) as vertreter
    from public.personen p
    where p.geloescht_am is null
      and p.geburtsdatum is not null
      and (p.geburtsdatum + interval '18 years')::date between v_heute - 7 and v_heute
      and not exists (select 1 from public.benachrichtigungen b
                       where b.empfaenger_id = p.id and b.betrifft_id = p.id and b.art = 'volljaehrig')
  loop
    update public.personen p
       set zugang_pausiert_am = null,
           onboarding_abgeschlossen_am = case
             when cardinality(private.offene_rechtstexte(p.id)) > 0 then null
             else p.onboarding_abgeschlossen_am end
     where p.id = v_p.id;

    perform private.benachrichtigen(v_p.id, v_p.id, 'volljaehrig', 'Herzlichen Glückwunsch zum 18.',
      'Ab heute handelst du selbst. Bitte bestätige beim nächsten Anmelden die Rechtstexte.');

    if v_p.vertreter is not null then
      perform private.benachrichtigen(v_p.vertreter, v_p.id, 'volljaehrig', 'Volljährig',
        format('%s ist 18 geworden. Deine Vertretung ist damit beendet; du bleibst Zahler.',
               private.person_name(v_p.id)));
    end if;
    v_anzahl := v_anzahl + 1;
  end loop;

  return v_anzahl;
end;
$$;

-- Täglich um 4:30 UTC, in Berlin 5:30 oder 6:30. Ein Name, den es schon
-- gibt, ersetzt den Job.
select cron.schedule('volljaehrigkeit', '30 4 * * *', 'select private.volljaehrigkeit_lauf()');

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.mein_onboarding() from public, anon, authenticated;
revoke execute on function public.onboarding_stammdaten_speichern(jsonb) from public, anon, authenticated;
revoke execute on function public.onboarding_abschliessen() from public, anon, authenticated;
revoke execute on function public.ich() from public, anon, authenticated;
revoke execute on function public.kind_zugang_vorbereiten(text) from public, anon, authenticated;
revoke execute on function public.kind_zugang_pausieren(boolean) from public, anon, authenticated;
revoke execute on function public.vertretung_setzen(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.vertretung_beenden(uuid) from public, anon, authenticated;

-- Was Policies aufrufen (aus Paket 1, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.mein_onboarding() to authenticated;
grant execute on function public.onboarding_stammdaten_speichern(jsonb) to authenticated;
grant execute on function public.onboarding_abschliessen() to authenticated;
grant execute on function public.ich() to authenticated;
grant execute on function public.kind_zugang_vorbereiten(text) to authenticated;
grant execute on function public.kind_zugang_pausieren(boolean) to authenticated;
grant execute on function public.vertretung_setzen(uuid, uuid) to authenticated;
grant execute on function public.vertretung_beenden(uuid) to authenticated;
