-- ===========================================================================
-- Umbau Paket 4: Zahlungen, Stand einer Forderung, Forderungen von Hand
--
-- Spezifikation: docs/umbau/04-geld.md, Abschnitte 2.3, 3 und 5.
--
--   Tabelle     zahlungen (neu): nur anlegen, keine Teilzahlung
--   Stand       private.forderung_stand (zweite Fassung: storniert,
--               erlassen, bezahlt, offen), private.forderung_bezahlt
--               (ersetzt den Platzhalter aus Paket 3)
--   Von Hand    forderung_anlegen, zahlung_erfassen, forderung_erlassen,
--               forderung_stornieren, zahlungen_erfassen,
--               forderungen_erlassen, zahlung_zuruecknehmen
--   Storno      private.forderung_stornieren (ersetzt die Fassung aus
--               Paket 3 um die Prüfung aus 5.2)
--
-- Was an Lastschriften hängt (eine angekündigte Forderung aus der
-- Lastschrift nehmen, eine Klärung an der Rückgabe auflösen), steht in
-- Anweisungen, die nur bei den Ständen angekuendigt, im_einzug und
-- zur_klaerung laufen. Diese Stände kennt der Stand erst mit
-- 20270101001400_einzug.sql; dort entstehen auch die aufgerufenen
-- Funktionen private.forderung_aus_lastschrift, private.forderung_einzugsstand
-- und private.klaerung_nach_hand. PL/pgSQL löst Namen beim Ausführen auf.
--
-- Die Fremdschlüssel von zahlungen auf lastschriften und rueckgaben kommen
-- in 20270101001400_einzug.sql dazu, weil die Tabellen erst dort entstehen.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 2.3 zahlungen (neu)
-- ---------------------------------------------------------------------------
create table public.zahlungen (
  id             uuid primary key default gen_random_uuid(),
  forderung_id   uuid not null references public.forderungen (id) on delete restrict,
  betrag_cent    integer not null,
  datum          date not null,
  weg            public.zahlungsweg not null,
  quelle         public.zahlungsquelle not null,
  lastschrift_id uuid,
  rueckgabe_id   uuid,
  notiz          text,
  gebucht_von    uuid references public.personen (id) on delete set null,
  -- clock_timestamp: Auch in einer Transaktion hat jede Zahlung ihren
  -- eigenen Zeitpunkt; "die letzte Zahlung" (zahlung_zuruecknehmen) ist so
  -- eindeutig.
  angelegt_am    timestamptz not null default clock_timestamp(),
  constraint zahlungen_betrag_nicht_null check (betrag_cent <> 0),
  constraint zahlungen_datum_nicht_kuenftig check (datum <= (now() at time zone 'Europe/Berlin')::date),
  constraint zahlungen_lastschrift_bei_quelle check (quelle = 'hand' or lastschrift_id is not null),
  constraint zahlungen_weg_passt_zur_quelle check ((weg = 'lastschrift') = (quelle in ('lastschrift', 'rueckgabe'))),
  constraint zahlungen_notiz_laenge check (char_length(notiz) <= 500)
);

comment on table public.zahlungen is
  'Jede Bewegung zu einer Forderung, immer über den vollen Betrag, plus oder minus. Nur anlegen: Eine falsche Zahlung hebt eine Gegenzahlung auf.';
comment on column public.zahlungen.betrag_cent is 'Der volle Betrag der Forderung; negativ bei einer Gegenzahlung.';
comment on column public.zahlungen.rueckgabe_id is 'Gesetzt, wenn die Zahlung aus einer Rückgabe oder ihrer Folge stammt.';
comment on column public.zahlungen.gebucht_von is 'Wer von Hand gebucht hat; leer beim Lauf und nach "Konto löschen".';

create index zahlungen_forderung_idx on public.zahlungen (forderung_id, angelegt_am);
create index zahlungen_lastschrift_idx on public.zahlungen (lastschrift_id) where lastschrift_id is not null;
create index zahlungen_rueckgabe_idx on public.zahlungen (rueckgabe_id) where rueckgabe_id is not null;
create index zahlungen_gebucht_von_idx on public.zahlungen (gebucht_von);

