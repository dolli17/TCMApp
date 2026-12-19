-- ===========================================================================
-- Einzug und Lastschriften (Spezifikation Paket 4, Abschnitte 2.4 bis 2.6,
-- 3, 4.4 und 6)
--
-- Pflichtpunkte aus Abschnitt 10:
--    1  Stand, die Zeilen angekuendigt und im_einzug: test_stand_lastschrift
--    3  Von Hand bei angekuendigt (Entwurf und Datei) und im_einzug:
--       test_von_hand_lastschrift, test_storno_aus_paket_3_im_einzug
--    6  Ersetzen, die Lastschriften: test_mandat_ersetzen_lastschriften
--    8  Widerruf und Sperre, die drei Fälle aus 4.4:
--       test_widerruf_sperre_lastschriften
--   10  Bankarbeitstage: test_bankarbeitstage
--   11  Einzug anlegen: test_einzug_anlegen, test_einzug_vorschau_gruende,
--       test_vorabankuendigung, test_einzugstag_abgewiesen
--   12  Eine Forderung in höchstens einer lebenden Lastschrift:
--       test_eine_lebende_lastschrift
--   13  Übergänge: test_uebergaenge_erlaubt, test_uebergaenge_verboten
--   14  Datei: test_datei_daten, test_datei_vermerken_verwerfen,
--       test_datei_mandat_ungueltig
--   15  Abbrechen und Ablehnen: test_einzug_abbrechen, test_einzug_abgelehnt
--   20  Eine Lastschrift je Person: test_einzug_anlegen,
--       test_gleiche_iban_zwei_geschwister, test_mindestbetrag_je_person,
--       test_verwendungszweck_praefix
--   21  Kein Mitglied liest einzuege, lastschriften, lastschrift_posten:
--       test_einzug_tabellen_lesen
--   22  Rechte der RPCs dieser Datei: test_einzug_rpcs_nur_volle_rechte
--
-- Übernommen aus alt/12_vorabankuendigung.sql (Text der Ankündigung, eine
-- Nachricht je Person), alt/13_lastschrift.sql (Bankdatei nur mit vollen
-- Rechten, Summe prüfen, ohne Mandat keine Lastschrift),
-- alt/24_einzug.sql (Vorschau, Einzug vorbereiten, Mitglied entfernen,
-- Einzug löschen, Bankarbeitstage), alt/31 Teil B1 (Bankdatei mit Kennung
-- und Nachrichtenkennung) und alt/11_forderungen.sql (eingereichte
-- Forderung nicht erlassbar). Gestrichen: der Sequenztyp FRST/RCUR (entfällt,
-- Abschnitt 13) und die Auswahl nach Gruppen (entfällt).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Helfer
-- ---------------------------------------------------------------------------

/** Ein Einzug von Hand zum frühesten Tag, wie über einzug_vorbereiten. */
create or replace function tests.einzug(p_tag date default null, p_arten public.forderungsart[] default null)
returns uuid
language plpgsql as $f$
begin
  perform tests.glaeubiger();
  return private.einzug_anlegen(coalesce(p_tag, private.fruehester_einzugstag()), p_arten, false, null);
end; $f$;

/** Die lebende Lastschrift einer Person in einem Einzug. */
create or replace function tests.lastschrift(p_einzug uuid, p_person uuid)
returns uuid
language sql as $f$
  select id from public.lastschriften where einzug_id = p_einzug and person_id = p_person and stand <> 'verworfen';
$f$;

/** Datei erzeugt und eingereicht, an den RPCs vorbei. */
create or replace function tests.einreichen(p_einzug uuid)
returns void
language plpgsql as $f$
declare v_l uuid;
begin
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'test/' || p_einzug || '.xml' where id = p_einzug;
  update public.einzuege set stand = 'eingereicht', eingereicht_am = private.heute() where id = p_einzug;
  for v_l in select id from public.lastschriften where einzug_id = p_einzug and stand = 'geplant' loop
    perform private.lastschrift_schalten(v_l, 'eingereicht');
  end loop;
end; $f$;

/** Legt den Einzugstag in die Vergangenheit, damit Zahlungen ihr Datum haben dürfen. */
create or replace function tests.zurueckdatieren(p_einzug uuid, p_tage integer default 10)
returns void
language sql as $f$
  update public.einzuege set einzugstag = private.heute() - p_tage,
                             eingereicht_am = case when eingereicht_am is not null then private.heute() - p_tage - 2 end
   where id = p_einzug;
$f$;

/** Ein Mitglied mit Mandat und einer einziehbaren Forderung. */
create or replace function tests.mit_mandat(p_vorname text, p_nr bigint, p_betrag integer default 1000)
returns table (person_id uuid, auth_id uuid, forderung_id uuid, mandat_id uuid)
language plpgsql as $f$
declare p record;
begin
  select * into p from tests.person(p_vorname) limit 1;
  person_id := p.person_id;
  auth_id := p.auth_id;
  mandat_id := tests.mandat(p.person_id, p_nr, private.heute() - 30);
  forderung_id := tests.forderung(p.person_id, p_betrag);
  return next;
end; $f$;

-- ---------------------------------------------------------------------------
-- 6.1 Bankarbeitstage (Pflichtpunkt 10)
-- ---------------------------------------------------------------------------

create or replace function tests.test_bankarbeitstage()
returns setof text language plpgsql as $f$
begin
  return next is(private.ostersonntag(2027), '2027-03-28'::date, 'Ostersonntag 2027');
  return next is(private.ostersonntag(2028), '2028-04-16'::date, 'Ostersonntag 2028');
  return next ok(private.ist_bankarbeitstag('2027-03-24'), 'Ein Mittwoch ist Bankarbeitstag');
  return next ok(not private.ist_bankarbeitstag('2027-03-27'), 'Samstag nicht');
  return next ok(not private.ist_bankarbeitstag('2027-03-28'), 'Sonntag nicht');
  return next ok(not private.ist_bankarbeitstag('2027-03-26'), 'Karfreitag nicht');
  return next ok(not private.ist_bankarbeitstag('2027-03-29'), 'Ostermontag nicht');
  return next ok(not private.ist_bankarbeitstag('2028-05-01'), '1. Mai nicht (Montag)');
  return next ok(not private.ist_bankarbeitstag('2028-12-25'), '25. Dezember nicht (Montag)');
  return next ok(not private.ist_bankarbeitstag('2028-12-26'), '26. Dezember nicht (Dienstag)');
  return next ok(not private.ist_bankarbeitstag('2027-01-01'), '1. Januar nicht (Freitag)');
  return next ok(private.ist_bankarbeitstag('2027-12-24'), 'Heiligabend ist kein TARGET-Feiertag');
  return next is(private.naechster_bankarbeitstag('2027-03-26'), '2027-03-30'::date, 'Nach Karfreitag kommt der Dienstag nach Ostern');
  return next is(private.naechster_bankarbeitstag('2027-03-24'), '2027-03-24'::date, 'Ein Bankarbeitstag bleibt');
  -- Fünf Bankarbeitstage über Ostern: Do 25.3. → 26. (Karfr.), 29. (Ostermo.)
  -- fallen weg → 30., 31., 1.4., 2.4., 5.4.
  return next is(private.bankarbeitstage_nach('2027-03-25', 5), '2027-04-05'::date, 'Fünf Bankarbeitstage über Ostern');
  return next is(private.bankarbeitstage_nach('2027-03-24', 0), '2027-03-24'::date, 'Null Tage: der Tag selbst');

  update public.einstellungen set wert = '15' where schluessel = 'einzug.tag';
  return next is(private.einzugstag_im_monat('2027-05-03'), '2027-05-17'::date, 'Der 15.5.2027 ist ein Samstag: Montag, der 17.');
  return next is(private.einzugstag_im_monat('2027-06-20'), '2027-06-15'::date, 'Im Juni der Dienstag, 15.');
end; $f$;

-- ---------------------------------------------------------------------------
-- 6.2 Anlegen (Pflichtpunkt 11)
-- ---------------------------------------------------------------------------

