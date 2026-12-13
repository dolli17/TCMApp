# Umbau, Teil 12: Phase 2, Paket 3a (Kern: Mitgliedschaft, Veranstaltungen, Getränke)

Stand: Entwurf, 09.12.2026. Grundlage: Teil 9 (`09-kern-grundlage.md`, Regeln 1.2), Teil 2 (`02-antrag-onboarding-lebenslauf.md`), Teil 6 (`06-getraenke.md`), Teil 7 (`07-veranstaltungen-arbeitsdienst.md`), Teil 8 (`08-uebriges.md`), `docs/umbau/funktionen.md`.

Paket 3 aus Teil 9 ist geteilt: 3a (dieser Teil) trägt die Module für Mitgliedschaft, Veranstaltungen und Getränke, 3b (Teil 13) den Versand. Beide hängen nur an Paket 0 und laufen nebeneinander.

## 1. Umfang und Grenzen

**Im Paket:** `onboarding.ts`, `kontoloeschung.ts`, `einladung.ts`, `merkmaltexte.ts`, `schemas.ts`, `veranstaltungen.ts`, `veranstaltungen-mitglieder.ts`, `drinks.ts` mit ihren Tests; neu `profil.ts` und `arbeitsdienst.ts`; die Golden-Bereiche `veranstaltungen`, `getraenke` und `konto`; die eigenen Zeilen in `index.ts`.

**Nicht im Paket:** alles aus Teil 9, Regel 9; `benachrichtigungen.ts`, `mailvorlage.ts`, `pushvorlage.ts` und `supabase/functions/` (Paket 3b); `antragsmail.ts` und das Schema für den Antrag (Paket 4); die Module der Pakete 1 und 2; `apps/`, Migrationen.

**Braucht keine Datenbank zum Schreiben.** Kein `db:reset`, kein `db:test`, kein `pnpm verify:ci` lokal; es läuft eine zweite Sitzung nebenher. Den laufenden lokalen Stack darf die Sitzung lesend nutzen, um die Beispiele für die Leser zu holen (Regel 5). Geprüft wird mit `pnpm --filter @tcm/core typecheck`, `test`, `build:golden`, ESLint über `packages` und am Ende die CI.

**Reihenfolge der Commits:** Profil und Schema, Onboarding, Kündigung und Konto löschen, Einladung und Merkmale, Veranstaltungen, Arbeitsdienst, Getränke, Golden Files.

## 2. Grundsatz

Wie in Teil 10, Abschnitt 2: Zeilen und jsonb-Antworten tragen die Namen der Datenbank; eigene Formen des Kerns und die Namen der Funktionen bleiben (Regel 3); Kommentare nennen die neuen RPCs. Was die Datenbank liefert oder rechnet, steht nicht noch einmal im Kern (Regel 4). Wo ein Typ aus `database.types.ts` ableitbar ist (Rückgabe einer Tabellen-RPC, Enum), wird er abgeleitet und nicht von Hand geschrieben.

Maßgeblich ist immer der letzte Stand einer Funktion in den Migrationen. Weicht diese Spezifikation davon ab, gilt die Datenbank, und der PR nennt die Abweichung.

## 3. Profil und Schema (`profil.ts`, `schemas.ts`)

- Neu `profil.ts`: `MeinProfil` und `meinProfilLesen(json)` für `mein_profil()` (Felder wie die RPC sie baut: Stammdaten, `hat_zugang`, `minderjaehrig`, `mitglied`, `mitgliedschaft {nummer, beginn, ende, gekuendigt_am, kuendigung_bestaetigt_am, spielrecht, spielrecht_seit}`; `kuendigung_bestaetigt_am` fehlt in der RPC noch, siehe Abschnitt 5 oder `null`). Beispiele: ein Mitglied und eine Person ohne Mitgliedschaft.
- `memberProfileSchema` (Name bleibt) prüft die Eingabe für `person_aendern(p_aenderung)`. Die Felder heißen wie in `private.person_eingabe`: `vorname, nachname, titel, geschlecht, anrede, geburtsdatum, telefon, mobil, strasse, plz, ort, land, staatsangehoerigkeit, notfall_name, notfall_telefon, notfall_beziehung`. `lk` und `nuliga_id` prüft `tennisEingabePruefen` (Paket 1), sie stehen nicht im Schema. Die E-Mail ändert das Mitglied nicht über dieses Schema.
- Die Grenzen kommen aus den Constraints `personen_*_laenge` und den Enums `geschlecht` und `anrede`. Ein Test liest sie aus den Migrationen (Hilfe `geld-testhilfe.ts`; sie darf dafür in einen neutralen Namen umziehen, etwa `migrationen-testhilfe.ts`, wenn der PR es nennt).
- **Notfallkontakt:** `notfall_name` und `notfall_telefon` beide gesetzt oder beide leer. Meldung wie die Datenbank: „Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins.“ Der Fehler hängt am Feld, das fehlt.
- Neu `profilAenderung(eingabe, bisher)`: das Objekt für `person_aendern` mit nur den geänderten Feldern, leer als `null`. Ändert sich eines der beiden Notfallfelder, gehen immer beide mit (Teil 8, Nachbesserung).
- `uuidSchema`, `emailSchema`, `ibanSchema`, `amountSchema` bleiben.

