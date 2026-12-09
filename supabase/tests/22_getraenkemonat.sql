-- ===========================================================================
-- Der Getränkemonat (Spezifikation Paket 6, Abschnitt 4 und getraenkemonate)
--
-- Pflichtpunkte aus Abschnitt 7:
--   10  Abrechnung: eine Forderung je Person, Betrag, Bezeichnung, Zeitraum,
--       Fälligkeit, Mitgliedschaft; stornierte zählen nicht; forderung_id;
--       Zeile im Abrechnungsmonat; Sammeleintrag: test_abrechnung
--   11  zweimal nichts, nach Erlass und Storno der Forderung auch nicht:
--       test_abrechnung_einmal_je_monat
--   12  ausgelassener älterer Monat, der laufende bleibt offen:
--       test_abrechnung_holt_nach
--   13  Monatslauf vor dem Einzug, die Forderung steht im selben Lauf in der
--       Lastschrift: test_monatslauf_rechnet_getraenke_ab
--   15  Ausgetretene werden abgerechnet: test_abrechnung_ausgetretene
--   16  nur stornierte Entnahmen: Monat bleibt offen:
--       test_abrechnung_nur_stornierte
--   17  entnahmen_zur_forderung: test_entnahmen_zur_forderung
--   18  getraenkemonate: test_getraenkemonate
--   19  Konto löschen: test_konto_loeschen_mit_offenen_entnahmen
--   dazu: ein Monat scheitert, die übrigen laufen (test_abrechnung_ein_monat_scheitert),
--   Sperre der Abrechnung (test_abrechnung_sperrt_monat), Rechte
--   (test_getraenkemonat_rechte)
--
-- Übernommen aus alt/47_getraenkemonat_abrechnen.sql (abrechnen, zweimal,
-- laufender Monat, Fälligkeit; das Schließen von Hand entfällt) und
-- alt/11_forderungen.sql (Getränkemonat: unter dem Mindestbetrag, zweite
-- Abrechnung, stornierte Entnahme, geschlossener Monat nimmt kein Storno).
-- ===========================================================================

/** Die Abrechnung, wie der Monatslauf sie ruft, ohne Anmeldung. */
create or replace function tests.abrechnen(p_stichtag date default null)
returns integer
language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', null, true);
  return private.getraenke_abrechnen(coalesce(p_stichtag, private.heute()));
end; $f$;

/** Die Getränkeforderungen einer Person, auch stornierte. */
create or replace function tests.getraenkeforderungen(p_person uuid)
returns setof public.forderungen
language sql as $f$
  select * from public.forderungen where person_id = p_person and art = 'getraenke' order by zeitraum, angelegt_am;
$f$;

-- ---------------------------------------------------------------------------
-- 4.1 Abrechnung
-- ---------------------------------------------------------------------------

create or replace function tests.test_abrechnung()
returns setof text language plpgsql as $f$
declare a record; b record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2);
        v_e1 uuid; v_e2 uuid; v_storno uuid; v_eb uuid; v_f public.forderungen; v_m public.abrechnungsmonate;
        v_p public.protokoll; v_zahl integer;
