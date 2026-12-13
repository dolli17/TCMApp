-- ===========================================================================
-- Umbau Paket 8: Theke
--
-- Spezifikation: docs/umbau/08-uebriges.md, Abschnitt 2.
--
--   Tabelle     kiosk_geraete (bisher kiosk_devices)
--   Hilfen      private.ist_theke (ersetzt den Platzhalter aus Paket 1),
--               private.theke_geraet
--   Verwaltung  kiosk_geraet_anlegen, kiosk_geraet_speichern,
--               kiosk_geraet_aktiv_setzen, kiosk_geraete
--   Theke       theke_melden
--   Ergänzt     entnahmen.kiosk_geraet_id; private.entnahme_anlegen und
--               entnahme_stornieren (Paket 6) setzen Gerät und
--               zuletzt_gesehen_am; entnahmen_zur_forderung liefert den
--               Namen des Geräts; anmeldung_verknuepfen (Paket 1) weist ein
--               Konto der Theke ab.
--
-- Ein Konto der Theke ist ein gewöhnliches Konto in auth.users ohne Person.
-- Das Konto legt Phase 2 über den Dienstschlüssel an (member-login), die
-- Datenbank kennt nur die Zeile in kiosk_geraete.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 2.1 kiosk_geraete (bisher kiosk_devices)
-- ---------------------------------------------------------------------------
create table public.kiosk_geraete (
  id                 uuid primary key default gen_random_uuid(),
  anmeldung_id       uuid not null unique references auth.users (id) on delete cascade,
  name               text not null,
  ort                text,
  aktiv              boolean not null default true,
  zuletzt_gesehen_am timestamptz,
  angelegt_am        timestamptz not null default now(),
  angelegt_von       uuid references public.personen (id) on delete set null,
  constraint kiosk_geraete_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  constraint kiosk_geraete_ort_laenge check (char_length(ort) <= 100)
);

comment on table public.kiosk_geraete is
  'Thekengeräte. Ein Gerät ist ein Konto in auth.users ohne Person. Lesen: das Gerät seine eigene Zeile, volle Rechte alle. Geschrieben nur über die RPCs kiosk_geraet_*.';
comment on column public.kiosk_geraete.aktiv is
  'Ein stillgelegtes Gerät ist keine Theke mehr (private.ist_theke).';
comment on column public.kiosk_geraete.zuletzt_gesehen_am is
  'Gesetzt von theke_melden und bei jeder Buchung oder jedem Storno an der Theke.';

create index kiosk_geraete_angelegt_von_idx on public.kiosk_geraete (angelegt_von);

alter table public.kiosk_geraete enable row level security;

grant select on public.kiosk_geraete to authenticated;

-- Das Gerät liest seine Zeile auch, wenn es stillgelegt ist; deshalb hier
-- auth.uid() und nicht private.theke_geraet().
create policy kiosk_geraete_lesen on public.kiosk_geraete
  for select to authenticated
  using (anmeldung_id = (select auth.uid()) or (select private.hat_volle_rechte()));

create trigger kiosk_geraete_protokollieren
  after insert or update or delete on public.kiosk_geraete
  for each row execute function private.protokollieren(
    '', 'zuletzt_gesehen_am,angelegt_am,anmeldung_id', 'name');

-- ---------------------------------------------------------------------------
-- 2.3 Das Gerät an der Entnahme
-- ---------------------------------------------------------------------------
alter table public.entnahmen
  add column kiosk_geraet_id uuid references public.kiosk_geraete (id) on delete set null;

comment on column public.entnahmen.kiosk_geraet_id is
  'Das Thekengerät, das gebucht hat. Leer, wenn nicht an der Theke gebucht wurde.';

create index entnahmen_kiosk_geraet_idx on public.entnahmen (kiosk_geraet_id);

-- ---------------------------------------------------------------------------
-- 2.2 Hilfen
-- ---------------------------------------------------------------------------

/**
 * Ist das angemeldete Konto ein Thekengerät? Ja, wenn es ein aktives Gerät
 * mit diesem Konto gibt. Ersetzt den Platzhalter aus Paket 1.
 */
create or replace function private.ist_theke()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.kiosk_geraete g
    where g.anmeldung_id = private.anmeldung() and g.aktiv);
$$;

/** Die Id des aktiven Thekengeräts des angemeldeten Kontos, sonst null. */
create function private.theke_geraet()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select g.id from public.kiosk_geraete g
  where g.anmeldung_id = private.anmeldung() and g.aktiv;
$$;

/** Name und Ort eines Geräts prüfen. */
create function private.kiosk_geraet_pruefen(p_name text, p_ort text)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if btrim(coalesce(p_name, '')) = '' then
    raise exception 'Der Name ist Pflicht.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(btrim(p_name)) > 100 then
    raise exception 'Der Name hat höchstens 100 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(btrim(coalesce(p_ort, ''))) > 100 then
    raise exception 'Der Ort hat höchstens 100 Zeichen.' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.2 Verwaltung
