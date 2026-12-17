-- ===========================================================================
-- Mandat im Konto hinzufügen und wechseln (TCM-123)
--
-- Mitglieder erteilen und wechseln ihr SEPA-Mandat künftig im Konto, nicht
-- mehr nur im Onboarding. mandat_erteilen kann das schon: Das alte Mandat wird
-- widerrufen, geplante Lastschriften im Entwurf wechseln auf das neue.
--
-- Entscheidung Lucas, 17.12.2026: Ist mit dem alten Mandat schon eine
-- Bankdatei erzeugt, läuft dieser Einzug noch über das alte Mandat, und das
-- Mitglied sieht das vorher. Bisher ließ sich die Datei dann nicht mehr
-- einreichen („Das Mandat von … ist nicht mehr gültig“), und die Verwaltung
-- sollte sie verwerfen.
--
-- Geändert:
--   einzug_eingereicht   nimmt auch Lastschriften über ein ersetztes Mandat
--                        (neu private.mandat_ersetzt_gueltig). Ein gesperrtes,
--                        erloschenes oder ohne Nachfolger widerrufenes Mandat
--                        hält die Datei weiter auf.
--   mandat_ersetzt       die Nachricht an die Verwaltung (bankdatei_pruefen)
--                        sagt, dass die Datei noch gilt
--   mein_mandat          neues Feld laufende_lastschriften: was schon in einer
--                        Bankdatei steckt oder bei der Bank liegt, mit dem
--                        Ende der IBAN, von der abgebucht wird
--
-- Unverändert: Eine neue Bankdatei entsteht nie über ein ersetztes Mandat
-- (einzug_datei_daten); ein gesperrtes Mandat ersetzt nur die Verwaltung; ein
-- Mandat erteilen nur Erwachsene.
--
-- Abwärtskompatibel: gleiche Signaturen, in mein_mandat kommt nur ein Feld
-- dazu. create or replace behält die Grants.
-- ===========================================================================

/**
 * Darf eine schon erzeugte Bankdatei dieses Mandat noch tragen? Ja, wenn die
 * Person es selbst oder die Verwaltung für sie durch ein neues ersetzt hat,
 * das heute gilt. War es gesperrt, nie: Die Sperre bleibt an der Zeile stehen
 * (gesperrt_am), auch wenn das Mandat danach ersetzt wird.
 */
create function private.mandat_ersetzt_gueltig(p_mandat uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.mandate m
    where m.id = p_mandat and m.stand = 'widerrufen' and m.gesperrt_am is null
      and private.gueltiges_mandat(m.person_id, private.heute()) is not null);
$$;

revoke execute on function private.mandat_ersetzt_gueltig(uuid) from public, anon, authenticated;

/**
 * Ein neues Mandat ersetzt das alte. Geplante Lastschriften im Entwurf
 * wechseln auf das neue Mandat; eingereichte behalten das alte. Steckt eine
 * geplante schon in einer Bankdatei, läuft sie noch über das alte Mandat
 * (einzug_eingereicht lässt das zu), und die Verwaltung erfährt es. War das
 * alte Mandat gesperrt, muss die Datei verworfen werden.
 */
