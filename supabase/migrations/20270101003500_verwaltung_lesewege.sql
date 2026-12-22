-- ===========================================================================
-- Verwaltung: Lesewege und sichere Schreibwege für Rechtstexte, Schlüssel,
-- Paar-Beitrag und zurückgenommene Zahlungen (TCM-134)
--
-- Was: rechtstexte_uebersicht (neu) listet alle Fassungen mit der Zahl der
-- Zustimmungen. person_akte nennt je Mitgliedschaft den Partner der
-- Beitragsgemeinschaft und den Stand des Schlüsselpfands, dazu den Betrag
-- des Pfands. forderung_akte sagt, ob und welche Zahlung sich zurücknehmen
-- lässt.
--
-- Warum: rechtstext_anlegen, rechtstext_aendern, schluessel_setzen,
-- pfand_erledigen, beitragsgemeinschaft_bilden, beitragsgemeinschaft_aufloesen
-- und zahlung_zuruecknehmen bekommen eine Oberfläche in Web, iOS und
-- Android. Was dort möglich ist, sagt die Datenbank, nicht der Client; die
-- Apps lesen außerdem nur über RPCs.
--
-- Mit der Oberfläche werden Abläufe bedienbar, die bisher niemand auslösen
-- konnte. Dafür drei Berichtigungen:
--   1. Das Pfand wird nur zurückgezahlt, wenn es bezahlt und noch nicht
--      ausgezahlt ist. Bisher zählten auch ein erlassenes Pfand und eines aus
--      einer früheren, schon abgehakten Rückgabe; ein Hinweis blieb stehen,
--      wenn die Zahlung danach zurückgenommen wurde.
--      Kommt der Schlüssel zurück, während das Pfand eingezogen wird, steht
--      der Hinweis, sobald es bezahlt ist; ein zweites Pfand entsteht nicht.
--   2. zahlung_zuruecknehmen und pfand_erledigen lehnen auf Wunsch ab, wenn
--      der Bildschirm einen veralteten Stand zeigt.
--   3. rechtstexte_zustimmen speichert auf Wunsch nur die gelesene Fassung.
--      Damit das trägt, bekommt auch ein berichtigter Text eine neue Nummer.
--
-- Abwärtskompatibel: neue Funktion, neue Spalte, zusätzliche Felder in den
-- Antworten und vier Parameter mit Vorgabe. Ältere Apps und das alte Web
-- rufen auf wie bisher.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

/**
 * Alle Fassungen aller Rechtstexte, je Code die neueste zuerst, mit der Zahl
 * der Zustimmungen. aenderbar: rechtstext_aendern geht noch, weil die
 * Fassung gilt und niemand ihr zugestimmt hat. Nur volle Rechte.
 */
