# Arbeitsweise: Branches, Releases, Deploy

## Umgebungen

| Branch | Umgebung | Supabase | Web | Deploy |
|---|---|---|---|---|
| — | lokal | `pnpm db:start` | localhost:3000 | — |
| `main` | **Dev** (Abnahme mit den Testern) | Dev-Projekt | Dev-Container | automatisch bei jedem Merge |
| `production` | **Prod** (der Verein) | Prod-Projekt (Pro) | Prod-Container | bei Merge, **nach Freigabe** |

Der Code ist überall derselbe. Unterschiede gibt es nur bei Umgebungsvariablen und Secrets, und jede Umgebung hat ihre eigene Datenbank.

Ein eigenes Staging gibt es bewusst nicht: Dev mit den Testern ist die Abnahme, lokal ist die Werkbank. Wird Staging später doch nötig, kommen ein Branch `staging`, ein Environment `staging` und eine Zeile im Mapping von `deploy.yml` und `server-deploy.sh` dazu.

## Regeln

1. **Kein direkter Push** auf `main` oder `production`, alles läuft über Pull Requests. Die Rulesets setzen das durch.
2. **Arbeits-Branches** zweigen von `main` ab und heißen `feature/…`, `fix/…` oder `chore/…`. Sie gehen per **Squash-Merge** zurück nach `main`, der PR-Titel wird zur Commit-Nachricht.
3. **Release:** PR `main` → `production` mit **Merge-Commit** (kein Squash, kein Rebase), damit die Branches nicht auseinanderlaufen.
4. **Fehler, die auf Dev auffallen,** werden mit einem neuen PR auf `main` behoben, nie direkt auf `production`.
5. **Hotfix:** `hotfix/…` von `production` abzweigen, per PR mit Merge-Commit nach `production`, danach sofort PR `production` → `main` mit Merge-Commit.
6. **Datenbank:** Schemaänderungen gibt es nur als Migration in `supabase/migrations/`. Kein MCP-`apply_migration` und kein Dashboard-SQL gegen Dev oder Prod. Migrationen müssen **abwärtskompatibel** sein (erst erweitern, später aufräumen), denn alte App-Versionen sprechen weiter mit Prod, und das alte Web läuft während des Deploys kurz gegen das neue Schema.
7. **Version:** Sie steht im Feld `version` der Root-`package.json`. Jedes Prod-Release bekommt automatisch den Tag `v<version>`.

## Pull Requests

Die CI (`.github/workflows/ci.yml`) läuft bei jedem PR auf `main` oder `production`:

- **`verify`** führt `scripts/ci-lokal.sh` aus – dasselbe Skript läuft lokal mit `pnpm verify:ci`. Es prüft, ob neue Migrationen jünger sind als die neueste im Ziel-Branch (siehe „Parallel arbeiten“) und ob `packages/core/src/database.types.ts` zu den Migrationen passt (sonst lokal `pnpm db:reset && pnpm db:types`), dazu alles aus `pnpm verify` (Typecheck, Lint, Vitest, pgTAP), `pnpm test:functions` (Deno-Tests der Edge Functions), die Tests zu `scripts/` und den Web-Build (`next build`). Alles läuft gleichzeitig, am Ende stehen alle roten Prüfungen. In der CI läuft, was keine Datenbank braucht, schon während sie startet; von Supabase startet dort nur die Datenbank. Neue Prüfungen gehören in die Listen im Skript, nicht in die Workflow-Datei, und dürfen keine Datei schreiben, die eine andere liest.
- **`e2e`** lässt Playwright (Chromium) gegen einen eigenen lokalen Stack im Runner laufen, mit Edge Runtime und Mailpit. Der Ablauf ist `scripts/e2e.sh` wie lokal (`pnpm e2e`). In der CI verteilen sich die Dateien auf acht Rechner (`e2e-teil`), jeder mit eigenem Stack; `scripts/e2e-teile.mjs` teilt sie nach gemessener Dauer auf (`scripts/e2e-dauern.json`). Build und Browser laufen dort neben dem Start des Stacks (`scripts/e2e.sh bauen`, danach `testen`), und der Build lässt Typen, Lint und `standalone` weg (`TCM_BAU=e2e`), denn die prüft `verify`. Der Pflicht-Check `e2e` sammelt die Ergebnisse und ist nur grün, wenn alle Teile grün sind und jeder Test genau einmal lief. Ein Test darf sich deshalb nie darauf verlassen, was eine andere Datei vorher angelegt hat. War genau dieser Stand schon grün, entfallen die Tests (siehe „Merker für e2e“).
- **`android`** (`./gradlew test`) und **`ios`** (`xcodebuild`, erst Bau, dann Unit-Tests im Simulator, macOS-Runner) laufen nur, wenn der PR `apps/android` bzw. `apps/ios` ändert oder etwas, das die App von außerhalb einbindet: die Golden Files (`packages/core/golden`), die Beispiel-Antworten (`packages/core/src/beispiele`), die erzeugten Tokens (`packages/ui/generated`), die Panoramen (`packages/ui/assets/panoramen`), bei Android auch `docs/native/app-api.json` und die beiden Skripte in `scripts/ci`, mit denen der Job lädt, oder `ci.yml` selbst. Ob die Liste vollständig ist, prüft `scripts/ci/native-pfade.test.mjs`. Die UI-Tests der iOS-App brauchen den lokalen Stack und laufen weiter nur lokal.
- **`release-check`** läuft nur bei PRs nach `production`. Er prüft zwei Dinge: Die Quelle ist `main` oder `hotfix/*`, und den Tag `v<version>` gibt es noch nicht.

