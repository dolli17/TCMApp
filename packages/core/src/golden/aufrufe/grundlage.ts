/** Golden Files, Adapter des Bereichs grundlage (Paket 0). */

import { translateDbError, type PostgresLikeError } from "../../errors";
import { sichererWeiterPfad } from "../../weiterleitung";
import { zugangsGrund } from "../../zugang";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  translateDbError: (i) => translateDbError(i.error as PostgresLikeError | null | undefined),
  zugangsGrund: (i) => zugangsGrund(i.wert as string | null | undefined),
  sichererWeiterPfad: (i) =>
    i.fallback === undefined ? sichererWeiterPfad(i.wert) : sichererWeiterPfad(i.wert, i.fallback as string),
};