create function public.rechtstexte_uebersicht()
returns table (
  id uuid, code text, fassung integer, titel text, text_md text,
  gilt_fuer public.rechtstext_kreis, gueltig_ab date, aktiv boolean,
  angelegt_am timestamptz, zustimmungen integer, aenderbar boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return query
    select r.id, r.code, r.fassung, r.titel, r.text_md, r.gilt_fuer, r.gueltig_ab, r.aktiv,
           r.angelegt_am, z.anzahl, r.aktiv and z.anzahl = 0
    from public.rechtstexte r
    cross join lateral (
      select count(*)::integer as anzahl from public.zustimmungen x
       where x.code = r.code and x.fassung = r.fassung) z
    order by r.code, r.fassung desc;
end;
$$;

revoke execute on function public.rechtstexte_uebersicht() from public, anon, authenticated;
grant execute on function public.rechtstexte_uebersicht() to authenticated;

-- ---------------------------------------------------------------------------
-- Rechtstexte: nur der gelesenen Fassung zustimmen
-- ---------------------------------------------------------------------------

-- Ein zusätzlicher Parameter ergäbe eine zweite Funktion neben der alten, und
-- Aufrufe ohne ihn wären mehrdeutig. Deshalb ersetzen.
drop function public.rechtstexte_zustimmen(text[]);

/**
 * Stimmt für die handelnde Person den aktiven Fassungen der genannten Texte
 * zu (bisher onboarding_accept_documents). Eine vorhandene Zustimmung bleibt
 * stehen. Nur bei Texten für Mitglieder tritt die neue an ihre Stelle, wenn
 * die frühere aus einer beendeten Mitgliedschaft stammt; die frühere steht
 * im Protokoll (Sammel 2, S1; Schluss, Z-a: Texte für alle zählen auch nach
 * einer Wiederaufnahme weiter, ihr Zeitpunkt bleibt). Meldung mit deutschen
 * Anführungszeichen (S12).
 *
 * p_fassungen (TCM-134): je Code die Fassung, die die Person vor sich hatte.
 * Gilt inzwischen eine andere, wird nichts gespeichert. Ohne sie zählt die
 * gerade aktive Fassung (ältere Apps).
 */
create function public.rechtstexte_zustimmen(p_codes text[], p_fassungen integer[] default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person    uuid := private.handelnde_person();
  v_code      text;
  v_fassung   integer;
  v_gilt_fuer text;
  v_titel     text;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if coalesce(cardinality(p_codes), 0) = 0 then
    raise exception 'Es wurde kein Text ausgewählt.' using errcode = 'invalid_parameter_value';
  end if;
  if p_fassungen is not null and cardinality(p_fassungen) <> cardinality(p_codes) then
    raise exception 'Zu jedem Text gehört eine Fassung.' using errcode = 'invalid_parameter_value';
  end if;

  for i in 1 .. cardinality(p_codes) loop
    v_code := p_codes[i];
    v_fassung := null;
    select r.fassung, r.gilt_fuer::text, r.titel into v_fassung, v_gilt_fuer, v_titel
    from public.rechtstexte r
    where r.code = v_code and r.aktiv
    for share;

    -- Wer hier auf eine gerade entstehende Fassung gewartet hat, findet die
    -- alte nicht mehr aktiv und die neue noch nicht; ein zweiter Blick schon.
    if v_fassung is null then
      select r.titel into v_titel from public.rechtstexte r where r.code = v_code and r.aktiv;
      if found then
        raise exception 'Für „%“ gilt inzwischen eine neue Fassung. Bitte lies sie und stimme dann zu.', v_titel
          using errcode = 'check_violation';
      end if;
      raise exception 'Den Text „%“ gibt es nicht.', v_code using errcode = 'invalid_parameter_value';
    end if;
    if p_fassungen is not null and p_fassungen[i] is distinct from v_fassung then
      raise exception 'Für „%“ gilt inzwischen eine neue Fassung. Bitte lies sie und stimme dann zu.', v_titel
        using errcode = 'check_violation';
    end if;

    insert into public.zustimmungen (person_id, code, fassung, erteilt_von)
    values (v_person, v_code, v_fassung, v_person)
    on conflict (person_id, code, fassung) do update
      set erteilt_am = now(), erteilt_von = excluded.erteilt_von
      -- Sammel 2, S1, mit Z-a: nur eine Zustimmung zu einem Text für
      -- Mitglieder aus einer früheren Mitgliedschaft wird erneuert.
      where v_gilt_fuer = 'mitglieder'
        and (public.zustimmungen.erteilt_am at time zone 'Europe/Berlin')::date
            <= private.zustimmung_gilt_ab(v_person);
  end loop;
end;
$$;

revoke execute on function public.rechtstexte_zustimmen(text[], integer[]) from public, anon, authenticated;
grant execute on function public.rechtstexte_zustimmen(text[], integer[]) to authenticated;

-- Ersetzen, damit der Aufruf mit und ohne p_fassung eindeutig bleibt.
drop function public.rechtstext_aendern(uuid, text, text);

/**
 * Berichtigt Titel und Text der geltenden Fassung, solange niemand ihr
 * zugestimmt hat. Der berichtigte Text bekommt die nächste Nummer (TCM-134):
 * Wer die alte noch vor sich hat, stimmt sonst einem Text zu, den er nicht
 * gelesen hat. Ohne Änderung bleibt alles, wie es ist.
 *
 * p_fassung: die Nummer, die beim Öffnen galt. Hat inzwischen jemand anderes
 * den Text berichtigt, wird dessen Änderung nicht überschrieben.
 */
create function public.rechtstext_aendern(p_id uuid, p_titel text, p_text_md text, p_fassung integer default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_titel text := nullif(btrim(coalesce(p_titel, '')), '');
  v_text  text := nullif(btrim(coalesce(p_text_md, '')), '');
  v_r     public.rechtstexte;
begin
  perform private.pruefe_volle_rechte();

  if v_titel is null or v_text is null then
    raise exception 'Titel und Text sind Pflicht.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_r from public.rechtstexte where id = p_id;
  if not found then
    raise exception 'Diesen Text gibt es nicht.' using errcode = 'no_data_found';
  end if;
  -- Wie rechtstext_anlegen: Neue Nummern desselben Codes reihen sich hier.
  perform pg_advisory_xact_lock(hashtext('rechtstext:' || v_r.code));
  select * into v_r from public.rechtstexte where id = p_id for update;

  if not v_r.aktiv then
    raise exception 'Diese Fassung gilt nicht mehr. Bearbeiten lässt sich nur die geltende.' using errcode = 'check_violation';
  end if;
  if p_fassung is not null and p_fassung <> v_r.fassung then
    raise exception 'Diesen Text hat inzwischen jemand anderes geändert. Bitte öffne ihn neu und trage deine Änderung dort ein.'
      using errcode = 'check_violation';
  end if;
  if v_r.titel = v_titel and v_r.text_md = p_text_md then
    return;
  end if;

  begin
    update public.rechtstexte r
       set titel = v_titel, text_md = p_text_md, gueltig_ab = private.heute(),
           fassung = (select max(x.fassung) + 1 from public.rechtstexte x where x.code = v_r.code)
     where r.id = p_id;
  exception when check_violation then
    if sqlerrm like 'Dieser Fassung%' then
      raise;
    end if;
    raise exception 'Titel oder Text sind zu lang.' using errcode = 'invalid_parameter_value';
  end;
end;
$$;

revoke execute on function public.rechtstext_aendern(uuid, text, text, integer) from public, anon, authenticated;
grant execute on function public.rechtstext_aendern(uuid, text, text, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- Beitragsstaffel: gleichzeitiges Speichern
-- ---------------------------------------------------------------------------

/**
 * Ersetzt die Staffel einer Beitragsart. p_staffel:
 * [{"monat_von": 7, "monat_bis": 9, "anteil_prozent": 50}, …]; leer oder
 * null löscht sie. Wirkt nur auf Forderungen, die danach entstehen.
 * Zwei Aufrufe zugleich warten aufeinander (TCM-134): Sonst löschen beide
 * die alte Staffel, und übrig bleibt eine Mischung aus beiden Listen.
 */
create or replace function public.beitragsstaffel_setzen(p_beitragsart_id uuid, p_staffel jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_zeile jsonb;
  v_feld  text;
  v_von   integer;
  v_bis   integer;
  v_anteil integer;
begin
  perform private.pruefe_volle_rechte();

  perform 1 from public.beitragsarten where id = p_beitragsart_id for no key update;
  if not found then
    raise exception 'Diese Beitragsart gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if p_staffel is not null and jsonb_typeof(p_staffel) not in ('array', 'null') then
    raise exception 'Die Staffel muss eine Liste sein.' using errcode = 'invalid_parameter_value';
  end if;

  delete from public.beitragsstaffeln where beitragsart_id = p_beitragsart_id;

  for v_zeile in select x from jsonb_array_elements(coalesce(nullif(p_staffel, 'null'::jsonb), '[]'::jsonb)) x loop
    if jsonb_typeof(v_zeile) <> 'object' then
      raise exception 'Jede Zeile der Staffel braucht monat_von, monat_bis und anteil_prozent.'
        using errcode = 'invalid_parameter_value';
    end if;
    for v_feld in select jsonb_object_keys(v_zeile) loop
      if v_feld not in ('monat_von', 'monat_bis', 'anteil_prozent') then
        raise exception 'Unbekanntes Feld: %.', v_feld using errcode = 'invalid_parameter_value';
      end if;
    end loop;
    v_von := private.json_ganzzahl(v_zeile -> 'monat_von', 'monat_von');
    v_bis := private.json_ganzzahl(v_zeile -> 'monat_bis', 'monat_bis');
    v_anteil := private.json_ganzzahl(v_zeile -> 'anteil_prozent', 'anteil_prozent');
    if v_von is null or v_bis is null or v_anteil is null then
      raise exception 'Jede Zeile der Staffel braucht monat_von, monat_bis und anteil_prozent.'
        using errcode = 'invalid_parameter_value';
    end if;
    if v_von not between 1 and 12 or v_bis not between 1 and 12 or v_von > v_bis then
      raise exception 'Die Monate liegen zwischen 1 und 12, von nicht nach bis.' using errcode = 'invalid_parameter_value';
    end if;
    if v_anteil not between 0 and 100 then
      raise exception 'Der Anteil liegt zwischen 0 und 100 Prozent.' using errcode = 'invalid_parameter_value';
    end if;

    begin
      insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent)
      values (p_beitragsart_id, v_von, v_bis, v_anteil);
    exception when exclusion_violation then
      raise exception 'Die Zeilen der Staffel überschneiden sich.' using errcode = 'invalid_parameter_value';
    end;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Schlüsselpfand: abgeschlossen ist abgeschlossen
-- ---------------------------------------------------------------------------

alter table public.forderungen add column pfand_abgeschlossen_am timestamptz;
comment on column public.forderungen.pfand_abgeschlossen_am is
  'Nur Schlüsselpfand: zurückgezahlt (pfand_erledigen) oder erlassen und der nächste Schlüssel ausgegeben (schluessel_setzen). Zählt danach nicht mehr als Pfand der Mitgliedschaft.';

-- Bisherige Pfänder. Abgeschlossen ist, was am Stichtag bezahlt oder erlassen
-- war: als der Hinweis abgehakt wurde oder der nächste Schlüssel ein neues
-- Pfand bekam (eine spätere Forderung oder pfand_vor_app). Was danach kam,
-- ändert daran nichts: Eine spätere Zahlung ist noch nicht ausgezahlt, eine
-- spätere Rücklastschrift schuldet das Mitglied dem Verein.
update public.forderungen f set pfand_abgeschlossen_am = s.stichtag
  from (select x.id,
               coalesce((select min(n.angelegt_am) from public.forderungen n
                          where n.mitgliedschaft_id = x.mitgliedschaft_id and n.art = 'schluesselpfand'
                            and n.angelegt_am > x.angelegt_am),
                        m.pfand_erledigt_am,
                        case when m.pfand_vor_app then now() end) as stichtag
          from public.forderungen x join public.mitgliedschaften m on m.id = x.mitgliedschaft_id
         where x.art = 'schluesselpfand' and x.storniert_am is null) s
 where s.id = f.id
   and (select sum(z.betrag_cent) from public.zahlungen z
         where z.forderung_id = f.id and z.angelegt_am <= s.stichtag) = f.betrag_cent;

/**
 * Die Pfandforderung, die für eine Mitgliedschaft gerade zählt: die letzte,
 * die weder storniert noch abgeschlossen ist. Sonst null.
 */
create function private.pfand_forderung(p_mitgliedschaft uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select f.id from public.forderungen f
   where f.mitgliedschaft_id = p_mitgliedschaft and f.art = 'schluesselpfand'
     and f.storniert_am is null and f.pfand_abgeschlossen_am is null
   order by f.angelegt_am desc
   limit 1;
$$;

revoke execute on function private.pfand_forderung(uuid) from public, anon, authenticated;

/**
 * Dieselbe Forderung, gesperrt: Eine Zahlung, Rücknahme oder Stornierung zur
 * selben Zeit wartet oder ist schon zu sehen. Vorher die Mitgliedschaft
 * sperren.
 */
create function private.pfand_forderung_sperren(p_mitgliedschaft uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f        uuid := private.pfand_forderung(p_mitgliedschaft);
  v_gesperrt uuid;
begin
  -- Wurde sie beim Warten storniert, zählt eine andere oder keine.
  while v_f is distinct from v_gesperrt loop
    perform 1 from public.forderungen where id = v_f for update;
    v_gesperrt := v_f;
    v_f := private.pfand_forderung(p_mitgliedschaft);
  end loop;
  return v_f;
end;
$$;

revoke execute on function private.pfand_forderung_sperren(uuid) from public, anon, authenticated;

/**
 * Storniert von diesen Forderungen jedes Schlüsselpfand, das wieder offen
 * ist, obwohl es niemand mehr schuldet: Der Schlüssel ist zurück, die
 * Mitgliedschaft ist beendet (wie private.pfand_zurueck beim Austritt), oder
 * es gibt schon das Pfand der nächsten Ausgabe. Ein ausgezahltes Pfand
 * bleibt: Gibt die Bank dessen Lastschrift zurück, steht das Geld dem Verein
 * zu.
 */
create function private.pfand_ueberholt_stornieren(p_forderungen uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f     uuid;
  v_grund text;
begin
  -- Erst sperren, dann lesen: Eine Rückgabe des Schlüssels zur selben Zeit
  -- wartet oder ist schon zu sehen (pfand_zurueck).
  for v_f in select f.id from public.forderungen f
              where f.id = any (p_forderungen) and f.art = 'schluesselpfand'
                and f.storniert_am is null and f.pfand_abgeschlossen_am is null
              order by f.id for update
  loop
    select case when not m.schluessel or private.pfand_forderung(m.id) <> f.id then 'Schlüssel zurückgegeben'
                when m.austritt_vollzogen_am is not null then 'Austritt' end
      into v_grund
      from public.forderungen f join public.mitgliedschaften m on m.id = f.mitgliedschaft_id where f.id = v_f;
    if v_grund is not null
       and (private.forderung_stand(v_f) in ('offen', 'ruecklaeufer')
            or (private.forderung_stand(v_f) = 'angekuendigt' and private.forderung_einzugsstand(v_f) = 'entwurf')) then
      perform private.forderung_stornieren(v_f, v_grund);
    end if;
  end loop;
end;
$$;

revoke execute on function private.pfand_ueberholt_stornieren(uuid[]) from public, anon, authenticated;

-- Was die Bank nicht einzieht oder der Verein abbricht, wird wieder offen.

/**
 * Wendet eine Folge auf Forderungen an (7.3): bezahlt mit dem Weg, storniert
 * mit dem Grund "Rücklastschrift", erneut und melden ohne Buchung. Ein Pfand,
 * das niemand mehr schuldet, wird statt erneut eingezogen storniert (TCM-134).
 */
create or replace function private.rueckgabe_folge_anwenden(p_rueckgabe uuid, p_forderungen uuid[],
                                                 p_folge public.rueckgabefolge, p_weg public.zahlungsweg, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f uuid;
begin
  foreach v_f in array coalesce(p_forderungen, '{}'::uuid[]) loop
    if p_folge = 'bezahlt' then
      perform private.zahlung_buchen(v_f, (select betrag_cent from public.forderungen where id = v_f),
                                     p_weg, 'hand', private.heute(), 'Nach Rücklastschrift', null, p_rueckgabe);
    elsif p_folge = 'storniert' then
      perform private.forderung_stornieren(v_f,
        'Rücklastschrift');
    elsif p_folge = 'erneut' then
      perform private.pfand_ueberholt_stornieren(array[v_f]);
    end if;
  end loop;
end;
$$;

/** Datei erzeugt, aber falsch: zurück in den Entwurf. Die Datei bleibt im Bucket. */
create or replace function public.einzug_datei_verwerfen(p_einzug uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['datei_erzeugt']::public.einzugsstand[]);
  update public.einzuege set stand = 'entwurf', datei_pfad = null, glaeubiger_id = null, pain_version = null
   where id = p_einzug;
  perform private.pfand_ueberholt_stornieren(array(
    select x.forderung_id from public.lastschrift_posten x
    join public.lastschriften l on l.id = x.lastschrift_id where l.einzug_id = p_einzug));
end;
$$;

/** Abbrechen vor dem Einreichen: alle Lastschriften verworfen, jede Person erfährt es. */
create or replace function public.einzug_abbrechen(p_einzug uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
  v_l     uuid;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['entwurf', 'datei_erzeugt']::public.einzugsstand[]);
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now(), abbruch_grund = v_grund
   where id = p_einzug;
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'geplant' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'verworfen');
    perform private.lastschrift_entfaellt(v_l);
  end loop;
  perform private.pfand_ueberholt_stornieren(array(
    select x.forderung_id from public.lastschrift_posten x
    join public.lastschriften l on l.id = x.lastschrift_id where l.einzug_id = p_einzug));
end;
$$;

/** "Bank hat die Datei abgelehnt": nur solange nichts eingezogen oder zurückgegeben ist. Keine Nachricht. */
create or replace function public.einzug_abgelehnt(p_einzug uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
  v_l     uuid;
begin
  perform private.pruefe_volle_rechte();
  perform private.einzug_im_stand(p_einzug, array['eingereicht']::public.einzugsstand[]);
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from public.lastschriften where einzug_id = p_einzug and stand in ('eingezogen', 'zurueckgegeben')) then
    raise exception 'Das geht nicht mehr: Eine Lastschrift ist schon eingezogen oder zurückgegeben.'
      using errcode = 'check_violation';
  end if;

  update public.einzuege set stand = 'abgebrochen', abgebrochen_am = now(), abbruch_grund = v_grund
   where id = p_einzug;
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'eingereicht' order by kennung loop
    perform private.lastschrift_schalten(v_l, 'verworfen');
  end loop;
  perform private.pfand_ueberholt_stornieren(array(
    select x.forderung_id from public.lastschrift_posten x
    join public.lastschriften l on l.id = x.lastschrift_id where l.einzug_id = p_einzug));
end;
$$;

-- Offenes Pfand zu Schlüsseln, die längst zurück sind, und nach dem Austritt.
select private.pfand_ueberholt_stornieren(array(select f.id from public.forderungen f where f.art = 'schluesselpfand'));

-- Abgehakt, aber das Pfand ist noch da: Es kam erst nach dem Abhaken an oder
-- liegt noch bei der Bank. Der Hinweis lebt auf und steht da, sobald es
-- bezahlt ist.
update public.mitgliedschaften m set pfand_erledigt_am = null
 where m.pfand_erledigt_am is not null and m.pfand_rueckgabe_am is not null and not m.schluessel
   and private.forderung_stand(private.pfand_forderung(m.id)) <> 'erlassen';

/**
 * Was ein offener Hinweis zum Pfand gerade verlangt, sonst null.
 *
 *   zurueckzahlen   die Pfandforderung ist bezahlt und nicht ausgezahlt oder
 *                   das Pfand ist vor der App bezahlt
 *   zurueckfordern  nichts zurückzuzahlen, der Schlüssel ist noch draußen
 *   null            kein Hinweis, oder der Schlüssel ist zurück und nichts
 *                   zurückzuzahlen (Zahlung zurückgenommen, Einzug läuft noch)
 */
create function private.pfand_hinweis_art(p_mitgliedschaft uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
           when m.pfand_rueckgabe_am is null or m.pfand_erledigt_am is not null then null
           when m.pfand_vor_app or private.forderung_stand(private.pfand_forderung(m.id)) = 'bezahlt' then 'zurueckzahlen'
           when m.schluessel then 'zurueckfordern'
         end
  from public.mitgliedschaften m where m.id = p_mitgliedschaft;
$$;

revoke execute on function private.pfand_hinweis_art(uuid) from public, anon, authenticated;

/**
 * Der Schlüssel ist zurück oder die Mitgliedschaft endet: Eine unbezahlte
 * Pfandforderung wird storniert. Ist sie bezahlt oder das Pfand vor der App
 * bezahlt, entsteht der Hinweis (pfand_rueckgabe_am); beim Austritt immer.
 * Steckt sie in einer Bankdatei oder eingereichten Lastschrift, bleibt sie
 * stehen, und der Hinweis erscheint, sobald sie bezahlt ist
 * (pfand_hinweis_art). Ein erlassenes Pfand bleibt als Beleg stehen,
 * zurückzuzahlen ist nichts. Liefert true, wenn ein Hinweis entstanden ist.
 */
create or replace function private.pfand_zurueck(p_mitgliedschaft uuid, p_grund text, p_austritt boolean default false)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f     uuid := private.pfand_forderung_sperren(p_mitgliedschaft);
  v_stand text;
begin
  v_stand := private.forderung_stand(v_f);
  if v_f is not null and v_stand not in ('bezahlt', 'erlassen') then
    perform private.forderung_stornieren(v_f, p_grund);
    v_stand := private.forderung_stand(v_f);
  end if;

  -- Beim Austritt immer ein Hinweis; ohne zurückzuzahlendes Pfand heißt er
  -- "Schlüssel zurückfordern" (pfand_hinweis_art).
  if coalesce(v_stand, 'storniert') in ('storniert', 'erlassen') and not p_austritt
     and not (select m.pfand_vor_app from public.mitgliedschaften m where m.id = p_mitgliedschaft) then
    return false;
  end if;

  update public.mitgliedschaften
     set pfand_rueckgabe_am = private.heute(), pfand_erledigt_am = null
   where id = p_mitgliedschaft;
  return true;
end;
$$;

/**
 * Setzt den Schlüssel einer Mitgliedschaft (Spezifikation 7).
 *
 *   ja    Pfandforderung in Höhe von schluessel.pfand_cent, fällig heute.
 *         Mit p_ohne_forderung keine, dafür pfand_vor_app (Pfand vor der App
 *         bezahlt, wird bei der Rückgabe zurückgezahlt). Bei einem Betrag
 *         von 0 keine Forderung.
 *         Gibt es noch ein Pfand der letzten Ausgabe, entsteht keine neue
 *         Forderung, und ein Hinweis dazu entfällt: Bezahlt und nicht
 *         ausgezahlt bleibt es beim Verein, offen oder im Einzug gilt die
 *         Forderung weiter (TCM-134).
 *   nein  Rückgabe ohne Austritt: unbezahltes Pfand stornieren, kein
 *         Hinweis; bezahltes Pfand ergibt den Hinweis "Pfand zurückzahlen".
 *         Altbestand (pfand_vor_app): Hinweis "zurückzahlen" in Höhe der
 *         Einstellung.
 */
create or replace function public.schluessel_setzen(p_mitgliedschaft_id uuid, p_schluessel boolean, p_ohne_forderung boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m      public.mitgliedschaften;
  v_betrag integer := private.einstellung_zahl('schluessel.pfand_cent', 5000);
  v_f      uuid;
  v_pfand  text;
begin
  perform private.pruefe_volle_rechte();

  if p_schluessel is null then
    raise exception 'Es fehlt, ob es einen Schlüssel gibt.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.ende < private.heute() then
    raise exception 'Die Mitgliedschaft ist beendet. Ein offener Hinweis zum Pfand wird abgehakt.'
      using errcode = 'check_violation';
  end if;

  if p_schluessel then
    if v_m.schluessel then
      raise exception 'Die Mitgliedschaft hat schon einen Schlüssel.' using errcode = 'check_violation';
    end if;

    update public.mitgliedschaften
       set schluessel = true, pfand_rueckgabe_am = null, pfand_erledigt_am = null
     where id = v_m.id;

    -- Das Pfand der letzten Ausgabe gilt weiter. Ein erlassenes nicht: Der
    -- Erlass galt jener Ausgabe, sie ist damit abgeschlossen.
    v_f := private.pfand_forderung_sperren(v_m.id);
    v_pfand := private.forderung_stand(v_f);
    if v_pfand = 'erlassen' then
      update public.forderungen set pfand_abgeschlossen_am = clock_timestamp() where id = v_f;
    end if;
    if v_pfand <> 'erlassen'
       or (v_m.pfand_vor_app and v_m.pfand_rueckgabe_am is not null and v_m.pfand_erledigt_am is null) then
      return;
    end if;

    update public.mitgliedschaften set pfand_vor_app = coalesce(p_ohne_forderung, false) where id = v_m.id;
    if not coalesce(p_ohne_forderung, false) and v_betrag > 0 then
      insert into public.forderungen (person_id, mitgliedschaft_id, art, betrag_cent, bezeichnung, faellig_ab)
      values (v_m.person_id, v_m.id, 'schluesselpfand', v_betrag, 'Schlüsselpfand', private.heute());
    end if;
  else
    if not v_m.schluessel then
      raise exception 'Die Mitgliedschaft hat keinen Schlüssel.' using errcode = 'check_violation';
    end if;

    perform private.pfand_zurueck(v_m.id, 'Schlüssel zurückgegeben');
    update public.mitgliedschaften set schluessel = false where id = v_m.id;
  end if;
end;
$$;

-- Wie bei rechtstexte_zustimmen: ersetzen, damit der Aufruf eindeutig bleibt.
drop function public.pfand_erledigen(uuid);

/**
 * Hakt den Hinweis zum Pfand ab: Das Pfand ist zurückgezahlt oder der
 * Schlüssel zurückgefordert. Setzt den Schlüssel auf nein, auch bei
 * beendeter Mitgliedschaft, und merkt sich an der bezahlten Pfandforderung,
 * dass sie ausgezahlt ist (TCM-134). Eine unbezahlte Pfandforderung wird
 * storniert, wie bei der Rückgabe ohne Austritt. Liegt sie schon bei der
 * Bank, bleibt sie, und der Hinweis kommt als "zurückzahlen" wieder, sobald
 * sie bezahlt ist.
 *
 * p_art (TCM-134): was der Bildschirm verlangt hat. Verlangt der Hinweis
 * inzwischen etwas anderes, wird nichts abgehakt.
 */
create function public.pfand_erledigen(p_mitgliedschaft_id uuid, p_art text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m     public.mitgliedschaften;
  v_f     uuid;
  v_stand text;
  v_art   text;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;

  v_f := private.pfand_forderung_sperren(v_m.id);
  v_stand := private.forderung_stand(v_f);
  v_art := private.pfand_hinweis_art(v_m.id);
  if v_art is null then
    raise exception 'Zu dieser Mitgliedschaft gibt es keinen offenen Hinweis zum Pfand.' using errcode = 'check_violation';
  end if;
  if p_art is not null and p_art <> v_art then
    raise exception 'Der Hinweis zum Pfand hat sich inzwischen geändert. Bitte sieh ihn dir noch einmal an.'
      using errcode = 'check_violation';
  end if;

  if v_stand = 'bezahlt' then
    update public.forderungen set pfand_abgeschlossen_am = clock_timestamp() where id = v_f;
  elsif v_stand in ('offen', 'ruecklaeufer', 'zur_klaerung')
        or (v_stand = 'angekuendigt' and private.forderung_einzugsstand(v_f) = 'entwurf') then
    perform private.forderung_stornieren(v_f, 'Schlüssel zurückgegeben');
    v_stand := private.forderung_stand(v_f);
  end if;

  update public.mitgliedschaften
     set schluessel = false, pfand_vor_app = false,
         pfand_erledigt_am = case when coalesce(v_stand, 'storniert') in ('bezahlt', 'erlassen', 'storniert') then now() end
   where id = v_m.id;
end;
$$;

revoke execute on function public.pfand_erledigen(uuid, text) from public, anon, authenticated;
grant execute on function public.pfand_erledigen(uuid, text) to authenticated;

-- Eine neue Spalte in der Antwort geht nur mit einer neuen Funktion.
drop function public.pfand_hinweise();

/**
 * Offene Hinweise zum Pfand: Person, Mitgliedsnummer, Art, Betrag, seit
 * wann, und ob der Schlüssel noch draußen ist (TCM-134).
 *
 * Welche und wann, sagt private.pfand_hinweis_art. Der Betrag ist der der
 * bezahlten Pfandforderung, vor der App bezahlt der aus schluessel.pfand_cent;
 * bei "zurueckfordern" 0.
 */
create function public.pfand_hinweise()
returns table (
  mitgliedschaft_id uuid, person_id uuid, name text, nummer text, art text, betrag_cent integer,
  seit date, schluessel boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return query
    select m.id, m.person_id, private.person_name(m.person_id), m.nummer, h.art,
           case when h.art = 'zurueckfordern' then 0
                when m.pfand_vor_app then private.einstellung_zahl('schluessel.pfand_cent', 5000)
                else (select f.betrag_cent from public.forderungen f where f.id = private.pfand_forderung(m.id)) end,
           m.pfand_rueckgabe_am, m.schluessel
    from public.mitgliedschaften m
    cross join lateral (select private.pfand_hinweis_art(m.id) as art) h
    where m.pfand_rueckgabe_am is not null and m.pfand_erledigt_am is null and h.art is not null
    order by m.pfand_rueckgabe_am, m.nummer;
end;
$$;

revoke execute on function public.pfand_hinweise() from public, anon, authenticated;
grant execute on function public.pfand_hinweise() to authenticated;

-- ---------------------------------------------------------------------------
-- Akte: Partner der Beitragsgemeinschaft und Schlüsselpfand
-- ---------------------------------------------------------------------------

/**
 * Die Akte einer Person: Stammdaten, Mitgliedschaften, Rollen.
 * Ohne altdaten und import_hinweise, wie der Spalten-Grant der Tabellen;
 * die notizen der Mitgliedschaften bleiben.
 *
 * Je Mitgliedschaft dazu (TCM-134):
 *   partner      die andere Mitgliedschaft der Beitragsgemeinschaft
 *                {person_id, mitgliedschaft_id, name}, sonst null
 *   pfand_stand  Stand der Pfandforderung, die gerade zählt
 *                (private.pfand_forderung), ohne eine null
 * pfand_cent ist der Betrag, den schluessel_setzen als Pfand fordert.
 */
create or replace function public.person_akte(p_person_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_p public.personen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_p from public.personen where id = p_person_id;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return jsonb_build_object(
    'person', to_jsonb(v_p) - 'altdaten' - 'import_hinweise',
    'mitglied', private.ist_mitglied(v_p.id),
    'pfand_cent', private.einstellung_zahl('schluessel.pfand_cent', 5000),
    'mitgliedschaften', coalesce((
        select jsonb_agg(
                 to_jsonb(m) - 'altdaten' - 'import_hinweise'
                 || jsonb_build_object(
                      'partner', (
                        select jsonb_build_object('person_id', a.person_id, 'mitgliedschaft_id', a.id,
                                                  'name', private.person_name(a.person_id))
                        from public.mitgliedschaften a
                        where a.beitragsgemeinschaft_id = m.beitragsgemeinschaft_id and a.id <> m.id
                        limit 1),
                      'pfand_stand', private.forderung_stand(private.pfand_forderung(m.id)))
                 order by m.beginn desc)
        from public.mitgliedschaften m where m.person_id = v_p.id), '[]'::jsonb),
    'rollen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'rolle', r.rolle, 'erteilt_am', r.erteilt_am, 'erteilt_von', r.erteilt_von)
               order by r.rolle)
        from public.rollen r where r.person_id = v_p.id), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Forderung: Welche Zahlung lässt sich zurücknehmen?
-- ---------------------------------------------------------------------------

/**
 * Die Zahlung, die zahlung_zuruecknehmen aufhebt: Die Forderung ist bezahlt
 * oder erlassen, ihre letzte Zahlung ist von Hand gebucht (keine
 * Lastschrift), und mit ihr wurde kein Pfand abgeschlossen. Sonst null. Was
 * nach dem Abschluss kam (die Bank holt das ausgezahlte Pfand zurück, jemand
 * verbucht es falsch), lässt sich zurücknehmen.
 */
create function private.ruecknehmbare_zahlung(p_forderung uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select z.id
    from (select x.id, x.quelle, x.angelegt_am from public.zahlungen x
           where x.forderung_id = p_forderung and x.betrag_cent > 0
           order by x.angelegt_am desc limit 1) z
   where z.quelle = 'hand' and private.forderung_stand(p_forderung) in ('bezahlt', 'erlassen')
     and not exists (select 1 from public.forderungen f
                      where f.id = p_forderung and f.pfand_abgeschlossen_am >= z.angelegt_am);
$$;

revoke execute on function private.ruecknehmbare_zahlung(uuid) from public, anon, authenticated;

-- Wie bei rechtstexte_zustimmen: ersetzen, damit der Aufruf eindeutig bleibt.
drop function public.zahlung_zuruecknehmen(uuid, text);

/**
 * Hebt die letzte Zahlung von Hand mit einer Gegenzahlung auf: gleicher Weg,
 * negativer Betrag, Grund in der Notiz. Nur bei bezahlt oder erlassen; eine
 * Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück. Mit
 * einer Zahlung abgeschlossenes Pfand bleibt, wie es ist; ein Pfand, das niemand mehr schuldet,
 * wird danach storniert statt wieder offen (pfand_ueberholt_stornieren,
 * TCM-134).
 *
 * p_zahlung (TCM-134): die Zahlung, die auf dem Bildschirm stand
 * (forderung_akte.ruecknehmbare_zahlung_id). Ist inzwischen eine andere die
 * letzte, wird nichts zurückgenommen.
 */
create function public.zahlung_zuruecknehmen(p_forderung uuid, p_grund text, p_zahlung uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text;
  v_f     public.forderungen;
  v_z     public.zahlungen;
begin
  perform private.pruefe_volle_rechte();
  v_grund := private.pflichttext(p_grund, 'einen Grund', 500);

  select * into v_f from public.forderungen where id = p_forderung for update;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if private.forderung_stand(p_forderung) not in ('bezahlt', 'erlassen') then
    raise exception 'Zurücknehmen lässt sich nur eine Zahlung an einer bezahlten oder erlassenen Forderung.'
      using errcode = 'check_violation';
  end if;

  select * into v_z from public.zahlungen z
   where z.forderung_id = p_forderung and z.betrag_cent > 0
   order by z.angelegt_am desc limit 1;
  if p_zahlung is not null and v_z.id <> p_zahlung then
    raise exception 'Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte sieh sie dir noch einmal an.'
      using errcode = 'check_violation';
  end if;
  if v_f.pfand_abgeschlossen_am >= v_z.angelegt_am then
    raise exception 'Dieses Pfand ist abgeschlossen. Die Buchung bleibt stehen.' using errcode = 'check_violation';
  end if;
  if v_z.quelle <> 'hand' then
    raise exception 'Eine Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.' using errcode = 'check_violation';
  end if;

  perform private.zahlung_buchen(p_forderung, -v_f.betrag_cent, v_z.weg, 'hand', private.heute(), v_grund);

  perform private.pfand_ueberholt_stornieren(array[p_forderung]);
end;
$$;

revoke execute on function public.zahlung_zuruecknehmen(uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.zahlung_zuruecknehmen(uuid, text, uuid) to authenticated;

/**
 * Eine Forderung mit Zahlungen, Posten, Lastschriften und Rückgaben in
 * zeitlicher Folge. zahlung_zuruecknehmbar (TCM-134): zahlung_zuruecknehmen
 * geht, und zwar für ruecknehmbare_zahlung_id.
 */
create or replace function public.forderung_akte(p_forderung uuid)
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
    'zahlung_zuruecknehmbar', private.ruecknehmbare_zahlung(p_forderung) is not null,
    'ruecknehmbare_zahlung_id', private.ruecknehmbare_zahlung(p_forderung),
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
                 'kennung', l.kennung)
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
