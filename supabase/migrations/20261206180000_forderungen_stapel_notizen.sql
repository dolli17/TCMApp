-- Forderungen im Stapel abhaken oder erlassen, Notizen als eigene Einträge.
--
-- 1. settle_charges_manually und waive_charges: mehrere Forderungen auf
--    einmal, in einer Transaktion. Sie rufen für jede Forderung die
--    bestehende Einzel-RPC auf, damit dieselben Regeln gelten (eingereichte
--    Läufe, Entwürfe, schon bezahlt). Scheitert eine, bleibt alles, wie es war;
--    die Meldung nennt, an wem es scheiterte. Das Protokoll bekommt je Aufruf
--    einen Sammeleintrag statt einer Zeile je Forderung.
--
-- 2. member_note_entries: jede Notiz der Verwaltung ist eine eigene Zeile mit
--    Verfasser und Zeitpunkt. Bisher hängte das Web jede Notiz als Zeile
--    „TT.MM.JJJJ HH:MM · Name: Text“ an members.notes an; zwei gleichzeitige
--    Notizen konnten sich dabei überschreiben, eine einzelne ließ sich nicht
--    löschen. Die vorhandenen Zeilen werden übernommen. members.notes und
--    public.member_notes() bleiben unverändert stehen (abwärtskompatibel), das
--    Web liest und schreibt ab jetzt die neue Tabelle.
--    Notizen sind Personendaten: anonymize_member löscht sie mit, das
--    Löschen eines Mitglieds über den Fremdschlüssel. Ins Protokoll kommt nur,
--    dass eine Notiz angelegt oder gelöscht wurde, nie ihr Text (wie S29).

-- ---------------------------------------------------------------------------
-- 1. Forderungen im Stapel
-- ---------------------------------------------------------------------------

/** Name eines Mitglieds zur Forderung, für Fehlermeldungen im Stapel. */
create or replace function private.forderung_wem(p_charge_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(btrim(m.first_name || ' ' || m.last_name), ''), 'Unbekannt')
    from public.charges c
    join public.members m on m.id = c.member_id
   where c.id = p_charge_id;
$$;
revoke execute on function private.forderung_wem(uuid) from public, anon, authenticated;

