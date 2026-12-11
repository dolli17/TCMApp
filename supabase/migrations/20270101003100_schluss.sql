-- ===========================================================================
-- Umbau Teil 23: Schlusspaket vor der Gesamtprüfung (Z1, Datenbank)
--
-- Spezifikation: docs/umbau/23-schluss.md, Abschnitt Z1. Entscheidungen von
-- Lucas vom 11.12.2026.
--
--   Z-a  rechtstexte_zustimmen erneuert eine Zustimmung aus einer früheren
--        Mitgliedschaft nur noch bei Texten mit gilt_fuer = 'mitglieder'
--        (wie private.offene_rechtstexte). Bei Texten für alle bleibt der
--        Zeitpunkt der früheren Zustimmung stehen. Der Zweig für eine
--        Zustimmung, die jemand anderes erteilt hat (erteilt_von), gilt
--        weiter für alle Texte.
--   Z-b  neu personen_anzahl(p_filter, p_suche): wie viele Personen
--        personen_uebersicht mit demselben Filter und derselben Suche
--        liefert, ohne deren Grenze von 1000 Zeilen. Für die Kachel
--        „Ohne Mandat“ auf /admin und die Zahl der Ansicht in der
--        Mitgliederliste. Beide lesen ihre Zeilen aus der neuen
--        private.personen_auswahl, damit Liste und Zahl nicht auseinander
--        laufen.
--
-- Abwärtskompatibel: personen_uebersicht behält Signatur, Rückgabe,
-- Reihenfolge und Grenze (create or replace behält die Grants).
-- rechtstexte_zustimmen behält die Signatur; es ändert sich nur, wann eine
-- vorhandene Zustimmung neu gestempelt wird. personen_anzahl ist neu und nur
-- für volle Rechte.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Z-a Zustimmungen nur für Texte der Mitglieder erneuern
-- ---------------------------------------------------------------------------

/**
 * Stimmt für die betroffene Person den aktiven Fassungen der genannten Texte
 * zu (bisher onboarding_accept_documents). erteilt_von ist die handelnde
 * Person. Minderjährige stimmen nicht selbst zu, das tut der Elternteil.
 *
 * Gibt es zur Fassung schon eine Zustimmung, die jemand anderes erteilt hat
 * (der Elternteil, bevor die Person 18 wurde), tritt die eigene an ihre
 * Stelle. Die frühere steht im Protokoll. Bei Texten für Mitglieder ebenso,
 * wenn die frühere aus einer beendeten Mitgliedschaft stammt (Sammel 2, S1;
 * Schluss, Z-a: Texte für alle zählen auch nach einer Wiederaufnahme weiter,
 * ihr Zeitpunkt bleibt). Meldung mit deutschen Anführungszeichen (S12).
 */
create or replace function public.rechtstexte_zustimmen(p_codes text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person    uuid := private.betroffene_person();
  v_ich       uuid := private.handelnde_person();
  v_code      text;
  v_fassung   integer;
  v_gilt_fuer text;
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
    v_fassung := null;
    select r.fassung, r.gilt_fuer::text into v_fassung, v_gilt_fuer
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
         -- Sammel 2, S1, mit Z-a: nur eine Zustimmung zu einem Text für
         -- Mitglieder aus einer früheren Mitgliedschaft wird erneuert.
         or (v_gilt_fuer = 'mitglieder'
             and (public.zustimmungen.erteilt_am at time zone 'Europe/Berlin')::date
                 <= private.zustimmung_gilt_ab(v_person));
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Z-b Liste und Zahl der Personen aus einer Auswahl
-- ---------------------------------------------------------------------------

/**
 * Die Personen für personen_uebersicht und personen_anzahl: Filter und
 * Suche, ohne Reihenfolge und ohne Grenze. Prüft keine Rechte, das tun die
 * beiden öffentlichen Funktionen. Filter: mitglieder, ausgetreten,
 * ohne_mitgliedschaft, gesperrt, ohne_mandat (Sammel 2, S3), alle.
 *
 * stand: mitglied (laufende Mitgliedschaft), kuenftig (beginnt später),
 * ausgetreten (letzte ist beendet), ohne_mitgliedschaft.
 */
create function private.personen_auswahl(p_filter text, p_suche text)
returns table (
  id uuid, vorname text, nachname text, email text, geburtsdatum date,
  stand text, nummer text, beginn date, ende date,
  hat_zugang boolean, gesperrt boolean, rollen public.rolle[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_suche text := lower(nullif(btrim(coalesce(p_suche, '')), ''));
begin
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
           z.nummer, z.beginn, z.ende, z.hat_zugang, z.gesperrt, z.rollen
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
          end;
end;
$$;

revoke execute on function private.personen_auswahl(text, text) from public, anon, authenticated;

/**
 * Liste der Personen mit Mitgliedsstand, nach Name, höchstens 1000 Zeilen.
 * Filter und Suche: private.personen_auswahl. Die Zahl ohne Grenze liefert
 * personen_anzahl. Nur volle Rechte.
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
begin
  perform private.pruefe_volle_rechte();

  -- Wie bisher gleich hier, nicht erst in private.personen_auswahl: Bei einer
  -- Grenze von 0 holte die Abfrage sonst keine Zeile und prüfte nie.
  if coalesce(p_filter, '') not in ('mitglieder', 'ausgetreten', 'ohne_mitgliedschaft', 'gesperrt', 'ohne_mandat', 'alle') then
    raise exception 'Unbekannter Filter: %.', p_filter using errcode = 'invalid_parameter_value';
  end if;

  return query
    select z.id, z.vorname, z.nachname, z.email, z.geburtsdatum, z.stand,
           z.nummer, z.beginn, z.ende, z.hat_zugang, z.gesperrt,
           -- Wie hat_volle_rechte(): Rolle und laufende Mitgliedschaft.
           z.rollen && array['vorstand', 'app_admin']::public.rolle[]
             and private.mitgliedschaft_am(z.id) is not null,
           z.rollen
    from private.personen_auswahl(p_filter, p_suche) z
    order by lower(z.nachname), lower(z.vorname)
    limit least(greatest(coalesce(p_limit, 500), 0), 1000);
end;
$$;

/**
 * Wie viele Personen personen_uebersicht mit diesem Filter und dieser Suche
 * liefert, ohne die Grenze von 1000 Zeilen (Schluss, Z-b). Für Kennzahlen
 * und die Zahlen der Ansichten. Nur volle Rechte.
 */
create function public.personen_anzahl(
  p_filter text default 'mitglieder',
  p_suche  text default null
)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return (select count(*)::integer from private.personen_auswahl(p_filter, p_suche));
end;
$$;

revoke execute on function public.personen_anzahl(text, text) from public, anon, authenticated;
grant execute on function public.personen_anzahl(text, text) to authenticated;
