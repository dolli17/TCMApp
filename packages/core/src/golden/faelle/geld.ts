/**
 * Golden Files, Bereich geld: Geld (money.test.ts, forderungen.test.ts). Paket 2.
 */

import { Constants } from "../../database.types";
import { type GoldenEingabe } from "../hilfen";

const formatCentsFaelle: GoldenEingabe[] = [
  { name: "Beitrag", input: { cents: 1900 } },
  { name: "null", input: { cents: 0 } },
  { name: "Cent", input: { cents: 5 } },
];

// Je Wert des Enums forderungsart ein Fall, in der Reihenfolge des Enums.
const chargeKindFaelle: GoldenEingabe[] = Constants.public.Enums.forderungsart.map(
  (kind) => ({ name: kind, input: { kind } }),
);

export const faelle: Record<string, GoldenEingabe[]> = {
  formatCents: formatCentsFaelle,
  CHARGE_KIND_LABEL: chargeKindFaelle,
};
