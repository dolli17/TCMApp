-- ===========================================================================
-- Das erste Konto mit vollen Rechten in einer leeren Datenbank.
--
-- Personen anlegen und Rollen vergeben darf nur, wer volle Rechte hat. In
-- einer neuen Datenbank ohne seed.sql (Prod) hat die niemand, und es gäbe
-- keinen Weg in die Verwaltung. Auch das Onboarding führte nicht hin: Es
-- verlangt ein SEPA-Mandat, das erst geht, wenn jemand in der Verwaltung die
-- Gläubiger-ID des Vereins eingetragen hat.
--
-- Die Funktion läuft nur von Hand im SQL-Editor (docs/goLive.md, „Erstes
-- Konto mit vollen Rechten“). Sie hilft auch, wenn später niemand mehr volle
-- Rechte ausüben kann.
--
-- Abwärtskompatibel: nur eine neue Funktion, kein Client darf sie aufrufen.
-- ===========================================================================

/**
 * Macht das Konto mit dieser E-Mail-Adresse zum ersten mit vollen Rechten und
 * gibt die Id der Person zurück. Das Konto muss es in auth.users schon geben,
 * bestätigt: Sonst bekäme nach einem Tippfehler ein Fremder die Rechte.
 *
 * Gibt es zur Adresse schon eine Person, gilt sie, sonst entsteht eine neue.
 * Ebenso die Mitgliedschaft: Ohne laufende wirkt keine Rolle
 * (private.hat_rolle). Das Onboarding gilt als abgeschlossen.
 *
 * Lehnt ab, sobald jemand volle Rechte ausüben kann.
 */
create function private.erstes_verwaltungskonto(
  p_email    text,
  p_vorname  text,
  p_nachname text,
  p_rolle    public.rolle
)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_email  text := lower(btrim(p_email));
  v_konto  uuid;
  v_person uuid;
begin
  if p_rolle is null or p_rolle not in ('vorstand', 'app_admin') then
    raise exception 'Das erste Konto wird Vorstand oder App Admin.' using errcode = 'invalid_parameter_value';
  end if;

  perform pg_advisory_xact_lock(hashtext('erstes_verwaltungskonto'));
  if private.aktive_admins_ohne(null) > 0 then
    raise exception 'Es gibt schon jemanden mit vollen Rechten. Weitere Rollen bitte in der Verwaltung vergeben.'
      using errcode = 'check_violation';
  end if;

  select u.id into v_konto
  from auth.users u
  where lower(u.email) = v_email and u.email_confirmed_at is not null;
  if not found then
    raise exception 'Zu dieser E-Mail-Adresse gibt es kein bestätigtes Konto. Bitte zuerst in Supabase unter „Authentication“ anlegen.'
      using errcode = 'no_data_found';
  end if;

  select p.id into v_person from public.personen p where lower(p.email::text) = v_email;
  if not found then
    insert into public.personen (vorname, nachname, email)
    values (btrim(p_vorname), btrim(p_nachname), v_email)
    returning id into v_person;
  end if;

  if private.mitgliedschaft_am(v_person) is null then
    insert into public.mitgliedschaften (person_id, nummer, beginn)
    values (v_person, private.naechste_mitgliedsnummer(), private.heute());
  end if;

  perform public.anmeldung_verknuepfen(v_person, v_konto);

  insert into public.rollen (person_id, rolle) values (v_person, p_rolle) on conflict do nothing;

  update public.personen
     set onboarding_abgeschlossen_am = coalesce(onboarding_abgeschlossen_am, now())
   where id = v_person;

  -- Etwa bei einer gesperrten Person: Dann lieber nichts als ein Konto, das
  -- nur so aussieht.
  if private.aktive_admins_ohne(null) = 0 then
    raise exception 'Diese Person kann keine vollen Rechte ausüben. Ist sie gesperrt?'
      using errcode = 'check_violation';
  end if;

  return v_person;
end;
$$;

revoke execute on function private.erstes_verwaltungskonto(text, text, text, public.rolle)
  from public, anon, authenticated, service_role;
