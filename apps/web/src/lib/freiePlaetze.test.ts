import { expect, test } from "vitest";
import { buchungsWunsch, naechsteLuecke } from "./freiePlaetze";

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

test("Von Start bleiben der Platz und die konkrete Zeit erhalten", () => {
  expect(buchungsWunsch(plan, "1", "1050")).toEqual({ courtId: "1", minute: 1050 });
  // Der Wunsch ist belegt, obwohl Platz 2 frei wäre.
  expect(buchungsWunsch(plan, "1", "930")).toBeUndefined();
  expect(buchungsWunsch(plan, "2", "931")).toBeUndefined();
  expect(buchungsWunsch(plan, "3", "1050")).toBeUndefined();
  expect(buchungsWunsch(plan, null, null)).toEqual({ courtId: "2", minute: 930 });
});
