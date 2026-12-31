/**
 * Einordnung eines Pull Requests aus den geänderten Pfaden, dem Namen des
 * Branches und der Größe (docs/pruefung.md).
 *
 *   gruen - nur Doku und Bilder außerhalb sensibler Bereiche. Der KI-Prüfer läuft nicht.
 *   gelb  - Code oder sensible Bereiche. Claude prüft und sperrt ausschließlich
 *           bei echten blockierenden Befunden (keine Pfad-Sperren mehr).
 *
 * Sensible Bereiche (SCHWERPUNKT), Feature-Branches und große PRs werden als
 * Hinweise (`gruende`) an den Prüfer übergeben und verhindern, dass solche PRs
 * als `gruen` übersprungen werden – sie sperren aber ohne Befund nicht.
 */

/** Ab so vielen geänderten Zeilen (ohne Tests und Erzeugtes) gibt es einen Hinweis. */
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

/** [Muster, Grund] - sensible Bereiche, die Claude immer mitprüft (kein automatisches Sperren). */
export const SCHWERPUNKT = [
  [/^\.github\//, "Workflows und PR-Vorlage (der Prüfer selbst)"],
  [/^\.agents\//, "Skills und Helfer der Agenten"],
  [/^scripts\/(claude|pruefung)\//, "Sitzungsstart und Prüfer"],
  [/^scripts\/(ci\/|(ci-lokal|e2e)\.sh$)/, "Ablauf der CI"],
  [/^deploy\//, "Deploy auf den Server"],
  [/(^|\/)AGENTS\.md$/, "Regeln für die Agenten"],
  [/^(CONTRIBUTING\.md|\.mcp\.json|skills-lock\.json)$/, "Regeln und Werkzeuge der Agenten"],
  [/^package\.json$/, "Skripte des Repos (verify, e2e)"],
  [/^scripts\/straenge\.mjs$/, "Ablauf der Prüfungen (verify)"],
  [/^docs\/pruefung\.md$/, "Regeln der Prüfung"],
  [/^supabase\/config\.toml$/, "Konfiguration von Supabase"],
  [/^supabase\/migrations\//, "Migration (läuft nach dem Merge auf Dev und wird nie mehr geändert)"],
  [/^supabase\/functions\/member-login\//, "Anmeldung (Edge Function)"],
  [/^apps\/web\/src\/middleware\.ts$/, "Anmeldung und CSP im Web"],
  [/^apps\/web\/src\/lib\/(supabase\/|sicherheit\.ts$)/, "Anmeldung und Sicherheit im Web"],
];

/** Nur Doku: Markdown außerhalb der Schwerpunkte und Bilder. */
const DOKU = /(\.md|\.png|\.jpe?g|\.gif|\.webp)$/i;

/**
 * @param {{ filename: string, previous_filename?: string, additions?: number, deletions?: number }[]} dateien
 *   Einträge wie aus GET /pulls/{n}/files.
 * @param {{ branch?: string }} [pr] Name des Quell-Branches.
 * @returns {{ stufe: "gruen" | "gelb", gruende: string[] }}
 */
export function klassifiziere(dateien, { branch = "" } = {}) {
  const gruende = new Map();
  let nurDoku = dateien.length > 0;
  for (const d of dateien) {
    // Bei einer Umbenennung zählen alter und neuer Pfad.
    for (const pfad of [d.filename, d.previous_filename].filter(Boolean)) {
      for (const [muster, grund] of SCHWERPUNKT) {
        if (muster.test(pfad)) {
          if (!gruende.has(grund)) gruende.set(grund, []);
          gruende.get(grund).push(pfad);
        }
      }
      if (!DOKU.test(pfad)) nurDoku = false;
    }
  }
  const hinweise = [...gruende].map(([grund, pfade]) => `${grund}: ${[...new Set(pfade)].join(", ")}`);
  // Branch und Größe zählen nicht bei reiner Doku ohne Schwerpunkte.
  if (!nurDoku) {
    if (/^feature\//.test(branch)) hinweise.push(`Feature-Branch: ${branch}`);
    const zeilen = zaehleZeilen(dateien);
    if (zeilen > MAX_ZEILEN) hinweise.push(`Großer PR: ${zeilen} geänderte Zeilen ohne Tests und Erzeugtes (Grenze ${MAX_ZEILEN})`);
  }
  if (hinweise.length > 0) return { stufe: "gelb", gruende: hinweise };
  if (nurDoku) return { stufe: "gruen", gruende: ["nur Doku und Bilder"] };
  return { stufe: "gelb", gruende: [] };
}

/** Geänderte Zeilen (dazu plus weg) ohne Doku, Tests und erzeugte Dateien. */
export function zaehleZeilen(dateien) {
  return dateien
    .filter((d) => !DOKU.test(d.filename) && !ZAEHLT_NICHT.some((m) => m.test(d.filename)))
    .reduce((summe, d) => summe + (d.additions ?? 0) + (d.deletions ?? 0), 0);
}
