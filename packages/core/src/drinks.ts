/**
 * Getraenke: Korb, Storno und Bezeichnungen
 *
 * Gebucht wird je Getraenk einzeln (entnahme_buchen, an der Theke
 * entnahme_buchen_fuer); den Einzelpreis haelt die Datenbank in jeder
 * Entnahme fest. Summen je Monat liefert meine_getraenke_summe, den
 * Mindestbetrag fuer den Einzug wendet der Einzug an, das Fenster fuer das
 * Storno rechnet meine_entnahmen (stornierbar_bis). Hier bleibt, was Web, App
 * und Theke gleich rechnen muessen: der Korb.
 */

import type { Enums } from "./client";
import type { Beschriftung } from "./forderungen";
import { formatCents } from "./money";
import type { MitNull, RpcZeile } from "./rpc-zeilen";

/** Zeile von getraenkekarte(). Ohne Preis steht ein Getraenk nicht auf der Karte. */
export type GetraenkekartenZeile = MitNull<RpcZeile<"getraenkekarte">, "beschreibung">;

/** Zeile von meine_entnahmen(p_monat). */
export type Entnahme = MitNull<RpcZeile<"meine_entnahmen">, "storniert_am" | "stornierbar_bis" | "forderung_id">;

/** Enum getraenkekategorie. */
export const GETRAENKEKATEGORIE: Record<Enums<"getraenkekategorie">, Beschriftung> = {
  getraenk: { bezeichnung: "Getränk", ton: "blau" },
  speise: { bezeichnung: "Speise", ton: "gold" },
  sonstiges: { bezeichnung: "Sonstiges", ton: "grau" },
};

/** Enum entnahmequelle: wo eine Entnahme gebucht wurde. */
export const ENTNAHMEQUELLE: Record<Enums<"entnahmequelle">, Beschriftung> = {
  app: { bezeichnung: "App", ton: "blau" },
  theke: { bezeichnung: "Theke", ton: "gold" },
  verwaltung: { bezeichnung: "Verwaltung", ton: "grau" },
};

/**
 * Darf das Mitglied diese Entnahme noch selbst zuruecknehmen?
 *
 * meine_entnahmen liefert stornierbar_bis nur, solange das Storno geht
 * (Fenster, offener Monat, eigenes Handeln). Ohne Grenze oder nach ihr bleibt
 * nur der Weg ueber die Verwaltung. Die Datenbank prueft beim Stornieren noch
 * einmal - das hier blendet nur den Knopf rechtzeitig aus.
 */
export function canVoidSelf(
  entnahme: Pick<Entnahme, "storniert_am" | "stornierbar_bis">,
  now: Date = new Date(),
): boolean {
  if (entnahme.storniert_am || !entnahme.stornierbar_bis) return false;
  return now.getTime() < new Date(entnahme.stornierbar_bis).getTime();
}

/** Hoechstmenge je Artikel und Eintragung - dieselbe Grenze in App und Web. */
export const MAX_DRINK_QUANTITY = 50;

export interface DrinkBatchResult {
  name: string;
  quantity: number;
  ok: boolean;
  /** Grund aus der Datenbank, wenn es nicht geklappt hat */
  message?: string;
}

/**
 * Rueckmeldung nach dem gesammelten Eintragen.
 *
 * Gebucht wird je Artikel einzeln (entnahme_buchen), es gibt keinen
 * Sammelauftrag. Schlaegt einer fehl, muss klar sein, welcher - und dass die
 * anderen trotzdem stehen.
 */
export function drinkBatchReport(results: readonly DrinkBatchResult[]): { ok: boolean; text: string } {
  const teil = (r: DrinkBatchResult) => `${r.quantity}× ${r.name}`;
  const gut = results.filter((r) => r.ok);
  const schlecht = results.filter((r) => !r.ok);

  if (schlecht.length === 0) {
    return { ok: true, text: `Eingetragen: ${gut.map(teil).join(", ")}.` };
  }
  const fehler = schlecht
    .map((r) => (r.message ? `${teil(r)} (${r.message.replace(/\.$/, "")})` : teil(r)))
    .join(", ");
  const text =
    gut.length === 0
      ? `Nicht eingetragen: ${fehler}.`
      : `Nicht eingetragen: ${fehler}. Eingetragen: ${gut.map(teil).join(", ")}.`;
  return { ok: false, text };
}