Jede Nacht lässt `.github/workflows/nachtlauf.yml` `verify` und `e2e` voll auf `main` laufen, ohne Merker. So fallen wacklige Tests und Änderungen von außen auf. Ist er rot, zählen ältere grüne Läufe nicht mehr, und die CI von PRs nach `main` zeigt eine Warnung mit dem Link.

Lokal gibt es die Prüfungen in drei Stufen:

| Befehl | Prüft | Braucht |
|---|---|---|
| `pnpm verify:schnell` | Typecheck, Lint, Vitest | nichts |
| `pnpm verify` | zusätzlich pgTAP | lokalen Stack (`pnpm db:start`) |
| `pnpm verify:ci` | alles, was der CI-Job `verify` prüft | lokalen Stack mit frischem Stand (`pnpm db:reset`) |

In `verify:schnell` laufen Typecheck, Lint und Tests gleichzeitig (`scripts/straenge.mjs`). Jede Ausgabe erscheint am Stück, am Ende stehen alle roten Stränge. `tsc` und ESLint prüfen beim nächsten Mal nur, was sich geändert hat (`*.tsbuildinfo`, `.eslintcache`, beide gitignored); die CI fängt immer ohne diese Dateien an.

`pnpm e2e` ruft `scripts/e2e.sh` auf, Argumente gehen an Playwright weiter (`pnpm e2e --project=chromium`). Das Skript beendet nur den Server, den es in diesem Worktree selbst gestartet hat. Ist Port 3000 anders belegt, bricht es ab; `E2E_PORT_FREIMACHEN=1` beendet den fremden Prozess ausdrücklich. Logs liegen unter `tmp/e2e/`.

Eine neue Spec-Datei braucht keinen Eintrag, sie landet von selbst auf einem der Rechner. Meldet `e2e` „Die Teile sind ungleich lang“, die Dauern aus einem grünen Lauf übernehmen und einchecken:

```bash
rm -rf tmp/e2e-teile
gh run download <lauf-id> --pattern 'e2e-teil-*' --dir tmp/e2e-teile
node scripts/e2e-teile.mjs dauern tmp/e2e-teile
```

Wird ein Test nur in der CI rot, liegen Bericht und Trace beim Lauf unter `e2e-bericht-<teil>`. Welche Dateien davor liefen, steht im Schritt „Dateien dieses Teils“.

