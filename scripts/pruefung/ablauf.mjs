/**
 * Entscheidungen der Prüfung als reine Funktionen (getestet in
 * ablauf.test.mjs). Ein- und Ausgabe macht pruefen.mjs.
 *
 * Der Stand der Runden liegt in den Check Runs der App (external_id und
 * output.text), nicht in Kommentaren: Kommentare kann das Konto dolli17
 * bearbeiten, also auch jede Claude-Sitzung, Check Runs nur die App selbst.
 */

export const MAX_RUNDEN = 3;
export const CHECK_NAME = "pruefung";

/**
 * Die beiden KI-Prüfer. Jeder schreibt seinen eigenen Check und zählt seine
 * eigenen Runden; im Ruleset sind beide Checks Pflicht.
 */
export const PRUEFER = {
  claude: { check: CHECK_NAME, name: "Claude", modell: "claude-opus-5-5" },
  gemini: { check: "pruefung-gemini", name: "Gemini", modell: "gemini-4-neon-high" },
};
export const LABEL_MENSCH = "needs-human";

const KENNUNG = /^runde=(\d+);blockierend=(\d+)$/;

/** external_id eines Check Runs, in dem der KI-Prüfer geurteilt hat. */
export function kennung({ runde, blockierend }) {
  return `runde=${runde};blockierend=${blockierend}`;
}

/**
 * Frühere Runden aus den Check Runs dieses PRs. Zählen nur abgeschlossene
 * Runs der eigenen App mit Kennung; je Commit der neueste.
 */
export function leseRunden(checkRuns, appSlug, checkName = CHECK_NAME) {
  const jeCommit = new Map();
  for (const c of checkRuns) {
    if (c.name !== checkName || c.app?.slug !== appSlug || c.status !== "completed") continue;
    const m = KENNUNG.exec(c.external_id ?? "");
    if (!m) continue;
    const runde = { runde: Number(m[1]), sha: c.head_sha, blockierend: Number(m[2]), bericht: c.output?.text ?? "", zeit: c.completed_at ?? "" };
    const alt = jeCommit.get(c.head_sha);
    if (!alt || alt.zeit < runde.zeit) jeCommit.set(c.head_sha, runde);
  }
  return [...jeCommit.values()].sort((a, b) => a.runde - b.runde || a.zeit.localeCompare(b.zeit));
}

/**
 * Die Freigabe eines Menschen für genau diesen Commit:
 * ein Kommentar `/freigabe <sha>` (mindestens 7 Zeichen) vom Freigeber,
 * geschrieben im Browser oder mit gh, nicht über eine App, und nie bearbeitet.
 * Was Claude-Sitzungen über den GitHub-Proxy oder das MCP schreiben, trägt
 * performed_via_github_app und zählt nicht, obwohl es unter demselben Konto
 * erscheint. Ein bearbeiteter Kommentar zählt nicht, weil Bearbeiten die
 * Markierung nicht ändert.
 */
export function findeFreigabe(kommentare, { freigeber, sha }) {
  for (const k of kommentare) {
    if (k.user?.login !== freigeber) continue;
    if (k.performed_via_github_app) continue;
    if (k.updated_at && k.created_at && k.updated_at !== k.created_at) continue;
    const m = /^\s*\/freigabe\s+([0-9a-f]{7,40})\b/i.exec(k.body ?? "");
    if (m && sha.startsWith(m[1].toLowerCase())) return k;
  }
  return null;
}

/**
 * Was diese Runde tut.
 *   freigegeben     - ein Mensch hat diesen Commit freigegeben
 *   gruen           - nur Doku, kein KI-Prüfer
 *   wiederverwenden - dieser Commit ist schon geprüft (z. B. erneuter Anstoß)
 *   needs-human     - Rundenlimit erreicht, kein KI-Prüfer mehr
 *   pruefen         - KI-Prüfer läuft
 * `runde` zählt alle Prüfläufe, `blockiert` die mit blockierenden Befunden;
 * nur diese zählen zum Limit.
 */
export function plane({ stufe, runden, sha, freigabe }) {
  if (freigabe) return { aktion: "freigegeben" };
  if (stufe === "gruen") return { aktion: "gruen" };
  const blockiert = runden.filter((r) => r.blockierend > 0).length;
  const schon = runden.find((r) => r.sha === sha);
  if (schon) return { aktion: "wiederverwenden", runde: schon.runde, blockierend: schon.blockierend, blockiert };
  if (blockiert >= MAX_RUNDEN) return { aktion: "needs-human", blockiert };
  return { aktion: "pruefen", runde: runden.length + 1, blockiert };
}

