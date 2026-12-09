# Umbau, Teil 9: Phase 2 im Überblick und Paket 0 (Grundlage des Kerns)

Stand: Entwurf, 09.12.2026. Grundlage: `docs/datenmodell-zielbild.md` („Phasen“), Teile 1 bis 8, `docs/umbau/funktionen.md`.

Phase 1 ist abgeschlossen: Die Datenbank steht. Phase 2 baut die Schicht dazwischen neu, den Kern in `packages/core` und die Edge Functions. Web, iOS und Android folgen in Phase 3 gegen die fertige Schnittstelle.

Dieses Dokument hat zwei Teile: die Regeln für alle Pakete der Phase 2 (Abschnitte 1 und 2) und die Spezifikation von Paket 0 (ab Abschnitt 3).

## 1. Phase 2 im Überblick

### 1.1 Pakete

| Paket | Inhalt | Läuft |
|---|---|---|
| 0 Grundlage | neue Typen, Stufe 2 der lokalen CI, Fehlerübersetzung, Rollen, Zugang, `ich()` und Umschalter, tote Module raus, Gerüst der Golden Files | allein, zuerst |
| 1 Plätze und Startseite | `booking`, `home`, `courtStatus`, `freeSlots`, `offeneSpiele`, `mitspielerFilter`, `tennisAngaben` | nach 0 |
| 2 Geld | `forderungen`, `abrechnung`, `einzug`, `admin`, `sepa/*`, `einstellungen`, `protokoll` | nach 0 |
| 3 Mitgliedschaft, Verein, Versand | `onboarding`, `kontoloeschung`, `einladung`, `merkmaltexte`, `schemas`, `veranstaltungen*`, `drinks`, `benachrichtigungen`, `mailvorlage`, `pushvorlage`, Functions `notification-mails` und `notification-pushes` | nach 0 |
| 4 Anmeldung und Antrag | Functions `member-login` und `mitgliedsantrag`, `antragsmail` | nach 0 |
| 5 Abschluss | `scripts/app-api.ts`, `docs/native/app-api.json` und `.md`, Golden Files gesamt, Liste für die Apps | zuletzt |

Die Pakete 1 bis 4 hängen nur an Paket 0 und brauchen keine Datenbank. Sie dürfen nebeneinander laufen, höchstens zwei zugleich. Die Regel „höchstens eine Aufgabe mit `db:reset`“ trifft nur die Pakete 0 und 5.

### 1.2 Regeln für alle Pakete der Phase 2

1. **Keine Migration.** Fällt in Phase 2 ein Fehler der Datenbank auf, wird er im PR gemeldet und nicht nebenbei behoben. Ob eine Nachbesserung als eigene Migration kommt, entscheidet Lucas.
2. **Felder und Werte heißen wie in der Datenbank.** Typen im Kern übernehmen die Namen der Spalten, der Felder in `jsonb` und der Enum-Werte unverändert (deutsch, mit Unterstrich). Es gibt keine Übersetzungsschicht zwischen Datenbank und Kern.
3. **Namen von Funktionen im Kern bleiben**, wo die Funktion bleibt (`translateDbError`, `checkQuota`, `occupancyKind`). Die Golden Files heißen wie ihre Funktion, und iOS und Android führen dieselben Namen. Neues bekommt deutsche Namen.
4. **Was die Datenbank rechnet oder liefert, steht nicht noch einmal im Kern.** Der Kern behält, was eine Eingabe vor dem Absenden prüft (IBAN, Beträge, Zeiten), was eine Anzeige aus gelieferten Werten ableitet (Texte, Marken, Gruppen) und was Web und Apps gleich rechnen müssen (Raster, Lücken, Korb).
5. **Antworten in `jsonb` bekommen einen Typ und einen Leser.** Form: `export interface X` und `export function xLesen(json: unknown): X`. Der Leser wirft nie. Fehlt ein Feld oder hat es den falschen Typ, setzt er die Vorgabe (`null`, `false`, `0`, `""`, `[]`). Unbekannte Werte eines Enums bleiben als Text stehen. Zu jedem Leser gehört ein Test gegen eine echte Antwort der RPC: als Datei unter `packages/core/src/beispiele/<rpc>.json`, geholt vom lokalen Stack mit einem Konto aus dem Seed. In der Datei steht nichts außer der Antwort; im Test steht, mit welchem Konto sie geholt wurde.
6. **Meldungen der Datenbank gehen unverändert durch.** Kein Modul erkennt eine Meldung am Wortlaut, außer den zwei Stellen in `errors.ts` (Abschnitt 6). Wer eine dritte braucht, begründet sie im PR.
7. **Golden Files ohne Apps.** Für PRs nach `umbau` ist die Regel „Golden Files, iOS und Android im selben PR“ aus `CLAUDE.md` ausgesetzt (Entscheidung Lucas, 09.12.2026). Jeder PR nennt unter „offen“, welche Golden Files sich geändert haben. Paket 5 erzeugt daraus die Liste für Phase 3.
8. **Web und Apps sind bis Phase 3 rot.** `pnpm verify:schnell` in der Wurzel scheitert am Typecheck von `apps/web`. Maßgeblich ist `pnpm verify:ci` (Stufe 2, Abschnitt 5). Niemand ändert in Phase 2 etwas unter `apps/`.
9. **Gemeinsame Dateien.** `index.ts` und die Zusammenführung der Golden Files (Abschnitt 10) ändert jedes Paket nur in seinen eigenen Zeilen. `errors.ts`, `client.ts`, `ich.ts`, `rollen.ts`, `zugang.ts` gehören Paket 0; die anderen Pakete ändern sie nicht.
10. **Bibliotheken nachschlagen.** Vor Code, der `supabase-js`, Zod, Vitest oder Deno nutzt, die aktuelle Dokumentation prüfen (Context7), statt aus dem Gedächtnis zu schreiben.

