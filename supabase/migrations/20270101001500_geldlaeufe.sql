-- ===========================================================================
-- Umbau Paket 4: Läufe, Lesen, Ergänzungen an den Paketen 2 und 3
--
-- Spezifikation: docs/umbau/04-geld.md, Abschnitte 7.1, 7.2, 7.4, 8 und 9.
--
--   Läufe       private.monatslauf (pg_cron am 1. um 04:00 UTC),
--               monatslauf_jetzt, private.geld_taeglich (täglich 04:30 UTC),
--               private.monatslauf_vorab (Erweiterungsstelle für Paket 6)
--   Pflicht     private.pflichtmail_arten
--   Lesen       meine_forderungen, meine_lastschriften,
--               forderungen_uebersicht, person_finanzen, forderung_akte,
--               einzuege_uebersicht, einzug, ohne_mandat, klaerungen
--   Ergänzt     private.onboarding_schritte (Schritt mandat),
--               mein_onboarding (mandat_vorschau), onboarding_abschliessen
--               (Name des Schritts), private.konto_loeschen_hindernisse,
--               private.konto_loeschen_ausfuehren, beitraege_vorschau
--               (ohne_mandat), ich (braucht_mandat, hat_mandat),
--               private.zuordnung_setzen (Korrektur der Beitragsart bei
--               bezahltem Beitrag, mit private.beitrag_korrektur_melden;
--               Entscheidung Lucas zu PR #220, Frage 4). Jede
--               Fassung ist die aus Paket 2 oder 3 mit den Zusätzen; nichts
--               fällt weg.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 7.4 Pflicht-Arten der Benachrichtigung
-- ---------------------------------------------------------------------------

/** Arten, die Paket 8 immer per Mail verschickt, auch an Ausgetretene und trotz Abbestellung. */
create function private.pflichtmail_arten()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['lastschrift_angekuendigt'];
$$;

-- ---------------------------------------------------------------------------
-- 7.1 Monatslauf
-- ---------------------------------------------------------------------------

/** ERWEITERUNGSSTELLE: in Paket 4 leer. Paket 6 schließt hier den Getränkemonat. */
create function private.monatslauf_vorab(p_stichtag date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  null;
end;
$$;

/** Schritt 3 des Monatslaufs: der automatische Einzug. */
create function private.monatslauf_einzug(p_stichtag date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tag date;
begin
  if not private.einstellung_wahr('einzug.automatisch', true) then
    return null;
  end if;
  -- Ein automatischer Einzug für diesen Monat (oder, wenn der Vorlauf ihn
  -- verschoben hat, schon für einen späteren) ist da: nichts tun.
  if exists (select 1 from public.einzuege e
              where e.automatisch and e.stand <> 'abgebrochen'
                and e.einzugstag >= date_trunc('month', p_stichtag)::date) then
    return null;
  end if;
  if not private.glaeubiger_vollstaendig() then
    perform private.verwaltung_benachrichtigen(null, 'glaeubiger_fehlen', 'Kein Einzug: Gläubigerdaten fehlen',
      'Der Monatslauf hat keinen Einzug angelegt, weil Name oder Gläubiger-ID des Vereins fehlen. Bitte in den Einstellungen unter Lastschrift & Bank eintragen.');
    return null;
  end if;

  v_tag := greatest(private.einzugstag_im_monat(p_stichtag), private.fruehester_einzugstag());
  return private.einzug_anlegen(v_tag, null, true, null);
end;
$$;

/**
 * Schritt 4 des Monatslaufs: Erinnerung "ohne Mandat" an jeden Zahler mit
 * einziehbaren Forderungen und ohne gültiges Mandat; nicht bei gesperrtem
 * Mandat, und höchstens einmal im Monat.
 */
create function private.monatslauf_erinnerung(p_stichtag date)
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
    select x.zahler, sum(x.betrag_cent) as summe
    from (select private.forderung_zahler(f.id) as zahler, f.betrag_cent
          from public.forderungen f
          where f.storniert_am is null and private.forderung_einziehbar(f.id)) x
    join public.personen p on p.id = x.zahler and p.geloescht_am is null
    where private.gueltiges_mandat(x.zahler, private.heute()) is null
      -- Ein Kind ohne Zahler bekommt keine Erinnerung; es steht in ohne_mandat.
      and not private.ist_minderjaehrig(x.zahler)
      and not exists (select 1 from public.mandate m where m.person_id = x.zahler and m.stand = 'gesperrt')
      and not exists (select 1 from public.benachrichtigungen b
                       where b.empfaenger_id = x.zahler and b.art = 'mandat_fehlt'
                         and b.angelegt_am >= date_trunc('month', p_stichtag::timestamp) at time zone 'Europe/Berlin')
    group by x.zahler
  loop
    perform private.benachrichtigen(v_z.zahler, v_z.zahler, 'mandat_fehlt', 'SEPA-Mandat fehlt',
      format('Für %s Euro fehlt uns dein SEPA-Mandat. Bitte hinterlege es in deinem Konto.', private.betrag_text(v_z.summe)));
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

/** Meldet einen gescheiterten Schritt eines Laufs an die Verwaltung. */
create function private.lauf_fehler(p_lauf text, p_schritt text, p_meldung text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.verwaltung_benachrichtigen(null, 'lauf_gescheitert', p_lauf || ': ein Schritt ist gescheitert',
    left(format('Schritt „%s“ ist gescheitert: %s Die übrigen Schritte sind gelaufen.', p_schritt, p_meldung), 4000));
end;
$$;

/**
 * Der Monatslauf (7.1). Jeder Schritt in einem eigenen Ausnahmeblock;
 * scheitert einer, bekommt die Verwaltung eine Nachricht, die übrigen laufen.
 * Ein zweiter Lauf im selben Monat ändert nichts.
 */
create function private.monatslauf(p_stichtag date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tag  date := coalesce(p_stichtag, private.heute());
  v_text text;
begin
  perform pg_advisory_xact_lock(hashtext('monatslauf'));

  begin
    perform private.monatslauf_vorab(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Monatslauf', 'Vorab', v_text);
  end;

  begin
    perform private.beitraege_nachziehen(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Monatslauf', 'Beiträge', v_text);
  end;

  begin
    perform private.monatslauf_einzug(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Monatslauf', 'Einzug', v_text);
  end;

  begin
    perform private.monatslauf_erinnerung(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Monatslauf', 'Erinnerung ohne Mandat', v_text);
  end;
end;
$$;

/** Startet den Monatslauf von Hand. */
create function public.monatslauf_jetzt()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.monatslauf(private.heute());
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.2 Täglicher Lauf
-- ---------------------------------------------------------------------------

/** Schritt 1: eingereichte Lastschriften nach einzug.eingezogen_nach_tagen Bankarbeitstagen einziehen. */
create function private.lastschriften_einziehen(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tage   integer := private.einstellung_zahl('einzug.eingezogen_nach_tagen', 5);
  v_l      record;
  v_anzahl integer := 0;
  v_text   text;
begin
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'lastschriften_eingezogen')::text, true);
  for v_l in
    select l.id, l.kennung
    from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
    where l.stand = 'eingereicht'
      and private.bankarbeitstage_nach(e.einzugstag, v_tage) <= p_stichtag
      and e.einzugstag <= private.heute()
    order by e.einzugstag, l.kennung
  loop
    -- Je Lastschrift ein eigener Block: Eine fehlerhafte hält die anderen
    -- nicht auf. Sie bleibt eingereicht, die Verwaltung erfährt es, und der
    -- nächste Lauf versucht es wieder.
    begin
      perform private.lastschrift_schalten(v_l.id, 'eingezogen');
      v_anzahl := v_anzahl + 1;
    exception when others then
      get stacked diagnostics v_text = message_text;
      perform private.lauf_fehler('Täglicher Lauf', 'Einziehen ' || v_l.kennung, v_text);
    end;
  end loop;
  perform set_config('tcm.protokoll_sammel', '', true);
  return v_anzahl;
end;
$$;

/**
 * Schritt 2: Mandate, die seit 36 Monaten ungenutzt sind, erlöschen. Die
 * Person erfährt es, wenn sie ein Mandat braucht. Geplante Lastschriften im
 * Entwurf werden verworfen; steckt eine schon in einer Bankdatei, bekommt
 * die Verwaltung eine Nachricht (wie bei der Sperre aus einer Rückgabe).
 */
create function private.mandate_erloeschen(p_stichtag date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m      public.mandate;
  v_anzahl integer := 0;
begin
  for v_m in
    select * from public.mandate m
    where m.stand in ('aktiv', 'gesperrt')
      and (coalesce(m.zuletzt_genutzt_am, m.erteilt_am) + interval '36 months')::date <= p_stichtag
      -- Genutzt gilt ein Mandat erst mit „eingezogen“. Solange eine
      -- Lastschrift darüber eingereicht ist oder in einer erzeugten Datei
      -- steckt, wird es gerade genutzt und erlischt nicht.
      and not exists (select 1 from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
                       where l.mandat_id = m.id
                         and (l.stand = 'eingereicht' or (l.stand = 'geplant' and e.stand = 'datei_erzeugt')))
    order by m.erteilt_am
  loop
    perform private.mandat_lastschriften_beenden(v_m.id, false);
    update public.mandate set stand = 'erloschen', beendet_am = least(p_stichtag, private.heute()) where id = v_m.id;
    if private.braucht_mandat(v_m.person_id) then
      perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'mandat_erloschen', 'SEPA-Mandat erloschen',
        format('Dein SEPA-Mandat %s ist erloschen, weil wir es 36 Monate nicht genutzt haben. Bitte hinterlege ein neues in deinem Konto.',
               v_m.referenz));
    end if;
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

/** Der tägliche Lauf (7.2), jeder Schritt in einem eigenen Ausnahmeblock. */
create function private.geld_taeglich(p_stichtag date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tag  date := coalesce(p_stichtag, private.heute());
  v_text text;
begin
  perform pg_advisory_xact_lock(hashtext('geld_taeglich'));

  begin
    perform private.lastschriften_einziehen(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Täglicher Lauf', 'Einziehen', v_text);
  end;

  begin
    perform private.mandate_erloeschen(v_tag);
  exception when others then
    get stacked diagnostics v_text = message_text;
    perform private.lauf_fehler('Täglicher Lauf', 'Erlöschen', v_text);
  end;
end;
$$;

select cron.schedule('monatslauf', '0 4 1 * *', 'select private.monatslauf()');
select cron.schedule('geld-taeglich', '30 4 * * *', 'select private.geld_taeglich()');

-- ---------------------------------------------------------------------------
-- 8. Lesen
-- ---------------------------------------------------------------------------

/** Die laufende (geplante oder eingereichte) Lastschrift einer Forderung. */
create function private.laufende_lastschrift(p_forderung uuid)
returns public.lastschriften
language sql
stable
security definer
set search_path = ''
as $$
  select l.*
  from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
  where x.forderung_id = p_forderung and x.gilt and l.stand in ('geplant', 'eingereicht');
$$;

/** Eine Zeile wie in 8.1: Person, Art, Zeitraum, Bezeichnung, Betrag, fällig ab, Stand, Storno-Grund, Einzugstag, zahlt. */
create function private.forderung_zeile(p_forderung uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', f.id,
    'person_id', f.person_id,
    'person', p.vorname,
    'art', f.art,
    'zeitraum', f.zeitraum,
    'bezeichnung', f.bezeichnung,
    'betrag_cent', f.betrag_cent,
    'faellig_ab', f.faellig_ab,
    'stand', private.forderung_stand(f.id),
    'storno_grund', f.storno_grund,
    'einzugstag', (select e.einzugstag from public.einzuege e where e.id = (private.laufende_lastschrift(f.id)).einzug_id),
    'zahlt', case when z.zahler <> f.person_id then private.person_name(z.zahler) end)
  from public.forderungen f
  join public.personen p on p.id = f.person_id
  cross join lateral (select coalesce((private.laufende_lastschrift(f.id)).zahler_id, private.forderung_zahler(f.id)) as zahler) z
  where f.id = p_forderung;
$$;

/**
 * Forderungen der Person aus private.abrechnung_fuer() und, ohne Kopf, die
 * der Personen, für die sie zahlt (8.1). Wer nur zahlt, sieht nur, was er
 * zahlt.
 */
create function public.meine_forderungen()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.abrechnung_fuer();
  v_ich    uuid := private.handelnde_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  return coalesce((
    select jsonb_agg(private.forderung_zeile(f.id) order by f.faellig_ab desc, f.angelegt_am desc)
    from public.forderungen f
    where (f.person_id = v_person and private.darf_handeln_fuer(v_person))
       or ((f.person_id = v_person or v_person = v_ich)
           and (private.forderung_zahler(f.id) = v_ich
                or exists (select 1 from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
                            where x.forderung_id = f.id and l.zahler_id = v_ich)))), '[]'::jsonb);
end;
$$;

/** Lastschriften, deren Zahler die handelnde Person ist (8.1). */
create function public.meine_lastschriften()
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
    select jsonb_agg(jsonb_build_object(
             'id', l.id,
             'einzugstag', e.einzugstag,
             'betrag_cent', l.betrag_cent,
             'stand', l.stand,
             'mandatsreferenz', l.mandatsreferenz,
             'rueckgabe_datum', (select r.datum from public.rueckgaben r where r.lastschrift_id = l.id),
             'posten', (select coalesce(jsonb_agg(jsonb_build_object(
                                 'bezeichnung', f.bezeichnung, 'betrag_cent', x.betrag_cent, 'vorname', p.vorname)
                                 order by f.faellig_ab, f.angelegt_am), '[]'::jsonb)
                        from public.lastschrift_posten x
                        join public.forderungen f on f.id = x.forderung_id
                        join public.personen p on p.id = f.person_id
                        where x.lastschrift_id = l.id
                          and (x.gilt or (l.stand in ('verworfen', 'zurueckgegeben') and not x.herausgenommen))))
           order by e.einzugstag desc, l.angelegt_am desc)
    from public.lastschriften l
    join public.einzuege e on e.id = l.einzug_id
    where l.zahler_id = v_ich
      and (l.stand <> 'verworfen' or l.angekuendigt_am is not null)), '[]'::jsonb);
end;
$$;

/** Übersicht der Forderungen für die Verwaltung (8.2). */
create function public.forderungen_uebersicht(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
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
    select jsonb_agg(x.zeile order by x.faellig_ab desc, x.angelegt_am desc)
    from (
      select f.faellig_ab, f.angelegt_am,
             private.forderung_zeile(f.id) || jsonb_build_object(
               'person', private.person_name(f.person_id),
               'zahler_id', z.zahler,
               'zahler', private.person_name(z.zahler),
               'hat_mandat', private.gueltiges_mandat(z.zahler, private.heute()) is not null) as zeile
      from public.forderungen f
      cross join lateral (select private.forderung_zahler(f.id) as zahler) z
      where (v_art is null or f.art = v_art)
        and (v_person is null or f.person_id = v_person)
        and (v_zeit is null or f.zeitraum = v_zeit)
        and (v_stand is null or private.forderung_stand(f.id) = v_stand)
      order by f.faellig_ab desc, f.angelegt_am desc
      limit v_grenze) x), '[]'::jsonb);
end;
$$;

/** Geld einer Person für die Verwaltung (8.2). Ohne IBAN. */
create function public.person_finanzen(p_person uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  if not exists (select 1 from public.personen where id = p_person) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return jsonb_build_object(
    'bankverbindungen', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id, 'iban_ende', b.iban_ende, 'inhaber', b.inhaber, 'bank_name', b.bank_name,
                                          'aktiv', b.aktiv, 'angelegt_am', b.angelegt_am) order by b.angelegt_am desc)
      from public.bankverbindungen b where b.person_id = p_person), '[]'::jsonb),
    'mandate', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'referenz', m.referenz, 'stand', m.stand, 'erteilt_am', m.erteilt_am,
                                          'online', m.erteilt_online_am is not null, 'beendet_am', m.beendet_am,
                                          'sperrgrund', m.sperrgrund, 'zuletzt_genutzt_am', m.zuletzt_genutzt_am,
                                          'bankverbindung_id', m.bankverbindung_id) order by m.angelegt_am desc)
      from public.mandate m where m.person_id = p_person), '[]'::jsonb),
    'zahler', case when private.zahler_von(p_person) <> p_person
                   then jsonb_build_object('id', private.zahler_von(p_person), 'name', private.person_name(private.zahler_von(p_person))) end,
    'zahlt_fuer', coalesce((
      select jsonb_agg(distinct jsonb_build_object('id', m.person_id, 'name', private.person_name(m.person_id)))
      from public.mitgliedschaften m
      where m.zahler_id = p_person and (m.ende is null or m.ende >= private.heute())), '[]'::jsonb),
    'braucht_mandat', private.braucht_mandat(p_person),
    'lastschriften', coalesce((
      select jsonb_agg(jsonb_build_object('id', l.id, 'einzug_id', l.einzug_id, 'einzugstag', e.einzugstag,
                                          'betrag_cent', l.betrag_cent, 'stand', l.stand, 'mandatsreferenz', l.mandatsreferenz)
                       order by e.einzugstag)
      from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
      where l.zahler_id = p_person and l.stand in ('geplant', 'eingereicht')), '[]'::jsonb));
