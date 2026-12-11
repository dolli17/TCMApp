/** Golden Files, Adapter des Bereichs konto (Paket 3). */

import { mandatZeile } from "../../abrechnung";
import { arbeitsdienstText, type ArbeitsdienstZeile } from "../../arbeitsdienst";
import { merkmalBeschreibung, type MerkmalSicht } from "../../merkmaltexte";
import { onboardingSchritte, type MeinOnboarding } from "../../onboarding";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  mandatZeile: (i) => mandatZeile(i.mandat as Parameters<typeof mandatZeile>[0]),
  merkmalBeschreibung: (i) =>
    merkmalBeschreibung(i.code as string, i.beschreibung as string, i.sicht as MerkmalSicht),
  onboardingSchritte: (i) => onboardingSchritte(i.onboarding as Pick<MeinOnboarding, "schritte">),
  arbeitsdienstText: (i) => arbeitsdienstText(i.zeile as ArbeitsdienstZeile),
};
