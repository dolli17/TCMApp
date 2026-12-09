/**
 * Golden Files, Bereich zeit: Zeitrechnung (booking.test.ts, home.test.ts). Paket 1.
 */

import { berlinTime } from "../../booking";
import { type GoldenEingabe, um } from "../hilfen";

// ---------------------------------------------------------------------------
// Zeitrechnung (booking.test.ts, home.test.ts)
// ---------------------------------------------------------------------------

const berlinTimeFaelle: GoldenEingabe[] = [
  { name: "Sommer: 18:30 Berlin ist 16:30 UTC", input: { day: "2026-07-15", minutes: 1110 } },
  { name: "Winter: 18:30 Berlin ist 17:30 UTC", input: { day: "2026-01-15", minutes: 1110 } },
  { name: "Tag der Umstellung auf Sommerzeit, 10:00", input: { day: "2026-03-29", minutes: 600 } },
  { name: "Tag der Umstellung auf Winterzeit, 10:00", input: { day: "2026-10-25", minutes: 600 } },
  { name: "Mitternacht im Sommer ist in UTC noch der Vortag", input: { day: "2026-09-28", minutes: 30 } },
];

// "ist die Umkehrung von minutesOf": je Tag drei Uhrzeiten
const minutesOfUmkehrung: GoldenEingabe[] = ["2026-01-15", "2026-07-15", "2026-03-29", "2026-10-25"].flatMap(
  (tag) =>
    [480, 750, 1200].map((min) => ({
      name: `Umkehrung von berlinTime: ${tag} ${String(Math.floor(min / 60)).padStart(2, "0")}:${String(min % 60).padStart(2, "0")}`,
      input: { iso: berlinTime(tag, min).toISOString() },
    })),
);

const minutesOfFaelle: GoldenEingabe[] = [
  { name: "Sommerzeit: 16:30 UTC ist 18:30 Berlin", input: { iso: "2026-07-15T16:30:00Z" } },
  { name: "Winterzeit: 17:30 UTC ist 18:30 Berlin", input: { iso: "2026-01-15T17:30:00Z" } },
  ...minutesOfUmkehrung,
];

const minutesToTimeFaelle: GoldenEingabe[] = [
  { name: "halbe Stunde", input: { minutes: 510 } },
  { name: "Mitternacht", input: { minutes: 0 } },
  { name: "Schluss", input: { minutes: 1260 } },
];

const timeToMinutesFaelle: GoldenEingabe[] = [
  { name: "Schluss", input: { value: "21:00" } },
  { name: "Oeffnung", input: { value: "08:00" } },
  { name: "halbe Stunde", input: { value: "14:30" } },
  { name: "vor der Oeffnung", input: { value: "06:00" } },
];

// home.test.ts: Montag, 28.09.2026, 14:00 Berlin
export const HOME_JETZT = um("2026-09-28", "14:00");

const dayLabelFaelle: GoldenEingabe[] = [
  { name: "heute", input: { startsAt: um("2026-09-28", "17:00"), now: HOME_JETZT } },
  { name: "morgen", input: { startsAt: um("2026-09-29", "17:00"), now: HOME_JETZT } },
  { name: "danach Wochentag und Datum", input: { startsAt: um("2026-10-01", "19:00"), now: HOME_JETZT } },
  // Zeitumstellung: der Tag zaehlt nach Berliner Kalender, nicht nach 24 Stunden
  {
    name: "Zeitumstellung: Samstag spaet, Termin Sonntag frueh",
    input: { startsAt: um("2026-10-25", "09:00"), now: um("2026-10-24", "23:30") },
  },
  {
    name: "Zeitumstellung: Samstag, Termin Montag",
    input: { startsAt: um("2026-10-26", "09:00"), now: um("2026-10-24", "23:30") },
  },
  {
    name: "Zeitumstellung: kurz nach Mitternacht Berlin, in UTC noch der Vortag",
    input: { startsAt: um("2026-03-29", "10:00"), now: um("2026-03-29", "00:30") },
  },
];

const dayTagFaelle: GoldenEingabe[] = [
  { name: "heute", input: { startsAt: um("2026-09-28", "17:00"), now: HOME_JETZT } },
  { name: "morgen", input: { startsAt: um("2026-09-29", "17:00"), now: HOME_JETZT } },
  { name: "danach der Wochentag", input: { startsAt: um("2026-09-30", "17:00"), now: HOME_JETZT } },
  {
    name: "Zeitumstellung: Samstag spaet, Termin Sonntag frueh",
    input: { startsAt: um("2026-10-25", "09:00"), now: um("2026-10-24", "23:30") },
  },
  {
    name: "Zeitumstellung: Samstag, Termin Montag",
    input: { startsAt: um("2026-10-26", "09:00"), now: um("2026-10-24", "23:30") },
  },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  berlinTime: berlinTimeFaelle,
  minutesOf: minutesOfFaelle,
  minutesToTime: minutesToTimeFaelle,
  timeToMinutes: timeToMinutesFaelle,
  dayLabel: dayLabelFaelle,
  dayTag: dayTagFaelle,
};
