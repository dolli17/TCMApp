-- ===========================================================================
-- Paket 8: Versand der Benachrichtigungen (docs/umbau/08-uebriges.md, Abschnitt 6)
--
-- Pflichtpunkte aus Abschnitt 10:
--    8  Unzustellbare Pflichtmail: verworfen, bleibt in der App, kein
--       Hinweis: test_unzustellbare_pflichtmail
--   12  Abholen: nur service_role (Admin abgewiesen), kein Doppelversand,
--       Bündelung, Rang, je Empfänger höchstens 20, Mail und Push stören sich
--       nicht, Freigeben nur frisch Abgeholtes: test_abholen_*, test_mails_*,
--       test_pushes_*, test_flut_*
--   13  Zeitgeber: test_zeitgeber
--   14  (Teil) Benachrichtigungen nach drei Monaten: test_benachrichtigungen_aufraeumen
--
-- Übernommen aus alt/09_benachrichtigungs_mails.sql, alt/16_benachrichtigungs_pushes.sql,
-- alt/41_benachrichtigungen_aufraeumen.sql, alt/43_security_audit.sql (Flut,
-- alte Pflichtmail, Unzustellbares belegt keinen Platz, Push fair),
-- alt/42_app_rpcs.sql (Anbieter in den Geräten) und alt/46_ungetestete_rpcs.sql
-- (Stilllegen und Freigeben; Admins jetzt abgewiesen).
--
-- Die Tests rufen als service_role auf und lesen das Ergebnis als jsonb,
-- gefiltert auf die eigenen Personen: Der Seed enthält eigene Nachrichten.
-- ===========================================================================

/** mails_abholen als Dienst; Ergebnis als jsonb-Liste der Zeilen. */
create or replace function tests.mails_abholen(p_limit integer default 200)
returns jsonb
language plpgsql as $f$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'service_role', true);
  v := coalesce((select jsonb_agg(to_jsonb(x)) from public.mails_abholen(p_limit) x), '[]'::jsonb);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

create or replace function tests.pushes_abholen(p_limit integer default 200)
returns jsonb
language plpgsql as $f$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', null, true);
  perform set_config('role', 'service_role', true);
  v := coalesce((select jsonb_agg(to_jsonb(x)) from public.pushes_abholen(p_limit) x), '[]'::jsonb);
  perform set_config('role', 'postgres', true);
  return v;
end; $f$;

/** Die Zeile einer Person aus dem Ergebnis des Abholens. */
create or replace function tests.zeile(p_ergebnis jsonb, p_person uuid)
returns jsonb
language sql as $f$
  select z from jsonb_array_elements(p_ergebnis) z where z ->> 'empfaenger_id' = p_person::text;
$f$;

/** Legt eine Benachrichtigung direkt an, auf Wunsch zurückdatiert. */
create or replace function tests.nachricht(p_person uuid, p_art text, p_alter interval default '0', p_text text default 'Text')
returns uuid
language plpgsql as $f$
declare v_id uuid;
begin
  insert into public.benachrichtigungen (empfaenger_id, art, titel, text, angelegt_am)
  values (p_person, p_art, 'Titel', p_text, now() - p_alter)
  returning id into v_id;
  return v_id;
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechte
-- ---------------------------------------------------------------------------

