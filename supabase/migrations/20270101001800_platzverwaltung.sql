-- ===========================================================================
-- Umbau Paket 5: Platzverwaltung und Austritt
--
-- Spezifikation: docs/umbau/05-belegungen.md, Abschnitte 5 und 6.
--
--   Umsetzen      buchung_umsetzen (move_booking)
--   Sperrungen    sperrung_anlegen (create_blocking), sperrung_aendern
--                 (update_blocking), sperrung_aufheben (bisher
--                 cancel_booking für Sperrungen)
--   Serien        serie_vorschau (preview_series), serie_anlegen
--                 (create_series), serie_aendern (update_series),
--                 serie_beenden (end_series), serientermin_absagen
--                 (cancel_series_occurrence), serien_uebersicht
--                 (series_overview)
--   Übersicht     plaetze_uebersicht (court_overview)
--   Austritt      private.austritt_vollziehen bekommt den Teil zu Paket 5
--
-- Alle RPCs verlangen private.pruefe_platzverwaltung(); Übersichten und
-- Vorschau werfen ohne Recht, statt leer zu antworten. Verdrängt wird nur
-- über private.belegungen_verdraengen, storniert nur über
-- private.belegung_stornieren (20270101001600_plaetze.sql).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Hilfen
-- ---------------------------------------------------------------------------

/** Die Termine einer Serie zwischen zwei Tagen, in Berliner Zeit. Bisher series_occurrences. */
create function private.serientermine(
  p_wochentag integer, p_beginn time, p_ende time, p_ab date, p_bis date
)
returns table (beginn timestamptz, ende timestamptz)
language sql
immutable
set search_path = ''
as $$
  select (d::date + p_beginn) at time zone 'Europe/Berlin',
         (d::date + p_ende) at time zone 'Europe/Berlin'
  from generate_series(p_ab, p_bis, interval '1 day') d
  where extract(dow from d)::integer = p_wochentag
  order by 1;
$$;

/** Eine Art für Sperrungen, nach Schlüssel. */
create function private.sperrart(p_schluessel text)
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
    raise exception 'Die Buchungsart "%" gibt es nicht.', p_schluessel using errcode = 'invalid_parameter_value';
  end if;
  if v_art.sorte <> 'sperrung' then
    raise exception '"%" ist keine Art für Sperrungen.', v_art.name using errcode = 'invalid_parameter_value';
  end if;
  return v_art;
end;
$$;

/** Doppelte Plätze einmal, Reihenfolge wie gewählt; mindestens einer, jeder aktiv. */
create function private.plaetze_der_sperrung(p_plaetze uuid[])
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_liste uuid[];
  v_platz uuid;
begin
  select array_agg(c order by i) into v_liste
  from (select distinct on (c) c, i from unnest(p_plaetze) with ordinality u(c, i)
        where c is not null order by c, i) d;
  if v_liste is null then
    raise exception 'Bitte mindestens einen Platz auswählen.' using errcode = 'invalid_parameter_value';
  end if;
  foreach v_platz in array v_liste loop
    perform private.pruefe_platz_aktiv(v_platz);
  end loop;
  return v_liste;
end;
$$;

-- ---------------------------------------------------------------------------
-- buchung_umsetzen (bisher move_booking)
-- ---------------------------------------------------------------------------

/**
 * Setzt eine Buchung auf einen anderen Platz oder eine andere Zeit. Wie
 * move_booking: Vorlauf gilt nicht, Raster und Spielzeiten schon, eine
 * laufende Buchung wechselt nur den Platz. Die Gastgebühr folgt dem Termin
 * (Spezifikation 7.7).
 */