-- ---------------------------------------------------------------------------

/**
 * Macht ein Konto zum Thekengerät. Das Konto gibt es, es gehört keiner
 * Person und ist noch kein Gerät.
 */
create function public.kiosk_geraet_anlegen(p_anmeldung uuid, p_name text, p_ort text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  perform private.pruefe_volle_rechte();
  -- Dieselbe Sperre wie in anmeldung_verknuepfen: ein Konto wird nie
  -- gleichzeitig Thekengerät und Person.
  perform pg_advisory_xact_lock(hashtext('anmeldung:' || coalesce(p_anmeldung::text, '')));

  if p_anmeldung is null or not exists (select 1 from auth.users u where u.id = p_anmeldung) then
    raise exception 'Dieses Konto gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from public.personen p where p.auth_user_id = p_anmeldung) then
    raise exception 'Dieses Konto gehört zu einer Person und kann kein Thekengerät sein.'
      using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.kiosk_geraete g where g.anmeldung_id = p_anmeldung) then
    raise exception 'Dieses Konto ist schon ein Thekengerät.' using errcode = 'unique_violation';
  end if;
  perform private.kiosk_geraet_pruefen(p_name, p_ort);

  insert into public.kiosk_geraete (anmeldung_id, name, ort, angelegt_von)
  values (p_anmeldung, btrim(p_name), nullif(btrim(coalesce(p_ort, '')), ''), private.handelnde_person())
  returning id into v_id;
  return v_id;
end;
$$;

