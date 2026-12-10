-- ===========================================================================
-- Umbau Paket 5: Sammel-Migration zum Abschluss der Phase 2
--
-- Spezifikation: docs/umbau/15-abschluss-phase-2.md, Abschnitte 2 und 8.
-- Gesammelt aus den PRs der Phase 2 (#232, #233, #235, #236, #238).
--
--   S1   private.einzugsstand_wort: datei_erzeugt heißt „Bankdatei erzeugt“
--   S2   Einstellungen: Bezeichnungen der Beträge ohne „in Cent“;
--        private.einstellung_pruefen nennt bei Beträgen (Schlüssel auf
--        _cent) die Grenzen in Euro wie formatCents im Kern
--        (neu private.euro_anzeige)
--   S3   Beschreibung von minderjaehrige.erlaubt nennt nur die Schlüssel,
--        die private.einstellung_pruefen annimmt
--   S4   private.person_eingabe (person_aendern, person_aendern_verwaltung,
--        person_anlegen): die LK liegt zwischen 1 und 25, höchstens eine
--        Nachkommastelle; gespeichert wird sie weiter so, wie sie kommt
--   S5   mails_abholen: jeder Eintrag trägt pflichtmail
--   S6   mein_profil: mitgliedschaft.kuendigung_bestaetigt_am
--   S7   zugang_protokollieren setzt bei einladung und einladung_erneut
--        personen.eingeladen_am = now() (letzter Versand). Der Trigger
--        personen_protokollieren lässt eingeladen_am aus, das Ereignis steht
--        schon im Protokoll
--   S8   veranstaltung_speichern: p_stunden unter 0,25 wird abgewiesen
--   S9   betrifft_vorname neben betrifft_name in meine_benachrichtigungen,
--        mails_abholen, pushes_abholen (neu private.person_vorname)
--   S10  zugang_protokollieren: auch der Vertreter, für ein vertretenes
--        minderjähriges Kind ohne Konto, nur mit dem Ereignis einladung
--   S11  Meldungen der Belegungen nennen die Art in deutschen
--        Anführungszeichen („Doppel“ statt "Doppel")
--   S12a anmeldung_stand: grund „Diese Person ist gesperrt.“ für gesperrte
--        Personen (Reihenfolge: gelöscht, gesperrt, ohne Adresse)
--   S12b person_akte: ohne import_hinweise, an der Person und an den
--        Mitgliedschaften; notizen bleiben
--
-- Abwärtskompatibel: Signaturen bleiben, außer bei
-- meine_benachrichtigungen, die eine Spalte dazu bekommt (drop und neu
-- anlegen, Rechte wie zuvor). JSON-Antworten bekommen nur Felder dazu; einzig
-- person_akte verliert import_hinweise, das kein Client liest (der
-- Spalten-Grant schließt es ohnehin aus). Geänderte Sätze ändern nur den
-- Wortlaut von Meldungen. create or replace behält die Grants.
--
-- Strenger als bisher, ohne alte Clients zu brechen:
--   - S4 lehnt eine LK außerhalb 1 bis 25 oder mit mehr als einer
--     Nachkommastelle ab, über person_eingabe auch in person_anlegen. Der
--     Kern prüft dieselben Grenzen schon vorher (lkNormalisieren).
--   - S8 lehnt Stunden unter 0,25 ab; der Satz nannte 0,25 schon bisher.
-- Neu erlaubt: S10, der Vertreter protokolliert die Einladung seines Kindes.
-- Neue Bedeutung: S7, eingeladen_am ist der letzte Versand, nicht der erste.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- S1 Wort für den Stand eines Einzugs
-- ---------------------------------------------------------------------------

/** Das Wort der Oberfläche für den Stand eines Einzugs (docs/begriffe.md). */
create or replace function private.einzugsstand_wort(p_stand public.einzugsstand)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_stand
           when 'entwurf' then 'Angekündigt'
           when 'datei_erzeugt' then 'Bankdatei erzeugt'
           when 'eingereicht' then 'Eingereicht'
           when 'abgeschlossen' then 'Abgeschlossen'
           when 'abgebrochen' then 'Abgebrochen'
         end;
$$;

-- ---------------------------------------------------------------------------
-- S2 Beträge in den Einstellungen
-- ---------------------------------------------------------------------------

/**
 * Ein Betrag in Cent als Text, wie formatCents im Kern
 * (Intl.NumberFormat de-DE, EUR): Tausenderpunkt, Komma, geschütztes
 * Leerzeichen vor dem Euro-Zeichen, etwa „10.000,00 €“ oder „-0,05 €“.
 */
create function private.euro_anzeige(p_cent bigint)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_cent < 0 then '-' else '' end
         || translate(to_char(abs(p_cent) / 100.0, 'FM999,999,999,999,990.00'), ',.', '.,')
         || E'\u00a0€';
$$;

revoke execute on function private.euro_anzeige(bigint) from public, anon, authenticated;

-- Die Bezeichnungen der Beträge verlieren „in Cent“: Die Oberfläche fragt in
-- Euro, und die Meldungen nennen Euro.
update public.einstellungen
   set bezeichnung = regexp_replace(bezeichnung, ' in Cent$', '')
 where schluessel like '%\_cent'
   and bezeichnung like '% in Cent';

/**
 * Prüft einen Wert für eine Einstellung (Schritte 2 bis 4 der
 * Spezifikation) und liefert ihn so, wie er gespeichert wird. Bei Beträgen
 * (Schlüssel auf _cent) nennen die Grenzen Euro (Paket 5, S2).
 */
create or replace function private.einstellung_pruefen(p_e public.einstellungen, p_wert jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_typ   text := coalesce(jsonb_typeof(p_wert), 'null');
  v_text  text := case when jsonb_typeof(p_wert) = 'string' then p_wert #>> '{}' else coalesce(p_wert::text, 'null') end;
  v_zahl  numeric;
  v_iban  text;
  v_ok    boolean;
  v_betrag boolean := p_e.schluessel like '%\_cent';
  v_min   text := case when v_betrag then private.euro_anzeige(p_e.minimum) else p_e.minimum::text end;
  v_max   text := case when v_betrag then private.euro_anzeige(p_e.maximum) else p_e.maximum::text end;
begin
  -- 2. Der Wert passt zur Art.
  v_ok := case p_e.art
    when 'ganzzahl' then case when v_typ = 'number'
                              then (p_wert #>> '{}')::numeric = trunc((p_wert #>> '{}')::numeric)
                                   and abs((p_wert #>> '{}')::numeric) <= 2147483647
                              else false end
    when 'dezimal' then v_typ = 'number'
    when 'wahrheitswert' then v_typ = 'boolean'
    when 'text' then v_typ = 'string'
    when 'uhrzeit' then v_typ = 'string' and v_text ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    when 'datum' then v_typ = 'string' and v_text ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    when 'liste' then case when v_typ = 'array'
                           then not exists (select 1 from jsonb_array_elements(p_wert) x where jsonb_typeof(x) <> 'string')
                           else false end
    else false
  end;
  if v_ok and p_e.art = 'datum' then
    begin
      v_ok := to_char(v_text::date, 'YYYY-MM-DD') = v_text;
    exception when others then
      v_ok := false;
    end;
  end if;
  if not coalesce(v_ok, false) then
    raise exception '"%" ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  if p_e.art = 'text' and char_length(v_text) > 200 then
    raise exception '% darf höchstens 200 Zeichen lang sein.', p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  -- 3. Grenzen.
  if p_e.art = 'ganzzahl' then
    v_zahl := (p_wert #>> '{}')::numeric;
    if p_e.minimum is not null and p_e.maximum is not null
       and (v_zahl < p_e.minimum or v_zahl > p_e.maximum) then
      raise exception '% muss zwischen % und % liegen.', p_e.bezeichnung, v_min, v_max
        using errcode = 'invalid_parameter_value';
    elsif p_e.minimum is not null and v_zahl < p_e.minimum then
      raise exception '% muss mindestens % sein.', p_e.bezeichnung, v_min
        using errcode = 'invalid_parameter_value';
    elsif p_e.maximum is not null and v_zahl > p_e.maximum then
      raise exception '% darf höchstens % sein.', p_e.bezeichnung, v_max
        using errcode = 'invalid_parameter_value';
    end if;
    return to_jsonb(v_zahl::integer);
  end if;

  -- 4. Regeln einzelner Schlüssel.
  if p_e.schluessel = 'sepa.glaeubiger_iban' then
    v_iban := private.iban_normalisieren(v_text);
    if v_iban is null then
      return to_jsonb(''::text);
    end if;
    if not private.iban_gueltig(v_iban) then
      raise exception 'Die IBAN des Vereins ist ungültig.' using errcode = 'invalid_parameter_value';
    end if;
    return to_jsonb(v_iban);
  end if;

  if p_e.schluessel = 'sepa.pain_version' and v_text not in ('pain.008.001.08', 'pain.008.001.02') then
    raise exception '"%" ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
      using errcode = 'invalid_parameter_value';
  end if;

  if p_e.schluessel = 'minderjaehrige.erlaubt' then
    select x into v_text
    from jsonb_array_elements_text(p_wert) x
    where x not in ('plaetze_buchen', 'getraenke', 'veranstaltungen')
    limit 1;
    if found then
      raise exception '"%" ist kein gültiger Wert für %.', v_text, p_e.bezeichnung
        using errcode = 'invalid_parameter_value';
    end if;
    -- Jeder Eintrag einmal, in fester Reihenfolge.
    return coalesce((select jsonb_agg(distinct x order by x) from jsonb_array_elements_text(p_wert) x), '[]'::jsonb);
  end if;

  return p_wert;
end;
$$;

-- ---------------------------------------------------------------------------
-- S3 Beschreibung von minderjaehrige.erlaubt
-- ---------------------------------------------------------------------------

update public.einstellungen
   set beschreibung = 'Schlüssel der Funktionen, die Minderjährige mit eigenem Zugang selbst auslösen. '
                      'Alles andere tut der Elternteil für sie. Möglich sind: plaetze_buchen, '
                      'getraenke, veranstaltungen.'
 where schluessel = 'minderjaehrige.erlaubt';

-- ---------------------------------------------------------------------------
-- S4 LK in den Stammdaten
-- ---------------------------------------------------------------------------

/**
 * Prüft und bereinigt eine Änderung der Stammdaten (Paket 8: Notfallkontakt
 * als Paar; Paket 5, S4: LK zwischen 1 und 25, höchstens eine
 * Nachkommastelle).
 */
create or replace function private.person_eingabe(p_aenderung jsonb, p_mit_email boolean)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_erlaubt text[] := array[
    'vorname', 'nachname', 'titel', 'geschlecht', 'anrede', 'geburtsdatum',
    'telefon', 'mobil', 'strasse', 'plz', 'ort', 'land', 'staatsangehoerigkeit',
    'notfall_name', 'notfall_telefon', 'notfall_beziehung', 'lk', 'nuliga_id'];
  v_feld text;
  v_wert jsonb;
  v_text text;
  v_neu  jsonb := '{}'::jsonb;
begin
  if p_mit_email then
    v_erlaubt := array_append(v_erlaubt, 'email');
  end if;

  if p_aenderung is null or jsonb_typeof(p_aenderung) <> 'object' then
    raise exception 'Es fehlt, was geändert werden soll.'
      using errcode = 'invalid_parameter_value';
  end if;

  for v_feld, v_wert in select e.key, e.value from jsonb_each(p_aenderung) e loop
    if not (v_feld = any (v_erlaubt)) then
      raise exception 'Unbekanntes Feld: %.', v_feld
        using errcode = 'invalid_parameter_value';
    end if;
    if jsonb_typeof(v_wert) not in ('string', 'null') then
      raise exception 'Das Feld % braucht einen Text.', v_feld
        using errcode = 'invalid_parameter_value';
    end if;

    v_text := nullif(btrim(v_wert #>> '{}'), '');
    v_text := case v_feld
                when 'email' then lower(v_text)
                when 'staatsangehoerigkeit' then upper(v_text)
                else v_text
              end;
    v_neu := v_neu || jsonb_build_object(v_feld, v_text);
  end loop;

  -- Notfallkontakt: Name und Telefon nur zusammen, beides oder keins
  -- (Entscheidung Lucas, 09.12.2026). Geprüft wird die Eingabe, nicht die
  -- Tabelle: Altdaten aus dem Import dürfen unvollständig sein.
  if (v_neu ? 'notfall_name' or v_neu ? 'notfall_telefon')
     and (v_neu ->> 'notfall_name' is null) <> (v_neu ->> 'notfall_telefon' is null) then
    raise exception 'Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins.'
      using errcode = 'invalid_parameter_value';
  end if;

  -- LK: zwischen 1 und 25, höchstens eine Nachkommastelle, wie
  -- private.suchfilter_pruefen (Paket 5, S4). „LK“ davor, Punkt oder Komma
  -- sind erlaubt; gespeichert wird der Text, wie er kommt. Was keine Zahl
  -- ist, liegt nicht zwischen 1 und 25.
  if v_neu ->> 'lk' is not null then
    v_text := replace(substring(v_neu ->> 'lk' from '^(?:[Ll][Kk])?\s*([0-9]+(?:[.,][0-9]+)?)$'), ',', '.');
    if v_text is null or v_text::numeric < 1 or v_text::numeric > 25 then
      raise exception 'Die LK muss zwischen 1 und 25 liegen.'
        using errcode = 'invalid_parameter_value';
    end if;
    if v_text::numeric <> round(v_text::numeric, 1) then
      raise exception 'Die LK hat höchstens eine Nachkommastelle.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  return v_neu;
end;
$$;

-- ---------------------------------------------------------------------------
-- S5, S9 Versand: pflichtmail und betrifft_vorname je Eintrag
-- ---------------------------------------------------------------------------

/** Der Vorname einer Person für Nachrichten, sonst null. */
create function private.person_vorname(p_person uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(btrim(p.vorname), '') from public.personen p where p.id = p_person;
$$;

revoke execute on function private.person_vorname(uuid) from public, anon, authenticated;

/**
 * Holt fällige Mails ab und hakt sie ab (gemailt_am). Was nie als Mail
 * hinausgeht, wird vorher verworfen und belegt keinen Platz. Je Empfänger
 * höchstens 20 je Lauf, nach Rang, Zeit, Id; so hält eine Flut die
 * Pflichtmail nicht auf. Eine Zeile je Empfänger. Jeder Eintrag trägt
 * pflichtmail aus dem Katalog und betrifft_vorname (Paket 5, S5 und S9).
 */
create or replace function public.mails_abholen(p_limit integer default 200)
returns table (empfaenger_id uuid, email text, vorname text, ids uuid[], eintraege jsonb)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c_je_empfaenger constant integer := 20;
begin
  -- Zwei Läufe dürfen sich nicht überholen.
  perform pg_advisory_xact_lock(hashtext('mails_abholen'));

  update public.benachrichtigungen n
     set gemailt_am = now(), mail_verworfen_am = now()
   where n.gemailt_am is null
     and not private.mail_zustellbar(n.empfaenger_id, n.art, n.angelegt_am);

  return query
  with offen as (
    select n.id, n.angelegt_am, a.rang,
           row_number() over (partition by n.empfaenger_id order by a.rang, n.angelegt_am, n.id) as nr
    from public.benachrichtigungen n
    join public.benachrichtigungsarten a on a.art = n.art
    where n.gemailt_am is null
  ),
  kandidaten as (
    select n.id from public.benachrichtigungen n
    where n.id in (
      select o.id from offen o
      where o.nr <= c_je_empfaenger
      order by o.rang, o.angelegt_am, o.id
      limit greatest(coalesce(p_limit, 200), 1))
    for update skip locked
  ),
  abgehakt as (
    update public.benachrichtigungen n
       set gemailt_am = now()
      from kandidaten k
     where n.id = k.id
    returning n.id, n.empfaenger_id, n.betrifft_id, n.art, n.titel, n.text, n.angelegt_am,
              n.veranstaltung_id, n.belegung_id
  )
  select p.id, p.email::text, p.vorname,
         array_agg(x.id order by x.angelegt_am, x.id),
         jsonb_agg(jsonb_build_object(
           'art', x.art, 'gruppe', a.gruppe, 'pflichtmail', a.pflichtmail, 'titel', x.titel, 'text', x.text, 'angelegt_am', x.angelegt_am,
           'betrifft_name', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                 then private.person_name(x.betrifft_id) end,
           'betrifft_vorname', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                    then private.person_vorname(x.betrifft_id) end,
           'veranstaltung_id', x.veranstaltung_id, 'belegung_id', x.belegung_id)
           order by x.angelegt_am, x.id)
  from abgehakt x
  join public.personen p on p.id = x.empfaenger_id
  join public.benachrichtigungsarten a on a.art = x.art
  group by p.id, p.email, p.vorname;
end;
$$;

/** Wie mails_abholen, für Push; dazu die Geräte als Liste aus token und anbieter. */
create or replace function public.pushes_abholen(p_limit integer default 200)
returns table (empfaenger_id uuid, geraete jsonb, ids uuid[], eintraege jsonb)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c_je_empfaenger constant integer := 20;
begin
  perform pg_advisory_xact_lock(hashtext('pushes_abholen'));

  update public.benachrichtigungen n
     set gepusht_am = now(), push_verworfen_am = now()
   where n.gepusht_am is null
     and not private.push_zustellbar(n.empfaenger_id, n.art, n.angelegt_am);

  return query
  with offen as (
    select n.id, n.angelegt_am, a.rang,
           row_number() over (partition by n.empfaenger_id order by a.rang, n.angelegt_am, n.id) as nr
    from public.benachrichtigungen n
    join public.benachrichtigungsarten a on a.art = n.art
    where n.gepusht_am is null
  ),
  kandidaten as (
    select n.id from public.benachrichtigungen n
    where n.id in (
      select o.id from offen o
      where o.nr <= c_je_empfaenger
      order by o.rang, o.angelegt_am, o.id
      limit greatest(coalesce(p_limit, 200), 1))
    for update skip locked
  ),
  abgehakt as (
    update public.benachrichtigungen n
       set gepusht_am = now()
      from kandidaten k
     where n.id = k.id
    returning n.id, n.empfaenger_id, n.betrifft_id, n.art, n.titel, n.text, n.angelegt_am,
              n.veranstaltung_id, n.belegung_id
  )
  select x.empfaenger_id,
         (select coalesce(jsonb_agg(jsonb_build_object('token', g.token, 'anbieter', g.anbieter) order by g.angelegt_am, g.id),
                          '[]'::jsonb)
            from public.push_geraete g
           where g.person_id = x.empfaenger_id and g.stillgelegt_am is null),
         array_agg(x.id order by x.angelegt_am, x.id),
         jsonb_agg(jsonb_build_object(
           'art', x.art, 'gruppe', a.gruppe, 'titel', x.titel, 'text', x.text, 'angelegt_am', x.angelegt_am,
           'betrifft_name', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                 then private.person_name(x.betrifft_id) end,
           'betrifft_vorname', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                    then private.person_vorname(x.betrifft_id) end,
           'veranstaltung_id', x.veranstaltung_id, 'belegung_id', x.belegung_id)
           order by x.angelegt_am, x.id)
  from abgehakt x
  join public.benachrichtigungsarten a on a.art = x.art
  group by x.empfaenger_id;
end;
$$;

-- Neue Spalte betrifft_vorname: der Rückgabetyp ändert sich, deshalb drop
-- und neu anlegen, mit denselben Rechten.
drop function public.meine_benachrichtigungen(integer);

/** Die eigenen Benachrichtigungen: ungelesene zuerst, dann neueste. */
create function public.meine_benachrichtigungen(p_limit integer default 30)
returns table (
  id uuid, art text, gruppe text, titel text, text text, gelesen_am timestamptz, angelegt_am timestamptz,
  betrifft_id uuid, betrifft_name text, betrifft_vorname text, veranstaltung_id uuid, belegung_id uuid)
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
  if p_limit is null or p_limit < 1 or p_limit > 200 then
    raise exception 'Es lassen sich 1 bis 200 Benachrichtigungen abrufen.' using errcode = 'invalid_parameter_value';
  end if;

  return query
  select n.id, n.art, a.gruppe, n.titel, n.text, n.gelesen_am, n.angelegt_am,
         n.betrifft_id,
         case when n.betrifft_id is not null and n.betrifft_id <> v_ich then private.person_name(n.betrifft_id) end,
         case when n.betrifft_id is not null and n.betrifft_id <> v_ich then private.person_vorname(n.betrifft_id) end,
         n.veranstaltung_id, n.belegung_id
  from public.benachrichtigungen n
  join public.benachrichtigungsarten a on a.art = n.art
  where n.empfaenger_id = v_ich
  order by n.gelesen_am is null desc, n.angelegt_am desc, n.id
  limit p_limit;
end;
$$;

revoke execute on function public.meine_benachrichtigungen(integer) from public, anon, authenticated;
grant execute on function public.meine_benachrichtigungen(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- S6 Bestätigte Kündigung im Profil
-- ---------------------------------------------------------------------------

/** Stammdaten und laufende oder letzte Mitgliedschaft der betroffenen Person. */
create or replace function public.mein_profil()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_p      public.personen;
  v_m      public.mitgliedschaften;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = v_person;

  select * into v_m
  from public.mitgliedschaften m
  where m.person_id = v_person
  order by (m.beginn <= private.heute() and (m.ende is null or m.ende >= private.heute())) desc,
           m.beginn desc
  limit 1;

  return jsonb_build_object(
    'id', v_p.id,
    'vorname', v_p.vorname,
    'nachname', v_p.nachname,
    'titel', v_p.titel,
    'geschlecht', v_p.geschlecht,
    'anrede', v_p.anrede,
    'geburtsdatum', v_p.geburtsdatum,
    'email', v_p.email,
    'telefon', v_p.telefon,
    'mobil', v_p.mobil,
    'strasse', v_p.strasse,
    'plz', v_p.plz,
    'ort', v_p.ort,
    'land', v_p.land,
    'staatsangehoerigkeit', v_p.staatsangehoerigkeit,
    'notfall_name', v_p.notfall_name,
    'notfall_telefon', v_p.notfall_telefon,
    'notfall_beziehung', v_p.notfall_beziehung,
    'lk', v_p.lk,
    'nuliga_id', v_p.nuliga_id,
    'hat_zugang', v_p.auth_user_id is not null,
    'minderjaehrig', private.ist_minderjaehrig(v_person),
    'mitglied', private.ist_mitglied(v_person),
    'mitgliedschaft', case when v_m.id is null then null else jsonb_build_object(
      'nummer', v_m.nummer,
      'beginn', v_m.beginn,
      'ende', v_m.ende,
      'gekuendigt_am', v_m.gekuendigt_am,
      'kuendigung_bestaetigt_am', v_m.kuendigung_bestaetigt_am,
      'spielrecht', v_m.spielrecht,
      'spielrecht_seit', v_m.spielrecht_seit) end);
end;
$$;

-- ---------------------------------------------------------------------------
-- S7, S10 Zugang protokollieren
-- ---------------------------------------------------------------------------

-- Das Ereignis einladung bzw. einladung_erneut steht schon im Protokoll; die
-- Spalte eingeladen_am soll daneben keinen zweiten Eintrag erzeugen.
drop trigger personen_protokollieren on public.personen;
create trigger personen_protokollieren
  after insert or update or delete on public.personen
  for each row execute function private.protokollieren(
    'id', 'geaendert_am,altdaten,import_hinweise,eingeladen_am', 'vorname,nachname');

/**
 * Hält fest, dass ein Zugang angestoßen wurde: einladung, einladung_erneut,
 * passwort_zuruecksetzen. Volle Rechte dürfen alles; ein Vertreter darf die
 * Einladung seines minderjährigen Kindes festhalten. Bei einladung und
 * einladung_erneut steht danach der Zeitpunkt in personen.eingeladen_am.
 */
create or replace function public.zugang_protokollieren(p_person_id uuid, p_ereignis text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
begin
  -- Volle Rechte für alle Ereignisse. Der Vertreter nur für die Einladung
  -- eines vertretenen minderjährigen Kindes, das noch kein Konto hat
  -- (kind_einladen in member-login, Paket 5, S10), nicht für sich selbst.
  -- Ohne die Bedingung ohne Konto könnte ein Elternteil das Protokoll und
  -- eingeladen_am eines Kindes mit Zugang beliebig oft beschreiben.
  if not private.hat_volle_rechte() then
    if not (p_ereignis = 'einladung'
            and p_person_id is distinct from v_ich
            and private.darf_handeln_fuer(p_person_id)
            and private.ist_minderjaehrig(p_person_id)
            and exists (select 1 from public.personen p
                         where p.id = p_person_id and p.auth_user_id is null)) then
      perform private.pruefe_volle_rechte();
    end if;
  end if;

  if p_ereignis is null or p_ereignis not in ('einladung', 'einladung_erneut', 'passwort_zuruecksetzen') then
    raise exception 'Unbekanntes Ereignis: %.', p_ereignis using errcode = 'invalid_parameter_value';
  end if;

  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  select 'personen', p.id, p.id, 'ereignis', p_ereignis, '{}'::jsonb,
         jsonb_build_object('vorname', p.vorname, 'nachname', p.nachname),
         v_ich, private.anmeldung()
  from public.personen p
  where p.id = p_person_id;

  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  -- eingeladen_am hält den letzten Versand fest, nicht den ersten (S7).
  if p_ereignis in ('einladung', 'einladung_erneut') then
    update public.personen set eingeladen_am = now() where id = p_person_id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- S8 Stunden beim Arbeitseinsatz
-- ---------------------------------------------------------------------------

/**
 * Legt eine Veranstaltung an oder ändert sie. Wie bisher; Stunden unter 0,25
 * werden abgewiesen, wie der Satz es sagt (Paket 5, S8).
 */
create or replace function public.veranstaltung_speichern(
  p_id                      uuid,
  p_art                     public.veranstaltungsart,
  p_titel                   text,
  p_beschreibung            text,
  p_ort                     text,
  p_beginn                  timestamptz,
  p_ende                    timestamptz,
  p_mit_anmeldung           boolean,
  p_anmeldeschluss          timestamptz,
  p_plaetze                 integer,
  p_begleitpersonen_erlaubt boolean,
  p_gebuehr_cent            integer,
  p_stunden                 numeric,
  p_veroeffentlichen        boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alt          public.veranstaltungen;
  v_id           uuid;
  v_anmeldung    boolean := coalesce(p_mit_anmeldung, false);
  v_gebuehr      integer := nullif(p_gebuehr_cent, 0);
  v_begl         boolean := coalesce(p_mit_anmeldung, false) and coalesce(p_begleitpersonen_erlaubt, false);
  v_titel        text := btrim(coalesce(p_titel, ''));
  v_beschreibung text := nullif(btrim(coalesce(p_beschreibung, '')), '');
  v_ort          text := nullif(btrim(coalesce(p_ort, '')), '');
  v_schluss      timestamptz;
  v_plaetze      integer;
  v_belegt       integer;
begin
  perform private.pruefe_volle_rechte();

  if p_art is null then
    raise exception 'Bitte eine Art wählen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_titel = '' then
    raise exception 'Der Titel ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_titel) > 200 or char_length(v_beschreibung) > 4000 or char_length(v_ort) > 200 then
    raise exception 'Titel, Beschreibung oder Ort sind zu lang.' using errcode = 'invalid_parameter_value';
  end if;
  if p_beginn is null then
    raise exception 'Der Beginn ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if p_ende is not null and p_ende < p_beginn then
    raise exception 'Das Ende liegt vor dem Beginn.' using errcode = 'invalid_parameter_value';
  end if;
  if v_anmeldung and p_anmeldeschluss is not null and p_anmeldeschluss > p_beginn then
    raise exception 'Der Anmeldeschluss liegt nach dem Beginn.' using errcode = 'invalid_parameter_value';
  end if;
  if v_anmeldung and p_plaetze is not null and p_plaetze < 1 then
    raise exception 'Mindestens ein Platz.' using errcode = 'invalid_parameter_value';
  end if;
  if v_gebuehr is not null and (v_gebuehr < 0 or v_gebuehr > 100000) then
    raise exception 'Die Gebühr muss zwischen 0,00 und 1000,00 Euro liegen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not v_anmeldung and v_gebuehr is not null then
    raise exception 'Eine Gebühr gibt es nur mit Anmeldung.' using errcode = 'invalid_parameter_value';
  end if;
  if p_art = 'arbeitseinsatz' and (v_gebuehr is not null or v_begl) then
    raise exception 'Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_stunden is not null and p_art <> 'arbeitseinsatz' then
    raise exception 'Stunden gibt es nur beim Arbeitseinsatz.' using errcode = 'invalid_parameter_value';
  end if;
  if p_stunden is not null and (p_stunden < 0.25 or p_stunden > 24) then
    raise exception 'Die Stundenzahl muss zwischen 0,25 und 24 liegen.'
      using errcode = 'invalid_parameter_value';
  end if;

  v_schluss := case when v_anmeldung then p_anmeldeschluss end;
  v_plaetze := case when v_anmeldung then p_plaetze end;

  if p_id is null then
    insert into public.veranstaltungen (
      art, titel, beschreibung, ort, beginn, ende, mit_anmeldung, anmeldeschluss, plaetze,
      begleitpersonen_erlaubt, gebuehr_cent, stunden, stand, veroeffentlicht_am, angelegt_von
    ) values (
      p_art, v_titel, v_beschreibung, v_ort, p_beginn, p_ende, v_anmeldung, v_schluss, v_plaetze,
      v_begl, v_gebuehr, p_stunden,
      case when coalesce(p_veroeffentlichen, false) then 'veroeffentlicht' else 'entwurf' end::public.veranstaltungsstand,
      case when coalesce(p_veroeffentlichen, false) then now() end,
      private.handelnde_person()
    )
    returning id into v_id;
    return v_id;
  end if;

  select * into v_alt from public.veranstaltungen where id = p_id for update;
  if not found then
    raise exception 'Diese Veranstaltung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_alt.stand = 'abgesagt' then
    raise exception 'Eine abgesagte Veranstaltung lässt sich nicht mehr bearbeiten.'
      using errcode = 'invalid_parameter_value';
  end if;

  if p_art <> v_alt.art and exists (select 1 from public.anmeldungen a where a.veranstaltung_id = p_id) then
    raise exception 'Es gibt schon Anmeldungen. Die Art lässt sich nicht mehr ändern.'
      using errcode = 'invalid_parameter_value';
  end if;

  if exists (select 1 from public.anmeldungen a where a.veranstaltung_id = p_id and a.stand <> 'abgemeldet') then
    -- Nur das Abschalten ist gesperrt. Ein Arbeitseinsatz ohne Anmeldung
    -- bekommt Anmeldungen über arbeitseinsatz_nachtragen und bleibt so.
    if not v_anmeldung and v_alt.mit_anmeldung then
      raise exception 'Es gibt schon Anmeldungen. Die Anmeldung lässt sich nicht mehr abschalten.'
        using errcode = 'invalid_parameter_value';
    end if;
    if not v_begl and exists (
      select 1 from public.anmeldungen a
       where a.veranstaltung_id = p_id and a.stand <> 'abgemeldet' and a.begleitpersonen > 0) then
      raise exception 'Es sind schon Begleitpersonen angemeldet. Begleitpersonen lassen sich nicht mehr verbieten.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  -- Neu: nur, wenn die Zahl der Plätze sinkt. Eine Überbuchung durch die
  -- Verwaltung sperrt sonst jedes weitere Speichern.
  v_belegt := private.veranstaltung_belegt(p_id);
  if v_plaetze is not null and (v_alt.plaetze is null or v_plaetze < v_alt.plaetze) and v_plaetze < v_belegt then
    raise exception 'Es sind schon % Personen angemeldet. Weniger Plätze gehen nicht.', v_belegt
      using errcode = 'invalid_parameter_value';
  end if;

  -- Ist der alte Schluss erreicht, steht die Gebühr fest, auch wenn der Lauf
  -- noch aussteht und auch bei einer bisher kostenlosen Veranstaltung. Der
  -- Schluss steht nur bei einer Veranstaltung mit Gebühr fest; ohne eigenen
  -- Schluss ist es der Beginn (Entscheidungen von Lucas zu PR 226).
  if v_alt.stand = 'veroeffentlicht' and now() >= private.veranstaltung_schluss(v_alt) then
    if coalesce(v_alt.gebuehr_cent, 0) > 0
       and (v_gebuehr is distinct from v_alt.gebuehr_cent
            or coalesce(v_schluss, p_beginn) is distinct from private.veranstaltung_schluss(v_alt)) then
      raise exception 'Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.'
        using errcode = 'invalid_parameter_value';
    end if;
    if v_gebuehr is distinct from v_alt.gebuehr_cent then
      raise exception 'Der Anmeldeschluss ist vorbei. Die Gebühr steht fest.'
        using errcode = 'invalid_parameter_value';
    end if;
  end if;

  update public.veranstaltungen set
    art                     = p_art,
    titel                   = v_titel,
    beschreibung            = v_beschreibung,
    ort                     = v_ort,
    beginn                  = p_beginn,
    ende                    = p_ende,
    mit_anmeldung           = v_anmeldung,
    anmeldeschluss          = v_schluss,
    plaetze                 = v_plaetze,
    begleitpersonen_erlaubt = v_begl,
    gebuehr_cent            = v_gebuehr,
    stunden                 = p_stunden,
    stand = case when coalesce(p_veroeffentlichen, false) and stand = 'entwurf'
                 then 'veroeffentlicht'::public.veranstaltungsstand else stand end,
    veroeffentlicht_am = case when coalesce(p_veroeffentlichen, false) and stand = 'entwurf'
                              then now() else veroeffentlicht_am end
  where id = p_id;

  perform private.veranstaltung_nachruecken(p_id);
  return p_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- S11 Deutsche Anführungszeichen in den Meldungen der Belegungen
--
-- Die Funktionen sind unverändert bis auf „%“ statt "%".
-- ---------------------------------------------------------------------------

create or replace function private.pruefe_mindestbesetzung(p_art public.belegungsarten, p_spieler integer)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_art.mitspieler_pflicht and p_spieler < 2 then
    raise exception 'Für „%“ musst du mindestens einen Mitspieler angeben.', p_art.name
      using errcode = 'invalid_parameter_value';
  end if;
  if p_spieler < p_art.min_spieler then
    raise exception '„%“ braucht mindestens % Spieler.', p_art.name, p_art.min_spieler
      using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

create or replace function public.buchung_anlegen(
  p_platz uuid, p_beginn timestamptz, p_art text,
  p_mitspieler uuid[] default '{}', p_gaeste text[] default '{}',
  p_sucht boolean default false,
  p_lk_von numeric default null, p_lk_bis numeric default null, p_fuer text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich        uuid;
  v_art        public.belegungsarten;
  v_sucht      boolean := coalesce(p_sucht, false);
  v_vorlauf    integer := private.einstellung_zahl('buchung.vorlauf_tage', 7);
  v_ende       timestamptz;
  v_zeit       tstzrange;
  v_mitspieler uuid[];
  v_gaeste     text[];
  v_spieler    integer;
  v_filter     record;
  v_id         uuid;
  v_p          uuid;
  v_g          text;
begin
  perform private.pruefe_darf_buchen();
  v_ich := private.betroffene_person();

  select * into v_art from public.belegungsarten where schluessel = p_art and aktiv;
  if not found then
    raise exception 'Die Buchungsart „%“ gibt es nicht.', p_art using errcode = 'invalid_parameter_value';
  end if;
  if v_art.sorte <> 'buchung' then
    raise exception 'Die Art „%“ ist eine Sperrung und kann nicht regulär gebucht werden.', v_art.name
      using errcode = 'invalid_parameter_value';
  end if;

  perform private.pruefe_platz_aktiv(p_platz);

  v_ende := p_beginn + make_interval(mins => v_art.dauer_minuten);
  v_zeit := tstzrange(p_beginn, v_ende, '[)');
  perform private.pruefe_spielzeit(p_beginn, v_ende);
  if p_beginn > now() + make_interval(days => v_vorlauf) then
    raise exception 'Es kann höchstens % Tage im Voraus gebucht werden.', v_vorlauf
      using errcode = 'invalid_parameter_value';
  end if;

  -- Filter gelten nur mit Suche; ohne Suche leert sie der Trigger ohnehin.
  if v_sucht then
    select * into v_filter from private.suchfilter_pruefen(p_lk_von, p_lk_bis, p_fuer);
  else
    select null::numeric as lk_von, null::numeric as lk_bis, null::public.geschlecht as nur_fuer into v_filter;
  end if;

  if v_ich = any (p_mitspieler) then
    raise exception 'Du bist als Bucher schon dabei und musst dich nicht als Mitspieler eintragen.'
      using errcode = 'invalid_parameter_value';
  end if;
  v_mitspieler := private.mitspieler_pruefen(p_mitspieler);
  v_gaeste := private.gaeste_pruefen(p_gaeste);
  v_spieler := 1 + cardinality(v_mitspieler) + cardinality(v_gaeste);

  -- Wer Mitspieler sucht, darf die Untergrenze noch nicht erfüllen: genau
  -- dafür ist die Suche da. Die Obergrenze gilt trotzdem.
  if not v_sucht then
    perform private.pruefe_mindestbesetzung(v_art, v_spieler);
  end if;
  if v_spieler > v_art.max_spieler then
    raise exception '„%“ erlaubt höchstens % Spieler.', v_art.name, v_art.max_spieler
      using errcode = 'invalid_parameter_value';
  end if;
  if v_sucht and v_spieler >= v_art.max_spieler then
    raise exception 'Die Buchung ist schon voll - dann brauchst du keine Mitspieler zu suchen.'
      using errcode = 'invalid_parameter_value';
  end if;
  -- Mengengrenze (Audit 3.1): Anlegen und Stornieren im Wechsel
  -- benachrichtigt die Mitspieler jedes Mal. Gezählt wird, wer handelt.
  if cardinality(v_mitspieler) > 0 and not private.darf_plaetze() then
    if (select count(*) from private.besetzung_aenderungen a
         where a.geaendert_von = private.handelnde_person() and a.angelegt
           and a.geaendert_am > now() - interval '1 hour') >= 20 then
      raise exception 'Du hast in der letzten Stunde zu viele Buchungen mit Mitspielern angelegt. Bitte versuche es später noch einmal.'
        using errcode = 'check_violation';
    end if;
  end if;

  -- Kontingent: 0 heißt unbegrenzt.
  perform private.pruefe_kontingent(array[v_ich] || v_mitspieler, v_art);

  begin
    insert into public.belegungen
      (platz_id, zeit, sorte, belegungsart_id, person_id, angelegt_von,
       sucht_mitspieler, suche_lk_von, suche_lk_bis, suche_fuer)
    values (p_platz, v_zeit, 'buchung', v_art.id, v_ich, private.handelnde_person(),
            v_sucht, v_filter.lk_von, v_filter.lk_bis, v_filter.nur_fuer)
    returning id into v_id;
  exception when exclusion_violation then
    raise exception 'Dieser Platz ist zu der Zeit bereits belegt.' using errcode = 'exclusion_violation';
  end;

  -- Erst der Platz, dann die Personen: Ist der Platz belegt, ist das die
  -- treffendere Meldung. Die neue Buchung zählt nicht mit.
  perform private.pruefe_spielt_schon(array[v_ich] || v_mitspieler, v_zeit, v_id);

  foreach v_p in array v_mitspieler loop
    insert into public.mitspieler (belegung_id, person_id) values (v_id, v_p);
  end loop;
  foreach v_g in array v_gaeste loop
    insert into public.mitspieler (belegung_id, gast_name) values (v_id, v_g);
  end loop;

  perform private.gastgebuehr_abgleichen(v_id);

  if cardinality(v_mitspieler) > 0 then
    perform private.besetzung_vermerken(v_id, true);
  end if;

  foreach v_p in array v_mitspieler loop
    perform private.belegung_melden(v_id, v_p, 'buchung_eingetragen', 'Du bist als Mitspieler eingetragen',
      format('%s hat dich für %s eingetragen.', private.person_name(v_ich), private.belegung_text(v_id)));
  end loop;

  return v_id;
end;
$$;

create or replace function public.buchung_suche_setzen(
  p_id uuid, p_sucht boolean,
  p_lk_von numeric default null, p_lk_bis numeric default null, p_fuer text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b       public.belegungen;
  v_art     public.belegungsarten;
  v_besetzt integer;
  v_filter  record;
begin
  perform private.pruefe_darf_buchen();

  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.sorte <> 'buchung' then
    raise exception 'Eine Sperrung sucht keine Mitspieler.' using errcode = 'invalid_parameter_value';
  end if;
  if v_b.person_id is distinct from private.betroffene_person() and not private.darf_plaetze() then
    raise exception 'Nur der Bucher kann Mitspieler suchen.' using errcode = 'insufficient_privilege';
  end if;
  if v_b.storniert_am is not null then
    raise exception 'Diese Buchung ist storniert.' using errcode = 'check_violation';
  end if;
  if lower(v_b.zeit) <= now() then
    raise exception 'Die Spielzeit hat bereits begonnen.' using errcode = 'check_violation';
  end if;

  select * into v_art from public.belegungsarten where id = v_b.belegungsart_id;
  select 1 + count(*)::integer into v_besetzt from public.mitspieler m where m.belegung_id = p_id;

  if coalesce(p_sucht, false) then
    select * into v_filter from private.suchfilter_pruefen(p_lk_von, p_lk_bis, p_fuer);
    if v_besetzt >= v_art.max_spieler then
      raise exception 'Die Buchung ist voll - es ist kein Platz mehr frei.' using errcode = 'check_violation';
    end if;
    update public.belegungen
       set sucht_mitspieler = true,
           suche_lk_von = v_filter.lk_von,
           suche_lk_bis = v_filter.lk_bis,
           suche_fuer = v_filter.nur_fuer
     where id = p_id;
  else
    if v_besetzt < greatest(v_art.min_spieler, case when v_art.mitspieler_pflicht then 2 else 1 end) then
      raise exception 'Ohne Suche braucht „%“ mindestens % Spieler. Trage Mitspieler ein oder storniere die Buchung.',
        v_art.name, greatest(v_art.min_spieler, case when v_art.mitspieler_pflicht then 2 else 1 end)
        using errcode = 'check_violation';
    end if;
    -- Die Filter leert der Trigger.
    update public.belegungen set sucht_mitspieler = false where id = p_id;
  end if;
end;
$$;

create or replace function public.buchung_mitspieler_setzen(
  p_id uuid, p_mitspieler uuid[] default '{}', p_gaeste text[] default '{}'
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich      uuid;
  v_b        public.belegungen;
  v_art      public.belegungsarten;
  v_liste    uuid[] := array_remove(coalesce(p_mitspieler, '{}'::uuid[]), null);
  v_gaeste   text[];
  v_spieler  integer;
  v_vorher   uuid[];
  v_neu      uuid[];
  v_weg      uuid[];
  v_text     text;
  v_p        uuid;
  v_g        text;
begin
  perform private.pruefe_darf_buchen();
  v_ich := private.betroffene_person();

  -- Gesperrt wie in buchung_mitspielen: Die Besetzung wird gelesen, gelöscht
  -- und neu geschrieben, dazwischen darf niemand beitreten (B6).
  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.sorte <> 'buchung' then
    raise exception 'Eine Sperrung hat keine Mitspieler.' using errcode = 'invalid_parameter_value';
  end if;
  if v_b.storniert_am is not null then
    raise exception 'Diese Buchung ist storniert.' using errcode = 'check_violation';
  end if;
  if v_b.person_id is distinct from v_ich and not private.darf_plaetze() then
    raise exception 'Du kannst nur deine eigenen Buchungen ändern.' using errcode = 'insufficient_privilege';
  end if;
  -- Prüfung 2 aus 4.1. Nach Spielbeginn nicht mehr: Der Vorstand berichtigt
  -- dann noch die Besetzung, auch wenn der Platz inzwischen stillgelegt ist.
  if lower(v_b.zeit) > now() then
    perform private.pruefe_platz_aktiv(v_b.platz_id);
  end if;
  -- Nach Spielbeginn hängen an der Besetzung Gastgebühren, die feststehen.
  -- Sie zu ändern ist Finanzsache und volle Rechte vorbehalten (Audit 3.5).
  if lower(v_b.zeit) <= now() and not private.hat_volle_rechte() then
    if private.darf_plaetze() then
      raise exception 'Nach Spielbeginn ändern nur Vorstand und App Admins die Besetzung.'
        using errcode = 'insufficient_privilege';
    end if;
    raise exception 'Die Spielzeit hat bereits begonnen.' using errcode = 'check_violation';
  end if;

  select * into v_art from public.belegungsarten where id = v_b.belegungsart_id;
  v_gaeste := private.gaeste_pruefen(p_gaeste);
  v_spieler := 1 + cardinality(v_liste) + cardinality(v_gaeste);

  -- Solange Mitspieler gesucht werden, darf die Buchung unterbesetzt sein.
  if not v_b.sucht_mitspieler then
    perform private.pruefe_mindestbesetzung(v_art, v_spieler);
  end if;
  if v_spieler > v_art.max_spieler then
    raise exception '„%“ erlaubt höchstens % Spieler.', v_art.name, v_art.max_spieler
      using errcode = 'invalid_parameter_value';
  end if;
  if v_b.person_id = any (v_liste) then
    raise exception 'Der Bucher ist schon dabei und muss nicht als Mitspieler eingetragen werden.'
      using errcode = 'invalid_parameter_value';
  end if;

  select coalesce(array_agg(m.person_id), '{}') into v_vorher
  from public.mitspieler m where m.belegung_id = p_id and m.person_id is not null;

  v_neu := array(select distinct x from unnest(v_liste) x where not (x = any (v_vorher)));
  v_weg := array(select x from unnest(v_vorher) x where not (x = any (v_liste)));

  -- Doppelte Einträge fallen in jedem Fall auf; Mitglied sein müssen nur die,
  -- die neu dazukommen.
  select x into v_p from unnest(v_liste) x group by x having count(*) > 1 limit 1;
  if v_p is not null then
    raise exception '% steht doppelt in der Liste.', private.person_name(v_p)
      using errcode = 'invalid_parameter_value';
  end if;
  perform private.mitspieler_pruefen(v_neu);

  -- Mengengrenze (Audit 3.1): jede Änderung benachrichtigt andere.
  if (cardinality(v_neu) > 0 or cardinality(v_weg) > 0) and not private.hat_volle_rechte() then
    if (select count(*) from private.besetzung_aenderungen a
         where a.belegung_id = p_id and a.geaendert_am > now() - interval '1 hour') >= 20 then
      raise exception 'Die Mitspieler dieser Buchung wurden in der letzten Stunde zu oft geändert. Bitte versuche es später noch einmal.'
        using errcode = 'check_violation';
    end if;
  end if;

  perform private.pruefe_kontingent(v_neu, v_art);
  -- Nur wer neu dazukommt, wird auf Doppelbelegung geprüft.
  perform private.pruefe_spielt_schon(v_neu, v_b.zeit, p_id);

  delete from public.mitspieler where belegung_id = p_id;
  foreach v_p in array v_liste loop
    insert into public.mitspieler (belegung_id, person_id) values (p_id, v_p);
  end loop;
  foreach v_g in array v_gaeste loop
    insert into public.mitspieler (belegung_id, gast_name) values (p_id, v_g);
  end loop;

  -- Die Gebühr trägt immer der Bucher, auch wenn die Verwaltung die
  -- Besetzung ändert.
  perform private.gastgebuehr_abgleichen(p_id);

  -- Voll ist voll: Die Buchung verschwindet aus den offenen Spielen.
  if v_b.sucht_mitspieler and v_spieler >= v_art.max_spieler then
    update public.belegungen set sucht_mitspieler = false where id = p_id;
  end if;

  if cardinality(v_neu) > 0 or cardinality(v_weg) > 0 then
    perform private.besetzung_vermerken(p_id, false);
  end if;

  v_text := private.belegung_text(p_id);
  foreach v_p in array v_neu loop
    continue when v_p = v_ich;
    perform private.belegung_melden(p_id, v_p, 'buchung_eingetragen', 'Du bist als Mitspieler eingetragen',
      format('%s hat dich für %s eingetragen.', private.person_name(v_ich), v_text));
  end loop;
  foreach v_p in array v_weg loop
    continue when v_p = v_ich;
    perform private.belegung_melden(p_id, v_p, 'buchung_ausgetragen', 'Du bist nicht mehr dabei',
      format('%s hat dich von %s ausgetragen.', private.person_name(v_ich), v_text));
  end loop;
end;
$$;

create or replace function private.sperrart(p_schluessel text)
returns public.belegungsarten
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_art public.belegungsarten;
begin
  select * into v_art from public.belegungsarten where schluessel = p_schluessel and aktiv;
  if not found then
    raise exception 'Die Buchungsart „%“ gibt es nicht.', p_schluessel using errcode = 'invalid_parameter_value';
  end if;
  if v_art.sorte <> 'sperrung' then
    raise exception '„%“ ist keine Art für Sperrungen.', v_art.name using errcode = 'invalid_parameter_value';
  end if;
  return v_art;
end;
$$;

-- ---------------------------------------------------------------------------
-- S12a Gesperrte Personen im Stand der Anmeldung
-- ---------------------------------------------------------------------------

/** Stand der Anmeldung einer Person, mit Grund, wenn sie keinen Zugang bekommen kann. */
create or replace function public.anmeldung_stand(p_person_id uuid)
returns table (
  hat_zugang boolean, email text, eingeladen_am timestamptz, gesperrt_am timestamptz,
  letzte_anmeldung timestamptz, volle_rechte boolean, grund text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Anmeldedienst.' using errcode = 'insufficient_privilege';
  end if;

  return query
    select p.auth_user_id is not null,
           p.email::text,
           p.eingeladen_am,
           p.gesperrt_am,
           u.last_sign_in_at,
           -- Wie hat_volle_rechte(): Rolle und laufende Mitgliedschaft.
           exists (select 1 from public.rollen r
                    where r.person_id = p.id and r.rolle in ('vorstand', 'app_admin'))
             and private.mitgliedschaft_am(p.id) is not null,
           case
             when p.geloescht_am is not null then 'Gelöschte Konten bekommen keinen Zugang.'
             when p.gesperrt_am is not null then 'Diese Person ist gesperrt.'
             when p.email is null then 'Ohne E-Mail-Adresse gibt es keinen Zugang.'
           end
    from public.personen p
    left join auth.users u on u.id = p.auth_user_id
    where p.id = p_person_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- S12b Akte ohne import_hinweise
-- ---------------------------------------------------------------------------

/**
 * Die Akte einer Person: Stammdaten, Mitgliedschaften, Rollen, Vertretungen.
 * Ohne altdaten und import_hinweise, wie der Spalten-Grant der Tabellen;
 * die notizen der Mitgliedschaften bleiben.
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
    'minderjaehrig', private.ist_minderjaehrig(v_p.id),
    'mitglied', private.ist_mitglied(v_p.id),
    'mitgliedschaften', coalesce((
        select jsonb_agg(to_jsonb(m) - 'altdaten' - 'import_hinweise' order by m.beginn desc)
        from public.mitgliedschaften m where m.person_id = v_p.id), '[]'::jsonb),
    'rollen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'rolle', r.rolle, 'erteilt_am', r.erteilt_am, 'erteilt_von', r.erteilt_von)
               order by r.rolle)
        from public.rollen r where r.person_id = v_p.id), '[]'::jsonb),
    'vertretungen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', v.id,
                 'vertreter_id', v.vertreter_id,
                 'vertreter_name', private.person_name(v.vertreter_id),
                 'vertretene_id', v.vertretene_id,
                 'vertretene_name', private.person_name(v.vertretene_id),
                 'art', v.art,
                 'gueltig_bis', v.gueltig_bis,
                 'beendet_am', v.beendet_am,
                 'gueltig', v.beendet_am is null and private.heute() < v.gueltig_bis)
               order by v.angelegt_am desc)
        from public.vertretungen v
        where v.vertreter_id = v_p.id or v.vertretene_id = v_p.id), '[]'::jsonb));
end;
$$;
