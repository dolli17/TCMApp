#!/usr/bin/env node
// Meldet E2E-Tests, die erst im zweiten Versuch bestanden haben ("flaky").
//
//   node scripts/e2e-flaky.mjs apps/web/playwright-report/ergebnis.json
//
// Liest den JSON-Bericht von Playwright (apps/web/playwright.config.ts) und
// schreibt je wackelndem Test eine Warnung für GitHub Actions und eine
// Tabelle in die Zusammenfassung des Laufs. Scheitert nie: Fehlt der Bericht
// (etwa weil der Build vorher abbrach), sagt es das und endet mit 0.

import { appendFileSync, existsSync, readFileSync } from "node:fs";
import process from "node:process";
import { fileURLToPath } from "node:url";

// Farbcodes im Terminal (ESC [ … m), ohne Steuerzeichen im Regex-Literal.
const FARBE = new RegExp(`${String.fromCharCode(27)}\\[[0-9;]*m`, "g");

/** Alle Tests mit Status "flaky" als { titel, datei, zeile, fehler }. */
export function wackelnde(bericht) {
  const funde = [];
  const geh = (suite, pfad) => {
    const titel = suite.title && !suite.title.endsWith(".ts") ? [...pfad, suite.title] : pfad;
    for (const spec of suite.specs ?? []) {
      for (const test of spec.tests ?? []) {
        if (test.status !== "flaky") continue;
        const erster = (test.results ?? []).find((r) => r.status !== "passed");
        funde.push({
          titel: [...titel, spec.title].join(" › "),
          datei: spec.file ?? suite.file ?? "",
          zeile: spec.line ?? null,
          fehler: String(erster?.error?.message ?? "").split("\n")[0].replace(FARBE, "").slice(0, 200),
        });
      }
    }
    for (const kind of suite.suites ?? []) geh(kind, titel);
  };
  for (const suite of bericht.suites ?? []) geh(suite, []);
  return funde;
}

/** Text für die Zusammenfassung des Laufs (Markdown). */
export function zusammenfassung(funde) {
  if (funde.length === 0) return "";
  return [
    `### Wackelnde E2E-Tests (${funde.length})`,
    "",
    "Erst im zweiten Versuch bestanden. Bitte bei TCM-47 eintragen, falls noch nicht dort.",
    "",
    "| Test | Datei | Erster Fehler |",
    "|---|---|---|",
    ...funde.map((f) => `| ${f.titel.replace(/\|/g, "\\|")} | \`${f.datei}${f.zeile ? `:${f.zeile}` : ""}\` | ${f.fehler.replace(/\|/g, "\\|") || "–"} |`),
    "",
  ].join("\n");
}

function haupt(pfad) {
  if (!pfad || !existsSync(pfad)) {
    process.stdout.write(`Kein Bericht unter ${pfad ?? "(kein Pfad)"}; nichts zu melden.\n`);
    return;
  }
  const funde = wackelnde(JSON.parse(readFileSync(pfad, "utf8")));
  if (funde.length === 0) {
    process.stdout.write("Keine wackelnden Tests.\n");
    return;
  }
  for (const f of funde) {
    const ort = f.datei ? ` file=apps/web/e2e/${f.datei}${f.zeile ? `,line=${f.zeile}` : ""}` : "";
    process.stdout.write(`::warning${ort}::Wackelnder Test (erst im 2. Versuch grün): ${f.titel}\n`);
  }
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, zusammenfassung(funde));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) haupt(process.argv[2]);
