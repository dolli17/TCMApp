# Umbau, Teil 5: Belegungen

Stand: zur Umsetzung, 08.12.2026. Grundlage: `docs/datenmodell-zielbild.md` („Umbenennung der übrigen Tabellen“), Teile 1 bis 4.

Dieser Bereich wird umbenannt und aufgeräumt. Die Regeln bleiben, wie sie auf `main` gelten. Wo dieser Text nichts anderes sagt, gilt die alte Regel mit dem alten Wortlaut der Meldung. Der alte Stand steht in den Migrationen auf `origin/main` und in `supabase/tests/alt/`.

## 1. Umfang und Grenzen

**Im Paket:** Plätze, Belegungsarten, Buchungen, Mitspieler und Gäste, „Mitspieler gesucht“ mit Filter, Sperrungen, Serien, Umsetzen, Gastgebühr, die Folgen des Austritts für Buchungen.

**Nicht im Paket:**

- Versand von Mail und Push, die Einstellungen `benachrichtigungen.*` und die RPC zum Ändern einer Einstellung (Paket 8).
- Die Theke (Paket 8). `buchungsregeln()` fragt schon `private.ist_theke()`.
- `packages/`, `apps/`, `tools/` (Phasen 2 bis 5).

**Neu durch das Modell, nicht durch dieses Paket:**

- Gehandelt wird für die **betroffene Person** (`private.betroffene_person()`, Teil 1). Ein Elternteil bucht über den Umschalter für sein Kind. Bucher ist dann das Kind.
- „Mitglied“ heißt `private.ist_mitglied()`: laufende Mitgliedschaft, Onboarding abgeschlossen, nicht gesperrt.
- Eine Gastgebühr ist eine Forderung nach Teil 4. Sie hat keinen Stand; „entfällt“ heißt immer Storno.

## 2. Tabellen

Für alle gilt wie in den Teilen 1 bis 4: RLS an, kein Schreibrecht für `authenticated`, Schreiben nur über RPCs (`security definer`, `set search_path = ''`), Protokoll-Trigger, Längen-Checks für jeden Freitext.

Neue Typen:

| Typ | Werte |
|---|---|
| `belegungssorte` | `buchung`, `sperrung` |

### 2.1 `plaetze` (bisher `courts`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `name` | text | `name` | Pflicht, eindeutig ohne Groß- und Kleinschreibung, höchstens 100 Zeichen |
| `kurzname` | text | `short_name` | Pflicht, höchstens 20 Zeichen |
| `zusatz` | text | `subline` | höchstens 100 Zeichen |
| `position` | integer | `position` | ab 1 |
| `aktiv` | boolean | `active` | Vorgabe true |
| `ebusy_id` | bigint | `ebusy_id` | eindeutig, nur Import |
| `angelegt_am`, `geaendert_am` | timestamptz | | |

`source` entfällt: Was aus dem Import stammt, hat eine `ebusy_id`.

### 2.2 `belegungsarten` (bisher `booking_types`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `schluessel` | text | `code` | Pflicht, eindeutig, `^[a-z][a-z0-9_]*$` |
| `name` | text | `name` | Pflicht |
| `sorte` | belegungssorte | `applies_to` | |
| `dauer_minuten` | integer | `duration_minutes` | 15 bis 1440 |
| `min_spieler`, `max_spieler` | integer | | `min_spieler >= 1`, `max_spieler >= min_spieler` |
| `mitspieler_pflicht` | boolean | `requires_partner` | |
| `zaehlt_kontingent` | boolean | `counts_towards_quota` | |
| `aktiv` | boolean | | |
| `position` | integer | `sort_order` | |
| `angelegt_am`, `geaendert_am` | timestamptz | | |

Check: Bei `sorte = 'sperrung'` sind Dauer, Spielerzahlen, Mitspielerpflicht und Kontingent leer; bei `buchung` sind sie Pflicht. Die Spalten dafür sind deshalb nullable. `allowed_roles` entfällt: Keine RPC setzt die Spalte, keine Buchungsart nutzt sie.

Stammdaten in der Migration: `einzel` (60 Minuten, 2 bis 2, Mitspieler Pflicht, zählt), `doppel` (60, 3 bis 4, Pflicht, zählt), `training`, `verbandsspiel`, `platzpflege` (Sperrungen). Die Plätze legt der Seed an, nicht die Migration.

### 2.3 `serien` (bisher `booking_series`)

`id`, `platz_id` (restrict), `belegungsart_id` (restrict), `wochentag` (0 bis 6, 0 = Sonntag), `beginn`, `ende` (time, `ende > beginn`), `gueltig_ab`, `gueltig_bis` (date, `gueltig_bis >= gueltig_ab`), `titel` (Pflicht, nicht leer, höchstens 200), `angelegt_von`, `angelegt_am`. Eine Serie wird nie gelöscht.

