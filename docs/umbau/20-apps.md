# Umbau, Teil 20: iOS und Android (Phase 3, Pakete A1 und A2)

Die Apps sprechen noch das alte Schema. Zwei Pakete ziehen sie auf die neue Datenbank und den neuen Kern: **A1 iOS** (`apps/ios/**`) und **A2 Android** (`apps/android/**`). Sie teilen sich keine Datei und laufen unabhängig voneinander, jedes in einer eigenen Sitzung und einem eigenen Worktree.

Grundlage, vollständig zu lesen:

- `16-uebergabe-phase-3.md`: Abschnitt 1 (Zuordnung alt → neu für RPCs, Tabellen, Spalten; Spalte „Apps“), Abschnitt 3 (Kopf `x-tcm-person`), Abschnitt 4 (Golden Files, Module, Push, RPCs);
- `docs/native/app-api.md` und `app-api.json`: der Vertrag der Apps, maßgeblich für Namen, Parameter und Rückgaben;
- `packages/core/golden/` und `packages/core/src/beispiele/`: Sollwerte der Logik und je RPC ein Beispiel der Antwort;
- `apps/ios/CLAUDE.md` bzw. `apps/android/CLAUDE.md`, `docs/design/README.md`, `docs/design/ios-stil.md`;
- das Web als Vorbild für Abläufe, die neu sind (Umschalter, Onboarding, Kündigung): `apps/web/src/lib/person.ts`, `components/PersonUmschalter.tsx`, `app/konto/**`, `app/onboarding/**`.

## 1. Regeln für beide Pakete

1. **Nur die eigene App.** Kein Paket ändert `packages/`, `supabase/`, `apps/web` oder die andere App. Fehlt etwas im Kern, in den Golden Files oder in der Datenbank, steht es im PR unter „Fehlt“; es wird nicht umgangen und nicht in der App nachgebaut.
2. **Keine eigene Geschäftslogik.** Regeln kommen aus den RPCs. Was der Kern rechnet, wird nach `Kern/` bzw. `kern/` portiert und gegen das Golden File geprüft. Sätze, die die Datenbank liefert, zeigt die App unverändert.
3. **Felder heißen wie in der Datenbank.** Die Datenmodelle (`Daten/*.swift`, `app/daten/*.kt`) werden nach `app-api.json` und den Beispielen neu geschrieben; Zwischentypen mit alten Namen (`first_name`, `member_id`, `status`) entfallen. Rückgaben aus `jsonb` liest ein Leser, der nie wirft, wie `xLesen` im Kern.
4. **Kein direkter Zugriff auf Tabellen.** Die Apps rufen nur RPCs, die Edge Function `member-login` (`kind_einladen`), Auth und den einen Realtime-Kanal. Braucht eine App eine RPC, die in `app-api.json` fehlt (bekannt: `kuendigung_zuruecknehmen`), ruft sie sie nach `database.types.ts` auf und nennt sie im PR unter „Fehlt“; der Vertrag wird im nächsten Kern-Paket nachgetragen.
5. **Gleichstand:** Beide Apps können nach dem Umbau dasselbe. Was ein Paket bewusst anders löst, steht im PR, damit das andere es übernehmen oder widersprechen kann.
6. **Das Design bleibt.** Kein neuer Stil, keine neuen Bausteine außer dem Umschalter (Abschnitt 3). Bildschirme, deren Inhalt sich ändert, behalten ihren Aufbau.
7. **Keine lokale Datenbank nötig, keine benutzen.** Kein `db:reset`, kein `db:test`, kein E2E; die lokale Supabase gehört in dieser Zeit einer anderen Sitzung. Die Tests der Apps laufen gegen Golden Files, Beispiele und eigene Attrappen. UI-Tests, die einen laufenden Stack brauchen, werden umgezogen, aber nicht ausgeführt; der PR sagt das.
8. **Kein Rebase, kein Force-Push.** `origin/umbau` wird in den Branch gemergt.
9. **Fragen an Lucas** werden nicht selbst entschieden: im PR mit Vorschlag sammeln, mit dem Rest weitermachen.

