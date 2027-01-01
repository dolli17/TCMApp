#!/usr/bin/env node
// Teilt die E2E-Tests in der CI auf mehrere Rechner auf und prüft danach, dass jeder Test genau einmal lief.
//
//   node scripts/e2e-teile.mjs liste <alle.json> 3/8   Dateien für Teil 3 von 8, für "playwright test --test-list"
//   node scripts/e2e-teile.mjs pruefen <ordner>        Ergebnisse aller Teile zusammen; Ende 1, wenn etwas fehlt
//   node scripts/e2e-teile.mjs dauern <ordner>         schreibt scripts/e2e-dauern.json aus einem grünen Lauf neu
//
// alle.json ist Playwrights eigene Liste (--list --reporter=json). Sie bestimmt, was läuft, nicht e2e-dauern.json: Eine neue
// Datei landet deshalb auch ohne gemessene Dauer auf genau einem Rechner. <ordner> hat je Teil einen Unterordner mit
// alle.json und ergebnis.json. Playwrights --shard teilt nach der Zahl der Tests statt nach Dauer, der längste Teil
// bräuchte damit bei 8 Rechnern ein Drittel länger.

import { appendFileSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import process from "node:process";
import { fileURLToPath, URL } from "node:url";

/** Sekunden je Test einer Datei, die noch keine gemessene Dauer hat (Mittel über alle Tests). */
const JE_TEST = 3;
/** Ab diesem Vielfachen des Mittels meldet der Sammel-Job, dass die Dauern nicht mehr passen. */
const SCHIEF = 1.25;
const DAUERN = new URL("e2e-dauern.json", import.meta.url);

const lies = (pfad) => JSON.parse(readFileSync(pfad, "utf8"));

/** Alle Tests eines JSON-Berichts von Playwright. */
export function tests(bericht) {
  const geh = (suite) => [
    ...(suite.specs ?? []).flatMap((spec) => spec.tests.map((t) => ({
      id: spec.id,
      datei: spec.file,
      ort: `${spec.file}:${spec.line} ${spec.title}`,
      // Playwright nennt auch "erst rot, dann test.skip" flaky. Bestanden hat so ein Test nie.
      bestanden: t.status === "expected" || (t.status === "flaky" && t.expectedStatus !== "skipped"),
      ausgelassen: t.status === "skipped" && t.expectedStatus === "skipped", // test.skip, nicht "kam nicht mehr dran"
      sekunden: (t.results.at(-1)?.duration ?? 0) / 1000,
    }))),
    ...(suite.suites ?? []).flatMap(geh),
  ];
  return (bericht.suites ?? []).flatMap(geh);
}

/** Ganze Dateien auf n Teile: die längste zuerst, jeweils auf den Teil, der bisher am wenigsten hat. */
export function verteile(alle, dauern, n) {
  const zahl = new Map();
  for (const t of tests(alle)) zahl.set(t.datei, (zahl.get(t.datei) ?? 0) + 1);
  const dauer = (d) => dauern[d] ?? zahl.get(d) * JE_TEST;
  const teile = Array.from({ length: n }, () => ({ sekunden: 0, dateien: [] }));
  for (const d of [...zahl.keys()].sort((a, b) => dauer(b) - dauer(a) || (a < b ? -1 : 1))) {
    const teil = teile.reduce((x, y) => (y.sekunden < x.sekunden ? y : x));
    teil.sekunden += dauer(d);
    teil.dateien.push(d);
  }
  return teile;
}

/** Lief jeder Test, den irgendein Teil kennt, genau einmal, und hat er bestanden? teile: [{ name, alle, ergebnis }]. */
export function pruefe(teile) {
  const soll = new Map(teile.flatMap((t) => tests(t.alle)).map((t) => [t.id, t]));
  const lief = new Map();
  const fehler = [];
  const ausgelassen = [];
  for (const { name, ergebnis } of teile) {
    for (const t of tests(ergebnis)) {
      lief.set(t.id, [...(lief.get(t.id) ?? []), name]);
      if (!soll.has(t.id)) fehler.push(`steht nicht in der Liste: ${t.ort}`);
      if (t.ausgelassen) ausgelassen.push(`übersprungen: ${t.ort}`);
      else if (!t.bestanden) fehler.push(`nicht bestanden: ${t.ort}`);
    }
  }
  for (const [id, t] of soll) {
    const wo = lief.get(id) ?? [];
    if (wo.length === 0) fehler.push(`lief nirgends: ${t.ort}`);
    if (wo.length > 1) fehler.push(`lief mehrmals (${wo.join(", ")}): ${t.ort}`);
  }
  if (soll.size === 0) fehler.push("Die Liste der Tests ist leer.");
  return { zahl: soll.size, fehler, ausgelassen };
}

/** Sekunden je Teil und je Datei. */
function gemessen(teile) {
  const jeTeil = {}, jeDatei = {};
  for (const { name, ergebnis } of teile) {
    for (const t of tests(ergebnis)) {
      jeTeil[name] = (jeTeil[name] ?? 0) + t.sekunden;
      jeDatei[t.datei] = (jeDatei[t.datei] ?? 0) + t.sekunden;
    }
  }
  return { jeTeil, jeDatei };
}

function haupt([befehl, pfad, teil]) {
  const sage = (zeile) => process.stdout.write(`${zeile}\n`);
  if (befehl === "liste") {
    const [i, n] = (teil ?? "").split("/").map(Number);
    if (!(i >= 1 && i <= n)) throw new Error("Aufruf: e2e-teile.mjs liste <alle.json> <i>/<n>");
    const { dateien } = verteile(lies(pfad), lies(DAUERN), n)[i - 1];
    if (dateien.length === 0) throw new Error(`Für Teil ${teil} bleibt keine Datei übrig.`);
    return sage(dateien.sort().join("\n"));
  }
  const teile = readdirSync(pfad).sort().map((name) => ({
    name, alle: lies(join(pfad, name, "alle.json")), ergebnis: lies(join(pfad, name, "ergebnis.json")),
  }));
  const { jeTeil, jeDatei } = gemessen(teile);
  const { zahl, fehler, ausgelassen } = pruefe(teile);
  if (befehl === "dauern") {
    if (fehler.length) throw new Error(`Der Lauf ist nicht vollständig grün: ${fehler[0]}`);
    const zeilen = Object.keys(jeDatei).sort().map((d) => `  ${JSON.stringify(d)}: ${Math.max(1, Math.round(jeDatei[d]))}`);
    return writeFileSync(DAUERN, `{\n${zeilen.join(",\n")}\n}\n`);
  }
  if (befehl !== "pruefen") throw new Error("Aufruf: e2e-teile.mjs liste|pruefen|dauern …");
  for (const [name, s] of Object.entries(jeTeil)) sage(`${name}: ${Math.round(s)} s`);
  const laengster = Math.max(...Object.values(jeTeil)), mittel = Object.values(jeTeil).reduce((a, b) => a + b, 0) / teile.length;
  if (laengster > SCHIEF * mittel) {
    sage(`::warning::Die Teile sind ungleich lang (längster ${Math.round(laengster)} s, Mittel ${Math.round(mittel)} s). `
      + "scripts/e2e-dauern.json auffrischen, siehe CONTRIBUTING.md.");
  }
  for (const f of [...ausgelassen, ...fehler]) sage(f);
  // Ohne diese Zahl, oder wenn sie nicht 0 ist, schreibt ci.yml keinen Merker für diesen Stand.
  if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `ausgelassen=${ausgelassen.length}\n`);
  if (ausgelassen.length) sage(`::warning::${ausgelassen.length} Tests haben sich selbst übersprungen (test.skip).`);
  if (fehler.length) {
    sage(`::error::Nicht jeder E2E-Test lief genau einmal und bestand: ${fehler.length} Befunde, der erste: ${fehler[0]}. `
      + "Hilft „Re-run failed jobs“ nicht, dann „Re-run all jobs“.");
    process.exitCode = 1;
  } else sage(`${zahl - ausgelassen.length} von ${zahl} Tests bestanden, jeder lief genau einmal, auf ${teile.length} Rechnern.`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) haupt(process.argv.slice(2));
