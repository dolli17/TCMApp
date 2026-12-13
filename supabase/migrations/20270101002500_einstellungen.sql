-- ===========================================================================
-- Umbau Paket 8: Einstellungen und Aufbewahrung des Protokolls
--
-- Spezifikation: docs/umbau/08-uebriges.md, Abschnitte 3 und 8.
--
--   Tabelle     einstellungen bekommt nur_verwaltung, minimum, maximum
--   Lesen       Policy einstellungen_lesen: volle Rechte alles, Mitglieder
--               und Theke nur Zeilen ohne nur_verwaltung (Entscheidung 2)
--   Ändern      einstellungen_setzen (ersetzt set_setting): alles oder
--               nichts, Prüfung je Schlüssel über
--               private.einstellung_pruefen
--   Neu         Einstellung protokoll.aufbewahrung_tage,
--               private.protokoll_aufraeumen (pg_cron am 3. um 03:20 UTC)
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 3.1 Tabelle
-- ---------------------------------------------------------------------------
alter table public.einstellungen
  add column nur_verwaltung boolean not null default false,
  add column minimum integer,
  add column maximum integer,
  add constraint einstellungen_grenzen_nur_ganzzahl
    check (art = 'ganzzahl' or (minimum is null and maximum is null)),
  add constraint einstellungen_grenzen_stimmig
    check (minimum is null or maximum is null or minimum <= maximum);

comment on column public.einstellungen.nur_verwaltung is
  'Wahr: Nur volle Rechte lesen die Zeile. Pflicht für sepa.*, einzug.*, antrag.*, konto.*, protokoll.*.';
comment on column public.einstellungen.minimum is 'Untere Grenze für eine Ganzzahl; leer: keine.';
comment on column public.einstellungen.maximum is 'Obere Grenze für eine Ganzzahl; leer: keine.';

update public.einstellungen
   set nur_verwaltung = true
 where schluessel ~ '^(sepa|einzug|antrag|konto|protokoll)\.';

-- Auch ein später angelegter Schlüssel dieser Bereiche bleibt verborgen.
alter table public.einstellungen
  add constraint einstellungen_verwaltung_verborgen
    check (nur_verwaltung or schluessel !~ '^(sepa|einzug|antrag|konto|protokoll)\.');

-- Grenzen zum Start. Erst die Regel für alle, dann die besonderen.
update public.einstellungen set minimum = 0 where art = 'ganzzahl';
update public.einstellungen set maximum = 1000000 where art = 'ganzzahl' and schluessel like '%\_cent';
update public.einstellungen set minimum = 1,   maximum = 28   where schluessel = 'einzug.tag';
update public.einstellungen set minimum = 1,   maximum = 30   where schluessel = 'einzug.vorlauf_tage';
update public.einstellungen set minimum = 15,  maximum = 120  where schluessel in ('buchung.raster_minuten', 'buchung.anzeige_minuten');
update public.einstellungen set minimum = 1,   maximum = 365  where schluessel = 'buchung.vorlauf_tage';
update public.einstellungen set minimum = 1,   maximum = 20   where schluessel = 'antrag.personen_hoechstens';
update public.einstellungen set minimum = 0,   maximum = 1440 where schluessel = 'getraenke.storno_minuten';

-- 8: Aufbewahrung des Protokolls.
insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung, nur_verwaltung, minimum) values
  ('protokoll.aufbewahrung_tage', '1095'::jsonb, 'ganzzahl', 'Aufbewahrung des Protokolls in Tagen',
   'Ältere Einträge löscht der monatliche Lauf. 1095 Tage sind drei Jahre.', true, 365);

-- Lesen: volle Rechte alles; Mitglieder und Theke nur, was nicht der
-- Verwaltung vorbehalten ist (IBAN, BIC und Gläubiger-ID des Vereins).
drop policy einstellungen_lesen on public.einstellungen;
create policy einstellungen_lesen on public.einstellungen
  for select to authenticated
  using ((select private.hat_volle_rechte())
         or (not nur_verwaltung and ((select private.ist_mitglied()) or (select private.ist_theke()))));

comment on table public.einstellungen is
  'Einstellungen des Vereins. Lesen: volle Rechte alle, Mitglieder und Theke nur Zeilen ohne nur_verwaltung. Schreiben nur über einstellungen_setzen.';