### 2.4 `belegungen` (bisher `bookings`)

Buchungen und Sperrungen in einer Tabelle. Ein Serientermin ist eine Sperrung mit `serie_id`.

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `platz_id` | uuid | `court_id` | restrict |
| `zeit` | tstzrange | `slot` | nicht leer, halboffen `[)`, beide Grenzen gesetzt |
| `sorte` | belegungssorte | `kind` | |
| `belegungsart_id` | uuid | `booking_type_id` | restrict; die Sorte der Art ist die Sorte der Belegung (Trigger oder zusammengesetzter Fremdschlüssel) |
| `person_id` | uuid | `member_id` | der Bucher; Pflicht bei `buchung`, leer bei `sperrung`; restrict |
| `serie_id` | uuid | `series_id` | nur bei `sperrung` |
| `titel` | text | `title` | höchstens 200; nur bei `sperrung` |
| `storniert_am` | timestamptz | `status`, `cancelled_at` | leer = gilt. **Kein Stand.** |
| `storniert_von` | uuid | `cancelled_by` | set null |
| `storno_grund` | text | `cancellation_reason` | höchstens 500 |
| `sucht_mitspieler` | boolean | `partner_wanted` | nur bei `buchung`, nur solange nicht storniert |
| `suche_lk_von`, `suche_lk_bis` | numeric(3,1) | `partner_lk_*` | je 1 bis 25, von ≤ bis; nur mit `sucht_mitspieler` |
| `suche_fuer` | geschlecht | `partner_fuer` | nur `weiblich` oder `maennlich`; nur mit `sucht_mitspieler` |
| `angelegt_von` | uuid | `created_by` | die handelnde Person; set null |
| `angelegt_am` | timestamptz | | |
| `ebusy_id` | bigint | | eindeutig, nur Import |
| `gastgebuehr_am` | timestamptz | | wann der Lauf die Gastgebühren dieser Buchung erzeugt hat, auch ohne Gäste; leer = noch nicht (7). Nicht für `authenticated` lesbar |

- **Keine Überschneidung:** `exclude using gist (platz_id with =, zeit with &&) where (storniert_am is null)`. Das gilt zwischen Buchung, Sperrung und Serientermin.
- Der Trigger, der die Filter leert, wenn die Suche endet, bleibt. Ein Storno beendet die Suche immer.
- `booking_code` und `source` entfallen.
- Die Tabelle bleibt in der Publication `supabase_realtime`.

### 2.5 `mitspieler` (bisher `booking_players`)

`id`, `belegung_id` (cascade), `person_id` (restrict) **oder** `gast_name` (höchstens 100, nicht leer), `angelegt_am`. Eine Person steht je Belegung höchstens einmal. Der Bucher steht nicht in der Tabelle; Spielerzahl = 1 + Zeilen.

### 2.6 Ergänzungen an bestehenden Tabellen

- `forderungen.belegung_id` (uuid, set null, Index wo gesetzt): die Belegung einer Gastgebühr.
- `benachrichtigungen.belegung_id` (uuid, set null, Index `(belegung_id, empfaenger_id, art)` wo gesetzt): gesetzt bei allen Benachrichtigungen dieses Pakets.
- `private.besetzung_aenderungen` für die Mengengrenze, wie bisher (Spalten deutsch: `belegung_id`, `geaendert_von`, `angelegt`, `geaendert_am`).

### 2.7 Einstellungen

| Schlüssel | Bisher | Art | Vorgabe |
|---|---|---|---|
| `buchung.max_offen` | `booking.max_open_bookings` | ganzzahl | 0 (unbegrenzt) |
| `buchung.vorlauf_tage` | `booking.lead_days` | ganzzahl | 7 |
| `buchung.oeffnung` | `booking.opening_time` | uhrzeit | 08:00 |
| `buchung.schluss` | `booking.closing_time` | uhrzeit | 21:00 |
| `buchung.raster_minuten` | `booking.slot_minutes` | ganzzahl | 30 |
| `buchung.anzeige_minuten` | `booking.display_minutes` | ganzzahl | 60 |
| `buchung.gastgebuehr_cent` | `booking.guest_fee_cents` | ganzzahl | 1000 |

### 2.8 Sichtbarkeit

| Tabelle | Lesen |
|---|---|
| `plaetze`, `belegungsarten`, `serien` | Mitglieder |
| `belegungen` | Mitglieder: Ende jünger als 7 Tage, oder selbst Bucher oder Mitspieler. Platzverwaltung: alle. Spalten für `authenticated`: `id`, `platz_id`, `zeit`, `sorte`, `belegungsart_id`, `person_id`, `serie_id`, `titel`, `storniert_am`, `sucht_mitspieler`, `angelegt_am`. Storno-Grund, Filter und `angelegt_von` kommen nur über RPCs. |
| `mitspieler` | wer die Belegung sieht |

