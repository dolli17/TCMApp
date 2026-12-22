import { describe, expect, it } from "vitest";
import {
  pfandHinweisText, rechtstextGruppen, schluesselStand, staffelFehler, staffelLesen, staffelText, zustimmungenText, type RechtstextFassung,
} from "./verwaltung";

const HEUTE = "2026-12-22";
const m = (x: Partial<Parameters<typeof schluesselStand>[0]> = {}) => ({
  schluessel: false, pfand_vor_app: false, pfand_rueckgabe_am: null, pfand_erledigt_am: null, pfand_stand: null, ende: null, ...x,
});

describe("schluesselStand", () => {
  it.each([
    [m(), "Kein Schlüssel ausgegeben"],
    [m({ schluessel: true, pfand_stand: "offen" }), "Schlüssel ausgegeben, Pfand noch offen"],
    [m({ schluessel: true, pfand_stand: "bezahlt" }), "Schlüssel ausgegeben, Pfand bezahlt"],
    [m({ schluessel: true, pfand_stand: "erlassen" }), "Schlüssel ausgegeben, Pfand erlassen"],
    [m({ schluessel: true, pfand_vor_app: true }), "Schlüssel ausgegeben, Pfand schon vor der App bezahlt"],
    [m({ schluessel: true }), "Schlüssel ausgegeben, ohne Pfand"],
  ])("Text %#", (eingabe, text) => {
    expect(schluesselStand(eingabe, HEUTE)).toMatchObject({ text, hinweis: null, kein_neues_pfand: null });
  });

  it("Aktionen: ausgeben oder zurücknehmen, bei beendeter Mitgliedschaft nichts davon", () => {
    expect(schluesselStand(m(), HEUTE).aktionen).toEqual(["ausgeben"]);
    expect(schluesselStand(m({ schluessel: true }), HEUTE).aktionen).toEqual(["zuruecknehmen"]);
    expect(schluesselStand(m({ schluessel: true, ende: HEUTE }), HEUTE).aktionen).toEqual(["zuruecknehmen"]);
    expect(schluesselStand(m({ ende: "2026-12-21" }), HEUTE).aktionen).toEqual([]);
  });

  it("offener Hinweis nach der Rückgabe: abhaken oder erneut ausgeben, das Pfand gilt weiter", () => {
    expect(schluesselStand(m({ pfand_stand: "bezahlt", pfand_rueckgabe_am: HEUTE }), HEUTE)).toEqual({
      text: "Kein Schlüssel ausgegeben", hinweis: "Pfand zurückzahlen", hinweis_art: "zurueckzahlen",
      kein_neues_pfand: "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung.",
      folge: null, aktionen: ["abhaken", "ausgeben"],
    });
  });

  it("Rückgabe, während das Pfand noch nicht bezahlt ist: nichts auszuzahlen, die Forderung gilt weiter", () => {
    expect(schluesselStand(m({ pfand_stand: "offen", pfand_rueckgabe_am: HEUTE }), HEUTE)).toMatchObject({
      text: "Kein Schlüssel ausgegeben, Pfandforderung noch offen",
      hinweis: null, hinweis_art: null, kein_neues_pfand: "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue.", aktionen: ["ausgeben"],
    });
    // Auch die Forderung ist storniert: Der nächste Schlüssel braucht ein neues Pfand.
    expect(schluesselStand(m({ pfand_rueckgabe_am: HEUTE }), HEUTE)).toMatchObject({ hinweis: null, kein_neues_pfand: null });
  });

  it("Folge des Zurücknehmens fürs Pfand", () => {
    const folge = (x: Parameters<typeof m>[0]) => schluesselStand(m({ schluessel: true, ...x }), HEUTE).folge;
    expect(folge({ pfand_stand: "offen" })).toBe("Das offene Pfand wird storniert.");
    expect(folge({ pfand_stand: "bezahlt" })).toBe("Danach steht hier der Hinweis, das Pfand zurückzuzahlen.");
    expect(folge({ pfand_vor_app: true })).toBe("Danach steht hier der Hinweis, das Pfand zurückzuzahlen.");
    expect(folge({ pfand_stand: "erlassen" })).toBe("Es gibt kein Pfand zurückzuzahlen.");
    expect(folge({})).toBe("Es gibt kein Pfand zurückzuzahlen.");
    // Was bei der Bank liegt, bleibt stehen und ist nach dem Einzug zurückzuzahlen.
    expect(folge({ pfand_stand: "im_einzug" })).toContain("Sobald es bezahlt ist");
    expect(folge({ pfand_stand: "angekuendigt" })).toContain("Steht es schon in einer Bankdatei");
  });

  it("ein Pfand der letzten Ausgabe gilt auch ohne Hinweis weiter, ein erlassenes nicht", () => {
    const neu = (pfand_stand: string) => schluesselStand(m({ pfand_stand }), HEUTE).kein_neues_pfand;
    expect(neu("im_einzug")).toBe("Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue.");
    expect(neu("bezahlt")).toContain("liegt noch beim Verein");
    expect(neu("erlassen")).toBeNull();
  });

  it("nach dem Austritt nur abhaken", () => {
    const aus = { schluessel: true, pfand_rueckgabe_am: "2026-12-21", ende: "2026-12-20" };
    expect(schluesselStand(m({ ...aus, pfand_stand: "bezahlt" }), HEUTE)).toMatchObject({
      hinweis: "Schlüssel zurückfordern und Pfand zurückzahlen", kein_neues_pfand: null, aktionen: ["abhaken"],
    });
    expect(schluesselStand(m(aus), HEUTE)).toMatchObject({ hinweis: "Schlüssel zurückfordern", hinweis_art: "zurueckfordern" });
  });

  it("abgehakt ist kein Hinweis mehr", () => {
    const s = schluesselStand(m({ pfand_rueckgabe_am: HEUTE, pfand_erledigt_am: HEUTE }), HEUTE);
    expect(s).toMatchObject({ hinweis: null, aktionen: ["ausgeben"] });
  });
});

