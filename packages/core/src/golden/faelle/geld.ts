/**
 * Golden Files, Bereich geld: Geld (money.test.ts, forderungen.test.ts). Paket 2.
 */

import { type GoldenEingabe } from "../hilfen";

const formatCentsFaelle: GoldenEingabe[] = [
  { name: "Beitrag", input: { cents: 1900 } },
  { name: "null", input: { cents: 0 } },
  { name: "Cent", input: { cents: 5 } },
];

const chargeKindFaelle: GoldenEingabe[] = ["fee", "drinks", "work_duty", "event", "guest", "deposit", "misc"].map(
  (kind) => ({ name: kind, input: { kind } }),
);

export const faelle: Record<string, GoldenEingabe[]> = {
  formatCents: formatCentsFaelle,
  CHARGE_KIND_LABEL: chargeKindFaelle,
};