create function public.buchung_umsetzen(p_id uuid, p_platz uuid, p_beginn timestamptz, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b        public.belegungen;
  v_aktiv    boolean;
  v_zeit_neu boolean;
  v_zeit     tstzrange;
  v_alt      text;
  v_text     text;
  v_person   uuid;
begin
  perform private.pruefe_platzverwaltung();

  -- Gesperrt, damit niemand gleichzeitig storniert oder dieselbe Buchung
  -- woandershin setzt.
  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.storniert_am is not null then
    raise exception 'Diese Buchung ist storniert.' using errcode = 'check_violation';
  end if;
  -- Serientermine sind selbst Sperrungen; deshalb zuerst, mit eigener Meldung.
  if v_b.serie_id is not null then
    raise exception 'Ein Serientermin lässt sich nicht einzeln umsetzen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_b.sorte <> 'buchung' then
    raise exception 'Eine Sperrung lässt sich nicht umsetzen.' using errcode = 'invalid_parameter_value';
  end if;
  if upper(v_b.zeit) <= now() then
    raise exception 'Die Buchung ist schon vorbei.' using errcode = 'check_violation';
  end if;

  select aktiv into v_aktiv from public.plaetze where id = p_platz;
  if not coalesce(v_aktiv, false) then
    raise exception 'Auf diesen Platz kann nicht umgesetzt werden, er ist stillgelegt.'
      using errcode = 'invalid_parameter_value';
  end if;

  v_zeit_neu := p_beginn is distinct from lower(v_b.zeit);
  if p_platz = v_b.platz_id and not v_zeit_neu then
    raise exception 'Die Buchung liegt schon dort.' using errcode = 'invalid_parameter_value';
  end if;
  v_zeit := tstzrange(p_beginn, p_beginn + (upper(v_b.zeit) - lower(v_b.zeit)), '[)');

  -- Die Zeit wird nur geprüft, wenn sie sich ändert: Ein reiner Platzwechsel
  -- übernimmt die Zeit, die schon gilt.
  if v_zeit_neu then
    if lower(v_b.zeit) <= now() then
      raise exception 'Die Buchung läuft schon - sie kann nur noch den Platz wechseln.'
        using errcode = 'invalid_parameter_value';
    end if;
    perform private.pruefe_spielzeit(lower(v_zeit), upper(v_zeit));
  end if;

  -- Erst der Platz, dann die Personen. Die eigene Buchung zählt nicht mit.
  if exists (select 1 from public.belegungen x
              where x.platz_id = p_platz and x.storniert_am is null and x.zeit && v_zeit and x.id <> p_id) then
    raise exception 'Dieser Platz ist zu der Zeit bereits belegt.' using errcode = 'exclusion_violation';
  end if;
  if v_zeit_neu then
    perform private.pruefe_spielt_schon(
      array[v_b.person_id] || coalesce((select array_agg(m.person_id) from public.mitspieler m
                                         where m.belegung_id = p_id and m.person_id is not null), '{}'::uuid[]),
      v_zeit, p_id);
  end if;

  v_alt := private.belegung_text(p_id);
  begin
    update public.belegungen set platz_id = p_platz, zeit = v_zeit where id = p_id;
  exception when exclusion_violation then
    raise exception 'Dieser Platz ist zu der Zeit bereits belegt.' using errcode = 'exclusion_violation';
  end;

  perform private.gastgebuehr_abgleichen(p_id);

  v_text := format('Die Buchung am %s wurde verlegt: neu am %s.', v_alt, private.belegung_text(p_id));
  if nullif(btrim(coalesce(p_grund, '')), '') is not null then
    v_text := v_text || ' Grund: ' || left(btrim(p_grund), 500);
  end if;
  for v_person in
    select v_b.person_id
    union
    select m.person_id from public.mitspieler m where m.belegung_id = p_id and m.person_id is not null
  loop
    perform private.belegung_melden(p_id, v_person, 'buchung_verlegt', 'Deine Platzbuchung wurde verlegt', v_text);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.1 Sperrungen
-- ---------------------------------------------------------------------------

/**
 * Sperrt einen oder mehrere Plätze. Ohne p_verdraengen bricht sie ab, wenn
 * etwas im Weg liegt, und nennt die Zahl. Raster, Spielzeiten und Vorlauf
 * gelten nicht.
 */
create function public.sperrung_anlegen(
  p_plaetze uuid[], p_von timestamptz, p_bis timestamptz, p_art text, p_titel text default null,
  p_verdraengen boolean default false
)
returns table (angelegt integer, verdraengt integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art      public.belegungsarten;
  v_titel    text := nullif(btrim(coalesce(p_titel, '')), '');
  v_plaetze  uuid[];
  v_platz    uuid;
  v_zeit     tstzrange;
  v_im_weg   integer;
  v_angelegt integer := 0;
  v_weg      integer := 0;
begin
  perform private.pruefe_platzverwaltung();
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'sperrung_anlegen', 'titel', v_titel)::text, true);

  v_plaetze := private.plaetze_der_sperrung(p_plaetze);
  if p_von is null or p_bis is null or p_bis <= p_von then
    raise exception 'Das Ende muss nach dem Beginn liegen.' using errcode = 'invalid_parameter_value';
  end if;
  v_art := private.sperrart(p_art);
  v_zeit := tstzrange(p_von, p_bis, '[)');

  -- Schon Gespieltes fällt nicht mehr aus (Entscheidung zu PR 222, Punkt 7);
  -- laufende Buchungen werden weiter verdrängt.
  if exists (select 1 from public.belegungen b
              where b.platz_id = any (v_plaetze) and b.storniert_am is null and b.zeit && v_zeit
                and upper(b.zeit) <= now()) then
    raise exception 'Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später.'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer into v_im_weg
  from public.belegungen b
  where b.platz_id = any (v_plaetze) and b.storniert_am is null and b.zeit && v_zeit;
  if v_im_weg > 0 and not coalesce(p_verdraengen, false) then
    raise exception '% Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.', v_im_weg
      using errcode = 'exclusion_violation';
  end if;

  foreach v_platz in array v_plaetze loop
    v_weg := v_weg + private.belegungen_verdraengen(v_platz, v_zeit, null, coalesce(v_titel, v_art.name));
    insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel, angelegt_von)
    values (v_platz, v_zeit, 'sperrung', v_art.id, v_titel, private.handelnde_person());
    v_angelegt := v_angelegt + 1;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return query select v_angelegt, v_weg;
