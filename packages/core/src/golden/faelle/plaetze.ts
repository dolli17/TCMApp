/**
 * Golden Files, Bereich plaetze: Plaetze, Belegungsplan, Buchungsblatt und Startseite (booking.test.ts, freeSlots.test.ts,
 * courtStatus.test.ts, home.test.ts, offeneSpiele.test.ts). Paket 1.
 *
 * sumOpenDrinks steht hier, weil die Funktion in home.ts liegt (Modul vor Thema).
 */

import { timeToMinutes } from "../../booking";
import { type GoldenEingabe, um } from "../hilfen";
import { HOME_JETZT } from "./zeit";

const termin = (tag: string, von: string, bis: string) => ({ beginn: um(tag, von), ende: um(tag, bis) });

const upcomingBookingsFaelle: GoldenEingabe[] = [
  {
    name: "laesst Vergangenes weg und behaelt, was gerade laeuft",
    input: {
      termine: [
        termin("2026-09-28", "09:00", "10:00"),
        termin("2026-09-28", "13:30", "14:30"),
        termin("2026-09-28", "17:00", "18:00"),
      ],
      now: HOME_JETZT,
    },
  },
  {
    name: "sortiert nach Beginn",
    input: {
      termine: [termin("2026-09-30", "10:00", "11:00"), termin("2026-09-28", "17:00", "18:00")],
      now: HOME_JETZT,
    },
  },
];

// termineImKreis und terminNamen (home.test.ts, Teil 21, W13): die Termine der
// angemeldeten Person und der Vertretenen. Der Schluessel ist im Adapter `id`.
const EVA = { id: "e", vorname: "Eva", selbst: true };
const KAI = { id: "k", vorname: "Kai", selbst: false };
const LINA = { id: "l", vorname: "Lina", selbst: false };
const kreisTermin = (id: string, tag: string, von: string, bis: string) => ({ id, ...termin(tag, von, bis) });

const termineImKreisFaelle: GoldenEingabe[] = [
  {
    name: "fuehrt die Listen zusammen, nach Beginn, ohne Vergangenes",
    input: {
      listen: [
        { person: EVA, termine: [kreisTermin("a", "2026-09-30", "10:00", "11:00")] },
        { person: KAI, termine: [kreisTermin("b", "2026-09-28", "17:00", "18:00"), kreisTermin("alt", "2026-09-28", "09:00", "10:00")] },
      ],
      now: HOME_JETZT,
    },
  },
  {
    name: "ein geteilter Termin steht einmal da, bei der ersten Person, die anderen in auch",
    input: {
      listen: [
        { person: EVA, termine: [kreisTermin("g", "2026-09-29", "10:00", "11:00")] },
        { person: KAI, termine: [kreisTermin("g", "2026-09-29", "10:00", "11:00")] },
        { person: LINA, termine: [kreisTermin("g", "2026-09-29", "10:00", "11:00")] },
      ],
      now: HOME_JETZT,
    },
  },
  { name: "ohne Listen", input: { listen: [], now: HOME_JETZT } },
];

const terminNamenFaelle: GoldenEingabe[] = [
  { name: "eigener Termin ohne Namen", input: { t: { person: EVA, auch: [] } } },
  { name: "Termin eines Kindes", input: { t: { person: KAI, auch: [] } } },
  { name: "geteilt mit zwei Kindern", input: { t: { person: EVA, auch: [KAI, LINA] } } },
];

// eventFuerText (Teil 23, Z-d): die Marke einer Veranstaltung der Vertretenen,
// in der Reihenfolge der Liste; Wortlaut wie Android (HomeLogik.eventFuerText).
const eventFuerTextFaelle: GoldenEingabe[] = [
  { name: "ein Name", input: { fuer: [{ vorname: "Kai", stand: "angemeldet" }] } },
  { name: "zwei Namen", input: { fuer: [{ vorname: "Kai", stand: "angemeldet" }, { vorname: "Lina", stand: "angemeldet" }] } },
  { name: "einer wartend", input: { fuer: [{ vorname: "Kai", stand: "wartend" }, { vorname: "Lina", stand: "angemeldet" }] } },
  { name: "beide wartend", input: { fuer: [{ vorname: "Lina", stand: "wartend" }, { vorname: "Kai", stand: "wartend" }] } },
];

