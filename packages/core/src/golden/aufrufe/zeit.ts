/** Golden Files, Adapter des Bereichs zeit (Paket 1). */

import { berlinTime, minutesOf, minutesToTime, timeToMinutes } from "../../booking";
import { dayLabel, dayTag } from "../../home";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  berlinTime: (i) => berlinTime(i.day as string, i.minutes as number),
  minutesOf: (i) => minutesOf(i.iso as string),
  minutesToTime: (i) => minutesToTime(i.minutes as number),
  timeToMinutes: (i) => timeToMinutes(i.value as string),
  dayLabel: (i) => dayLabel(i.startsAt as string, new Date(i.now as string)),
  dayTag: (i) => dayTag(i.startsAt as string, new Date(i.now as string)),
};
