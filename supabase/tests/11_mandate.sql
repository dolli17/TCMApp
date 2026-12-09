-- ===========================================================================
-- Bankverbindungen und Mandate (Spezifikation Paket 4, Abschnitte 2.1, 2.2
-- und 4)
--
-- Pflichtpunkte aus Abschnitt 10:
--    5  Mandat erteilen: test_mandat_erteilen_abgewiesen, test_iban_gueltig
--    6  Ersetzen: test_mandat_ersetzen (das alte Mandat ist widerrufen); die
--       Lastschriften dazu in 13_einzug.sql (test_mandat_ersetzen_lastschriften)
--    7  Eigenes Mandat beendet den Zahler, zahlen_beenden erst ab 18:
--       test_eigenes_mandat_beendet_zahler, test_zahlen_beenden
--   21  Kein Mitglied liest die neuen Tabellen direkt (hier bankverbindungen
--       und mandate): test_mandate_tabellen_lesen
--   22  Rechte der RPCs dieser Datei: test_mandat_rpcs_nur_volle_rechte,
--       test_mandat_konto_rpcs_angemeldet
--
-- Übernommen aus alt/04_mitglieder.sql (Bankverbindung anlegen, ungültige
-- IBAN, dieselbe IBAN wird erkannt, Mandat erteilen und widerrufen, zweites
-- aktives Mandat per RPC und per insert, Rechte der Bank-RPCs, Protokoll ohne
-- IBAN) und alt/23_onboarding.sql (Mandatstext, Mandat erteilen, ohne
-- Gläubiger, bei Kindern). Gestrichen ist "Mandat für ein fremdes Konto":
-- Eine Person erteilt ihr Mandat nur noch für sich selbst, die Verwaltung
-- über mandat_erfassen.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Erfundene Gläubigerdaten mit gültigen Prüfziffern. */
create or replace function tests.glaeubiger()
returns void
language sql as $f$
  update public.einstellungen set wert = '"DE13ZZZ00000012345"' where schluessel = 'sepa.glaeubiger_id';
  update public.einstellungen set wert = '"DE82876543210000004711"' where schluessel = 'sepa.glaeubiger_iban';
$f$;

/** Leert die Gläubigerdaten. Der Seed setzt sie, einige Tests brauchen den Stand ohne. */
create or replace function tests.ohne_glaeubiger()
returns void
language sql as $f$
  update public.einstellungen set wert = '""' where schluessel in ('sepa.glaeubiger_id', 'sepa.glaeubiger_iban');
$f$;

/** Eine erfundene deutsche IBAN mit gültiger Prüfziffer (Bankleitzahl 12345678, Konto p_nr). */
create or replace function tests.iban(p_nr bigint)
returns text
language sql as $f$
  select 'DE'
    || lpad((98 - (('12345678' || lpad(p_nr::text, 10, '0') || '131400')::numeric % 97))::text, 2, '0')
    || '12345678' || lpad(p_nr::text, 10, '0');
$f$;

/** Ein Mandat auf Papier für p_person, direkt über private.mandat_anlegen. */
create or replace function tests.mandat(p_person uuid, p_nr bigint default null, p_erteilt_am date default null)
returns uuid
language plpgsql as $f$
begin
  perform tests.glaeubiger();
  return private.mandat_anlegen(p_person, tests.iban(coalesce(p_nr, (random() * 1000000000)::bigint)), null,
                                coalesce(p_erteilt_am, private.heute()), false);
end; $f$;

-- ---------------------------------------------------------------------------
-- IBAN
-- ---------------------------------------------------------------------------

create or replace function tests.test_iban_gueltig()
returns setof text language plpgsql as $f$
declare v_kurz text;
begin
  -- Prüfziffer stimmt, aber 20 statt 22 Zeichen für DE.
  v_kurz := 'DE' || lpad((98 - ('1234567800000001131400'::numeric % 97))::text, 2, '0') || '1234567800000001';
  return next ok(private.iban_gueltig(tests.iban(1)), 'Eine deutsche IBAN mit Prüfziffer ist gültig');
  return next ok(private.iban_gueltig('AT701234500000000001'), 'auch eine österreichische mit 20 Zeichen');
  return next ok(not private.iban_gueltig('DE18123456780000000001'), 'Falsche Prüfziffer');
  return next ok(not private.iban_gueltig(v_kurz), 'Richtige Prüfziffer, falsche Länge für das Land');
  return next ok(not private.iban_gueltig('XX' || substr(tests.iban(1), 3)), 'Ein Land ohne bekannte Länge');
  return next ok(not private.iban_gueltig(lower(tests.iban(1))), 'Nur in Großbuchstaben');
  return next ok(not private.iban_gueltig(null), 'Leer ist nicht gültig');
  return next is(private.iban_normalisieren(' de17 1234 5678 0000 0000 01 '), 'DE17123456780000000001',
    'Leerzeichen und Kleinbuchstaben normalisiert die Eingabe');
