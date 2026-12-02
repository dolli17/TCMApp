// Fälle für scripts/e2e-flaky.mjs:  node scripts/e2e-flaky.test.mjs
import assert from "node:assert/strict";
import process from "node:process";
import { wackelnde, zusammenfassung } from "./e2e-flaky.mjs";

let n = 0;
const fall = (name, f) => { f(); n += 1; };

const bericht = {
  suites: [{
    title: "ablaeufe.spec.ts", file: "ablaeufe.spec.ts", specs: [],
    suites: [{
      title: "Ein Konto pro Browser", file: "ablaeufe.spec.ts",
      specs: [
        { title: "meldet Tab 1 ab", file: "ablaeufe.spec.ts", line: 170, tests: [{ status: "flaky", results: [
          { status: "failed", error: { message: "\u001b[31mError: expect(page).toHaveURL(expected) failed\u001b[39m\nmehr" } },
          { status: "passed" },
        ] }] },
        { title: "bleibt angemeldet", file: "ablaeufe.spec.ts", line: 190, tests: [{ status: "expected", results: [{ status: "passed" }] }] },
        { title: "scheitert echt", file: "ablaeufe.spec.ts", line: 200, tests: [{ status: "unexpected", results: [{ status: "failed" }, { status: "failed" }] }] },
      ],
    }],
  }],
};

fall("findet nur flaky, nicht bestanden oder echt gescheitert", () => {
  const f = wackelnde(bericht);
  assert.equal(f.length, 1);
  assert.equal(f[0].titel, "Ein Konto pro Browser › meldet Tab 1 ab");
  assert.equal(f[0].datei, "ablaeufe.spec.ts");
  assert.equal(f[0].zeile, 170);
});
fall("erster Fehler ohne Farbcodes und nur erste Zeile", () =>
  assert.equal(wackelnde(bericht)[0].fehler, "Error: expect(page).toHaveURL(expected) failed"));
fall("leerer Bericht", () => assert.deepEqual(wackelnde({}), []));
fall("Zusammenfassung leer ohne Funde", () => assert.equal(zusammenfassung([]), ""));
fall("Zusammenfassung maskiert senkrechte Striche", () =>
  assert.match(zusammenfassung([{ titel: "a | b", datei: "x.ts", zeile: 1, fehler: "" }]), /a \\\| b/));

process.stdout.write(`${n} Fälle bestanden\n`);