create or replace function tests.test_abholen_rechte()
returns setof text language plpgsql as $f$
declare m record; pw record; v record; v_sql text;
begin
  select * into m from tests.person() limit 1;
  select * into pw from tests.person('Paul', 'platzwart') limit 1;
  select * into v from tests.person('Vera', 'vorstand') limit 1;

  foreach v_sql in array array[
    'select * from public.mails_abholen()', 'select public.mails_freigeben(''{}'')',
    'select * from public.pushes_abholen()', 'select public.pushes_freigeben(''{}'')',
    'select public.push_geraet_stilllegen(''x'')'] loop
    perform tests.act_as(m.auth_id);
    return next throws_ok(v_sql, '42501', null, 'Mitglied abgewiesen: ' || v_sql);
    perform set_config('role', 'postgres', true);
    perform tests.act_as(pw.auth_id);
    return next throws_ok(v_sql, '42501', null, 'Platzwart abgewiesen: ' || v_sql);
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v.auth_id);
    return next throws_ok(v_sql, '42501', null, 'Vorstand abgewiesen: ' || v_sql);
    perform set_config('role', 'postgres', true);
    perform tests.act_as_anon();
    return next throws_ok(v_sql, '42501', null, 'anon abgewiesen: ' || v_sql);
    perform set_config('role', 'postgres', true);
  end loop;

  return next ok(has_function_privilege('service_role', 'public.mails_abholen(integer)', 'execute')
                 and has_function_privilege('service_role', 'public.mails_freigeben(uuid[])', 'execute')
                 and has_function_privilege('service_role', 'public.pushes_abholen(integer)', 'execute')
                 and has_function_privilege('service_role', 'public.pushes_freigeben(uuid[])', 'execute')
                 and has_function_privilege('service_role', 'public.push_geraet_stilllegen(text)', 'execute'),
    'Der Dienst ruft alle fünf');
end; $f$;

-- ---------------------------------------------------------------------------
-- Mails
-- ---------------------------------------------------------------------------

create or replace function tests.test_mails_abholen()
returns setof text language plpgsql as $f$
declare a record; k record; t record; v1 uuid; v2 uuid; v3 uuid; vp uuid; vt uuid; v_e jsonb; v_z jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.person('Kurt') limit 1;
  select * into t from tests.person('Test') limit 1;  -- behält die Testadresse
  perform tests.mailadresse(a.person_id);

  v1 := tests.nachricht(a.person_id, 'buchung_storniert', '2 hours');
  v2 := tests.nachricht(a.person_id, 'austritt', '1 hour');
  update public.benachrichtigungen set betrifft_id = k.person_id where id = v2;
  v3 := tests.nachricht(a.person_id, 'lastschrift_angekuendigt', '3 hours');
  vp := tests.nachricht(a.person_id, 'mitspieler_dazu');   -- ohne Mail
  vt := tests.nachricht(t.person_id, 'buchung_storniert');

  v_e := tests.mails_abholen();
  v_z := tests.zeile(v_e, a.person_id);
  return next is(v_z -> 'ids', to_jsonb(array[v3, v1, v2]), 'Gebündelt: eine Zeile je Empfänger, die Ids nach Zeit');
  return next is(array[v_z ->> 'email', v_z ->> 'vorname'],
    array[(select email::text from public.personen where id = a.person_id), 'Anna'], 'mit Adresse und Vorname');
  return next is(v_z -> 'eintraege' -> 2 ->> 'betrifft_name', private.person_name(k.person_id), 'Der Eintrag nennt die betroffene Person');
  return next is(v_z -> 'eintraege' -> 0 ->> 'gruppe', 'geld', 'und die Gruppe');
  return next ok((v_z -> 'eintraege' -> 0) ?& array['art', 'titel', 'text', 'angelegt_am', 'veranstaltung_id', 'belegung_id'],
    'Jeder Eintrag hat Art, Titel, Text, Zeit, Veranstaltung und Belegung');
  return next is(tests.zeile(v_e, t.person_id), null, 'Eine Testadresse bekommt nichts');
  return next is((select row(gemailt_am is not null, mail_verworfen_am is not null)::text
                   from public.benachrichtigungen where id = vt), '(t,t)', 'sie ist abgehakt und als verworfen markiert');
  return next is((select row(gemailt_am is not null, mail_verworfen_am is not null)::text
                   from public.benachrichtigungen where id = vp), '(t,t)', 'ebenso eine Art ohne Mail');
  return next is((select count(*)::integer from public.benachrichtigungen where id in (v1, v2, v3) and gepusht_am is null), 3,
    'Mail und Push stören sich nicht');

  v_e := tests.mails_abholen();
  return next is(tests.zeile(v_e, a.person_id), null, 'Ein zweiter Lauf schickt nichts doppelt');