/**
 * Der Getraenke-Korb: gesammelt, noch nicht eingetragen (Artikel-Id -> Menge).
 *
 * Dieselbe Logik in der Getraenkekarte (Web und App) und am Kiosk. Mit "+"
 * waechst nur der Korb - gebucht ist erst, was ueber "Eintragen" an die
 * Datenbank gegangen ist (U17).
 */
export type DrinkBasket = Readonly<Record<string, number>>;

/** Eins mehr oder weniger, begrenzt auf 0 bis MAX_DRINK_QUANTITY. Bei 0 faellt der Artikel heraus. */
export function changeBasket(basket: DrinkBasket, itemId: string, delta: number): DrinkBasket {
  const neu = Math.max(0, Math.min(MAX_DRINK_QUANTITY, (basket[itemId] ?? 0) + delta));
  const rest = { ...basket };
  if (neu === 0) delete rest[itemId];
  else rest[itemId] = neu;
  return rest;
}

/**
 * Was im Korb liegt, in der Reihenfolge der Karte.
 *
 * Nur Artikel, die noch auf der Karte stehen, zaehlen mit - ein gemerkter
 * Korb kann einen inzwischen entfernten Artikel enthalten.
 */
export function basketSummary<T extends { id: string; preis_cent: number | null }>(
  items: readonly T[],
  basket: DrinkBasket,
): { lines: T[]; count: number; totalCents: number } {
  const lines = items.filter((a) => (basket[a.id] ?? 0) > 0);
  return {
    lines,
    count: lines.reduce((s, a) => s + (basket[a.id] ?? 0), 0),
    totalCents: lines.reduce((s, a) => s + (basket[a.id] ?? 0) * (a.preis_cent ?? 0), 0),
  };
}

/** Nach dem Eintragen: was geklappt hat, verlaesst den Korb; was nicht, bleibt fuer einen neuen Versuch. */
export function basketAfterBatch(results: readonly (DrinkBatchResult & { id: string })[]): DrinkBasket {
  return Object.fromEntries(results.filter((r) => !r.ok).map((r) => [r.id, r.quantity]));
}

/** Ein gemerkter Korb (JSON) - alles, was nicht nach Artikel-Id -> Menge aussieht, faellt weg. */
export function parseBasket(raw: string | null | undefined): DrinkBasket {
  if (!raw) return {};
  let wert: unknown;
  try {
    wert = JSON.parse(raw);
  } catch {
    return {};
  }
  if (!wert || typeof wert !== "object" || Array.isArray(wert)) return {};
  const korb: Record<string, number> = {};
  for (const [id, menge] of Object.entries(wert)) {
    if (typeof menge === "number" && Number.isInteger(menge) && menge > 0) {
      korb[id] = Math.min(menge, MAX_DRINK_QUANTITY);
    }
  }
  return korb;
}

/**
 * Der Hinweis unter „Zuletzt“: wie lange sich eine Entnahme selbst
 * zurücknehmen lässt, mit den Minuten aus getraenkekarte.storno_minuten
 * (Teil 21, S9). Fehlt der Wert (null, leere Karte, unlesbar), steht der
 * Satz ohne Zahl da (Teil 23, Z-c), wie in den Apps. Bei 0 lässt sich nichts
 * selbst zurücknehmen; dann nimmt der Vorstand zurück (Teil 24, Y-a). Ob eine
 * Entnahme noch geht, entscheidet je Zeile stornierbar_bis (canVoidSelf).
 */
export function entnahmeStornoHinweis(minuten: number | null | undefined): string {
  if (minuten === 0) return "Eine Entnahme nimmt der Vorstand zurück.";
  const wie = minuten == null || !Number.isFinite(minuten) || minuten < 0
    ? "kurz nach dem Eintragen"
    : minuten === 1 ? "1 Minute lang" : `${minuten} Minuten lang`;
  return `Eine Entnahme lässt sich ${wie} selbst zurücknehmen. Danach hilft der Vorstand weiter.`;
}

/** Die Erinnerung, wenn jemand mit vollem Korb geht: "2 Getränke (5,00 €) sind noch nicht eingetragen." */
export function basketReminder(count: number, totalCents: number): string {
  const was = count === 1 ? "1 Getränk" : `${count} Getränke`;
  return `${was} (${formatCents(totalCents)}) ${count === 1 ? "ist" : "sind"} noch nicht eingetragen.`;
}