end;
$$;

/** Eine Forderung mit Zahlungen, Posten, Lastschriften und Rückgaben in zeitlicher Folge (8.2). */
create function public.forderung_akte(p_forderung uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_f public.forderungen;
begin
  perform private.pruefe_volle_rechte();
  select * into v_f from public.forderungen where id = p_forderung;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return private.forderung_zeile(p_forderung) || jsonb_build_object(
    'person', private.person_name(v_f.person_id),
    'mitgliedschaft_id', v_f.mitgliedschaft_id,
    'storniert_am', v_f.storniert_am,
    'storniert_von', private.person_name(v_f.storniert_von),
    'verlauf', coalesce((
      select jsonb_agg(v.eintrag order by v.zeit, v.reihe)
      from (
        select v_f.angelegt_am as zeit, 0 as reihe,
               jsonb_build_object('art', 'angelegt', 'zeit', v_f.angelegt_am) as eintrag
        union all
        select z.angelegt_am, 2, jsonb_build_object('art', 'zahlung', 'zeit', z.angelegt_am, 'id', z.id,
                 'betrag_cent', z.betrag_cent, 'datum', z.datum, 'weg', z.weg, 'quelle', z.quelle,
                 'notiz', z.notiz, 'lastschrift_id', z.lastschrift_id, 'rueckgabe_id', z.rueckgabe_id,
                 'gebucht_von', case when z.gebucht_von is not null then private.person_name(z.gebucht_von) end)
        from public.zahlungen z where z.forderung_id = p_forderung
        union all
        select l.angelegt_am, 1, jsonb_build_object('art', 'lastschrift', 'zeit', l.angelegt_am, 'id', l.id,
                 'einzug_id', l.einzug_id, 'einzugstag', e.einzugstag, 'stand', l.stand, 'gilt', x.gilt,
                 'zahler', private.person_name(l.zahler_id), 'kennung', l.kennung)
        from public.lastschrift_posten x
        join public.lastschriften l on l.id = x.lastschrift_id
        join public.einzuege e on e.id = l.einzug_id
        where x.forderung_id = p_forderung
        union all
        select r.angelegt_am, 3, jsonb_build_object('art', 'rueckgabe', 'zeit', r.angelegt_am, 'id', r.id,
                 'datum', r.datum, 'folge', r.folge, 'grund', r.grund, 'bankgebuehr_cent', r.bankgebuehr_cent,
                 'aufloesung', r.aufloesung, 'aufgeloest_am', r.aufgeloest_am)
        from public.rueckgaben r
        where r.lastschrift_id in (select x.lastschrift_id from public.lastschrift_posten x
                                    where x.forderung_id = p_forderung and not x.herausgenommen)
        union all
        select v_f.storniert_am, 4, jsonb_build_object('art', 'storniert', 'zeit', v_f.storniert_am, 'grund', v_f.storno_grund)
        where v_f.storniert_am is not null
      ) v), '[]'::jsonb));
end;
$$;

/** Die Einzüge, jüngste zuerst (8.2). */
create function public.einzuege_uebersicht(p_grenze integer default 24)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return coalesce((
    select jsonb_agg(x.zeile order by x.einzugstag desc, x.angelegt_am desc)
    from (
      select e.einzugstag, e.angelegt_am,
             jsonb_build_object('id', e.id, 'einzugstag', e.einzugstag, 'bezeichnung', e.bezeichnung,
               'automatisch', e.automatisch, 'stand', e.stand, 'summe_cent', e.summe_cent, 'anzahl', e.anzahl,
               'rueckgaben', (select count(*) from public.rueckgaben r join public.lastschriften l on l.id = r.lastschrift_id
                               where l.einzug_id = e.id)) as zeile
      from public.einzuege e
      order by e.einzugstag desc, e.angelegt_am desc
      limit least(greatest(coalesce(p_grenze, 24), 1), 500)) x), '[]'::jsonb);
end;
$$;

/** Kopf und Lastschriften eines Einzugs (8.2). */
create function public.einzug(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_e public.einzuege;
begin
  perform private.pruefe_volle_rechte();
  select * into v_e from public.einzuege where id = p_id;
  if not found then
    raise exception 'Diesen Einzug gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return to_jsonb(v_e) || jsonb_build_object(
    'angelegt_von', case when v_e.angelegt_von is not null then private.person_name(v_e.angelegt_von) end,
    'lastschriften', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', l.id, 'zahler_id', l.zahler_id, 'zahler', private.person_name(l.zahler_id),
               'kennung', l.kennung, 'betrag_cent', l.betrag_cent, 'stand', l.stand,
               'mandatsreferenz', l.mandatsreferenz,
               'personen', (select jsonb_agg(distinct private.person_name(f.person_id))
                            from public.lastschrift_posten x join public.forderungen f on f.id = x.forderung_id
                            where x.lastschrift_id = l.id and not x.herausgenommen),
               'arten', (select jsonb_agg(distinct f.art)
                         from public.lastschrift_posten x join public.forderungen f on f.id = x.forderung_id
                         where x.lastschrift_id = l.id and not x.herausgenommen),
               'rueckgabe', (select jsonb_build_object('id', r.id, 'datum', r.datum, 'folge', r.folge,
                                                       'aufloesung', r.aufloesung, 'grund', r.grund,
                                                       'bankgebuehr_cent', r.bankgebuehr_cent)
                             from public.rueckgaben r where r.lastschrift_id = l.id))
             order by private.person_name(l.zahler_id))
      from public.lastschriften l where l.einzug_id = p_id), '[]'::jsonb));
