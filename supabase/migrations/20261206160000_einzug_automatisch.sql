-- ===========================================================================
-- Der Einzug läuft von selbst: fester Einzugstag, Ankündigung und Abschluss
--
-- Bisher stellte der Kassenwart jeden Einzug von Hand zusammen
-- (einzug_vorbereiten) und schloss ihn nach den Rückläufern von Hand ab
-- (complete_debit_batch). Das neue Webdesign (Board „Einzug“, Einstellungen
-- „Lastschrift & Bank“) dreht das um:
--
--   1. Fester Einzugstag im Monat (sepa.collection_day, 1–28).
--   2. Am Tag der Vorabankündigung - Einzugstag minus
--      sepa.prenotification_days - kündigt die Datenbank alle offenen
--      Forderungen an, die eingezogen werden können, und legt den Einzug für
--      diesen Tag an. Was nicht geht (kein Mandat, unter dem Mindestbetrag),
--      bleibt offen, mit derselben Prüfung wie von Hand (einzug_pruefung).
--      Rückläufer kommen wie im Einzug von Hand mit in den nächsten Einzug
--      (Entscheidung vom 06.12.2026: kein zweiter Zahlungsweg) und werden
--      dafür wie dort neu angekündigt.
--      Forderungen mit einer späteren Fälligkeit (due_date, etwa aus dem
--      Beitragslauf) warten auf den Einzug, der auf oder nach ihr liegt.
--   3. Ein automatisch angelegter, eingereichter Einzug gilt nach der Frist
--      für Rückläufer (sepa.return_deadline_days nach dem Einzugstag, Default
--      56 Tage: Rücklastschriften kommen bis zu acht Wochen) als
--      abgeschlossen; alle Posten ohne Rückläufer sind bezahlt. Von Hand
--      angelegte Einzüge schließt weiter der Kassenwart ab.
--
-- Die Automatik legt den Einzug als Entwurf an. Bankdatei erzeugen und bei
-- der Bank einreichen bleibt Sache des Kassenwarts; die Finanzen zeigen es als
-- nächsten Schritt.
--
-- Die Trigger des Verwaltungsprotokolls schreiben ohne angemeldetes Konto
-- nichts zu charges. Deshalb trägt jeder Lauf selbst einen Sammeleintrag ein
-- (action 'event', changed_by null = die App selbst).
--
-- Beides läuft täglich über pg_cron (private.einzug_taeglich), und nur, wenn
-- sepa.auto_collection eingeschaltet ist. Der Schalter steht beim Einführen
-- auf aus: das erste Einschalten ist eine Entscheidung des Vorstands, kein
-- Nebeneffekt des Deploys - die Automatik verschickt Ankündigungen an alle
-- Zahler.
--
-- Abwärtskompatibel: nur neue Einstellungen, eine neue Spalte mit Default
-- (debit_batches.automatisch) und neue Funktionen. einzug_vorbereiten,
-- announce_charges und complete_debit_batch bleiben unverändert; Web und Apps
-- der alten Fassung arbeiten weiter wie bisher.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Einstellungen
-- ---------------------------------------------------------------------------
insert into public.settings (key, value, value_type, label, description) values
  ('sepa.collection_day', '15'::jsonb, 'integer', 'Einzugstag',
   'Fester Tag im Monat (1 bis 28), an dem gesammelt eingezogen wird. '
   'Angekündigte Forderungen mit Mandat kommen automatisch in diesen Einzug.'),
  ('sepa.return_deadline_days', '56'::jsonb, 'integer', 'Frist für Rückläufer in Tagen',
   'So viele Tage nach dem Einzugstag gilt ein automatisch angelegter, '
   'eingereichter Einzug als abgeschlossen und alle Forderungen ohne '
   'Rückläufer als bezahlt. Rücklastschriften kommen bis zu acht Wochen.'),
  ('sepa.auto_collection', 'false'::jsonb, 'boolean', 'Einzug automatisch',
   'Wenn an: am Tag der Vorabankündigung kündigt die App alle einziehbaren '
   'Forderungen an und legt den Einzug an; nach der Frist für Rückläufer '
   'schließt sie ihn ab.')