create or replace function tests.test_einzug_anlegen()
returns setof text language plpgsql as $f$
declare a record; b record; o record; g record; w record; v_e uuid; v_l uuid; v_fb uuid; v_fv uuid; ein public.einzuege;
begin
  select * into a from tests.mit_mandat('Anna', 1, 1000);
  -- Bernd hat Forderungen verschiedener Arten.
  select * into b from tests.person('Bernd') limit 1;
  perform tests.mandat(b.person_id, 2, private.heute() - 30);
  v_fb := private.forderung_anlegen(b.person_id, tests.mitgliedschaft(b.person_id), 'beitrag', 4000, 'Beitrag 2027', '2027', private.heute());
  v_fv := private.forderung_anlegen(b.person_id, null, 'veranstaltung', 1500, 'Sommerfest', null, private.heute());
  -- Ohne Mandat, gesperrt, unter dem Mindestbetrag, noch nicht fällig.
  select * into o from tests.person('Ohne') limit 1;
  perform tests.forderung(o.person_id, 2000);
  select * into g from tests.mit_mandat('Gesperrt', 3, 2000);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), sperrgrund = 'x' where id = g.mandat_id;
  select * into w from tests.mit_mandat('Wenig', 4, 499);
  perform tests.forderung(a.person_id, 700, private.heute() + 1);

  v_e := tests.einzug();
  select * into ein from public.einzuege where id = v_e;

  return next is(array[ein.stand::text, ein.einzugstag::text, ein.bezeichnung, ein.automatisch::text],
    array['entwurf', private.fruehester_einzugstag()::text, 'Einzug ' || private.tag_text(ein.einzugstag), 'false'],
    'Ein Einzug im Entwurf mit Vorgabe-Bezeichnung');
  return next is((select array_agg(person_id order by person_id) from public.lastschriften where einzug_id = v_e),
    (select array_agg(x order by x) from unnest(array[a.person_id, b.person_id]) x),
    'Lastschriften nur für Anna und Bernd');

  v_l := tests.lastschrift(v_e, b.person_id);
  return next is((select betrag_cent from public.lastschriften where id = v_l), 5500,
    'Eine Lastschrift je Person über alle ihre Arten');
  return next is((select array_agg(forderung_id order by betrag_cent) from public.lastschrift_posten where lastschrift_id = v_l),
    array[v_fv, v_fb], 'mit einem Posten je Forderung');
  return next is((select array[stand::text, mandatsreferenz, angekuendigt_cent::text] from public.lastschriften l where id = v_l),
    array['geplant', (select referenz from public.mandate where person_id = b.person_id), '5500'],
    'Stand geplant, Mandat und angekündigter Betrag festgehalten');
  return next ok((select kennung ~ ('^TCM-' || upper(left(replace(v_e::text, '-', ''), 12)) || '-[0-9A-F]{12}$')
                   from public.lastschriften where id = v_l), 'Kennung TCM-<Einzug>-<Lastschrift>');
  return next is((select array[summe_cent, anzahl] from public.einzuege where id = v_e), array[6500, 2],
    'Summe und Zahl am Einzug');
  return next is(private.forderung_stand(v_fb), 'angekuendigt', 'Die Forderungen sind angekündigt');
  return next is((select count(*)::integer from public.lastschrift_posten x join public.lastschriften l on l.id = x.lastschrift_id
                   where l.einzug_id = v_e and x.forderung_id in (select id from public.forderungen where faellig_ab > private.heute())), 0,
    'Eine noch nicht fällige Forderung geht nicht mit');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'lastschriften' and ereignis = 'einzug_angelegt'
                           and kennung ->> 'einzug_id' = v_e::text and (kennung ->> 'anzahl')::integer = 2
                           and (kennung ->> 'betrag_cent')::integer = 6500),
    'Ein Sammeleintrag im Protokoll mit Zahl und Summe');

  return next throws_ok($$ select tests.einzug() $$, 'P0002', 'Es gibt nichts einzuziehen. Die Gründe stehen in der Vorschau.',
    'Ein zweiter Einzug findet nichts: kein Einzug');
end; $f$;

create or replace function tests.test_einzug_vorschau_gruende()
returns setof text language plpgsql as $f$
declare vs record; a record; o record; g record; w record; s record; v_tag date; v jsonb;
begin
  perform tests.glaeubiger();
  select * into vs from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into o from tests.person('Ohne') limit 1;
  perform tests.forderung(o.person_id);
  select * into g from tests.mit_mandat('Gesperrt', 3);
  update public.mandate set stand = 'gesperrt', gesperrt_am = now(), sperrgrund = 'x' where id = g.mandat_id;
  select * into w from tests.mit_mandat('Wenig', 4, 300);
  select * into s from tests.person('Spaet') limit 1;
  perform tests.forderung(s.person_id);
  -- Ein Mandat lässt sich nicht für die Zukunft erteilen; die Vorschau
  -- nimmt deshalb gestern als Abbuchungstag.
  v_tag := private.heute() - 1;
  perform tests.mandat(s.person_id, 5, private.heute());

  perform tests.act_as(vs.auth_id);
  select jsonb_object_agg(x.person_id::text, jsonb_build_object('grund', x.grund, 'summe', x.summe_cent, 'name', x.name))
    into v from public.einzug_vorschau(v_tag) x;
  perform set_config('role', 'postgres', true);

  return next is(v -> a.person_id::text ->> 'grund', null, 'Anna wird eingezogen');
  return next is(v -> a.person_id::text ->> 'name', private.person_name(a.person_id), 'mit ihrem Namen');
  return next is(v -> o.person_id::text ->> 'grund', 'Kein gültiges Mandat hinterlegt.', 'Ohne Mandat');
  return next is(v -> g.person_id::text ->> 'grund', 'Das Mandat ist gesperrt.', 'Gesperrt');
  return next is(v -> w.person_id::text ->> 'grund', 'Unter dem Mindestbetrag. Der Betrag geht beim nächsten Einzug mit.', 'Unter dem Mindestbetrag');
  return next is(v -> s.person_id::text ->> 'grund', 'Das Mandat ist erst nach dem Abbuchungstag erteilt.', 'Mandat nach dem Abbuchungstag');
end; $f$;

create or replace function tests.test_vorabankuendigung()
returns setof text language plpgsql as $f$
declare k record; v_e uuid; v_tag date; v_ref text; n record; v_vorher integer;
begin
  -- Ein Kind mit Zugang und eigenem Mandat über das Konto eines Elternteils:
  -- Die Ankündigung geht an das Kind, die Person der Lastschrift.
  select * into k from tests.kind(true) limit 1;
  perform tests.mandat(k.person_id, 2, private.heute() - 30, 'Erika Kontoinhaberin');
  v_ref := (select referenz from public.mandate where person_id = k.person_id);
  perform private.forderung_anlegen(k.person_id, null, 'veranstaltung', 1500, 'Sommerfest', null, private.heute() - 1);
  perform private.forderung_anlegen(k.person_id, tests.mitgliedschaft(k.person_id), 'beitrag', 4050, 'Beitrag 2027', '2027', private.heute());

  v_vorher := (select count(*)::integer from public.benachrichtigungen where art = 'lastschrift_angekuendigt');
  v_e := tests.einzug();
  v_tag := (select einzugstag from public.einzuege where id = v_e);
  select * into n from public.benachrichtigungen where art = 'lastschrift_angekuendigt' and empfaenger_id = k.person_id;

  return next is(n.titel, 'Lastschrift am ' || to_char(v_tag, 'DD.MM.YYYY'), 'Titel mit dem Tag');
  return next is(n.text,
    format('Am %s ziehen wir 55,50 Euro von deinem Konto ein: Sommerfest; Beitrag 2027. Mandat %s, Gläubiger-ID DE13ZZZ00000012345. Bitte sorge für Deckung.',
           to_char(v_tag, 'DD.MM.YYYY'), v_ref),
    'Text mit Betrag, Tag, Posten, Referenz und Gläubiger-ID');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where art = 'lastschrift_angekuendigt' and empfaenger_id = k.person_id), 1, 'Eine Nachricht an das Kind');
  return next is((select count(*)::integer from public.benachrichtigungen where art = 'lastschrift_angekuendigt') - v_vorher,
    (select count(*)::integer from public.lastschriften where einzug_id = v_e), 'Eine Nachricht je Lastschrift');
end; $f$;