-- ---------------------------------------------------------------------------
-- 3.2 Ändern
-- ---------------------------------------------------------------------------

/**
 * Prüft einen Wert für eine Einstellung (Schritte 2 bis 4 der
 * Spezifikation) und liefert ihn so, wie er gespeichert wird.
 */
create function private.einstellung_pruefen(p_e public.einstellungen, p_wert jsonb)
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
      raise exception '% muss zwischen % und % liegen.', p_e.bezeichnung, p_e.minimum, p_e.maximum
        using errcode = 'invalid_parameter_value';
    elsif p_e.minimum is not null and v_zahl < p_e.minimum then
      raise exception '% muss mindestens % sein.', p_e.bezeichnung, p_e.minimum
        using errcode = 'invalid_parameter_value';
    elsif p_e.maximum is not null and v_zahl > p_e.maximum then
      raise exception '% darf höchstens % sein.', p_e.bezeichnung, p_e.maximum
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

/**
 * Ändert Einstellungen: p_werte ist ein Objekt aus Schlüssel und Wert. Alles
 * oder nichts: Scheitert ein Wert, ist keiner geschrieben. Geschrieben wird
 * nur, was sich ändert. Liefert die Zahl der geänderten Zeilen.
 */
create function public.einstellungen_setzen(p_werte jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schluessel text;
  v_wert       jsonb;
  v_e          public.einstellungen;
  v_neu        jsonb := '{}'::jsonb;
  v_oeffnung   text;
  v_schluss    text;
  v_anzahl     integer;
begin
  perform private.pruefe_volle_rechte();

  if p_werte is null or jsonb_typeof(p_werte) <> 'object' or p_werte = '{}'::jsonb then
    raise exception 'Es fehlt, was geändert werden soll.' using errcode = 'invalid_parameter_value';
  end if;

  for v_schluessel, v_wert in select k, v from jsonb_each(p_werte) as x(k, v) order by k loop
    -- 1. Schlüssel bekannt.
    select * into v_e from public.einstellungen e where e.schluessel = v_schluessel for update;
    if not found then
      raise exception 'Unbekannte Einstellung: %.', v_schluessel using errcode = 'invalid_parameter_value';
    end if;
    -- 2. bis 4.
    v_neu := v_neu || jsonb_build_object(v_schluessel, private.einstellung_pruefen(v_e, v_wert));
  end loop;

  -- 5. Nach allen Werten gemeinsam.
  v_oeffnung := coalesce(v_neu ->> 'buchung.oeffnung',
                         (select e.wert #>> '{}' from public.einstellungen e where e.schluessel = 'buchung.oeffnung'));
  v_schluss := coalesce(v_neu ->> 'buchung.schluss',
                        (select e.wert #>> '{}' from public.einstellungen e where e.schluessel = 'buchung.schluss'));
  if v_oeffnung is not null and v_schluss is not null and v_oeffnung::time >= v_schluss::time then
    raise exception 'Die Öffnung muss vor dem Schluss liegen.' using errcode = 'invalid_parameter_value';
  end if;

  update public.einstellungen e
     set wert = v_neu -> e.schluessel,
         geaendert_von = private.handelnde_person()
   where v_neu ? e.schluessel
     and e.wert is distinct from v_neu -> e.schluessel;
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Aufbewahrung des Protokolls
-- ---------------------------------------------------------------------------

/**
 * Löscht Einträge im Protokoll, die älter sind als
 * protokoll.aufbewahrung_tage (nie weniger als 365). Liefert die Zahl der
 * gelöschten Einträge.
 */
create function private.protokoll_aufraeumen()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tage   integer := greatest(private.einstellung_zahl('protokoll.aufbewahrung_tage', 1095), 365);
  v_anzahl integer;
begin
  delete from public.protokoll where geaendert_am < now() - make_interval(days => v_tage);
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

select cron.schedule('protokoll-aufraeumen', '20 3 3 * *', 'select private.protokoll_aufraeumen()');

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.einstellung_pruefen(public.einstellungen, jsonb) from public, anon, authenticated;
revoke execute on function private.protokoll_aufraeumen() from public, anon, authenticated;

revoke execute on function public.einstellungen_setzen(jsonb) from public, anon;
grant execute on function public.einstellungen_setzen(jsonb) to authenticated;
