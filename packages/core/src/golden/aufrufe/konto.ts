/** Golden Files, Adapter des Bereichs konto (Paket 3). */

import { mandatZeile } from "../../abrechnung";
import { laufendeEinzuegeText, mandatAktion, mandatHinweis, zahlerWechselText } from "../../mandat";
import { arbeitsdienstText, type ArbeitsdienstZeile } from "../../arbeitsdienst";
import { merkmalBeschreibung, type MerkmalSicht } from "../../merkmaltexte";
import { onboardingSchritte, wartetAufElternteil, type MeinOnboarding } from "../../onboarding";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  mandatZeile: (i) => mandatZeile(i.mandat as Parameters<typeof mandatZeile>[0]),
  mandatHinweis: (i) => mandatHinweis(i as Parameters<typeof mandatHinweis>[0]),
  mandatAktion: (i) => mandatAktion(i as Parameters<typeof mandatAktion>[0]),
  laufendeEinzuegeText: (i) => laufendeEinzuegeText(i.mein_mandat as Parameters<typeof laufendeEinzuegeText>[0], i.vorWechsel as boolean),
  zahlerWechselText: (i) => zahlerWechselText(i.zahler as Parameters<typeof zahlerWechselText>[0]),
  merkmalBeschreibung: (i) =>
    merkmalBeschreibung(i.code as string, i.beschreibung as string, i.sicht as MerkmalSicht),
  onboardingSchritte: (i) => onboardingSchritte(i.onboarding as Pick<MeinOnboarding, "schritte">),
  wartetAufElternteil: (i) =>
    wartetAufElternteil(
      i.onboarding as Parameters<typeof wartetAufElternteil>[0],
      i.angemeldetePersonId as string,
      i.erlaubt as string[],
    ),
  arbeitsdienstText: (i) => arbeitsdienstText(i.zeile as ArbeitsdienstZeile),
};
