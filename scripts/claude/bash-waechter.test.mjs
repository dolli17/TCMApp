#!/usr/bin/env node
/** Fälle für den Bash-Wächter. Aufruf: node scripts/claude/bash-waechter.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import { pruefe } from "./bash-waechter.mjs";

const stufe = (befehl, cloud = false) => pruefe(befehl, { cloud })?.stufe ?? "frei";

const FAELLE = [
  // Verboten
  ["pnpm exec supabase db push", "verboten"],
  ["cd supabase && supabase db push --dry-run", "verboten"],
  ["sh -c 'supabase functions deploy member-login'", "verboten"],
  ["supabase link --project-ref abc", "verboten"],
  ["supabase secrets set FOO=bar", "verboten"],
  ["supabase db reset --linked", "verboten"],
  ["git push origin main", "verboten"],
  ["git push origin HEAD:production", "verboten"],
  ["git push --force origin main", "verboten"],
  ["git push origin v1.2.0", "verboten"],
  ["git push --tags", "verboten"],
  ["git tag v1.0.0", "verboten"],
  ["git tag -a v1.0.0 -m x", "verboten"],
  ["ssh deploy@example.org tcm-deploy prod abc", "verboten"],
  ["scp datei root@example.org:/tmp", "verboten"],
  ["./deploy/web/deploy.sh prod v1.0.0", "verboten"],
  ["gh secret set SUPABASE_ACCESS_TOKEN", "verboten"],
  ["gh release create v1.0.0", "verboten"],
  ["gh repo edit --visibility private", "verboten"],
  // Nachfragen
  ["gh pr merge 12 --squash", "nachfragen"],
  ["gh run rerun 123 --failed", "nachfragen"],
  ["gh workflow run Deploy", "nachfragen"],
  ["gh api -X DELETE repos/a/b/rulesets/1", "nachfragen"],
  ["gh api repos/a/b/issues -f title=x", "nachfragen"],
  ["pnpm exec supabase migration list --linked", "nachfragen"],
  ["pnpm exec supabase functions list --project-ref abc", "nachfragen"],
  ["git push --force-with-lease origin feature/x", "nachfragen"],
  // Frei
  ["pnpm verify:ci", "frei"],
  ["pnpm db:reset", "frei"],
  ["pnpm exec supabase status -o env", "frei"],
  ["pnpm exec supabase start -x studio", "frei"],
  ["pnpm exec supabase migration new thema", "frei"],
  ["git push -u origin feature/mainmenue", "frei"],
  ["git push origin fix/production-hinweis", "frei"],
  ["git tag", "frei"],
  ["git tag -l 'v*'", "frei"],
  ["git log origin/main..HEAD", "frei"],
  ["gh pr create --base main --title x", "frei"],
  ["gh api repos/a/b/rulesets", "frei"],
  ["gh release list", "frei"],
  // Zitierter Text ist kein Aufruf
  ["grep -rn 'supabase db push' docs", "frei"],
  ['git commit -m "Doku: supabase db push nur im Workflow"', "frei"],
  ["gh pr create --title x --body \"$(cat <<'EOF'\nKein git push origin main mehr.\nEOF\n)\"", "frei"],
  // ... außer er geht an eine Shell
  ['bash -c "git push origin main"', "verboten"],
  ["eval 'gh pr merge 3'", "nachfragen"],
];

// In Cloud-Sitzungen: die Schreibaufrufe der Routine (docs/routine-tickets.md)
const CLOUD = [
  // Frei: PR anlegen, Titel und Text ändern, kommentieren
  ["gh api repos/dolli17/TCMApp/pulls -X POST -f title=\"Web: x (TCM-1)\" -f head=claude/tcm-1-x -f base=main -F body=@/tmp/pr.md", "frei"],
  ["gh api repos/dolli17/tcmapp/pulls -f title=x -f head=claude/x -f base=main -F body=@/tmp/pr.md --jq .html_url", "frei"],
  ["gh api --method POST /repos/dolli17/TCMApp/pulls --input /tmp/pr.json", "frei"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 -F body=@/tmp/pr.md", "frei"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 -f title='Neuer Titel'", "frei"],
  ["gh api repos/dolli17/TCMApp/issues/184/comments -F body=@/tmp/antwort.md -q .html_url", "frei"],
  ["cd /home/user/TCMApp && gh api repos/dolli17/TCMApp/issues/184/comments -F body=@/tmp/a.md | jq -r .id", "frei"],
  // Nachfragen: alles andere
  ["gh api -X PUT repos/dolli17/TCMApp/pulls/184/merge", "nachfragen"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 -f base=production", "nachfragen"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 -f state=closed", "nachfragen"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 --input /tmp/x.json", "nachfragen"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/184 -f 'base=production'", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/184/labels -f labels[]=x", "nachfragen"],
  ["gh api -X DELETE repos/dolli17/TCMApp/issues/comments/1", "nachfragen"],
  ["gh api repos/andere/repo/pulls -f title=x -f head=a -f base=main", "nachfragen"],
  ["gh api \"repos/dolli17/TCMApp/pulls\" -f title=x", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/pulls -f title=$(gh pr merge 1) -f head=a", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/tmp/a.md && gh pr merge 1", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/tmp/a.md ; git push --force origin claude/x", "nachfragen"],
  ["GH_TOKEN=x gh api repos/dolli17/TCMApp/pulls -f title=x", "nachfragen"],
  // Zeilenfortsetzung mit "\" ist ein Befehl (Befund der Prüfung zu #186)
  ["gh api repos/dolli17/TCMApp/pulls/184/merge \\\n  -X PUT -f merge_method=squash", "nachfragen"],
  ["git push \\\n  --force origin claude/x", "nachfragen"],
  ["gh api -X PATCH repos/dolli17/TCMApp/pulls/1 -f title=x -F body=@/tmp/b.md \\\n  -f base=production", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/pulls \\\n  -f title=x -f head=claude/x -f base=main \\\n  -F body=@/tmp/pr.md", "frei"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/tmp/a.md\ngh api -X PUT repos/dolli17/TCMApp/pulls/1/merge", "nachfragen"],
  // Dateien nur aus /tmp
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@.env", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/home/user/.config/gh/hosts.yml", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/tmp/../home/user/.env", "nachfragen"],
  ["gh api --method POST repos/dolli17/TCMApp/pulls --input .env", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments --field body=@.env", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments --field body=@/home/user/x", "nachfragen"],
  ["gh api repos/dolli17/TCMApp/issues/1/comments --field body=@/tmp/a.md", "frei"],
  // Verboten bleibt verboten
  ["gh api repos/dolli17/TCMApp/issues/1/comments -F body=@/tmp/a.md && git push origin main", "verboten"],
];

let fehler = 0;
const pruefeFall = (befehl, soll, cloud) => {
  const ist = stufe(befehl, cloud);
  if (ist !== soll) {
    fehler++;
    process.stderr.write(`FEHLER  ${cloud ? "[cloud] " : ""}${befehl}\n        soll ${soll}, ist ${ist}\n`);
  }
};
for (const [befehl, soll] of FAELLE) pruefeFall(befehl, soll, false);
// Ohne Cloud ändert sich nichts: jeder Schreibaufruf fragt nach.
for (const [befehl, soll] of CLOUD) pruefeFall(befehl, soll === "frei" ? "nachfragen" : soll, false);
// In der Cloud gelten die bisherigen Fälle weiter, dazu die Ausnahme.
for (const [befehl, soll] of FAELLE) pruefeFall(befehl, soll, true);
for (const [befehl, soll] of CLOUD) pruefeFall(befehl, soll, true);
const anzahl = 2 * (FAELLE.length + CLOUD.length);
assert.equal(fehler, 0, `${fehler} von ${anzahl} Fällen falsch`);
process.stdout.write(`${anzahl} Fälle bestanden\n`);
