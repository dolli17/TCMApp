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
--   2. zahlung_zuruecknehmen nimmt auf Wunsch genau die gezeigte Zahlung
--      zurück, nicht eine inzwischen neuere.
--   3. rechtstexte_zustimmen speichert auf Wunsch nur die gelesene Fassung,
--      nicht eine inzwischen neuere.
--
-- Abwärtskompatibel: neue Funktion, neue Spalte, zusätzliche Felder in den
-- Antworten und zwei Parameter mit Vorgabe. Ältere Apps und das alte Web
-- rufen auf wie bisher.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

/**
 * Alle Fassungen aller Rechtstexte, je Code die neueste zuerst, mit der Zahl
 * der Zustimmungen. aenderbar: rechtstext_aendern geht noch, weil niemand
 * der Fassung zugestimmt hat. Nur volle Rechte.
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
           r.angelegt_am, z.anzahl, z.anzahl = 0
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
    where r.code = v_code and r.aktiv;

    if v_fassung is null then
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

-- ---------------------------------------------------------------------------
-- Schlüsselpfand: ausgezahlt ist ausgezahlt
-- ---------------------------------------------------------------------------

alter table public.forderungen add column pfand_ausgezahlt_am timestamptz;
comment on column public.forderungen.pfand_ausgezahlt_am is
  'Nur Schlüsselpfand: Mit dem Abhaken des Hinweises zurückgezahlt (pfand_erledigen). Zählt danach nicht mehr als Pfand der Mitgliedschaft.';

-- Schon abgehakte Hinweise.
update public.forderungen f set pfand_ausgezahlt_am = m.pfand_erledigt_am
  from public.mitgliedschaften m
 where m.id = f.mitgliedschaft_id and f.art = 'schluesselpfand' and f.storniert_am is null
   and m.pfand_erledigt_am is not null and f.angelegt_am < m.pfand_erledigt_am
   and private.forderung_stand(f.id) = 'bezahlt';

/**
 * Die Pfandforderung, die für eine Mitgliedschaft gerade zählt: die letzte,
 * die weder storniert noch ausgezahlt ist. Sonst null.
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
     and f.storniert_am is null and f.pfand_ausgezahlt_am is null
   order by f.angelegt_am desc
   limit 1;
$$;

revoke execute on function private.pfand_forderung(uuid) from public, anon, authenticated;

/**
 * Der Schlüssel ist zurück oder die Mitgliedschaft endet: Eine unbezahlte
 * Pfandforderung wird storniert. Ist sie bezahlt oder das Pfand vor der App
 * bezahlt, entsteht der Hinweis (pfand_rueckgabe_am); beim Austritt immer.
 * Ein erlassenes Pfand bleibt als Beleg stehen, zurückzuzahlen ist nichts.
 * Liefert true, wenn ein Hinweis entstanden ist.
 */
create or replace function private.pfand_zurueck(p_mitgliedschaft uuid, p_grund text, p_austritt boolean default false)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f     uuid := private.pfand_forderung(p_mitgliedschaft);
  v_stand text := private.forderung_stand(v_f);
begin
  if v_f is not null and v_stand not in ('bezahlt', 'erlassen') then
    perform private.forderung_stornieren(v_f, p_grund);
  end if;

  -- Beim Austritt immer ein Hinweis; ohne zurückzuzahlendes Pfand heißt er
  -- "Schlüssel zurückfordern" (pfand_hinweise).
  if v_stand is distinct from 'bezahlt' and not p_austritt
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
 *         Ist noch ein Hinweis zum Pfand offen (Schlüssel zurückgegeben, Pfand
 *         noch nicht ausgezahlt), entfällt er, und es entsteht keine neue
 *         Forderung: Das Pfand bleibt beim Verein. Ist die Zahlung inzwischen
 *         zurückgenommen, gilt die offene Forderung weiter; ist auch sie
 *         storniert, entsteht eine neue (TCM-134).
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

    -- Offener Hinweis: Das Pfand liegt noch beim Verein und gilt weiter.
    if v_m.pfand_rueckgabe_am is not null and v_m.pfand_erledigt_am is null
       and (v_m.pfand_vor_app or private.pfand_forderung(v_m.id) is not null) then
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