### 1.3 Entscheidungen von Lucas für Phase 2 (09.12.2026)

1. Schnitt in sechs Pakete wie in 1.1.
2. Golden Files werden auf `umbau` ohne die Apps geändert (Regel 7).
3. Die Daten im Push bekommen neue Namen: `art`, `gruppe`, `veranstaltung_id`, `belegung_id` statt `kind` und `event_id`. Die Apps ziehen in Phase 3 nach (Paket 3).
4. Die Angabe „Interesse an einer Mannschaft“ entfällt ersatzlos (Paket 1). `is_trainer` ist schon mit Teil 1, 2.4 entfallen.
5. Die Bestätigungsmail zum Antrag nennt bei mehreren Personen die Vornamen der weiteren Personen (Paket 4).
6. Bezeichnung und Beschreibung der Einstellungen kommen nur noch aus der Tabelle `einstellungen`. Der Kern behält Reihenfolge und Gruppierung der Seite (Paket 2).

### 1.4 Vorgemerkt für die späteren Pakete

- **Paket 2:** `einzug_datei_daten` liefert bei fehlender BIC den Text `NOTPROVIDED`. Der Adapter macht daraus „keine BIC“, sonst landet der Text im Feld `<BICFI>` der Datei. Mit Test.
- **Paket 3:** Notfallkontakt: Name und Telefon gehen immer zusammen in `person_aendern` (Teil 8, Nachbesserung). Das Zod-Schema prüft „beides oder keins“ vor.
- **Paket 3:** Der Satz „Die Forderung entsteht mit der Anmeldung“ in `eventGebuehrHinweis` stimmt nicht mehr (Teil 7, Entscheidung 1).
- **Paket 4:** Eine gesperrte Person bekommt von der Datenbank nichts mehr (`ich()` liefert `grund: gesperrt`). Zu klären ist, ob `member-login` das Konto zusätzlich in `auth` bannt.
- **Für Lucas, je Umgebung beim Umstieg:** Vault-Einträge `funktionen_url` und `dienst_schluessel` (`docs/goLive.md`).

## 2. Paket 0: Umfang und Grenzen

**Im Paket:**

