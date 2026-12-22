import { canStartAt, type freeCourtsNow, freeGaps } from "@tcm/core";

/** Erste spätere Lücke im geladenen Tagesplan, wenn zum nächsten Start nichts frei ist. */
export function naechsteLuecke(plan: Parameters<typeof freeCourtsNow>[0]) {
  return plan.courtIds
    .flatMap((courtId) => freeGaps({ ...plan, courtId }).slice(0, 1))
    .sort((a, b) => a.from - b.from || b.until - a.until)[0];
}

/** Ein konkreter Tipp auf Start darf nie auf einem anderen Platz oder zu einer anderen Zeit landen. */
export function buchungsWunsch(
  plan: Parameters<typeof freeCourtsNow>[0], platz: string | null, start: string | null,
) {
  if (platz === null && start === null) {
    const luecke = naechsteLuecke(plan);
    return luecke && { courtId: luecke.courtId, minute: luecke.from };
  }
  if (!platz || !plan.courtIds.includes(platz)) return;
  const minute = start === null
    ? freeGaps({ ...plan, courtId: platz })[0]?.from
    : Number(start);
  if (minute === undefined || !Number.isInteger(minute) || minute < plan.openingMinutes ||
    minute + plan.durationMinutes > plan.closingMinutes || (minute - plan.openingMinutes) % plan.slotMinutes) return;
  if (canStartAt({ ...plan, courtId: platz, minute })) return { courtId: platz, minute };
}