begin
  select * into a from tests.person('Anna') limit 1;
  select * into b from tests.person('Bert') limit 1;
  v_e1 := tests.entnahme(a.person_id, v_id, tests.mitte(v_monat), 2);
  v_e2 := tests.entnahme(a.person_id, v_id, v_monat + time '00:30' at time zone 'Europe/Berlin', 1);
  v_storno := tests.entnahme(a.person_id, v_id, tests.mitte(v_monat), 5);
  update public.entnahmen set storniert_am = now() where id = v_storno;
  -- alt/11: auch unter dem Mindestbetrag entsteht die Forderung.
  v_eb := tests.entnahme(b.person_id, v_id, tests.mitte(v_monat), 1);

  v_zahl := tests.abrechnen();
  return next is(v_zahl, 1, 'Ein Monat abgerechnet');

  return next is((select count(*)::integer from tests.getraenkeforderungen(a.person_id)), 1, 'Eine Forderung je Person');
  select * into v_f from tests.getraenkeforderungen(a.person_id);
  return next is(array[v_f.betrag_cent::text, v_f.bezeichnung, v_f.zeitraum, v_f.faellig_ab::text, v_f.mitgliedschaft_id::text],
    array['600', 'Getränke ' || private.monat_text(v_monat), to_char(v_monat, 'YYYY-MM'), private.heute()::text,
          tests.mitgliedschaft(a.person_id)::text],
    'Betrag ohne Storniertes, Bezeichnung mit Monat, Zeitraum JJJJ-MM, fällig ab dem Stichtag, Mitgliedschaft am Monatsende');
  return next is((select bezeichnung from tests.getraenkeforderungen(a.person_id)) ~ '^Getränke (Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember) \d{4}$',
    true, 'Bezeichnung wie „Getränke November 2026“');
  return next is((select array_agg(forderung_id order by id) from public.entnahmen where id in (v_e1, v_e2)), array[v_f.id, v_f.id],
    'forderung_id an den abgerechneten Entnahmen, auch an der vom Monatsersten kurz nach Mitternacht');
  return next is((select forderung_id from public.entnahmen where id = v_storno), null, 'nicht an der stornierten');
  return next is((select betrag_cent from tests.getraenkeforderungen(b.person_id)), 200, 'Auch 2 Euro werden zur Forderung');

  select * into v_m from public.abrechnungsmonate where monat = v_monat;
  return next is(array[v_m.entnahmen, v_m.forderungen, v_m.summe_cent], array[3, 2, 800],
    'Der Abrechnungsmonat zählt Entnahmen, Forderungen und Summe');

  select * into v_p from public.protokoll where ereignis = 'getraenke_abgerechnet' and kennung ->> 'monat' = to_char(v_monat, 'YYYY-MM');
  return next is(array[v_p.tabelle, v_p.kennung ->> 'anzahl', v_p.kennung ->> 'betrag_cent'], array['forderungen', '2', '800'],
    'Ein Sammeleintrag im Protokoll mit Monat, Zahl der Forderungen und Summe');
  return next is((select count(*)::integer from public.protokoll where tabelle = 'forderungen' and zeile_id = v_f.id), 0,
    'keine Einzeleinträge je Forderung');

  return next throws_ok(format('select public.entnahme_stornieren(%L)', v_e1), '42501', null,
    'Ohne Anmeldung storniert niemand');
  return next throws_ok(format('update public.entnahmen set storniert_am = now(), forderung_id = null where id = %L', v_e1),
    '23514', format('Der Monat %s ist abgerechnet. Entnahmen lassen sich nicht mehr ändern.', private.monat_text(v_monat)),
    'Danach ist der Monat gesperrt (alt/11: kein Storno im geschlossenen Monat)');
end; $f$;

create or replace function tests.test_abrechnung_einmal_je_monat()
returns setof text language plpgsql as $f$
declare a record; adm record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2); v_f public.forderungen;
        v_zweit date := tests.monat_vor(3); v_g public.forderungen;
begin
  select * into a from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_monat), 3);
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_zweit), 2);
  perform tests.abrechnen();
  return next is(tests.abrechnen(), 0, 'Ein zweiter Lauf rechnet nichts ab');
  return next is((select count(*)::integer from tests.getraenkeforderungen(a.person_id)), 2, 'und erzeugt keine Forderung');

  select * into v_f from tests.getraenkeforderungen(a.person_id) where zeitraum = to_char(v_monat, 'YYYY-MM');
  select * into v_g from tests.getraenkeforderungen(a.person_id) where zeitraum = to_char(v_zweit, 'YYYY-MM');
  perform tests.act_as(adm.auth_id);
  perform public.forderung_erlassen(v_f.id, 'Ehrenamt');
  perform public.forderung_stornieren(v_g.id, 'Falsch erfasst');
  perform set_config('role', 'postgres', true);
  return next is(array[private.forderung_stand(v_f.id), private.forderung_stand(v_g.id)], array['erlassen', 'storniert'],
    'Die eine Forderung ist erlassen, die andere storniert');

  return next is(tests.abrechnen(), 0, 'Danach rechnet der Lauf nichts ab (bisher entstand die erlassene neu)');
  perform tests.abrechnen((date_trunc('month', private.heute()) + interval '1 month')::date);
  return next is((select count(*)::integer from tests.getraenkeforderungen(a.person_id)), 2,
    'auch nicht, wenn im nächsten Monat der laufende abgerechnet wird: es bleibt bei zwei Forderungen');
  return next is((select count(*)::integer from public.entnahmen where person_id = a.person_id and forderung_id is null), 0,
    'Die Entnahmen hängen weiter an ihren Forderungen');
