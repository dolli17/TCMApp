-- ===========================================================================
-- Umbau Paket 8: Nachbesserungen nach der Durchsicht (Entscheidungen von
-- Lucas vom 09.12.2026 im PR #228)
--
--   Stapel        zahlungen_erfassen und forderungen_erlassen: eine doppelte
--                 Id zählt einmal (private.ohne_doppel)
--   Notfall       private.person_eingabe: Name und Telefon des
--                 Notfallkontakts nur zusammen, beides oder keins. Eine
--                 Prüfung der Eingabe, kein Constraint, damit Altdaten aus
--                 dem Import stehen bleiben dürfen
--   Vertreter     private.vertreter_von: feste Reihenfolge (zuerst
--                 eingetragen, dann die Id). Heute verhindert schon der Index
--                 vertretungen_eine_je_person zwei laufende Vertretungen;
--                 die Sortierung sichert die Umleitung, falls sich das ändert
--
-- Signaturen und Rechte bleiben; create or replace behält die Grants.
-- ===========================================================================

/** Ein Array von Ids ohne Doppel, in der Reihenfolge des ersten Auftretens. */
create function private.ohne_doppel(p_ids uuid[])
returns uuid[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(x.id order by x.erste), '{}'::uuid[])
  from (select u.id, min(u.nr) as erste
          from unnest(p_ids) with ordinality as u(id, nr)
         group by u.id) x;
$$;

revoke execute on function private.ohne_doppel(uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Stapel
-- ---------------------------------------------------------------------------

create or replace function public.zahlungen_erfassen(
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

  -- Eine doppelte Id zählt einmal (Entscheidung Lucas, 09.12.2026).
  foreach v_id in array private.ohne_doppel(p_forderungen) loop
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

create or replace function public.forderungen_erlassen(p_forderungen uuid[], p_grund text)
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

  -- Eine doppelte Id zählt einmal (Entscheidung Lucas, 09.12.2026).
  foreach v_id in array private.ohne_doppel(p_forderungen) loop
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
-- Notfallkontakt
-- ---------------------------------------------------------------------------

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

  return v_neu;
end;
$$;

-- ---------------------------------------------------------------------------
-- Vertreter
-- ---------------------------------------------------------------------------

/** Der gültige Vertreter einer Person; bei mehreren der zuerst eingetragene. */
create or replace function private.vertreter_von(p_person uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select v.vertreter_id from public.vertretungen v
  where v.vertretene_id = p_person and v.beendet_am is null and private.heute() < v.gueltig_bis
  order by v.angelegt_am, v.id
  limit 1;
$$;