**Fremde Dienste:** Die Docker-Images der Supabase-CLI (ein gemeinsamer Satz für `verify` und `e2e`), der Gradle-Cache samt der Android-Laufzeit von Robolectric (`android`) und die Quellen der Swift-Pakete (`ios`) kommen aus dem Actions-Cache. Die Schlüssel hängen an der Version der Supabase-CLI, an den Gradle-Dateien (`gradle/libs.versions.toml` u. a.) bzw. an `apps/ios/Package.resolved`. Weil die CI fast nur für PRs läuft und ein PR-Cache nur im eigenen PR gilt, legt `.github/workflows/cache-waermen.yml` die Caches auf `main` an (bei Änderungen an den Versionen, jede Nacht und von Hand). Bei kaltem Cache wiederholt `scripts/ci/bei-sperre-wiederholen.sh` einen Download, der an einer Sperre scheitert (HTTP 429, „Rate exceeded“), mit wachsender Wartezeit; Gradle geht ab der ersten Wiederholung über Googles Spiegel von Maven Central (`scripts/ci/maven-spiegel.sh`). Robolectric lädt zur Testzeit nichts mehr selbst nach (`robolectricLaden` in `apps/android/app/build.gradle.kts`).

`verify` und `e2e` sind Pflicht-Checks, `android` und `ios` (noch) nicht: Ein roter Lauf dort ist sichtbar, sperrt den Merge aber nicht.

Sobald `verify` und `e2e` grün sind, kann der PR per Squash-Merge nach `main` gemergt werden (auf `full send` direkt durch den Agenten, sonst manuell oder per Auto-Merge).

Nur gegen den lokalen Stack, nie gegen Dev oder Prod: `apps/web/playwright.config.ts` bricht vor dem ersten Test ab, wenn `NEXT_PUBLIC_SUPABASE_URL`, `E2E_BASE_URL` oder `SUPABASE_FUNCTIONS_URL` nicht auf `127.0.0.1`/`localhost` zeigen. Werte kommen aus `apps/web/.env.local`, exportierte Shell-Variablen haben aber Vorrang. `scripts/e2e.sh` (Build, Server neu starten, Playwright) lädt deshalb nur `apps/web/.env.local`, nie die Root-`.env`, und bricht ebenfalls ab, wenn die URL nicht lokal ist oder der Stack nicht antwortet.

### Merker für e2e

Der Pflicht-Check `e2e` lässt die E2E-Tests aus, wenn **genau dieser Stand** schon grün war (`scripts/ci/e2e-merker.mjs`). Ein reiner iOS-, Android- oder Doku-PR braucht deshalb meist kein eigenes `e2e`. Im Zweifel laufen die Tests.

- **Schlüssel:** Hash über alle Dateien des geprüften Merge-Stands außer der kurzen Liste `NEUTRAL` (`apps/ios`, `apps/android`, `docs`, `.agents`, `AGENTS.md`, `CONTRIBUTING.md`, `README.md`). Alles andere zählt, auch jede neue Datei, die Skripte, die Actions und `ci.yml` selbst.
- **Warum das reicht:** Der Job `e2e-teil` löscht die neutralen Dateien vor den Tests aus dem Arbeitsordner. Ein grünes `e2e` hat sie also nie gesehen, und eine Änderung an ihnen kann sein Ergebnis nicht ändern. Liest neuer Code trotzdem eine davon, fällt das spätestens dort auf; die üblichen Schreibweisen findet schon `verify` (`scripts/ci/e2e-merker.test.mjs`).
- **Merker:** ein Artefakt `e2e-gruen-<schlüssel>`, das `e2e` ablegt, wenn alle Teile grün waren und kein Test sich selbst übersprungen hat (`test.skip`). Ab etwa 21 Uhr entsteht deshalb keiner: Dann ist heute kein Platz mehr frei, und der Test „Jetzt frei“ setzt aus. Er zählt nur aus `ci.yml` in diesem Repo (nie aus einem Fork), nur, solange `e2e` dort im letzten Versuch grün ist, und höchstens 24 Stunden nach dem Ende der Tests. Ein übersprungener Lauf legt keinen neuen ab.
- **Immer voll** laufen PRs nach `production`, ein neu gestarteter ganzer Lauf („Re-run all jobs“) und der Nachtlauf. Ist der letzte Nachtlauf nicht grün, zählen Tests von davor nicht. Wird derselbe Stand dagegen nur in einem anderen PR später rot, bleibt der Merker gültig: Dann waren dieselben Eingaben einmal grün und einmal rot, also ist ein Test wacklig.
- **Kein stilles Durchrutschen:** GitHub wertet einen übersprungenen Pflicht-Check als bestanden. Deshalb läuft der Job `e2e` auch nach roten Vorgängern. Scheitert die Suche nach dem Merker, laufen die Tests. Wird der Job `e2e-noetig` selbst rot, laufen sie auch, `e2e` bleibt aber rot, bis er neu gestartet und grün ist.
- **Nachsehen:** Ob die Tests entfallen sind und welcher Lauf der Beleg ist, steht als Hinweis am Job `e2e`, der Hash im Protokoll von `e2e-noetig`.

