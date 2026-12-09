# Umbau, Teil 8: Übriges (Theke, Benachrichtigungen, Einstellungen, Abschluss)

Stand: Entwurf, 09.12.2026. Grundlage: `docs/datenmodell-zielbild.md` („Umbenennung der übrigen Tabellen“, „Regeln für alle Pakete“), Teile 1 bis 7.

Paket 8 ist das letzte der Phase 1. Es liefert, was die Pakete 1 bis 7 vorausgesetzt haben, und schließt die Phase ab: Danach ist `supabase/tests/alt/` leer und in `docs/umbau/funktionen.md` hat jede alte Funktion einen Nachfolger oder den Vermerk „entfällt“. Der alte Stand steht in den Migrationen auf `origin/main`.

## 1. Umfang und Grenzen

**Im Paket:**

- Theke: `kiosk_geraete`, die echte `private.ist_theke()`, Verwaltung der Geräte
- Benachrichtigungen: Katalog der Arten mit Kanälen, Lesen und Abhaken, Push-Geräte, Abholen für den Versand von Mail und Push, Zeitgeber, Aufräumen
- Einstellungen: Ändern über RPC mit Prüfung je Schlüssel, Sichtbarkeit
- Onboarding-Schritt `einstellungen`
- Aufbewahrung des Protokolls
- Abschluss: Reste in `alt/`, Schlussprüfungen über alle Funktionen und Tabellen

**Nicht im Paket:**

- Die Edge Functions (`notification-mails`, `notification-pushes`, `member-login`, `mitgliedsantrag`), `packages/`, `apps/` (Phase 2 und später). Dieses Paket legt die Schnittstelle der Datenbank fest, gegen die sie umgeschrieben werden (Abschnitt 9).
- Mannschaften und `account_deletion_requests`: entfallen (Zielbild).

**Sprache:** Im Schema heißt es `kiosk_geraete` und `push_geraete` (Zielbild: `kiosk`, `push`, `token` bleiben). In Funktionen, Werten und Meldungen heißt es „Theke“ (`ist_theke`, Quelle `theke`), wie in den Paketen 1 bis 7.

## 2. Theke

### 2.1 `kiosk_geraete` (bisher `kiosk_devices`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `anmeldung_id` | uuid | `auth_user_id` | Pflicht, eindeutig, → `auth.users`, `cascade` |
| `name` | text | `name` | Pflicht, 1 bis 100 Zeichen |
| `ort` | text | `location` | höchstens 100 Zeichen |
| `aktiv` | boolean | `active` | Vorgabe `true` |
| `zuletzt_gesehen_am` | timestamptz | `last_seen_at` | |
| `angelegt_am` | timestamptz | | |
| `angelegt_von` | uuid | `created_by` | `set null` |

RLS an. Lesen: das Gerät seine eigene Zeile, volle Rechte alle. Kein Schreibrecht für `authenticated`. Protokoll-Trigger (Kennfeld `name`; ohne `zuletzt_gesehen_am`, `angelegt_am`, `anmeldung_id`).

Ein Konto der Theke ist ein gewöhnliches Konto in `auth.users` ohne Person. Das Konto selbst legt Phase 2 über den Dienstschlüssel an; die Datenbank kennt nur die Zeile.

### 2.2 Funktionen

| Funktion | Wer | Inhalt |
|---|---|---|
| `private.ist_theke()` | | ersetzt den Platzhalter: Es gibt ein aktives Gerät mit `anmeldung_id = auth.uid()` |
| `private.theke_geraet()` → uuid | | die Id dieses Geräts, sonst null |
| `kiosk_geraet_anlegen(p_anmeldung uuid, p_name text, p_ort text default null)` → uuid | volle Rechte | Das Konto gibt es („Dieses Konto gibt es nicht.“), es gehört keiner Person („Dieses Konto gehört zu einer Person und kann kein Thekengerät sein.“) und ist noch kein Gerät |
| `kiosk_geraet_speichern(p_id uuid, p_name text, p_ort text default null)` | volle Rechte | Name und Ort |
| `kiosk_geraet_aktiv_setzen(p_id uuid, p_aktiv boolean)` | volle Rechte | Stilllegen und wieder einschalten. Ein stillgelegtes Gerät ist keine Theke mehr |
| `kiosk_geraete()` → Tabelle | volle Rechte | alle Geräte mit Name, Ort, aktiv, zuletzt gesehen, Zahl der Entnahmen der letzten 30 Tage |
| `theke_melden()` → void | Theke | setzt `zuletzt_gesehen_am`. Die Oberfläche der Theke ruft es beim Start und danach regelmäßig. Meldung ohne Theke: „Das geht nur an der Theke.“ |

