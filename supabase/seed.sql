-- ===========================================================================
-- Testbestand für den lokalen Stack (Umbau, Stand Paket 8)
--
-- Nur für Entwicklung und Tests. Alle Personen sind erfunden, alle Adressen
-- enden auf @tcm.local. Das Passwort gilt nur lokal: tcm-lokal-2026.
--
-- Der Bestand wächst mit jedem Paket. Paket 1 legt an:
--
--   Vorstand, App Admin, Platzwart        je mit Rolle und Mitgliedschaft
--   drei erwachsene Mitglieder
--   ein Elternteil ohne Mitgliedschaft    vertritt zwei Kinder und zahlt für sie
--     ein Kind mit eigenem Zugang
--     ein Kind ohne Zugang und ohne E-Mail-Adresse
--   ein ausgetretenes Mitglied            Konto bleibt, Mitgliedschaft beendet
--   eine gesperrte Person                 Sperre durch den Vorstand
--
-- Phase 2, Paket 0 ergänzt:
--
--   eine Person, für die nur gezahlt wird Pia Platzwart, erwachsen, ohne
--                                         Zugang; Paul zahlt ihren Beitrag,
--                                         vertritt sie aber nicht (ich() von
--                                         platzwart@tcm.local: art = zahler).
--                                         Mitglied erst seit diesem Jahr,
--                                         damit das Vorjahr im Arbeitsdienst
--                                         sie nicht betrifft
--
-- Paket 2 ergänzt:
--
--   drei Rechtstexte (Satzung, Beitragsordnung, Datenschutz) und die
--   Zustimmungen der Bestandspersonen, für die Kinder durch den Elternteil
--   drei Merkmale: foto, newsletter, whatsapp (Einwilligungen); das Merkmal
--   mailbenachrichtigung steht in der Migration (Paket 8)
--   ein bestätigter offener Antrag: Elternteil ohne Mitgliedschaft und Kind
--   ein unbestätigter Antrag              Token im Link: lokal-token-unbestaetigt
--   eine Person mit offenem Onboarding    Nora Neu (nora@tcm.local)
--   eine gekündigte Mitgliedschaft        Bernd Block zum 31.12.
--
-- Paket 3 ergänzt (Beitragsarten und Preise stehen in der Migration):
--
--   je Mitgliedschaft eine Beitragszuordnung ab ihrem Beginn: Kinder
--   jugend, sonst erwachsener
--   ein Paar mit Beitragsgemeinschaft     Anna Aufschlag und Clara Cross, paare
--   eine Staffel für erwachsener          Juli bis September 50 %,
--                                         Oktober bis Dezember 0 %
--   eine Mitgliedschaft mit Schlüssel     Vera Vorstand, Altbestand ohne
--                                         Pfandforderung, Pfand vor der App
--                                         bezahlt (pfand_vor_app)
--   der offene Antrag wünscht für Finn    jugend
--
-- Paket 4 ergänzt:
--
--   Gläubigerdaten des Vereins            DE13ZZZ00000012345, erfunden
--   Mandate auf Papier                    Vera, Adam, Paul, Anna, Bernd und
--                                         Eva (zahlt für die Kinder); Clara
--                                         hat keins
--   ein abgeschlossener Einzug            Umlage Platzpflege für Anna und
--                                         Bernd, Bernds Lastschrift kam zurück
--                                         (erneut einziehen, Gebühr 3,50 Euro)
--   ein Einzug im Entwurf                 Bernds Rückläufer und Gebühr, Kais
--                                         Trainingsgruppe (zahlt Eva)
--
-- Paket 5 ergänzt (Belegungsarten stehen in der Migration):
--
--   acht Plätze                           Platz 1 bis Platz 8, P1 bis P8,
--                                         Sandplatz
--   drei Buchungen der kommenden Woche    Anna mit Gast (morgen 18 Uhr, P1;
--                                         die Gastgebühr entsteht erst mit
--                                         Spielbeginn durch den Lauf
--                                         gastgebuehren_erzeugen, im Seed
--                                         also keine), Bernd und Clara im
--                                         Doppel mit Suche (übermorgen 17 Uhr,
--                                         P2), Kai mit Lina (in drei Tagen
--                                         16 Uhr, P3)
--   eine Sperrung                         P8 in vier Tagen 16 bis 18 Uhr,
--                                         Platzpflege „Linien nachziehen“
--                                         (außerhalb der Testfenster der E2E,
--                                         8 Uhr und 11 bis 15 Uhr)
--   eine Serie                            Training mittwochs 18 bis 20 Uhr auf
--                                         P4, acht Wochen
--   eine zweite Serie (W7)                Jugendtraining dienstags 18:30 bis
--                                         20 Uhr auf P8, acht Wochen
--
-- Paket 6 ergänzt:
--
--   neun Getränke und zwei Speisen        Wasser still bis Kaffee, Schokoriegel
--     mit Preisen                         und Brezel, Preise seit 1.1.2026;
--                                         Kaffee in 30 Tagen 1,40 Euro
--   ein abgerechneter Vormonat            Clara (Bier, Wasser von der Theke)
--                                         und Gerd (Radler, vor der Sperre),
--                                         je eine offene Getränkeforderung
--                                         ohne Mandat
--   Entnahmen im laufenden Monat          Anna zwei Bier, Lina eine
--                                         Apfelschorle (gebucht von Eva),
--                                         Bernd ein Radler, zurückgenommen,
--                                         Clara zwei Wasser (Nachtrag von Vera)
--
-- Paket 7 ergänzt:
--
--   ein Sommerfest in 30 Tagen            20 Euro, Begleitpersonen erlaubt,
--                                         vier Plätze: Anna mit einer
--                                         Begleitperson, Clara, Kai über den
--                                         Umschalter durch Eva; Bernd wartet
--   ein Termin ohne Anmeldung             Mitgliederversammlung in 45 Tagen
--   ein vergangener Arbeitseinsatz        vor 20 Tagen, 3 Stunden: Anna und
--                                         Clara bestätigt
--   ein künftiger Arbeitseinsatz          in 14 Tagen, Anna angemeldet
--   Regeln für den Arbeitsdienst          erwachsener, paare und student je 8
--                                         Stunden, im ersten Jahr 4, ab dem
--                                         Vorvorjahr
--   ein abgerechnetes Vorvorjahr          Saisonstart mit 8 Stunden: erfüllt
--                                         für alle mit Mandat; Clara 3 Stunden
--                                         und Gerd keine, je eine offene
--                                         Forderung ohne Mandat
--   ein offenes Vorjahr                   (Sammel 2, W9) derselbe Saisonstart,
--                                         nicht abgerechnet: „Jahr abrechnen“
--                                         ergibt Forderungen für Clara und
--                                         Gerd
--
-- Paket 8 ergänzt:
--
--   ein Thekengerät „Theke Clubheim“      Anmeldung theke@tcm.local
--   ein Push-Gerät für Anna               iPhone, Marke lokal-push-anna
--   Annas Wahl bei den E-Mails            alle
--   zwei Benachrichtigungen an Anna       eine gelesen, eine ungelesen;
--                                         beide gelten als versandt
--
-- Paket W7 (Schlusspaket Web) ergänzt:
--
--   ein Kind mit offenem Onboarding       Ida Elternteil (ida@tcm.local),
--                                         minderjährig, eigener Zugang,
--                                         vertreten von Eva, die auch zahlt;
--                                         Mitglied seit heute, nichts bestätigt
--   minderjaehrige.erlaubt sortiert       so, wie einstellung_setzen den Wert
--                                         ablegt
--
-- Teil 24 (Abgleich) ergänzt:
--
--   ein widerrufenes Mandat               Wanda Widerruf (widerruf@tcm.local),
--                                         Mitglied seit dem 1. Januar, ihr
--                                         Mandat auf Papier ist widerrufen;
--                                         ein neues gibt es nicht
--
-- Ideen & Fehler (TCM-100) ergänzt:
--
--   drei Ideen                            von Anna (4 Stimmen), Bernd (2) und
--                                         Clara (1), je mit der eigenen Stimme
--   ein Fehler                            von Anna, aus der iOS-App
--
-- Die Ids sind fest, damit Tests von Hand und Aufrufe über die lokale API sie
-- kennen: Personen 00000000-0000-4000-a000-0000000000xx, Anmeldungen
-- 00000000-0000-4000-b000-0000000000xx, Getränke 00000000-0000-4000-e000-0000000000xx,
-- Ideen und Fehler 00000000-0000-4000-f000-0000000000xx.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Anmeldungen
--
-- Die Token-Spalten in auth.users brauchen leere Zeichenketten statt null,
-- sonst scheitert die Anmeldung in GoTrue.
-- ---------------------------------------------------------------------------
with konten (nr, email) as (
  values
    (1, 'vorstand@tcm.local'),
    (2, 'admin@tcm.local'),
    (3, 'platzwart@tcm.local'),
    (4, 'anna@tcm.local'),
    (5, 'bernd@tcm.local'),
    (6, 'clara@tcm.local'),
    (7, 'eltern@tcm.local'),
    (8, 'kai@tcm.local'),
    (10, 'ausgetreten@tcm.local'),
    (11, 'gesperrt@tcm.local'),
    (12, 'nora@tcm.local'),
    (14, 'ida@tcm.local'),
    (15, 'widerruf@tcm.local')
), passwort as (
  select extensions.crypt('tcm-lokal-2026', extensions.gen_salt('bf')) as hash
), angelegt as (
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, created_at, updated_at,
    raw_app_meta_data, raw_user_meta_data,
    confirmation_token, recovery_token,
    email_change, email_change_token_new, email_change_token_current,
    phone_change, phone_change_token, reauthentication_token
  )
  select
    ('00000000-0000-4000-b000-' || lpad(k.nr::text, 12, '0'))::uuid,
    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
    k.email, (select hash from passwort),
    now(), now(), now(),
    '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
    '', '', '', '', '', '', '', ''
  from konten k
  returning id, email
)
insert into auth.identities (
  id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at
)
select
  gen_random_uuid(), a.id, a.id::text, 'email',
  jsonb_build_object('sub', a.id::text, 'email', a.email, 'email_verified', true),
  null, now(), now()
