# Umbau, Teil 11: Phase 2, Paket 2 (Kern: Geld, Einstellungen, Protokoll)

Stand: Entwurf, 09.12.2026. Grundlage: Teil 9 (`09-kern-grundlage.md`, Regeln 1.2), Teil 4 (`04-geld.md`), Teil 3 (`03-beitraege.md`), Teil 8 (`08-uebriges.md`, Einstellungen und Protokoll), `docs/umbau/funktionen.md`.

Der Geldweg hat sich mit dem Umbau grundlegend geändert: Der Stand einer Forderung wird berechnet, der Einzug kann automatisch laufen und schließt sich selbst ab, es gibt keine Einzugsgruppen und keinen Sequenztyp mehr, und Getränkemonate rechnet ein Lauf ab. Dieses Paket baut die Module des Kerns dazu neu. Anders als Paket 1 ist es kein Umbenennen.

## 1. Umfang und Grenzen

**Im Paket:** `forderungen.ts`, `abrechnung.ts`, `einzug.ts`, `admin.ts`, `sepa/types.ts`, `sepa/validation.ts`, `sepa/pain008.ts`, `einstellungen.ts`, `protokoll.ts` mit ihren Tests; der Golden-Bereich `geld`; die eigenen Zeilen in `index.ts`.

**Nicht im Paket:** die Dateien aus Teil 9, Regel 9; `benachrichtigungen.ts`, `onboarding.ts` (Mandat im Onboarding) und `drinks.ts` (Paket 3); `apps/`, `supabase/`.

**Braucht keine Datenbank zum Prüfen.** Kein `db:reset`, kein `db:test`; es läuft eine zweite Sitzung nebenher. Für die Beispiele der Leser (Regel 5) ruft die Sitzung RPCs lesend am laufenden Stack auf, mit Konten aus dem Seed. Schreibende Aufrufe gegen den Stack sind nicht erlaubt; braucht ein Beispiel einen Zustand, den der Seed nicht hat, wird es aus der Migration von Hand gebildet und das im Test vermerkt.

**Reihenfolge der Commits:** Werte und Beschriftungen (2), Forderungen und Abrechnung (3), Einzug und SEPA (4, 5), Aufgabenlisten (6), Einstellungen (7), Protokoll (8).

## 2. Werte und Beschriftungen (`forderungen.ts`)

- `ChargeKind` zieht aus `sepa/types.ts` hierher und heißt `Forderungsart = Enums<"forderungsart">`: `beitrag`, `schluesselpfand`, `getraenke`, `gastgebuehr`, `veranstaltung`, `arbeitsdienst`, `bankgebuehr`, `sonstiges`.
- `CHARGE_KINDS`, `CHARGE_KIND_LABEL`, `CHARGE_KIND_TON`, `sortChargeKinds`, `chargeKindsText` behalten ihre Namen (Regel 3) und bekommen die neuen Schlüssel. Neu ist „Bankgebühr“. Die übrigen Bezeichnungen bleiben im Wortlaut; die Reihenfolge folgt dem Enum.
- `debitBatchTitle` entfällt, wenn die Bezeichnung des Einzugs jetzt aus der Datenbank kommt (`einzuege.bezeichnung`); sonst wird sie angepasst. Im PR steht, was galt.
- Neu, je als `Record` mit Bezeichnung und Ton, Wortlaut nach `docs/begriffe.md`:

| Konstante | Enum oder Quelle | Werte |
|---|---|---|
| `FORDERUNGSSTAND` | berechnet in `private.forderung_stand` (Teil 4, Abschnitt 3) | alle Stände, die die Funktion liefert, unter anderem `offen`, `angekuendigt`, `im_einzug`, `bezahlt`, `erlassen`, `storniert`, `ruecklaeufer`, `zur_klaerung` |
| `EINZUGSSTAND` | `einzugsstand` | `entwurf`, `datei_erzeugt`, `eingereicht`, `abgeschlossen`, `abgebrochen` |
| `LASTSCHRIFTSTAND` | `lastschriftstand` | `geplant`, `eingereicht`, `eingezogen`, `zurueckgegeben`, `verworfen` |
| `MANDATSSTAND` | `mandatsstand` | `aktiv`, `gesperrt`, `widerrufen`, `erloschen` |
| `ZAHLUNGSWEG` | `zahlungsweg` | `lastschrift`, `ueberweisung`, `bar`, `erlass` |
| `RUECKGABEFOLGE` | `rueckgabefolge` | `erneut`, `bezahlt`, `storniert`, `melden` |

