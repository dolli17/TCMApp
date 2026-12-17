# TCM App – Vereins-App des TC Muckensturm

Eigene Vereins-App für iOS, Android und Web (Ablösung von eBuSy) für rund 300 Mitglieder und 8 Sandplätze.

## Module

| Modul | Inhalt |
|---|---|
| Mitglieder & Familie | Personen, Mitgliedschaften, Eltern-Vertretung, Zahler-Beziehungen, Rollen, Online-Antrag & Onboarding |
| Freiplatzbuchung | 8 Plätze, 60-Minuten-Buchungen zur vollen/halben Stunde, offene Spiele mit LK-/Geschlechtsfilter, Sperrungen & Serien |
| Getränkeabrechnung | Self-Service in der App und am Kiosk-Tablet (`/kiosk`), automatischer Monatsabschluss |
| Beiträge & SEPA | Beitragsarten/-staffeln, Beitragsgemeinschaften, Mandate, Einzüge, `pain.008`-Bankdatei, Rückgaben |
| Veranstaltungen & Arbeitsdienst | Feste, Termine, Arbeitseinsätze mit Warteliste, Soll-/Ist-Stunden und Jahresabrechnung |
| Einstellungen & Ideen | Alle Regelwerte im Admin-Dashboard änderbar; Ideen-Voting & Fehlermeldungen |

## Architektur & Grundprinzipien

- **Backend:** Supabase (Postgres, Auth, RLS, RPCs, Edge Functions, Storage, `pg_cron`)
- **Mobile:** native Apps – iOS (Swift/SwiftUI, WidgetKit, APNs), Android (Kotlin/Compose, Glance, FCM)
- **Web:** Next.js (App Router) – Mitglieder-Web, Verwaltung (`/admin`), Kiosk (`/kiosk`)
- **Tests:** pgTAP (Datenbank), Vitest (`@tcm/core`, `@tcm/ui`), Deno (Edge Functions), Playwright (E2E), XCTest / JUnit+Robolectric

### Struktur

```
apps/web         Next.js – Mitglieder-Web, Verwaltung, Kiosk
apps/ios         Swift/SwiftUI – iOS-App + Widgets
apps/android     Kotlin/Compose – Android-App + Widgets
packages/core    Geschäftslogik, Zod-Schemas, database.types.ts, Golden Files
packages/ui      Design-Tokens (CSS für Web, Swift/Kotlin für die Apps), Logo
supabase/        Migrationen, RLS-Policies, RPCs, Edge Functions, pgTAP-Tests
tools/import     eBuSy-Import für den Cutover
docs/            Begriffe, Design-System, App-API-Vertrag, PR-Prüfung, Go-Live
```

### Drei tragende Regeln

1. **Geschäftsregeln liegen in der Datenbank:** Clients schreiben in keine Tabelle direkt; alle Aktionen laufen über `security definer`-RPCs mit Rechteprüfung (`private.handelnde_person()`, `private.betroffene_person()` über den Header `x-tcm-person`). Doppelbuchungen verhindert ein GiST-Ausschluss-Constraint auf `belegungen`.
2. **Geldweg je Zahler:** Forderungen (`forderungen`) haben keinen gespeicherten Stand – er ergibt sich aus unveränderlichen `zahlungen`, `lastschriften`/`einzuege` und `rueckgaben`. Eingezogen wird gesammelt je Zahler (Eltern zahlen für ihre Kinder über ihr eigenes Mandat); die Bankdatei (`pain.008`) wird im Onlinebanking hochgeladen.
3. **Rollen:** **Vorstand** und **App Admin** haben volle Rechte; **Platzwart** verwaltet Plätze, Sperrungen und Serien; Mitglieder verwalten eigene Daten, Buchungen und ggf. vertretene Kinder.

## Entwicklung

```bash
corepack enable pnpm
pnpm install
cp .env.example .env      # ausfüllen
pnpm db:reset             # Schema + synthetischer Testbestand
pnpm verify               # Typecheck, Lint, Vitest, pgTAP
pnpm test:functions       # Edge Functions unter Deno
pnpm dev                  # Web-App (localhost:3000)
```

Die nativen Apps bauen unabhängig von pnpm (siehe [`apps/ios/README.md`](apps/ios/README.md) und [`apps/android/README.md`](apps/android/README.md)).

## Betrieb & Datenschutz

Das Web läuft als Docker-Container hinter Traefik auf `201.58.234.135`: Dev unter `https://dev.tennisclub-muckensturm.de` (Auto-Deploy bei Merge auf `main`), Prod später unter `https://app.tennisclub-muckensturm.de` (Merge auf `production` nach Freigabe). Einrichtung, Branches und Releases stehen in [`CONTRIBUTING.md`](CONTRIBUTING.md), offene Schritte bis zum Produktivgang in [`docs/goLive.md`](docs/goLive.md).

Während der Entwicklung enthält die Datenbank ausschließlich **synthetische Daten**. Zugangsdaten gehören nur in `.env` bzw. Supabase Vault – niemals ins Repo. Vor Produktivgang sind Verzeichnis von Verarbeitungstätigkeiten und AV-Verträge (Supabase EU, Brevo) erforderlich.