end; $f$;

create or replace function tests.test_unzustellbare_pflichtmail()
returns setof text language plpgsql as $f$
declare t record; v_id uuid; v_vorher integer;
begin
  select * into t from tests.person('Test') limit 1;  -- Testadresse
  v_id := tests.nachricht(t.person_id, 'lastschrift_angekuendigt');
  select count(*)::integer into v_vorher from public.benachrichtigungen where id <> v_id;

  perform tests.mails_abholen();
  return next is((select row(gemailt_am is not null, mail_verworfen_am is not null, gelesen_am is null)::text
                   from public.benachrichtigungen where id = v_id), '(t,t,t)',
    'Die unzustellbare Pflichtmail wird verworfen und steht weiter ungelesen in der App');
  return next is((select count(*)::integer from public.benachrichtigungen where id <> v_id), v_vorher,
    'Es entsteht kein Hinweis an die Verwaltung');
end; $f$;

create or replace function tests.test_alte_pflichtmail_verfaellt_nicht()
returns setof text language plpgsql as $f$
declare a record; v_pflicht uuid; v_alt uuid; v_z jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.mailadresse(a.person_id);
  v_pflicht := tests.nachricht(a.person_id, 'lastschrift_angekuendigt', '25 hours');
  v_alt := tests.nachricht(a.person_id, 'buchung_storniert', '25 hours');

  v_z := tests.zeile(tests.mails_abholen(), a.person_id);
  return next is(v_z -> 'ids', to_jsonb(array[v_pflicht]), 'Die alte Pflichtmail geht noch hinaus');
  return next is((select mail_verworfen_am from public.benachrichtigungen where id = v_pflicht), null, 'und ist nicht verworfen');
  return next is((select row(gemailt_am is not null, mail_verworfen_am is not null)::text
                   from public.benachrichtigungen where id = v_alt), '(t,t)', 'Die alte andere ist verworfen');
end; $f$;

create or replace function tests.test_flut_haelt_pflichtmail_nicht_auf()
returns setof text language plpgsql as $f$
declare a record; b record; v_pflicht uuid; v_e jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  perform tests.mailadresse(a.person_id);
  perform tests.mailadresse(b.person_id);
  perform tests.nachricht(a.person_id, 'buchung_ausgetragen', make_interval(secs => 600 - i)) from generate_series(1, 300) i;
  v_pflicht := tests.nachricht(b.person_id, 'lastschrift_angekuendigt');

  v_e := tests.mails_abholen(50);
  return next is(tests.zeile(v_e, b.person_id) -> 'ids', to_jsonb(array[v_pflicht]), 'Die Pflichtmail ist dabei');
  return next is(jsonb_array_length(tests.zeile(v_e, a.person_id) -> 'ids'), 20, 'Der Geflutete bekommt höchstens 20');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = a.person_id and gemailt_am is null), 280, 'Der Rest wartet');
end; $f$;

create or replace function tests.test_unzustellbares_belegt_keinen_platz()
returns setof text language plpgsql as $f$
declare a record; v_wichtig uuid; v_e jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.mailadresse(a.person_id);
  perform tests.nachricht(a.person_id, 'mitspieler_dazu', make_interval(secs => 100 - i)) from generate_series(1, 30) i;
  v_wichtig := tests.nachricht(a.person_id, 'buchung_verdraengt');

  v_e := tests.mails_abholen(5);
  return next is(tests.zeile(v_e, a.person_id) -> 'ids', to_jsonb(array[v_wichtig]), 'Nur die Verdrängung geht hinaus');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = a.person_id and art = 'mitspieler_dazu'
                     and gemailt_am is not null and mail_verworfen_am is not null), 30,
    'Die 30 ohne Mail sind abgehakt und verworfen');