from angelegt a;

-- ---------------------------------------------------------------------------
-- Personen
-- ---------------------------------------------------------------------------
insert into public.personen (
  id, auth_user_id, vorname, nachname, geschlecht, anrede, geburtsdatum, email,
  mobil, strasse, plz, ort, land, eingeladen_am,
  onboarding_stammdaten_am, onboarding_abgeschlossen_am
)
select
  ('00000000-0000-4000-a000-' || lpad(p.nr::text, 12, '0'))::uuid,
  case when p.email is not null then ('00000000-0000-4000-b000-' || lpad(p.nr::text, 12, '0'))::uuid end,
  p.vorname, p.nachname, p.geschlecht::public.geschlecht, p.anrede::public.anrede,
  p.geburtsdatum::date, p.email,
  '0170 000000' || lpad(p.nr::text, 2, '0'),
  'Teststraße ' || p.nr, '77777', 'Musterstadt', 'DE',
  case when p.email is not null then now() end,
  now(), now()
from (values
  (1,  'Vera',  'Vorstand',    'weiblich',  'frau',   '1970-03-14', 'vorstand@tcm.local'),
  (2,  'Adam',  'Admin',       'maennlich', 'herr',   '1985-07-02', 'admin@tcm.local'),
  (3,  'Paul',  'Platzwart',   'maennlich', 'herr',   '1962-11-23', 'platzwart@tcm.local'),
  (4,  'Anna',  'Aufschlag',   'weiblich',  'frau',   '1990-01-30', 'anna@tcm.local'),
  (5,  'Bernd', 'Block',       'maennlich', 'herr',   '1978-06-17', 'bernd@tcm.local'),
  (6,  'Clara', 'Cross',       'divers',    'keine',  '2001-09-09', 'clara@tcm.local'),
  (7,  'Eva',   'Elternteil',  'weiblich',  'frau',   '1982-04-05', 'eltern@tcm.local'),
  (8,  'Kai',   'Elternteil',  'maennlich', 'herr',   '2013-05-10', 'kai@tcm.local'),
  (9,  'Lina',  'Elternteil',  'weiblich',  'frau',   '2018-09-03', null),
  (10, 'Otto',  'Ausgetreten', 'maennlich', 'herr',   '1955-12-01', 'ausgetreten@tcm.local'),
  (11, 'Gerd',  'Gesperrt',    'maennlich', 'herr',   '1968-08-20', 'gesperrt@tcm.local'),
  (13, 'Pia',   'Platzwart',   'weiblich',  'frau',   '2004-08-15', null),
  (15, 'Wanda', 'Widerruf',    'weiblich',  'frau',   '1987-10-12', 'widerruf@tcm.local')
) as p (nr, vorname, nachname, geschlecht, anrede, geburtsdatum, email);

-- Die Sperre setzt der Vorstand.
update public.personen
   set gesperrt_am = now(),
       gesperrt_von = '00000000-0000-4000-a000-000000000001'
 where id = '00000000-0000-4000-a000-000000000011';

