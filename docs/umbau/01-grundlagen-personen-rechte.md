# Umbau, Teil 1: Grundlagen, Personen und Rechte

Stand: 08.12.2026 · Status: **Entwurf.** Fachliche Grundlage ist `docs/datenmodell-zielbild.md`. Dieses Dokument sagt, wie Arbeitspaket 1 gebaut wird. Was hier nicht steht, wird nicht mitgebaut; fällt etwas auf, kommt es als Frage in den PR.

Wer umsetzt, liest zuerst: `CLAUDE.md`, `supabase/CLAUDE.md`, das Zielbild, dann dieses Dokument.

## 1. Regeln für den ganzen Umbau

### 1.1 Branch und Ablauf

- Basis ist der Branch `umbau`. Jedes Arbeitspaket ist ein Branch `feature/umbau-<nr>-<thema>` und ein PR nach `umbau`. (Ein Name `umbau/…` geht nicht, weil es den Branch `umbau` gibt.)
- Es läuft immer nur ein Paket der Phase 1, weil es die lokale Datenbank nur einmal gibt.
- Kein Merge, kein Push nach `main` oder `production`, kein Schreibzugriff auf Dev oder Prod. Die Grenzen aus `CLAUDE.md` gelten unverändert.
- Für den Umbau gelten zwei Ausnahmen (Zielbild, „Abweichung von den Projektregeln“): Das Schema muss nicht abwärtskompatibel sein, und die bestehenden Migrationen werden ersetzt.

### 1.2 Dateien

| Was | Wo |
|---|---|
| Neue Migrationen | `supabase/migrations/<Zeitstempel>_<bereich>.sql`, eine Datei je Bereich. Zeitstempel ab `20270101000000`, aufsteigend in Schritten von 100. |
| Alte Migrationen | werden in Paket 1 gelöscht. Sie bleiben in der Git-Geschichte (`main`). |
| Alte pgTAP-Dateien | wandern in Paket 1 nach `supabase/tests/alt/` und laufen dort nicht. Jedes Paket holt seine Dateien übersetzt zurück. |
| Alter Seed | wandert nach `supabase/tests/alt/seed.sql`. Der neue `seed.sql` wächst je Paket. |
| Liste aller alten Funktionen | `docs/umbau/funktionen.md`. Jedes Paket trägt dort ein, was aus seinen Funktionen wurde. |

### 1.3 Schema

- **Schemas:** `public` für Tabellen und RPCs, `private` für Hilfsfunktionen, `tests` für pgTAP.
- **Schlüssel:** `id uuid primary key default gen_random_uuid()`.
- **Zeit:** `angelegt_am timestamptz not null default now()`. Tabellen, deren Zeilen sich ändern, haben `geaendert_am` mit Trigger. Der Verein rechnet in `Europe/Berlin`; „heute“ liefert `private.heute()`.
- **Verweise:** Fremdschlüssel heißen `<gegenstand>_id`. Wer etwas getan hat, heißt `<verb>_von` und verweist auf `personen` mit `on delete set null`.
- **Aufzählungen** sind Postgres-Enums mit deutschen Werten in Kleinbuchstaben, Umlaute ausgeschrieben.
- **Texte** haben eine Längenprüfung, Pflichttexte zusätzlich `btrim(...) <> ''`.
- **Geld** in Cent als `integer`, Spalte `betrag_cent`.

### 1.4 Rechte

- Jede Tabelle hat RLS. `anon` und `authenticated` bekommen keine automatischen Rechte.
- **Clients schreiben in keine Tabelle.** `authenticated` bekommt nie `insert`, `update` oder `delete`, nur `select` auf die Spalten, die eine Policy freigibt. Geschrieben wird über RPCs.
- RPCs sind `security definer` mit `set search_path = ''`, voll qualifizierten Namen und einer Rechteprüfung in der ersten Anweisung. `execute` wird gezielt vergeben, allen anderen entzogen.
- Wer handelt und für wen, kommt ausschließlich aus den Funktionen in Abschnitt 3. Keine RPC liest `auth.uid()` selbst.

