/**
 * Der Bereich "Verein": Getränke, Veranstaltungen und Arbeitsdienst als drei
 * Reiter (docs/design/ios-stil.md, Abschnitt 4; TCM-42).
 *
 * /verein führt auf den zuletzt gewählten Reiter, beim ersten Mal auf die
 * Getränke. Gemerkt wird er in einem Cookie, damit schon der Server weiß,
 * wohin - ohne Umweg über eine leere Seite.
 */

export type VereinReiter = "getraenke" | "veranstaltungen" | "arbeitsdienst";

export const VEREIN_REITER: readonly { reiter: VereinReiter; label: string }[] = [
  { reiter: "getraenke", label: "Getränke" },
  { reiter: "veranstaltungen", label: "Veranstaltungen" },
  { reiter: "arbeitsdienst", label: "Arbeitsdienst" },
];

export const VEREIN_REITER_COOKIE = "tcm_verein_reiter";

export function alsVereinReiter(wert: string | undefined): VereinReiter {
  return VEREIN_REITER.find((r) => r.reiter === wert)?.reiter ?? "getraenke";
}

/** Die Kategorien der Karte (drink_items.category) auf Deutsch, wie in iOS. */
const KATEGORIE: Record<string, string> = { drink: "Getränke", food: "Essen & Snacks" };

/**
 * Die Karte nach Kategorie, in der Reihenfolge der Karte. Gibt es nur eine
 * Kategorie, steht alles unter "Getränkekarte" (wie `GetraenkeAnsicht.abschnitte`
 * in iOS).
 */
export function kartenAbschnitte<T extends { category?: string | null }>(
  karte: readonly T[],
): { titel: string; artikel: T[] }[] {
  const gruppen: { titel: string; artikel: T[] }[] = [];
  for (const a of karte) {
    const titel = KATEGORIE[a.category ?? ""] ?? "Weiteres";
    const gruppe = gruppen.find((g) => g.titel === titel);
    if (gruppe) gruppe.artikel.push(a);
    else gruppen.push({ titel, artikel: [a] });
  }
  if (gruppen.length <= 1) return karte.length === 0 ? [] : [{ titel: "Getränkekarte", artikel: [...karte] }];
  return gruppen;
}