end; $f$;

create or replace function tests.test_mails_freigeben()
returns setof text language plpgsql as $f$
declare a record; v1 uuid; v2 uuid; v3 uuid; vt uuid; t record; v_anzahl integer;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into t from tests.person('Test') limit 1;
  perform tests.mailadresse(a.person_id);
  v1 := tests.nachricht(a.person_id, 'buchung_storniert');
  v2 := tests.nachricht(a.person_id, 'buchung_storniert');
  v3 := tests.nachricht(a.person_id, 'buchung_storniert');
  vt := tests.nachricht(t.person_id, 'buchung_storniert');
  perform tests.mails_abholen();
  update public.benachrichtigungen set gemailt_am = now() - interval '2 hours' where id = v3;

  perform set_config('role', 'service_role', true);
  v_anzahl := public.mails_freigeben(array[v1, v3, vt, gen_random_uuid()]);
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 1, 'Freigegeben wird nur frisch Abgeholtes, nicht Verworfenes');
  return next is((select array_agg(id order by id) from public.benachrichtigungen
                   where id in (v1, v2, v3) and gemailt_am is null), array[v1], 'v1 ist wieder offen, v2 und v3 nicht');
  return next is(tests.zeile(tests.mails_abholen(), a.person_id) -> 'ids', to_jsonb(array[v1]), 'Der nächste Lauf nimmt sie mit');

  perform set_config('role', 'service_role', true);
  return next is(public.mails_freigeben('{}') + public.mails_freigeben(null), 0, 'Leer und null: 0');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Push
-- ---------------------------------------------------------------------------

create or replace function tests.test_pushes_abholen()
returns setof text language plpgsql as $f$
declare a record; f record; o record; v_alt uuid; v_e jsonb; v_z jsonb; v_m uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into f from tests.person('Fritz') limit 1;
  select * into o from tests.person('Ohne') limit 1;
  perform tests.geraet(a.person_id, 'tok-a1');
  perform tests.geraet(a.person_id, 'tok-a2');
  perform tests.geraet(a.person_id, 'tok-a3');
  update public.push_geraete set stillgelegt_am = now() where token = 'tok-a3';
  perform tests.geraet(f.person_id, 'tok-f', 'fcm');

  perform tests.nachricht(a.person_id, 'buchung_storniert', make_interval(secs => 100 - i)) from generate_series(1, 30) i;
  v_alt := tests.nachricht(a.person_id, 'buchung_storniert', '25 hours');
  perform tests.nachricht(f.person_id, 'mitspieler_dazu');
  perform tests.nachricht(o.person_id, 'buchung_storniert');
  perform tests.mailadresse(a.person_id);
  v_m := tests.nachricht(a.person_id, 'lastschrift_angekuendigt');

  v_e := tests.pushes_abholen();
  v_z := tests.zeile(v_e, a.person_id);
  return next is(jsonb_array_length(v_z -> 'ids'), 20, 'Je Empfänger höchstens 20');
  return next is((select jsonb_agg(g order by g ->> 'token') from jsonb_array_elements(v_z -> 'geraete') g),
    '[{"token": "tok-a1", "anbieter": "apns"}, {"token": "tok-a2", "anbieter": "apns"}]'::jsonb,
    'Die Geräte mit Anbieter, ohne stillgelegte');
  return next ok(not (v_z ? 'tokens'), 'Eine Spalte tokens gibt es nicht');
  return next is(tests.zeile(v_e, f.person_id) -> 'geraete', '[{"token": "tok-f", "anbieter": "fcm"}]'::jsonb,
    'Wer nur fcm hat, bekommt seine Nachricht');
  return next is(tests.zeile(v_e, o.person_id), null, 'Ohne Gerät nichts');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = a.person_id and art = 'buchung_storniert' and gepusht_am is null), 10, '10 bleiben offen');
  return next is((select push_verworfen_am is not null from public.benachrichtigungen where id = v_alt), true, 'Die alte ist verworfen');
  return next is((select row(push_verworfen_am is not null, gemailt_am is null)::text from public.benachrichtigungen where id = v_m),
    '(t,t)', 'Eine Art ohne Push wird verworfen; der Mail-Haken bleibt unberührt');

  v_e := tests.pushes_abholen();
  return next is(jsonb_array_length(tests.zeile(v_e, a.person_id) -> 'ids'), 10, 'Der nächste Lauf nimmt den Rest');
  v_e := tests.pushes_abholen();
  return next is(tests.zeile(v_e, a.person_id), null, 'danach nichts doppelt');