on conflict (key) do nothing;

-- Für frische Datenbanken (der Seed leert settings und ruft diese Funktion):
-- die drei Einstellungen von oben gehören zu den Standardwerten.
create or replace function public.ensure_default_settings()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before integer;
  v_after  integer;
begin
  select count(*) into v_before from public.settings;

  insert into public.settings (key, value, value_type, label, description) values
    ('booking.max_open_bookings', '0'::jsonb, 'integer', 'Maximale offene Buchungen',
     'Wie viele künftige Buchungen ein Mitglied gleichzeitig haben darf. '
     'Mitspieler zählen mit. 0 bedeutet unbegrenzt.'),
    ('booking.lead_days', '7'::jsonb, 'integer', 'Buchungsvorlauf in Tagen',
     'Rollierend: buchbar ist alles innerhalb der nächsten X Tage.'),
    ('booking.opening_time', '"08:00"'::jsonb, 'time', 'Öffnungszeit',
     'Früheste Startzeit einer Buchung.'),
    ('booking.closing_time', '"21:00"'::jsonb, 'time', 'Schließzeit',
     'Späteste Endzeit einer Buchung.'),
    ('booking.slot_minutes', '30'::jsonb, 'integer', 'Raster in Minuten',
     'Startzeiten müssen auf dieses Raster fallen (30 = :00 und :30).'),
    ('booking.display_minutes', '60'::jsonb, 'integer', 'Raster der Plananzeige',
     'In welchen Schritten der Belegungsplan Zeilen zeigt. Gebucht wird im '
     'feineren Raster aus booking.slot_minutes.'),
    ('booking.guest_fee_cents', '1000'::jsonb, 'integer', 'Gastgebühr in Cent',
     '0 = keine Gebühr. Sonst wird sie je Gast dem buchenden Mitglied '
     'berechnet und mit der nächsten Lastschrift eingezogen.'),
    ('notifications.mail_kinds',
     '"booking_displaced,booking_cancelled,booking_removed,application_new,charge_announced,charge_returned,booking_moved,event_promoted,event_cancelled,event_changed,account_deletion_requested"'::jsonb,
     'text', 'Benachrichtigungen, die auch per E-Mail gehen',
     'Kommagetrennte Liste. Wer bei "E-Mails zu Buchungen" auf "Alle" steht, '
     'bekommt jede Art; alle anderen nur diese hier.'),
    ('drinks.min_debit_cents', '500'::jsonb, 'integer', 'Mindestbetrag Lastschrift',
     'Beträge darunter werden nicht eingezogen, sondern beim nächsten Lauf '
     'mitgenommen. Die Schwelle gilt je Zahler über alle offenen Forderungen.'),
    ('drinks.void_window_minutes', '15'::jsonb, 'integer', 'Storno-Fenster Getränke',
     'So lange darf ein Mitglied eine eigene Fehlbuchung selbst zurücknehmen.'),
    ('sepa.creditor_id', '""'::jsonb, 'text', 'Gläubiger-Identifikationsnummer',
     'Aus dem eBuSy-Backend übernehmen. Muss unverändert bleiben, damit die '
     'Bestandsmandate gültig bleiben.'),
    ('sepa.creditor_iban', '""'::jsonb, 'text', 'IBAN des Vereinskontos',
     'Auf dieses Konto werden die Lastschriften gutgeschrieben. Ohne sie lässt '
     'sich keine Datei erzeugen.'),
    ('sepa.creditor_bic', '""'::jsonb, 'text', 'BIC des Vereinskontos',
     'Optional. Fehlt sie, trägt die Datei NOTPROVIDED - das reicht innerhalb '
     'des SEPA-Raums.'),
    ('sepa.pain_version', '"pain.008.001.08"'::jsonb, 'text', 'Format der Lastschriftdatei',
     'Mit der Hausbank abklären.'),
    ('sepa.prenotification_days', '14'::jsonb, 'integer', 'Vorabankündigung in Tagen',
     'Pflicht vor jedem Einzug. So viele Tage müssen zwischen Ankündigung '
     'und Fälligkeit liegen.'),
    ('sepa.creditor_name', '"TC Muckensturm e.V."'::jsonb, 'text', 'Name des Zahlungsempfängers',
     'Erscheint auf dem Kontoauszug der Mitglieder.'),
    ('sepa.mandate_text_version', '1'::jsonb, 'integer', 'Version des Mandatstexts',
     'Fassung des Textes, mit dem Mitglieder ihr SEPA-Mandat online erteilen. '
     'Wird hochgezählt, wenn sich der Text in private.sepa_mandatstext ändert.'),
    ('fees.annual_run_month', '1'::jsonb, 'integer', 'Monat des Beitragslaufs',
     'Der Lauf wird trotzdem manuell gestartet.'),
    ('fees.annual_run_day', '15'::jsonb, 'integer', 'Tag des Beitragslaufs',
     'Fälligkeitsdatum der Jahresbeitrags-Lastschrift.'),
    ('work_duty.hourly_rate_cents', '1500'::jsonb, 'integer', 'Stundensatz Arbeitsdienst',
     'Womit nicht geleistete Stunden zum Jahresende abgerechnet werden. Platzhalter.'),
    ('privacy.change_log_days', '1095'::jsonb, 'integer',
     'Aufbewahrung des Änderungsprotokolls in Tagen',
     'Ältere Einträge werden beim Aufräumlauf entfernt. 1095 Tage sind drei Jahre.'),
    ('notifications.push_kinds',
     '"booking_displaced,booking_cancelled,booking_removed,booking_added,player_joined,player_left,application_new,booking_moved,event_published,event_promoted,event_cancelled,event_changed,event_reminder,account_deletion_requested,team_invited,team_invitation_answered,team_removed,team_left"'::jsonb,
     'text', 'Benachrichtigungen, die auch als Push gehen',
     'Kommagetrennte Liste. Getrennt von den E-Mail-Arten, weil ein Push sofort '
     'da ist und auch Erfreuliches melden darf, das als Mail nur Lärm wäre.'),
    ('sepa.collection_day', '15'::jsonb, 'integer', 'Einzugstag',
     'Fester Tag im Monat (1 bis 28), an dem gesammelt eingezogen wird. '
     'Angekündigte Forderungen mit Mandat kommen automatisch in diesen Einzug.'),
    ('sepa.return_deadline_days', '56'::jsonb, 'integer', 'Frist für Rückläufer in Tagen',
     'So viele Tage nach dem Einzugstag gilt ein automatisch angelegter, '
     'eingereichter Einzug als abgeschlossen und alle Forderungen ohne '
     'Rückläufer als bezahlt. Rücklastschriften kommen bis zu acht Wochen.'),
    ('sepa.auto_collection', 'false'::jsonb, 'boolean', 'Einzug automatisch',
     'Wenn an: am Tag der Vorabankündigung kündigt die App alle einziehbaren '
     'Forderungen an und legt den Einzug an; nach der Frist für Rückläufer '
     'schließt sie ihn ab.')
  on conflict (key) do nothing;

  select count(*) into v_after from public.settings;
  return v_after - v_before;
