# Go-Live: Prod- und Dev-Umgebung

Stand: 15.12.2026 · Status: **Dev läuft über den Deploy-Workflow auf dem neuen Server unter `dev.`, Prod gibt es noch nicht.** Der Text unten ist der Plan vom 11.10.2026; was davon erledigt ist, steht jeweils dabei.

## Kontext
Heute gibt es nur **ein** Cloud-Projekt (`xvjqqjiweogtfpfgeoqz`, Free). Dorthin zeigen Web und die nativen Apps (Dev-Konfiguration und TestFlight-Build). (`scripts/e2e.sh` zeigte bis 20.10.2026 ebenfalls dorthin; seitdem läuft E2E nur noch lokal.) Daneben gibt es nur den lokalen Stack.

Für den Rollout an den ganzen Verein soll Prod geschützt sein. Entwickeln und Testen passiert in Dev und lokal, und nach Prod geht nur, was bewusst freigegeben wurde.

**Entschieden:**
- Prod wird ein **neues** Supabase-Projekt (Pro).
- Das heutige Projekt wird **Dev** (Free, Tester behalten ihre Konten).
- `main` = Dev, Branch `production` = Prod. Ein Merge auf `production` ist das Release (nach Freigabe), der Tag `vX.Y.Z` entsteht automatisch. Ablauf: `CONTRIBUTING.md` (13.10.2026, ersetzt „Git-Tag = Prod-Release“).
- Für iOS gibt es eine eigene App **„TCM Dev“**.

## Zielbild

| | Lokal | Dev | Prod |
|---|---|---|---|
| Supabase | `supabase start` | `xvjqqjiweogtfpfgeoqz` (Free-Org) | neues Projekt, Pro-Org „TC Muckensturm“, Region Frankfurt |
| Daten | `seed.sql` | Testkonten + Seed-artige Daten | nur echte Vereinsdaten (eBuSy-Import), **nie Seed** |
| Web | localhost:3000 | `dev.tennisclub-muckensturm.de` (Container `tcm-web-dev`) | `app.tennisclub-muckensturm.de` (Container `tcm-web-prod`) |
| iOS | Simulator / Personal Team | „TCM Dev“ `de.tcmuckensturm.app.dev`, Scheme `tcmdev`, TestFlight | „TCM“ `de.tcmuckensturm.app`, TestFlight → App Store |
| Mail | Mailpit | Brevo, Absender `dev-noreply@…`, Betreff „[DEV]“ | Brevo, `noreply@…` |
| Deploy | — | Actions bei Merge auf `main` | Actions bei Merge auf `production`, nach Freigabe |

**Warum drei Stufen (lokal, Dev, Prod):** Lokal ist die Werkbank. Dort darf `db reset` alles löschen, dort laufen pgTAP und E2E, und neue Migrationen werden dort zuerst ausprobiert. Dev ist der gemeinsame Probelauf mit den Testern; deren Konten und Daten bleiben bestehen. Prod ist der Verein.

Grundregeln:
- Keine echten Personendaten in Dev oder lokal (DSGVO).
- Keine Seed- oder Testdaten in Prod.
- Schema-Änderungen nur per Migration. Kein MCP-`apply_migration` und kein Dashboard-SQL gegen Prod.

## Schritte

