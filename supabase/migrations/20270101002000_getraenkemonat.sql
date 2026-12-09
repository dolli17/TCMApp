-- ===========================================================================
-- Umbau Paket 6: Der Getränkemonat
--
-- Spezifikation: docs/umbau/06-getraenke.md, Abschnitt 4 und getraenkemonate
-- aus Abschnitt 5.
--
--   Abrechnung    private.getraenke_abrechnen (die eine Stelle; ersetzt
--                 close_billing_period, charge_billing_period und
--                 close_and_charge_billing_period), private.getraenkemonat_abrechnen
--                 (ein Monat)
--   Monatslauf    private.monatslauf_vorab per create or replace: ruft die
--                 Abrechnung am 1. vor den Beiträgen und vor dem Einzug;
--                 monatslauf_jetzt (Paket 4) holt sie von Hand nach
--   Verwaltung    getraenkemonate (billing_period_overview)
--   Ergänzt       private.konto_loeschen_hindernisse per create or replace:
--                 nicht abgerechnete Entnahmen (4.3). Die Fassung ist die aus
--                 20270101001500_geldlaeufe.sql mit dem Zusatz; nichts fällt weg.
--
-- Ein Monat hat zwei Stände: offen (keine Zeile in abrechnungsmonate) und
-- abgerechnet. Ein abgerechneter Monat wird nie wieder abgerechnet, auch
-- nicht, wenn eine seiner Forderungen erlassen oder storniert wurde.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 4.1 Abrechnung
-- ---------------------------------------------------------------------------

/**
 * Rechnet einen Monat ab. Hält die ausschließliche Sperre des Monats; wer
 * gerade eine Entnahme bucht oder storniert, ist vorher fertig, und wer
 * danach kommt, sieht die Zeile in abrechnungsmonate. Ist der Monat schon
 * abgerechnet oder gibt es nichts abzurechnen, geschieht nichts.
 *
 *   1. Sperre des Monats
 *   2. je Person mit Summe größer 0 eine Forderung über
 *      private.forderung_anlegen, fällig ab dem Stichtag, mit der
 *      Mitgliedschaft am letzten Tag des Monats
 *   3. forderung_id der abgerechneten Entnahmen
 *   4. die Zeile in abrechnungsmonate (danach ist der Monat gesperrt)
 *   5. ein Sammeleintrag im Protokoll, Ereignis getraenke_abgerechnet
 *
 * Liefert, ob der Monat abgerechnet wurde.
 */
create function private.getraenkemonat_abrechnen(p_monat date, p_stichtag date)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_monat     date := date_trunc('month', p_monat)::date;
  v_letzter   date := (date_trunc('month', p_monat) + interval '1 month - 1 day')::date;
  v_zeitraum  text := to_char(date_trunc('month', p_monat), 'YYYY-MM');
  v_p         record;
  v_f         uuid;
  v_entnahmen integer := 0;
  v_anzahl    integer := 0;
  v_summe     integer := 0;