end; $f$;

-- ---------------------------------------------------------------------------
-- Mandat erteilen (4.3)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mandat_vorschau()
returns setof text language plpgsql as $f$
declare a record; v jsonb;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.ohne_glaeubiger();

  perform tests.act_as(a.auth_id);
  v := public.mandat_vorschau();
  perform set_config('role', 'postgres', true);
  return next is(v ->> 'moeglich', 'false', 'Ohne Gläubiger-ID ist ein Mandat nicht möglich');
  return next is(v ->> 'mandatstext', null, 'und es gibt keinen Text');

  perform tests.glaeubiger();
  perform tests.act_as(a.auth_id);
  v := public.mandat_vorschau();
  perform set_config('role', 'postgres', true);
  return next is(v ->> 'moeglich', 'true', 'Mit Gläubigerdaten möglich');
  return next ok(v ->> 'mandatstext' like '%Gläubiger-Identifikationsnummer: DE13ZZZ00000012345%',
    'Der Text nennt die Gläubiger-ID');
  return next ok(v ->> 'mandatstext' like '%Mandatsreferenz: wird mit dem Erteilen vergeben%',
    'die Referenz steht erst im erteilten Mandat');
  return next is(v ->> 'inhaber', private.person_name(a.person_id), 'Vorschlag für den Inhaber ist der eigene Name');
end; $f$;

create or replace function tests.test_mandat_erteilen()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; m public.mandate; b public.bankverbindungen;
begin
  perform tests.glaeubiger();
  select * into a from tests.person('Anna') limit 1;

  perform tests.act_as(a.auth_id);
  v_id := public.mandat_erteilen(' de17 1234 5678 0000 0000 01', null, true);
  perform set_config('role', 'postgres', true);

  select * into m from public.mandate where id = v_id;
  select * into b from public.bankverbindungen where id = m.bankverbindung_id;
  return next is(m.stand, 'aktiv'::public.mandatsstand, 'Das Mandat ist aktiv');
  return next ok(m.referenz ~ ('^TCM-' || tests.jahr() || '-[0-9]{5}$'), 'Referenz TCM-<Jahr>-<Nummer>: ' || m.referenz);
  return next is(m.erteilt_am, private.heute(), 'erteilt heute');
  return next ok(m.erteilt_online_am is not null, 'online erteilt');
  return next ok(m.mandatstext like '%Mandatsreferenz: ' || m.referenz || '%', 'Der Text nennt die Referenz');
  return next is(m.inhaber_bestaetigt, private.person_name(a.person_id), 'Inhaber ohne Angabe: der eigene Name');
  return next is(b.person_id, a.person_id, 'Die Bankverbindung gehört der Person');
  return next is(b.iban_ende, '0001', 'mit den letzten vier Zeichen');
  return next is(private.iban_entschluesseln(b.iban_verschluesselt), 'DE17123456780000000001',
    'Die IBAN liegt normalisiert und verschlüsselt');
  return next ok(b.iban_verschluesselt::text not like '%0000000001%', 'und nicht im Klartext');
end; $f$;