end; $f$;

create or replace function tests.test_abrechnung_holt_nach()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_drei date := tests.monat_vor(3); v_zwei date := tests.monat_vor(2);
        v_jetzt uuid; v_lauf date := date_trunc('month', private.heute())::date;
begin
  select * into a from tests.person() limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_drei));
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_zwei), 2);
  v_jetzt := tests.entnahme(a.person_id, v_id, now());

  -- Ein Stichtag mitten im vorletzten Monat rechnet nur den davor ab.
  return next is(tests.abrechnen(v_zwei + 20), 1, 'Ein Lauf rechnet nur Monate vor dem Monat des Stichtags ab');
  return next is((select array_agg(zeitraum) from tests.getraenkeforderungen(a.person_id)), array[to_char(v_drei, 'YYYY-MM')],
    'hier den drittletzten');

  return next is(tests.abrechnen(), 1, 'Der ausgelassene Monat wird beim nächsten Lauf nachgeholt');
  return next is((select array_agg(zeitraum) from tests.getraenkeforderungen(a.person_id)),
    array[to_char(v_drei, 'YYYY-MM'), to_char(v_zwei, 'YYYY-MM')], 'je Monat eine eigene Forderung');
  return next is((select forderung_id from public.entnahmen where id = v_jetzt), null, 'Der laufende Monat bleibt offen');
  return next ok(not exists (select 1 from public.abrechnungsmonate where monat = v_lauf), 'und ohne Zeile');
  return next is((select count(*)::integer from public.protokoll where ereignis = 'getraenke_abgerechnet'
                    and kennung ->> 'monat' in (to_char(v_drei, 'YYYY-MM'), to_char(v_zwei, 'YYYY-MM'))), 2,
    'Je Monat ein Sammeleintrag');
end; $f$;

/** Beide Monate in einem Lauf, der ältere zuerst; je Monat ein eigener Sammeleintrag. */
create or replace function tests.test_abrechnung_zwei_monate_in_einem_lauf()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid := tests.getraenk(); v_drei date := tests.monat_vor(3); v_zwei date := tests.monat_vor(2);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_drei));
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_zwei), 2);
  -- Von Hand gestartet: Der Trigger auf forderungen beginnt den Sammeleintrag selbst.
  perform tests.als(v.auth_id);
  return next is(private.getraenke_abrechnen(private.heute()), 2, 'Zwei Monate in einem Lauf');
  perform tests.als(null);
  return next is((select array_agg((kennung ->> 'monat') || ' ' || (kennung ->> 'anzahl') || ' ' || (kennung ->> 'betrag_cent') order by id)
                    from public.protokoll where ereignis = 'getraenke_abgerechnet'
                     and kennung ->> 'monat' in (to_char(v_drei, 'YYYY-MM'), to_char(v_zwei, 'YYYY-MM'))),
    array[to_char(v_drei, 'YYYY-MM') || ' 1 200', to_char(v_zwei, 'YYYY-MM') || ' 1 400'],
    'Je Monat ein Sammeleintrag mit eigener Zahl und Summe, der ältere zuerst');
  return next ok((select bool_and(gehandelt_von = v.person_id) from public.protokoll where ereignis = 'getraenke_abgerechnet'
                    and kennung ->> 'monat' in (to_char(v_drei, 'YYYY-MM'), to_char(v_zwei, 'YYYY-MM'))),
    'mit dem, der den Lauf gestartet hat');
end; $f$;

