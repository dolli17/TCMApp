import { expect, test } from "vitest";
import { naechsteLuecke } from "./freiePlaetze";

const plan = {
  day: "2026-12-17", courtIds: ["1", "2"], openingMinutes: 480, closingMinutes: 1260,
  slotMinutes: 30, durationMinutes: 60, leadDays: 7, now: new Date("2026-12-17T14:10:00+01:00"),
  occupied: [
    { platz_id: "1", beginn: "2026-12-17T14:00:00+01:00", ende: "2026-12-17T17:00:00+01:00" },
    { platz_id: "2", beginn: "2026-12-17T14:00:00+01:00", ende: "2026-12-17T15:15:00+01:00" },
  ],
};

test("Der früheste freie Beginn zählt über alle Plätze hinweg und liegt im Raster", () => {
  expect(naechsteLuecke(plan)).toEqual({ courtId: "2", from: 930, until: 1260 });
});

test("Für den Rest des Tages passt keine volle Buchung mehr", () => {
  expect(naechsteLuecke({ ...plan, now: new Date("2026-12-17T20:01:00+01:00") })).toBeUndefined();
});
