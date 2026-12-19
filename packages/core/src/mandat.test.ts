import { describe, expect, it } from "vitest";
import { LASTSCHRIFT_NICHT_EINGERICHTET_TEXT } from "./onboarding";
import {
  KEIN_MANDAT_TEXT, MANDAT_GESPERRT_TEXT, laufendeEinzuegeText, mandatAktion, mandatHinweis,
} from "./mandat";

// TCM-123: ohne Mandat keine Überweisung mehr, sondern eine rote Karte und der Weg zum Mandat.
// TCM-129: Jede Person zahlt selbst, auch ein Kind fügt sein Mandat selbst hinzu.

type Eingabe = Parameters<typeof mandatHinweis>[0];
const hinweis = (o: Partial<Eingabe> = {}) => mandatHinweis({
  mandat: { stand: null }, forderungen: [{ stand: "offen" }], getraenkeLaufendCents: 0, ...o,
});

describe("mandatHinweis", () => {
  it("ohne Mandat der Satz von Lucas, mit Knopf; nie eine Überweisung", () => {
    expect(hinweis()).toEqual({ text: "Kein Mandat, Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.", knopf: true });
    for (const stand of ["widerrufen", "erloschen"]) {
      expect(hinweis({ mandat: { stand } })).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
    }
  });

  it("gesperrt: rot, aber ohne Knopf", () => {
    expect(hinweis({ mandat: { stand: "gesperrt" } })).toMatchObject({ knopf: false });
    expect(hinweis({ mandat: { stand: "gesperrt" } })!.text).toMatch(/gesperrt.*Vorstand/);
  });

  it("kein Hinweis mit Mandat, ohne Offenes oder wenn alles schon im Einzug steckt", () => {
    expect(hinweis({ mandat: { stand: "aktiv" } })).toBeNull();
    expect(hinweis({ forderungen: [] })).toBeNull();
    expect(hinweis({ forderungen: [{ stand: "angekuendigt" }, { stand: "im_einzug" }, { stand: "bezahlt" }] })).toBeNull();
    expect(hinweis({ forderungen: [], getraenkeLaufendCents: 1 })).not.toBeNull();
  });

  it("nach einem Ladefehler kein falscher Alarm", () => {
    expect(hinweis({ mandat: null })).toBeNull();
  });
});

describe("mandatAktion", () => {
  const vorschau = { moeglich: true, mandatstext: "SEPA-Lastschriftmandat" };
  it("hinzufügen oder wechseln", () => {
    for (const stand of [null, "widerrufen", "erloschen"]) {
      expect(mandatAktion({ stand, vorschau })).toEqual({ knopf: "Mandat hinzufügen", text: null });
    }
    expect(mandatAktion({ stand: "aktiv", vorschau })).toEqual({ knopf: "Mandat wechseln", text: null });
  });
  it("sagt, warum es nicht geht", () => {
    expect(mandatAktion({ stand: "gesperrt", vorschau })).toEqual({ knopf: null, text: MANDAT_GESPERRT_TEXT });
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