create or replace function tests.test_einzugstag_abgewiesen()
returns setof text language plpgsql as $f$
declare v record; a record; v_tag date; v_sa date; v_frueh date; v_m1 text; v_m2 text;
begin
  perform tests.glaeubiger();
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  v_frueh := private.fruehester_einzugstag();
  v_sa := v_frueh + (6 - extract(isodow from v_frueh)::integer);
  v_tag := private.naechster_bankarbeitstag(private.heute() + 3);
  v_m1 := format('Der %s ist kein Bankarbeitstag. Der nächste ist der %s.', private.tag_text(v_sa),
                 private.tag_text(private.naechster_bankarbeitstag(v_sa)));
  v_m2 := format('Zwischen Ankündigung und Abbuchung müssen 14 Tage liegen. Frühester Abbuchungstag ist der %s.',
                 private.tag_text(v_frueh));

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_vorbereiten(%L) $$, v_sa), '22023', v_m1, 'Kein Bankarbeitstag');
  return next throws_ok(format($$ select public.einzug_vorbereiten(%L) $$, v_tag), '22023', v_m2, 'Zu früh');
  v_tag := public.naechster_einzugstag();
  perform set_config('role', 'postgres', true);
  return next ok(v_tag >= private.heute() + 14, 'naechster_einzugstag hält den Vorlauf ein');
  return next ok(private.ist_bankarbeitstag(v_tag), 'und ist ein Bankarbeitstag');
  perform tests.act_as(v.auth_id);
  return next lives_ok(format($$ select public.einzug_vorbereiten(%L, null, 'Sommer') $$, v_frueh), 'Der früheste Tag geht');
  perform set_config('role', 'postgres', true);

  update public.einstellungen set wert = '""' where schluessel = 'sepa.glaeubiger_id';
  perform tests.forderung(a.person_id);
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_vorbereiten(%L) $$, v_frueh + 7), '23514',
    'Die Gläubigerdaten des Vereins sind unvollständig.', 'Ohne Gläubiger-ID kein Einzug');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Pflichtpunkt 12
-- ---------------------------------------------------------------------------

create or replace function tests.test_eine_lebende_lastschrift()
returns setof text language plpgsql as $f$
declare a record; v_e1 uuid; v_e2 uuid; v_f2 uuid;
begin
  select * into a from tests.mit_mandat('Anna', 1);
  v_e1 := tests.einzug();
  v_f2 := tests.forderung(a.person_id, 800);
  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));

  return next is((select array_agg(x.forderung_id) from public.lastschrift_posten x
                   join public.lastschriften l on l.id = x.lastschrift_id where l.einzug_id = v_e2),
    array[v_f2], 'Der zweite Einzug nimmt nur die neue Forderung');
  return next throws_ok(format($$ insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent)
                                  values (%L, %L, 1000) $$, tests.lastschrift(v_e2, a.person_id), a.forderung_id),
    '23514', 'Diese Forderung lässt sich nicht mehr einziehen.',
    'Auch an den RPCs vorbei steckt eine Forderung nicht in zwei lebenden Lastschriften (Trigger)');
  -- Die zweite Schicht: der eindeutige Index, auch ohne den Trigger (nur in
  -- dieser zurückgerollten Transaktion abgeschaltet).
  alter table public.lastschrift_posten disable trigger lastschrift_posten_einziehbar;
  return next throws_ok(format($$ insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent)
                                  values (%L, %L, 1000) $$, tests.lastschrift(v_e2, a.person_id), a.forderung_id),
    '23505', null, 'und ohne den Trigger hält der eindeutige Index');
  alter table public.lastschrift_posten enable trigger lastschrift_posten_einziehbar;
  return next throws_ok(format($$ insert into public.lastschriften (einzug_id, person_id, betrag_cent, kennung, mandat_id,
                                    mandatsreferenz, mandat_erteilt_am, bankverbindung_id)
                                  select %L, person_id, 1, 'X', mandat_id, mandatsreferenz, mandat_erteilt_am, bankverbindung_id
                                  from public.lastschriften where einzug_id = %L $$, v_e1, v_e1),
    '23505', null, 'Je Einzug und Person eine lebende Lastschrift');

  -- Nach dem Verwerfen ist die Forderung frei und geht in den nächsten Einzug.
  perform private.lastschrift_schalten(tests.lastschrift(v_e1, a.person_id), 'verworfen');
  return next is(private.forderung_stand(a.forderung_id), 'offen', 'Verworfen: wieder offen');
  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 14));
  return next is((select array_agg(x.forderung_id) from public.lastschrift_posten x
                   join public.lastschriften l on l.id = x.lastschrift_id
                   where l.einzug_id = v_e2),
    array[a.forderung_id], 'und der nächste Einzug nimmt sie');
end; $f$;

-- ---------------------------------------------------------------------------
-- 6.3 Übergänge (Pflichtpunkt 13) und Stand (Pflichtpunkt 1)
-- ---------------------------------------------------------------------------

create or replace function tests.test_stand_lastschrift()
returns setof text language plpgsql as $f$
declare a record; v_e uuid;
begin
  select * into a from tests.mit_mandat('Anna', 1);
  v_e := tests.einzug();
  return next is(private.forderung_stand(a.forderung_id), 'angekuendigt', 'Geltender Posten, Lastschrift geplant: angekuendigt');
  return next ok(not private.forderung_einziehbar(a.forderung_id), 'nicht einziehbar');
  perform tests.einreichen(v_e);
  return next is(private.forderung_stand(a.forderung_id), 'im_einzug', 'Lastschrift eingereicht: im_einzug');
  perform tests.zurueckdatieren(v_e);
  perform private.lastschrift_schalten(tests.lastschrift(v_e, a.person_id), 'eingezogen');
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'eingezogen: bezahlt geht vor im_einzug');
end; $f$;

create or replace function tests.test_uebergaenge_erlaubt()
returns setof text language plpgsql as $f$
declare a record; b record; c record; v_e uuid; v_la uuid; v_lb uuid; v_lc uuid; z public.zahlungen;
begin
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  select * into c from tests.mit_mandat('Cora', 3);
  v_e := tests.einzug();
  v_la := tests.lastschrift(v_e, a.person_id);
  v_lb := tests.lastschrift(v_e, b.person_id);
  v_lc := tests.lastschrift(v_e, c.person_id);

  -- geplant → verworfen
  perform private.lastschrift_schalten(v_lc, 'verworfen');
  return next ok(not (select gilt from public.lastschrift_posten where lastschrift_id = v_lc), 'geplant → verworfen: Posten gilt nicht mehr');
  return next is((select array[summe_cent, anzahl] from public.einzuege where id = v_e), array[2000, 2], 'Summe und Zahl neu');

  -- geplant → eingereicht
  perform tests.einreichen(v_e);
  return next is((select zuletzt_genutzt_am from public.mandate where id = a.mandat_id), null,
    'geplant → eingereicht: das Mandat gilt noch nicht als genutzt (Entscheidung 7, PR #220)');

  -- eingereicht → eingezogen
  perform tests.zurueckdatieren(v_e, 8);
  perform private.lastschrift_schalten(v_la, 'eingezogen');
  return next is((select zuletzt_genutzt_am from public.mandate where id = a.mandat_id), private.heute() - 8,
    'eingereicht → eingezogen: Mandat zuletzt genutzt am Einzugstag');
  select * into z from public.zahlungen where forderung_id = a.forderung_id;
  return next is(array[z.betrag_cent::text, z.weg::text, z.quelle::text, z.datum::text, z.lastschrift_id::text],
    array['1000', 'lastschrift', 'lastschrift', (private.heute() - 8)::text, v_la::text],
    'eingereicht → eingezogen: Zahlung über den vollen Betrag, Datum der Einzugstag');
  return next is((select eingezogen_am from public.lastschriften where id = v_la), private.heute(), 'eingezogen_am gesetzt');
  return next is((select stand::text from public.einzuege where id = v_e), 'eingereicht', 'Der Einzug läuft noch');

  -- eingereicht → zurueckgegeben (ohne Gegenzahlung), dann ist der Einzug abgeschlossen
  insert into public.rueckgaben (lastschrift_id, datum, folge) values (v_lb, private.heute(), 'erneut');
  perform private.lastschrift_schalten(v_lb, 'zurueckgegeben');
  return next is((select count(*)::integer from public.zahlungen where forderung_id = b.forderung_id), 0,
    'eingereicht → zurueckgegeben: keine Zahlung');
  return next ok(not (select gilt from public.lastschrift_posten where lastschrift_id = v_lb), 'Posten gilt nicht mehr');
  return next is((select stand::text from public.einzuege where id = v_e), 'abgeschlossen',
    'Nichts mehr geplant oder eingereicht: der Einzug ist abgeschlossen');
  return next ok((select abgeschlossen_am is not null from public.einzuege where id = v_e), 'mit Zeitpunkt');

  -- eingezogen → zurueckgegeben: Gegenzahlung
  insert into public.rueckgaben (lastschrift_id, datum, folge) values (v_la, private.heute() - 1, 'erneut');
  perform private.lastschrift_schalten(v_la, 'zurueckgegeben');
  return next is((select array[betrag_cent::text, quelle::text, datum::text] from public.zahlungen
                   where forderung_id = a.forderung_id and betrag_cent < 0),
    array['-1000', 'rueckgabe', (private.heute() - 1)::text], 'eingezogen → zurueckgegeben: Gegenzahlung mit Quelle rueckgabe');
  return next is(private.forderung_stand(a.forderung_id), 'ruecklaeufer', 'Die Forderung ist ein Rückläufer');