// ---------------------------------------------------------------------------
// Plaetze (booking.test.ts, freeSlots.test.ts, courtStatus.test.ts, home.test.ts)
// ---------------------------------------------------------------------------

const PLATZ_TAG = "2026-06-15";
const belegt = (tag: string, court: string, von: string, bis: string) => ({
  platz_id: court,
  beginn: um(tag, von),
  ende: um(tag, bis),
});

const pruefe = (name: string, minute: string, occupied: unknown[], jetztUm = "10:00"): GoldenEingabe => ({
  name,
  input: {
    day: PLATZ_TAG,
    courtId: "p1",
    minute: timeToMinutes(minute),
    durationMinutes: 60,
    closingMinutes: 1260,
    occupied,
    now: um(PLATZ_TAG, jetztUm),
  },
});

const mitVorlauf = (name: string, tag: string, zeit: string, now: string): GoldenEingabe => ({
  name,
  input: {
    day: tag,
    courtId: "p1",
    minute: timeToMinutes(zeit),
    durationMinutes: 60,
    closingMinutes: 1260,
    occupied: [],
    leadDays: 7,
    now,
  },
});

const P1_1830 = belegt(PLATZ_TAG, "p1", "18:30", "19:30");
const VORLAUF_SOMMER = um("2026-06-15", "10:00");
const VORLAUF_UMSTELLUNG = um("2026-10-18", "10:00");
const VORLAUF_WINTER = um("2026-10-25", "10:00");

const canStartAtFaelle: GoldenEingabe[] = [
  pruefe("freier Platz in der Zukunft", "15:00", []),
  pruefe("Vergangenes", "09:30", []),
  pruefe("endet nach Schluss", "20:30", []),
  pruefe("letzte Stunde vor Schluss", "20:00", []),
  pruefe("volle Dauer zaehlt: 18:30 belegt, 18:00 geht nicht", "18:00", [P1_1830]),
  pruefe("direkt davor geht", "17:30", [P1_1830]),
  pruefe("direkt danach geht", "19:30", [P1_1830]),
  pruefe("nur Belegungen desselben Platzes", "18:00", [belegt(PLATZ_TAG, "p2", "18:00", "19:00")]),
  mitVorlauf("letzter Vorlauftag vor der Uhrzeit von jetzt", "2026-06-22", "09:30", VORLAUF_SOMMER),
  mitVorlauf("letzter Vorlauftag genau an der Grenze", "2026-06-22", "10:00", VORLAUF_SOMMER),
  mitVorlauf("letzter Vorlauftag nach der Grenze", "2026-06-22", "10:30", VORLAUF_SOMMER),
  mitVorlauf("letzter Vorlauftag am Nachmittag", "2026-06-22", "15:00", VORLAUF_SOMMER),
  mitVorlauf("Tag davor ganz frei", "2026-06-21", "20:00", VORLAUF_SOMMER),
  mitVorlauf("Zeitumstellung: Grenze rutscht auf 09:00", "2026-10-25", "09:00", VORLAUF_UMSTELLUNG),
  mitVorlauf("Zeitumstellung: 09:30 schon zu weit", "2026-10-25", "09:30", VORLAUF_UMSTELLUNG),
  mitVorlauf("Zeitumstellung: 10:00 schon zu weit", "2026-10-25", "10:00", VORLAUF_UMSTELLUNG),
  mitVorlauf("Winterzeit: Grenze genau 10:00", "2026-11-01", "10:00", VORLAUF_WINTER),
  mitVorlauf("Winterzeit: 10:30 zu weit", "2026-11-01", "10:30", VORLAUF_WINTER),
];