- `database.types.ts` aus der neuen Datenbank
- Stufe 2 in `scripts/ci-lokal.sh`
- `rollen.ts`, `zugang.ts`, `errors.ts`, `client.ts` auf dem neuen Stand
- neu: `ich.ts` (Antwort von `ich()`, Umschalter, Kopf `x-tcm-person`)
- tote Module raus: `mannschaft.ts`, `fees.ts`, `workDuty.ts`
- `schemas.ts` ausdünnen
- die Benachrichtigungs-Funktionen aus `home.ts` in ein eigenes Modul verschieben, ohne sie zu ändern
- Golden Files: Eingaben und Aufrufe nach Bereich aufteilen; `translateDbError` und `zugangsGrund` neu, `umschalter` dazu
- `scripts/app-api.ts` so weit leeren, dass Skript und Test laufen
- `.github/workflows/ci.yml`: die App-Jobs ruhen für PRs nach `umbau` (Abschnitt 15, Entscheidung 1)

**Nicht im Paket:**

- alle fachlichen Module der Pakete 1 bis 4. Sie behalten in Paket 0 ihre alten Feldnamen; sie hängen nicht an den erzeugten Typen und bleiben grün.
- `supabase/functions/` (Pakete 3 und 4), `apps/`, `tools/import`
- `mein_profil` und die übrigen Leser (Paket 3 und 2)
- `supabase/config.toml`, `supabase/migrations/`, `supabase/tests/`

**Ziel:** Nach Paket 0 typprüft der Kern gegen die neuen Typen, Stufe 2 der lokalen CI ist grün, und die Pakete 1 bis 4 können nebeneinander starten, ohne an denselben Zeilen zu arbeiten.

## 3. Typen

- `pnpm db:reset`, dann `pnpm db:types`. Die Datei `packages/core/src/database.types.ts` wird eingecheckt, wie die CLI sie schreibt, ohne Ergänzung von Hand.
- `client.ts`: Die Kürzel `Row`, `Insert`, `Enums` bleiben. Das Beispiel im Kommentar heißt `Row<"personen">`.
- `index.ts` exportiert weiter `Database` und `Json`.
- `package.json` des Kerns bleibt (`exports["./types"]`).

## 4. Aufräumen

### 4.1 Entfällt

| Datei | Grund | Was mitgeht |
|---|---|---|
| `mannschaft.ts`, `mannschaft.test.ts` | Mannschaften entfallen (`funktionen.md`) | Zeile in `index.ts`; `istMannschaftsNachricht` in `home.ts`; der Zweig „Zur Mannschaft“ in `notificationWebZiel` |
| `fees.ts`, `fees.test.ts` | Die Datenbank rechnet den Beitrag (Teil 3) | Zeile in `index.ts` |
| `workDuty.ts`, `workDuty.test.ts` | Die Datenbank rechnet den Arbeitsdienst (Teil 7) | Zeile in `index.ts` |

Vor dem Löschen prüfen, dass kein anderes Modul des Kerns und keine Function daraus einführt. Fundstellen in `apps/web` zählen nicht (Phase 3), kommen aber in die Liste im PR.

### 4.2 `schemas.ts`

`createBookingSchema`, `drinkPurchaseSchema`, `seriesSchema`, `workDutyEntrySchema` und ihre Typen entfallen, wenn der Kern und die Functions sie nicht nutzen (laut Inventar nutzt auch das Web nur `memberProfileSchema`). `uuidSchema`, `emailSchema`, `ibanSchema`, `amountSchema` und `memberProfileSchema` bleiben unverändert; das Profil-Schema schreibt Paket 3 neu.

### 4.3 Benachrichtigungen aus `home.ts`

`NotificationSymbol`, `notificationSymbol`, `notificationZiel`, `notificationWebZiel`, `groupNotifications` und, falls vorhanden, weitere Funktionen, die nur Benachrichtigungen betreffen, ziehen unverändert nach `benachrichtigungen.ts` (mit ihren Tests nach `benachrichtigungen.test.ts`). `index.ts` exportiert das neue Modul. Inhaltlich ändert sie erst Paket 3. Einzige Änderung hier: der Mannschafts-Zweig entfällt (4.1).

## 5. Stufe 2 der lokalen CI (`scripts/ci-lokal.sh`)

Die Vorgabe wird `UMBAU_PHASE=2`. Der Workflow `.github/workflows/ci.yml` setzt den Schalter nicht, es gilt die Vorgabe aus dem Skript.

