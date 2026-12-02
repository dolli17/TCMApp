/**
 * Risikoklasse eines Pull Requests, nur aus den geänderten Pfaden.
 * Deterministisch und ohne KI: Schicht 1 der Prüfung (docs/pruefung.md).
 *
 *   gruen - nur Doku und Bilder. Der KI-Prüfer läuft nicht.
 *   gelb  - normaler Code. Der KI-Prüfer entscheidet.
 *   rot   - Pfade, die immer ein Mensch freigibt (`/freigabe <sha>` von
 *           Lucas), auch wenn der KI-Prüfer nichts findet.
 *
 * Rot ist alles, womit ein Agent seine eigenen Regeln, seinen Prüfer, die
 * Datenbank, die Anmeldung oder die Abhängigkeiten ändert.
 */

/** [Muster, Grund] - ein Treffer macht den PR rot. */
export const ROT = [
  [/^\.github\//, "Workflows und PR-Vorlage (der Prüfer selbst)"],
  [/^\.claude\//, "Einstellungen und Sperren der Agenten"],
  [/^scripts\/(claude|pruefung)\//, "Wächter, Sitzungsstart und Prüfer"],
  [/^scripts\/(ci-lokal|e2e)\.sh$/, "Ablauf der CI"],
  [/^deploy\//, "Deploy auf den Server"],
  [/(^|\/)CLAUDE\.md$/, "Regeln für die Agenten"],
  [/^(CONTRIBUTING\.md|\.mcp\.json|skills-lock\.json)$/, "Regeln und Werkzeuge der Agenten"],
  [/^package\.json$/, "Skripte des Repos (verify, e2e)"],
  [/^docs\/routine-tickets\.md$/, "Auftrag der Routine"],
  [/^supabase\/migrations\//, "Migration (Schema, RLS, Rechte)"],
  [/^supabase\/config\.toml$/, "Konfiguration von Supabase"],
  [/^supabase\/functions\/member-login\//, "Anmeldung (Edge Function)"],
  [/^apps\/web\/src\/middleware\.ts$/, "Anmeldung und CSP im Web"],
  [/^apps\/web\/src\/lib\/(supabase\/|sicherheit\.ts$)/, "Anmeldung und Sicherheit im Web"],
  [/(^|\/)pnpm-lock\.yaml$/, "Abhängigkeiten"],
  [/(^|\/)(gradle\/libs\.versions\.toml|Package\.resolved)$/, "Abhängigkeiten der Apps"],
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
