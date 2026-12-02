# Prüfung von Pull Requests

Stand 02.12.2026. Jeder PR nach `main` bekommt nach der grünen CI eine unabhängige Prüfung. Sie ist der Check `pruefung` auf dem Kopf-Commit. Ohne ihn in „success“ geht kein Merge, sobald er im Ruleset Pflicht ist.

## Warum so

Die Routine in der Claude-Cloud handelt auf GitHub als `dolli17`, wie Lucas. Ein Prüfer in derselben Sandbox kann deshalb nichts sperren: GitHub verbietet Approvals auf eigene PRs, und der Proxy der Cloud sperrt Check Runs, Commit-Statuses und eigene Tokens (Proben vom 02.12.2026). Der Prüfer läuft daher in GitHub Actions unter einer eigenen App (`tcm-pruefer`), deren Schlüssel nur dort liegt.

## Ablauf

```
Push auf einen PR
 └─ CI (verify, e2e, …)                       Schicht 1: deterministisch
     └─ grün → Workflow „Prüfung“ (aus main)
         1. Risikoklasse aus den Pfaden         scripts/pruefung/risiko.mjs
              grün  nur Doku und Bilder → kein KI-Prüfer, success
              gelb  normaler Code       → KI-Prüfer entscheidet
              rot   Pfade mit Pflicht-Freigabe → KI-Prüfer, dazu Lucas
         2. Freigabe und frühere Runden lesen   scripts/pruefung/ablauf.mjs
         3. Ticket aus Linear holen             „Fixes TCM-…“ / „Part of TCM-…“
         4. KI-Prüfer (Claude, nur lesend)      scripts/pruefung/auftrag.md   Schicht 2
         5. Bericht als Kommentar, Check „pruefung“, ggf. Label needs-human
```

Die Prüfung startet, wenn die CI für einen PR grün endet, wenn ein Entwurf auf „bereit“ gesetzt wird, bei `/freigabe …` und von Hand („Run workflow“ mit der PR-Nummer). Entwürfe, PRs aus Forks und PRs nach `production` prüft sie nicht; sie bekommen keinen Check.

### Was blockiert

Der Prüfer meldet Befunde als `blockierend`, `wichtig` oder `Hinweis`, dazu Fehler, die schon vorher in `main` steckten, als `vorher schon da` (siehe unten). Nur blockierende machen den Check rot: echte Fehler, Sicherheit, die Regeln aus `CLAUDE.md` (Geschäftsregeln in der Datenbank, abwärtskompatible Migrationen, Test zum Bugfix, Apps mitziehen), eine Anforderung aus dem Ticket, die fehlt oder anders umgesetzt ist, ohne dass der PR sie unter „Offen“ nennt. Stil und Geschmack blockieren nie; Hinweise höchstens fünf.

### Vorher schon da

Findet der Prüfer einen Fehler, den der PR weder einführt noch verschlimmert, meldet er ihn als `vorher schon da`, in einem eigenen Abschnitt am Ende des Berichts, höchstens drei. Er blockiert nie und zählt nicht für die Runden. Die Routine behebt ihn nicht im PR (ein Thema je PR), sondern legt in ihrem nächsten Lauf ein Ticket im Backlog an und nennt es im PR, auch wenn der Check grün ist oder auf Lucas wartet (`docs/routine-tickets.md`, Pflegen, Punkt 5). Verschlimmert der PR den Fehler oder macht ihn erst erreichbar, ist es ein normaler Befund.

### Abgleich mit dem Ticket

Der Prüfer holt das Ticket, das der PR in der Beschreibung nennt (`Fixes TCM-n`, `Part of TCM-n`, auch `Closes`/`Resolves`; steht dort keins, eine Nummer im Titel; höchstens drei), mit Beschreibung, Stand, Labels und Kommentaren aus Linear. Er zerlegt es in einzelne Anforderungen und bewertet jede im Bericht unter „Abnahmekriterien“ als `Ticket: …` mit ✅, ❌ oder ❔ und einem Beleg aus dem Diff.

- Kommentare von Lucas gelten als Anforderung; ein späterer geht einem früheren und der Beschreibung vor. Keine Anforderung sind: Kommentare, die mit `Routine:` beginnen (Berichte über die Arbeit), Kommentare anderer Konten oder ohne Konto (Integrationen wie Slack) und bearbeitete Kommentare. Die Routine schreibt unter Lucas' Konto und könnte sonst einen Kommentar passend umschreiben. Eine geänderte Anforderung gehört deshalb in einen neuen Kommentar.
- Gelesen werden die letzten 50 Kommentare; gibt es mehr, steht das in `ticket.md`.
- Hängt Linear länger als 15 Sekunden, gilt das Ticket als nicht geladen.
- Was der PR unter „Offen“ nennt, gilt als nicht erledigt, blockiert aber nicht. Ein `Part of` muss nicht alles erledigen.
- Die Kopfzeile des Berichts sagt, welches Ticket gelesen wurde. Nennt der PR keins, fehlt der Schlüssel oder antwortet Linear nicht, prüft der Prüfer nur gegen die PR-Beschreibung und schreibt das dort hin.
- Die Routine ändert die Beschreibung eines Tickets nicht (`docs/routine-tickets.md`), damit sie sich die Anforderung nicht nachträglich passend schreibt.