### 2.3 Ergänzungen an früheren Paketen

- **`entnahmen.kiosk_geraet_id`** (neu, → `kiosk_geraete`, `set null`): Hier steht das Gerät, das gebucht hat; ein Storno ändert es nicht (Entscheidung 10). `private.entnahme_anlegen` und `entnahme_stornieren` (Paket 6) werden per `create or replace` ergänzt: Die Theke storniert nur Buchungen der Theke. Beim Buchen wird auch `zuletzt_gesehen_am` gesetzt. Die Übersichten der Verwaltung aus Paket 6, die Entnahmen einzeln zeigen, liefern den Namen des Geräts mit.
- **`anmeldung_verknuepfen`** (Paket 1) weist ein Konto der Theke ab: „Dieser Zugang gehört zu einem Thekengerät und lässt sich keiner Person zuordnen.“
- **Tests:** `16_buchungen.sql` und `20_getraenkekarte.sql` ersetzen `private.ist_theke()` nicht mehr, sondern arbeiten mit einem echten Gerät. Dazu ein Helfer in den Tests (`als_theke()`).

### 2.4 Was die Theke darf

Unverändert aus den Paketen 1, 5 und 6: `ich()` (Feld `theke`), `verzeichnis`, `buchungsregeln`, `getraenkekarte`, `entnahme_buchen_fuer`, `entnahme_stornieren` im Fenster. Die Theke bucht weiter ohne Nachweis auf jede Person mit laufender Mitgliedschaft (Teil 6, Entscheidung). Neu ist nur, dass das Gerät an der Entnahme steht.

## 3. Einstellungen

### 3.1 Tabelle

`einstellungen` (Paket 1) bekommt drei Spalten:

| Spalte | Typ | Regel |
|---|---|---|
| `nur_verwaltung` | boolean | Vorgabe `false`. `true`: Nur volle Rechte lesen die Zeile |
| `minimum`, `maximum` | integer | Grenzen für `ganzzahl`; leer = keine |

`nur_verwaltung` ist `true` für alle Schlüssel `sepa.*`, `einzug.*`, `antrag.*`, `konto.*` und `protokoll.*`. Die Policy `einstellungen_lesen` wird ersetzt: volle Rechte alles; Mitglieder und Theke nur Zeilen mit `nur_verwaltung = false`. Damit sind IBAN, BIC und Gläubiger-ID des Vereins für Mitglieder und die Theke nicht mehr lesbar.

Grenzen zum Start: `einzug.tag` 1 bis 28; `einzug.vorlauf_tage` 1 bis 30; `buchung.raster_minuten` und `buchung.anzeige_minuten` 15 bis 120; `buchung.vorlauf_tage` 1 bis 365; `antrag.personen_hoechstens` 1 bis 20; `getraenke.storno_minuten` 0 bis 1440; alle Beträge in Cent 0 bis 1000000; alle übrigen Ganzzahlen mindestens 0.

Neuer Schlüssel: `protokoll.aufbewahrung_tage` (1095, Minimum 365; Abschnitt 8).

### 3.2 Ändern

`einstellungen_setzen(p_werte jsonb)` → integer, volle Rechte. `p_werte` ist ein Objekt aus Schlüssel und Wert. **Alles oder nichts:** Scheitert ein Wert, ist keiner geschrieben. Liefert die Zahl der geänderten Zeilen. Prüfungen je Schlüssel, in dieser Reihenfolge:

1. Schlüssel unbekannt: „Unbekannte Einstellung: %.“
2. Der Wert passt nicht zur Art (`ganzzahl`, `text`, `wahrheitswert`, `uhrzeit` als `HH:MM`, `datum`, `dezimal`, `liste`): „"%" ist kein gültiger Wert für %.“ (mit der Bezeichnung)
3. Außerhalb von `minimum` und `maximum`: „% muss zwischen % und % liegen.“ bzw. „% muss mindestens % sein.“
4. Regeln einzelner Schlüssel:
   - `sepa.glaeubiger_iban`: leer oder gültig (`private.iban_normalisieren`), sonst „Die IBAN des Vereins ist ungültig.“; gespeichert wird normalisiert
   - `sepa.pain_version`: eine der Fassungen, die Paket 4 kennt
   - `minderjaehrige.erlaubt`: nur `plaetze_buchen`, `getraenke`, `veranstaltungen`
