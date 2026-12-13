# Umbau, Teil 23: Schlusspaket vor der Gesamtprüfung

Drei Pakete, je eine Sitzung, je ein PR nach `umbau`: **Z1 Datenbank, Kern und Web**, **Z2 iOS** (`apps/ios`), **Z3 Android** (`apps/android`). Grundlage sind die Antworten von Lucas vom 11.12.2026 auf die 27 offenen Fragen aus den Teilen 20 bis 22. Es gelten `20-apps.md`, `21-sammel-2.md`, `22-apps-nachzug.md`, `docs/native/app-api.md` und die `CLAUDE.md` des jeweiligen Bereichs.

Die lokale Supabase gehört allein Z1: nur Z1 führt `db:reset`, `db:test` und E2E aus. Z2 und Z3 ändern nur ihre App. Mit `origin/umbau` wird gemergt, nie rebased.

## Was Lucas entschieden hat und nichts ändert

Diese Punkte bleiben, wie sie sind. Niemand baut sie um:

- Startseite der Apps: je Kind die nächste Platzbuchung und bis zu drei Veranstaltungen; ein Kind, das nicht mehr vertreten wird, verschwindet ohne Meldung; scheitert das Laden der eigenen Termine, stehen Fehlerzeile und Termine der Kinder; ein Tipp auf einen gemeinsamen Termin wechselt auf das erste Kind.
- Abrechnung: SEPA-Karte auch für die eigene Person; das Bank-Blatt zeigt bei gewähltem Kind nur den Zahler; Name des Zahlers und Stand seines Mandats sind sichtbar, keine Bankdaten; die Kontozeile sagt kurz „kein Mandat“.
- „Antrag zurückziehen“ steht auf `/antrag`. „Zugang pausieren“ erscheint nur bei `hat_zugang`. Der Vermerk „Versand gescheitert“ bleibt. „Kein Zugang mehr“ bei unlesbarer Antwort bleibt.
- Der Satz „Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.“ gilt in allen Fällen (auch `moeglich = false`), wie in Teil 22 umgesetzt.
- Arbeitsstunden mit Bruchteil zeigen die Apps weiter mit Komma. Platzbuchungen haben keine Storno-Frist. Im Tagesplan steht der Bucher in einem eigenen Feld.
- **`mitgliedschaft_anlegen` bleibt unverändert:** Sie nimmt auch Personen ohne frühere Mitgliedschaft auf, und das Eintrittsdatum darf beliebig weit in der Vergangenheit liegen. Keine Grenze einbauen.

## Z1: Datenbank, Kern und Web

Eine neue Migration (`supabase/migrations/20270101003100_schluss.sql`), pgTAP in einer neuen Datei.

| Nr. | Was |
|---|---|
| Z-a | **Zustimmungen nur für Mitgliedertexte erneuern:** `rechtstexte_zustimmen` überschreibt heute jede Zustimmung, deren Zeitpunkt nicht nach `private.zustimmung_gilt_ab` liegt, auch bei Texten mit `gilt_fuer = 'alle'`. Künftig erneuert der Zweig nur Texte mit `gilt_fuer = 'mitglieder'`; `private.offene_rechtstexte` unterscheidet schon so. Zuerst ein pgTAP-Test, der den Fehler zeigt (Zeitpunkt einer Zustimmung zu einem Text für alle bleibt nach Wiederaufnahme und erneutem Zustimmen stehen), dann die Korrektur. Der Zweig `erteilt_von is distinct from` bleibt für alle Texte. |
| Z-b | **Kachel „Ohne Mandat“ auf `/admin`:** Sie zählt heute über `ohne_mandat()` Zahler offener Forderungen ohne Mandat, die Mitgliederliste über `personen_uebersicht(p_filter => 'ohne_mandat')` alle Zahler laufender Mitgliedschaften ohne Mandat. Die Kachel zeigt künftig die Zahl der Liste und führt auf die Liste mit diesem Filter. Wird `ohne_mandat()` auf der Seite noch anderswo gebraucht (Aufgabenliste), bleibt es dort. Für die Zahl eine zählende Abfrage ohne die Grenze von 1000 Zeilen, wenn die Liste sie hätte. E2E: Kachel und Liste zeigen dieselbe Zahl. |
| Z-c | **Getränke-Hinweis ohne Minuten:** `apps/web/src/app/verein/getraenke/page.tsx` nimmt bei fehlendem `storno_minuten` 15 an. Künftig steht dann wie in den Apps „Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen.“, ohne Zahl. Der Satz kommt aus einer Funktion in `packages/core` mit Golden File (mit und ohne Minuten); Test. |
| Z-d | **Marke bei Veranstaltungen der Vertretenen:** Auf der Startseite des Webs steht heute „Kai, Lina: Angemeldet“. Künftig je Person der Name, bei Warteliste mit Zusatz: „Kai (Warteliste), Lina“. Die Funktion dafür kommt nach `packages/core` (neben `terminNamen`) mit Golden File: ein Name, zwei Namen, einer wartend, beide wartend; Reihenfolge wie die Liste der Personen. Android hat die Regel schon (`HomeLogik.eventFuerText`); der Wortlaut dort ist die Vorlage. |
| Z-e | **`kinderzugang_pausieren` in den Vertrag der Apps:** in `packages/core/scripts/app-api.ts` eintragen (ohne Kopf, Parameter `p_person_id`, `p_pausiert`), `docs/native/app-api.json` und `.md` neu erzeugen. Dadurch werden die Ausnahmelisten der Apps falsch: `Handeln.nichtImVertrag` (iOS, `Daten/Handeln.swift`) und `Handeln.OHNE_KOPF_NICHT_IM_VERTRAG` (Android, `daten/Handeln.kt`) leeren und die zugehörigen Zeilen in `KopfTests.swift` und `KopfTest.kt` anpassen. Das ist die einzige Änderung von Z1 in den Apps. |
| Z-f | **Web schickt beim Pausieren keinen Kopf:** `zugangPausieren` in `apps/web/src/app/konto/aktionen.ts` ruft `kinderzugang_pausieren` ohne `x-tcm-person`; die Person steht im Parameter. Test. |
| Z-g | **Beispiel `mein_onboarding` für ein Kind** in `packages/core/src/beispiele` (ohne Schritt `mandat`), mit Leser-Test. |
| Z-h | Im Web nachsehen, ob Mitglieder noch den alten Satz zu den Gläubigerdaten sehen (Onboarding, Konto); wenn ja, durch den neuen ersetzen. Die Verwaltung (`/admin/finanzen`) behält ihren genauen Satz. |

