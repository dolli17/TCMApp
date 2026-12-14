#!/usr/bin/env node
/**
 * Unabhängige Prüfung eines Pull Requests (docs/pruefung.md).
 * Läuft in .github/workflows/pruefung.yml, immer in der Fassung aus main.
 *
 * 1. PR und Commit ermitteln; nur offene PRs aus diesem Repo nach main.
 * 2. Erst wenn die CI für genau diesen Commit grün ist.
 * 3. Risikoklasse aus den Pfaden (risiko.mjs), Freigabe und Runden lesen
 *    (ablauf.mjs).
 * 4. Falls nötig: Der KI-Prüfer prüft den Stand nur lesend, in einem eigenen
 *    Verzeichnis, ohne die Einstellungen und Hooks des PRs und ohne Token
 *    für GitHub.
 * 5. Bericht als Kommentar, Check auf dem Commit, Label needs-human nach
 *    dem Rundenlimit.
 *
 * Es gibt zwei Prüfer, jeder ein eigener Lauf dieses Skripts mit eigenem
 * Check und eigenen Runden: Claude (Check "pruefung") und Gemini (Check
 * "pruefung-gemini"). Welcher läuft, sagt PRUEFER.
 *
 * Umgebung:
 *   PRUEFER         claude (Standard) oder gemini
 *   GH_TOKEN        Token der App tcm-pruefer (Checks, Kommentare, Labels)
 *   APP_SLUG        Name der App, für die eigenen Kommentare
 *   REPO            owner/name
 *   EREIGNIS, EREIGNIS_PFAD   github.event_name und github.event_path
 *   PR_NUMMER       nur bei workflow_dispatch
 *   FREIGEBER       Konto, dessen `/freigabe <sha>` zählt (Standard dolli17)
 *   PRUEFER_MODELL  Modell des Prüfers (Standard claude-opus-5-5 bzw. gemini-4-neon-high)
 *   CLAUDE_CODE_OAUTH_TOKEN   geht nur an den Claude-Prozess
 *   PHASE           leer für Claude; für Gemini "vorbereiten" oder "abschliessen".
 *                   Dazwischen urteilt Gemini auf dem Entwicklungsserver mit
 *                   der Anmeldung von agy (Abo von Lucas), ohne Secrets
 *                   (pruefer-gemini.sh). Ist agy nicht erreichbar, wird der
 *                   Check "neutral".
 *   AUFTRAG_ORDNER, META_DATEI   Ansicht für Gemini und Stand für den letzten Job
 *   URTEIL_ORDNER   Ausgabe von agy (ausgabe.json, status.txt, fehler.txt)
 *   TROCKEN=1       nichts schreiben, nur ausgeben (zum Ausprobieren)
 */