5. Nach allen Werten gemeinsam: `buchung.oeffnung` liegt vor `buchung.schluss`, sonst „Die Öffnung muss vor dem Schluss liegen.“

Geschrieben wird nur, was sich ändert. Das Protokoll (Trigger aus Paket 1) maskiert die IBAN wie bisher. `set_setting` entfällt; die Lesehilfen `private.einstellung_*` bleiben.

## 4. Benachrichtigungen: Arten und Kanäle

### 4.1 `benachrichtigungsarten` (neu)

Bisher standen die Arten nirgends, die Kanäle als Text mit Kommas in zwei Einstellungen, die Gruppe im Code der Mail- und Push-Vorlage. Neu gibt es einen Katalog:

| Spalte | Typ | Regel |
|---|---|---|
| `art` | text | Primärschlüssel |
| `gruppe` | text | `buchung`, `veranstaltung`, `geld`, `mitgliedschaft`, `verwaltung`. Daraus bilden Mail, Push und App Ziel und Sammeltitel |
| `bezeichnung` | text | für die Oberfläche der Verwaltung |
| `mail` | boolean | geht in der Vorgabe auch als Mail |
| `push` | boolean | geht auch als Push |
| `pflichtmail` | boolean | geht immer als Mail (4.3). Dann ist `mail` wahr und nicht abschaltbar |
| `rang` | integer | 0 zuerst; Reihenfolge beim Abholen |

- `benachrichtigungen.art` bekommt einen Fremdschlüssel auf den Katalog (`restrict`). Eine Benachrichtigung mit unbekannter Art kann nicht entstehen.
- Lesen: alle Angemeldeten. Schreiben nur über `benachrichtigungsart_setzen(p_art text, p_mail boolean, p_push boolean)` (volle Rechte; bei einer Pflichtmail: „Diese Benachrichtigung geht immer per E-Mail.“). Protokoll-Trigger.
- `private.pflichtmail_arten()` (Paket 4) liest den Katalog. Die Einstellungen `notifications.mail_kinds` und `notifications.push_kinds` entfallen.

### 4.2 Katalog zum Start

Alle 40 Arten der Pakete 1 bis 7. Ein Test prüft, dass jede Art, die eine Migration an `private.benachrichtigen` gibt, im Katalog steht.

| Gruppe | Art | Mail | Push | Rang |
|---|---|---|---|---|
| geld | `lastschrift_angekuendigt` (Pflichtmail) | ja | nein | 0 |
| geld | `lastschrift_zurueck`, `lastschrift_entfaellt`, `mandat_gesperrt`, `mandat_erloschen`, `mandat_fehlt`, `zahlt_selbst`, `zahlen_beendet` | ja | ja | 1 |
| buchung | `buchung_verdraengt`, `buchung_storniert` | ja | ja | 1 |
| buchung | `buchung_ausgetragen`, `buchung_verlegt` | ja | ja | 2 |
| buchung | `buchung_eingetragen`, `mitspieler_dazu`, `mitspieler_weg` | nein | ja | 2 |
| veranstaltung | `veranstaltung_abgesagt` | ja | ja | 1 |
| veranstaltung | `veranstaltung_geaendert`, `veranstaltung_nachgerueckt` | ja | ja | 2 |
| veranstaltung | `veranstaltung_neu`, `veranstaltung_erinnerung` | nein | ja | 2 |
| mitgliedschaft | `antrag_angenommen`, `austritt`, `kuendigung_bestaetigt`, `volljaehrig_bald`, `volljaehrig`, `beitragsart_wechsel`, `beitragsgemeinschaft`, `beitragsgemeinschaft_aufgeloest` | ja | ja | 2 |
| verwaltung | `antrag_neu`, `kuendigung_eingegangen`, `lauf_gescheitert`, `bankdatei_pruefen`, `glaeubiger_fehlen` | ja | ja | 1 |
| verwaltung | `storno_offen`, `veranstaltung_erstatten`, `gastgebuehr_pruefen`, `beitrag_korrektur`, `geburtsdatum_geaendert`, `konto_ungenutzt`, `beitragslauf` | nein | ja | 2 |

### 4.3 Wer was bekommt

**In der App** steht jede Benachrichtigung.