### 1.5 RPCs

- **Namen:** `<gegenstand>_<verb>`, zum Beispiel `person_aendern`. Lesen für die betroffene Person: `mein_…` oder `meine_…`. Listen der Verwaltung: `…_uebersicht`.
- **Parameter:** `p_…`. Rückgabe wie heute als `table (...)` oder `jsonb`; Spalten der Rückgabe sind deutsch.
- **Fehler:** `raise exception` mit einem deutschen Satz für die Oberfläche und einem dieser Codes:

| Fall | `errcode` |
|---|---|
| nicht angemeldet, nicht berechtigt | `insufficient_privilege` |
| gibt es nicht | `no_data_found` |
| Eingabe ungültig | `invalid_parameter_value` |
| Regel verletzt (Zustand lässt es nicht zu) | `check_violation` |
| gibt es schon | `unique_violation` |

### 1.6 Tests

- Jede RPC hat mindestens: den Normalfall, einen abgelehnten Fall der Regel, „unangemeldet wird abgewiesen“ und „eine fremde Person wird abgewiesen“.
- Jede Tabelle hat einen Test, dass `authenticated` nicht direkt schreiben kann und nur die eigenen Zeilen liest.
- Übernommene Tests behalten ihre Erwartungen. Wird eine Erwartung geändert, steht im PR, welche und warum.

## 2. Tabellen in Paket 1

### 2.1 Grundlagen

Diese drei Tabellen braucht jeder Bereich. Sie werden hier angelegt, ihre übrigen RPCs kommen im Paket „Übriges“.

**`einstellungen`** (bisher `settings`): `schluessel text pk`, `wert jsonb`, `art text`, `bezeichnung text`, `beschreibung text`, `geaendert_am`, `geaendert_von`. Lesen: Mitglieder und Theke. Schreiben: nur über RPC mit vollen Rechten. In Paket 1 entsteht nur der Schlüssel `minderjaehrige.erlaubt` (Abschnitt 3.4).

**`protokoll`** (bisher `change_log`): `id bigint identity pk`, `tabelle text`, `zeile_id uuid`, `betrifft_id uuid` (Person), `aktion text`, `aenderung jsonb`, `ereignis text`, `kennung jsonb`, `gehandelt_von uuid` (Person), `gehandelt_als uuid` (auth), `geaendert_am`. Der Trigger `private.protokollieren()` ersetzt `private.log_change()` und trägt `gehandelt_von` aus `private.handelnde_person()` und `betrifft_id` aus der Zeile ein. Lesen: nur volle Rechte.

**`benachrichtigungen`** (bisher `notifications`): `id`, `empfaenger_id` (Person), **`betrifft_id`** (Person), `art text`, `titel`, `text`, `gelesen_am`, `gemailt_am`, `gepusht_am`, `mail_verworfen_am`, `push_verworfen_am`, `angelegt_am`. Die Verweise auf Belegung und Veranstaltung kommen in deren Paketen dazu. Angelegt wird nur über `private.benachrichtigen(p_empfaenger, p_betrifft, p_art, p_titel, p_text)`. Lesen: der Empfänger.

