-- ===========================================================================
-- Umbau Paket 2: Onboarding
--
-- Spezifikation: docs/umbau/02-antrag-onboarding-lebenslauf.md, Abschnitt 5.
--
-- Erweiterungsstelle: private.onboarding_schritte ist die einzige Stelle, die
-- die Schritte des Onboardings kennt. Paket 4 ergänzt dort den Schritt sepa,
-- Paket 8 den Schritt einstellungen.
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
 * Das Onboarding der handelnden Person: Schritte, Abschluss, fehlende
 * Stammdaten, offene Rechtstexte (bisher my_onboarding).
 */
create function public.mein_onboarding()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.handelnde_person();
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
    'offene_rechtstexte', to_jsonb(private.offene_rechtstexte(v_p.id)));
end;
$$;

/**
 * Speichert die Stammdaten im Onboarding über private.person_selbst_schreiben und
 * bestätigt sie. Danach darf nichts fehlen.
 */
create function public.onboarding_stammdaten_speichern(p_daten jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.handelnde_person();
  v_p      public.personen;
  v_fehlt  text[];
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  perform private.person_selbst_schreiben(v_person, p_daten);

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
 * Schließt das Onboarding der handelnden Person ab. Fehlt ein Pflichtschritt:
 * "Es fehlt noch: …", im detail die Schlüssel mit Komma. Ist es schon
 * abgeschlossen, kommt der alte Zeitpunkt zurück.
 */
create function public.onboarding_abschliessen()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.handelnde_person();
  v_p      public.personen;
  v_fehlt  text[];
  v_namen  text[];
  v_jetzt  timestamptz := now();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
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
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.mein_onboarding() from public, anon, authenticated;
revoke execute on function public.onboarding_stammdaten_speichern(jsonb) from public, anon, authenticated;
revoke execute on function public.onboarding_abschliessen() from public, anon, authenticated;

-- Was Policies aufrufen (aus Paket 1, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.mein_onboarding() to authenticated;
grant execute on function public.onboarding_stammdaten_speichern(jsonb) to authenticated;
grant execute on function public.onboarding_abschliessen() to authenticated;
