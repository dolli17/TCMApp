-- ===========================================================================
-- Testbestand für den lokalen Stack (Umbau, Stand Paket 1)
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
-- Die Ids sind fest, damit Tests von Hand und Aufrufe über die lokale API sie
-- kennen: Personen 00000000-0000-4000-a000-0000000000xx, Anmeldungen
-- 00000000-0000-4000-b000-0000000000xx.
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
    (11, 'gesperrt@tcm.local')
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
  (11, 'Gerd',  'Gesperrt',    'maennlich', 'herr',   '1968-08-20', 'gesperrt@tcm.local')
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