| Schritt | Stufe 1 | Stufe 2 | Stufe 3 |
|---|---|---|---|
| Zeitstempel der Migrationen, Stack prüfen | ja | ja | ja |
| Bash-Wächter, Prüfschicht, e2e-flaky | ja | ja | ja |
| `pnpm db:reset` | ja | ja | – (wie auf `main`) |
| Vergleich `database.types.ts` | – | ja, nach dem `db:reset` | ja |
| `pnpm db:test` | ja | ja | ja (in `pnpm verify`) |
| Kern: `pnpm --filter @tcm/core typecheck` und `test` | – | ja | ja (in `pnpm verify`) |
| `@tcm/ui`: `typecheck`; `tools/import`: `typecheck` und `test` | – | ja | ja |
| ESLint über `packages`, `supabase/functions`, `tools`, `scripts` | – | ja | über alles |
| `pnpm test:functions` (Deno) | – | ja | ja |
| Typecheck und Lint von `apps/web`, `next build` | – | – | ja |

- Stufe 3 ist der heutige Zweig für „Phase ≥ 2“ und bleibt unverändert stehen; Phase 3 schaltet ihn ein.
- Die Namen der Pakete (`@tcm/ui`, das Paket in `tools/import`) aus den `package.json` nehmen, nicht aus dieser Tabelle.
- Der Kopfkommentar des Skripts beschreibt die drei Stufen. Die Schlussmeldung nennt, was ruht.
- Bleibt ein Schritt der Stufe 2 nach Paket 0 rot, weil ein Modul der Pakete 1 bis 4 doch an den alten Typen hängt, wird die Bindung in Paket 0 gelöst (kleinster Eingriff) und im PR genannt.
- `CLAUDE.md` (Tabelle „Befehle“) bleibt, wie sie ist; die Stufen sind eine Sache des Umbaus und stehen im Skript.

**App-Jobs der CI:** Die Jobs `android` und `ios` starten, sobald ein PR `packages/core/golden/` ändert (`ci.yml`, `native-aenderungen`). Auf `umbau` laufen sie dann rot, bis die Apps in Phase 3 nachziehen. Sie sind keine Pflicht-Checks. Für die Dauer des Umbaus ruhen sie für PRs nach `umbau` (Abschnitt 15, Entscheidung 1); die Änderung an `ci.yml` gehört zu Paket 0.

## 6. `errors.ts`

Der Ablauf von `translateDbError` bleibt: Netzfehler, Constraint-Namen, durchgereichte Meldung (endet auf `.`, `!` oder `?` und enthält nicht „violates“), Codes, allgemeiner Text.

### 6.1 Constraint-Namen

`CONSTRAINT_TEXTE` wird neu geschrieben; keiner der 23 alten Namen existiert noch.

Aufgenommen wird jeder benannte Constraint und jeder eindeutige Index der neuen Migrationen, dessen Verletzung einen Client roh erreichen kann. Das sind:

- Eindeutigkeit und Ausschluss, die zwei gleichzeitige Aufrufe trotz Vorprüfung in der RPC verletzen können (`unique`, `exclude`, eindeutige Indizes),
- Fremdschlüssel und Checks nur dort, wo keine RPC vorher mit einem Satz prüft.

Vorgehen: alle Namen aus `supabase/migrations/2027*.sql` sammeln, je Name entscheiden, im PR als Tabelle (Name, Text oder „fängt die RPC ab“). Start der Liste aus dem Inventar:

`personen_email_key`, `personen_nuliga_id_key`, `mitgliedschaften_ohne_ueberschneidung`, `vertretungen_eine_je_person`, `mandate_eines_je_person`, `mitgliedsantraege_offen_je_email`, `plaetze_name_eindeutig`, `mitspieler_person_einmal`, `getraenke_name_eindeutig`, `anmeldungen_eine_je_person`, `forderungen_eine_je_zuordnung_und_zeitraum`, `lastschrift_posten_forderung_gilt`, `rueckgaben_eine_je_lastschrift`, `beitragsstaffeln_ohne_ueberschneidung`, `beitragszuordnungen_ohne_ueberschneidung`, dazu der Ausschluss gegen doppelte Belegung in `20270101001600_plaetze.sql`.

