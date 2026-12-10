# Umbau, Teil 15: Abschluss der Phase 2 (Paket 5)

Es gelten die Regeln aus Teil 9 (`09-kern-grundlage.md`), mit einer Ausnahme: **Dieses Paket schreibt die Sammel-Migration.** Es ist das einzige Paket der Phase 2 mit einer Migration und läuft deshalb allein: Solange es läuft, arbeitet keine andere Sitzung an der lokalen Datenbank. Diese Sitzung darf `pnpm db:reset`, `pnpm db:types`, `pnpm db:test` und `pnpm verify:ci` (mit `UMBAU_PHASE=2`) ausführen.

Voraussetzung: Die Pakete 0 bis 4 sind auf `umbau` gemergt.

## 1. Umfang und Grenzen

**Im Paket:**

1. die Sammel-Migration `supabase/migrations/20270101002900_sammel.sql` mit pgTAP-Tests (`supabase/tests/31_sammel.sql`, in `99_runtests.sql` eingetragen, falls nötig)
2. `database.types.ts` neu erzeugt
3. der Kern und die Functions ziehen nach, was die Migration ändert
4. `scripts/app-api.ts`, `docs/native/app-api.json`, `docs/native/app-api.md`
5. Golden Files einmal gesamt, `packages/core/golden/README.md`
6. Vollständigkeit der Leser
7. die Übergabe an Phase 3: `docs/umbau/16-uebergabe-phase-3.md`

**Nicht im Paket:** `apps/`, `.github/`, `supabase/config.toml`, `deploy/`. Keine frühere Migration wird geändert. Web und Apps bleiben rot.

**Reihenfolge der Commits:** Migration mit Tests und Typen; Kern und Functions nachgezogen; Wortlaute; App-API; Golden Files und Leser; Übergabe.

## 2. Sammel-Migration

Jeder Punkt bekommt mindestens einen pgTAP-Test. Funktionen werden mit `create or replace` ersetzt; ändert sich der Rückgabetyp, mit `drop function` und neu anlegen samt Rechten (`revoke` von `public, anon, authenticated`, dann `grant` wie zuvor). Vor dem PR den Agenten `migrations-pruefer` ansetzen.

| Nr. | Was | Woher |
|---|---|---|
| S1 | `private.einzugsstand_wort`: `datei_erzeugt` heißt „Bankdatei erzeugt“ | #233 |
| S2 | Einstellungen: Die Bezeichnungen der Beträge verlieren „in Cent“ („Gastgebühr“ statt „Gastgebühr in Cent“). Die Meldung von `private.einstellung_pruefen` nennt bei Beträgen die Grenzen in Euro, in derselben Form wie `formatCents` im Kern („zwischen 0,00 € und 10.000,00 €“) | #233 |
| S3 | Beschreibung von `minderjaehrige.erlaubt` nennt nur die Schlüssel, die `private.einstellung_pruefen` annimmt | #233 |
| S4 | `person_aendern` und `person_aendern_verwaltung` prüfen die LK: 1 bis 25, höchstens eine Nachkommastelle, Sätze „Die LK muss zwischen 1 und 25 liegen.“ und „Die LK hat höchstens eine Nachkommastelle.“ (wie `private.suchfilter_pruefen`). Leer bleibt erlaubt. Die Schreibweise in der Spalte so lassen, wie sie heute gespeichert wird | #232 |
| S5 | `mails_abholen`: jeder Eintrag in `eintraege` trägt `pflichtmail` (aus `benachrichtigungsarten`) | #235 |
| S6 | `mein_profil()`: `mitgliedschaft.kuendigung_bestaetigt_am` | #236 |
| S7 | `zugang_protokollieren`: Bei `einladung` und `einladung_erneut` setzt es `personen.eingeladen_am = now()`. So steht dort der letzte Versand, nicht der erste. `anmeldung_verknuepfen` bleibt (setzt nur, wenn leer) | #236 |
| S8 | `veranstaltung_speichern`: `p_stunden` kleiner als 0,25 wird abgewiesen, der Satz bleibt | #236 |
| S9 | `betrifft_vorname` neben `betrifft_name`: in `meine_benachrichtigungen` und in `eintraege` von `mails_abholen` und `pushes_abholen` | #235 |
| S10 | `zugang_protokollieren` für den Vertreter: erlaubt ist außer vollen Rechten auch, wer für `p_person_id` handeln darf und nicht selbst diese Person ist, aber nur mit dem Ereignis `einladung` und nur für eine minderjährige Person. Für diesen Fall gilt S7 genauso | Paket 4 |
| S11 | Sätze der Buchungsregeln in deutschen Anführungszeichen: „Doppel“ statt "Doppel" (alle Meldungen der Belegungen, die einen Spielmodus in geraden Anführungszeichen nennen) | #232 |
| S12 | Nachträge aus Paket 4, siehe Abschnitt 8 | Paket 4 |

