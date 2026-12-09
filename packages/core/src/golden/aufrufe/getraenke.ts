/** Golden Files, Adapter des Bereichs getraenke (Paket 3). */

import {
  basketAfterBatch, basketReminder, basketSummary, canVoidSelf, changeBasket, drinkBatchReport, type DrinkBasket,
  type DrinkBatchResult, type DrinkPurchase,
} from "../../drinks";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  changeBasket: (i) => changeBasket(i.basket as DrinkBasket, i.itemId as string, i.delta as number),
  basketSummary: (i) =>
    basketSummary(i.items as { id: string; price_cents: number | null }[], i.basket as DrinkBasket),
  basketAfterBatch: (i) => basketAfterBatch(i.results as (DrinkBatchResult & { id: string })[]),
  basketReminder: (i) => basketReminder(i.count as number, i.totalCents as number),
  drinkBatchReport: (i) => drinkBatchReport(i.results as DrinkBatchResult[]),
  canVoidSelf: (i) =>
    canVoidSelf(i.purchase as DrinkPurchase, i.windowMinutes as number, new Date(i.now as string)),
};
