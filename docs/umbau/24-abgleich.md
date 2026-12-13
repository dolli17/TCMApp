# Umbau, Teil 24: Abgleich nach dem Schlusspaket

Ein Paket, eine Sitzung, ein PR nach `umbau`: Kern, Golden Files, Web, iOS und Android zusammen, damit alle drei Clients im selben PR gleichziehen. Grundlage: die Antworten von Lucas vom 11.12.2026 auf die sechs Fragen aus den PRs #262, #263 und #264 und der Abschnitt „Offen“ in #264. Es gelten `23-schluss.md` (auch der Abschnitt mit den Entscheidungen, die nichts ändern), `docs/native/app-api.md` und die `CLAUDE.md` der Bereiche.

Die lokale Supabase gehört dieser Sitzung. Keine Migration. Mit `origin/umbau` wird gemergt, nie rebased.

## Was Lucas entschieden hat und nichts ändert

- Steht auf der großen Karte der Startseite ein Termin von Kai, darf darunter noch eine Zeile mit Kais nächstem Termin stehen.
- Die Marke des Mandats ist grau bei gesperrt, widerrufen und erloschen, grün (Web: blau) nur bei aktiv.
- iOS schreibt „Für“ vor die Namen, Android nicht.
- Die Marke bei Veranstaltungen der Vertretenen ist grün, sobald eine Person angemeldet ist, gelb nur, wenn alle warten.

## Punkte

| Nr. | Was |
|---|---|
| Y-a | **Getränke bei einer Frist von 0 Minuten:** Liefert `getraenkekarte.storno_minuten` 0, lässt sich nichts selbst zurücknehmen. Dann lautet der Hinweis im Ganzen „Eine Entnahme nimmt der Vorstand zurück.“ Fehlt der Wert (null, leere Karte, unlesbar), bleibt „kurz nach dem Eintragen“; ab 1 die Zahl („1 Minute lang“, „15 Minuten lang“). Umsetzen in `entnahmeStornoHinweis` (`packages/core/src/drinks.ts`), Golden File um die Fälle 0, 1 und null ergänzen, dann iOS (`VereinLogik.stornoHinweis`) und Android (`VereinLogik.stornoHinweis`). iOS schreibt heute „1 Minuten lang“: zuerst der Test, der das zeigt. |
| Y-b | **Abrechnung im Web bei nicht aktivem Mandat:** `apps/web/src/app/konto/abrechnung/page.tsx` zeigt für die eigene Person ohne aktives Mandat „Noch kein Mandat – der Vorstand meldet sich.“ Künftig wie in den Apps und auf `/konto/bank`: das letzte Mandat mit seiner Marke („Mandat widerrufen · IBAN •••• 4321“); „Noch kein Mandat …“ nur, wenn es nie eines gab. Der Text der Zeile kommt aus einer Funktion in `packages/core` mit Golden File (aktiv, widerrufen, erloschen, gesperrt, ohne IBAN-Ende, kein Mandat), die Apps prüfen ihre Fassung dagegen (`KontoLogik.abrechnungSepa` in iOS, `KontoLogik.sepaText` in Android). Die Tabelle der Mandatsstände in den Apps ist heute von Hand gespiegelt; der Golden-Test hält sie fest. E2E für das Web. |
| Y-c | **Golden-Tests in den Apps:** `eventFuerText.json` gegen `Startseite.eventNamen` (iOS) und `HomeLogik.eventFuerText` (Android); `entnahmeStornoHinweis.json` gegen beide `stornoHinweis`. Liegt eine Funktion in Android im Modul `app`, das die Golden Files nicht einbindet: nach `kern` verschieben oder die Golden Files dort einbinden, je nachdem, was das Modul schon vorsieht. |
| Y-d | **Leser in den Apps:** `LeserTests.swift` und `LeserTest.kt` lesen auch das Beispiel `mein_onboarding-kind`. |
| Y-e | **Veraltete Kommentare:** `apps/ios/TCMuckensturm/Daten/Kontodaten.swift` (um Zeile 193), `apps/android/.../daten/Kontodaten.kt` (um Zeile 165) und `apps/ios/README.md` (um Zeile 614) sprechen bei `kinderzugang_pausieren` noch von „nicht im Vertrag“; der Kommentar an `HomeLogik.eventFuerText` (Android) nennt „Kai, Lina (Warteliste)“ statt „Kai (Warteliste), Lina“. Richtigstellen. |

## Tests und Abgabe

- Je Punkt ein Test; bei einem Fehler zuerst der Test, der ihn zeigt. Lucas ist das Testen sehr wichtig: kein Punkt ohne Test, kein still übersprungener Test.
- Nach der Änderung im Kern `pnpm --filter @tcm/core build:golden`. `pnpm verify:ci` und `pnpm e2e` auf frischer Datenbank, vollständig grün. iOS- und Android-Tests lokal, nacheinander (der Rechner hat 16 GB). Fotos (hell und dunkel) für die Abrechnung im Web mit widerrufenem Mandat und den Getränke-Hinweis bei 0 Minuten.
- Der lokale Stack lieferte zuletzt die eigenen Mail-Vorlagen nicht aus (drei rote Mail-Tests in `mitglieder.spec.ts`). Deshalb zuerst den Stack stoppen und aus dem eigenen Worktree neu starten (`pnpm db:stop`, `pnpm db:start`, `pnpm db:reset`); keine andere Sitzung nutzt ihn. Sind die drei Tests trotzdem rot, im PR berichten und nicht umgehen.
- Agenten `gleichstand` und `pruefer`. PR nach `umbau` als Entwurf nach Vorlage, mit Tabelle je Punkt, Fragen an Lucas mit Vorschlag, was nicht lief. CI abwarten (`verify`, `e2e`, `ios`, `android`), dann auf bereit setzen. Kein `gh run rerun`, keine schreibenden `gh api`-Aufrufe: die CI stößt ein leerer Commit neu an, die Beschreibung setzt `gh pr edit --body-file`.
- Fragen entscheidet Lucas, nicht die Sitzung.