Die Texte folgen `docs/begriffe.md` und sagen, was zu tun ist, ohne Fachwort der Datenbank („Diese E-Mail-Adresse wird bereits verwendet.“). Wo die Datenbank für denselben Fall schon einen Satz hat, gilt derselbe Wortlaut.

Test: Jeder Schlüssel von `CONSTRAINT_TEXTE` kommt in den Migrationen vor (der Test liest `supabase/migrations/`). So fällt ein umbenannter Constraint auf.

### 6.2 Codes

`CODE_TEXTE` bleibt. Die neuen Migrationen nutzen `invalid_parameter_value` (22023), `check_violation` (23514), `no_data_found` (P0002), `insufficient_privilege` (42501), `unique_violation` (23505), `exclusion_violation` (23P01); alle sind gedeckt.

### 6.3 Erkennen am Wortlaut

Zwei Stellen, beide mit einem Test, dass der Wortlaut in den Migrationen steht:

| Funktion | Erkennt | Wozu |
|---|---|---|
| `isSlotConflict(error)` (bleibt) | Code 23P01 oder „bereits belegt“ (`Dieser Platz ist zu der Zeit bereits belegt.`) | Der Plan lädt neu |
| `istHandelnAbgelehnt(error)` (neu) | Code 42501 und `Für diese Person darfst du nicht handeln.` | Der Client setzt den Umschalter auf die eigene Person zurück |

Der Wortlaut steht je als exportierte Konstante in `errors.ts`.

## 7. `rollen.ts`

- `Rolle = Enums<"rolle">` mit `vorstand`, `app_admin`, `platzwart`. Der Typ `AppRole` entfällt.
- `ROLLEN` in der Reihenfolge Vorstand, App Admin, Platzwart; Bezeichnungen und Beschreibungen bleiben im Wortlaut. `brauchtLogin` bleibt nur, wenn die Datenbank es so prüft (`rolle_setzen` in `20270101000400_personen_rpcs.sql`, Teil 1); sonst heißt das Feld nach dem, was die Datenbank verlangt, oder entfällt.
- `hatVolleRechte(rollen)` und `hatPlatzRechte(rollen)` bleiben für die Anzeige fremder Personen. Für die eigene Person gilt `ich().volle_rechte`; das steht im Kommentar.
- `rollenLabel(rolle)`: Der Sonderfall `member` → „Spieler“ entfällt.
- `rollenMarken(rollen: readonly string[] | null | undefined)`: nur noch die Rollen, ohne Trainer und Mannschaftsführer.
- Der Kopfkommentar nennt die neuen Stellen (`rollen`, `private.hat_volle_rechte`, `private.darf_plaetze`).

## 8. `zugang.ts`

`ich()` ersetzt `mein_zugang`. Hat das Konto keinen Zugang, liefert es `zugang: false` und einen Grund.

| Grund | Wann | Satz |
|---|---|---|
| `keine_person` | Zum Konto gehört keine Person | „Zu diesem Konto gehört keine Person im Verein.“ |
| `geloescht` | Das Konto wurde gelöscht | „Dieses Konto wurde gelöscht.“ |
| `gesperrt` | Der Verein hat gesperrt | „Der Verein hat deinen Zugang gesperrt.“ (wie bisher) |
| `pausiert` | Der Zugang eines Kindes ist pausiert | „Dein Zugang ist im Moment pausiert. Bitte sprich mit deinen Eltern.“ |
| `unbekannt` | alles andere, auch aus `?grund=` | „Mit diesem Konto ist im Moment keine Anmeldung möglich.“ (wie bisher) |

- `ZugangsGrund` und `zugangsGrund(wert)` bekommen diese fünf Werte. `archiviert` und `ausgetreten` entfallen: Wer keine laufende Mitgliedschaft hat, behält den Zugang und ist nur kein Mitglied mehr (`ich().mitglied = false`, Teil 1).
- `KEIN_ZUGANG_TITEL` und `KEIN_ZUGANG_KONTAKT` bleiben. Bei `pausiert` zeigt die Oberfläche den Kontakt-Satz nicht; dafür `keinZugangKontakt(grund): string | null`.
- Golden File `zugangsGrund` neu.

## 9. `ich.ts` (neu)

### 9.1 Antwort von `ich()`

Quelle: `public.ich()` in `20270101001500_*.sql` (letzter Stand).

