-- ===========================================================================
-- Umbau Paket 7: Die Gebühr der Veranstaltungen
--
-- Spezifikation: docs/umbau/07-veranstaltungen-arbeitsdienst.md, Abschnitt 5,
-- Entscheidungen 1 bis 3.
--
--   Lauf          private.veranstaltungsgebuehren_erzeugen (pg_cron alle 15
--                 Minuten): mit dem Anmeldeschluss je Anmeldung eine Forderung
--   Danach        private.anmeldung_gebuehr_abgleichen per create or replace:
--                 die eine Stelle für jede Änderung durch die Verwaltung
--   Absage        private.veranstaltung_gebuehren_absagen per create or
--                 replace
--   Hilfen        veranstaltung_gebuehr_text, veranstaltung_erstatten_melden,
--                 veranstaltung_gebuehren_nachholen (Lauf, Abmelden und
--                 Austritt zwischen Schluss und Lauf), anmeldung_gebuehren
--
-- Nach den Entscheidungen von Lucas zu PR 226: Der Lauf fasst nur
-- Veranstaltungen mit Gebühr an; der Abgleich rechnet gegen die Summe aller
-- nicht stornierten Gebühren (bezahlt bleibt stehen, Nachtrag oder
-- veranstaltung_erstatten über den Unterschied).
--
-- Die Gebühr entsteht erst mit dem Schluss. Vorher berührt keine Anmeldung,
-- Änderung, Abmeldung, Absage und kein Austritt eine Forderung (5.2); so
-- steckt vor dem Schluss nie eine Gebühr in einer Bankdatei. Danach gleicht
-- nur die Verwaltung ab (anmeldung_anlegen, anmeldung_setzen,
-- anmeldung_abmelden rufen abgleichen schon seit 20270101002100); meldet
-- sich ein Mitglied selbst ab, bleibt die Gebühr (Entscheidung 2).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

/** „Sommerfest am 06.11.2026 (3 Personen)“, wie bisher; höchstens 200 Zeichen. */
create function private.veranstaltung_gebuehr_text(p_titel text, p_beginn timestamptz, p_personen integer)
returns text
language sql
stable
set search_path = ''
as $$
  select left(p_titel, 160) || ' am ' || to_char(p_beginn at time zone 'Europe/Berlin', 'DD.MM.YYYY')
      || case when p_personen > 1 then ' (' || p_personen || ' Personen)' else '' end;
$$;

/**
 * veranstaltung_erstatten an alle mit vollen Rechten, mit der Veranstaltung.
 * Je Empfänger nur einmal, solange eine solche Nachricht zu derselben
 * Veranstaltung und derselben Person ungelesen ist: Jeder weitere Abgleich
 * sieht dieselbe bezahlte Gebühr wieder.
 */