### 1. Dev-Projekt in Ordnung bringen (heutiges Projekt)
- **Migrationshistorie reparieren:** Die Cloud kennt andere Versionsnummern als die Dateien. Mit `supabase migration repair` die Historie an die 58 Dateien angleichen, prüfen mit `supabase migration list`. Danach läuft auch Dev über `supabase db push`, genau wie Prod.
- **Kennzeichnung:** Projekt im Dashboard in „TCMApp **Dev**“ umbenennen. `.mcp.json` und `supabase link` zeigen nur auf Dev.
- **Auth:** Redirect-URLs und Site-URL auf `https://dev.tennisclub-muckensturm.de` stellen. `tcmdev://passwort-setzen` gehört **nicht** in die Redirect-URLs und muss raus, falls es dort steht: Jede andere App kann das Schema anmelden und bekäme den Link mit Token. Die Apps nehmen Passwort-Links nur noch als Universal Link bzw. App Link an.
- **Selbstregistrierung aus (S1):** Dashboard → Authentication → Sign In / Providers → „Allow new users to sign up“ ausschalten. Sonst kann sich jemand mit der Adresse eines künftigen Mitglieds registrieren, und `loginAnlegen` übernimmt dieses Konto beim Anlegen. Lokal steht `enable_signup = false` unter `[auth]` in `supabase/config.toml`, die Cloud übernimmt das nicht von selbst. Den Provider „Email“ **nicht** abschalten, ebenso wenig `[auth.email] enable_signup`: Das sperrt alle Passwort-Anmeldungen (`email_provider_disabled`). Prüfen: `POST /auth/v1/signup` mit dem Publishable Key antwortet mit `signup_disabled`. *Dev: am 21.10.2026 ausgeschaltet.*
- **Edge-Secrets:** `SITE_URL`, `MAIL_FROM=TC Muckensturm <dev-noreply@…>`, einen eigenen Brevo-API-Schlüssel für Dev (`BREVO_API_KEY`). Ohne ihn nimmt das Antragsformular keine Anträge mehr an, weil die Bestätigungsmail nicht rausgeht (S22, Edge Function `mitgliedsantrag`). *Dev: `BREVO_API_KEY` am 07.12.2026 gesetzt.*
- **Mail über Brevo (seit 07.12.2026, vorher Resend):** Ein Brevo-Konto (Login `info@…`) für Dev und Prod; die Domain ist dort authentifiziert (DKIM `brevo1`/`brevo2._domainkey`, DMARC), die Absender `dev-noreply@` und `noreply@` sind angelegt. Je Umgebung ein eigener API-Schlüssel (nur „Transaktions-E-Mails“) für die Edge Functions und ein eigener SMTP-Schlüssel für Auth. Die IP-Sperre für API- und SMTP-Schlüssel muss aus bleiben: weder Edge Functions noch Auth haben feste Adressen. Dev und Prod teilen sich das Tageskontingent des Kontos (kostenlos 300 Mails).
- **Auth-SMTP:** Host `smtp-relay.brevo.com`, Port 587, Benutzer ist der SMTP-Login aus Brevo (Einstellungen → SMTP & API), Passwort der SMTP-Schlüssel der Umgebung, Absender `dev-noreply@…` bzw. `noreply@…`.
- **Cloud-Mailvorlagen auf token_hash umstellen, danach Fragment-Zweig in App und Web entfernen (S20).** Dashboard → Authentication → Email Templates: „Invite user“ und „Reset password“ mit dem Text aus `supabase/templates/einladung.html` bzw. `passwort.html` (Link `{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=…`). App und Web nehmen seit PR #53 beide Formen an, die Reihenfolge von Vorlage und App-Build ist also egal. Erst wenn Dev **und** Prod umgestellt sind und keine alten Links mehr gelten (24 Stunden), den `#access_token`-Zweig in den nativen Apps (`apps/ios/TCMuckensturm/App/Passwortlink.swift`, `apps/android/…/start/Passwortlink.kt`) und in `apps/web/src/app/passwort-setzen/page.tsx` gemeinsam entfernen.