begin
  perform private.getraenkemonat_sperren(v_monat, true);

  if exists (select 1 from public.abrechnungsmonate a where a.monat = v_monat) then
    return false;
  end if;
  if not exists (select 1 from public.entnahmen e
                  where e.monat = v_monat and e.storniert_am is null and e.forderung_id is null) then
    return false;
  end if;

  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'getraenke_abgerechnet', 'monat', v_zeitraum)::text, true);

  for v_p in
    select e.person_id, sum(e.summe_cent)::integer as summe, count(*)::integer as anzahl
    from public.entnahmen e
    where e.monat = v_monat and e.storniert_am is null and e.forderung_id is null
    group by e.person_id
    order by e.person_id
  loop
    continue when v_p.summe <= 0;
    v_f := private.forderung_anlegen(
      v_p.person_id, private.mitgliedschaft_am(v_p.person_id, v_letzter), 'getraenke', v_p.summe,
      'Getränke ' || private.monat_text(v_monat), v_zeitraum, p_stichtag);
    update public.entnahmen e
       set forderung_id = v_f
     where e.person_id = v_p.person_id and e.monat = v_monat
       and e.storniert_am is null and e.forderung_id is null;
    v_entnahmen := v_entnahmen + v_p.anzahl;
    v_anzahl := v_anzahl + 1;
    v_summe := v_summe + v_p.summe;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);

  insert into public.abrechnungsmonate (monat, abgerechnet_am, entnahmen, forderungen, summe_cent)
  values (v_monat, now(), v_entnahmen, v_anzahl, v_summe);

  -- 5. Den Sammeleintrag beginnt der Trigger auf forderungen, aber nicht
  -- vollständig: Im Modus fremd übergeht er die eigene Forderung dessen, der
  -- den Lauf von Hand startet, und über pg_cron ohne Anmeldung alle. Zahl
  -- und Summe setzt deshalb die Abrechnung selbst und schließt den Eintrag
  -- ab (txid mit dem Monat), damit der nächste Monat derselben Transaktion
  -- einen eigenen bekommt. Wie im Beitragslauf.
  update public.protokoll p
     set kennung = p.kennung || jsonb_build_object(
           'monat', v_zeitraum, 'anzahl', v_anzahl, 'betrag_cent', v_summe, 'entnahmen', v_entnahmen,
           'txid', txid_current()::text || '/' || v_zeitraum)
   where p.tabelle = 'forderungen' and p.aktion = 'ereignis' and p.ereignis = 'getraenke_abgerechnet'
     and p.kennung ->> 'txid' = txid_current()::text
     and p.geaendert_am = now();
  if not found then
    insert into public.protokoll (tabelle, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
    values ('forderungen', 'ereignis', 'getraenke_abgerechnet', '{}'::jsonb,
            jsonb_build_object('monat', v_zeitraum, 'aktion', 'angelegt', 'anzahl', v_anzahl,
                               'betrag_cent', v_summe, 'entnahmen', v_entnahmen,
                               'txid', txid_current()::text || '/' || v_zeitraum),
            private.handelnde_person(), private.anmeldung());
  end if;

  return true;
end;
$$;

/**
 * Die eine Stelle der Abrechnung. Jeder Monat vor dem Monat des Stichtags
 * mit nicht stornierten Entnahmen ohne Forderung und ohne Zeile in
 * abrechnungsmonate, vom ältesten an, jeder in einem eigenen Ausnahmeblock:
 * Scheitert einer, bekommt die Verwaltung lauf_gescheitert, die übrigen
 * laufen. Liefert die Zahl der abgerechneten Monate.
 */
create function private.getraenke_abrechnen(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tag   date := coalesce(p_stichtag, private.heute());
  v_monat date;
  v_zahl  integer := 0;
  v_text  text;
begin
  for v_monat in
    select distinct e.monat
    from public.entnahmen e
    where e.monat < date_trunc('month', v_tag)::date
      and e.storniert_am is null and e.forderung_id is null
      and not exists (select 1 from public.abrechnungsmonate a where a.monat = e.monat)
    order by e.monat
  loop
    begin
      if private.getraenkemonat_abrechnen(v_monat, v_tag) then
        v_zahl := v_zahl + 1;
      end if;
    exception when others then
      get stacked diagnostics v_text = message_text;
      perform private.lauf_fehler('Getränke', 'Abrechnung ' || private.monat_text(v_monat), v_text);
    end;
  end loop;
  return v_zahl;
end;
$$;

/** Paket 6: Der Monatslauf rechnet zuerst die Getränke ab, vor Beiträgen und Einzug. */
create or replace function private.monatslauf_vorab(p_stichtag date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.getraenke_abrechnen(p_stichtag);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 Konto löschen
-- ---------------------------------------------------------------------------

/** Paket 4, dazu nicht abgerechnete Entnahmen (Paket 6, 4.3). */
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
         then 'Deine Getränke aus diesem Monat sind noch nicht abgerechnet. Das Konto lässt sich löschen, sobald sie bezahlt sind.' end
  ], null);
$$;

-- ---------------------------------------------------------------------------
-- 5. getraenkemonate (bisher billing_period_overview)
-- ---------------------------------------------------------------------------

/**
 * Je Monat, neueste zuerst: abgerechnete Monate und offene mit Entnahmen.
 * Die Forderungen findet sie über entnahmen.forderung_id. Offen heißt Stand
 * offen, ruecklaeufer oder zur_klaerung nach Teil 4.
 */
create function public.getraenkemonate(p_anzahl integer default 12)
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
      select a.monat as m from public.abrechnungsmonate a
      union
      select e.monat from public.entnahmen e
    ), forderungen_je_monat as (
      select distinct e.monat as m, e.forderung_id as f
      from public.entnahmen e
      where e.forderung_id is not null
    ), stand as (
      select fm.m, f.betrag_cent, f.storniert_am, private.forderung_stand(f.id) as stand
      from forderungen_je_monat fm join public.forderungen f on f.id = fm.f
    )
    select x.m,
           a.abgerechnet_am,
           (select count(*)::integer from public.entnahmen e where e.monat = x.m and e.storniert_am is null),
           (select count(distinct e.person_id)::integer from public.entnahmen e
             where e.monat = x.m and e.storniert_am is null),
           (select coalesce(sum(e.summe_cent), 0)::integer from public.entnahmen e
             where e.monat = x.m and e.storniert_am is null),
           (select count(*)::integer from stand s where s.m = x.m and s.storniert_am is null),
           (select count(*)::integer from stand s
             where s.m = x.m and s.stand in ('offen', 'ruecklaeufer', 'zur_klaerung')),
           (select coalesce(sum(s.betrag_cent), 0)::integer from stand s
             where s.m = x.m and s.stand in ('offen', 'ruecklaeufer', 'zur_klaerung'))
    from monate x
    left join public.abrechnungsmonate a on a.monat = x.m
    order by x.m desc
    limit greatest(coalesce(p_anzahl, 12), 1);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.getraenkemonat_abrechnen(date, date) from public, anon, authenticated;
revoke execute on function private.getraenke_abrechnen(date) from public, anon, authenticated;
revoke execute on function public.getraenkemonate(integer) from public, anon;
grant execute on function public.getraenkemonate(integer) to authenticated;