/** Pflichtpunkt 5. */
create or replace function tests.test_mandat_erteilen_abgewiesen()
returns setof text language plpgsql as $f$
declare a record; e record; k record; v_kurz text; v_ohne uuid; v_iban text := tests.iban(1);
begin
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true, (private.heute() - interval '15 years')::date) limit 1;
  v_kurz := 'DE' || lpad((98 - ('1234567800000001131400'::numeric % 97))::text, 2, '0') || '1234567800000001';
  v_ohne := tests.anmeldung();
  perform tests.ohne_glaeubiger();

  perform tests.act_as(a.auth_id);
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    '23514', 'Die Gläubigerdaten des Vereins fehlen noch. Bitte wende dich an den Vorstand.', 'Ohne Gläubigerdaten');
  perform set_config('role', 'postgres', true);
  perform tests.glaeubiger();

  perform tests.act_as(k.auth_id);
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    '23514', 'Ein Mandat erteilen Erwachsene. Für Kinder zahlt der Elternteil.', 'Ein Minderjähriger erteilt kein Mandat');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    '42501', 'Für Kinder zahlst du über dein eigenes Mandat.', 'Mit dem Kopf x-tcm-person abgewiesen');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(a.auth_id);
  return next throws_ok($$ select public.mandat_erteilen('DE18123456780000000001', null, true) $$,
    '22023', 'Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.', 'Falsche Prüfziffer');
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_kurz),
    '22023', 'Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.', 'Falsche Länge für das Land');
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, false) $$, v_iban),
    '22023', 'Bitte bestätige das Mandat ausdrücklich.', 'Ohne Zustimmung');
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, null) $$, v_iban),
    '22023', 'Bitte bestätige das Mandat ausdrücklich.', 'Zustimmung leer');
  return next throws_ok(format($$ select public.mandat_erteilen(%L, repeat('x', 71), true) $$, v_iban),
    '22023', null, 'Inhaber zu lang');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v_ohne);
  return next throws_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    '42501', 'Bitte melde dich an.', 'Ein Konto ohne Person');
  perform set_config('role', 'postgres', true);

  return next is((select count(*)::integer from public.mandate where person_id in (a.person_id, k.person_id, e.person_id)), 0,
    'Kein Mandat entstanden');
end; $f$;

/** Pflichtpunkt 6, erster Teil: Das neue Mandat ersetzt das alte und die Bankverbindung. */
create or replace function tests.test_mandat_ersetzen()
returns setof text language plpgsql as $f$
declare a record; v_1 uuid; v_2 uuid; v_3 uuid; v_b1 uuid; v_b2 uuid; v_b3 uuid;
  v_i1 text := tests.iban(1); v_i2 text := tests.iban(2);
begin
  perform tests.glaeubiger();
  select * into a from tests.person('Anna') limit 1;

  perform tests.act_as(a.auth_id);
  v_1 := public.mandat_erteilen(v_i1, null, true);
  v_2 := public.mandat_erteilen(v_i1, null, true);
  perform set_config('role', 'postgres', true);
  v_b1 := (select bankverbindung_id from public.mandate where id = v_1);
  v_b2 := (select bankverbindung_id from public.mandate where id = v_2);

  return next is((select array[stand::text, beendet_am::text] from public.mandate where id = v_1),
    array['widerrufen', private.heute()::text], 'Das alte Mandat ist widerrufen, beendet heute');
  return next is((select stand from public.mandate where id = v_2), 'aktiv'::public.mandatsstand, 'das neue aktiv');
  return next is(v_b2, v_b1, 'Dieselbe IBAN mit demselben Inhaber: dieselbe Bankverbindung');

  perform tests.act_as(a.auth_id);
  v_3 := public.mandat_erteilen(v_i2, 'Anna und Bert', true);
  perform set_config('role', 'postgres', true);
  v_b3 := (select bankverbindung_id from public.mandate where id = v_3);
  return next isnt(v_b3, v_b1, 'Eine andere IBAN: eine neue Bankverbindung');
  -- Nicht nach angelegt_am sortieren: In einer Transaktion ist es gleich.
  return next is((select array[(select aktiv from public.bankverbindungen where id = v_b1),
                               (select aktiv from public.bankverbindungen where id = v_b3)]),
    array[false, true], 'die alte ist nicht mehr aktiv');
  return next is((select count(*)::integer from public.mandate where person_id = a.person_id and stand in ('aktiv', 'gesperrt')), 1,
    'Es bleibt ein laufendes Mandat');
  return next is((select inhaber from public.bankverbindungen where id = v_b3), 'Anna und Bert', 'mit dem angegebenen Inhaber');
end; $f$;