const freiJetzt = (name: string, courtIds: string[], occupied: unknown[], now: string): GoldenEingabe => ({
  name,
  input: {
    day: PLATZ_TAG,
    courtIds,
    openingMinutes: 480,
    closingMinutes: 1260,
    slotMinutes: 30,
    durationMinutes: 60,
    occupied,
    now,
  },
});

const freeCourtsNowFaelle: GoldenEingabe[] = [
  freiJetzt("beginnt bei der naechsten Startzeit im Raster", ["p1"], [], um(PLATZ_TAG, "15:10")),
  freiJetzt(
    "Sekunden nach einer Startzeit: die naechste",
    ["p1"],
    [],
    new Date(Date.parse(um(PLATZ_TAG, "15:30")) + 20_000).toISOString(),
  ),
  freiJetzt("genau zur Startzeit", ["p1"], [], um(PLATZ_TAG, "15:30")),
  freiJetzt("vor der Oeffnung die Oeffnung", ["p1"], [], um(PLATZ_TAG, "06:15")),
  freiJetzt(
    "frei bis zur naechsten Belegung",
    ["p1"],
    [belegt(PLATZ_TAG, "p1", "09:00", "10:00"), belegt(PLATZ_TAG, "p1", "17:00", "18:00")],
    um(PLATZ_TAG, "15:10"),
  ),
  freiJetzt(
    "laesst Plaetze weg, auf denen jetzt nichts beginnen kann",
    ["p1", "p2"],
    [belegt(PLATZ_TAG, "p1", "15:00", "16:00"), belegt(PLATZ_TAG, "p2", "16:00", "17:00")],
    um(PLATZ_TAG, "15:10"),
  ),
  freiJetzt("keine volle Stunde bis Schluss", ["p1"], [], um(PLATZ_TAG, "20:10")),
  freiJetzt(
    "sortiert nach der laengsten freien Zeit, sonst nach Platzreihenfolge",
    ["p1", "p2", "p3", "p4"],
    [belegt(PLATZ_TAG, "p1", "17:00", "18:00"), belegt(PLATZ_TAG, "p3", "19:00", "20:00")],
    um(PLATZ_TAG, "15:10"),
  ),
];

// freeSlots.test.ts und courtStatus.test.ts: Montag, 28.09.2026
const RASTER_TAG = "2026-09-28";
const slot = (court: string, von: string, bis: string, mehr: Record<string, unknown> = {}, typ = "Doppel") => ({
  ...belegt(RASTER_TAG, court, von, bis),
  sorte: "buchung",
  art_name: typ,
  ...mehr,
});

const zeilen = (name: string, occupied: unknown[], now: string, tag = RASTER_TAG, mehr = {}): GoldenEingabe => ({
  name,
  input: {
    day: tag,
    courtIds: ["p1", "p2", "p3"],
    openingMinutes: 480,
    closingMinutes: 1260,
    slotMinutes: 30,
    durationMinutes: 60,
    occupied,
    now,
    ...mehr,
  },
});

const freeSlotsOfDayFaelle: GoldenEingabe[] = [
  zeilen("heute: naechste Halbstunde, danach volle Stunden", [], um(RASTER_TAG, "14:10")),
  zeilen("heute zur vollen Stunde keine Zeit doppelt", [], um(RASTER_TAG, "16:00")),
  {
    name: "am letzten Vorlauftag ist nach der Grenze nichts frei",
    input: {
      day: RASTER_TAG,
      courtIds: ["p1"],
      openingMinutes: 480,
      closingMinutes: 1260,
      slotMinutes: 30,
      durationMinutes: 60,
      occupied: [],
      leadDays: 7,
      now: um("2026-09-21", "14:10"),
    },
  },
  zeilen("vor der Oeffnung ab der Oeffnung", [], um(RASTER_TAG, "06:00")),
  zeilen("kommender Tag ab der Oeffnung", [], um(RASTER_TAG, "14:10"), "2026-09-29"),
  zeilen("vergangener Tag", [], um(RASTER_TAG, "14:10"), "2026-09-27"),
  zeilen("Abend nach der letzten Startzeit", [], um(RASTER_TAG, "20:10")),
  zeilen(
    "Status je Platz: eigen, sucht, frei",
    [
      slot("p1", "17:00", "18:00", { ist_eigene: true }),
      slot("p2", "17:00", "18:00", { sucht_mitspieler: true, frei: 1 }),
    ],
    um(RASTER_TAG, "16:10"),
  ),
  zeilen("knapp: eine volle Stunde passt nicht", [slot("p1", "17:30", "18:30")], um(RASTER_TAG, "16:10")),
];

