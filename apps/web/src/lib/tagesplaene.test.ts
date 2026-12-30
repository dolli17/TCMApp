import { afterEach, beforeEach, expect, test, vi } from "vitest";
import type { Belegung } from "@/components/Belegungsplan";
import { andereEigene, betrifft, ereignisAus, FRISCH_MS, Tagesplaene } from "./tagesplaene";

const b = (id: string, mehr: Partial<Belegung> = {}) => ({ belegung_id: id, ...mehr }) as Belegung;
const ereignis = (eventType: string, neu: object, alt: object = {}) => ereignisAus({ eventType, new: neu, old: alt });
const zeit = (von: string, bis: string) => `["${von}","${bis}")`;
const HEUTE = "2026-12-30", MORGEN = "2026-12-31";
const ABENDS = zeit("2026-12-30 17:00:00+00", "2026-12-30 18:00:00+00");

test("Ein Ereignis zählt für den Berliner Tag, nicht für den in UTC, auch bei Sommerzeit", () => {
  const nachts = ereignis("INSERT", { id: "x", zeit: zeit("2026-12-30 23:00:00+00", "2026-12-31 00:00:00+00") });
  expect([HEUTE, MORGEN].map((t) => betrifft(nachts, t, []))).toEqual([false, true]);
  const sommer = ereignis("INSERT", { id: "x", zeit: zeit("2026-07-01 21:00:00+00", "2026-07-01 22:00:00+00") });
  expect(["2026-07-01", "2026-07-02"].map((t) => betrifft(sommer, t, []))).toEqual([true, false]);
  const ganzerTag = ereignis("INSERT", { id: "x", zeit: zeit("2026-12-29 23:00:00+00", "2026-12-31 23:00:00+00") });
  expect(["2026-12-29", HEUTE, MORGEN, "2027-01-01"].map((t) => betrifft(ganzerTag, t, []))).toEqual([false, true, true, false]);
});

test("Was der Plan schon zeigt, ist erledigt; eine verlegte Buchung zählt am alten und am neuen Tag", () => {
  const neu = ereignis("INSERT", { id: "a", zeit: ABENDS });
  expect([betrifft(neu, HEUTE, []), betrifft(neu, HEUTE, [b("a")])]).toEqual([true, false]);
  const weg = ereignis("UPDATE", { id: "a", zeit: ABENDS, storniert_am: "2026-12-30T10:00:00Z" });
  expect([betrifft(weg, HEUTE, [b("a")]), betrifft(weg, HEUTE, [])]).toEqual([true, false]);
  expect(betrifft(ereignis("DELETE", {}, { id: "a" }), MORGEN, [b("a")])).toBe(true);
  const verlegt = ereignis("UPDATE", { id: "a", zeit: ABENDS });
  expect([betrifft(verlegt, MORGEN, [b("a")]), betrifft(verlegt, HEUTE, []), betrifft(verlegt, "2027-01-01", [])]).toEqual([true, true, false]);
  // Unlesbares und Unbekanntes laden lieber einmal zu viel nach.
  expect(betrifft(ereignis("UPDATE", { id: "a" }), HEUTE, [])).toBe(true);
  expect(betrifft(ereignis("UPDATE", {}), HEUTE, [])).toBe(true);
  expect(betrifft(weg, HEUTE)).toBe(true);
});

test("Andere eigene Termine als unter „Meine Buchungen“ fallen auf, auch als Mitspieler, andere Tage nicht", () => {
  const meine = [
    { belegung_id: "a", beginn: "2026-12-30T17:00:00+00:00", ende: "2026-12-30T18:00:00+00:00" },
    { belegung_id: "c", beginn: "2026-12-31T17:00:00+00:00", ende: "2026-12-31T18:00:00+00:00" },
  ];
  expect(andereEigene(HEUTE, [b("a", { ist_eigene: true }), b("x")], meine)).toBe(false);
  expect(andereEigene(HEUTE, [b("a", { ist_eigene: true }), b("x", { bin_dabei: true })], meine)).toBe(true);
  expect(andereEigene(HEUTE, [b("x")], meine)).toBe(true);
});

/** Der Server antwortet, wann der Test es sagt. */
function aufbau() {
  const fragen: { tag: string; antworte: (a: Belegung[] | string) => Promise<void> }[] = [];
  const plaene = new Tagesplaene((tag) => new Promise((f) => {
    fragen.push({ tag, antworte: async (a) => { f(a); await vi.advanceTimersByTimeAsync(0); } });
  }), () => {}, HEUTE);
  plaene.vomServer(HEUTE, [b("alt")], "2026-12-30T10:00:00.000Z");
  const ids = (tag: string) => plaene.tag(tag).belegungen?.map((x) => x.belegung_id);
  return { plaene, fragen, ids };
}
beforeEach(() => { vi.useFakeTimers({ now: Date.parse("2026-12-30T10:00:00Z") }); });
afterEach(() => { vi.useRealTimers(); });