create or replace function tests.test_abrechnung_nur_stornierte()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2); v_e uuid;
begin
  select * into a from tests.person() limit 1;
  v_e := tests.entnahme(a.person_id, v_id, tests.mitte(v_monat));
  update public.entnahmen set storniert_am = now() where id = v_e;
  return next is(tests.abrechnen(), 0, 'Ein Monat mit nur stornierten Entnahmen wird nicht abgerechnet');
  return next ok(not exists (select 1 from public.abrechnungsmonate where monat = v_monat), 'Er bleibt offen, ohne Zeile');
  return next is((select count(*)::integer from tests.getraenkeforderungen(a.person_id)), 0, 'Keine Forderung');
end; $f$;

/** Abgerechnet wird jede Person, auch ausgetretene und gesperrte. Die Mitgliedschaft ist die vom letzten Tag des Monats. */
create or replace function tests.test_abrechnung_ausgetretene()
returns setof text language plpgsql as $f$
declare aus record; spaet record; ges record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2);
begin
  select * into aus from tests.person('Frueh') limit 1;
  select * into spaet from tests.person('Spaet') limit 1;
  select * into ges from tests.person('Gesperrt') limit 1;
  perform tests.entnahme(aus.person_id, v_id, tests.mitte(v_monat));
  perform tests.entnahme(spaet.person_id, v_id, tests.mitte(v_monat));
  perform tests.entnahme(ges.person_id, v_id, tests.mitte(v_monat));
  -- Austritt mitten im Monat, nach der Entnahme; der andere erst nach dem Monat.
  update public.mitgliedschaften set ende = v_monat + 20 where person_id = aus.person_id;
  update public.mitgliedschaften set ende = tests.monat_vor(1) + 3 where person_id = spaet.person_id;
  update public.personen set gesperrt_am = now() where id = ges.person_id;

  perform tests.abrechnen();
  return next is((select array[count(*)::text, coalesce(max(mitgliedschaft_id::text), '(leer)')] from tests.getraenkeforderungen(aus.person_id)),
    array['1', '(leer)'], 'Wer im Monat ausgetreten ist, wird abgerechnet, ohne Mitgliedschaft am Monatsende');
  return next is((select mitgliedschaft_id from tests.getraenkeforderungen(spaet.person_id)), tests.mitgliedschaft(spaet.person_id),
    'wer danach ausgetreten ist, mit seiner Mitgliedschaft');
  return next is((select count(*)::integer from tests.getraenkeforderungen(ges.person_id)), 1, 'Gesperrte werden abgerechnet');
end; $f$;

create or replace function tests.test_abrechnung_ein_monat_scheitert()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid := tests.getraenk(); v_drei date := tests.monat_vor(3); v_zwei date := tests.monat_vor(2);
begin
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_drei));
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_zwei));
  -- Nur in dieser Transaktion: Die Forderung des drittletzten Monats scheitert.
  execute format($q$create function tests.forderung_scheitert() returns trigger language plpgsql as $b$
                    begin
                      if new.zeitraum = %L then raise exception 'Forderung kaputt'; end if;
                      return new;
                    end; $b$$q$, to_char(v_drei, 'YYYY-MM'));
  create trigger forderung_scheitert before insert on public.forderungen
    for each row execute function tests.forderung_scheitert();

  return next is(tests.abrechnen(), 1, 'Der andere Monat wird abgerechnet');
  return next ok(not exists (select 1 from public.abrechnungsmonate where monat = v_drei), 'der gescheiterte bleibt offen');
  return next is((select count(*)::integer from public.entnahmen where monat = v_drei and forderung_id is not null), 0,
    'ohne halbe Abrechnung');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id and art = 'lauf_gescheitert'
                           and text like '%' || private.monat_text(v_drei) || '%Forderung kaputt%'),
    'Die Verwaltung bekommt lauf_gescheitert mit Monat und Meldung');

  drop trigger forderung_scheitert on public.forderungen;
  return next is(tests.abrechnen(), 1, 'Der nächste Lauf holt ihn nach');
end; $f$;