-- ---------------------------------------------------------------------------
-- Mitgliedschaften
--
-- Der Elternteil (7) hat keine. Er zahlt für beide Kinder (zahler_id).
-- ---------------------------------------------------------------------------
insert into public.mitgliedschaften (person_id, nummer, beginn, ende, zahler_id, spielrecht)
select
  ('00000000-0000-4000-a000-' || lpad(m.nr::text, 12, '0'))::uuid,
  m.nummer, m.beginn::date, m.ende::date,
  case when m.zahler is not null then ('00000000-0000-4000-a000-' || lpad(m.zahler::text, 12, '0'))::uuid end,
  m.spielrecht::public.spielrecht
from (values
  (1,  '1',  '1995-04-01', null,         null, 'eigener_verein'),
  (2,  '2',  '2010-04-01', null,         null, 'keins'),
  (3,  '3',  '1988-04-01', null,         null, 'keins'),
  (4,  '4',  '2015-04-01', null,         null, 'eigener_verein'),
  (5,  '5',  '2019-03-01', null,         null, 'zweitverein'),
  (6,  '6',  '2022-05-01', null,         null, 'keins'),
  (8,  '7',  '2021-04-01', null,         7,    'eigener_verein'),
  (9,  '8',  '2024-04-01', null,         7,    'keins'),
  (10, '9',  '1990-04-01', '2025-12-31', null, 'keins'),
  (11, '10', '2012-04-01', null,         null, 'keins')
) as m (nr, nummer, beginn, ende, zahler, spielrecht);

-- Pia (13) ist erwachsen; Paul (3) zahlt für sie, ohne sie zu vertreten.
-- Beginn am 1. Januar dieses Jahres: Das Vorjahr im Arbeitsdienst betrifft
-- sie nicht.
insert into public.mitgliedschaften (person_id, nummer, beginn, zahler_id, spielrecht)
values ('00000000-0000-4000-a000-000000000013', '12',
        make_date(extract(year from current_date)::integer, 1, 1),
        '00000000-0000-4000-a000-000000000003', 'keins');

-- Wanda (15, Teil 24): Mitglied seit dem 1. Januar dieses Jahres, wie Pia
-- ohne Vorjahr im Arbeitsdienst. Ihr Mandat steht unter Paket 4.
insert into public.mitgliedschaften (person_id, nummer, beginn, spielrecht)
values ('00000000-0000-4000-a000-000000000015', '14',
        make_date(extract(year from current_date)::integer, 1, 1), 'keins');

-- ---------------------------------------------------------------------------
-- Rollen
-- ---------------------------------------------------------------------------
insert into public.rollen (person_id, rolle, erteilt_von) values
  ('00000000-0000-4000-a000-000000000001', 'vorstand',  null),
  ('00000000-0000-4000-a000-000000000002', 'app_admin', '00000000-0000-4000-a000-000000000001'),
  ('00000000-0000-4000-a000-000000000003', 'platzwart', '00000000-0000-4000-a000-000000000001');

-- ---------------------------------------------------------------------------
-- Vertretungen: der Elternteil für beide Kinder, gültig bis zum 18. Geburtstag
-- ---------------------------------------------------------------------------
insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis, angelegt_von)
select '00000000-0000-4000-a000-000000000007', p.id,
       (p.geburtsdatum + interval '18 years')::date,
       '00000000-0000-4000-a000-000000000001'
from public.personen p
where p.id in ('00000000-0000-4000-a000-000000000008', '00000000-0000-4000-a000-000000000009');

-- ===========================================================================
-- Paket 2: Rechtstexte, Merkmale, Anträge, Onboarding, Kündigung
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Rechtstexte: Satzung und Beitragsordnung für Mitglieder, Datenschutz für
-- alle (auch Eltern ohne Mitgliedschaft). Platzhaltertexte.
-- ---------------------------------------------------------------------------
insert into public.rechtstexte (code, fassung, titel, text_md, gilt_fuer) values
  ('satzung', 1, 'Satzung',
   E'# Satzung des TC Muckensturm e.V.\n\n[[Platzhalter: Der Text der Satzung folgt.]]', 'mitglieder'),
  ('beitragsordnung', 1, 'Beitragsordnung',
   E'# Beitragsordnung des TC Muckensturm e.V.\n\n[[Platzhalter: Der Text der Beitragsordnung folgt.]]', 'mitglieder'),
  ('datenschutz', 1, 'Datenschutzerklärung',
   E'# Datenschutzerklärung\n\n[[Platzhalter: Der Text der Datenschutzerklärung folgt.]]', 'alle');

-- Die Bestandspersonen haben zugestimmt, für die Kinder der Elternteil.
insert into public.zustimmungen (person_id, code, fassung, erteilt_von)
select p.id, r.code, r.fassung,
       case when p.id in ('00000000-0000-4000-a000-000000000008', '00000000-0000-4000-a000-000000000009')
            then '00000000-0000-4000-a000-000000000007'::uuid else p.id end
from public.personen p
cross join public.rechtstexte r
where p.id <> '00000000-0000-4000-a000-000000000011'
  and (r.gilt_fuer = 'alle' or exists (
        select 1 from public.mitgliedschaften m
        where m.person_id = p.id and (m.ende is null or m.ende >= current_date)));

-- ---------------------------------------------------------------------------
-- Merkmale
-- ---------------------------------------------------------------------------
insert into public.merkmalsarten
  (code, name, beschreibung, wertart, mehrfach, selbst_aenderbar, einwilligung, reihenfolge)
values
  ('foto', 'Fotos und Veröffentlichung',
   'Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? '
   'Bei Minderjährigen erteilt der Elternteil die Einwilligung.',
   'ja_nein', false, true, true, 10),
  ('newsletter', 'Vereinsnachrichten per E-Mail',
   'Rundmails zu Veranstaltungen und Neuigkeiten. Pflichtinformationen zu Beitrag und '
   'Lastschrift gehen unabhängig davon hinaus.',
   'ja_nein', false, true, true, 20),
  ('whatsapp', 'Messenger-Gruppen',
   'Aufnahme in die Gruppen des Vereins. Eigene Einwilligung, weil die Telefonnummer '
   'dabei an einen Dritten gelangt.',
   'ja_nein', false, true, true, 30);

-- Anna hat der Veröffentlichung von Fotos zugestimmt, für Kai der Elternteil.
insert into public.merkmale (person_id, merkmalsart_id, textwert, gesetzt_von)
select p.person_id, a.id, 'ja', p.gesetzt_von
from public.merkmalsarten a
cross join (values
  ('00000000-0000-4000-a000-000000000004'::uuid, '00000000-0000-4000-a000-000000000004'::uuid),
  ('00000000-0000-4000-a000-000000000008'::uuid, '00000000-0000-4000-a000-000000000007'::uuid)
) as p (person_id, gesetzt_von)
where a.code = 'foto';

