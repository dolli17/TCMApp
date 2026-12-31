// Fälle für scripts/e2e-teile.mjs:  node scripts/e2e-teile.test.mjs
import assert from "node:assert/strict";
import process from "node:process";
import { pruefe, verteile } from "./e2e-teile.mjs";

let n = 0;
const fall = (name, f) => { f(); n += 1; };

/** Bericht wie von Playwright: bericht({ "a.spec.ts": ["expected", "flaky"] }), "!" heißt test.skip. */
const bericht = (dateien) => ({
  suites: Object.entries(dateien).map(([file, staende]) => ({
    title: file, file, specs: [],
    suites: [{
      title: "Gruppe", file,
      specs: staende.map((s, i) => ({
        id: `${file}-${i}`, title: `Test ${i}`, file, line: i + 1,
        tests: [{ status: s.replace("!", ""), expectedStatus: s.endsWith("!") ? "skipped" : "passed", results: [{ duration: 1000 }] }],
      })),
    }],
  })),
});
const DATEIEN = { "a.spec.ts": ["expected", "expected"], "b.spec.ts": ["expected"], "neu.spec.ts": ["expected"] };
const alle = bericht(DATEIEN);
const teil = (name, dateien) => ({ name, alle, ergebnis: bericht(dateien) });
const { "a.spec.ts": a, ...rest } = DATEIEN;

fall("nach Dauer; jede Datei liegt auf genau einem Teil, auch eine ohne Dauer; eine gelöschte zählt nicht", () => {
  const teile = verteile(alle, { "a.spec.ts": 50, "b.spec.ts": 100, "weg.spec.ts": 999 }, 2);
  assert.deepEqual(teile.map((t) => t.dateien), [["b.spec.ts"], ["a.spec.ts", "neu.spec.ts"]]);
});
fall("ohne Dauer zählt die Zahl der Tests", () =>
  assert.deepEqual(verteile(alle, {}, 2).map((t) => t.dateien), [["a.spec.ts"], ["b.spec.ts", "neu.spec.ts"]]));

fall("vollständig, auch mit einem wackelnden Test", () =>
  assert.deepEqual(pruefe([teil("1", { "a.spec.ts": ["expected", "flaky"] }), teil("2", rest)]), { zahl: 4, fehler: [], ausgelassen: [] }));
fall("ein Teil fehlt", () =>
  assert.deepEqual(pruefe([teil("1", { "a.spec.ts": a })]).fehler, ["lief nirgends: b.spec.ts:1 Test 0", "lief nirgends: neu.spec.ts:1 Test 0"]));
fall("ein Test lief doppelt", () =>
  assert.deepEqual(pruefe([teil("1", DATEIEN), teil("2", { "b.spec.ts": ["expected"] })]).fehler, ["lief mehrmals (1, 2): b.spec.ts:1 Test 0"]));
fall("rot, nicht mehr drangekommen und unbekannt", () =>
  assert.deepEqual(pruefe([teil("1", { "a.spec.ts": ["unexpected", "skipped"], ...rest, "x.spec.ts": ["expected"] })]).fehler,
    ["nicht bestanden: a.spec.ts:1 Test 0", "nicht bestanden: a.spec.ts:2 Test 1", "steht nicht in der Liste: x.spec.ts:1 Test 0"]));
fall("test.skip ist kein Fehler, steht aber da; erst rot, dann test.skip schon", () => {
  const p = pruefe([teil("1", { "a.spec.ts": ["flaky!", "skipped!"], ...rest })]);
  assert.deepEqual([p.fehler, p.ausgelassen], [["nicht bestanden: a.spec.ts:1 Test 0"], ["übersprungen: a.spec.ts:2 Test 1"]]);
});
fall("gar nichts da ist rot", () => assert.equal(pruefe([]).fehler.length, 1));

process.stdout.write(`${n} Fälle bestanden\n`);
