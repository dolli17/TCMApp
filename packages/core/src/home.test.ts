import { describe, expect, it } from "vitest";
import { berlinTime, timeToMinutes } from "./booking";
import {
  blockingLabel,
  berlinDay,
  bookingKicker,
  dayLabel,
  dayTag,
  groupNotifications,
  notificationSymbol, notificationZiel,
  relativeTimeLabel,
  startseitenNeuigkeiten,
  sumOpenDrinks,
  timelinePosition,
  timelineSegments,
  upcomingBookings,
} from "./home";

// Montag, 28. September 2026, 14:00 in Berlin (Sommerzeit)
const TAG = "2026-09-28";
const um = (tag: string, hhmm: string) => berlinTime(tag, timeToMinutes(hhmm));
const JETZT = um(TAG, "14:00");

describe("berlinDay", () => {
  it("rechnet in Berliner Zeit, nicht in UTC", () => {
    // 00:30 in Berlin ist in UTC noch der Vortag
    expect(berlinDay(um(TAG, "00:30"))).toBe(TAG);
  });
});

describe("upcomingBookings", () => {
  const t = (von: string, bis: string, tag = TAG) => ({
    starts_at: um(tag, von).toISOString(),
    ends_at: um(tag, bis).toISOString(),
  });

  it("laesst Vergangenes weg und behaelt, was gerade laeuft", () => {
    const liste = [t("09:00", "10:00"), t("13:30", "14:30"), t("17:00", "18:00")];
    expect(upcomingBookings(liste, JETZT)).toEqual([liste[1], liste[2]]);
  });

  it("sortiert nach Beginn", () => {
    const spaeter = t("10:00", "11:00", "2026-09-30");
    const frueher = t("17:00", "18:00");
    expect(upcomingBookings([spaeter, frueher], JETZT)).toEqual([frueher, spaeter]);
  });
});

describe("bookingKicker", () => {
  const kicker = (tag: string, von: string, bis: string) =>
    bookingKicker(um(tag, von).toISOString(), um(tag, bis).toISOString(), JETZT);

  it("heute mit Abstand", () => {
    expect(kicker(TAG, "17:00", "18:00")).toBe("Heute · in 3 Stunden");
    expect(kicker(TAG, "15:00", "16:00")).toBe("Heute · in 1 Stunde");
    expect(kicker(TAG, "14:30", "15:30")).toBe("Heute · in 30 Minuten");
  });

  it("heute, schon begonnen", () => {
    expect(kicker(TAG, "13:30", "14:30")).toBe("Heute · läuft gerade");
  });

  it("morgen und spaeter", () => {
    expect(kicker("2026-09-29", "09:00", "10:00")).toBe("Morgen");
    expect(kicker("2026-09-30", "18:00", "19:00")).toBe("Mittwoch · 30.09.");
  });
});

describe("dayLabel", () => {
  it("heute, morgen, dann Wochentag mit Datum", () => {
    expect(dayLabel(um(TAG, "17:00").toISOString(), JETZT)).toBe("Heute");
    expect(dayLabel(um("2026-09-29", "17:00").toISOString(), JETZT)).toBe("Morgen");
    expect(dayLabel(um("2026-10-01", "19:00").toISOString(), JETZT)).toBe("Donnerstag, 01.10.");
  });
});

describe("dayTag", () => {
  it("heute, morgen, dann der Wochentag", () => {
    expect(dayTag(um(TAG, "17:00").toISOString(), JETZT)).toBe("HEUTE");
    expect(dayTag(um("2026-09-29", "17:00").toISOString(), JETZT)).toBe("MORGEN");
    expect(dayTag(um("2026-09-30", "17:00").toISOString(), JETZT)).toBe("MI");
  });
});