### 2. Konfiguration als Code
- In `supabase/config.toml` Abschnitte `[remotes.dev]` und `[remotes.prod]` mit `project_id` anlegen, dazu jeweils `site_url` und `additional_redirect_urls`.
- Auth-Einstellungen per `supabase config push` übertragen: `otp_expiry` 86400, `enable_signup` false (nur unter `[auth]`, siehe S1), Vorlagen, SMTP über `env(...)`. Damit ist die Abweichung aus O24 behoben, und beide Projekte sind gleich eingestellt.
- **Rate-Limits nicht mitschieben:** `[auth.rate_limit]` in `config.toml` gilt nur für den lokalen Stack. Für die E2E-Suite ist es stark angehoben (Anmeldungen und OTP-Prüfungen 1000 je 5 min, Mails 100/h, T2). Für Dev und Prod in `[remotes.dev.auth.rate_limit]` bzw. `[remotes.prod.auth.rate_limit]` mit den Supabase-Vorgaben oder strenger überschreiben: `sign_in_sign_ups` 30, `token_verifications` 30, `token_refresh` 150. `email_sent` richtet sich nach dem SMTP-Kontingent, mit eigenem SMTP gibt Supabase 30/h vor. Wo `config push` die Remotes nicht abdeckt, die Werte im Dashboard setzen. Nach jedem `config push` im Dashboard gegenprüfen, dass Dev und Prod nicht die lokalen Werte bekommen haben.
- Vor der ersten Nutzung gegen Dev prüfen, welche Felder `config push` tatsächlich überträgt. Was es nicht kann, kommt als Liste in die Runbook-Datei.
- **Neu: `supabase/env/README.md`** beschreibt die einmalige Einrichtung pro Umgebung:
  - Vault-Einträge `funktionen_url` und `dienst_schluessel` für den Versand von Mails und Pushes (die Zeitgeber stehen seit dem Umbau, Paket 8, in der Migration; ohne die Einträge tun sie nichts). Die alten Einträge der Snippets (`notification_mails_*`, `notification_pushes_*`) danach löschen;
    - **Lokal von Hand anstoßen:** Im lokalen Stack fehlen beide Einträge, der Zeitgeber tut dort nichts. Den Versand löst man mit dem lokalen Dienstschlüssel aus: `curl -X POST http://127.0.0.1:54321/functions/v1/notification-mails -H "Authorization: Bearer $SERVICE_ROLE_KEY"`, ebenso `notification-pushes`. Den Schlüssel nennt `pnpm exec supabase status -o env` (`SERVICE_ROLE_KEY`). Ohne `BREVO_API_KEY` ist das ein Trockenlauf: Die Function holt ab und hakt ab, zeigt die Mails in der Antwort und verschickt nichts, auch nicht an Mailpit (dort landet lokal nur die Bestätigung zum Mitgliedsantrag). Ohne `PUSH_AKTIV=true` gilt dasselbe für Push. Abgehakt bleibt abgehakt; einen zweiten Versuch mit denselben Nachrichten gibt es erst nach `pnpm db:reset`;
  - `net` nie unter `api.schemas` freigeben: `anon` und `authenticated` dürfen `net.http_request_queue` und `net._http_response` lesen (Standardrechte von Supabase, die Tabellen gehören `supabase_admin`), und dort steht kurz der Dienstschlüssel. Eine Migration kann diese Rechte nicht entziehen (Umbau Paket 8);
  - Vault-Eintrag `iban_encryption_key`;
  - SEPA-Gläubigerdaten;
  - Kiosk-Gerät;
  - Secrets.