`verify` läuft bei jedem PR, denn Vitest liest auch neutrale Dateien.

## Parallel arbeiten (Worktrees, z. B. mit herdr)

Mehrere Features gleichzeitig gehen gut, jedes in einem eigenen Git-Worktree auf einem eigenen Branch:

```bash
herdr worktree create --branch feature/xyz --base main   # oder: git worktree add ../TCMApp-xyz -b feature/xyz origin/main
scripts/worktree-einrichten.sh <pfad-zum-worktree>       # Env-Dateien kopieren, pnpm install
```

Die Env-Dateien (`.env`, `apps/web/.env.local`) sind gitignored. Ein neuer Worktree hat sie deshalb nicht, das Skript kopiert sie aus dem Haupt-Checkout.

Worauf es dabei ankommt:

- **Die lokale Supabase gibt es nur einmal** für alle Worktrees (Ports 54321–54327). `db reset` und E2E in einem Worktree stören jeden anderen, der gerade die Datenbank nutzt. `pnpm db:test` stört niemanden, es arbeitet auf Kopien, prüft aber den Stand, der gerade in der Datenbank steht. Branches mit eigenen Migrationen überschreiben sich gegenseitig den lokalen Stand. Faustregel: **höchstens ein Feature mit Migrationen gleichzeitig**. UI, Web, Doku und Tests laufen gut daneben. Die vollständige Prüfung macht ohnehin die CI, mit frischer Datenbank pro PR.
- **Zeitstempel von Migrationen:** Eine neue Migration muss jünger sein als die neueste schon gemergte. Sonst lehnt `supabase db push` sie in Dev oder Prod ab, weil sie vor einer bereits eingespielten Migration läge. Die CI prüft das. Schlägt die Prüfung fehl, die Datei vor dem Merge mit aktuellem Zeitstempel umbenennen (`date -u +%Y%m%d%H%M%S`).
- **Ports:** Web (3000) gibt es nur einmal. Für einen zweiten Server einen eigenen Port nehmen: `pnpm dev -- -p 3001`.
- **Konfliktträchtige Dateien:** `pnpm-lock.yaml` und `packages/core/src/database.types.ts`. Neue Pakete und Typ-Generierung möglichst nicht in mehreren Branches gleichzeitig.
- **Nacheinander mergen**, jeweils mit „Squash and merge“. Jeder Merge deployt Dev. Ein Branch, der danach Konflikte hat oder hinterherhinkt, aktualisiert sich per `git merge origin/main` oder per Rebase (`git rebase origin/main` + `git push --force-with-lease`).
- **Aufräumen:** Nach dem Merge den Worktree entfernen (`herdr worktree remove` bzw. `git worktree remove <pfad>`). Den Remote-Branch löscht GitHub automatisch.

## Release-Ablauf

1. **Version hochzählen:** Branch `chore/release-x.y.z` mit der neuen `version` in `package.json`, PR nach `main`, Squash.
2. **Dev prüfen:** Der Merge deployt Dev automatisch, die Tester schauen drauf.
3. **Release-PR** `main` → `production` anlegen, Titel „Release vX.Y.Z“, die Checkliste unten abhaken.
4. **Mergen** mit „Create a merge commit“.
5. **Freigeben:** Der Workflow „Deploy“ wartet im Environment `production` auf dich (Actions → Review deployments).
6. Danach läuft alles automatisch:
   1. Migrationen (`supabase db push`)
   2. Edge Functions
   3. Web
   4. Smoke-Test
   5. Tag `vX.Y.Z` und GitHub-Release
