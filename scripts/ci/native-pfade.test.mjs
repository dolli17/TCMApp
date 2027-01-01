#!/usr/bin/env node
/**
 * Die nativen Apps binden Dateien von außerhalb ihres Ordners ein. Ändert ein PR eine davon, müssen ihre Tests laufen
 * (ci.yml, Job "native-aenderungen"). Hier fällt auf, wenn dort ein Pfad fehlt. Aufruf: node scripts/ci/native-pfade.test.mjs
 */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import process from "node:process";

const ci = readFileSync(".github/workflows/ci.yml", "utf8");
const muster = (name) => new RegExp(new RegExp(`^ +${name}='([^']+)'$`, "m").exec(ci)[1]);
const LOEST_AUS = { ios: [muster("GEMEINSAM"), muster("IOS")], android: [muster("GEMEINSAM"), muster("ANDROID")] };

const dateien = execFileSync("git", ["ls-files", "-z"], { encoding: "utf8" }).split("\0");
const fehlt = [];
for (const [app, quellen, mindestens] of [["ios", /^apps\/ios\/project\.yml$/, 5], ["android", /^apps\/android\/.*\.gradle\.kts$/, 6]]) {
  const pfade = new Set();
  for (const quelle of dateien.filter((d) => quellen.test(d))) {
    for (const [verweis] of readFileSync(quelle, "utf8").matchAll(/(?:\.\.\/){2,}[\w./-]+/g)) pfade.add(join(dirname(quelle), verweis));
  }
  assert.ok(pfade.size >= mindestens, `${app}: nur ${pfade.size} Verweise nach außen gefunden`);
  for (const pfad of pfade) {
    const betroffen = dateien.filter((d) => d === pfad || d.startsWith(`${pfad}/`));
    assert.ok(betroffen.length > 0, `${app}: ${pfad} gibt es nicht`);
    if (!betroffen.every((d) => LOEST_AUS[app].some((m) => m.test(d)))) fehlt.push(`${app}: ${pfad}`);
  }
}
if (fehlt.length) {
  process.stderr.write(`Diese Pfade bindet eine App ein, aber ihr CI-Job läuft bei einer Änderung nicht (ci.yml, "Geänderte Pfade"):\n${fehlt.join("\n")}\n`);
  process.exit(1);
}
process.stdout.write("ok\n");