/**
 * Nur anlegen (Spezifikation 2.3). Ändern und Löschen scheitern, auch für
 * den Eigentümer der Tabelle. Ausgenommen: gebucht_von wird leer, wenn die
 * Person gelöscht ist ("Konto löschen").
 */
create function private.zahlung_nur_anlegen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP in ('DELETE', 'TRUNCATE') then
    raise exception 'Zahlungen werden nie gelöscht. Eine falsche Zahlung hebt eine Gegenzahlung auf.'
      using errcode = 'check_violation';
  end if;

  if (to_jsonb(new) - 'gebucht_von') <> (to_jsonb(old) - 'gebucht_von')
     or (new.gebucht_von is distinct from old.gebucht_von
         and not (new.gebucht_von is null
                  and exists (select 1 from public.personen p where p.id = old.gebucht_von and p.geloescht_am is not null))) then
    raise exception 'Zahlungen werden nie geändert. Eine falsche Zahlung hebt eine Gegenzahlung auf.'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger zahlungen_nur_anlegen
  before update or delete on public.zahlungen
  for each row execute function private.zahlung_nur_anlegen();

create trigger zahlungen_nicht_leeren
  before truncate on public.zahlungen
  for each statement execute function private.zahlung_nur_anlegen();

/**
 * Keine Teilzahlung (Spezifikation 2.3): Jede Zahlung lautet über den vollen
 * Betrag der Forderung, und danach ist die Summe aller Zahlungen 0 oder der
 * Betrag. Dasselbe gilt je Weg: Eine Gegenzahlung hebt eine Zahlung
 * desselben Wegs auf, sonst stimmte "erlassen" nicht mehr.
 */
create function private.zahlung_pruefen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_betrag integer;
  v_summe  bigint;
  v_weg    bigint;
begin
  select f.betrag_cent into v_betrag from public.forderungen f where f.id = new.forderung_id for update;

  if abs(new.betrag_cent) <> v_betrag then
    raise exception 'Eine Zahlung lautet immer über den vollen Betrag der Forderung.' using errcode = 'check_violation';
  end if;

  select coalesce(sum(z.betrag_cent), 0), coalesce(sum(z.betrag_cent) filter (where z.weg = new.weg), 0)
    into v_summe, v_weg
  from public.zahlungen z where z.forderung_id = new.forderung_id;

  if v_summe + new.betrag_cent not in (0, v_betrag) or v_weg + new.betrag_cent not in (0, v_betrag) then
    raise exception 'Die Forderung wäre damit nicht genau einmal bezahlt.' using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger zahlungen_pruefen
  before insert on public.zahlungen
  for each row execute function private.zahlung_pruefen();

-- Ohne Notiz (sie kann Namen enthalten); ein Lauf schreibt einen
-- Sammeleintrag.
create trigger zahlungen_protokollieren
  after insert or update or delete on public.zahlungen
  for each row execute function private.protokollieren(
    '', 'notiz', 'forderung_id,betrag_cent,weg', '', 'sammeln');

alter table public.zahlungen enable row level security;

grant select on public.zahlungen to authenticated;
create policy zahlungen_lesen on public.zahlungen
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- 3. Stand einer Forderung (zweite Fassung)
-- ---------------------------------------------------------------------------

/**
 * DIE EINZIGE STELLE, die den Stand einer Forderung kennt (Spezifikation 3).
 * Zweite Fassung: storniert, erlassen, bezahlt, offen. Die Stände aus
 * Lastschriften und Rückgaben ergänzt 20270101001400_einzug.sql.
 */