-- ---------------------------------------------------------------------------
-- Person mit offenem Onboarding: Antrag angenommen, Zugang angelegt, noch
-- nichts bestätigt.
-- ---------------------------------------------------------------------------
insert into public.personen (
  id, auth_user_id, vorname, nachname, geschlecht, anrede, geburtsdatum, email,
  strasse, plz, ort, land, eingeladen_am
) values (
  '00000000-0000-4000-a000-000000000012', '00000000-0000-4000-b000-000000000012',
  'Nora', 'Neu', 'weiblich', 'frau', '1995-02-14', 'nora@tcm.local',
  'Teststraße 12', '77777', 'Musterstadt', 'DE', now()
);

insert into public.mitgliedschaften (person_id, nummer, beginn)
values ('00000000-0000-4000-a000-000000000012', '11', current_date);

-- ---------------------------------------------------------------------------
-- Kind mit offenem Onboarding (Paket W7): Ida, minderjährig, mit eigenem
-- Zugang. Eva vertritt sie und zahlt für sie. Noch nichts bestätigt; Eva oder
-- Ida richten das Konto ein.
-- ---------------------------------------------------------------------------
insert into public.personen (
  id, auth_user_id, vorname, nachname, geschlecht, anrede, geburtsdatum, email,
  strasse, plz, ort, land, eingeladen_am
) values (
  '00000000-0000-4000-a000-000000000014', '00000000-0000-4000-b000-000000000014',
  'Ida', 'Elternteil', 'weiblich', 'frau', '2014-06-21', 'ida@tcm.local',
  'Teststraße 7', '77777', 'Musterstadt', 'DE', now()
);

insert into public.mitgliedschaften (person_id, nummer, beginn, zahler_id)
values ('00000000-0000-4000-a000-000000000014', '13', current_date,
        '00000000-0000-4000-a000-000000000007');

insert into public.vertretungen (vertreter_id, vertretene_id, gueltig_bis, angelegt_von)
values ('00000000-0000-4000-a000-000000000007', '00000000-0000-4000-a000-000000000014',
        date '2032-06-21', '00000000-0000-4000-a000-000000000001');

-- ---------------------------------------------------------------------------
-- Gekündigte Mitgliedschaft: Bernd zum Jahresende, noch nicht bestätigt.
-- ---------------------------------------------------------------------------
update public.mitgliedschaften
   set gekuendigt_am = now(),
       kuendigung_grund = 'Umzug',
       ende = make_date(extract(year from current_date)::integer, 12, 31)
 where person_id = '00000000-0000-4000-a000-000000000005';

-- ---------------------------------------------------------------------------
-- Anträge
-- ---------------------------------------------------------------------------

-- Bestätigt und offen: Frida Familie wird nicht selbst Mitglied, ihr Sohn
-- Finn schon.
insert into public.mitgliedsantraege (id, email, nachricht, eingegangen_am, bestaetigt_am, mail_gesendet_am, mails)
values ('00000000-0000-4000-c000-000000000001', 'familie@tcm.local',
        'Finn möchte gern im Training mitspielen.', now() - interval '2 days',
        now() - interval '2 days', now() - interval '2 days', 1);

insert into public.antragspersonen (
  antrag_id, ist_antragsteller, wird_mitglied, vorname, nachname, geschlecht, anrede,
  geburtsdatum, email, mobil, strasse, plz, ort, land
) values
  ('00000000-0000-4000-c000-000000000001', true, false, 'Frida', 'Familie', 'weiblich', 'frau',
   '1984-03-21', 'familie@tcm.local', '0170 0000020', 'Antragsweg 1', '77777', 'Musterstadt', 'DE'),
  ('00000000-0000-4000-c000-000000000001', false, true, 'Finn', 'Familie', 'maennlich', 'herr',
   '2016-07-08', null, '0170 0000020', 'Antragsweg 1', '77777', 'Musterstadt', 'DE');

-- Unbestätigt: Der Link enthält das Token lokal-token-unbestaetigt. Nach 24
-- Stunden räumt der stündliche Lauf ihn ab.
insert into public.mitgliedsantraege (id, email, token_hash, mail_gesendet_am, mails)
values ('00000000-0000-4000-c000-000000000002', 'unbestaetigt@tcm.local',
        encode(extensions.digest('lokal-token-unbestaetigt', 'sha256'), 'hex'), now(), 1);

insert into public.antragspersonen (
  antrag_id, ist_antragsteller, wird_mitglied, vorname, nachname, geschlecht, anrede,
  geburtsdatum, email, telefon, strasse, plz, ort, land
) values
  ('00000000-0000-4000-c000-000000000002', true, true, 'Ulla', 'Unbestätigt', 'weiblich', 'frau',
   '1999-10-10', 'unbestaetigt@tcm.local', '07222 000000', 'Wartegasse 2', '77777', 'Musterstadt', 'DE');

-- ===========================================================================
-- Paket 3: Beiträge
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Staffel für erwachsener: Eintritt Juli bis September die Hälfte, ab
-- Oktober nichts mehr im ersten Jahr.
-- ---------------------------------------------------------------------------
insert into public.beitragsstaffeln (beitragsart_id, monat_von, monat_bis, anteil_prozent)
select a.id, s.von, s.bis, s.anteil
from public.beitragsarten a
cross join (values (7, 9, 50), (10, 12, 0)) as s (von, bis, anteil)
where a.code = 'erwachsener';

-- ---------------------------------------------------------------------------
-- Beitragsgemeinschaft: Anna (4) und Clara (6) als Paar.
-- ---------------------------------------------------------------------------
insert into public.beitragsgemeinschaften (id, art, angelegt_von)
values ('00000000-0000-4000-d000-000000000001', 'paar', '00000000-0000-4000-a000-000000000001');

update public.mitgliedschaften
   set beitragsgemeinschaft_id = '00000000-0000-4000-d000-000000000001'
 where person_id in ('00000000-0000-4000-a000-000000000004', '00000000-0000-4000-a000-000000000006');

-- ---------------------------------------------------------------------------
-- Zuordnungen: je Mitgliedschaft ab ihrem Beginn. Kinder jugend, das Paar
-- paare, sonst erwachsener. Die beendete endet mit der Mitgliedschaft.
-- ---------------------------------------------------------------------------
insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab, gueltig_bis, angelegt_von)
select m.id,
       (select a.id from public.beitragsarten a
         where a.code = case
           when m.beitragsgemeinschaft_id is not null then 'paare'
           when (p.geburtsdatum + interval '18 years')::date > current_date then 'jugend'
           else 'erwachsener' end),
       m.beginn,
       case when m.ende < current_date then m.ende end,
       '00000000-0000-4000-a000-000000000001'