end; $f$;

create or replace function tests.test_pushes_freigeben()
returns setof text language plpgsql as $f$
declare a record; v1 uuid; v2 uuid; v_anzahl integer;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.geraet(a.person_id);
  perform tests.mailadresse(a.person_id);
  v1 := tests.nachricht(a.person_id, 'buchung_storniert');
  v2 := tests.nachricht(a.person_id, 'buchung_storniert');
  perform tests.pushes_abholen();
  perform tests.mails_abholen();
  update public.benachrichtigungen set gepusht_am = now() - interval '2 hours' where id = v2;

  perform set_config('role', 'service_role', true);
  v_anzahl := public.pushes_freigeben(array[v1, v2, gen_random_uuid()]);
  perform set_config('role', 'postgres', true);
  return next is(v_anzahl, 1, 'Nur frisch Abgeholtes');
  return next is((select row(gepusht_am is null, gemailt_am is not null)::text from public.benachrichtigungen where id = v1),
    '(t,t)', 'Der Push ist wieder offen, der Haken der Mail bleibt');
  return next is(tests.zeile(tests.pushes_abholen(), a.person_id) -> 'ids', to_jsonb(array[v1]), 'Der nächste Lauf nimmt sie mit');
  perform set_config('role', 'service_role', true);
  return next is(public.pushes_freigeben('{}') + public.pushes_freigeben(null), 0, 'Leer und null: 0');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_push_geraet_stilllegen()
returns setof text language plpgsql as $f$
declare a record; v_zeit timestamptz;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.geraet(a.person_id, 'tok-a');
  perform tests.nachricht(a.person_id, 'buchung_storniert');

  perform set_config('role', 'service_role', true);
  perform public.push_geraet_stilllegen('  tok-a ');
  perform set_config('role', 'postgres', true);
  select stillgelegt_am into v_zeit from public.push_geraete where token = 'tok-a';
  return next ok(v_zeit is not null, 'Stillgelegt, Leerraum stört nicht');
  update public.push_geraete set stillgelegt_am = stillgelegt_am - interval '1 hour' where token = 'tok-a';
  select stillgelegt_am into v_zeit from public.push_geraete where token = 'tok-a';

  perform set_config('role', 'service_role', true);
  perform public.push_geraet_stilllegen('tok-a');
  perform public.push_geraet_stilllegen('gibtsnicht');
  perform public.push_geraet_stilllegen(null);
  perform set_config('role', 'postgres', true);
  return next is((select stillgelegt_am from public.push_geraete where token = 'tok-a'), v_zeit,
    'Ein zweites Stilllegen lässt den Zeitpunkt stehen; unbekannt und null sind kein Fehler');
  return next is(tests.zeile(tests.pushes_abholen(), a.person_id), null, 'Danach geht an das Gerät nichts mehr');
end; $f$;

-- ---------------------------------------------------------------------------
-- 6.2 Zeitgeber, 6.3 Aufräumen
-- ---------------------------------------------------------------------------

