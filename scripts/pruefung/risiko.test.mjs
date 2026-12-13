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
  // Gelb seit 13.12.2026: Migrationen und Abhängigkeiten
  [["supabase/migrations/20261202000000_x.sql"], "gelb"],
  [["apps/web/src/app/page.tsx", "supabase/migrations/x.sql"], "gelb"],
  [["pnpm-lock.yaml"], "gelb"],
  [["apps/android/gradle/libs.versions.toml"], "gelb"],
  [["apps/ios/TCM.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"], "gelb"],
  // Rot: Regeln, Prüfer, Deploy, Anmeldung
  [[".github/workflows/ci.yml"], "rot"],
  [[".github/PULL_REQUEST_TEMPLATE.md"], "rot"],
  [[".claude/settings.json"], "rot"],
  [["scripts/claude/sitzung-start.sh"], "rot"],
  [["scripts/pruefung/auftrag.md"], "rot"],
  [["scripts/ci-lokal.sh"], "rot"],
  [["CLAUDE.md"], "rot"],
  [["apps/ios/CLAUDE.md"], "rot"],
  [["docs/routine-tickets.md"], "rot"],
  [["docs/pruefung.md"], "rot"],
  [["supabase/config.toml"], "rot"],
  [["supabase/functions/member-login/index.ts"], "rot"],
  [["apps/web/src/middleware.ts"], "rot"],
  [["apps/web/src/lib/supabase/server.ts"], "rot"],
  [["apps/web/src/lib/sicherheit.ts"], "rot"],
  [["deploy/web/deploy.sh"], "rot"],
  [["CONTRIBUTING.md"], "rot"],
  [["package.json"], "rot"],
  [[".mcp.json"], "rot"],
  [["skills-lock.json"], "rot"],
  [["apps/web/package.json"], "gelb"],
  [["apps/web/src/app/page.tsx", "supabase/config.toml"], "rot"],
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
const g = klassifiziere([{ filename: "deploy/web/a.sh" }, { filename: "deploy/web/b.sh" }]).gruende;
assert.deepEqual(g, ["Deploy auf den Server: deploy/web/a.sh, deploy/web/b.sh"]);

assert.equal(fehler, 0, `${fehler} Fälle falsch`);
process.stdout.write(`${FAELLE.length + 3} Fälle bestanden\n`);
