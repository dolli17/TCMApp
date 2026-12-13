/**
 * Golden Files, Bereich getraenke: Getraenke-Korb und Storno (drinks.test.ts). Paket 3.
 */

import { type GoldenEingabe } from "../hilfen";

const changeBasketFaelle: GoldenEingabe[] = [
  { name: "erster Artikel", input: { basket: {}, itemId: "bier", delta: 1 } },
  { name: "einer mehr", input: { basket: { bier: 1 }, itemId: "bier", delta: 1 } },
  { name: "einer weniger", input: { basket: { bier: 2 }, itemId: "bier", delta: -1 } },
  { name: "bei 0 faellt der Artikel heraus", input: { basket: { bier: 1 }, itemId: "bier", delta: -1 } },
  { name: "nicht unter 0", input: { basket: {}, itemId: "bier", delta: -1 } },
  { name: "begrenzt auf die Hoechstmenge", input: { basket: { bier: 50 }, itemId: "bier", delta: 1 } },
  { name: "anderer Artikel kommt dazu", input: { basket: { bier: 50 }, itemId: "wasser", delta: 1 } },
];

// ---------------------------------------------------------------------------
// Getraenke-Korb und Storno (drinks.test.ts)
// ---------------------------------------------------------------------------

const KORB_KARTE = [
  { id: "bier", preis_cent: 250 },
  { id: "wasser", preis_cent: 150 },
  { id: "ohnePreis", preis_cent: null },
];

const basketSummaryFaelle: GoldenEingabe[] = [
  {
    name: "Reihenfolge der Karte, Verschwundenes zaehlt nicht",
    input: { items: KORB_KARTE, basket: { wasser: 1, bier: 2, weg: 4, ohnePreis: 1 } },
  },
  { name: "leerer Korb", input: { items: KORB_KARTE, basket: {} } },
];

const basketAfterBatchFaelle: GoldenEingabe[] = [
  {
    name: "nur was nicht geklappt hat bleibt",
    input: {
      results: [
        { id: "bier", name: "Bier", quantity: 2, ok: true },
        { id: "wasser", name: "Wasser", quantity: 3, ok: false, message: "Gesperrt." },
      ],
    },
  },
];

const basketReminderFaelle: GoldenEingabe[] = [
  { name: "ein Getraenk", input: { count: 1, totalCents: 250 } },
  { name: "mehrere", input: { count: 3, totalCents: 650 } },
];

// entnahmeStornoHinweis (Teil 23, Z-c; Teil 24, Y-a): mit und ohne Minuten;
// bei 0 nimmt nur der Vorstand zurück.
const entnahmeStornoHinweisFaelle: GoldenEingabe[] = [
  { name: "mit Minuten", input: { minuten: 15 } },
  { name: "eine Minute", input: { minuten: 1 } },
  { name: "ohne Minuten", input: { minuten: null } },
  { name: "null Minuten: nur der Vorstand", input: { minuten: 0 } },
];

const drinkBatchReportFaelle: GoldenEingabe[] = [
  {
    name: "alles geklappt",
    input: {
      results: [
        { name: "Bier", quantity: 2, ok: true },
        { name: "Wasser still", quantity: 1, ok: true },
      ],
    },
  },
  {
    name: "einer schlug fehl",
    input: {
      results: [
        { name: "Bier", quantity: 2, ok: true },
        { name: "Cola", quantity: 1, ok: false, message: "Der Artikel ist nicht mehr auf der Karte." },
      ],
    },
  },
  { name: "nichts geklappt", input: { results: [{ name: "Cola", quantity: 3, ok: false }] } },
];

const STORNO_GRENZE = "2026-08-03T12:00:00.000Z";
const entnahme = (stornierbar_bis: string | null, storniert_am: string | null = null) => ({
  storniert_am,
  stornierbar_bis,
});

const canVoidSelfFaelle: GoldenEingabe[] = [
  { name: "vor der Grenze", input: { entnahme: entnahme(STORNO_GRENZE), now: "2026-08-03T11:59:59.000Z" } },
  { name: "genau auf der Grenze nicht mehr", input: { entnahme: entnahme(STORNO_GRENZE), now: STORNO_GRENZE } },
  { name: "nach der Grenze", input: { entnahme: entnahme(STORNO_GRENZE), now: "2026-08-03T12:00:01.000Z" } },
  {
    name: "schon storniert",
    input: { entnahme: entnahme(STORNO_GRENZE, "2026-08-03T11:50:00.000Z"), now: "2026-08-03T11:55:00.000Z" },
  },
  { name: "ohne Grenze", input: { entnahme: entnahme(null), now: "2026-08-03T11:55:00.000Z" } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  changeBasket: changeBasketFaelle,
  basketSummary: basketSummaryFaelle,
  basketAfterBatch: basketAfterBatchFaelle,
  basketReminder: basketReminderFaelle,
  entnahmeStornoHinweis: entnahmeStornoHinweisFaelle,
  drinkBatchReport: drinkBatchReportFaelle,
  canVoidSelf: canVoidSelfFaelle,
};
