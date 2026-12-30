-- ===========================================================================
-- Verwaltung: Lesewege für Mitgliederliste und Akte
--
-- Was: anmeldungen_stand (neu) liefert den Stand der Anmeldung für viele
-- Personen in einem Aufruf. forderungen_summen_je_person (neu) liefert die
-- unbeglichenen Summen je Person und Stand. arbeitsdienst_uebersicht nimmt
-- auf Wunsch eine einzelne Person (p_person).
--
-- Warum: Die Liste fragte den Stand über die Edge Function member-login ab,
-- und die rief anmeldung_stand je Person einzeln auf: 202 Aufrufe bei 200
-- offenen Einladungen. Für den offenen Betrag holte sie alle Forderungen
-- (über 1 MB), und die Akte rechnete den Arbeitsdienst des ganzen Vereins aus,
-- um eine Zeile zu zeigen.
--
-- Rechte: wie bisher nur volle Rechte. anmeldungen_stand gibt dieselben Felder
-- zurück wie die Aktion "stand" von member-login, also ohne email und
-- volle_rechte. anmeldung_stand bleibt dem Anmeldedienst vorbehalten.
--
-- Abwärtskompatibel: zwei neue Funktionen und ein Parameter mit Vorgabe. Das
-- alte Web ruft arbeitsdienst_uebersicht(p_jahr) und die Aktion "stand" weiter
-- auf wie bisher.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Stand der Anmeldungen
-- ---------------------------------------------------------------------------

/**
 * Stand der Anmeldung je Person, für die Verwaltung. Ohne Kennungen: alle
 * Personen mit Zugang, deren Onboarding offen ist (die offenen Einladungen).
 * Kennungen, die es nicht gibt, fehlen in der Antwort.
 * grund wie in anmeldung_stand: warum die Person keinen Zugang bekommen kann.
 */
create function public.anmeldungen_stand(p_personen uuid[] default null)
returns table (
  person_id uuid, hat_zugang boolean, eingeladen_am timestamptz,
  letzte_anmeldung timestamptz, gesperrt boolean, grund text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return query
    select p.id,
           p.auth_user_id is not null,
           p.eingeladen_am,
           u.last_sign_in_at,
           p.gesperrt_am is not null,
           case
             when p.geloescht_am is not null then 'Gelöschte Konten bekommen keinen Zugang.'
             when p.gesperrt_am is not null then 'Diese Person ist gesperrt.'
             when p.email is null then 'Ohne E-Mail-Adresse gibt es keinen Zugang.'
           end
    from public.personen p
    left join auth.users u on u.id = p.auth_user_id
    where case when p_personen is null
               then p.auth_user_id is not null and p.onboarding_abgeschlossen_am is null
               else p.id = any (p_personen) end;
end;
$$;

revoke execute on function public.anmeldungen_stand(uuid[]) from public, anon, authenticated;
grant execute on function public.anmeldungen_stand(uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Summen der Forderungen je Person
-- ---------------------------------------------------------------------------

/**
 * Je Person und Stand die Summe der Forderungen, die weder storniert noch
 * ausgeglichen sind. Welcher Stand als offen zählt, entscheidet wie bei
 * forderungen_summen der Aufrufer (istOffeneForderung im Kern).
 * Den Stand rechnet private.forderung_stand. Fast alle Forderungen sind
 * längst bezahlt; für sie wird er gar nicht erst gefragt.
 * jsonb wie forderungen_uebersicht: Tabellen kürzt die API ohne Fehler auf
 * 1000 Zeilen, und dann fehlten Beträge.
 */
create function public.forderungen_summen_je_person()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return (
    select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb)
    from (
      select x.person_id, x.stand, sum(x.betrag_cent)::bigint as summe_cent
      from (
        select f.person_id, f.betrag_cent, private.forderung_stand(f.id) as stand
        from public.forderungen f
        left join (
          select z.forderung_id, sum(z.betrag_cent) as gezahlt
          from public.zahlungen z
          group by z.forderung_id) g on g.forderung_id = f.id
        where f.storniert_am is null
          and coalesce(g.gezahlt, 0) <> f.betrag_cent
      ) x
      group by x.person_id, x.stand
    ) s);
end;
$$;

revoke execute on function public.forderungen_summen_je_person() from public, anon, authenticated;
grant execute on function public.forderungen_summen_je_person() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Arbeitsdienst einer Person
-- ---------------------------------------------------------------------------

drop function public.arbeitsdienst_uebersicht(integer);

/**
 * Je Person mit Soll größer 0 im Jahr oder mit einer Abrechnung. Für
 * abgerechnete Personen die eingefrorenen Werte, sonst Soll und Ist von
 * jetzt mit dem Stundensatz von jetzt. Auch ausgetretene und gesperrte
 * Personen (Zielbild). Dazu der Stundensatz von jetzt (stundensatz_cent),
 * damit die Verwaltung die Einstellung nicht liest.
 * p_person: nur diese Person, für die Akte.
 */
create function public.arbeitsdienst_uebersicht(p_jahr integer default null, p_person uuid default null)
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
        and (p_person is null or m.person_id = p_person)
      union
      select a.person_id from public.arbeitsdienst_abrechnungen a
      where a.jahr = v_jahr and (p_person is null or a.person_id = p_person)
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

revoke execute on function public.arbeitsdienst_uebersicht(integer, uuid) from public, anon, authenticated;
grant execute on function public.arbeitsdienst_uebersicht(integer, uuid) to authenticated;