from public.mitgliedschaften m
join public.personen p on p.id = m.person_id;

-- ---------------------------------------------------------------------------
-- Schlüssel: Vera hat einen, das Pfand ist vor der App bezahlt.
-- ---------------------------------------------------------------------------
update public.mitgliedschaften set schluessel = true, pfand_vor_app = true
 where person_id = '00000000-0000-4000-a000-000000000001';

-- ---------------------------------------------------------------------------
-- Der offene Antrag wünscht für Finn die Beitragsart jugend.
-- ---------------------------------------------------------------------------
update public.antragspersonen
   set gewuenschte_beitragsart_id = (select id from public.beitragsarten where code = 'jugend')
 where antrag_id = '00000000-0000-4000-c000-000000000001' and vorname = 'Finn';

-- ===========================================================================
-- Paket 4: Geld
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Gläubigerdaten des Vereins. Erfunden, mit gültigen Prüfziffern.
-- ---------------------------------------------------------------------------
update public.einstellungen set wert = '"DE13ZZZ00000012345"' where schluessel = 'sepa.glaeubiger_id';
update public.einstellungen set wert = '"DE82876543210000004711"' where schluessel = 'sepa.glaeubiger_iban';

-- minderjaehrige.erlaubt sortiert, wie einstellung_setzen den Wert ablegt
-- (W6, Frage 3): Sonst schreibt das erste Speichern ohne Änderung einen
-- Eintrag ins Protokoll.
update public.einstellungen set wert = '["getraenke", "plaetze_buchen", "veranstaltungen"]'
 where schluessel = 'minderjaehrige.erlaubt';

-- ---------------------------------------------------------------------------
-- Mandate auf Papier für die Erwachsenen 1 bis 5, Eva (7), die für die
-- Kinder zahlt, und Wanda (15). Die IBANs sind erfunden: Bankleitzahl
-- 12345678, Konto gleich der Nummer der Person, Prüfziffer gerechnet.
-- Clara (6) hat keins: Sie steht in "Ohne Mandat".
-- ---------------------------------------------------------------------------
select private.mandat_anlegen(
         ('00000000-0000-4000-a000-' || lpad(nr::text, 12, '0'))::uuid,
         'DE' || lpad((98 - (('12345678' || lpad(nr::text, 10, '0') || '131400')::numeric % 97))::text, 2, '0')
              || '12345678' || lpad(nr::text, 10, '0'),
         null, current_date - 60, false)
from unnest(array[1, 2, 3, 4, 5, 7, 15]) nr;

-- Wanda (15, Teil 24) hat ihr Mandat widerrufen; ein neues gibt es nicht.
-- So zeigen Konto und Abrechnung das letzte Mandat mit seiner Marke
-- („Mandat widerrufen · IBAN •••• 0015“), und sie steht in "Ohne Mandat".
update public.mandate set stand = 'widerrufen', beendet_am = current_date - 10
 where person_id = '00000000-0000-4000-a000-000000000015';

-- ---------------------------------------------------------------------------
-- Ein abgeschlossener Einzug mit einer Rückgabe und ein Einzug im Entwurf.
--
-- Anna und Bernd zahlen die Umlage für die Platzpflege. Der Einzug lief vor
-- drei Wochen, beide Lastschriften sind eingezogen. Bernds kam zurück: Die
-- Bank hat 3,50 Euro Gebühr berechnet, die er trägt, und die Umlage wird
-- erneut eingezogen.
--
-- Danach bekommt Eva eine Forderung für Kais Trainingsgruppe. Der Einzug im
-- Entwurf enthält sie, Bernds Rückläufer und seine Gebühr.
--
-- Die Rückgabe erfasst Vera (Vorstand); dafür steht ihre Anmeldung kurz in
-- den Claims.
-- ---------------------------------------------------------------------------
do $$
declare
  v_anna  uuid := '00000000-0000-4000-a000-000000000004';
  v_bernd uuid := '00000000-0000-4000-a000-000000000005';
  v_eva   uuid := '00000000-0000-4000-a000-000000000007';
  v_kai   uuid := '00000000-0000-4000-a000-000000000008';
  v_e     uuid;
  v_tag   date;
  v_l     uuid;
begin
  perform private.forderung_anlegen(p, (select id from public.mitgliedschaften where person_id = p), 'sonstiges', 2500,
                                    'Umlage Platzpflege', null, current_date - 40)
  from unnest(array[v_anna, v_bernd]) p;

  v_e := private.einzug_anlegen(private.fruehester_einzugstag(), array['sonstiges']::public.forderungsart[], false,
                                'Umlage Platzpflege');
  update public.einzuege set stand = 'datei_erzeugt', datei_pfad = 'seed/' || v_e || '.xml' where id = v_e;
  update public.einzuege set stand = 'eingereicht', eingereicht_am = current_date where id = v_e;
  for v_l in select id from public.lastschriften where einzug_id = v_e loop
    perform private.lastschrift_schalten(v_l, 'eingereicht');
  end loop;
  v_tag := private.naechster_bankarbeitstag(current_date - 21);
  update public.einzuege set einzugstag = v_tag, eingereicht_am = v_tag - 3 where id = v_e;
  for v_l in select id from public.lastschriften where einzug_id = v_e loop
    perform private.lastschrift_schalten(v_l, 'eingezogen');
  end loop;

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
  perform public.rueckgabe_erfassen(
    (select id from public.lastschriften where einzug_id = v_e and zahler_id = v_bernd),
    jsonb_build_object('datum', v_tag + 3, 'grund', 'MD06 Rückgabe auf Verlangen des Zahlers', 'folge', 'erneut',
                       'bankgebuehr_cent', 350, 'gebuehr_weitergeben', true));
  perform set_config('request.jwt.claims', null, true);

  perform private.forderung_anlegen(v_kai, (select id from public.mitgliedschaften where person_id = v_kai), 'sonstiges',
                                    6000, 'Trainingsgruppe Herbst', null, current_date);
  perform private.einzug_anlegen(private.fruehester_einzugstag(), null, false, null);
end $$;

-- ---------------------------------------------------------------------------
-- Plätze (Paket 5): Platz 1 bis Platz 8, Ids 00000000-0000-4000-c000-0000000000xx
-- ---------------------------------------------------------------------------
insert into public.plaetze (id, name, kurzname, zusatz, position)
select ('00000000-0000-4000-c000-' || lpad(nr::text, 12, '0'))::uuid,
       'Platz ' || nr, 'P' || nr, 'Sandplatz', nr