## 4. Onboarding (`onboarding.ts`)

Die Schritte, ihre Pflicht und ihr Stand kommen aus `mein_onboarding()`. Der Kern rechnet sie nicht mehr.

- `MeinOnboarding` und `meinOnboardingLesen(json)` nach dem letzten Stand von `mein_onboarding()`: `person_id, abgeschlossen_am, minderjaehrig, schritte [{schluessel, pflicht, erledigt}], fehlende_stammdaten, offene_rechtstexte, personen [{id, vorname, nachname, onboarding_offen}]` und was spätere Migrationen ergänzt haben (Mandat, Mail-Vorliebe, Push-Gerät). Beispiele: eine Person mit offenem Onboarding, eine fertige, ein Elternteil mit Kind.
- `OnboardingSchrittKey` sind die Schlüssel, die `private.onboarding_schritte` liefert. Ein Test liest sie aus den Migrationen.
- `onboardingSchritte(onboarding)` gibt die Schritte der Datenbank in ihrer Reihenfolge mit einem Titel je Schlüssel zurück. Ein unbekannter Schlüssel bekommt seinen Namen als Titel und bleibt in der Liste.
- `naechsterPflichtschritt(onboarding)` ist der erste Schritt mit `pflicht` und nicht `erledigt`.
- Es entfallen: `OnboardingZustand`, `LETZTER_PFLICHTSCHRITT`, die Regel, welche Schritte Pflicht sind, und `mandatstext` (den Text liefert `mandat_vorschau()`, Leser in Paket 2).
- `istMinderjaehrig(geburtsdatum, heute)` bleibt für Formulare, die vor dem Speichern wissen müssen, ob jemand minderjährig ist (Antrag, Person anlegen). Der Kommentar nennt `private.ist_minderjaehrig`.
- Texte: Titel je Schritt, dazu je fehlendem Stammdatum (`fehlende_stammdaten`) eine Bezeichnung für das Formular. Die Tabelle steht im PR.

## 5. Kündigung und Konto löschen (`kontoloeschung.ts`)

Bisher gab es einen einzigen Antrag „Konto löschen“ an den Vorstand, als freie Nachricht. Jetzt sind es zwei Wege:

- **Kündigung bleibt ein Antrag, den der Vorstand bestätigt** (Entscheidung von Lucas, 09.12.2026; so steht es im Zielbild und in der Datenbank). Die Person reicht sie im Konto ein (`kuendigen(p_grund)`, immer zum 31.12. des laufenden Jahres). Der Vorstand bekommt „Kündigung eingegangen“ und bestätigt in der Verwaltung (`kuendigung_bestaetigen`); die Person bekommt „Kündigung bestätigt“. Bis dahin kann sie die Kündigung zurücknehmen (`kuendigung_zuruecknehmen()`), danach nur noch über den Vorstand. Kein Text im Kern darf so klingen, als sei die Kündigung mit dem Einreichen erledigt: Der Knopf heißt „Kündigung einreichen“, die Erfolgsmeldung sagt, dass der Vorstand sie noch bestätigt.
- **Konto löschen tut die Person selbst** (`konto_loeschen_pruefen()` nennt, was dagegen steht; `konto_loeschen(p_bestaetigung)` verlangt den Nachnamen).

Ein Elternteil tut beides für sein Kind.

Die Datenbank trägt das Ende schon beim Einreichen ein; die Bestätigung ändert es nicht. Das ist kein Thema für den Kern, der PR nennt es nur, falls ein Text davon abhängt.