/** Pflichtpunkt 7, erster Teil: Ein eigenes Mandat beendet den Zahler. */
create or replace function tests.test_eigenes_mandat_beendet_zahler()
returns setof text language plpgsql as $f$
declare e record; k record; v_iban text := tests.iban(7);
begin
  perform tests.glaeubiger();
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true, (private.heute() - interval '19 years')::date) limit 1;

  return next is(private.zahler_von(k.person_id), e.person_id, 'Vorher zahlt der Elternteil');

  perform tests.act_as(k.auth_id);
  perform public.mandat_erteilen(v_iban, null, true);
  perform set_config('role', 'postgres', true);

  return next is((select zahler_id from public.mitgliedschaften where person_id = k.person_id), null,
    'Mit dem eigenen Mandat ist der Zahler leer');
  return next is(private.zahler_von(k.person_id), k.person_id, 'die Person zahlt selbst');
  return next ok(exists (select 1 from public.benachrichtigungen
                          where empfaenger_id = e.person_id and betrifft_id = k.person_id and art = 'zahlt_selbst'
                            and titel = private.person_name(k.person_id) || ' zahlt jetzt selbst'),
    'Der bisherige Zahler bekommt die Nachricht');
end; $f$;

/** Pflichtpunkt 7, zweiter Teil: zahlen_beenden geht erst ab 18. */
create or replace function tests.test_zahlen_beenden()
returns setof text language plpgsql as $f$
declare e record; k record; g record; f record;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, false, (private.heute() - interval '17 years')::date) limit 1;
  select * into g from tests.kind(e.person_id, false, (private.heute() - interval '18 years')::date) limit 1;
  select * into f from tests.person('Fremd') limit 1;
  update public.personen set vorname = 'Klara' where id = k.person_id;

  perform tests.act_as(e.auth_id);
  return next throws_ok(format($$ select public.zahlen_beenden(%L) $$, k.person_id),
    '23514', 'Das Zahlen kannst du beenden, wenn Klara 18 ist.', 'Vor dem 18. Geburtstag nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(f.auth_id);
  return next throws_ok(format($$ select public.zahlen_beenden(%L) $$, g.person_id),
    '42501', 'Für diese Person zahlst du nicht.', 'Ein Fremder nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next throws_ok(format($$ select public.zahlen_beenden(%L) $$, g.person_id),
    '42501', 'Für Kinder zahlst du über dein eigenes Mandat.', 'Nicht mit dem Kopf eines Kindes');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(e.auth_id);
  perform public.zahlen_beenden(g.person_id);
  perform set_config('role', 'postgres', true);
  return next is((select zahler_id from public.mitgliedschaften where person_id = g.person_id), null,
    'Am 18. Geburtstag: der Zahler ist leer');
  return next ok(exists (select 1 from public.benachrichtigungen
                          where empfaenger_id = g.person_id and art = 'zahlen_beendet'),
    'Die Person wird gebeten, ein eigenes Mandat zu hinterlegen');
  return next is((select zahler_id from public.mitgliedschaften where person_id = k.person_id), e.person_id,
    'Für das jüngere Kind zahlt der Elternteil weiter');
end; $f$;

-- ---------------------------------------------------------------------------
-- Verwaltung (4.4)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mandat_erfassen()
returns setof text language plpgsql as $f$
declare v record; e record; k record; v_id uuid; m public.mandate; v_iban text := tests.iban(3);
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, false, (private.heute() - interval '19 years')::date) limit 1;

  perform tests.act_as(v.auth_id);
  v_id := public.mandat_erfassen(k.person_id, v_iban, 'Karl Konto', private.heute() - 30);
  return next throws_ok(format($$ select public.mandat_erfassen(%L, %L, null, %L) $$,
                               k.person_id, v_iban, private.heute() + 1),
    '22023', 'Das Datum des Mandats darf nicht in der Zukunft liegen.', 'Nicht in der Zukunft');
  return next throws_ok(format($$ select public.mandat_erfassen(gen_random_uuid(), %L, null, %L) $$,
                               v_iban, private.heute()),
    'P0002', 'Diese Person gibt es nicht.', 'Unbekannte Person');
  perform set_config('role', 'postgres', true);

  select * into m from public.mandate where id = v_id;
  return next is(array[m.stand::text, m.erteilt_am::text], array['aktiv', (private.heute() - 30)::text],
    'Ein Mandat auf Papier, auch für eine Person ohne Zugang, mit dem Tag der Erteilung');
  return next ok(m.erteilt_online_am is null and m.mandatstext is null, 'ohne Online-Nachweis');
  return next is((select inhaber from public.bankverbindungen where id = m.bankverbindung_id), 'Karl Konto',
    'mit dem angegebenen Inhaber');
  return next is((select zahler_id from public.mitgliedschaften where person_id = k.person_id), e.person_id,
    'Ein erfasstes Mandat beendet den Zahler nicht');