- Die Liste der Forderungsstände kommt aus der Funktion in der Migration, nicht aus dieser Tabelle. Meldet die Datenbank einen Stand in Worten („Das geht im Stand <Stand> nicht.“, Teil 4, 6.3), gilt dasselbe Wort.
- Test: Jeder Wert jedes Enums aus `database.types.ts` hat eine Bezeichnung (der Test liest `Constants` oder die Enum-Typen), und keine Tabelle hat einen Schlüssel zu viel.
- Golden File `CHARGE_KIND_LABEL` neu.

## 3. Forderungen und Abrechnung (`abrechnung.ts`)

- Typen und Leser (Regel 5) für jede Lese-RPC des Geldwegs, die `jsonb` liefert. Welche das sind, sagt `database.types.ts` (`Returns: Json`). Zu prüfen sind mindestens: `meine_forderungen`, `meine_lastschriften`, `mein_mandat`, `mandat_vorschau`, `mein_beitrag`, `forderungen_uebersicht`, `person_finanzen`, `forderung_akte`, `einzuege_uebersicht`, `einzug`, `einzug_vorschau`, `einzug_datei_daten`, `ohne_mandat`, `klaerungen`, `pfand_hinweise`, `beitraege_vorschau`. RPCs, die eine Tabelle liefern, sind über `database.types.ts` schon getypt und bekommen keinen Leser.
- Die Leser liegen beim Thema: Person und Zahler in `abrechnung.ts`, Einzug in `einzug.ts`, Verwaltung in `admin.ts`. Wird eine Datei dadurch unübersichtlich, ist eine weitere Datei `geld-leser.ts` erlaubt.
- `istOffeneForderung(f: { stand: string })`: wahr für die Stände, die noch zu zahlen sind. Welche das sind, legt `private.konto_loeschen_hindernisse` fest (Teil 4, Abschnitt 9: `offen`, `ruecklaeufer`, `zur_klaerung`, `angekuendigt`, `im_einzug`).
- `abrechnungKurz` und `ruecklastschriftText` bleiben in der Aussage und lesen die neuen Felder (`betrag_cent`, `stand`).
- Für den Zahler: `meine_forderungen` liefert ohne Kopf auch die Forderungen der Personen, für die man zahlt, mit `zahlt` (Name des Zahlers). Eine Hilfe `forderungenNachPerson(liste)` gruppiert nach Person, die eigene zuerst. Den Kopf für die Abrechnung liefert `abrechnungKopf` aus `ich.ts` (Teil 9).

## 4. Einzug (`einzug.ts`)

### 4.1 Entfällt

`EinzugGruppe`, `einzugGruppeTitel`, `einzugTitel`, `einzugGruppeSchluessel`, `einzugGruppeAuswahl` (keine Gruppen mehr, `funktionen.md`), `RUECKLAUF_TAGE` und `einzugAbschliessbarAb` (der Einzug schließt sich selbst ab). `isoPlusTage` und `zeitraumText` bleiben, wenn sie noch gebraucht werden.

### 4.2 `einzugStand`

Der Einzug hat fünf Stände. Die Schritte der Anzeige:

| Schritt | Erledigt, wenn | Hinweis |
|---|---|---|
| Angekündigt | es gibt mindestens eine Lastschrift | Tag der Ankündigung und Einzugstag |
| Bankdatei | Stand ab `datei_erzeugt` | „jetzt möglich“ im Entwurf |
| Eingereicht | Stand `eingereicht` oder `abgeschlossen` | |
| Abgeschlossen | Stand `abgeschlossen` | Zahl der Rückgaben |

