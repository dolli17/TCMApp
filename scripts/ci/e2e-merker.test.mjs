#!/usr/bin/env node
/** Fälle für den Merker von e2e. Aufruf: node scripts/ci/e2e-merker.test.mjs */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import process from "node:process";
import { CI, entscheide, istNeutral, merkerName, schluessel, zahlDerTeile } from "./e2e-merker.mjs";

// --- Schlüssel: nur neutrale Pfade ändern ihn nicht ----------------------------
const stand = (dateien) => schluessel(Object.entries(dateien).map(([pfad, hash]) => `100644 blob ${hash}\t${pfad}`));
const basis = { "apps/ios/a.swift": "1", "apps/web/x.ts": "1", "docs/a.md": "1", "package.json": "1" };
const neutral = ["apps/ios/a.swift", "apps/ios/neu.swift", "apps/android/b.kt", "docs/a.md", ".agents/skills/x/SKILL.md", "AGENTS.md", "CONTRIBUTING.md", "README.md"];
const zaehlt = [
  "apps/web/x.ts", "apps/web/docs/bild.png", "apps/neu/x.ts", "package.json", "pnpm-lock.yaml", "packages/core/src/a.ts", "packages/core/golden/a.json",
  "packages/ui/generated/Tokens.kt", "supabase/seed.sql", "supabase/config.toml", "supabase/AGENTS.md", "supabase/tests/a.sql", "scripts/e2e.sh",
  "scripts/e2e-teile.mjs", "scripts/e2e-dauern.json", "scripts/ci/docker-huelle/docker", ".github/actions/supabase-start/action.yml",
  "scripts/ci/e2e-merker.mjs", ".github/workflows/ci.yml", ".env.example", "neu.txt", "apps/ios-web/x", "docs2/x", "web/docs/x",
];
for (const pfad of neutral) assert.equal(stand({ ...basis, [pfad]: "2" }), stand(basis), `${pfad} ist neutral`);
for (const pfad of zaehlt) assert.notEqual(stand({ ...basis, [pfad]: "2" }), stand(basis), `${pfad} zählt`);
assert.notEqual(stand({ "apps/web/x.ts": "1" }), stand({ "apps/web/y.ts": "1" }), "Umbenennen zählt");
assert.throws(() => stand({ "docs/a.md": "1" }), "ein Stand ohne Dateien ist ein Fehler");

// Steht die Matrix in ci.yml einmal anders da, griffe der Merker nie mehr: Ohne die Zahl laufen die Tests immer.
assert.ok(zahlDerTeile(readFileSync(CI, "utf8")) > 1, "ci.yml nennt die Teile");

// --- Entscheidung ---------------------------------------------------------------
const JETZT = Date.parse("2026-12-31T12:00:00Z");
const vor = (stunden) => (Number.isNaN(stunden) ? undefined : new Date(JETZT - stunden * 3_600_000).toISOString());
const NAME = merkerName("abc");
const merker = (rest = {}) => ({ name: NAME, expired: false, created_at: vor(0), workflow_run: { id: 7, repository_id: 1, head_repository_id: 1 }, ...rest });
const FEHLER = Symbol("Fehler");
/** Jobs des Laufs, aus dem der Merker stammt: die Teile der Tests und der Pflicht-Check. */
const jobs = (stunden, { tests = "success", check = "success", teile = ["e2e-teil (1)", "e2e-teil (2)"] } = {}) => [
  ...teile.map((name, i) => ({ name, conclusion: i === 0 ? tests : "success", completed_at: vor(stunden) })), { name: "e2e", conclusion: check, completed_at: vor(0) },
];
const nacht = (conclusion, stunden, rest = {}) => ({ status: "completed", run_attempt: 1, conclusion, created_at: vor(stunden + 1), updated_at: vor(stunden), ...rest });
const laeuft = { status: "in_progress", conclusion: null };

/** Entscheidung bei diesen Antworten der API; ohne Angaben ist alles für einen Treffer da. */
async function frage({ lauf = {}, naechte = [nacht("success", 8)], artifacts = [merker()], path = CI, jobs: dort = jobs(2) } = {}) {
  const hole = async (pfad) => {
    const [, antwort] = [
      [/^actions\/workflows\/nachtlauf\.yml\/runs/, naechte === FEHLER ? FEHLER : { workflow_runs: naechte }],
      [/^actions\/artifacts/, artifacts === FEHLER ? FEHLER : { artifacts }],
      [/^actions\/runs\/7\/jobs/, dort === FEHLER ? FEHLER : { jobs: dort }],
      [/^actions\/runs\/7$/, { path, html_url: "https://lauf/7" }],
    ].find(([muster]) => muster.test(pfad));
    if (antwort === FEHLER) throw new Error("500");
    return antwort;
  };
  return entscheide({ ereignis: "pull_request", basis: "main", versuch: 1, schluessel: "abc", teile: 2, hole, jetzt: JETZT, ...lauf });
}