## 2. Was sich ändert

Die vollständige Liste steht in `16-uebergabe-phase-3.md`, Abschnitt 4. In Kürze:

| Thema | Was zu tun ist |
|---|---|
| Start und Zugang | `ich()` statt der alten Startabfrage: `zugang`, `rollen`, `volle_rechte`, `mitglied`, `theke`, `personen`. `zugangsGrund` mit den neuen Gründen (`keine_person`, `geloescht`, `pausiert`). Wer angemeldet, aber kein Mitglied ist, kommt in die App und sieht in Buchen und Getränke einen Leerzustand mit dem Weg zum Antrag (im Web: „Mitglied werden“); der Antrag selbst öffnet das Web |
| Umschalter | neu, Abschnitt 3 |
| Plätze | `tagesplan`, `buchung_*`, `sperrung_*`, `serie_*`, `belegungsarten_aktiv(p_sorte)`, `offene_spiele`; Feldnamen nach Golden Files; `checkPlayers` mit dem Wortlaut der Datenbank |
| Getränke | `getraenkekarte`, `entnahme_buchen`, `entnahme_stornieren`, `meine_entnahmen`, `meine_getraenke_summe`; `canVoidSelf` mit `stornierbar_bis` vom Server |
| Veranstaltungen, Arbeitsdienst | `veranstaltungen_fuer_mich`, `veranstaltung_anmelden/abmelden`, `anmeldung_aendern`, `mein_arbeitsdienst`, `meine_arbeitsstunden`; `arbeitsdienstText`; Gebühr wird nach dem Anmeldeschluss fällig |
| Konto | `mein_profil`, `person_aendern`, `meine_merkmale`, `merkmal_setzen/entfernen`, `mein_mandat`, `meine_forderungen`, `mein_beitrag`, `meine_lastschriften`; Kündigung als Antrag (`kuendigen`, `kuendigung_zuruecknehmen`, Stand aus `mein_profil`); Konto löschen mit `konto_loeschen_pruefen` und `konto_loeschen` |
| Onboarding | Schritte als Liste aus `mein_onboarding` (`onboardingSchritte`), `onboarding_stammdaten_speichern`, `rechtstexte_zustimmen`, `mandat_erteilen` (ohne Kopf), `onboarding_abschliessen`; der Schritt „Erziehungsberechtigte“ entfällt |
| Nachrichten und Push | `meine_benachrichtigungen`, `benachrichtigungTitel`, `notificationSymbol`, `notificationZiel`, `pushMeldung`; Push-Daten `ziel`, `art`, `gruppe`, `veranstaltung_id`, `belegung_id` statt `kind`, `event_id`; Gerät an- und abmelden wie bisher mit den neuen Namen |
| Verwaltung in der App | was die App heute für Vorstand und Platzwart kann, mit den neuen RPCs; Rechte aus `ich.volle_rechte` und `hatPlatzRechte(rollen)`. Kein neuer Umfang |
| Mannschaft | entfällt ganz: Daten, Logik, Bildschirme, Tests, Fotos |
| Fehler | `translateDbError` nach Golden File; `istHandelnAbgelehnt` setzt den Umschalter zurück |
| Widgets | Datenmodelle und Abfragen der Widgets mitziehen |

## 3. Der Umschalter

Ein Elternteil handelt für sein Kind. Logik und Texte kommen aus `ich.ts` (Golden File `umschalter.json`): `handelbarePersonen`, `gewaehltePerson`, `handelnKopf`, `abrechnungKopf`, `umschalterText`.

