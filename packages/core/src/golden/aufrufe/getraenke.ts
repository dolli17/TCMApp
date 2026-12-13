/** Golden Files, Adapter des Bereichs getraenke (Paket 3). */

import {
  basketAfterBatch, basketReminder, basketSummary, canVoidSelf, changeBasket, drinkBatchReport, entnahmeStornoHinweis,
  type DrinkBasket,
  type DrinkBatchResult, type Entnahme,
} from "../../drinks";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  changeBasket: (i) => changeBasket(i.basket as DrinkBasket, i.itemId as string, i.delta as number),
  basketSummary: (i) =>
    basketSummary(i.items as { id: string; preis_cent: number | null }[], i.basket as DrinkBasket),
  basketAfterBatch: (i) => basketAfterBatch(i.results as (DrinkBatchResult & { id: string })[]),
  basketReminder: (i) => basketReminder(i.count as number, i.totalCents as number),
  entnahmeStornoHinweis: (i) => entnahmeStornoHinweis(i.minuten as number | null),
  drinkBatchReport: (i) => drinkBatchReport(i.results as DrinkBatchResult[]),
  canVoidSelf: (i) => canVoidSelf(i.entnahme as Pick<Entnahme, "storniert_am" | "stornierbar_bis">, new Date(i.now as string)),
};
