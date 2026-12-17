#!/usr/bin/env node
/** Fälle für die PR-Einordnung. Aufruf: node scripts/pruefung/risiko.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import { klassifiziere, MAX_ZEILEN, zaehleZeilen } from "./risiko.mjs";

const stufe = (...pfade) => klassifiziere(pfade.map((filename) => ({ filename }))).stufe;
const gruende = (...pfade) => klassifiziere(pfade.map((filename) => ({ filename }))).gruende;

const FAELLE = [
  // Grün: nur Doku und Bilder (kein KI-Prüfer nötig)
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
  // Gelb (mit Prüfschwerpunkt, aber keine automatische Sperre mehr): Regeln, Prüfer, Deploy, Migrationen, Anmeldung
  [[".github/workflows/ci.yml"], "gelb"],
  [[".github/PULL_REQUEST_TEMPLATE.md"], "gelb"],
  [[".agents/skills/full-send/SKILL.md"], "gelb"],
  [["scripts/claude/sitzung-start.sh"], "gelb"],
  [["scripts/pruefung/auftrag.md"], "gelb"],
  [["scripts/ci-lokal.sh"], "gelb"],
  [["scripts/ci/maven-spiegel.sh"], "gelb"],
  [["supabase/migrations/20261202000000_x.sql"], "gelb"],
  [["apps/web/src/app/page.tsx", "supabase/migrations/x.sql"], "gelb"],
  [["AGENTS.md"], "gelb"],
  [["apps/ios/AGENTS.md"], "gelb"],
  [["docs/pruefung.md"], "gelb"],
  [["supabase/config.toml"], "gelb"],
  [["supabase/functions/member-login/index.ts"], "gelb"],
  [["apps/web/src/middleware.ts"], "gelb"],
  [["apps/web/src/lib/supabase/server.ts"], "gelb"],
  [["apps/web/src/lib/sicherheit.ts"], "gelb"],
  [["deploy/web/deploy.sh"], "gelb"],
  [["CONTRIBUTING.md"], "gelb"],
  [["package.json"], "gelb"],
  [[".mcp.json"], "gelb"],
  [["skills-lock.json"], "gelb"],
  [["apps/web/package.json"], "gelb"],
  [["apps/web/src/app/page.tsx", "supabase/config.toml"], "gelb"],
];

let fehler = 0;
for (const [pfade, soll] of FAELLE) {
  const ist = stufe(...pfade);
  if (ist !== soll) {
    fehler++;
    process.stderr.write(`FEHLER  ${pfade.join(", ")}\n        soll ${soll}, ist ${ist}\n`);
  }
}

const pruefe = (name, ist, soll) => {
  try { assert.deepEqual(ist, soll); } catch { fehler++; process.stderr.write(`FEHLER  ${name}\n        soll ${soll}, ist ${ist}\n`); }
};

// Schwerpunkte liefern Hinweise für den Prüfer (und verhindern `gruen`), sperren aber nicht.
pruefe("AGENTS.md liefert Schwerpunkt-Hinweis", gruende("AGENTS.md").length, 1);
pruefe(".agents/ liefert Schwerpunkt-Hinweis", gruende(".agents/skills/council/SKILL.md").length, 1);
pruefe("Migration liefert Schwerpunkt-Hinweis", gruende("supabase/migrations/20261202000000_x.sql").length, 1);
pruefe("Normaler Code hat keinen Schwerpunkt-Hinweis", gruende("apps/web/src/components/KapselFeld.tsx").length, 0);

// Branch und Größe
const code = (zeilen, filename = "apps/web/src/app/page.tsx") => ({ filename, additions: zeilen, deletions: 0 });
pruefe("fix-Branch bleibt gelb ohne Hinweis", klassifiziere([code(10)], { branch: "fix/tcm-1-x" }), { stufe: "gelb", gruende: [] });
pruefe("feature-Branch bleibt gelb mit Hinweis", klassifiziere([code(10)], { branch: "feature/tcm-1-x" }), { stufe: "gelb", gruende: ["Feature-Branch: feature/tcm-1-x"] });
pruefe("feature-Branch nur mit Doku bleibt grün", klassifiziere([{ filename: "docs/begriffe.md" }], { branch: "feature/x" }).stufe, "gruen");
pruefe("genau an der Grenze ohne Größenhinweis", klassifiziere([code(MAX_ZEILEN)]).gruende.length, 0);
pruefe("über der Grenze gelb mit Hinweis", klassifiziere([code(MAX_ZEILEN + 1)]).stufe, "gelb");
pruefe("dazu und weg zählen zusammen", /1100 geänderte Zeilen/.test(klassifiziere([{ filename: "a.ts", additions: 600, deletions: 500 }]).gruende[0]), true);
pruefe("Tests, Erzeugtes und Doku zählen nicht", zaehleZeilen([
  code(5000, "apps/web/e2e/buchung.spec.ts"), code(5000, "supabase/tests/10_x.sql"), code(5000, "packages/core/src/buchung.test.ts"),
  code(5000, "apps/android/kern/src/test/kotlin/XTest.kt"), code(5000, "apps/ios/TCMuckensturmTests/XTests.swift"),
  code(5000, "pnpm-lock.yaml"), code(5000, "packages/core/src/database.types.ts"), code(5000, "packages/core/golden/x.json"),
  code(5000, "packages/ui/generated/tokens.css"), code(5000, "docs/native/app-api.json"), code(5000, "docs/goLive.md"), code(7),
]), 7);
pruefe("großer PR nur aus Tests bleibt gelb ohne Hinweis", klassifiziere([code(5000, "supabase/tests/10_x.sql")]), { stufe: "gelb", gruende: [] });
pruefe("Grund nennt die Zeilenzahl", /1200 geänderte Zeilen/.test(klassifiziere([code(1200)]).gruende[0]), true);

// Eine Umbenennung aus einem Schwerpunkt heraus wird nicht als grün übersprungen.
const umbenannt = klassifiziere([{ filename: "docs/alt.md", previous_filename: ".github/workflows/ci.yml" }]);
pruefe("Umbenennung aus .github/ bleibt gelb", umbenannt.stufe, "gelb");
pruefe("Umbenennung aus .github/ nennt Schwerpunkt", umbenannt.gruende.length, 1);

// Ohne Dateien ist nichts grün.
pruefe("leerer PR nicht grün", klassifiziere([]).stufe, "gelb");

// Gründe nennen jeden Pfad einmal.
const g = klassifiziere([{ filename: "deploy/web/a.sh" }, { filename: "deploy/web/b.sh" }]).gruende;
assert.deepEqual(g, ["Deploy auf den Server: deploy/web/a.sh, deploy/web/b.sh"]);

assert.equal(fehler, 0, `${fehler} Fälle falsch`);
process.stdout.write(`${FAELLE.length + 17} Fälle bestanden\n`);
