#!/usr/bin/env node
/**
 * Fotos von Seiten des Webs zum Ansehen (docs/design/web.md, Abschnitt 7)
 *
 *   node apps/web/scripts/fotos.mjs --wer admin /admin/finanzen /admin/mitglieder
 *
 * Macht je Seite ein Foto bei 1280 und 390 px Breite, hell und dunkel, und
 * meldet Seiten, die seitlich über den Rand ragen. Läuft nur gegen den lokalen
 * Server (Standard http://localhost:3001, `next start -p 3001` nach dem Build).
 *
 * Optionen:
 *   --wer admin|vorstand|platzwart|mitglied|eltern|kind|kind_neu|neu|clara|kiosk|ohne
 *                                  Konto aus supabase/seed.sql (Standard mitglied),
 *                                  wie NUTZER in apps/web/e2e/hilfen.ts
 *   --breiten 1280,390                          Breiten in px
 *   --themen hell,dunkel                        Erscheinungsbild
 *   --aus <ordner>                              Ziel (Standard: fotos/ im Systemordner für Temporäres)
 *   --basis http://localhost:3001               Adresse des lokalen Servers
 */
/* global process, console, URL, document */
import { existsSync, mkdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "@playwright/test";

const hier = dirname(fileURLToPath(import.meta.url));
const envDatei = join(hier, "..", ".env.local");
if (existsSync(envDatei)) process.loadEnvFile(envDatei);

const args = process.argv.slice(2);
const optionen = { wer: "mitglied", breiten: "1280,390", themen: "hell,dunkel", aus: join(tmpdir(), "tcm-fotos"), basis: "http://localhost:3001" };
const pfade = [];
for (let i = 0; i < args.length; i++) {
  if (args[i].startsWith("--")) optionen[args[i].slice(2)] = args[++i];
  else pfade.push(args[i]);
}
if (pfade.length === 0) {
  console.error("Bitte mindestens einen Pfad angeben, etwa /admin/finanzen");
  process.exit(1);
}

const basis = new URL(optionen.basis);
if (!["localhost", "127.0.0.1"].includes(basis.hostname)) {
  console.error("Nur gegen den lokalen Server, nie gegen Dev oder Prod.");
  process.exit(1);
}

// Die Konten des Seeds (supabase/seed.sql), wie NUTZER in e2e/hilfen.ts.
const KONTEN = {
  admin: "admin@tcm.local",
  vorstand: "vorstand@tcm.local",
  platzwart: "platzwart@tcm.local",
  mitglied: "anna@tcm.local",
  eltern: "eltern@tcm.local",
  kind: "kai@tcm.local",
  kind_neu: "ida@tcm.local",
  neu: "nora@tcm.local",
  clara: "clara@tcm.local",
  kiosk: "theke@tcm.local",
};
const PASSWORT = process.env.DEV_PASSWORD || "tcm-lokal-2026";
const email = optionen.wer === "ohne" ? null : KONTEN[optionen.wer];
if (optionen.wer !== "ohne" && !email) {
  console.error(`Konto „${optionen.wer}“ gibt es nicht (${Object.keys(KONTEN).join(", ")}, ohne).`);
  process.exit(1);
}

mkdirSync(optionen.aus, { recursive: true });
const browser = await chromium.launch();
const ueberstand = [];

for (const thema of optionen.themen.split(",")) {
  for (const breite of optionen.breiten.split(",").map(Number)) {
    const kontext = await browser.newContext({
      viewport: { width: breite, height: 900 },
      colorScheme: thema === "dunkel" ? "dark" : "light",
    });
    await kontext.addCookies([{ name: "tcm-theme", value: thema, url: basis.origin }]);
    const seite = await kontext.newPage();
    if (email) {
      await seite.goto(new URL("/login", basis).href);
      await seite.getByLabel("E-Mail").fill(email);
      await seite.getByLabel("Passwort", { exact: true }).fill(PASSWORT);
      await seite.getByRole("button", { name: "Anmelden" }).click();
      await seite.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 60_000 });
    }
    for (const pfad of pfade) {
      await seite.goto(new URL(pfad, basis).href);
      await seite.waitForLoadState("networkidle").catch(() => {});
      await seite.waitForTimeout(500);
      const name = `${pfad.replace(/^\//, "").replace(/[/?=&#]/g, "_") || "start"}-${breite}-${thema}.png`;
      await seite.screenshot({ path: join(optionen.aus, name), fullPage: true });
      const ragt = await seite.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      if (ragt > 1) ueberstand.push(`${pfad} bei ${breite} px (${thema}): ${ragt} px zu breit`);
    }
    await kontext.close();
  }
}
await browser.close();

process.stdout.write(`Fotos in ${optionen.aus}\n`);
if (ueberstand.length) {
  process.stdout.write("Ragt seitlich heraus:\n");
  for (const z of ueberstand) process.stdout.write(`  ${z}\n`);
  process.exitCode = 2;
}