end;
$$;

/** Je Zahler ohne gültiges Mandat mit einziehbaren Forderungen (8.2). */
create function public.ohne_mandat()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'zahler_id', x.zahler, 'name', private.person_name(x.zahler), 'summe_cent', x.summe, 'anzahl', x.anzahl,
             'aelteste_faelligkeit', x.aelteste,
             -- Eine minderjährige Person zahlt nur selbst, wenn kein Zahler eingetragen ist.
             'kind_ohne_zahler', private.ist_minderjaehrig(x.zahler),
             'mandat', coalesce((select m.stand::text from public.mandate m where m.person_id = x.zahler
                                 order by (m.stand in ('aktiv', 'gesperrt')) desc, m.angelegt_am desc limit 1), 'keins'))
           order by private.person_name(x.zahler))
    from (select private.forderung_zahler(f.id) as zahler, sum(f.betrag_cent) as summe, count(*)::integer as anzahl,
                 min(f.faellig_ab) as aelteste
          from public.forderungen f
          where f.storniert_am is null and private.forderung_einziehbar(f.id)
          group by 1) x
    where private.gueltiges_mandat(x.zahler, private.heute()) is null), '[]'::jsonb);
end;
$$;

/** Rückgaben mit Folge melden, die nicht aufgelöst sind (8.2). */
create function public.klaerungen()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id, 'lastschrift_id', r.lastschrift_id, 'zahler_id', l.zahler_id,
             'zahler', private.person_name(l.zahler_id), 'betrag_cent', l.betrag_cent,
             'datum', r.datum, 'grund', r.grund) order by r.datum, r.angelegt_am)
    from public.rueckgaben r join public.lastschriften l on l.id = r.lastschrift_id
    where r.folge = 'melden' and r.aufloesung is null), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Ergänzungen an den Paketen 2 und 3