const status = (name: string, zeit: string, occupied: unknown[], mehr = {}): GoldenEingabe => ({
  name,
  input: {
    day: RASTER_TAG,
    courtId: "p1",
    minute: timeToMinutes(zeit),
    durationMinutes: 60,
    closingMinutes: 1260,
    occupied,
    now: um(RASTER_TAG, "14:10"),
    ...mehr,
  },
});

const courtStatusAtFaelle: GoldenEingabe[] = [
  status("frei bis zur naechsten Belegung", "17:00", [slot("p1", "18:00", "19:00", {}, "Einzel")]),
  status("frei bis zum Schluss", "17:00", [slot("p1", "09:00", "10:00", {}, "Einzel")]),
  status("belegt bis zum Ende der Buchung", "17:30", [slot("p1", "17:00", "19:00", {}, "Einzel")]),
  status("die eigene Buchung", "17:00", [slot("p1", "17:00", "18:00", { ist_eigene: true }, "Einzel")]),
  status("ein Spiel, das Mitspieler sucht", "17:30", [
    slot("p1", "17:00", "18:00", { sucht_mitspieler: true, frei: 1 }, "Doppel"),
  ]),
  status("gesperrt mit Kategorie und Grund", "17:00", [
    slot("p1", "08:00", "21:00", { sorte: "sperrung", titel: "Regen" }, "Platzpflege"),
  ]),
  status("gesperrt ohne Grund", "17:00", [
    slot("p1", "08:00", "21:00", { sorte: "sperrung", titel: " " }, "Verbandsspiel"),
  ]),
  status("Training einer Serie", "17:00", [
    slot("p1", "16:00", "19:00", { sorte: "sperrung", serie_id: "s1", titel: "Training" }, "Einzel"),
  ]),
  status("knapp: frei zur Minute, aber die Stunde passt nicht", "17:00", [
    slot("p1", "17:30", "18:30", {}, "Einzel"),
  ]),
  status("vorbei", "13:00", []),
  status("Schluss", "20:30", []),
  status("sieht nur den eigenen Platz", "17:00", [slot("p2", "17:00", "18:00", {}, "Einzel")]),
  status("Vorlauf: noch frei", "14:00", [], { leadDays: 7, now: um("2026-09-21", "14:10") }),
  status("Vorlauf: buchbar ab 14:30", "14:30", [], { leadDays: 7, now: um("2026-09-21", "14:10") }),
  status("Vorlauf: buchbar ab 17:00", "17:00", [], { leadDays: 7, now: um("2026-09-21", "14:10") }),
];

