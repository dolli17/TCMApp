-- ===========================================================================
-- Umbau Paket 5: Buchen und Gastgebühr
--
-- Spezifikation: docs/umbau/05-belegungen.md, Abschnitte 4 und 7.
--
--   Buchen        buchung_anlegen (create_booking), buchung_stornieren
--                 (cancel_booking, nur Buchungen), buchung_austragen
--                 (leave_booking), buchung_mitspielen (join_booking),
--                 buchung_suche_setzen (set_partner_wanted),
--                 buchung_mitspieler_setzen (update_booking_players)
--   Lesen         mein_kontingent (my_booking_quota), meine_buchungen
--                 (my_bookings), offene_spiele (open_matches), tagesplan
--                 (day_schedule), buchungsregeln (booking_settings, auch
--                 für die Theke)
--   Gastgebühr    entsteht erst mit Spielbeginn (Entscheidung vom
--                 09.12.2026): der Lauf private.gastgebuehren_erzeugen
--                 (pg_cron 'gastgebuehren', alle 15 Minuten) erzeugt sie
--                 einmal je Buchung; private.gastgebuehren_anlegen legt sie
--                 an. private.gastgebuehr_abgleichen ersetzt per create or
--                 replace die Erweiterungsstelle aus 20270101001600_plaetze.sql
--                 und berichtigt danach nur mit vollen Rechten. Zusammen
--                 ersetzen sie sync_guest_charges, waive_guest_charges und
--                 gastgebuehr_entfallen.
--
-- Alle RPCs handeln für die betroffene Person (private.betroffene_person):
-- Ein Elternteil bucht über den Umschalter für sein Kind, Bucher ist dann das
-- Kind. Jede RPC prüft zuerst private.pruefe_mitglied(), jede ändernde sperrt
-- die Zeile der Belegung, bevor sie prüft.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 7. Gastgebühr
--
-- Entscheidung von Lucas vom 09.12.2026: Die Gastgebühr entsteht erst mit
-- Spielbeginn. Bis dahin kann sich die Besetzung ändern und die Buchung
-- storniert werden; entsteht die Forderung erst danach, steckt vor
-- Spielbeginn keine Gebühr in einer Bankdatei, die wieder weg müsste.
--
--   private.gastgebuehren_erzeugen   der Lauf (pg_cron alle 15 Minuten),
--                                    einmal je Buchung (gastgebuehr_am)
--   private.gastgebuehr_abgleichen   danach die Berichtigung durch volle
--                                    Rechte; vorher ohne Wirkung
-- ---------------------------------------------------------------------------

/**
 * Legt p_anzahl Gastgebühren für eine Buchung an: für den Bucher und seine
 * Mitgliedschaft vom Spieltag, fällig am Spieltag, mit dem Termin in der
 * Bezeichnung, Betrag aus der Einstellung von jetzt. Bei Gebühr 0 keine.
 * Der Aufrufer hält die Zeile der Belegung gesperrt.
 */