### 2.2 `personen` (bisher `members`)

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | `id` | |
| `auth_user_id` | uuid, eindeutig | `auth_user_id` | **darf leer sein** (Kind ohne Zugang) |
| `vorname`, `nachname` | text, Pflicht | `first_name`, `last_name` | |
| `titel` | text | `title` | |
| `geschlecht` | enum `geschlecht` (weiblich, maennlich, divers) | `gender` | |
| `anrede` | enum `anrede` (frau, herr, keine) | `salutation` | |
| `geburtsdatum` | date | `birthday` | nicht in der Zukunft |
| `email` | citext, eindeutig wenn gesetzt | `email` | **darf leer sein**; Pflicht, wenn `auth_user_id` gesetzt ist |
| `telefon`, `mobil` | text | `phone`, `mobile` | |
| `strasse`, `plz`, `ort`, `land` | text | `street`, `postcode`, `city`, `country_code` | |
| `staatsangehoerigkeit` | text | `nationality_code` | zwei Großbuchstaben |
| `notfall_name`, `notfall_telefon`, `notfall_beziehung` | text | `emergency_contact_*` | |
| `lk` | text | `tennis_lk` | |
| `nuliga_id` | text, eindeutig wenn gesetzt | `nuliga_id` | |
| `eingeladen_am` | timestamptz | `invited_at` | |
| `onboarding_stammdaten_am`, `onboarding_abgeschlossen_am` | timestamptz | `onboarding_*` | Vorgabe leer, nicht mehr `now()` |
| `gesperrt_am`, `gesperrt_von` | timestamptz, uuid | `login_disabled_at`, Status `archived` | Sperre durch den Vorstand |
| `zugang_pausiert_am` | timestamptz | neu | Elternteil sperrt den Zugang des Kindes (Paket 2) |
| `geloescht_am` | timestamptz | neu | gesetzt durch „Konto löschen“ (Paket 2) |
| `ebusy_person_id`, `herkunft`, `importiert_am`, `import_hinweise`, `altdaten` | wie bisher | `ebusy_person_id`, `source`, `imported_at`, `import_notes`, `legacy_data` | `herkunft`: enum (app, ebusy) |
| `angelegt_am`, `geaendert_am` | timestamptz | `created_at`, `updated_at` | |

**Entfällt:** `status`, `notes` (ersetzt durch Notizen), `playing_right*` (wandert zur Mitgliedschaft), `team_id`, `is_team_captain`, `team_phone_visible`, `guardian_*` (ersetzt durch Vertretung), `is_trainer` (siehe 2.4).

**Prüfregeln:** die heutigen Längen- und Formatregeln, übersetzt. Neu: `auth_user_id is null or email is not null`. Die heutigen Regeln `members_email_pflicht` und `members_login_pflicht` entfallen.

### 2.3 `mitgliedschaften` (bisher `memberships`)

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | | |
| `person_id` | uuid, Pflicht, `on delete restrict` | `member_id` | |
| `nummer` | text, eindeutig | `number` | |
| `beginn` | date, Pflicht | `started_on` | |
| `ende` | date | `ended_on` | letzter Tag der Mitgliedschaft |
| `gekuendigt_am` | timestamptz | `cancellation_date` | Kündigung eingegangen |
| `kuendigung_grund` | text | `cancellation_reason` | |
| `kuendigung_bestaetigt_am`, `kuendigung_bestaetigt_von` | timestamptz, uuid | neu | |
| `spielrecht` | enum `spielrecht` (keins, eigener_verein, zweitverein) | `members.playing_right` | |
| `spielrecht_seit` | date | `members.playing_right_since` | |
| `schluessel` | boolean, Vorgabe false | neu | Logik in Paket 3 |
| `pfand_erledigt_am` | timestamptz | neu | Hinweis abgehakt (Paket 3) |
| `zahler_id` | uuid → personen | neu | leer: zahlt selbst. `zahler_id <> person_id` |
| `beitragsgemeinschaft_id` | uuid | neu | Fremdschlüssel kommt in Paket 3 |
| `ebusy_id`, `herkunft`, `importiert_am`, `import_hinweise`, `altdaten`, `notizen` | wie bisher | | |
| `angelegt_am`, `geaendert_am` | | | |

**Kein Stand.** Die Spalte `status` entfällt. Eine Mitgliedschaft **läuft** an einem Tag, wenn `beginn <= tag and (ende is null or ende >= tag)`.