create or replace function public.settle_charges_manually(p_charge_ids uuid[], p_note text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[] := array(select distinct x from unnest(coalesce(p_charge_ids, '{}')) as x where x is not null);
  v_id  uuid;
  v_wem text;
begin
  if not private.is_admin() then
    raise exception 'Forderungen abhaken dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;
  if cardinality(v_ids) = 0 then
    raise exception 'Bitte mindestens eine Forderung auswählen.'
      using errcode = 'invalid_parameter_value';
  end if;

  perform set_config('tcm.protokoll_sammel',
    (jsonb_build_object('ereignis', 'forderungen_abhaken'))::text, true);

  foreach v_id in array v_ids loop
    begin
      perform public.settle_charge_manually(v_id, p_note);
    exception when others then
      v_wem := private.forderung_wem(v_id);
      raise exception '%', coalesce(v_wem || ': ', '') || sqlerrm using errcode = sqlstate;
    end;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return cardinality(v_ids);
end;
$$;

revoke execute on function public.settle_charges_manually(uuid[], text) from public, anon;
grant  execute on function public.settle_charges_manually(uuid[], text) to authenticated;

create or replace function public.waive_charges(p_charge_ids uuid[], p_reason text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[] := array(select distinct x from unnest(coalesce(p_charge_ids, '{}')) as x where x is not null);
  v_id  uuid;
  v_wem text;
begin
  if not private.is_admin() then
    raise exception 'Forderungen erlassen dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;
  if cardinality(v_ids) = 0 then
    raise exception 'Bitte mindestens eine Forderung auswählen.'
      using errcode = 'invalid_parameter_value';
  end if;
  if btrim(coalesce(p_reason, '')) = '' then
    raise exception 'Bitte einen Grund angeben.' using errcode = 'invalid_parameter_value';
  end if;

  perform set_config('tcm.protokoll_sammel',
    (jsonb_build_object('ereignis', 'forderungen_erlassen'))::text, true);

  foreach v_id in array v_ids loop
    begin
      perform public.waive_charge(v_id, p_reason);
    exception when others then
      v_wem := private.forderung_wem(v_id);
      raise exception '%', coalesce(v_wem || ': ', '') || sqlerrm using errcode = sqlstate;
    end;
  end loop;

  perform set_config('tcm.protokoll_sammel', '', true);
  return cardinality(v_ids);
end;
$$;

revoke execute on function public.waive_charges(uuid[], text) from public, anon;
grant  execute on function public.waive_charges(uuid[], text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Notizen als eigene Einträge
-- ---------------------------------------------------------------------------

create table public.member_note_entries (
  id          uuid primary key default gen_random_uuid(),
  member_id   uuid not null references public.members (id) on delete cascade,
  body        text not null check (char_length(btrim(body)) between 1 and 2000),
  -- Verfasser als Verweis und als Name zum Zeitpunkt: übernommene Notizen
  -- kennen nur den Namen. Wird der Verfasser anonymisiert, gehen beide.
  author_id   uuid references public.members (id) on delete set null,
  author_name text,
  created_at  timestamptz not null default now()
);

comment on table public.member_note_entries is
  'Notizen der Verwaltung zu einem Mitglied, je Notiz eine Zeile. Nur Administratoren lesen sie; '
  'geschrieben wird über add_member_note und delete_member_note.';

create index member_note_entries_member_idx
  on public.member_note_entries (member_id, created_at desc);
create index member_note_entries_author_idx
  on public.member_note_entries (author_id);

alter table public.member_note_entries enable row level security;

create policy member_note_entries_admin_lesen on public.member_note_entries
  for select to authenticated
  using ((select private.is_admin()));

revoke all on public.member_note_entries from anon, authenticated;
grant select on public.member_note_entries to authenticated;

-- Übernahme aus members.notes. Zeilen im Format von notizAnhaengen
-- („TT.MM.JJJJ HH:MM · Name: Text“) werden je ein Eintrag mit Zeit (Berliner
-- Zeit) und Name; alles andere eines Mitglieds wird ein Eintrag ohne
-- Verfasser zum Anlagezeitpunkt des Mitglieds, Zeilen bleiben Zeilen. Eine
-- Zeile mit unmöglichem Datum (31.02., 25:00) zählt zum Rest, statt die
-- Migration abzubrechen.
create function private.notizzeile_zeit(p_zeile text)
returns timestamptz
language plpgsql
immutable
set search_path = ''
as $$
declare
  t text[] := regexp_match(p_zeile, '^(\d\d)\.(\d\d)\.(\d{4}) (\d\d):(\d\d) · ([^:]+): (.+)$');
begin
  if t is null then
    return null;
  end if;
  return make_timestamptz(t[3]::int, t[2]::int, t[1]::int, t[4]::int, t[5]::int, 0, 'Europe/Berlin');
exception
  when datetime_field_overflow or invalid_datetime_format or invalid_parameter_value then
    return null;
end;
$$;

revoke all on function private.notizzeile_zeit(text) from public, anon, authenticated;

create temporary table notiz_uebernahme on commit drop as
select m.id as member_id, m.created_at, z.nr, z.zeile,
       private.notizzeile_zeit(z.zeile) as zeit,
       regexp_match(z.zeile, '^[^·]+ · ([^:]+): (.+)$') as t
  from public.members m
 cross join lateral regexp_split_to_table(m.notes, E'\n') with ordinality as z(zeile, nr)
 where m.notes is not null and btrim(z.zeile) <> '';

insert into public.member_note_entries (member_id, body, author_name, created_at)
select member_id, left(btrim(t[2]), 2000), btrim(t[1]), zeit
  from notiz_uebernahme
 where zeit is not null and btrim(t[2]) <> '';

insert into public.member_note_entries (member_id, body, created_at)
select member_id, left(string_agg(btrim(zeile), E'\n' order by nr), 2000), created_at
  from notiz_uebernahme
 where zeit is null
 group by member_id, created_at;

-- Ins Protokoll: wer wann zu wem eine Notiz angelegt oder gelöscht hat, nie
-- der Text: im diff steht nur der Name des Verfassers. Der Trigger kommt erst
-- nach der Übernahme, damit sie nicht als neue Notizen im Protokoll steht.
create trigger member_note_entries_log_change
  after insert or delete on public.member_note_entries
  for each row execute function private.log_change('member_id', '=author_name', '');

create or replace function public.add_member_note(p_member_id uuid, p_body text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich  uuid := private.current_member_id();
  v_text text := btrim(regexp_replace(coalesce(p_body, ''), '[ \t]+', ' ', 'g'));
  v_id   uuid;
begin
  if not private.is_admin() then
    raise exception 'Notizen schreiben dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;
  if v_text = '' then
    raise exception 'Erst eine Notiz schreiben.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_text) > 2000 then
    raise exception 'Eine Notiz darf höchstens 2000 Zeichen lang sein.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.members where id = p_member_id) then
    raise exception 'Dieses Mitglied gibt es nicht.' using errcode = 'no_data_found';
  end if;

  insert into public.member_note_entries (member_id, body, author_id, author_name)
  values (p_member_id, v_text, v_ich,
          (select btrim(first_name || ' ' || last_name) from public.members where id = v_ich))
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.add_member_note(uuid, text) from public, anon;
grant  execute on function public.add_member_note(uuid, text) to authenticated;

create or replace function public.delete_member_note(p_note_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_admin() then
    raise exception 'Notizen löschen dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;
  delete from public.member_note_entries where id = p_note_id;
  if not found then
    raise exception 'Diese Notiz gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

revoke execute on function public.delete_member_note(uuid) from public, anon;
grant  execute on function public.delete_member_note(uuid) to authenticated;

-- anonymize_member: unverändert bis auf das Löschen der Notizen.
CREATE OR REPLACE FUNCTION public.anonymize_member(p_member_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_lauf integer;
begin
  if not private.is_admin() then
    raise exception 'Mitglieder anonymisieren dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;

  if p_member_id = private.current_member_id() then
    raise exception 'Du kannst dich nicht selbst anonymisieren.'
      using errcode = 'check_violation';
  end if;

  if not exists (select 1 from public.members where id = p_member_id) then
    raise exception 'Dieses Mitglied gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select count(*)::integer + 1 into v_lauf
  from public.members where last_name like 'Mitglied #%';

  update public.sepa_mandates
     set status = 'revoked', revoked_on = coalesce(revoked_on, private.heute())
   where member_id = p_member_id and status = 'active';
  delete from public.bank_accounts where member_id = p_member_id;
  delete from public.member_attribute_values where member_id = p_member_id;
  delete from public.member_note_entries where member_id = p_member_id;
  -- Was dieses Mitglied als Vorstand über andere notiert hat, bleibt stehen,
  -- aber ohne seinen Namen.
  update public.member_note_entries set author_id = null, author_name = null
   where author_id = p_member_id;

  update public.members set
    first_name = 'Gelöscht',
    last_name  = 'Mitglied #' || v_lauf,
    title = null, gender = null, salutation = null, birthday = null,
    email = null, phone = null, mobile = null,
    street = null, postcode = null, city = null,
    emergency_contact_name = null, emergency_contact_phone = null,
    emergency_contact_relation = null,
    nationality_code = null, tennis_lk = null, nuliga_id = null,
    playing_right = 'none', playing_right_since = null,
    legacy_data = null, ebusy_person_id = null,
    auth_user_id = null, invited_at = null, login_disabled_at = now(),
    is_trainer = false,
    status = 'archived',
    notes = 'Anonymisiert am ' || to_char(private.heute(), 'DD.MM.YYYY')
            || coalesce(': ' || nullif(btrim(coalesce(p_reason, '')), ''), '')
  where id = p_member_id;

  -- Den Vermerk sieht die Akte nur noch als Eintrag, ohne Verfasser.
  insert into public.member_note_entries (member_id, body)
  select m.id, left(m.notes, 2000) from public.members m where m.id = p_member_id;

  delete from public.member_roles where member_id = p_member_id and role = 'admin';
end;
$function$;