create function private.gastgebuehren_anlegen(p_belegung uuid, p_anzahl integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b       public.belegungen;
  v_gebuehr integer := private.einstellung_zahl('buchung.gastgebuehr_cent', 1000);
  v_tag     date;
  v_text    text;
  v_mitgl   uuid;
  v_id      uuid;
begin
  if coalesce(p_anzahl, 0) <= 0 or v_gebuehr <= 0 then
    return;
  end if;
  select * into v_b from public.belegungen where id = p_belegung;
  v_tag := (lower(v_b.zeit) at time zone 'Europe/Berlin')::date;
  v_text := 'Gastgebühr ' || private.belegung_text(p_belegung);
  -- Die Mitgliedschaft vom Spieltag, auch wenn die Person inzwischen
  -- ausgetreten ist.
  v_mitgl := private.mitgliedschaft_am(v_b.person_id, v_tag);
  for i in 1 .. p_anzahl loop
    v_id := private.forderung_anlegen(v_b.person_id, v_mitgl, 'gastgebuehr', v_gebuehr, v_text, null, v_tag);
    update public.forderungen set belegung_id = p_belegung where id = v_id;
  end loop;
end;
$$;

/**
 * Der Lauf (pg_cron alle 15 Minuten). Für jede geltende Buchung, die
 * begonnen hat und noch nicht erfasst ist: je Gast eine Forderung, dann
 * gastgebuehr_am setzen, auch ohne Gäste und bei Gebühr 0. Einmal je
 * Buchung: Eine vom Vorstand stornierte Gebühr entsteht nicht neu.
 *
 * Eine Buchung, deren Zeile gerade jemand ändert, überspringt er; der
 * nächste Lauf nimmt sie. Jede Buchung in einem eigenen Ausnahmeblock:
 * Scheitert eine, bekommt die Verwaltung lauf_gescheitert, die übrigen
 * laufen. Liefert die Zahl der erfassten Buchungen.
 */
create function private.gastgebuehren_erzeugen()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     uuid;
  v_gaeste integer;
  v_zahl   integer := 0;
  v_text   text;
begin
  -- Zwei Läufe gleichzeitig: der zweite wartet.
  perform pg_advisory_xact_lock(hashtext('gastgebuehren_erzeugen'));

  for v_id in
    select b.id from public.belegungen b
    where b.sorte = 'buchung' and b.storniert_am is null and b.gastgebuehr_am is null
      and lower(b.zeit) <= now()
    order by lower(b.zeit), b.id
  loop
    begin
      -- Sperren und erneut prüfen: Inzwischen storniert oder erfasst, dann
      -- nichts. Wer die Zeile gerade hält, ändert die Besetzung; dann der
      -- nächste Lauf.
      perform 1 from public.belegungen b
       where b.id = v_id and b.storniert_am is null and b.gastgebuehr_am is null
       for update skip locked;
      continue when not found;

      select count(*)::integer into v_gaeste
      from public.mitspieler m where m.belegung_id = v_id and m.gast_name is not null;
      perform private.gastgebuehren_anlegen(v_id, v_gaeste);
      update public.belegungen set gastgebuehr_am = now() where id = v_id;
      v_zahl := v_zahl + 1;
    exception when others then
      get stacked diagnostics v_text = message_text;
      perform private.lauf_fehler('Gastgebühren', private.belegung_text(v_id), v_text);
    end;
  end loop;

  return v_zahl;
end;
$$;

select cron.schedule('gastgebuehren', '*/15 * * * *', 'select private.gastgebuehren_erzeugen()');

/**
 * DIE EINE STELLE für die Berichtigung der Gastgebühr (Spezifikation 7). Wird
 * nach jedem Anlegen, jeder Änderung der Besetzung, jedem Storno, jedem
 * Verdrängen und jedem Umsetzen aufgerufen; die Aufrufer halten die Zeile
 * der Belegung gesperrt.
 *
 * Sie wirkt nur, wenn der Lauf die Buchung schon erfasst hat
 * (gastgebuehr_am), die Buchung gilt und jemand mit vollen Rechten handelt.
 * Sonst bleibt jede Forderung, wie sie ist: vor dem Lauf gibt es keine, ein
 * Storno nach Spielbeginn lässt sie stehen, der Platzwart ändert nichts.
 *
 *   Soll  die Zahl der Gäste
 *   Ist   die Gastgebühren dieser Belegung, außer denen, die sie selbst
 *         storniert hat (Grund „Gast ausgetragen“); eine von Hand
 *         stornierte entsteht so nicht neu
 *
 * Zu wenige entstehen wie im Lauf. Zu viele werden storniert, was sich
 * stornieren lässt zuerst, darin die jüngste. Was sich nicht stornieren
 * lässt, bleibt; die Verwaltung erfährt es (storno_offen aus
 * private.forderung_stornieren oder, wenn bezahlt, gastgebuehr_pruefen). Eine
 * erlassene bleibt still. Bezeichnung und Fälligkeit nicht bezahlter
 * Gebühren folgen dem Termin, solange sie in keiner Bankdatei stecken.
 */
create or replace function private.gastgebuehr_abgleichen(p_belegung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b       public.belegungen;
  v_soll    integer;
  v_ist     integer;
  v_zuviel  integer;
  v_text    text;
  v_tag     date;
  v_empfaenger uuid;
  v_id      uuid;
  v_f       record;
begin
  select * into v_b from public.belegungen where id = p_belegung;
  if not found or v_b.sorte <> 'buchung' or v_b.gastgebuehr_am is null or v_b.storniert_am is not null
     or not private.hat_volle_rechte() then
    return;
  end if;

  v_text := 'Gastgebühr ' || private.belegung_text(p_belegung);
  v_tag  := (lower(v_b.zeit) at time zone 'Europe/Berlin')::date;

  -- Umsetzen: Was noch nicht in einer Bankdatei steckt oder bezahlt ist,
  -- nennt den neuen Termin.
  update public.forderungen f
     set bezeichnung = v_text, faellig_ab = v_tag
   where f.belegung_id = p_belegung and f.art = 'gastgebuehr' and f.storniert_am is null
     and (f.bezeichnung is distinct from v_text or f.faellig_ab is distinct from v_tag)
     and (private.forderung_stand(f.id) in ('offen', 'ruecklaeufer', 'zur_klaerung')
          -- Steckt sie schon in einer Bankdatei, bleibt sie, wie sie dort steht.
          or (private.forderung_stand(f.id) = 'angekuendigt' and private.forderung_einzugsstand(f.id) = 'entwurf'));

  select count(*) filter (where m.gast_name is not null)::integer into v_soll
  from public.mitspieler m where m.belegung_id = p_belegung;
  v_soll := coalesce(v_soll, 0);

  -- Eine Gebühr, die jemand von Hand storniert hat, zählt weiter mit: Sie
  -- entsteht nicht neu (einmal je Buchung). Nur was die Berichtigung selbst
  -- abgebaut hat („Gast ausgetragen“), zählt nicht mehr.
  select count(*)::integer into v_ist
  from public.forderungen f
  where f.belegung_id = p_belegung and f.art = 'gastgebuehr'
    and (f.storniert_am is null or f.storno_grund is distinct from 'Gast ausgetragen');

  if v_ist < v_soll then
    perform private.gastgebuehren_anlegen(p_belegung, v_soll - v_ist);
  elsif v_ist > v_soll then
    v_zuviel := v_ist - v_soll;

    for v_f in
      select x.id, x.stand
      from (select f.id, f.angelegt_am, private.forderung_stand(f.id) as stand
              from public.forderungen f
             where f.belegung_id = p_belegung and f.art = 'gastgebuehr' and f.storniert_am is null
             for update) x
      order by case when x.stand in ('offen', 'ruecklaeufer', 'zur_klaerung') then 0
                    when x.stand = 'angekuendigt' and private.forderung_einzugsstand(x.id) = 'entwurf' then 1
                    else 2 end,
               x.angelegt_am desc, x.id desc
    loop
      exit when v_zuviel = 0;
      if v_f.stand = 'erlassen' then
        -- Erlassen: nichts auszugleichen, sie bleibt still stehen.
        null;
      elsif v_f.stand = 'bezahlt' then
        -- An die Verwaltung, mit der Belegung (2.6), und je Belegung nur
        -- einmal, solange die Nachricht ungelesen ist: Jeder weitere Abgleich
        -- sieht dieselbe bezahlte Gebühr wieder.
        for v_empfaenger in select distinct v.person_id from private.personen_mit_vollen_rechten() v loop
          continue when exists (select 1 from public.benachrichtigungen n
                                 where n.belegung_id = p_belegung and n.empfaenger_id = v_empfaenger
                                   and n.art = 'gastgebuehr_pruefen' and n.gelesen_am is null);
          v_id := private.benachrichtigen(v_empfaenger, v_b.person_id, 'gastgebuehr_pruefen', 'Gastgebühr prüfen',
            format('Die Gastgebühr von %s für %s ist bezahlt, der Gast spielt aber nicht mit. Bitte von Hand ausgleichen.',
                   private.person_name(v_b.person_id), private.belegung_text(p_belegung)));
          update public.benachrichtigungen set belegung_id = p_belegung where id = v_id;
        end loop;
      else
        -- Steckt sie in einer Bankdatei oder einer eingereichten Lastschrift,
        -- bleibt sie stehen, und die Verwaltung bekommt storno_offen.
        perform private.forderung_stornieren(v_f.id, 'Gast ausgetragen');
      end if;
      v_zuviel := v_zuviel - 1;
    end loop;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Hilfen der Buchungs-RPCs
-- ---------------------------------------------------------------------------

/** Ein Platz, der sich sperren, belegen oder mit einer Serie versehen lässt. */
create function private.pruefe_platz_aktiv(p_platz uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_aktiv boolean;
begin
  select aktiv into v_aktiv from public.plaetze where id = p_platz;
  if not found then
    raise exception 'Diesen Platz gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if not v_aktiv then
    raise exception 'Dieser Platz ist stillgelegt.' using errcode = 'check_violation';
  end if;
end;
$$;

/** Wirft, wenn eine minderjährige Person selbst bucht und das nicht darf (Teil 1, 3.4). */
create function private.pruefe_darf_buchen()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  if not private.darf_selbst('plaetze_buchen') then
    raise exception 'Plätze bucht für dich dein Elternteil.' using errcode = 'insufficient_privilege';
  end if;
end;
$$;

/**
 * Prüft neu hinzukommende Mitspieler (Spezifikation 4.1, Punkt 3): jeder
 * Mitglied, keiner doppelt. Liefert die Liste ohne leere Einträge.
 */
create function private.mitspieler_pruefen(p_mitspieler uuid[])
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_liste uuid[] := array_remove(coalesce(p_mitspieler, '{}'::uuid[]), null);
  v_id    uuid;
begin
  select x into v_id from unnest(v_liste) x group by x having count(*) > 1 limit 1;
  if v_id is not null then
    raise exception '% steht doppelt in der Liste.', private.person_name(v_id)
      using errcode = 'invalid_parameter_value';
  end if;
  foreach v_id in array v_liste loop
    if not private.ist_mitglied(v_id) then
      raise exception '% kann nicht mitspielen.', private.person_name(v_id)
        using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  return v_liste;
end;
$$;

/** Prüft die Gastnamen und liefert sie ohne Ränder. */
create function private.gaeste_pruefen(p_gaeste text[])
returns text[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_gast  text;
  v_liste text[] := '{}';
begin
  foreach v_gast in array coalesce(p_gaeste, '{}'::text[]) loop
    if v_gast is null or btrim(v_gast) = '' then
      raise exception 'Gastname darf nicht leer sein.' using errcode = 'invalid_parameter_value';
    end if;
    if char_length(btrim(v_gast)) > 100 then
      raise exception 'Ein Gastname hat höchstens 100 Zeichen.' using errcode = 'invalid_parameter_value';
    end if;
    v_liste := v_liste || btrim(v_gast);
  end loop;
  return v_liste;
end;
$$;

/** Kontingent der Personen, die neu dazukommen. Wie bisher. */
create function private.pruefe_kontingent(p_personen uuid[], p_art public.belegungsarten)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_max integer := private.einstellung_zahl('buchung.max_offen', 0);
  v_id  uuid;
begin
  if v_max <= 0 or not p_art.zaehlt_kontingent then
    return;
  end if;
  foreach v_id in array coalesce(p_personen, '{}'::uuid[]) loop
    if private.offene_buchungen(v_id) >= v_max then
      if v_id = private.betroffene_person() then
        raise exception 'Du hast bereits % offene Buchungen. Mehr sind nicht möglich.', v_max
          using errcode = 'check_violation';
      end if;
      raise exception '% hat bereits % offene Buchungen und kann nicht mitspielen.',
        private.person_name(v_id), v_max using errcode = 'check_violation';
    end if;
  end loop;
end;
$$;

/** Prüft Raster, Spielzeiten und Vergangenheit eines Beginns. Wie bisher in create_booking und move_booking. */
create function private.pruefe_spielzeit(p_beginn timestamptz, p_ende timestamptz)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_raster    integer := private.einstellung_zahl('buchung.raster_minuten', 30);
  v_oeffnung  time := private.einstellung_uhrzeit('buchung.oeffnung', '08:00');
  v_schluss   time := private.einstellung_uhrzeit('buchung.schluss', '21:00');
  v_von       time := (p_beginn at time zone 'Europe/Berlin')::time;
  v_bis       time := (p_ende at time zone 'Europe/Berlin')::time;
begin
  if extract(second from p_beginn) <> 0 or (extract(minute from p_beginn)::integer % v_raster) <> 0 then
    raise exception 'Startzeit muss auf ein %-Minuten-Raster fallen.', v_raster
      using errcode = 'invalid_parameter_value';
  end if;
  if v_von < v_oeffnung then
    raise exception 'Vor % Uhr wird nicht gespielt.', to_char(v_oeffnung, 'HH24:MI')
      using errcode = 'invalid_parameter_value';
  end if;
  if v_bis > v_schluss or v_bis <= v_von then
    raise exception 'Die Buchung endet nach % Uhr.', to_char(v_schluss, 'HH24:MI')
      using errcode = 'invalid_parameter_value';
  end if;
  if p_beginn < now() then
    raise exception 'Dieser Zeitpunkt liegt in der Vergangenheit.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/** Prüft die Spielerzahl ohne Suche: Mitspielerpflicht und Mindestbesetzung. Wie bisher. */
create function private.pruefe_mindestbesetzung(p_art public.belegungsarten, p_spieler integer)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_art.mitspieler_pflicht and p_spieler < 2 then
    raise exception 'Für "%" musst du mindestens einen Mitspieler angeben.', p_art.name
      using errcode = 'invalid_parameter_value';
  end if;
  if p_spieler < p_art.min_spieler then
    raise exception '"%" braucht mindestens % Spieler.', p_art.name, p_art.min_spieler
      using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

/** Mengengrenze (Audit 3.1): räumt alte Zeilen und vermerkt eine Änderung. */
create function private.besetzung_vermerken(p_belegung uuid, p_angelegt boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.besetzung_aenderungen where geaendert_am < now() - interval '1 day';
  insert into private.besetzung_aenderungen (belegung_id, geaendert_von, angelegt)
  values (p_belegung, private.handelnde_person(), p_angelegt);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.1 buchung_anlegen (bisher create_booking)
-- ---------------------------------------------------------------------------

/**
 * Legt eine Buchung für die betroffene Person an. Prüfungen und Reihenfolge
 * wie in create_booking; anders (Spezifikation 4.1): p_sucht leer gilt als
 * false, der Platz muss aktiv sein, jeder Mitspieler Mitglied und nur einmal
 * genannt, die Mengengrenze zählt die handelnde Person und gilt nicht für die
 * Platzverwaltung.
 */
create function public.buchung_anlegen(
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
    raise exception 'Die Buchungsart "%" gibt es nicht.', p_art using errcode = 'invalid_parameter_value';
  end if;
  if v_art.sorte <> 'buchung' then
    raise exception 'Die Art "%" ist eine Sperrung und kann nicht regulär gebucht werden.', v_art.name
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
    raise exception '"%" erlaubt höchstens % Spieler.', v_art.name, v_art.max_spieler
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

-- ---------------------------------------------------------------------------
-- 4.2 buchung_stornieren (bisher cancel_booking)
-- ---------------------------------------------------------------------------

/** Storniert eine Buchung: der Bucher bis Spielbeginn, die Platzverwaltung jederzeit. */
create function public.buchung_stornieren(p_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b    public.belegungen;
  v_text text;
begin
  perform private.pruefe_darf_buchen();

  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.sorte <> 'buchung' then
    raise exception 'Eine Sperrung hebst du in der Platzverwaltung auf.' using errcode = 'invalid_parameter_value';
  end if;
  if v_b.storniert_am is not null then
    return;
  end if;
  if v_b.person_id is distinct from private.betroffene_person() and not private.darf_plaetze() then
    raise exception 'Du kannst nur deine eigenen Buchungen stornieren.' using errcode = 'insufficient_privilege';
  end if;
  -- Die Platzverwaltung räumt auch während der Spielzeit auf.
  if lower(v_b.zeit) <= now() and not private.darf_plaetze() then
    raise exception 'Die Spielzeit hat bereits begonnen.' using errcode = 'check_violation';
  end if;

  v_text := format('Die Buchung am %s wurde storniert.', private.belegung_text(p_id));
  if nullif(btrim(coalesce(p_grund, '')), '') is not null then
    v_text := v_text || ' Grund: ' || left(btrim(p_grund), 500);
  end if;

  perform private.belegung_stornieren(p_id, p_grund, v_text);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.3 buchung_austragen (bisher leave_booking)
-- ---------------------------------------------------------------------------

/** Ein Mitspieler trägt sich aus; damit ist die ganze Buchung storniert. Seine Zeile bleibt. */
create function public.buchung_austragen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich  uuid;
  v_b    public.belegungen;
  v_text text;
begin
  perform private.pruefe_darf_buchen();
  v_ich := private.betroffene_person();

  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.storniert_am is not null then
    raise exception 'Diese Buchung ist storniert.' using errcode = 'check_violation';
  end if;
  if v_b.person_id = v_ich then
    raise exception 'Als Bucher kannst du dich nicht austragen. Storniere die Buchung stattdessen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.mitspieler m where m.belegung_id = p_id and m.person_id = v_ich) then
    raise exception 'Du bist bei dieser Buchung nicht als Mitspieler eingetragen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if lower(v_b.zeit) <= now() then
    raise exception 'Die Spielzeit hat bereits begonnen.' using errcode = 'check_violation';
  end if;

  -- Eine Nachricht statt zwei: wer sich ausgetragen hat und dass die Buchung
  -- deshalb storniert ist. Vor dem Storno gebildet.
  v_text := format('%s hat sich ausgetragen. Die Buchung am %s ist storniert.',
                   private.person_name(v_ich), private.belegung_text(p_id));

  -- Noch nicht verschickte „Du bist eingetragen“ sind mit dem Storno
  -- hinfällig; die Storno-Nachricht sagt alles Nötige.
  delete from public.benachrichtigungen n
   where n.belegung_id = p_id and n.art = 'buchung_eingetragen'
     and n.gemailt_am is null and n.gepusht_am is null and n.gelesen_am is null;

  perform private.belegung_stornieren(p_id, format('%s hat sich ausgetragen.', private.person_name(v_ich)), v_text);
end;
$$;

-- ---------------------------------------------------------------------------
-- buchung_mitspielen (bisher join_booking)
-- ---------------------------------------------------------------------------

/** Mitspielen bei einer Buchung, die Mitspieler sucht. Wie bisher. */
create function public.buchung_mitspielen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich     uuid;
  v_b       public.belegungen;
  v_art     public.belegungsarten;
  v_besetzt integer;
begin
  perform private.pruefe_darf_buchen();
  v_ich := private.betroffene_person();

  -- Die Sperre reiht gleichzeitige Beitritte hintereinander. Ohne sie zählen
  -- zwei dieselbe Besetzung, und beide kommen hinein (B6).
  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.storniert_am is not null then
    raise exception 'Diese Buchung ist storniert.' using errcode = 'check_violation';
  end if;
  if not v_b.sucht_mitspieler then
    raise exception 'Für diese Buchung werden keine Mitspieler gesucht.' using errcode = 'check_violation';
  end if;
  if lower(v_b.zeit) <= now() then
    raise exception 'Die Spielzeit hat bereits begonnen.' using errcode = 'check_violation';
  end if;
  if v_b.person_id = v_ich then
    raise exception 'Es ist deine eigene Buchung.' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from public.mitspieler m where m.belegung_id = p_id and m.person_id = v_ich) then
    raise exception 'Du bist schon dabei.' using errcode = 'invalid_parameter_value';
  end if;
  -- Die Platzverwaltung sieht jede Suche und darf deshalb jeder beitreten.
  if not private.darf_plaetze()
     and not private.passt_zur_suche(v_ich, v_b.suche_lk_von, v_b.suche_lk_bis, v_b.suche_fuer) then
    raise exception 'Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren).'
      using errcode = 'check_violation';
  end if;

  select * into v_art from public.belegungsarten where id = v_b.belegungsart_id;
  select 1 + count(*)::integer into v_besetzt from public.mitspieler m where m.belegung_id = p_id;
  if v_besetzt >= v_art.max_spieler then
    raise exception 'Diese Buchung ist bereits voll.' using errcode = 'check_violation';
  end if;

  perform private.pruefe_kontingent(array[v_ich], v_art);
  perform private.pruefe_spielt_schon(array[v_ich], v_b.zeit, p_id);

  insert into public.mitspieler (belegung_id, person_id) values (p_id, v_ich);

  -- Voll ist voll: Die Buchung verschwindet aus den offenen Spielen.
  if v_besetzt + 1 >= v_art.max_spieler then
    update public.belegungen set sucht_mitspieler = false where id = p_id;
  end if;

  perform private.belegung_melden(p_id, v_b.person_id, 'mitspieler_dazu', 'Jemand spielt mit',
    format('%s hat sich für %s eingetragen.', private.person_name(v_ich), private.belegung_text(p_id)));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.4 buchung_suche_setzen (bisher set_partner_wanted)
-- ---------------------------------------------------------------------------

/**
 * Schaltet die Suche nach Mitspielern ein (mit Filtern) oder aus. Nur für
 * Buchungen und vor Spielbeginn; ausschalten nur, wenn die Mindestbesetzung
 * erreicht ist (Spezifikation 4.4).
 */
create function public.buchung_suche_setzen(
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
      raise exception 'Ohne Suche braucht "%" mindestens % Spieler. Trage Mitspieler ein oder storniere die Buchung.',
        v_art.name, greatest(v_art.min_spieler, case when v_art.mitspieler_pflicht then 2 else 1 end)
        using errcode = 'check_violation';
    end if;
    -- Die Filter leert der Trigger.
    update public.belegungen set sucht_mitspieler = false where id = p_id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4.5 buchung_mitspieler_setzen (bisher update_booking_players)
-- ---------------------------------------------------------------------------

/**
 * Ersetzt die Besetzung einer Buchung. Wie update_booking_players; neu
 * Hinzukommende müssen Mitglied und einmalig sein. Nach Spielbeginn ändern
 * nur volle Rechte die Besetzung.
 */
create function public.buchung_mitspieler_setzen(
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
    raise exception '"%" erlaubt höchstens % Spieler.', v_art.name, v_art.max_spieler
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

-- ---------------------------------------------------------------------------
-- Lesen
-- ---------------------------------------------------------------------------

/** Wie viele offene Buchungen die betroffene Person hat und wie viele erlaubt sind (0 = unbegrenzt). */
create function public.mein_kontingent()
returns table (belegt integer, erlaubt integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_mitglied();
  return query
    select private.offene_buchungen(private.betroffene_person()),
           private.einstellung_zahl('buchung.max_offen', 0);
end;
$$;

/** Geltende Buchungen der betroffenen Person als Bucher oder Mitspieler, ab p_ab (Vorgabe heute). Bisher my_bookings. */
create function public.meine_buchungen(p_ab date default null)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz,
  art_schluessel text, art_name text, titel text, sorte public.belegungssorte,
  bucher_name text, spieler text[], bin_bucher boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich uuid;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();

  return query
    select b.id, p.name, lower(b.zeit), upper(b.zeit), a.schluessel, a.name, b.titel, b.sorte,
           private.person_name(b.person_id),
           coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                       m.gast_name)
                              order by mp.nachname nulls last, m.gast_name)
                      filter (where m.id is not null), '{}'::text[]),
           b.person_id = v_ich
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and upper(b.zeit) >= (coalesce(p_ab, private.heute())::timestamp) at time zone 'Europe/Berlin'
      and (b.person_id = v_ich
           or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = v_ich))
    group by b.id, p.name, b.zeit, a.schluessel, a.name, b.titel, b.sorte, b.person_id
    order by lower(b.zeit);
end;
$$;

/**
 * Buchungen, die Mitspieler suchen, im Fenster p_von bis p_bis (Vorgabe:
 * ab jetzt, Vorlauf). Eine eingeschränkte Suche sehen Bucher, Mitspieler, die
 * Platzverwaltung und wer passt. Bisher open_matches.
 */
create function public.offene_spiele(p_von date default null, p_bis date default null)
returns table (
  belegung_id uuid, platz_name text, beginn timestamptz, ende timestamptz,
  art_schluessel text, art_name text, bucher_name text, bucher_id uuid, spieler text[],
  frei integer, ist_eigene boolean, bin_dabei boolean,
  lk_von numeric, lk_bis numeric, fuer public.geschlecht
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich    uuid;
  v_plaetze boolean := private.darf_plaetze();
  v_von    timestamptz;
  v_bis    timestamptz;
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();
  v_von := coalesce((p_von::timestamp) at time zone 'Europe/Berlin', now());
  v_bis := coalesce(((p_bis + 1)::timestamp) at time zone 'Europe/Berlin',
                    now() + make_interval(days => private.einstellung_zahl('buchung.vorlauf_tage', 7)));

  return query
    select b.id, p.name, lower(b.zeit), upper(b.zeit), a.schluessel, a.name,
           private.person_name(b.person_id), b.person_id,
           coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                       m.gast_name)
                              order by mp.nachname nulls last, m.gast_name)
                      filter (where m.id is not null), '{}'::text[]),
           greatest(a.max_spieler - 1 - count(m.id)::integer, 0),
           b.person_id = v_ich,
           bool_or(m.person_id = v_ich) is true,
           b.suche_lk_von, b.suche_lk_bis, b.suche_fuer
    from public.belegungen b
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.plaetze p on p.id = b.platz_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and b.sucht_mitspieler
      and lower(b.zeit) >= v_von
      and lower(b.zeit) < v_bis
      -- Was länger als eine Woche vorbei ist, sehen nur Beteiligte.
      and private.belegung_sichtbar(b.id)
      and (b.person_id = v_ich
           or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = v_ich)
           or v_plaetze
           or private.passt_zur_suche(v_ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer))
    group by b.id, p.name, b.zeit, a.schluessel, a.name, a.max_spieler, b.person_id
    having a.max_spieler - 1 - count(m.id) > 0
    order by lower(b.zeit);
end;
$$;

/** Alle geltenden Belegungen eines Tages für den Plan. Bisher day_schedule. */
create function public.tagesplan(p_tag date)
returns table (
  belegung_id uuid, platz_id uuid, beginn timestamptz, ende timestamptz, sorte public.belegungssorte,
  art_schluessel text, art_name text, titel text, bucher_name text, bucher_id uuid,
  ist_eigene boolean, spieler text[], spieler_ids uuid[], gaeste text[], sucht_mitspieler boolean,
  frei integer, bin_dabei boolean, serie_id uuid,
  suche_lk_von numeric, suche_lk_bis numeric, suche_fuer public.geschlecht
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich     uuid;
  v_plaetze boolean := private.darf_plaetze();
begin
  perform private.pruefe_mitglied();
  v_ich := private.betroffene_person();

  return query
    select b.id, b.platz_id, lower(b.zeit), upper(b.zeit), b.sorte, a.schluessel, a.name, b.titel,
           case when b.person_id is not null then private.person_name(b.person_id) end,
           b.person_id,
           b.person_id = v_ich,
           coalesce(array_agg(coalesce(nullif(btrim(coalesce(mp.vorname, '') || ' ' || coalesce(mp.nachname, '')), ''),
                                       m.gast_name)
                              order by mp.nachname nulls last, m.gast_name)
                      filter (where m.id is not null), '{}'::text[]),
           coalesce(array_agg(m.person_id order by mp.nachname nulls last) filter (where m.person_id is not null),
                    '{}'::uuid[]),
           coalesce(array_agg(m.gast_name order by m.gast_name) filter (where m.gast_name is not null), '{}'::text[]),
           s.sichtbar,
           coalesce(greatest(a.max_spieler - 1 - count(m.id)::integer, 0), 0),
           bool_or(m.person_id = v_ich) is true,
           b.serie_id,
           case when s.sichtbar then b.suche_lk_von end,
           case when s.sichtbar then b.suche_lk_bis end,
           case when s.sichtbar then b.suche_fuer end
    from public.belegungen b
    -- Eine eingeschränkte Suche sehen nur Bucher, Mitspieler, die
    -- Platzverwaltung und wer passt; wie in offene_spiele.
    cross join lateral (
      select (b.sucht_mitspieler
              and (b.person_id = v_ich
                   or exists (select 1 from public.mitspieler x where x.belegung_id = b.id and x.person_id = v_ich)
                   or v_plaetze
                   or private.passt_zur_suche(v_ich, b.suche_lk_von, b.suche_lk_bis, b.suche_fuer))) is true
             as sichtbar
    ) s
    join public.belegungsarten a on a.id = b.belegungsart_id
    left join public.mitspieler m on m.belegung_id = b.id
    left join public.personen mp on mp.id = m.person_id
    where b.storniert_am is null
      and b.zeit && tstzrange((p_tag::timestamp) at time zone 'Europe/Berlin',
                              ((p_tag + 1)::timestamp) at time zone 'Europe/Berlin', '[)')
      and private.belegung_sichtbar(b.id)
    group by b.id, b.platz_id, b.zeit, b.sorte, a.schluessel, a.name, a.max_spieler, b.titel,
             b.person_id, b.serie_id, s.sichtbar
    order by lower(b.zeit);
end;
$$;

/** Die Regeln des Buchens. Für Mitglieder und die Theke. Bisher booking_settings. */
create function public.buchungsregeln()
returns table (
  max_offen integer, vorlauf_tage integer, oeffnung time, schluss time,
  raster_minuten integer, anzeige_minuten integer, gastgebuehr_cent integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.ist_mitglied() or private.ist_theke()) then
    raise exception 'Das geht nur für Mitglieder.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select private.einstellung_zahl('buchung.max_offen', 0),
           private.einstellung_zahl('buchung.vorlauf_tage', 7),
           private.einstellung_uhrzeit('buchung.oeffnung', '08:00'),
           private.einstellung_uhrzeit('buchung.schluss', '21:00'),
           private.einstellung_zahl('buchung.raster_minuten', 30),
           private.einstellung_zahl('buchung.anzeige_minuten', 60),
           private.einstellung_zahl('buchung.gastgebuehr_cent', 1000);
end;
$$;

revoke execute on function
  private.gastgebuehren_anlegen(uuid, integer),
  private.gastgebuehren_erzeugen(),
  private.pruefe_platz_aktiv(uuid),
  private.pruefe_darf_buchen(),
  private.mitspieler_pruefen(uuid[]),
  private.gaeste_pruefen(text[]),
  private.pruefe_kontingent(uuid[], public.belegungsarten),
  private.pruefe_spielzeit(timestamptz, timestamptz),
  private.pruefe_mindestbesetzung(public.belegungsarten, integer),
  private.besetzung_vermerken(uuid, boolean)
from public, anon, authenticated;

grant execute on function
  public.buchung_anlegen(uuid, timestamptz, text, uuid[], text[], boolean, numeric, numeric, text),
  public.buchung_stornieren(uuid, text),
  public.buchung_austragen(uuid),
  public.buchung_mitspielen(uuid),
  public.buchung_suche_setzen(uuid, boolean, numeric, numeric, text),
  public.buchung_mitspieler_setzen(uuid, uuid[], text[]),
  public.mein_kontingent(),
  public.meine_buchungen(date),
  public.offene_spiele(date, date),
  public.tagesplan(date),
  public.buchungsregeln()
to authenticated;