describe("relativeTimeLabel", () => {
  const vor = (minuten: number) => new Date(JETZT.getTime() - minuten * 60_000).toISOString();

  it("am selben Tag in Minuten und Stunden", () => {
    expect(relativeTimeLabel(vor(0), JETZT)).toBe("gerade eben");
    expect(relativeTimeLabel(vor(5), JETZT)).toBe("vor 5 Min.");
    expect(relativeTimeLabel(vor(125), JETZT)).toBe("vor 2 Std.");
  });

  it("gestern, dann Wochentag, dann Datum", () => {
    expect(relativeTimeLabel(um("2026-09-27", "20:00").toISOString(), JETZT)).toBe("gestern");
    expect(relativeTimeLabel(um("2026-09-26", "10:00").toISOString(), JETZT)).toBe("Sa");
    expect(relativeTimeLabel(um("2026-09-10", "10:00").toISOString(), JETZT)).toBe("10.09.");
  });
});

describe("startseitenNeuigkeiten", () => {
  const vorTagen = (tage: number) => new Date(JETZT.getTime() - tage * 86_400_000).toISOString();
  const n = (id: string, alterTage: number, gelesen: boolean) => ({
    id, created_at: vorTagen(alterTage), read_at: gelesen ? JETZT.toISOString() : null,
  });

  it("zeigt Gelesenes nur aus den letzten sieben Tagen", () => {
    const liste = [n("frisch", 1, true), n("grenze", 7, true), n("alt", 7.01, true)];
    expect(startseitenNeuigkeiten(liste, JETZT).map((x) => x.id)).toEqual(["frisch", "grenze"]);
  });

  it("laesst Ungelesenes stehen, egal wie alt", () => {
    const liste = [n("uralt", 60, false), n("alt", 30, true)];
    expect(startseitenNeuigkeiten(liste, JETZT).map((x) => x.id)).toEqual(["uralt"]);
  });

  it("hoechstens drei, Reihenfolge bleibt", () => {
    const liste = [n("a", 20, false), n("b", 10, false), n("c", 0, true), n("d", 1, true)];
    expect(startseitenNeuigkeiten(liste, JETZT).map((x) => x.id)).toEqual(["a", "b", "c"]);
  });

  it("leer, wenn alles gelesen und alt ist", () => {
    expect(startseitenNeuigkeiten([n("alt", 8, true)], JETZT)).toEqual([]);
  });
});

describe("sumOpenDrinks", () => {
  it("zaehlt Zurueckgenommenes nicht mit", () => {
    expect(
      sumOpenDrinks([
        { total_cents: 250, voided_at: null },
        { total_cents: 180, voided_at: "2026-09-01T10:00:00Z" },
        { total_cents: 120, voided_at: null },
      ]),
    ).toBe(370);
  });
});

describe("timelineSegments", () => {
  const AUF = timeToMinutes("08:00");
  const ZU = timeToMinutes("21:00");
  const b = (von: string, bis: string, mehr: object = {}) => ({
    starts_at: um(TAG, von).toISOString(),
    ends_at: um(TAG, bis).toISOString(),
    kind: "booking",
    ...mehr,
  });

  it("legt eine Belegung prozentual auf 08-21 Uhr", () => {
    const [s] = timelineSegments([b("08:00", "09:00")], AUF, ZU);
    expect(s!.left).toBe(0);
    expect(s!.width).toBeCloseTo(100 / 13);
  });

  it("schneidet an Oeffnung und Schluss ab", () => {
    const [s] = timelineSegments([b("20:30", "22:00")], AUF, ZU);
    expect(s!.left + s!.width).toBeCloseTo(100);
  });

  it("unterscheidet die Arten nach der Statustabelle", () => {
    const arten = timelineSegments(
      [
        b("09:00", "10:00"),
        b("10:00", "11:00", { is_own: true }),
        b("11:00", "12:00", { partner_wanted: true, frei: 1 }),
        b("12:00", "13:00", { partner_wanted: true, frei: 0 }),
        b("13:00", "14:00", { kind: "blocking" }),
        // So legt die Datenbank Serientermine an: kind blocking plus series_id
        b("14:00", "15:00", { kind: "blocking", series_id: "s1" }),
      ],
      AUF,
      ZU,
    ).map((s) => s.art);
    // Sperrung flach, Serie (Training) schraffiert - zwei verschiedene Arten
    expect(arten).toEqual(["belegt", "eigen", "sucht", "belegt", "gesperrt", "serie"]);
  });

  it("ein Spiel, in das man sich eingetragen hat, ist das eigene", () => {
    const arten = timelineSegments(
      [
        // Mitspieler gesucht, voll geworden: ohne bin_dabei waere das "belegt"
        b("10:00", "11:00", { partner_wanted: true, frei: 0, bin_dabei: true }),
        // Es sucht weiter, man ist aber schon dabei
        b("11:00", "12:00", { partner_wanted: true, frei: 1, bin_dabei: true }),
      ],
      AUF,
      ZU,
    ).map((s) => s.art);
    expect(arten).toEqual(["eigen", "eigen"]);
  });

  it("eine Serie bleibt Serie, auch wenn sie dem Mitglied selbst gehoert", () => {
    const [s] = timelineSegments([b("16:00", "19:00", { series_id: "s1", is_own: true })], AUF, ZU);
    expect(s!.art).toBe("serie");
  });
});

