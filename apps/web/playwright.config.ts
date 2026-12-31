import { readFileSync } from "node:fs";
import { join } from "node:path";
import { defineConfig, devices } from "@playwright/test";
import { pruefeLokaleUmgebung } from "./e2e/nur-lokal";

/**
 * Die Tests laufen gegen die echte Anwendung mit echter Datenbank. Der Bestand
 * ist synthetisch, deshalb ist das unbedenklich - und aussagekraeftiger als
 * jedes Mocking, weil RLS und die Regeln in den RPCs mitgetestet werden.
 *
 * WICHTIG: gegen einen Produktionsbuild starten, nicht gegen "next dev":
 *
 *   pnpm --filter @tcm/web build && pnpm --filter @tcm/web start
 *   pnpm e2e
 *
 * Der Entwicklungsserver uebersetzt jede Route beim ersten Aufruf neu. Auf
 * einem ausgelasteten Rechner dauert das zehn Sekunden und mehr, und die Tests
 * laufen reihenweise in ihren Zeitgrenzen - ohne dass etwas kaputt waere.
 * Derselbe Durchlauf: acht Minuten mit sechs Fehlschlaegen gegen den
 * Entwicklungsserver, zwei Minuten ohne einen einzigen gegen den Build.
 */

/**
 * .env.local einlesen.
 *
 * Next.js macht das von sich aus, Playwright nicht - ohne diesen Schritt
 * stuenden die Adresse des Stacks und DEV_PASSWORD nur dann bereit, wenn
 * jemand sie von Hand in die Shell exportiert. Vorhandene Umgebungsvariablen haben
 * Vorrang, damit CI und ein abweichender Lauf sie ueberschreiben koennen.
 */
function ladeEnvDatei(pfad: string): void {
  let inhalt: string;
  try {
    inhalt = readFileSync(pfad, "utf8");
  } catch {
    return; // Datei fehlt - dann kommen die Werte eben aus der Umgebung.
  }

  for (const zeile of inhalt.split("\n")) {
    const treffer = /^\s*([A-Z0-9_]+)\s*=\s*(.*)$/.exec(zeile);
    const name = treffer?.[1];
    const roh = treffer?.[2];
    if (!name || roh === undefined) continue;
    if (process.env[name] !== undefined) continue;
    process.env[name] = roh.trim().replace(/^["']|["']$/g, "");
  }
}

// Playwright laedt diese Datei als CommonJS, import.meta gibt es hier nicht.
// Beide Pfade, damit der Aufruf aus apps/web und aus dem Wurzelverzeichnis
// gleichermassen funktioniert.
ladeEnvDatei(join(process.cwd(), ".env.local"));
ladeEnvDatei(join(process.cwd(), "apps", "web", ".env.local"));

// Vor jedem globalSetup: nie gegen Dev oder Prod (siehe e2e/nur-lokal.ts).
pruefeLokaleUmgebung();

export default defineConfig({
  testDir: "./e2e",
  // Räumt die Testanträge weg – vorher wie nachher. Sie zählen auf die Sperren
  // des öffentlichen Formulars; ohne das Aufräumen davor beginnt ein Lauf
  // womöglich schon am Limit.
  // Danach die Edge Functions: ohne member-login kein Anlegen (O18). Ihr
  // Setup gibt einen Teardown zurück, der ein selbst gestartetes
  // "supabase functions serve" wieder beendet.
  // Dann der Bestand des Seeds: keine Buchungen und Sperrungen aus früheren
  // Läufen, Rollen und Einstellungen wie im Seed, eine feste fremde Buchung (T3).
  // Zuletzt das Onboarding-Konto des Seeds (nora@) in seinen Ausgangszustand,
  // egal was ein früherer Lauf oder die App damit tat.
  globalSetup: [
    "./e2e/aufraeumen.ts",
    "./e2e/edge-functions.ts",
    "./e2e/testbestand-zuruecksetzen.ts",
    "./e2e/onboarding-zuruecksetzen.ts",
  ],
  globalTeardown: "./e2e/aufraeumen.ts",
  fullyParallel: false, // die Tests buchen echte Plaetze und wuerden sich sonst behindern
  workers: 1,
  // In der CI bekommt ein gescheiterter Test einen zweiten Versuch. Besteht er
  // dann, ist der Lauf grün, der Test aber "flaky": scripts/e2e-flaky.mjs
  // meldet ihn als Warnung, damit wackelnde Tests sichtbar bleiben (TCM-47).
  // Ein echter Fehler scheitert zweimal und bleibt rot. Lokal kein Wiederholen.
  retries: process.env.CI ? 1 : 0,
  timeout: 45_000,
  // In der CI zusätzlich der HTML-Bericht, den der e2e-Job als Artefakt hochlädt,
  // und das Ergebnis als JSON für die Meldung wackelnder Tests.
  reporter: process.env.CI
    ? [["list"], ["html", { open: "never" }], ["json", { outputFile: "playwright-report/ergebnis.json" }]]
    : [["list"]],
  use: {
    baseURL: process.env.E2E_BASE_URL ?? "http://localhost:3000",
    locale: "de-DE",
    timezoneId: "Europe/Berlin",
    // Die Aufzeichnung kostet Laufzeit, und auf den e2e-Job wartet in der CI jeder PR. Dort läuft sie erst beim zweiten
    // Versuch mit: Ein echter Fehler scheitert auch da und hat dann den vollen Trace.
    trace: process.env.CI ? "on-first-retry" : "retain-on-failure",
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
});
