#!/usr/bin/env node
/** Fälle für die Risikoklassen. Aufruf: node scripts/pruefung/risiko.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import { klassifiziere } from "./risiko.mjs";

const stufe = (...pfade) => klassifiziere(pfade.map((filename) => ({ filename }))).stufe;

const FAELLE = [
  // Grün: nur Doku und Bilder
  [["docs/begriffe.md"], "gruen"],
  [["apps/web/docs/tcm54-telefon-hell.png", "docs/design/ios-stil.md"], "gruen"],
  // Gelb: normaler Code
  [["apps/web/src/components/KapselFeld.tsx"], "gelb"],
  [["docs/begriffe.md", "packages/core/src/buchung.ts"], "gelb"],
  [["apps/android/app/src/main/kotlin/Start.kt"], "gelb"],
  [["supabase/tests/buchung.test.sql"], "gelb"],
  [["supabase/functions/notification-mails/index.ts"], "gelb"],
  // Rot: Regeln, Prüfer, Datenbank, Anmeldung, Abhängigkeiten
  [[".github/workflows/ci.yml"], "rot"],
  [[".github/PULL_REQUEST_TEMPLATE.md"], "rot"],
  [[".claude/settings.json"], "rot"],
  [["scripts/claude/bash-waechter.mjs"], "rot"],
  [["scripts/pruefung/auftrag.md"], "rot"],
  [["scripts/ci-lokal.sh"], "rot"],
  [["CLAUDE.md"], "rot"],
  [["apps/ios/CLAUDE.md"], "rot"],
  [["docs/routine-tickets.md"], "rot"],
  [["supabase/migrations/20261202000000_x.sql"], "rot"],
  [["supabase/config.toml"], "rot"],
  [["supabase/functions/member-login/index.ts"], "rot"],
  [["apps/web/src/middleware.ts"], "rot"],
  [["apps/web/src/lib/supabase/server.ts"], "rot"],
  [["apps/web/src/lib/sicherheit.ts"], "rot"],
  [["pnpm-lock.yaml"], "rot"],
  [["deploy/web/deploy.sh"], "rot"],
  [["CONTRIBUTING.md"], "rot"],
  [["package.json"], "rot"],
  [[".mcp.json"], "rot"],
  [["skills-lock.json"], "rot"],
  [["apps/web/package.json"], "gelb"],
  [["apps/web/src/app/page.tsx", "supabase/migrations/x.sql"], "rot"],
];

let fehler = 0;
for (const [pfade, soll] of FAELLE) {
  const ist = stufe(...pfade);
  if (ist !== soll) {
    fehler++;
    process.stderr.write(`FEHLER  ${pfade.join(", ")}\n        soll ${soll}, ist ${ist}\n`);
  }
}

// Eine Umbenennung aus einem roten Pfad heraus bleibt rot.
const umbenannt = klassifiziere([{ filename: "docs/alt.md", previous_filename: ".github/workflows/ci.yml" }]);
if (umbenannt.stufe !== "rot") { fehler++; process.stderr.write("FEHLER  Umbenennung aus .github/ nicht rot\n"); }

// Ohne Dateien ist nichts grün.
if (klassifiziere([]).stufe !== "gelb") { fehler++; process.stderr.write("FEHLER  leerer PR nicht gelb\n"); }

// Gründe nennen jeden Pfad einmal.
const g = klassifiziere([{ filename: "supabase/migrations/a.sql" }, { filename: "supabase/migrations/b.sql" }]).gruende;
assert.deepEqual(g, ["Migration (Schema, RLS, Rechte): supabase/migrations/a.sql, supabase/migrations/b.sql"]);

assert.equal(fehler, 0, `${fehler} Fälle falsch`);
process.stdout.write(`${FAELLE.length + 3} Fälle bestanden\n`);