/** Die Abrechnung hält die ausschließliche Sperre des Monats. */
create or replace function tests.test_abrechnung_sperrt_monat()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2); v_schluessel integer;
begin
  select * into a from tests.person() limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_monat));
  v_schluessel := (extract(year from v_monat) * 100 + extract(month from v_monat))::integer;
  perform tests.abrechnen();
  return next ok(exists (select 1 from pg_locks l where l.locktype = 'advisory' and l.pid = pg_backend_pid()
                           and l.classid = hashtext('getraenkemonat')::oid and l.objid = v_schluessel::oid
                           and l.mode = 'ExclusiveLock' and l.granted),
    'Die Abrechnung hält die ausschließliche Sperre des Monats bis zum Ende der Transaktion');
end; $f$;

-- ---------------------------------------------------------------------------
-- Monatslauf
-- ---------------------------------------------------------------------------

create or replace function tests.test_monatslauf_rechnet_getraenke_ab()
returns setof text language plpgsql as $f$
declare a record; v record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2); v_f uuid; v_e uuid;
begin
  perform tests.glaeubiger();
  select * into a from tests.person() limit 1;
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  perform tests.mandat(a.person_id, 4711, private.heute() - 30);
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_monat), 4);

  perform private.monatslauf(private.heute());
  select id into v_f from tests.getraenkeforderungen(a.person_id);
  select id into v_e from public.einzuege where automatisch and stand <> 'abgebrochen';
  return next isnt(v_f, null, 'Der Monatslauf rechnet die Getränke ab');
  return next ok(exists (select 1 from public.lastschrift_posten p join public.lastschriften l on l.id = p.lastschrift_id
                          where p.forderung_id = v_f and l.einzug_id = v_e and l.zahler_id = a.person_id and p.gilt),
    'und die Forderung steht im selben Lauf in der Lastschrift des automatischen Einzugs');

  -- monatslauf_jetzt holt einen später gebuchten älteren Monat nach.
  perform tests.entnahme(a.person_id, v_id, tests.mitte(tests.monat_vor(3)), 1);
  perform tests.act_as(v.auth_id);
  perform public.monatslauf_jetzt();
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(zeitraum order by zeitraum) from tests.getraenkeforderungen(a.person_id)),
    array[to_char(tests.monat_vor(3), 'YYYY-MM'), to_char(v_monat, 'YYYY-MM')],
    'monatslauf_jetzt holt den älteren Monat nach und rechnet den ersten nicht noch einmal ab');
end; $f$;

-- ---------------------------------------------------------------------------
-- entnahmen_zur_forderung
-- ---------------------------------------------------------------------------

create or replace function tests.test_entnahmen_zur_forderung()
returns setof text language plpgsql as $f$
declare x record; z record; e record; k record; fremd record; adm record; v_theke uuid := tests.theke(); v_id uuid := tests.getraenk('T-Cola', 180);
        v_monat date := tests.monat_vor(2); v_f uuid; v_fk uuid; v_storno uuid; v_zeilen text[];