- **Kein Schritt „abschließen“ von Hand.** Im Stand `eingereicht` sagt der nächste Schritt: Die Lastschriften gelten `einzug.eingezogen_nach_tagen` Bankarbeitstage nach dem Einzugstag als eingezogen, der Einzug schließt sich dann selbst ab; eine Rückgabe lässt sich auch danach erfassen. Die Zahl der Tage kommt als Eingabe, nicht als feste Zahl im Kern.
- **`abgebrochen`** ist ein eigener Stand mit grauer Marke und dem Grund aus der Datenbank, ohne nächsten Schritt.
- **Leerer Entwurf** kommt nicht mehr vor (die Datenbank bricht einen Entwurf ohne Lastschrift ab); der Sonderfall „Leer“ entfällt.
- Eingabe: Felder, wie `einzug(p_id)` und `einzuege_uebersicht` sie liefern (Regel 2), dazu `heute` und die Zahl der Tage.
- Im Entwurf und mit erzeugter Datei gibt es zusätzlich die Wege zurück: „Datei verwerfen“ (`einzug_datei_verwerfen`) und „Einzug abbrechen“ (`einzug_abbrechen`); im Stand `eingereicht` „Bank hat die Datei abgelehnt“ (`einzug_abgelehnt`), solange keine Lastschrift eingezogen oder zurückgegeben ist. `einzugAktionen(einzug)` liefert, was möglich ist, abgelesen aus Teil 4, 6.3.

## 5. SEPA (`sepa/`)

### 5.1 Typen

- `SequenceType` und das Feld am Mandat entfallen; jede Lastschrift ist `RCUR` (Teil 4, 4.2).
- `Mandate` trägt nur noch `reference` und `signedOn`. `status` und `lastUsedOn` entfallen: Ob ein Mandat gilt, prüft die Datenbank in `einzug_datei_daten` und `einzug_eingereicht`.
- `DebtorItem.kind` entfällt, wenn nichts in der Datei davon abhängt.
- `DirectDebitBatch`, `Creditor`, `DebtorItem` behalten ihre Form (eigene Form des Kerns, nicht Zeile der Datenbank).

### 5.2 Adapter

`einzugDateiLesen(json: unknown, erzeugtAm: Date): { ok: true; batch: DirectDebitBatch } | { ok: false; meldung: string }` macht aus der Antwort von `einzug_datei_daten` die Eingabe für `buildPain008`.

- **BIC:** Liefert die Datenbank `NOTPROVIDED`, einen leeren Text oder `null`, hat der Gläubiger keine BIC (`bic: undefined`). Dann schreibt `buildPain008` den Zweig ohne BIC (`<Othr><Id>NOTPROVIDED</Id></Othr>`), nie `<BICFI>NOTPROVIDED</BICFI>` oder `<BIC>NOTPROVIDED</BIC>`. Dazu ein Test für beide `pain`-Fassungen, der die erzeugte Datei auf beide Fälle prüft (mit und ohne BIC).
- Felder: `kopf.nachrichtenkennung` wird `messageId`; `paymentInfoId` leitet sich daraus ab wie bisher; `kopf.einzugstag` wird `collectionDate`; je Lastschrift `kennung` → `endToEndId`, `inhaber`, `iban`, `betrag_cent`, `mandatsreferenz`, `mandat_erteilt_am`, `verwendungszweck`.
- Fehlt etwas, das die Datei braucht, liefert der Adapter `ok: false` mit einem Satz; er wirft nicht.
- Test mit einer echten Antwort der RPC als Beispiel, soweit der Seed einen Einzug im Stand `entwurf` hat (lesender Aufruf als `vorstand@tcm.local`; der Aufruf schreibt einen Protokolleintrag „Bankdatei erzeugt“, das ist hingenommen). Die IBANs des Seeds sind erfunden; im Beispiel steht keine echte.

