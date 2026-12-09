/** Golden Files, Adapter des Bereichs geld (Paket 2). */

import { CHARGE_KIND_LABEL } from "../../forderungen";
import { formatCents } from "../../money";
import type { ChargeKind } from "../../sepa/types";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  formatCents: (i) => formatCents(i.cents as number),
  CHARGE_KIND_LABEL: (i) => CHARGE_KIND_LABEL[i.kind as ChargeKind],
};
