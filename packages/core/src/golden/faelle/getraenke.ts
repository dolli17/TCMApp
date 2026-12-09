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
  { id: "bier", price_cents: 250 },
  { id: "wasser", price_cents: 150 },
  { id: "ohnePreis", price_cents: null },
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

const STORNO_JETZT = "2026-08-03T12:00:00.000Z";
const kaufVon = (createdAt: string, voidedAt: string | null = null) => ({
  id: "k1",
  memberId: "m1",
  drinkItemId: "bier",
  quantity: 1,
  unitPriceCents: 250,
  createdAt,
  voidedAt,
});

const canVoidSelfFaelle: GoldenEingabe[] = [
  { name: "im Fenster", input: { purchase: kaufVon("2026-08-03T11:50:00.000Z"), windowMinutes: 15, now: STORNO_JETZT } },
  { name: "nach Ablauf", input: { purchase: kaufVon("2026-08-03T11:40:00.000Z"), windowMinutes: 15, now: STORNO_JETZT } },
  {
    name: "genau auf der Grenze",
    input: { purchase: kaufVon("2026-08-03T11:45:00.000Z"), windowMinutes: 15, now: STORNO_JETZT },
  },
  {
    name: "schon storniert",
    input: {
      purchase: kaufVon("2026-08-03T11:59:00.000Z", "2026-08-03T11:59:30.000Z"),
      windowMinutes: 15,
      now: STORNO_JETZT,
    },
  },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  changeBasket: changeBasketFaelle,
  basketSummary: basketSummaryFaelle,
  basketAfterBatch: basketAfterBatchFaelle,
  basketReminder: basketReminderFaelle,
  drinkBatchReport: drinkBatchReportFaelle,
  canVoidSelf: canVoidSelfFaelle,
};
