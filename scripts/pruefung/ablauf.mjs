/**
 * Entscheidungen der Prüfung als reine Funktionen (getestet in
 * ablauf.test.mjs). Ein- und Ausgabe macht pruefen.mjs.
 */

export const MAX_RUNDEN = 3;
export const CHECK_NAME = "pruefung";
export const LABEL_MENSCH = "needs-human";

const MARKER = /<!-- tcm-pruefung runde=(\d+) sha=([0-9a-f]{40}) blockierend=(\d+) -->/;

/** Unsichtbare Zeile am Ende jedes Prüfberichts; daraus liest die nächste Runde. */
export function marker({ runde, sha, blockierend }) {
  return `<!-- tcm-pruefung runde=${runde} sha=${sha} blockierend=${blockierend} -->`;
}

/**
 * Frühere Runden aus den Kommentaren des Prüfers. Kommentare anderer Konten
 * zählen nicht, auch wenn sie den Marker enthalten.
 */
export function leseRunden(kommentare, botLogin) {
  const runden = [];
  for (const k of kommentare) {
    if (k.user?.login !== botLogin) continue;
    const m = MARKER.exec(k.body ?? "");
    if (m) runden.push({ runde: Number(m[1]), sha: m[2], blockierend: Number(m[3]), body: k.body });
  }
  return runden;
}

/**
 * Die Freigabe eines Menschen für genau diesen Commit:
 * ein Kommentar `/freigabe <sha>` (mindestens 7 Zeichen) vom Freigeber,
 * geschrieben im Browser oder mit gh, nicht über eine App. Was Claude-Sitzungen
 * über den GitHub-Proxy oder das MCP schreiben, trägt performed_via_github_app
 * und zählt deshalb nicht, obwohl es unter demselben Konto erscheint.
 */
export function findeFreigabe(kommentare, { freigeber, sha }) {
  for (const k of kommentare) {
    if (k.user?.login !== freigeber) continue;
    if (k.performed_via_github_app) continue;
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
 *   pruefen         - KI-Prüfer läuft, Runde `runde`
 */
export function plane({ stufe, runden, sha, freigabe }) {
  if (freigabe) return { aktion: "freigegeben" };
  if (stufe === "gruen") return { aktion: "gruen" };
  const schon = runden.find((r) => r.sha === sha);
  if (schon) return { aktion: "wiederverwenden", runde: schon.runde, blockierend: schon.blockierend };
  const blockiert = runden.filter((r) => r.blockierend > 0).length;
  if (blockiert >= MAX_RUNDEN) return { aktion: "needs-human" };
  return { aktion: "pruefen", runde: runden.length + 1 };
}

/**
 * Ergebnis des Checks `pruefung`. Nur "success" lässt den Merge zu; ein
 * fehlender Check ebenso wenig wie "failure".
 */
export function abschluss({ stufe, aktion, runde, blockierend }) {
  if (aktion === "freigegeben") {
    return { conclusion: "success", titel: "Von Lucas freigegeben", mensch: false };
  }
  if (aktion === "gruen") {
    return { conclusion: "success", titel: "Nur Doku, keine KI-Prüfung nötig", mensch: false };
  }
  if (aktion === "needs-human") {
    return {
      conclusion: "failure",
      titel: `Nach ${MAX_RUNDEN} Runden noch Befunde: Lucas entscheidet`,
      mensch: true,
    };
  }
  if (blockierend > 0) {
    const letzte = runde >= MAX_RUNDEN;
    return {
      conclusion: "failure",
      titel: letzte
        ? `${blockierend} blockierende Befunde nach Runde ${runde}: Lucas entscheidet`
        : `${blockierend} blockierende Befunde (Runde ${runde} von ${MAX_RUNDEN})`,
      mensch: letzte,
    };
  }
  if (stufe === "rot") {
    return { conclusion: "failure", titel: "Keine Befunde, aber Pfade mit Pflicht-Freigabe: wartet auf Lucas", mensch: false };
  }
  return { conclusion: "success", titel: "Keine blockierenden Befunde", mensch: false };
}

/** Holt das Urteil aus der Ausgabe von `claude -p --output-format json`. */
export function leseUrteil(stdout) {
  const aussen = JSON.parse(stdout);
  if (aussen.is_error) throw new Error(`Prüfer meldet einen Fehler: ${String(aussen.result).slice(0, 300)}`);
  let urteil = aussen.structured_output;
  if (!urteil && typeof aussen.result === "string") {
    const block = /```json\s*([\s\S]*?)```/.exec(aussen.result);
    urteil = JSON.parse(block ? block[1] : aussen.result);
  }
  if (!urteil || !Array.isArray(urteil.befunde) || typeof urteil.zusammenfassung !== "string") {
    throw new Error("Prüfer lieferte kein Urteil im erwarteten Format.");
  }
  urteil.kriterien ??= [];
  urteil.erledigt ??= [];
  return urteil;
}

export const zaehleBlockierend = (urteil) => urteil.befunde.filter((b) => b.schwere === "blockierend").length;
