import type { AkteMitgliedschaft } from "@tcm/core";

/**
 * Die Marke der Akte zur Mitgliedschaft (neueste zuerst, person_akte).
 *
 * Nicht ich().mitglied oder akte.mitglied: Das heißt „darf im Verein
 * handeln“ (private.ist_mitglied) und ist auch bei laufender Mitgliedschaft
 * falsch, solange das Onboarding offen ist oder die Person gesperrt ist. Die
 * Sperre zeigt die Akte als eigene Marke.
 */
export function mitgliedschaftsMarke(
  s: Pick<AkteMitgliedschaft, "beginn" | "ende"> | null,
  heute: string,
): { text: string; laeuft: boolean } {
  if (!s) return { text: "ohne Mitgliedschaft", laeuft: false };
  if (s.beginn > heute) return { text: "Eintritt folgt", laeuft: false };
  if (s.ende && s.ende < heute) return { text: "ausgetreten", laeuft: false };
  return { text: "Mitglied", laeuft: true };
}