Nach der Migration: `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api`, danach `build:golden`. Agenten `migrations-pruefer`, `gleichstand`, `pruefer`. `pnpm verify:ci` und `pnpm e2e` auf frischer Datenbank, beide vollständig grün, kein übersprungener Test.

## Z2 und Z3: beide Apps

| Nr. | Was |
|---|---|
| Z-i | **„Als Nächstes“ auf der Startseite:** In den Zeilen mit Namen unter der großen Karte steht je Person höchstens ein Termin, ihr nächster; weiter höchstens drei Zeilen. Maßgeblich ist die erste Person des Termins (`person`, nicht `auch`). Was nicht in den Zeilen steht, zählt wie bisher in „und N weitere Termine“. Stellen: `HomeLogik.kreisAnzeige` (iOS), `HomeLogik.aufteilen` (Android). Test: Ein Kind mit drei Terminen verdrängt den Termin des Geschwisterkinds nicht. |
| Z-j | **Kinder ohne Mitgliedschaft:** Für eine vertretene Person ohne laufende Mitgliedschaft fragt die Startseite keine Termine ab (wie das Web, `apps/web/src/app/page.tsx`). Test am Draht: kein Aufruf für diese Person. |
| Z-k | **Gemeinsamer Termin von Geschwistern:** eine Zeile mit beiden Namen („Kai, Lina“) nach `terminNamen`. Android hat es; iOS prüft, ob es seit Teil 22 (N-i) überall so ist, auch bei Veranstaltungen. |
| Z-l | **Marke bei Veranstaltungen der Vertretenen:** „Kai (Warteliste), Lina“, Wortlaut wie Android heute. iOS zieht nach, falls es abweicht. Z1 legt dazu ein Golden File an; liegt es beim Abschluss schon auf `umbau`, kommt ein Golden-Test dazu, sonst steht es im PR unter „offen“. |
| Z-m | **Widerrufenes oder beendetes eigenes Mandat:** Statt „Noch kein Mandat – der Vorstand meldet sich.“ zeigt die App das letzte Mandat mit seiner Marke, wie das Web (`apps/web/src/app/konto/bank/page.tsx` und `konto/abrechnung`). „Noch kein Mandat …“ steht nur, wenn es nie eines gab. Gilt für die eigene Person. |

## Nur Android (Z3)

| Nr. | Was |
|---|---|
| Z-n | **Fußzeile der Abrechnung:** „Der Einzug läuft über dein SEPA-Mandat.“ steht nur, wenn die gezeigte Person selbst zahlt und ein aktives Mandat hat (wie iOS). Zahlt jemand anderes, entfällt der Satz. |

Die Ausnahmelisten in `Handeln` und die Tests dazu fasst nur Z1 an (Z-e).

## Tests und Abgabe

- Je Punkt ein Test; bei einem Fehler zuerst der Test, der ihn zeigt. Lucas ist das Testen sehr wichtig: kein Punkt ohne Test, kein still übersprungener Test, kein wegfallender Test ohne Ersatz.
- Apps: Bildschirmtests und Fotos (hell und dunkel) für alles, was sich sichtbar ändert. Web: Fotos der Kachel und der Startseite mit Kindern.
- PR nach `umbau` als Entwurf nach Vorlage, mit Tabelle je Punkt, Fragen an Lucas mit Vorschlag, was nicht lief. CI abwarten (`verify`, `e2e`, dazu der Job der berührten App), dann auf bereit setzen. Kein `gh run rerun` und keine schreibenden `gh api`-Aufrufe (der Wächter fragt dann nach): die CI stößt ein leerer Commit neu an, die Beschreibung setzt `gh pr edit --body-file`.
- Fragen entscheidet Lucas, nicht die Sitzung: mit Vorschlag in den PR schreiben und mit dem weiterarbeiten, was nicht davon abhängt.

## Für die Gesamtprüfung vorgemerkt

- Vor dem Ausrollen in Dev nachsehen (nur Lucas oder der Deploy), ob es Arbeitsstunden mit Bruchteil gibt. Auf `umbau` heißen die Spalten `arbeitsstunden.stunden` und `veranstaltungen.stunden`: `select count(*) from arbeitsstunden where stunden <> trunc(stunden);` und dasselbe für `veranstaltungen`. Gibt es Treffer, kommt eine Migration, die rundet.
