# Umbau, Teil 21: Zweite Sammel-Migration mit Nachzug im Web

Dieses Paket sammelt, was Phase 3 an der Datenbank offen gelassen hat, und zieht das Web gleich nach. Grundlage sind die Entscheidungen von Lucas vom 10.12.2026 (Fragen aus den PRs #245 bis #254).

**Das Paket läuft allein an der lokalen Datenbank.** Nur diese Sitzung führt `pnpm db:reset`, `pnpm db:types`, `pnpm db:test`, `pnpm verify:ci` und `pnpm e2e` aus. Parallel läuft Paket A1 (iOS) ohne Datenbank; auf dem Rechner (M1, 16 GB) deshalb immer nur ein schwerer Lauf gleichzeitig.

Es gelten die Regeln aus `09-kern-grundlage.md` und `17-web-grundlage.md`. Mit `origin/umbau` wird gemergt, nie rebased.

## 1. Umfang und Grenzen

**Im Paket:**

1. die Migration `supabase/migrations/20270101003000_sammel_2.sql` mit pgTAP-Tests in `supabase/tests/32_sammel_2.sql`
2. `database.types.ts`, `scripts/app-api.ts`, `docs/native/app-api.json`, `docs/native/app-api.md` neu erzeugt
3. Kern (`packages/core`): Leser, Typen, Beispiele, Golden Files, Wortlaute
4. Edge Function `member-login` (nur Punkt S6)
5. Web (`apps/web`): die Oberfläche zu den Punkten unten, mit E2E
6. Seed (`supabase/seed.sql`) für Punkt W9
7. `docs/begriffe.md`
8. am Ende des PRs der Abschnitt „Für die Apps“: was iOS und Android nachziehen müssen

**Nicht im Paket:** `apps/ios`, `apps/android` (auch wenn Golden Files sich ändern: die CI-Jobs der Apps dürfen deshalb rot werden, das steht dann im PR), `.github/`, `deploy/`, `supabase/config.toml`. Keine frühere Migration wird geändert.

**Reihenfolge der Commits:** Migration mit Tests und Typen; Kern, Function und App-API; Web je Punkt; Seed und E2E; Begriffe.

## 2. Migration

Jeder Punkt bekommt mindestens einen pgTAP-Test. Funktionen werden mit `create or replace` ersetzt; ändert sich der Rückgabetyp, mit `drop function` und neu anlegen samt Rechten (`revoke` von `public, anon, authenticated`, dann `grant` wie zuvor). Wird eine Funktion ersetzt, ist die letzte Fassung aus den früheren Migrationen die Vorlage: nichts geht dabei verloren. Vor dem PR den Agenten `migrations-pruefer` ansetzen.

| Nr. | Was | Entscheidung |
|---|---|---|
| S1 | **Wiederaufnahme:** neue RPC `mitgliedschaft_anlegen(p_person_id, p_beginn, p_beitragsart_id, p_zahler_id default null)` für volle Rechte. Nur für eine Person ohne laufende oder künftige Mitgliedschaft. Sie legt eine **neue** Mitgliedschaft mit **neuer Mitgliedsnummer** an; die alte bleibt unverändert. Das Onboarding ist danach wieder offen (Bestätigungen der alten Mitgliedschaft zählen nicht). Protokolliert. | Wiederaufnahme |
| S2 | **Kinderzugang pausieren:** `mein_profil()` liefert `zugang_pausiert_am`. Neue RPC `kinderzugang_pausieren(p_person_id, p_pausiert boolean)`: erlaubt für den Vertreter einer minderjährigen Person (und volle Rechte), nicht für die Person selbst. Nutzt die vorhandene Spalte und die vorhandene Wirkung der Pause; gibt es schon eine RPC der Verwaltung dafür, teilen sich beide die Logik. | Frage 5 |
| S3 | **Ohne Mandat:** `personen_uebersicht` bekommt den Filter „ohne Mandat“: alle Zahler ohne aktives Mandat mit laufender Mitgliedschaft (eigener oder einer, für die sie zahlen). In der Datenbank gerechnet, nicht im Web. | Frage 8 |
| S4 | **Summen offener Forderungen:** eine lesende RPC, die die Summen liefert, die das Web heute aus bis zu 5000 Zeilen selbst addiert (Finanzen, Akte). Andere Lesezugriffe bleiben direkt. | Frage 10 |
| S5 | **Arbeitsstunden nur ganze Stunden:** `arbeitsstunden_eintragen`, `arbeitseinsatz_nachtragen`, `arbeitseinsatz_bestaetigen` und `veranstaltung_speichern` (`p_stunden`) nehmen nur ganze Zahlen ab 1; sonst der Satz „Arbeitsstunden sind immer ganze Stunden.“ Die Spalten bleiben, wie sie sind. Gibt es im Seed gebrochene Stunden, werden sie dort ganz. | Frage 13 |
| S6 | **Einladung nach gescheitertem Versand:** neue RPC (nur für die Function, mit dem Token des Aufrufers), die `personen.eingeladen_am` auf den vorherigen Wert zurücksetzt und einen Protokolleintrag „Versand gescheitert“ schreibt. `member-login` ruft sie, wenn der Mailversand nach `zugang_protokollieren` scheitert. Test in der Function. | Block D c |
| S7 | **Mandatsstand der gewählten Person:** Für eine vertretene Person oder eine, für die man zahlt, liefert die Abrechnung (`mein_beitrag` oder eine eigene kleine RPC) wer zahlt und ob dieser Zahler ein aktives Mandat hat, ohne Bankdaten. | offen aus W3 |
| S8 | **Mandatsschritt bei Vertretenen:** `mein_onboarding` nennt den Schritt `mandat` nicht, wenn für eine andere Person gehandelt wird (Kopf `x-tcm-person`) oder die Person minderjährig ist. | Android, Frage 1 |
| S9 | **Storno-Frist:** `getraenkekarte` liefert `storno_minuten`; `buchungsregeln` liefert die Storno-Frist der Buchungen, wenn sie dort noch fehlt. | Android, Frage 3 |
| S10 | **Lesen für die Verwaltung:** `sperrungen_uebersicht(p_bis)`, `belegungsarten_uebersicht()`, Stundensatz in `arbeitsdienst_uebersicht`, `arbeitsstunden_verwaltung(p_person, p_jahr)`. Maßgeblich ist, was das Web heute an diesen Stellen direkt aus Tabellen liest oder nicht bekommt. | W1, W2 |
| S11 | **`tagesplan`:** Die Spieler einer Belegung kommen immer in derselben Reihenfolge (Bucher zuerst, dann nach Namen). | W1 |
| S12 | **Meldungen:** alle übrigen Sätze der Datenbank mit geraden Anführungszeichen bekommen deutsche („…“). Der Kern zieht wortgleich nach. | W-Pakete |
| S13 | **Vertrag der Apps:** `kuendigen`, `kuendigung_zuruecknehmen` und `meine_zustimmungen` stehen in `app-api.ts` mit `genutztIn` und `kopf.wirkt`. Danach schlägt `KopfTest` in Android an (`NICHT_IM_VERTRAG`); das ist erwartet und kommt in „Für die Apps“. | Android, Frage 5 |

**Nicht in die Migration:** Veranstaltungen für Nicht-Mitglieder, Tagesplan oder Verzeichnis ohne Mitgliedschaft, Stunden ab 0,25, eine Änderung der Rechte des Platzwarts (er darf in der Datenbank weiter Stunden bestätigen), Merkmal im Antrag, eine Änderung an der Kündigung.

## 3. Web

Vor jeder Änderung an der Oberfläche `docs/design/README.md` und `docs/design/web.md` lesen (Skill `webdesign`). Jeder Punkt bekommt einen E2E-Test oder erweitert einen vorhandenen.

| Nr. | Was |
|---|---|
| W1 | Akte eines Ausgetretenen: Knopf „Wieder aufnehmen“ (Blatt mit Beginn, Beitragsart, Zahler), ruft S1. |
| W2 | Konto des Elternteils, bei gewähltem Kind: Schalter „Zugang pausieren“ (S2), mit dem Stand aus `mein_profil`. |
| W3 | Mitglieder: Die Kachel heißt „Ohne Mandat“ und zählt und filtert über S3. |
| W4 | Finanzen und Akte: Summen aus S4 statt aus den Zeilen. |
| W5 | Arbeitsdienst: Stundenfelder (Einsatz anlegen, Teilnehmerliste, Nachtragen) nehmen nur ganze Zahlen (`step=1`, `min=1`), Anzeige ohne Nachkommastellen. |
| W6 | Finanzen: Die Karte heißt „Stand der Beiträge“; der Knopf „Jetzt nachziehen“ bleibt. „Forderung anlegen“: Feld und Suche heißen „Person“ (Forderungen an jede Person, wie heute). |
| W7 | Konto: „Antrag zurückziehen“ für einen eigenen offenen Antrag. Gibt es dafür noch keine RPC, kommt sie als S14 in die Migration (nur der Antragsteller, nur solange der Antrag offen ist). |
| W8 | Getränkemonate (Verwaltung): Notweg-Knopf „Monatslauf jetzt starten“ mit Rückfrage; nutzt die Aktion `monatslaufStarten`. |
| W9 | **E2E „Jahr abrechnen“:** Der Knopf „Jahr abrechnen …“ wird in einem E2E gedrückt und das Ergebnis geprüft (Forderungen für fehlende Stunden, Jahr danach fest). Dafür rechnet der Seed das Vorvorjahr ab und lässt das Vorjahr offen, sodass der lokale Stand weiter ein abgerechnetes Jahr zeigt. Der Test darf nicht still überspringen. Lucas: Dieser Test ist Pflicht. |
| W10 | Mandat: Ohne aktives Mandat steht „Noch kein Mandat – der Vorstand meldet sich.“ dort, wo es heute leer oder anders heißt. Fehlt der Mandatstext aus `mandat_vorschau`: „Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.“ Für eine gewählte andere Person zeigt das Konto den Stand aus S7. |
| W11 | Onboarding: kein Mandatsschritt bei gewähltem Kind (folgt aus S8). |
| W12 | Getränke: Der Hinweis zum Zurücknehmen nennt die Minuten aus S9. |
| W13 | Startseite: Sie zeigt die nächsten Platzbuchungen und Veranstaltungen der angemeldeten Person und aller Personen, die sie vertritt (`art = vertretung`), mit dem Namen am Termin. Eine Aktion an einem Termin eines Kindes wechselt den Umschalter auf dieses Kind. Personen mit `art = zahler` erscheinen nicht. Getränke, Arbeitsstunden und Nachrichten bleiben die eigenen. Ohne neue RPC: die Termine je Person mit Kopf abfragen. |
| W14 | Ein Euro-Formatierer im Web (der des Kerns), keine eigenen Varianten mehr. |
| W15 | Lesezugriffe aus S10 nutzen, wo das Web heute direkt Tabellen liest. |

Der Platzwart bekommt im Web weiter kein Bestätigen von Arbeitsstunden angeboten. Ein Thekenkonto landet überall auf `/kiosk`.

## 4. Kern, App-API, Begriffe

- Leser und Typen für alles Neue, mit Beispielen aus dem lokalen Stack (`packages/core/src/beispiele`) und Tests für kaputte Eingaben.
- Golden Files einmal gesamt neu (`pnpm --filter @tcm/core build:golden`), `packages/core/golden/README.md` nachziehen.
- `docs/begriffe.md`: „Stand der Beiträge“, „Person“ bei Forderungen, „Wieder aufnehmen“, „Zugang pausieren“, „Antrag zurückziehen“, „Monatslauf jetzt starten“, „Ohne Mandat“, die beiden Mandatssätze, dazu „Mitglied werden“, „Nur Abrechnung“, „Du handelst für …“, „Zurück zu mir“.

## 5. Prüfen und Abgabe

1. `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api && pnpm --filter @tcm/core build:golden`
2. `pnpm verify:ci` grün auf frischem Stand
3. `pnpm e2e` grün auf frischem Stand, kein übersprungener Test ohne Begründung im PR
4. Agenten `migrations-pruefer`, `gleichstand` und `pruefer`
5. PR nach `umbau` als Entwurf nach Vorlage, mit: Tabelle S1 bis S13 und W1 bis W15 (erledigt, wie getestet), „Für die Apps“ (je Punkt, was iOS und Android nachziehen), Fragen an Lucas mit Vorschlag, Fotos der neuen Oberflächen (hell, 1280 und 390 px), was nicht lief. CI `verify` und `e2e` abwarten, dann auf bereit setzen.

Stellt sich bei einem Punkt heraus, dass die Datenbank ihn schon erfüllt, steht das mit Fundstelle im PR, und es wird nichts geändert. Passt ein Punkt nicht zu dem, was im Code steht, wird nicht geraten: Frage mit Vorschlag in den PR, und mit den übrigen Punkten weiterarbeiten.
