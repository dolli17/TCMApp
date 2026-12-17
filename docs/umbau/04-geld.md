# Umbau, Teil 4: Geld

Stand: 08.12.2026 · Status: **zur Umsetzung.** Fachliche Grundlage ist `docs/datenmodell-zielbild.md`, Abschnitte „Zahlerkonto“, „Geld“ und „Sicherheit“. Die Regeln für den ganzen Umbau stehen in Teil 1, Abschnitt 1, und gelten unverändert. Was hier nicht steht, wird nicht mitgebaut; fällt etwas auf, kommt es als Frage in den PR.

Wer umsetzt, liest zuerst: `CLAUDE.md`, `supabase/CLAUDE.md`, das Zielbild, Teil 1 (Abschnitte 1 und 3), Teil 2 (Abschnitte 6 und 7.5), Teil 3 (Abschnitte 2.6, 6 und 7), dann dieses Dokument.

## 1. Umfang und Grenzen

**In Paket 4:**

- Bankverbindungen und Mandate, im Konto und in der Verwaltung
- Zahlungen und der berechnete Stand einer Forderung
- Forderungen von Hand: anlegen, Zahlung erfassen, erlassen, stornieren
- Einzüge, Lastschriften, Posten; Vorabankündigung; Daten für die Bankdatei
- Rückgaben mit Folge und Bankgebühr
- der Monatslauf am 1. und der tägliche Lauf
- Zahlerkonto: Lesen, „Zahlen beenden“
- „Ohne Mandat“: Liste und Erinnerung
- der Schritt `mandat` im Onboarding, die Hindernisse beim Löschen des Kontos

**Was sich gegenüber heute grundsätzlich ändert:**

| Heute | Neu |
|---|---|
| Stand der Forderung als Spalte, von acht Funktionen gesetzt | Stand wird aus Zahlungen, Lastschriften und Rückgaben berechnet |
| „bezahlt“ ist ein Stand ohne Beleg | jede Bewegung ist eine Zeile in `zahlungen`, nur anlegen |
| Posten hängen direkt am Einzug | dazwischen die Lastschrift je Zahler mit eigenem Stand |
| Forderung gilt mit dem Erzeugen der Datei als eingereicht | erst mit „eingereicht“ |
| Abschluss von Hand nach 56 Tagen | Lastschrift gilt 5 Bankarbeitstage nach dem Einzugstag als eingezogen; eine Rückgabe geht auch danach |
| Datei erzeugt und nie eingereicht: der Einzug hängt | „Datei verwerfen“ und „Einzug abbrechen“ |
| Bank lehnt die Datei ab: kein Weg | „Bank hat die Datei abgelehnt“ |
| Rückläufer: Freitext, Forderung geht immer in den nächsten Einzug | Rückgabe mit Folge, Bankgebühr, auf Wunsch Sperre des Mandats |
| Erlass ist auch Storno | getrennt: Erlass ist eine Zahlung; nach einem Storno ist der Zeitraum nicht gesperrt, eine neue Forderung von Hand ist möglich |
| Mandat „erloschen“ wird nur berechnet, das Mandat bleibt aktiv | der tägliche Lauf setzt den Stand |
| Mandat ändert nur der Vorstand, in zwei Schritten | die Person ersetzt ihre Bankverbindung selbst |
| Sequenztyp FRST am Mandat, in der Datei immer RCUR | es gibt nur RCUR, das Feld entfällt |
| Einzugstag ohne Blick auf Wochenenden und Feiertage | immer ein Bankarbeitstag |
| zwei Einzugswege nebeneinander | einer |
| jeder zahlt selbst | der Elternteil zahlt für seine Kinder, eine Lastschrift je Zahler |

**Nicht in Paket 4:**

| Was | Kommt in |
|---|---|
| Getränkemonat schließen und abrechnen | Paket 6; der Monatslauf hat dafür eine Erweiterungsstelle (7.1) |
| Gastgebühr, Veranstaltungsgebühr, Arbeitsdienst als Forderung | Pakete 5 und 7; sie nutzen `private.forderung_anlegen` (4.1) |
| Versand der Mails | Paket 8; Paket 4 legt Benachrichtigungen an und nennt die Pflicht-Arten (7.4) |
| Erzeugen der XML-Datei (`pain.008`) | Phase 2, `packages/core`; Paket 4 liefert die Daten und vermerkt das Ergebnis (6.4) |
| Import aus eBuSy | Phase 5; Mandate werden nicht übernommen |

## 2. Tabellen

Für alle neuen Tabellen gilt: RLS an, Lesen nur mit vollen Rechten, kein Schreibrecht für `authenticated`. Personen und Zahler lesen über die RPCs aus Abschnitt 8. Alle bekommen den Protokoll-Trigger aus Paket 1; bei `bankverbindungen` ohne die IBAN.

Neue Typen:

- `mandatsstand`: `aktiv`, `gesperrt`, `widerrufen`, `erloschen`
- `zahlungsweg`: `lastschrift`, `ueberweisung`, `bar`, `erlass`
- `zahlungsquelle`: `lastschrift`, `rueckgabe`, `hand`
- `einzugsstand`: `entwurf`, `datei_erzeugt`, `eingereicht`, `abgeschlossen`, `abgebrochen`
- `lastschriftstand`: `geplant`, `eingereicht`, `eingezogen`, `zurueckgegeben`, `verworfen`
- `rueckgabefolge`: `erneut`, `bezahlt`, `storniert`, `melden`

### 2.1 `bankverbindungen` (bisher `bank_accounts`)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `person_id` | uuid, Pflicht | → `personen`, `on delete restrict` |
| `iban_verschluesselt` | bytea | `pgp_sym_encrypt` mit dem Vault-Secret `iban_schluessel`; leer nach „Konto löschen“ |
| `iban_fingerabdruck` | bytea | HMAC-SHA256 der IBAN mit demselben Schlüssel; leer nach „Konto löschen“ |
| `iban_ende` | text | die letzten vier Zeichen |
| `inhaber` | text | höchstens 70 Zeichen |
| `bank_name` | text | höchstens 100 Zeichen |
| `aktiv` | boolean | Vorgabe `true` |
| `angelegt_am`, `angelegt_von` | | |

- Eine Bankverbindung wird nie geändert. Ein Trigger lässt nur zu: `aktiv` auf `false`, und das Leeren der Personendaten durch „Konto löschen“.
- Dieselbe IBAN bei mehreren Personen ist erlaubt.
- `authenticated` bekommt kein Leserecht auf `iban_verschluesselt` und `iban_fingerabdruck`, auch nicht mit vollen Rechten. Die volle IBAN verlässt die Datenbank nur über `einzug_datei_daten` (6.4).
- Das Vault-Secret legt die Migration an, wenn es fehlt, wie `ip_hash_pepper` in Paket 2.

### 2.2 `mandate` (bisher `sepa_mandates`)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `person_id` | uuid, Pflicht | → `personen`, `on delete restrict` |
| `bankverbindung_id` | uuid, Pflicht | → `bankverbindungen`, `on delete restrict`; dieselbe Person |
| `referenz` | text, Pflicht | eindeutig, höchstens 35 Zeichen |
| `erteilt_am` | date, Pflicht | nicht in der Zukunft |
| `stand` | `mandatsstand` | Vorgabe `aktiv` |
| `zuletzt_genutzt_am` | date | Einzugstag der letzten eingereichten Lastschrift |
| `erteilt_online_am` | timestamptz | leer heißt: vom Vorstand erfasst |
| `mandatstext`, `inhaber_bestaetigt` | text | Pflicht, wenn `erteilt_online_am` gesetzt ist |
| `gesperrt_am`, `gesperrt_von`, `sperrgrund` | | `sperrgrund` höchstens 500 Zeichen |
| `beendet_am` | date | Tag von Widerruf oder Erlöschen |
| `angelegt_am`, `angelegt_von` | | |