```ts
export type HandelnArt = "selbst" | "vertretung" | "zahler";

export interface IchPerson {
  id: string;
  vorname: string;
  nachname: string;
  minderjaehrig: boolean;
  mitglied: boolean;
  art: HandelnArt | string;
  onboarding_offen: boolean;
}

export interface Ich {
  zugang: boolean;
  grund: string | null;
  theke: boolean;
  person: { id: string; vorname: string; nachname: string } | null;
  rollen: string[];
  volle_rechte: boolean;
  mitglied: boolean;
  onboarding_offen: boolean;
  braucht_mandat: boolean;
  hat_mandat: boolean;
  personen: IchPerson[];
}

export function ichLesen(json: unknown): Ich;
```

- `braucht_mandat` und `hat_mandat` fehlen in der Antwort ohne Person; der Leser setzt `false`.
- Beispiele für den Test (Regel 5): Vorstand, Elternteil mit Kind (`eltern@tcm.local`), Thekenkonto (`theke@tcm.local`), gesperrte Person. Vier Dateien unter `src/beispiele/`.
- Dazu Fälle von Hand: `null`, `{}`, falsche Typen.

### 9.2 Umschalter

Die Datenbank liest aus dem Kopf `x-tcm-person`, für wen gehandelt wird (`private.betroffene_person`, Teil 1). Erlaubt sind die eigene Person und Personen mit `art = vertretung`. Für Personen mit `art = zahler` darf man nicht handeln; man sieht nur ihre Abrechnung.

```ts
export const HANDELN_KOPF = "x-tcm-person";

/** Für wen die Person im Umschalter handeln kann: sie selbst zuerst, dann die Vertretenen. */
export function handelbarePersonen(ich: Ich): IchPerson[];

/** Personen, deren Abrechnung man als Zahler sieht, ohne für sie zu handeln. */
export function zahlerPersonen(ich: Ich): IchPerson[];

/** Die gewählte Person, wenn sie erlaubt ist, sonst die eigene. Nie eine fremde. */
export function gewaehltePerson(ich: Ich, personId: string | null | undefined): IchPerson | null;

/** Kopfzeilen für einen Aufruf: leer für die eigene Person, sonst der Kopf. */
export function handelnKopf(ich: Ich, personId: string | null | undefined): Record<string, string>;

/** Wessen Abrechnung man sehen kann: die eigene Person, dann die Vertretenen, dann die Zahler-Personen, ohne Doppel. */
export function abrechnungsPersonen(ich: Ich): IchPerson[];

/** Kopfzeilen für Aufrufe, die private.abrechnung_fuer lesen: leer für die eigene Person, sonst der Kopf. */
export function abrechnungKopf(ich: Ich, personId: string | null | undefined): Record<string, string>;

/** Beschriftung im Umschalter: „Vorname Nachname“, bei der eigenen Person „Ich (Vorname)“. */
export function umschalterText(ich: Ich, person: IchPerson): string;
```

- `handelnKopf` setzt den Kopf nur für eine Person aus `handelbarePersonen`, die nicht die eigene ist. Für alles andere (unbekannte Id, Zahler, `null`) liefert es `{}`. Der Client schickt also nie eine Id, die die Datenbank abweist, außer die Vertretung endet zwischen zwei Aufrufen; dafür gibt es `istHandelnAbgelehnt` (6.3).
- `abrechnungKopf` setzt den Kopf für eine Person aus `abrechnungsPersonen`, die nicht die eigene ist, also auch für eine Person mit `art = zahler`; sonst `{}`. `handelnKopf` und `handelbarePersonen` bleiben streng, ohne Zahler.
- Welcher Kopf zu welchem Aufruf gehört: Alles, was `private.abrechnung_fuer` liest (heute `mein_beitrag` und `meine_forderungen`), nimmt `abrechnungKopf`; alle anderen Aufrufe nehmen `handelnKopf`. Das steht auch im Kopfkommentar von `ich.ts`.
- Golden File `umschalter` mit `handelbarePersonen`, `gewaehltePerson`, `handelnKopf`, `umschalterText`, `abrechnungsPersonen` und `abrechnungKopf` für dieselben Eingaben (ein Aufruf, der alle sechs Ergebnisse liefert).
- Echtes Beispiel für den Zahler: `supabase/seed.sql` enthält Pia Platzwart, für die Paul nur zahlt (ohne Vertretung). `ich()` von `platzwart@tcm.local` liegt als `src/beispiele/ich-zahler.json` vor; die Zahler-Tests in `ich.test.ts` stützen sich darauf.

