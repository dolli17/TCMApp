/**
 * Risikoklasse eines Pull Requests aus den geänderten Pfaden, dem Namen des
 * Branches und der Größe. Deterministisch und ohne KI: Schicht 1 der Prüfung (docs/pruefung.md).
 *
 *   gruen - nur Doku und Bilder. Der KI-Prüfer läuft nicht.
 *   gelb  - normaler Code. Die KI-Prüfer entscheiden; sind beide grün,
 *           mergt der PR von selbst (Auto-Merge).
 *   rot   - Pfade, die immer ein Mensch freigibt (`/freigabe <sha>` von
 *           Lucas), auch wenn die KI-Prüfer nichts finden.
 *
 * Rot ist erstens, womit ein Agent seine eigenen Regeln, seine Prüfer, den
 * Deploy oder die Anmeldung ändert. Zweitens, was sich schwer zurücknehmen
 * lässt oder eine Frage der Richtung ist: Migrationen (eine gemergte wird nie
 * geändert), Branches `feature/…` und große PRs. Abhängigkeiten (Lockfiles)
 * bleiben gelb.
 */

/** Ab so vielen geänderten Zeilen (ohne Tests und Erzeugtes) ist ein PR rot. */
export const MAX_ZEILEN = 1000;

/** Zählt nicht zur Größe: Tests und Dateien, die ein Befehl erzeugt. */
const ZAEHLT_NICHT = [
  /(^|\/)(tests?|__tests__|e2e|androidTest|golden|generated)\//i,
  /\.(test|spec)\.[a-z]+$/i,
  /Tests?\.(kt|swift)$/,
  /^apps\/ios\/[^/]*Tests\//,
  /(^|\/)(pnpm-lock\.yaml|Package\.resolved|database\.types\.ts)$/,
  /^docs\/native\//,
];

/** [Muster, Grund] - ein Treffer macht den PR rot. */
export const ROT = [
  [/^\.github\//, "Workflows und PR-Vorlage (der Prüfer selbst)"],
  [/^\.claude\//, "Einstellungen und Helfer der Agenten"],
  [/^scripts\/(claude|pruefung)\//, "Sitzungsstart und Prüfer"],
  [/^scripts\/(ci\/|(ci-lokal|e2e)\.sh$)/, "Ablauf der CI"],
  [/^deploy\//, "Deploy auf den Server"],
  [/(^|\/)(AGENTS|CLAUDE)\.md$/, "Regeln für die Agenten"],
  [/^(CONTRIBUTING\.md|\.mcp\.json|skills-lock\.json)$/, "Regeln und Werkzeuge der Agenten"],
  [/^package\.json$/, "Skripte des Repos (verify, e2e)"],
  [/^docs\/pruefung\.md$/, "Regeln der Prüfung"],
  [/^supabase\/config\.toml$/, "Konfiguration von Supabase"],
  [/^supabase\/migrations\//, "Migration (läuft nach dem Merge auf Dev und wird nie mehr geändert)"],
  [/^supabase\/functions\/member-login\//, "Anmeldung (Edge Function)"],
  [/^apps\/web\/src\/middleware\.ts$/, "Anmeldung und CSP im Web"],
  [/^apps\/web\/src\/lib\/(supabase\/|sicherheit\.ts$)/, "Anmeldung und Sicherheit im Web"],
];

/** Nur Doku: Markdown außerhalb der roten Pfade und Bilder. */
const DOKU = /(\.md|\.png|\.jpe?g|\.gif|\.webp)$/i;

/**
 * @param {{ filename: string, previous_filename?: string, additions?: number, deletions?: number }[]} dateien
 *   Einträge wie aus GET /pulls/{n}/files.
 * @param {{ branch?: string }} [pr] Name des Quell-Branches.
 * @returns {{ stufe: "gruen" | "gelb" | "rot", gruende: string[] }}
 */
export function klassifiziere(dateien, { branch = "" } = {}) {
  const gruende = new Map();
  let nurDoku = dateien.length > 0;
  for (const d of dateien) {
    // Bei einer Umbenennung zählen alter und neuer Pfad.
    for (const pfad of [d.filename, d.previous_filename].filter(Boolean)) {
      for (const [muster, grund] of ROT) {
        if (muster.test(pfad)) {
          if (!gruende.has(grund)) gruende.set(grund, []);
          gruende.get(grund).push(pfad);
        }
      }
      if (!DOKU.test(pfad)) nurDoku = false;
    }
  }
  const rot = [...gruende].map(([grund, pfade]) => `${grund}: ${[...new Set(pfade)].join(", ")}`);
  // Branch und Größe zählen nicht bei reiner Doku: Die ändert kein Verhalten.
  if (!nurDoku) {
    if (/^feature\//.test(branch)) rot.push(`Feature-Branch: ${branch}`);
    const zeilen = zaehleZeilen(dateien);
    if (zeilen > MAX_ZEILEN) rot.push(`Großer PR: ${zeilen} geänderte Zeilen ohne Tests und Erzeugtes (Grenze ${MAX_ZEILEN})`);
  }
  if (rot.length > 0) return { stufe: "rot", gruende: rot };
  if (nurDoku) return { stufe: "gruen", gruende: ["nur Doku und Bilder"] };
  return { stufe: "gelb", gruende: [] };
}

/** Geänderte Zeilen (dazu plus weg) ohne Doku, Tests und erzeugte Dateien. */
export function zaehleZeilen(dateien) {
  return dateien
    .filter((d) => !DOKU.test(d.filename) && !ZAEHLT_NICHT.some((m) => m.test(d.filename)))
    .reduce((summe, d) => summe + (d.additions ?? 0) + (d.deletions ?? 0), 0);
}
