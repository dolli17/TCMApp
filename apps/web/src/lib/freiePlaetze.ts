import { type freeCourtsNow, freeGaps } from "@tcm/core";

/** Erste spätere Lücke im geladenen Tagesplan, wenn zum nächsten Start nichts frei ist. */
export function naechsteLuecke(plan: Parameters<typeof freeCourtsNow>[0]) {
  return plan.courtIds
    .flatMap((courtId) => freeGaps({ ...plan, courtId }).slice(0, 1))
    .sort((a, b) => a.from - b.from || b.until - a.until)[0];
}