end; $f$;

/** Widerruf, Sperre, Entsperren ohne Lastschriften. Die drei Fälle mit Lastschriften in 13_einzug.sql. */
create or replace function tests.test_mandat_widerrufen_sperren()
returns setof text language plpgsql as $f$
declare v record; a record; v_id uuid; v_iban text := tests.iban(9);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  v_id := tests.mandat(a.person_id, 1);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.mandat_sperren(%L, ' ') $$, v_id),
    '22023', 'Bitte einen Grund für die Sperre angeben.', 'Sperre braucht einen Grund');
  perform public.mandat_sperren(v_id, 'Konto gekündigt');
  return next throws_ok(format($$ select public.mandat_sperren(%L, 'noch mal') $$, v_id),
    '23514', 'Das Mandat ist schon gesperrt.', 'Zweimal sperren nicht');
  perform set_config('role', 'postgres', true);

  return next is((select array[stand::text, sperrgrund] from public.mandate where id = v_id),
    array['gesperrt', 'Konto gekündigt'], 'Das Mandat ist gesperrt, mit Grund');
  return next is(private.gueltiges_mandat(a.person_id, private.heute()), null, 'Ein gesperrtes Mandat gilt nicht');
  return next ok((select text not like '%gekündigt%' from public.benachrichtigungen
                   where empfaenger_id = a.person_id and art = 'mandat_gesperrt'),
    'Die Person bekommt eine Nachricht, ohne den Grund');

  perform tests.act_as(v.auth_id);
  perform public.mandat_entsperren(v_id);
  return next throws_ok(format($$ select public.mandat_entsperren(%L) $$, v_id),
    '23514', 'Das Mandat ist nicht gesperrt.', 'Ein aktives entsperren nicht');
  return next throws_ok(format($$ select public.mandat_widerrufen(%L, %L) $$, v_id, private.heute() + 1),
    '22023', null, 'Widerruf nicht in der Zukunft');
  perform public.mandat_widerrufen(v_id);
  return next throws_ok(format($$ select public.mandat_widerrufen(%L) $$, v_id),
    '23514', 'Das Mandat ist bereits beendet.', 'Zweimal widerrufen nicht');
  return next throws_ok($$ select public.mandat_widerrufen(gen_random_uuid()) $$,
    'P0002', 'Dieses Mandat gibt es nicht.', 'Unbekanntes Mandat');
  perform set_config('role', 'postgres', true);

  return next is((select array[stand::text, beendet_am::text] from public.mandate where id = v_id),
    array['widerrufen', private.heute()::text], 'Widerrufen, beendet heute');

  -- Danach lässt sich ein neues Mandat erteilen.
  perform tests.act_as(a.auth_id);
  return next lives_ok(format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    'Nach dem Widerruf geht ein neues Mandat');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Nie ändern, nie löschen; die Übergänge des Stands. Auch als Tabellenbesitzer. */
create or replace function tests.test_mandat_und_bankverbindung_unveraenderlich()
returns setof text language plpgsql as $f$
declare a record; v_id uuid; v_b uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  v_id := tests.mandat(a.person_id, 1);
  v_b := (select bankverbindung_id from public.mandate where id = v_id);

  return next throws_ok(format($$ update public.bankverbindungen set iban_ende = '9999' where id = %L $$, v_b),
    '23514', 'Eine Bankverbindung wird nie geändert, nur ersetzt.', 'Bankverbindung ändern geht nicht');
  return next throws_ok(format($$ update public.bankverbindungen set iban_verschluesselt = null, iban_fingerabdruck = null where id = %L $$, v_b),
    '23514', null, 'IBAN leeren nur bei einer gelöschten Person');
  return next throws_ok(format($$ delete from public.bankverbindungen where id = %L $$, v_b),
    '23514', 'Eine Bankverbindung wird nie gelöscht.', 'Bankverbindung löschen geht nicht');
  return next throws_ok(format($$ update public.mandate set referenz = 'X' where id = %L $$, v_id),
    '23514', 'Ein erteiltes Mandat wird nicht geändert.', 'Referenz ändern geht nicht');
  return next throws_ok(format($$ delete from public.mandate where id = %L $$, v_id),
    '23514', 'Ein Mandat wird nie gelöscht.', 'Mandat löschen geht nicht');
  return next throws_ok(format($$ insert into public.mandate (person_id, bankverbindung_id, referenz, erteilt_am)
                                  values (%L, %L, 'TCM-X', current_date - 1) $$, a.person_id, v_b),
    '23505', null, 'Ein zweites aktives Mandat je Person geht nicht');

  update public.mandate set stand = 'erloschen', beendet_am = private.heute() where id = v_id;
  return next throws_ok(format($$ update public.mandate set stand = 'aktiv', beendet_am = null where id = %L $$, v_id),
    '23514', null, 'Aus erloschen führt nichts zurück');
  return next throws_ok(format($$ update public.mandate set stand = 'widerrufen' where id = %L $$, v_id),
    '23514', null, 'auch nicht nach widerrufen');
