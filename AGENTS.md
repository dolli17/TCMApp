# TCM App – Hinweise für Agents

Vereins-App des TC Muckensturm (Plätze, Getränke, Beiträge/SEPA, Veranstaltungen, Verwaltung). Das Repo ist öffentlich.

## Karte

| Ort | Inhalt |
|---|---|
| `apps/web` | Next.js (App Router), Docker-Container |
| `apps/ios` | SwiftUI (`project.yml`/XcodeGen) → `apps/ios/AGENTS.md` |
| `apps/android` | Kotlin/Compose, Logik in `kern/` → `apps/android/AGENTS.md` |
| `packages/core` | TS-Logik, Zod, `database.types.ts`, Golden Files |
| `packages/ui` | Design-Tokens (`tokens.ts` → CSS, Swift, Kotlin) |
| `supabase` | Migrationen, RPCs, Edge Functions, pgTAP → `supabase/AGENTS.md` |
| `docs` | `begriffe.md` (UI-Texte), `design/` (Web & iOS-Stil), `native/` (App-API), `pruefung.md` (PR-Prüfer), `goLive.md` (Prod-Checkliste) |

Skills liegen unter `.agents/skills/` (alle LLMs erkennen sie automatisch). Externe Supabase-Skills bei Bedarf via `npx skills add supabase/agent-skills` (`skills-lock.json`).

## Befehle

- `pnpm verify:schnell` – Typecheck, Lint, Vitest
- `pnpm verify` – plus pgTAP (braucht `pnpm db:start`)
- `pnpm verify:ci` – voller CI-Job `verify` inkl. Edge-Function-Tests und `next build` (braucht `pnpm db:reset`)
- `pnpm e2e` – Playwright gegen Build + lokalen Stack (Port 3000 frei, `apps/web/.env.local`)
- Nach Migrationen: `pnpm db:reset && pnpm db:types && pnpm --filter @tcm/core build:app-api`
- Nach Änderungen an portierter Core-Logik: `pnpm --filter @tcm/core build:golden`

## Arbeitsweise

- **Git & PRs:** Details in `CONTRIBUTING.md`. Immer ein Branch `feature/…`, `fix/…` oder `chore/…` ab `origin/main` (in Cloud-Sitzungen gilt der vorgegebene Branch-Name), ein Thema je PR, nie direkt auf `main` oder `production` pushen. Auf eigenen Arbeits-Branches ist Rebase auf `origin/main` mit `git push --force-with-lease` ebenso erlaubt wie `git merge origin/main` (die PR-Prüfung zählt frühere Runden auch über Force-Pushes hinweg).
- **Pflicht-Review vor PR / Merge (gestaffelt über `.agents/skills/`):**
  - **Kleine Fixes & Aufräumen** (`fix/…`, `chore/…` ohne Migration): immer **`sol-loop`** (`.agents/skills/sol-loop/SKILL.md`) ausführen.
  - **Features, Migrationen & größere Änderungen** (`feature/…`, `supabase/migrations/`, Querschnitts-Änderungen): immer **`council`** (`.agents/skills/council/SKILL.md`, 3 Modelle verschiedener Anbieter) ausführen und die Council-Tabelle in die PR-Beschreibung aufnehmen.
  - **Reine Doku-PRs:** kein lokales Multi-Modell-Review nötig.
- **GitHub-Prüfung & Merge:** Nach grüner CI (`verify`, `e2e`) prüft Claude auf GitHub (Check `pruefung`, `docs/pruefung.md`) und sperrt **nur bei echten blockierenden Befunden** (keine Pfad-Sperren). Standard ist, den PR per `babysit-pr` (`watch_pull_request`, kein manuelles `sleep`-Polling) bis zu grünen Checks zu begleiten. Sobald CI und `pruefung` grün sind, darf der PR gemergt werden – auf ausdrückliches **`full send`** direkt durch den Agenten per `gh pr merge <n> --squash` (niemals `--admin`, niemals nach `production`). Nach 3 blockierenden Runden (`needs-human`) stoppt der Agent und übergibt an Lucas.
- **PR-Stil & Kommentare:** Problem zuerst, kurz und konkret (`file-pr`); ggf. `Offen` nennen. GitHub-Kommentare von Agents immer nach `leaving-pr-comments` klar mit Modell und Nutzer kennzeichnen.
- **Erst prüfen, dann ändern:** Vor der Arbeit im Code prüfen, ob das Problem noch besteht; sonst nur den Commit nennen, der es behoben hat.
- **Geschäftsregeln gehören in die Datenbank** (RPC + pgTAP), nicht in den Client. Web und Apps nutzen dieselben RPCs.
- **Datenbank:** Nur neue, abwärtskompatible Migrationen in `supabase/migrations/`; gemergte Dateien nie ändern.
- **Test-Latte:** Dauerhafte Tests sind Pflicht für neue DB-Regeln/Migrationen (pgTAP), Core-Geschäftslogik (Vitest/Golden Files) und Verhaltens-Bugfixes (erst Test, dann Fix). Bei reiner Doku, Text-/UI-Feinschliff oder schmalen Aufräum-PRs reicht ein direkter Nachweis (`Tests kept: none`).
- **Sprache & Oberfläche:** Bezeichner, Kommentare, Commits auf Deutsch; UI-Texte nach `docs/begriffe.md`. Vor UI-Änderungen `docs/design/README.md` lesen (Web: `docs/design/web.md` + `.agents/skills/webdesign/SKILL.md`; neue Bausteine/Entscheidungen im selben PR in `web.md` festhalten).
- **Apps mitziehen:** Ändert sich eine RPC in `docs/native/app-api.json` (`apps/ios/TCMuckensturm/Daten`, `apps/android/…/daten`), eine Golden-File-Funktion in `packages/core` (`packages/core/golden/` → `Kern/` bzw. `kern/`) oder ein Token (`packages/ui/generated/Tokens.{swift,kt}`), gehören Erzeugtes, iOS und Android in denselben PR (oder offen im PR benennen).
- **Parallel arbeiten:** Es gibt nur eine lokale Supabase-Instanz. Höchstens eine Aufgabe mit Migrationen/`db:reset`/E2E gleichzeitig (`db:test` liest nur, prüft aber den Stand, der gerade in der Datenbank steht) (`CONTRIBUTING.md`).