test("Gefragt wird nur, was fehlt, zu alt ist oder nicht mehr gilt, und nie doppelt", async () => {
  const { plaene, fragen, ids } = aufbau();
  void plaene.hole(HEUTE);
  void plaene.hole(MORGEN);
  void plaene.hole(MORGEN);
  expect(fragen.map((f) => f.tag)).toEqual([MORGEN]);
  await fragen[0]!.antworte([b("m")]);
  expect(ids(MORGEN)).toEqual(["m"]);

  vi.advanceTimersByTime(FRISCH_MS);
  void plaene.hole(MORGEN, Infinity);
  expect(fragen).toHaveLength(1);
  void plaene.hole(MORGEN);
  expect(fragen).toHaveLength(2);
  expect(ids(MORGEN)).toEqual(["m"]); // steht so lange da

  expect(plaene.melde([ereignis("INSERT", { id: "neu", zeit: ABENDS })])).toBe(true);
  void plaene.hole(HEUTE);
  expect(fragen.map((f) => f.tag)).toEqual([MORGEN, MORGEN, HEUTE]);
});

test("Eine ältere Antwort überschreibt keine neuere, auch nicht die der Seite", async () => {
  const { plaene, fragen, ids } = aufbau();
  plaene.veraltet();
  void plaene.hole(HEUTE);
  plaene.veraltet();
  void plaene.hole(HEUTE);
  await fragen[1]!.antworte([b("neu")]);
  await fragen[0]!.antworte([b("alt")]);
  expect(ids(HEUTE)).toEqual(["neu"]);

  plaene.veraltet();
  void plaene.hole(HEUTE);
  plaene.vomServer(HEUTE, [b("eigene")], "2026-12-30T10:00:01.000Z");
  await fragen[2]!.antworte([b("neu")]);
  expect(ids(HEUTE)).toEqual(["eigene"]);
  // Beide liefen gleichzeitig: Welche neuer ist, klärt eine weitere Frage.
  void plaene.hole(HEUTE);
  expect(fragen).toHaveLength(4);
});

test("Eine Seite, die liegen blieb, gilt nicht als frisch; eine, die erst nach der Antwort losging, schon", async () => {
  const { plaene, fragen } = aufbau();
  void plaene.hole(MORGEN);
  await fragen[0]!.antworte([b("m")]);
  const los = Date.now() + 1;
  vi.advanceTimersByTime(1000);
  plaene.vomServer(MORGEN, [b("m"), b("eigene")], "2026-12-30T10:00:01.000Z", los);
  void plaene.hole(MORGEN);
  expect(fragen).toHaveLength(1);

  void plaene.hole(MORGEN, 0);
  await fragen[1]!.antworte([b("m"), b("eigene"), b("fremde")]);
  vi.advanceTimersByTime(5 * 60_000);
  plaene.vomServer(MORGEN, [b("m"), b("eigene")], "2026-12-30T10:00:01.500Z", los);
  void plaene.hole(MORGEN);
  expect(fragen).toHaveLength(3);
});

test("Nach einer neuen Seite gilt kein anderer Tag mehr, und eine alte zählt nicht noch einmal", async () => {
  const { plaene, fragen, ids } = aufbau();
  void plaene.hole(MORGEN);
  await fragen[0]!.antworte([b("m")]);
  plaene.vomServer(HEUTE, [b("neu")], "2026-12-30T10:00:01.000Z");
  plaene.vomServer(HEUTE, [b("alt")], "2026-12-30T10:00:00.000Z");
  expect(ids(HEUTE)).toEqual(["neu"]);
  void plaene.hole(HEUTE);
  expect(fragen).toHaveLength(1);
  void plaene.hole(MORGEN);
  expect(fragen).toHaveLength(2);
});

test("Ein Fehler steht nur am gewählten Tag, lässt den Plan stehen, und der nächste Anlass fragt neu", async () => {
  const { plaene, fragen, ids } = aufbau();
  void plaene.hole(MORGEN);
  await fragen[0]!.antworte("Keine Verbindung");
  expect(plaene.tag(MORGEN).fehler).toBeUndefined();
  void plaene.hole(HEUTE, 0);
  await fragen[1]!.antworte("Keine Verbindung");
  expect([plaene.tag(HEUTE).fehler, ids(HEUTE)]).toEqual(["Keine Verbindung", ["alt"]]);
  void plaene.hole(HEUTE);
  await fragen[2]!.antworte([b("neu")]);
  expect([plaene.tag(HEUTE).fehler, ids(HEUTE)]).toEqual([undefined, ["neu"]]);
});