Was ausdrücklich **nicht** in die Migration kommt: ein Merker „erstattet“ für abgesagte Veranstaltungen; eine Änderung daran, dass die Mitgliedschaft bei einer Kündigung schon beim Einreichen ihr Ende bekommt; der Seed-Eintrag „Umlage Platzpflege“.

## 3. Kern und Functions ziehen nach

| Punkt | Änderung |
|---|---|
| S1 | das Wort im Kern (`EINZUGSSTAND` oder wo es steht) wortgleich; der Test, der Kern und Migration vergleicht, liest die neue Fassung |
| S2 | die Vorprüfung der Einstellungen nimmt wieder die Sätze der Datenbank, die Sonderbehandlung der Euro-Felder aus #233 entfällt, wenn sie dadurch überflüssig wird. Test: Kern und Datenbank sagen denselben Satz |
| S4 | `tennisEingabePruefen` sagt die zwei Sätze der Datenbank |
| S5 | `Posten` bekommt `pflichtmail: boolean`, `postenLesen` liest es (fehlt es: `false`), `fussart` richtet sich danach, `PFLICHTMAIL_ARTEN` und sein Test entfallen |
| S6 | der Test in `profil.test.ts`, der festhält, dass das Feld fehlt, wird umgedreht; das Beispiel `mein_profil.json` wird neu vom Stack geholt |
| S7 | Kommentar in `einladung.ts` und in `member-login` berichtigen |
| S8 | `eventFormularPruefen`: `h < 0.25` |
| S9 | `benachrichtigungTitel`, `postenTitel`, `pushTitel` nehmen `betrifft_vorname`, sonst `betrifft_name`; Leser, Typen, Beispiele und Golden Files nachziehen |
| S10 | `member-login`, `kind_einladen`: ruft `zugang_protokollieren(person, 'einladung')` mit dem Token des Aufrufers vor dem Versand, wie `einladen`. Test dazu |
| S11 | die Sätze im Kern (`checkPlayers` und Nachbarn) wortgleich |

### 3.1 Wortlaute: Der Kern sagt, was die Datenbank sagt

Für jede Zeile der Tabelle „Abweichende Wortlaute“ aus #232 und „Sätze, die Kern und Datenbank verschieden sagen“ aus #236 gilt: **Der Kern übernimmt den Satz der Datenbank,** und ein Test vergleicht ihn mit der Migration. Ausnahmen, bei denen der Satz des Kerns bleibt, weil die Datenbank den Fall anders erkennt und der Kern dem Feld näher ist:

- Längen der Profilfelder („Höchstens N Zeichen.“ am Feld)
- Geschlecht, Anrede, unlesbares Datum im Profil
- Ende und Anmeldeschluss im Veranstaltungsformular („kein gültiger Zeitpunkt“)
- Preis und Plätze im Veranstaltungsformular
- unbekannter Wert für „für wen“ im Suchfilter (der Kern macht daraus `null`)

Der PR zeigt die Tabelle noch einmal, mit dem Stand danach.

## 4. `scripts/app-api.ts` und `docs/native/`

- Die Listen `RPCS`, `NATIVE_RPCS`, `TABELLEN`, `EINGEBETTET`, `REALTIME` für das neue Schema füllen. Grundlage: die alte Fassung der Listen (`git show origin/main:packages/core/scripts/app-api.ts`) und die Zuordnung alt → neu aus den Spalten „Ersetzt“ der Teile 1 bis 8. Die Angabe „wo“ nennt künftig den Bereich der App (etwa „Plätze“, „Konto“), nicht mehr Dateien der früheren Expo-App.
- Ziel bleibt: Die Apps greifen auf keine Tabelle direkt zu. Wo das neue Schema für einen alten Tabellenzugriff eine RPC hat, steht sie in `NATIVE_RPCS`; wo nicht, steht der Zugriff in `TABELLEN` mit Vorschlag, und der PR nennt ihn.
- Neu in der JSON: der Kopf `x-tcm-person` (wer ihn setzt, wofür) und die Edge Function `member-login` mit der Aktion `kind_einladen`, soweit die Apps sie brauchen.
- `docs/native/app-api.json` erzeugen (`pnpm --filter @tcm/core build:app-api`), `app-api.test.ts` wieder mit dem Test, der eine sinnvolle Mindestzahl prüft.
- `docs/native/app-api.md` neu schreiben: gleiche Gliederung wie bisher, neue Namen, Fehlertexte aus `errors.ts`, der Hinweis „Stand vor dem Umbau“ entfällt.

## 5. Golden Files und Leser

- `pnpm --filter @tcm/core build:golden` einmal gesamt; der Golden-Test ist grün; jede Datei unter `packages/core/golden/` hat Fälle und einen Adapter, und umgekehrt (Test dafür, falls es ihn nicht gibt).
- Der Fall „Serie: blocking mit series_id“ bekommt einen Namen in der neuen Sprache.
- `packages/core/golden/README.md` stimmt mit den Bereichen und Dateien überein.
- **Leser:** Jede RPC in `database.types.ts`, die `Json` liefert, hat entweder einen Leser `xLesen(json: unknown)` mit Beispiel unter `src/beispiele/` oder steht in einer Liste `OHNE_LESER` mit einem Satz, warum (etwa: nur der Dienstschlüssel ruft sie). Ein Test liest die RPCs aus den Typen und prüft das. Fehlende Leser schreibt dieses Paket.

