# Umbau, Teil 22: Nachzug der Apps nach der zweiten Sammel-Migration

Zwei Pakete, je eine Sitzung, je ein PR nach `umbau`: **N1 iOS** (`apps/ios`) und **N2 Android** (`apps/android`). Jedes ändert nur seine App. Es gelten `20-apps.md`, `docs/native/app-api.md` und die `CLAUDE.md` der App. Grundlage: der Abschnitt „Für die Apps“ in PR #256 und die Entscheidungen von Lucas vom 10.12.2026.

Die lokale Supabase gehört keiner der beiden Sitzungen: kein `db:reset`, kein `db:test`, keine E2E. Mit `origin/umbau` wird gemergt, nie rebased. Die andere App und alles außerhalb der eigenen App bleiben unberührt.

## Punkte für beide Apps

| Nr. | Was |
|---|---|
| N-a | **Kinderzugang pausieren:** Im Konto, bei gewähltem Kind (`art = vertretung`, minderjährig): Schalter „Zugang pausieren“. Stand aus `mein_profil.zugang_pausiert_am`, Schreiben über `kinderzugang_pausieren(p_person_id, p_pausiert)` ohne Kopf. Meldungen wie im Web (`apps/web/src/app/konto/aktionen.ts`, `zugangPausieren`). Nie für die eigene Person. |
| N-b | **Getränke:** Der Hinweis zum Zurücknehmen nennt die Minuten aus `getraenkekarte.storno_minuten` (Wortlaut wie im Web, `apps/web/src/app/verein/getraenke/page.tsx`). Fehlt der Wert, bleibt der Satz ohne Zahl. |
| N-c | **Zahler und Mandat:** `mein_beitrag.zahler` lesen (`person_id`, `vorname`, `nachname`, `selbst`, `hat_mandat`). Bei gewählter anderer Person zeigt das Konto, wer zahlt und ob dieser Zahler ein Mandat hat (wie Web, `konto/abrechnung`). |
| N-d | **Mandatssätze:** Ohne aktives Mandat „Noch kein Mandat – der Vorstand meldet sich.“; fehlt der Mandatstext oder ist `moeglich = false` oder fehlt die Vorschau ganz: „Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.“, Knopf gesperrt. Der alte Satz zu den Gläubigerdaten entfällt in der App. |
| N-e | **Onboarding:** Die Datenbank liefert für vertretene und minderjährige Personen keinen Schritt `mandat` mehr (S8). Den Zweig „Wechsle dafür oben zu dir.“ aufräumen, wenn er dadurch unerreichbar ist; ein Test hält fest, dass die Schrittliste ohne `mandat` sauber läuft. |
| N-f | **Arbeitsstunden:** Die Datenbank nimmt nur noch ganze Stunden an. Anzeige als ganze Zahl; Golden Files entscheiden. |
| N-g | Golden Files und Beispiele aus `packages/core` neu lesen (`termineImKreis`, `terminNamen` und alles, was sich in Teil 21 geändert hat); Leser für neue Felder, mit Test für kaputte Eingaben. |

## Nur Android (N2)

| Nr. | Was |
|---|---|
| N-h | **Startseite mit den Terminen der Vertretenen**, wie iOS (#257): die nächsten Platzbuchungen und Veranstaltungen jeder vertretenen Person (`art = vertretung`) mit Namen am Termin, je Person mit Kopf abgefragt; ein Tipp stellt den Umschalter auf diese Person. Keine Personen mit `art = zahler`. Getränke, Arbeitsstunden, Nachrichten und Widgets bleiben die eigenen. Logik nach den Golden Files `termineImKreis` und `terminNamen`; die Kennung eines Termins besteht aus Person und Termin (Geschwister im selben Termin). |

## Nur iOS (N1)

| Nr. | Was |
|---|---|
| N-i | Die Startseite auf die Golden Files `termineImKreis` und `terminNamen` umstellen, wenn die eigene Logik davon abweicht. |

## Tests und Abgabe

- Je Punkt ein Unit-Test; für jede neue RPC der Aufruf auf dem Draht (Name, Parameter, Kopf ja/nein) und der Abgleich mit `docs/native/app-api.json`.
- Bildschirmtests und Fotos für alles, was sich sichtbar ändert (hell und dunkel).
- Lucas ist das Testen sehr wichtig: kein Punkt ohne Test, kein still übersprungener Test.
- Agenten `gleichstand` und `pruefer`. PR nach `umbau` als Entwurf nach Vorlage, mit Tabelle je Punkt, Fragen an Lucas mit Vorschlag, Fotos, was nicht lief. CI (`verify`, `e2e`, der Job der App) abwarten, dann auf bereit setzen. Kein `gh run rerun` und keine schreibenden `gh api`-Aufrufe (der Wächter fragt dann nach): die CI stößt ein leerer Commit neu an, die Beschreibung setzt `gh pr edit --body-file`.