- `KUENDIGUNG_TEXT` und `KONTO_LOESCHEN_TEXT`: Titel, Erklärung, Feldbezeichnung, Knopf, Frage zur Bestätigung, Erfolgsmeldung. Die Erklärung zur Kündigung nennt das Ende zum Jahresende, die Bestätigung durch den Vorstand und dass die Kündigung bis dahin zurückgenommen werden kann; dazu Knopf, Frage und Erfolgsmeldung fürs Zurücknehmen. Die Erklärung zum Löschen sagt klar, dass Konto und Anmeldung für App und Web gelöscht werden und dass der Verein aufbewahrt, was er aufbewahren muss (Apple-Regel 5.1.1(v); darüber findet ein App-Prüfer die Kontolöschung).
- `kuendigungPruefen(grund)`: leer heißt kein Grund, höchstens 500 Zeichen, Satz wie die Datenbank („Der Grund darf höchstens 500 Zeichen lang sein.“).
- `kontoLoeschenPruefen(eingabe, nachname)`: Vorprüfung der Bestätigung wie die Datenbank (ohne Rücksicht auf Groß- und Kleinschreibung und Leerraum), Satz „Zur Bestätigung bitte den Nachnamen eingeben.“
- Die Hindernisse aus `konto_loeschen_pruefen()` sind fertige Sätze und gehen unverändert durch.
- `kuendigungStand(mitgliedschaft, heute)` aus `mein_profil().mitgliedschaft`, vier Stände mit Text für die Zeile im Konto: nicht gekündigt; eingereicht, wartet auf den Vorstand (zurücknehmbar); vom Vorstand bestätigt zum Datum; beendet. Ob bestätigt ist, steht in `kuendigung_bestaetigt_am`. **Dieses Feld liefert `mein_profil()` heute nicht** (nur `gekuendigt_am` und `ende`). Der Leser liest es trotzdem (fehlt es, `null`), das Beispiel enthält es, und der PR merkt es für die Sammel-Migration vor (Paket 5). Ein Test hält fest, dass die Migration das Feld noch nicht liefert, damit Paket 5 ihn umdreht.
- Es entfallen: `KONTOLOESCHUNG_TEXT`, `kontoloeschungPruefen`, `kontoloeschungMeldung`, `KONTOLOESCHUNG_NACHRICHT_MAX`.
- Die Texte stehen als Tabelle im PR.

## 6. Einladung und Merkmale

- `einladung.ts`: Die Funktion bleibt. Der Kommentar nennt die Quelle der Eingaben: `anmeldung_stand(p_person_id)` (`eingeladen_am`, `letzte_anmeldung`, `hat_zugang`) und `onboarding_offen`. Gibt die Datenbank den Stand der Einladung schon fertig her, entfällt die Rechnung im Kern, und der PR nennt es.
- `merkmaltexte.ts`: Die Einträge `mannschaft_interesse` und `booking_mail` entfallen. `foto` bleibt, sein Ausgangstext wird gegen Seed und Migrationen geprüft (Test). Der Zweig für Texte ohne Umlaute entfällt. Braucht `mailbenachrichtigung` in der Sicht der Verwaltung einen eigenen Satz, kommt er dazu. Die Felder heißen wie `meine_merkmale` sie liefert (`code`, `beschreibung`).

## 7. Veranstaltungen (`veranstaltungen.ts`, `veranstaltungen-mitglieder.ts`)

### 7.1 Werte

| Bisher | Neu |
|---|---|
| `EventKind` `arbeitsdienst, fest, termin` | Enum `veranstaltungsart`: `fest, termin, arbeitseinsatz` |
| `EventStatus` `draft, published, cancelled` | Enum `veranstaltungsstand`: `entwurf, veroeffentlicht, abgesagt` |
| `EventRegistrationStatus` `registered, waitlisted, cancelled` | Enum `anmeldestand`: `angemeldet, wartend, abgemeldet` |

Die Typnamen bleiben, ihre Werte kommen aus `Enums<…>`. Die Bezeichnung zu `arbeitseinsatz` richtet sich nach `docs/begriffe.md`.

### 7.2 Zeilen