7. **Apps:** Bei Änderungen in `apps/ios` bzw. `apps/android` den Tag auschecken und die App bauen und hochladen (iOS: `apps/ios/scripts/testflight.sh`, siehe `apps/ios/README.md`, Abschnitt TestFlight). App-Builds laufen bewusst nicht automatisch.

### Release-Checkliste (in den Release-PR kopieren)

```markdown
- [ ] `version` in package.json hochgezählt, CI grün
- [ ] Änderungen auf Dev von Testern geprüft
- [ ] Neue Migrationen sind abwärtskompatibel (alte App-Versionen laufen weiter)
- [ ] Neue Env-Variablen/Secrets in Prod gesetzt (Server-.env, `supabase secrets set`, xcconfig/Gradle der Apps)
- [ ] Einmalige Snippets für neue Features in Prod ausgeführt (Cron, Vault, siehe supabase/snippets)
- [ ] App-Build nötig? Wenn ja, nach dem Deploy iOS (`apps/ios/scripts/testflight.sh`) bzw. Android bauen
```

## Hotfix-Ablauf

1. `git switch -c hotfix/kurzbeschreibung origin/production`
2. Den Fehler beheben und die Patch-Version in `package.json` hochzählen, zum Beispiel 1.2.0 → 1.2.1.
3. PR nach `production` und mit Merge-Commit mergen. Das Deploy läuft wie beim Release, mit Freigabe und Tag.
4. **Sofort danach** einen PR `production` → `main` öffnen und mit Merge-Commit mergen, sonst ginge der Fix beim nächsten Release verloren.

Ein Hotfix möglichst **ohne Migration**. Braucht er doch eine und liegen auf `main` schon jüngere, noch nicht releaste Migrationen, scheitert nach der Rückführung der Dev-Deploy: Dev hat die jüngeren Migrationen schon eingespielt und `db push` will keine ältere dazwischenschieben. Die CI prüft die Zeitstempel bei PRs aus `production` deshalb bewusst nicht, denn die Migration läuft schon in Prod und lässt sich nicht mehr umbenennen. Dann einmalig lokal gegen Dev `supabase db push --include-all` ausführen und den Deploy-Lauf wiederholen.

## Rückweg

- **Web:** Actions → Deploy → „Run workflow“ öffnen, unter „Use workflow from“ den vorherigen Tag wählen und die Umgebung angeben. Dabei wird nur das Web neu gebaut, Datenbank und Functions bleiben, wie sie sind.
- **Notfall ohne Actions:** `./deploy/web/deploy.sh prod v1.2.0` vom Mac aus. Auch das baut nur das Web.
- **Datenbank:** Eine Gegen-Migration als normalen Fix bzw. Hotfix ausrollen. Im Ernstfall aus dem Backup wiederherstellen (`docs/goLive.md`).

## Einrichtung

### GitHub (Repo `dolli17/TCMApp`)

- **Merge-Optionen:** Squash und Merge-Commit an, Rebase aus. Squash-Titel aus dem PR-Titel. Head-Branches nach dem Merge automatisch löschen. „Allow auto-merge“ an.
- **Ruleset `main`:** PR Pflicht (0 Approvals), Status-Checks `verify` und `e2e` (Quelle GitHub Actions) Pflicht, erlaubte Merge-Arten Squash und Merge (Merge nur für Hotfix-Rückführungen), kein Force-Push, kein Löschen, kein Bypass.
- **Ruleset `production`:** PR Pflicht, Checks `verify`, `e2e` und `release-check` Pflicht, nur Merge-Commit, kein Force-Push, kein Löschen, kein Bypass.
- **Ruleset Tags `v*`:** Löschen und Ändern verboten.
- **Environment `dev`:** Deploy-Branches `main` und Tags `v*`.
- **Environment `production`:** Deploy-Branches `production` und Tags `v*`, Required Reviewer `dolli17`.
- **Notfall:** Ein Ruleset kurz deaktivieren, den Schritt im PR bzw. Commit begründen und das Ruleset danach sofort wieder aktivieren.