### 9.3 `client.ts`

`createTcmClient(config, optionen?)` bekommt `optionen.kopf?: Record<string, string>`, das als globale Kopfzeilen an `supabase-js` geht. Wie die Option heißt, in der Dokumentation von `supabase-js` nachschlagen (Regel 10). Die Prüfungen auf fehlende Zugangsdaten und auf den Dienstschlüssel bleiben. Wie Web (Server-Komponenten, Cookie) und Apps die gewählte Person halten, ist Phase 3.

## 10. Golden Files: Gerüst

Damit die Pakete 1 bis 4 nicht dieselbe Datei ändern:

- `src/golden/faelle.ts` und `src/golden/aufrufe.ts` werden nach Bereich geteilt: `src/golden/faelle/<bereich>.ts` und `src/golden/aufrufe/<bereich>.ts`. `faelle.ts` und `aufrufe.ts` führen nur noch zusammen.
- Bereiche und Besitzer:

| Bereich | Golden Files | Paket |
|---|---|---|
| `zeit` | `berlinTime, minutesOf, minutesToTime, timeToMinutes, dayLabel, dayTag` | 1 |
| `plaetze` | `bookingActions, canStartAt, checkPlayers, courtStatusAt, freeCourtsNow, freeGaps, freeSlotsOfDay, missingPlayers, occupancyKind, occupancyLabel, blockingLabel, otherPlayersLabel, startInGap, umsetzZiele, upcomingBookings, offenesSpielText` | 1 |
| `geld` | `formatCents, CHARGE_KIND_LABEL` | 2 |
| `getraenke` | `changeBasket, basketReminder, basketAfterBatch, drinkBatchReport, basketSummary, sumOpenDrinks, canVoidSelf` | 3 |
| `veranstaltungen` | die 13 Dateien `event*` | 3 |
| `konto` | `merkmalBeschreibung` | 3 |
| `grundlage` | `translateDbError, zugangsGrund, sichererWeiterPfad, umschalter` | 0 |

- Die Zuordnung richtet sich nach dem Modul, in dem die Funktion liegt; weicht eine Datei ab, gilt das Modul.
- `golden.test.ts` und `scripts/build-golden.ts` bleiben im Verhalten gleich.
- **Prüfung der Aufteilung:** Nach dem Teilen und vor jeder inhaltlichen Änderung ergibt `pnpm --filter @tcm/core build:golden` keinen Unterschied in `packages/core/golden/` (eigener Commit). Danach ändern sich in Paket 0 genau `translateDbError.json` und `zugangsGrund.json`, und `umschalter.json` kommt dazu.
- `packages/core/golden/README.md` nennt die neue Lage der Eingaben.

## 11. `scripts/app-api.ts` und `docs/native/`

Das Skript wirft, sobald ein Name in den Typen fehlt; die Listen nennen rund 60 alte Namen.

- `RPCS`, `NATIVE_RPCS`, `TABELLEN`, `EINGEBETTET` und `REALTIME` werden geleert. Die Bauart des Skripts bleibt.
- `docs/native/app-api.json` wird neu erzeugt (fast leer) und trägt im `$kommentar` den Satz, dass Paket 5 der Phase 2 die Listen füllt.
- `app-api.test.ts`: Der Test „ist aktuell“ bleibt. Der Test „neun Tabellen“ entfällt. Die übrigen bleiben, auch wenn sie über leere Listen laufen.
- `docs/native/app-api.md` bekommt oben einen Hinweis in einem Absatz: Stand vor dem Umbau, wird in Paket 5 neu geschrieben. Sonst bleibt die Datei.

## 12. `index.ts`

- Zeilen für `mannschaft`, `fees`, `workDuty` raus; `ich` und `benachrichtigungen` dazu.
- Die Zeilen stehen nach Paket gruppiert, mit einem Kommentar je Gruppe (Grundlage, Plätze, Geld, Mitgliedschaft und Verein), damit parallele Pakete verschiedene Stellen ändern.

