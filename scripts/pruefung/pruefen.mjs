#!/usr/bin/env node
/**
 * Unabhängige Prüfung eines Pull Requests (docs/pruefung.md).
 * Läuft in .github/workflows/pruefung.yml, immer in der Fassung aus main.
 *
 * 1. PR und Commit ermitteln; nur offene PRs aus diesem Repo nach main.
 * 2. Erst wenn die CI für genau diesen Commit grün ist.
 * 3. Risikoklasse aus den Pfaden (risiko.mjs), Freigabe und Runden lesen
 *    (ablauf.mjs).
 * 4. Falls nötig: Claude prüft den Stand nur lesend, in einem eigenen
 *    Verzeichnis, ohne die Einstellungen und Hooks des PRs und ohne Token
 *    für GitHub.
 * 5. Bericht als Kommentar, Check "pruefung" auf dem Commit, Label
 *    needs-human nach dem Rundenlimit.
 *
 * Umgebung:
 *   GH_TOKEN        Token der App tcm-pruefer (Checks, Kommentare, Labels)
 *   APP_SLUG        Name der App, für die eigenen Kommentare
 *   REPO            owner/name
 *   EREIGNIS, EREIGNIS_PFAD   github.event_name und github.event_path
 *   PR_NUMMER       nur bei workflow_dispatch
 *   FREIGEBER       Konto, dessen `/freigabe <sha>` zählt (Standard dolli17)
 *   PRUEFER_MODELL  Modell für Claude (Standard claude-opus-5-5)
 *   CLAUDE_CODE_OAUTH_TOKEN   geht nur an den Claude-Prozess
 *   TROCKEN=1       nichts schreiben, nur ausgeben (zum Ausprobieren)
 */

