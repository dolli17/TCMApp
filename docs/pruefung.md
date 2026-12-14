# Prüfung von Pull Requests

Stand 14.12.2026. Jeder PR nach `main` bekommt nach der grünen CI zwei unabhängige Prüfungen mit verschiedenen Modellen: Claude (Check `pruefung`) und Gemini (Check `pruefung-gemini`), beide auf dem Kopf-Commit. Beide sind im Ruleset Pflicht: Ein blockierender Befund eines der beiden sperrt den Merge. Ist Gemini nicht erreichbar, sperrt das nicht (siehe „Ausfall von Gemini“). Mit eingeschaltetem Auto-Merge mergt GitHub den PR von selbst; Lucas sieht nur noch die roten PRs (Leitplanken, Migrationen, Features, große PRs) und die Fälle, in denen ein Prüfer nach drei Runden nicht weiterkommt.

## Warum so

Die Sitzungen handeln auf GitHub als `dolli17`, wie Lucas. Ein Prüfer in derselben Sitzung kann deshalb nichts sperren: GitHub verbietet Approvals auf eigene PRs. Der Prüfer läuft daher in GitHub Actions unter einer eigenen App (`tcm-pruefer`), deren Schlüssel nur dort liegt.

## Ablauf

```
Push auf einen PR
 └─ CI (verify, e2e, …)                       Schicht 1: deterministisch
     └─ grün → Workflow „Prüfung“ (aus main)
         1. Risikoklasse (Pfade, Branch, Größe)       scripts/pruefung/risiko.mjs
              grün  nur Doku und Bilder → keine KI-Prüfer, success
              gelb  normaler Code       → die KI-Prüfer entscheiden
              rot   Pflicht-Freigabe (Pfade, Migration, feature/, groß) → KI-Prüfer, dazu Lucas
         2. Freigabe und frühere Runden lesen   scripts/pruefung/ablauf.mjs
         3. Ticket aus Linear holen             „Fixes TCM-…“ / „Part of TCM-…“
         4. KI-Prüfer (nur lesend)              scripts/pruefung/auftrag.md   Schicht 2
         5. Bericht als Kommentar, Check, ggf. Label needs-human
```

Die Schritte laufen zweimal nebeneinander, einmal je Prüfer: Claude mit Claude Code (`claude-opus-5-5`) in einem Job auf einem Runner von GitHub, Gemini mit der Antigravity-CLI `agy` (`gemini-4-neon-high`) in drei Jobs, deren mittlerer auf dem Entwicklungsserver urteilt (siehe „Gemini auf dem Entwicklungsserver“). Beide bekommen denselben Auftrag und dieselben Dateien, sehen einander nicht, schreiben je einen Bericht und zählen ihre Runden getrennt. Zwei Modelle übersehen selten dasselbe; das ist der Preis dafür, dass kein Mensch mehr jeden PR liest.

### Auto-Merge

Die Sitzung, die den PR öffnet, schaltet den Auto-Merge ein (`gh pr merge <n> --auto --squash`). GitHub mergt, sobald alle Pflicht-Checks grün sind: `verify`, `e2e`, `pruefung`, `pruefung-gemini`. Ein Merge nach `main` deployt nach Dev. Nach Prod kommt nichts ohne den Release-PR und die Freigabe im Environment `production`.

Die Prüfung startet, wenn die CI für einen PR grün endet, wenn ein Entwurf auf „bereit“ gesetzt wird, bei `/freigabe …` und von Hand („Run workflow“ mit der PR-Nummer). Entwürfe, PRs aus Forks und PRs nach `production` prüft sie nicht; sie bekommen keinen Check.

### Was blockiert

Jeder Prüfer meldet Befunde als `blockierend`, `wichtig` oder `Hinweis`, dazu Fehler, die schon vorher in `main` steckten, als `vorher schon da` (siehe unten). Nur blockierende machen seinen Check rot: echte Fehler, Sicherheit, die Regeln aus `CLAUDE.md` (Geschäftsregeln in der Datenbank, abwärtskompatible Migrationen, Test zum Bugfix, Apps mitziehen), eine Anforderung aus dem Ticket, die fehlt oder anders umgesetzt ist, ohne dass der PR sie unter „Offen“ nennt. Stil und Geschmack blockieren nie; Hinweise höchstens fünf.

