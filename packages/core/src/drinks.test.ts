import { describe, expect, it } from "vitest";
import { Constants } from "./database.types";
import {
  basketAfterBatch,
  basketReminder,
  basketSummary,
  canVoidSelf,
  changeBasket,
  drinkBatchReport,
  entnahmeStornoHinweis,
  ENTNAHMEQUELLE,
  GETRAENKEKATEGORIE,
  MAX_DRINK_QUANTITY,
  parseBasket,
} from "./drinks";
import { funktion } from "./geld-testhilfe";
import { formatCents } from "./money";

describe("canVoidSelf", () => {
  const grenze = "2026-08-03T12:00:00.000Z";
  const e = (storniert_am: string | null, stornierbar_bis: string | null) => ({ storniert_am, stornierbar_bis });

  it("vor der Grenze ja", () => {
    expect(canVoidSelf(e(null, grenze), new Date("2026-08-03T11:59:59Z"))).toBe(true);
  });

  it("auf der Grenze nicht mehr, wie meine_entnahmen (Grenze > now)", () => {
    expect(canVoidSelf(e(null, grenze), new Date(grenze))).toBe(false);
    expect(funktion("public.meine_entnahmen")).toContain("e.angelegt_am + make_interval(mins => v_fenster) > now()");
  });

  it("nach der Grenze nicht", () => {
    expect(canVoidSelf(e(null, grenze), new Date("2026-08-03T12:00:01Z"))).toBe(false);
  });

  it("storniert bleibt storniert", () => {
    expect(canVoidSelf(e("2026-08-03T11:50:00Z", grenze), new Date("2026-08-03T11:55:00Z"))).toBe(false);
  });

  it("ohne Grenze nicht", () => {
    expect(canVoidSelf(e(null, null), new Date("2026-08-03T11:55:00Z"))).toBe(false);
  });
});

describe("Bezeichnungen", () => {
  it("jeder Wert der Enums hat eine, keiner zu viel", () => {
    expect(Object.keys(GETRAENKEKATEGORIE)).toEqual([...Constants.public.Enums.getraenkekategorie]);
    expect(Object.keys(ENTNAHMEQUELLE)).toEqual([...Constants.public.Enums.entnahmequelle]);
    expect(Object.values(GETRAENKEKATEGORIE).map((b) => b.bezeichnung)).toEqual(["Getränk", "Speise", "Sonstiges"]);
    expect(Object.values(ENTNAHMEQUELLE).map((b) => b.bezeichnung)).toEqual(["App", "Theke", "Verwaltung"]);
  });
});

describe("drinkBatchReport", () => {
  it("nennt alles, wenn alles klappt", () => {
    expect(
      drinkBatchReport([
        { name: "Bier", quantity: 2, ok: true },
        { name: "Wasser still", quantity: 1, ok: true },
      ]),
    ).toEqual({ ok: true, text: "Eingetragen: 2× Bier, 1× Wasser still." });
  });

  it("sagt, welcher fehlschlug und warum - und was trotzdem steht", () => {
    expect(
      drinkBatchReport([
        { name: "Bier", quantity: 2, ok: true },
        { name: "Cola", quantity: 1, ok: false, message: "Der Artikel ist nicht mehr auf der Karte." },
      ]),
    ).toEqual({
      ok: false,
      text: "Nicht eingetragen: 1× Cola (Der Artikel ist nicht mehr auf der Karte). Eingetragen: 2× Bier.",
    });
  });

  it("wenn nichts klappt, steht nur der Fehler da", () => {
    expect(drinkBatchReport([{ name: "Cola", quantity: 3, ok: false }])).toEqual({
      ok: false,
      text: "Nicht eingetragen: 3× Cola.",
    });
  });
});

