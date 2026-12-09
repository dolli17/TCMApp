-- ===========================================================================
-- Umbau Paket 8: Versand der Benachrichtigungen
--
-- Spezifikation: docs/umbau/08-uebriges.md, Abschnitt 6.
--
--   Abholen     mails_abholen, mails_freigeben, pushes_abholen,
--               pushes_freigeben, push_geraet_stilllegen: nur service_role
--               (bisher durften Admins sie direkt aufrufen)
--   Zeitgeber   pg_net und private.versand_anstossen; pg_cron ruft die
--               Edge Functions notification-mails (alle 5 Minuten) und
--               notification-pushes (jede Minute). Adresse und Schlüssel
--               stehen je Umgebung im Vault (funktionen_url,
--               dienst_schluessel); fehlen sie, geschieht nichts
--   Aufräumen   private.benachrichtigungen_aufraeumen, täglich 03:41 UTC:
--               alles älter als drei Monate
--
-- Die Snippets supabase/snippets/benachrichtigungs_*_zeitplan.sql entfallen.
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

create extension if not exists pg_net with schema extensions;

-- ---------------------------------------------------------------------------
-- 6.1 Abholen
-- ---------------------------------------------------------------------------

/**
 * Holt fällige Mails ab und hakt sie ab (gemailt_am). Was nie als Mail
 * hinausgeht, wird vorher verworfen und belegt keinen Platz. Je Empfänger
 * höchstens 20 je Lauf, nach Rang, Zeit, Id; so hält eine Flut die
 * Pflichtmail nicht auf. Eine Zeile je Empfänger.
 */
create function public.mails_abholen(p_limit integer default 200)
returns table (empfaenger_id uuid, email text, vorname text, ids uuid[], eintraege jsonb)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c_je_empfaenger constant integer := 20;
begin
  -- Zwei Läufe dürfen sich nicht überholen.
  perform pg_advisory_xact_lock(hashtext('mails_abholen'));

  update public.benachrichtigungen n
     set gemailt_am = now(), mail_verworfen_am = now()
   where n.gemailt_am is null
     and not private.mail_zustellbar(n.empfaenger_id, n.art, n.angelegt_am);

  return query
  with offen as (
    select n.id, n.angelegt_am, a.rang,
           row_number() over (partition by n.empfaenger_id order by a.rang, n.angelegt_am, n.id) as nr
    from public.benachrichtigungen n
    join public.benachrichtigungsarten a on a.art = n.art
    where n.gemailt_am is null
  ),
  kandidaten as (
    select n.id from public.benachrichtigungen n
    where n.id in (
      select o.id from offen o
      where o.nr <= c_je_empfaenger
      order by o.rang, o.angelegt_am, o.id
      limit greatest(coalesce(p_limit, 200), 1))
    for update skip locked
  ),
  abgehakt as (
    update public.benachrichtigungen n
       set gemailt_am = now()
      from kandidaten k
     where n.id = k.id
    returning n.id, n.empfaenger_id, n.betrifft_id, n.art, n.titel, n.text, n.angelegt_am,
              n.veranstaltung_id, n.belegung_id
  )
  select p.id, p.email::text, p.vorname,
         array_agg(x.id order by x.angelegt_am, x.id),
         jsonb_agg(jsonb_build_object(
           'art', x.art, 'gruppe', a.gruppe, 'titel', x.titel, 'text', x.text, 'angelegt_am', x.angelegt_am,
           'betrifft_name', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                 then private.person_name(x.betrifft_id) end,
           'veranstaltung_id', x.veranstaltung_id, 'belegung_id', x.belegung_id)
           order by x.angelegt_am, x.id)
  from abgehakt x
  join public.personen p on p.id = x.empfaenger_id
  join public.benachrichtigungsarten a on a.art = x.art
  group by p.id, p.email, p.vorname;
end;
$$;

/**
 * Stellt abgeholte Mails zurück in den Versand (der Versand ist
 * gescheitert). Nur, was in der letzten Stunde abgeholt und nicht verworfen
 * wurde. Liefert die Zahl.
 */
