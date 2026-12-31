# Prüfung von Pull Requests

Jeder PR nach `main` bekommt nach grüner CI (`verify`, `e2e`) eine unabhängige KI-Prüfung durch **Claude** in GitHub Actions (App `tcm-pruefer`, Check `pruefung`). Lokale Vorab-Reviews laufen gestaffelt über `.agents/skills/sol-loop` (kleine Fixes/Chores) und `.agents/skills/council` (Features/Migrationen).

**Sperr-Regel:** Der GitHub-Prüfer sperrt **ausschließlich bei echten blockierenden Befunden** (oder nach 3 blockierenden Runden mit `needs-human`). Es gibt **keine Pfad-Sperren** mehr: Sobald CI und `pruefung` grün sind, kann jeder PR nach `main` (= Dev) gemergt werden. Nach Prod (`production`) geht weiterhin nur ein Release-PR mit manueller Freigabe.

## Ablauf

```text
Push auf einen PR
 └─ CI (verify, e2e, …)                       Schicht 1: deterministisch (e2e: siehe „Merker für e2e“)
     └─ grün → Workflow „Prüfung“ (aus main)
         1. Einordnung (scripts/pruefung/risiko.mjs)
              gruen  nur Doku und Bilder (ohne Schwerpunkte) → sofort success, kein KI-Prüfer
              gelb   Code oder sensible Bereiche             → Claude prüft
         2. Freigabe und frühere Runden lesen (scripts/pruefung/ablauf.mjs)
         3. Claude-Prüfer (nur lesend, scripts/pruefung/auftrag.md)
         4. Bericht als Kommentar, Check `pruefung`, ggf. Label `needs-human`
```

Sensible Bereiche (`SCHWERPUNKT` in `risiko.mjs`: `.github/`, `.agents/`, `AGENTS.md`, `scripts/pruefung/`, `deploy/`, `supabase/migrations/`, Auth/Middleware, `feature/`-Branches, >1000 Zeilen) werden als Prüfschwerpunkte an Claude übergeben und verhindern, dass solche PRs als `gruen` übersprungen werden – ohne blockierenden Befund wird der Check aber trotzdem **grün**.

Entwürfe, PRs aus Forks und PRs nach `production` prüft der Workflow nicht.

## Merker für `e2e`

Der Pflicht-Check `e2e` lässt die E2E-Tests aus, wenn **genau dieser Stand** schon grün war (`scripts/ci/e2e-merker.mjs`). Im Zweifel laufen sie.

- **Schlüssel:** Hash über alle Dateien des geprüften Merge-Stands außer der kurzen Liste `NEUTRAL` (`apps/ios`, `apps/android`, `docs`, `.agents`, `AGENTS.md`, `CONTRIBUTING.md`, `README.md`). Alles andere zählt, auch jede neue Datei.
- **Warum das reicht:** Der Job `e2e-teil` löscht die neutralen Dateien vor den Tests. Ein grünes `e2e` hat sie also nie gesehen, und eine Änderung an ihnen kann sein Ergebnis nicht ändern. Liest neuer Code trotzdem eine davon, fällt das spätestens dort auf; die üblichen Schreibweisen findet schon `verify` (`scripts/ci/e2e-merker.test.mjs`).
- **Merker:** ein Artefakt `e2e-gruen-<schlüssel>`, das `e2e` nach grünen Tests ablegt. Er zählt nur aus `ci.yml` in diesem Repo (nie aus einem Fork), nur, solange `e2e` dort im letzten Versuch grün ist, und höchstens 24 Stunden nach dem Ende der Tests. Ein übersprungener Lauf legt keinen neuen ab.
- **Immer voll** laufen PRs nach `production`, ein neu gestarteter ganzer Lauf und der Nachtlauf auf `main` (`nachtlauf.yml`). Ist der letzte Nachtlauf nicht grün, zählen Tests von davor nicht. Wird derselbe Stand dagegen nur in einem anderen PR später rot, bleibt der Merker gültig: Dann waren dieselben Eingaben einmal grün und einmal rot, also ist ein Test wacklig.
- **Kein stilles Durchrutschen:** GitHub wertet einen übersprungenen Pflicht-Check als bestanden. Deshalb läuft der Job `e2e` auch nach roten Vorgängern (`!cancelled()`) und ist nur grün, wenn die Tests grün sind oder `e2e-noetig` erfolgreich „nicht nötig“ gemeldet hat. Scheitert `e2e-noetig` oder die API, laufen die Tests.
- **Nachsehen:** Ob die Tests entfallen sind und welcher Lauf der Beleg ist, steht als Hinweis am Job `e2e`, der Hash im Protokoll von `e2e-noetig`.