„Selbst“ ist die betroffene Person. `anon` und die Theke sehen keine Zeile. Die alten Policies `*_admin_all` entfallen.

## 3. Rechte und Hilfen

- **`private.darf_plaetze()`**: Rolle `platzwart` oder volle Rechte. **`private.pruefe_platzverwaltung()`** wirft: „Das ist Platzwart, Vorstand und App Admins vorbehalten.“ Dieser eine Text ersetzt die alten Meldungen mit „Administratoren“.
- Jede RPC der Mitglieder (Abschnitt 4) ruft zuerst `private.pruefe_mitglied()`, auch Stornieren, Austragen, Suche setzen, Mitspieler setzen und `meine_buchungen`.
- Jede ändernde RPC sperrt die Zeile der Belegung (`for update`), bevor sie prüft.
- **`private.belegung_text(id)`**: „DD.MM.YYYY um HH:MI Uhr auf <Platz>“, Europe/Berlin.
- **`private.spielt_schon`**, **`private.pruefe_spielt_schon`** und der Trigger bei Änderung von Zeit, Bucher oder Storno: wie bisher, mit Advisory-Lock je Person.
- **`private.offene_buchungen(person)`**: wie `open_booking_count`.
- **`private.lk_zahl`**, **`private.passt_zur_suche`**, **`private.suchfilter_pruefen`**: wie bisher. Die LK steht in `personen.lk`. Die Suche „für“ kennt `weiblich` und `maennlich`; `divers` passt zu beiden.
- **`private.belegung_melden(p_belegung, p_person, p_art, p_titel, p_text)`**: die eine Stelle für Benachrichtigungen dieses Pakets. Empfänger ist die Person und, wenn sie vertreten wird, ihr Vertreter (`private.vertreter_von`); `betrifft` ist die Person. Wer selbst handelt (`private.handelnde_person()`), bekommt nichts. Setzt `belegung_id`.
- **`private.belegung_stornieren(p_id, p_grund, p_text)`**: die eine Stelle für ein Storno. Setzt `storniert_am`, `storniert_von` (handelnde Person), `storno_grund`, beendet die Suche, gleicht die Gastgebühr ab (Abschnitt 7) und meldet `buchung_storniert` an Bucher und Mitspieler, außer an die betroffene Person des Aufrufs. Bei einer Sperrung meldet sie nichts.
- **`private.belegungen_verdraengen(p_platz, p_zeit, p_ausser, p_grund)`**: die eine Stelle für das Verdrängen, liefert die Zahl. Storniert jede geltende Belegung, die die Zeit schneidet, mit dem Storno-Grund „Verdrängt: <Grund>“. Buchungen bekommen `buchung_verdraengt`, Titel „Deine Platzbuchung wurde aufgehoben“, Text „Die Buchung am <belegung_text> fällt aus: <Grund>.“ Bisher gab es dafür vier Kopien mit zwei Wortlauten.

Arten der Benachrichtigungen:

| Art | Bisher | Wann |
|---|---|---|
| `buchung_eingetragen` | `booking_added` | als Mitspieler eingetragen |
| `buchung_ausgetragen` | `booking_removed` | vom Bucher oder der Platzverwaltung ausgetragen |
| `buchung_storniert` | `booking_cancelled` | Storno |
| `buchung_verdraengt` | `booking_displaced` | durch Sperrung oder Serie verdrängt |
| `buchung_verlegt` | `booking_moved` | umgesetzt |
| `mitspieler_dazu` | `player_joined` | jemand spielt mit |
| `mitspieler_weg` | `player_left` | Mitspieler ist ausgetreten |

Titel und Texte wie bisher.

## 4. Buchen (Mitglieder)

Alle RPCs handeln für die betroffene Person („ich“).