### Vorher schon da

Findet der Prüfer einen Fehler, den der PR weder einführt noch verschlimmert, meldet er ihn als `vorher schon da`, in einem eigenen Abschnitt am Ende des Berichts, höchstens drei. Er blockiert nie und zählt nicht für die Runden. Die Sitzung behebt ihn nicht im PR (ein Thema je PR), sondern legt ein Ticket im Backlog an und nennt es im PR, auch wenn der Check grün ist oder auf Lucas wartet. Verschlimmert der PR den Fehler oder macht ihn erst erreichbar, ist es ein normaler Befund.

### Abgleich mit dem Ticket

Der Prüfer holt das Ticket, das der PR in der Beschreibung nennt (`Fixes TCM-n`, `Part of TCM-n`, auch `Closes`/`Resolves`; steht dort keins, eine Nummer im Titel; höchstens drei), mit Beschreibung, Stand, Labels und Kommentaren aus Linear. Er zerlegt es in einzelne Anforderungen und bewertet jede im Bericht unter „Abnahmekriterien“ als `Ticket: …` mit ✅, ❌ oder ❔ und einem Beleg aus dem Diff.

- Kommentare von Lucas gelten als Anforderung; ein späterer geht einem früheren und der Beschreibung vor. Keine Anforderung sind: Kommentare, die mit `Routine:` beginnen (Berichte der früheren Routine, die es seit dem 13.12.2026 nicht mehr gibt), Kommentare anderer Konten oder ohne Konto (Integrationen wie Slack) und bearbeitete Kommentare. Sitzungen schreiben unter Lucas' Konto und könnten sonst einen Kommentar passend umschreiben. Eine geänderte Anforderung gehört deshalb in einen neuen Kommentar.
- Gelesen werden die letzten 50 Kommentare; gibt es mehr, steht das in `ticket.md`.
- Hängt Linear länger als 15 Sekunden, gilt das Ticket als nicht geladen.
- Was der PR unter „Offen“ nennt, gilt als nicht erledigt, blockiert aber nicht. Ein `Part of` muss nicht alles erledigen.
- Die Kopfzeile des Berichts sagt, welches Ticket gelesen wurde. Nennt der PR keins, fehlt der Schlüssel oder antwortet Linear nicht, prüft der Prüfer nur gegen die PR-Beschreibung und schreibt das dort hin.
- Wer ein Ticket umsetzt, ändert dessen Beschreibung nicht, damit sich keine Sitzung die Anforderung nachträglich passend schreibt.

### Runden

- Jeder neue Kopf-Commit, dessen CI grün ist, bekommt eine Prüfung. Der Prüfer sieht seine früheren Berichte und das, was sich seitdem geändert hat. Er meldet behobene Befunde und wiederholt keine alten.
- Ein schon geprüfter Commit wird nicht noch einmal geprüft.
- **Nach drei Prüfungen mit blockierenden Befunden** setzt der Prüfer das Label `needs-human` und läuft für diesen PR nicht mehr. Jeder Prüfer zählt für sich. Prüfungen ohne blockierenden Befund zählen nicht mit. Sitzungen bessern dann nicht mehr von sich aus nach. Lucas entscheidet: Ansatz ändern, PR schließen oder freigeben (`/freigabe` je Commit). Das Label zu entfernen hebt das Limit nicht auf; der Zähler steht in den Check Runs.
- Den Stand der Runden speichert der Prüfer in seinen Check Runs (`external_id`, Bericht im Text). Die kann nur die App schreiben. Kommentare dagegen kann das Konto `dolli17` bearbeiten, also auch jede Claude-Sitzung; deshalb zählen sie nicht. Ein Force-Push, der alte Commits aus dem PR entfernt, setzt den Zähler zurück; Sitzungen pushen deshalb nicht mit Gewalt.

### Freigabe durch Lucas

Ein Kommentar im PR, im Browser oder mit `gh` vom Mac:

```
/freigabe 1a2b3c4
```

Er gilt nur für diesen Commit (mindestens sieben Zeichen der SHA) und macht den Check grün, ohne neue KI-Prüfung. Nur ein neuer, nie bearbeiteter Kommentar zählt: Bearbeiten ändert die Markierung „via Claude“ nicht, ein bearbeiteter Kommentar könnte also aus einer Sitzung stammen. Nötig ist er bei roten Pfaden und nach dem Rundenlimit; er übersteuert auch blockierende Befunde.

Was Claude-Sitzungen über den GitHub-Proxy oder das MCP schreiben, trägt bei GitHub die Markierung „via Claude“ (`performed_via_github_app`). Solche Kommentare zählen nicht als Freigabe, obwohl sie unter `dolli17` erscheinen. Lokale Sitzungen mit `gh` tragen die Markierung nicht; für sie gilt die Grenze in `CLAUDE.md`: keine Sitzung schreibt `/freigabe`.

### Ausfall von Gemini

Gemini kann zeitweise nicht antworten (Kontingent des Abos, Störung, Zeitlimit, Anmeldung abgelaufen). Damit das nicht jeden PR sperrt, setzt der Prüfer Gemini seinen Check dann auf `neutral` mit dem Titel „Gemini nicht erreichbar: übersprungen“. `neutral` gilt im Ruleset als bestanden und zählt nicht als Runde. Als Ausfall gilt: `sudo` oder `agy` fehlt oder bricht ab, `agy` meldet einen Fehler (`"status": "ERROR"`, auch bei abgelaufener Anmeldung), die Ausgabe ist abgeschnitten oder bei einem Fehler von `agy` leer.

Ein ausgeschalteter Server ist auch ein Ausfall, aber ein langsamer: Der Job „urteilen“ wartet bis zu 24 Stunden auf den Runner, so lange steht der Check auf „Prüfung läuft“ und der PR wartet. Erst danach wird der Check `neutral`. Schneller geht es mit `/freigabe`: Die läuft ganz auf Runnern von GitHub und braucht den Server nicht.

Hat Gemini in seiner letzten Runde blockiert, gibt es die Ausnahme nicht: Ein Ausfall bleibt dann `failure`, sonst ließe sich ein gemeldeter Befund mit einem Commit loswerden, der den Prüfer zum Ausfall bringt. Kein Ausfall ist auch eine Antwort ohne brauchbares Urteil, eine leere Antwort des Modells oder ein Abbruch, weil Gemini ein gesperrtes Werkzeug benutzen wollte (`denied_actions`, etwa eine Datei außerhalb des Arbeitsverzeichnisses lesen): Sie bleiben ein Fehler (`failure`), damit ein PR den Prüfer nicht durch wirre Ausgabe oder eine Anweisung aushebeln kann. Der Check nennt das verweigerte Werkzeug. Für Claude gibt es die Ausnahme nicht; fällt Claude aus, wartet der PR. Bei roten PRs hält der Check von Claude bis zur Freigabe, auch wenn Gemini ausfällt.

Der Preis: Fällt Gemini aus, hat nur ein Prüfer gelesen. Ein PR kann einen Ausfall auch herbeiführen, etwa mit einem Diff, der das Kontextfenster sprengt. Nachholen lässt sich die Prüfung mit dem Workflow „Prüfung“ von Hand.

### Rote Pfade

Stehen in `scripts/pruefung/risiko.mjs`: `.github/`, `.claude/`, `scripts/claude/`, `scripts/pruefung/`, CI-Skripte (`scripts/ci/`, `ci-lokal.sh`, `e2e.sh`), `deploy/`, alle `CLAUDE.md`, `CONTRIBUTING.md`, `.mcp.json`, `skills-lock.json`, das `package.json` der Wurzel, `docs/pruefung.md`, `supabase/config.toml`, `member-login`, Middleware und Sicherheit im Web. Damit kann kein Agent seine eigenen Prüfer, seine Regeln, den Deploy oder die Anmeldung ändern, ohne dass Lucas zustimmt. Bei roten Pfaden bleiben beide Checks rot, bis die Freigabe da ist; eine Freigabe gilt für beide.