create function private.veranstaltung_erstatten_melden(
  p_veranstaltung uuid, p_betrifft uuid, p_titel text, p_text text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_empfaenger uuid;
  v_id         uuid;
begin
  for v_empfaenger in select distinct v.person_id from private.personen_mit_vollen_rechten() v loop
    continue when exists (select 1 from public.benachrichtigungen n
                           where n.veranstaltung_id = p_veranstaltung and n.empfaenger_id = v_empfaenger
                             and n.art = 'veranstaltung_erstatten' and n.gelesen_am is null
                             and n.betrifft_id is not distinct from p_betrifft);
    v_id := private.benachrichtigen(v_empfaenger, p_betrifft, 'veranstaltung_erstatten', p_titel, p_text);
    update public.benachrichtigungen set veranstaltung_id = p_veranstaltung where id = v_id;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.1 Der Lauf
-- ---------------------------------------------------------------------------

/**
 * Die Gebühren einer Veranstaltung mit Gebühr, deren Schluss erreicht ist:
 * je Anmeldung mit Stand angemeldet eine Forderung, dann gebuehren_am. Ohne
 * Wirkung, wenn die Veranstaltung keine Gebühr hat (dann bleibt
 * gebuehren_am leer, Entscheidung von Lucas zu PR 226), nicht
 * veröffentlicht, ohne Anmeldung, schon erfasst oder vor dem Schluss ist. Der Aufrufer hält die Zeile gesperrt: der Lauf und das Abmelden
 * durch das Mitglied (zwischen Schluss und Lauf, Entscheidung 2), ebenso
 * der Austritt.
 *
 * Die Forderung: Person der Anmeldung, ihre Mitgliedschaft am Tag der
 * Veranstaltung, Betrag gebuehr_cent * (1 + begleitpersonen), fällig ab
 * heute.
 */
create or replace function private.veranstaltung_gebuehren_nachholen(p_veranstaltung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v   public.veranstaltungen;
  v_a   record;
  v_f   uuid;
  v_tag date;
begin
  select * into v_v from public.veranstaltungen v
   where v.id = p_veranstaltung and v.stand = 'veroeffentlicht' and v.mit_anmeldung and v.gebuehren_am is null
     and coalesce(v.gebuehr_cent, 0) > 0 and private.veranstaltung_schluss(v) <= now();
  if not found then
    return;
  end if;

  v_tag := (v_v.beginn at time zone 'Europe/Berlin')::date;
  for v_a in
    select a.id, a.person_id, 1 + a.begleitpersonen as personen
    from public.anmeldungen a
    where a.veranstaltung_id = p_veranstaltung and a.stand = 'angemeldet'
    order by a.angemeldet_am, a.id
  loop
    v_f := private.forderung_anlegen(
      v_a.person_id, private.mitgliedschaft_am(v_a.person_id, v_tag), 'veranstaltung',
      v_v.gebuehr_cent * v_a.personen,
      private.veranstaltung_gebuehr_text(v_v.titel, v_v.beginn, v_a.personen), null, private.heute());
    update public.forderungen set anmeldung_id = v_a.id where id = v_f;
  end loop;

  update public.veranstaltungen set gebuehren_am = now() where id = p_veranstaltung;
end;
$$;

/**
 * Der Lauf (pg_cron alle 15 Minuten). Für jede veröffentlichte Veranstaltung
 * mit Anmeldung und Gebühr, deren Schluss erreicht ist und die noch nicht
 * erfasst ist: Zeile sperren, je Anmeldung mit Stand angemeldet eine
 * Forderung, dann gebuehren_am setzen (private.veranstaltung_gebuehren_
 * nachholen). Veranstaltungen ohne Gebühr fasst er nicht an. Einmal je
 * Veranstaltung: Eine von Hand stornierte Gebühr entsteht nicht neu.
 *
 * Die Forderung: Person der Anmeldung, ihre Mitgliedschaft am Tag der
 * Veranstaltung, Betrag gebuehr_cent * (1 + begleitpersonen), fällig ab dem
 * Tag des Laufs. Eine Veranstaltung, deren Zeile gerade jemand ändert,
 * überspringt er; der nächste Lauf nimmt sie. Jede in einem eigenen
 * Ausnahmeblock (lauf_gescheitert). Liefert die Zahl der erfassten
 * Veranstaltungen.
 */
create function private.veranstaltungsgebuehren_erzeugen()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id   uuid;
  v_v    public.veranstaltungen;
  v_zahl integer := 0;
  v_text text;
begin
  -- Zwei Läufe gleichzeitig: der zweite wartet.
  perform pg_advisory_xact_lock(hashtext('veranstaltungsgebuehren_erzeugen'));

  for v_id in
    select v.id from public.veranstaltungen v
    where v.stand = 'veroeffentlicht' and v.mit_anmeldung and v.gebuehren_am is null
      and coalesce(v.gebuehr_cent, 0) > 0 and coalesce(v.anmeldeschluss, v.beginn) <= now()
    order by coalesce(v.anmeldeschluss, v.beginn), v.id
  loop
    begin
      -- Sperren und erneut prüfen: inzwischen abgesagt, erfasst oder der
      -- Schluss verschoben, dann nichts.
      select * into v_v from public.veranstaltungen v
       where v.id = v_id and v.stand = 'veroeffentlicht' and v.mit_anmeldung and v.gebuehren_am is null
         and coalesce(v.gebuehr_cent, 0) > 0 and coalesce(v.anmeldeschluss, v.beginn) <= now()
       for update skip locked;
      continue when not found;

      perform private.veranstaltung_gebuehren_nachholen(v_id);
      v_zahl := v_zahl + 1;
    exception when others then
      get stacked diagnostics v_text = message_text;
      perform private.lauf_fehler('Veranstaltungsgebühren',
        coalesce((select v.titel from public.veranstaltungen v where v.id = v_id), v_id::text), v_text);
    end;
  end loop;

  return v_zahl;
end;
$$;

select cron.schedule('veranstaltungsgebuehren', '*/15 * * * *', 'select private.veranstaltungsgebuehren_erzeugen()');

-- ---------------------------------------------------------------------------
-- 5.3 Nach dem Schluss
-- ---------------------------------------------------------------------------

/**
 * DIE EINE STELLE für die Gebühr einer Anmeldung nach dem Lauf. Aufgerufen
 * von anmeldung_anlegen, anmeldung_setzen und anmeldung_abmelden (nur
 * Verwaltung); die Aufrufer halten die Zeile der Veranstaltung gesperrt.
 * Wirkt nur, wenn gebuehren_am gesetzt und die Veranstaltung nicht abgesagt
 * ist.
 *
 *   Soll   gebuehr_cent * (1 + begleitpersonen) bei Stand angemeldet, sonst 0
 *   fest   die nicht stornierten Gebühren, die bezahlt sind oder in einer
 *          Bankdatei oder eingereichten Lastschrift stecken
 *   offen  die übrigen nicht stornierten Gebühren
 *
 * Gerechnet wird gegen die Summe aller nicht stornierten Gebühren, damit
 * nichts doppelt entsteht (Entscheidung von Lucas zu PR 226):
 *
 *   - Eine erlassene Gebühr: Es bleibt alles, wie es ist (wie bisher).
 *   - Rest = Soll - fest. Eine offene Gebühr über genau den Rest bleibt,
 *     jede andere offene wird storniert (Grund „Abgemeldet“ oder
 *     „Begleitpersonen geändert“).
 *   - Fehlt danach etwas, entsteht eine Gebühr über den Rest, fällig ab
 *     heute; gibt es schon feste, ist es ein Nachtrag („… (Nachtrag,
 *     1 Person)“).
 *   - Ist fest größer als das Soll: Feste in einer Bankdatei bekommen
 *     storno_offen (private.forderung_stornieren, sie bleiben stehen), für
 *     den Rest der zu viel bezahlten Summe bekommt die Verwaltung
 *     veranstaltung_erstatten. Meldet die Verwaltung ganz ab, ist das der
 *     volle bezahlte Betrag.
 */
create or replace function private.anmeldung_gebuehr_abgleichen(p_anmeldung uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a        public.anmeldungen;
  v_v        public.veranstaltungen;
  v_soll     integer;
  v_bezahlt  integer;
  v_einzug   integer;
  v_rest     integer;
  v_zuviel   integer;
  v_passt    boolean := false;
  v_f        record;
  v_grund    text;
  v_id       uuid;
  v_personen integer;
begin
  select * into v_a from public.anmeldungen where id = p_anmeldung;
  if not found then
    return;
  end if;
  select * into v_v from public.veranstaltungen where id = v_a.veranstaltung_id;
  if v_v.gebuehren_am is null or v_v.stand <> 'veroeffentlicht' then
    return;
  end if;

  perform 1 from public.forderungen f
   where f.anmeldung_id = p_anmeldung and f.art = 'veranstaltung' and f.storniert_am is null
   for update;

  if exists (select 1 from public.forderungen f
              where f.anmeldung_id = p_anmeldung and f.art = 'veranstaltung' and f.storniert_am is null
                and private.forderung_stand(f.id) = 'erlassen') then
    return;
  end if;

  v_soll := case when v_a.stand = 'angemeldet' then coalesce(v_v.gebuehr_cent, 0) * (1 + v_a.begleitpersonen) else 0 end;
  v_grund := case when v_a.stand = 'angemeldet' then 'Begleitpersonen geändert' else 'Abgemeldet' end;

  select coalesce(sum(x.betrag_cent) filter (where x.klasse = 'bezahlt'), 0),
         coalesce(sum(x.betrag_cent) filter (where x.klasse = 'einzug'), 0)
    into v_bezahlt, v_einzug
  from private.anmeldung_gebuehren(p_anmeldung) x;
  v_rest := v_soll - v_bezahlt - v_einzug;

  -- Offene Gebühren: eine über genau den Rest bleibt, die anderen gehen.
  for v_f in
    select x.id, x.betrag_cent from private.anmeldung_gebuehren(p_anmeldung) x
     where x.klasse = 'offen' order by x.angelegt_am desc, x.id desc
  loop
    if v_rest > 0 and not v_passt and v_f.betrag_cent = v_rest then
      v_passt := true;
    else
      perform private.forderung_stornieren(v_f.id, v_grund);
    end if;
  end loop;

  if v_rest > 0 and not v_passt then
    if v_bezahlt + v_einzug = 0 then
      v_personen := 1 + v_a.begleitpersonen;
      v_id := private.forderung_anlegen(
        v_a.person_id,
        private.mitgliedschaft_am(v_a.person_id, (v_v.beginn at time zone 'Europe/Berlin')::date),
        'veranstaltung', v_rest,
        private.veranstaltung_gebuehr_text(v_v.titel, v_v.beginn, v_personen), null, private.heute());
    else
      v_personen := greatest(round(v_rest::numeric / nullif(v_v.gebuehr_cent, 0))::integer, 1);
      v_id := private.forderung_anlegen(
        v_a.person_id,
        private.mitgliedschaft_am(v_a.person_id, (v_v.beginn at time zone 'Europe/Berlin')::date),
        'veranstaltung', v_rest,
        left(v_v.titel, 160) || ' am ' || to_char(v_v.beginn at time zone 'Europe/Berlin', 'DD.MM.YYYY')
          || ' (Nachtrag, ' || v_personen || case when v_personen = 1 then ' Person)' else ' Personen)' end,
        null, private.heute());
    end if;
    update public.forderungen set anmeldung_id = p_anmeldung where id = v_id;
  end if;

  if v_rest < 0 then
    v_zuviel := -v_rest;
    -- Zuerst, was in einer Bankdatei steckt: storno_offen, es bleibt stehen.
    for v_f in
      select x.id, x.betrag_cent from private.anmeldung_gebuehren(p_anmeldung) x
       where x.klasse = 'einzug' order by x.angelegt_am desc, x.id desc
    loop
      exit when v_zuviel <= 0;
      perform private.forderung_stornieren(v_f.id, v_grund);
      v_zuviel := v_zuviel - v_f.betrag_cent;
    end loop;
    -- Dann, was zu viel bezahlt ist.
    v_zuviel := least(greatest(v_zuviel, 0), v_bezahlt);
    if v_zuviel > 0 then
      perform private.veranstaltung_erstatten_melden(v_v.id, v_a.person_id, 'Gebühr erstatten',
        format('%s hat für %s %s bezahlt, die Gebühr beträgt jetzt %s (%s). Bitte %s von Hand erstatten.',
               private.person_name(v_a.person_id), v_v.titel, private.euro(v_bezahlt), private.euro(v_soll),
               v_grund, private.euro(v_zuviel)));
    end if;
  end if;
end;
$$;

/**
 * Die nicht stornierten Gebühren einer Anmeldung mit ihrer Klasse für den
 * Abgleich: bezahlt, einzug (steckt in einer Bankdatei oder eingereichten
 * Lastschrift, ein Storno bliebe stehen), erlassen oder offen.
 */
create function private.anmeldung_gebuehren(p_anmeldung uuid)
returns table (id uuid, betrag_cent integer, angelegt_am timestamptz, klasse text)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.betrag_cent, f.angelegt_am,
         case when x.stand in ('bezahlt', 'erlassen') then x.stand
              when x.stand = 'im_einzug'
                or (x.stand = 'angekuendigt' and private.forderung_einzugsstand(f.id) is distinct from 'entwurf') then 'einzug'
              else 'offen' end
  from public.forderungen f
  cross join lateral (select private.forderung_stand(f.id) as stand) x
  where f.anmeldung_id = p_anmeldung and f.art = 'veranstaltung' and f.storniert_am is null;
$$;

-- ---------------------------------------------------------------------------
-- 5.4 Absage
-- ---------------------------------------------------------------------------

/**
 * Die Gebühren bei einer Absage (aus veranstaltung_absagen; die Zeile ist
 * gesperrt, die Angemeldeten haben ihre Nachricht schon). Vor dem Lauf:
 * nichts. Danach jede nicht stornierte Gebühr über
 * private.forderung_stornieren (Grund „Veranstaltung abgesagt“); was in
 * einer Bankdatei steckt, bleibt mit storno_offen. Erlassene bleiben still.
 * Für bezahlte bekommt die Verwaltung eine Nachricht mit Zahl und Summe.
 *
 * Liefert storniert (wirklich storniert) und verbleibend (bezahlt oder in
 * einer Bankdatei; erlassene zählen nicht).
 */
create or replace function private.veranstaltung_gebuehren_absagen(p_veranstaltung uuid)
returns table (storniert integer, verbleibend integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v          public.veranstaltungen;
  v_f          record;
  v_storniert  integer := 0;
  v_bleibt     integer := 0;
  v_bezahlt    integer := 0;
  v_summe      integer := 0;
begin
  select * into v_v from public.veranstaltungen where id = p_veranstaltung;
  if v_v.gebuehren_am is null then
    return query select 0, 0;
    return;
  end if;

  for v_f in
    select x.id, x.betrag_cent, x.stand
    from (select f.id, f.betrag_cent, f.angelegt_am, private.forderung_stand(f.id) as stand
            from public.forderungen f
            join public.anmeldungen a on a.id = f.anmeldung_id
           where a.veranstaltung_id = p_veranstaltung and f.art = 'veranstaltung' and f.storniert_am is null
           for update of f) x
    order by x.angelegt_am, x.id
  loop
    if v_f.stand = 'erlassen' then
      continue;
    elsif v_f.stand = 'bezahlt' then
      v_bezahlt := v_bezahlt + 1;
      v_summe := v_summe + v_f.betrag_cent;
      v_bleibt := v_bleibt + 1;
    else
      perform private.forderung_stornieren(v_f.id, 'Veranstaltung abgesagt');
      if exists (select 1 from public.forderungen f where f.id = v_f.id and f.storniert_am is not null) then
        v_storniert := v_storniert + 1;
      else
        v_bleibt := v_bleibt + 1;
      end if;
    end if;
  end loop;

  if v_bezahlt > 0 then
    perform private.veranstaltung_erstatten_melden(p_veranstaltung, null, 'Gebühren erstatten: ' || v_v.titel,
      format('%s %s ist abgesagt. %s bezahlte %s über zusammen %s %s von Hand zu erstatten.',
             v_v.titel, private.veranstaltung_wann(v_v.beginn, v_v.ende, v_v.ort), v_bezahlt,
             case when v_bezahlt = 1 then 'Gebühr' else 'Gebühren' end, private.euro(v_summe),
             case when v_bezahlt = 1 then 'ist' else 'sind' end));
  end if;

  return query select v_storniert, v_bleibt;
end;
$$;

revoke execute on function
  private.veranstaltung_gebuehr_text(text, timestamptz, integer),
  private.veranstaltung_erstatten_melden(uuid, uuid, text, text),
  private.veranstaltungsgebuehren_erzeugen(),
  private.anmeldung_gebuehren(uuid)
from public, anon, authenticated;