### 5.3 Prüfung und Datei

- `validateBatch`: Die Prüfungen zu Mandatsstand und Verfall (`MANDATE_EXPIRY_MONTHS`, `isMandateExpired`) entfallen. Es bleiben die Prüfungen der Form: IBAN, Betrag größer 0, Längen und erlaubte Zeichen, Gläubiger-ID, Einzugstag, doppelte Kennungen.
- `buildPain008`: ein Block für alle Lastschriften mit `RCUR`. Beide Fassungen (`pain.008.001.08` als Vorgabe, `.02`) bleiben.
- `dateiSummen(batch): { summe_cent: number; anzahl: number }` (neu) für `einzug_datei_vermerken(p_einzug, p_pfad, p_summe_cent, p_anzahl)`.
- `pain008Filename` und `lastschriftPfad` bleiben.
- Bestehende Tests, die eine ganze Datei vergleichen, werden neu aufgenommen; der PR zeigt den Unterschied zur alten Datei und begründet ihn (erwartet: nur der Sequenztyp und der Aufbau in einem Block).

## 6. Aufgabenlisten (`einzug.ts`, `admin.ts`)

`kasseTodos` (Kasse) und `adminTodos` (Start der Verwaltung) bleiben als Funktionen, mit neuen Eingaben. Die Pfade (`href`) bleiben, wie sie sind; Phase 3 passt sie an, wenn sich Seiten ändern.

### 6.1 Was entfällt

- Einträge je Einzugsgruppe („noch nicht eingezogen“, „Einzug vorbereiten“ je Gruppe).
- Einträge „Getränkemonat abrechnen“ und „Getränkemonat schließen“: Das macht der Monatslauf (Teil 6). `getraenkemonatHref`, `DRINK_MONTH_NOTICE_DAYS` entfallen, wenn sonst nichts sie nutzt.
- „Einzug abschließen“.
- „angekündigte Forderungen ohne Einzug“ (Altfall).

### 6.2 Was die Listen zeigen

| Eintrag | Wann | Quelle | Dringend |
|---|---|---|---|
| Bankdatei erzeugen | Einzug im Stand `entwurf` | `einzuege_uebersicht` | ja |
| Im Onlinebanking einreichen | Einzug im Stand `datei_erzeugt` | `einzuege_uebersicht` | ja |
| Rückgabe klären | Rückgabe mit Folge `melden`, nicht aufgelöst | `klaerungen()` | ja |
| Ohne Mandat | Zahler mit einziehbaren Forderungen ohne gültiges Mandat | `ohne_mandat()` | nein |
| Einzug vorbereiten | `einzug.automatisch` ist aus, und `einzug_vorschau(naechster_einzugstag())` hat mindestens einen Zahler ohne Grund | `einzug_vorschau`, Einstellung | nein |
| Pfand | Hinweise zum Schlüsselpfand | `pfand_hinweise()` | nein |
| Mitgliedsanträge | offene Anträge (nur `adminTodos`) | `antraege_uebersicht` | wie bisher |

- Reihenfolge: laufende Einzüge, Klärungen, ohne Mandat, Einzug vorbereiten, Pfand; in `adminTodos` die Anträge zuerst, wie bisher.
- Die Eingaben tragen die Zeilen der RPCs in ihren Namen (Regel 2). `details` in `AdminTodoInput` wird auf das gekürzt, was die neuen Quellen liefern.
- Die Sätze schreibt die Sitzung nach `docs/begriffe.md`, im Ton der bestehenden. Der PR führt alle Titel und Texte als Tabelle auf; Lucas sieht sie dort durch.
- `memberCategory` (`aktiv`, `jugend`, `passiv` aus den Beitragsarten): prüfen, ob die Regel mit den neuen Beitragsarten (Teil 3, Codes der Arten) noch stimmt; Ergebnis im PR.

## 7. Einstellungen (`einstellungen.ts`)