Dazu kommt, was sich schwer zurücknehmen lässt oder eine Frage der Richtung ist (seit 13.12.2026):

- **Migrationen** (`supabase/migrations/`): Eine gemergte Migration läuft sofort auf Dev und wird nie mehr geändert; ein Fehler lässt sich nur mit einer Folge-Migration korrigieren.
- **Branches `feature/…`:** Ob ein Feature so gebaut ist wie gewollt, entscheidet kein Prüfer. Fixes (`fix/…`) und Aufräumen (`chore/…`) mergen von selbst.
- **Große PRs:** mehr als 1000 geänderte Zeilen (dazu plus weg). Nicht mitgezählt werden Doku, Tests und erzeugte Dateien (Lockfiles, `database.types.ts`, Golden Files, `packages/ui/generated`, `docs/native`).

Reine Doku bleibt grün, auch auf einem Feature-Branch. Abhängigkeiten (Lockfiles) sind gelb.

## Gemini auf dem Entwicklungsserver

Seit dem 14.12.2026 läuft Gemini nicht mehr über die API (Abrechnung nach Verbrauch), sondern über das Google-AI-Pro-Abo von Lucas. Das Abo erreicht man nur über die Antigravity-CLI `agy` mit Google-Anmeldung. Die Anmeldung lässt sich nicht als Token in ein Secret legen (kein `setup-token`, das Token ist an das Gerät gebunden). Deshalb urteilt Gemini auf dem Entwicklungsserver (`tcm-dev`), auf einem eigenen Runner mit Label `tcm-pruefer-gemini`.

**Dem Server wird nichts anvertraut.** Auf dem Runner können auch Workflows aus PR-Branches laufen: `ci.yml` läuft bei `pull_request` in der Fassung aus dem Branch, und jede Sitzung kann dort `runs-on: tcm-pruefer-gemini` eintragen. Sitzungen auf dem Server haben dazu root. Deshalb teilt sich der Prüfer in drei Jobs:

1. **vorbereiten** (Runner von GitHub, Token der App): Lage lesen, Check „Prüfung läuft“ anlegen, die Ansicht für Gemini bauen und als Artefakt hochladen. Ist keine KI-Prüfung nötig (grün, Freigabe, Rundenlimit), schließt dieser Job den Check selbst ab.
2. **urteilen** (Entwicklungsserver): kein Token, keine Secrets, kein Checkout. Lädt die Ansicht herunter, ruft `pruefer-gemini` auf und lädt die Ausgabe von `agy` als Artefakt hoch.
3. **abschliessen** (Runner von GitHub, Token der App): liest die Ausgabe, schreibt Check, Kommentar und ggf. Label. Fehlt sie, ist das ein Ausfall.

Was vom Server kommt, ist Eingabe wie jede Antwort eines Modells. Wer den Server beherrscht, kann deshalb höchstens das Urteil von Gemini fälschen oder unterdrücken, nicht den Check von Claude oder den Schlüssel der App erreichen. Unterdrücken ginge auch ohne Server, mit einem Ausfall; der Check von Claude bleibt in jedem Fall Pflicht.

**Nutzer auf dem Server:**

- `tcm-runner`: der GitHub-Runner als systemd-Dienst. Keine Anmeldung bei Google.
- `tcm-gemini`: hält die Anmeldung von `agy` (`~/.gemini/antigravity-cli/`). Der Runner darf als dieser Nutzer nur `/usr/local/bin/pruefer-gemini` starten (sudoers), nichts anderes.
- Beide ohne sudo, ohne Docker, ohne Passwort und ohne Zugriff auf das Home von `dev`.

**`/usr/local/bin/pruefer-gemini`** (Quelle `scripts/pruefung/pruefer-gemini.sh`, gehört root) hält die Regeln selbst, weil jeder Job auf dem Runner es aufrufen kann:

- Es kopiert das übergebene Verzeichnis in ein eigenes von `tcm-gemini` (der Aufrufer kann danach nichts mehr nachlegen) und bricht ab (Exit 65), wenn darin irgendwo Agenten-Konfiguration oder ein Symlink liegt. Agenten-Konfiguration heißt `.agents/`, `.agent/`, `.gemini/`, `.antigravity/`, `AGENTS.md`, `GEMINI.md`, `mcp_config.json`, `hooks.json`, `plugin(s).json`, `skills.json`. Grund: `agy` lädt sie aus dem Arbeitsverzeichnis und startet etwa die MCP-Server aus `.agents/mcp_config.json` sofort, auch im Print-Modus und ohne Rückfrage. Die Namen stammen aus dem Programm, nicht aus einer Doku. Symlinks könnten auf die Anmeldung zeigen.
- `agy -p` mit festen Deny-Regeln (Schreiben, Shell, MCP, Netz über Werkzeuge) und Ausgabe nach `urteil.schema.json`.
- Eine Änderung am Skript wirkt erst, wenn es neu installiert ist (Einrichtungsskript erneut laufen lassen).

Der Job „vorbereiten“ lässt dieselben Dateien und `.git` schon beim Bauen der Ansicht weg (`fuerGeminiSichtbar` in `ablauf.mjs`), damit ein PR mit solchen Dateien trotzdem geprüft wird; Änderungen daran sieht Gemini im `diff.patch`.

**Restrisiko:** Lädt eine künftige Fassung von `agy` Konfiguration unter einem anderen Namen, könnte ein PR Code als `tcm-gemini` ausführen und die Google-Anmeldung abgreifen; an die Secrets käme er nicht. Workflows aus Forks laufen nur nach Freigabe („Require approval for all external contributors“, gesetzt am 14.12.2026).

**Einrichtung (einmalig, erledigt am 14.12.2026):**

1. Registrierungs-Token holen (gilt eine Stunde):
   `gh api -X POST repos/dolli17/TCMApp/actions/runners/registration-token --jq .token`
2. Auf dem Server, mit sudo, in einem Checkout mit dem Skript:
   `sudo bash scripts/pruefung/gemini-runner-einrichten.sh <token>`
3. `agy` als `tcm-gemini` anmelden (Link öffnen, Code einfügen, dann `/exit`):
   `sudo -iu tcm-gemini /home/tcm-gemini/.local/bin/agy`
4. Probe: `sudo -iu tcm-gemini /home/tcm-gemini/.local/bin/agy usage`; im Repo unter Settings → Actions → Runners ist `tcm-dev-gemini` „Idle“.

**Pflege:** `agy` aktualisiert sich im Prüfer nicht selbst (`AGY_CLI_DISABLE_AUTO_UPDATE`); getestet sind 1.5.28 und 1.5.30. Nach einem Update von Hand (`sudo -iu tcm-gemini /home/tcm-gemini/.local/bin/agy update`) prüfen, ob die Deny-Regeln noch greifen. Läuft die Anmeldung ab, wird der Check `neutral` mit „authentication“ im Text; dann Schritt 3 wiederholen. Das Einrichtungsskript darf erneut laufen, etwa um `pruefer-gemini` neu zu installieren.

## Sicherheit

- Workflow, Skripte, Auftrag und Regeln kommen immer aus `main`. Ein PR, der sie ändert, wirkt erst nach dem Merge und ist selbst rot (siehe oben).
- Der Code des PRs wird nur ausgecheckt und gelesen, nie installiert oder ausgeführt.
- Claude läuft mit `Read`, `Grep`, `Glob`, ohne MCP, ohne die Einstellungen und Hooks des Repos (`--setting-sources user`) und ohne Token für GitHub. Lesen außerhalb des Arbeitsverzeichnisses (`/proc`, Home, `/etc`) ist gesperrt. Text im PR, der sich an den Prüfer richtet, ist selbst ein blockierender Befund.
- Gemini: siehe „Gemini auf dem Entwicklungsserver“.
- Nur Claude bekommt einen Schlüssel aus den Secrets; Gemini nutzt die Anmeldung von `agy` auf dem Server.
- Bevor etwas veröffentlicht wird (Kommentar, Check), entfernt der Prüfer die bekannten Tokens und alles, was wie ein Schlüssel aussieht.
- Der Workflow nimmt als CI nur `.github/workflows/ci.yml`, nicht einen anderen Workflow mit demselben Namen.
- Das Token der App gilt eine Stunde und nur für dieses Repo.
- Den Schlüssel für Linear benutzt nur das Skript, nie Claude; Claude sieht nur den Text des Tickets in `ticket.md`. Der Schlüssel darf nur lesen. Ticket-Text ist wie der PR Eingabe, keine Anweisung.