end; $f$;

create or replace function tests.test_uebergaenge_verboten()
returns setof text language plpgsql as $f$
declare a record; b record; v_e uuid; v_la uuid; v_lb uuid;
begin
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e := tests.einzug();
  v_la := tests.lastschrift(v_e, a.person_id);
  v_lb := tests.lastschrift(v_e, b.person_id);

  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'eingezogen') $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'geplant → eingezogen');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'zurueckgegeben') $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'geplant → zurueckgegeben');
  perform private.lastschrift_schalten(v_lb, 'verworfen');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'geplant') $$, v_lb),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'verworfen → geplant');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'eingereicht') $$, v_lb),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'verworfen → eingereicht');
  perform tests.einreichen(v_e);
  perform tests.zurueckdatieren(v_e);
  perform private.lastschrift_schalten(v_la, 'eingezogen');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'verworfen') $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'eingezogen → verworfen');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'eingereicht') $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'eingezogen → eingereicht');
  return next throws_ok(format($$ select private.lastschrift_schalten(%L, 'eingezogen') $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'eingezogen → eingezogen');

  -- Auch an lastschrift_schalten vorbei hält der Trigger.
  return next throws_ok(format($$ update public.lastschriften set stand = 'geplant' where id = %L $$, v_la),
    '23514', 'Dieser Schritt ist für die Lastschrift nicht möglich.', 'Direkt: eingezogen → geplant');
  return next throws_ok(format($$ update public.lastschriften set betrag_cent = betrag_cent + 1 where id = %L $$, v_la),
    '23514', null, 'Der Betrag steigt nie');
  return next throws_ok(format($$ delete from public.lastschriften where id = %L $$, v_la),
    '23514', 'Eine Lastschrift wird nie gelöscht.', 'Löschen geht nicht');
  return next throws_ok(format($$ delete from public.einzuege where id = %L $$, v_e),
    '23514', 'Ein Einzug wird nie gelöscht.', 'Ein Einzug auch nicht');
  return next throws_ok(format($$ update public.lastschrift_posten set gilt = true where lastschrift_id = %L $$, v_lb),
    '23514', 'Ein Posten einer Lastschrift verliert nur seine Geltung.', 'Ein Posten gilt nicht wieder');
  return next throws_ok(format($$ delete from public.lastschrift_posten where lastschrift_id = %L $$, v_la),
    '23514', 'Ein Posten einer Lastschrift wird nie gelöscht.', 'Ein Posten wird nicht gelöscht');
end; $f$;

-- ---------------------------------------------------------------------------
-- Von Hand an Forderungen in Lastschriften (Pflichtpunkt 3)
-- ---------------------------------------------------------------------------

create or replace function tests.test_von_hand_lastschrift()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_l uuid; v_f2 uuid; v_f3 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  v_f2 := tests.forderung(a.person_id, 2000);
  v_f3 := tests.forderung(a.person_id, 3000);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);

  -- angekündigt, Einzug im Entwurf: erlaubt, die Forderung verlässt die Lastschrift.
  perform tests.act_as(v.auth_id);
  perform public.zahlung_erfassen(a.forderung_id, 'ueberweisung');
  perform public.forderung_erlassen(v_f2, 'Härte');
  perform set_config('role', 'postgres', true);
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'Entwurf: Zahlung erlaubt');
  return next is(private.forderung_stand(v_f2), 'erlassen', 'Entwurf: Erlass erlaubt');
  return next is((select array[betrag_cent::text, stand::text] from public.lastschriften where id = v_l),
    array['3000', 'geplant'], 'Der Betrag der Lastschrift sinkt');
  return next is((select summe_cent from public.einzuege where id = v_e), 3000, 'und die Summe des Einzugs');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id
                   and art like 'lastschrift%'), 1, 'Keine neue Nachricht an die Person');

  -- angekündigt nach der Datei: abgewiesen.
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e;
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar') $$, v_f3),
    '23514', 'Für diese Forderung ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.', 'Datei erzeugt: Zahlung');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, 'x') $$, v_f3),
    '23514', 'Für diese Forderung ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.', 'Datei erzeugt: Erlass');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, 'x') $$, v_f3),
    '23514', 'Für diese Forderung ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.', 'Datei erzeugt: Storno');
  perform set_config('role', 'postgres', true);

  -- im_einzug: abgewiesen.
  update public.einzuege set stand = 'eingereicht', eingereicht_am = private.heute() where id = v_e;
  perform private.lastschrift_schalten(v_l, 'eingereicht');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.zahlung_erfassen(%L, 'bar') $$, v_f3), '23514',
    'Diese Forderung steckt in einer eingereichten Lastschrift. Das geht erst, wenn die Lastschrift eingezogen oder zurückgegeben ist.',
    'im_einzug: Zahlung');
  return next throws_ok(format($$ select public.forderung_erlassen(%L, 'x') $$, v_f3), '23514',
    'Diese Forderung steckt in einer eingereichten Lastschrift. Das geht erst, wenn die Lastschrift eingezogen oder zurückgegeben ist.',
    'im_einzug: Erlass (alt: eingereichte Forderung nicht erlassbar)');
  return next throws_ok(format($$ select public.forderung_stornieren(%L, 'x') $$, v_f3), '23514',
    'Diese Forderung steckt in einer eingereichten Lastschrift. Das geht erst, wenn die Lastschrift eingezogen oder zurückgegeben ist.',
    'im_einzug: Storno');
  return next throws_ok(format($$ select public.zahlungen_erfassen(array[%L]::uuid[], 'bar') $$, v_f3), '23514', null,
    'im_einzug: auch im Stapel');
  perform set_config('role', 'postgres', true);
end; $f$;

/** Die Aufrufer aus Paket 3 stornieren intern: Die Forderung bleibt stehen, die Verwaltung erfährt es. */
create or replace function tests.test_storno_aus_paket_3_im_einzug()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e := tests.einzug();

  -- Im Entwurf: storniert, die Forderung verlässt die Lastschrift.
  perform private.forderung_stornieren(b.forderung_id, 'Austritt');
  return next is(private.forderung_stand(b.forderung_id), 'storniert', 'Im Entwurf wird storniert');
  return next is((select stand::text from public.lastschriften where person_id = b.person_id and einzug_id = v_e), 'verworfen',
    'die leere Lastschrift ist verworfen');

  perform tests.einreichen(v_e);
  perform private.forderung_stornieren(a.forderung_id, 'Austritt');
  return next is(private.forderung_stand(a.forderung_id), 'im_einzug', 'Eingereicht: die Forderung bleibt stehen');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = v.person_id
                           and art = 'storno_offen' and betrifft_id = a.person_id and text like '%Testforderung%'),
    'die Verwaltung bekommt eine Nachricht mit Person und Forderung');
end; $f$;

-- ---------------------------------------------------------------------------
-- Mandate und laufende Lastschriften (Pflichtpunkte 6 und 8)
-- ---------------------------------------------------------------------------

create or replace function tests.test_mandat_ersetzen_lastschriften()
returns setof text language plpgsql as $f$
declare a record; b record; v_e1 uuid; v_e2 uuid; v_neu uuid; v_ia text := tests.iban(11); v_ib text := tests.iban(12);
begin
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e1 := tests.einzug();
  perform tests.einreichen(v_e1);
  perform tests.forderung(a.person_id, 900);
  perform tests.forderung(b.person_id, 800);
  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));

  perform tests.act_as(a.auth_id);
  v_neu := public.mandat_erteilen(v_ia, 'Anna Tester', true);
  perform set_config('role', 'postgres', true);

  return next is((select stand::text from public.mandate where id = a.mandat_id), 'widerrufen', 'Das alte Mandat ist widerrufen');
  return next is((select array[mandat_id::text, mandatsreferenz, bankverbindung_id::text] from public.lastschriften
                   where id = tests.lastschrift(v_e2, a.person_id)),
    (select array[id::text, referenz, bankverbindung_id::text] from public.mandate where id = v_neu),
    'Die geplante Lastschrift im Entwurf wechselt auf das neue Mandat');
  return next is((select mandat_id from public.lastschriften where id = tests.lastschrift(v_e1, a.person_id)), a.mandat_id,
    'die eingereichte behält das alte');

  -- Nach der Datei: Die Verwaltung erfährt es.
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e2;
  perform tests.act_as(b.auth_id);
  perform public.mandat_erteilen(v_ib, 'Bert Tester', true);
  perform set_config('role', 'postgres', true);
  return next is((select mandat_id from public.lastschriften where id = tests.lastschrift(v_e2, b.person_id)), b.mandat_id,
    'Nach der Datei bleibt die Lastschrift beim alten Mandat');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'bankdatei_pruefen' and betrifft_id = b.person_id),
    'und die Verwaltung erfährt es');