begin
  select * into x from tests.person('Xaver') limit 1;
  select * into z from tests.person('Zahler', null, true, false) limit 1;
  update public.mitgliedschaften set zahler_id = z.person_id where person_id = x.person_id;
  select * into e from tests.person('Elternteil', null, true, false) limit 1;
  select * into k from tests.kind(e.person_id) limit 1;
  select * into fremd from tests.person('Fremd') limit 1;
  select * into adm from tests.person('Admin', 'app_admin') limit 1;
  perform tests.entnahme(x.person_id, v_id, tests.mitte(v_monat), 2);
  perform tests.entnahme(x.person_id, v_id, tests.mitte(v_monat) + interval '1 day', 1);
  v_storno := tests.entnahme(x.person_id, v_id, tests.mitte(v_monat), 4);
  update public.entnahmen set storniert_am = now() where id = v_storno;
  perform tests.entnahme(k.person_id, v_id, tests.mitte(v_monat), 1);
  perform tests.abrechnen();
  select id into v_f from tests.getraenkeforderungen(x.person_id);
  select id into v_fk from tests.getraenkeforderungen(k.person_id);

  perform tests.act_as(x.auth_id);
  select array_agg(t.getraenk_name || ' ' || t.menge || ' ' || t.summe_cent || ' ' || (t.forderung_id = v_f)) into v_zeilen
  from public.entnahmen_zur_forderung(v_f) t;
  return next is(v_zeilen, array['T-Cola 1 200 true', 'T-Cola 2 400 true'],
    'Die Person sieht die Entnahmen hinter ihrer Forderung, neueste zuerst, ohne stornierte');
  return next throws_ok(format('select * from public.entnahmen_zur_forderung(%L)', v_fk), 'P0002', 'Diese Forderung gibt es nicht.',
    'nicht die einer anderen Person');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(z.auth_id);
  return next is((select count(*)::integer from public.entnahmen_zur_forderung(v_f)), 2, 'Der Zahler sieht sie');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_fuer(e.auth_id, k.person_id::text);
  return next is((select count(*)::integer from public.entnahmen_zur_forderung(v_fk)), 1, 'Der Elternteil die seines Kindes');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(adm.auth_id);
  return next is((select count(*)::integer from public.entnahmen_zur_forderung(v_f)), 2, 'Volle Rechte auch');
  return next throws_ok(format('select * from public.entnahmen_zur_forderung(%L)', gen_random_uuid()), 'P0002',
    'Diese Forderung gibt es nicht.', 'Eine unbekannte Forderung');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(fremd.auth_id);
  return next throws_ok(format('select * from public.entnahmen_zur_forderung(%L)', v_f), 'P0002',
    'Diese Forderung gibt es nicht.', 'Eine fremde Person nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next throws_ok(format('select * from public.entnahmen_zur_forderung(%L)', v_f), 'P0002',
    'Diese Forderung gibt es nicht.', 'Die Theke nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok(format('select * from public.entnahmen_zur_forderung(%L)', v_f), '42501', null, 'anon nicht');
  perform set_config('role', 'postgres', true);

  -- Nach dem Austritt sieht die Person weiter, wofür sie zahlt.
  update public.mitgliedschaften set ende = private.heute() - 1 where person_id = x.person_id;
  perform tests.act_as(x.auth_id);
  return next is((select count(*)::integer from public.entnahmen_zur_forderung(v_f)), 2, 'auch nach dem Austritt');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- getraenkemonate
-- ---------------------------------------------------------------------------

create or replace function tests.test_getraenkemonate()
returns setof text language plpgsql as $f$
declare a record; b record; adm record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2);
        v_lauf date := date_trunc('month', private.heute())::date; v_r record; v_storno uuid; v_fa uuid;
        v_vier date := tests.monat_vor(4);
begin
  select * into a from tests.person() limit 1;
  select * into b from tests.person() limit 1;
  select * into adm from tests.person('Admin', 'vorstand') limit 1;
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_monat), 2);
  perform tests.entnahme(b.person_id, v_id, tests.mitte(v_monat), 1);
  v_storno := tests.entnahme(b.person_id, v_id, tests.mitte(v_monat), 3);
  update public.entnahmen set storniert_am = now() where id = v_storno;
  perform tests.abrechnen();
  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_vier), 1);
  select id into v_fa from tests.getraenkeforderungen(a.person_id);
  perform tests.entnahme(b.person_id, v_id, now(), 2);

  perform tests.act_as(adm.auth_id);
  perform public.forderung_erlassen(v_fa, 'Helferfest');
  select * into v_r from public.getraenkemonate(24) m where m.monat = v_monat;
  return next isnt(v_r.abgerechnet_am, null, 'Ein abgerechneter Monat mit abgerechnet_am');
  return next is(array[v_r.entnahmen, v_r.personen, v_r.summe_cent, v_r.forderungen, v_r.offen, v_r.offen_cent],
    array[2, 2, 600, 2, 1, 200],
    'Entnahmen, Personen und Summe ohne Storniertes, Forderungen, offen nur die nicht erlassene');
  select * into v_r from public.getraenkemonate(24) m where m.monat = v_vier;
  return next is(array[v_r.entnahmen, v_r.forderungen, v_r.offen], array[1, 0, 0], 'Ein offener Monat mit Entnahmen steht darin');
  return next is(v_r.abgerechnet_am, null, 'ohne abgerechnet_am');
  return next ok(exists (select 1 from public.getraenkemonate() m where m.monat = v_lauf and m.abgerechnet_am is null and m.entnahmen >= 1),
    'Der laufende Monat steht offen darin');
  return next is((select array_agg(m.monat order by m.monat desc) = array_agg(m.monat) from public.getraenkemonate(24) m), true, 'neueste zuerst');
  return next is((select count(*)::integer from public.getraenkemonate(1)), 1, 'p_anzahl begrenzt');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- 4.3 Konto löschen