/** Name und Ort eines Geräts ändern. */
create function public.kiosk_geraet_speichern(p_id uuid, p_name text, p_ort text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.kiosk_geraet_pruefen(p_name, p_ort);

  update public.kiosk_geraete
     set name = btrim(p_name),
         ort  = nullif(btrim(coalesce(p_ort, '')), '')
   where id = p_id;
  if not found then
    raise exception 'Dieses Thekengerät gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/** Stilllegen und wieder einschalten. Ein stillgelegtes Gerät ist keine Theke mehr. */
create function public.kiosk_geraet_aktiv_setzen(p_id uuid, p_aktiv boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  if p_aktiv is null then
    raise exception 'Es fehlt, ob das Gerät aktiv sein soll.' using errcode = 'invalid_parameter_value';
  end if;

  update public.kiosk_geraete set aktiv = p_aktiv where id = p_id;
  if not found then
    raise exception 'Dieses Thekengerät gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/** Alle Geräte mit der Zahl der nicht stornierten Entnahmen der letzten 30 Tage. */
create function public.kiosk_geraete()
returns table (
  id                 uuid,
  name               text,
  ort                text,
  aktiv              boolean,
  zuletzt_gesehen_am timestamptz,
  angelegt_am        timestamptz,
  entnahmen_30_tage  integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  return query
    select g.id, g.name, g.ort, g.aktiv, g.zuletzt_gesehen_am, g.angelegt_am,
           (select count(*)::integer from public.entnahmen e
             where e.kiosk_geraet_id = g.id and e.storniert_am is null
               and e.angelegt_am > now() - interval '30 days')
    from public.kiosk_geraete g
    order by g.aktiv desc, lower(g.name), g.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.2 Theke
-- ---------------------------------------------------------------------------

/** Die Theke meldet sich: beim Start und danach regelmäßig. */
create function public.theke_melden()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_geraet uuid := private.theke_geraet();
begin
  if v_geraet is null then
    raise exception 'Das geht nur an der Theke.' using errcode = 'insufficient_privilege';
  end if;
  update public.kiosk_geraete set zuletzt_gesehen_am = now() where id = v_geraet;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.3 Ergänzungen an Paket 6
-- ---------------------------------------------------------------------------

/**
 * Paket 6, dazu: Bucht die Theke, steht das Gerät an der Entnahme, und das
 * Gerät gilt als gesehen.
 */
create or replace function private.entnahme_anlegen(
  p_person   uuid,
  p_getraenk uuid,
  p_menge    integer,
  p_quelle   public.entnahmequelle
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_g      public.getraenke;
  v_preis  integer;
  v_id     uuid;
  v_geraet uuid := case when p_quelle = 'theke' then private.theke_geraet() end;
begin
  if p_menge is null or p_menge < 1 or p_menge > 50 then
    raise exception 'Menge muss zwischen 1 und 50 liegen.'
      using errcode = 'invalid_parameter_value';
  end if;

  select * into v_g from public.getraenke where id = p_getraenk;
  if not found then
    raise exception 'Unbekannter Artikel.' using errcode = 'no_data_found';
  end if;
  if not v_g.aktiv then
    raise exception '"%" wird nicht mehr geführt.', v_g.name
      using errcode = 'invalid_parameter_value';
  end if;

  -- Belastet werden kann jede Person mit laufender Mitgliedschaft, die nicht
  -- gesperrt ist, auch mit offenem Onboarding und ohne eigenen Zugang.
  if not exists (select 1 from public.personen p
                  where p.id = p_person and p.gesperrt_am is null and p.geloescht_am is null
                    and private.mitgliedschaft_am(p.id) is not null) then
    raise exception 'Kein aktives Mitglied.' using errcode = 'no_data_found';
  end if;

  v_preis := private.getraenkepreis(p_getraenk);
  if v_preis is null then
    raise exception 'Für "%" ist kein Preis hinterlegt.', v_g.name
      using errcode = 'no_data_found';
  end if;

  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, eingetragen_von,
                                kiosk_geraet_id)
  values (p_person, p_getraenk, p_menge, v_preis, p_quelle,
          case when p_quelle = 'theke' then null else private.handelnde_person() end,
          v_geraet)
  returning id into v_id;

  if v_geraet is not null then
    update public.kiosk_geraete set zuletzt_gesehen_am = now() where id = v_geraet;
  end if;
  return v_id;
end;
$$;

/**
 * Paket 6, dazu: Storniert die Theke, gilt das Gerät als gesehen. Das Gerät
 * an der Entnahme bleibt das, das gebucht hat.
 */
create or replace function public.entnahme_stornieren(p_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich     uuid := private.handelnde_person();
  v_monat   date;
  v_e       public.entnahmen;
  v_fenster integer := private.getraenke_storno_minuten();
  v_grund   text := nullif(btrim(coalesce(p_grund, '')), '');
  v_fremd   boolean := false;
  v_geraet  uuid := private.theke_geraet();
  v_theke   boolean := v_geraet is not null;
begin
  if private.anmeldung() is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  select e.monat into v_monat from public.entnahmen e where e.id = p_id;
  if not found then
    raise exception 'Diese Buchung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  perform private.getraenkemonat_sperren(v_monat, false);
  select * into v_e from public.entnahmen e where e.id = p_id for update;

  if v_theke then
    if v_e.quelle <> 'theke' then
      raise exception 'An der Theke lassen sich nur Buchungen der Theke zurücknehmen.'
        using errcode = 'insufficient_privilege';
    end if;
    if v_fenster = 0 or v_e.angelegt_am < now() - make_interval(mins => v_fenster) then
      raise exception
        'An der Theke lässt sich eine Buchung nur innerhalb von % Minuten zurücknehmen. Bitte beim Vorstand melden.',
        v_fenster using errcode = 'check_violation';
    end if;
  elsif private.hat_volle_rechte() then
    v_fremd := v_e.person_id is distinct from v_ich and not private.darf_handeln_fuer(v_e.person_id);
    if v_fremd and v_grund is null then
      raise exception 'Bitte einen Grund angeben.' using errcode = 'invalid_parameter_value';
    end if;
  elsif v_ich is not null and v_e.person_id = private.betroffene_person() then
    if not private.darf_selbst('getraenke') then
      raise exception 'Getränke bucht für dich dein Elternteil.'
        using errcode = 'insufficient_privilege';
    end if;
    if v_fenster = 0 or v_e.angelegt_am < now() - make_interval(mins => v_fenster) then
      raise exception
        'Eigene Buchungen können nur innerhalb von % Minuten zurückgenommen werden. Bitte beim Vorstand melden.',
        v_fenster using errcode = 'check_violation';
    end if;
  else
    raise exception 'Du kannst nur eigene Buchungen zurückgeben.' using errcode = 'insufficient_privilege';
  end if;

  -- Erst nach den Rechten: Wer nicht darf, erfährt auch nicht, dass sie schon zurückgenommen ist.
  if v_e.storniert_am is not null then
    return;
  end if;

  update public.entnahmen
     set storniert_am = now(),
         storniert_von = case when v_theke then null else v_ich end,
         storno_grund = v_grund
   where id = p_id;

  if v_theke then
    update public.kiosk_geraete set zuletzt_gesehen_am = now() where id = v_geraet;
  end if;

  if v_fremd then
    perform private.entnahme_protokollieren(p_id, 'entnahme_storniert');
  end if;
end;
$$;

-- Der Rückgabetyp wächst um den Namen des Geräts.
drop function public.entnahmen_zur_forderung(uuid);

/** Paket 6, dazu der Name des Thekengeräts, das gebucht hat. */
create function public.entnahmen_zur_forderung(p_forderung uuid)
returns table (
  id               uuid,
  getraenk_name    text,
  menge            integer,
  einzelpreis_cent integer,
  summe_cent       integer,
  quelle           public.entnahmequelle,
  kiosk_geraet     text,
  angelegt_am      timestamptz,
  storniert_am     timestamptz,
  forderung_id     uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.anmeldung() is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.forderungen f
                  where f.id = p_forderung
                    and (private.hat_volle_rechte() or private.sieht_abrechnung_von(f.person_id))) then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;
  return query
    select e.id, g.name, e.menge, e.einzelpreis_cent, e.summe_cent, e.quelle, k.name,
           e.angelegt_am, e.storniert_am, e.forderung_id
    from public.entnahmen e
    join public.getraenke g on g.id = e.getraenk_id
    left join public.kiosk_geraete k on k.id = e.kiosk_geraet_id
    where e.forderung_id = p_forderung
    order by e.angelegt_am desc, e.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2.3 Ergänzung an Paket 1: kein Konto der Theke an einer Person
-- ---------------------------------------------------------------------------

/** Paket 1, dazu: Ein Konto der Theke lässt sich keiner Person zuordnen. */
create or replace function public.anmeldung_verknuepfen(p_person_id uuid, p_auth_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_p     public.personen;
  v_email text;
begin
  if private.anmeldung() is not null then
    raise exception 'Das darf nur der Anmeldedienst.' using errcode = 'insufficient_privilege';
  end if;

  if p_auth_user_id is null then
    raise exception 'Die Anmeldung fehlt.' using errcode = 'invalid_parameter_value';
  end if;
  -- Dieselbe Sperre wie in kiosk_geraet_anlegen.
  perform pg_advisory_xact_lock(hashtext('anmeldung:' || p_auth_user_id::text));

  select lower(u.email) into v_email from auth.users u where u.id = p_auth_user_id;
  if not found then
    raise exception 'Diese Anmeldung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if exists (select 1 from public.kiosk_geraete g where g.anmeldung_id = p_auth_user_id) then
    raise exception 'Dieser Zugang gehört zu einem Thekengerät und lässt sich keiner Person zuordnen.'
      using errcode = 'check_violation';
  end if;

  select * into v_p from public.personen where id = p_person_id for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_p.geloescht_am is not null then
    raise exception 'Ein gelöschtes Konto bekommt keinen Zugang.' using errcode = 'check_violation';
  end if;

  if v_p.auth_user_id is not null and v_p.auth_user_id <> p_auth_user_id then
    raise exception 'Diese Person hat bereits einen Zugang.' using errcode = 'check_violation';
  end if;

  if exists (select 1 from public.personen
              where auth_user_id = p_auth_user_id and id <> p_person_id) then
    raise exception 'Dieser Zugang gehört bereits zu einer anderen Person.' using errcode = 'check_violation';
  end if;

  -- Anmeldung und Person gehören zur selben Adresse. Sonst hätte jemand Zugang
  -- zu einer Person, deren Nachrichten an eine andere Adresse gehen.
  if v_email is null then
    raise exception 'Die Anmeldung hat keine E-Mail-Adresse.' using errcode = 'invalid_parameter_value';
  end if;
  if v_p.email is not null and lower(v_p.email::text) <> v_email then
    raise exception 'Die Anmeldung gehört zu einer anderen E-Mail-Adresse als die Person.'
      using errcode = 'invalid_parameter_value';
  end if;

  begin
    update public.personen p
       set auth_user_id  = p_auth_user_id,
           email         = coalesce(p.email, v_email::extensions.citext),
           eingeladen_am = coalesce(p.eingeladen_am, now())
     where p.id = p_person_id;
  exception when unique_violation then
    raise exception 'Diese E-Mail-Adresse ist schon vergeben.' using errcode = 'unique_violation';
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.theke_geraet() from public, anon, authenticated;
revoke execute on function private.kiosk_geraet_pruefen(text, text) from public, anon, authenticated;

revoke execute on function public.kiosk_geraet_anlegen(uuid, text, text) from public, anon;
revoke execute on function public.kiosk_geraet_speichern(uuid, text, text) from public, anon;
revoke execute on function public.kiosk_geraet_aktiv_setzen(uuid, boolean) from public, anon;
revoke execute on function public.kiosk_geraete() from public, anon;
revoke execute on function public.theke_melden() from public, anon;
revoke execute on function public.entnahmen_zur_forderung(uuid) from public, anon;

grant execute on function public.kiosk_geraet_anlegen(uuid, text, text) to authenticated;
grant execute on function public.kiosk_geraet_speichern(uuid, text, text) to authenticated;
grant execute on function public.kiosk_geraet_aktiv_setzen(uuid, boolean) to authenticated;
grant execute on function public.kiosk_geraete() to authenticated;
grant execute on function public.theke_melden() to authenticated;
grant execute on function public.entnahmen_zur_forderung(uuid) to authenticated;