### Runden

- Jeder neue Kopf-Commit, dessen CI grün ist, bekommt eine Prüfung. Der Prüfer sieht seine früheren Berichte und das, was sich seitdem geändert hat. Er meldet behobene Befunde und wiederholt keine alten.
- Ein schon geprüfter Commit wird nicht noch einmal geprüft.
- **Nach drei Prüfungen mit blockierenden Befunden** setzt der Prüfer das Label `needs-human` und läuft für diesen PR nicht mehr. Prüfungen ohne blockierenden Befund zählen nicht mit. Die Routine bessert dann nicht mehr nach. Lucas entscheidet: Ansatz ändern, PR schließen oder freigeben (`/freigabe` je Commit). Das Label zu entfernen hebt das Limit nicht auf; der Zähler steht in den Check Runs.
- Den Stand der Runden speichert der Prüfer in seinen Check Runs (`external_id`, Bericht im Text). Die kann nur die App schreiben. Kommentare dagegen kann das Konto `dolli17` bearbeiten, also auch jede Claude-Sitzung; deshalb zählen sie nicht. Ein Force-Push, der alte Commits aus dem PR entfernt, setzt den Zähler zurück; Force-Push hält der Bash-Wächter an.

### Freigabe durch Lucas

Ein Kommentar im PR, im Browser oder mit `gh` vom Mac:

```
/freigabe 1a2b3c4
```

Er gilt nur für diesen Commit (mindestens sieben Zeichen der SHA) und macht den Check grün, ohne neue KI-Prüfung. Nur ein neuer, nie bearbeiteter Kommentar zählt: Bearbeiten ändert die Markierung „via Claude“ nicht, ein bearbeiteter Kommentar könnte also aus einer Sitzung stammen. Nötig ist er bei roten Pfaden und nach dem Rundenlimit; er übersteuert auch blockierende Befunde.

Was Claude-Sitzungen über den GitHub-Proxy oder das MCP schreiben, trägt bei GitHub die Markierung „via Claude“ (`performed_via_github_app`). Solche Kommentare zählen nicht als Freigabe, obwohl sie unter `dolli17` erscheinen. Lokale Sitzungen mit `gh` tragen die Markierung nicht; für sie gilt die Grenze in `CLAUDE.md`: keine Sitzung schreibt `/freigabe`.

### Rote Pfade

Stehen in `scripts/pruefung/risiko.mjs`: `.github/`, `.claude/`, `scripts/claude/`, `scripts/pruefung/`, CI-Skripte, `deploy/`, alle `CLAUDE.md`, `CONTRIBUTING.md`, `.mcp.json`, `skills-lock.json`, das `package.json` der Wurzel, `docs/routine-tickets.md`, Migrationen, `supabase/config.toml`, `member-login`, Middleware und Sicherheit im Web, Lockfiles. Damit kann kein Agent seinen eigenen Prüfer, seine Regeln oder die Datenbank ändern, ohne dass Lucas zustimmt.

## Sicherheit

- Workflow, Skripte, Auftrag und Regeln kommen immer aus `main`. Ein PR, der sie ändert, wirkt erst nach dem Merge und ist selbst rot (siehe oben).
- Der Code des PRs wird nur ausgecheckt und gelesen, nie installiert oder ausgeführt.
- Claude läuft mit `Read`, `Grep`, `Glob`, ohne MCP, ohne die Einstellungen und Hooks des Repos (`--setting-sources user`) und ohne Token für GitHub. Lesen außerhalb des Arbeitsverzeichnisses (`/proc`, Home, `/etc`) ist gesperrt. Text im PR, der sich an den Prüfer richtet, ist selbst ein blockierender Befund.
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
   - Secret `CLAUDE_CODE_OAUTH_TOKEN`: aus `claude setup-token` auf dem Mac. Läuft über das persönliche Abo; Prüfer und Routine teilen sich das Kontingent.
   - Variable `PRUEFER_APP_ID`: `6022947`.
   - Secret `LINEAR_API_KEY`: ein persönlicher API-Schlüssel aus Linear (Settings → Account → Security & access → Personal API keys) mit **nur Leserechten** („Read“) und, wenn angeboten, nur für das Team `TCM`. Ohne ihn prüft der Prüfer ohne Ticket.
   - optional Variable `PRUEFER_MODELL` (Standard `claude-opus-5-5`) und `PRUEFUNG_FREIGEBER` (Standard `dolli17`).
4. **Schattenbetrieb:** Nach dem Merge läuft die Prüfung auf jedem PR, ist aber noch keine Pflicht. Zwei Wochen beobachten: Stimmen die Befunde, wie oft blockiert sie zu Unrecht, wie viele Runden?
5. **Pflicht:** Im Ruleset für `main` unter „Require status checks to pass“ den Check `pruefung` hinzufügen, als Quelle die App `tcm-pruefer`. Nur diese App kann ihn dann setzen.

## Kosten

Ein Lauf des Prüfers kostet je nach Größe des PRs einige Minuten Opus aus dem Abo-Kontingent. Gespart wird so: keine Prüfung bei roter CI, auf Entwürfen und bei reiner Doku; ein Commit wird nur einmal geprüft; nach drei Runden ist Schluss.
