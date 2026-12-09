/** Golden Files, Adapter des Bereichs grundlage (Paket 0). */

import { translateDbError, type PostgresLikeError } from "../../errors";
import {
  abrechnungKopf, abrechnungsPersonen, gewaehltePerson, handelbarePersonen, handelnKopf, ichLesen, umschalterText,
} from "../../ich";
import { sichererWeiterPfad } from "../../weiterleitung";
import { zugangsGrund } from "../../zugang";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  translateDbError: (i) => translateDbError(i.error as PostgresLikeError | null | undefined),
  zugangsGrund: (i) => zugangsGrund(i.wert as string | null | undefined),
  sichererWeiterPfad: (i) =>
    i.fallback === undefined ? sichererWeiterPfad(i.wert) : sichererWeiterPfad(i.wert, i.fallback as string),
  // Ein Aufruf, sechs Ergebnisse fuer dieselbe Eingabe. umschalterText steht
  // fuer jede handelbare Person in deren Reihenfolge.
  umschalter: (i) => {
    const ich = ichLesen(i.ich);
    const personId = i.personId as string | null | undefined;
    const handelbar = handelbarePersonen(ich);
    return {
      handelbarePersonen: handelbar.map((p) => p.id),
      gewaehltePerson: gewaehltePerson(ich, personId)?.id ?? null,
      handelnKopf: handelnKopf(ich, personId),
      umschalterText: handelbar.map((p) => umschalterText(ich, p)),
      abrechnungsPersonen: abrechnungsPersonen(ich).map((p) => p.id),
      abrechnungKopf: abrechnungKopf(ich, personId),
    };
  },
};
