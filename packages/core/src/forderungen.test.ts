import { describe, expect, it } from "vitest";
import { Constants } from "./database.types";
import {
  beschriftung, CHARGE_KINDS, CHARGE_KIND_LABEL, CHARGE_KIND_TON, chargeKindsText, EINZUGSSTAND, FORDERUNGSSTAND,
  LASTSCHRIFTSTAND, MANDATSSTAND, RUECKGABEFOLGE, sortChargeKinds, ZAHLUNGSWEG,
} from "./forderungen";
import { funktion, sicht } from "./geld-testhilfe";

const ENUMS = Constants.public.Enums;

describe("Bezeichnungen gegen die Datenbank", () => {
  const tabellen: [string, readonly string[], Readonly<Record<string, unknown>>][] = [
    ["forderungsart (CHARGE_KIND_LABEL)", ENUMS.forderungsart, CHARGE_KIND_LABEL],
    ["forderungsart (CHARGE_KIND_TON)", ENUMS.forderungsart, CHARGE_KIND_TON],
    ["einzugsstand", ENUMS.einzugsstand, EINZUGSSTAND],
    ["lastschriftstand", ENUMS.lastschriftstand, LASTSCHRIFTSTAND],
    ["mandatsstand", ENUMS.mandatsstand, MANDATSSTAND],
    ["zahlungsweg", ENUMS.zahlungsweg, ZAHLUNGSWEG],
    ["rueckgabefolge", ENUMS.rueckgabefolge, RUECKGABEFOLGE],
  ];

  it.each(tabellen)("%s: jeder Wert hat eine Bezeichnung, kein Schlüssel zu viel", (_, werte, tabelle) => {
    expect(Object.keys(tabelle).sort()).toEqual([...werte].sort());
  });

  it("die Arten stehen in der Reihenfolge des Enums", () => {
    expect(CHARGE_KINDS).toEqual(ENUMS.forderungsart);
  });

  it("FORDERUNGSSTAND hat genau die Stände aus private.forderungen_mit_stand", () => {
    const sql = sicht("private.forderungen_mit_stand");
    expect(sql).not.toBeNull();
    const staende = [...sql!.matchAll(/(?:then|limit 1\),) '([a-z_]+)'/g)].map((m) => m[1]);
    expect(staende.length).toBeGreaterThanOrEqual(8);
    expect(Object.keys(FORDERUNGSSTAND).sort()).toEqual([...new Set(staende)].sort());
  });

  it("EINZUGSSTAND nennt die Wörter aus private.einzugsstand_wort", () => {
    const sql = funktion("private.einzugsstand_wort")!;
    for (const [stand, b] of Object.entries(EINZUGSSTAND)) {
      expect(sql).toContain(`when '${stand}' then '${b.bezeichnung}'`);
    }
  });

  it("jede Bezeichnung ist deutsch geschrieben, ohne Unterstrich", () => {
    for (const t of [FORDERUNGSSTAND, EINZUGSSTAND, LASTSCHRIFTSTAND, MANDATSSTAND, ZAHLUNGSWEG, RUECKGABEFOLGE]) {
      for (const b of Object.values(t)) expect(b.bezeichnung).not.toMatch(/_/);
    }
  });
});

describe("Forderungsarten", () => {
  it("Bankgebühr ist neu, die übrigen bleiben im Wortlaut", () => {
    expect(CHARGE_KIND_LABEL).toEqual({
      beitrag: "Beitrag", schluesselpfand: "Pfand", getraenke: "Getränke", gastgebuehr: "Gastgebühr",
      veranstaltung: "Veranstaltung", arbeitsdienst: "Arbeitsdienst", bankgebuehr: "Bankgebühr", sonstiges: "Sonstiges",
    });
    expect(CHARGE_KIND_TON.beitrag).toBe("blau");
    expect(CHARGE_KIND_TON.getraenke).toBe("gold");
    expect(CHARGE_KIND_TON.bankgebuehr).toBe("grau");
  });

  it("sortiert in der Reihenfolge des Enums und lässt Unbekanntes weg", () => {
    expect(sortChargeKinds(["sonstiges", "beitrag", "quatsch", "getraenke"])).toEqual(["beitrag", "getraenke", "sonstiges"]);
    expect(sortChargeKinds(null)).toEqual([]);
  });

  it("beschreibt eine Auswahl", () => {
    expect(chargeKindsText(null)).toBe("alle Arten");
    expect(chargeKindsText([])).toBe("alle Arten");
    expect(chargeKindsText([...CHARGE_KINDS])).toBe("alle Arten");
    expect(chargeKindsText(["getraenke", "beitrag"])).toBe("Beitrag, Getränke");
    expect(chargeKindsText(["bankgebuehr"])).toBe("Bankgebühr");
  });
});

describe("beschriftung", () => {
  it("nimmt die Tabelle und lässt unbekannte Werte als Text stehen", () => {
    expect(beschriftung(FORDERUNGSSTAND, "zur_klaerung")).toEqual({ bezeichnung: "Zur Klärung", ton: "rot" });
    expect(beschriftung(FORDERUNGSSTAND, "neu_in_der_db")).toEqual({ bezeichnung: "neu_in_der_db", ton: "grau" });
    expect(beschriftung(FORDERUNGSSTAND, "toString")).toEqual({ bezeichnung: "toString", ton: "grau" });
  });
});