### 3. Prod-Projekt anlegen
- Neue Organisation „TC Muckensturm“ im Pro-Plan, Projekt `tcm-prod` in Frankfurt (eu-central-1). Starkes DB-Passwort in den Passwortmanager.
- Schema über `supabase link --project-ref <prod>` und `supabase db push` einspielen. **Kein** `db reset`, **kein** Seed.
- Den Vault-Eintrag `iban_encryption_key` erzeugen. Den Schlüssel **zusätzlich im Passwortmanager sichern**: ohne ihn sind IBANs auch aus einem Backup nicht lesbar.
- **Schlüssel:** nur neue `sb_publishable_…`/`sb_secret_…`, Legacy-JWT-Keys deaktivieren. Damit ist O1 für Prod erledigt; Dev bekommt ebenfalls neue Keys.
- **Auth:** SMTP über Brevo mit eigenem Prod-SMTP-Schlüssel (siehe Schritt 1), Signup aus („Allow new users to sign up“ im Dashboard, siehe S1 unter Schritt 1), Leaked-Password-Schutz an (Pro), Redirect-URL nur `https://app…/passwort-setzen`, **nicht** `tcm://passwort-setzen` (siehe Schritt 1). Mailvorlagen gleich mit token_hash anlegen (siehe Schritt 1).
- **Edge Functions** `member-login`, `mitgliedsantrag`, `notification-mails` und `notification-pushes` deployen. Die Secrets setzen (`SITE_URL`, `MAIL_FROM`, `BREVO_API_KEY` – ohne ihn nimmt das Antragsformular nichts an, S22), bei Push mit `PUSH_AKTIV=true`, sobald der APNs-Key da ist (O5).
- Zeitpläne und Vault-Einträge per Snippet einrichten, dann SEPA-Gläubigerdaten und Kiosk-Gerät.
- **Erstes Admin-Konto** (Vorstand) per Einladung anlegen.
- **Backups:** Pro-Tagesbackups (7 Tage). Zusätzlich ein nächtlicher `pg_dump` auf den Server per Cron und Root-Skript `deploy/db/sicherung.sh`, verschlüsselt, mit 30 Tagen Aufbewahrung. Einmal eine Wiederherstellung in ein Wegwerf-Projekt testen.
- AV-Vertrag (DPA) mit Supabase und Brevo abschließen (README).

### 4. Web: zwei Container auf dem Server
- **Erledigt (13.10.2026):** `deploy/web/server-deploy.sh` (auf dem Server `/usr/local/bin/tcm-deploy`) baut einen Commit je Umgebung, aufgerufen vom Workflow „Deploy“; `deploy.sh dev|prod [ref]` bleibt als Notfall-Weg.
- **Erledigt (15.12.2026, TCM-110):** Dev und Prod bekommen einen gemeinsamen neuen Server (Hostinger KVM2, 201.58.234.135), eingerichtet mit `deploy/server/einrichten.sh` (`CONTRIBUTING.md`, „Server“). Dev liegt dort unter `/docker/tcm-web-dev` und läuft unter `dev.`. Router, Container und Abbild tragen die Umgebung im Namen, der Router `TEST_DOMAIN` ist entfernt. Prod bekommt sein Verzeichnis mit `einrichten.sh prod`.
- **Offen:** das Band „TESTUMGEBUNG“ mit `noindex` (Build-Arg unten) und das Abschalten des alten Servers (Umstellung unten). Die übrigen Punkte bleiben zur Nachvollziehbarkeit stehen.
- **`deploy/web/deploy.sh`:**
  - Neuer Aufruf `deploy.sh dev|prod [tag]`.
  - **dev** baut `origin/main` nach `/docker/tcm-web-dev`.
  - **prod** verlangt einen existierenden Tag `v*`, baut genau diesen nach `/docker/tcm-web-prod` und fragt zur Sicherheit „prod eintippen“.
  - Je Umgebung eigenes `src/`, eigene `.env`, eigener `--project-name` und eigenes Image-Tag (`tcm-web:dev`/`tcm-web:prod`).
- **`deploy/web/docker-compose.yml`:**
  - Router-Namen und `container_name` aus `${UMGEBUNG}` ableiten, damit sich Dev und Prod in Traefik nicht überschneiden.
  - Den bisherigen `TEST_DOMAIN`-Router entfernen.
- **Neues Build-Arg `NEXT_PUBLIC_UMGEBUNG`** (Dockerfile und Compose):
  - In Dev ein gut sichtbares Band „TESTUMGEBUNG“ oben im Layout (`apps/web/src/app/layout.tsx`, kleine Komponente).
  - In Dev `robots: noindex`.
- **DNS bei IONOS:** `dev` als A- und AAAA-Eintrag auf den Server.
- **Umstellung:** Auf dem alten Server (187.124.4.243) läuft unter `app.` noch der Stand vom Tag des Umzugs; er bekommt keine Deploys mehr. Sind die Tester auf `dev.` umgestellt, wird der alte Container abgeschaltet. `app.` zeigt erst auf den neuen Server, wenn Prod fertig ist.

