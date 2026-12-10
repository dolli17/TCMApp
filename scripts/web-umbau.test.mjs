// Fälle für scripts/web-umbau.mjs:  node --test scripts/web-umbau.test.mjs
import assert from "node:assert/strict";
import { test } from "node:test";
import { bereich, listeLesen, vergleichen, zerlegen } from "./web-umbau.mjs";

const AUSGABE = [
  "src/app/layout.tsx(73,41): error TS2345: Argument of type '\"x\"' is not assignable to parameter of type '\"y\"'.",
  "src/app/layout.tsx(95,13): error TS2769: No overload matches this call.",
  "  Overload 1 of 2, '(relation: \"personen\"): PostgrestQueryBuilder', gave the following error.",
  "    Argument of type '\"members\"' is not assignable.",
  "src/components/Karte.tsx(1,1): error TS2307: Cannot find module '@/lib/weg'.",
  "../../packages/core/src/x.ts(2,3): error TS2322: Type 'string' is not assignable to type 'number'.",
  "error TS5023: Unknown compiler option 'foo'.",
  "",
].join("\n");

test("zerlegen ordnet Meldungen ihrer Datei zu, ab der Wurzel des Repos", () => {
  const { dateien } = zerlegen(AUSGABE);
  assert.deepEqual([...dateien.keys()], [
    "apps/web/src/app/layout.tsx",
    "apps/web/src/components/Karte.tsx",
    "packages/core/src/x.ts",
  ]);
  assert.equal(dateien.get("apps/web/src/app/layout.tsx").length, 2);
});

test("eingerückte Zeilen gehören zur Meldung davor", () => {
  const { dateien } = zerlegen(AUSGABE);
  const zweite = dateien.get("apps/web/src/app/layout.tsx")[1];
  assert.match(zweite, /^src\/app\/layout\.tsx\(95,13\)/);
  assert.match(zweite, /Overload 1 of 2/);
  assert.match(zweite, /"members"/);
});

test("Meldungen ohne Datei landen getrennt", () => {
  const { ohneDatei } = zerlegen(AUSGABE);
  assert.deepEqual(ohneDatei, ["error TS5023: Unknown compiler option 'foo'."]);
});

test("leere Ausgabe heißt: keine Fehler", () => {
  const { dateien, ohneDatei } = zerlegen("");
  assert.equal(dateien.size, 0);
  assert.equal(ohneDatei.length, 0);
});

test("Windows-Pfade und Zeilenenden", () => {
  const { dateien } = zerlegen("src\\lib\\a.ts(1,1): error TS1005: ';' expected.\r\n");
  assert.deepEqual([...dateien.keys()], ["apps/web/src/lib/a.ts"]);
});

test("listeLesen überspringt leere Zeilen und Kommentare", () => {
  assert.deepEqual(listeLesen("# Kopf\napps/web/a.ts\n\n  apps/web/b.ts  \n"), ["apps/web/a.ts", "apps/web/b.ts"]);
});

test("vergleichen: neu, verschwunden, fertig, offen", () => {
  const fehler = new Map([
    ["apps/web/src/a.ts", ["f"]],
    ["apps/web/src/neu.ts", ["f"]],
  ]);
  const liste = ["apps/web/src/a.ts", "apps/web/src/fertig.ts", "apps/web/src/weg.ts"];
  const gibtEs = (p) => p !== "apps/web/src/weg.ts";
  assert.deepEqual(vergleichen(fehler, liste, gibtEs), {
    neu: ["apps/web/src/neu.ts"],
    verschwunden: ["apps/web/src/weg.ts"],
    fertig: ["apps/web/src/fertig.ts"],
    offen: ["apps/web/src/a.ts"],
  });
});

test("bereich fasst nach Ordnern zusammen", () => {
  assert.equal(bereich("apps/web/src/app/admin/mitglieder/page.tsx"), "app/admin");
  assert.equal(bereich("apps/web/src/app/page.tsx"), "app (Wurzel)");
  assert.equal(bereich("apps/web/src/components/X.tsx"), "components");
  assert.equal(bereich("apps/web/src/lib/konto.ts"), "lib");
});
