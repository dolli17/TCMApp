-- ===========================================================================
-- Umbau Paket 1: Rechte-Kern und Sichtbarkeit der Tabellen
--
-- Spezifikation: docs/umbau/01-grundlagen-personen-rechte.md, Abschnitte 3
-- und 5.
--
-- Wer handelt, kommt ausschließlich aus diesen Funktionen. Sie
-- ersetzen current_member_id, is_member, is_admin, has_role, has_full_rights,
-- hat_zugang und can_view_member. Alle liegen in private, sind stable,
-- security definer und haben einen leeren search_path.
--
-- Clients schreiben in keine Tabelle: authenticated bekommt nur select auf
-- die Spalten, die eine Policy freigibt. Geschrieben wird über RPCs
-- (20270101000400_personen_rpcs.sql).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 3.1 Wer handelt
-- ---------------------------------------------------------------------------

/**
 * Das angemeldete Konto (auth.uid()). Die einzige Stelle neben
 * handelnde_person(), die auth.uid() liest. Gebraucht von ich() für den Grund,
 * warum ein Konto keinen Zugang hat, und vom Protokoll.
 */
create function private.anmeldung()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid();
$$;

/**
 * Die angemeldete Person, sofern weder gesperrt noch gelöscht. Sonst null.
 * Ob sie Mitglied ist, spielt hier keine Rolle: Zugang hat jede Person mit
 * Konto. Jede Person handelt nur für sich.
 */
create function private.handelnde_person()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.id
  from public.personen p
  where p.auth_user_id = (select auth.uid())
    and p.gesperrt_am is null
    and p.geloescht_am is null;
$$;

-- ---------------------------------------------------------------------------
-- 3.2 Mitglied und Rollen
-- ---------------------------------------------------------------------------

/** Die an p_tag laufende Mitgliedschaft von p_person oder null. */
create function private.mitgliedschaft_am(p_person uuid, p_tag date default private.heute())
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id
  from public.mitgliedschaften m
  where m.person_id = p_person
    and m.beginn <= p_tag
    and (m.ende is null or m.ende >= p_tag);
$$;

/** Mitglied ist, wer eine laufende Mitgliedschaft und das Onboarding abgeschlossen hat. */
create function private.ist_mitglied(p_person uuid default private.handelnde_person())
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select p.onboarding_abgeschlossen_am is not null
           and private.mitgliedschaft_am(p.id) is not null
           -- Die Sperre legt die Person im Verein still; die Mitgliedschaft
           -- läuft weiter.
           and p.gesperrt_am is null
    from public.personen p
    where p.id = p_person), false);
$$;

/** Vor jeder Aktion im Verein: wirft, wenn die handelnde Person kein Mitglied ist. */
create function private.pruefe_mitglied()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.ist_mitglied() then
    raise exception 'Das geht nur für Mitglieder.'
      using errcode = 'insufficient_privilege';
  end if;
end;
$$;

/**
 * Hat die handelnde Person die Rolle? Nur mit laufender Mitgliedschaft: Die
 * Rechte eines ausgetretenen Vorstands enden am Tag nach dem Austritt von
 * selbst.
 */
create function private.hat_rolle(p_rolle public.rolle)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.rollen r
    where r.person_id = private.handelnde_person()
      and r.rolle = p_rolle
      and private.mitgliedschaft_am(r.person_id) is not null);
$$;

/** Volle Rechte: Vorstand oder App Admin. */
create function private.hat_volle_rechte()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.hat_rolle('vorstand') or private.hat_rolle('app_admin');
$$;

create function private.pruefe_volle_rechte()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.hat_volle_rechte() then
    raise exception 'Das dürfen nur Vorstand und App Admin.'
      using errcode = 'insufficient_privilege';
  end if;
end;
$$;

/**
 * Ist das angemeldete Konto ein Thekengerät?
 *
 * Platzhalter: Die Tabelle der Thekengeräte (kiosk_geraete) entsteht erst im
 * Paket "Übriges". Bis dahin gibt es keine Theke, und die Funktion liefert
 * false. Paket 8 ersetzt den Körper.
 */
create function private.ist_theke()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select false;
$$;

/**
 * Wer volle Rechte ausüben kann, je Rolle: Vorstand oder App Admin, mit
 * Anmeldung, nicht gesperrt, nicht gelöscht, mit laufender Mitgliedschaft.
 * Grundlage für aktive_admins_ohne und die Empfänger von
 * Meldungen an die Verwaltung.
 */
create function private.personen_mit_vollen_rechten()
returns table (person_id uuid, rolle public.rolle)
language sql
stable
security definer
set search_path = ''
as $$
  select r.person_id, r.rolle
  from public.rollen r
  join public.personen p on p.id = r.person_id
  where r.rolle in ('vorstand', 'app_admin')
    and p.auth_user_id is not null
    and p.gesperrt_am is null
    and p.geloescht_am is null
    and private.mitgliedschaft_am(p.id) is not null;
$$;

/**
 * Wie viele Personen mit vollen Rechten blieben, nähme man p_person die Rolle
 * p_rolle (oder alle vollen Rollen, wenn p_rolle leer ist)? Es zählt nur, wer
 * die Rechte ausüben kann (personen_mit_vollen_rechten).
 */