/**
 * Ergebnis des Checks `pruefung`. Nur "success" lässt den Merge zu; ein
 * fehlender Check ebenso wenig wie "failure".
 * `blockiert` sind die blockierenden Runden vor dieser.
 */
export function abschluss({ stufe, aktion, blockierend = 0, blockiert = 0 }) {
  if (aktion === "freigegeben") {
    return { conclusion: "success", titel: "Von Lucas freigegeben", mensch: false };
  }
  if (aktion === "gruen") {
    return { conclusion: "success", titel: "Nur Doku, keine KI-Prüfung nötig", mensch: false };
  }
  if (aktion === "needs-human") {
    return {
      conclusion: "failure",
      titel: `Nach ${MAX_RUNDEN} Runden mit Befunden: Lucas entscheidet`,
      mensch: true,
    };
  }
  if (blockierend > 0) {
    // Bei "wiederverwenden" ist diese Runde in `blockiert` schon enthalten.
    const nummer = aktion === "wiederverwenden" ? blockiert : blockiert + 1;
    const letzte = nummer >= MAX_RUNDEN;
    return {
      conclusion: "failure",
      titel: letzte
        ? `${blockierend} blockierende Befunde in Runde ${nummer} von ${MAX_RUNDEN}: Lucas entscheidet`
        : `${blockierend} blockierende Befunde (Runde ${nummer} von ${MAX_RUNDEN})`,
      mensch: letzte,
    };
  }
  if (stufe === "rot") {
    return { conclusion: "failure", titel: "Keine Befunde, aber Pflicht-Freigabe: wartet auf Lucas", mensch: false };
  }
  return { conclusion: "success", titel: "Keine blockierenden Befunde", mensch: false };
}

// „vorher“: Fehler, die schon in main stecken und nicht vom PR kommen. Sie
// blockieren nie; dafür wird ein Ticket angelegt, statt sie im PR zu
// beheben (docs/pruefung.md, „Vorher schon da“).
const SCHWEREN = new Set(["blockierend", "wichtig", "hinweis", "vorher"]);

/** Liest ein Urteil aus freiem Text: ein Block ```json … ``` oder reines JSON. */
function ausText(text) {
  const block = /```json\s*([\s\S]*?)```/.exec(text);
  return JSON.parse(block ? block[1] : text);
}