## 13. Tests

1. `ichLesen`: vier Beispiele vom Stack, dazu `null`, `{}`, falsche Typen.
2. Umschalter: eigene Person zuerst; Vertretene handelbar; Zahler nicht handelbar; unbekannte Id fällt auf die eigene Person; `handelnKopf` leer für die eigene Person, für Zahler und für Unbekannte.
3. `translateDbError`: jeder neue Constraint-Name; durchgereichte Meldung; die sechs Codes; Netzfehler; roher Text mit „violates“ ohne bekannten Namen ergibt den Text des Codes.
4. `CONSTRAINT_TEXTE` gegen die Migrationen (6.1); die zwei Wortlaute gegen die Migrationen (6.3).
5. `isSlotConflict`, `istHandelnAbgelehnt`.
6. `rollen`: Marken, Bezeichnungen, volle Rechte und Platzrechte mit den deutschen Werten.
7. `zugangsGrund` und die Sätze für alle fünf Gründe.
8. `createTcmClient` mit Kopf; die beiden Abweisungen bleiben.
9. Golden-Test grün; `app-api.test.ts` grün.
10. `pnpm verify:ci` in Stufe 2 grün, lokal und in der CI.

## 14. Was der PR nennt

- die Tabelle der Constraint-Namen mit Entscheidung (6.1),
- welche Golden Files sich geändert haben (Regel 7),
- Fundstellen in `apps/web`, die durch das Aufräumen brechen (gelöschte Module, umbenannte Typen), als Liste für Phase 3,
- jede Stelle, an der ein Modul der Pakete 1 bis 4 angefasst werden musste, damit Stufe 2 grün ist,
- Fehler der Datenbank, die aufgefallen sind (Regel 1).

## 15. Entscheidungen von Lucas zu Paket 0 (09.12.2026)

1. **App-Jobs der CI auf `umbau`:** In `.github/workflows/ci.yml` bekommen die Jobs `android` und `ios` für die Dauer des Umbaus zusätzlich die Bedingung „nicht für PRs nach `umbau`“ (`github.base_ref != 'umbau'`, wie beim Job `e2e`). Der Kopfkommentar der Datei nennt es. Phase 3 nimmt die Bedingung wieder heraus. Das ist der ausdrückliche Auftrag für diese eine Änderung an `.github/`; sonst bleibt der Ordner unberührt.
2. **Sätze bei fehlendem Zugang:** wie in Abschnitt 8.
3. **Eigene Person im Umschalter:** „Ich (Vorname)“.
4. **Abrechnung für Zahler:** Die Spezifikation war unvollständig, weil `private.abrechnung_fuer()` im Kopf auch Personen erlaubt, für die man zahlt. `ich.ts` bekommt `abrechnungsPersonen` und `abrechnungKopf` (9.2); `handelnKopf` und `handelbarePersonen` bleiben streng.
5. **Sätze mit „Bitte lade die Seite neu.“:** Die beiden Texte für `beitragszuordnungen_ohne_ueberschneidung` und `mandate_eines_je_person` (6.1) bleiben so.
6. **Zahler im Seed:** `supabase/seed.sql` bekommt eine Person, für die ein anderes Konto nur Zahler ist, und das echte Beispiel von `ich()` dazu. Nur, wenn `pnpm db:test` unverändert grün bleibt; Änderungen an `supabase/tests/` und an Migrationen gibt es dafür nicht.

## 16. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| `mein_zugang` und `am_i_admin` als eigene RPCs | beides in `ich()` |
| Gründe `archiviert`, `ausgetreten` | entfallen; ohne Mitgliedschaft bleibt der Zugang |
| Rollen `board`, `admin`, `groundskeeper`, dazu Trainer und Mannschaftsführer als Marken | `vorstand`, `app_admin`, `platzwart` |
| Beitrag und Arbeitsdienst im Kern nachgerechnet | rechnet nur die Datenbank |
| kein Handeln für andere | Umschalter mit Kopf `x-tcm-person` |
| lokale CI kennt Phase 1 und „ab 2“ | drei Stufen |