/**
 * Hakt den Hinweis zum Pfand ab: Das Pfand ist zurückgezahlt oder der
 * Schlüssel zurückgefordert. Setzt den Schlüssel auf nein, auch bei
 * beendeter Mitgliedschaft, und merkt sich an der bezahlten Pfandforderung,
 * dass sie ausgezahlt ist (TCM-134).
 */
create or replace function public.pfand_erledigen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
  v_f uuid;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.pfand_rueckgabe_am is null or v_m.pfand_erledigt_am is not null then
    raise exception 'Zu dieser Mitgliedschaft gibt es keinen offenen Hinweis zum Pfand.' using errcode = 'check_violation';
  end if;

  v_f := private.pfand_forderung(v_m.id);
  if private.forderung_stand(v_f) = 'bezahlt' then
    update public.forderungen set pfand_ausgezahlt_am = now() where id = v_f;
  end if;

  update public.mitgliedschaften set pfand_erledigt_am = now(), schluessel = false, pfand_vor_app = false
   where id = v_m.id;
end;
$$;

-- Eine neue Spalte in der Antwort geht nur mit einer neuen Funktion.
drop function public.pfand_hinweise();

/**
 * Offene Hinweise zum Pfand: Person, Mitgliedsnummer, Art, Betrag, seit
 * wann, und ob der Schlüssel noch draußen ist (TCM-134).
 *
 *   zurueckzahlen   die Pfandforderung ist bezahlt und nicht ausgezahlt
 *                   (Betrag ist ihr Betrag) oder das Pfand ist vor der App
 *                   bezahlt (pfand_vor_app, Betrag aus schluessel.pfand_cent)
 *   zurueckfordern  nichts zurückzuzahlen: Betrag 0; der Schlüssel ist noch
 *                   draußen
 *
 * Ist der Schlüssel zurück und nichts zurückzuzahlen (die Zahlung wurde
 * zurückgenommen), ist nichts zu tun, und der Hinweis fehlt.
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
    select m.id, m.person_id, private.person_name(m.person_id), m.nummer,
           case when f.id is not null or m.pfand_vor_app then 'zurueckzahlen' else 'zurueckfordern' end,
           coalesce(f.betrag_cent,
                    case when m.pfand_vor_app then private.einstellung_zahl('schluessel.pfand_cent', 5000) else 0 end),
           m.pfand_rueckgabe_am, m.schluessel
    from public.mitgliedschaften m
    left join public.forderungen f
      on f.id = private.pfand_forderung(m.id) and private.forderung_stand(f.id) = 'bezahlt'
    where m.pfand_rueckgabe_am is not null and m.pfand_erledigt_am is null
      and (m.schluessel or f.id is not null or m.pfand_vor_app)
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
 * oder erlassen, und ihre letzte Zahlung ist von Hand gebucht (keine
 * Lastschrift). Sonst null.
 */
create function private.ruecknehmbare_zahlung(p_forderung uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select z.id
    from (select x.id, x.quelle from public.zahlungen x
           where x.forderung_id = p_forderung and x.betrag_cent > 0
           order by x.angelegt_am desc limit 1) z
   where z.quelle = 'hand' and private.forderung_stand(p_forderung) in ('bezahlt', 'erlassen');
$$;

revoke execute on function private.ruecknehmbare_zahlung(uuid) from public, anon, authenticated;

-- Wie bei rechtstexte_zustimmen: ersetzen, damit der Aufruf eindeutig bleibt.
drop function public.zahlung_zuruecknehmen(uuid, text);

/**
 * Hebt die letzte Zahlung von Hand mit einer Gegenzahlung auf: gleicher Weg,
 * negativer Betrag, Grund in der Notiz. Nur bei bezahlt oder erlassen; eine
 * Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.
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
  if v_z.quelle <> 'hand' then
    raise exception 'Eine Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.' using errcode = 'check_violation';
  end if;

  perform private.zahlung_buchen(p_forderung, -v_f.betrag_cent, v_z.weg, 'hand', private.heute(), v_grund);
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