| RPC | Bisher | Kurz |
|---|---|---|
| `buchung_anlegen(p_platz, p_beginn, p_art, p_mitspieler uuid[], p_gaeste text[], p_sucht, p_lk_von, p_lk_bis, p_fuer)` → uuid | `create_booking` | 4.1 |
| `buchung_stornieren(p_id, p_grund)` | `cancel_booking` | 4.2 |
| `buchung_austragen(p_id)` | `leave_booking` | 4.3 |
| `buchung_mitspielen(p_id)` | `join_booking` | wie bisher |
| `buchung_suche_setzen(p_id, p_sucht, p_lk_von, p_lk_bis, p_fuer)` | `set_partner_wanted` | 4.4 |
| `buchung_mitspieler_setzen(p_id, p_mitspieler uuid[], p_gaeste text[])` | `update_booking_players` | 4.5 |
| `mein_kontingent()` | `my_booking_quota` | Felder `belegt`, `erlaubt` |
| `meine_buchungen(p_ab)` | `my_bookings` | wie bisher |
| `offene_spiele(p_von, p_bis)` | `open_matches` | wie bisher |
| `tagesplan(p_tag)` | `day_schedule` | wie bisher |
| `buchungsregeln()` | `booking_settings` | Mitglieder und Theke |
| `plaetze_aktiv()` | `courts_aktiv` | zusätzlich `zusatz` |
| `belegungsarten_aktiv(p_sorte)` | `booking_types_aktiv` | wie bisher |

Die Lese-RPCs liefern die alten Felder mit deutschen Namen. In `tagesplan` und `offene_spiele` einheitlich: `frei` ist nie negativ, `ist_eigene` sagt „ich bin der Bucher“, `bin_dabei` sagt „ich bin Mitspieler“.

### 4.1 `buchung_anlegen`

Die Prüfungen und ihre Reihenfolge wie in `create_booking`. Anders:

1. `p_sucht` leer gilt als false. Bisher übersprang ein leerer Wert die Mindestbesetzung.
2. Der Platz muss aktiv sein: „Dieser Platz ist stillgelegt.“
3. Jeder Mitspieler muss Mitglied sein (`private.ist_mitglied(person)`): „<Name> kann nicht mitspielen.“ Doppelte Einträge: „<Name> steht doppelt in der Liste.“
4. „Vor 08:00 Uhr wird nicht gespielt.“ (mit „Uhr“).
5. Die Mengengrenze (20 Buchungen mit Mitspielern je Stunde) zählt die **handelnde** Person. Ausgenommen ist die Platzverwaltung, nicht nur volle Rechte.
6. Kontingent und „spielt schon“ gelten für die betroffene Person und die Mitspieler.

### 4.2 `buchung_stornieren`

Wie `cancel_booking`, aber nur für Buchungen. Eine Sperrung weist sie ab: „Eine Sperrung hebst du in der Platzverwaltung auf.“ Der Bucher storniert bis Spielbeginn, die Platzverwaltung jederzeit.

### 4.3 `buchung_austragen`

Wie bisher: Wer sich austrägt, storniert die ganze Buchung. Seine Zeile in `mitspieler` bleibt.

### 4.4 `buchung_suche_setzen`

Wie bisher. Anders:

1. Nur für Buchungen und nur vor Spielbeginn: „Die Spielzeit hat bereits begonnen.“
2. Ausschalten prüft die Mindestbesetzung der Art: „Ohne Suche braucht "<Art>" mindestens <n> Spieler. Trage Mitspieler ein oder storniere die Buchung.“ Bisher blieb eine unterbesetzte Buchung stehen.

### 4.5 `buchung_mitspieler_setzen`

Wie bisher, mit den Prüfungen 2 und 3 aus 4.1 für neu Hinzukommende. Nach Spielbeginn ändern nur volle Rechte; der Platzwart bekommt: „Nach Spielbeginn ändern nur Vorstand und App Admins die Besetzung.“

## 5. Platzverwaltung

Alle RPCs verlangen `private.pruefe_platzverwaltung()`.

| RPC | Bisher | Kurz |
|---|---|---|
| `buchung_umsetzen(p_id, p_platz, p_beginn, p_grund)` | `move_booking` | wie bisher; Gastgebühr siehe 7 |
| `sperrung_anlegen(p_plaetze uuid[], p_von, p_bis, p_art, p_titel, p_verdraengen)` | `create_blocking` | 5.1 |
| `sperrung_aendern(p_id, p_plaetze, p_von, p_bis, p_art, p_titel, p_verdraengen)` | `update_blocking` | wie bisher, mit 5.1 |
| `sperrung_aufheben(p_id, p_grund)` | `cancel_booking` für Sperrungen | neu als eigene RPC; nicht für Serientermine |
| `serie_vorschau(…)` | `preview_series` | wie bisher |
| `serie_anlegen(…, p_verdraengen)` | `create_series` | 5.2 |
| `serie_aendern(…)` | `update_series` | wie bisher |
| `serie_beenden(p_id, p_ab)` | `end_series` | 5.2 |
| `serientermin_absagen(p_id, p_grund)` | `cancel_series_occurrence` | wie bisher |
| `serien_uebersicht()` | `series_overview` | wie bisher |
| `plaetze_uebersicht()` | `court_overview` | wie bisher |

Nur mit vollen Rechten:

| RPC | Bisher |
|---|---|
| `platz_speichern(p_id, p_name, p_kurzname, p_zusatz, p_position)` | `upsert_court` |
| `platz_aktiv_setzen(p_id, p_aktiv)` | `set_court_active` |
| `plaetze_sortieren(p_ids)` | `reorder_courts` |
| `belegungsart_speichern(…)` | `upsert_booking_type` |

Übersichten und Vorschau werfen ohne Recht, statt leer zu antworten.

### 5.1 Sperrungen

Wie bisher: Ohne `p_verdraengen` bricht die RPC ab, wenn etwas im Weg liegt, und nennt die Zahl. Anders:

1. Jeder Platz muss aktiv sein. Doppelte Plätze in der Liste zählen einmal.
2. Verdrängt wird über `private.belegungen_verdraengen`. Grund ist der Titel, sonst der Name der Art.
3. Raster, Öffnungszeiten und Vorlauf gelten für Sperrungen weiterhin nicht.
4. Laufende Buchungen (begonnen, nicht beendet) werden verdrängt. Liegt eine schon beendete geltende Belegung (`upper(zeit) <= now()`) im Zeitraum, wird die Sperrung abgewiesen, auch mit `p_verdraengen`: „Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später.“ Bei `sperrung_aendern` zählt die geänderte Sperrung selbst nicht (Entscheidung vom 09.12.2026).

### 5.2 Serien

Wie bisher. Anders:

1. `serie_anlegen` verlangt einen Titel, einen aktiven Platz, einen Wochentag von 0 bis 6 und `gueltig_bis >= gueltig_ab`, jeweils mit eigener Meldung. Termine entstehen nur, wenn sie noch nicht begonnen haben (`lower(zeit) > now()`); `gueltig_ab` darf zurückliegen.
2. `serie_beenden` storniert nur Termine ab `p_ab`, die noch nicht begonnen haben. Ein `p_ab` vor heute gilt als heute.
2a. `serie_aendern` sagt nur Termine ab, die noch nicht begonnen haben, und legt nur solche neu; ein neuer Termin, der einen laufenden eigenen überschneidet, entsteht nicht. `serie_vorschau` zeigt ebenso nur Termine, die noch nicht begonnen haben. Ein heutiger Termin, der schon begonnen hat, entsteht nicht und wird nicht storniert (Entscheidung vom 09.12.2026).
3. Verdrängt wird über `private.belegungen_verdraengen`, Grund ist der Titel.
4. Die Sammeleinträge im Protokoll bleiben (`serie_anlegen`, `serie_aendern`, `serie_beenden`). `sperrung_anlegen` und `sperrung_aendern` sammeln ebenso.

### 5.3 Protokoll

Wie bisher: Sperrungen immer. Buchungen nur, wenn die Platzverwaltung eine fremde Buchung anfasst. Was jemand für sich oder ein Elternteil für sein Kind tut, steht nicht im Protokoll. Fehlt `private.protokollieren` dafür ein Modus, ergänzt ihn dieses Paket per `create or replace`.

## 6. Austritt

`private.austritt_vollziehen` (Erweiterungsstelle aus Teil 2) bekommt:

1. Künftige Buchungen der Person werden storniert, Grund „Mitgliedschaft beendet“. Die Mitspieler bekommen `buchung_storniert`: „Die Buchung am <belegung_text> ist storniert, weil <Name> nicht mehr Mitglied ist.“
2. Aus künftigen fremden Buchungen wird die Person ausgetragen. Die Buchung bleibt. Der Bucher bekommt `mitspieler_weg`: „<Name> spielt am <belegung_text> nicht mit.“

Eine Sperre der Person (`gesperrt_am`) storniert nichts. „Konto löschen“ braucht keine Ergänzung: Es verlangt eine beendete Mitgliedschaft, und die Person bleibt als anonymisierte Zeile stehen.

## 7. Gastgebühr

**Die Gastgebühr entsteht erst mit Spielbeginn** (Entscheidung vom 09.12.2026). Bis dahin kann sich die Besetzung ändern und die Buchung storniert werden. Entsteht die Forderung erst danach, steckt vor Spielbeginn keine Gebühr in einer Bankdatei, die wieder weg müsste. `private.forderung_stornieren` aus Teil 4 bleibt unverändert.

**Der Lauf `private.gastgebuehren_erzeugen()`**, per `pg_cron` alle 15 Minuten (Job `gastgebuehren`, Muster wie die Läufe in Teil 4):