| Typ | Quelle | Felder |
|---|---|---|
| `EventInfo`, `MitgliedEvent` | `veranstaltungen_fuer_mich()` | `id, art, titel, beschreibung, ort, beginn, ende, stand, mit_anmeldung, anmeldeschluss, plaetze, begleitpersonen_erlaubt, gebuehr_cent, stunden, personen, warteliste, mein_stand, meine_begleitpersonen, meine_bemerkung, meine_gebuehr_cent, meine_forderung_id, meine_forderung_stand, meine_stunden` |
| `EventZahlen` und die Zeile der Verwaltung | `veranstaltungen_uebersicht()` | wie die RPC sie liefert, darunter `anmeldungen, personen, warteliste, abgemeldet, bestaetigt, forderungen, forderungen_cent, offen, offen_cent, gebuehren_am, angekuendigt_am, erinnert_am` |
| `TeilnehmerZeile` | `veranstaltung_teilnehmer(p_veranstaltung)` | `anmeldung_id, person_id, name, stand, begleitpersonen, bemerkung, angemeldet_am, wartend_seit, abgemeldet_am, bestaetigt_am, stunden, forderung_id, forderung_cent, forderung_stand` |
| `EventSpeichernDaten` | Argumente von `veranstaltung_speichern` | `p_id, p_art, p_titel, p_beschreibung, p_ort, p_beginn, p_ende, p_mit_anmeldung, p_anmeldeschluss, p_plaetze, p_begleitpersonen_erlaubt, p_gebuehr_cent, p_stunden, p_veroeffentlichen` |

Die Typen leiten sich aus `database.types.ts` ab. `EventFormular` ist eine eigene Form des Kerns und behält ihre Felder; `eventFormularPruefen` bildet sie auf die Argumente ab und prüft vor, was die Datenbank abweist (Teil 7: ein Arbeitseinsatz hat weder Gebühr noch Begleitpersonen; die Art lässt sich mit Anmeldungen nicht ändern).

### 7.3 Die Gebühr entsteht mit dem Schluss

Die Forderung entsteht nicht mehr mit der Anmeldung, sondern durch einen Lauf nach dem Anmeldeschluss (Teil 7, Entscheidung 1). Bis dahin ist Abmelden kostenlos.

- `eventGebuehrHinweis`: „12,00 € pro Person – auch für jede Begleitperson. Die Gebühr wird nach dem Anmeldeschluss am 30.10. fällig und per Lastschrift eingezogen. Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr.“ Ohne Begleitpersonen fällt der Einschub weg.
- `eventWartelisteText`: der Halbsatz „erst dann entsteht eine Forderung“ entfällt; der Satz endet mit „… rückst du bis zum Anmeldeschluss automatisch nach.“
- `eventAbmeldenKnopf` bleibt im Wortlaut („Abmelden (bis 30.10. kostenlos)“, danach „Abmelden (Gebühr bleibt)“).
- Neu `eventMeineGebuehrText(e)`: was das Mitglied nach der Anmeldung zu seiner Gebühr sieht, aus `meine_gebuehr_cent` und `meine_forderung_stand` (noch keine Forderung: Betrag und Tag der Fälligkeit; danach der Stand in den Worten aus `FORDERUNGSSTAND`, Paket 2).
- `eventSchritte` und `eventTodos` der Verwaltung folgen dem neuen Ablauf: kein Schritt „Forderungen anlegen“ von Hand; Bestätigen der Stunden je Person (Teil 7); Hinweis bei einer Absage mit bezahlten Gebühren. Die Schritte und Aufgaben stehen als Tabelle im PR.

### 7.4 Sonst

`eventZeitText`, `eventLangeZeit`, `eventDatumKachel`, `eventMonatsGruppen`, `berlinLokalZuIso`, `isoZuBerlinLokal`, `csvFeld`, `teilnehmerCsv` rechnen wie bisher; es ändern sich nur die Feldnamen der Zeilen, aus denen sie lesen.

## 8. Arbeitsdienst (`arbeitsdienst.ts`, neu)

Die Datenbank rechnet Soll, Ist und Betrag. Der Kern beschriftet.

- Typen aus `mein_arbeitsdienst(p_jahr)` (`jahr, soll, ist, fehlend, betrag_cent, abgerechnet, forderung_id`) und `meine_arbeitsstunden(p_jahr)` (`id, tag, stunden, beschreibung, veranstaltung_id`).
- `arbeitsdienstText(zeile)`: Kurzzeile für das Konto und ein Satz dazu, für die Fälle kein Soll, Soll erfüllt, Stunden fehlen (mit dem Betrag, der dafür anfiele), abgerechnet. Stunden mit Komma, „1 Stunde“ und „2 Stunden“ (`stundenText` aus `veranstaltungen.ts`).
- Die Texte stehen als Tabelle im PR.

## 9. Getränke (`drinks.ts`)

