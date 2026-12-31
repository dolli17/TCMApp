// Fälle für scripts/straenge.mjs:  node scripts/straenge.test.mjs
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";

const wurzel = join(dirname(fileURLToPath(import.meta.url)), "..");
const ordner = mkdtempSync(join(tmpdir(), "straenge-"));
process.on("exit", () => rmSync(ordner, { recursive: true, force: true }));

const lauf = (...befehle) =>
  spawnSync(process.execPath, [join(wurzel, "scripts/straenge.mjs"), ...befehle], { cwd: ordner, encoding: "utf8", timeout: 60_000 });

let n = 0;
const fall = (name, f) => { f(); n += 1; };

fall("alles grün: Exit 0", () => {
  const r = lauf("echo eins", "echo zwei");
  assert.equal(r.status, 0);
  assert.match(r.stdout, /Alles grün/);
});
fall("alle roten stehen am Ende, die anderen laufen zu Ende", () => {
  const r = lauf("exit 3", "sleep 0.3; echo spaet", "kill -9 $$");
  assert.equal(r.status, 1);
  assert.match(r.stdout, /\nspaet\n/);
  assert.match(r.stdout, /\nRot, 2 von 3 nach [\d.]+ s:\n {2}exit 3 \(Exit 3\)\n {2}kill -9 \$\$ \(SIGKILL\)\n$/);
});
fall("gleichzeitig, Ausgabe je Strang am Stück und in der Reihenfolge des Befehls", () => {
  // Jeder Strang wartet auf den anderen - nacheinander würde keiner fertig.
  const r = lauf(
    "echo a1; touch a; until [ -e b ]; do sleep 0.05; done; echo a2 >&2; echo a3",
    "echo b1; touch b; until [ -e a ]; do sleep 0.05; done; echo b2 >&2; echo b3",
  );
  assert.equal(r.status, 0);
  assert.match(r.stdout, /\na1\na2\na3\n/);
  assert.match(r.stdout, /\nb1\nb2\nb3\n/);
});
fall("ohne Befehl: Exit 2", () => assert.equal(lauf().status, 2));

// "pnpm -r --no-bail" endet laut Hilfe mit 0, auch wenn ein Paket rot ist. Mit
// -r stimmt das nicht - bliebe es bei einer neuen pnpm-Version nicht dabei,
// wären Typecheck und Tests stumm grün.
fall("pnpm typecheck und pnpm test: alle roten Pakete, Exit nicht 0", () => {
  writeFileSync(join(ordner, "pnpm-workspace.yaml"), 'packages: ["p/*"]\n');
  const { scripts } = JSON.parse(readFileSync(join(wurzel, "package.json"), "utf8"));
  writeFileSync(join(ordner, "package.json"), JSON.stringify({ private: true, scripts }));
  for (const [name, befehl] of [["a", "echo aus-a; exit 1"], ["b", "sleep 0.3; echo aus-b; exit 1"], ["c", "echo aus-c"]]) {
    mkdirSync(join(ordner, "p", name), { recursive: true });
    writeFileSync(join(ordner, "p", name, "package.json"), JSON.stringify({ name, scripts: { typecheck: befehl, test: befehl } }));
  }
  for (const skript of ["typecheck", "test"]) {
    const r = lauf(`pnpm ${skript}`);
    assert.equal(r.status, 1, r.stdout);
    assert.match(r.stdout, /: aus-a\n[^]*: aus-b\n/);
    assert.match(r.stdout, /2 fails, 1 passes/);
  }
});

process.stdout.write(`${n} Fälle bestanden\n`);