const FAELLE = [
  ["frischer Merker aus diesem Repo", {}, false],
  ["kein Merker", { artifacts: [] }, true],
  ["Merker aus einem Fork", { artifacts: [merker({ workflow_run: { id: 7, repository_id: 1, head_repository_id: 2 } })] }, true],
  ["Merker ohne Lauf", { artifacts: [merker({ workflow_run: null })] }, true],
  ["anderer Name", { artifacts: [merker({ name: "e2e-gruen-abcd" })] }, true],
  ["abgelaufen", { artifacts: [merker({ expired: true })] }, true],
  ["Tests vor 23 h", { jobs: jobs(23) }, false],
  ["Tests vor 25 h, auch wenn nur e2e gerade neu lief", { jobs: jobs(25) }, true],
  ["Tests ohne Zeit", { jobs: jobs(NaN) }, true],
  ["der zweite Merker gilt", { artifacts: [merker({ expired: true }), merker()] }, false],
  ["der Lauf lief danach noch einmal und legte keinen Merker ab", { artifacts: [merker({ created_at: vor(3) })] }, true],
  ["Merker ohne Zeit", { artifacts: [merker({ created_at: undefined })] }, true],
  ["aus einem anderen Workflow", { path: ".github/workflows/mess.yml" }, true],
  ["e2e dort später rot", { jobs: jobs(2, { check: "failure" }) }, true],
  ["e2e dort läuft wieder", { jobs: jobs(2, { check: null }) }, true],
  ["Tests dort übersprungen", { jobs: jobs(2, { tests: "skipped" }) }, true],
  ["dort gab es keine Tests", { jobs: jobs(2, { teile: [] }) }, true],
  ["ein Teil rot", { jobs: jobs(2, { tests: "failure" }) }, true],
  ["ein Teil fehlt in der Antwort", { jobs: jobs(2, { teile: ["e2e-teil (2)"] }) }, true],
  ["ein Teil älter als 24 h, der andere neu gestartet", { jobs: [...jobs(25, { teile: ["e2e-teil (1)"] }), ...jobs(1, { teile: ["e2e-teil (2)"] })] }, true],
  ["Nachtlauf grün", { naechte: [nacht("success", 1)] }, false],
  ["Nachtlauf rot, Tests älter", { naechte: [nacht("failure", 1)] }, true, /nicht grün/],
  ["Nachtlauf abgebrochen, Tests älter", { naechte: [nacht("cancelled", 1)] }, true, /nicht grün/],
  ["roter Nachtlauf läuft noch einmal", { naechte: [nacht(null, 0, { ...laeuft, run_attempt: 2 }), nacht("success", 24)] }, true, /nicht grün/],
  ["Nachtlauf läuft zum ersten Mal", { naechte: [nacht(null, 0, laeuft), nacht("success", 24)] }, false],
  ["Nachtlauf rot, Tests jünger", { naechte: [nacht("failure", 3)] }, false, /nicht grün/],
  ["alter roter Nachtlauf verlängert nichts", { naechte: [nacht("failure", 40)], jobs: jobs(30) }, true, /nicht grün/],
  ["seit Tagen kein Nachtlauf", { naechte: [nacht("success", 60)] }, false, /keinen Nachtlauf/],
  ["noch nie ein Nachtlauf", { naechte: [] }, false, /keinen Nachtlauf/],
  ["Nachtlauf selbst", { lauf: { ereignis: "schedule" } }, true],
  ["PR nach production", { lauf: { basis: "production" } }, true],
  ["alles neu gestartet", { lauf: { versuch: 2 } }, true],
  ["Versuch unlesbar", { lauf: { versuch: NaN } }, true],
];
for (const [name, fall, soll, warnung] of FAELLE) {
  const ist = await frage(fall);
  assert.equal(ist.noetig, soll, name);
  if (warnung) assert.match(ist.warnung ?? "", warnung, name);
  else assert.equal(ist.warnung, undefined, name);
}
// Ein Fehler der API darf nie als "nicht nötig" enden; "pruefen" fängt ihn und lässt e2e laufen.
for (const wo of ["naechte", "artifacts", "jobs"]) await assert.rejects(frage({ [wo]: FEHLER }), `Fehler bei ${wo}`);
const ausgabe = execFileSync(process.execPath, ["scripts/ci/e2e-merker.mjs", "pruefen"], {
  encoding: "utf8",
  env: { PATH: process.env.PATH, EREIGNIS: "pull_request", BASIS: "main", GITHUB_RUN_ATTEMPT: "1", GITHUB_API_URL: "http://127.0.0.1:1", GITHUB_REPOSITORY: "x/y" },
});
assert.match(ausgabe, /^schluessel=[0-9a-f]{64}\nnoetig=true$/m, "ohne API läuft e2e, der Schlüssel steht trotzdem da");