create function public.mails_freigeben(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_anzahl integer;
begin
  update public.benachrichtigungen
     set gemailt_am = null
   where id = any (coalesce(p_ids, '{}'::uuid[]))
     and gemailt_am > now() - interval '1 hour'
     and mail_verworfen_am is null;
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

/** Wie mails_abholen, für Push; dazu die Geräte als Liste aus token und anbieter. */
create function public.pushes_abholen(p_limit integer default 200)
returns table (empfaenger_id uuid, geraete jsonb, ids uuid[], eintraege jsonb)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c_je_empfaenger constant integer := 20;
begin
  perform pg_advisory_xact_lock(hashtext('pushes_abholen'));

  update public.benachrichtigungen n
     set gepusht_am = now(), push_verworfen_am = now()
   where n.gepusht_am is null
     and not private.push_zustellbar(n.empfaenger_id, n.art, n.angelegt_am);

  return query
  with offen as (
    select n.id, n.angelegt_am, a.rang,
           row_number() over (partition by n.empfaenger_id order by a.rang, n.angelegt_am, n.id) as nr
    from public.benachrichtigungen n
    join public.benachrichtigungsarten a on a.art = n.art
    where n.gepusht_am is null
  ),
  kandidaten as (
    select n.id from public.benachrichtigungen n
    where n.id in (
      select o.id from offen o
      where o.nr <= c_je_empfaenger
      order by o.rang, o.angelegt_am, o.id
      limit greatest(coalesce(p_limit, 200), 1))
    for update skip locked
  ),
  abgehakt as (
    update public.benachrichtigungen n
       set gepusht_am = now()
      from kandidaten k
     where n.id = k.id
    returning n.id, n.empfaenger_id, n.betrifft_id, n.art, n.titel, n.text, n.angelegt_am,
              n.veranstaltung_id, n.belegung_id
  )
  select x.empfaenger_id,
         (select coalesce(jsonb_agg(jsonb_build_object('token', g.token, 'anbieter', g.anbieter) order by g.angelegt_am, g.id),
                          '[]'::jsonb)
            from public.push_geraete g
           where g.person_id = x.empfaenger_id and g.stillgelegt_am is null),
         array_agg(x.id order by x.angelegt_am, x.id),
         jsonb_agg(jsonb_build_object(
           'art', x.art, 'gruppe', a.gruppe, 'titel', x.titel, 'text', x.text, 'angelegt_am', x.angelegt_am,
           'betrifft_name', case when x.betrifft_id is not null and x.betrifft_id <> x.empfaenger_id
                                 then private.person_name(x.betrifft_id) end,
           'veranstaltung_id', x.veranstaltung_id, 'belegung_id', x.belegung_id)
           order by x.angelegt_am, x.id)
  from abgehakt x
  join public.benachrichtigungsarten a on a.art = x.art
  group by x.empfaenger_id;
end;
$$;

/** Wie mails_freigeben, für Push. */
create function public.pushes_freigeben(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_anzahl integer;
begin
  update public.benachrichtigungen
     set gepusht_am = null
   where id = any (coalesce(p_ids, '{}'::uuid[]))
     and gepusht_am > now() - interval '1 hour'
     and push_verworfen_am is null;
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

/** Legt ein Gerät still, das der Anbieter nicht mehr kennt. Der erste Zeitpunkt bleibt. */
create function public.push_geraet_stilllegen(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.push_geraete
     set stillgelegt_am = now()
   where token = btrim(coalesce(p_token, '')) and stillgelegt_am is null;
$$;

-- ---------------------------------------------------------------------------
-- 6.2 Zeitgeber
-- ---------------------------------------------------------------------------

/**
 * Stößt eine Edge Function an: POST an <funktionen_url>/<p_funktion> mit dem
 * Dienstschlüssel. Beide stehen im Vault; fehlt eines, geschieht nichts
 * (Rückgabe null). Sonst die Id der Anfrage aus pg_net.
 */
create function private.versand_anstossen(p_funktion text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url       text;
  v_schluessel text;
begin
  select s.decrypted_secret into v_url from vault.decrypted_secrets s where s.name = 'funktionen_url';
  select s.decrypted_secret into v_schluessel from vault.decrypted_secrets s where s.name = 'dienst_schluessel';
  if nullif(btrim(coalesce(v_url, '')), '') is null or nullif(btrim(coalesce(v_schluessel, '')), '') is null then
    return null;
  end if;

  return net.http_post(
    url := rtrim(v_url, '/') || '/' || p_funktion,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_schluessel),
    body := '{}'::jsonb,
    timeout_milliseconds := 20000);
end;
$$;

-- Nicht bei jeder Benachrichtigung: Eine Serie mit sechzig Terminen ergäbe
-- sonst sechzig Mails statt einer.
select cron.schedule('benachrichtigungs-mails', '*/5 * * * *', $$select private.versand_anstossen('notification-mails')$$);
select cron.schedule('benachrichtigungs-pushes', '* * * * *', $$select private.versand_anstossen('notification-pushes')$$);

-- ---------------------------------------------------------------------------
-- 6.3 Aufräumen
-- ---------------------------------------------------------------------------

/** Löscht alle Benachrichtigungen, die älter als drei Monate sind, gelesen oder nicht. */
create function private.benachrichtigungen_aufraeumen()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_anzahl integer;
begin
  delete from public.benachrichtigungen where angelegt_am < now() - interval '3 months';
  get diagnostics v_anzahl = row_count;
  return v_anzahl;
end;
$$;

select cron.schedule('benachrichtigungen-aufraeumen', '41 3 * * *', 'select private.benachrichtigungen_aufraeumen()');

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on function private.versand_anstossen(text) from public, anon, authenticated;
revoke execute on function private.benachrichtigungen_aufraeumen() from public, anon, authenticated;

revoke execute on function public.mails_abholen(integer) from public, anon, authenticated;
revoke execute on function public.mails_freigeben(uuid[]) from public, anon, authenticated;
revoke execute on function public.pushes_abholen(integer) from public, anon, authenticated;
revoke execute on function public.pushes_freigeben(uuid[]) from public, anon, authenticated;
revoke execute on function public.push_geraet_stilllegen(text) from public, anon, authenticated;
grant execute on function public.mails_abholen(integer) to service_role;
grant execute on function public.mails_freigeben(uuid[]) to service_role;
grant execute on function public.pushes_abholen(integer) to service_role;
grant execute on function public.pushes_freigeben(uuid[]) to service_role;
grant execute on function public.push_geraet_stilllegen(text) to service_role;