create or replace function tests.test_zeitgeber()
returns setof text language plpgsql as $f$
declare v_vorher bigint; v_id bigint;
begin
  return next is((select schedule from cron.job where jobname = 'benachrichtigungs-mails'), '*/5 * * * *',
    'Mails alle fünf Minuten');
  return next is((select schedule from cron.job where jobname = 'benachrichtigungs-pushes'), '* * * * *',
    'Pushes jede Minute');
  return next ok((select command from cron.job where jobname = 'benachrichtigungs-mails') like '%notification-mails%'
                 and (select command from cron.job where jobname = 'benachrichtigungs-pushes') like '%notification-pushes%',
    'Sie rufen die beiden Edge Functions');
  return next ok((select string_agg(command, ' ') from cron.job where jobname like 'benachrichtigungs-%') !~* '(bearer|eyJ|key)',
    'Kein Schlüssel im Auftragstext');

  -- Lokal und in den Tests fehlen die Geheimnisse.
  delete from vault.secrets where name in ('funktionen_url', 'dienst_schluessel');
  select count(*) into v_vorher from net.http_request_queue;
  return next is(private.versand_anstossen('notification-mails'), null, 'Ohne Geheimnisse geschieht nichts');
  return next is((select count(*) from net.http_request_queue), v_vorher, 'keine Anfrage');

  perform vault.create_secret(E' https://beispiel.example.com/functions/v1/\n', 'funktionen_url');
  return next is(private.versand_anstossen('notification-mails'), null, 'auch mit nur einem nicht');

  perform vault.create_secret('erfundener-schluessel', 'dienst_schluessel');
  v_id := private.versand_anstossen('notification-mails');
  return next is((select url from net.http_request_queue where id = v_id),
    'https://beispiel.example.com/functions/v1/notification-mails', 'Mit beiden: POST an die Function');
  return next is((select headers ->> 'Authorization' from net.http_request_queue where id = v_id),
    'Bearer erfundener-schluessel', 'mit dem alten Dienstschlüssel als Token');
  return next is((select headers ->> 'apikey' from net.http_request_queue where id = v_id),
    null, 'und nur dort');

  perform vault.update_secret((select id from vault.secrets where name = 'dienst_schluessel'), E' sb_secret_erfunden\n');
  v_id := private.versand_anstossen('notification-pushes');
  return next is((select headers ->> 'apikey' from net.http_request_queue where id = v_id),
    'sb_secret_erfunden', 'Ein neuer Schlüssel geht im Kopf apikey, ohne Leerraum vom Einfügen');
  return next is((select headers ->> 'Authorization' from net.http_request_queue where id = v_id),
    null, 'und nicht als Token: er ist keins');
  return next ok(not has_function_privilege('authenticated', 'private.versand_anstossen(text)', 'execute'),
    'Clients stoßen nichts an');
end; $f$;

create or replace function tests.test_benachrichtigungen_aufraeumen()
returns setof text language plpgsql as $f$
declare a record; v_alt uuid; v_alt_gelesen uuid; v_jung uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_alt := tests.nachricht(a.person_id, 'austritt', '3 months 1 day');
  v_alt_gelesen := tests.nachricht(a.person_id, 'austritt', '4 months');
  update public.benachrichtigungen set gelesen_am = now() - interval '4 months' where id = v_alt_gelesen;
  v_jung := tests.nachricht(a.person_id, 'austritt', '2 months 28 days');

  return next ok(private.benachrichtigungen_aufraeumen() >= 2, 'Der Lauf löscht');
  return next is((select array_agg(id) from public.benachrichtigungen where empfaenger_id = a.person_id), array[v_jung],
    'alles älter als drei Monate, gelesen oder nicht');
  return next is((select schedule from cron.job where jobname = 'benachrichtigungen-aufraeumen'), '41 3 * * *',
    'täglich um 03:41 UTC');
  return next ok(not has_function_privilege('authenticated', 'private.benachrichtigungen_aufraeumen()', 'execute'),
    'Clients rufen ihn nicht');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Versands sind eingespielt');
select * from extensions.finish();
