/** Golden Files, Adapter des Bereichs konto (Paket 3). */

import { merkmalBeschreibung, type MerkmalSicht } from "../../merkmaltexte";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  merkmalBeschreibung: (i) =>
    merkmalBeschreibung(i.code as string, i.beschreibung as string, i.sicht as MerkmalSicht),
};