// home.test.ts, timelineSegments: "unterscheidet die Arten nach der Statustabelle"
const occupancyKindFaelle: GoldenEingabe[] = [
  { name: "Buchung", input: { b: { sorte: "buchung" } } },
  { name: "eigene Buchung", input: { b: { sorte: "buchung", ist_eigene: true } } },
  { name: "sucht Mitspieler mit freiem Platz", input: { b: { sorte: "buchung", sucht_mitspieler: true, frei: 1 } } },
  { name: "sucht, aber kein Platz frei", input: { b: { sorte: "buchung", sucht_mitspieler: true, frei: 0 } } },
  { name: "eingetragen, Suche voll", input: { b: { sorte: "buchung", sucht_mitspieler: true, frei: 0, bin_dabei: true } } },
  { name: "eingetragen, Suche noch offen", input: { b: { sorte: "buchung", sucht_mitspieler: true, frei: 1, bin_dabei: true } } },
  { name: "Sperrung", input: { b: { sorte: "sperrung" } } },
  { name: "Serie: Sperrung mit serie_id", input: { b: { sorte: "sperrung", serie_id: "s1" } } },
  { name: "Serie bleibt Serie, auch wenn sie dem Mitglied gehoert", input: { b: { sorte: "buchung", serie_id: "s1", ist_eigene: true } } },
];

// booking.test.ts, B13. 10:00 Berlin am 25.10.2026 (Winterzeit)
const AKTION_JETZT = "2026-10-25T09:00:00.000Z";
const SPAETER = "2026-10-25T10:00:00Z";
const BEGONNEN = "2026-10-25T08:30:00Z";
const aktion = (name: string, b: Record<string, unknown>): GoldenEingabe => ({
  name,
  input: { own: false, now: AKTION_JETZT, ...b },
});

const bookingActionsFaelle: GoldenEingabe[] = [
  aktion("Bucher vor Spielbeginn", { startsAt: SPAETER, own: true }),
  aktion("Bucher nach Spielbeginn", { startsAt: BEGONNEN, own: true }),
  aktion("Bucher genau zu Spielbeginn", { startsAt: AKTION_JETZT, own: true }),
  aktion("Mitspieler genau zu Spielbeginn", { startsAt: AKTION_JETZT, joined: true }),
  aktion("mitspielen genau zu Spielbeginn", { startsAt: AKTION_JETZT, partnerWanted: true, free: 1 }),
  aktion("Platzrechte waehrend der Spielzeit", { startsAt: BEGONNEN, managesCourts: true }),
  aktion("Bucher mit Platzrechten waehrend der Spielzeit", { startsAt: BEGONNEN, own: true, managesCourts: true }),
  aktion("fremde Buchung ohne Platzrechte", { startsAt: SPAETER }),
  aktion("Mitspieler vor Spielbeginn", { startsAt: SPAETER, joined: true }),
  aktion("Mitspieler nach Spielbeginn", { startsAt: BEGONNEN, joined: true }),
  aktion("Mitspieler mit Platzrechten nach Spielbeginn", { startsAt: BEGONNEN, joined: true, managesCourts: true }),
  aktion("Bucher, der auch eingetragen ist", { startsAt: SPAETER, own: true, joined: true }),
  aktion("mitspielen: gesucht, frei, nicht begonnen", { startsAt: SPAETER, partnerWanted: true, free: 1 }),
  aktion("mitspielen: schon begonnen", { startsAt: BEGONNEN, partnerWanted: true, free: 1 }),
  aktion("mitspielen: nicht gesucht", { startsAt: SPAETER, partnerWanted: false, free: 1 }),
  aktion("mitspielen: kein Platz frei", { startsAt: SPAETER, partnerWanted: true, free: 0 }),
  aktion("mitspielen: eigene Buchung", { startsAt: SPAETER, partnerWanted: true, free: 1, own: true }),
  aktion("mitspielen: schon eingetragen", { startsAt: SPAETER, partnerWanted: true, free: 1, joined: true }),
];

// ---------------------------------------------------------------------------
// Belegungsplan und Buchungsblatt (freeSlots.test.ts, booking.test.ts, home.test.ts)
// ---------------------------------------------------------------------------

const luecken = (name: string, occupied: unknown[], now: string, mehr = {}): GoldenEingabe => ({
  name,
  input: {
    day: RASTER_TAG,
    courtId: "p1",
    openingMinutes: 480,
    closingMinutes: 1260,
    slotMinutes: 30,
    durationMinutes: 60,
    occupied,
    now,
    ...mehr,
  },
});

