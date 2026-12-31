// Fälle für scripts/straenge.mjs:  node scripts/straenge.test.mjs
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";

const wurzel = join(dirname(fileURLToPath(import.meta.url)), "..");
const ordner = mkdtempSync(join(tmpdir(), "straenge-"));
process.on("exit", () => rmSync(ordner, { recursive: true, force: true }));

const laufMit = (umgebung, ...befehle) =>
  spawnSync(process.execPath, [join(wurzel, "scripts/straenge.mjs"), ...befehle], {
    cwd: ordner, encoding: "utf8", timeout: 60_000,
    env: { ...process.env, npm_config_script_shell: "bash", GITHUB_ACTIONS: "", IM_STRANG: "", ...umgebung },
  });
const lauf = (...befehle) => laufMit({}, ...befehle);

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
fall("GitHub Actions: Grünes eingeklappt, Rotes als Hinweis, innere Stränge ohne beides", () => {
  const innen = `"${process.execPath}" "${join(wurzel, "scripts/straenge.mjs")}" "exit 4"`;
  const r = laufMit({ GITHUB_ACTIONS: "true" }, "echo gut", innen);
  assert.equal(r.status, 1);
  assert.match(r.stdout, /^::group::echo gut: grün nach [\d.]+ s\ngut\n\n::endgroup::$/m);
  assert.match(r.stdout, /\n {2}exit 4 \(Exit 4\)\n/);
  assert.deepEqual(r.stdout.match(/^::error.*$/gm), [`::error title=Rot::${innen} (Exit 1)`]);
});
fall("ohne Befehl: Exit 2", () => assert.equal(lauf().status, 2));

// "pnpm -r --no-bail" endet laut Hilfe mit 0, auch wenn ein Paket rot ist. Mit
// -r stimmt das nicht - bliebe es bei einer neuen pnpm-Version nicht dabei,
// wären Typecheck und Tests stumm grün. Ohne --config.shell-emulator wären sie
// es, wenn ein Paket an SIGINT stirbt und sh die Bash ist wie auf dem Mac.
fall("pnpm typecheck und pnpm test: ein rotes Paket hält die anderen nicht auf, Exit nicht 0", () => {
  writeFileSync(join(ordner, "pnpm-workspace.yaml"), 'packages: ["p/*"]\n');
  const { packageManager, scripts } = JSON.parse(readFileSync(join(wurzel, "package.json"), "utf8"));
  writeFileSync(join(ordner, "package.json"), JSON.stringify({ private: true, packageManager, scripts }));
  const pakete = { rot: `touch SKRIPT; node -e "process.kill(process.pid, 'SIGINT')"`, spaet: "sleep 0.5; touch SKRIPT" };
  for (const [name, befehl] of Object.entries(pakete)) {
    mkdirSync(join(ordner, "p", name), { recursive: true });
    const skripte = Object.fromEntries(["typecheck", "test"].map((s) => [s, befehl.replace("SKRIPT", s)]));
    writeFileSync(join(ordner, "p", name, "package.json"), JSON.stringify({ name, scripts: skripte }));
  }
  const r = lauf("pnpm typecheck", "pnpm test");
  assert.match(r.stdout, /\nRot, 2 von 2 /);
  for (const name of Object.keys(pakete)) {
    for (const skript of ["typecheck", "test"]) assert.ok(existsSync(join(ordner, "p", name, skript)), `${name} ${skript}\n${r.stdout}`);
  }
});

process.stdout.write(`${n} Fälle bestanden\n`);