-- ---------------------------------------------------------------------------

create or replace function tests.test_konto_loeschen_mit_offenen_entnahmen()
returns setof text language plpgsql as $f$
declare a record; v_id uuid := tests.getraenk(); v_monat date := tests.monat_vor(2); v_storno uuid;
        v_meldung text := 'Deine Getränke aus diesem Monat sind noch nicht abgerechnet. Das Konto lässt sich löschen, sobald sie bezahlt sind.';
begin
  select * into a from tests.person() limit 1;
  update public.mitgliedschaften set ende = private.heute() - 40 where person_id = a.person_id;
  v_storno := tests.entnahme(a.person_id, v_id, tests.mitte(tests.monat_vor(3)));
  update public.entnahmen set storniert_am = now() where id = v_storno;
  return next ok(not (v_meldung = any (private.konto_loeschen_hindernisse(a.person_id))), 'Stornierte Entnahmen hindern nicht');

  perform tests.entnahme(a.person_id, v_id, tests.mitte(v_monat));
  perform tests.act_as(a.auth_id);
  return next ok(v_meldung = any (public.konto_loeschen_pruefen()), 'Nicht abgerechnete Entnahmen hindern das Löschen');
  return next throws_ok($$select public.konto_loeschen('x')$$, null, null, 'konto_loeschen weist ab');
  perform set_config('role', 'postgres', true);

  perform tests.abrechnen();
  return next ok(not (v_meldung = any (private.konto_loeschen_hindernisse(a.person_id))), 'Nach der Abrechnung nicht mehr');
  return next ok('Es sind noch Forderungen offen.' = any (private.konto_loeschen_hindernisse(a.person_id)),
    'dafür die offene Forderung');
end; $f$;

-- ---------------------------------------------------------------------------
-- Rechte
-- ---------------------------------------------------------------------------

create or replace function tests.test_getraenkemonat_rechte()
returns setof text language plpgsql as $f$
declare a record; v_theke uuid := tests.theke(); v_f text;
begin
  select * into a from tests.person() limit 1;
  perform tests.act_as(a.auth_id);
  return next throws_ok('select * from public.getraenkemonate()', '42501', 'Das dürfen nur Vorstand und App Admin.',
    'Ein Mitglied sieht die Getränkemonate nicht (bisher leer, jetzt ein Fehler)');
  perform set_config('role', 'postgres', true);
  perform tests.act_as(v_theke);
  return next throws_ok('select * from public.getraenkemonate()', '42501', 'Das dürfen nur Vorstand und App Admin.', 'die Theke auch nicht');
  perform set_config('role', 'postgres', true);
  perform tests.act_as_anon();
  return next throws_ok('select * from public.getraenkemonate()', '42501', null, 'anon auch nicht');
  perform set_config('role', 'postgres', true);

  foreach v_f in array array['private.getraenke_abrechnen(date)', 'private.getraenkemonat_abrechnen(date, date)',
                             'private.monatslauf_vorab(date)', 'private.konto_loeschen_hindernisse(uuid)'] loop
    return next ok(not has_function_privilege('authenticated', v_f, 'execute') and not has_function_privilege('anon', v_f, 'execute'),
      'Für Clients nicht ausführbar: ' || v_f);
  end loop;
  return next ok(prosrc like '%getraenke_abrechnen%', 'monatslauf_vorab ruft die Abrechnung')
    from pg_proc where oid = 'private.monatslauf_vorab(date)'::regprocedure;
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Getränkemonats sind eingespielt');
select * from extensions.finish();