const freeGapsFaelle: GoldenEingabe[] = [
  luecken(
    "zwischen den Belegungen, heute ab der naechsten Startzeit",
    [slot("p1", "16:00", "17:00"), slot("p1", "19:00", "20:00")],
    um(RASTER_TAG, "14:10"),
  ),
  luecken(
    "eine Luecke kuerzer als die Dauer faellt weg, andere Plaetze zaehlen nicht",
    [slot("p1", "08:00", "16:00"), slot("p1", "16:30", "21:00"), slot("p2", "18:00", "19:00")],
    um(RASTER_TAG, "06:00"),
  ),
  luecken("am letzten Vorlauftag endet die Luecke an der Grenze", [], um("2026-09-21", "14:10"), { leadDays: 7 }),
  luecken("ein vergangener Tag hat keine Luecken", [], um("2026-09-29", "08:00")),
];

const LUECKE = { courtId: "p1", from: 900, until: 1050 };
const startInGapFaelle: GoldenEingabe[] = [
  { name: "rundet aufs Raster ab", input: { gap: LUECKE, minute: 950, slotMinutes: 30, durationMinutes: 60 } },
  { name: "laesst die volle Stunde Platz", input: { gap: LUECKE, minute: 1040, slotMinutes: 30, durationMinutes: 60 } },
  { name: "vor der Luecke ihr Beginn", input: { gap: LUECKE, minute: 840, slotMinutes: 30, durationMinutes: 60 } },
];

const beschriftung = (name: string, mehr: Record<string, unknown>): GoldenEingabe => ({
  name,
  input: { b: slot("p1", "17:00", "19:00", mehr) },
});

const occupancyLabelFaelle: GoldenEingabe[] = [
  beschriftung("eigene Buchung", { ist_eigene: true, art_name: "Einzel" }),
  beschriftung("fremde Buchung mit Namen", { bucher_name: "Eva Muster" }),
  // TCM-120: buchung.namen_sichtbar ist aus, tagesplan liefert keinen Bucher.
  beschriftung("Buchung ohne Namen", { bucher_id: null, bucher_name: null, art_name: "Einzel" }),
  beschriftung("sucht Mitspieler", { sucht_mitspieler: true, frei: 2 }),
  beschriftung("Training einer Serie", { sorte: "sperrung", serie_id: "s", titel: "Training" }),
  beschriftung("Sperrung mit Grund", { sorte: "sperrung", art_name: "Platzpflege", titel: "Regen" }),
  beschriftung("Sperrung ohne Grund", { sorte: "sperrung", art_name: "Verbandsspiel", titel: null }),
];

// home.test.ts: namenVerborgen (TCM-120)
const namenVerborgenFaelle: GoldenEingabe[] = [
  { name: "Buchung ohne Namen", input: { b: { sorte: "buchung", bucher_id: null, bucher_name: null } } },
  { name: "Buchung ohne Felder fuer den Bucher", input: { b: { sorte: "buchung" } } },
  { name: "Buchung mit Bucher", input: { b: { sorte: "buchung", bucher_id: "p1", bucher_name: "Eva Muster" } } },
  { name: "Buchung mit Namen, ohne Id", input: { b: { sorte: "buchung", bucher_name: "Eva Muster" } } },
  { name: "Name nur Leerzeichen", input: { b: { sorte: "buchung", bucher_id: null, bucher_name: "  " } } },
  { name: "Sperrung", input: { b: { sorte: "sperrung", bucher_id: null, bucher_name: null } } },
  { name: "ohne Sorte", input: { b: {} } },
];

const blockingLabelFaelle: GoldenEingabe[] = [
  { name: "Kategorie und Grund, getrimmt", input: { b: { art_name: "Platzpflege", titel: " Regen " } } },
  { name: "leerer Grund faellt weg", input: { b: { art_name: "Verbandsspiel", titel: "  " } } },
  { name: "ohne Kategorie", input: { b: { art_name: null, titel: null } } },
];