Das Repo ist öffentlich. PRs aus Forks bekommen keine Secrets, und die CI braucht auch keine.

| Name im Environment | Art | Inhalt |
|---|---|---|
| `SUPABASE_PROJECT_REF` | Variable | Projekt-Ref. Fehlt sie, deployt der Workflow nichts. |
| `WEB_URL` | Variable | `https://…` der Umgebung, für den Smoke-Test |
| `DEPLOY_HOST` | Variable | `deploy@201.58.234.135` |
| `SUPABASE_ACCESS_TOKEN` | Secret | Supabase-Personal-Access-Token (für `link`, `db push`, `functions deploy`). Ein DB-Passwort ist nicht nötig: die CLI meldet sich damit über eine temporäre Login-Rolle an. |
| `DEPLOY_SSH_KEY` | Secret | privater SSH-Schlüssel (ed25519), nur für den Forced-Command |
| `DEPLOY_KNOWN_HOSTS` | Secret | Zeile aus `ssh-keyscan -t ed25519 201.58.234.135` |

### Server

Dev und Prod laufen auf demselben Server (201.58.234.135, Ubuntu 24.04), je Umgebung ein Container hinter Traefik.

- **Einrichten:** `deploy/server/einrichten.sh` richtet einen frischen Server ein und legt das Verzeichnis einer Umgebung an. Es darf beliebig oft laufen:
  ```
  ssh root@201.58.234.135 "ACME_MAIL=… bash -s -- dev" < deploy/server/einrichten.sh
  ```
  Das Skript spielt Updates ein, erlaubt SSH nur mit Schlüssel, öffnet in der Firewall nur 22, 80 und 443, startet fail2ban und Traefik (`deploy/traefik/docker-compose.yml`, auf dem Server unter `/docker/traefik`). Für Prod derselbe Aufruf mit `prod`.
- Ein Benutzer `deploy` in der Gruppe `docker`, Besitzer von `/docker/tcm-web-dev` und `/docker/tcm-web-prod`.
- `deploy/web/server-deploy.sh` liegt als `/usr/local/bin/tcm-deploy` auf dem Server. Wenn sich das Skript oder die Compose-Datei von Traefik ändert, zieht ein weiterer Lauf von `einrichten.sh` beides nach, und zwar vom Stand `origin/main`. Beide Dateien gelten für Dev und Prod zugleich. Den Checkout einer Umgebung fasst der Lauf nicht an.
- `~deploy/.ssh/authorized_keys` erlaubt dem Schlüssel aus Actions nur dieses Skript:
  ```
  command="/usr/local/bin/tcm-deploy",restrict ssh-ed25519 AAAA… github-actions
  ```
  Den Schlüssel trägt `einrichten.sh` so ein, wenn es `DEPLOY_PUBKEY` bekommt.
- Je Umgebung gibt es ein Verzeichnis mit Checkout `src/` und `.env` (`APP_DOMAIN`, `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, optional `ANDROID_APP_FINGERPRINTS`): Dev liegt unter `/docker/tcm-web-dev`, Prod unter `/docker/tcm-web-prod`. Die `.env` legt `einrichten.sh` leer an, die Werte kommen von Hand hinein.
- Router, Container und Abbild tragen die Umgebung im Namen (`tcm-dev`, `tcm-web-dev`, `tcm-web:dev`). `UMGEBUNG` setzt `tcm-deploy`, sie steht nicht in der `.env`.
- Nach einem neuen DNS-Eintrag holt Traefik das Zertifikat erst beim nächsten Anlass: einmal neu deployen oder `docker restart traefik`.
- Die `NEXT_PUBLIC_*`-Werte werden beim Build ins Image eingebacken. Deshalb baut jede Umgebung ihr eigenes Image.

### Supabase je Projekt (einmalig)

Was nicht über Migrationen läuft, steht in `docs/goLive.md`: Auth-Einstellungen, Edge-Secrets, Vault-Einträge, die Snippets in `supabase/snippets/`, SEPA-Gläubigerdaten und das Kiosk-Gerät.
