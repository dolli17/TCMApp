import { describe, expect, it } from "vitest";
import { berlinTime, timeToMinutes } from "./booking";
import {
  namenVerborgen,
  NAMEN_VERBORGEN_TEXT,
  eventFuerText,
  termineImKreis,
  terminNamen,
  blockingLabel,
  berlinDay,
  bookingKicker,
  dayLabel,
  dayTag,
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
    beginn: um(tag, von).toISOString(),
    ende: um(tag, bis).toISOString(),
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
    id, angelegt_am: vorTagen(alterTage), gelesen_am: gelesen ? JETZT.toISOString() : null,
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
        { summe_cent: 250, storniert_am: null },
        { summe_cent: 180, storniert_am: "2026-09-01T10:00:00Z" },
        { summe_cent: 120, storniert_am: null },
      ]),
    ).toBe(370);
  });
});

describe("timelineSegments", () => {
  const AUF = timeToMinutes("08:00");
  const ZU = timeToMinutes("21:00");
  const b = (von: string, bis: string, mehr: object = {}) => ({
    beginn: um(TAG, von).toISOString(),
    ende: um(TAG, bis).toISOString(),
    sorte: "buchung",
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
        b("10:00", "11:00", { ist_eigene: true }),
        b("11:00", "12:00", { sucht_mitspieler: true, frei: 1 }),
        b("12:00", "13:00", { sucht_mitspieler: true, frei: 0 }),
        b("13:00", "14:00", { sorte: "sperrung" }),
        // So legt die Datenbank Serientermine an: sorte sperrung plus serie_id
        b("14:00", "15:00", { sorte: "sperrung", serie_id: "s1" }),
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
        b("10:00", "11:00", { sucht_mitspieler: true, frei: 0, bin_dabei: true }),
        // Es sucht weiter, man ist aber schon dabei
        b("11:00", "12:00", { sucht_mitspieler: true, frei: 1, bin_dabei: true }),
      ],
      AUF,
      ZU,
    ).map((s) => s.art);
    expect(arten).toEqual(["eigen", "eigen"]);
  });

  it("eine Serie bleibt Serie, auch wenn sie dem Mitglied selbst gehoert", () => {
    const [s] = timelineSegments([b("16:00", "19:00", { serie_id: "s1", ist_eigene: true })], AUF, ZU);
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

describe("blockingLabel", () => {
  it("Kategorie aus der Buchungsart, Grund freiwillig", () => {
    expect(blockingLabel({ art_name: "Platzpflege", titel: " Regen " })).toEqual({ kategorie: "Platzpflege", grund: "Regen" });
    expect(blockingLabel({ art_name: "Verbandsspiel", titel: "  " })).toEqual({ kategorie: "Verbandsspiel", grund: null });
    expect(blockingLabel({ art_name: null, titel: null })).toEqual({ kategorie: "Gesperrt", grund: null });
  });
});

describe("termineImKreis", () => {
  const jetzt = new Date("2026-10-01T10:00:00Z");
  const ich = { id: "e", vorname: "Eva", selbst: true };
  const kai = { id: "k", vorname: "Kai", selbst: false };
  const lina = { id: "l", vorname: "Lina", selbst: false };
  const t = (id: string, beginn: string, ende: string) => ({ id, beginn, ende });

  it("führt die Listen zusammen, nach Beginn, ohne Vergangenes", () => {
    const r = termineImKreis([
      { person: ich, termine: [t("a", "2026-10-02T10:00:00Z", "2026-10-02T11:00:00Z")] },
      { person: kai, termine: [t("b", "2026-10-01T15:00:00Z", "2026-10-01T16:00:00Z"), t("alt", "2026-09-30T10:00:00Z", "2026-09-30T11:00:00Z")] },
    ], (x) => x.id, jetzt);
    expect(r.map((x) => [x.id, x.person.vorname])).toEqual([["b", "Kai"], ["a", "Eva"]]);
  });

  it("ein geteilter Termin steht einmal da, bei der ersten Person, die anderen in auch", () => {
    const gemeinsam = t("g", "2026-10-03T10:00:00Z", "2026-10-03T11:00:00Z");
    const r = termineImKreis([
      { person: ich, termine: [gemeinsam] },
      { person: kai, termine: [gemeinsam] },
      { person: lina, termine: [gemeinsam] },
    ], (x) => x.id, jetzt);
    expect(r).toHaveLength(1);
    expect(r[0]!.person).toBe(ich);
    expect(r[0]!.auch.map((p) => p.vorname)).toEqual(["Kai", "Lina"]);
    expect(terminNamen(r[0]!)).toBe("Kai, Lina");
  });

  it("ohne andere Personen steht kein Name am Termin", () => {
    expect(terminNamen({ person: ich, auch: [] })).toBeNull();
    expect(terminNamen({ person: kai, auch: [] })).toBe("Kai");
  });
});

describe("eventFuerText (Teil 23, Z-d)", () => {
  const kai = (stand: string | null) => ({ vorname: "Kai", stand });
  const lina = (stand: string | null) => ({ vorname: "Lina", stand });

  it("je Person der Name, ohne „Angemeldet“", () => {
    expect(eventFuerText([kai("angemeldet")])).toBe("Kai");
    expect(eventFuerText([kai("angemeldet"), lina("angemeldet")])).toBe("Kai, Lina");
  });

  it("Warteliste als Zusatz an der Person, Reihenfolge wie die Liste", () => {
    expect(eventFuerText([kai("wartend"), lina("angemeldet")])).toBe("Kai (Warteliste), Lina");
    expect(eventFuerText([lina("angemeldet"), kai("wartend")])).toBe("Lina, Kai (Warteliste)");
    expect(eventFuerText([kai("wartend"), lina("wartend")])).toBe("Kai (Warteliste), Lina (Warteliste)");
  });

  it("ohne Personen leer, ein fehlender Stand zählt als angemeldet", () => {
    expect(eventFuerText([])).toBe("");
    expect(eventFuerText([kai(null)])).toBe("Kai");
  });
});

describe("namenVerborgen", () => {
  it("erkennt eine Buchung ohne Bucher (TCM-120)", () => {
    expect(namenVerborgen({ sorte: "buchung", bucher_id: null })).toBe(true);
    expect(namenVerborgen({ sorte: "buchung" })).toBe(true);
    expect(namenVerborgen({ sorte: "buchung", bucher_id: "p1" })).toBe(false);
    expect(namenVerborgen({ sorte: "buchung", bucher_name: "Eva Muster" })).toBe(false);
    expect(namenVerborgen({ sorte: "buchung", bucher_id: null, bucher_name: "  " })).toBe(true);
  });

  it("gilt nie fuer Sperrungen und Serientermine", () => {
    expect(namenVerborgen({ sorte: "sperrung", bucher_id: null })).toBe(false);
    expect(namenVerborgen({ sorte: null, bucher_id: null })).toBe(false);
    expect(namenVerborgen({})).toBe(false);
  });

  it("zeigt dann Gebucht", () => {
    expect(NAMEN_VERBORGEN_TEXT).toBe("Gebucht");
  });
});