create function private.aktive_admins_ohne(p_person uuid, p_rolle public.rolle default null)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct v.person_id)::integer
  from private.personen_mit_vollen_rechten() v
  where not (v.person_id is not distinct from p_person
             and (p_rolle is null or v.rolle = p_rolle));
$$;

-- ---------------------------------------------------------------------------
-- 3.3 Zahler
-- ---------------------------------------------------------------------------

/**
 * Wer zahlt für p_person: zahler_id der laufenden, sonst der letzten
 * Mitgliedschaft; ist er leer, die Person selbst.
 */
create function private.zahler_von(p_person uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select m.zahler_id
    from public.mitgliedschaften m
    where m.person_id = p_person
    order by (m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute())) desc,
             m.beginn desc
    limit 1), p_person);
$$;

/** Sieht die handelnde Person die Abrechnung von p_person? Die eigene, oder sie ist Zahler. */
create function private.sieht_abrechnung_von(p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(p_person = private.handelnde_person()
                  or private.zahler_von(p_person) = private.handelnde_person(), false);
$$;

-- ---------------------------------------------------------------------------
-- 3.4 Minderjährige
-- ---------------------------------------------------------------------------

/**
 * Ist jemand mit diesem Geburtsdatum am Tag p_tag volljährig? Ab dem
 * 18. Geburtstag (§ 187 Abs. 2, § 188 Abs. 2 BGB). Wer am 29. Februar geboren
 * ist, wird mit Ablauf des 28. Februar volljährig, also am 1. März
 * (§ 188 Abs. 3 BGB): Ein Schaltjahr plus 18 ist nie ein Schaltjahr, und
 * Postgres würde auf den 28. kürzen. Ohne Geburtsdatum: nein.
 */
create function private.volljaehrig_am(p_geburtsdatum date, p_tag date default private.heute())
returns boolean
language sql
stable
set search_path = ''
as $$
  select p_geburtsdatum is not null
     and case when to_char(p_geburtsdatum, 'MM-DD') = '02-29'
              then make_date(extract(year from p_geburtsdatum)::integer + 18, 3, 1)
              else (p_geburtsdatum + interval '18 years')::date
         end <= p_tag;
$$;

/** Geburtsdatum bekannt und der 18. Geburtstag liegt nach heute. */
create function private.ist_minderjaehrig(p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select p.geburtsdatum is not null and not private.volljaehrig_am(p.geburtsdatum)
    from public.personen p
    where p.id = p_person), false);
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Hilfsfunktionen
--
-- Keine Funktion in private ist für PUBLIC ausführbar. authenticated bekommt
-- nur, was Policies aufrufen: handelnde_person (auch Vorgabe von
-- ist_mitglied), ist_mitglied, hat_volle_rechte, ist_theke.
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;

grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Sichtbarkeit der Tabellen
--
-- Andere Mitglieder sehen von einer Person nur, was verzeichnis() liefert.
-- Das gilt auch für den Platzwart. Wer welche Rolle hat, sehen alle
-- Mitglieder.
-- ---------------------------------------------------------------------------

-- personen: alle Spalten außer import_hinweise und altdaten
grant select (
  id, auth_user_id, vorname, nachname, titel, geschlecht, anrede, geburtsdatum,
  email, telefon, mobil, strasse, plz, ort, land, staatsangehoerigkeit,
  notfall_name, notfall_telefon, notfall_beziehung, lk, nuliga_id,
  eingeladen_am, onboarding_stammdaten_am, onboarding_abgeschlossen_am,
  gesperrt_am, gesperrt_von, geloescht_am,
  ebusy_person_id, herkunft, importiert_am, angelegt_am, geaendert_am
) on public.personen to authenticated;

create policy personen_lesen on public.personen
  for select to authenticated
  using (id = (select private.handelnde_person()) or (select private.hat_volle_rechte()));

-- mitgliedschaften: alle Spalten außer notizen, import_hinweise, altdaten
grant select (
  id, person_id, nummer, beginn, ende, gekuendigt_am, kuendigung_grund,
  kuendigung_bestaetigt_am, kuendigung_bestaetigt_von, spielrecht, spielrecht_seit,
  schluessel, pfand_erledigt_am, zahler_id, beitragsgemeinschaft_id,
  ebusy_id, herkunft, importiert_am, angelegt_am, geaendert_am
) on public.mitgliedschaften to authenticated;

create policy mitgliedschaften_lesen on public.mitgliedschaften
  for select to authenticated
  using (person_id = (select private.handelnde_person()) or (select private.hat_volle_rechte()));

-- rollen: eigene, oder als Mitglied alle
grant select on public.rollen to authenticated;

create policy rollen_lesen on public.rollen
  for select to authenticated
  using (person_id = (select private.handelnde_person()) or (select private.ist_mitglied()));

-- einstellungen: Mitglieder und Theke
grant select on public.einstellungen to authenticated;

create policy einstellungen_lesen on public.einstellungen
  for select to authenticated
  using ((select private.ist_mitglied()) or (select private.ist_theke()));

-- benachrichtigungen: der Empfänger
grant select on public.benachrichtigungen to authenticated;

create policy benachrichtigungen_lesen on public.benachrichtigungen
  for select to authenticated
  using (empfaenger_id = (select private.handelnde_person()));

-- protokoll: volle Rechte
grant select on public.protokoll to authenticated;

create policy protokoll_lesen on public.protokoll
  for select to authenticated
  using ((select private.hat_volle_rechte()));