## 6. Übergabe an Phase 3: `docs/umbau/16-uebergabe-phase-3.md`

Ein Dokument, aus dem die Sitzungen der Phase 3 arbeiten. Für das Sammeln den Agenten `gleichstand` einsetzen und die PRs #230, #232, #233, #235, #236 und den PR von Paket 4 lesen (`gh pr view <nr>`), dort stehen die Fundstellen je Modul.

1. **Zuordnung alt → neu:** eine Tabelle aller alten RPCs, Tabellen und Spalten, die Web oder Apps heute nennen, mit dem neuen Namen oder „entfällt, stattdessen …“. Erzeugt aus den Spalten „Ersetzt“ der Teile 1 bis 8 und geprüft gegen `database.types.ts`: Jeder neue Name existiert.
2. **Web:** je Bereich (Anmeldung und Onboarding, Startseite, Plätze, Verein mit Getränken, Veranstaltungen und Arbeitsdienst, Konto, Nachrichten, Verwaltung Mitglieder und Anträge, Verwaltung Finanzen, Verwaltung Plätze, Verwaltung Veranstaltungen, Einstellungen, Theke) die Dateien unter `apps/web/src`, die brechen, mit der Zahl der Fundstellen (`pnpm --filter @tcm/web typecheck` als Quelle, die Ausgabe gekürzt im Anhang), und die RPCs, die der Bereich künftig ruft.
3. **Der Kopf `x-tcm-person`:** wo das Web ihn setzen muss (Elternteil handelt für ein Kind) und welche RPCs ihn lesen.
4. **iOS und Android:** je Modul des Kerns, das die Apps nachgebaut haben, die Golden Files, die sich geändert haben, neu sind oder entfallen; dazu die Daten im Push (`art`, `gruppe`, `veranstaltung_id`, `belegung_id`), `istMinderjaehrig` (29. Februar) und die RPCs aus `app-api.json`.
5. **Vorschlag für den Schnitt der Phase 3** in Pakete, die nebeneinander laufen können, mit den Dateien je Paket. Der Vorschlag nennt, welche Pakete die lokale Datenbank für E2E brauchen und deshalb nacheinander laufen.
6. **Was Phase 3 an der CI braucht:** `UMBAU_PHASE=3`, die Bedingung in `.github/workflows/ci.yml`, die Web-, E2E- und App-Checks für `umbau` überspringt (nur nennen, nicht ändern).

## 7. Tests und Prüfung

1. `pnpm db:reset && pnpm db:types`, danach `git diff` auf `database.types.ts` nur mit den erwarteten Änderungen.
2. `pnpm db:test` grün, mit den neuen Tests.
3. `pnpm --filter @tcm/core typecheck`, `test`, `build:golden`, `build:app-api`; `pnpm exec eslint packages supabase/functions`; `pnpm test:functions`.
4. `UMBAU_PHASE=2 pnpm verify:ci` grün.
5. Agenten `migrations-pruefer` und `pruefer` vor dem PR, Befunde behoben oder im PR beantwortet.

## 8. Nachträge aus Paket 4

Aus #238, sie gehören als S12 in die Sammel-Migration:

| Nr. | Was |
|---|---|
| S12a | `anmeldung_stand`: Für eine gesperrte Person liefert `grund` den Satz „Diese Person ist gesperrt.“ (wortgleich mit `ANMELDEDIENST_TEXT.gesperrt`). Die Reihenfolge der Gründe: gelöscht, gesperrt, ohne Adresse, danach wie bisher. `member-login` nimmt den Satz danach aus `grund`; die eigene Prüfung `person.gesperrt` in `einladenEine` darf als zweite Sicherung bleiben |
| S12b | `person_akte`: `person` enthält `import_hinweise` nicht mehr (wie heute schon `altdaten`). `notizen` an der Mitgliedschaft bleiben. Der Leser `personAkteLesen` und das Beispiel `person_akte.json` ziehen nach |

Schon oben enthalten: das Protokoll für `kind_einladen` (S10) und `eingeladen_am` als letzter Versand (S7). Mit S7 entfällt in `AnmeldungStand.eingeladen_am` und in `einladung.ts` der Hinweis „erster Versand, nicht der letzte“; `einladungsStatus` rechnet die Frist dann ab dem letzten Versand.

Nicht geändert wird: Ein pausiertes Kind darf eingeladen werden; nach einer gescheiterten Verknüpfung bleibt der verschickte Link, wie er ist.

## 9. Was der PR nennt

- je Punkt S1 bis S12: was die Migration tut und welcher Test es belegt
- die Tabelle der Wortlaute mit dem Stand danach
- geänderte Golden Files
- neue Leser und die Liste `OHNE_LESER`
- was nicht geprüft wurde
- Fragen an Lucas, je mit Vorschlag