- **Ort:** oben im Tab „Konto“, wie im Web am Telefon (`.konto-umschalter`). Sichtbar nur, wenn `ich().personen` mehr als die eigene Person enthält. Antippen öffnet ein Blatt mit den Personen; die Beschriftung kommt aus `umschalterText`.
- **Hinweis:** Solange eine andere Person gewählt ist, zeigen die Bildschirme, die für sie handeln (Plätze, Verein, Konto, Onboarding), eine Zeile „Du handelst für …“ mit „Zurück zu mir“, wie `HandelnHinweis` im Web.
- **Gemerkt** wird die Wahl je Gerät (UserDefaults bzw. DataStore), nicht in der Keychain. Beim Abmelden wird sie gelöscht.
- **Der Client** setzt den Kopf `x-tcm-person` bei genau den RPCs, die `app-api.md` mit „Kopf: ja“ führt; `mein_beitrag` und `meine_forderungen` nehmen `abrechnungKopf`. `ich()`, `mandat_erteilen`, Benachrichtigungen, Push-Gerät und alles der Verwaltung laufen ohne Kopf.
- **Rückfall:** Lehnt die Datenbank den Kopf ab (`istHandelnAbgelehnt`), setzt die App die Wahl auf die eigene Person, lädt `ich()` neu und zeigt den Satz der Datenbank.
- **Widgets** zeigen immer die angemeldete Person, nie die gewählte.

Ob der Umschalter im Tab „Konto“ richtig sitzt, entscheidet Lucas an den Fotos; der PR zeigt ihn deshalb in beiden Zuständen.

## 4. Tests

1. **Golden-Tests:** alle 33 geänderten Dateien nachziehen, die 7 neuen ergänzen (`umschalter`, `onboardingSchritte`, `arbeitsdienstText`, `benachrichtigungTitel`, `notificationSymbol`, `notificationZiel`, `pushMeldung`). iOS prüft zusätzlich `zugangsGrund` und `sichererWeiterPfad` gegen die Golden Files, wie Android.
2. **Leser:** je Datenmodell ein Test, der das Beispiel aus `packages/core/src/beispiele/` liest, und einer mit kaputter Eingabe (wirft nicht).
3. **Kopf:** ein Test je App, der für jede RPC aus `app-api.json` prüft, ob der Kopf gesetzt wird oder nicht, gegen die Angabe dort.
4. **Bildschirmfotos:** Android schreibt die Roborazzi-Fotos neu und checkt sie ein. iOS legt Fotos vom Simulator in den PR (Start, Plätze, Konto mit Umschalter in beiden Zuständen, Onboarding, Nachrichten, Verwaltung).
5. **Ausführen:**
   - iOS: `xcodegen generate`, dann `xcodebuild test` wie in `apps/ios/CLAUDE.md` (Unit-Tests). UI-Tests, die den Stack brauchen, nicht ausführen.
   - Android: `./gradlew test lint :app:lintLokalDebug`.
   Der Rechner hat 16 GB und wenig Platte: vor dem ersten Build `df -h /`, nie zwei Builds gleichzeitig, Simulator und Gradle-Daemon nach dem Lauf beenden.

## 5. CI

Die Jobs `android` und `ios` sind für PRs nach `umbau` ausgesetzt (`github.base_ref != 'umbau'` in `.github/workflows/ci.yml`). Jedes Paket nimmt **seine** Bedingung in seinem PR heraus (für diese eine Zeile und den Kopfkommentar ist `ci.yml` freigegeben, sonst nichts unter `.github/`). Der Job muss im PR grün sein.

## 6. PR

PR nach `umbau`, Titel „Umbau A1: iOS“ bzw. „Umbau A2: Android“. Er nennt:

- je Bereich die RPCs, die die App jetzt ruft, und was entfallen ist;
- „Fehlt“ (Kern, Golden Files, Datenbank, `app-api.json`);
- „Für die andere App“: was bewusst anders gelöst ist oder der anderen auffallen sollte;
- Entscheidungen und Fragen an Lucas mit Vorschlag;
- die Fotos;
- ehrlich, was nicht lief (UI-Tests gegen den Stack, Gerät, Push auf echtem Gerät, TestFlight).

Vor dem PR die Agenten `gleichstand` und `pruefer`.