// --- Liest etwas, das "e2e" ausführt, einen neutralen Pfad? ----------------------
// In der CI fehlen die Dateien dann (Schritt "Neutrale Dateien entfernen"). Hier fällt es früher auf, auch lokal. Vitest, pgTAP und
// Deno-Tests dürfen: Sie laufen in "verify", und das läuft bei jedem PR.
const AUSGEFUEHRT = /^(apps\/web\/|packages\/[^/]+\/src\/|supabase\/|scripts\/e2e)/;
const NUR_IN_VERIFY = /^supabase\/(tests|functions\/_tests)\/|\.test\.\w+$|\.(md|png|jpe?g|webp|svg|ico|woff2?)$/;
const ZIEL = String.raw`(?:apps\/(?:ios|android)|docs|\.agents|(?:AGENTS|CONTRIBUTING|README)\.md)(?=[\/"'${"`"}\s)]|$)`;
const ZUGRIFF = new RegExp([
  String.raw`["'${"`"}](?:\.{1,2}\/)*${ZIEL}`, // "docs/…", "../../docs/…", join(wurzel, "docs", …)
  String.raw`(?:\.\.|\}|\$\w+)\/${ZIEL}`, // ../docs, ${wurzel}/docs, $WURZEL/docs
  String.raw`["']apps["'],\s*["'](?:ios|android)["']`, // join(wurzel, "apps", "ios")
].join("|"));
for (const [zeile, soll] of [
  [`readFileSync("docs/native/app-api.json")`, true], [`join(WURZEL, "docs", "begriffe.md")`, true], [`import x from "../../../docs/x.json"`, true],
  ["`${WURZEL}/apps/ios/x`", true], [`cat "$WURZEL/docs/x"`, true], [`join(WURZEL, "apps", "android")`, true], [`url(../../../../docs/bild.png)`, true],
  [`resolve(WURZEL, "AGENTS.md")`, true], [`// siehe docs/design/web.md`, false], [` * (docs/begriffe.md)`, false], [`"/verein/docsuche"`, false],
  [`# https://supabase.com/docs/guides`, false], [`join(__dirname, "ios")`, false],
]) assert.equal(ZUGRIFF.test(zeile), soll, zeile);

const git = (...args) => execFileSync("git", args, { encoding: "utf8", maxBuffer: 1 << 28 });
const funde = [];
let gelesen = 0;
for (const eintrag of git("ls-files", "-s", "-z").split("\0").filter(Boolean)) {
  const pfad = eintrag.slice(eintrag.indexOf("\t") + 1);
  if (!AUSGEFUEHRT.test(pfad) || istNeutral(pfad) || NUR_IN_VERIFY.test(pfad)) continue;
  gelesen++;
  // Eine Verknüpfung (Modus 120000) hat als Inhalt ihr Ziel.
  const text = eintrag.startsWith("120000") ? `"${git("cat-file", "blob", eintrag.split(" ")[1])}"` : readFileSync(pfad, "utf8");
  text.split("\n").forEach((zeile, i) => ZUGRIFF.test(zeile) && funde.push(`${pfad}:${i + 1}: ${zeile.trim().slice(0, 160)}`));
}
assert.ok(gelesen > 300, `nur ${gelesen} Dateien gelesen`);
if (funde.length) {
  process.stderr.write(`e2e lässt sich überspringen, wenn sich nur neutrale Pfade ändern (NEUTRAL in scripts/ci/e2e-merker.mjs).\nHier greift Code, den e2e ausführt, auf einen zu. Den Zugriff entfernen oder den Pfad aus NEUTRAL nehmen:\n${funde.join("\n")}\n`);
  process.exit(1);
}
process.stdout.write(`ok (${FAELLE.length} Fälle, ${gelesen} Dateien ohne Zugriff auf neutrale Pfade)\n`);