end;
$$;

/**
 * Ändert eine Sperrung: Plätze, Zeit, Art, Titel. Wie update_blocking:
 * Liegt der eigene Platz in der Auswahl, bleibt die Sperrung dort, sonst
 * wandert sie auf den ersten; für jeden weiteren Platz entsteht eine neue.
 */
create function public.sperrung_aendern(
  p_id uuid, p_plaetze uuid[], p_von timestamptz, p_bis timestamptz, p_art text, p_titel text default null,
  p_verdraengen boolean default false
)
returns table (angelegt integer, verdraengt integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s        public.belegungen;
  v_art      public.belegungsarten;
  v_titel    text := nullif(btrim(coalesce(p_titel, '')), '');
  v_plaetze  uuid[];
  v_eigen    uuid;
  v_platz    uuid;
  v_zeit     tstzrange;
  v_im_weg   integer;
  v_angelegt integer := 0;
  v_weg      integer := 0;
begin
  perform private.pruefe_platzverwaltung();
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'sperrung_aendern', 'belegung_id', p_id)::text, true);

  select * into v_s from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Sperrung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_s.sorte <> 'sperrung' then
    raise exception 'Das ist keine Sperrung.' using errcode = 'invalid_parameter_value';
  end if;
  if v_s.serie_id is not null then
    raise exception 'Serientermine änderst du über die Serie.' using errcode = 'invalid_parameter_value';
  end if;
  if v_s.storniert_am is not null then
    raise exception 'Diese Sperrung ist schon aufgehoben.' using errcode = 'invalid_parameter_value';
  end if;

  v_plaetze := private.plaetze_der_sperrung(p_plaetze);
  if p_von is null or p_bis is null or p_bis <= p_von then
    raise exception 'Das Ende muss nach dem Beginn liegen.' using errcode = 'invalid_parameter_value';
  end if;
  v_art := private.sperrart(p_art);
  v_zeit := tstzrange(p_von, p_bis, '[)');
  v_eigen := case when v_s.platz_id = any (v_plaetze) then v_s.platz_id else v_plaetze[1] end;

  -- Wie in sperrung_anlegen; die geänderte Sperrung selbst zählt nicht.
  if exists (select 1 from public.belegungen b
              where b.platz_id = any (v_plaetze) and b.storniert_am is null and b.zeit && v_zeit
                and upper(b.zeit) <= now() and b.id <> p_id) then
    raise exception 'Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später.'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer into v_im_weg
  from public.belegungen b
  where b.platz_id = any (v_plaetze) and b.storniert_am is null and b.zeit && v_zeit and b.id <> p_id;
  if v_im_weg > 0 and not coalesce(p_verdraengen, false) then
    raise exception '% Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.', v_im_weg
      using errcode = 'exclusion_violation';
  end if;

  foreach v_platz in array v_plaetze loop
    v_weg := v_weg + private.belegungen_verdraengen(v_platz, v_zeit, p_id, coalesce(v_titel, v_art.name));
  end loop;

  update public.belegungen
     set platz_id = v_eigen, zeit = v_zeit, belegungsart_id = v_art.id, titel = v_titel
   where id = p_id;

  foreach v_platz in array v_plaetze loop
    continue when v_platz = v_eigen;
    insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel, angelegt_von)
    values (v_platz, v_zeit, 'sperrung', v_art.id, v_titel, private.handelnde_person());
    v_angelegt := v_angelegt + 1;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return query select v_angelegt, v_weg;