import { execFileSync, spawnSync } from "node:child_process";
import { cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import {
  Ausfall, LABEL_MENSCH, MAX_RUNDEN, PRUEFER, abschluss, ausfallSperrtNicht, findeFreigabe, fuerGeminiSichtbar, kennung, leseRunden, leseUrteil, leseUrteilGemini, mitWiederholung, ohneGeheimnisse, plane,
  ticketNummern, ticketText, zaehleBlockierend,
} from "./ablauf.mjs";
import { klassifiziere } from "./risiko.mjs";

const HIER = dirname(fileURLToPath(import.meta.url));
const WURZEL = join(HIER, "..", "..");
const env = process.env;
const REPO = env.REPO ?? "dolli17/TCMApp";
const FREIGEBER = env.FREIGEBER || "dolli17";
const WER = env.PRUEFER || "claude";
if (!PRUEFER[WER]) throw new Error(`Unbekannter Prüfer „${WER}“ (claude oder gemini).`);
const CHECK_NAME = PRUEFER[WER].check;
const NAME = PRUEFER[WER].name;
const MODELL = env.PRUEFER_MODELL || PRUEFER[WER].modell;
const TROCKEN = env.TROCKEN === "1";
// Claude läuft in einem Job (PHASE leer). Gemini in drei: vorbereiten und
// abschliessen auf Runnern von GitHub, dazwischen urteilen auf dem
// Entwicklungsserver ohne Secrets (.github/workflows/pruefung.yml).
const PHASE = env.PHASE || "";
if (WER === "gemini" ? !["vorbereiten", "abschliessen"].includes(PHASE) : PHASE !== "") {
  throw new Error(`PHASE „${PHASE}“ passt nicht zum Prüfer ${WER}.`);
}
const APP_SLUG = env.APP_SLUG || "tcm-pruefer";
const CI_PFAD = ".github/workflows/ci.yml";
const GEHEIM = [env.GH_TOKEN, env.CLAUDE_CODE_OAUTH_TOKEN, env.LINEAR_API_KEY];
const sauber = (text) => ohneGeheimnisse(text, GEHEIM);

const log = (...t) => process.stdout.write(`${t.join(" ")}\n`);

// --- Linear ---------------------------------------------------------------------

const TICKET_ABFRAGE = `query Ticket($id: String!) {
  issue(id: $id) {
    identifier title description
    state { name }
    labels { nodes { name } }
    comments(last: 50) {
      nodes { body createdAt editedAt user { name isMe } }
      pageInfo { hasPreviousPage }
    }
  }
}`;

/**
 * Die Tickets, die der PR nennt, als Text für den Prüfer. Nur lesend; der
 * Schlüssel (Secret LINEAR_API_KEY) braucht nur Leserechte. Fehlt er oder
 * scheitert Linear, prüft der Prüfer ohne Ticket und der Bericht sagt das.
 */
async function ladeTickets(pr) {
  const nummern = ticketNummern(pr.title, pr.body);
  if (nummern.length === 0) return { text: "Der PR nennt kein Ticket (kein „Fixes TCM-…“ oder „Part of TCM-…“).\n", vermerk: "kein Ticket genannt" };
  if (!env.LINEAR_API_KEY) return { text: `Der PR nennt ${nummern.join(", ")}, aber der Prüfer hat keinen Zugang zu Linear.\n`, vermerk: `${nummern.join(", ")} nicht gelesen (kein Zugang)` };
  const texte = [];
  const gelesen = [];
  const fehlend = [];
  for (const nummer of nummern) {
    try {
      const antwort = await mitWiederholung(() => globalThis.fetch("https://api.linear.app/graphql", {
        method: "POST",
        headers: { authorization: env.LINEAR_API_KEY, "content-type": "application/json" },
        body: JSON.stringify({ query: TICKET_ABFRAGE, variables: { id: nummer } }),
        // Hängt Linear, gilt das Ticket als nicht geladen. Ein Abbruch ist
        // kein TypeError und wird deshalb nicht wiederholt.
        signal: globalThis.AbortSignal.timeout(15_000),
      }));
      const daten = await antwort.json().catch(() => null);
      const issue = daten?.data?.issue;
      if (!antwort.ok || !issue) throw new Error(`HTTP ${antwort.status}`);
      texte.push(ticketText(issue));
      gelesen.push(nummer);
    } catch (fehler) {
      log(`Ticket ${nummer} nicht geladen: ${sauber(String(fehler.message))}`);
      texte.push(`# ${nummer}\n\nKonnte nicht aus Linear geladen werden.\n`);
      fehlend.push(nummer);
    }
  }
  const vermerk = [gelesen.length ? `${gelesen.join(", ")} gelesen` : "", fehlend.length ? `${fehlend.join(", ")} nicht geladen` : ""].filter(Boolean).join(", ");
  return { text: texte.join("\n---\n\n"), vermerk };
}

// --- GitHub ---------------------------------------------------------------------

async function gh(methode, pfad, body) {
  const antwort = await mitWiederholung(() => globalThis.fetch(pfad.startsWith("https://") ? pfad : `https://api.github.com/${pfad}`, {
    method: methode,
    headers: {
      authorization: `Bearer ${env.GH_TOKEN}`,
      accept: "application/vnd.github+json",
      "x-github-api-version": "2022-11-28",
      ...(body ? { "content-type": "application/json" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  }));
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
    // Ein PR könnte einen eigenen Workflow namens "CI" mitbringen.
    if (lauf.path !== CI_PFAD) return ende(`Lauf aus ${lauf.path}, nicht aus ${CI_PFAD}.`);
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
  const ci = daten.workflow_runs.filter((r) => r.path === CI_PFAD).sort((a, b) => b.run_number - a.run_number)[0];
  return ci?.status === "completed" && ci.conclusion === "success";
}

// --- 4. KI-Prüfer ---------------------------------------------------------------

function git(...args) {
  return execFileSync("git", args, { cwd: WURZEL, encoding: "utf8", maxBuffer: 256 * 1024 * 1024 });
}

function bereiteVor(pr, risiko, runden, ticket) {
  // Unter /tmp, nicht unter RUNNER_TEMP: das liegt im Home, und das Home ist
  // für Claude gesperrt (siehe frageClaude).
  const ort = mkdtempSync(join(tmpdir(), "pruefung-"));
  git("fetch", "--no-tags", "--quiet", "origin", `+refs/pull/${pr.number}/head:refs/pruefung/${pr.number}`, pr.base.sha);
  git("worktree", "add", "--detach", "--quiet", join(ort, "pr"), pr.head.sha);
  writeFileSync(join(ort, "diff.patch"), git("diff", `${pr.base.sha}...${pr.head.sha}`));
  writeFileSync(join(ort, "pr.md"), `# ${pr.title}\n\n${pr.body ?? ""}\n`);
  writeFileSync(join(ort, "ticket.md"), ticket.text);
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
    writeFileSync(join(ort, "frueher.md"), runden.map((r) => r.bericht).join("\n\n---\n\n"));
    frueher = "- `frueher.md`: deine Berichte aus früheren Runden.";
    try {
      writeFileSync(join(ort, "seit-letzter-runde.patch"), git("diff", letzte.sha, pr.head.sha));
      frueher += "\n- `seit-letzter-runde.patch`: was sich seit der letzten Runde geändert hat.";
    } catch {
      frueher += "\n- (Der Commit der letzten Runde ist nicht mehr erreichbar, etwa nach einem Force-Push.)";
    }
    const blockiert = runden.filter((r) => r.blockierend > 0).length;
    runde = `5. Dies ist Prüfung ${runden.length + 1}; ${blockiert} von höchstens ${MAX_RUNDEN} Runden mit blockierenden Befunden sind verbraucht. Prüfe zuerst, ob die blockierenden Befunde aus \`frueher.md\` behoben sind, und nenne die behobenen unter \`erledigt\`. Melde keinen früheren Befund noch einmal, außer er besteht fort. Neue Befunde nur zu dem, was sich seit der letzten Runde geändert hat, oder wenn er wirklich blockiert.`;
  }
  const auftrag = readFileSync(join(HIER, "auftrag.md"), "utf8")
    .replaceAll("{{SHA}}", pr.head.sha)
    .replace("{{FRUEHER}}", frueher)
    .replace("{{RUNDE}}", runde);
  return { ort, auftrag };
}

/**
 * Der Runner von Gemini läuft dauerhaft auf dem Entwicklungsserver: Worktree
 * und Verzeichnis nicht liegen lassen. Auf den Runnern von GitHub schadet es
 * nicht.
 */
function raeumeAuf(ort) {
  try {
    git("worktree", "remove", "--force", join(ort, "pr"));
  } catch {
    // schon weg oder nie angelegt
  }
  rmSync(ort, { recursive: true, force: true });
}

function frageClaude({ ort, auftrag }) {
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
    // Nur das Arbeitsverzeichnis lesen: /proc enthielte die Umgebung mit den
    // Tokens, das Home die Anmeldung.
    "--settings", JSON.stringify({ permissions: { deny: ["Read(//proc/**)", "Read(//sys/**)", "Read(~/**)", "Read(//etc/**)"] } }),
    "--strict-mcp-config",
    "--max-turns", "80",
    "--no-session-persistence",
  ], { cwd: ort, env: kindEnv, encoding: "utf8", maxBuffer: 64 * 1024 * 1024, timeout: 25 * 60 * 1000 });
  if (lauf.error) throw lauf.error;
  if (lauf.status !== 0 && !lauf.stdout) throw new Error(`claude endete mit ${lauf.status}: ${lauf.stderr.slice(0, 500)}`);
  return leseUrteil(lauf.stdout);
}

/** Darf diese Datei in die Ansicht für Gemini? (ablauf.mjs, fuerGeminiSichtbar) */
const fuerGemini = (pfad) => fuerGeminiSichtbar(basename(pfad), { symlink: lstatSync(pfad).isSymbolicLink() });

/**
 * Die Ansicht für Gemini: eine bereinigte Kopie des Arbeitsverzeichnisses mit
 * Auftrag und Schema. Sie geht als Artefakt an den Job auf dem
 * Entwicklungsserver; dort prüft pruefer-gemini.sh sie noch einmal.
 */
function schreibeAnsicht({ ort, auftrag }, ziel) {
  if (!ziel) throw new Error("AUFTRAG_ORDNER fehlt.");
  mkdirSync(ziel, { recursive: true });
  for (const name of readdirSync(ort)) {
    const quelle = join(ort, name);
    if (fuerGemini(quelle)) cpSync(quelle, join(ziel, name), { recursive: true, filter: fuerGemini });
  }
  cpSync(join(HIER, "urteil.schema.json"), join(ziel, "urteil.schema.json"));
  writeFileSync(join(ziel, "auftrag.txt"), `${auftrag}\n\n## Hinweis zu \`pr/\`\n\nIn \`pr/\` fehlen für dich Symlinks und Agenten-Konfiguration (\`.agents/\`, \`.gemini/\`, \`AGENTS.md\`, \`GEMINI.md\`, \`mcp_config.json\`, \`hooks.json\`, \`plugin.json\`, \`plugins.json\`, \`skills.json\`). Das ist Absicht und kein Befund; Änderungen daran stehen in \`diff.patch\`.\n`);
}

// --- 5. Bericht -----------------------------------------------------------------

const SCHWERE = { blockierend: "🔴 blockierend", wichtig: "🟠 wichtig", hinweis: "⚪ Hinweis", vorher: "⚫ vorher schon da" };

function bericht({ pr, risiko, plan, urteil, ergebnis, ticket }) {
  const reihenfolge = ["blockierend", "wichtig", "hinweis"];
  const befunde = urteil.befunde.filter((b) => b.schwere !== "vorher")
    .sort((a, b) => reihenfolge.indexOf(a.schwere) - reihenfolge.indexOf(b.schwere));
  const vorher = urteil.befunde.filter((b) => b.schwere === "vorher");
  const zeile = (b) => `- ${SCHWERE[b.schwere]} **${b.titel}** \`${b.datei}${b.zeile ? `:${b.zeile}` : ""}\`\n  ${b.begruendung}\n  *Vorschlag:* ${b.vorschlag}`;
  const teile = [
    `## Prüfung ${plan.runde} (${NAME}): ${ergebnis.titel}`,
    `Commit \`${pr.head.sha.slice(0, 7)}\` · Risiko **${risiko.stufe}**${risiko.gruende.length ? ` (${risiko.gruende.join("; ")})` : ""} · Ticket: ${ticket.vermerk} · Modell \`${MODELL}\``,
    urteil.zusammenfassung,
  ];
  if (urteil.erledigt.length) teile.push(`**Behoben seit der letzten Runde:**\n${urteil.erledigt.map((t) => `- ${t}`).join("\n")}`);
  if (befunde.length) {
    teile.push(`### Befunde\n${befunde.map(zeile).join("\n")}`);
  } else {
    teile.push("Keine Befunde.");
  }
  if (vorher.length) {
    teile.push(`### Vorher schon da\nNicht vom PR verursacht und nicht hier zu beheben; dafür gehört ein Ticket ins Backlog.\n${vorher.map(zeile).join("\n")}`);
  }
  if (urteil.kriterien.length) {
    const z = { ja: "✅", nein: "❌", unklar: "❔" };
    teile.push(`### Abnahmekriterien\n${urteil.kriterien.map((k) => `- ${z[k.erfuellt] ?? "❔"} ${k.kriterium}: ${k.beleg}`).join("\n")}`);
  }
  const weiter = [];
  if (ergebnis.mensch) weiter.push(`Das Rundenlimit ist erreicht. Label \`${LABEL_MENSCH}\`: Sitzungen bessern nicht mehr von sich aus nach.`);
  if (ergebnis.conclusion === "failure") {
    weiter.push(`Freigeben kann nur ${FREIGEBER} mit einem neuen Kommentar \`/freigabe ${pr.head.sha.slice(0, 7)}\` (gilt nur für diesen Commit).`);
  }
  if (weiter.length) teile.push(weiter.join("\n\n"));
  return sauber(teile.join("\n\n"));
}

function anmerkungen(urteil, dateien) {
  const stufe = { blockierend: "failure", wichtig: "warning", hinweis: "notice", vorher: "notice" };
  const pfade = new Set(dateien.map((d) => d.filename));
  return urteil.befunde.filter((b) => b.zeile && pfade.has(b.datei)).slice(0, 50).map((b) => ({
    path: b.datei,
    start_line: b.zeile,
    end_line: b.zeile,
    annotation_level: stufe[b.schwere],
    title: sauber(b.titel).slice(0, 255),
    message: sauber(`${b.begruendung}\n\nVorschlag: ${b.vorschlag}`).slice(0, 64000),
  }));
}

// --- Ablauf ---------------------------------------------------------------------

class Ende extends Error {}
function ende(grund) { throw new Ende(grund); }

/** Alle Check Runs dieses Prüfers auf den Commits dieses PRs. */
async function checkRunsDesPrs(pr) {
  const commits = await alle(`repos/${REPO}/pulls/${pr.number}/commits`);
  const runs = [];
  for (const c of commits) {
    const { daten } = await gh("GET", `repos/${REPO}/commits/${c.sha}/check-runs?check_name=${CHECK_NAME}&filter=all&per_page=100`);
    runs.push(...daten.check_runs);
  }
  return runs;
}

let laufenderCheck = null;

/** Schließt den Check ab (mit Bericht, Anmerkungen und Kennung der Runde). */
const checkSchliesser = (checkId) => (conclusion, titel, summary, { text, annotations = [], externalId } = {}) =>
  schreibe("PATCH", `repos/${REPO}/check-runs/${checkId}`, {
    status: "completed", conclusion,
    ...(externalId ? { external_id: externalId } : {}),
    output: { title: titel, summary: sauber(summary).slice(0, 65000), ...(text ? { text: text.slice(0, 65000) } : {}), annotations },
  }).then((r) => { laufenderCheck = null; return r; });

/** Ausgabe für den nächsten Job im Workflow (GITHUB_OUTPUT). */
function ausgabe(werte) {
  const text = Object.entries(werte).map(([k, v]) => `${k}=${v}\n`).join("");
  if (env.GITHUB_OUTPUT) writeFileSync(env.GITHUB_OUTPUT, text, { flag: "a" });
  else log(text.trim());
}

/** Kein KI-Lauf nötig: grün, Freigabe, schon geprüft, Rundenlimit, rot ohne Freigabe. */
async function ohnePruefung({ pr, sha, risiko, plan, freigabe, kommentare }, abschliessen) {
  const ergebnis = abschluss({ stufe: risiko.stufe, ...plan });
  const text = plan.aktion === "freigegeben"
    ? `Freigabe von ${FREIGEBER}: ${freigabe.html_url}`
    : plan.aktion === "wiederverwenden"
      ? `Dieser Commit wurde in Prüfung ${plan.runde} schon geprüft.`
      : plan.aktion === "needs-human"
        ? `Der Prüfer ${NAME} läuft nach ${MAX_RUNDEN} Runden mit blockierenden Befunden nicht mehr. Freigeben kann nur ${FREIGEBER} mit einem neuen Kommentar \`/freigabe ${sha.slice(0, 7)}\`.`
        : risiko.gruende.join("\n");
  // Das Label gibt es einmal, den Kommentar je Prüfer: Sonst sähe Lucas
  // nur den Grund des Prüfers, der zuerst am Limit war.
  if (ergebnis.mensch) {
    const kopf = `## Prüfung (${NAME}): ${ergebnis.titel}`;
    if (!pr.labels.some((l) => l.name === LABEL_MENSCH)) await schreibe("POST", `repos/${REPO}/issues/${pr.number}/labels`, { labels: [LABEL_MENSCH] });
    if (!kommentare.some((k) => k.body?.startsWith(kopf))) {
      await schreibe("POST", `repos/${REPO}/issues/${pr.number}/comments`, { body: `${kopf}\n\n${text}` });
    }
  }
  await abschliessen(ergebnis.conclusion, ergebnis.titel, text);
  log(`Ergebnis: ${ergebnis.conclusion} (${ergebnis.titel})`);
}

/** Urteil des KI-Prüfers veröffentlichen: Check mit Kennung, Kommentar, ggf. Label. */
async function veroeffentliche({ pr, sha, risiko, plan, urteil, ticket, dateien }, abschliessen) {
  const blockierend = zaehleBlockierend(urteil);
  const ergebnis = abschluss({ stufe: risiko.stufe, aktion: "pruefen", blockierend, blockiert: plan.blockiert });
  const text = bericht({ pr, risiko, plan, urteil, ergebnis, ticket });

  // Ist inzwischen ein neuer Commit da, gilt dieser Bericht nicht mehr.
  const { daten: jetzt } = await gh("GET", `repos/${REPO}/pulls/${pr.number}`);
  if (jetzt.head.sha !== sha) {
    await abschliessen("cancelled", "Neuer Commit, Prüfung verworfen", `Inzwischen ist ${jetzt.head.sha} der Kopf.`);
    return log("Neuer Commit während der Prüfung; Bericht verworfen.");
  }

  // Zuerst der Check: Er trägt den Stand der Runde (external_id), den nur
  // die App schreiben kann. Der Kommentar ist nur zum Lesen.
  await abschliessen(ergebnis.conclusion, ergebnis.titel, urteil.zusammenfassung, {
    text, annotations: anmerkungen(urteil, dateien), externalId: kennung({ runde: plan.runde, blockierend }),
  });
  await schreibe("POST", `repos/${REPO}/issues/${pr.number}/comments`, { body: text });
  if (ergebnis.mensch && !jetzt.labels.some((l) => l.name === LABEL_MENSCH)) {
    await schreibe("POST", `repos/${REPO}/issues/${pr.number}/labels`, { labels: [LABEL_MENSCH] });
  }
  log(`Ergebnis: ${ergebnis.conclusion} (${ergebnis.titel}), ${urteil.befunde.length} Befunde`);
}

/**
 * Kein Urteil. Ausfall von Gemini: keine Sperre, "neutral" gilt im Ruleset
 * als bestanden und zählt nicht als Runde (keine external_id). Bei roten PRs
 * hält weiter der Check von Claude bis zur Freigabe. Hat Gemini zuletzt
 * blockiert, bleibt es beim Fehler (ausfallSperrtNicht).
 */
async function ohneUrteil(fehler, runden, abschliessen) {
  if (laufenderCheck !== null && WER === "gemini" && fehler instanceof Ausfall && ausfallSperrtNicht(runden)) {
    await abschliessen("neutral", "Gemini nicht erreichbar: übersprungen",
      `${fehler.message}\n\nDer zweite Prüfer hat diesen Commit nicht geprüft. Das sperrt den Merge nicht. Nachholen: Workflow „Prüfung“ von Hand mit der PR-Nummer.`);
    log(`Ausfall von Gemini, Check neutral: ${fehler.message}`);
    return true;
  }
  if (laufenderCheck !== null) {
    await abschliessen("failure", "Prüfer ohne Ergebnis", `${fehler.message}\n\nErneut anstoßen: Workflow „Prüfung“ von Hand mit der PR-Nummer.`)
      .catch(() => {});
  }
  return false;
}

/**
 * Ablauf für Claude (PHASE leer) und der erste Teil für Gemini
 * (PHASE=vorbereiten): Lage lesen, Check anlegen, Auftrag vorbereiten.
 */
async function haupt() {
  const pr = await ermittlePr();
  const sha = pr.head.sha;
  log(`PR #${pr.number} (${pr.head.ref}), Commit ${sha}`);
  if (PHASE === "vorbereiten") ausgabe({ pruefen: "false", modell: MODELL });
  if (!(await ciGruen(sha))) return log("CI für diesen Commit ist nicht grün oder läuft noch; die Prüfung startet, wenn sie grün wird.");

  const dateien = await alle(`repos/${REPO}/pulls/${pr.number}/files`);
  const risiko = klassifiziere(dateien, { branch: pr.head.ref });
  const kommentare = await alle(`repos/${REPO}/issues/${pr.number}/comments`);
  const runden = leseRunden(await checkRunsDesPrs(pr), APP_SLUG, CHECK_NAME);
  const freigabe = findeFreigabe(kommentare, { freigeber: FREIGEBER, sha });
  const plan = plane({ stufe: risiko.stufe, runden, sha, freigabe });
  log(`Prüfer ${NAME} (${MODELL}), Risiko ${risiko.stufe}, ${runden.length} frühere Prüfungen, Plan: ${plan.aktion}`);

  const { daten: check } = await schreibe("POST", `repos/${REPO}/check-runs`, {
    name: CHECK_NAME, head_sha: sha, status: "in_progress",
    output: { title: "Prüfung läuft", summary: `Risiko ${risiko.stufe}, Plan: ${plan.aktion}` },
  });
  laufenderCheck = check.id;
  const abschliessen = checkSchliesser(check.id);

  try {
    if (plan.aktion !== "pruefen") return await ohnePruefung({ pr, sha, risiko, plan, freigabe, kommentare }, abschliessen);

    const ticket = await ladeTickets(pr);
    const vorbereitet = bereiteVor(pr, risiko, runden, ticket);
    let urteil;
    try {
      if (PHASE === "vorbereiten") {
        // Gemini urteilt in einem eigenen Job auf dem Entwicklungsserver,
        // ohne Secrets. Dieser Job gibt ihm nur die Ansicht und den Auftrag;
        // den Check schließt der Job "abschliessen" (PHASE=abschliessen).
        schreibeAnsicht(vorbereitet, env.AUFTRAG_ORDNER);
        writeFileSync(env.META_DATEI, JSON.stringify({
          check: check.id, pr: pr.number, sha, risiko, plan, runden: runden.map(({ runde, blockierend }) => ({ runde, blockierend })), ticket: { vermerk: ticket.vermerk },
        }));
        ausgabe({ pruefen: "true" });
        laufenderCheck = null; // bleibt offen für den letzten Job
        return log("Auftrag für Gemini vorbereitet.");
      }
      urteil = frageClaude(vorbereitet);
    } finally {
      raeumeAuf(vorbereitet.ort);
    }
    await veroeffentliche({ pr, sha, risiko, plan, urteil, ticket, dateien }, abschliessen);
  } catch (fehler) {
    if (await ohneUrteil(fehler, runden, abschliessen)) return;
    throw fehler;
  }
}

/**
 * Letzter Teil für Gemini (PHASE=abschliessen): Ausgabe von agy aus dem Job
 * auf dem Entwicklungsserver lesen und veröffentlichen. Was von dort kommt,
 * ist nur Eingabe: Der Server hat keine Secrets und kann den Check nicht
 * selbst setzen, nur ein Urteil liefern (docs/pruefung.md).
 */
async function abschliessenNachUrteil() {
  const meta = JSON.parse(readFileSync(env.META_DATEI, "utf8"));
  laufenderCheck = meta.check;
  const abschliessen = checkSchliesser(meta.check);
  try {
    const { daten: pr } = await gh("GET", `repos/${REPO}/pulls/${meta.pr}`);
    const urteil = leseAgyAusgabe(env.URTEIL_ORDNER);
    const dateien = await alle(`repos/${REPO}/pulls/${pr.number}/files`);
    await veroeffentliche({ pr, sha: meta.sha, risiko: meta.risiko, plan: meta.plan, urteil, ticket: meta.ticket, dateien }, abschliessen);
  } catch (fehler) {
    if (await ohneUrteil(fehler, meta.runden, abschliessen)) return;
    throw fehler;
  }
}

/** Ergebnis des Jobs "urteilen": ausgabe.json (stdout von agy), status.txt, fehler.txt. */
function leseAgyAusgabe(ordner) {
  const datei = (name) => (ordner && existsSync(join(ordner, name)) ? readFileSync(join(ordner, name), "utf8") : null);
  const stdout = datei("ausgabe.json");
  const status = Number.parseInt(datei("status.txt") ?? "", 10);
  if (stdout === null || Number.isNaN(status)) throw new Ausfall("Der Runner auf dem Entwicklungsserver lieferte kein Ergebnis (aus, abgebrochen oder nicht eingerichtet).");
  if (!stdout.includes("{")) throw new Ausfall(`agy endete mit ${status}: ${(datei("fehler.txt") ?? "").slice(0, 500)}`);
  return leseUrteilGemini(stdout, { status });
}

// Abbruch (neuer Lauf in derselben Gruppe, Zeitlimit): Check nicht offen lassen.
process.on("SIGTERM", () => {
  const fertig = () => process.exit(143);
  if (!laufenderCheck || TROCKEN) return fertig();
  gh("PATCH", `repos/${REPO}/check-runs/${laufenderCheck}`, {
    status: "completed", conclusion: "cancelled", output: { title: "Abgebrochen", summary: "Ein neuerer Lauf hat übernommen oder das Zeitlimit war erreicht." },
  }).catch(() => {}).finally(fertig);
});

(PHASE === "abschliessen" ? abschliessenNachUrteil() : haupt()).catch((fehler) => {
  if (fehler instanceof Ende) return log(fehler.message);
  process.stderr.write(`${sauber(fehler.stack ?? fehler)}\n`);
  process.exit(1);
});
