-- ===========================================================================
-- Der Zeitgeber kann sich mit den neuen Supabase-Schlüsseln ausweisen.
--
-- Supabase ersetzt den alten Dienstschlüssel service_role (ein JWT) durch
-- sb_secret_…. Der neue ist kein JWT und gehört in den Kopf apikey, nicht als
-- Bearer-Token in Authorization. private.versand_anstossen schickte ihn bisher
-- immer als Token; in einem Projekt nur mit neuen Schlüsseln wären darauf weder
-- Mails noch Pushes verlässlich hinausgegangen.
--
-- Abwärtskompatibel: Steht im Vault unter dienst_schluessel noch der alte
-- Schlüssel, geht die Anfrage genau so hinaus wie bisher. Der Name des
-- Eintrags bleibt, zum Umstieg wird nur sein Wert getauscht. Rechte bleiben
-- (create or replace).
-- ===========================================================================

/**
 * Stößt eine Edge Function an: POST an <funktionen_url>/<p_funktion> mit dem
 * Dienstschlüssel. Beide stehen im Vault; fehlt eines, geschieht nichts
 * (Rückgabe null). Sonst die Id der Anfrage aus pg_net.
 */
create or replace function private.versand_anstossen(p_funktion text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url       text;
  v_schluessel text;
begin
  -- Von Hand eingetragen: Leerraum am Rand machte aus einem neuen Schlüssel
  -- sonst ein Token.
  select btrim(s.decrypted_secret, E' \t\r\n') into v_url
    from vault.decrypted_secrets s where s.name = 'funktionen_url';
  select btrim(s.decrypted_secret, E' \t\r\n') into v_schluessel
    from vault.decrypted_secrets s where s.name = 'dienst_schluessel';
  if coalesce(v_url, '') = '' or coalesce(v_schluessel, '') = '' then
    return null;
  end if;

  return net.http_post(
    url := rtrim(v_url, '/') || '/' || p_funktion,
    headers := jsonb_build_object('Content-Type', 'application/json')
      || case when starts_with(v_schluessel, 'sb_secret_')
           then jsonb_build_object('apikey', v_schluessel)
           else jsonb_build_object('Authorization', 'Bearer ' || v_schluessel)
         end,
    body := '{}'::jsonb,
    timeout_milliseconds := 20000);
end;
$$;
