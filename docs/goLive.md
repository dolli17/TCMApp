# Go-Live-Checkliste (Dev & Prod)

Aktueller Stand: **Dev** läuft automatisiert über GitHub Actions auf `201.58.234.135` (`dev.tennisclub-muckensturm.de`, Supabase Free `xvjqqjiweogtfpfgeoqz`). **Prod** ist angelegt (Supabase, GitHub-Environment, Server), aber noch leer: Es gab keinen Release. Deploy- und Release-Ablauf stehen in [`CONTRIBUTING.md`](../CONTRIBUTING.md).

## Umgebungen im Überblick

| | Lokal | Dev | Prod |
|---|---|---|---|
| Supabase | `pnpm db:start` | `xvjqqjiweogtfpfgeoqz` (Free) | `fudlacdxypdzyzedbtsy` (Frankfurt `eu-central-1`, vor dem Start auf Pro) |
| Daten | `seed.sql` | synthetische Testdaten | echte Vereinsdaten, **nie Seed** |
| Web | `localhost:3000` | `dev.tennisclub-muckensturm.de` (`/docker/tcm-web-dev`) | `app.tennisclub-muckensturm.de` (`/docker/tcm-web-prod`) |
| iOS | `de.tcmuckensturm.app.lokal` | `de.tcmuckensturm.app.dev` („TCM Dev“) | `de.tcmuckensturm.app` („TC Muckensturm“) |
| Android | `de.tcmuckensturm.app.lokal` | `de.tcmuckensturm.app.dev` | `de.tcmuckensturm.app` |
| Mail | Mailpit | Brevo (`dev-noreply@…`, Betreff `[DEV]`) | Brevo (`noreply@…`) |

## Offene Schritte bis Prod

### 1. Supabase-Projekt `tcm-prod` aufsetzen
- [ ] Pro-Org „TC Muckensturm“ anlegen, Projekt in `eu-central-1` (Frankfurt), starkes DB-Passwort im Passwortmanager.
- [ ] Schema per `supabase db push` (über Deploy-Workflow bzw. Initial-Setup) einspielen – **kein** `db reset`, **kein** `seed.sql`.
- [ ] Nur neue API-Keys (`sb_publishable_…` / `sb_secret_…`) verwenden, Legacy-JWT-Keys deaktivieren. Die Edge Functions lesen die neuen Schlüssel von selbst (`SUPABASE_SECRET_KEYS`, `SUPABASE_PUBLISHABLE_KEYS` setzt Supabase), von Hand kommt `sb_publishable_…` in Web und Apps, `sb_secret_…` in den Vault.
- [ ] **Vault-Einträge anlegen:**
  - `iban_schluessel` legt die Migration beim ersten Deploy selbst an, **nicht von Hand anlegen oder ändern**. Danach **zwingend im Passwortmanager sichern** (ohne ihn sind IBANs aus Backups nicht lesbar): `select decrypted_secret from vault.decrypted_secrets where name = 'iban_schluessel';`
  - `funktionen_url` (`https://<ref>.supabase.co/functions/v1`) und `dienst_schluessel` (der `sb_secret_…`-Schlüssel) für die `pg_cron`-Zeitgeber von `notification-mails` und `notification-pushes`.
  - Sobald die Edge Functions deployt sind: Gegenprobe „Versand prüfen“ (unten). Fehlt ein Eintrag oder ist der Schlüssel falsch, geht **still** nichts hinaus.
- [ ] **Auth im Dashboard konfigurieren:**
  - „Allow new users to sign up“ **ausschalten** (nur `[auth] enable_signup = false`, **nicht** den Provider „Email“ und nicht `[auth.email] enable_signup` abschalten, sonst sind alle Passwort-Logins gesperrt!). Gegenprobe: `POST /auth/v1/signup` muss `signup_disabled` liefern.
  - Leaked-Password-Schutz einschalten (Pro).
  - Site-URL `https://app.tennisclub-muckensturm.de`, Redirect-URLs **nur** `https://app.tennisclub-muckensturm.de/passwort-setzen` – **keine** Custom-URL-Schemas (`tcm://`, `tcmdev://`).
  - E-Mail-Vorlagen („Invite user“, „Reset password“) aus `supabase/templates/einladung.html` und `passwort.html` (`token_hash`) hinterlegen.
  - **Rate-Limits prüfen:** Lokale Werte in `supabase/config.toml` sind für E2E stark gelockert und dürfen **nicht** nach Dev/Prod gepusht werden (Vorgaben: `sign_in_sign_ups` 30, `token_verifications` 30, `token_refresh` 150, `email_sent` 30/h).