/** Prüft die Form eines Urteils und bringt es in die erwartete Gestalt. */
export function pruefeUrteil(urteil) {
  if (!urteil || !Array.isArray(urteil.befunde) || typeof urteil.zusammenfassung !== "string") {
    throw new Error("Prüfer lieferte kein Urteil im erwarteten Format.");
  }
  for (const b of urteil.befunde) {
    if (!SCHWEREN.has(b?.schwere) || typeof b.datei !== "string" || typeof b.titel !== "string") {
      throw new Error("Prüfer lieferte einen Befund ohne Schwere, Datei oder Titel.");
    }
    b.datei = b.datei.replace(/^\.?\/?pr\//, "");
    if (!Number.isInteger(b.zeile) || b.zeile < 1) b.zeile = null;
    b.begruendung = String(b.begruendung ?? "");
    b.vorschlag = String(b.vorschlag ?? "");
  }
  urteil.kriterien = Array.isArray(urteil.kriterien) ? urteil.kriterien : [];
  urteil.erledigt = Array.isArray(urteil.erledigt) ? urteil.erledigt : [];
  return urteil;
}

/** Holt das Urteil aus der Ausgabe von `claude -p --output-format json`. */
export function leseUrteil(stdout) {
  const aussen = JSON.parse(stdout);
  if (aussen.is_error) throw new Error(`Prüfer meldet einen Fehler: ${String(aussen.result).slice(0, 300)}`);
  let urteil = aussen.structured_output;
  if (!urteil && typeof aussen.result === "string") urteil = ausText(aussen.result);
  return pruefeUrteil(urteil);
}

/**
 * Der Prüfer war nicht erreichbar oder hat gar nicht geantwortet (API-Fehler,
 * Kontingent, Zeitlimit, CLI fehlt). Das ist kein Urteil über den PR. Bei
 * Gemini sperrt ein Ausfall den Merge nicht (docs/pruefung.md, „Ausfall“).
 * Eine Antwort ohne brauchbares Urteil ist kein Ausfall: Sie bleibt ein Fehler,
 * damit ein PR den Prüfer nicht durch wirre Ausgabe aushebeln kann.
 */
export class Ausfall extends Error {}

/**
 * Darf ein Ausfall den Check auf "neutral" setzen? Nicht, wenn die letzte
 * Runde dieses Prüfers blockiert hat: Sonst könnte ein PR einen gemeldeten
 * Befund loswerden, indem der nächste Commit den Prüfer zum Ausfall bringt.
 * @param {{ blockierend: number }[]} runden frühere Runden, älteste zuerst
 */
export const ausfallSperrtNicht = (runden) => !((runden.at(-1)?.blockierend ?? 0) > 0);

/**
 * Holt das Urteil aus der Ausgabe von `agy -p --output-format json
 * --json-schema …` (Antigravity-CLI): ein Objekt mit `status`, `response`,
 * `structured_output` und bei einem Fehler `error`. `denied_actions` nennt
 * Werkzeuge, die agy ohne Erlaubnis verweigert hat; im Print-Modus bricht es
 * dann ab und liefert eine leere Antwort.
 * @param {{ status?: number }} [lauf] Exit-Code von agy. Eine leere Antwort
 *   bei Exit 0 kommt vom Modell und ist kein Ausfall.
 */
export function leseUrteilGemini(stdout, { status = 0 } = {}) {
  // Vor dem JSON können Meldungen stehen.
  const start = stdout.indexOf("{");
  if (start < 0) throw new Ausfall("Prüfer lieferte keine Ausgabe im JSON-Format.");
  let aussen;
  try {
    aussen = JSON.parse(stdout.slice(start));
  } catch {
    throw new Ausfall("Prüfer lieferte eine abgebrochene Ausgabe.");
  }
  if (aussen.error || aussen.status === "ERROR") {
    const meldung = aussen.error?.message ?? aussen.error ?? aussen.status;
    throw new Ausfall(`Prüfer meldet einen Fehler: ${String(typeof meldung === "string" ? meldung : JSON.stringify(meldung)).slice(0, 300)}`);
  }
  let urteil = aussen.structured_output;
  if (!urteil) {
    if (typeof aussen.response !== "string" || !aussen.response.trim()) {
      const verweigert = Array.isArray(aussen.denied_actions) ? aussen.denied_actions.map((a) => a?.action).filter(Boolean) : [];
      // Kein Ausfall: Ein PR könnte den Prüfer sonst gezielt zu einem
      // verbotenen Werkzeug treiben, um ihn zum Schweigen zu bringen.
      if (verweigert.length) throw new Error(`Prüfer brach ab, weil er ein gesperrtes Werkzeug benutzen wollte (${verweigert.join(", ")}).`);
      throw new (status === 0 ? Error : Ausfall)("Prüfer lieferte keine Antwort.");
    }
    try {
      urteil = ausText(aussen.response);
    } catch {
      throw new Error("Prüfer lieferte kein Urteil im erwarteten Format.");
    }
  }
  return pruefeUrteil(urteil);
}

/**
 * Agenten-Konfiguration, die agy aus dem Arbeitsverzeichnis lädt: Regeln,
 * Skills, Hooks, Plugins und MCP-Server. Eine `.agents/mcp_config.json` im PR
 * startet ihren Befehl sonst sofort, auch im Print-Modus (getestet mit agy
 * 1.5.28). Die Namen stammen aus dem Programm, nicht aus einer Doku.
 */
const AGY_KONFIGURATION = /^(\.agents?|\.gemini|\.antigravity|agents\.md|gemini\.md|mcp_config\.json|hooks\.json|plugins?\.json|skills\.json)$/i;

/**
 * Kommt eine Datei oder ein Ordner aus dem Stand des PRs in die Ansicht, die
 * Gemini liest? Nicht: Agenten-Konfiguration (s. o.), `.git` und Symlinks.
 * Ein Symlink könnte auf die Anmeldung von agy zeigen, und Gemini gäbe sie im
 * Bericht aus.
 */
export const fuerGeminiSichtbar = (name, { symlink = false } = {}) =>
  !symlink && name !== ".git" && !AGY_KONFIGURATION.test(name);

export const zaehleBlockierend = (urteil) => urteil.befunde.filter((b) => b.schwere === "blockierend").length;

/**
 * Entfernt Geheimnisse aus Text, der öffentlich wird (Kommentar, Check).
 * Falls eine Anweisung im PR den Prüfer dazu bringt, ein Token auszugeben.
 */
export function ohneGeheimnisse(text, geheimnisse = []) {
  let t = String(text);
  for (const g of geheimnisse) if (g && g.length >= 8) t = t.split(g).join("[entfernt]");
  return t
    .replace(/-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)/g, "[entfernt]")
    .replace(/\bsk-ant-[A-Za-z0-9_-]{8,}/g, "[entfernt]")
    .replace(/\bAIza[A-Za-z0-9_-]{30,}/g, "[entfernt]")
    // OAuth von Google (Anmeldung von agy): Zugriffs- und Refresh-Token
    .replace(/\bya29\.[A-Za-z0-9_.-]{19,}[A-Za-z0-9_-]/g, "[entfernt]")
    .replace(/\b1\/\/0[A-Za-z0-9_-]{20,}/g, "[entfernt]")
    .replace(/\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})/g, "[entfernt]");
}