**Mail-Vorliebe:** das Merkmal `mailbenachrichtigung` („E-Mail-Benachrichtigungen“, bisher `booking_mail` und im Seed `buchungsmail`) mit `alle`, `wichtige` (Vorgabe), `keine`. Es wird in der Migration angelegt, nicht im Seed, weil der Versand es braucht. `private.mail_vorliebe(p_person)` liest es.

**`private.mail_zustellbar(p_empfaenger, p_art, p_angelegt_am)`** ist die eine Stelle:

1. Die Person hat eine E-Mail in gültiger Form, die keine Testadresse ist, und ist nicht anonymisiert.
2. **Pflichtmail:** dann immer, auch an Ausgetretene, Gesperrte und trotz „keine“; sie verfällt nicht.
3. Sonst: jünger als ein Tag, die Person ist nicht gesperrt, die Vorliebe ist nicht `keine`, und die Vorliebe ist `alle` oder die Art hat `mail`.

Eine Mitgliedschaft ist keine Bedingung mehr (bisher `status = 'active'`): Empfänger sind auch Eltern ohne Mitgliedschaft und Ausgetretene.

**`private.push_zustellbar(p_empfaenger, p_art, p_angelegt_am)`:** die Art hat `push`, jünger als ein Tag, die Person ist nicht gesperrt und hat ein Gerät, das nicht stillgelegt ist.

**Unzustellbare Pflichtmail:** wie bisher. Hat die Person keine oder keine gültige Adresse, wird die Ankündigung beim Abholen verworfen; sie steht weiter in der App, und der Einzug läuft (Entscheidung 4).

**`public.ist_testadresse(p_email)`** wie bisher (Domains `example.org|com|net`, Endungen `.test`, `.example`, `.invalid`, `.localhost`, `.local`), für `authenticated` und `service_role`.

### 4.4 Personen ohne eigenen Zugang

Bisher gingen manche Nachrichten (`austritt`, `mandat_gesperrt`, `zahlen_beendet` …) nur an die Person selbst. Bei einem Kind ohne Zugang las sie niemand. Neu, an der einen Stelle `private.benachrichtigen`:

- Hat der Empfänger **keinen eigenen Zugang** (keine Anmeldung, oder der Zugang ist pausiert) und einen Vertreter, geht die Nachricht an den Vertreter; `betrifft` ist das Kind.
- Entsteht dadurch dieselbe Nachricht (Empfänger, betrifft, Art, Titel, Text) in derselben Transaktion zweimal, bleibt eine. So ändert sich nichts an den Stellen, die dem Vertreter schon eine Kopie schicken (`belegung_melden`, `veranstaltung_melden`).
- Ohne Zugang und ohne Vertreter entsteht die Nachricht wie bisher bei der Person.
- Ist der Vertreter, an den umgeleitet würde, selbst die handelnde Person, entsteht keine Nachricht: Er weiß von seiner eigenen Handlung. Ausgenommen ist die Pflichtmail (`lastschrift_angekuendigt`); sie entsteht immer (Entscheidung 9).
- Bei mehreren gültigen Vertretungen gilt die zuerst eingetragene (dann die Id). Heute verhindert ein eindeutiger Index zwei laufende Vertretungen eines Kindes.

## 5. Benachrichtigungen: Lesen und Geräte

Alle RPCs dieses Abschnitts gelten für die **handelnde Person** (die angemeldete), nicht für die betroffene: Benachrichtigungen und Geräte gehören dem, der angemeldet ist.

| RPC | Inhalt | Bisher |
|---|---|---|
| `meine_benachrichtigungen(p_limit integer default 30)` → Tabelle | `id`, `art`, `gruppe`, `titel`, `text`, `gelesen_am`, `angelegt_am`, `betrifft_id`, `betrifft_name` (leer, wenn es die Person selbst ist), `veranstaltung_id`, `belegung_id`. Ungelesene zuerst, dann neueste. `p_limit` 1 bis 200 | `my_notifications` |
| `meine_ungelesenen()` → integer | Zahl der ungelesenen | `my_unread_notification_count` |
| `benachrichtigungen_gelesen(p_ids uuid[] default null)` → integer | setzt `gelesen_am` für eigene ungelesene; ohne Liste alle | `mark_notifications_read` |

Ohne Anmeldung: „Bitte melde dich an.“