- [ ] **Sicherheit:** Das Schema `net` darf **niemals** unter `api.schemas` freigegeben werden (dort liegt kurzzeitig der Dienstschlüssel in `net.http_request_queue`).
- [ ] **Erstes Konto mit vollen Rechten** anlegen (Anleitung unten). Vorher kommt niemand in die Verwaltung.
- [ ] **SEPA-Gläubigerdaten eintragen** (vor der ersten Einladung an Mitglieder): „Verwaltung › Einstellungen › Lastschrift & Bank“. Ohne Gläubiger-ID lässt sich kein Mandat erteilen, und jedes Mitglied bliebe im Onboarding hängen.
- [ ] **Thekengerät anlegen.**
- [ ] **Rechtstexte anlegen** (vor der ersten Einladung an Mitglieder): Satzung, Beitragsordnung und Datenschutz unter „Verwaltung › Einstellungen › Rechtstexte“. Ohne sie zeigen `/satzung` und `/beitragsordnung` eine 404, `/datenschutz` nur einen Entwurf mit Lücken, und das Onboarding fragt nach keiner Zustimmung.
- [ ] **Backups & Rechtliches:** Pro-Tagesbackups aktivieren + zusätzlichen verschlüsselten `pg_dump` (30 Tage) einrichten und Wiederherstellung inkl. IBAN-Entschlüsselung einmal testen. AV-Verträge (DPA) mit Supabase und Brevo abschließen.

### 2. Mail (Brevo) & Edge-Function-Secrets
- [ ] Eigenen Brevo-API-Schlüssel (Transaktions-E-Mails) und SMTP-Schlüssel für Prod anlegen (`smtp-relay.brevo.com:587`, IP-Sperre aus lassen, da Supabase keine festen IPs hat). Dev und Prod teilen sich das Tageskontingent (Free: 300 Mails/Tag).
- [ ] Edge-Secrets in Prod setzen: `SITE_URL`, `MAIL_FROM`, `BREVO_API_KEY` (ohne ihn lehnt `mitgliedsantrag` Anträge ab), `PUSH_AKTIV=true` + Push-Secrets (siehe unten).

### 3. Push-Benachrichtigungen (APNs & FCM)
`supabase/functions/notification-pushes` liefert direkt an APNs (HTTP/2, ES256-JWT) und FCM (HTTP v1, OAuth2). Fehlende Variablen überspringen still den jeweiligen Anbieter.

| Edge-Secret | Inhalt |
|---|---|
| `PUSH_AKTIV` | `true` (aktiviert den Versand für APNs und FCM) |
| `APNS_KEY_ID` | 10-stellige Key-ID des `.p8`-Schlüssels aus Apple Developer |
| `APNS_TEAM_ID` | `93Z2KKGMV7` |
| `APNS_PRIVATE_KEY` | Inhalt der `.p8`-Datei (mit echten Umbrüchen oder `\n`) |
| `APNS_BUNDLE_ID` | `de.tcmuckensturm.app` (bzw. `.dev`) |
| `APNS_UMGEBUNG` | `production` (auch für TestFlight-Builds auf Dev!) oder `sandbox` (Xcode-Debug) |
| `FCM_SERVICE_ACCOUNT` | Dienstkonto-JSON aus Firebase (`project_id`, `client_email`, `private_key`) |

- [ ] Apple Developer: APNs-Key (`.p8`) erzeugen, Push-Capability für die App-IDs aktivieren.
- [ ] Firebase-Projekt & Google Play Console einrichten, Dienstkonto-JSON als `FCM_SERVICE_ACCOUNT` hinterlegen.