from generate_series(1, 8) nr;

-- ---------------------------------------------------------------------------
-- Buchungen (Paket 5) in der kommenden Woche, angelegt über die RPC als die
-- jeweilige Person: Anna mit Gast (die Gastgebühr erzeugt erst der Lauf ab
-- Spielbeginn; eine vergangene Buchung legt keine RPC an), Bernd mit Clara im Doppel
-- mit Suche, Kai (Kind mit Zugang) mit Lina.
-- ---------------------------------------------------------------------------
do $$
declare
  v_heute date := (now() at time zone 'Europe/Berlin')::date;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000004', 'role', 'authenticated')::text, true);
  perform public.buchung_anlegen('00000000-0000-4000-c000-000000000001',
    ((v_heute + 1) + time '18:00') at time zone 'Europe/Berlin', 'einzel', '{}'::uuid[], array['Gast vom Nachbarverein']);

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000005', 'role', 'authenticated')::text, true);
  perform public.buchung_anlegen('00000000-0000-4000-c000-000000000002',
    ((v_heute + 2) + time '17:00') at time zone 'Europe/Berlin', 'doppel',
    array['00000000-0000-4000-a000-000000000006']::uuid[], '{}'::text[], true);

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000008', 'role', 'authenticated')::text, true);
  perform public.buchung_anlegen('00000000-0000-4000-c000-000000000003',
    ((v_heute + 3) + time '16:00') at time zone 'Europe/Berlin', 'einzel',
    array['00000000-0000-4000-a000-000000000009']::uuid[]);

  perform set_config('request.jwt.claims', null, true);
end $$;

-- ---------------------------------------------------------------------------
-- Sperrung und Serie (Paket 5), angelegt vom Platzwart Paul: Platz 8 in vier
-- Tagen nachmittags gesperrt (W7: nicht mehr vormittags, dort buchen die E2E), Training jeden Mittwoch auf Platz 4 für acht
-- Wochen.
-- ---------------------------------------------------------------------------
do $$
declare
  v_heute date := (now() at time zone 'Europe/Berlin')::date;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000003', 'role', 'authenticated')::text, true);
  perform public.sperrung_anlegen(array['00000000-0000-4000-c000-000000000008']::uuid[],
    ((v_heute + 4) + time '16:00') at time zone 'Europe/Berlin',
    ((v_heute + 4) + time '18:00') at time zone 'Europe/Berlin', 'platzpflege', 'Linien nachziehen');
  perform public.serie_anlegen('00000000-0000-4000-c000-000000000004', 'training', 3, time '18:00', time '20:00',
    v_heute, v_heute + 55, 'Mannschaftstraining Herren');
  -- W7: eine Serie, die zur halben Stunde beginnt (E2E: Raster und Absagen).
  perform public.serie_anlegen('00000000-0000-4000-c000-000000000008', 'training', 2, time '18:30', time '20:00',
    v_heute, v_heute + 55, 'Jugendtraining');
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ---------------------------------------------------------------------------
-- Getränkekarte (Paket 6): die neun Getränke und zwei Speisen des alten
-- Bestands mit Preisen seit 1.1.2026, Kaffee wird in 30 Tagen teurer.
-- Schokoriegel und Brezel: Entscheidung 11.11 der Spezifikation.
-- ---------------------------------------------------------------------------
insert into public.getraenke (id, name, beschreibung, kategorie, position) values
  ('00000000-0000-4000-e000-000000000001', 'Wasser still',       '0,5 l',  'getraenk', 1),
  ('00000000-0000-4000-e000-000000000002', 'Wasser spritzig',    '0,5 l',  'getraenk', 2),
  ('00000000-0000-4000-e000-000000000003', 'Apfelschorle',       '0,5 l',  'getraenk', 3),
  ('00000000-0000-4000-e000-000000000004', 'Cola',               '0,33 l', 'getraenk', 4),
  ('00000000-0000-4000-e000-000000000005', 'Iso-Getränk',        '0,5 l',  'getraenk', 5),
  ('00000000-0000-4000-e000-000000000006', 'Bier',               '0,33 l', 'getraenk', 6),
  ('00000000-0000-4000-e000-000000000007', 'Alkoholfreies Bier', '0,33 l', 'getraenk', 7),
  ('00000000-0000-4000-e000-000000000008', 'Radler',             '0,33 l', 'getraenk', 8),
  ('00000000-0000-4000-e000-000000000009', 'Kaffee',             'Tasse',  'getraenk', 9),
  ('00000000-0000-4000-e000-000000000010', 'Schokoriegel',       null,     'speise',   10),
  ('00000000-0000-4000-e000-000000000011', 'Brezel',             null,     'speise',   11);

insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent)
select id, date '2026-01-01',
  case name
    when 'Wasser still'       then 150
    when 'Wasser spritzig'    then 150
    when 'Apfelschorle'       then 180
    when 'Cola'               then 180
    when 'Iso-Getränk'        then 200
    when 'Bier'               then 250
    when 'Alkoholfreies Bier' then 250
    when 'Radler'             then 250
    when 'Kaffee'             then 120
    when 'Schokoriegel'       then 100
    when 'Brezel'             then 130
  end
from public.getraenke;

insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent)
values ('00000000-0000-4000-e000-000000000009', (now() at time zone 'Europe/Berlin')::date + 30, 140);

-- ---------------------------------------------------------------------------
-- Entnahmen (Paket 6). Im Vormonat: Clara und Gerd, abgerechnet durch den
-- Lauf wie im Monatslauf. Beide haben kein Mandat, ihre Forderungen bleiben
-- also offen und geraten in keinen Einzug (die Tests aus Paket 4 rechnen mit
-- dem Einzugsbestand des Seeds). Im laufenden Monat über die RPCs: Anna bucht
-- zwei Bier, Eva bucht für Lina eine Apfelschorle, Bernd bucht ein Radler und
-- nimmt es zurück, die Verwaltung (Vera) trägt für Clara zwei Wasser nach.
-- ---------------------------------------------------------------------------
do $$
declare
  v_vormonat date := (date_trunc('month', now() at time zone 'Europe/Berlin') - interval '1 month')::date;
  v_zeit timestamptz;
  v_storno uuid;
