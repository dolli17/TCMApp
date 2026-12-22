/** Golden Files, Adapter des Bereichs verwaltung (TCM-134). */

import { pfandHinweisText, rechtstextGruppen, schluesselStand, staffelFehler, staffelText, zustimmungenText } from "../../verwaltung";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  pfandHinweisText: (i) => pfandHinweisText(i.hinweis as Parameters<typeof pfandHinweisText>[0]),
  schluesselStand: (i) => schluesselStand(i.mitgliedschaft as Parameters<typeof schluesselStand>[0], i.heute as string),
  rechtstextGruppen: (i) => rechtstextGruppen(i.zeilen as Parameters<typeof rechtstextGruppen>[0]),
  zustimmungenText: (i) => zustimmungenText(i.anzahl as number),
  staffelText: (i) => staffelText(i.staffel as Parameters<typeof staffelText>[0]),
  staffelFehler: (i) => staffelFehler(i.staffel as Parameters<typeof staffelFehler>[0]),
};