1. Er nimmt jede geltende Buchung mit `lower(zeit) <= now()` und `gastgebuehr_am is null`, sperrt ihre Zeile und prüft erneut. Hält jemand die Zeile gerade, nimmt sie der nächste Lauf.
2. Je Gast legt er über `private.forderung_anlegen` eine Forderung an: für den Bucher und seine Mitgliedschaft vom Spieltag, Betrag aus `buchung.gastgebuehr_cent` zum Zeitpunkt des Laufs, Bezeichnung „Gastgebühr <belegung_text>“, `faellig_ab` = Tag des Spiels, danach `belegung_id`. Bei Gebühr 0 entsteht nichts.
3. Er setzt `gastgebuehr_am`, auch ohne Gäste und bei Gebühr 0. Einmal je Buchung: Eine vom Vorstand stornierte Gebühr entsteht nicht neu.
4. Jede Buchung läuft in einem eigenen Ausnahmeblock. Scheitert eine, bekommt die Verwaltung `lauf_gescheitert`, die übrigen laufen.
5. **Vorgabe für den Import:** Vergangene Buchungen aus eBuSy bekommen `gastgebuehr_am` gesetzt. Sonst erzeugt der erste Lauf Gastgebühren für die ganze Vergangenheit.

**Vor dem Lauf** berühren Storno, Austragen, Verdrängen, Umsetzen und Austritt keine Forderung. Wird eine laufende Buchung storniert, bevor der Lauf sie erfasst hat, entsteht keine Gebühr. Das Mitglied sieht die Gebühr vor dem Spiel nicht in seiner Abrechnung; den Hinweis beim Buchen gibt `buchungsregeln().gastgebuehr_cent`.

**Die Berichtigung `private.gastgebuehr_abgleichen(p_belegung)`**: Sie wird nach jedem Anlegen, jeder Änderung der Besetzung, jedem Storno, jedem Verdrängen und jedem Umsetzen aufgerufen, wirkt aber nur, wenn `gastgebuehr_am` gesetzt ist, die Buchung gilt und jemand mit vollen Rechten handelt. Ein Storno nach Spielbeginn lässt die Gebühr stehen; der Platzwart ändert nach Beginn nichts.

1. **Soll:** die Zahl der Gäste. **Ist:** die Forderungen mit `art = 'gastgebuehr'` und dieser `belegung_id`, außer denen, die die Berichtigung selbst storniert hat (Grund „Gast ausgetragen“). Eine von Hand stornierte zählt weiter mit und entsteht so auch bei einer späteren Berichtigung nicht neu.
2. **Zu wenige:** wie im Lauf.
3. **Zu viele:** überzählige stornieren über `private.forderung_stornieren`, Grund „Gast ausgetragen“. Reihenfolge: was sich stornieren lässt zuerst, darin die jüngste. Der Abbau läuft auch, wenn die Gebühr inzwischen 0 ist.
4. **Was sich nicht stornieren lässt** (im Einzug, in einer Bankdatei, bezahlt, erlassen), bleibt stehen. Die Änderung scheitert daran nicht. Die Verwaltung bekommt die Nachricht aus Teil 4 (`storno_offen`) oder, bei einer bezahlten Forderung, `gastgebuehr_pruefen` (je Belegung einmal, solange ungelesen): „Die Gastgebühr von <Name> für <belegung_text> ist bezahlt, der Gast spielt aber nicht mit. Bitte von Hand ausgleichen.“ Eine erlassene bleibt still.
5. **Umsetzen:** Bei Forderungen, die weder bezahlt sind noch in einer Bankdatei stecken, folgen Bezeichnung und `faellig_ab` dem neuen Termin.

Wer zahlt, entscheidet Teil 4: der Zahler der Mitgliedschaft. Bucht ein Kind mit Gast, zahlt der Elternteil.

## 8. Tests

Neue Dateien `15_plaetze.sql`, `16_buchungen.sql`, `17_mitspieler_suche.sql`, `18_platzverwaltung.sql`, `19_gastgebuehr.sql`. Jeder Test aus `supabase/tests/alt/` zu diesem Bereich wird übernommen oder im PR als gestrichen begründet. Das betrifft die Dateien 03, 05 bis 08, 19 bis 21, 30 und 44 ganz und 01, 02, 23, 29, 31, 32, 34, 36, 38, 42 und 43 in Teilen. Die Tests zu Mail und Push gehören zu Paket 8.

Pflichtpunkte, die über die alten Tests hinausgehen:

1. Eine Buchung und eine Sperrung überschneiden sich auf einem Platz nicht, auch nicht per `insert` als Tabellenbesitzer.
2. Die Sorte der Belegung ist die Sorte ihrer Art.
3. Ein Elternteil bucht mit dem Kopf `x-tcm-person` für sein Kind: Bucher ist das Kind, Kontingent und „spielt schon“ zählen für das Kind.
4. Ein Elternteil storniert die Buchung seines Kindes; eine fremde Person nicht.
5. Wird ein Kind als Mitspieler eingetragen, bekommen Kind und Elternteil die Nachricht, mit `betrifft` = Kind.
6. `p_sucht` leer umgeht die Mindestbesetzung nicht.
7. Ein stillgelegter Platz lässt sich nicht buchen, nicht sperren und bekommt keine Serie.
8. Ein Nicht-Mitglied und ein doppelter Eintrag als Mitspieler werden mit Meldung abgewiesen.
9. Suche ausschalten bei zu wenigen Spielern wird abgewiesen.
10. `buchung_stornieren` weist eine Sperrung ab; `sperrung_aufheben` weist eine Buchung und einen Serientermin ab.
11. Jede RPC der Mitglieder weist ein Konto ohne abgeschlossenes Onboarding ab.
12. Der Platzwart sieht Belegungen, die älter als 7 Tage sind; ein Mitglied nur eigene.
13. Jede RPC aus Abschnitt 5 weist ein Mitglied mit dem einen Text ab; die vier Stammdaten-RPCs weisen den Platzwart ab.
14. Verdrängen: derselbe Text bei Sperrung und Serie, die Suche endet, eine Gastgebühr entsteht nicht.
15. `serie_beenden` mit einem Tag in der Vergangenheit lässt vergangene Termine stehen.
16. Gastgebühr: Vor Spielbeginn gibt es keine Forderung. Der Lauf legt je Gast genau eine an, mit `belegung_id`, `faellig_ab` = Spieltag, zahlbar vom Zahler der Mitgliedschaft; zweimal gelaufen, entsteht nichts doppelt.
17. Gastgebühr: Gast vor Beginn ausgetragen, Buchung storniert oder verdrängt: danach keine Forderung. Nach Spielbeginn bleibt die erzeugte. Eine vom Vorstand stornierte entsteht nicht neu.
18. Gastgebühr: Berichtigung durch den Vorstand nach dem Lauf (Gast dazu, Gast weg); eine Forderung im Einzug, in einer Bankdatei oder eine bezahlte bleibt stehen, die Aktion gelingt, die Verwaltung bekommt die Nachricht. Der Platzwart ändert nach Beginn nichts.
19. Gastgebühr: Umsetzen durch den Vorstand nach dem Lauf ändert die Bezeichnung; eine Forderung in einer Bankdatei bleibt, wie sie ist.
20. Gastgebühr: Steht die Einstellung auf 0, entsteht nichts, und bestehende werden bei einer Berichtigung trotzdem storniert.
21. Austritt: eigene künftige Buchungen sind storniert, fremde bleiben ohne die Person, vergangene bleiben unberührt.
22. `anon` führt keine RPC aus und liest keine Tabelle; die Theke liest nur `buchungsregeln()`.

## 9. Auftrag für Paket 5

1. Branch `feature/umbau-05-belegungen` von `origin/umbau`.
2. **Migrationen,** jeweils neu, je Datei ein Commit mit ihren Tests:
   - `20270101001600_plaetze.sql`: Abschnitte 2 und 3, Stammdaten, Einstellungen, die Stammdaten-RPCs und die Lese-RPCs für Plätze und Arten
   - `20270101001700_buchungen.sql`: Abschnitte 4 und 7
   - `20270101001800_platzverwaltung.sql`: Abschnitte 5 und 6
3. **Seed:** acht Plätze („Platz 1“ bis „Platz 8“, `P1` bis `P8`, Zusatz „Sandplatz“), einige Buchungen in der kommenden Woche (eine mit Gast, eine mit Suche, eine eines Kindes), eine Sperrung, eine Serie.
4. **Tests** nach Abschnitt 8.
5. **`docs/umbau/funktionen.md`:** Paket 5 füllen, dazu die drei nach Paket 5 verschobenen Funktionen der Gastgebühr und `move_booking`.
6. `pnpm db:reset && pnpm db:test` grün, vorher `migrations-pruefer` und `pruefer`, dann PR nach `umbau` nach der Vorlage. Im PR steht eine Tabelle „alte Meldung, neue Meldung“ für jeden geänderten Wortlaut.

**Nicht anfassen:** wie in Teil 1. **Unklares:** als Frage in den PR, nicht raten. Fällt eine alte Regel auf, die dieser Text nicht nennt und die falsch wirkt: so übernehmen, wie sie ist, und im PR melden.

## 10. Abnahme