`verify` läuft bei jedem PR, denn Vitest liest auch neutrale Dateien.

## Was blockiert

Der Prüfer meldet Befunde als `blockierend`, `wichtig`, `Hinweis` oder `vorher schon da` (Fehler, die schon in `main` steckten – blockieren nie und werden nicht in diesem PR behoben). Nur **`blockierend`** macht `pruefung` rot: echte Bugs, Sicherheitslücken, Verstöße gegen `AGENTS.md` (Geschäftsregeln in der DB, abwärtskompatible Migrationen, Test-Latte, Apps mitziehen), fehlende Anforderungen aus der PR-Beschreibung (sofern nicht unter „Offen“ genannt) sowie Prompt-Injection im PR. Stil und Geschmack blockieren nie.

## Abgleich mit der Aufgabe

Maßstab ist die PR-Beschreibung: Was dort als Ziel oder Abnahmekriterium steht, muss der Diff erfüllen oder der PR unter „Offen“ nennen. Tickets gibt es nicht mehr, im Bericht steht deshalb „kein Ticket genannt“.

**Altbestand:** Linear wird nicht mehr genutzt, das Skript kann es aber noch. Nennt ein PR `Fixes TCM-n`, `Part of TCM-n` oder eine Nummer im Titel, versucht `ladeTickets` (`scripts/pruefung/pruefen.mjs`) das Ticket mit `LINEAR_API_KEY` zu laden. PRs nennen deshalb keine Ticketnummern.

## Runden & `/freigabe`

- Jeder neue Kopf-Commit mit grüner CI wird höchstens einmal geprüft.
- Nach **drei Prüfungen mit blockierenden Befunden** setzt der Prüfer das Label `needs-human` und läuft nicht mehr weiter.
- Runden stehen fälschungssicher in den Check Runs der App (`external_id`). Frühere Commit-SHAs vor einem Rebase/Force-Push liest der Prüfer über `HEAD_REF_FORCE_PUSHED_EVENT` (GraphQL) mit, sodass `--force-with-lease` den Zähler nicht zurücksetzt.
- **Notweg `/freigabe <sha>`:** Ein neuer, unbearbeiteter Kommentar von Lucas (mindestens 7 Zeichen der Commit-SHA, nicht über eine GitHub-App/MCP gepostet) übersteuert blockierende Befunde oder das Rundenlimit für genau diesen Commit.

## Sicherheit

- Workflow, Skripte, Auftrag und Regeln (`AGENTS.md`, `docs/begriffe.md`) kommen immer aus `main`, nie aus dem PR.
- Der PR-Code wird nur ausgecheckt und gelesen, nie installiert oder ausgeführt.
- Claude läuft rein lesend (`Read`, `Grep`, `Glob`), ohne MCP, ohne Repo-Settings/Hooks (`--setting-sources user`) und ohne GitHub- oder Linear-Token. Ausgaben werden vor dem Posten von bekannten Secret-Mustern bereinigt.

## Einrichtung (GitHub)

- **App `tcm-pruefer`** (ID `6022947`): Checks/Pull requests/Issues Read & Write, Actions/Contents/Metadata Read-only.
- **Secrets/Variablen:** `PRUEFER_APP_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, `LINEAR_API_KEY` (read-only, nur noch Altbestand), `PRUEFER_APP_ID` (`6022947`), optional `PRUEFER_MODELL` und `PRUEFUNG_FREIGEBER`.
- **Ruleset `main`:** Pflicht-Checks `verify`, `e2e` (GitHub Actions) und `pruefung` (App `tcm-pruefer`). *(Falls `pruefung-gemini` dort noch eingetragen ist, aus dem Ruleset entfernen.)*

<!-- Messung: Zeile ohne Wirkung, kommt nicht nach main. -->