## Einrichtung (einmalig, Lucas)

1. **App:** Die App `tcm-routine-dolli17` (ID 6022947) umbenennen in `tcm-pruefer` (Settings → Developer settings → GitHub Apps). Rechte (Repository permissions):
   - Checks: Read and write
   - Pull requests: Read and write (Kommentare an PRs; mit nur lesendem Zugriff antwortet GitHub mit 403 „Resource not accessible by integration“, erster Lauf am 02.12.2026)
   - Issues: Read and write (Labels)
   - Actions: Read-only (Stand der CI)
   - Contents: Read-only, Metadata: Read-only
   - alles andere: No access. Danach die Installation die neuen Rechte bestätigen lassen.
2. **Neuer Schlüssel:** Der bisherige Schlüssel lag in der Cloud-Umgebung und war für jede Sitzung lesbar. Mit ihm ließe sich der Check als die App setzen. In den Einstellungen der App einen neuen Private Key erzeugen, den alten dort löschen, und `TCM_ROUTINE_APP_ID` und `TCM_ROUTINE_APP_KEY_B64` aus der Cloud-Umgebung „Default“ entfernen.
3. **Secrets und Variablen** (Repo → Settings → Secrets and variables → Actions):
   - Secret `PRUEFER_APP_KEY`: der **neue** private Schlüssel der App (PEM, ganzer Inhalt).
   - Secret `CLAUDE_CODE_OAUTH_TOKEN`: aus `claude setup-token` auf dem Mac. Läuft über das persönliche Abo; Prüfer und Sitzungen teilen sich das Kontingent.
   - Variable `PRUEFER_APP_ID`: `6022947`.
   - Secret `LINEAR_API_KEY`: ein persönlicher API-Schlüssel aus Linear (Settings → Account → Security & access → Personal API keys) mit **nur Leserechten** („Read“) und, wenn angeboten, nur für das Team `TCM`. Ohne ihn prüft der Prüfer ohne Ticket.
   - optional Variable `PRUEFER_MODELL` (Standard `claude-opus-5-5`), `PRUEFER_GEMINI_MODELL` (Standard `gemini-4-neon-high`, ein Name aus `agy models`) und `PRUEFUNG_FREIGEBER` (Standard `dolli17`).
   - Gemini: Runner auf dem Entwicklungsserver, siehe „Gemini auf dem Entwicklungsserver“. Das frühere Secret `GEMINI_API_KEY` wird nicht mehr gebraucht.
4. **Schattenbetrieb:** Nach dem Merge läuft die Prüfung auf jedem PR, ist aber noch keine Pflicht. Zwei Wochen beobachten: Stimmen die Befunde, wie oft blockiert sie zu Unrecht, wie viele Runden?
5. **Pflicht:** Im Ruleset für `main` unter „Require status checks to pass“ die Checks `pruefung` und `pruefung-gemini` hinzufügen, als Quelle die App `tcm-pruefer`. Nur diese App kann sie dann setzen. Erst danach in den Einstellungen des Repos „Allow auto-merge“ einschalten: Ohne die Pflicht-Checks würde der Auto-Merge schon nach `verify` und `e2e` mergen, bevor ein Prüfer gelesen hat.

## Kosten

Ein Lauf von Claude kostet je nach Größe des PRs einige Minuten Opus aus dem Abo-Kontingent, ein Lauf von Gemini Kontingent aus dem Google-AI-Pro-Abo (`agy usage`); Prüfer und eigene Sitzungen mit `agy` teilen es sich. Gespart wird so: keine Prüfung bei roter CI, auf Entwürfen und bei reiner Doku; ein Commit wird nur einmal geprüft; nach drei Runden ist Schluss.