-- ---------------------------------------------------------------------------

/** Paket 2 mit dem Schritt mandat nach notfallkontakt: Pflicht, wenn private.braucht_mandat wahr ist; erledigt mit einem aktiven Mandat. */
create or replace function private.onboarding_schritte(p_person uuid)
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
    -- Paket 4: das SEPA-Mandat, Pflicht für jeden, der eins braucht.
    (4.5, 'mandat',
        private.braucht_mandat(p.id),
        exists (select 1 from public.mandate m where m.person_id = p.id and m.stand = 'aktiv')),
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

/** Paket 2, dazu der Name des Schritts mandat in der Meldung. */
create or replace function public.onboarding_abschliessen()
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
             when 'mandat'         then 'SEPA-Mandat'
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

/** Paket 2, dazu mandat_vorschau() für den Schritt mandat. */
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
      from private.onboarding_schritte(v_p.id) s), '[]'::jsonb),
    'fehlende_stammdaten', to_jsonb(private.fehlende_stammdaten(
      v_p.geburtsdatum, v_p.geschlecht, v_p.strasse, v_p.plz, v_p.ort, v_p.telefon, v_p.mobil)),
    'offene_rechtstexte', to_jsonb(private.offene_rechtstexte(v_p.id)),
    -- Paket 4: was der Schritt mandat zeigt.
    'mandat_vorschau', public.mandat_vorschau(),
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