### 5. Apps: Dev-App und Prod-App
Die Expo-App ist abgelöst (10.11.2026). Die nativen Apps haben Dev und Prod schon als eigene Konfigurationen: iOS `Konfiguration/Dev.xcconfig` und `Prod.xcconfig` (Bundle-ID `de.tcmuckensturm.app.dev` bzw. `de.tcmuckensturm.app`, Schema `tcmdev` bzw. `tcm`), Android die Varianten `dev` und `prod` in `apps/android/app/build.gradle.kts`.
- **Prod-Werte eintragen:** Supabase-URL, Publishable Key und `SITE_URL` von Prod in `Prod.xcconfig` bzw. die Android-Variante `prod`. Bis dahin baut `apps/ios/scripts/testflight.sh` die Prod-App gegen Dev (`Konfiguration/TestFlight.xcconfig`).
- **App Store Connect:** zweite App „TCM Dev“ anlegen (neue Bundle-ID; Push-Capability und APNs-Key gelten für beide). Die Tester kommen in deren interne TestFlight-Gruppe. Die echte App bekommt später die Mitglieder.
- **Vorsicht:** Bisherige TestFlight-Builds der Prod-App zeigen auf das heutige Projekt, also nach der Umstellung auf **Dev**. Für den Rollout braucht es einen neuen Build gegen Prod.
- **Migrationen bleiben rückwärtskompatibel:** Alte App-Versionen sprechen weiter mit Prod. Erst erweitern, später aufräumen.

### 6. Lokal und Schutz vor Verwechslung
- **`scripts/e2e.sh`** lädt nicht mehr die Cloud-`.env`, sondern immer den lokalen Stack. E2E läuft nie gegen Dev oder Prod. **Erledigt (20.10.2026):** zusätzlich bricht `apps/web/playwright.config.ts` vor dem ersten Test ab, wenn eine Adresse nicht lokal ist.
- **Env-Dateien:** Die Root-`.env` zeigt auf Dev. Es gibt **keine** Prod-Schlüssel auf dem Mac außer im Passwortmanager. `.env.example` bekommt Platzhalter statt der echten Ref.
- **Prod-Datenbank** nur über ein neues Skript `scripts/prod-migrate.sh <tag>`:
  - prüft, ob der Tag existiert und der Arbeitsbaum sauber ist;
  - zeigt `supabase migration list` und die ausstehenden Migrationen;
  - verlangt „prod eintippen“;
  - führt dann `db push` aus und linkt danach zurück auf Dev.
- **Server-Agent `claude-rc`:** abgeschaltet (13.10.2026), sein Deploy-Key wird entfernt. Deployt wird nur noch über GitHub Actions mit einem Schlüssel, der auf dem Server ausschließlich `tcm-deploy` aufrufen darf.

### 7. Release-Ablauf
**Ersetzt durch `CONTRIBUTING.md` (13.10.2026):** PR `main` → `production`, Freigabe im Environment, dann automatisch Migrationen, Functions, Web, Tag. Der folgende ursprüngliche Plan bleibt nur zur Nachvollziehbarkeit stehen; `scripts/prod-migrate.sh` entfällt.
1. Entwickeln lokal (`db reset`, `pnpm verify`, E2E).
2. Push auf `main`, dann `deploy.sh dev` und Migrationen per `supabase db push` auf Dev; Tester prüfen dort.
3. Freigabe: `git tag v1.x.y && git push --tags`.
4. Dann nach Prod:
   1. `scripts/prod-migrate.sh v1.x.y` (Migrationen);
   2. `supabase functions deploy` gegen Prod, falls Functions geändert wurden;
   3. `deploy.sh prod v1.x.y`;
   4. bei App-Änderungen neue Builds der nativen Apps (`apps/ios`, `apps/android`) über TestFlight bzw. die Play Console.