it("pfandHinweisText: erst der Schlüssel, dann das Geld", () => {
  expect(pfandHinweisText({ art: "zurueckzahlen", schluessel: false })).toBe("Pfand zurückzahlen");
  expect(pfandHinweisText({ art: "zurueckzahlen", schluessel: true })).toBe("Schlüssel zurückfordern und Pfand zurückzahlen");
  expect(pfandHinweisText({ art: "zurueckfordern", schluessel: true })).toBe("Schlüssel zurückfordern");
});

describe("rechtstextGruppen", () => {
  const f = (code: string, fassung: number, aktiv: boolean, gilt_fuer: RechtstextFassung["gilt_fuer"] = "mitglieder") =>
    ({ id: `${code}${fassung}`, code, fassung, titel: `T ${code}`, gilt_fuer, aktiv });

  it("ohne Texte stehen die drei Arten leer da", () => {
    expect(rechtstextGruppen([]).map((g) => [g.code, g.gilt_fuer, g.aktiv, g.fruehere])).toEqual([
      ["satzung", "mitglieder", null, []], ["beitragsordnung", "mitglieder", null, []], ["datenschutz", "alle", null, []],
    ]);
  });

  it("aktive Fassung, frühere neueste zuerst, weitere Codes hinten", () => {
    const g = rechtstextGruppen([f("haus", 1, true), f("satzung", 1, false), f("satzung", 3, true, "alle"), f("satzung", 2, false)]);
    expect(g.map((x) => x.code)).toEqual(["satzung", "beitragsordnung", "datenschutz", "haus"]);
    expect([g[0]!.aktiv?.id, g[0]!.fruehere.map((x) => x.id), g[0]!.gilt_fuer]).toEqual(["satzung3", ["satzung2", "satzung1"], "alle"]);
    expect(g[3]!.name).toBe("T haus");
  });
});

describe("Staffel", () => {
  const z = (monat_von: number, monat_bis: number, anteil_prozent: number) => ({ monat_von, monat_bis, anteil_prozent });

  it("staffelLesen sortiert, lässt Unlesbares weg und wirft nie", () => {
    expect(staffelLesen([z(10, 12, 25), "x", z(7, 9, 50), z(0, 3, 10), z(5, 13, 10)])).toEqual([z(7, 9, 50), z(10, 12, 25)]);
    for (const k of [null, undefined, 3, {}, [null]]) expect(staffelLesen(k)).toEqual([]);
  });

  it("staffelText", () => {
    expect(staffelText([])).toBe("Voller Beitrag, egal in welchem Monat");
    expect(staffelText([z(10, 11, 25), z(7, 9, 50), z(12, 12, 0)]))
      .toBe("Eintritt Juli bis September: 50 %, Oktober bis November: 25 %, Dezember: 0 %");
  });

  it("staffelFehler", () => {
    expect(staffelFehler([z(7, 9, 50), z(10, 12, 25)])).toBeNull();
    expect(staffelFehler([z(9, 7, 50)])).toBe("Der erste Monat darf nicht nach dem letzten liegen.");
    expect(staffelFehler([z(7, 9, 12.5)])).toBe("Der Anteil ist eine ganze Zahl zwischen 0 und 100.");
    expect(staffelFehler([z(9, 12, 25), z(7, 9, 50)])).toBe("Jeder Monat darf nur einmal vorkommen.");
  });
});

it("zustimmungenText", () => {
  expect([0, 1, 12].map(zustimmungenText))
    .toEqual(["Niemand hat zugestimmt", "1 Person hat zugestimmt", "12 Personen haben zugestimmt"]);
});