describe("timelinePosition", () => {
  it("begrenzt auf 0 bis 100", () => {
    expect(timelinePosition(timeToMinutes("06:00"), 480, 1260)).toBe(0);
    expect(timelinePosition(timeToMinutes("14:30"), 480, 1260)).toBe(50);
    expect(timelinePosition(timeToMinutes("22:00"), 480, 1260)).toBe(100);
  });
});

describe("notificationSymbol", () => {
  it("ordnet die Arten einem Symbol zu", () => {
    expect(notificationSymbol("booking_added")).toBe("platz");
    expect(notificationSymbol("player_left")).toBe("platz");
    expect(notificationSymbol("booking_displaced")).toBe("storno");
    expect(notificationSymbol("booking_cancelled")).toBe("storno");
    expect(notificationSymbol("charge_announced")).toBe("geld");
    expect(notificationSymbol("application_new")).toBe("person");
    expect(notificationSymbol("etwas_neues")).toBe("glocke");
    expect(notificationSymbol("event_cancelled")).toBe("storno");
    expect(notificationSymbol("event_promoted")).toBe("glocke");
  });
});

describe("notificationZiel", () => {
  it("fuehrt zur Veranstaltung, in Web und App mit eigenem Pfad", () => {
    expect(notificationZiel({ event_id: "e1" })).toEqual({
      web: "/verein/veranstaltungen/e1",
      app: "/verein/veranstaltung/e1",
    });
  });

  it("ohne Veranstaltung nirgends hin", () => {
    expect(notificationZiel({ event_id: null })).toBeNull();
    expect(notificationZiel({})).toBeNull();
  });
});

describe("groupNotifications", () => {
  // Montag, 28.09.2026, 10:00 in Berlin
  const jetzt = new Date("2026-09-28T08:00:00Z");
  const n = (iso: string) => ({ created_at: iso });

  it("gruppiert nach Kalendertagen in Berlin", () => {
    const g = groupNotifications(
      [
        n("2026-09-28T07:00:00Z"),
        // 00:30 Berlin am 28. - in UTC noch der 27.
        n("2026-09-27T22:30:00Z"),
        n("2026-09-27T10:00:00Z"),
        n("2026-09-23T10:00:00Z"),
        n("2026-09-10T10:00:00Z"),
      ],
      jetzt,
    );
    expect(g.map((x) => [x.label, x.items.length])).toEqual([
      ["Heute", 2], ["Gestern", 1], ["Diese Woche", 1], ["Früher", 1],
    ]);
  });

  it("laesst leere Gruppen weg", () => {
    expect(groupNotifications([n("2026-09-01T10:00:00Z")], jetzt).map((x) => x.label)).toEqual(["Früher"]);
    expect(groupNotifications([], jetzt)).toEqual([]);
  });
});

describe("blockingLabel", () => {
  it("Kategorie aus der Buchungsart, Grund freiwillig", () => {
    expect(blockingLabel({ type_name: "Platzpflege", title: " Regen " })).toEqual({ kategorie: "Platzpflege", grund: "Regen" });
    expect(blockingLabel({ type_name: "Verbandsspiel", title: "  " })).toEqual({ kategorie: "Verbandsspiel", grund: null });
    expect(blockingLabel({ type_name: null, title: null })).toEqual({ kategorie: "Gesperrt", grund: null });
  });
});
