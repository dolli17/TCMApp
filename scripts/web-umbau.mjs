#!/usr/bin/env node
/**
 * Wie weit ist das Web im Umbau? (docs/umbau/17-web-grundlage.md, Abschnitt 6)
 *
 *   node scripts/web-umbau.mjs              prüfen
 *   node scripts/web-umbau.mjs --schreiben  die Liste neu schreiben
 *
 * Das Web wird erst mit dem letzten Bereichs-Paket der Phase 3 ganz grün.
 * Bis dahin steht in apps/web/umbau-offen.txt je Zeile eine Datei (Pfad ab
 * der Wurzel des Repos, sortiert), die noch Typfehler haben darf. Dieses
 * Skript ruft tsc für @tcm/web, sammelt die Dateien mit Fehlern und
 *
 *   - scheitert, wenn eine Datei Fehler hat, die nicht in der Liste steht
 *     (mit ihren Fehlern),
 *   - scheitert, wenn in der Liste eine Datei steht, die es nicht mehr gibt,
 *   - meldet nur, wenn eine Datei der Liste keine Fehler mehr hat
 *     ("kann aus der Liste"),
 *   - ruft ESLint für alle Dateien unter apps/web, die nicht in der Liste
 *     stehen, und scheitert mit ESLint,
 *   - nennt am Ende, wie viele Dateien offen sind und wie viele Fehler, auch
 *     je Bereich.
 *
 * --schreiben schreibt die Liste aus dem Stand neu. Das tun nur W0 und das
 * Schlusspaket; jedes Bereichs-Paket nimmt seine Dateien von Hand heraus. Am
 * Ende ist die Liste leer, und das Schlusspaket löscht sie samt Skript.
 *
 * Läuft in scripts/ci-lokal.sh, Stufe 2. Test: node --test scripts/web-umbau.test.mjs
 */

import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, posix, resolve } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";

const ausgeben = (text) => process.stdout.write(`${text}\n`);
const melden = (text) => process.stderr.write(`${text}\n`);

const WURZEL = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const WEB = "apps/web";
export const LISTE = `${WEB}/umbau-offen.txt`;

/** Endungen, die ESLint über apps/web prüft. */
const LINT_ENDUNGEN = /\.(?:ts|tsx|js|jsx|mjs|cjs)$/;

/**
 * Zerlegt die Ausgabe von `tsc --pretty false`. Eine Meldung beginnt mit
 * "pfad(zeile,spalte): error TSnnnn: …"; eingerückte Zeilen danach gehören
 * zu ihr. Pfade sind relativ zu apps/web und werden auf die Wurzel des Repos
 * umgerechnet. Meldungen ohne Datei ("error TS5023: …") landen unter
 * `ohneDatei`.
 *
 * @param {string} ausgabe
 * @param {string} [basis] Verzeichnis, gegen das tsc lief, ab der Wurzel
 * @returns {{ dateien: Map<string, string[]>, ohneDatei: string[] }}
 */
export function zerlegen(ausgabe, basis = WEB) {
  const dateien = new Map();
  const ohneDatei = [];
  /** @type {string[] | null} */
  let aktuell = null;

  for (const zeile of ausgabe.split(/\r?\n/)) {
    if (zeile.trim() === "") continue;
    const mitDatei = /^(.+?)\((\d+),(\d+)\): error (TS\d+): /.exec(zeile);
    if (mitDatei) {
      const pfad = posix.normalize(posix.join(basis, mitDatei[1].replaceAll("\\", "/")));
      if (!dateien.has(pfad)) dateien.set(pfad, []);
      aktuell = [zeile];
      dateien.get(pfad).push(aktuell);
      continue;
    }
    if (/^error TS\d+: /.test(zeile)) {
      aktuell = [zeile];
      ohneDatei.push(aktuell);
      continue;
    }
    // Fortsetzung der letzten Meldung (eingerückt) oder fremder Text.
    if (aktuell) aktuell.push(zeile);
    else ohneDatei.push([zeile]);
  }

  const zusammen = (liste) => liste.map((teile) => teile.join("\n"));
  return {
    dateien: new Map([...dateien].map(([pfad, fehler]) => [pfad, zusammen(fehler)])),
    ohneDatei: zusammen(ohneDatei),
  };
}

/** Die Liste lesen: eine Datei je Zeile, leere Zeilen und # Kommentare zählen nicht. */
export function listeLesen(text) {
  return text
    .split(/\r?\n/)
    .map((z) => z.trim())
    .filter((z) => z !== "" && !z.startsWith("#"));
}

/** Der Bereich einer Datei für die Übersicht: app/<Ordner>, components, lib, sonst die Datei. */
export function bereich(pfad) {
  const rest = pfad.startsWith(`${WEB}/src/`) ? pfad.slice(`${WEB}/src/`.length) : pfad;
  const teile = rest.split("/");
  if (teile[0] === "app") return teile.length > 2 ? `app/${teile[1]}` : "app (Wurzel)";
  if (teile[0] === "components" || teile[0] === "lib") return teile[0];
  return rest;
}