- Der Korb bleibt (`changeBasket`, `basketSummary`, `basketAfterBatch`, `parseBasket`, `basketReminder`, `drinkBatchReport`, `MAX_DRINK_QUANTITY`). `basketSummary` liest `preis_cent` aus den Zeilen von `getraenkekarte()`.
- `canVoidSelf(entnahme, now)`: wahr, wenn `storniert_am` leer ist und `now` vor `stornierbar_bis` liegt (Zeile aus `meine_entnahmen`). Das Fenster in Minuten kennt der Kern nicht mehr; ist `stornierbar_bis` leer, ist die Antwort falsch.
- Es entfallen: `DrinkPurchase`, `MonthlySummaryLine`, `activePurchases`, `purchaseTotalCents`, `summarizeByItem`, `monthlyTotalCents` (die Summen liefert `meine_getraenke_summe`), `isDebitable` (den Mindestbetrag wendet der Einzug an).
- Bezeichnungen für `getraenkekategorie` (Getränk, Speise, Sonstiges) und `entnahmequelle` (App, Theke, Verwaltung), Form wie `Beschriftung` aus Paket 2.

## 10. Golden Files

| Datei | Was sich ändert |
|---|---|
| `eventAbmeldbar, eventAbmeldenKnopf, eventAenderbar, eventAnmeldenKnopf, eventBelegungText, eventLangeZeit, eventMonatsGruppen, eventNurWarteliste, eventPersonenText, eventStatusMarke, eventZeitText` | nur Schlüssel und Enum-Werte in `input` |
| `eventGebuehrHinweis`, `eventWartelisteText` | auch `output` (7.3) |
| `basketSummary` | Schlüssel in `input` |
| `canVoidSelf` | neue Eingabe, neue Fälle |
| `merkmalBeschreibung` | Fälle zu den entfallenen Merkmalen raus |
| neu `onboardingSchritte`, `arbeitsdienstText` | je ein Fall pro Zweig |

Wie in Paket 1 prüft die Sitzung per Skript, dass sich bei den Dateien der ersten Zeile außer umbenannten Schlüsseln und Enum-Werten nichts ändert, und nennt Abweichungen im PR.

## 11. Tests

1. Jeder Leser gegen sein Beispiel, gegen `null`, `{}` und falsche Typen.
2. Schema: jedes Feld an seiner Grenze, Notfallkontakt in allen vier Fällen, `profilAenderung` (nur Geändertes, beide Notfallfelder zusammen).
3. Onboarding: Schritte aus dem Beispiel, unbekannter Schlüssel, nächster Pflichtschritt, Schlüssel gegen die Migrationen.
4. Kündigung und Löschen: Vorprüfungen, alle vier Stände der Kündigung (auch ohne das Feld `kuendigung_bestaetigt_am`).
5. Veranstaltungen: die bestehenden Tests mit neuen Namen; neu die Gebühr nach dem Schluss und `eventMeineGebuehrText`.
6. Arbeitsdienst: jeder Zweig von `arbeitsdienstText`.
7. Getränke: `canVoidSelf` vor, auf und nach der Grenze, storniert, ohne Grenze.
8. Golden-Test grün; `typecheck`, `test`, ESLint über `packages`.

## 12. Was der PR nennt

- geänderte, neue und entfallene Golden Files (Regel 7)
- die Texte als Tabellen: Onboarding (Titel, Stammdaten), Kündigung und Konto löschen, Veranstaltungen (Schritte, Aufgaben, Gebühr), Arbeitsdienst, Bezeichnungen der Getränke
- Fundstellen in `apps/web`, die brechen, nach Modul (für Phase 3)
- Sätze, die Kern und Datenbank verschieden sagen
- was an der Datenbank aufgefallen ist, nicht behoben
- Fragen an Lucas

## 13. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Der Kern legte fest, welche Schritte des Onboardings Pflicht sind | die Datenbank liefert Schritte, Pflicht und Stand |
| Mandatstext wortgleich im Kern | kommt aus `mandat_vorschau()` |
| Ein Antrag „Konto löschen“ als freie Nachricht an den Vorstand | Kündigung: die Person reicht sie ein, der Vorstand bestätigt. Konto löschen: tut die Person selbst |
| Profil mit englischen Feldern, Notfallkontakt über eigene RPC | Felder wie die Datenbank, Notfallkontakt immer als Paar in `person_aendern` |
| „Mit der Anmeldung entsteht die Forderung“ | die Gebühr wird nach dem Anmeldeschluss fällig |
| Arbeitsdienst im Kern gerechnet (`workDuty.ts`, in Paket 0 entfallen) | die Datenbank rechnet, der Kern beschriftet |
| Stornofenster der Getränke in Minuten im Kern | `stornierbar_bis` je Entnahme |
| Monatssummen der Getränke im Kern | `meine_getraenke_summe` |