end;
$$;

/** Hebt eine Sperrung auf. Nicht für Buchungen und nicht für Serientermine. */
create function public.sperrung_aufheben(p_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s public.belegungen;
begin
  perform private.pruefe_platzverwaltung();

  select * into v_s from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diese Sperrung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_s.sorte <> 'sperrung' then
    raise exception 'Das ist keine Sperrung.' using errcode = 'invalid_parameter_value';
  end if;
  if v_s.serie_id is not null then
    raise exception 'Einen Serientermin sagst du über die Serie ab.' using errcode = 'invalid_parameter_value';
  end if;
  if v_s.storniert_am is not null then
    return;
  end if;

  perform private.belegung_stornieren(p_id, p_grund, null);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.2 Serien
-- ---------------------------------------------------------------------------

/** Die Termine, die eine Serie ab jetzt hätte (noch nicht begonnen), und was ihnen im Weg liegt. */
create function public.serie_vorschau(
  p_platz uuid, p_wochentag integer, p_beginn time, p_ende time, p_gueltig_ab date, p_gueltig_bis date
)
returns table (beginn timestamptz, ende timestamptz, belegung_id uuid, belegt_von text, sorte public.belegungssorte)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();
  return query
    select t.beginn, t.ende, b.id,
           case when b.sorte = 'buchung' then private.person_name(b.person_id) else b.titel end,
           b.sorte
    from private.serientermine(p_wochentag, p_beginn, p_ende, greatest(p_gueltig_ab, private.heute()), p_gueltig_bis) t
    left join public.belegungen b
      on b.platz_id = p_platz and b.storniert_am is null and b.zeit && tstzrange(t.beginn, t.ende, '[)')
    where t.beginn > now()
    order by t.beginn;
end;
$$;

/**
 * Legt eine Serie mit ihren Terminen an. Termine entstehen nur, wenn sie noch
 * nicht begonnen haben; gueltig_ab darf zurückliegen. Ohne p_verdraengen bricht sie bei
 * Kollisionen ab.
 */
create function public.serie_anlegen(
  p_platz uuid, p_art text, p_wochentag integer, p_beginn time, p_ende time,
  p_gueltig_ab date, p_gueltig_bis date, p_titel text, p_verdraengen boolean default false
)
returns table (serie_id uuid, angelegt integer, verdraengt integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art      public.belegungsarten;
  v_titel    text := nullif(btrim(coalesce(p_titel, '')), '');
  v_ab       date;
  v_id       uuid;
  v_t        record;
  v_im_weg   integer;
  v_angelegt integer := 0;
  v_weg      integer := 0;
begin
  perform private.pruefe_platzverwaltung();
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'serie_anlegen', 'titel', v_titel)::text, true);

  if v_titel is null then
    raise exception 'Bitte einen Titel angeben.' using errcode = 'invalid_parameter_value';
  end if;
  perform private.pruefe_platz_aktiv(p_platz);
  v_art := private.sperrart(p_art);
  if p_wochentag is null or p_wochentag not between 0 and 6 then
    raise exception 'Der Wochentag liegt zwischen 0 (Sonntag) und 6 (Samstag).' using errcode = 'invalid_parameter_value';
  end if;
  if p_beginn is null or p_ende is null or p_ende <= p_beginn then
    raise exception 'Die Endzeit muss nach der Startzeit liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if p_gueltig_ab is null or p_gueltig_bis is null or p_gueltig_bis < p_gueltig_ab then
    raise exception 'Das Ende darf nicht vor dem Beginn der Serie liegen.' using errcode = 'invalid_parameter_value';
  end if;
  v_ab := greatest(p_gueltig_ab, private.heute());

  select count(*)::integer into v_im_weg
  from private.serientermine(p_wochentag, p_beginn, p_ende, v_ab, p_gueltig_bis) t
  join public.belegungen b
    on b.platz_id = p_platz and b.storniert_am is null and b.zeit && tstzrange(t.beginn, t.ende, '[)')
  where t.beginn > now();
  if v_im_weg > 0 and not coalesce(p_verdraengen, false) then
    raise exception '% Termine kollidieren mit bestehenden Buchungen. Vorschau ansehen und Verdrängen bestätigen.', v_im_weg
      using errcode = 'exclusion_violation';
  end if;

  insert into public.serien (platz_id, belegungsart_id, wochentag, beginn, ende, gueltig_ab, gueltig_bis, titel, angelegt_von)
  values (p_platz, v_art.id, p_wochentag, p_beginn, p_ende, p_gueltig_ab, p_gueltig_bis, v_titel, private.handelnde_person())
  returning id into v_id;

  for v_t in select * from private.serientermine(p_wochentag, p_beginn, p_ende, v_ab, p_gueltig_bis) t
             where t.beginn > now() loop
    v_weg := v_weg + private.belegungen_verdraengen(p_platz, tstzrange(v_t.beginn, v_t.ende, '[)'), null, v_titel);
    insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel, angelegt_von)
    values (p_platz, tstzrange(v_t.beginn, v_t.ende, '[)'), 'sperrung', v_art.id, v_id, v_titel, private.handelnde_person());
    v_angelegt := v_angelegt + 1;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return query select v_id, v_angelegt, v_weg;