**Regeln:**
- `ende is null or ende >= beginn`.
- Je Person überschneiden sich keine zwei Mitgliedschaften: `exclude using gist (person_id with =, daterange(beginn, coalesce(ende, 'infinity'), '[]') with &&)`.
- `private.naechste_mitgliedsnummer()` wie heute `next_membership_number`.

### 2.4 `rollen` (bisher `member_roles`)

`person_id`, `rolle` (enum `rolle`: `vorstand`, `app_admin`, `platzwart`), `erteilt_am`, `erteilt_von`. Primärschlüssel (`person_id`, `rolle`).

- Die Rolle `member` entfällt. Mitglied ist, wer eine laufende Mitgliedschaft hat.
- Zuordnung: `board` → `vorstand`, `admin` → `app_admin`, `groundskeeper` → `platzwart`.
- Die Regel „die letzte Person mit vollen Rechten kann sie nicht verlieren“ bleibt (`private.aktive_admins_ohne`). Wer volle Rechte ausüben kann, bestimmt `private.personen_mit_vollen_rechten()`: Rolle, Anmeldung, nicht gesperrt, pausiert oder gelöscht, laufende Mitgliedschaft.
- **Trainer:** Das Feld `is_trainer` entfällt ersatzlos; es war bei niemandem gesetzt und hat nichts gesteuert. Bekommen Trainer später eigene Rechte, ist das eine weitere Rolle `trainer` in dieser Tabelle, kein Feld an der Person. Die Beitragsart „Trainer“ regelt nur den Beitrag und ist davon unabhängig. Ein Trainer ohne Mitgliedschaft bräuchte dann eine Ausnahme in `hat_rolle`, die sonst eine laufende Mitgliedschaft verlangt; das wird entschieden, wenn die Rolle kommt.

### 2.5 `vertretungen` (neu)

| Spalte | Typ | Anmerkung |
|---|---|---|
| `id` | uuid pk | |
| `vertreter_id` | uuid → personen, Pflicht | |
| `vertretene_id` | uuid → personen, Pflicht | `<> vertreter_id` |
| `art` | enum `vertretungsart` (erziehungsberechtigt) | |
| `gueltig_bis` | date, Pflicht | 18. Geburtstag der vertretenen Person. Ein Trigger führt ihn nach, wenn sich das Geburtsdatum ändert. |
| `beendet_am`, `beendet_von` | timestamptz, uuid | vorzeitiges Ende durch den Vorstand |
| `angelegt_am`, `angelegt_von` | | |

- **Gültig** ist eine Vertretung, wenn `beendet_am is null and private.heute() < gueltig_bis`.
- Je vertretener Person höchstens eine nicht beendete: eindeutiger Teilindex auf `vertretene_id where beendet_am is null`.
- Paket 1 legt die Tabelle an und nutzt sie in den Rechten. Anlegen, Wechseln und die Abläufe um den 18. Geburtstag kommen in Paket 2.

## 3. Rechte-Kern

Alle Funktionen liegen in `private`, sind `stable`, `security definer` und haben `search_path = ''`. Sie ersetzen `current_member_id`, `is_member`, `is_admin`, `has_role`, `has_full_rights`, `hat_zugang` und `can_view_member`.

### 3.1 Wer handelt, für wen

| Funktion | Ergebnis |
|---|---|
| `handelnde_person()` → uuid | Die Person zu `auth.uid()`, sofern nicht gesperrt, nicht pausiert und nicht gelöscht. Sonst `null`. |
| `betroffene_person()` → uuid | Für wen gehandelt wird, siehe unten. |
| `darf_handeln_fuer(p_person uuid)` → boolean | `p_person = handelnde_person()` oder es gibt eine gültige Vertretung von der handelnden zur genannten Person. Für eine gelöschte Person (`geloescht_am`) immer `false`; eine gesperrte bleibt vertretbar, damit der Elternteil ihre Daten sehen und pflegen kann (Lucas, 08.12.2026). |
| `pruefe_darf_handeln_fuer(p_person uuid)` | wirft `insufficient_privilege`, wenn nicht. |