end;
$$;

revoke execute on function public.ensure_default_settings() from public, anon, authenticated;

-- Der Einzugstag muss in jedem Monat vorkommen.
-- Nur genau true schaltet ein; ein ungültiger Wert lässt den Lauf nicht abbrechen.
create or replace function private.einzug_automatisch_an()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(
    (select lower(s.value #>> '{}') = 'true' from public.settings s where s.key = 'sepa.auto_collection'),
    false);
$$;

revoke execute on function private.einzug_automatisch_an() from public, anon, authenticated;

/** Ein Sammeleintrag im Verwaltungsprotokoll für einen Lauf der Automatik. */
create or replace function private.einzug_protokoll(p_ereignis text, p_ids uuid[], p_kenn jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into public.change_log (table_name, action, ereignis, diff, kenn, changed_by, changed_by_auth)
  select 'charges', 'event', p_ereignis, '{}'::jsonb,
         p_kenn || jsonb_build_object(
           'aktion', 'update', 'automatisch', true,
           'anzahl', count(*),
           'betrag_cents', coalesce(sum(c.amount_cents), 0)),
         null, null
  from public.charges c
  where c.id = any (p_ids)
  having count(*) > 0;
$$;

revoke execute on function private.einzug_protokoll(text, uuid[], jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Markierung: welcher Einzug kam von selbst
-- ---------------------------------------------------------------------------
alter table public.debit_batches
  add column if not exists automatisch boolean not null default false;

-- ---------------------------------------------------------------------------
-- Der nächste Einzugstag
-- ---------------------------------------------------------------------------

/**
 * Der früheste Einzugstag, der ab p_ab (Default: heute in Berlin) noch mit
 * voller Vorabankündigung erreichbar ist.
 *
 * Für die Oberfläche („Nächster Einzug in 11 Tagen“) und für die Automatik:
 * fällt das Ergebnis minus Frist auf heute, ist heute der Tag der Ankündigung.
 */
-- Der Einzugstag wird auf 1 bis 28 begrenzt, damit er in jedem Monat vorkommt.
create or replace function public.naechster_einzugstag(p_ab date default null)
returns date language sql stable set search_path = '' as $$
  with basis as (
    -- Direkt aus settings (Mitglieder dürfen lesen), nicht über setting_int.
    select coalesce(p_ab, (now() at time zone 'Europe/Berlin')::date)
             + coalesce((select (s.value #>> '{}')::integer from public.settings s
                          where s.key = 'sepa.prenotification_days'), 14) as frueh,
           least(greatest(coalesce((select (s.value #>> '{}')::integer from public.settings s
                                     where s.key = 'sepa.collection_day'), 15), 1), 28) as tag
  )
  select case
           when extract(day from b.frueh)::integer <= b.tag
             then date_trunc('month', b.frueh)::date + (b.tag - 1)
           else (date_trunc('month', b.frueh) + interval '1 month')::date + (b.tag - 1)
         end
  from basis b;
$$;

revoke execute on function public.naechster_einzugstag(date) from public, anon;
grant  execute on function public.naechster_einzugstag(date) to authenticated;

-- ---------------------------------------------------------------------------
-- Automatisch ankündigen und den Einzug anlegen
-- ---------------------------------------------------------------------------

/**
 * Am Tag der Vorabankündigung: alle einziehbaren offenen Forderungen
 * ankündigen und den Einzug für den Einzugstag anlegen.
 *
 * Die Schritte sind dieselben wie in einzug_vorbereiten und announce_charges,
 * nur ohne Rollenprüfung - hier handelt die Datenbank selbst, aufgerufen von
 * pg_cron. Deshalb liegt die Funktion in private und ist für keinen Client
 * ausführbar.
 *
 * Rückgabe: die Id des neuen Einzugs, oder null, wenn heute nichts zu tun
 * ist (aus, nicht der Tag, schon angelegt, nichts einziehbar).
 */
create or replace function private.einzug_automatisch_anlegen(p_heute date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_frist integer := coalesce(public.setting_int('sepa.prenotification_days'), 14);
  v_tag date;
  v_alle uuid[];
  v_faehig uuid[];
  v_kinds public.charge_kind[];
  v_batch uuid;
begin
  if not private.einzug_automatisch_an() then
    return null;
  end if;

  v_tag := public.naechster_einzugstag(p_heute);
  if v_tag - v_frist <> p_heute then
    return null;
  end if;
  if exists (select 1 from public.debit_batches b
              where b.collection_date = v_tag and b.automatisch) then
    return null;
  end if;

  perform set_config('tcm.protokoll_sammel',
    (jsonb_build_object('ereignis', 'einzug_automatisch', 'einzug', v_tag))::text, true);

  -- Offen, Rückläufer oder angekündigt ohne Posten. Eine Forderung
  -- mit späterer Fälligkeit wartet auf ihren Einzug. Von Hand angekündigt
  -- für einen eigenen Termin, der noch kommt, gehört sie dem Kassenwart.
  v_alle := array(
    select c.id from public.charges c
     where private.einziehbar(c)
       and (   (c.status in ('open', 'returned') and (c.due_date is null or c.due_date <= v_tag))
            or (c.status = 'notified' and (c.due_date is null or c.due_date < p_heute or c.due_date = v_tag))));
  if cardinality(v_alle) = 0 then
    return null;
  end if;

  select coalesce(array_agg(x.id), '{}') into v_faehig
  from private.einzug_pruefung(v_alle, v_tag) p
  cross join lateral unnest(p.charge_ids) as x(id)
  where p.einzugsfaehig;
  if cardinality(v_faehig) = 0 then
    return null;
  end if;

  -- Eine alte Ankündigung ohne Posten gilt nicht für diesen Tag; eine für
  -- genau diesen Tag bleibt, wie sie ist, und geht kein zweites Mal raus.
  -- Ein Rückläufer wird wie im Einzug von Hand neu angekündigt.
  update public.charges c
     set status = 'open', notified_at = null, due_date = null
   where c.id = any (v_faehig)
     and (c.status = 'returned' or (c.status = 'notified' and c.due_date is distinct from v_tag));

  -- Ankündigen wie announce_charges: eine Nachricht je Zahler.
  with aktualisiert as (
    update public.charges c
       set status = 'notified', notified_at = now(), due_date = v_tag
     where c.id = any (v_faehig) and c.status = 'open'
    returning c.payer_id, c.member_id, c.amount_cents, c.description
  ), beschriftet as (
    select a.payer_id, a.amount_cents, a.description ||
           case when a.member_id <> a.payer_id
                then ' für ' || private.member_label(a.member_id)
                else '' end as text
    from aktualisiert a
  )
  insert into public.notifications (member_id, kind, title, body)
  select
    b.payer_id,
    'charge_announced',
    'Lastschrift am ' || to_char(v_tag, 'DD.MM.YYYY'),
    'Am ' || to_char(v_tag, 'DD.MM.YYYY') || ' ziehen wir ' ||
    private.cent_text(sum(b.amount_cents)::integer) || ' Euro von deinem Konto ein: ' ||
    string_agg(b.text, '; ' order by b.text) ||
    '. Bitte sorge für Deckung.'
  from beschriftet b
  group by b.payer_id;

  select array_agg(distinct c.kind order by c.kind) into v_kinds
  from public.charges c where c.id = any (v_faehig);

  insert into public.debit_batches (title, collection_date, kinds, created_by, automatisch)
  values ('Einzug ' || to_char(v_tag, 'DD.MM.YYYY'), v_tag, v_kinds, null, true)
  returning id into v_batch;

  insert into public.debit_items
    (batch_id, charge_id, mandate_id, amount_cents, end_to_end_id,
     mandate_reference, mandate_signed_on, sequence_type)
  select v_batch, c.id, sm.id, c.amount_cents,
         'TCM-' || substr(replace(v_batch::text, '-', ''), 1, 8) || '-' ||
           substr(replace(c.payer_id::text, '-', ''), 1, 12),
         sm.reference, sm.signed_on, 'RCUR'::public.mandate_sequence
  from public.charges c
  join lateral (
    select s.* from public.sepa_mandates s
    where s.member_id = c.payer_id and s.status = 'active'
    order by s.signed_on desc
    limit 1
  ) sm on true
  where c.id = any (v_faehig);

  update public.debit_batches b
     set total_cents = (select coalesce(sum(i.amount_cents), 0)::integer
                        from public.debit_items i where i.batch_id = v_batch),
         item_count  = (select count(distinct i.end_to_end_id)::integer
                        from public.debit_items i where i.batch_id = v_batch)
   where b.id = v_batch;

  perform private.einzug_protokoll('ankuendigung', v_faehig,
    jsonb_build_object('faellig', v_tag, 'batch_id', v_batch));

  return v_batch;
end; $$;

revoke execute on function private.einzug_automatisch_anlegen(date) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Automatisch abschließen
-- ---------------------------------------------------------------------------

/**
 * Eingereichte Einzüge, deren Frist für Rückläufer vorbei ist, abschließen:
 * dieselben Schritte wie complete_debit_batch. Was bis dahin als Rückläufer
 * eingetragen ist, bleibt zurückgebucht; alles andere gilt als bezahlt.
 *
 * Rückgabe: wie viele Einzüge abgeschlossen wurden.
 */
create or replace function private.einzuege_automatisch_abschliessen(p_heute date)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_frist integer := greatest(coalesce(public.setting_int('sepa.return_deadline_days'), 56), 1);
  v_batch uuid;
  v_anzahl integer := 0;
begin
  if not private.einzug_automatisch_an() then
    return 0;
  end if;

  for v_batch in
    select b.id from public.debit_batches b
     where b.status = 'submitted' and b.automatisch and b.collection_date + v_frist < p_heute
     order by b.collection_date
  loop
    perform set_config('tcm.protokoll_sammel',
      (jsonb_build_object('ereignis', 'einzug_abgeschlossen', 'batch_id', v_batch))::text, true);

    update public.debit_items
       set result = 'settled'
     where batch_id = v_batch and result = 'pending';

    update public.charges c
       set status = 'settled'
     where c.id in (select i.charge_id from public.debit_items i
                     where i.batch_id = v_batch and i.result = 'settled');

    update public.debit_batches set status = 'completed' where id = v_batch;

    perform private.einzug_protokoll('einzug_abgeschlossen',
      array(select i.charge_id from public.debit_items i
             where i.batch_id = v_batch and i.result = 'settled'),
      jsonb_build_object('batch_id', v_batch));
    v_anzahl := v_anzahl + 1;
  end loop;

  return v_anzahl;
end; $$;

revoke execute on function private.einzuege_automatisch_abschliessen(date) from public, anon, authenticated;

/**
 * Der tägliche Lauf: erst abschließen, dann den neuen Einzug anlegen. Jeder
 * Schritt für sich: scheitert einer, bleibt der andere bestehen, und der
 * Fehler steht als Warnung in cron.job_run_details.
 */
create or replace function private.einzug_taeglich()
returns void language plpgsql security definer set search_path = '' as $$
declare v_heute date := (now() at time zone 'Europe/Berlin')::date;
begin
  begin
    perform private.einzuege_automatisch_abschliessen(v_heute);
  exception when others then
    raise warning 'Einzug abschließen gescheitert: %', sqlerrm;
  end;
  begin
    perform private.einzug_automatisch_anlegen(v_heute);
  exception when others then
    raise warning 'Einzug anlegen gescheitert: %', sqlerrm;
  end;
end; $$;

revoke execute on function private.einzug_taeglich() from public, anon, authenticated;

-- Täglich am frühen Morgen (UTC; in Berlin 6 oder 7 Uhr). cron.schedule mit
-- einem vorhandenen Namen ersetzt den Job, die Migration ist wiederholbar.
select cron.schedule('einzug-taeglich', '15 5 * * *', 'select private.einzug_taeglich()');
