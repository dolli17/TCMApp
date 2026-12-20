import { describe, expect, it } from "vitest";
import type { BeitragsZahler } from "./abrechnung";
import { LASTSCHRIFT_NICHT_EINGERICHTET_TEXT } from "./onboarding";
import {
  KEIN_MANDAT_TEXT, MANDAT_AB_18_TEXT, MANDAT_GESPERRT_TEXT, laufendeEinzuegeText, mandatAktion, mandatHinweis, zahlerWechselText,
} from "./mandat";

// TCM-123: ohne Mandat keine Überweisung mehr, sondern eine rote Karte und der Weg zum Mandat.

const ICH = "ich";
const zahler = (o: Partial<BeitragsZahler> = {}): BeitragsZahler =>
  ({ person_id: ICH, vorname: "Clara", nachname: "Beispiel", selbst: true, hat_mandat: false, ...o });
const EVA = zahler({ person_id: "eva", vorname: "Eva", nachname: "Elternteil", selbst: false, hat_mandat: true });
type Eingabe = Parameters<typeof mandatHinweis>[0];
const hinweis = (o: Partial<Eingabe> = {}) => mandatHinweis({
  ich: { id: ICH, minderjaehrig: false }, andere: false, mandat: { stand: null, braucht_mandat: true },
  zahler: zahler(), forderungen: [{ stand: "offen" }], getraenkeLaufendCents: 0, ...o,
});

describe("mandatHinweis", () => {
  it("ohne Mandat der Satz von Lucas, mit Knopf; nie eine Überweisung", () => {
    expect(hinweis()).toEqual({ text: "Kein Mandat, Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.", knopf: true });
    for (const stand of ["widerrufen", "erloschen"]) {
      expect(hinweis({ mandat: { stand, braucht_mandat: true } })).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
    }
  });

  it("gesperrt oder minderjährig: rot, aber ohne Knopf", () => {
    expect(hinweis({ mandat: { stand: "gesperrt", braucht_mandat: true } })).toMatchObject({ knopf: false });
    expect(hinweis({ mandat: { stand: "gesperrt", braucht_mandat: true } })!.text).toMatch(/gesperrt.*Vorstand/);
    expect(hinweis({ ich: { id: ICH, minderjaehrig: true }, mandat: { stand: null, braucht_mandat: false } }))
      .toEqual({ text: "Kein Mandat, Lastschrifteinzug nicht möglich. Das Mandat erteilt ein Elternteil.", knopf: false });
  });

  it("kein Hinweis mit Mandat, ohne Offenes oder wenn alles schon im Einzug steckt", () => {
    expect(hinweis({ mandat: { stand: "aktiv", braucht_mandat: true } })).toBeNull();
    expect(hinweis({ forderungen: [] })).toBeNull();
    expect(hinweis({ forderungen: [{ stand: "angekuendigt" }, { stand: "im_einzug" }, { stand: "bezahlt" }] })).toBeNull();
    expect(hinweis({ forderungen: [], getraenkeLaufendCents: 1 })).not.toBeNull();
  });

  it("nach einem Ladefehler kein falscher Alarm", () => {
    expect(hinweis({ mandat: null })).toBeNull();
    expect(hinweis({ andere: true, zahler: null })).toBeNull();
  });

  it("zahlt jemand anderes, zählt dessen Mandat", () => {
    const mandat = { stand: null, braucht_mandat: false };
    expect(hinweis({ mandat, zahler: EVA })).toBeNull();
    expect(hinweis({ mandat, zahler: { ...EVA, hat_mandat: false } }))
      .toEqual({ text: "Kein Mandat von Eva Elternteil, Lastschrifteinzug nicht möglich.", knopf: false });
    // Schuldet die Person selbst noch etwas, braucht sie das eigene.
    expect(hinweis({ zahler: EVA })).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
  });

  it("Abrechnung einer anderen Person: der Knopf nur, wenn ich für die Person zahle", () => {
    const ich = { person_id: ICH, vorname: "Clara", nachname: "Beispiel", selbst: false };
    expect(hinweis({ andere: true, zahler: zahler({ ...ich }) })).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
    expect(hinweis({ andere: true, zahler: { ...EVA, hat_mandat: false } })).toMatchObject({ knopf: false });
    expect(hinweis({ andere: true, zahler: EVA })).toBeNull();
    expect(hinweis({ andere: true, zahler: zahler({ person_id: "kind" }) })!.text).toMatch(/Vorstand/);
  });
});

describe("mandatAktion", () => {
  const vorschau = { moeglich: true, volljaehrig: true, mandatstext: "SEPA-Lastschriftmandat" };
  it("hinzufügen oder wechseln", () => {
    for (const stand of [null, "widerrufen", "erloschen"]) {
      expect(mandatAktion({ stand, vorschau })).toEqual({ knopf: "Mandat hinzufügen", text: null });
    }
    expect(mandatAktion({ stand: "aktiv", vorschau })).toEqual({ knopf: "Mandat wechseln", text: null });
  });
  it("sagt, warum es nicht geht", () => {
    expect(mandatAktion({ stand: "gesperrt", vorschau })).toEqual({ knopf: null, text: MANDAT_GESPERRT_TEXT });
    expect(mandatAktion({ stand: null, vorschau: { ...vorschau, volljaehrig: false } })).toEqual({ knopf: null, text: MANDAT_AB_18_TEXT });
    for (const v of [null, { ...vorschau, moeglich: false }, { ...vorschau, mandatstext: null }]) {
      expect(mandatAktion({ stand: null, vorschau: v })).toEqual({ knopf: null, text: LASTSCHRIFT_NICHT_EINGERICHTET_TEXT });
    }
  });
});

describe("laufendeEinzuegeText", () => {
  const l = { einzugstag: "2027-01-15", betrag_cent: 12000, mandat_id: "alt", iban_ende: "0007" };
  it("vor dem Wechsel alles Laufende, danach nur das alte Mandat", () => {
    const vorher = laufendeEinzuegeText({ mandat: { id: "alt" }, laufende_lastschriften: [l] }, true);
    expect(vorher).toMatch(/^Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: 120,00\s€ am 15\.01\.2027 \(IBAN •••• 0007\)\.$/);
    expect(laufendeEinzuegeText({ mandat: { id: "neu" }, laufende_lastschriften: [l] }, false)).toBe(vorher);
    expect(laufendeEinzuegeText({ mandat: { id: "alt" }, laufende_lastschriften: [l] }, false)).toBeNull();
    expect(laufendeEinzuegeText({ mandat: null, laufende_lastschriften: [] }, true)).toBeNull();
  });
});

describe("zahlerWechselText", () => {
  it("nur, wenn bisher jemand anderes zahlt", () => {
    expect(zahlerWechselText(EVA)).toMatch(/^Eva Elternteil zahlt bisher für dich\..*ab sofort selbst.*Eva bekommt eine Nachricht/);
    expect(zahlerWechselText(zahler())).toBeNull();
    expect(zahlerWechselText(null)).toBeNull();
  });
});