**`betroffene_person()`** liest den Kopf `x-tcm-person` der Anfrage:

```sql
nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-tcm-person'
```

- Kein Kopf: die handelnde Person.
- Kopf mit einer Person, für die die handelnde Person handeln darf: diese Person.
- Kopf mit irgendetwas anderem (fremde Person, keine UUID): **Ausnahme** `insufficient_privilege`. Es gibt keinen stillen Rückfall auf die eigene Person.

Die Clients setzen den Kopf, wenn im Umschalter ein Kind gewählt ist. Dass PostgREST die Köpfe so bereitstellt, belegt Paket 1 mit einem pgTAP-Test (`set_config('request.headers', ...)`) und einem Aufruf über die lokale API; schlägt das fehl, wird nicht ausgewichen, sondern im PR berichtet.

### 3.2 Mitglied und Rollen

| Funktion | Ergebnis |
|---|---|
| `mitgliedschaft_am(p_person uuid, p_tag date default private.heute())` → uuid | die an diesem Tag laufende Mitgliedschaft oder `null` |
| `ist_mitglied(p_person uuid default private.betroffene_person())` → boolean | laufende Mitgliedschaft **und** `onboarding_abgeschlossen_am is not null` **und** nicht gesperrt (`gesperrt_am is null`). Die Sperre legt die Person im Verein still, auch wenn ein Elternteil für sie handelt; die Mitgliedschaft läuft weiter. `zugang_pausiert_am` zählt hier nicht (Lucas, 08.12.2026). |
| `pruefe_mitglied()` | wirft, wenn die betroffene Person kein Mitglied ist. Vor jeder Aktion im Verein (buchen, Getränke, anmelden). |
| `hat_rolle(p_rolle public.rolle)` → boolean | Die **handelnde** Person hat die Rolle und eine laufende Mitgliedschaft. |
| `hat_volle_rechte()` → boolean | `hat_rolle('vorstand') or hat_rolle('app_admin')` |
| `pruefe_volle_rechte()` | wirft, wenn nicht |
| `ist_theke()` → boolean | wie heute `is_kiosk` |

Weil `hat_rolle` die laufende Mitgliedschaft verlangt, enden die Rechte eines ausgetretenen Vorstands am Tag nach dem Austritt von selbst, ohne Cron. Rollen prüft immer die handelnde Person, nie die betroffene: Ein Vorstand, der für sein Kind handelt, bleibt Vorstand; ein Kind erbt keine Rolle.

### 3.3 Zahler

| Funktion | Ergebnis |
|---|---|
| `zahler_von(p_person uuid)` → uuid | `zahler_id` der laufenden, sonst der letzten Mitgliedschaft; ist er leer, die Person selbst |
| `sieht_abrechnung_von(p_person uuid)` → boolean | `darf_handeln_fuer(p_person)` oder `zahler_von(p_person) = handelnde_person()` |

Paket 1 legt beide an. Genutzt werden sie ab Paket 4.

### 3.4 Minderjährige

| Funktion | Ergebnis |
|---|---|
| `ist_minderjaehrig(p_person uuid)` → boolean | Geburtsdatum bekannt und 18. Geburtstag liegt nach heute |
| `darf_selbst(p_funktion text)` → boolean | `true`, außer die handelnde Person ist minderjährig, handelt für sich selbst, und `p_funktion` steht nicht in der Einstellung |

Die Einstellung `minderjaehrige.erlaubt` ist eine Liste von Schlüsseln. Startwert: `["plaetze_buchen", "getraenke", "veranstaltungen"]`. Nicht enthalten und damit Minderjährigen selbst verwehrt: `daten_aendern`, `bank`, `einwilligungen`, `kuendigen`. Jede betroffene RPC ruft `darf_selbst('<schlüssel>')` auf.

## 4. RPCs in Paket 1

`execute` für `authenticated`, sofern nichts anderes dasteht.

### 4.1 Für die Person

