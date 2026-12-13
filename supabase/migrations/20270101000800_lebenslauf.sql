-- ===========================================================================
-- Umbau Paket 2: Lebenslauf der Mitgliedschaft
--
-- Spezifikation: docs/umbau/02-antrag-onboarding-lebenslauf.md, Abschnitte
-- 2.7 und 7.
--
--   Kündigung       kuendigen, kuendigung_zuruecknehmen, kuendigung_bestaetigen
--   Beenden         mitgliedschaft_beenden, mitgliedschaft_ende_aufheben
--   Austritt        private.austritt_vollziehen, private.austritte_lauf (täglich)
--   Konto löschen   konto_loeschen_pruefen, konto_loeschen,
--                   konto_loeschen_verwaltung, private.konto_erinnerung_lauf
--                   (monatlich)
--
-- Erweiterungsstellen:
--   private.austritt_vollziehen         einzige Stelle, die einen Austritt
--                                       abarbeitet (Pakete 3, 5, 7 ergänzen)
--   private.konto_loeschen_hindernisse  einzige Stelle für die Bedingungen
--                                       von "Konto löschen" (Paket 4 ergänzt)
--
-- Die Einstellung antrag.personen_hoechstens aus 2.7 entsteht schon in
-- 20270101000600_antrag.sql, weil der Antrag sie braucht.
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln").
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 2.7 Änderungen an Tabellen aus Paket 1
-- ---------------------------------------------------------------------------
alter table public.mitgliedschaften add column austritt_vollzogen_am timestamptz;
alter table public.personen add column volljaehrig_gemeldet_am timestamptz;
alter table public.personen add column loesch_erinnerung_am timestamptz;

comment on column public.mitgliedschaften.austritt_vollzogen_am is
  'Der Austritt ist abgearbeitet (private.austritt_vollziehen).';
comment on column public.personen.volljaehrig_gemeldet_am is
  'Die Nachricht vier Wochen vor dem 18. Geburtstag ist hinausgegangen.';
comment on column public.personen.loesch_erinnerung_am is
  'Der Vorstand wurde an das ungenutzte Konto erinnert.';

-- Wie die übrigen Spalten (Paket 1, Abschnitt 5) lesbar für authenticated.
grant select (austritt_vollzogen_am) on public.mitgliedschaften to authenticated;
grant select (volljaehrig_gemeldet_am, loesch_erinnerung_am) on public.personen to authenticated;

insert into public.einstellungen (schluessel, wert, art, bezeichnung, beschreibung) values
  ('konto.erinnerung_monate', '12'::jsonb, 'ganzzahl',
   'Erinnerung an ungenutzte Konten nach Monaten',
   'So lange nach dem Austritt und der letzten Anmeldung erinnert die Verwaltung daran, ein Konto zu löschen. Von selbst wird nichts gelöscht.');

-- ---------------------------------------------------------------------------
-- Hilfen
-- ---------------------------------------------------------------------------