begin
  v_zeit := ((v_vormonat + 9) + time '19:00') at time zone 'Europe/Berlin';
  insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, eingetragen_von, angelegt_am) values
    ('00000000-0000-4000-a000-000000000006', '00000000-0000-4000-e000-000000000006', 3, 250, 'app',
     '00000000-0000-4000-a000-000000000006', v_zeit),
    ('00000000-0000-4000-a000-000000000006', '00000000-0000-4000-e000-000000000001', 1, 150, 'theke', null, v_zeit + interval '7 days'),
    ('00000000-0000-4000-a000-000000000011', '00000000-0000-4000-e000-000000000008', 2, 250, 'app',
     '00000000-0000-4000-a000-000000000011', v_zeit + interval '3 days');
  perform private.getraenke_abrechnen((now() at time zone 'Europe/Berlin')::date);

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000004', 'role', 'authenticated')::text, true);
  perform public.entnahme_buchen('00000000-0000-4000-e000-000000000006', 2);

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000007', 'role', 'authenticated')::text, true);
  perform set_config('request.headers', json_build_object('x-tcm-person', '00000000-0000-4000-a000-000000000009')::text, true);
  perform public.entnahme_buchen('00000000-0000-4000-e000-000000000003', 1);
  perform set_config('request.headers', null, true);

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000005', 'role', 'authenticated')::text, true);
  v_storno := public.entnahme_buchen('00000000-0000-4000-e000-000000000008', 1);
  perform public.entnahme_stornieren(v_storno, 'Falsch getippt');

  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
  perform public.entnahme_buchen_fuer('00000000-0000-4000-a000-000000000006', '00000000-0000-4000-e000-000000000001', 2);

  perform set_config('request.jwt.claims', null, true);
end $$;

-- ---------------------------------------------------------------------------
-- Veranstaltungen und Arbeitsdienst (Paket 7). Die Verwaltung legt über die
-- RPCs an; der vergangene Arbeitseinsatz und die der Vorjahre stehen direkt
-- in der Tabelle, weil eine Veranstaltung in der Vergangenheit sich nicht
-- veröffentlichen lässt. Die Abrechnung des Vorvorjahrs läuft über die RPC;
-- das Vorjahr bleibt offen, damit „Jahr abrechnen“ im E2E etwas zu tun hat
-- (Sammel 2, W9). So zeigt der lokale Stand weiter ein abgerechnetes Jahr.
-- ---------------------------------------------------------------------------
insert into public.arbeitsdienst_regeln (beitragsart_id, gueltig_ab_jahr, pflichtstunden, pflichtstunden_erstes_jahr)
select b.id, extract(year from now() at time zone 'Europe/Berlin')::integer - 2, 8, 4
from public.beitragsarten b where b.code in ('erwachsener', 'paare', 'student');