// booking.test.ts: EINZEL und DOPPEL
const EINZEL = { code: "einzel", name: "Einzel", durationMinutes: 60, minPlayers: 2, maxPlayers: 2, requiresPartner: true };
const DOPPEL = { code: "doppel", name: "Doppel", durationMinutes: 90, minPlayers: 3, maxPlayers: 4, requiresPartner: true };

const besetzung = (
  name: string, type: Record<string, unknown>, memberCount: number, guestCount: number, partnerWanted?: boolean,
): GoldenEingabe => ({
  name,
  input: partnerWanted === undefined
    ? { type, memberCount, guestCount }
    : { type, memberCount, guestCount, partnerWanted },
});

const checkPlayersFaelle: GoldenEingabe[] = [
  besetzung("Einzel ohne Mitspieler", EINZEL, 0, 0),
  besetzung("Einzel mit einem Mitglied", EINZEL, 1, 0),
  besetzung("Einzel mit einem Gast", EINZEL, 0, 1),
  besetzung("Einzel mit zu vielen", EINZEL, 2, 0),
  besetzung("Doppel mit vier", DOPPEL, 3, 0),
  besetzung("Doppel mit fuenf", DOPPEL, 4, 0),
  besetzung("Doppel mit einem Mitspieler: es fehlt noch einer", DOPPEL, 1, 0),
  besetzung("Doppel mit Mitglied und Gast", DOPPEL, 1, 1),
  besetzung("leeres Doppel: es fehlen zwei", DOPPEL, 0, 0),
  besetzung("Mitspieler gesucht: Doppel unterbesetzt", DOPPEL, 1, 0, true),
  besetzung("Mitspieler gesucht: Einzel allein", EINZEL, 0, 0, true),
  besetzung("Mitspieler gesucht: Obergrenze gilt", EINZEL, 2, 0, true),
];

const missingPlayersFaelle: GoldenEingabe[] = [
  besetzung("leeres Doppel", DOPPEL, 0, 0),
  besetzung("Doppel mit einem", DOPPEL, 1, 0),
  besetzung("Doppel mit Mitglied und Gast", DOPPEL, 1, 1),
  besetzung("leeres Einzel", EINZEL, 0, 0),
  besetzung("Einzel mit Gast", EINZEL, 0, 1),
  besetzung("Partner noetig, auch wenn min_players 1 waere", { ...EINZEL, minPlayers: 1 }, 0, 0),
  besetzung("ohne Partnerpflicht", { ...EINZEL, minPlayers: 1, requiresPartner: false }, 0, 0),
];

const otherPlayersLabelFaelle: GoldenEingabe[] = [
  { name: "Einzel", input: { type: EINZEL } },
  { name: "Doppel", input: { type: DOPPEL } },
  { name: "Doppel mit vier Pflicht", input: { type: { ...DOPPEL, minPlayers: 4 } } },
  { name: "ohne Untergrenze", input: { type: { ...DOPPEL, minPlayers: 1, requiresPartner: false } } },
  { name: "niemand kann mitspielen", input: { type: { ...EINZEL, minPlayers: 1, maxPlayers: 1, requiresPartner: false } } },
];

// booking.test.ts, umsetzZiele: Platz 1, 14 bis 15 Uhr am 15.06.2026
const umsetzSlot = (court: string, von: string, bis: string, id = "fremd") => ({
  belegung_id: id,
  ...belegt(PLATZ_TAG, court, von, bis),
});
const UMSETZ_BUCHUNG = umsetzSlot("p1", "14:00", "15:00", "meine");
const umsetzen = (
  name: string, opts: { occupied?: unknown[]; jetzt?: string; day?: string } = {},
): GoldenEingabe => ({
  name,
  input: {
    booking: UMSETZ_BUCHUNG,
    day: opts.day ?? PLATZ_TAG,
    courtIds: ["p1", "p2"],
    openingMinutes: 480,
    closingMinutes: 1260,
    slotMinutes: 30,
    occupied: opts.occupied ?? [UMSETZ_BUCHUNG],
    now: um(PLATZ_TAG, opts.jetzt ?? "10:00"),
  },
});

