-- ===========================================================================
-- Umbau Paket 3: Beitragsgemeinschaft und Schlüsselpfand
--
-- Spezifikation: docs/umbau/03-beitraege.md, Abschnitte 5 und 7.
--
--   Gemeinschaft  beitragsgemeinschaft_bilden, beitragsgemeinschaft_aufloesen,
--                 private.beitragsgemeinschaft_aufloesen
--   Schlüssel     schluessel_setzen, pfand_erledigen, pfand_hinweise,
--                 private.pfand_zurueck
--   Austritt      private.austritt_vollziehen, ersetzt per create or replace.
--                 Paket 2 bleibt unverändert (Rollen, Nachricht,
--                 austritt_vollzogen_am); Paket 3 ergänzt:
--                   - die Beitragszuordnungen enden mit der Mitgliedschaft
--                     (gueltig_bis ist dann ihr Ende, Spezifikation 2.4)
--                   - eine Beitragsgemeinschaft löst sich zum Ende auf (5.2)
--                   - steht der Schlüssel auf ja, entsteht der Hinweis zum
--                     Pfand oder die offene Pfandforderung wird storniert (7)
--
-- private.austritt_vollziehen bleibt die ERWEITERUNGSSTELLE für die Pakete 5
-- und 7.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 5. Beitragsgemeinschaft (Paar)
-- ---------------------------------------------------------------------------

/**
 * Löst eine Beitragsgemeinschaft zu p_tag auf (Spezifikation 5.2).
 *
 *   1. aufgeloest_am setzen, beitragsgemeinschaft_id bei allen leeren
 *   2. Für jede Mitgliedschaft, die am ersten 01.01. nach p_tag noch läuft
 *      oder dann erst beginnt: Die Paar-Zuordnung endet am 31.12. davor, ab
 *      dem 01.01. gilt die Nachfolge der Art. Eine geplante spätere
 *      Paar-Zuordnung entfällt; eine andere Art, die der Vorstand schon für
 *      den 01.01. geplant hat, bleibt.
 *   3. Nachricht an die verbleibenden Personen und an alle mit vollen
 *      Rechten, mit dem neuen Beitrag ab dem 01.01.
 */