do $$
declare
  v_heute   date := (now() at time zone 'Europe/Berlin')::date;
  v_vorjahr integer := extract(year from now() at time zone 'Europe/Berlin')::integer - 1;
  v_vorvorjahr integer := extract(year from now() at time zone 'Europe/Berlin')::integer - 2;
  v_fest    uuid;
  v_einsatz uuid;
  v_alt     uuid;
  v_vj      uuid;
  v_vvj     uuid;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
  v_fest := public.veranstaltung_speichern(null, 'fest', 'Sommerfest', 'Grillen und Doppel-Turnier für alle.', 'Clubhaus',
    ((v_heute + 30) + time '15:00') at time zone 'Europe/Berlin', ((v_heute + 30) + time '22:00') at time zone 'Europe/Berlin',
    true, ((v_heute + 25) + time '23:59') at time zone 'Europe/Berlin', 4, true, 2000, null, true);
  perform public.veranstaltung_speichern(null, 'termin', 'Mitgliederversammlung', 'Tagesordnung folgt.', 'Clubhaus',
    ((v_heute + 45) + time '19:00') at time zone 'Europe/Berlin', null, false, null, null, false, null, null, true);
  v_einsatz := public.veranstaltung_speichern(null, 'arbeitseinsatz', 'Plätze herrichten', 'Bitte Arbeitshandschuhe mitbringen.', 'Anlage',
    ((v_heute + 14) + time '09:00') at time zone 'Europe/Berlin', ((v_heute + 14) + time '12:00') at time zone 'Europe/Berlin',
    true, null, 10, false, null, 3, true);

  -- Anmeldungen: Anna mit Begleitung, Clara, Kai über Eva; Bernd wartet.
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000004', 'role', 'authenticated')::text, true);
  perform public.veranstaltung_anmelden(v_fest, 1);
  perform public.veranstaltung_anmelden(v_einsatz);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000006', 'role', 'authenticated')::text, true);
  perform public.veranstaltung_anmelden(v_fest);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000007', 'role', 'authenticated')::text, true);
  perform set_config('request.headers', json_build_object('x-tcm-person', '00000000-0000-4000-a000-000000000008')::text, true);
  perform public.veranstaltung_anmelden(v_fest, 0, 'Bringt Kuchen mit');
  perform set_config('request.headers', null, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000005', 'role', 'authenticated')::text, true);
  perform public.veranstaltung_anmelden(v_fest);

  -- Vergangene Arbeitseinsätze: vor 20 Tagen, im Vorjahr und im Vorvorjahr.
  perform set_config('request.jwt.claims', null, true);
  insert into public.veranstaltungen (art, titel, ort, beginn, ende, stand, mit_anmeldung, stunden, veroeffentlicht_am, angelegt_von)
  values ('arbeitseinsatz', 'Hecke schneiden', 'Anlage',
          ((v_heute - 20) + time '09:00') at time zone 'Europe/Berlin', ((v_heute - 20) + time '12:00') at time zone 'Europe/Berlin',
          'veroeffentlicht', true, 3, now() - interval '40 days', '00000000-0000-4000-a000-000000000001')
  returning id into v_alt;
  insert into public.veranstaltungen (art, titel, ort, beginn, ende, stand, mit_anmeldung, stunden, veroeffentlicht_am, angelegt_von)
  values ('arbeitseinsatz', 'Saisonstart', 'Anlage',
          make_timestamptz(v_vorjahr, 4, 12, 9, 0, 0, 'Europe/Berlin'), make_timestamptz(v_vorjahr, 4, 12, 17, 0, 0, 'Europe/Berlin'),
          'veroeffentlicht', true, 8, make_timestamptz(v_vorjahr, 3, 1, 12, 0, 0, 'Europe/Berlin'), '00000000-0000-4000-a000-000000000001')
  returning id into v_vj;
  insert into public.veranstaltungen (art, titel, ort, beginn, ende, stand, mit_anmeldung, stunden, veroeffentlicht_am, angelegt_von)
  values ('arbeitseinsatz', 'Saisonstart', 'Anlage',
          make_timestamptz(v_vorvorjahr, 4, 13, 9, 0, 0, 'Europe/Berlin'), make_timestamptz(v_vorvorjahr, 4, 13, 17, 0, 0, 'Europe/Berlin'),
          'veroeffentlicht', true, 8, make_timestamptz(v_vorvorjahr, 3, 1, 12, 0, 0, 'Europe/Berlin'), '00000000-0000-4000-a000-000000000001')
  returning id into v_vvj;
  insert into public.anmeldungen (veranstaltung_id, person_id) values
    (v_alt, '00000000-0000-4000-a000-000000000004'),
    (v_alt, '00000000-0000-4000-a000-000000000006');
  -- In beiden Jahren erfüllen alle mit Mandat ihr Soll beim Saisonstart; so
  -- entsteht keine Forderung, die in einen Einzug geriete (die Tests aus
  -- Paket 4 rechnen mit dem Einzugsbestand). Clara fehlen je 5 Stunden, Gerd
  -- alle 8.
  insert into public.anmeldungen (veranstaltung_id, person_id)
  select j.v, ('00000000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid
  from unnest(array[1, 2, 3, 4, 5, 6, 10]) n
  cross join (values (v_vj), (v_vvj)) j(v);

  -- Der Platzwart bestätigt, die Verwaltung rechnet das Vorvorjahr ab.
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000003', 'role', 'authenticated')::text, true);
  perform public.arbeitseinsatz_bestaetigen(a.id,
            case when a.person_id = '00000000-0000-4000-a000-000000000006' and a.veranstaltung_id in (v_vj, v_vvj) then 3 end)
  from public.anmeldungen a where a.veranstaltung_id in (v_alt, v_vj, v_vvj);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000001', 'role', 'authenticated')::text, true);
  perform public.arbeitsdienst_abrechnen(v_vorvorjahr);
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ---------------------------------------------------------------------------
-- Theke und Benachrichtigungen (Paket 8). Das Thekengerät hat eine eigene
-- Anmeldung ohne Person (Teil 8, 2). Die beiden Benachrichtigungen gelten als
-- versandt, damit die Läufe für Mail und Push lokal nichts finden.
-- ---------------------------------------------------------------------------
insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token,
  email_change, email_change_token_new, email_change_token_current,
  phone_change, phone_change_token, reauthentication_token
) values (
  '00000000-0000-4000-b000-000000000020', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
  'theke@tcm.local', extensions.crypt('tcm-lokal-2026', extensions.gen_salt('bf')),
  now(), now(), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  '', '', '', '', '', '', '', ''
);

insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
values (gen_random_uuid(), '00000000-0000-4000-b000-000000000020', '00000000-0000-4000-b000-000000000020', 'email',
        jsonb_build_object('sub', '00000000-0000-4000-b000-000000000020', 'email', 'theke@tcm.local', 'email_verified', true),
        null, now(), now());

insert into public.kiosk_geraete (anmeldung_id, name, ort, angelegt_von)
values ('00000000-0000-4000-b000-000000000020', 'Theke Clubheim', 'Clubheim', '00000000-0000-4000-a000-000000000001');

insert into public.push_geraete (person_id, token, plattform, anbieter, geraetename)
values ('00000000-0000-4000-a000-000000000004', 'lokal-push-anna', 'ios', 'apns', 'iPhone von Anna');

insert into public.merkmale (person_id, merkmalsart_id, option_id, gesetzt_von)
select '00000000-0000-4000-a000-000000000004', a.id, o.id, '00000000-0000-4000-a000-000000000004'
from public.merkmalsarten a
join public.merkmalsoptionen o on o.merkmalsart_id = a.id and o.wert = 'alle'
where a.code = 'mailbenachrichtigung';

insert into public.benachrichtigungen (empfaenger_id, art, titel, text, gelesen_am, gemailt_am, gepusht_am, angelegt_am) values
  ('00000000-0000-4000-a000-000000000004', 'buchung_eingetragen', 'Du bist eingetragen',
   'Vera Vorstand hat dich für ein Doppel auf Platz 1 eingetragen.',
   now() - interval '2 days', now() - interval '3 days', now() - interval '3 days', now() - interval '3 days'),
  ('00000000-0000-4000-a000-000000000004', 'veranstaltung_neu', 'Neue Veranstaltung: Sommerfest',
   'Das Sommerfest findet in 30 Tagen statt. Anmelden kannst du dich in der App.',
   null, now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour');

-- ---------------------------------------------------------------------------
-- Ideen & Fehler (TCM-100)
-- ---------------------------------------------------------------------------
insert into public.rueckmeldungen (id, art, person_id, titel, beschreibung, plattform, app_version, angelegt_am) values
  ('00000000-0000-4000-f000-000000000001', 'idee', '00000000-0000-4000-a000-000000000004',
   'Buchungen in den Kalender des Telefons übernehmen',
   'Nach dem Buchen ein Knopf, der den Termin in den Kalender legt, mit Platz und Mitspielern.',
   'ios', '1.0.0', now() - interval '12 days'),
  ('00000000-0000-4000-f000-000000000002', 'idee', '00000000-0000-4000-a000-000000000005',
   'Rangliste für die Vereinsmeisterschaft',
   null, 'web', null, now() - interval '5 days'),
  ('00000000-0000-4000-f000-000000000003', 'idee', '00000000-0000-4000-a000-000000000006',
   'Erinnerung einen Tag vor dem Arbeitseinsatz',
   'Eine Nachricht am Vortag, damit niemand den Termin vergisst.',
   'android', '1.0.0', now() - interval '1 day'),
  ('00000000-0000-4000-f000-000000000004', 'fehler', '00000000-0000-4000-a000-000000000004',
   'Summe der Getränke stimmt nach dem Zurücknehmen nicht',
   'Nach dem Zurücknehmen einer Buchung zeigt die Summe oben noch den alten Betrag, bis ich die Seite neu lade.',
   'ios', '1.0.0', now() - interval '2 days');

insert into public.rueckmeldung_stimmen (rueckmeldung_id, person_id, angelegt_am) values
  ('00000000-0000-4000-f000-000000000001', '00000000-0000-4000-a000-000000000004', now() - interval '12 days'),
  ('00000000-0000-4000-f000-000000000001', '00000000-0000-4000-a000-000000000005', now() - interval '10 days'),
  ('00000000-0000-4000-f000-000000000001', '00000000-0000-4000-a000-000000000006', now() - interval '8 days'),
  ('00000000-0000-4000-f000-000000000001', '00000000-0000-4000-a000-000000000001', now() - interval '3 days'),
  ('00000000-0000-4000-f000-000000000002', '00000000-0000-4000-a000-000000000005', now() - interval '5 days'),
  ('00000000-0000-4000-f000-000000000002', '00000000-0000-4000-a000-000000000004', now() - interval '4 days'),
  ('00000000-0000-4000-f000-000000000003', '00000000-0000-4000-a000-000000000006', now() - interval '1 day');