const umsetzZieleFaelle: GoldenEingabe[] = [
  umsetzen("freie Plaetze und Zeiten, ohne die eigene Lage"),
  umsetzen("belegte Zeiten ueber die volle Dauer ausgelassen", {
    occupied: [UMSETZ_BUCHUNG, umsetzSlot("p2", "16:30", "17:30")],
  }),
  umsetzen("anderer Tag ohne Buchungsvorlauf", { day: "2026-07-20", occupied: [] }),
  umsetzen("laufende Buchung nur auf andere Plaetze zur selben Zeit", { jetzt: "14:20" }),
  umsetzen("laufende Buchung, anderer Platz belegt", {
    jetzt: "14:20", occupied: [UMSETZ_BUCHUNG, umsetzSlot("p2", "14:30", "15:30")],
  }),
  umsetzen("laufende Buchung nicht an einem anderen Tag", { jetzt: "14:20", day: "2026-06-16", occupied: [] }),
  umsetzen("vergangene Buchung hat keine Ziele", { jetzt: "15:00" }),
];


const sumOpenDrinksFaelle: GoldenEingabe[] = [
  {
    name: "zaehlt Zurueckgenommenes nicht mit",
    input: {
      kaeufe: [
        { summe_cent: 250, storniert_am: null },
        { summe_cent: 180, storniert_am: "2026-09-01T10:00:00Z" },
        { summe_cent: 120, storniert_am: null },
      ],
    },
  },
];

const spiel = (frei: number, spieler: string[] = [], bucher_name: string | null = "Robin Heinzler") => ({
  bucher_name,
  spieler,
  frei,
});

const offenesSpielTextFaelle: GoldenEingabe[] = [
  { name: "sucht einen", input: { spiel: spiel(1) } },
  { name: "sucht drei", input: { spiel: spiel(3) } },
  { name: "eigene Buchung, einer", input: { spiel: spiel(1), eigenes: true } },
  { name: "eigene Buchung, zwei", input: { spiel: spiel(2), eigenes: true } },
  { name: "noch niemand dabei", input: { spiel: spiel(2) } },
  { name: "eine Person dabei", input: { spiel: spiel(1, ["Anna Schmidt"]) } },
  { name: "leere Namen fallen weg", input: { spiel: spiel(1, ["Anna Schmidt", "", "Max Gast"]) } },
  { name: "ohne Namen des Buchers", input: { spiel: spiel(1, [], null) } },
  { name: "Name des Buchers nur Leerzeichen", input: { spiel: spiel(1, [], "  ") } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  upcomingBookings: upcomingBookingsFaelle,
  termineImKreis: termineImKreisFaelle,
  terminNamen: terminNamenFaelle,
  eventFuerText: eventFuerTextFaelle,
  canStartAt: canStartAtFaelle,
  freeCourtsNow: freeCourtsNowFaelle,
  freeSlotsOfDay: freeSlotsOfDayFaelle,
  courtStatusAt: courtStatusAtFaelle,
  occupancyKind: occupancyKindFaelle,
  bookingActions: bookingActionsFaelle,
  freeGaps: freeGapsFaelle,
  startInGap: startInGapFaelle,
  occupancyLabel: occupancyLabelFaelle,
  namenVerborgen: namenVerborgenFaelle,
  blockingLabel: blockingLabelFaelle,
  checkPlayers: checkPlayersFaelle,
  missingPlayers: missingPlayersFaelle,
  otherPlayersLabel: otherPlayersLabelFaelle,
  umsetzZiele: umsetzZieleFaelle,
  sumOpenDrinks: sumOpenDrinksFaelle,
  offenesSpielText: offenesSpielTextFaelle,
};