end;
$$;

/**
 * Ändert Zeit, Titel und Ende einer Serie. Wie update_series: die Termine,
 * die noch nicht begonnen haben, werden abgesagt und neu gelegt; vergangene
 * und laufende bleiben. Ein neuer Termin, der einen laufenden eigenen
 * überschneidet, entsteht nicht.
 */
create function public.serie_aendern(
  p_id uuid, p_beginn time, p_ende time, p_titel text, p_gueltig_bis date default null,
  p_verdraengen boolean default false
)
returns table (angelegt integer, abgesagt integer, verdraengt integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s        public.serien;
  v_titel    text := nullif(btrim(coalesce(p_titel, '')), '');
  v_ab       date := private.heute();
  v_bis      date;
  v_t        record;
  v_b        uuid;
  v_im_weg   integer;
  v_angelegt integer := 0;
  v_abgesagt integer := 0;
  v_weg      integer := 0;
begin
  perform private.pruefe_platzverwaltung();
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'serie_aendern', 'serie_id', p_id)::text, true);

  select * into v_s from public.serien where id = p_id for update;
  if not found then
    raise exception 'Diese Serie gibt es nicht.' using errcode = 'no_data_found';
  end if;
  perform private.pruefe_platz_aktiv(v_s.platz_id);
  if p_beginn is null or p_ende is null or p_ende <= p_beginn then
    raise exception 'Die Endzeit muss nach der Startzeit liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if v_titel is null then
    raise exception 'Bitte einen Titel angeben.' using errcode = 'invalid_parameter_value';
  end if;
  v_bis := coalesce(p_gueltig_bis, v_s.gueltig_bis);
  if v_bis < v_s.gueltig_ab then
    raise exception 'Das Ende darf nicht vor dem Beginn der Serie liegen.' using errcode = 'invalid_parameter_value';
  end if;

  -- Kollisionen: alles, was der neuen Lage im Weg liegt und nicht zu dieser
  -- Serie gehört. Die eigenen Termine werden ohnehin abgesagt.
  select count(*)::integer into v_im_weg
  from private.serientermine(v_s.wochentag, p_beginn, p_ende, greatest(v_s.gueltig_ab, v_ab), v_bis) t
  join public.belegungen b
    on b.platz_id = v_s.platz_id and b.storniert_am is null and b.zeit && tstzrange(t.beginn, t.ende, '[)')
   and b.serie_id is distinct from p_id
  where t.beginn > now()
    and not exists (select 1 from public.belegungen e
                     where e.serie_id = p_id and e.storniert_am is null and lower(e.zeit) <= now()
                       and e.zeit && tstzrange(t.beginn, t.ende, '[)'));
  if v_im_weg > 0 and not coalesce(p_verdraengen, false) then
    raise exception '% Termine kollidieren mit bestehenden Buchungen. Vorschau ansehen und Verdrängen bestätigen.', v_im_weg
      using errcode = 'exclusion_violation';
  end if;

  -- Erst die Termine räumen, die noch nicht begonnen haben, dann neu legen.
  for v_b in
    select b.id from public.belegungen b
    where b.serie_id = p_id and b.storniert_am is null and lower(b.zeit) > now()
  loop
    perform private.belegung_stornieren(v_b, 'Serie geändert', null);
    v_abgesagt := v_abgesagt + 1;
  end loop;

  update public.serien set beginn = p_beginn, ende = p_ende, titel = v_titel, gueltig_bis = v_bis where id = p_id;

  for v_t in select * from private.serientermine(v_s.wochentag, p_beginn, p_ende, greatest(v_s.gueltig_ab, v_ab), v_bis) t
             where t.beginn > now() loop
    -- Ein laufender eigener Termin bleibt; heute entsteht dann kein zweiter.
    continue when exists (select 1 from public.belegungen e
                           where e.serie_id = p_id and e.storniert_am is null
                             and e.zeit && tstzrange(v_t.beginn, v_t.ende, '[)'));
    v_weg := v_weg + private.belegungen_verdraengen(v_s.platz_id, tstzrange(v_t.beginn, v_t.ende, '[)'), null, v_titel);
    insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, serie_id, titel, angelegt_von)
    values (v_s.platz_id, tstzrange(v_t.beginn, v_t.ende, '[)'), 'sperrung', v_s.belegungsart_id, p_id, v_titel,
            private.handelnde_person());
    v_angelegt := v_angelegt + 1;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return query select v_angelegt, v_abgesagt, v_weg;