/** Benachrichtigt alle, die volle Rechte ausüben können. */
create function private.verwaltung_benachrichtigen(p_betrifft uuid, p_art text, p_titel text, p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_empfaenger uuid;
begin
  for v_empfaenger in select distinct v.person_id from private.personen_mit_vollen_rechten() v loop
    perform private.benachrichtigen(v_empfaenger, p_betrifft, p_art, p_titel, p_text);
  end loop;
end;
$$;

/** Der gültige Vertreter einer Person oder null. */
create function private.vertreter_von(p_person uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select v.vertreter_id from public.vertretungen v
  where v.vertretene_id = p_person and v.beendet_am is null and private.heute() < v.gueltig_bis
  limit 1;
$$;

/**
 * Wirft, wenn p_person volle Rechte hat und ohne sie niemand bliebe, dessen
 * Mitgliedschaft ohne festes Ende läuft. Ein schon feststehendes Ende zählt
 * nicht mit: Sonst könnten zwei Vorstände nacheinander kündigen, und ab dem
 * 1.1. hätte niemand mehr volle Rechte.
 */
create function private.pruefe_nicht_letzte_volle_rechte(p_person uuid, p_meldung text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from private.personen_mit_vollen_rechten() v where v.person_id = p_person)
     and not exists (
       select 1 from private.personen_mit_vollen_rechten() v
       join public.mitgliedschaften m on m.id = private.mitgliedschaft_am(v.person_id)
       where v.person_id <> p_person and m.ende is null) then
    raise exception '%', p_meldung using errcode = 'check_violation';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.3 Austritt
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Die einzige Stelle, die einen Austritt abarbeitet.
 * In Paket 2: Rollen löschen, Nachricht an die Person, austritt_vollzogen_am.
 *
 * Später ergänzen hier: künftige Belegungen und Mitspielerplätze absagen
 * (Paket 5), Anmeldungen und Wartelistenplätze (Paket 7), Beitrags-
 * gemeinschaft auflösen (Paket 3).
 *
 * Der Austritt sperrt nicht, löscht keine Anmeldung, widerruft kein Mandat
 * und beendet weder Vertretungen noch die Rolle als Zahler.
 */
create function private.austritt_vollziehen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
begin
  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found or v_m.austritt_vollzogen_am is not null then
    return;
  end if;

  delete from public.rollen r where r.person_id = v_m.person_id;

  -- Nur bei frischen Austritten eine Nachricht. Liegt das Ende lange zurück
  -- (Altdaten, nachgetragenes Ende), wird still vollzogen.
  if v_m.ende >= private.heute() - 7 then
    perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'austritt', 'Mitgliedschaft beendet',
      format('Deine Mitgliedschaft endete am %s. Dein Konto bleibt: Deine Daten und deine Abrechnung erreichst du weiter.',
             to_char(v_m.ende, 'DD.MM.YYYY')));
  end if;

  update public.mitgliedschaften set austritt_vollzogen_am = now() where id = v_m.id;
end;
$$;

/** Täglich kurz nach Mitternacht: jeder Austritt, dessen letzter Tag vorbei ist. */
create function private.austritte_lauf()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     uuid;
  v_anzahl integer := 0;
begin
  for v_id in
    select m.id from public.mitgliedschaften m
    where m.ende < private.heute() and m.austritt_vollzogen_am is null
    order by m.ende
  loop
    perform private.austritt_vollziehen(v_id);
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

-- 23:10 UTC, in Berlin 0:10 oder 1:10.
select cron.schedule('austritte', '10 23 * * *', 'select private.austritte_lauf()');

-- ---------------------------------------------------------------------------
-- 7.1 Kündigung durch die Person
-- ---------------------------------------------------------------------------

/**
 * Kündigt die laufende Mitgliedschaft der betroffenen Person zum 31.12. des
 * laufenden Jahres. Minderjährige kündigen nicht selbst. Eine Frist gibt es
 * nicht (Entscheidung Lucas, 08.12.2026).
 */
create function public.kuendigen(p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_grund  text := nullif(btrim(coalesce(p_grund, '')), '');
  v_m      public.mitgliedschaften;
  v_ende   date := make_date(extract(year from private.heute())::integer, 12, 31);
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('kuendigen') then
    raise exception 'Die Kündigung reicht dein Elternteil ein.' using errcode = 'insufficient_privilege';
  end if;

  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_m from public.mitgliedschaften
   where id = private.mitgliedschaft_am(v_person) for update;
  if not found then
    raise exception 'Es gibt keine laufende Mitgliedschaft.' using errcode = 'check_violation';
  end if;

  if v_m.gekuendigt_am is not null or v_m.ende is not null then
    raise exception 'Für diese Mitgliedschaft steht das Ende schon fest.' using errcode = 'check_violation';
  end if;

  perform private.pruefe_nicht_letzte_volle_rechte(v_person,
    'Die letzte Person mit vollen Rechten kann nicht kündigen. '
    'Bitte zuerst eine weitere Person zum Vorstand oder App Admin machen.');

  begin
    update public.mitgliedschaften set
      gekuendigt_am    = now(),
      kuendigung_grund = v_grund,
      ende             = v_ende
    where id = v_m.id;
  exception when exclusion_violation then
    raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
      using errcode = 'check_violation';
  end;

  perform private.verwaltung_benachrichtigen(v_person, 'kuendigung_eingegangen', 'Kündigung eingegangen',
    format('%s hat die Mitgliedschaft zum %s gekündigt.', private.person_name(v_person),
           to_char(v_ende, 'DD.MM.YYYY')));
end;
$$;

/** Nimmt die Kündigung zurück, solange der Vorstand sie nicht bestätigt hat. */
create function public.kuendigung_zuruecknehmen()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_m      public.mitgliedschaften;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('kuendigen') then
    raise exception 'Die Kündigung nimmt dein Elternteil zurück.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_m from public.mitgliedschaften
   where id = private.mitgliedschaft_am(v_person) for update;
  if not found or v_m.gekuendigt_am is null then
    raise exception 'Es gibt keine Kündigung zum Zurücknehmen.' using errcode = 'check_violation';
  end if;

  if v_m.kuendigung_bestaetigt_am is not null then
    raise exception 'Die Kündigung ist schon bestätigt. Bitte wende dich an den Vorstand.'
      using errcode = 'check_violation';
  end if;

  begin
    update public.mitgliedschaften set
      gekuendigt_am = null, kuendigung_grund = null, ende = null
    where id = v_m.id;
  exception when exclusion_violation then
    raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
      using errcode = 'check_violation';
  end;
end;
$$;

/** Der Vorstand bestätigt eine Kündigung. Das Ende hängt nicht daran. */
create function public.kuendigung_bestaetigen(p_mitgliedschaft_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
  v_vertreter uuid;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_mitgliedschaft_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.gekuendigt_am is null then
    raise exception 'Für diese Mitgliedschaft liegt keine Kündigung vor.' using errcode = 'check_violation';
  end if;
  if v_m.kuendigung_bestaetigt_am is not null then
    raise exception 'Diese Kündigung ist schon bestätigt.' using errcode = 'check_violation';
  end if;

  update public.mitgliedschaften set
    kuendigung_bestaetigt_am  = now(),
    kuendigung_bestaetigt_von = private.handelnde_person()
  where id = v_m.id;

  perform private.benachrichtigen(v_m.person_id, v_m.person_id, 'kuendigung_bestaetigt', 'Kündigung bestätigt',
    format('Der Vorstand hat die Kündigung zum %s bestätigt.', to_char(v_m.ende, 'DD.MM.YYYY')));

  if private.ist_minderjaehrig(v_m.person_id) then
    v_vertreter := private.vertreter_von(v_m.person_id);
    if v_vertreter is not null then
      perform private.benachrichtigen(v_vertreter, v_m.person_id, 'kuendigung_bestaetigt', 'Kündigung bestätigt',
        format('Der Vorstand hat die Kündigung von %s zum %s bestätigt.',
               private.person_name(v_m.person_id), to_char(v_m.ende, 'DD.MM.YYYY')));
    end if;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.2 Beenden durch den Vorstand
-- ---------------------------------------------------------------------------

/**
 * Setzt das Ende einer Mitgliedschaft und bestätigt es zugleich (bisher
 * end_membership, archive_member). Liegt das Ende vor heute, läuft der
 * Austritt sofort.
 */
create function public.mitgliedschaft_beenden(p_id uuid, p_ende date, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich    uuid;
  v_m      public.mitgliedschaften;
  v_grund  text := nullif(btrim(coalesce(p_grund, '')), '');
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  if p_ende is null then
    raise exception 'Bitte das Ende angeben.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  select * into v_m from public.mitgliedschaften where id = p_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.person_id = v_ich then
    raise exception 'Die eigene Mitgliedschaft beendest du über die Kündigung.' using errcode = 'check_violation';
  end if;
  if v_m.austritt_vollzogen_am is not null then
    raise exception 'Der Austritt ist schon vollzogen.' using errcode = 'check_violation';
  end if;
  if p_ende < v_m.beginn then
    raise exception 'Das Ende liegt vor dem Beginn.' using errcode = 'check_violation';
  end if;

  perform private.pruefe_nicht_letzte_volle_rechte(v_m.person_id,
    'Dann hätte niemand mehr volle Rechte ohne feststehendes Ende. Bitte zuerst eine weitere Person zum Vorstand oder App Admin machen.');

  begin
    update public.mitgliedschaften m set
      ende                      = p_ende,
      kuendigung_grund          = coalesce(v_grund, m.kuendigung_grund),
      gekuendigt_am             = coalesce(m.gekuendigt_am, now()),
      kuendigung_bestaetigt_am  = coalesce(m.kuendigung_bestaetigt_am, now()),
      kuendigung_bestaetigt_von = coalesce(m.kuendigung_bestaetigt_von, v_ich)
    where m.id = p_id;
  exception when exclusion_violation then
    raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
      using errcode = 'check_violation';
  end;

  if p_ende < private.heute() then
    perform private.austritt_vollziehen(p_id);
  end if;
end;
$$;

/** Hebt Ende und Kündigung auf, solange der Austritt nicht vollzogen ist. */
create function public.mitgliedschaft_ende_aufheben(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.mitgliedschaften;
begin
  perform private.pruefe_volle_rechte();

  select * into v_m from public.mitgliedschaften where id = p_id for update;
  if not found then
    raise exception 'Diese Mitgliedschaft gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_m.austritt_vollzogen_am is not null then
    raise exception 'Der Austritt ist schon vollzogen. Ein Wiedereintritt ist eine neue Mitgliedschaft.'
      using errcode = 'check_violation';
  end if;

  begin
    update public.mitgliedschaften set
      ende = null, gekuendigt_am = null, kuendigung_grund = null,
      kuendigung_bestaetigt_am = null, kuendigung_bestaetigt_von = null
    where id = p_id;
  exception when exclusion_violation then
    raise exception 'Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.'
      using errcode = 'check_violation';
  end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7.5 Konto löschen
-- ---------------------------------------------------------------------------

/**
 * ERWEITERUNGSSTELLE. Die einzige Stelle für die Bedingungen von "Konto
 * löschen". Liefert die Hindernisse als Sätze; leer heißt: geht.
 * Paket 4 ergänzt offene Forderungen und nicht abgeschlossene Lastschriften.
 */
create function private.konto_loeschen_hindernisse(p_person uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select array_remove(array[
    case when private.hat_mitgliedschaft_ab_heute(p_person)
         then 'Die Mitgliedschaft läuft noch. Bitte zuerst kündigen.' end,
    case when exists (select 1 from public.vertretungen v
                       where v.vertreter_id = p_person and v.beendet_am is null
                         and private.heute() < v.gueltig_bis)
         then 'Du vertrittst noch jemanden.' end,
    case when exists (select 1 from public.mitgliedschaften m
                       where m.zahler_id = p_person and m.austritt_vollzogen_am is null)
         then 'Du zahlst noch für jemanden.' end,
    case when exists (select 1 from public.mitgliedsantraege a
                       where a.antragsteller_id = p_person and a.offen)
         then 'Es ist noch ein Antrag offen.' end
  ], null);
$$;

/**
 * Anonymisiert eine Person (Spezifikation 7.5). Belege bleiben, der
 * Personenbezug geht. Die Anmeldung in auth.users wird hier gelöscht: Die
 * Funktion gehört postgres, das darf es.
 *
 * Paket 4 ergänzt Bankverbindungen und Mandate.
 */
create function private.konto_loeschen_ausfuehren(p_person uuid, p_grund text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich   uuid := private.handelnde_person();
  v_konto uuid;
  v_lauf  integer;
  v_name  text;
begin
  perform pg_advisory_xact_lock(hashtext('konto_loeschen'));

  select p.auth_user_id into v_konto from public.personen p where p.id = p_person for update;

  select count(*)::integer + 1 into v_lauf from public.personen where geloescht_am is not null;
  v_name := 'Person ' || v_lauf;

  -- 1. Stammdaten.
  update public.personen set
    vorname = 'Gelöscht', nachname = v_name,
    titel = null, geschlecht = null, anrede = null, geburtsdatum = null,
    email = null, telefon = null, mobil = null,
    strasse = null, plz = null, ort = null, land = null, staatsangehoerigkeit = null,
    notfall_name = null, notfall_telefon = null, notfall_beziehung = null,
    lk = null, nuliga_id = null, ebusy_person_id = null, altdaten = null, import_hinweise = null,
    eingeladen_am = null, auth_user_id = null, zugang_pausiert_am = null,
    geloescht_am = now()
  where id = p_person;

  -- 2. Was an der Person hängt. Rollen gehen mit, auch wenn der Austritt
  -- noch nicht vollzogen war. Vertretungen: nur beendete oder abgelaufene
  -- (7.5). Eine gültige als Vertreter verhindert das Löschen; eine gültige
  -- des gelöschten Kindes bleibt, wirkt aber nicht (darf_handeln_fuer).
  delete from public.merkmale where person_id = p_person;
  delete from public.notizen where person_id = p_person;
  -- Auch Benachrichtigungen an andere, die die Person betreffen: Ihr Text
  -- nennt den Namen.
  delete from public.benachrichtigungen where empfaenger_id = p_person or betrifft_id = p_person;
  delete from public.vertretungen
   where (vertretene_id = p_person or vertreter_id = p_person)
     and (beendet_am is not null or gueltig_bis <= private.heute());
  delete from public.zustimmungen where person_id = p_person;
  delete from public.rollen where person_id = p_person;

  -- 3. Notizen, die die Person über andere geschrieben hat.
  update public.notizen set verfasst_von = null, verfasser_name = null where verfasst_von = p_person;

  -- 4. Anträge.
  update public.antragspersonen set
    vorname = 'Gelöscht', nachname = v_name,
    titel = null, geschlecht = null, anrede = null, geburtsdatum = null, email = null,
    telefon = null, mobil = null, strasse = null, plz = null, ort = null, land = null,
    hinweis = null
  where person_id = p_person;
  -- Der Kopf eines eigenen Antrags trägt die Adresse. Sie ist Pflicht und
  -- wird durch einen Platzhalter ersetzt.
  update public.mitgliedsantraege set
    email = ('geloescht-' || id::text || '@tcm.invalid')::extensions.citext,
    nachricht = null, ip_hash = null, user_agent = null
  where antragsteller_id = p_person;

  -- 6. Mitgliedschaften: Nummer, Beginn und Ende bleiben.
  update public.mitgliedschaften set
    notizen = null, altdaten = null, import_hinweise = null, kuendigung_grund = null
  where person_id = p_person;

  -- 7. Die Anmeldung.
  if v_konto is not null then
    delete from auth.users where id = v_konto;
  end if;

  -- 5. Protokoll: Zeit, Tabelle und Aktion bleiben, der Inhalt geht. Erst
  -- jetzt, damit auch die Einträge der Schritte oben leer sind.
  -- Dazu Einträge zu den Antragszeilen der Person, die entstanden, bevor
  -- die Zeile mit ihr verknüpft war (betrifft_id leer).
  update public.protokoll set aenderung = '{}'::jsonb, kennung = null
  where betrifft_id = p_person
     or (tabelle = 'antragspersonen'
         and zeile_id in (select ap.id from public.antragspersonen ap where ap.person_id = p_person));

  -- 8. Das Ereignis, mit Grund und ohne Namen.
  insert into public.protokoll
    (tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als)
  values ('personen', p_person, p_person, 'ereignis', 'konto_geloescht', '{}'::jsonb,
          case when p_grund is not null then jsonb_build_object('grund', p_grund) end,
          v_ich, private.anmeldung());
end;
$$;

/** Was einem Löschen des Kontos der betroffenen Person entgegensteht. */
create function public.konto_loeschen_pruefen()
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  return private.konto_loeschen_hindernisse(v_person);
end;
$$;

/**
 * Löscht das Konto der betroffenen Person: Erwachsene für sich, der Vertreter
 * für sein Kind. p_bestaetigung ist der Nachname.
 */
create function public.konto_loeschen(p_bestaetigung text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_p      public.personen;
  v_hindernisse text[];
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('kuendigen') then
    raise exception 'Dein Konto löscht dein Elternteil.' using errcode = 'insufficient_privilege';
  end if;

  select * into v_p from public.personen where id = v_person for update;

  if lower(btrim(coalesce(p_bestaetigung, ''))) <> lower(v_p.nachname) then
    raise exception 'Zur Bestätigung bitte den Nachnamen eingeben.' using errcode = 'invalid_parameter_value';
  end if;

  v_hindernisse := private.konto_loeschen_hindernisse(v_person);
  if cardinality(v_hindernisse) > 0 then
    raise exception '%', array_to_string(v_hindernisse, ' ') using errcode = 'check_violation';
  end if;

  perform private.konto_loeschen_ausfuehren(v_person,
    case when v_person = private.handelnde_person() then 'selbst' else 'vertreter' end);
end;
$$;

/** Die Verwaltung löscht ein Konto (bisher anonymize_member, delete_member). */
create function public.konto_loeschen_verwaltung(p_person_id uuid, p_grund text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_p     public.personen;
  v_grund text := nullif(btrim(coalesce(p_grund, '')), '');
  v_hindernisse text[];
begin
  perform private.pruefe_volle_rechte();

  if char_length(v_grund) > 500 then
    raise exception 'Der Grund darf höchstens 500 Zeichen lang sein.' using errcode = 'invalid_parameter_value';
  end if;

  if p_person_id = private.handelnde_person() then
    raise exception 'Das eigene Konto löschst du nicht über die Verwaltung.' using errcode = 'check_violation';
  end if;

  select * into v_p from public.personen where id = p_person_id for update;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;
  if v_p.geloescht_am is not null then
    raise exception 'Dieses Konto ist schon gelöscht.' using errcode = 'check_violation';
  end if;

  v_hindernisse := private.konto_loeschen_hindernisse(p_person_id);
  if cardinality(v_hindernisse) > 0 then
    raise exception '%', array_to_string(v_hindernisse, ' ') using errcode = 'check_violation';
  end if;

  perform private.konto_loeschen_ausfuehren(p_person_id, coalesce(v_grund, 'verwaltung'));
end;
$$;

/**
 * Monatlich: erinnert die Verwaltung an Konten, die nach dem Austritt lange
 * nicht benutzt wurden. Von selbst wird nichts gelöscht.
 */
create function private.konto_erinnerung_lauf()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_monate integer := private.einstellung_zahl('konto.erinnerung_monate', 12);
  v_grenze timestamptz := now() - make_interval(months => v_monate);
  v_p      record;
  v_anzahl integer := 0;
begin
  for v_p in
    select p.id
    from public.personen p
    left join auth.users u on u.id = p.auth_user_id
    where p.geloescht_am is null
      and p.loesch_erinnerung_am is null
      and not private.hat_mitgliedschaft_ab_heute(p.id)
      -- Der letzte Austritt liegt lange zurück. Wer nie Mitglied war (ein
      -- Elternteil), hat keinen Austritt und wird nicht gemeldet.
      and (select max(m.ende) from public.mitgliedschaften m where m.person_id = p.id) < v_grenze::date
      and (u.last_sign_in_at is null or u.last_sign_in_at < v_grenze)
      and not exists (select 1 from public.vertretungen v
                       where v.vertreter_id = p.id and v.beendet_am is null
                         and private.heute() < v.gueltig_bis)
      and not exists (select 1 from public.mitgliedschaften m
                       where m.zahler_id = p.id and m.austritt_vollzogen_am is null)
  loop
    perform private.verwaltung_benachrichtigen(v_p.id, 'konto_ungenutzt', 'Ungenutztes Konto',
      format('%s ist seit über %s Monaten ausgetreten und hat sich so lange nicht angemeldet. Das Konto kann gelöscht werden.',
             private.person_name(v_p.id), v_monate));
    update public.personen set loesch_erinnerung_am = now() where id = v_p.id;
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end;
$$;

-- Am 1. jedes Monats um 6:00 UTC.
select cron.schedule('konto-erinnerung', '0 6 1 * *', 'select private.konto_erinnerung_lauf()');

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.kuendigen(text) from public, anon, authenticated;
revoke execute on function public.kuendigung_zuruecknehmen() from public, anon, authenticated;
revoke execute on function public.kuendigung_bestaetigen(uuid) from public, anon, authenticated;
revoke execute on function public.mitgliedschaft_beenden(uuid, date, text) from public, anon, authenticated;
revoke execute on function public.mitgliedschaft_ende_aufheben(uuid) from public, anon, authenticated;
revoke execute on function public.konto_loeschen_pruefen() from public, anon, authenticated;
revoke execute on function public.konto_loeschen(text) from public, anon, authenticated;
revoke execute on function public.konto_loeschen_verwaltung(uuid, text) from public, anon, authenticated;

-- Was Policies aufrufen (aus Paket 1, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.kuendigen(text) to authenticated;
grant execute on function public.kuendigung_zuruecknehmen() to authenticated;
grant execute on function public.kuendigung_bestaetigen(uuid) to authenticated;
grant execute on function public.mitgliedschaft_beenden(uuid, date, text) to authenticated;
grant execute on function public.mitgliedschaft_ende_aufheben(uuid) to authenticated;
grant execute on function public.konto_loeschen_pruefen() to authenticated;
grant execute on function public.konto_loeschen(text) to authenticated;
grant execute on function public.konto_loeschen_verwaltung(uuid, text) to authenticated;