- Je Person höchstens ein Mandat mit Stand `aktiv` oder `gesperrt` (eindeutiger Teilindex).
- **Gültig für einen Einzug** ist ein Mandat mit Stand `aktiv` und `erteilt_am` nicht nach dem Einzugstag.
- **Referenz:** `TCM-<JJJJ>-<laufende Nummer, fünfstellig>` aus einer Sequenz, zum Beispiel `TCM-2027-00042`.
- **Erlöschen:** 36 Monate nach `zuletzt_genutzt_am`, sonst nach `erteilt_am`. Den Stand setzt der tägliche Lauf (7.2).
- **Kein Sequenztyp.** Seit November 2016 darf auch die erste Lastschrift eines Mandats als `RCUR` eingereicht werden. Jede Lastschrift ist `RCUR`.
- Übergänge: `aktiv` ↔ `gesperrt`; `aktiv` oder `gesperrt` → `widerrufen`; `aktiv` oder `gesperrt` → `erloschen`. Aus `widerrufen` und `erloschen` führt nichts zurück.

### 2.3 `zahlungen` (neu)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `forderung_id` | uuid, Pflicht | → `forderungen`, `on delete restrict` |
| `betrag_cent` | integer, Pflicht | der volle Betrag der Forderung, plus oder minus |
| `datum` | date, Pflicht | nicht in der Zukunft |
| `weg` | `zahlungsweg` | |
| `quelle` | `zahlungsquelle` | |
| `lastschrift_id` | uuid | → `lastschriften`; Pflicht bei Quelle `lastschrift` und `rueckgabe` |
| `rueckgabe_id` | uuid | → `rueckgaben`; gesetzt, wenn die Zahlung aus einer Rückgabe oder ihrer Folge stammt |
| `notiz` | text | höchstens 500 Zeichen |
| `gebucht_von` | uuid | → `personen`, `on delete set null`; leer beim Lauf |
| `angelegt_am` | timestamptz | |

- **Nur anlegen.** Ein Trigger verbietet Ändern und Löschen; ausgenommen ist `gebucht_von` auf leer durch „Konto löschen“.
- **Keine Teilzahlung.** Ein Trigger prüft: `abs(betrag_cent)` ist der Betrag der Forderung, und die Summe aller Zahlungen der Forderung ist danach 0 oder der Betrag, ebenso die Summe je Weg. Eine Gegenzahlung hebt also nur eine Zahlung desselben Wegs auf.
- Eine falsche Zahlung wird mit einer Gegenzahlung aufgehoben (5.3), nie gelöscht.

### 2.4 `einzuege` (bisher `debit_batches`)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `einzugstag` | date, Pflicht | ein Bankarbeitstag |
| `bezeichnung` | text, Pflicht | Vorgabe „Einzug TT.MM.JJJJ“ |
| `automatisch` | boolean | Vorgabe `false` |
| `stand` | `einzugsstand` | Vorgabe `entwurf` |
| `arten` | `forderungsart[]` | leer heißt alle |
| `datei_pfad` | text | Pfad im Bucket `sepa` |
| `glaeubiger_id`, `pain_version` | text | beim Erzeugen der Datei festgehalten |
| `summe_cent`, `anzahl` | integer | Summe und Zahl der Lastschriften, die nicht verworfen sind |
| `eingereicht_am` | date | |
| `abgeschlossen_am`, `abgebrochen_am` | timestamptz | |
| `abbruch_grund` | text | höchstens 500 Zeichen |
| `angelegt_am`, `angelegt_von` | | `angelegt_von` leer beim Lauf |

Je Monat höchstens ein Einzug mit `automatisch = true`, der nicht abgebrochen ist.

### 2.5 `lastschriften` (neu)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `einzug_id` | uuid, Pflicht | → `einzuege`, `on delete restrict` |
| `zahler_id` | uuid, Pflicht | → `personen`, `on delete restrict` |
| `betrag_cent` | integer, Pflicht | größer 0; Summe der geltenden Posten |
| `kennung` | text, Pflicht | eindeutig; `TCM-` + 12 Hex-Zeichen des Einzugs + `-` + 12 Hex-Zeichen der Lastschrift |
| `mandat_id` | uuid, Pflicht | → `mandate`, `on delete restrict` |
| `mandatsreferenz`, `mandat_erteilt_am`, `bankverbindung_id` | | festgehalten beim Anlegen |
| `stand` | `lastschriftstand` | Vorgabe `geplant` |
| `angekuendigt_am` | timestamptz | |
| `angekuendigt_cent` | integer | der angekündigte Betrag; `betrag_cent` wird nie größer |
| `eingezogen_am` | date | |
| `angelegt_am` | timestamptz | |

Je Einzug und Zahler höchstens eine Lastschrift, die nicht verworfen ist.

### 2.6 `lastschrift_posten` (bisher `debit_items`)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `lastschrift_id` | uuid, Pflicht | → `lastschriften`, `on delete restrict` |
| `forderung_id` | uuid, Pflicht | → `forderungen`, `on delete restrict` |
| `betrag_cent` | integer, Pflicht | der Betrag der Forderung |
| `gilt` | boolean | Vorgabe `true` |
| `herausgenommen` | boolean | Vorgabe `false`; wahr, wenn die Forderung die Lastschrift im Entwurf verlassen hat (6.3). Nie zugleich mit `gilt`. |

- Eindeutig: `forderung_id`, solange `gilt`. Eine Forderung steckt also in höchstens einer lebenden Lastschrift.
- Ein Posten entsteht nur für eine Forderung, die in diesem Moment einziehbar ist. Ein Trigger sperrt dazu die Forderung, wie es Zahlung, Erlass und Storno von Hand tun; so gerät eine gleichzeitig bezahlte Forderung nicht in einen Einzug.
- `gilt` wird `false`, wenn die Lastschrift verworfen oder zurückgegeben wird oder die Forderung aus einer geplanten Lastschrift herausgenommen wird. Ein herausgenommener Posten gehört nicht zu einer späteren Rückgabe der Lastschrift. Posten werden nie gelöscht.

### 2.7 `rueckgaben` (neu)

| Spalte | Typ | Regel |
|---|---|---|
| `id` | uuid | PK |
| `lastschrift_id` | uuid, Pflicht | → `lastschriften`; eindeutig |
| `datum` | date, Pflicht | nicht in der Zukunft, nicht vor dem Tag des Einreichens |
| `grund` | text | höchstens 500 Zeichen |
| `bankgebuehr_cent` | integer | Vorgabe 0, nicht negativ |
| `gebuehr_forderung_id` | uuid | → `forderungen`; gesetzt, wenn die Gebühr weitergegeben wurde |
| `folge` | `rueckgabefolge` | |
| `mandat_gesperrt` | boolean | |
| `aufgeloest_am`, `aufgeloest_von`, `aufloesung` | | nur bei Folge `melden`; `aufloesung` ist `erneut`, `bezahlt` oder `storniert` |
| `erfasst_von`, `angelegt_am` | | `angelegt_am` mit `clock_timestamp()`, damit „die jüngste Rückgabe“ (3) auch innerhalb einer Transaktion eindeutig ist; `aufgeloest_von` nur zusammen mit `aufloesung` |

**Nur anlegen.** Ein Trigger verbietet Ändern und Löschen. Ausgenommen: Die drei Felder der Auflösung dürfen einmal gesetzt werden, und „Konto löschen“ leert die Personenverweise.

### 2.8 Änderungen an bestehenden Dingen

- **Einstellungen**, neu:

| Schlüssel | Vorgabe | Bedeutung |
|---|---|---|
| `sepa.glaeubiger_id` | leer | Gläubiger-Identifikationsnummer |
| `sepa.glaeubiger_name` | „TC Muckensturm e.V.“ | erscheint auf dem Kontoauszug |
| `sepa.glaeubiger_iban` | leer | Vereinskonto |
| `sepa.glaeubiger_bic` | leer | fehlt sie, trägt die Datei `NOTPROVIDED` |
| `sepa.pain_version` | `pain.008.001.08` | Format der Bankdatei |
| `einzug.automatisch` | wahr | der Monatslauf legt den Einzug an |
| `einzug.tag` | 15 | Einzugstag im Monat, 1 bis 28 |
| `einzug.vorlauf_tage` | 14 | Tage zwischen Ankündigung und Einzugstag |
| `einzug.mindestbetrag_cent` | 500 | je Zahler; darunter wartet der Betrag |
| `einzug.eingezogen_nach_tagen` | 5 | Bankarbeitstage nach dem Einzugstag |

- **Bucket `sepa`:** privat; Lesen und Anlegen nur mit vollen Rechten, kein Ändern, kein Löschen.
- **Nie leeren:** `truncate` scheitert auf allen Tabellen dieses Pakets, auch als Tabellenbesitzer.
- **`forderungen.betrag_cent`** ist fest, sobald es zur Forderung eine Zahlung oder einen Posten in einer Lastschrift gibt (Trigger, Entscheidung 2 zu PR #220).
- **`private.forderung_bezahlt`** und **`private.forderung_stornieren`** aus Paket 3 werden ersetzt (3 und 5.2).
- **`private.onboarding_schritte`**, **`private.konto_loeschen_hindernisse`** und das Löschen des Kontos aus Paket 2 werden ergänzt (9).
- **`private.zuordnung_setzen`** aus Paket 3 bekommt eine geänderte Korrektur (9).
- **`beitraege_vorschau`** aus Paket 3 bekommt `ohne_mandat` (9).

## 3. Stand einer Forderung

`private.forderung_stand(p_id uuid) → text` ist die einzige Stelle, die den Stand kennt. Die erste zutreffende Zeile gilt:

| Stand | Wenn |
|---|---|
| `storniert` | `storniert_am` ist gesetzt |
| `erlassen` | die Summe der Zahlungen mit Weg `erlass` ist der Betrag |
| `bezahlt` | die Summe aller Zahlungen ist der Betrag |
| `im_einzug` | es gibt einen geltenden Posten in einer Lastschrift mit Stand `eingereicht` |
| `angekuendigt` | es gibt einen geltenden Posten in einer Lastschrift mit Stand `geplant` |
| `zur_klaerung` | die jüngste Rückgabe einer Lastschrift dieser Forderung hat die Folge `melden` und ist nicht aufgelöst; Lastschriften, aus denen die Forderung herausgenommen wurde, zählen nicht |
| `ruecklaeufer` | die jüngste Rückgabe hat die Folge `erneut`, oder `melden` mit Auflösung `erneut` |
| `offen` | sonst |

- `private.forderung_bezahlt(p_id)` ist wahr bei `bezahlt` und bei `erlassen`.
- **Einziehbar** ist eine Forderung mit Stand `offen` oder `ruecklaeufer`, deren `faellig_ab` nicht nach heute liegt.
- **Zahler einer Forderung:** der Zahler ihrer Mitgliedschaft; ohne Mitgliedschaft `private.zahler_von(person_id)`; sonst die Person selbst. Er wird beim Anlegen der Lastschrift bestimmt und gilt für diese Lastschrift auch dann weiter, wenn der Zahler danach wechselt.

## 4. Bankverbindung und Mandat

### 4.1 Hilfsfunktionen

- `private.iban_gueltig(text) → boolean`: Großbuchstaben, ohne Leerzeichen, Prüfziffer mod 97, und die Länge je Land für die SEPA-Länder. Ein Land ohne bekannte Länge wird abgewiesen.
- `private.iban_verschluesseln`, `private.iban_entschluesseln`, `private.iban_fingerabdruck`.
- `private.mandatstext(p_name text, p_glaeubiger_id text, p_referenz text) → text`: fester Text des SEPA-Basislastschriftmandats, wie heute `private.sepa_mandatstext`.
- `private.gueltiges_mandat(p_person uuid, p_tag date) → uuid`.
- `private.braucht_mandat(p_person uuid) → boolean`: Die Person ist volljährig und hat eine laufende oder künftige Mitgliedschaft ohne Zahler, oder sie ist Zahler einer solchen, oder sie hat einziehbare Forderungen als Zahler. Eine minderjährige Person braucht nie selbst ein Mandat; ohne Zahler warten ihre Forderungen (Entscheidung 6).
- `private.forderung_anlegen(p_person uuid, p_mitgliedschaft uuid, p_art forderungsart, p_betrag_cent integer, p_bezeichnung text, p_zeitraum text, p_faellig_ab date) → uuid`: die eine Stelle, über die die Pakete 5 bis 7 Forderungen anlegen. Paket 3 legt seine Forderungen weiter selbst an.

### 4.2 RPCs im Konto

Alle gelten für die handelnde Person selbst. Mit dem Kopf `x-tcm-person` werden die schreibenden abgewiesen: „Für Kinder zahlst du über dein eigenes Mandat.“

| RPC | Wirkung | Ersetzt |
|---|---|---|
| `mandat_vorschau()` → jsonb | Mandatstext, Gläubiger, Vorschlag für den Kontoinhaber, `moeglich` (Gläubigerdaten vorhanden). Die Referenz steht erst im erteilten Mandat. | Teil von `my_onboarding` |
| `mandat_erteilen(p_iban text, p_inhaber text, p_zustimmung boolean)` → uuid | siehe 4.3 | `create_my_sepa_mandate` |
| `mein_mandat()` → jsonb | Referenz, erteilt am, Stand, Inhaber, Bank, `iban_ende`; dazu `braucht_mandat` und `zahlt_fuer` (Personen mit Name) | `mein_mandat` |
| `zahlen_beenden(p_person uuid)` | siehe 4.5 | neu |

### 4.3 `mandat_erteilen`

1. Die Person ist volljährig, sonst: „Ein Mandat erteilen Erwachsene. Für Kinder zahlt der Elternteil.“
2. `p_zustimmung` ist wahr, sonst: „Bitte bestätige das Mandat ausdrücklich.“ Ist das laufende Mandat gesperrt, weist die Funktion danach ab: „Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand.“ Ein gesperrtes ersetzt nur die Verwaltung mit `mandat_erfassen` (Entscheidung 5).
3. Gläubigername und Gläubiger-ID sind gesetzt, sonst: „Die Gläubigerdaten des Vereins fehlen noch. Bitte wende dich an den Vorstand.“
4. Die IBAN ist gültig, sonst: „Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.“
5. Inhaber: `p_inhaber`, sonst der eigene Name; höchstens 70 Zeichen.
6. **Bankverbindung:** Gibt es bei der Person schon eine aktive mit demselben Fingerabdruck und demselben Inhaber, wird sie genommen. Sonst entsteht eine neue; alle anderen der Person werden `aktiv = false`.
7. **Bisheriges Mandat** (`aktiv` oder `gesperrt`): wird `widerrufen`, `beendet_am` heute. Das ist das Ersetzen der Bankverbindung.
8. **Neues Mandat:** `aktiv`, `erteilt_am` heute, `erteilt_online_am`, Mandatstext, bestätigter Inhaber.
9. **Laufende Lastschriften des alten Mandats:**
   - Stand `geplant` in einem Einzug mit Stand `entwurf`: Mandat, Referenz, Datum und Bankverbindung der Lastschrift wechseln auf das neue Mandat.
   - sonst bleibt die Lastschrift, wie sie ist. Sie läuft noch über das alte Konto. Ist die Datei schon erzeugt, bekommt die Verwaltung die Nachricht `bankdatei_pruefen`. Seit TCM-123 muss sie die Datei deswegen nicht verwerfen: Wurde das Mandat nur durch ein neues ersetzt, nimmt `einzug_eingereicht` die Datei an (`private.mandat_ersetzt_gueltig`), und `mein_mandat` nennt der Person diese Einzüge unter `laufende_lastschriften`.
10. **Eigenes Mandat beendet den Zahler:** Hat die Person an einer Mitgliedschaft einen Zahler, wird er leer. Der bisherige Zahler bekommt die Nachricht „<Name> zahlt jetzt selbst“.

### 4.4 RPCs der Verwaltung

Alle verlangen volle Rechte.

| RPC | Wirkung | Ersetzt |
|---|---|---|
| `mandat_erfassen(p_person uuid, p_iban text, p_inhaber text, p_erteilt_am date)` → uuid | Mandat auf Papier: wie 4.3 ab Schritt 3, ohne Online-Nachweis, auch für eine Person ohne Zugang. Punkt 10 gilt nicht. | `add_bank_account`, `create_sepa_mandate` |
| `mandat_widerrufen(p_id uuid, p_am date default null)` | Stand `widerrufen`. Laufende Lastschriften siehe unten. | `revoke_sepa_mandate` |
| `mandat_sperren(p_id uuid, p_grund text)` | Stand `gesperrt`, Grund Pflicht. Laufende Lastschriften siehe unten. Nachricht an die Person. | neu |
| `mandat_entsperren(p_id uuid)` | Stand `aktiv` | neu |
| `zahler_setzen(p_mitgliedschaft uuid, p_zahler uuid)` | setzt oder leert den Zahler. Der Zahler ist volljährig und nicht die Person selbst. Den Zahler einer minderjährigen Person leeren geht nicht: „Für eine minderjährige Person muss jemand zahlen. Der Zahler lässt sich nur ersetzen.“ (Entscheidung 6) | neu |

**Laufende Lastschriften bei Widerruf und Sperre:**

- Stand `geplant`, Einzug im Stand `entwurf`: Die Lastschrift wird verworfen, ihre Forderungen sind wieder offen. Der Zahler bekommt `lastschrift_entfaellt`.
- Stand `geplant`, Einzug im Stand `datei_erzeugt`: abgewiesen mit „Für diese Person ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.“ Die Sperre aus einer Rückgabe (7.3) und das Erlöschen (7.2) weisen nicht ab; dort bekommt die Verwaltung die Nachricht `bankdatei_pruefen`, und `einzug_eingereicht` weist die Datei danach ab. Ein Wechsel des Mandats (4.3, Schritt 9) zählt nicht dazu.
- Stand `eingereicht`: Die Lastschrift läuft weiter.

### 4.5 `zahlen_beenden`

- Aufrufer ist der Zahler einer Mitgliedschaft der Person.
- Die Person ist volljährig, sonst: „Das Zahlen kannst du beenden, wenn <Vorname> 18 ist.“
- Der Zahler wird an allen Mitgliedschaften der Person leer.
- Die Person bekommt die Nachricht, ein eigenes Mandat zu hinterlegen.
- Was schon in einer Lastschrift steckt, wird noch beim bisherigen Zahler eingezogen.

## 5. Forderungen von Hand

Alle RPCs verlangen volle Rechte. Forderungen für sich selbst sind erlaubt.

### 5.1 Anlegen

`forderung_anlegen(p_person uuid, p_art forderungsart, p_betrag_cent integer, p_bezeichnung text, p_angaben jsonb default '{}')` → uuid

- `p_angaben`: `zeitraum`, `faellig_ab` (Vorgabe heute), `mitgliedschaft_id`.
- Jede Art außer `schluesselpfand`; das Pfand entsteht nur über den Schlüssel (Teil 3, Abschnitt 7).
- Betrag größer 0, Bezeichnung Pflicht.
- Ohne `mitgliedschaft_id` wird die laufende Mitgliedschaft der Person eingetragen, wenn es eine gibt.
- Ersetzt `create_manual_charge`.

### 5.2 Zahlung, Erlass, Storno

| RPC | Wirkung | Ersetzt |
|---|---|---|
| `zahlung_erfassen(p_forderung uuid, p_weg zahlungsweg, p_datum date default null, p_notiz text default null)` | Zahlung über den vollen Betrag. Weg nur `ueberweisung` oder `bar`. | `settle_charge_manually` |
| `forderung_erlassen(p_forderung uuid, p_grund text)` | Zahlung mit Weg `erlass`. Grund Pflicht, er steht in `notiz`. | `waive_charge` |
| `forderung_stornieren(p_forderung uuid, p_grund text)` | ruft `private.forderung_stornieren`. Grund Pflicht. | neu |
| `zahlungen_erfassen(p_forderungen uuid[], p_weg, p_datum, p_notiz)` → integer | Stapel, alles oder nichts; die Meldung nennt die Person | `settle_charges_manually` |
| `forderungen_erlassen(p_forderungen uuid[], p_grund text)` → integer | Stapel, alles oder nichts | `waive_charges` |

**Für alle drei gilt, je nach Stand:**

| Stand | Was geschieht |
|---|---|
| `offen`, `ruecklaeufer`, `zur_klaerung` | erlaubt |
| `angekuendigt`, Einzug im Stand `entwurf` | erlaubt; die Forderung wird aus der Lastschrift genommen (6.3) |
| `angekuendigt`, Einzug im Stand `datei_erzeugt` | „Für diese Forderung ist schon eine Bankdatei erzeugt. Bitte zuerst die Datei verwerfen.“ |
| `im_einzug` | „Diese Forderung steckt in einer eingereichten Lastschrift. Das geht erst, wenn die Lastschrift eingezogen oder zurückgegeben ist.“ |
| `bezahlt`, `erlassen` | Zahlung und Erlass: „Diese Forderung ist bereits bezahlt.“ beziehungsweise „… bereits erlassen.“ Storno: „Eine bezahlte Forderung lässt sich nicht stornieren. Nimm zuerst die Zahlung zurück.“ |
| `storniert` | „Diese Forderung ist bereits storniert.“ |

Eine Forderung im Stand `zur_klaerung` wird durch Zahlung, Erlass oder Storno aufgelöst: Die Rückgabe bekommt die Auflösung `bezahlt` oder `storniert`.

`private.forderung_stornieren` aus Paket 3 bekommt genau diese Prüfung. Steckt die Forderung in einer Datei oder einer eingereichten Lastschrift, bleibt sie stehen, und die Verwaltung bekommt eine Nachricht mit Person und Forderung (`storno_offen`). Die Korrektur der Beitragsart storniert Bezahltes nicht mehr, siehe 9.

### 5.3 Zahlung zurücknehmen

`zahlung_zuruecknehmen(p_forderung uuid, p_grund text)`

- Nur im Stand `bezahlt` oder `erlassen`, und nur, wenn die letzte Zahlung die Quelle `hand` hat. Eine Lastschrift nimmt nur die Rückgabe zurück.
- Legt die Gegenzahlung an: gleicher Weg, Betrag negativ, Grund in `notiz`.
- Die Forderung ist danach wieder `offen` oder `ruecklaeufer`.

## 6. Einzug

### 6.1 Bankarbeitstage

- `private.ist_bankarbeitstag(date) → boolean`: Montag bis Freitag, ohne die TARGET-Feiertage: 1. Januar, Karfreitag, Ostermontag, 1. Mai, 25. und 26. Dezember.
- `private.naechster_bankarbeitstag(date) → date`: der Tag selbst oder der nächste.
- `private.bankarbeitstage_nach(date, integer) → date`.
- `private.einzugstag_im_monat(date) → date`: der nächste Bankarbeitstag ab dem `einzug.tag` des Monats.

### 6.2 Anlegen und ankündigen

`private.einzug_anlegen(p_einzugstag date, p_arten forderungsart[], p_automatisch boolean, p_bezeichnung text) → uuid`, von beiden Wegen genutzt:

1. Der Einzugstag ist ein Bankarbeitstag und liegt mindestens `einzug.vorlauf_tage` nach heute. Meldungen:
   - „Der <Tag> ist kein Bankarbeitstag. Der nächste ist der <Tag>.“
   - „Zwischen Ankündigung und Abbuchung müssen <n> Tage liegen. Frühester Abbuchungstag ist der <Tag>.“
2. Alle einziehbaren Forderungen, auf Wunsch nur bestimmter Arten, je Zahler.
3. Je Zahler:
   - kein gültiges Mandat für den Einzugstag: keine Lastschrift
   - Summe unter `einzug.mindestbetrag_cent`: keine Lastschrift, der Betrag wartet
   - sonst eine Lastschrift mit ihren Posten, Stand `geplant`, Mandat festgehalten
4. Entsteht keine Lastschrift, entsteht auch kein Einzug. Von Hand: „Es gibt nichts einzuziehen. Die Gründe stehen in der Vorschau.“
5. **Vorabankündigung:** je Lastschrift eine Benachrichtigung an den Zahler, Art `lastschrift_angekuendigt`:
   - Titel: „Lastschrift am TT.MM.JJJJ“
   - Text: „Am TT.MM.JJJJ ziehen wir <Betrag> Euro von deinem Konto ein: <Bezeichnung>[ für <Vorname>]; … Mandat <Referenz>, Gläubiger-ID <ID>. Bitte sorge für Deckung.“
   - „für <Vorname>“ steht bei Forderungen anderer Personen.
6. Ein Sammeleintrag im Protokoll mit Zahl und Summe.

**RPCs,** alle mit vollen Rechten:

| RPC | Wirkung | Ersetzt |
|---|---|---|
| `naechster_einzugstag()` → date | frühester Einzugstag nach `einzug.tag`, Vorlauf und Bankarbeitstagen | `naechster_einzugstag` |
| `einzug_vorschau(p_einzugstag date, p_arten forderungsart[] default null)` | je Zahler: Name, Personen, Zahl der Forderungen, Summe, `grund` (leer heißt: wird eingezogen). Gründe: „Kein gültiges Mandat hinterlegt.“, „Das Mandat ist gesperrt.“, „Das Mandat ist erst nach dem Abbuchungstag erteilt.“, „Unter dem Mindestbetrag. Der Betrag geht beim nächsten Einzug mit.“ | `einzug_vorschau`, `einzug_gruppen` |
| `einzug_vorbereiten(p_einzugstag date, p_arten forderungsart[] default null, p_bezeichnung text default null)` → uuid | ruft `private.einzug_anlegen` | `einzug_vorbereiten` |

### 6.3 Stände schalten

`private.lastschrift_schalten(p_id uuid, p_stand lastschriftstand)` ist die einzige Stelle, die den Stand einer Lastschrift ändert. Sie prüft gegen diese Liste und führt die Folgen aus:

| Von → nach | Folge |
|---|---|
| `geplant` → `eingereicht` | keine weitere |
| `geplant` → `verworfen` | Posten `gilt = false`; Summe und Zahl des Einzugs neu |
| `eingereicht` → `eingezogen` | `eingezogen_am` (der Tag des Schaltens); `mandate.zuletzt_genutzt_am` = Einzugstag (Entscheidung 7); je geltendem Posten eine Zahlung: voller Betrag, Weg und Quelle `lastschrift`, Datum der Einzugstag |
| `eingereicht` → `zurueckgegeben` | Posten `gilt = false` |
| `eingereicht` → `verworfen` | Posten `gilt = false`; nur über „Bank hat die Datei abgelehnt“ |
| `eingezogen` → `zurueckgegeben` | Posten `gilt = false`; je Posten eine Gegenzahlung mit Quelle `rueckgabe` |

Jeder andere Übergang: „Dieser Schritt ist für die Lastschrift nicht möglich.“

**Forderung aus einer geplanten Lastschrift nehmen** (`private.forderung_aus_lastschrift`): nur im Einzug mit Stand `entwurf`. Der Posten wird `gilt = false` und `herausgenommen`, der Betrag der Lastschrift sinkt. Bleibt kein Posten, wird die Lastschrift verworfen; bleibt im Entwurf keine Lastschrift, wird der Einzug abgebrochen mit dem Grund „Keine Lastschrift mehr übrig.“ Der Zahler bekommt keine neue Nachricht; angekündigt war ein höherer Betrag.

**RPCs,** alle mit vollen Rechten:

| RPC | Erlaubt im Stand | Wirkung | Ersetzt |
|---|---|---|---|
| `lastschrift_verwerfen(p_id uuid)` | Einzug `entwurf` | Lastschrift `verworfen`; Nachricht an den Zahler (`lastschrift_entfaellt`) | `einzug_mitglied_entfernen` |
| `einzug_datei_daten(p_einzug uuid)` → jsonb | `entwurf` | siehe 6.4 | `debit_batch_payload` |
| `einzug_datei_vermerken(p_einzug uuid, p_pfad text, p_summe_cent integer, p_anzahl integer)` | `entwurf` | Stand `datei_erzeugt`; Summe und Zahl müssen stimmen | `mark_debit_batch_generated` |
| `einzug_datei_verwerfen(p_einzug uuid)` | `datei_erzeugt` | zurück auf `entwurf`, `datei_pfad` leer. Die Datei bleibt im Bucket liegen. | neu |
| `einzug_eingereicht(p_einzug uuid, p_am date default null)` | `datei_erzeugt` | Stand `eingereicht`; alle geplanten Lastschriften `eingereicht`. Prüft die Mandate wie `einzug_datei_daten` (6.4). | `mark_debit_batch_submitted` |
| `einzug_abbrechen(p_einzug uuid, p_grund text)` | `entwurf`, `datei_erzeugt` | alle Lastschriften `verworfen`, Stand `abgebrochen`; Nachricht an jeden Zahler (`lastschrift_entfaellt`) | `einzug_loeschen` |
| `einzug_abgelehnt(p_einzug uuid, p_grund text)` | `eingereicht` | „Bank hat die Datei abgelehnt“: alle Lastschriften `verworfen`, Stand `abgebrochen`. Nur solange keine Lastschrift eingezogen oder zurückgegeben ist. Keine Nachricht an die Zahler. | neu |

- Meldung bei falschem Stand: „Das geht im Stand <Stand> nicht.“ mit dem Wort der Oberfläche.
- Der Grund beim Abbrechen und Ablehnen ist freiwillig.
- Meldung bei falscher Summe: „Die erzeugte Datei passt nicht zum Einzug: <n> Lastschriften über <Betrag> stehen hier, gemeldet wurden <n> über <Betrag>.“
- Ein Einzug wird **abgeschlossen,** sobald keine seiner Lastschriften mehr `geplant` oder `eingereicht` ist. Das prüft `lastschrift_schalten` nach jedem Schritt.
- Ein Einzug wird nie gelöscht.

### 6.4 Daten für die Bankdatei

`einzug_datei_daten` liefert:

- **Kopf:** Gläubigername, Gläubiger-ID, IBAN und BIC des Vereins, Einzugstag, `pain_version`, Bezeichnung, eine Nachrichtenkennung (`TCM-` + 24 Hex-Zeichen des Einzugs).
- **Je geplanter Lastschrift:** Kennung, Name des Kontoinhabers, **IBAN im Klartext,** Betrag, Mandatsreferenz, Datum des Mandats, Verwendungszweck.
- **Verwendungszweck:** die Bezeichnungen der Posten, mit „, “ verbunden. Passt das nicht in 140 Zeichen: „<n> Posten, Einzelheiten in der App“.

Regeln:

- Fehlen Gläubiger-ID, Name oder IBAN des Vereins: „Die Gläubigerdaten des Vereins sind unvollständig.“
- Ist ein Mandat einer geplanten Lastschrift nicht mehr `aktiv`: „Das Mandat von <Name> ist nicht mehr gültig. Bitte die Lastschrift verwerfen.“
- Jeder Aufruf schreibt einen Protokolleintrag „Bankdatei erzeugt“, ohne IBAN.
- `einzug_datei_vermerken` hält `glaeubiger_id` und `pain_version` am Einzug fest.

## 7. Läufe

### 7.1 Monatslauf

`private.monatslauf(p_stichtag date default private.heute())`, über `pg_cron` am 1. jedes Monats um 04:00 UTC. Schritte in dieser Reihenfolge, jeder in einem eigenen Ausnahmeblock; scheitert einer, bekommt die Verwaltung eine Nachricht und die übrigen laufen:

1. `private.monatslauf_vorab(p_stichtag)`: **Erweiterungsstelle,** in Paket 4 leer. Paket 6 schließt hier den Getränkemonat.
2. `private.beitraege_nachziehen(p_stichtag)` aus Paket 3.
3. **Einzug:** Ist `einzug.automatisch` an und gibt es für den Monat noch keinen automatischen Einzug (Einzugstag ab dem Monatsanfang; ein eindeutiger Index je Monat sichert das), `private.einzug_anlegen` mit `private.einzugstag_im_monat`. Reicht der Vorlauf bis dahin nicht, der früheste mögliche Bankarbeitstag. Fehlen die Gläubigerdaten, entsteht kein Einzug, und die Verwaltung bekommt eine Nachricht.
4. **Erinnerung „ohne Mandat“:** Jeder Zahler mit einziehbaren Forderungen und ohne gültiges Mandat bekommt eine Benachrichtigung, Art `mandat_fehlt`: „Für <Betrag> Euro fehlt uns dein SEPA-Mandat. Bitte hinterlege es in deinem Konto.“ Ist das Mandat gesperrt, geht stattdessen nichts raus; das klärt der Vorstand. Eine minderjährige Person ohne Zahler bekommt keine Erinnerung; sie steht in `ohne_mandat`. Höchstens eine Erinnerung je Zahler und Monat.

`monatslauf_jetzt()` mit vollen Rechten startet den Lauf von Hand. Ein zweiter Lauf im selben Monat ändert nichts.

### 7.2 Täglicher Lauf

`private.geld_taeglich(p_stichtag date default private.heute())`, über `pg_cron` täglich um 04:30 UTC:

1. **Einziehen:** Jede Lastschrift mit Stand `eingereicht`, deren Einzugstag mindestens `einzug.eingezogen_nach_tagen` Bankarbeitstage zurückliegt, wird `eingezogen`. Das gilt für automatische und von Hand vorbereitete Einzüge. Jede Lastschrift läuft in einem eigenen Ausnahmeblock; scheitert eine, bleibt sie eingereicht, und die Verwaltung bekommt `lauf_gescheitert`.
2. **Erlöschen:** Mandate, die seit 36 Monaten ungenutzt sind, werden `erloschen`. Ausgenommen sind Mandate mit einer eingereichten Lastschrift oder einer geplanten in einer erzeugten Datei; sie werden gerade genutzt. Die Person bekommt eine Nachricht, wenn `private.braucht_mandat` wahr ist. Geplante Lastschriften im Entwurf werden verworfen; steckt eine schon in einer Datei, bekommt die Verwaltung `bankdatei_pruefen`.

### 7.3 Rückgabe

`rueckgabe_erfassen(p_lastschrift uuid, p_angaben jsonb)` → uuid, volle Rechte.

`p_angaben`: `datum` (Vorgabe heute), `grund`, `bankgebuehr_cent`, `folge` (Pflicht), `gebuehr_weitergeben` (boolean), `mandat_sperren` (boolean), `weg` (bei Folge `bezahlt`: `ueberweisung` oder `bar`).

1. Die Lastschrift hat den Stand `eingereicht` oder `eingezogen`, sonst: „Zurückgeben lässt sich nur eine eingereichte oder eingezogene Lastschrift.“
2. Die Lastschrift wird `zurueckgegeben` (6.3).
3. Die Folge gilt für alle Forderungen der Lastschrift:

| Folge | Wirkung | Nachricht an den Zahler |
|---|---|---|
| `erneut` | nichts weiter; die Forderungen gehen in den nächsten Einzug | „Die Lastschrift über <Betrag> Euro vom <Tag> kam zurück. Wir ziehen den Betrag mit dem nächsten Einzug erneut ein. Bitte sorge für Deckung.“ |
| `bezahlt` | je Forderung eine Zahlung mit dem gewählten Weg, Quelle `hand` | keine |
| `storniert` | je Forderung Storno mit dem Grund „Rücklastschrift“, ohne den Text aus `grund`; den sieht die Verwaltung an der Rückgabe (Entscheidung 1) | keine |
| `melden` | die Forderungen sind `zur_klaerung` | „Die Lastschrift über <Betrag> Euro vom <Tag> kam zurück. Der Vorstand meldet sich bei dir.“ |

4. **Bankgebühr weitergeben:** eine Forderung der Art `bankgebuehr` an den Zahler, „Bankgebühr zur Rücklastschrift vom <Tag>“, sofort fällig. Nur bei einer Gebühr größer 0.
5. **Mandat sperren:** wie `mandat_sperren`, mit dem Grund „Rücklastschrift vom <Tag>“, aber ohne abzuweisen, wenn eine Datei schon erzeugt ist (4.4).

Der `<Tag>` ist in der Nachricht an den Zahler der Einzugstag, in Gebühr und Sperrgrund das Datum der Rückgabe.

`rueckgabe_aufloesen(p_id uuid, p_folge rueckgabefolge, p_weg zahlungsweg default null)`: nur für eine Rückgabe mit Folge `melden`, die nicht aufgelöst ist. `p_folge` ist `erneut`, `bezahlt` oder `storniert` und wirkt wie oben auf alle Forderungen, die noch `zur_klaerung` sind. Lösen Zahlung, Erlass oder Storno von Hand die letzte Forderung in Klärung auf, gilt als Auflösung die letzte dieser Aktionen; ein Erlass zählt als `bezahlt`.

### 7.4 Pflicht-Arten der Benachrichtigung

`private.pflichtmail_arten() → text[]` liefert `{lastschrift_angekuendigt}`. Paket 8 verschickt diese Arten immer per Mail, auch an Ausgetretene und an Personen, die Mails abbestellt haben.

## 8. Lesen

### 8.1 Person und Zahler

| RPC | Liefert | Ersetzt |
|---|---|---|
| `meine_forderungen()` | Forderungen der Person aus `private.abrechnung_fuer()` und, ohne Kopf, zusätzlich die der Personen, für die sie zahlt. Je Zeile: Person, Art, Zeitraum, Bezeichnung, Betrag, fällig ab, Stand, `storno_grund`, Einzugstag der laufenden Lastschrift, `zahlt` (Name des Zahlers, wenn nicht die Person selbst). | `my_charges` |
| `meine_lastschriften()` | Lastschriften, deren Zahler die handelnde Person ist: Einzugstag, Betrag, Stand, Mandatsreferenz, Posten mit Bezeichnung, Betrag und Vorname; bei einer Rückgabe das Datum. Verworfene nur, wenn sie angekündigt waren. | neu |

Ein Zahlerkonto sieht damit Betrag, Bezeichnung, Person, Abbuchungstag und Rückläufer, und nichts sonst von der Person. `grund` und `bankgebuehr_cent` der Rückgabe und der Sperrgrund des Mandats gehen nicht an Mitglieder; der Storno-Grund nach einer Rückgabe ist nur „Rücklastschrift“.

### 8.2 Verwaltung

Alle mit vollen Rechten.

| RPC | Liefert | Ersetzt |
|---|---|---|
| `forderungen_uebersicht(p_filter jsonb default '{}')` | Filter: `stand`, `art`, `person_id`, `zeitraum`, `grenze` (Vorgabe 500). Je Zeile wie 8.1, dazu Zahler und `hat_mandat`. | `charge_overview` |
| `person_finanzen(p_person uuid)` | Bankverbindungen (ohne IBAN, mit `iban_ende`), Mandate mit Stand und Sperrgrund, Zahler und „zahlt für“, laufende Lastschriften | `member_finances` |
| `forderung_akte(p_forderung uuid)` | die Forderung mit Zahlungen, Posten, Lastschriften und Rückgaben in zeitlicher Folge | neu |
| `einzuege_uebersicht(p_grenze integer default 24)` | Einzüge mit Stand, Summe, Zahl, Zahl der Rückgaben | `debit_batch_overview` |
| `einzug(p_id uuid)` | Kopf und Lastschriften: Zahler, Personen, Arten, Betrag, Stand, Rückgabe mit Folge | `debit_batch_items`, `debit_batch_kinds` |
| `ohne_mandat()` | je Zahler ohne gültiges Mandat mit einziehbaren Forderungen: Name, Summe, Zahl, älteste Fälligkeit, Stand des Mandats (keins, gesperrt, erloschen, widerrufen), `kind_ohne_zahler` (eine minderjährige Person ohne Zahler) | neu |
| `klaerungen()` | Rückgaben mit Folge `melden`, die nicht aufgelöst sind: Zahler, Betrag, Datum, Grund | neu |

## 9. Ergänzungen an den Paketen 2 und 3

Per `create or replace` in den neuen Migrationen; kein Verhalten der Pakete 2 und 3 geht verloren.

- **`private.onboarding_schritte`:** neuer Schritt `mandat` nach `notfallkontakt`. Pflicht, wenn `private.braucht_mandat` wahr ist (für Minderjährige also nie); erledigt, wenn es ein Mandat mit Stand `aktiv` gibt. `mein_onboarding` liefert dazu `mandat_vorschau()`.
- **`private.konto_loeschen_hindernisse`:** zusätzlich
  - Forderungen der Person oder solche, für die sie Zahler ist, mit Stand `offen`, `ruecklaeufer`, `zur_klaerung`, `angekuendigt` oder `im_einzug`
  - die Person ist Zahler einer laufenden oder künftigen Mitgliedschaft (deckt die Meldung „Du zahlst noch für jemanden.“ aus Paket 2 ab)
- **Konto löschen:** Mandate der Person werden `widerrufen`, `mandatstext` und `inhaber_bestaetigt` leer. Bankverbindungen: `aktiv = false`, IBAN, Fingerabdruck, `iban_ende`, Inhaber und `bank_name` leer. Forderungen, Zahlungen, Lastschriften, Posten und Rückgaben bleiben als Belege; die Verweise auf die Person zeigen auf die anonymisierte Zeile. Die Bankdateien im Bucket bleiben.
- **Austritt:** ändert an Mandat und Bankverbindung nichts. Offene Forderungen gehen in den nächsten Einzug.
- **`beitraege_vorschau`:** zusätzlich `ohne_mandat`: Zahler der Forderungen des Laufs ohne gültiges Mandat, mit Summe.
- **`ich()`:** zusätzlich `braucht_mandat` und `hat_mandat`.
- **Korrektur der Beitragsart** (`private.zuordnung_setzen`, Entscheidung 4): Ein Beitrag des laufenden Jahres, der `bezahlt`, `erlassen`, `im_einzug` oder nach der Datei `angekuendigt` ist, bleibt stehen; für sein Jahr entsteht keine neue Forderung. Alle übrigen werden storniert und mit der neuen Art neu berechnet. Gesucht wird über die Mitgliedschaft, nicht nur über die heutige Zuordnung, damit auch eine zweite Korrektur im selben Jahr die stehen gebliebene Forderung findet. Je stehen gebliebener Forderung bekommt die Verwaltung die Nachricht `beitrag_korrektur` mit Person, Zeitraum, altem und neuem Betrag und gleicht von Hand aus. Die Korrektur scheitert daran nicht. Beiträge haben je Jahr eine Forderung; die Korrektur wirkt deshalb ab dem folgenden Jahr, wenn das laufende stehen bleibt.

## 10. Tests

`supabase/tests/11_mandate.sql`, `12_forderungen_zahlungen.sql`, `13_einzug.sql`, `14_rueckgaben_laeufe.sql`. Die alten Tests `04` (Bank und Mandat), `11` bis `14`, `23` (Mandat), `24`, `31` (Teil B1), `48` und `49` unter `supabase/tests/alt/` werden übersetzt oder mit Begründung gestrichen.

**Pflichtpunkte:**

1. **Stand:** Jede Zeile der Tabelle in Abschnitt 3 hat einen Test, auch die Reihenfolge (`storniert` vor `bezahlt`, `erlassen` vor `bezahlt`).
2. **Zahlungen nur anlegen:** Ändern und Löschen scheitern, auch als Tabellenbesitzer über die RPCs hinaus. Eine Teilzahlung und eine dritte Zahlung über den Betrag hinaus scheitern.
3. **Von Hand je Stand:** Jede Zeile der Tabelle in 5.2 für Zahlung, Erlass und Storno. Der Stapel ist alles oder nichts.
4. **Zurücknehmen:** Eine Zahlung von Hand lässt sich zurücknehmen, eine aus einer Lastschrift nicht.
5. **Mandat erteilen:** Minderjährige und der Kopf `x-tcm-person` werden abgewiesen; ungültige IBAN, auch mit falscher Länge für das Land; ohne Zustimmung; ohne Gläubigerdaten.
6. **Ersetzen:** Das alte Mandat ist `widerrufen`; eine geplante Lastschrift im Entwurf wechselt auf das neue Mandat; eine eingereichte behält das alte.
7. **Eigenes Mandat beendet den Zahler,** und `zahlen_beenden` geht erst ab 18.
8. **Widerruf und Sperre:** Die drei Fälle aus 4.4.
9. **Erlöschen:** Nach 36 Monaten setzt der Lauf den Stand; eine Nutzung dazwischen verschiebt die Frist. Danach lässt sich ein neues Mandat erteilen.
10. **Bankarbeitstage:** Wochenende, Karfreitag, Ostermontag, 1. Mai, Weihnachten, 1. Januar; fünf Bankarbeitstage über Ostern.
11. **Einzug anlegen:** eine Lastschrift je Zahler über alle seine Personen und Arten; ohne Mandat, mit gesperrtem Mandat und unter dem Mindestbetrag keine; die Vorabankündigung nennt Betrag, Tag, Referenz und Gläubiger-ID; zu früher Tag und kein Bankarbeitstag werden abgewiesen.
12. **Eine Forderung in höchstens einer lebenden Lastschrift,** auch bei zwei Einzügen gleichzeitig.
13. **Übergänge:** Jeder erlaubte Übergang aus 6.3 mit seiner Folge, und mindestens vier verbotene.
14. **Datei:** Die Daten enthalten die IBAN im Klartext nur für volle Rechte; falsche Summe wird abgewiesen; „Datei verwerfen“ führt zurück in den Entwurf; ein nicht mehr gültiges Mandat blockiert die Daten.
15. **Abbrechen und Ablehnen:** Nach dem Abbrechen sind die Forderungen wieder einziehbar, und der nächste Einzug nimmt sie. „Abgelehnt“ geht nicht mehr, sobald eine Lastschrift eingezogen ist.
16. **Eingezogen nach fünf Bankarbeitstagen:** vorher nicht, danach ja, mit einer Zahlung je Forderung; der Einzug ist abgeschlossen.
17. **Rückgabe:** jede der vier Folgen; vor und nach „eingezogen“ (mit und ohne Gegenzahlung); Gebühr weitergeben erzeugt eine Forderung an den Zahler; Mandat sperren; eine zweite Rückgabe derselben Lastschrift scheitert; Auflösen einer Klärung.
18. **Rückläufer geht in den nächsten Einzug,** und der Zahler bekommt die Nachricht aus 7.3.
19. **Monatslauf:** legt einen Einzug an, ein zweiter Lauf nicht; ohne Gläubigerdaten keiner, dafür die Nachricht; die Erinnerung „ohne Mandat“ geht an den Zahler, nicht an das Kind; scheitert ein Schritt, laufen die anderen.
20. **Zahler:** Die Forderung eines Kindes steht in der Lastschrift des Elternteils. Wechselt der Zahler nach dem Ankündigen, bleibt die Lastschrift beim alten.
21. **Lesen:** Ein Zahler ohne Vertretung sieht die Forderungen und Lastschriften, die er zahlt, und nichts sonst von der Person. Ein Fremder sieht nichts. Kein Mitglied liest die neuen Tabellen direkt.
22. **Rechte:** Jede RPC der Verwaltung weist ein Mitglied und den Platzwart ab; die Läufe sind für Clients nicht ausführbar; `anon` ruft keine der neuen RPCs.
23. **Ergänzungen:** Schritt `mandat` im Onboarding (Pflicht für den Zahler, nicht für das Kind); offene Forderung und Zahlerschaft hindern „Konto löschen“; nach dem Löschen ist die IBAN weg, und die Belege stehen noch.
24. **Paket 3 bleibt grün:** Ein bezahltes Pfand ergibt jetzt wirklich den Hinweis „zurückzahlen“; der Test aus Paket 3, der das nachstellt, nutzt eine echte Zahlung.

## 11. Auftrag für Paket 4

1. Branch `feature/umbau-04-geld` von `origin/umbau`.
2. Migrationen:
   - `20270101001200_mandate.sql`: Typen, `bankverbindungen`, `mandate`, Abschnitt 4
   - `20270101001300_zahlungen.sql`: `zahlungen`, Stand, Abschnitt 5; ersetzt die beiden Platzhalter aus Paket 3
   - `20270101001400_einzug.sql`: `einzuege`, `lastschriften`, `lastschrift_posten`, `rueckgaben`, Bucket, Abschnitte 6 und 7.3
   - `20270101001500_geldlaeufe.sql`: Abschnitte 7.1, 7.2, 7.4, 8 und 9
3. Tests nach Abschnitt 10.
4. Seed: Gläubigerdaten mit erfundenen Werten (gültige Prüfziffern), Mandate für die erwachsenen Testpersonen, ein Elternteil als Zahler mit Mandat, eine Person ohne Mandat, ein abgeschlossener Einzug mit einer Rückgabe, ein Einzug im Entwurf.
5. `docs/umbau/funktionen.md` für Paket 4 füllen.
6. Das Zielbild nachführen, wo dieses Dokument abweicht: kein Sequenztyp, „Datei verwerfen“, Auflösung an der Rückgabe.
7. PR nach `umbau` nach der Vorlage.

Nicht anfassen: `apps/`, `packages/`, `supabase/functions/`, `supabase/config.toml`, `.github/`, `deploy/`.

## 12. Abnahme

- `pnpm db:reset` und `pnpm db:test` sind grün.
- Die 24 Pflichtpunkte liegen als Tests vor; die Kopfkommentare nennen, welcher wo steht.
- Kein Stand einer Forderung ist gespeichert. Den Stand einer Lastschrift ändert nur `private.lastschrift_schalten`.
- Die IBAN im Klartext liefert nur `einzug_datei_daten`.
- Im PR steht, was aus `supabase/tests/alt/` übernommen und was gestrichen wurde, und jede Abweichung von diesem Dokument.

## 13. Entscheidungen

**Aus dem Zielbild (Lucas, 08.12.2026):** eigene Bankdatei ohne Zahlungsanbieter; Stand berechnet; Lastschrift je Zahler; keine Teilzahlungen; eingezogen nach 5 Bankarbeitstagen; Rückgabe mit einer Folge für die ganze Lastschrift; Bankgebühr per Haken; Storno und Erlass getrennt; Forderungen ohne Mandat warten ohne Mahnstufe; Mandate werden nicht aus eBuSy übernommen.

**In diesem Dokument festgelegt, über das Zielbild hinaus:**

| Thema | Festlegung |
|---|---|
| Sequenztyp | entfällt, immer `RCUR` |
| Datei erzeugt, aber falsch | „Datei verwerfen“ führt zurück in den Entwurf |
| Von Hand an einer angekündigten Forderung | im Entwurf erlaubt, die Forderung verlässt die Lastschrift; nach der Datei gesperrt |
| Klärung auflösen | an der Rückgabe vermerkt, einmalig |
| Mandatsreferenz | `TCM-<Jahr>-<laufende Nummer>` |
| Bankverbindung ändern | die Person selbst, durch ein neues Mandat |
| Eine falsche Zahlung | Gegenzahlung, nur für Zahlungen von Hand |
| Einzug von Hand | Tag und auf Wunsch Arten; die Auswahl nach Gruppen entfällt |

**Von Lucas bestätigt (08.12.2026):**

| Thema | Entscheidung |
|---|---|
| Einzugstag | Ankündigung am 1., Abbuchung am 15. oder am nächsten Bankarbeitstag; beides einstellbar |
| Mindestbetrag | 5 € je Zahler, darunter wartet der Betrag |
| Bankverbindung ändern | die Person selbst durch ein neues Mandat; ganz ohne Mandat nur über den Vorstand |
| „Datei verwerfen“ | kommt dazu; die Ankündigung gilt weiter |
| Einzug von Hand | Tag und auf Wunsch Arten, einzelne Zahler lassen sich herausnehmen |
| Nachricht bei Rücklastschrift | Wortlaut aus 7.3 |
| Sequenztyp | entfällt; Lucas fragt bei der Hausbank nach, ob sie `FRST` verlangt |

**Von Lucas entschieden zu PR #220 (08.12.2026):**

| Nr. | Thema | Entscheidung |
|---|---|---|
| 1 | Grund der Rücklastschrift | Storno-Grund nur „Rücklastschrift“; den genauen Grund sieht die Verwaltung an der Rückgabe. `meine_forderungen` gibt ihn nicht heraus. |
| 2 | Betrag einer Forderung | fest, sobald es eine Zahlung oder einen Posten gibt (Trigger) |
| 3 | Storno und Beitragslauf | Ein Storno setzt `berechnet_bis` nicht zurück. Der Zeitraum ist nicht gesperrt; eine neue Forderung von Hand ist möglich. |
| 4 | Korrektur der Beitragsart bei bezahltem Beitrag | Bezahlt, erlassen, im Einzug oder nach der Datei angekündigt bleibt stehen, keine neue Forderung für den Zeitraum; Nachricht an die Verwaltung mit Person, Zeitraum, altem und neuem Betrag; die Korrektur scheitert nicht |
| 5 | Gesperrtes Mandat | `mandat_erteilen` weist ab; `mandat_erfassen` ersetzt auch ein gesperrtes |
| 6 | Minderjährige ohne Zahler | `zahler_setzen` leert den Zahler einer minderjährigen Person nicht; kein Zwang beim Anlegen; der Schritt `mandat` entfällt; Anzeige in `ohne_mandat` als „Kind ohne Zahler“; die Forderungen warten |
| 7 | Frist des Mandats | `zuletzt_genutzt_am` erst mit `eingezogen`, Wert der Einzugstag |