import { execFileSync, spawnSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import {
  CHECK_NAME, LABEL_MENSCH, MAX_RUNDEN, abschluss, findeFreigabe, leseRunden, leseUrteil, marker, plane, zaehleBlockierend,
} from "./ablauf.mjs";
import { klassifiziere } from "./risiko.mjs";

const HIER = dirname(fileURLToPath(import.meta.url));
const WURZEL = join(HIER, "..", "..");
const env = process.env;
const REPO = env.REPO ?? "dolli17/TCMApp";
const FREIGEBER = env.FREIGEBER || "dolli17";
const MODELL = env.PRUEFER_MODELL || "claude-opus-5-5";
const TROCKEN = env.TROCKEN === "1";
const BOT = `${env.APP_SLUG ?? "tcm-pruefer"}[bot]`;

const log = (...t) => process.stdout.write(`${t.join(" ")}\n`);

// --- GitHub ---------------------------------------------------------------------

async function gh(methode, pfad, body) {
  const antwort = await fetch(pfad.startsWith("https://") ? pfad : `https://api.github.com/${pfad}`, {
    method: methode,
    headers: {
      authorization: `Bearer ${env.GH_TOKEN}`,
      accept: "application/vnd.github+json",
      "x-github-api-version": "2022-11-28",
      ...(body ? { "content-type": "application/json" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!antwort.ok && !(methode === "DELETE" && antwort.status === 404)) {
    throw new Error(`${methode} ${pfad}: HTTP ${antwort.status} ${(await antwort.text()).slice(0, 300)}`);
  }
  return { daten: antwort.status === 204 ? null : await antwort.json().catch(() => null), link: antwort.headers.get("link") };
}

async function alle(pfad) {
  const ergebnis = [];
  let url = `${pfad}${pfad.includes("?") ? "&" : "?"}per_page=100`;
  while (url) {
    const { daten, link } = await gh("GET", url);
    ergebnis.push(...daten);
    url = /<([^>]+)>;\s*rel="next"/.exec(link ?? "")?.[1];
  }
  return ergebnis;
}

const schreibe = (methode, pfad, body) => {
  if (TROCKEN) {
    log(`[trocken] ${methode} ${pfad}`);
    if (body?.body) log(body.body);
    if (body?.output) log(JSON.stringify(body.output, null, 2));
    return Promise.resolve({ daten: { id: 0 } });
  }
  return gh(methode, pfad, body);
};

// --- 1. PR ermitteln ------------------------------------------------------------

async function ermittlePr() {
  const ereignis = env.EREIGNIS;
  const nutzlast = env.EREIGNIS_PFAD ? JSON.parse(readFileSync(env.EREIGNIS_PFAD, "utf8")) : {};
  let nummer;
  if (ereignis === "workflow_run") {
    const lauf = nutzlast.workflow_run;
    if (lauf.event !== "pull_request") return ende("CI-Lauf gehört zu keinem PR.");
    if (lauf.conclusion !== "success") return ende(`CI ist ${lauf.conclusion}, keine Prüfung.`);
    const { daten } = await gh("GET", `repos/${REPO}/commits/${lauf.head_sha}/pulls`);
    nummer = daten.find((p) => p.state === "open" && p.head.sha === lauf.head_sha)?.number;
    if (!nummer) return ende(`Kein offener PR mit Kopf ${lauf.head_sha}.`);
  } else if (ereignis === "pull_request_target") {
    nummer = nutzlast.pull_request.number;
  } else if (ereignis === "issue_comment") {
    nummer = nutzlast.issue.number;
  } else {
    nummer = Number(env.PR_NUMMER);
  }
  const { daten: pr } = await gh("GET", `repos/${REPO}/pulls/${nummer}`);
  if (pr.state !== "open") return ende(`PR #${nummer} ist nicht offen.`);
  if (pr.base.ref !== "main") return ende(`PR #${nummer} geht nach ${pr.base.ref}, geprüft wird nur nach main.`);
  // PRs aus Forks: kein Token, kein Claude, kein Check. Ohne Check gehen sie
  // nicht durch; Lucas entscheidet selbst.
  if (pr.head.repo?.full_name !== REPO) return ende(`PR #${nummer} kommt aus einem Fork, keine Prüfung.`);
  if (pr.draft) return ende(`PR #${nummer} ist ein Entwurf.`);
  return pr;
}

// --- 2. CI grün? ----------------------------------------------------------------

async function ciGruen(sha) {
  if (env.EREIGNIS === "workflow_run") return true; // schon oben geprüft
  const { daten } = await gh("GET", `repos/${REPO}/actions/runs?head_sha=${sha}&event=pull_request&per_page=50`);
  const ci = daten.workflow_runs.filter((r) => r.name === "CI").sort((a, b) => b.run_number - a.run_number)[0];
  return ci?.status === "completed" && ci.conclusion === "success";
}

// --- 4. Claude ------------------------------------------------------------------

function git(...args) {
  return execFileSync("git", args, { cwd: WURZEL, encoding: "utf8", maxBuffer: 256 * 1024 * 1024 });
}

function bereiteVor(pr, risiko, runden) {
  const ort = mkdtempSync(join(env.RUNNER_TEMP ?? tmpdir(), "pruefung-"));
  git("fetch", "--no-tags", "--quiet", "origin", `+refs/pull/${pr.number}/head:refs/pruefung/${pr.number}`, pr.base.sha);
  git("worktree", "add", "--detach", "--quiet", join(ort, "pr"), pr.head.sha);
  writeFileSync(join(ort, "diff.patch"), git("diff", `${pr.base.sha}...${pr.head.sha}`));
  writeFileSync(join(ort, "pr.md"), `# ${pr.title}\n\n${pr.body ?? ""}\n`);
  writeFileSync(join(ort, "risiko.md"), `Stufe: ${risiko.stufe}\n\n${risiko.gruende.map((g) => `- ${g}`).join("\n")}\n`);

  // Regeln aus main, nicht aus dem PR.
  mkdirSync(join(ort, "regeln", "docs"), { recursive: true });
  for (const datei of ["CLAUDE.md", "supabase/CLAUDE.md", "apps/ios/CLAUDE.md", "apps/android/CLAUDE.md", "docs/begriffe.md"]) {
    const quelle = join(WURZEL, datei);
    if (existsSync(quelle)) {
      mkdirSync(dirname(join(ort, "regeln", datei)), { recursive: true });
      cpSync(quelle, join(ort, "regeln", datei));
    }
  }

  let frueher = "";
  let runde = "";
  if (runden.length > 0) {
    const letzte = runden.at(-1);
    writeFileSync(join(ort, "frueher.md"), runden.map((r) => r.body).join("\n\n---\n\n"));
    frueher = "- `frueher.md`: deine Berichte aus früheren Runden.";
    try {
      writeFileSync(join(ort, "seit-letzter-runde.patch"), git("diff", letzte.sha, pr.head.sha));
      frueher += "\n- `seit-letzter-runde.patch`: was sich seit der letzten Runde geändert hat.";
    } catch {
      frueher += "\n- (Der Commit der letzten Runde ist nicht mehr erreichbar, etwa nach einem Force-Push.)";
    }
    runde = `4. Dies ist Runde ${runden.length + 1} von höchstens ${MAX_RUNDEN}. Prüfe zuerst, ob die blockierenden Befunde aus \`frueher.md\` behoben sind, und nenne die behobenen unter \`erledigt\`. Melde keinen früheren Befund noch einmal, außer er besteht fort. Neue Befunde nur zu dem, was sich seit der letzten Runde geändert hat, oder wenn er wirklich blockiert.`;
  }
  const auftrag = readFileSync(join(HIER, "auftrag.md"), "utf8")
    .replaceAll("{{SHA}}", pr.head.sha)
    .replace("{{FRUEHER}}", frueher)
    .replace("{{RUNDE}}", runde);
  return { ort, auftrag };
}

function fragePruefer({ ort, auftrag }) {
  const schema = readFileSync(join(HIER, "urteil.schema.json"), "utf8");
  // Nur, was Claude braucht: kein Token für GitHub, keine anderen Secrets.
  const kindEnv = { PATH: env.PATH, HOME: env.HOME, USER: env.USER, LOGNAME: env.LOGNAME, TMPDIR: env.TMPDIR, TZ: "Europe/Berlin", LANG: "C.UTF-8" };
  for (const k of Object.keys(kindEnv)) if (kindEnv[k] === undefined) delete kindEnv[k];
  if (env.CLAUDE_CODE_OAUTH_TOKEN) kindEnv.CLAUDE_CODE_OAUTH_TOKEN = env.CLAUDE_CODE_OAUTH_TOKEN;
  const lauf = spawnSync("claude", [
    "-p", auftrag,
    "--model", MODELL,
    "--output-format", "json",
    "--json-schema", schema,
    "--tools", "Read,Grep,Glob",
    "--allowedTools", "Read,Grep,Glob",
    "--setting-sources", "user",
    "--strict-mcp-config",
    "--max-turns", "80",
    "--no-session-persistence",
  ], { cwd: ort, env: kindEnv, encoding: "utf8", maxBuffer: 64 * 1024 * 1024, timeout: 25 * 60 * 1000 });
  if (lauf.error) throw lauf.error;
  if (lauf.status !== 0 && !lauf.stdout) throw new Error(`claude endete mit ${lauf.status}: ${lauf.stderr.slice(0, 500)}`);
  return leseUrteil(lauf.stdout);
}

// --- 5. Bericht -----------------------------------------------------------------

const SCHWERE = { blockierend: "🔴 blockierend", wichtig: "🟠 wichtig", hinweis: "⚪ Hinweis" };

function bericht({ pr, risiko, runde, urteil, ergebnis }) {
  const reihenfolge = ["blockierend", "wichtig", "hinweis"];
  const befunde = [...urteil.befunde].sort((a, b) => reihenfolge.indexOf(a.schwere) - reihenfolge.indexOf(b.schwere));
  const teile = [
    `## Prüfung, Runde ${runde} von ${MAX_RUNDEN}: ${ergebnis.titel}`,
    `Commit \`${pr.head.sha.slice(0, 7)}\` · Risiko **${risiko.stufe}**${risiko.gruende.length ? ` (${risiko.gruende.join("; ")})` : ""} · Modell \`${MODELL}\``,
    urteil.zusammenfassung,
  ];
  if (urteil.erledigt.length) teile.push(`**Behoben seit der letzten Runde:**\n${urteil.erledigt.map((t) => `- ${t}`).join("\n")}`);
  if (befunde.length) {
    teile.push(`### Befunde\n${befunde.map((b) =>
      `- ${SCHWERE[b.schwere]} **${b.titel}** \`${b.datei}${b.zeile ? `:${b.zeile}` : ""}\`\n  ${b.begruendung}\n  *Vorschlag:* ${b.vorschlag}`,
    ).join("\n")}`);
  } else {
    teile.push("Keine Befunde.");
  }
  if (urteil.kriterien.length) {
    const z = { ja: "✅", nein: "❌", unklar: "❔" };
    teile.push(`### Abnahmekriterien\n${urteil.kriterien.map((k) => `- ${z[k.erfuellt]} ${k.kriterium}: ${k.beleg}`).join("\n")}`);
  }
  const weiter = [];
  if (ergebnis.mensch) weiter.push(`Das Rundenlimit ist erreicht. Label \`${LABEL_MENSCH}\`: Die Routine bessert nicht mehr nach.`);
  if (ergebnis.conclusion === "failure") {
    weiter.push(`Freigeben kann nur ${FREIGEBER} mit einem Kommentar \`/freigabe ${pr.head.sha.slice(0, 7)}\` (im Browser, gilt nur für diesen Commit).`);
  }
  if (weiter.length) teile.push(weiter.join("\n\n"));
  teile.push(marker({ runde, sha: pr.head.sha, blockierend: zaehleBlockierend(urteil) }));
  return teile.join("\n\n");
}

function anmerkungen(urteil) {
  const stufe = { blockierend: "failure", wichtig: "warning", hinweis: "notice" };
  return urteil.befunde.filter((b) => b.zeile).slice(0, 50).map((b) => ({
    path: b.datei.replace(/^pr\//, ""),
    start_line: b.zeile,
    end_line: b.zeile,
    annotation_level: stufe[b.schwere],
    title: b.titel.slice(0, 255),
    message: `${b.begruendung}\n\nVorschlag: ${b.vorschlag}`.slice(0, 64000),
  }));
}

// --- Ablauf ---------------------------------------------------------------------

class Ende extends Error {}
function ende(grund) { throw new Ende(grund); }

async function haupt() {
  const pr = await ermittlePr();
  const sha = pr.head.sha;
  log(`PR #${pr.number} (${pr.head.ref}), Commit ${sha}`);
  if (!(await ciGruen(sha))) return log("CI für diesen Commit ist nicht grün oder läuft noch; die Prüfung startet, wenn sie grün wird.");

  const dateien = await alle(`repos/${REPO}/pulls/${pr.number}/files`);
  const risiko = klassifiziere(dateien);
  const kommentare = await alle(`repos/${REPO}/issues/${pr.number}/comments`);
  const runden = leseRunden(kommentare, BOT);
  const freigabe = findeFreigabe(kommentare, { freigeber: FREIGEBER, sha });
  const plan = plane({ stufe: risiko.stufe, runden, sha, freigabe });
  log(`Risiko ${risiko.stufe}, ${runden.length} frühere Runden, Plan: ${plan.aktion}`);

  const { daten: check } = await schreibe("POST", `repos/${REPO}/check-runs`, {
    name: CHECK_NAME, head_sha: sha, status: "in_progress",
    output: { title: "Prüfung läuft", summary: `Risiko ${risiko.stufe}, Plan: ${plan.aktion}` },
  });
  const abschliessen = (conclusion, titel, summary, annotations = []) =>
    schreibe("PATCH", `repos/${REPO}/check-runs/${check.id}`, {
      status: "completed", conclusion, output: { title: titel, summary, annotations },
    });

  try {
    if (plan.aktion !== "pruefen") {
      const ergebnis = abschluss({ stufe: risiko.stufe, ...plan });
      const text = plan.aktion === "freigegeben"
        ? `Freigabe von ${FREIGEBER}: ${freigabe.html_url}`
        : plan.aktion === "wiederverwenden"
          ? `Dieser Commit wurde in Runde ${plan.runde} schon geprüft.`
          : risiko.gruende.join("\n");
      if (ergebnis.mensch) await schreibe("POST", `repos/${REPO}/issues/${pr.number}/labels`, { labels: [LABEL_MENSCH] });
      if (plan.aktion === "needs-human") {
        await schreibe("POST", `repos/${REPO}/issues/${pr.number}/comments`, {
          body: `## Prüfung: ${ergebnis.titel}\n\nCommit \`${sha.slice(0, 7)}\`. Der KI-Prüfer läuft nach ${MAX_RUNDEN} Runden mit blockierenden Befunden nicht mehr. Freigeben kann nur ${FREIGEBER} mit \`/freigabe ${sha.slice(0, 7)}\`.`,
        });
      }
      await abschliessen(ergebnis.conclusion, ergebnis.titel, text);
      return log(`Ergebnis: ${ergebnis.conclusion} (${ergebnis.titel})`);
    }

    const vorbereitet = bereiteVor(pr, risiko, runden);
    const urteil = fragePruefer(vorbereitet);
    const blockierend = zaehleBlockierend(urteil);
    const ergebnis = abschluss({ stufe: risiko.stufe, aktion: "pruefen", runde: plan.runde, blockierend });

    // Ist inzwischen ein neuer Commit da, gilt dieser Bericht nicht mehr.
    const { daten: jetzt } = await gh("GET", `repos/${REPO}/pulls/${pr.number}`);
    if (jetzt.head.sha !== sha) {
      await abschliessen("cancelled", "Neuer Commit, Prüfung verworfen", `Inzwischen ist ${jetzt.head.sha} der Kopf.`);
      return log("Neuer Commit während der Prüfung; Bericht verworfen.");
    }

    await schreibe("POST", `repos/${REPO}/issues/${pr.number}/comments`, {
      body: bericht({ pr, risiko, runde: plan.runde, urteil, ergebnis }),
    });
    if (ergebnis.mensch) await schreibe("POST", `repos/${REPO}/issues/${pr.number}/labels`, { labels: [LABEL_MENSCH] });
    await abschliessen(ergebnis.conclusion, ergebnis.titel, urteil.zusammenfassung, anmerkungen(urteil));
    log(`Ergebnis: ${ergebnis.conclusion} (${ergebnis.titel}), ${urteil.befunde.length} Befunde`);
  } catch (fehler) {
    await abschliessen("failure", "Prüfer ohne Ergebnis", `${fehler.message}\n\nErneut anstoßen: Workflow „Prüfung“ von Hand mit der PR-Nummer.`)
      .catch(() => {});
    throw fehler;
  }
}

haupt().catch((fehler) => {
  if (fehler instanceof Ende) return log(fehler.message);
  process.stderr.write(`${fehler.stack ?? fehler}\n`);
  process.exit(1);
});
