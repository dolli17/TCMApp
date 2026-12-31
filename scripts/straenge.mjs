#!/usr/bin/env node
// Führt Befehle gleichzeitig aus, jeder ist ein Strang:
//
//   node scripts/straenge.mjs "pnpm typecheck" "pnpm lint" "pnpm test"
//
// Die Ausgabe eines Strangs erscheint am Stück, sobald er fertig ist. Jeder
// Strang läuft zu Ende, auch wenn ein anderer rot ist. Am Ende stehen alle
// roten Stränge, und der Exit-Code ist dann 1.
//
// In GitHub Actions sind grüne Stränge eingeklappt, und die roten stehen auch
// als Hinweis oben am Lauf. Startet ein Strang selbst wieder Stränge
// (apps/web, typecheck), schreibt der innere Aufruf wie auf dem eigenen Rechner.
//
// Neuer Strang? Er darf keine Datei schreiben, die ein anderer liest.

import { spawn } from "node:child_process";
import process from "node:process";

const befehle = process.argv.slice(2);
if (befehle.length === 0) {
  process.stderr.write('Aufruf: node scripts/straenge.mjs "<Befehl>" …\n');
  process.exit(2);
}

const actions = Boolean(process.env.GITHUB_ACTIONS) && !process.env.IM_STRANG;
const start = Date.now();
const sekunden = () => `${((Date.now() - start) / 1000).toFixed(1)} s`;

/** Gibt null zurück, wenn der Befehl grün ist, sonst den Grund. */
const strang = (befehl) => new Promise((fertig) => {
  // "2>&1" schon in der Shell: So bleiben Ausgabe und Fehler in der richtigen Reihenfolge.
  const kind = spawn("sh", ["-c", `exec 2>&1\n${befehl}`], {
    stdio: ["ignore", "pipe", "inherit"], env: { ...process.env, IM_STRANG: "1" },
  });
  let ausgabe = "";
  kind.stdout.setEncoding("utf8").on("data", (teil) => { ausgabe += teil; });
  kind.on("error", (fehler) => { ausgabe += `${fehler.message}\n`; }); // danach folgt "close"
  kind.on("close", (code, signal) => {
    const rot = code === 0 ? null : signal ?? `Exit ${code}`;
    const kopf = `${befehl}: ${rot ? `ROT (${rot})` : "grün"} nach ${sekunden()}`;
    process.stdout.write(actions && !rot ? `\n::group::${kopf}\n${ausgabe}\n::endgroup::\n` : `\n== ${kopf} ==\n${ausgabe}`);
    fertig(rot);
  });
});

process.stdout.write(`Gleichzeitig: ${befehle.join(" | ")}\n`);
const ergebnis = await Promise.all(befehle.map(strang));

const rote = befehle.flatMap((befehl, i) => (ergebnis[i] ? [`${actions ? "::error title=Rot::" : "  "}${befehl} (${ergebnis[i]})\n`] : []));
if (rote.length > 0) {
  process.stdout.write(`\nRot, ${rote.length} von ${befehle.length} nach ${sekunden()}:\n${rote.join("")}`);
  process.exitCode = 1;
} else {
  process.stdout.write(`\nAlles grün nach ${sekunden()}.\n`);
}