end;
$$;

/**
 * Beendet eine Serie ab einem Tag. Storniert werden nur Termine ab diesem Tag,
 * die noch nicht begonnen haben; ein Tag vor heute gilt als heute.
 */
create function public.serie_beenden(p_id uuid, p_ab date default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s      public.serien;
  v_ab     date := greatest(coalesce(p_ab, private.heute()), private.heute());
  v_b      uuid;
  v_anzahl integer := 0;
begin
  perform private.pruefe_platzverwaltung();
  perform set_config('tcm.protokoll_sammel', jsonb_build_object('ereignis', 'serie_beenden', 'serie_id', p_id)::text, true);

  select * into v_s from public.serien where id = p_id for update;
  if not found then
    raise exception 'Diese Serie gibt es nicht.' using errcode = 'no_data_found';
  end if;

  for v_b in
    select b.id from public.belegungen b
    where b.serie_id = p_id and b.storniert_am is null
      and lower(b.zeit) >= (v_ab::timestamp) at time zone 'Europe/Berlin'
      and lower(b.zeit) > now()
  loop
    perform private.belegung_stornieren(v_b, 'Serie beendet', null);
    v_anzahl := v_anzahl + 1;
  end loop;

  -- gueltig_bis darf nicht vor gueltig_ab rutschen.
  update public.serien set gueltig_bis = greatest(v_ab - 1, gueltig_ab) where id = p_id;

  perform set_config('tcm.protokoll_sammel', '', true);
  return v_anzahl;
end;
$$;

/** Sagt einen einzelnen Termin einer Serie ab. */
create function public.serientermin_absagen(p_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_b public.belegungen;
begin
  perform private.pruefe_platzverwaltung();

  select * into v_b from public.belegungen where id = p_id for update;
  if not found then
    raise exception 'Diesen Termin gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_b.serie_id is null then
    raise exception 'Dieser Termin gehört zu keiner Serie.' using errcode = 'invalid_parameter_value';
  end if;
  if v_b.storniert_am is not null then
    return;
  end if;

  perform private.belegung_stornieren(p_id, coalesce(nullif(btrim(p_grund), ''), 'Fällt aus'), null);
end;
$$;

/** Alle Serien mit der Zahl ihrer künftigen Termine. */
create function public.serien_uebersicht()
returns table (
  id uuid, platz_name text, art_name text, titel text, wochentag integer, beginn time, ende time,
  gueltig_ab date, gueltig_bis date, kuenftige integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();
  return query
    select s.id, p.name, a.name, s.titel, s.wochentag, s.beginn, s.ende, s.gueltig_ab, s.gueltig_bis,
           (count(b.id) filter (where b.storniert_am is null and lower(b.zeit) > now()))::integer
    from public.serien s
    join public.plaetze p on p.id = s.platz_id
    join public.belegungsarten a on a.id = s.belegungsart_id
    left join public.belegungen b on b.serie_id = s.id
    group by s.id, p.name, a.name
    order by s.gueltig_bis desc, s.wochentag, s.beginn;
end;
$$;

/** Alle Plätze, auch stillgelegte, mit der Zahl ihrer offenen Belegungen. */
create function public.plaetze_uebersicht()
returns table (
  id uuid, name text, kurzname text, zusatz text, "position" integer, aktiv boolean, offene_belegungen integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_platzverwaltung();
  return query
    select p.id, p.name, p.kurzname, p.zusatz, p.position, p.aktiv,
           (count(b.id) filter (where b.storniert_am is null and upper(b.zeit) > now()))::integer
    from public.plaetze p
    left join public.belegungen b on b.platz_id = p.id
    group by p.id
    order by p.position, p.name;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Austritt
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
 * Paket 5: Künftige eigene Buchungen werden storniert, die Mitspieler
 * erfahren es; aus künftigen fremden Buchungen wird die Person ausgetragen,
 * der Bucher erfährt es. Vergangene Belegungen bleiben unberührt.
 *
 * Später ergänzen hier: Anmeldungen und Wartelistenplätze (Paket 7).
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
  v_m    public.mitgliedschaften;
  v_b    record;
  v_name text;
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

  -- Paket 5: künftige eigene Buchungen stornieren. Die Person selbst
  -- bekommt keine Storno-Nachricht, sie erfährt vom Austritt.
  v_name := private.person_name(v_m.person_id);
  for v_b in
    select b.id from public.belegungen b
    where b.person_id = v_m.person_id and b.sorte = 'buchung' and b.storniert_am is null and lower(b.zeit) > now()
    order by lower(b.zeit)
    for update
  loop
    perform private.belegung_stornieren(v_b.id, 'Mitgliedschaft beendet',
      format('Die Buchung am %s ist storniert, weil %s nicht mehr Mitglied ist.', private.belegung_text(v_b.id), v_name),
      v_m.person_id);
  end loop;

  -- Paket 5: aus künftigen fremden Buchungen austragen; die Buchung bleibt.
  for v_b in
    select b.id, b.person_id from public.belegungen b
    where b.storniert_am is null and lower(b.zeit) > now() and b.person_id is distinct from v_m.person_id
      and exists (select 1 from public.mitspieler m where m.belegung_id = b.id and m.person_id = v_m.person_id)
    order by lower(b.zeit)
    for update of b
  loop
    delete from public.mitspieler m where m.belegung_id = v_b.id and m.person_id = v_m.person_id;
    perform private.belegung_melden(v_b.id, v_b.person_id, 'mitspieler_weg', 'Ein Mitspieler fällt weg',
      format('%s spielt am %s nicht mit.', v_name, private.belegung_text(v_b.id)));
  end loop;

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
-- Rechte
-- ---------------------------------------------------------------------------

revoke execute on function
  private.serientermine(integer, time, time, date, date),
  private.sperrart(text),
  private.plaetze_der_sperrung(uuid[])
from public, anon, authenticated;

grant execute on function
  public.buchung_umsetzen(uuid, uuid, timestamptz, text),
  public.sperrung_anlegen(uuid[], timestamptz, timestamptz, text, text, boolean),
  public.sperrung_aendern(uuid, uuid[], timestamptz, timestamptz, text, text, boolean),
  public.sperrung_aufheben(uuid, text),
  public.serie_vorschau(uuid, integer, time, time, date, date),
  public.serie_anlegen(uuid, text, integer, time, time, date, date, text, boolean),
  public.serie_aendern(uuid, time, time, text, date, boolean),
  public.serie_beenden(uuid, date),
  public.serientermin_absagen(uuid, text),
  public.serien_uebersicht(),
  public.plaetze_uebersicht()
to authenticated;