Die Tabelle `einstellungen` trägt `schluessel`, `wert`, `art`, `bezeichnung`, `beschreibung`, `nur_verwaltung`, `minimum`, `maximum`. Bezeichnung und Beschreibung kommen nur noch von dort (Teil 9, Entscheidung 6).

- **Entfällt:** `EINSTELLUNGS_TEXTE`, `einstellungsText`, `BENACHRICHTIGUNGS_ARTEN`, `listeAusWert`, `listenOptionen` (die Kanäle je Benachrichtigungsart pflegt `benachrichtigungsart_setzen` am Katalog; die Oberfläche dazu ist Phase 3).
- **Bleibt, neu gefasst:**
  - `EINSTELLUNGS_GRUPPEN`: Reihenfolge und Gruppierung der Seite, je Gruppe ein Titel und die Schlüssel in der Reihenfolge der Anzeige. Gruppen nach dem Teil vor dem Punkt (`buchung`, `einzug`, `sepa`, `getraenke`, `arbeitsdienst`, `schluessel`, `antrag`, `konto`, `minderjaehrige`, `protokoll`). Ein Schlüssel der Tabelle, der in keiner Gruppe steht, erscheint am Ende unter „Weitere“; so fehlt nach einer neuen Migration nichts.
  - `einstellungsEingabe(zeile)`: welches Feld die Oberfläche zeigt, abgeleitet aus `art` und Schlüssel: Zahl, Text, Schalter, Uhrzeit, Datum, Auswahl (bei `sepa.pain_version`), Betrag in Euro (Schlüssel endet auf `_cent`).
  - `centsAlsEingabe`, `euroEingabeAlsCents` bleiben.
  - `einstellungsEingabeFehler(zeile, wert)`: Vorprüfung nach `art`, `minimum`, `maximum`, mit denselben Sätzen wie `private.einstellung_pruefen` (`20270101002500_einstellungen.sql`). Weicht ein Satz ab, gilt die Datenbank.
  - `einstellungenAenderung(zeilen, eingaben)`: baut das Objekt für `einstellungen_setzen(p_werte jsonb)` nur aus den geänderten Schlüsseln, mit den Werten in der Form, die die Datenbank erwartet.
- Test: Jeder Schlüssel, den eine Migration in `einstellungen` einfügt, steht in genau einer Gruppe (der Test liest die Migrationen). Vorprüfung für jede `art` und die Grenzen.

## 8. Protokoll (`protokoll.ts`)

Die Tabelle `protokoll` trägt `tabelle`, `zeile_id`, `betrifft_id`, `aktion`, `aenderung`, `ereignis`, `kennung`, `gehandelt_von`, `gehandelt_als`, `geaendert_am`. Aktionen: `angelegt`, `geaendert`, `geloescht`, `gelesen`, `ereignis`. `aenderung` hat die Form `{"feld": {"alt": …, "neu": …}}`.