describe("Getraenke-Korb", () => {
  const karte = [
    { id: "bier", preis_cent: 250 },
    { id: "wasser", preis_cent: 150 },
    { id: "ohnePreis", preis_cent: null },
  ];

  it("zaehlt hoch und runter, bei 0 faellt der Artikel heraus", () => {
    let korb = changeBasket({}, "bier", 1);
    korb = changeBasket(korb, "bier", 1);
    expect(korb).toEqual({ bier: 2 });
    korb = changeBasket(korb, "bier", -1);
    korb = changeBasket(korb, "bier", -1);
    expect(korb).toEqual({});
    expect(changeBasket({}, "bier", -1)).toEqual({});
  });

  it("begrenzt auf die Hoechstmenge und laesst den alten Korb unberuehrt", () => {
    const alt = { bier: MAX_DRINK_QUANTITY };
    expect(changeBasket(alt, "bier", 1)).toEqual({ bier: MAX_DRINK_QUANTITY });
    const neu = changeBasket(alt, "wasser", 1);
    expect(alt).toEqual({ bier: MAX_DRINK_QUANTITY });
    expect(neu).toEqual({ bier: MAX_DRINK_QUANTITY, wasser: 1 });
  });

  it("fasst in der Reihenfolge der Karte zusammen und ignoriert Artikel, die es nicht mehr gibt", () => {
    const s = basketSummary(karte, { wasser: 1, bier: 2, weg: 4, ohnePreis: 1 });
    expect(s.lines.map((a) => a.id)).toEqual(["bier", "wasser", "ohnePreis"]);
    expect(s.count).toBe(4);
    expect(s.totalCents).toBe(650);
    expect(basketSummary(karte, {})).toEqual({ lines: [], count: 0, totalCents: 0 });
  });

  it("behaelt nach dem Eintragen nur, was nicht geklappt hat", () => {
    expect(
      basketAfterBatch([
        { id: "bier", name: "Bier", quantity: 2, ok: true },
        { id: "wasser", name: "Wasser", quantity: 3, ok: false, message: "Gesperrt." },
      ]),
    ).toEqual({ wasser: 3 });
  });

  it("liest einen gemerkten Korb und verwirft Unsinn", () => {
    expect(parseBasket(JSON.stringify({ bier: 2 }))).toEqual({ bier: 2 });
    expect(parseBasket(null)).toEqual({});
    expect(parseBasket("kaputt{")).toEqual({});
    expect(parseBasket("[1,2]")).toEqual({});
    expect(parseBasket(JSON.stringify({ a: 0, b: -1, c: 1.5, d: "2", e: 999 }))).toEqual({
      e: MAX_DRINK_QUANTITY,
    });
  });

  it("erinnert mit Menge und Betrag", () => {
    expect(basketReminder(1, 250)).toBe(`1 Getränk (${formatCents(250)}) ist noch nicht eingetragen.`);
    expect(basketReminder(3, 650)).toBe(`3 Getränke (${formatCents(650)}) sind noch nicht eingetragen.`);
  });
});

describe("entnahmeStornoHinweis (Teil 23, Z-c)", () => {
  it("mit Minuten aus getraenkekarte.storno_minuten", () => {
    expect(entnahmeStornoHinweis(15)).toBe(
      "Eine Entnahme lässt sich 15 Minuten lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
    );
    expect(entnahmeStornoHinweis(1)).toBe(
      "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
    );
  });

  it("ohne Minuten ohne Zahl, wie in den Apps; keine angenommenen 15", () => {
    const ohne = "Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen. Danach hilft der Vorstand weiter.";
    expect(entnahmeStornoHinweis(null)).toBe(ohne);
    expect(entnahmeStornoHinweis(undefined)).toBe(ohne);
    expect(entnahmeStornoHinweis(Number.NaN)).toBe(ohne);
    expect(entnahmeStornoHinweis(-5)).toBe(ohne);
  });

  it("bei 0 Minuten nimmt nur der Vorstand zurück (Teil 24, Y-a)", () => {
    expect(entnahmeStornoHinweis(0)).toBe("Eine Entnahme nimmt der Vorstand zurück.");
  });
});
