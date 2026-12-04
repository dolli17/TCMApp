import { describe, expect, it } from "vitest";
import {
  CHARGE_KINDS, CHARGE_KIND_LABEL, CHARGE_KIND_TON, chargeKindsText, debitBatchTitle,
  FORDERUNG_CHIPS, FORDERUNG_MARKE, forderungChip, forderungChipStatus, forderungStandAusAdresse,
  sortChargeKinds,
} from "./forderungen";

describe("Forderungsarten", () => {
  it("hat fuer jede Art Bezeichnung und Farbe", () => {
    for (const k of CHARGE_KINDS) {
      expect(CHARGE_KIND_LABEL[k]).toBeTruthy();
      expect(CHARGE_KIND_TON[k]).toBeTruthy();
    }
    expect(CHARGE_KINDS).toHaveLength(7);
  });

  it("sortiert in Vereinsreihenfolge und laesst Unbekanntes weg", () => {
    expect(sortChargeKinds(["misc", "fee", "quatsch", "drinks"])).toEqual(["fee", "drinks", "misc"]);
    expect(sortChargeKinds(null)).toEqual([]);
  });

  it("beschreibt eine Auswahl", () => {
    expect(chargeKindsText(null)).toBe("alle Arten");
    expect(chargeKindsText([...CHARGE_KINDS])).toBe("alle Arten");
    expect(chargeKindsText(["drinks", "fee"])).toBe("Beitrag, Getränke");
  });
});

describe("debitBatchTitle", () => {
  it("nennt Datum und, wenn eingeschraenkt, die Arten", () => {
    expect(debitBatchTitle("2026-11-15")).toBe("Lastschrift 15.11.2026");
    expect(debitBatchTitle("2026-11-15", ["fee"])).toBe("Lastschrift 15.11.2026 · Beitrag");
  });
});

describe("Filter nach Stand (TCM-71)", () => {
  it("ordnet jeden Stand genau einem Chip zu, erlassene keinem", () => {
    expect(forderungChip("open")).toBe("offen");
    expect(forderungChip("notified")).toBe("offen");
    expect(forderungChip("submitted")).toBe("einzug");
    expect(forderungChip("returned")).toBe("ruecklaeufer");
    expect(forderungChip("settled")).toBe("bezahlt");
    expect(forderungChip("waived")).toBeNull();
    expect(forderungChip("quatsch")).toBeNull();
  });

  it("hat die Chips in der Reihenfolge des Tickets", () => {
    expect(FORDERUNG_CHIPS.map((c) => c.label)).toEqual(["Offen", "Im Einzug", "Rückläufer", "Bezahlt"]);
    expect(forderungChipStatus("offen")).toEqual(["open", "notified"]);
    expect(forderungChipStatus("ruecklaeufer")).toEqual(["returned"]);
  });

  it("liest neue Werte aus der Adresse und leitet alte um", () => {
    expect(forderungStandAusAdresse(undefined)).toEqual({ stand: null, umleiten: false });
    expect(forderungStandAusAdresse("")).toEqual({ stand: null, umleiten: false });
    expect(forderungStandAusAdresse("ruecklaeufer")).toEqual({ stand: "ruecklaeufer", umleiten: false });
    expect(forderungStandAusAdresse("returned")).toEqual({ stand: "ruecklaeufer", umleiten: true });
    expect(forderungStandAusAdresse("rueckläufer")).toEqual({ stand: "ruecklaeufer", umleiten: true });
    expect(forderungStandAusAdresse("open")).toEqual({ stand: "offen", umleiten: true });
    expect(forderungStandAusAdresse("notified")).toEqual({ stand: "offen", umleiten: true });
    expect(forderungStandAusAdresse("submitted")).toEqual({ stand: "einzug", umleiten: true });
    expect(forderungStandAusAdresse("settled")).toEqual({ stand: "bezahlt", umleiten: true });
    // Erlassene haben keinen Chip: die Adresse zeigt dann alle.
    expect(forderungStandAusAdresse("waived")).toEqual({ stand: null, umleiten: false });
    expect(forderungStandAusAdresse("quatsch")).toEqual({ stand: null, umleiten: false });
  });

  it("gibt jedem Stand eine Marke in den Tönen des Tickets", () => {
    expect(FORDERUNG_MARKE.open).toEqual({ text: "offen", ton: "gold" });
    expect(FORDERUNG_MARKE.notified).toEqual({ text: "offen", ton: "gold" });
    expect(FORDERUNG_MARKE.submitted).toEqual({ text: "im Einzug", ton: "blau" });
    expect(FORDERUNG_MARKE.returned).toEqual({ text: "Rückläufer", ton: "rot" });
    expect(FORDERUNG_MARKE.settled).toEqual({ text: "bezahlt", ton: "gruen" });
    expect(FORDERUNG_MARKE.waived.text).toBe("erlassen");
  });
});