end; $f$;

-- TCM-123: Ein ersetztes Mandat hält die erzeugte Bankdatei nicht auf.
create or replace function tests.test_datei_nach_mandatswechsel()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_neu uuid; v_ia text := tests.iban(21); v_ib text := tests.iban(22);
        v_alt_ende text := right(tests.iban(1), 4);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e := tests.einzug();

  perform tests.act_as(a.auth_id);
  return next is(public.mein_mandat() -> 'laufende_lastschriften', '[]'::jsonb, 'Im Entwurf läuft noch nichts über das alte Mandat');
  perform set_config('role', 'postgres', true);
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e;

  perform tests.act_as(a.auth_id);
  return next is(jsonb_array_length(public.mein_mandat() -> 'laufende_lastschriften'), 1, 'Nach der Datei steht die eigene Lastschrift da, die von Bert nicht');
  v_neu := public.mandat_erteilen(v_ia, 'Anna Tester', true);
  return next is((select array[x ->> 'mandat_id', x ->> 'iban_ende'] from jsonb_array_elements(public.mein_mandat() -> 'laufende_lastschriften') x),
    array[a.mandat_id::text, v_alt_ende], 'Nach dem Wechsel läuft sie noch über das alte Mandat und die alte IBAN');
  return next is(public.mein_mandat() -> 'mandat' ->> 'id', v_neu::text, 'das neue Mandat gilt schon');
  perform set_config('role', 'postgres', true);

  -- Sperre aus einer Rückgabe (nicht streng), dann von der Verwaltung ersetzt: weiter abgewiesen.
  perform private.mandat_sperren(b.mandat_id, 'Rücklastschrift', false);
  perform tests.act_as(v.auth_id);
  perform public.mandat_erfassen(b.person_id, v_ib, 'Bert', private.heute());
  return next throws_ok(format($$ select public.einzug_eingereicht(%L) $$, v_e), '23514', null,
    'Ein gesperrtes Mandat hält die Datei auf, auch wenn es danach ersetzt wurde');
  perform set_config('role', 'postgres', true);
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'bankdatei_pruefen' and betrifft_id = b.person_id
                           and text like '%Bitte die Datei verwerfen%'), 'und die Verwaltung soll sie verwerfen');
  return next ok(exists (select 1 from public.benachrichtigungen where art = 'bankdatei_pruefen' and betrifft_id = a.person_id
                           and text like '%kann so eingereicht werden%'), 'bei Anna kann sie eingereicht werden');
end; $f$;

create or replace function tests.test_datei_mit_ersetztem_mandat_einreichen()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_ia text := tests.iban(21); v_neu uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  v_e := tests.einzug();
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e;
  perform tests.act_as(a.auth_id);
  v_neu := public.mandat_erteilen(v_ia, 'Anna Tester', true);
  perform set_config('role', 'postgres', true);

  -- Ohne geltendes neues Mandat ist es ein Widerruf, kein Wechsel.
  perform tests.act_as(v.auth_id);
  perform public.mandat_sperren(v_neu, 'Konto aufgelöst');
  return next throws_ok(format($$ select public.einzug_eingereicht(%L) $$, v_e), '23514', null,
    'Gilt auch das neue Mandat nicht mehr, hält das die Datei auf');
  perform public.mandat_entsperren(v_neu);

  return next lives_ok(format($$ select public.einzug_eingereicht(%L) $$, v_e), 'Die Datei mit dem ersetzten Mandat lässt sich einreichen');
  perform set_config('role', 'postgres', true);
  return next is((select array[stand::text, mandat_id::text] from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)),
    array['eingereicht', a.mandat_id::text], 'die Lastschrift ist eingereicht, über das alte Mandat');
  perform tests.zurueckdatieren(v_e);
  perform private.lastschrift_schalten(tests.lastschrift(v_e, a.person_id), 'eingezogen');
  return next is(private.forderung_stand(a.forderung_id), 'bezahlt', 'und die Forderung nach dem Einzug bezahlt');
end; $f$;

create or replace function tests.test_widerruf_sperre_lastschriften()
returns setof text language plpgsql as $f$
declare v record; a record; b record; c record; v_e1 uuid; v_e2 uuid; v_la uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  select * into c from tests.mit_mandat('Cora', 3);
  v_e1 := tests.einzug();
  v_la := tests.lastschrift(v_e1, a.person_id);

  -- Geplant im Entwurf: Widerruf verwirft, die Forderung ist wieder offen.
  perform tests.act_as(v.auth_id);
  perform public.mandat_widerrufen(a.mandat_id);
  perform public.mandat_sperren(b.mandat_id, 'Konto aufgelöst');
  perform set_config('role', 'postgres', true);
  return next is((select stand::text from public.lastschriften where id = v_la), 'verworfen', 'Widerruf: geplant im Entwurf wird verworfen');
  return next is(private.forderung_stand(a.forderung_id), 'offen', 'die Forderung ist wieder offen');
  return next is((select stand::text from public.lastschriften where person_id = b.person_id and einzug_id = v_e1), 'verworfen',
    'Sperre: ebenso');
  return next ok(exists (select 1 from public.benachrichtigungen where empfaenger_id = a.person_id and art = 'lastschrift_entfaellt'),
    'die Person erfährt, dass die Lastschrift entfällt');

  -- Geplant nach der Datei: abgewiesen.
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'x' where id = v_e1;
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.mandat_widerrufen(%L) $$, c.mandat_id), '23514',
    'Für diese Person ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.', 'Widerruf nach der Datei');
  return next throws_ok(format($$ select public.mandat_sperren(%L, 'x') $$, c.mandat_id), '23514',
    'Für diese Person ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.', 'Sperre nach der Datei');
  perform set_config('role', 'postgres', true);
  return next is((select stand::text from public.mandate where id = c.mandat_id), 'aktiv', 'Das Mandat bleibt aktiv');

  -- Eingereicht: läuft weiter.
  update public.einzuege set stand = 'eingereicht', eingereicht_am = private.heute() where id = v_e1;
  perform private.lastschrift_schalten(tests.lastschrift(v_e1, c.person_id), 'eingereicht');
  perform tests.act_as(v.auth_id);
  perform public.mandat_widerrufen(c.mandat_id);
  perform set_config('role', 'postgres', true);
  return next is((select stand::text from public.lastschriften where id = tests.lastschrift(v_e1, c.person_id)), 'eingereicht',
    'Eingereicht: die Lastschrift läuft weiter');

end; $f$;

-- ---------------------------------------------------------------------------
-- 6.4 Datei (Pflichtpunkt 14)
-- ---------------------------------------------------------------------------