create function private.beitragsgemeinschaft_aufloesen(p_id uuid, p_tag date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_g        public.beitragsgemeinschaften;
  v_jan      date := make_date(extract(year from p_tag)::integer + 1, 1, 1);
  v_m        public.mitgliedschaften;
  v_ids      uuid[];
  v_z        public.beitragszuordnungen;
  v_art      public.beitragsarten;
  v_neu      uuid;
  v_betrag   integer;
  v_text     text;
  v_namen    text;
begin
  select * into v_g from public.beitragsgemeinschaften where id = p_id for update;
  if not found or v_g.aufgeloest_am is not null then
    return;
  end if;

  -- 1.
  update public.beitragsgemeinschaften set aufgeloest_am = now() where id = p_id;
  select array_agg(m.id order by m.beginn) into v_ids
  from public.mitgliedschaften m where m.beitragsgemeinschaft_id = p_id;
  update public.mitgliedschaften set beitragsgemeinschaft_id = null where beitragsgemeinschaft_id = p_id;

  select string_agg(private.person_name(m.person_id), ' und ' order by m.beginn) into v_namen
  from public.mitgliedschaften m where m.id = any (coalesce(v_ids, '{}'));

  -- 2. und 3.
  for v_m in
    select * from public.mitgliedschaften m
    where m.id = any (coalesce(v_ids, '{}'))
      and (m.ende is null or m.ende >= v_jan)
    order by m.beginn
  loop
    v_neu := null;

    -- Paar-Beiträge ab dem Jahr von v_jan sind falsch, wenn der Lauf sie
    -- schon erzeugt hat (Austritt rückwirkend eingetragen). Storno; der
    -- nächste Lauf erzeugt die Nachfolge.
    perform private.forderung_stornieren(f.id, 'Beitragsgemeinschaft aufgelöst')
    from public.forderungen f
    join public.beitragszuordnungen z on z.id = f.beitragszuordnung_id
    join public.beitragsarten a on a.id = z.beitragsart_id
    where z.mitgliedschaft_id = v_m.id and a.gemeinschaft <> 'keine'
      and f.art = 'beitrag' and f.storniert_am is null and f.zeitraum ~ '^[0-9]{4}$'
      and f.zeitraum::integer >= extract(year from v_jan)::integer
      and not private.forderung_bezahlt(f.id);

    -- Geplante Paar-Zuordnungen ab dem 01.01.: die erste der Mitgliedschaft
    -- (Beginn ab dem 01.01.) bekommt die Nachfolge, spätere entfallen.
    for v_z in
      select z.* from public.beitragszuordnungen z
      join public.beitragsarten a on a.id = z.beitragsart_id
      where z.mitgliedschaft_id = v_m.id and z.gueltig_ab >= v_jan and a.gemeinschaft <> 'keine'
      order by z.gueltig_ab
    loop
      select * into v_art from public.beitragsarten where id = v_z.beitragsart_id;
      if v_z.gueltig_ab = v_m.beginn then
        update public.beitragszuordnungen
           set beitragsart_id = v_art.nachfolge_id, berechnet_bis = null,
               hinweis = 'Beitragsgemeinschaft aufgelöst'
         where id = v_z.id;
        v_neu := v_z.id;
      else
        delete from public.beitragszuordnungen where id = v_z.id;
      end if;
    end loop;

    -- Die Paar-Zuordnung, die am 31.12. davor gilt, endet dort.
    select * into v_z from public.beitragszuordnungen
     where id = private.zuordnung_am(v_m.id, v_jan - 1) for update;
    if v_z.id is not null then
      select * into v_art from public.beitragsarten where id = v_z.beitragsart_id;
      if v_art.gemeinschaft <> 'keine' then
        update public.beitragszuordnungen set gueltig_bis = v_jan - 1 where id = v_z.id;
        if not exists (select 1 from public.beitragszuordnungen z
                        where z.mitgliedschaft_id = v_m.id and z.gueltig_ab = v_jan) then
          insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, hinweis, angelegt_von)
          values (v_m.id, v_art.nachfolge_id, v_jan, 'Beitragsgemeinschaft aufgelöst', private.handelnde_person())
          returning id into v_neu;
        end if;
      elsif v_z.gueltig_bis is not null
            and not exists (select 1 from public.beitragszuordnungen z
                             where z.mitgliedschaft_id = v_m.id and z.gueltig_ab > v_z.gueltig_ab) then
        -- Die Gemeinschaft sollte erst an einem späteren 01.01. gelten und
        -- ist schon vorher aufgelöst: Die bisherige Art gilt wieder bis auf
        -- Weiteres.
        update public.beitragszuordnungen set gueltig_bis = v_m.ende where id = v_z.id;
        v_neu := v_z.id;
      end if;
    end if;

    v_neu := coalesce(v_neu, private.zuordnung_am(v_m.id, greatest(v_jan, v_m.beginn)));
    if v_neu is not null then
      select b.betrag_cent into v_betrag from private.beitrag_berechnen(v_neu, greatest(v_jan, v_m.beginn)) b;
      v_text := format('Die Beitragsgemeinschaft von %s ist aufgelöst. Ab dem %s gilt für %s die Beitragsart %s, %s im Jahr.',
        v_namen, to_char(greatest(v_jan, v_m.beginn), 'DD.MM.YYYY'), private.person_name(v_m.person_id),
        (select a.name from public.beitragsarten a join public.beitragszuordnungen z on z.beitragsart_id = a.id
          where z.id = v_neu),
        coalesce(private.euro(v_betrag), 'Preis noch offen'));
    else
      v_text := format('Die Beitragsgemeinschaft von %s ist aufgelöst. Für %s ist noch keine Beitragsart zugeordnet.',
        v_namen, private.person_name(v_m.person_id));
    end if;

    perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'beitragsgemeinschaft_aufgeloest',
      'Beitragsgemeinschaft aufgelöst', v_text);
    perform private.verwaltung_benachrichtigen(v_m.person_id, 'beitragsgemeinschaft_aufgeloest',
      'Beitragsgemeinschaft aufgelöst', v_text);
  end loop;
end;
$$;