| RPC | Zweck | Ersetzt |
|---|---|---|
| `ich()` → jsonb | Handelnde Person, ihre Rollen, ob sie Mitglied ist, Stand des Onboardings, und die Liste der Personen, für die sie handeln darf oder zahlt (je Person: id, Name, minderjährig, Mitglied, Art: selbst, vertretung, zahler). Grundlage des Umschalters. | `ich`, `mein_zugang`, `am_i_admin` |
| `mein_profil()` → jsonb | Stammdaten und laufende oder letzte Mitgliedschaft der **betroffenen** Person | `mein_profil` |
| `person_aendern(p_aenderung jsonb)` | Ändert Stammdaten der betroffenen Person. Erlaubte Schlüssel: alle Stammdaten aus 2.2 außer `email`, `auth_user_id` und den technischen Spalten. Unbekannte Schlüssel werden abgewiesen. Verlangt `darf_selbst('daten_aendern')`. Ändert sich das Geburtsdatum: Eintrag im Protokoll mit Ereignis `geburtsdatum_geaendert` und Benachrichtigung an alle, die volle Rechte ausüben können (`personen_mit_vollen_rechten`), außer der Person, die geändert hat; der Eintrag im Protokoll entsteht immer (Lucas, 08.12.2026). Ein späteres Geburtsdatum kann eine Vertretung auch verlängern; das ist gewollt, die Meldung an den Vorstand ist die Kontrolle (Lucas, 08.12.2026). | `save_my_profile`, `save_my_notfallkontakt`, `save_my_tennis`, Trigger `guard_member_self_update` |
| `verzeichnis(p_suche text default null)` → table (id, vorname, nachname) | Alle Personen mit laufender Mitgliedschaft, auch ohne Zugang. Gesperrte und gelöschte Personen stehen nicht darin; die Verwaltung findet sie über `personen_uebersicht` (Filter `gesperrt`) (Lucas, 08.12.2026). Aufrufen dürfen Mitglieder und die Theke. | `member_directory` |

Die E-Mail-Adresse ändert die Person über Supabase Auth (Zielbild, „Eigene Daten ändern“). Der Trigger `private.email_uebernehmen()` auf `auth.users` schreibt eine bestätigte neue Adresse nach `personen.email`. Sonst schreibt nichts in diese Spalte außer der Verwaltung (4.2) und dem Antrag (Paket 2). Die Einstellung in `supabase/config.toml` dazu gehört nicht zu Paket 1.

### 4.2 Für die Verwaltung (volle Rechte)

| RPC | Zweck | Ersetzt |
|---|---|---|
| `personen_uebersicht(p_filter text, p_suche text, p_limit integer)` | Liste mit Mitgliedsstand. Filter: `mitglieder`, `ausgetreten`, `ohne_mitgliedschaft`, `gesperrt`, `alle` | `member_overview` |
| `person_akte(p_person_id uuid)` → jsonb | Person, Mitgliedschaften, Rollen, Vertretungen | direkte Tabellenzugriffe des Webs |
| `person_anlegen(p_daten jsonb, p_mitgliedschaft jsonb default null)` → uuid | Legt eine Person an, auf Wunsch mit Mitgliedschaft (Nummer, Beginn). Beitragsarten kommen in Paket 3 dazu. | `create_member` |
| `person_aendern_verwaltung(p_person_id uuid, p_aenderung jsonb)` | wie `person_aendern`, zusätzlich `email` | `update_member` |
| `person_sperren(p_person_id uuid, p_gesperrt boolean)` | setzt oder löscht `gesperrt_am`. Nicht für sich selbst. | `set_login_disabled`, `archive_member` (nur die Sperre) |
| `mitgliedschaft_aendern(p_id uuid, p_aenderung jsonb)` | Nummer, Beginn, Spielrecht, Notizen | `update_membership` |
| `rolle_setzen(p_person_id uuid, p_rolle public.rolle, p_erteilt boolean)` | | `set_member_role` |