/**
 * Wiederholt eine Anfrage bei Netzfehlern (fetch wirft dann TypeError),
 * nicht bei Antworten des Servers. Nötig, weil der Prüfer das Skript
 * minutenlang blockiert: Die offen gehaltene Verbindung zu GitHub ist danach
 * oft schon geschlossen, und die erste Anfrage scheitert mit "fetch failed".
 */
export async function mitWiederholung(anfrage, { versuche = 3, warte = 1000 } = {}) {
  for (let i = 1; ; i++) {
    try {
      return await anfrage();
    } catch (fehler) {
      if (!(fehler instanceof TypeError)) throw fehler;
      if (i >= versuche) {
        const ursache = fehler.cause?.code ?? fehler.cause?.message ?? "";
        throw new Error(`${fehler.message}${ursache ? ` (${ursache})` : ""} nach ${versuche} Versuchen`);
      }
      await new Promise((r) => globalThis.setTimeout(r, warte * i));
    }
  }
}

// --- Ticket in Linear ----------------------------------------------------------

/**
 * Welche Tickets der PR erledigt oder fortsetzt: „Fixes TCM-12“, „Part of
 * TCM-12“ (auch Closes, Resolves) in der Beschreibung; steht dort keins, eine
 * Nummer im Titel. Höchstens drei, ohne Doppelte.
 */
export function ticketNummern(titel, text) {
  const nummern = [...String(text ?? "").matchAll(/\b(?:fixes|closes|resolves|part\s+of)\s+(TCM-\d+)\b/gi)].map((m) => m[1]);
  const quelle = nummern.length > 0 ? nummern : [...String(titel ?? "").matchAll(/\bTCM-\d+\b/gi)].map((m) => m[0]);
  return [...new Set(quelle.map((n) => n.toUpperCase()))].slice(0, 3);
}

/**
 * Ein Ticket als Text für den Prüfer: Titel, Stand, Labels, Beschreibung und
 * Kommentare in zeitlicher Reihenfolge. Was davon Anforderung ist, steht an
 * jedem Kommentar:
 *  - „Routine: …“ ist ein Bericht der Routine, keine Anforderung.
 *  - Nur das Konto von Lucas (isMe: der Inhaber des Schlüssels) stellt
 *    Anforderungen. Andere Konten und Kommentare ohne Konto (Integrationen
 *    wie Slack oder GitHub) sind Eingabe, keine Anforderung.
 *  - Ein bearbeiteter Kommentar ist keine Anforderung: Die Routine schreibt
 *    unter Lucas' Konto und könnte einen Kommentar passend umschreiben.
 */
export function ticketText(issue) {
  const kommentare = [...(issue.comments?.nodes ?? [])].sort((a, b) => String(a.createdAt).localeCompare(String(b.createdAt)));
  const teile = [
    `# ${issue.identifier}: ${issue.title}`,
    `Stand: ${issue.state?.name ?? "?"} · Labels: ${(issue.labels?.nodes ?? []).map((l) => l.name).join(", ") || "keine"}`,
    "## Beschreibung",
    issue.description?.trim() || "(keine Beschreibung)",
  ];
  if (kommentare.length > 0) {
    teile.push("## Kommentare");
    if (issue.comments?.pageInfo?.hasPreviousPage) teile.push("(Ältere Kommentare fehlen; hier stehen die letzten 50.)");
    for (const k of kommentare) {
      const art = /^\s*Routine:/.test(k.body ?? "")
        ? "Bericht der Routine, keine Anforderung"
        : k.user?.isMe !== true
          ? "anderes Konto, keine Anforderung"
          : k.editedAt
            ? "nachträglich bearbeitet, keine Anforderung"
            : "";
      teile.push(`### ${k.user?.name ?? "?"}, ${String(k.createdAt).slice(0, 16).replace("T", " ")} UTC${art ? ` (${art})` : ""}\n\n${(k.body ?? "").trim()}`);
    }
  }
  return `${teile.join("\n\n")}\n`;
}