- Alle 22 Pflichtpunkte aus Abschnitt 8 sind als Tests vorhanden.
- Storno, Verdrängen, Benachrichtigen und Gastgebühr haben je genau eine Stelle.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated`.
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.

## 11. Bewusst anders als bisher

Jeder Punkt behebt eine Lücke des alten Stands. Die Regel selbst ändert sich nicht.

| Bisher | Neu |
|---|---|
| Leeres `p_partner_wanted` übersprang die Mindestbesetzung | gilt als false |
| Stillgelegte Plätze waren buchbar und sperrbar | abgewiesen |
| Mitspieler wurden nicht geprüft; Dubletten endeten in einem rohen Fehler | Mitglied und einmalig, mit Meldung |
| Stornieren, Austragen, Suche und Mitspieler setzen gingen ohne Onboarding | `pruefe_mitglied` überall |
| `cancel_booking` sperrte die Zeile nicht | alle ändernden RPCs sperren |
| Meldungen nannten „Administratoren“, erlaubt war auch der Platzwart | ein Text für die Platzverwaltung |
| Verdrängen viermal ausgeschrieben, zwei Wortlaute | eine Stelle, ein Wortlaut |
| Storno beim Archivieren ließ die Suche stehen | jedes Storno beendet die Suche |
| Der Platzwart sah Buchungen nach 7 Tagen nicht mehr | sieht alle |
| `end_series` mit altem Datum stornierte Vergangenes | nur Termine, die noch nicht begonnen haben |
| `create_series` ohne Titel möglich, legte Termine in der Vergangenheit an | Titel Pflicht, nur Termine, die noch nicht begonnen haben |
| Eine Sperrung über schon Gespieltes stornierte es und meldete „fällt aus“ | abgewiesen; laufende werden verdrängt |
| Gastgebühr fiel mal durch Löschen, mal durch Erlass weg | immer Storno |
| Gast austragen scheiterte, wenn die Gebühr in einer Bankdatei steckte; ein Storno ließ sie still stehen | beides gelingt, die Verwaltung erfährt es |
| Bei Gebühr 0 wurden alte Forderungen nicht mehr abgebaut | Abbau läuft immer |
| Gastgebühr entstand beim Buchen und folgte jeder Änderung | entsteht mit Spielbeginn durch einen Lauf; danach berichtigen nur volle Rechte |
| Einziehbar ab Spielbeginn (Uhrzeit) | fällig ab dem Spieltag |
| Sperrung aufheben lief über das Storno einer Buchung | eigene RPC |
| Übersichten antworteten ohne Recht leer | werfen |
| `booking_code`, `allowed_roles`, `source`, Policies `*_admin_all` | entfallen |

## 12. Entscheidungen von Lucas (08.12.2026)

1. **Eltern buchen für Kinder:** ja, über den Umschalter. Das Kind bucht mit eigenem Zugang weiterhin selbst. Nachrichten zu Buchungen des Kindes gehen an Kind und Elternteil.
2. **Suche ausschalten bei zu wenigen Spielern:** wird abgewiesen (4.4).
3. **Austritt eines Mitspielers:** Die fremde Buchung bleibt bestehen, der Bucher bekommt eine Nachricht (6). Wer sich selbst austrägt, storniert weiterhin die ganze Buchung.
4. **Gastgebühr, die schon eingezogen wird:** Austragen und Storno gelingen, die Gebühr bleibt, die Verwaltung gleicht von Hand aus (7, Punkt 6).
5. **Sperre einer Person:** Ihre künftigen Buchungen bleiben stehen; die Platzverwaltung storniert von Hand.

### Entscheidungen von Lucas (09.12.2026, zu PR 222)

6. **Unbekannte Buchungsart:** „Die Buchungsart "<Schlüssel>" gibt es nicht.“ in `buchung_anlegen` und `private.sperrart`, damit `translateDbError` die Meldung durchreicht.
7. **Gastgebühr entsteht erst mit Spielbeginn** durch den Lauf `private.gastgebuehren_erzeugen` (7). Das ersetzt die Frage nach dem wiederholten `storno_offen`; `private.forderung_stornieren` aus Teil 4 bleibt unverändert.
8. **Erlassene überzählige Gastgebühr:** bleibt still; `gastgebuehr_pruefen` nur bei Stand `bezahlt` (7).
9. **Serien:** `serie_anlegen`, `serie_aendern`, `serie_beenden` und `serie_vorschau` fassen nur Termine an, die noch nicht begonnen haben (5.2).
10. **Gastgebühr nach Austritt:** Es gilt die Mitgliedschaft vom Spieltag (7).
11. **Reste in `alt/`:** Der Umlaut-Test zur Gastgebühr aus `alt/37` gehört zu Paket 5; `alt/04` (`booking.*`) und `alt/41` bleiben für Paket 8.
12. **Sperrung mit Beginn in der Vergangenheit:** Schon Gespieltes im Zeitraum weist die Sperrung ab, laufende Buchungen werden verdrängt (5.1).