### 4.3 Für die Edge Function `member-login` (nur `service_role`)

| RPC | Ersetzt |
|---|---|
| `anmeldung_verknuepfen(p_person_id uuid, p_auth_user_id uuid)` | `link_auth_user` |
| `person_fuer_anmeldung(p_person_id uuid)` | `member_for_login_admin` |
| `anmeldung_stand(p_person_id uuid)` | `member_login_state` |

Die Edge Function selbst zieht in Phase 2 um.

### 4.4 Nicht in Paket 1

Antrag, Onboarding, Einwilligungen, Vertretung anlegen, Zugang für Kinder, 18. Geburtstag, Kündigung, Wiedereintritt, „Konto löschen“, Merkmale und Notizen kommen in Paket 2. Schlüsselpfand und Beitragsarten in Paket 3.

## 5. Sichtbarkeit der Tabellen

| Tabelle | `select` für `authenticated` | Zeilen |
|---|---|---|
| `personen` | alle Spalten außer `import_hinweise`, `altdaten` | `darf_handeln_fuer(id)` oder `hat_volle_rechte()` |
| `mitgliedschaften` | alle außer `notizen`, `import_hinweise`, `altdaten` | `darf_handeln_fuer(person_id)` oder `hat_volle_rechte()` |
| `rollen` | alle | eigene, oder `ist_mitglied()` (wie heute: Mitglieder sehen, wer Vorstand ist) |
| `vertretungen` | alle | `vertreter_id` oder `vertretene_id` ist die handelnde Person, oder `hat_volle_rechte()` |
| `einstellungen` | alle | `ist_mitglied()` oder `ist_theke()` |
| `benachrichtigungen` | alle | `empfaenger_id = handelnde_person()` |
| `protokoll` | alle | `hat_volle_rechte()` |

Andere Mitglieder sehen von einer Person nur, was `verzeichnis` liefert. Das gilt auch für den Platzwart: Seine Rolle gibt ihm keine Personendaten. Wer welche Rolle hat, sehen alle Mitglieder, wie heute. Beides hat Lucas am 08.12.2026 bestätigt.

## 6. Tests

**Zurückholen aus `supabase/tests/alt/`** (übersetzen, Erwartungen behalten, soweit die Regel bleibt):

| Datei | Was davon |
|---|---|
| `01_constraints.sql`, `02_rls.sql` | die Teile zu `members`, `memberships`, `member_roles`, `settings` |
| `04_mitglieder.sql`, `18_rollen.sql` | ganz, ohne Mannschaften und ohne Beiträge |
| `22_email_pflicht.sql` | entfällt bis auf „mit Zugang ist die E-Mail-Adresse Pflicht“ |
| `29_zugang_ausgeschiedene.sql` | **neu schreiben:** Die Regel hat sich geändert (Zielbild, „Wenn die Mitgliedschaft endet“) |
| `40_mein_zugang.sql`, `38_verwaltungsprotokoll.sql` | die Teile zu Personen und Rollen |

Was aus einer Datei noch nicht zurückgeholt ist, bleibt in `alt/`. Eine Datei wird dort erst gelöscht, wenn alles aus ihr übernommen oder bewusst gestrichen ist; der PR nennt das Gestrichene.

**Neu, Pflicht für die Abnahme:**