- `ProtokollEintrag` mit diesen Feldern.
- `PROTOKOLL_BEREICHE` mit den neuen Tabellennamen. Test: Jede Tabelle in `public` aus `database.types.ts` steht in genau einem Bereich oder in einer ausdrücklichen Liste „ohne Protokoll“.
- `protokollVorgang` und `protokollSatz`: Sätze je Tabelle, Aktion und Ereignis. Die Ereignisse kommen aus den Migrationen (alle Aufrufe, die ein Ereignis ins Protokoll schreiben, etwa über `private.protokollieren` oder die Helfer `*_protokollieren`). Der PR führt die Liste der Ereignisse mit ihrem Satz auf. Ein unbekanntes Ereignis ergibt einen allgemeinen Satz mit dem Namen des Ereignisses, keinen Fehler.
- Wer gehandelt hat: Subjekt des Satzes ist die Person aus `gehandelt_von`, ohne Person das Konto aus `gehandelt_als` (etwa die Theke), ohne beides „Die App“. `gehandelt_als` ist das Konto in `auth.users`, mit dem gehandelt wurde, nicht die vertretene Person. Für wen gehandelt wurde, steht in `betrifft_id`; der Satz nennt es („Eva Elternteil hat Buchung „Training“ für Kai Elternteil angelegt“). Berichtigt nach Entscheidung von Lucas (PR #233); vorher stand hier, `gehandelt_als` nenne die vertretene Person.
- Feldnamen in `aenderung` bekommen eine Beschriftung für die häufigen Felder; die übrigen erscheinen mit ihrem Namen.
- `berlinTagesbeginn` bleibt.

## 9. Tests

1. Bezeichnungen: jeder Enum-Wert hat eine (2).
2. Leser: je RPC mindestens ein echtes Beispiel oder ein von Hand gebildetes mit Vermerk; dazu `null`, `{}` und falsche Typen.
3. `istOffeneForderung` für jeden Stand; `forderungenNachPerson`.
4. `einzugStand` für alle fünf Stände, mit und ohne Rückgaben; `einzugAktionen` je Stand.
5. Adapter: BIC `NOTPROVIDED`, leer, `null`, vorhanden; fehlende Pflichtangaben; `dateiSummen`.
6. `buildPain008` für beide Fassungen, mit und ohne BIC; `validateBatch` für jede verbliebene Prüfung.
7. `kasseTodos`, `adminTodos`: jeder Eintrag aus 6.2 einzeln, die Reihenfolge, und nichts bei leeren Eingaben.
8. Einstellungen: Gruppen gegen die Migrationen, Vorprüfung, `einstellungenAenderung` (nur Geändertes, Betrag in Cent).
9. Protokoll: Bereiche gegen die Tabellen, Sätze für Anlegen, Ändern, Löschen, Lesen und mindestens fünf Ereignisse, die Handelnden (Person, Konto, App).
10. Golden-Test grün; `pnpm --filter @tcm/core typecheck` und `test`, ESLint über `packages`.

## 10. Was der PR nennt

- alle Titel und Texte der Aufgabenlisten und der Schritte des Einzugs (6, 4.2),
- alle neuen Bezeichnungen der Stände (2),
- die Liste der Ereignisse im Protokoll mit Satz (8),
- den Unterschied der erzeugten Bankdatei zu vorher (5.3),
- geänderte Golden Files (Regel 7),
- Fundstellen in `apps/web`, die brechen (Liste für Phase 3, nach Modul),
- Fehler der Datenbank, die aufgefallen sind (Regel 1), besonders abweichende Sätze zwischen Vorprüfung und Datenbank.

## 11. Entscheidungen von Lucas (09.12.2026)

1. **Aufgabenlisten:** Einträge wie in 6.2; es entfällt, was in 6.1 steht.
2. **„Einzug vorbereiten“:** erscheint nur, wenn der automatische Einzug aus ist und es etwas einzuziehen gibt.
3. **Schritte am Einzug:** vier Schritte ohne „abschließen“ von Hand, wie in 4.2.

Die Sätze der Oberfläche sieht Lucas im PR durch (Abschnitt 10).

## 12. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Status der Forderung als Spalte (`open`, `notified`, `returned` …) | Stand berechnet, mit deutschen Werten |
| Einzugsgruppen wählen | ein Einzug je Einzugstag, wahlweise nach Arten |
| Einzug von Hand abschließen nach acht Wochen | schließt sich selbst ab |
| Sequenztyp `FRST`/`RCUR` am Mandat | immer `RCUR` |
| Mandat im Kern auf Stand und Verfall geprüft | prüft nur die Datenbank |
| Getränkemonat in der Kasse abrechnen | Monatslauf |
| Texte der Einstellungen im Kern | aus der Tabelle |
| Kanäle der Benachrichtigungen als Kommaliste in einer Einstellung | Katalog `benachrichtigungsarten` |
| Protokoll mit englischen Aktionen und `diff` | deutsche Aktionen, `aenderung` mit alt und neu |