### 5.1 `push_geraete` (bisher `push_tokens`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `person_id` | uuid | `member_id` | Pflicht; `cascade` |
| `token` | text | `token` | Pflicht, eindeutig, 1 bis 500 Zeichen |
| `plattform` | text | `platform` | `ios`, `android` |
| `anbieter` | text | `provider` | `apns`, `fcm` |
| `geraetename` | text | `device_name` | höchstens 100 Zeichen |
| `angelegt_am`, `zuletzt_gesehen_am` | timestamptz | | |
| `stillgelegt_am` | timestamptz | `disabled_at` | |

RLS an. Lesen: nur die eigene Person. Die Verwaltung liest keine Token mehr (bisher alle). Kein Schreibrecht.

| RPC | Inhalt | Bisher |
|---|---|---|
| `push_geraet_anmelden(p_token, p_plattform, p_anbieter, p_geraetename default null)` → void | Prüfungen und Wortlaut wie `register_push_token`; neu mit eigener Meldung für die Plattform: „Unbekannte Plattform "%".“ | `register_push_token` |
| `push_geraet_abmelden(p_token)` → boolean | löscht das eigene Gerät; `false`, wenn es keins war | `remove_push_token` |
| `push_geraet_aktiv(p_token)` → boolean | wie bisher | `push_token_aktiv` |

- **Konto löschen** (`private.konto_loeschen_ausfuehren`, Paket 2/4) löscht auch die Push-Geräte der Person.
- **Sperre:** Die Geräte bleiben; gesperrte Personen bekommen nichts (4.3).

### 5.2 Onboarding-Schritt `einstellungen`

`private.onboarding_schritte` (Paket 2) bekommt den Schritt `einstellungen`, wie bisher kein Pflichtschritt: erledigt, wenn `mailbenachrichtigung` einen Wert hat oder ein Push-Gerät angemeldet ist. `mein_onboarding` liefert dazu die aktuelle Wahl. Gespeichert wird über die RPC für Merkmale aus Paket 2.

## 6. Versand

### 6.1 Abholen

Vier RPCs, **nur für `service_role`**. Bisher durfte sie auch ein Admin direkt aufrufen und bekam so Adressen, Texte und Token, ohne dass etwas verschickt wurde. Der Handanstoß durch die Verwaltung bleibt möglich: Er geht über die Edge Function, die selbst mit dem Dienstschlüssel abholt (Phase 2).

| RPC | Inhalt | Bisher |
|---|---|---|
| `mails_abholen(p_limit integer default 200)` → Tabelle | wie `claim_notification_mails`: Advisory-Lock; Unzustellbares wird verworfen (`gemailt_am`, `mail_verworfen_am`); vom Rest je Empfänger höchstens 20, nach `rang`, Zeit, Id; `for update skip locked`; `gemailt_am` gesetzt. Je Empfänger eine Zeile: `empfaenger_id`, `email`, `vorname`, `ids`, `eintraege` | `claim_notification_mails` |
| `mails_freigeben(p_ids uuid[])` → integer | setzt `gemailt_am` zurück. Neu: nur für Einträge, die in der letzten Stunde abgeholt und nicht verworfen wurden. Ältere lassen sich nicht erneut in den Versand stellen | `release_notification_mails` |
| `pushes_abholen(p_limit integer default 200)` → Tabelle | ebenso mit `gepusht_am`, `push_verworfen_am`; dazu `geraete` als Liste aus `token` und `anbieter` | `claim_notification_pushes` |
| `pushes_freigeben(p_ids uuid[])` → integer | wie bei den Mails | `release_notification_pushes` |
| `push_geraet_stilllegen(p_token text)` → void | setzt `stillgelegt_am` | `disable_push_token` |

`eintraege` ist eine Liste aus `art`, `gruppe`, `titel`, `text`, `angelegt_am`, `betrifft_name`, `veranstaltung_id`, `belegung_id`, nach Zeit.

Das Abholen beendet die Fenster, in denen Paket 5 Gegenstücke aufhebt (`belegung_melden`: solange weder gemailt, gepusht noch gelesen). Das ist gewollt und bleibt.

### 6.2 Zeitgeber

Bisher lagen die Zeitgeber als Snippets vor, von Hand je Umgebung. Neu stehen sie in der Migration:

- Erweiterung `pg_net`.
- `private.versand_anstossen(p_funktion text)`: liest aus dem Vault `funktionen_url` und `dienst_schluessel` und schickt einen POST an `<funktionen_url>/<p_funktion>`. Fehlt eines der beiden Geheimnisse, tut sie nichts.
- `pg_cron`: `benachrichtigungs-mails` alle 5 Minuten (`notification-mails`), `benachrichtigungs-pushes` jede Minute (`notification-pushes`).

Die beiden Geheimnisse trägt je Umgebung ein Mensch ein (Dashboard, nicht im Repo). Lokal und in den Tests fehlen sie; die Tests prüfen, dass der Lauf dann nichts tut. Die Snippets unter `supabase/snippets/` zu den Zeitgebern entfallen.

### 6.3 Aufräumen

`private.benachrichtigungen_aufraeumen()`, täglich 03:41 UTC (bisher `alte-benachrichtigungen`): löscht wie bisher alle Benachrichtigungen, die älter als drei Monate sind, gelesen oder nicht (Entscheidung 7).

## 7. Schnittstelle für Phase 2

Was die Edge Functions künftig aufrufen (zur Kontrolle, nicht in diesem Paket umzuschreiben):

| Function | Ruft |
|---|---|
| `notification-mails` | `mails_abholen`, `mails_freigeben`; für den Handanstoß `ich` |
| `notification-pushes` | `pushes_abholen`, `pushes_freigeben`, `push_geraet_stilllegen`; `ich` |
| `member-login` | `ich`, `ist_testadresse`, die RPCs aus den Paketen 1 und 2; die Prüfung „Konto der Theke“ macht `anmeldung_verknuepfen`, die Function liest `kiosk_geraete` nicht mehr; neu: Konto für ein Thekengerät anlegen und `kiosk_geraet_anlegen` |
| `mitgliedsantrag` | unverändert (Paket 2) |

## 8. Protokoll

- Gelesen wird wie bisher direkt (Policy `protokoll_lesen`, volle Rechte); eine Lese-RPC gibt es nicht.
- **Aufbewahrung:** `private.protokoll_aufraeumen()`, monatlich am 3. um 03:20 UTC: löscht Einträge, die älter sind als `protokoll.aufbewahrung_tage` (1095). Der alte Stand versprach das, baute es aber nie.

## 9. Abschluss der Phase 1

1. **`supabase/tests/alt/` wird leer.** Für jede verbliebene Testfunktion gilt genau eines:
   - Die Regel gilt und ist im neuen Stand nicht getestet: in die passende neue Datei übernehmen (auch Reste der Pakete 1 bis 4).
   - Die Regel gilt und ist schon getestet: löschen, im PR mit dem neuen Test benennen.
   - Die Regel gilt nicht mehr: löschen, im PR mit dem Grund (Entscheidung oder Zielbild).
   Der alte Seed `alt/seed.sql` entfällt. `alt/17` und `alt/45` (Mannschaften) entfallen ganz.
2. **`docs/umbau/funktionen.md`:** Abschnitt „Paket 8“ gefüllt; keine alte Funktion ohne Nachfolger oder „entfällt“.
3. **Schlussprüfungen** als Tests über den ganzen Stand:
   - jede Tabelle in `public` hat RLS und kein Schreibrecht für `authenticated` und `anon`
   - jede Funktion in `public` und `private` hat `search_path = ''`; keine in `private` ist für `anon`, `authenticated` oder `public` ausführbar, außer der Liste aus Paket 1
   - jede RPC in `public` weist `anon` ab; Ausnahmen stehen in einer Liste im Test
   - kein `current_date` und kein `now()::date` als „heute“; keine Umschreibungen (ae, oe, ue, ss) in Meldungen
   - jeder Freitext hat eine Längenregel
   - jede Art aus `private.benachrichtigen` steht im Katalog; jede Einstellung, die eine Funktion liest, gibt es
4. **Seed:** ein Thekenkonto `theke@tcm.local` mit dem Gerät „Theke Clubheim“, ein Push-Gerät, einige gelesene und ungelesene Benachrichtigungen; `buchungsmail` raus aus dem Seed.

## 10. Tests

Dateien: `26_theke.sql`, `27_einstellungen.sql`, `28_benachrichtigungen.sql`, `29_versand.sql`, `30_schluss.sql`. Pflicht:

1. Theke: Gerät anlegen (Konto einer Person abgewiesen), stilllegen (danach keine Theke), `ich()` als Theke, `theke_melden`, Rechte je RPC.
2. Die Theke bucht und storniert: Gerät an der Entnahme, `zuletzt_gesehen_am`, Protokoll; `verzeichnis`, `buchungsregeln`, `getraenkekarte` mit echtem Gerät.
3. `anmeldung_verknuepfen` weist ein Konto der Theke ab.
4. Einstellungen lesen: Mitglied und Theke sehen keine Zeile mit `nur_verwaltung`, insbesondere nicht die IBAN; volle Rechte alles.
5. `einstellungen_setzen`: jede Prüfung mit Wortlaut; alles oder nichts; Platzwart und Mitglied abgewiesen; IBAN im Protokoll maskiert; jede Art von Wert, auch `liste`.
6. Katalog: Fremdschlüssel greift; Pflichtmail nicht abschaltbar; Rechte.
7. `mail_zustellbar` und `push_zustellbar`: jede Bedingung einzeln; Pflichtmail an Ausgetretene, Gesperrte und trotz „keine“; Eltern ohne Mitgliedschaft bekommen Mail.
8. Unzustellbare Pflichtmail wird verworfen, bleibt in der App, und es entsteht kein Hinweis.
9. Ohne Zugang geht die Nachricht an den Vertreter; keine Doppel bei `belegung_melden` und `veranstaltung_melden`; ohne Vertreter bleibt sie bei der Person.
10. Lesen, Zählen, Abhaken: nur eigene; Elternteil sieht `betrifft_name`; Grenzen von `p_limit`.
11. Push-Geräte: anmelden, Umzug eines Tokens, fremdes aktives Token abgewiesen, abmelden, RLS; Konto löschen räumt sie.
12. Abholen: nur `service_role` (Admin abgewiesen); kein Doppelversand; Bündelung; Rang (eine Flut hält die Pflichtmail nicht auf); je Empfänger höchstens 20; Mail und Push stören sich nicht; Freigeben nur frisch Abgeholtes.
13. Zeitgeber: ohne Geheimnisse geschieht nichts; die Jobs stehen in `cron.job`.
14. Aufräumen: Benachrichtigungen nach drei Monaten, Protokoll nach der Einstellung.
15. Onboarding: Schritt `einstellungen` erledigt durch Merkmal oder Gerät, nie Pflicht.
16. Die Schlussprüfungen aus 9.3.

## 11. Auftrag für Paket 8

1. Branch `feature/umbau-08-uebriges` von `origin/umbau`.
2. **Migrationen,** jeweils neu, je Datei ein Commit mit ihren Tests:
   - `20270101002400_theke.sql`: Abschnitt 2
   - `20270101002500_einstellungen.sql`: Abschnitte 3 und 8
   - `20270101002600_benachrichtigungen.sql`: Abschnitte 4 und 5
   - `20270101002700_versand.sql`: Abschnitt 6
3. **Abschluss** nach Abschnitt 9 in eigenen Commits.
4. `pnpm db:reset && pnpm verify:ci` grün, vorher `migrations-pruefer` und `pruefer`, dann PR nach `umbau` nach der Vorlage, mit der Tabelle „alte Meldung, neue Meldung“ und der Tabelle der alten Tests (übernommen, schon getestet, entfällt).

Den `migrations-pruefer` ausdrücklich ansetzen auf: (a) was Theke und Mitglieder aus `einstellungen` lesen, (b) wer Benachrichtigungen, Token und Adressen lesen oder abholen kann, (c) Doppelversand, verlorene oder ewig hängende Benachrichtigungen, (d) die Umleitung an den Vertreter: Schleifen, Doppel, falscher Empfänger, (e) `ist_theke()` überall, wo die Pakete 1 bis 7 sie fragen.

**Nicht anfassen:** wie in Teil 1; insbesondere `supabase/functions`, `packages/`, `apps/`, `.github/`, `deploy/`. `supabase/config.toml` bleibt unverändert (Entscheidung 8). **Unklares:** als Frage in den PR, nicht raten.