/**
 * Vergleicht den Stand mit der Liste.
 *
 * @param {Map<string, string[]>} fehler Dateien mit ihren Fehlern
 * @param {string[]} liste Einträge der Liste
 * @param {(pfad: string) => boolean} gibtEs
 */
export function vergleichen(fehler, liste, gibtEs) {
  const inListe = new Set(liste);
  return {
    neu: [...fehler.keys()].filter((p) => !inListe.has(p)).sort(),
    verschwunden: liste.filter((p) => !gibtEs(p)).sort(),
    fertig: liste.filter((p) => gibtEs(p) && !fehler.has(p)).sort(),
    offen: liste.filter((p) => fehler.has(p)).sort(),
  };
}

function laufen(befehl, argumente, optionen = {}) {
  return spawnSync(befehl, argumente, { cwd: WURZEL, encoding: "utf8", maxBuffer: 64 * 1024 * 1024, ...optionen });
}

function tscAusgabe() {
  const r = laufen("pnpm", ["--filter", "@tcm/web", "exec", "tsc", "--noEmit", "--pretty", "false"]);
  if (r.error) throw r.error;
  return `${r.stdout ?? ""}${r.stderr ?? ""}`;
}

/** Alle Dateien unter apps/web, die Git kennt oder die neu und nicht ignoriert sind. */
function webDateien() {
  const r = laufen("git", ["ls-files", "--cached", "--others", "--exclude-standard", "--", WEB]);
  if (r.status !== 0) throw new Error(`git ls-files: ${r.stderr}`);
  return [...new Set(r.stdout.split("\n").filter(Boolean))].filter((p) => existsSync(join(WURZEL, p)));
}

function hauptprogramm() {
  const schreiben = process.argv.includes("--schreiben");
  const gibtEs = (p) => existsSync(join(WURZEL, p));

  ausgeben("tsc für @tcm/web …");
  const { dateien: fehler, ohneDatei } = zerlegen(tscAusgabe());

  if (ohneDatei.length > 0) {
    melden("\ntsc meldet Fehler ohne Datei:\n" + ohneDatei.join("\n"));
    process.exit(1);
  }

  if (schreiben) {
    const ausserhalb = [...fehler.keys()].filter((p) => !p.startsWith(`${WEB}/`));
    if (ausserhalb.length > 0) {
      melden(`\nFehler außerhalb von ${WEB}, die keine Liste abdeckt:\n${ausserhalb.join("\n")}`);
      process.exit(1);
    }
    const liste = [...fehler.keys()].sort();
    writeFileSync(join(WURZEL, LISTE), liste.length ? liste.join("\n") + "\n" : "");
    ausgeben(`${LISTE} neu geschrieben: ${liste.length} Dateien.`);
  }

  const liste = existsSync(join(WURZEL, LISTE)) ? listeLesen(readFileSync(join(WURZEL, LISTE), "utf8")) : [];
  const { neu, verschwunden, fertig, offen } = vergleichen(fehler, liste, gibtEs);
  let gescheitert = false;

  if (neu.length > 0) {
    gescheitert = true;
    melden(`\nTypfehler in Dateien, die nicht in ${LISTE} stehen:`);
    for (const p of neu) melden(`\n${p}\n${fehler.get(p).join("\n")}`);
  }
  if (verschwunden.length > 0) {
    gescheitert = true;
    melden(`\nIn ${LISTE} stehen Dateien, die es nicht mehr gibt:\n${verschwunden.join("\n")}`);
  }
  if (fertig.length > 0) {
    ausgeben(`\nOhne Fehler, kann aus der Liste:\n${fertig.join("\n")}`);
  }

  // ESLint über alles unter apps/web, was nicht in der Liste steht.
  const ausgenommen = new Set(liste);
  const lint = webDateien().filter((p) => LINT_ENDUNGEN.test(p) && !ausgenommen.has(p));
  ausgeben(`\nESLint für ${lint.length} Dateien unter ${WEB} …`);
  const eslint = laufen("pnpm", ["exec", "eslint", "--no-warn-ignored", ...lint], { stdio: "inherit" });
  if (eslint.status !== 0) {
    gescheitert = true;
    melden("ESLint ist nicht grün.");
  }

  // Übersicht je Bereich
  const jeBereich = new Map();
  for (const p of offen) {
    const b = bereich(p);
    const stand = jeBereich.get(b) ?? { dateien: 0, fehler: 0 };
    stand.dateien += 1;
    stand.fehler += fehler.get(p).length;
    jeBereich.set(b, stand);
  }
  const summeFehler = offen.reduce((n, p) => n + fehler.get(p).length, 0);
  ausgeben("\nOffen je Bereich (Dateien, Fehler):");
  for (const [b, s] of [...jeBereich].sort(([a], [c]) => a.localeCompare(c))) {
    ausgeben(`  ${b.padEnd(28)} ${String(s.dateien).padStart(4)} ${String(s.fehler).padStart(6)}`);
  }
  ausgeben(`\n${offen.length} Dateien offen, ${summeFehler} Fehler.`);

  if (gescheitert) process.exit(1);
  ausgeben("Web-Umbau: grün.");
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  hauptprogramm();
}