1. `betroffene_person()`: ohne Kopf die eigene Person; mit Kopf des eigenen Kindes das Kind; mit Kopf einer fremden Person eine Ausnahme; mit Unsinn eine Ausnahme.
2. Vertretung: gültig bis zum Tag vor dem 18. Geburtstag, ab dem Geburtstag nicht mehr; beendet durch den Vorstand sofort nicht mehr; Änderung des Geburtsdatums führt `gueltig_bis` nach.
3. `ist_mitglied`: vor dem Beginn nein, am letzten Tag ja, am Tag danach nein, ohne abgeschlossenes Onboarding nein.
4. `hat_rolle`: endet mit der Mitgliedschaft; gilt für die handelnde Person auch dann, wenn sie für ihr Kind handelt; ein gesperrter Vorstand hat keine Rechte.
5. `person_aendern`: Erwachsener ändert sich selbst; Elternteil ändert sein Kind; Kind ändert sich selbst nicht; fremde Person wird abgewiesen; unbekannter Schlüssel wird abgewiesen; Geburtsdatum erzeugt Protokoll und Benachrichtigung.
6. Kein direkter Schreibzugriff: `insert`, `update`, `delete` als `authenticated` auf jede der sieben Tabellen scheitert.
7. Überschneidende Mitgliedschaften derselben Person werden abgewiesen; ein Wiedereintritt nach dem Ende geht.
8. Ein Kind ohne `auth_user_id` und ohne E-Mail-Adresse lässt sich anlegen und erscheint im `verzeichnis`.

## 7. Auftrag für Paket 1

In dieser Reihenfolge:

1. Branch `feature/umbau-01-personen-rechte` von `origin/umbau`.
2. **Aufräumen:** alle Dateien unter `supabase/migrations/` löschen; `supabase/tests/*.sql` außer `99_runtests.sql` nach `supabase/tests/alt/` verschieben; `supabase/seed.sql` nach `supabase/tests/alt/seed.sql`. `99_runtests.sql` so anpassen, dass `alt/` nicht läuft.
3. **`scripts/ci-lokal.sh`** auf Phase 1 stellen: Prüfung der Migrationsnamen, `db:reset`, pgTAP. Typecheck, Lint, Vitest, Deno-Tests und `next build` bleiben im Skript, laufen aber nur, wenn die Umgebungsvariable `UMBAU_PHASE` mindestens `2` ist. Vorgabe ist `1`. Die Prüfung „`database.types.ts` passt zu den Migrationen“ ruht bis Phase 2.
4. **Migrationen:** `20270101000100_grundlagen.sql` (Erweiterungen, Enums, `private.heute()`, `einstellungen`, `protokoll` mit Trigger, `benachrichtigungen` mit `private.benachrichtigen`), `20270101000200_personen.sql` (Tabellen aus 2.2 bis 2.5), `20270101000300_rechte.sql` (Abschnitt 3 und 5), `20270101000400_personen_rpcs.sql` (Abschnitt 4).
5. **Seed:** ein Vorstand, ein App Admin, ein Platzwart, drei erwachsene Mitglieder, ein Elternteil ohne Mitgliedschaft mit zwei Kindern (eines mit, eines ohne Zugang), ein ausgetretenes Mitglied, eine gesperrte Person. Adressen enden auf `@tcm.local`, Passwort wie im alten Seed.
6. **Tests** nach Abschnitt 6.
7. **`docs/umbau/funktionen.md`:** für jede Funktion, die Paket 1 ersetzt oder streicht, die Spalte „neu“ füllen.
8. `pnpm db:reset && pnpm db:test` grün, dann PR nach `umbau` nach der Vorlage. Im PR steht, was aus `alt/` gestrichen wurde, und jede Abweichung von diesem Dokument mit Begründung.

**Nicht anfassen:** `apps/`, `packages/`, `supabase/functions/`, `supabase/config.toml`, `.github/`, `deploy/`. Web und Apps bauen in Phase 1 nicht; das ist gewollt.

**Wenn etwas unklar ist:** nicht raten. Die Frage in den PR schreiben und mit dem weitermachen, was nicht davon abhängt.

## 8. Abnahme

- `pnpm db:reset` läuft ohne Fehler durch, `pnpm db:test` ist grün.
- Alle acht Pflichtpunkte aus Abschnitt 6 sind als Tests vorhanden.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated` (der lesende Helfer `migrations-pruefer` prüft das).
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.
- Kein englischer Bezeichner in den neuen Migrationen, außer den in der Benennung erlaubten.