create or replace function private.forderung_stand(p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
           when f.storniert_am is not null then 'storniert'
           when z.erlass = f.betrag_cent then 'erlassen'
           when z.summe = f.betrag_cent then 'bezahlt'
           else 'offen'
         end
  from public.forderungen f
  cross join lateral (
    select coalesce(sum(x.betrag_cent), 0) as summe,
           coalesce(sum(x.betrag_cent) filter (where x.weg = 'erlass'), 0) as erlass
    from public.zahlungen x where x.forderung_id = f.id) z
  where f.id = p_id;
$$;

/**
 * ERWEITERUNGSSTELLE aus Paket 3, jetzt mit Inhalt: bezahlt oder erlassen.
 */
create or replace function private.forderung_bezahlt(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(private.forderung_stand(p_id) in ('bezahlt', 'erlassen'), false);
$$;

-- ---------------------------------------------------------------------------
-- 5.2 Prüfung je Stand
-- ---------------------------------------------------------------------------

/** Legt eine Zahlung an. Die eine Stelle für insert into zahlungen. */
create function private.zahlung_buchen(
  p_forderung   uuid,
  p_betrag_cent integer,
  p_weg         public.zahlungsweg,
  p_quelle      public.zahlungsquelle,
  p_datum       date,
  p_notiz       text,
  p_lastschrift uuid default null,
  p_rueckgabe   uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.zahlungen (forderung_id, betrag_cent, datum, weg, quelle, lastschrift_id, rueckgabe_id,
                                notiz, gebucht_von)
  values (p_forderung, p_betrag_cent, p_datum, p_weg, p_quelle, p_lastschrift, p_rueckgabe,
          nullif(btrim(coalesce(p_notiz, '')), ''),
          case when p_quelle = 'hand' then private.handelnde_person() end)
  returning id into v_id;
  return v_id;
end;
$$;

/**
 * Prüft eine Forderung vor Zahlung, Erlass oder Storno von Hand (5.2) und
 * liefert ihren Stand davor. p_aktion: zahlung, erlass, storno.
 *
 *   offen, ruecklaeufer, zur_klaerung   erlaubt
 *   angekuendigt, Einzug im Entwurf     erlaubt; die Forderung verlässt die
 *                                       Lastschrift (6.3)
 *   angekuendigt, Datei erzeugt         abgewiesen
 *   im_einzug                           abgewiesen
 *   bezahlt, erlassen, storniert        abgewiesen
 */
create function private.forderung_hand_pruefen(p_id uuid, p_aktion text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stand text;
begin
  perform 1 from public.forderungen where id = p_id for update;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  v_stand := private.forderung_stand(p_id);

  if v_stand = 'storniert' then
    raise exception 'Diese Forderung ist bereits storniert.' using errcode = 'check_violation';
  elsif v_stand in ('bezahlt', 'erlassen') then
    if p_aktion = 'storno' then
      raise exception 'Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.'
        using errcode = 'check_violation';
    elsif v_stand = 'bezahlt' then
      raise exception 'Diese Forderung ist bereits bezahlt.' using errcode = 'check_violation';
    else
      raise exception 'Diese Forderung ist bereits erlassen.' using errcode = 'check_violation';
    end if;
  elsif v_stand = 'im_einzug' then
    raise exception 'Diese Forderung steckt in einer eingereichten Lastschrift. Das geht erst, wenn die Lastschrift eingezogen oder zurückgegeben ist.'
      using errcode = 'check_violation';
  elsif v_stand = 'angekuendigt' then
    -- Wirft nach der Datei: "Für diese Forderung ist schon eine Bankdatei
    -- erzeugt. Bitte zuerst die Datei verwerfen."
    perform private.forderung_aus_lastschrift(p_id);
  end if;

  return v_stand;
end;
$$;

/**
 * ERWEITERUNGSSTELLE aus Paket 3, ergänzt um 5.2. Storniert eine Forderung.
 *
 * Bezahlt oder erlassen: abgewiesen. Angekündigt in einem Einzug im
 * Entwurf: Die Forderung verlässt die Lastschrift. Steckt sie in einer
 * Bankdatei oder einer eingereichten Lastschrift, bleibt sie stehen, und die
 * Verwaltung bekommt eine Nachricht mit Person und Forderung; so trifft es
 * die Aufrufer aus Paket 3 (Korrektur der Beitragsart, Austritt,
 * Schlüssel), die nur Unbezahltes stornieren. Die RPC forderung_stornieren
 * weist diese Fälle vorher mit einer Meldung ab (forderung_hand_pruefen).
 * Eine Forderung in Klärung löst die Rückgabe auf (Auflösung storniert).
 */
create or replace function private.forderung_stornieren(p_id uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_f     public.forderungen;
  v_stand text;
begin
  select * into v_f from public.forderungen where id = p_id for update;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_f.storniert_am is not null then
    raise exception 'Diese Forderung ist bereits storniert.' using errcode = 'check_violation';
  end if;

  v_stand := private.forderung_stand(p_id);

  if v_stand in ('bezahlt', 'erlassen') then
    raise exception 'Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.'
      using errcode = 'check_violation';
  end if;

  if v_stand = 'angekuendigt' then
    if private.forderung_einzugsstand(p_id) <> 'entwurf' then
      v_stand := 'im_einzug';
    else
      perform private.forderung_aus_lastschrift(p_id);
    end if;
  end if;

  if v_stand = 'im_einzug' then
    perform private.verwaltung_benachrichtigen(v_f.person_id, 'storno_offen', 'Storno steht aus',
      format('„%s“ von %s über %s sollte storniert werden (%s). Die Forderung steckt aber in einer Bankdatei oder einer eingereichten Lastschrift und bleibt stehen. Bitte nach dem Einzug von Hand klären.',
             v_f.bezeichnung, private.person_name(v_f.person_id), private.euro(v_f.betrag_cent),
             coalesce(nullif(btrim(coalesce(p_grund, '')), ''), 'ohne Grund')));
    return;
  end if;

  update public.forderungen set
    storniert_am  = now(),
    storniert_von = private.handelnde_person(),
    storno_grund  = left(nullif(btrim(coalesce(p_grund, '')), ''), 500)
  where id = p_id;

  if v_stand = 'zur_klaerung' then
    perform private.klaerung_nach_hand(p_id, 'storniert');
  end if;
end;
$$;

/** Der Name der Person einer Forderung, für die Meldungen der Stapel. */
create function private.forderung_person_name(p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select private.person_name(f.person_id) from public.forderungen f where f.id = p_id;
$$;

/** Prüft Text auf Pflicht und Länge und liefert ihn ohne Ränder. */
create function private.pflichttext(p_text text, p_feld text, p_hoechstens integer)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_text text := nullif(btrim(coalesce(p_text, '')), '');
begin
  if v_text is null then
    raise exception 'Bitte % angeben.', p_feld using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_text) > p_hoechstens then
    raise exception 'Der Text ist zu lang, höchstens % Zeichen.', p_hoechstens
      using errcode = 'invalid_parameter_value';
  end if;
  return v_text;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.2 und 5.3 als Hilfen, damit Einzel- und Stapel-RPC dasselbe tun
-- ---------------------------------------------------------------------------

create function private.zahlung_von_hand(p_forderung uuid, p_weg public.zahlungsweg, p_datum date, p_notiz text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stand text;
begin
  v_stand := private.forderung_hand_pruefen(p_forderung, 'zahlung');
  perform private.zahlung_buchen(p_forderung, (select betrag_cent from public.forderungen where id = p_forderung),
                                 p_weg, 'hand', p_datum, p_notiz);
  if v_stand = 'zur_klaerung' then
    perform private.klaerung_nach_hand(p_forderung, 'bezahlt');
  end if;
end;
$$;

create function private.erlass_von_hand(p_forderung uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stand text;
begin
  v_stand := private.forderung_hand_pruefen(p_forderung, 'erlass');
  perform private.zahlung_buchen(p_forderung, (select betrag_cent from public.forderungen where id = p_forderung),
                                 'erlass', 'hand', private.heute(), p_grund);
  if v_stand = 'zur_klaerung' then
    perform private.klaerung_nach_hand(p_forderung, 'bezahlt');
  end if;
end;
$$;

/** Weg und Datum einer Zahlung von Hand prüfen. */
create function private.zahlung_eingabe_pruefen(p_weg public.zahlungsweg, p_datum date, p_notiz text)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_weg is null or p_weg not in ('ueberweisung', 'bar') then
    raise exception 'Eine Zahlung von Hand geht per Überweisung oder bar.' using errcode = 'invalid_parameter_value';
  end if;
  if p_datum > private.heute() then
    raise exception 'Das Datum der Zahlung darf nicht in der Zukunft liegen.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(p_notiz) > 500 then
    raise exception 'Die Notiz darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.1 Anlegen
-- ---------------------------------------------------------------------------

/**
 * Eine Forderung von Hand (ersetzt create_manual_charge). Jede Art außer dem
 * Schlüsselpfand. p_angaben: zeitraum, faellig_ab (Vorgabe heute),
 * mitgliedschaft_id (Vorgabe die laufende Mitgliedschaft der Person).
 */
create function public.forderung_anlegen(
  p_person      uuid,
  p_art         public.forderungsart,
  p_betrag_cent integer,
  p_bezeichnung text,
  p_angaben     jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_angaben  jsonb := coalesce(p_angaben, '{}'::jsonb);
  v_schl     text;
  v_bez      text;
  v_zeitraum text;
  v_faellig  date;
  v_m        uuid;
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.personen p where p.id = p_person and p.geloescht_am is null) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if p_art is null then
    raise exception 'Bitte die Art der Forderung angeben.' using errcode = 'invalid_parameter_value';
  end if;
  if p_art = 'schluesselpfand' then
    raise exception 'Das Schlüsselpfand entsteht über den Schlüssel der Mitgliedschaft.' using errcode = 'check_violation';
  end if;
  if p_betrag_cent is null or p_betrag_cent <= 0 then
    raise exception 'Der Betrag muss größer als 0 sein.' using errcode = 'invalid_parameter_value';
  end if;
  v_bez := private.pflichttext(p_bezeichnung, 'eine Bezeichnung', 200);

  if jsonb_typeof(v_angaben) <> 'object' then
    raise exception 'Die Angaben sind kein Objekt.' using errcode = 'invalid_parameter_value';
  end if;
  for v_schl in select jsonb_object_keys(v_angaben) loop
    if v_schl not in ('zeitraum', 'faellig_ab', 'mitgliedschaft_id') then
      raise exception 'Unbekannte Angabe: %.', v_schl using errcode = 'invalid_parameter_value';
    end if;
  end loop;

  v_zeitraum := nullif(btrim(coalesce(v_angaben ->> 'zeitraum', '')), '');
  if char_length(v_zeitraum) > 20 then
    raise exception 'Der Zeitraum darf höchstens 20 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  begin
    v_faellig := coalesce((v_angaben ->> 'faellig_ab')::date, private.heute());
    v_m := (v_angaben ->> 'mitgliedschaft_id')::uuid;
  exception when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
    raise exception 'Fälligkeit oder Mitgliedschaft ist ungültig.' using errcode = 'invalid_parameter_value';
  end;

  if v_m is not null then
    if not exists (select 1 from public.mitgliedschaften m where m.id = v_m and m.person_id = p_person) then
      raise exception 'Die Mitgliedschaft gehört nicht zu dieser Person.' using errcode = 'invalid_parameter_value';
    end if;
  else
    v_m := private.mitgliedschaft_am(p_person);
  end if;

  return private.forderung_anlegen(p_person, v_m, p_art, p_betrag_cent, v_bez, v_zeitraum, v_faellig);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.2 Zahlung, Erlass, Storno
-- ---------------------------------------------------------------------------

/** Zahlung über den vollen Betrag, per Überweisung oder bar (ersetzt settle_charge_manually). */
create function public.zahlung_erfassen(
  p_forderung uuid,
  p_weg       public.zahlungsweg,
  p_datum     date default null,
  p_notiz     text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.zahlung_eingabe_pruefen(p_weg, p_datum, p_notiz);
  perform private.zahlung_von_hand(p_forderung, p_weg, coalesce(p_datum, private.heute()), p_notiz);
end;
$$;

/** Erlass: eine Zahlung mit Weg erlass, der Grund steht in der Notiz (ersetzt waive_charge). */
create function public.forderung_erlassen(p_forderung uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.erlass_von_hand(p_forderung, private.pflichttext(p_grund, 'einen Grund', 500));
end;
$$;

/** Storno von Hand, mit Grund. */
create function public.forderung_stornieren(p_forderung uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grund text;
begin
  perform private.pruefe_volle_rechte();
  v_grund := private.pflichttext(p_grund, 'einen Grund', 500);
  perform private.forderung_hand_pruefen(p_forderung, 'storno');
  perform private.forderung_stornieren(p_forderung, v_grund);
end;
$$;

/** Stapel: alles oder nichts; die Meldung nennt die Person (ersetzt settle_charges_manually). */
create function public.zahlungen_erfassen(
  p_forderungen uuid[],
  p_weg         public.zahlungsweg,
  p_datum       date default null,
  p_notiz       text default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     uuid;
  v_anzahl integer := 0;
  v_state  text;
  v_text   text;
begin
  perform private.pruefe_volle_rechte();
  perform private.zahlung_eingabe_pruefen(p_weg, p_datum, p_notiz);

  foreach v_id in array coalesce(p_forderungen, '{}'::uuid[]) loop
    begin
      perform private.zahlung_von_hand(v_id, p_weg, coalesce(p_datum, private.heute()), p_notiz);
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_text = message_text;
      raise exception '%: %', coalesce(private.forderung_person_name(v_id), 'Unbekannte Forderung'), v_text
        using errcode = v_state;
    end;
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

/** Stapel: alles oder nichts (ersetzt waive_charges). */
create function public.forderungen_erlassen(p_forderungen uuid[], p_grund text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     uuid;
  v_grund  text;
  v_anzahl integer := 0;
  v_state  text;
  v_text   text;
begin
  perform private.pruefe_volle_rechte();
  v_grund := private.pflichttext(p_grund, 'einen Grund', 500);

  foreach v_id in array coalesce(p_forderungen, '{}'::uuid[]) loop
    begin
      perform private.erlass_von_hand(v_id, v_grund);
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_text = message_text;
      raise exception '%: %', coalesce(private.forderung_person_name(v_id), 'Unbekannte Forderung'), v_text
        using errcode = v_state;
    end;
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5.3 Zahlung zurücknehmen
-- ---------------------------------------------------------------------------

/**
 * Hebt die letzte Zahlung von Hand mit einer Gegenzahlung auf: gleicher Weg,
 * negativer Betrag, Grund in der Notiz. Nur bei bezahlt oder erlassen; eine
 * Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.
 */
create function public.zahlung_zuruecknehmen(p_forderung uuid, p_grund text)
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
  if v_z.quelle <> 'hand' then
    raise exception 'Eine Zahlung aus einer Lastschrift nimmt nur die Rückgabe zurück.' using errcode = 'check_violation';
  end if;

  perform private.zahlung_buchen(p_forderung, -v_f.betrag_cent, v_z.weg, 'hand', private.heute(), v_grund);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.forderung_anlegen(uuid, public.forderungsart, integer, text, jsonb) from public, anon, authenticated;
revoke execute on function public.zahlung_erfassen(uuid, public.zahlungsweg, date, text) from public, anon, authenticated;
revoke execute on function public.forderung_erlassen(uuid, text) from public, anon, authenticated;
revoke execute on function public.forderung_stornieren(uuid, text) from public, anon, authenticated;
revoke execute on function public.zahlungen_erfassen(uuid[], public.zahlungsweg, date, text) from public, anon, authenticated;
revoke execute on function public.forderungen_erlassen(uuid[], text) from public, anon, authenticated;
revoke execute on function public.zahlung_zuruecknehmen(uuid, text) from public, anon, authenticated;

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

grant execute on function public.forderung_anlegen(uuid, public.forderungsart, integer, text, jsonb) to authenticated;
grant execute on function public.zahlung_erfassen(uuid, public.zahlungsweg, date, text) to authenticated;
grant execute on function public.forderung_erlassen(uuid, text) to authenticated;
grant execute on function public.forderung_stornieren(uuid, text) to authenticated;
grant execute on function public.zahlungen_erfassen(uuid[], public.zahlungsweg, date, text) to authenticated;
grant execute on function public.forderungen_erlassen(uuid[], text) to authenticated;
grant execute on function public.zahlung_zuruecknehmen(uuid, text) to authenticated;