/** Paket 2, dazu braucht_mandat und hat_mandat. */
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
    -- Paket 4
    'braucht_mandat', private.braucht_mandat(v_ich),
    'hat_mandat', exists (select 1 from public.mandate m where m.person_id = v_ich and m.stand = 'aktiv'),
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

/** Paket 2, dazu offene Forderungen der Person und solche, die sie zahlt. */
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
         then 'Es sind noch Forderungen offen.' end
  ], null);
$$;

/** Paket 2, dazu Mandate und Bankverbindungen (9). Die Belege bleiben. */
create or replace function private.konto_loeschen_ausfuehren(p_person uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich   uuid := private.handelnde_person();
  v_konto uuid;
  v_lauf  integer;
  v_name  text;
begin
  perform pg_advisory_xact_lock(hashtext('konto_loeschen'));

  select p.auth_user_id into v_konto from public.personen p where p.id = p_person for update;

  select count(*)::integer + 1 into v_lauf from public.personen where geloescht_am is not null;
  v_name := 'Person ' || v_lauf;

  -- 1. Stammdaten.
  update public.personen set
    vorname = 'Gelöscht', nachname = v_name,
    titel = null, geschlecht = null, anrede = null, geburtsdatum = null,
    email = null, telefon = null, mobil = null,
    strasse = null, plz = null, ort = null, land = null, staatsangehoerigkeit = null,
    notfall_name = null, notfall_telefon = null, notfall_beziehung = null,
    lk = null, nuliga_id = null, ebusy_person_id = null, altdaten = null, import_hinweise = null,
    eingeladen_am = null, auth_user_id = null, zugang_pausiert_am = null,
    geloescht_am = now()
  where id = p_person;

  -- 2. Was an der Person hängt. Rollen gehen mit, auch wenn der Austritt
  -- noch nicht vollzogen war. Vertretungen: nur beendete oder abgelaufene
  -- (7.5). Eine gültige als Vertreter verhindert das Löschen; eine gültige
  -- des gelöschten Kindes bleibt, wirkt aber nicht (darf_handeln_fuer).
  delete from public.merkmale where person_id = p_person;
  delete from public.notizen where person_id = p_person;
  -- Auch Benachrichtigungen an andere, die die Person betreffen: Ihr Text
  -- nennt den Namen.
  delete from public.benachrichtigungen where empfaenger_id = p_person or betrifft_id = p_person;
  delete from public.vertretungen
   where (vertretene_id = p_person or vertreter_id = p_person)
     and (beendet_am is not null or gueltig_bis <= private.heute());
  delete from public.zustimmungen where person_id = p_person;
  delete from public.rollen where person_id = p_person;

  -- 3. Notizen, die die Person über andere geschrieben hat.
  update public.notizen set verfasst_von = null, verfasser_name = null where verfasst_von = p_person;

  -- 4. Anträge.
  update public.antragspersonen set
    vorname = 'Gelöscht', nachname = v_name,
    titel = null, geschlecht = null, anrede = null, geburtsdatum = null, email = null,
    telefon = null, mobil = null, strasse = null, plz = null, ort = null, land = null,
    hinweis = null
  where person_id = p_person;
  -- Der Kopf eines eigenen Antrags trägt die Adresse. Sie ist Pflicht und
  -- wird durch einen Platzhalter ersetzt.
  update public.mitgliedsantraege set
    email = ('geloescht-' || id::text || '@tcm.invalid')::extensions.citext,
    nachricht = null, ip_hash = null, user_agent = null
  where antragsteller_id = p_person;

  -- Paket 4, Geld: Mandate widerrufen, ohne Text und Inhaber; die
  -- Bankverbindungen ohne IBAN, Fingerabdruck, Endziffern, Inhaber und Bank.
  -- Forderungen, Zahlungen, Lastschriften, Posten und Rückgaben bleiben als
  -- Belege; ihre Verweise zeigen auf die anonymisierte Zeile. Wer gebucht,
  -- erfasst oder aufgelöst hat, wird leer.
  update public.mandate set stand = 'widerrufen', beendet_am = private.heute()
   where person_id = p_person and stand in ('aktiv', 'gesperrt');
  update public.mandate set mandatstext = null, inhaber_bestaetigt = null
   where person_id = p_person and (mandatstext is not null or inhaber_bestaetigt is not null);
  update public.bankverbindungen set aktiv = false, iban_verschluesselt = null, iban_fingerabdruck = null,
                                     iban_ende = null, inhaber = null, bank_name = null
   where person_id = p_person;
  update public.zahlungen set gebucht_von = null where gebucht_von = p_person;
  update public.rueckgaben set erfasst_von = null where erfasst_von = p_person;
  update public.rueckgaben set aufgeloest_von = null where aufgeloest_von = p_person;

  -- 6. Mitgliedschaften: Nummer, Beginn und Ende bleiben.
  update public.mitgliedschaften set
    notizen = null, altdaten = null, import_hinweise = null, kuendigung_grund = null
  where person_id = p_person;

  -- 7. Die Anmeldung.
  if v_konto is not null then
    delete from auth.users where id = v_konto;
  end if;

  -- 5. Protokoll: Zeit, Tabelle und Aktion bleiben, der Inhalt geht. Erst
  -- jetzt, damit auch die Einträge der Schritte oben leer sind.
  -- Dazu Einträge zu den Antragszeilen der Person, die entstanden, bevor
  -- die Zeile mit ihr verknüpft war (betrifft_id leer).
  update public.protokoll set aenderung = '{}'::jsonb, kennung = null
  where betrifft_id = p_person
     or (tabelle = 'antragspersonen'
         and zeile_id in (select ap.id from public.antragspersonen ap where ap.person_id = p_person));

  -- 8. Das Ereignis, mit Grund und ohne Namen.
  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  values ('personen', p_person, p_person, 'ereignis', 'konto_geloescht', '{}'::jsonb,
          case when p_grund is not null then jsonb_build_object('grund', p_grund) end,
          v_ich, private.anmeldung());
end;
$$;

/** Paket 3, dazu ohne_mandat: Zahler der Forderungen des Laufs ohne gültiges Mandat. */
create or replace function public.beitraege_vorschau(p_jahr integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute    date := private.heute();
  v_jahr     integer := coalesce(p_jahr, extract(year from private.heute())::integer);
  v_tag      date;
  v_lauf     record;
  v_wechsel  jsonb;
  v_ohne_art jsonb;
  v_ohne_preis jsonb;
  v_ohne_geb jsonb;
  v_paar     jsonb;
  v_ohne_mandat jsonb;
begin
  perform private.pruefe_volle_rechte();

  if v_jahr < extract(year from v_heute)::integer or v_jahr > 2200 then
    raise exception 'Die Vorschau gibt es für das laufende und die kommenden Jahre.' using errcode = 'invalid_parameter_value';
  end if;
  v_tag := case when v_jahr = extract(year from v_heute)::integer then v_heute else make_date(v_jahr, 1, 1) end;

  begin
    -- Austritte bis zum Stichtag, wie der Lauf sie vollzieht; danach steht
    -- fest, welche Gemeinschaften sich auflösen.
    perform private.austritte_bis(v_tag);

    -- Vor dem Lauf: was er wechseln wird, und die Wechsel durch aufgelöste
    -- Gemeinschaften zum 01.01. des Jahres.
    select coalesce(jsonb_agg(x.zeile order by x.name), '[]'::jsonb) into v_wechsel
    from (
      select private.person_name(w.person_id) as name,
             jsonb_build_object('mitgliedschaft_id', w.mitgliedschaft_id, 'person_id', w.person_id,
               'name', private.person_name(w.person_id),
               'alte_art', (select a.name from public.beitragsarten a where a.id = w.alte_art_id),
               'neue_art', (select a.name from public.beitragsarten a where a.id = w.neue_art_id),
               'grund', w.grund) as zeile
      from private.wechsel_faellig(v_jahr) w
      join public.mitgliedschaften m on m.id = w.mitgliedschaft_id
      where m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      union all
      select private.person_name(m.person_id),
             jsonb_build_object('mitgliedschaft_id', m.id, 'person_id', m.person_id,
               'name', private.person_name(m.person_id),
               'alte_art', alt_a.name, 'neue_art', neu_a.name, 'grund', 'gemeinschaft')
      from public.beitragszuordnungen neu
      join public.beitragszuordnungen alt
        on alt.mitgliedschaft_id = neu.mitgliedschaft_id and alt.gueltig_bis = neu.gueltig_ab - 1
      join public.beitragsarten alt_a on alt_a.id = alt.beitragsart_id and alt_a.gemeinschaft <> 'keine'
      join public.beitragsarten neu_a on neu_a.id = neu.beitragsart_id and neu_a.gemeinschaft = 'keine'
      join public.mitgliedschaften m on m.id = neu.mitgliedschaft_id
      where neu.gueltig_ab = make_date(v_jahr, 1, 1)
        and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
    ) x;

    -- Der Lauf selbst, danach zurückgerollt.
    select * into v_lauf from private.beitraege_nachziehen(v_tag);

    select coalesce(jsonb_agg(jsonb_build_object(
             'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id)) order by m.nummer), '[]'::jsonb)
      into v_ohne_art
    from public.mitgliedschaften m
    where m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and private.zuordnung_am(m.id, v_tag) is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'zuordnung_id', z.id, 'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_ohne_preis
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and private.beitragspreis(z.beitragsart_id, v_jahr) is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'zuordnung_id', z.id, 'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_ohne_geb
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    join public.personen p on p.id = m.person_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and a.alter_hoechstens is not null and p.geburtsdatum is null;

    select coalesce(jsonb_agg(jsonb_build_object(
             'mitgliedschaft_id', m.id, 'person_id', m.person_id, 'nummer', m.nummer,
             'name', private.person_name(m.person_id), 'beitragsart', a.name) order by m.nummer), '[]'::jsonb)
      into v_paar
    from public.beitragszuordnungen z
    join public.mitgliedschaften m on m.id = z.mitgliedschaft_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    where z.gueltig_ab <= v_tag and (z.gueltig_bis is null or z.gueltig_bis >= v_tag)
      and m.beginn <= v_tag and (m.ende is null or m.ende >= v_tag)
      and a.gemeinschaft = 'paar'
      and (select count(*) from public.mitgliedschaften x
            join public.beitragsgemeinschaften g on g.id = x.beitragsgemeinschaft_id and g.aufgeloest_am is null
            where x.beitragsgemeinschaft_id = m.beitragsgemeinschaft_id
              and x.beginn <= v_tag and (x.ende is null or x.ende >= v_tag)) <> 2;

    -- Paket 4: Zahler der Forderungen des Laufs ohne gültiges Mandat.
    select coalesce(jsonb_agg(jsonb_build_object(
             'zahler_id', x.zahler, 'name', private.person_name(x.zahler), 'anzahl', x.anzahl, 'summe_cent', x.summe)
             order by private.person_name(x.zahler)), '[]'::jsonb)
      into v_ohne_mandat
    from (select private.forderung_zahler(f.id) as zahler, count(*)::integer as anzahl, sum(f.betrag_cent) as summe
          from public.forderungen f
          where f.angelegt_am = now() and f.art = 'beitrag' and f.beitragszuordnung_id is not null
            and f.storniert_am is null
          group by 1) x
    where private.gueltiges_mandat(x.zahler, v_heute) is null;

    raise exception 'Vorschau zurückrollen' using errcode = 'TV001';
  exception when sqlstate 'TV001' then
    null;
  end;

  return jsonb_build_object(
    'jahr', v_jahr,
    'stichtag', v_tag,
    'forderungen', jsonb_build_object('anzahl', v_lauf.erzeugt, 'summe_cent', v_lauf.summe_cent),
    'uebersprungen', v_lauf.uebersprungen,
    'ohne_beitragsart', v_ohne_art,
    'ohne_preis', v_ohne_preis,
    'wechsel', v_wechsel,
    'ohne_geburtsdatum', v_ohne_geb,
    'paar_unvollstaendig', v_paar,
    'ohne_mandat', v_ohne_mandat);
end;
$$;


-- ---------------------------------------------------------------------------
-- Korrektur der Beitragsart bei bezahltem Beitrag (Entscheidung Lucas zu
-- PR #220, Frage 4). Ersetzt private.zuordnung_setzen aus
-- 20270101000900_beitraege.sql; geändert ist nur die Korrektur: Was
-- bezahlt, erlassen, im Einzug oder nach der Datei angekündigt ist, bleibt
-- stehen, und die Verwaltung bekommt je Forderung eine Nachricht.
-- ---------------------------------------------------------------------------

/** Je stehen gebliebener Forderung eine Nachricht mit Person, Zeitraum, altem und neuem Betrag. */
create function private.beitrag_korrektur_melden(p_forderungen uuid[], p_zuordnung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f     public.forderungen;
  v_neu   integer;
  v_stand text;
begin
  if coalesce(cardinality(p_forderungen), 0) = 0 then
    return;
  end if;
  select b.betrag_cent into v_neu from private.beitrag_berechnen(p_zuordnung, private.heute()) b;
  for v_f in select * from public.forderungen where id = any (p_forderungen) order by zeitraum loop
    v_stand := private.forderung_stand(v_f.id);
    perform private.verwaltung_benachrichtigen(v_f.person_id, 'beitrag_korrektur', 'Beitrag von Hand ausgleichen',
      format('Die Beitragsart von %s ist korrigiert. Der Beitrag für %s ist %s und bleibt stehen: bisher %s, nach der neuen Beitragsart %s. Bitte den Unterschied von Hand ausgleichen.',
             private.person_name(v_f.person_id), v_f.zeitraum,
             case v_stand when 'bezahlt' then 'bezahlt' when 'erlassen' then 'erlassen' when 'im_einzug' then 'im Einzug'
                          else 'schon in einer Bankdatei' end,
             private.euro(v_f.betrag_cent),
             case when v_neu is null then 'noch ohne Preis' else private.euro(v_neu) end));
  end loop;
end;
$$;

create or replace function private.zuordnung_setzen(
  p_mitgliedschaft uuid, p_beitragsart uuid, p_angaben jsonb, p_gemeinschaft boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute     date := private.heute();
  v_feld      text;
  v_ab        date;
  v_hinweis   text;
  v_korrektur boolean;
  v_m         public.mitgliedschaften;
  v_art       public.beitragsarten;
  v_z         public.beitragszuordnungen;
  v_f         uuid;
  v_id        uuid;
  v_geburt    date;
  v_jan       date := make_date(extract(year from private.heute())::integer, 1, 1);
  v_stand     text;
  v_bleibt    uuid[] := '{}';
begin
  if p_angaben is not null and jsonb_typeof(p_angaben) not in ('object', 'null') then
    raise exception 'Die Angaben sind ungültig.' using errcode = 'invalid_parameter_value';
  end if;
  for v_feld in select jsonb_object_keys(coalesce(nullif(p_angaben, 'null'::jsonb), '{}'::jsonb)) loop
    if v_feld not in ('ab', 'hinweis', 'korrektur') then
      raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if jsonb_typeof(p_angaben -> 'korrektur') not in ('boolean', 'null') then
    raise exception 'Das Feld korrektur braucht ja oder nein.' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_typeof(p_angaben -> 'hinweis') not in ('string', 'null')
     or jsonb_typeof(p_angaben -> 'ab') not in ('string', 'null') then
    raise exception 'Hinweis und ab brauchen einen Text.' using errcode = 'invalid_parameter_value';
  end if;
  v_korrektur := coalesce((p_angaben ->> 'korrektur')::boolean, false);
  v_hinweis := nullif(btrim(coalesce(p_angaben ->> 'hinweis', '')), '');
  if char_length(v_hinweis) > 500 then
    raise exception 'Der Hinweis darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  begin
    v_ab := nullif(btrim(coalesce(p_angaben ->> 'ab', '')), '')::date;
  exception when invalid_datetime_format or datetime_field_overflow then
    raise exception 'Das Datum ab hat das falsche Format.' using errcode = 'invalid_parameter_value';
  end;

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.ende < v_heute then
    raise exception 'Die Mitgliedschaft ist beendet.' using errcode = 'check_violation';
  end if;

  select * into v_art from public.beitragsarten where id = p_beitragsart;
  if not found then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'no_data_found';
  end if;
  if not v_art.aktiv then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'check_violation';
  end if;
  select p.geburtsdatum into v_geburt from public.personen p where p.id = v_m.person_id;
  if not p_gemeinschaft then
    if v_art.gemeinschaft <> 'keine' then
      raise exception 'Diese Beitragsart gibt es nur für Paare. Bitte eine Beitragsgemeinschaft bilden.'
        using errcode = 'check_violation';
    end if;
    if v_m.beitragsgemeinschaft_id is not null then
      raise exception 'Die Mitgliedschaft ist in einer Beitragsgemeinschaft. Bitte zuerst die Gemeinschaft auflösen.'
        using errcode = 'check_violation';
    end if;
  end if;

  -- Korrektur: die heute gültige Zuordnung, vor dem Beginn die erste.
  if v_korrektur then
    if v_ab is not null then
      raise exception 'Eine Korrektur gilt ab dem Beginn der Zuordnung, ohne ab.' using errcode = 'invalid_parameter_value';
    end if;
    select * into v_z from public.beitragszuordnungen
     where id = private.zuordnung_am(v_m.id, greatest(v_heute, v_m.beginn)) for update;
    if not found then
      raise exception 'Es gibt keine gültige Zuordnung, die sich korrigieren lässt.' using errcode = 'check_violation';
    end if;
    if v_z.beitragsart_id = p_beitragsart then
      raise exception 'Die Mitgliedschaft hat diese Beitragsart schon.' using errcode = 'check_violation';
    end if;
    if private.zu_alt_fuer(p_beitragsart, v_geburt, greatest(v_jan, v_z.gueltig_ab)) then
      raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
    end if;

    -- Über die Mitgliedschaft, nicht nur die heutige Zuordnung: Nach einer
    -- früheren Korrektur mit Teilung hängt die Forderung des Jahres an der
    -- alten Zuordnung.
    for v_f in
      select f.id from public.forderungen f
      where f.mitgliedschaft_id = v_m.id
        and f.beitragszuordnung_id is not null
        and f.art = 'beitrag'
        and f.zeitraum = extract(year from v_heute)::integer::text
        and f.storniert_am is null
    loop
      -- Paket 4 (Entscheidung Lucas zu PR #220, Frage 4): Bezahlt, erlassen,
      -- im Einzug oder nach der Datei angekündigt bleibt die Forderung
      -- stehen; für ihr Jahr entsteht keine neue. Die Verwaltung gleicht
      -- den Unterschied von Hand aus.
      v_stand := private.forderung_stand(v_f);
      if v_stand in ('bezahlt', 'erlassen', 'im_einzug')
         or (v_stand = 'angekuendigt' and private.forderung_einzugsstand(v_f) <> 'entwurf') then
        v_bleibt := v_bleibt || v_f;
      else
        perform private.forderung_stornieren(v_f, 'Korrektur der Beitragsart');
      end if;
    end loop;

    -- Beginnt die Zuordnung in einem früheren Jahr: teilen. Die früheren
    -- Jahre behalten ihre Art und ihre Forderungen.
    if v_z.gueltig_ab < v_jan then
      update public.beitragszuordnungen set gueltig_bis = v_jan - 1 where id = v_z.id;
      insert into public.beitragszuordnungen
        (mitgliedschaft_id, beitragsart_id, gueltig_ab, gueltig_bis, hinweis, angelegt_von)
      values (v_m.id, p_beitragsart, v_jan, v_z.gueltig_bis, coalesce(v_hinweis, v_z.hinweis),
              private.handelnde_person())
      returning id into v_id;
      -- Die neue Zuordnung rechnet ein Jahr, dessen Forderung stehen blieb,
      -- nicht noch einmal.
      if cardinality(v_bleibt) > 0 then
        update public.beitragszuordnungen set berechnet_bis = make_date(extract(year from v_heute)::integer, 12, 31)
         where id = v_id;
      end if;
      perform private.beitrag_korrektur_melden(v_bleibt, v_id);
      return v_id;
    end if;

    -- Eine stehen gebliebene Forderung belegt ihr Jahr weiter
    -- (forderungen_eine_je_zuordnung_und_zeitraum); der Lauf legt dafür
    -- nichts neu an.
    -- Blieb eine Forderung für das Jahr stehen, rechnet der Lauf das Jahr
    -- nicht noch einmal (sie kann an einer anderen Zuordnung hängen, dann
    -- hielte der eindeutige Index nicht).
    update public.beitragszuordnungen set
      beitragsart_id      = p_beitragsart,
      berechnet_bis       = case when cardinality(v_bleibt) > 0
                                 then make_date(extract(year from v_heute)::integer, 12, 31) end,
      wechsel_gemeldet_am = null,
      hinweis             = coalesce(v_hinweis, hinweis)
    where id = v_z.id;
    perform private.beitrag_korrektur_melden(v_bleibt, v_z.id);
    return v_z.id;
  end if;

  -- Erste Zuordnung: ab dem Beginn.
  if not exists (select 1 from public.beitragszuordnungen z where z.mitgliedschaft_id = v_m.id) then
    if v_ab is not null then
      raise exception 'Die erste Beitragsart gilt ab dem Beginn der Mitgliedschaft, ohne ab.'
        using errcode = 'invalid_parameter_value';
    end if;
    if private.zu_alt_fuer(p_beitragsart, v_geburt, v_m.beginn) then
      raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
    end if;
    insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis, angelegt_von)
    values (v_m.id, p_beitragsart, v_m.beginn, v_hinweis, private.handelnde_person())
    returning id into v_id;
    return v_id;
  end if;

  -- Wechsel zum 01.01.
  v_ab := coalesce(v_ab, make_date(extract(year from v_heute)::integer + 1, 1, 1));
  if extract(month from v_ab) <> 1 or extract(day from v_ab) <> 1 or v_ab <= v_heute then
    raise exception 'Ein Wechsel gilt ab einem 01.01. nach heute.' using errcode = 'invalid_parameter_value';
  end if;
  if v_m.ende is not null and v_ab > v_m.ende then
    raise exception 'Die Mitgliedschaft endet vorher.' using errcode = 'check_violation';
  end if;
  if private.zu_alt_fuer(p_beitragsart, v_geburt, v_ab) then
    raise exception 'Die Person ist für diese Beitragsart zu alt.' using errcode = 'check_violation';
  end if;

  select * into v_z from public.beitragszuordnungen
   where id = private.zuordnung_am(v_m.id, v_ab - 1) for update;
  if not found then
    raise exception 'Vor dem Beginn der Mitgliedschaft bitte korrigieren statt wechseln.' using errcode = 'check_violation';
  end if;

  -- Eine geplante spätere Zuordnung wird ersetzt.
  delete from public.beitragszuordnungen z where z.mitgliedschaft_id = v_m.id and z.gueltig_ab >= v_ab;

  -- Dieselbe Art wie bisher: Der Plan ist aufgehoben, die bisherige gilt
  -- wieder bis auf Weiteres.
  if v_z.beitragsart_id = p_beitragsart then
    update public.beitragszuordnungen set gueltig_bis = null, hinweis = coalesce(v_hinweis, hinweis)
     where id = v_z.id;
    return v_z.id;
  end if;

  update public.beitragszuordnungen set gueltig_bis = v_ab - 1 where id = v_z.id;

  insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis, angelegt_von)
  values (v_m.id, p_beitragsart, v_ab, v_hinweis, private.handelnde_person())
  returning id into v_id;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------

revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.monatslauf_jetzt() from public, anon, authenticated;
revoke execute on function public.meine_forderungen() from public, anon, authenticated;
revoke execute on function public.meine_lastschriften() from public, anon, authenticated;
revoke execute on function public.forderungen_uebersicht(jsonb) from public, anon, authenticated;
revoke execute on function public.person_finanzen(uuid) from public, anon, authenticated;
revoke execute on function public.forderung_akte(uuid) from public, anon, authenticated;
revoke execute on function public.einzuege_uebersicht(integer) from public, anon, authenticated;
revoke execute on function public.einzug(uuid) from public, anon, authenticated;
revoke execute on function public.ohne_mandat() from public, anon, authenticated;
revoke execute on function public.klaerungen() from public, anon, authenticated;

-- Was Policies aufrufen (Pakete 1 und 3, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;
grant execute on function private.sieht_abrechnung_von(uuid) to authenticated;
grant execute on function private.sieht_abrechnung_der_mitgliedschaft(uuid) to authenticated;

grant execute on function public.monatslauf_jetzt() to authenticated;
grant execute on function public.meine_forderungen() to authenticated;
grant execute on function public.meine_lastschriften() to authenticated;
grant execute on function public.forderungen_uebersicht(jsonb) to authenticated;
grant execute on function public.person_finanzen(uuid) to authenticated;
grant execute on function public.forderung_akte(uuid) to authenticated;
grant execute on function public.einzuege_uebersicht(integer) to authenticated;
grant execute on function public.einzug(uuid) to authenticated;
grant execute on function public.ohne_mandat() to authenticated;
grant execute on function public.klaerungen() to authenticated;
