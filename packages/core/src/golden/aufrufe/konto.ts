/** Golden Files, Adapter des Bereichs konto (Paket 3). */

import { abrechnungsAnteile, mandatZeile } from "../../abrechnung";
import { laufendeEinzuegeText, mandatAktion, mandatHinweis } from "../../mandat";
import { arbeitsdienstText, type ArbeitsdienstZeile } from "../../arbeitsdienst";
import { merkmalBeschreibung, type MerkmalSicht } from "../../merkmaltexte";
import { onboardingSchritte, type MeinOnboarding } from "../../onboarding";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  abrechnungsAnteile: (i) => abrechnungsAnteile(i.forderungen as Parameters<typeof abrechnungsAnteile>[0], i.laufend as number),
  mandatZeile: (i) => mandatZeile(i.mandat as Parameters<typeof mandatZeile>[0]),
  mandatHinweis: (i) => mandatHinweis(i as Parameters<typeof mandatHinweis>[0]),
  mandatAktion: (i) => mandatAktion(i as Parameters<typeof mandatAktion>[0]),
  laufendeEinzuegeText: (i) => laufendeEinzuegeText(i.mein_mandat as Parameters<typeof laufendeEinzuegeText>[0], i.vorWechsel as boolean),
  merkmalBeschreibung: (i) =>
    merkmalBeschreibung(i.code as string, i.beschreibung as string, i.sicht as MerkmalSicht),
  onboardingSchritte: (i) => onboardingSchritte(i.onboarding as Pick<MeinOnboarding, "schritte">),
  arbeitsdienstText: (i) => arbeitsdienstText(i.zeile as ArbeitsdienstZeile),
};