### 4. Web, Server & Altserver
- [ ] Auf `201.58.234.135` die Prod-Umgebung per `deploy/server/einrichten.sh` (`prod`) anlegen und `/docker/tcm-web-prod/.env` befüllen (`APP_DOMAIN`, `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `ANDROID_APP_FINGERPRINTS`).
- [ ] Dev-Banner „TESTUMGEBUNG“ + `robots: noindex` über Build-Arg `NEXT_PUBLIC_UMGEBUNG` ergänzen.
- [ ] Nach Umstellung aller Tester auf `dev.` den alten Container auf `187.124.4.243` abschalten; DNS für `app.` erst zum Prod-Start auf `201.58.234.135` umstellen.
- [ ] Uptime-Monitoring für `app.` einrichten.

### 5. Native Apps & Cutover
- [ ] Prod-Supabase-Werte in `apps/ios/Konfiguration/Prod.xcconfig` und `apps/android/app/build.gradle.kts` (`prod`) eintragen; Release-Keystore für Android anlegen; SHA-Fingerprints in `ANDROID_APP_FINGERPRINTS` für `assetlinks.json` setzen.
- [ ] Zweite App „TCM Dev“ (`de.tcmuckensturm.app.dev`) in App Store Connect anlegen; Prod-App neu gegen Prod bauen und über TestFlight/App Store ausrollen.
- [ ] Nach Umstellung von Dev **und** Prod auf `token_hash`-Mailvorlagen (+24 h) den alten `#access_token`-Fragment-Zweig aus Web, iOS und Android entfernen.
- [ ] Vereinsdaten in Prod übernehmen, Rauchtest mit einem Vorstandskonto, danach Mitglieder einladen.

## Erstes Konto mit vollen Rechten (Prod)
Nach dem ersten Deploy, einmalig:

1. Supabase → „Authentication“ → „Users“ → „Add user“ → „Create new user“: E-Mail-Adresse und ein starkes Passwort eingeben, „Auto Confirm User“ anlassen.
2. Im SQL-Editor ausführen, mit derselben Adresse, dem echten Namen und dem echten Eintrittsdatum (Jahr-Monat-Tag; die Verwaltung kann es später nicht ändern). Die Rolle ist `vorstand` oder `app_admin`, beide haben volle Rechte:

   ```sql
   select private.erstes_verwaltungskonto('name@example.com', 'Vorname', 'Nachname', '2015-04-01', 'vorstand');
   ```

3. In der App anmelden. Das Onboarding entfällt vorerst: Es verlangt ein SEPA-Mandat, und das geht erst mit den Gläubigerdaten.
4. In der Verwaltung unter „Einstellungen“ Gläubigerdaten, Rechtstexte und die echten Preise („Beiträge & Preise“) eintragen. Erst danach in der eigenen Mitgliederakte Mitgliedsnummer („Stammdaten“) und Beitragsart („Beitrag“): In der Nacht darauf entsteht daraus die Forderung für das laufende Jahr.
5. Erst wenn Schritt 4 fertig ist, das Onboarding für dieses Konto wieder öffnen. Zurück kommt der eigene Name; kommt keine Zeile, stimmt die Adresse nicht.

   ```sql
   update public.personen set onboarding_abgeschlossen_am = null where email = 'name@example.com' returning vorname, nachname;
   ```

   Die App zeigt dann nur noch das Onboarding und fragt Stammdaten, Zustimmung und Mandat ab wie bei jedem Mitglied. Danach ist alles wie vorher, die vollen Rechte bleiben.

Sobald jemand volle Rechte hat, lehnt die Funktion ab. Alle weiteren Personen und Rollen laufen über die Verwaltung.

## Dev auf die neuen Schlüssel umstellen
Dev läuft mit den alten Schlüsseln weiter, bis sie abgeschaltet werden. Reihenfolge einhalten, sonst bleiben Mails und Pushes still aus:

1. Migration `20270101224500_versand_neuer_schluessel` und die Edge Functions sind deployt (macht der Merge nach `main`).
2. Im Vault den Wert von `dienst_schluessel` durch den `sb_secret_…`-Schlüssel ersetzen.
3. Gegenprobe „Versand prüfen“ (unten).
4. In `/docker/tcm-web-dev/.env` auf dem Server muss `NEXT_PUBLIC_SUPABASE_ANON_KEY` der `sb_publishable_…`-Schlüssel sein. Sonst ersetzen und das Web neu bauen (Actions → Deploy → „Run workflow“, Branch `main`, Umgebung `dev`); ein Neustart reicht nicht, der Schlüssel steckt im Build. Läuft der alte Container auf `187.124.4.243` noch, dort ebenso prüfen oder ihn vorher abschalten.
5. Erst danach die alten Schlüssel im Dashboard abschalten (lässt sich dort rückgängig machen).

## Versand prüfen (Dev und Prod)
Im SQL-Editor beide Functions anstoßen. Zurück kommen zwei Nummern; ist eine leer, fehlt ein Vault-Eintrag.

```sql
select private.versand_anstossen('notification-mails') as mails, private.versand_anstossen('notification-pushes') as pushes;
```

Ein paar Sekunden später die Antworten zu genau diesen Nummern ansehen. Beide müssen `status_code` 200 haben, bei einer falschen Adresse steht der Grund in `error_msg`.

```sql
select id, status_code, error_msg, content from net._http_response where id in (<mails>, <pushes>);
```

## Hinweis: Versand lokal testen
Im lokalen Stack fehlen die Vault-Einträge, daher ruft `pg_cron` die Versand-Functions nicht auf. Manuell auslösen (ohne `BREVO_API_KEY`/`PUSH_AKTIV=true` im Trockenlauf):

```bash
eval "$(pnpm exec supabase status -o env | grep '^SECRET_KEY=')"
curl -X POST http://127.0.0.1:54321/functions/v1/notification-mails -H "apikey: $SECRET_KEY"
curl -X POST http://127.0.0.1:54321/functions/v1/notification-pushes -H "apikey: $SECRET_KEY"
```