## 12. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Mitglieder und Theke lasen alle Einstellungen, auch die IBAN des Vereins | nur Zeilen ohne `nur_verwaltung` |
| `set_setting` je Wert, ohne Grenzen | `einstellungen_setzen`, alles oder nichts, Grenzen und Regeln in der Datenbank |
| Kanäle als Text mit Kommas, Gruppe im Code der Vorlagen | Katalog `benachrichtigungsarten` mit Fremdschlüssel |
| Vorabankündigung nur an aktive Mitglieder, nicht an Abbesteller | immer per Mail |
| Mail und Push nur an `status = 'active'`; Gesperrte bekamen weiter alles | ohne Bedingung an die Mitgliedschaft; Gesperrte bekommen nur die Pflichtmail |
| Nachrichten an Kinder ohne Zugang las niemand | gehen an den Vertreter |
| Merkmal „E-Mails zu Buchungen“ | „E-Mail-Benachrichtigungen“, in der Migration |
| Admins lasen alle Benachrichtigungen und alle Push-Token | nur der Empfänger |
| Admins konnten die Abhol-RPCs direkt aufrufen und beliebig Altes freigeben | nur der Dienst; Freigeben nur frisch Abgeholtes |
| Mitglieder setzten `read_at` direkt | RPC |
| Protokoll wuchs ohne Grenze | Aufbewahrung nach Einstellung |
| Zeitgeber für Mail und Push als Snippet von Hand | Migration; je Umgebung nur zwei Geheimnisse |
| Thekengeräte nur per SQL anzulegen | RPCs |
| Welches Gerät gebucht hat, stand nirgends | `entnahmen.kiosk_geraet_id` |
| `last_seen_at` nur beim Buchen | auch über `theke_melden` |

## 13. Entscheidungen von Lucas (09.12.2026)

1. **Theke ohne PIN:** bleibt. Neu steht das Gerät an der Entnahme, und Geräte lassen sich in der Verwaltung anlegen und stilllegen (2).
2. **Einstellungen lesen:** Zeilen zu SEPA, Einzug, Antrag, Konto und Protokoll liest nur, wer volle Rechte hat; Mitglieder und Theke den Rest (3.1).
3. **Kanäle je Art:** wie in 4.2.
4. **Unzustellbare Vorabankündigung:** wie bisher, kein Hinweis an die Verwaltung, der Einzug läuft (4.3).
5. **Personen ohne eigenen Zugang:** Die Nachricht geht an den Vertreter (4.4).
6. **Gesperrte Personen:** bekommen weder Mail noch Push, außer der Pflichtmail (4.3).
7. **Aufbewahrung:** Benachrichtigungen werden nach drei Monaten gelöscht, alle. Das Protokoll nach `protokoll.aufbewahrung_tage`, einstellbar (6.3, 8).
8. **`double_confirm_changes` bleibt an:** Wer seine Anmelde-Adresse ändert, bestätigt weiter an der alten und an der neuen Adresse. Kommt jemand nicht mehr an das alte Postfach, ändert der Vorstand die Adresse. Das weicht vom Zielbild ab („Eigene Daten ändern“, letzter Satz); `supabase/config.toml` bleibt unverändert und wird in diesem Paket nicht angefasst.

Nach der Durchsicht des PR #228 (09.12.2026):

9. **Vertreter handelt selbst:** Keine umgeleitete Nachricht an ihn, außer der Pflichtmail (4.4).
10. **Storno an der Theke:** `kiosk_geraet_id` bleibt das buchende Gerät (2.3).
11. **Stapel bei Forderungen** (`zahlungen_erfassen`, `forderungen_erlassen`, Paket 4): Eine doppelte Id zählt einmal. Eine leere Auswahl liefert 0, ohne Sammeleintrag im Protokoll.
12. **`einzuege.einzugstag`:** Keine eigene Sperre nötig; keine RPC ändert ihn, Clients schreiben nicht.
13. **Abholen, Freigeben, Stilllegen:** nur der Dienst (6.1).
14. **Vorstand mit offenem Onboarding:** hat volle Rechte, ist aber nicht `ist_mitglied`.
15. **Notfallkontakt:** Beim Speichern gehören Name und Telefon zusammen, beides oder keins: „Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins.“ Geprüft wird die Eingabe (`private.person_eingabe`), kein Constraint, damit Altdaten aus dem Import stehen bleiben dürfen.
16. **Import und Onboarding:** wird beim Import entschieden.
17. **Testdomain:** `@zztest-verein.de` nur für `tests.mailadresse`, weil die Tests eine zustellbare Adresse brauchen.
18. **`pg_net`:** Leserechte von `anon` und `authenticated` auf `net.http_request_queue` und `net._http_response` lassen sich in der Migration nicht entziehen (die Tabellen gehören `supabase_admin` und sind für PUBLIC freigegeben). Es bleibt beim Hinweis in `docs/goLive.md`: `net` nie in `api.schemas`.