create or replace function tests.test_datei_daten()
returns setof text language plpgsql as $f$
declare v record; a record; o record; v_e uuid; d jsonb; v_iban text := tests.iban(1);
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1, 2500);
  -- Eine Person ohne Mitgliedschaft mit vielen kleinen Forderungen.
  select * into o from tests.person('Ohne', null, true, false) limit 1;
  perform tests.mandat(o.person_id, 2, private.heute() - 30);
  for i in 1 .. 12 loop
    perform private.forderung_anlegen(o.person_id, null, 'sonstiges', 100, 'Getränkeabrechnung Monat ' || i, null, private.heute());
  end loop;
  v_e := tests.einzug();

  perform tests.act_as(v.auth_id);
  d := public.einzug_datei_daten(v_e);
  perform set_config('role', 'postgres', true);

  return next is(d -> 'kopf' ->> 'glaeubiger_id', 'DE13ZZZ00000012345', 'Kopf: Gläubiger-ID');
  return next is(d -> 'kopf' ->> 'iban', 'DE82876543210000004711', 'Kopf: IBAN des Vereins');
  return next is(d -> 'kopf' ->> 'bic', 'NOTPROVIDED', 'ohne BIC: NOTPROVIDED');
  return next is(d -> 'kopf' ->> 'pain_version', 'pain.008.001.08', 'Format der Bankdatei');
  return next is(d -> 'kopf' ->> 'nachrichtenkennung', 'TCM-' || upper(left(replace(v_e::text, '-', ''), 24)),
    'Nachrichtenkennung TCM- und 24 Zeichen des Einzugs');
  return next is((d -> 'kopf' ->> 'summe_cent')::integer, 3700, 'Summe');
  return next is(jsonb_array_length(d -> 'lastschriften'), 2, 'je geplanter Lastschrift ein Eintrag');
  return next is((select x ->> 'iban' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 2500),
    v_iban, 'Die IBAN im Klartext');
  return next is((select x ->> 'verwendungszweck' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 2500),
    'Testforderung', 'Verwendungszweck: die Bezeichnung');
  return next is((select x ->> 'verwendungszweck' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 1200),
    '12 Posten, Einzelheiten in der App', 'Zu lang für 140 Zeichen: die Zahl der Posten');
  return next is((select x ->> 'inhaber' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 2500),
    private.person_name(a.person_id), 'Inhaber: der Name');
  return next ok(exists (select 1 from public.protokoll where tabelle = 'einzuege' and zeile_id = v_e and ereignis = 'bankdatei_erzeugt'),
    'Protokolleintrag "Bankdatei erzeugt"');
  return next ok(not exists (select 1 from public.protokoll where aenderung::text like '%' || v_iban || '%'
                               or kennung::text like '%' || v_iban || '%'), 'ohne IBAN');

  -- Nur volle Rechte: Ein Mitglied und der Platzwart bekommen nichts.
  perform tests.act_as(a.auth_id);
  return next throws_ok(format($$ select public.einzug_datei_daten(%L) $$, v_e), '42501', null, 'Ein Mitglied nicht');
  perform set_config('role', 'postgres', true);

  -- Ohne IBAN des Vereins keine Datei.
  update public.einstellungen set wert = '""' where schluessel = 'sepa.glaeubiger_iban';
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_datei_daten(%L) $$, v_e), '23514',
    'Die Gläubigerdaten des Vereins sind unvollständig.', 'Ohne IBAN des Vereins');
  perform set_config('role', 'postgres', true);
end; $f$;

create or replace function tests.test_datei_vermerken_verwerfen()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_l uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1, 2500);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_datei_vermerken(%L, 'sepa/x.xml', 2400, 1) $$, v_e), '23514',
    'Die erzeugte Datei passt nicht zum Einzug: 1 Lastschriften über 25,00 € stehen hier, gemeldet wurden 1 über 24,00 €.',
    'Falsche Summe');
  return next throws_ok(format($$ select public.einzug_datei_verwerfen(%L) $$, v_e), '23514',
    'Das geht im Stand Angekündigt nicht.', 'Verwerfen nur nach der Datei');
  return next throws_ok(format($$ select public.einzug_eingereicht(%L) $$, v_e), '23514',
    'Das geht im Stand Angekündigt nicht.', 'Einreichen nur nach der Datei');
  perform public.einzug_datei_vermerken(v_e, 'sepa/x.xml', 2500, 1);
  return next is((select array[stand::text, datei_pfad, glaeubiger_id, pain_version] from public.einzuege where id = v_e),
    array['datei_erzeugt', 'sepa/x.xml', 'DE13ZZZ00000012345', 'pain.008.001.08'], 'Datei erzeugt, Gläubiger-ID und Format festgehalten');
  return next throws_ok(format($$ select public.einzug_datei_daten(%L) $$, v_e), '23514',
    'Das geht im Stand Bankdatei erzeugt nicht.', 'Daten nur im Entwurf');
  return next throws_ok(format($$ select public.lastschrift_verwerfen(%L) $$, v_l), '23514',
    'Das geht im Stand Bankdatei erzeugt nicht.', 'Lastschrift verwerfen nur im Entwurf');

  perform public.einzug_datei_verwerfen(v_e);
  return next is((select array[stand::text, datei_pfad] from public.einzuege where id = v_e), array['entwurf', null],
    '"Datei verwerfen" führt zurück in den Entwurf');
  return next is((select stand::text from public.lastschriften where id = v_l), 'geplant',
    'die Ankündigung gilt weiter');

  perform public.einzug_datei_vermerken(v_e, 'sepa/y.xml', 2500, 1);
  return next throws_ok(format($$ select public.einzug_eingereicht(%L, %L) $$, v_e, private.heute() + 1), '22023', null,
    'Eingereicht nicht in der Zukunft');
  perform public.einzug_eingereicht(v_e);
  perform set_config('role', 'postgres', true);
  return next is((select array[stand::text, eingereicht_am::text] from public.einzuege where id = v_e),
    array['eingereicht', private.heute()::text], 'Eingereicht');
  return next is((select stand::text from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)), 'eingereicht',
    'alle geplanten Lastschriften eingereicht');
end; $f$;

create or replace function tests.test_datei_mandat_ungueltig()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; v_name text; v_l uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  v_name := private.person_name(a.person_id);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);
  -- An den RPCs vorbei, die das verhindern würden.
  update public.mandate set stand = 'erloschen', beendet_am = private.heute() where id = a.mandat_id;

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_datei_daten(%L) $$, v_e), '23514',
    format('Das Mandat von %s ist nicht mehr gültig. Bitte die Lastschrift verwerfen.', v_name),
    'Ein nicht mehr gültiges Mandat blockiert die Daten');
  perform public.lastschrift_verwerfen(v_l);
  perform set_config('role', 'postgres', true);
  return next is((select stand::text from public.einzuege where id = v_e), 'abgebrochen',
    'Ohne Lastschrift ist der Einzug abgebrochen');
end; $f$;

-- ---------------------------------------------------------------------------
-- Abbrechen und Ablehnen (Pflichtpunkt 15)
-- ---------------------------------------------------------------------------

create or replace function tests.test_einzug_abbrechen()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_e2 uuid; v_lb uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e := tests.einzug();
  v_lb := tests.lastschrift(v_e, b.person_id);

  perform tests.act_as(v.auth_id);
  perform public.lastschrift_verwerfen(v_lb);
  perform public.einzug_datei_vermerken(v_e, 'sepa/x.xml', 1000, 1);
  perform public.einzug_abbrechen(v_e, 'Falscher Tag');
  return next throws_ok(format($$ select public.einzug_abbrechen(%L, 'noch mal') $$, v_e), '23514',
    'Das geht im Stand Abgebrochen nicht.', 'Ein abgebrochener Einzug bleibt abgebrochen');
  perform set_config('role', 'postgres', true);

  return next is((select array[stand::text, abbruch_grund] from public.einzuege where id = v_e), array['abgebrochen', 'Falscher Tag'],
    'Abgebrochen, mit Grund');
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e and stand <> 'verworfen'), 0,
    'alle Lastschriften verworfen');
  return next ok(private.forderung_einziehbar(a.forderung_id) and private.forderung_einziehbar(b.forderung_id),
    'Die Forderungen sind wieder einziehbar');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id in (a.person_id, b.person_id)
                   and art = 'lastschrift_entfaellt'), 2, 'Jede Person erfährt, dass die Lastschrift entfällt');
  return next ok(exists (select 1 from public.einzuege where id = v_e), 'Der Einzug bleibt stehen');

  v_e2 := tests.einzug();
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e2), 2, 'Der nächste Einzug nimmt sie');
end; $f$;

create or replace function tests.test_einzug_abgelehnt()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; v_e2 uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  select * into b from tests.mit_mandat('Bert', 2);
  v_e := tests.einzug();

  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_abgelehnt(%L, 'x') $$, v_e), '23514',
    'Das geht im Stand Angekündigt nicht.', 'Abgelehnt nur eingereicht');
  perform set_config('role', 'postgres', true);
  perform tests.einreichen(v_e);
  perform tests.act_as(v.auth_id);
  perform public.einzug_abgelehnt(v_e, 'Formatfehler');
  perform set_config('role', 'postgres', true);

  return next is((select stand::text from public.einzuege where id = v_e), 'abgebrochen', '"Bank hat die Datei abgelehnt": abgebrochen');
  return next is(private.forderung_stand(a.forderung_id), 'offen', 'die Forderungen sind wieder offen');
  return next is((select count(*)::integer from public.benachrichtigungen where empfaenger_id = a.person_id
                   and art = 'lastschrift_entfaellt'), 0, 'keine Nachricht an die Personen');

  v_e2 := tests.einzug();
  perform tests.einreichen(v_e2);
  perform tests.zurueckdatieren(v_e2);
  perform private.lastschrift_schalten(tests.lastschrift(v_e2, a.person_id), 'eingezogen');
  perform tests.act_as(v.auth_id);
  return next throws_ok(format($$ select public.einzug_abgelehnt(%L, 'x') $$, v_e2), '23514',
    'Das geht nicht mehr: Eine Lastschrift ist schon eingezogen oder zurückgegeben.',
    'Nicht mehr, sobald eine Lastschrift eingezogen ist');
  perform set_config('role', 'postgres', true);