end; $f$;

create or replace function tests.test_zahler_setzen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; k record; v_m uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into k from tests.person('Kind', null, false, true, (private.heute() - interval '10 years')::date) limit 1;
  v_m := tests.mitgliedschaft(a.person_id);

  perform tests.act_as(v.auth_id);
  perform public.zahler_setzen(v_m, b.person_id);
  return next is((select zahler_id from public.mitgliedschaften where id = v_m), b.person_id, 'Der Zahler ist gesetzt');
  return next throws_ok(format($$ select public.zahler_setzen(%L, %L) $$, v_m, a.person_id),
    '23514', 'Wer selbst zahlt, braucht keinen Zahler.', 'Nicht die Person selbst');
  return next throws_ok(format($$ select public.zahler_setzen(%L, %L) $$, v_m, k.person_id),
    '23514', 'Der Zahler muss volljährig sein.', 'Ein Kind zahlt nicht');
  return next throws_ok(format($$ select public.zahler_setzen(gen_random_uuid(), %L) $$, b.person_id),
    'P0002', null, 'Unbekannte Mitgliedschaft');
  perform public.zahler_setzen(v_m, null);
  perform set_config('role', 'postgres', true);
  return next is((select zahler_id from public.mitgliedschaften where id = v_m), null, 'Leer: die Person zahlt selbst');
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen und braucht_mandat
-- ---------------------------------------------------------------------------

create or replace function tests.test_braucht_mandat()
returns setof text language plpgsql as $f$
declare a record; e record; k record; o record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into o from tests.person('Ohne', null, true, false) limit 1;

  return next ok(private.braucht_mandat(a.person_id), 'Ein Mitglied ohne Zahler braucht ein Mandat');
  return next ok(not private.braucht_mandat(k.person_id), 'ein Kind mit Zahler nicht');
  return next ok(private.braucht_mandat(e.person_id), 'der Zahler des Kindes schon');
  return next ok(not private.braucht_mandat(o.person_id), 'Ohne Mitgliedschaft und ohne Forderung nicht');

  perform private.forderung_anlegen(o.person_id, null, 'sonstiges', 1000, 'Künftig', null, private.heute() + 10);
  return next ok(not private.braucht_mandat(o.person_id), 'Eine noch nicht fällige Forderung zählt nicht');
  perform private.forderung_anlegen(o.person_id, null, 'sonstiges', 1000, 'Fällig', null, private.heute());
  return next ok(private.braucht_mandat(o.person_id), 'Eine einziehbare Forderung schon');
end; $f$;

create or replace function tests.test_mein_mandat()
returns setof text language plpgsql as $f$
declare e record; k record; v_id uuid; v jsonb;
begin
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id, true) limit 1;
  v_id := tests.mandat(e.person_id, 4);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), sperrgrund = 'Geheim' where id = v_id;

  perform tests.act_as(e.auth_id);
  v := public.mein_mandat();
  perform set_config('role', 'postgres', true);
  return next is(v -> 'mandat' ->> 'id', v_id::text, 'Das eigene Mandat');
  return next is(v -> 'mandat' ->> 'stand', 'gesperrt', 'mit Stand');
  return next is(v -> 'mandat' ->> 'iban_ende', '0004', 'und den letzten vier Zeichen');
  return next ok(v::text not like '%Geheim%', 'ohne Sperrgrund');
  return next is(v ->> 'braucht_mandat', 'true', 'Der Zahler braucht ein Mandat');
  return next is(v -> 'zahlt_fuer' -> 0 ->> 'id', k.person_id::text, 'und zahlt für das Kind');

  perform tests.act_as(k.auth_id);
  v := public.mein_mandat();
  perform set_config('role', 'postgres', true);
  return next is(v -> 'mandat', 'null'::jsonb, 'Das Kind hat kein Mandat');
  return next is(v ->> 'braucht_mandat', 'false', 'und braucht keins');
