-- ===========================================================================
-- Ideen & Fehler (TCM-99, Teil 1: TCM-100)
--
-- Mitglieder schlagen Ideen für die App vor, stimmen für die Ideen der
-- anderen (nur dafür, keine Gegenstimme) und melden Fehler. Entscheidungen
-- von Lucas vom 14.12.2026:
--
--   - Ideen sehen alle mit Zugang, ohne Namen, sofort nach dem Einreichen.
--   - Eine Stimme je Person und Idee, setzen und zurücknehmen. Die eigene
--     Idee bekommt beim Anlegen die Stimme der Person.
--   - Fehler sieht nur, wer volle Rechte hat. Auch der Melder liest seinen
--     Fehler danach nicht mehr; der Platzwart sieht nichts davon.
--   - Die Verwaltung sieht alles mit Namen und Stimmen und kann nur
--     entfernen. Entfernte Ideen verschwinden aus der Liste der Mitglieder.
--
-- Neu:
--   Enum    rueckmeldungsart (idee, fehler)
--   Tabelle rueckmeldungen, rueckmeldung_stimmen (RLS, lesen nur mit vollen
--           Rechten; geschrieben wird nur über die RPCs)
--   RPCs    rueckmeldung_anlegen, ideen, idee_stimme_setzen (Apps und Web),
--           rueckmeldungen_uebersicht, rueckmeldung_entfernen (Verwaltung)
--   Trigger Konto löschen löst die Meldungen von der Person, ihre Stimmen
--           fallen weg; Entfernen steht im Protokoll.
--
-- Es handelt immer die angemeldete Person (handelnde_person), der Kopf
-- x-tcm-person wirkt nicht: Für Kinder wird nicht abgestimmt. Minderjährige
-- mit eigenem Zugang dürfen ohne Freigabe in minderjaehrige.erlaubt, die
-- Mitgliedschaft spielt keine Rolle. Das Thekengerät hat keine Person und
-- darf nicht.
--
-- Abwärtskompatibel: nur neue Objekte. Nichts Vorhandenes ändert sich.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Tabellen
-- ---------------------------------------------------------------------------

create type public.rueckmeldungsart as enum ('idee', 'fehler');

create table public.rueckmeldungen (
  id            uuid primary key default gen_random_uuid(),
  art           public.rueckmeldungsart not null,
  -- Leer, wenn das Konto gelöscht ist: Die Idee bleibt, die Person nicht.
  person_id     uuid references public.personen (id) on delete set null,
  titel         text not null,
  beschreibung  text,
  plattform     text,
  app_version   text,
  angelegt_am   timestamptz not null default now(),
  entfernt_am   timestamptz,
  entfernt_von  uuid references public.personen (id) on delete set null,
  -- Leerraum am Rand (Leerzeichen, Tab, Zeilenumbruch, Wagenrücklauf) zählt nicht, wie in rueckmeldung_anlegen.
  constraint rueckmeldungen_titel_laenge check (titel = btrim(titel, E' \t\n\r') and char_length(titel) between 3 and 120),
  constraint rueckmeldungen_beschreibung_laenge check (char_length(beschreibung) between 1 and 2000),
  constraint rueckmeldungen_plattform_bekannt check (plattform in ('web', 'ios', 'android')),
  constraint rueckmeldungen_app_version_laenge check (char_length(app_version) between 1 and 30)
);

comment on table public.rueckmeldungen is
  'Ideen und Fehlermeldungen der Mitglieder (TCM-99). Geschrieben nur über rueckmeldung_anlegen und rueckmeldung_entfernen.';
comment on column public.rueckmeldungen.person_id is
  'Wer die Meldung eingereicht hat. Leer nach dem Löschen des Kontos.';
comment on column public.rueckmeldungen.plattform is
  'Woher die Meldung kam: web, ios oder android.';

create index rueckmeldungen_liste_idx on public.rueckmeldungen (art, angelegt_am desc) where entfernt_am is null;
create index rueckmeldungen_person_idx on public.rueckmeldungen (person_id, angelegt_am desc);
create index rueckmeldungen_entfernt_von_idx on public.rueckmeldungen (entfernt_von);

create table public.rueckmeldung_stimmen (
  rueckmeldung_id uuid not null references public.rueckmeldungen (id) on delete cascade,
  person_id       uuid not null references public.personen (id) on delete cascade,
  angelegt_am     timestamptz not null default now(),
  primary key (rueckmeldung_id, person_id)
);

comment on table public.rueckmeldung_stimmen is
  'Eine Stimme je Person und Idee. Geschrieben nur über rueckmeldung_anlegen und idee_stimme_setzen.';

create index rueckmeldung_stimmen_person_idx on public.rueckmeldung_stimmen (person_id);

alter table public.rueckmeldungen enable row level security;
alter table public.rueckmeldung_stimmen enable row level security;

-- Lesen direkt nur mit vollen Rechten. Die Mitglieder lesen über ideen(),
-- das weder Namen noch Fehler liefert. Schreiben tut kein Client.
grant select on public.rueckmeldungen to authenticated;
grant select on public.rueckmeldung_stimmen to authenticated;