end; $f$;

-- ---------------------------------------------------------------------------
-- Lesen und Rechte
-- ---------------------------------------------------------------------------

create or replace function tests.test_einzug_tabellen_lesen()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1);
  v_e := tests.einzug();

  perform tests.act_as(a.auth_id);
  return next is((select count(*)::integer from public.einzuege), 0, 'Ein Mitglied liest keine Einzüge direkt');
  return next is((select count(*)::integer from public.lastschriften), 0, 'keine Lastschriften, auch die eigene nicht');
  return next is((select count(*)::integer from public.lastschrift_posten), 0, 'keine Posten');
  return next throws_ok($$ update public.lastschriften set stand = 'verworfen' $$, '42501', null, 'und schreibt nichts');
  return next is((select count(*)::integer from storage.objects where bucket_id = 'sepa'), 0, 'Den Bucket sepa liest es nicht');
  perform set_config('role', 'postgres', true);

  perform tests.act_as(v.auth_id);
  return next is((select count(*)::integer from public.lastschriften where einzug_id = v_e), 1, 'Der Vorstand liest Lastschriften');
  return next throws_ok($$ delete from public.einzuege $$, '42501', null, 'und schreibt nicht direkt');
  perform set_config('role', 'postgres', true);

  return next ok((select not public from storage.buckets where id = 'sepa'), 'Der Bucket sepa ist privat');
  return next is((select array_agg(cmd::text order by cmd) from pg_policies where schemaname = 'storage' and tablename = 'objects'
                   and policyname like 'sepa%'), array['INSERT', 'SELECT'], 'Nur Lesen und Anlegen, kein Ändern, kein Löschen');
end; $f$;

create or replace function tests.test_einzug_rpcs_nur_volle_rechte()
returns setof text language plpgsql as $f$
declare m record; p record; v_aufruf text;
begin
  select * into m from tests.person('Mitglied') limit 1;
  select * into p from tests.person('Platzwart', 'platzwart') limit 1;

  foreach v_aufruf in array array[
    $$ select public.naechster_einzugstag() $$,
    $$ select * from public.einzug_vorschau(current_date + 20) $$,
    $$ select public.einzug_vorbereiten(current_date + 20) $$,
    $$ select public.lastschrift_verwerfen(gen_random_uuid()) $$,
    $$ select public.einzug_datei_daten(gen_random_uuid()) $$,
    $$ select public.einzug_datei_vermerken(gen_random_uuid(), 'x', 1, 1) $$,
    $$ select public.einzug_datei_verwerfen(gen_random_uuid()) $$,
    $$ select public.einzug_eingereicht(gen_random_uuid()) $$,
    $$ select public.einzug_abbrechen(gen_random_uuid(), 'x') $$,
    $$ select public.einzug_abgelehnt(gen_random_uuid(), 'x') $$,
    $$ select public.rueckgabe_erfassen(gen_random_uuid(), '{"folge": "erneut"}') $$,
    $$ select public.rueckgabe_aufloesen(gen_random_uuid(), 'erneut') $$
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

-- ---------------------------------------------------------------------------
-- Aus alt/ übernommen (Paket 8, Abschluss der Phase 1)
-- ---------------------------------------------------------------------------

/** alt/12 test_ankuendigung_setzt_die_felder: Zeitpunkt und Betrag der Ankündigung bleiben fest. */
create or replace function tests.test_ankuendigung_fest()
returns setof text language plpgsql as $f$
declare a record; v_e uuid; v_l uuid; v_am timestamptz;
begin
  select * into a from tests.mit_mandat('Anna', 1);
  v_e := tests.einzug();
  v_l := tests.lastschrift(v_e, a.person_id);
  select angekuendigt_am into v_am from public.lastschriften where id = v_l;

  return next is((select array[(angekuendigt_am is not null)::text, angekuendigt_cent::text] from public.lastschriften where id = v_l),
    array['true', '1000'], 'Ankündigung mit Zeitpunkt und Betrag');
  return next is(private.forderung_stand(a.forderung_id), 'angekuendigt', 'Die Forderung ist angekündigt');
  return next throws_ok(format($$update public.lastschriften set angekuendigt_am = now() - interval '1 day' where id = %L$$, v_l),
    '23514', 'Dieser Teil einer Lastschrift wird nicht geändert.', 'Der Zeitpunkt der Ankündigung bleibt fest');
  return next throws_ok(format($$update public.lastschriften set angekuendigt_cent = 1 where id = %L$$, v_l),
    '23514', 'Dieser Teil einer Lastschrift wird nicht geändert.', 'der Betrag auch');

  perform tests.forderung(a.person_id, 800);
  perform tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));
  return next is((select angekuendigt_am from public.lastschriften where id = v_l), v_am, 'Ein zweiter Einzug ändert sie nicht');
  return next is((select count(*)::integer from public.benachrichtigungen
                   where empfaenger_id = a.person_id and art = 'lastschrift_angekuendigt'), 2,
    'Eine Ankündigung je Lastschrift');
end; $f$;

/** alt/12 test_bezahlte_forderung_wird_nicht_angekuendigt: Nur Einziehbares kommt in den Einzug. */
create or replace function tests.test_einzug_nur_einziehbare()
returns setof text language plpgsql as $f$
declare a record; v_b uuid; v_er uuid; v_s uuid; v_e uuid;
begin
  select * into a from tests.mit_mandat('Anna', 1, 1000);
  v_b := tests.forderung(a.person_id, 600);
  perform tests.bezahlen(v_b);
  v_er := tests.forderung(a.person_id, 700);
  perform tests.bezahlen(v_er, 'erlass');
  v_s := tests.forderung(a.person_id, 800);
  perform private.forderung_stornieren(v_s, 'Versehen');

  v_e := tests.einzug();
  return next is((select array_agg(x.forderung_id) from public.lastschrift_posten x
                   where x.lastschrift_id = tests.lastschrift(v_e, a.person_id)), array[a.forderung_id],
    'Bezahlt, erlassen und storniert gehen nicht mit');
  return next is((select betrag_cent from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)), 1000, 'Betrag');
end; $f$;

/** alt/13 test_arbeitsdienst_wird_angekuendigt_und_eingezogen, test_lauf_nur_fuer_beitraege: Einzug nach Arten. */
create or replace function tests.test_einzug_nach_arten()
returns setof text language plpgsql as $f$
declare a record; v_b uuid; v_g uuid; v_d uuid; v_e uuid; v_e2 uuid;
begin
  select * into a from tests.person('Anna') limit 1;
  perform tests.mandat(a.person_id, 1, private.heute() - 30);
  v_b := private.forderung_anlegen(a.person_id, tests.mitgliedschaft(a.person_id), 'beitrag', 4000, 'Beitrag', '2027', private.heute());
  v_g := private.forderung_anlegen(a.person_id, null, 'getraenke', 1500, 'Getränke', null, private.heute());
  v_d := private.forderung_anlegen(a.person_id, null, 'arbeitsdienst', 3000, 'Arbeitsdienst', null, private.heute());

  v_e := tests.einzug(null, array['beitrag', 'arbeitsdienst']::public.forderungsart[]);
  return next is((select arten from public.einzuege where id = v_e), array['beitrag', 'arbeitsdienst']::public.forderungsart[],
    'Der Einzug kennt seine Arten');
  return next is((select array_agg(x.forderung_id order by x.forderung_id) from public.lastschrift_posten x
                   where x.lastschrift_id = tests.lastschrift(v_e, a.person_id)),
    (select array_agg(f order by f) from unnest(array[v_b, v_d]) f), 'Beitrag und Arbeitsdienst gehen mit');
  return next is((select betrag_cent from public.lastschriften where id = tests.lastschrift(v_e, a.person_id)), 7000, 'zusammen 70 Euro');
  return next is(private.forderung_stand(v_g), 'offen', 'Die Getränke bleiben offen');

  v_e2 := tests.einzug(private.naechster_bankarbeitstag(private.fruehester_einzugstag() + 7));
  return next is((select betrag_cent from public.lastschriften where id = tests.lastschrift(v_e2, a.person_id)), 1500,
    'Ein Einzug ohne Auswahl nimmt den Rest');
end; $f$;

/**
 * alt/13 test_drei_kinder_gleiche_iban_ergeben_drei_lastschriften: Zwei
 * Geschwister zahlen über das Konto eines Elternteils, jedes mit eigenem
 * Mandat. Gleiche IBAN, zwei Lastschriften.
 */
