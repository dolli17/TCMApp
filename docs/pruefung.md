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
         3. KI-Prüfer (Claude, nur lesend)      scripts/pruefung/auftrag.md   Schicht 2
         4. Bericht als Kommentar, Check „pruefung“, ggf. Label needs-human
```

Die Prüfung startet, wenn die CI für einen PR grün endet, wenn ein Entwurf auf „bereit“ gesetzt wird, bei `/freigabe …` und von Hand („Run workflow“ mit der PR-Nummer). Entwürfe, PRs aus Forks und PRs nach `production` prüft sie nicht; sie bekommen keinen Check.

### Was blockiert

Der Prüfer meldet Befunde als `blockierend`, `wichtig` oder `Hinweis`. Nur blockierende machen den Check rot: echte Fehler, Sicherheit, die Regeln aus `CLAUDE.md` (Geschäftsregeln in der Datenbank, abwärtskompatible Migrationen, Test zum Bugfix, Apps mitziehen), ein nicht erfülltes Abnahmekriterium. Stil und Geschmack blockieren nie; Hinweise höchstens fünf.

### Runden

- Jeder Push nach einem roten Bericht ist eine neue Runde. Der Prüfer sieht seine früheren Berichte und das, was sich seitdem geändert hat. Er meldet behobene Befunde und wiederholt keine alten.
- Ein schon geprüfter Commit wird nicht noch einmal geprüft.
- **Nach drei Runden mit blockierenden Befunden** setzt der Prüfer das Label `needs-human` und läuft für diesen PR nicht mehr. Die Routine bessert dann nicht mehr nach. Lucas entscheidet: Ansatz ändern, PR schließen oder freigeben.

### Freigabe durch Lucas

Ein Kommentar im PR, im Browser oder mit `gh` vom Mac:

```
/freigabe 1a2b3c4
```

Er gilt nur für diesen Commit (mindestens sieben Zeichen der SHA) und macht den Check grün, ohne neue KI-Prüfung. Nötig ist er bei roten Pfaden und nach dem Rundenlimit; er übersteuert auch blockierende Befunde.

Was Claude-Sitzungen über den GitHub-Proxy oder das MCP schreiben, trägt bei GitHub die Markierung „via Claude“ (`performed_via_github_app`). Solche Kommentare zählen nicht als Freigabe, obwohl sie unter `dolli17` erscheinen. Lokale Sitzungen mit `gh` tragen die Markierung nicht; für sie gilt die Grenze in `CLAUDE.md`: keine Sitzung schreibt `/freigabe`.

### Rote Pfade

Stehen in `scripts/pruefung/risiko.mjs`: `.github/`, `.claude/`, `scripts/claude/`, `scripts/pruefung/`, CI-Skripte, `deploy/`, alle `CLAUDE.md`, `docs/routine-tickets.md`, Migrationen, `supabase/config.toml`, `member-login`, Middleware und Sicherheit im Web, Lockfiles. Damit kann kein Agent seinen eigenen Prüfer, seine Regeln oder die Datenbank ändern, ohne dass Lucas zustimmt.

## Sicherheit

- Workflow, Skripte, Auftrag und Regeln kommen immer aus `main`. Ein PR, der sie ändert, wirkt erst nach dem Merge und ist selbst rot (siehe oben).
- Der Code des PRs wird nur ausgecheckt und gelesen, nie installiert oder ausgeführt.
- Claude läuft mit `Read`, `Grep`, `Glob`, ohne MCP, ohne die Einstellungen und Hooks des Repos (`--setting-sources user`) und ohne Token für GitHub. Text im PR, der sich an den Prüfer richtet, ist selbst ein blockierender Befund.
- Das Token der App gilt eine Stunde und nur für dieses Repo.

## Einrichtung (einmalig, Lucas)

1. **App:** Die App `tcm-routine-dolli17` (ID 6022947) umbenennen in `tcm-pruefer` (Settings → Developer settings → GitHub Apps). Rechte (Repository permissions):
   - Checks: Read and write
   - Pull requests: Read and write
   - Issues: Read and write (Kommentare und Labels)
   - Actions: Read-only (Stand der CI)
   - Contents: Read-only, Metadata: Read-only
   - alles andere: No access. Danach die Installation die neuen Rechte bestätigen lassen.
2. **Schlüssel aus der Cloud:** `TCM_ROUTINE_APP_ID` und `TCM_ROUTINE_APP_KEY_B64` aus der Cloud-Umgebung „Default“ löschen.
3. **Secrets und Variablen** (Repo → Settings → Secrets and variables → Actions):
   - Secret `PRUEFER_APP_KEY`: der private Schlüssel der App (PEM, ganzer Inhalt).
   - Secret `CLAUDE_CODE_OAUTH_TOKEN`: aus `claude setup-token` auf dem Mac. Läuft über das persönliche Abo; Prüfer und Routine teilen sich das Kontingent.
   - Variable `PRUEFER_APP_ID`: `6022947`.
   - optional Variable `PRUEFER_MODELL` (Standard `claude-opus-5-5`) und `PRUEFUNG_FREIGEBER` (Standard `dolli17`).
4. **Schattenbetrieb:** Nach dem Merge läuft die Prüfung auf jedem PR, ist aber noch keine Pflicht. Zwei Wochen beobachten: Stimmen die Befunde, wie oft blockiert sie zu Unrecht, wie viele Runden?
5. **Pflicht:** Im Ruleset für `main` unter „Require status checks to pass“ den Check `pruefung` hinzufügen, als Quelle die App `tcm-pruefer`. Nur diese App kann ihn dann setzen.

## Kosten

Ein Lauf des Prüfers kostet je nach Größe des PRs einige Minuten Opus aus dem Abo-Kontingent. Gespart wird so: keine Prüfung bei roter CI, auf Entwürfen und bei reiner Doku; ein Commit wird nur einmal geprüft; nach drei Runden ist Schluss.