/**
 * Bildet eine Beitragsgemeinschaft der Art paar aus zwei Mitgliedschaften
 * verschiedener Personen (Spezifikation 5.1). Beide bekommen die Paar-Art:
 * als erste Zuordnung ab Beginn, sonst als Wechsel zum nächsten 01.01.
 * (p_angaben.ab, hinweis, korrektur wie bei beitragsart_zuordnen).
 */
create function public.beitragsgemeinschaft_bilden(
  p_mitgliedschaft_a uuid, p_mitgliedschaft_b uuid, p_beitragsart_id uuid, p_angaben jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a   public.mitgliedschaften;
  v_b   public.mitgliedschaften;
  v_art public.beitragsarten;
  v_id  uuid;
  v_ab  date;
begin
  perform private.pruefe_volle_rechte();

  -- In fester Reihenfolge sperren, damit sich zwei Aufrufe nicht verhaken.
  perform 1 from public.mitgliedschaften m
   where m.id in (p_mitgliedschaft_a, p_mitgliedschaft_b) order by m.id for update;
  select * into v_a from public.mitgliedschaften where id = p_mitgliedschaft_a;
  select * into v_b from public.mitgliedschaften where id = p_mitgliedschaft_b;
  if v_a.id is null or v_b.id is null then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_a.id = v_b.id or v_a.person_id = v_b.person_id then
    raise exception 'Eine Beitragsgemeinschaft bilden zwei verschiedene Personen.' using errcode = 'check_violation';
  end if;
  if v_a.ende < private.heute() or v_b.ende < private.heute() then
    raise exception 'Die Mitgliedschaft ist beendet.' using errcode = 'check_violation';
  end if;
  if v_a.beitragsgemeinschaft_id is not null or v_b.beitragsgemeinschaft_id is not null then
    raise exception 'Eine der Mitgliedschaften ist schon in einer Beitragsgemeinschaft.' using errcode = 'check_violation';
  end if;

  select * into v_art from public.beitragsarten where id = p_beitragsart_id;
  if not found or not v_art.aktiv then
    raise exception 'Diese Beitragsart gibt es nicht oder sie ist stillgelegt.' using errcode = 'check_violation';
  end if;
  if v_art.gemeinschaft <> 'paar' then
    raise exception 'Für eine Beitragsgemeinschaft braucht es eine Beitragsart für Paare.' using errcode = 'check_violation';
  end if;

  insert into public.beitragsgemeinschaften (art, angelegt_von)
  values ('paar', private.handelnde_person())
  returning id into v_id;

  update public.mitgliedschaften set beitragsgemeinschaft_id = v_id where id in (v_a.id, v_b.id);

  perform private.zuordnung_setzen(v_a.id, p_beitragsart_id, p_angaben, true);
  perform private.zuordnung_setzen(v_b.id, p_beitragsart_id, p_angaben, true);

  for v_a in select * from public.mitgliedschaften m where m.beitragsgemeinschaft_id = v_id loop
    select z.gueltig_ab into v_ab from public.beitragszuordnungen z
     where z.mitgliedschaft_id = v_a.id and z.beitragsart_id = p_beitragsart_id
     order by z.gueltig_ab desc limit 1;
    perform private.benachrichtigen(v_a.person_id, v_a.person_id, 'beitragsgemeinschaft',
      'Beitragsgemeinschaft',
      format('Du bist mit %s in einer Beitragsgemeinschaft. Ab dem %s gilt die Beitragsart %s.',
        private.person_name((select m.person_id from public.mitgliedschaften m
                              where m.beitragsgemeinschaft_id = v_id and m.id <> v_a.id)),
        to_char(v_ab, 'DD.MM.YYYY'), v_art.name));
  end loop;

  return v_id;
end;
$$;

/** Löst eine Beitragsgemeinschaft heute auf (Spezifikation 5.1). */
create function public.beitragsgemeinschaft_aufloesen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_g public.beitragsgemeinschaften;
begin
  perform private.pruefe_volle_rechte();

  select * into v_g from public.beitragsgemeinschaften where id = p_id;
  if not found then
    raise exception 'Diese Beitragsgemeinschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_g.aufgeloest_am is not null then
    raise exception 'Diese Beitragsgemeinschaft ist schon aufgelöst.' using errcode = 'check_violation';
  end if;

  perform private.beitragsgemeinschaft_aufloesen(p_id, private.heute());
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Schlüssel und Schlüsselpfand
-- ---------------------------------------------------------------------------

/**
 * Der Schlüssel ist zurück oder die Mitgliedschaft endet: Ist die letzte
 * Pfandforderung nicht bezahlt, wird sie storniert und es gibt keinen
 * Hinweis. Ist sie bezahlt oder gab es keine, entsteht der Hinweis
 * (pfand_rueckgabe_am). Liefert true, wenn ein Hinweis entstanden ist.
 */
create function private.pfand_zurueck(p_mitgliedschaft uuid, p_grund text, p_austritt boolean default false)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f public.forderungen;
begin
  select * into v_f from public.forderungen f
   where f.mitgliedschaft_id = p_mitgliedschaft and f.art = 'schluesselpfand' and f.storniert_am is null
   order by f.angelegt_am desc
   limit 1;

  if v_f.id is not null and not private.forderung_bezahlt(v_f.id) then
    perform private.forderung_stornieren(v_f.id, p_grund);
    v_f := null;
  end if;

  -- Bezahltes Pfand oder Pfand vor der App: Hinweis zurückzahlen. Beim
  -- Austritt immer ein Hinweis; ohne zurückzuzahlendes Pfand heißt er
  -- "Schlüssel zurückfordern" (pfand_hinweise).
  if v_f.id is null and not p_austritt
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
 *         Forderung: Das Pfand bleibt beim Verein.
 *   nein  Rückgabe ohne Austritt: unbezahltes Pfand stornieren, kein
 *         Hinweis; bezahltes Pfand ergibt den Hinweis "Pfand zurückzahlen".
 *         Altbestand (pfand_vor_app): Hinweis "zurückzahlen" in Höhe der
 *         Einstellung.
 */
create function public.schluessel_setzen(p_mitgliedschaft_id uuid, p_schluessel boolean, p_ohne_forderung boolean default false)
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
    if v_m.pfand_rueckgabe_am is not null and v_m.pfand_erledigt_am is null then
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
 * beendeter Mitgliedschaft.
 */
create function public.pfand_erledigen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.pfand_rueckgabe_am is null or v_m.pfand_erledigt_am is not null then
    raise exception 'Zu dieser Mitgliedschaft gibt es keinen offenen Hinweis zum Pfand.' using errcode = 'check_violation';
  end if;

  update public.mitgliedschaften set pfand_erledigt_am = now(), schluessel = false, pfand_vor_app = false
   where id = v_m.id;
end;
$$;

/**
 * Offene Hinweise zum Pfand: Person, Mitgliedsnummer, Art, Betrag, Zahler,
 * seit wann.
 *
 *   zurueckzahlen   es gibt eine bezahlte, nicht stornierte Pfandforderung
 *                   (Betrag ist ihr Betrag) oder das Pfand ist vor der App
 *                   bezahlt (pfand_vor_app, Betrag aus schluessel.pfand_cent)
 *   zurueckfordern  Pfand gefordert, nie bezahlt, storniert: Betrag 0; der
 *                   Schlüssel ist noch draußen
 */
create function public.pfand_hinweise()
returns table (
  mitgliedschaft_id uuid, person_id uuid, name text, nummer text, art text, betrag_cent integer,
  zahler_id uuid, zahler_name text, seit date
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
           coalesce(m.zahler_id, m.person_id),
           private.person_name(coalesce(m.zahler_id, m.person_id)),
           m.pfand_rueckgabe_am
    from public.mitgliedschaften m
    left join lateral (
      select x.id, x.betrag_cent from public.forderungen x
       where x.mitgliedschaft_id = m.id and x.art = 'schluesselpfand' and x.storniert_am is null
         and private.forderung_bezahlt(x.id)
       order by x.angelegt_am desc limit 1) f on true
    where m.pfand_rueckgabe_am is not null and m.pfand_erledigt_am is null
    order by m.pfand_rueckgabe_am, m.nummer;
end;
$$;

-- ---------------------------------------------------------------------------
-- Austritt (Paket 2, 7.3), ergänzt
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Die einzige Stelle, die einen Austritt abarbeitet.
 *
 * Paket 2: Rollen löschen, Nachricht an die Person, austritt_vollzogen_am.
 * Paket 3: Beitragszuordnungen enden mit der Mitgliedschaft, eine
 * Beitragsgemeinschaft löst sich zum Ende auf (der Partner zahlt ab dem
 * nächsten 01.01. die Nachfolge), und steht der Schlüssel auf ja, entsteht
 * immer der Hinweis zum Pfand (zurückzahlen oder zurückfordern), eine
 * unbezahlte Pfandforderung wird storniert; der Schlüssel bleibt bis zum
 * Abhaken auf ja.
 *
 * Später ergänzen hier: künftige Belegungen und Mitspielerplätze absagen
 * (Paket 5), Anmeldungen und Wartelistenplätze (Paket 7).
 *
 * Der Austritt sperrt nicht, löscht keine Anmeldung, widerruft kein Mandat
 * und beendet weder Vertretungen noch die Rolle als Zahler.
 */
create or replace function private.austritt_vollziehen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
begin
  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found or v_m.austritt_vollzogen_am is not null then
    return;
  end if;

  delete from public.rollen r where r.person_id = v_m.person_id;

  -- Paket 3: Beitragsgemeinschaft zum Ende der Mitgliedschaft auflösen.
  if v_m.beitragsgemeinschaft_id is not null and v_m.ende is not null then
    perform private.beitragsgemeinschaft_aufloesen(v_m.beitragsgemeinschaft_id, v_m.ende);
  end if;

  -- Paket 3: Die Zuordnungen enden mit der Mitgliedschaft. Was erst danach
  -- beginnen sollte, entfällt. Beiträge für Jahre nach dem Ende, die der
  -- Lauf schon erzeugt hat (Ende rückwirkend eingetragen), werden storniert.
  if v_m.ende is not null then
    perform private.forderung_stornieren(f.id, 'Austritt')
    from public.forderungen f
    where f.mitgliedschaft_id = v_m.id and f.art = 'beitrag' and f.storniert_am is null
      and f.zeitraum ~ '^[0-9]{4}$' and f.zeitraum::integer > extract(year from v_m.ende)::integer
      and not private.forderung_bezahlt(f.id);
    delete from public.beitragszuordnungen z
     where z.mitgliedschaft_id = v_m.id and z.gueltig_ab > v_m.ende;
    update public.beitragszuordnungen z set gueltig_bis = v_m.ende
     where z.mitgliedschaft_id = v_m.id and (z.gueltig_bis is null or z.gueltig_bis > v_m.ende);
  end if;

  -- Paket 3: Schlüssel. Er bleibt bis zum Abhaken auf ja.
  if v_m.schluessel then
    perform private.pfand_zurueck(v_m.id, 'Austritt', true);
  end if;

  -- Nur bei frischen Austritten eine Nachricht. Liegt das Ende lange zurück
  -- (Altdaten, nachgetragenes Ende), wird still vollzogen.
  if v_m.ende >= private.heute() - 7 then
    perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'austritt', 'Mitgliedschaft beendet',
      format('Deine Mitgliedschaft endete am %s. Dein Konto bleibt: Deine Daten und deine Abrechnung erreichst du weiter.',
             to_char(v_m.ende, 'DD.MM.YYYY')));
  end if;

  update public.mitgliedschaften set austritt_vollzogen_am = now() where id = v_m.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.beitragsgemeinschaft_bilden(uuid, uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.beitragsgemeinschaft_aufloesen(uuid) from public, anon, authenticated;
revoke execute on function public.schluessel_setzen(uuid, boolean, boolean) from public, anon, authenticated;
revoke execute on function public.pfand_erledigen(uuid) from public, anon, authenticated;
revoke execute on function public.pfand_hinweise() from public, anon, authenticated;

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

grant execute on function public.beitragsgemeinschaft_bilden(uuid, uuid, uuid, jsonb) to authenticated;
grant execute on function public.beitragsgemeinschaft_aufloesen(uuid) to authenticated;
grant execute on function public.schluessel_setzen(uuid, boolean, boolean) to authenticated;
grant execute on function public.pfand_erledigen(uuid) to authenticated;
grant execute on function public.pfand_hinweise() to authenticated;
