#!/usr/bin/env node
/** Fälle für die Risikoklassen. Aufruf: node scripts/pruefung/risiko.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import { klassifiziere, MAX_ZEILEN, zaehleZeilen } from "./risiko.mjs";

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
  // Gelb: Abhängigkeiten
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
  [["scripts/ci/maven-spiegel.sh"], "rot"],
  // Rot: Migrationen
  [["supabase/migrations/20261202000000_x.sql"], "rot"],
  [["apps/web/src/app/page.tsx", "supabase/migrations/x.sql"], "rot"],
  [["AGENTS.md"], "rot"],
  [["apps/ios/AGENTS.md"], "rot"],
  [["CLAUDE.md"], "rot"],
  [["apps/ios/CLAUDE.md"], "rot"],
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

// Branch und Größe
const pruefe = (name, ist, soll) => {
  try { assert.deepEqual(ist, soll); } catch { fehler++; process.stderr.write(`FEHLER  ${name}\n        soll ${soll}, ist ${ist}\n`); }
};
const code = (zeilen, filename = "apps/web/src/app/page.tsx") => ({ filename, additions: zeilen, deletions: 0 });
pruefe("fix-Branch bleibt gelb", klassifiziere([code(10)], { branch: "fix/tcm-1-x" }).stufe, "gelb");
pruefe("feature-Branch ist rot", klassifiziere([code(10)], { branch: "feature/tcm-1-x" }).stufe, "rot");
pruefe("feature-Branch nur mit Doku bleibt grün", klassifiziere([{ filename: "docs/begriffe.md" }], { branch: "feature/x" }).stufe, "gruen");
pruefe("genau an der Grenze gelb", klassifiziere([code(MAX_ZEILEN)]).stufe, "gelb");
pruefe("über der Grenze rot", klassifiziere([code(MAX_ZEILEN + 1)]).stufe, "rot");
pruefe("dazu und weg zählen zusammen", klassifiziere([{ filename: "a.ts", additions: 600, deletions: 500 }]).stufe, "rot");
pruefe("Tests, Erzeugtes und Doku zählen nicht", zaehleZeilen([
  code(5000, "apps/web/e2e/buchung.spec.ts"), code(5000, "supabase/tests/10_x.sql"), code(5000, "packages/core/src/buchung.test.ts"),
  code(5000, "apps/android/kern/src/test/kotlin/XTest.kt"), code(5000, "apps/ios/TCMuckensturmTests/XTests.swift"),
  code(5000, "pnpm-lock.yaml"), code(5000, "packages/core/src/database.types.ts"), code(5000, "packages/core/golden/x.json"),
  code(5000, "packages/ui/generated/tokens.css"), code(5000, "docs/native/app-api.json"), code(5000, "docs/goLive.md"), code(7),
]), 7);
pruefe("großer PR nur aus Tests bleibt gelb", klassifiziere([code(5000, "supabase/tests/10_x.sql")]).stufe, "gelb");
pruefe("Grund nennt die Zeilenzahl", /1200 geänderte Zeilen/.test(klassifiziere([code(1200)]).gruende[0]), true);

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