create policy rueckmeldungen_lesen on public.rueckmeldungen
  for select to authenticated
  using ((select private.hat_volle_rechte()));

create policy rueckmeldung_stimmen_lesen on public.rueckmeldung_stimmen
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- Protokoll: nur das Entfernen, eine Handlung der Verwaltung. Das Einreichen
-- und die Stimmen der Mitglieder gehören nicht hinein.
create trigger rueckmeldungen_protokollieren
  after update of entfernt_am on public.rueckmeldungen
  for each row execute function private.protokollieren('', '=entfernt_am', 'art,titel');

-- ---------------------------------------------------------------------------
-- 2. Hilfen
-- ---------------------------------------------------------------------------

/**
 * Die Person, die eine Idee oder einen Fehler einreicht oder abstimmt:
 * immer die angemeldete, nie die aus dem Kopf x-tcm-person. Wirft ohne
 * Anmeldung und am Thekengerät.
 */
create function private.rueckmeldung_person()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.handelnde_person();
begin
  if private.ist_theke() then
    raise exception 'An der Theke geht das nicht.' using errcode = 'insufficient_privilege';
  end if;
  if v_ich is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  return v_ich;
end;
$$;

revoke execute on function private.rueckmeldung_person() from public, anon, authenticated;

/** Zahl der Stimmen einer Meldung. */
create function private.rueckmeldung_stimmen_zahl(p_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.rueckmeldung_stimmen s where s.rueckmeldung_id = p_id;
$$;

revoke execute on function private.rueckmeldung_stimmen_zahl(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. RPCs für alle mit Zugang
-- ---------------------------------------------------------------------------

/**
 * Reicht eine Idee oder einen Fehler ein. Eine Idee bekommt sofort die
 * Stimme der Person. Höchstens 5 Meldungen je Person in 24 Stunden, auch
 * entfernte zählen. Liefert die Kennung der neuen Meldung.
 */
create function public.rueckmeldung_anlegen(
  p_art          public.rueckmeldungsart,
  p_titel        text,
  p_beschreibung text default null,
  p_plattform    text default null,
  p_version      text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich          uuid := private.rueckmeldung_person();
  -- Leerraum am Rand zählt nicht; dieselbe Zeichenliste wie im Constraint rueckmeldungen_titel_laenge.
  v_titel        text := btrim(coalesce(p_titel, ''), E' \t\n\r');
  v_beschreibung text := nullif(btrim(coalesce(p_beschreibung, ''), E' \t\n\r'), '');
  v_plattform    text := nullif(lower(btrim(coalesce(p_plattform, ''), E' \t\n\r')), '');
  v_version      text := nullif(btrim(coalesce(p_version, ''), E' \t\n\r'), '');
  v_id           uuid;
begin
  if p_art is null then
    raise exception 'Bitte wähle, ob es eine Idee oder ein Fehler ist.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_titel) < 3 then
    raise exception 'Der Titel braucht mindestens 3 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_titel) > 120 then
    raise exception 'Der Titel darf höchstens 120 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_beschreibung) > 2000 then
    raise exception 'Die Beschreibung darf höchstens 2000 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;
  if v_plattform is not null and v_plattform not in ('web', 'ios', 'android') then
    raise exception 'Diese Plattform kennt die App nicht.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_version) > 30 then
    raise exception 'Die Version darf höchstens 30 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  -- Zwei Aufrufe derselben Person gleichzeitig zählen nacheinander.
  perform pg_advisory_xact_lock(hashtext('rueckmeldung_anlegen'), hashtext(v_ich::text));
  if (select count(*) from public.rueckmeldungen r
       where r.person_id = v_ich and r.angelegt_am > now() - interval '24 hours') >= 5 then
    raise exception 'Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal.'
      using errcode = 'check_violation';
  end if;

  insert into public.rueckmeldungen (art, person_id, titel, beschreibung, plattform, app_version)
  values (p_art, v_ich, v_titel, v_beschreibung, v_plattform, v_version)
  returning id into v_id;

  if p_art = 'idee' then
    insert into public.rueckmeldung_stimmen (rueckmeldung_id, person_id) values (v_id, v_ich);
  end if;

  return v_id;
end;
$$;

/**
 * Die Ideen für alle mit Zugang, ohne Namen und ohne Fehler, ohne Entferntes.
 *   'beliebt'  meiste Stimmen zuerst, bei Gleichstand die neuere
 *   'neu'      neueste zuerst
 */
create function public.ideen(p_sortierung text default 'beliebt')
returns table (
  id            uuid,
  titel         text,
  beschreibung  text,
  angelegt_am   timestamptz,
  stimmen       integer,
  meine_stimme  boolean,
  ist_eigene    boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ich        uuid := private.rueckmeldung_person();
  v_sortierung text := coalesce(nullif(btrim(p_sortierung), ''), 'beliebt');
begin
  if v_sortierung not in ('beliebt', 'neu') then
    raise exception 'Diese Sortierung gibt es nicht.' using errcode = 'invalid_parameter_value';
  end if;

  return query
    select r.id, r.titel, r.beschreibung, r.angelegt_am,
           private.rueckmeldung_stimmen_zahl(r.id) as stimmen,
           exists (select 1 from public.rueckmeldung_stimmen s
                    where s.rueckmeldung_id = r.id and s.person_id = v_ich) as meine_stimme,
           coalesce(r.person_id = v_ich, false) as ist_eigene
    from public.rueckmeldungen r
    where r.art = 'idee' and r.entfernt_am is null
    order by case when v_sortierung = 'beliebt' then private.rueckmeldung_stimmen_zahl(r.id) end desc nulls last,
             r.angelegt_am desc, r.id;
end;
$$;

/**
 * Setzt (p_dafuer = true) oder nimmt die Stimme der angemeldeten Person für
 * eine Idee zurück. Idempotent. Liefert die neue Zahl der Stimmen.
 */
create function public.idee_stimme_setzen(p_id uuid, p_dafuer boolean)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich uuid := private.rueckmeldung_person();
begin
  if p_dafuer is null then
    raise exception 'Bitte gib an, ob du dafür stimmst.' using errcode = 'invalid_parameter_value';
  end if;
  -- Die Zeile sperren, damit Entfernen und Abstimmen nicht gleichzeitig laufen.
  perform 1 from public.rueckmeldungen r
   where r.id = p_id and r.art = 'idee' and r.entfernt_am is null
   for share;
  if not found then
    raise exception 'Diese Idee gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_dafuer then
    insert into public.rueckmeldung_stimmen (rueckmeldung_id, person_id) values (p_id, v_ich)
    on conflict (rueckmeldung_id, person_id) do nothing;
  else
    delete from public.rueckmeldung_stimmen s where s.rueckmeldung_id = p_id and s.person_id = v_ich;
  end if;

  return private.rueckmeldung_stimmen_zahl(p_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. RPCs der Verwaltung
-- ---------------------------------------------------------------------------

/**
 * Alle Ideen und Fehler mit Namen und Stimmen, neueste zuerst, ohne
 * Entferntes. p_art leer: beide Arten. Nur mit vollen Rechten.
 */
create function public.rueckmeldungen_uebersicht(p_art public.rueckmeldungsart default null)
returns table (
  id            uuid,
  art           public.rueckmeldungsart,
  titel         text,
  beschreibung  text,
  angelegt_am   timestamptz,
  person_id     uuid,
  person_name   text,
  stimmen       integer,
  plattform     text,
  app_version   text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    select r.id, r.art, r.titel, r.beschreibung, r.angelegt_am, r.person_id,
           case when r.person_id is not null then private.person_name(r.person_id) end,
           private.rueckmeldung_stimmen_zahl(r.id),
           r.plattform, r.app_version
    from public.rueckmeldungen r
    where r.entfernt_am is null
      and (p_art is null or r.art = p_art)
    order by r.angelegt_am desc, r.id;
end;
$$;

/** Entfernt eine Idee oder einen Fehler. Nur mit vollen Rechten. */
create function public.rueckmeldung_entfernen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  update public.rueckmeldungen r
     set entfernt_am = now(), entfernt_von = private.handelnde_person()
   where r.id = p_id and r.entfernt_am is null;
  if not found then
    raise exception 'Diesen Eintrag gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

revoke execute on function public.rueckmeldung_anlegen(public.rueckmeldungsart, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.ideen(text) from public, anon, authenticated;
revoke execute on function public.idee_stimme_setzen(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.rueckmeldungen_uebersicht(public.rueckmeldungsart) from public, anon, authenticated;
revoke execute on function public.rueckmeldung_entfernen(uuid) from public, anon, authenticated;

grant execute on function public.rueckmeldung_anlegen(public.rueckmeldungsart, text, text, text, text) to authenticated;
grant execute on function public.ideen(text) to authenticated;
grant execute on function public.idee_stimme_setzen(uuid, boolean) to authenticated;
grant execute on function public.rueckmeldungen_uebersicht(public.rueckmeldungsart) to authenticated;
grant execute on function public.rueckmeldung_entfernen(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Konto löschen
--
-- private.konto_loeschen_ausfuehren setzt geloescht_am. Dann zeigt keine
-- Meldung mehr auf die Person (die Ideen bleiben, ohne Bezug), ihre Stimmen
-- fallen weg, und wer entfernt hat, wird leer.
-- ---------------------------------------------------------------------------

create function private.rueckmeldungen_beim_loeschen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.rueckmeldung_stimmen where person_id = new.id;
  update public.rueckmeldungen set person_id = null where person_id = new.id;
  update public.rueckmeldungen set entfernt_von = null where entfernt_von = new.id;
  return null;
end;
$$;

revoke execute on function private.rueckmeldungen_beim_loeschen() from public, anon, authenticated;

create trigger personen_rueckmeldungen_loesen
  after update of geloescht_am on public.personen
  for each row when (old.geloescht_am is null and new.geloescht_am is not null)
  execute function private.rueckmeldungen_beim_loeschen();
