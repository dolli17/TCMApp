import { describe, expect, it } from "vitest";
import type { Belegung } from "@/components/Belegungsplan";
import { imPlan, istGebucht, istGesperrt, ort, plaetzeText } from "./plan";

// Kam keine Antwort, sieht der Plan nach. Nur genau das Abgeschickte darf dann als geklappt gelten, sonst hieße es
// „gebucht“ oder „gesperrt“, obwohl jemand anders schneller war.
const zeile = (b: Partial<Belegung>) => ({
  belegung_id: "b1", platz_id: "p7", beginn: "2027-02-03T13:00:00+00:00", ende: "2027-02-03T14:00:00+00:00", sorte: "buchung", art_schluessel: "doppel",
  titel: null, serie_id: null, ist_eigene: true, spieler_ids: ["clara", "bernd"], gaeste: ["Gast"], sucht_mitspieler: true,
  suche_lk_von: 10, suche_lk_bis: 16, suche_fuer: null, ...b,
}) as unknown as Belegung;

describe("Steht die Buchung im Plan?", () => {
  const formular = (weg: string[] = []) => {
    const fd = new FormData();
    for (const [name, wert] of [["courtId", "p7"], ["startsAt", "2027-02-03T13:00:00.000Z"], ["bookingType", "doppel"], ["mitspieler", "bernd"],
      ["mitspieler", "clara"], ["gast", "Gast"], ["partnerWanted", "1"], ["lkVon", "10"], ["lkBis", "16"]] as const) if (!weg.includes(name)) fd.append(name, wert);
    return fd;
  };

  it("genau das Abgeschickte, in beliebiger Reihenfolge", () => {
    expect(istGebucht(formular())(zeile({}))).toBe(true);
    expect(istGebucht(formular(["partnerWanted"]))(zeile({ sucht_mitspieler: false }))).toBe(true);
  });

  it.each<[string, Partial<Belegung>]>([
    ["von jemand anderem", { ist_eigene: false }], ["auf einem anderen Platz", { platz_id: "p8" }], ["zu einer anderen Zeit", { beginn: "2027-02-03T14:00:00+00:00" }],
    ["andere Art", { art_schluessel: "einzel" }], ["andere Mitspieler", { spieler_ids: ["clara"] }], ["ohne den Gast", { gaeste: [] }],
    ["ohne Suche", { sucht_mitspieler: false }],
  ])("nicht: %s", (_, anders) => expect(istGebucht(formular())(zeile(anders))).toBe(false));

  it("nicht: mit anderem Suchfilter", () => expect(istGebucht(formular(["lkVon"]))(zeile({}))).toBe(false));
});

describe("Steht die Sperrung im Plan?", () => {
  const angaben = { platzIds: ["p6", "p8"], von: "2027-02-03T13:00:00.000Z", bis: "2027-02-03T14:00:00.000Z", artSchluessel: "platzpflege", grund: " Regen " };
  const sperre = (b: Partial<Belegung> = {}) => zeile({ platz_id: "p6", sorte: "sperrung", art_schluessel: "platzpflege", titel: "Regen", ist_eigene: false, ...b });
  const auftrag = { steht: istGesperrt(angaben), anzahl: 2 };

  it("erst, wenn jeder Platz gesperrt ist", () => {
    expect(imPlan(auftrag, [sperre()])).toBe(false);
    expect(imPlan(auftrag, [sperre(), sperre({ platz_id: "p8" })])).toBe(true);
    expect(istGesperrt({ ...angaben, grund: "" })(sperre({ titel: null }))).toBe(true);
  });

  it.each<[string, Partial<Belegung>]>([
    ["ein gleichnamiger Serientermin", { serie_id: "s1" }], ["ein anderer Platz", { platz_id: "p1" }], ["ein anderer Grund", { titel: "Turnier" }],
    ["eine andere Kategorie", { art_schluessel: "training" }], ["ein anderes Ende", { ende: "2027-02-03T15:00:00+00:00" }],
  ])("nicht: %s", (_, anders) => expect(istGesperrt(angaben)(sperre(anders))).toBe(false));
});

it("ohne Beweis gilt nichts als geklappt", () => expect(imPlan({}, [zeile({})])).toBe(false));

it("Platz und Zeit in Berlin, wie sie vor jeder Meldung stehen", () => {
  expect(ort(["Platz 5", "Platz 8"], new Date("2027-07-02T10:00:00Z"))).toBe("Plätze 5, 8 am 2.7. um 12:00");
  expect(plaetzeText(["Platz 1", "Platz 2", "Platz 3"])).toBe("Plätze 1–3");
});