end; $f$;

/** Pflichtpunkt 21 für bankverbindungen und mandate. */
create or replace function tests.test_mandate_tabellen_lesen()
returns setof text language plpgsql as $f$
declare a record; v record;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.mandat(a.person_id, 1);
  perform tests.mandat(v.person_id, 2);

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.mandate), 0, 'Ein Mitglied liest kein Mandat direkt, auch das eigene nicht');
  return next is((select count(*)::integer from public.bankverbindungen), 0, 'und keine Bankverbindung');
  return next throws_ok(format($$ insert into public.mandate (person_id, bankverbindung_id, referenz, erteilt_am)
                                  values (%L, gen_random_uuid(), 'X', current_date) $$, a.person_id),
    '42501', null, 'und schreibt nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next cmp_ok((select count(*)::integer from public.mandate), '>=', 2, 'Der Vorstand liest die Mandate');
  return next is((select count(*)::integer from public.bankverbindungen where person_id = a.person_id), 1,
    'und die Bankverbindungen');
  return next throws_ok($$ select iban_verschluesselt from public.bankverbindungen $$,
    '42501', null, 'aber nicht die verschlüsselte IBAN');
  return next throws_ok($$ select iban_fingerabdruck from public.bankverbindungen $$,
    '42501', null, 'und nicht den Fingerabdruck');
  return next throws_ok($$ update public.mandate set sperrgrund = 'x' $$, '42501', null, 'Auch der Vorstand schreibt nicht direkt');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Aus alt/04_mitglieder.sql: Das Protokoll enthält die IBAN nicht. */
create or replace function tests.test_protokoll_ohne_iban()
returns setof text language plpgsql as $f$
declare v record; a record; v_iban text := tests.iban(4711);
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  perform tests.act_as(v.auth_id);
  perform public.mandat_erfassen(a.person_id, v_iban, null, private.heute());
  perform set_config('role', 'postgres', true);

  return next ok(exists (select 1 from public.protokoll where tabelle = 'bankverbindungen' and betrifft_id = a.person_id),
    'Die neue Bankverbindung steht im Protokoll');
  return next ok(not exists (select 1 from public.protokoll
                              where betrifft_id = a.person_id
                                and (aenderung::text like '%000004711%' or aenderung ? 'iban_verschluesselt'
                                     or aenderung ? 'iban_fingerabdruck')),
    'ohne IBAN und Fingerabdruck');
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechte (Pflichtpunkt 22 für diese Datei)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mandat_rpcs_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare m record; p record; v_aufruf text; v_m uuid; v_iban text := tests.iban(1);
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;
  v_m := tests.mitgliedschaft(m.person_id);

  foreach v_aufruf in array array[
    format($$ select public.mandat_erfassen(%L, %L, null, current_date) $$, m.person_id, v_iban),
    $$ select public.mandat_widerrufen(gen_random_uuid()) $$,
    $$ select public.mandat_sperren(gen_random_uuid(), 'x') $$,
    $$ select public.mandat_entsperren(gen_random_uuid()) $$,
    format($$ select public.zahler_setzen(%L, %L) $$, v_m, p.person_id)
  ] loop
    perform tests.act_as(m.auth_id);
    return next throws_ok(v_aufruf, '42501', null, 'Mitglied: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
    perform tests.act_as(p.auth_id);
    return next throws_ok(v_aufruf, '42501', null, 'Platzwart: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
    perform tests.act_as_anon();
    return next throws_ok(v_aufruf, '42501', null, 'anon: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
  end loop;
end; $f$;

/** Die RPCs im Konto: anon nicht, ein Konto ohne Person nicht. */
create or replace function tests.test_mandat_konto_rpcs_angemeldet()
returns setof text language plpgsql as $f$
declare v_aufruf text; v_ohne uuid := tests.anmeldung(); v_iban text := tests.iban(1);
begin
  foreach v_aufruf in array array[
    $$ select public.mandat_vorschau() $$,
    format($$ select public.mandat_erteilen(%L, null, true) $$, v_iban),
    $$ select public.mein_mandat() $$,
    $$ select public.zahlen_beenden(gen_random_uuid()) $$
  ] loop
    perform tests.act_as_anon();
    return next throws_ok(v_aufruf, '42501', null, 'anon: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
    perform tests.act_as(v_ohne);
    return next throws_ok(v_aufruf, '42501', null, 'ohne Person: ' || btrim(v_aufruf));
    perform set_config('role', 'postgres', true);
  end loop;
end; $f$;

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/23 test_onboarding_mandatstext. Derselbe Text steht in packages/core/src/onboarding.ts (Abgleich in Phase 2). */
create or replace function tests.test_mandatstext_wortgleich()
returns setof text language plpgsql as $f$
begin
  return next is(
    private.mandatstext('TC Muckensturm e.V.', 'DE98ZZZ09999999999', 'TCM-2026-00001'),
    'SEPA-Lastschriftmandat (SEPA-Basislastschrift)' || chr(10)
    || chr(10)
    || 'Zahlungsempfänger: TC Muckensturm e.V.' || chr(10)
    || 'Gläubiger-Identifikationsnummer: DE98ZZZ09999999999' || chr(10)
    || 'Mandatsreferenz: TCM-2026-00001' || chr(10)
    || 'Zahlungsart: Wiederkehrende Zahlungen' || chr(10)
    || chr(10)
    || 'Ich ermächtige TC Muckensturm e.V., Zahlungen von meinem Konto mittels Lastschrift einzuziehen. '
    || 'Zugleich weise ich mein Kreditinstitut an, die von TC Muckensturm e.V. auf mein Konto gezogenen Lastschriften einzulösen.' || chr(10)
    || chr(10)
    || 'Hinweis: Ich kann innerhalb von acht Wochen, beginnend mit dem Belastungsdatum, die Erstattung des belasteten Betrages verlangen. '
    || 'Es gelten dabei die mit meinem Kreditinstitut vereinbarten Bedingungen.',
    'Der Mandatstext ist wortgleich mit dem alten Stand');
end; $f$;

/** alt/32 test_welle3_mandat_mit_berliner_datum. */
create or replace function tests.test_mandat_berliner_datum()
returns setof text language plpgsql as $f$
declare a record;
begin
  select * into a from tests.person('Anna') limit 1;
  return next ok(pg_get_constraintdef((select oid from pg_constraint where conname = 'mandate_erteilt_nicht_kuenftig')) like '%Europe/Berlin%',
    'Die Regel rechnet mit dem Berliner Datum');
  perform set_config('timezone', 'Etc/GMT+12', true);
  return next lives_ok(format($$select tests.mandat(%L, 1, private.heute())$$, a.person_id),
    'Heute in Berlin geht, auch wenn die Sitzung anders rechnet');
  return next throws_ok(format($$select tests.mandat(%L, 2, private.heute() + 1)$$, a.person_id), '22023',
    'Das Datum des Mandats darf nicht in der Zukunft liegen.', 'Morgen nicht');
  perform set_config('timezone', 'UTC', true);
end; $f$;

/** alt/04 test_familienkonto_bei_zwei_mitgliedern_erlaubt, test_mandat_fuer_fremdes_konto_abgewiesen. */
create or replace function tests.test_mandat_konto_je_person()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_ma uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  select * into c from tests.person('Cora') limit 1;
  v_ma := tests.mandat(a.person_id, 7);
  return next lives_ok(format($$select tests.mandat(%L, 7)$$, b.person_id), 'Dieselbe IBAN für zwei Personen');
  return next isnt((select bankverbindung_id from public.mandate where person_id = b.person_id and stand = 'aktiv'),
    (select bankverbindung_id from public.mandate where id = v_ma), 'mit je eigener Bankverbindung');
  return next throws_ok(format($$insert into public.mandate (person_id, bankverbindung_id, referenz, erteilt_am)
                                 select %L, bankverbindung_id, 'TCM-FREMD-1', erteilt_am from public.mandate where id = %L$$,
                                c.person_id, v_ma), '23503', null,
    'Ein Mandat auf die Bankverbindung einer anderen Person geht nicht');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests der Mandate sind eingespielt');
select * from extensions.finish();