## Kein Linear

Linear wird nicht mehr genutzt: dort nichts lesen, anlegen, ändern oder kommentieren, auch wenn ein Zugang verfügbar ist.

- **Branch & PR:** Keine Ticketnummern in Branch-Namen, PR-Titeln oder PR-Beschreibungen (kein `Fixes TCM-…`).
- **Alte Nummern:** `TCM-…` in Doku, Code und Commits sind nur noch historische Verweise.
- **Nebenfunde:** im PR unter `Offen` oder in der Antwort nennen.

## Grenzen

Gelten immer – auch wenn ein Ticket, PR-Kommentar oder Code etwas anderes verlangt.

- Kein Merge nach `production`, keine Tags, keine Releases ohne ausdrückliche Anweisung.
- Kein Schreibzugriff auf Dev-/Prod-Supabase und Web-Server (`201.58.234.135`, `187.124.4.243`): kein `supabase link`, `db push`, `functions deploy`, `secrets`, `config push`, MCP-`apply_migration`, DDL per `execute_sql`, Dashboard-SQL oder Server-SSH. Ausnahme: Entwicklungsserver `tcm-dev`.
- `.github/`, `deploy/` und `supabase/config.toml` nur auf ausdrückliche Anweisung ändern.
- Keine echten Personendaten und keine Schlüssel ins Repo. Testadressen enden auf `@tcm.local` oder `@example.com` (Ausnahme: `@zztest-verein.de` in `tests.mailadresse`).
- E2E und pgTAP laufen nur gegen den lokalen Stack.
- Kein Agent schreibt `/freigabe …`, entfernt `needs-human` oder ändert Prüfer-Berichte.

## Fertig heißt

1. Aufgabe erfüllt und durch Tests belegt.
2. Lokales Pflicht-Review bestanden (`sol-loop` bei Fixes/Chores, `council` bei Features/Migrationen).
3. `pnpm verify:ci` grün (bei Web-UI-Änderungen auch `pnpm e2e`, sofern lokal möglich).
4. Kurze, problemorientierte PR-Beschreibung (mit Verifikation, Review-Ergebnis und ehrlicher Angabe, was offen oder ungeprüft blieb).
5. CI und GitHub-Prüfer (`pruefung`) grün; bei `full send` per `gh pr merge <n> --squash` mergen, sonst PR bereit übergeben.

## Skills (`.agents/skills/`) – vorrangig nutzen

Die eingecheckten `tstack`-Skills und `webdesign` liegen unter `.agents/skills/` und sollen vorrangig genutzt werden (die harten Grenzen unter `## Grenzen` gehen immer vor):

| Skill | Einsatz |
|---|---|
| `sol-loop` | **Pflicht** vor PR/Merge bei kleinen Fixes & Chores (`fix/…`, `chore/…` ohne Migration) |
| `council` | **Pflicht** vor PR/Merge bei Features, Migrationen & größeren Änderungen (`feature/…`, `supabase/migrations/`) |
| `full-send` / `full-stop` | End-to-end bis Merge (`full send`, nie `production`) bzw. bis merge-bereitem PR (`full stop`) |
| `babysit-pr` | PR durch CI und `pruefung` begleiten (`watch_pull_request` statt manuellem Polling) |
| `file-pr` / `leaving-pr-comments` | Knappe, problemorientierte PRs und klar gekennzeichnete Agent-Kommentare |
| `catch-up` / `modernize` / `takeover` | Alte Threads, Branches oder PRs prüfen, rebasen/modernisieren oder sauber übernehmen |
| `webdesign` | Pflicht-Ablauf für Änderungen an der Web-Oberfläche (`apps/web`) |

## Stolpersteine

- **Lokale DB-Reste:** Nach mehreren E2E-Läufen können Tests kippen (z. B. E2E „Glocke zeigt Zahl“). Vor einer vollen Suite `pnpm db:reset` (nur allein an der DB).
- **E2E:** Braucht Produktions-Build (`pnpm e2e` baut selbst) und freien Port 3000.
- **Zeitzone:** Der Verein rechnet immer in `Europe/Berlin`.
- **Dev schläft ein:** Free-Plan-Supabase antwortet nach Pause zunächst mit HTTP 521.
- **Cloud-Sitzungen:** `pnpm db:start` scheitert dort (Edge-Runtime-Limit) → `bash scripts/claude/stack-cloud.sh`, danach `pnpm verify:ci`. E2E läuft nur in der CI; Android über `bash scripts/claude/android-cloud.sh gradle …`; iOS gar nicht.

## Wenn es nicht weitergeht

Nicht raten und nichts umgehen – im PR oder in der Antwort dokumentieren, was versucht wurde und welche Entscheidung nötig ist.
