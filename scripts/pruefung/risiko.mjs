/**
 * Risikoklasse eines Pull Requests, nur aus den geänderten Pfaden.
 * Deterministisch und ohne KI: Schicht 1 der Prüfung (docs/pruefung.md).
 *
 *   gruen - nur Doku und Bilder. Der KI-Prüfer läuft nicht.
 *   gelb  - normaler Code. Die KI-Prüfer entscheiden; sind beide grün,
 *           mergt der PR von selbst (Auto-Merge).
 *   rot   - Pfade, die immer ein Mensch freigibt (`/freigabe <sha>` von
 *           Lucas), auch wenn die KI-Prüfer nichts finden.
 *
 * Rot ist nur, womit ein Agent seine eigenen Regeln, seine Prüfer, den Deploy
 * oder die Anmeldung ändert. Migrationen und Abhängigkeiten sind seit dem
 * 13.12.2026 gelb: main ist Dev mit Testdaten, und nach Prod kommt beides erst
 * mit dem Release, das Lucas freigibt.
 */

/** [Muster, Grund] - ein Treffer macht den PR rot. */
export const ROT = [
  [/^\.github\//, "Workflows und PR-Vorlage (der Prüfer selbst)"],
  [/^\.claude\//, "Einstellungen und Helfer der Agenten"],
  [/^scripts\/(claude|pruefung)\//, "Sitzungsstart und Prüfer"],
  [/^scripts\/(ci-lokal|e2e)\.sh$/, "Ablauf der CI"],
  [/^deploy\//, "Deploy auf den Server"],
  [/(^|\/)CLAUDE\.md$/, "Regeln für die Agenten"],
  [/^(CONTRIBUTING\.md|\.mcp\.json|skills-lock\.json)$/, "Regeln und Werkzeuge der Agenten"],
  [/^package\.json$/, "Skripte des Repos (verify, e2e)"],
  [/^docs\/(routine-tickets|pruefung)\.md$/, "Auftrag der Routine und Regeln der Prüfung"],
  [/^supabase\/config\.toml$/, "Konfiguration von Supabase"],
  [/^supabase\/functions\/member-login\//, "Anmeldung (Edge Function)"],
  [/^apps\/web\/src\/middleware\.ts$/, "Anmeldung und CSP im Web"],
  [/^apps\/web\/src\/lib\/(supabase\/|sicherheit\.ts$)/, "Anmeldung und Sicherheit im Web"],
];

/** Nur Doku: Markdown außerhalb der roten Pfade und Bilder. */
const DOKU = /(\.md|\.png|\.jpe?g|\.gif|\.webp)$/i;

/**
 * @param {{ filename: string, previous_filename?: string }[]} dateien
 *   Einträge wie aus GET /pulls/{n}/files.
 * @returns {{ stufe: "gruen" | "gelb" | "rot", gruende: string[] }}
 */
export function klassifiziere(dateien) {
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
  if (gruende.size > 0) {
    return {
      stufe: "rot",
      gruende: [...gruende].map(([grund, pfade]) => `${grund}: ${[...new Set(pfade)].join(", ")}`),
    };
  }
  if (nurDoku) return { stufe: "gruen", gruende: ["nur Doku und Bilder"] };
  return { stufe: "gelb", gruende: [] };
}