5. **Rückweg:**
   - Web: `deploy.sh prod <vorheriger Tag>`.
   - Datenbank: neue Gegen-Migration oder Wiederherstellung aus Backup bzw. PITR (PITR kostet extra; vorerst Tagesbackup plus eigener Dump).

### 8. Optional später
- ~~GitHub Actions~~: erledigt, siehe `.github/workflows/` und `CONTRIBUTING.md`.
- Uptime-Prüfung für `app.` (z. B. UptimeRobot) und Mail an dich.

### 9. Go-Live-Reihenfolge
1. Schritte 1, 2, 6: Dev sauber, Absicherungen, Tests grün.
2. Schritt 4: Web als Dev auf `dev.` umziehen, Tester-Links umstellen. Einladungen und Mails nennen dann `dev.`.
3. Schritt 5: Dev-App in TestFlight, Tester wechseln.
4. Schritt 3: Prod aufsetzen, Leerlauf-Probe mit einem Admin.
5. Restliche Tickets in Linear (Team `TCM`) abarbeiten, dann eBuSy-Import nach Prod (TCM-22, früher O17).
6. `app.` zeigt auf Prod, Prod-App in TestFlight bzw. App Store, Mitglieder einladen.

## Kritische Dateien
- **Neu:**
  - `scripts/prod-migrate.sh`
  - `deploy/db/sicherung.sh`
  - `supabase/env/README.md`
  - `docs/release-ablauf.md`
  - Komponente für das Dev-Band
- **Ändern:**
  - `deploy/web/deploy.sh`, `deploy/web/docker-compose.yml`, `apps/web/Dockerfile`
  - `apps/ios/Konfiguration/Prod.xcconfig`, `apps/android/app/build.gradle.kts`
  - `supabase/config.toml`
  - `scripts/e2e.sh`, `.env.example`
  - `apps/web/src/app/layout.tsx`
  - `README.md`, `apps/ios/README.md`, `apps/android/README.md`
- **Wiederverwenden:**
  - Snippets in `supabase/snippets/`
  - `public.ist_testadresse`
  - vorhandene `PFAD_KOPF`/Layout-Logik für das Band

## Was du selbst tun musst
- Supabase Pro-Org und Zahlungsmittel einrichten.
- In Prod beim Aufbau im Dashboard „Allow new users to sign up“ ausschalten (S1). Dev ist seit 21.10.2026 erledigt.
- DNS-Eintrag `dev` bei IONOS.
- Zweite App in App Store Connect anlegen; geht auch per API, wenn du mich lässt.
- Prod-Schlüssel in Brevo erzeugen (API und SMTP), den alten Resend-Schlüssel widerrufen.
- Passwortmanager-Einträge anlegen.
- AV-Verträge abschließen.

## Verifikation
- **Dev:** `supabase migration list` zeigt lokal und remote gleich. Ein `db push` ohne Änderungen meldet nichts zu tun.
- `deploy.sh dev` bringt `dev.` mit Band „TESTUMGEBUNG“ ans Laufen. `deploy.sh prod` ohne Tag bricht ab.
- **Einladung aus Dev:** Die Mail kommt von `dev-noreply@` mit „[DEV]“ und der Link zeigt auf `dev.`. Dasselbe in Prod zeigt auf `app.`.
- **Beide Apps** liegen auf dem iPhone. Ein Login in „TCM Dev“ mit einem Testkonto funktioniert, in „TCM“ nicht, weil es das Konto in Prod nicht gibt.
- **Prod-Probe:** Admin einladen, Passwort setzen, Platz buchen, Getränk buchen, Lastschrift-Entwurf mit Gläubigerdaten. Danach alles wieder löschen.
- **Backup:** Dump wiederherstellen in ein Wegwerf-Projekt, IBAN mit dem gesicherten Schlüssel entschlüsseln.
- Lokal `pnpm verify` und E2E grün, nachweislich gegen `127.0.0.1`.