create or replace function private.mandat_ersetzt(p_alt uuid, p_neu uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m        public.mandate;
  v_gesperrt boolean := (select gesperrt_am is not null from public.mandate where id = p_alt);
  v_l        record;
begin
  select * into v_m from public.mandate where id = p_neu;

  for v_l in
    select l.id, l.zahler_id, e.stand as einzugsstand
    from public.lastschriften l join public.einzuege e on e.id = l.einzug_id
    where l.mandat_id = p_alt and l.stand = 'geplant'
  loop
    if v_l.einzugsstand = 'entwurf' then
      update public.lastschriften set mandat_id = v_m.id, mandatsreferenz = v_m.referenz,
                                      mandat_erteilt_am = v_m.erteilt_am, bankverbindung_id = v_m.bankverbindung_id
       where id = v_l.id;
    elsif v_gesperrt then
      perform private.verwaltung_benachrichtigen(v_l.zahler_id, 'bankdatei_pruefen', 'Bankdatei prüfen',
        format('%s hat ein neues SEPA-Mandat. Die erzeugte Bankdatei trägt noch das alte, das gesperrt war. Bitte die Datei verwerfen und die Lastschrift herausnehmen; die Forderungen gehen in den nächsten Einzug.',
               private.person_name(v_l.zahler_id)));
    else
      perform private.verwaltung_benachrichtigen(v_l.zahler_id, 'bankdatei_pruefen', 'Bankdatei mit bisherigem Mandat',
        format('%s hat ein neues SEPA-Mandat erteilt. Die schon erzeugte Bankdatei läuft noch über das bisherige Mandat und kann so eingereicht werden. Ab dem nächsten Einzug gilt das neue.',
               private.person_name(v_l.zahler_id)));
    end if;
  end loop;
end;
$$;

/** Bei der Bank eingereicht: alle geplanten Lastschriften eingereicht. Seit TCM-123 auch über ein ersetztes Mandat. */
create or replace function public.einzug_eingereicht(p_einzug uuid, p_am date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_am   date := coalesce(p_am, private.heute());
  v_l    uuid;
  v_name text;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['datei_erzeugt']::public.einzugsstand[]);
  if v_am > private.heute() then
    raise exception 'Der Tag des Einreichens darf nicht in der Zukunft liegen.' using errcode = 'invalid_parameter_value';
  end if;
  -- Seit dem Erzeugen der Datei kann ein Mandat gesperrt oder erloschen sein.
  -- Wurde es nur durch ein neues ersetzt, gilt die Datei noch (TCM-123).
  select private.person_name(l.zahler_id) into v_name
  from public.lastschriften l join public.mandate m on m.id = l.mandat_id
  where l.einzug_id = p_einzug and l.stand = 'geplant' and m.stand <> 'aktiv'
    and not private.mandat_ersetzt_gueltig(m.id)
  order by private.person_name(l.zahler_id) limit 1;
  if v_name is not null then
    raise exception 'Das Mandat von % ist nicht mehr gültig. Bitte die Lastschrift verwerfen.', v_name
      using errcode = 'check_violation';
  end if;

  update public.einzuege set stand = 'eingereicht', eingereicht_am = v_am where id = p_einzug;
  perform set_config('tcm.protokoll_sammel',
    jsonb_build_object('ereignis', 'einzug_eingereicht', 'einzug_id', p_einzug)::text, true);
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'geplant' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'eingereicht');
  end loop;
  perform set_config('tcm.protokoll_sammel', '', true);
end;
$$;

/**
 * Das Mandat der handelnden Person (das aktive oder gesperrte, sonst das
 * jüngste), ob sie eines braucht, und für wen sie zahlt. Ohne Sperrgrund.
 * Seit TCM-123 dazu laufende_lastschriften: was ein Wechsel des Mandats nicht
 * mehr ändert, weil die Bankdatei schon erzeugt oder eingereicht ist.
 */
create or replace function public.mein_mandat()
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

  return jsonb_build_object(
    'mandat', (
      select jsonb_build_object(
               'id', m.id, 'referenz', m.referenz, 'erteilt_am', m.erteilt_am, 'stand', m.stand,
               'beendet_am', m.beendet_am, 'inhaber', b.inhaber, 'bank', b.bank_name, 'iban_ende', b.iban_ende)
      from public.mandate m
      join public.bankverbindungen b on b.id = m.bankverbindung_id
      where m.person_id = v_ich
      order by m.stand in ('aktiv', 'gesperrt') desc, m.angelegt_am desc
      limit 1),
    'braucht_mandat', private.braucht_mandat(v_ich),
    'zahlt_fuer', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'vorname', p.vorname, 'nachname', p.nachname)
                       order by lower(p.nachname), lower(p.vorname))
      from public.personen p
      where p.geloescht_am is null
        and exists (select 1 from public.mitgliedschaften m
                     where m.person_id = p.id and m.zahler_id = v_ich
                       and (m.ende is null or m.ende >= private.heute()))), '[]'::jsonb),
    'laufende_lastschriften', coalesce((
      select jsonb_agg(jsonb_build_object(
               'einzugstag', e.einzugstag, 'betrag_cent', l.betrag_cent,
               'mandat_id', l.mandat_id, 'iban_ende', b.iban_ende)
             order by e.einzugstag, l.angelegt_am)
      from public.lastschriften l
      join public.einzuege e on e.id = l.einzug_id
      join public.bankverbindungen b on b.id = l.bankverbindung_id
      where l.zahler_id = v_ich
        and (l.stand = 'eingereicht' or (l.stand = 'geplant' and e.stand = 'datei_erzeugt'))), '[]'::jsonb));
end;
$$;