create or replace function tests.test_gleiche_iban_zwei_geschwister()
returns setof text language plpgsql as $f$
declare v record; a record; b record; v_e uuid; d jsonb;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.kind() limit 1;
  select * into b from tests.kind() limit 1;
  perform tests.mandat(a.person_id, 5, private.heute() - 30, 'Erika Kontoinhaberin');
  perform tests.mandat(b.person_id, 5, private.heute() - 30, 'Erika Kontoinhaberin');
  perform tests.forderung(a.person_id, 1000);
  perform tests.forderung(b.person_id, 2000);
  v_e := tests.einzug();

  perform tests.act_as(v.auth_id);
  d := public.einzug_datei_daten(v_e);
  perform set_config('role', 'postgres', true);
  return next is((select array_agg(person_id order by betrag_cent) from public.lastschriften where einzug_id = v_e),
    array[a.person_id, b.person_id], 'Eine Lastschrift je Kind');
  return next is(jsonb_array_length(d -> 'lastschriften'), 2, 'Zwei Kinder, zwei Lastschriften in der Datei');
  return next is((select count(distinct x ->> 'kennung')::integer from jsonb_array_elements(d -> 'lastschriften') x), 2, 'mit eigener Kennung');
  return next is((select count(distinct x ->> 'mandatsreferenz')::integer from jsonb_array_elements(d -> 'lastschriften') x), 2,
    'und eigenem Mandat');
  return next is((select count(distinct x ->> 'iban')::integer from jsonb_array_elements(d -> 'lastschriften') x), 1, 'auf dieselbe IBAN');
  return next is((select array_agg(distinct x ->> 'inhaber') from jsonb_array_elements(d -> 'lastschriften') x),
    array['Erika Kontoinhaberin'], 'Schuldner in der Datei ist der Inhaber, nicht die Person');
  return next is((select x ->> 'verwendungszweck' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 1000),
    private.person_name(a.person_id) || ': Testforderung', 'Im Verwendungszweck steht das Kind vor den Posten');
end; $f$;

/**
 * Der Name vor dem Verwendungszweck: nicht, wenn der Inhaber nur anders
 * geschrieben ist; höchstens 70 Zeichen, damit auch der Rückfall mit der
 * Zahl der Posten unter 140 bleibt.
 */
create or replace function tests.test_verwendungszweck_praefix()
returns setof text language plpgsql as $f$
declare v record; a record; k record; v_e uuid; d jsonb; v_text text;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.person('Anna') limit 1;
  select * into k from tests.kind() limit 1;
  update public.personen set vorname = repeat('Langer', 16) where id = k.person_id;
  perform tests.mandat(a.person_id, 6, private.heute() - 30, upper(private.person_name(a.person_id)));
  perform tests.mandat(k.person_id, 7, private.heute() - 30, 'Erika Kontoinhaberin');
  perform tests.forderung(a.person_id, 1000);
  for i in 1..12 loop
    perform tests.forderung(k.person_id, 100);
  end loop;
  v_e := tests.einzug();

  perform tests.act_as(v.auth_id);
  d := public.einzug_datei_daten(v_e);
  perform set_config('role', 'postgres', true);
  return next is((select x ->> 'verwendungszweck' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 1000),
    'Testforderung', 'Eigener Name in Großbuchstaben als Inhaber: kein Name davor');
  v_text := (select x ->> 'verwendungszweck' from jsonb_array_elements(d -> 'lastschriften') x where (x ->> 'betrag_cent')::integer = 1200);
  return next is(v_text, left(private.person_name(k.person_id), 70) || ': 12 Posten, Einzelheiten in der App',
    'Langer Name und viele Posten: der gekürzte Name vor dem Rückfall');
  return next ok(char_length(v_text) <= 140, 'und höchstens 140 Zeichen');
end; $f$;

/** alt/13 test_payload_liefert_alles_fuer_die_datei: Kennung, Mandat und Einzugstag in der Datei. */
create or replace function tests.test_datei_daten_vollstaendig()
returns setof text language plpgsql as $f$
declare v record; a record; v_e uuid; d jsonb; x jsonb; l public.lastschriften;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  select * into a from tests.mit_mandat('Anna', 1, 2500);
  v_e := tests.einzug();
  select * into l from public.lastschriften where id = tests.lastschrift(v_e, a.person_id);

  perform tests.act_as(v.auth_id);
  d := public.einzug_datei_daten(v_e);
  perform set_config('role', 'postgres', true);
  x := d -> 'lastschriften' -> 0;
  return next is(array[x ->> 'kennung', x ->> 'mandatsreferenz', x ->> 'mandat_erteilt_am'],
    array[l.kennung, l.mandatsreferenz, l.mandat_erteilt_am::text], 'Kennung, Mandatsreferenz und Datum des Mandats');
  return next is(d -> 'kopf' ->> 'einzugstag', (select einzugstag::text from public.einzuege where id = v_e), 'Der Einzugstag im Kopf');
end; $f$;

/**
 * alt/13 test_mindestbetrag_gilt_je_mitglied: Der Mindestbetrag gilt je
 * Person über alle ihre Forderungen. Zwei Geschwister mit Mandaten über
 * dasselbe Konto, je unter dem Mindestbetrag, ergeben keine Lastschrift.
 */
create or replace function tests.test_mindestbetrag_je_person()
returns setof text language plpgsql as $f$
declare w record; k1 record; k2 record; v_e uuid;
begin
  select * into w from tests.mit_mandat('Wenig', 4, 300);
  select * into k1 from tests.kind() limit 1;
  select * into k2 from tests.kind() limit 1;
  perform tests.mandat(k1.person_id, 5, private.heute() - 30, 'Erika Kontoinhaberin');
  perform tests.mandat(k2.person_id, 5, private.heute() - 30, 'Erika Kontoinhaberin');
  perform tests.forderung(k1.person_id, 300);
  perform tests.forderung(k2.person_id, 300);
  perform tests.forderung(w.person_id, 300);

  return next is((select array_agg(x.grund order by x.grund) from private.einzug_gruppen(private.fruehester_einzugstag(), null) x
                   where x.person_id in (k1.person_id, k2.person_id)),
    array['Unter dem Mindestbetrag. Der Betrag geht beim nächsten Einzug mit.',
          'Unter dem Mindestbetrag. Der Betrag geht beim nächsten Einzug mit.'],
    'Jedes Kind für sich unter dem Mindestbetrag, auch bei derselben IBAN');

  v_e := tests.einzug();
  return next is((select array[betrag_cent, (select count(*)::integer from public.lastschrift_posten x where x.lastschrift_id = l.id)]
                   from public.lastschriften l where l.id = tests.lastschrift(v_e, w.person_id)), array[600, 2],
    'Zwei kleine Beträge derselben Person zusammen über dem Mindestbetrag');
  return next is((select count(*)::integer from public.lastschriften
                   where einzug_id = v_e and person_id in (k1.person_id, k2.person_id)), 0,
    'Für die Geschwister keine Lastschrift');
end; $f$;

/** alt/48 test_einzug_naechster_einzugstag: fester Tag im Monat, auf den 28. begrenzt, mit Vorlauf. */
create or replace function tests.test_einzugstag_im_monat()
returns setof text language plpgsql as $f$
declare v record; v_tag date;
begin
  select * into v from tests.person('Vorstand', 'vorstand') limit 1;
  update public.einstellungen set wert = '31' where schluessel = 'einzug.tag';
  return next is(private.einzugstag_im_monat('2027-02-10'), private.naechster_bankarbeitstag('2027-02-28'),
    'Ein Tag über 28 wird auf den 28. begrenzt');
  update public.einstellungen set wert = '15' where schluessel = 'einzug.tag';
  return next is(private.einzugstag_im_monat('2027-03-02'), private.naechster_bankarbeitstag('2027-03-15'), 'Der 15. des Monats');

  perform tests.act_as(v.auth_id);
  v_tag := public.naechster_einzugstag();
  perform set_config('role', 'postgres', true);
  return next is(v_tag,
    case when private.einzugstag_im_monat(private.heute()) >= private.heute() + 14 then private.einzugstag_im_monat(private.heute())
         else private.einzugstag_im_monat((private.heute() + interval '1 month')::date) end,
    'Der nächste Einzugstag liegt mindestens den Vorlauf entfernt');
end; $f$;

select extensions.plan(1);
select extensions.pass('Tests des Einzugs sind eingespielt');
select * from extensions.finish();
