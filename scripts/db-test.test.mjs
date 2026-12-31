// Fälle für scripts/db-test.mjs:  node scripts/db-test.test.mjs
import assert from "node:assert/strict";
import process from "node:process";
import { auswaehlen, funktionen, ladbar, urteil, zerlegen } from "./db-test.mjs";

let n = 0;
const fall = (name, f) => { f(); n += 1; };

const sql = `
create or replace function tests.helfer(p_tag date default null) returns void language sql as $f$ select 1; $f$;

create or replace function tests.test_a()
returns setof text language plpgsql as $f$
begin
  return next ok(true, 'eins');
  -- return next ok(true, 'auskommentiert');
  return next ok(true, 'zwei');
  if spaet then
    if sehr_spaet then perform 1; end if;
    return next pass('nur nachts');
  end if;
  return next ok(true, 'drei');
end; $f$;
`;
const [a, ...rest] = funktionen("07_x.sql", sql);

fall("findet Testfunktionen mit Ort und Mindestzahl der Prüfungen", () => {
  assert.deepEqual(a, { name: "test_a", datei: "07_x.sql", zeile: 4, mindestens: 3 });
  assert.deepEqual(rest, []);
});

fall("zählt eine Schleife einmal und den Fehlerzweig nicht", () => {
  const rumpf = "begin for i in 1..2 loop return next ok(true); end loop; begin perform 1; exception when others then return next fail(); end; return next ok(true); end;";
  assert.equal(funktionen("07_x.sql", `create function tests.test_c() returns setof text language plpgsql as $$ ${rumpf} $$;`)[0].mindestens, 2);
});

fall("erkennt andere Schreibweisen und lädt ohne or replace, damit Postgres doppelte Namen ablehnt", () => {
  const anders = '  CREATE OR\nREPLACE FUNCTION "tests".test_a() returns setof text language sql as $$ select 1; $$;\n';
  assert.equal(funktionen("07_x.sql", anders)[0].name, "test_a");
  const geladen = ladbar(`${sql}${anders}create or replace function private.x() …`);
  assert.equal(geladen.match(/create\s+function "?tests"?\./gi).length, 3);
  assert.equal(geladen.match(/or replace/gi).length, 1);
});
fall("lädt ohne den Schluss für supabase test db", () => {
  const schluss = "select extensions.plan(1);\nselect extensions.pass('x eingespielt');\nselect * from extensions.finish();\n";
  assert.equal(ladbar(schluss).trim(), "");
});

const tests = [a, { ...a, name: "test_a_lang", datei: "26_theke.sql" }, { ...a, name: "test_b", datei: "26_theke.sql" }];
const namen = (...muster) => auswaehlen(tests, muster).map((t) => t.name);
fall("wählt den genauen Namen vor allen, die ihn enthalten", () => assert.deepEqual(namen("test_a"), ["test_a"]));
fall("wählt über einen Teil von Datei oder Funktion", () => {
  assert.deepEqual(namen("supabase/tests/26_theke.sql"), ["test_a_lang", "test_b"]);
  assert.deepEqual(namen("a_lang", "07"), ["test_a", "test_a_lang"]);
});
fall("meldet jeden Namen ohne Treffer", () => assert.throws(() => namen("test_a", "tippfehler"), /tippfehler/));

const ausgabe = (innen, gesamt = "ok") => ["# Subtest: tests.test_a()", ...innen.map((z) => `    ${z}`), `${gesamt} 1 - tests.test_a`, "1..1"];
const fehler = (...x) => urteil(a, zerlegen(ausgabe(...x)).test_a).fehler;

fall("grün", () => assert.deepEqual(urteil(a, zerlegen(ausgabe(["ok 1 - eins", "ok 2 - zwei", "ok 3 - drei", "1..3"])).test_a), { pruefungen: 3, fehler: "" }));
fall("rote Prüfung", () => assert.equal(fehler(["ok 1 - eins", "not ok 2 - zwei", "1..2"], "not ok"), "rote Prüfung"));
fall("Ausnahme im Test", () => assert.equal(fehler(["# Test died: P0001: Absturz"], "not ok"), "abgebrochen"));
fall("verlorene Zeile", () => assert.match(fehler(["ok 1 - eins", "1..2"]), /1 Prüfungen gelesen, pgTAP nennt 2/));
fall("weniger Prüfungen als im Quelltext", () => assert.match(fehler(["ok 1 - eins", "1..1"]), /mindestens 3/));
fall("kein Ergebnis", () => {
  assert.equal(urteil(a, undefined).fehler, "nicht gelaufen");
  assert.equal(urteil(a, zerlegen(["# Subtest: tests.test_a()", "    ok 1 - eins"]).test_a).fehler, "ohne Ergebnis");
});

process.stdout.write(`${n} Fälle bestanden\n`);
