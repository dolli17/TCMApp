/**
 * Benachrichtigungen in der Oberfläche: Gruppe, Symbol, Ziel, Titel und
 * Gruppierung nach Tagen.
 *
 * Wer welche Benachrichtigung auf welchem Weg bekommt, entscheidet die
 * Datenbank (Katalog benachrichtigungsarten, Teil 8 des Umbaus). Sie liefert
 * je Eintrag die Art und die Gruppe; hier steht nur, wie eine Gruppe aussieht
 * und wohin sie führt. Keine Art wird mehr an einem Präfix erkannt.
 *
 * Die fünf Gruppen stehen auch in mailvorlage.ts und pushvorlage.ts, weil die
 * Vorlagen in Deno laufen und keine Importe haben. versand.test.ts hält die
 * drei Listen und den Katalog in den Migrationen gleich.
 *
 * Gerechnet wird in Europe/Berlin, wie überall.
 */

import type { Database } from "./database.types";
import { berlinDay } from "./home";

/** Eine Zeile von meine_benachrichtigungen, wie die Datenbank sie liefert. */
export type Benachrichtigung = Database["public"]["Functions"]["meine_benachrichtigungen"]["Returns"][number];

/** Die Gruppen des Katalogs (Check benachrichtigungsarten_gruppe). */
export type BenachrichtigungsGruppe = "buchung" | "veranstaltung" | "geld" | "mitgliedschaft" | "verwaltung";

/** Welches Symbol eine Nachricht bekommt. Ein neues bräuchte Bilder in Web und Apps. */
export type NotificationSymbol = "platz" | "storno" | "geld" | "person" | "glocke";

export interface GruppenAngaben {
  bezeichnung: string;
  symbol: NotificationSymbol;
  /** Ziel im Web, wenn die Nachricht keine Veranstaltung nennt */
  web: { href: string; text: string };
}

export const BENACHRICHTIGUNGS_GRUPPEN: Record<BenachrichtigungsGruppe, GruppenAngaben> = {
  buchung: { bezeichnung: "Buchungen", symbol: "platz", web: { href: "/plan/meine", text: "Meine Buchungen" } },
  veranstaltung: {
    bezeichnung: "Veranstaltungen",
    symbol: "glocke",
    web: { href: "/verein/veranstaltungen", text: "Veranstaltungen" },
  },
  geld: { bezeichnung: "Konto", symbol: "geld", web: { href: "/konto", text: "Zum Konto" } },
  mitgliedschaft: { bezeichnung: "Mitgliedschaft", symbol: "person", web: { href: "/konto", text: "Zum Konto" } },
  verwaltung: { bezeichnung: "Verwaltung", symbol: "glocke", web: { href: "/admin", text: "Zur Verwaltung" } },
};

/** Die Arten, die etwas absagen. Sie bekommen das Symbol storno statt dem ihrer Gruppe. */
export const STORNO_ARTEN: readonly string[] = [
  "buchung_storniert",
  "buchung_verdraengt",
  "buchung_ausgetragen",
  "veranstaltung_abgesagt",
];

function gruppenAngaben(gruppe: string | null | undefined): GruppenAngaben | null {
  return gruppe && Object.hasOwn(BENACHRICHTIGUNGS_GRUPPEN, gruppe)
    ? BENACHRICHTIGUNGS_GRUPPEN[gruppe as BenachrichtigungsGruppe]
    : null;
}

/** Das Symbol: storno für die Absagen, sonst das der Gruppe, für eine unbekannte Gruppe glocke. */
export function notificationSymbol(n: { art: string; gruppe: string | null }): NotificationSymbol {
  if (STORNO_ARTEN.includes(n.art)) return "storno";
  return gruppenAngaben(n.gruppe)?.symbol ?? "glocke";
}

/**
 * Wohin eine Nachricht in den Apps führt: zur Veranstaltung, wenn sie eine
 * nennt, sonst nirgends. Die übrigen Ziele der Apps legt Phase 3 fest. Die
 * Pfade unterscheiden sich zwischen Web und App, weil die App die Liste als
 * Reiter und das Detail als eigenen Bildschirm hat.
 */
export function notificationZiel(
  n: { veranstaltung_id?: string | null },
): { web: string; app: string } | null {
  if (!n.veranstaltung_id) return null;
  return {
    web: `/verein/veranstaltungen/${n.veranstaltung_id}`,
    app: `/verein/veranstaltung/${n.veranstaltung_id}`,
  };
}

/**
 * Wohin eine Nachricht im Web führt, samt Linktext. Mit veranstaltung_id zur
 * Veranstaltung, gleich welche Gruppe; sonst das Ziel der Gruppe, für eine
 * unbekannte Gruppe nirgends.
 */
export function notificationWebZiel(
  n: { gruppe: string | null; veranstaltung_id?: string | null },
): { href: string; text: string } | null {
  const ziel = notificationZiel(n);
  if (ziel) return { href: ziel.web, text: "Zur Veranstaltung" };
  const angaben = gruppenAngaben(n.gruppe);
  return angaben ? { ...angaben.web } : null;
}

/**
 * Der Titel, wie Liste, Mail und Push ihn zeigen. Betrifft die Nachricht eine
 * andere Person (sie geht an den Vertreter), steht deren Vorname davor:
 * „Lina: Du bist als Mitspieler eingetragen“. Fehlt der Vorname, der volle
 * Name (betrifft_name).
 */
export function benachrichtigungTitel(n: {
  titel: string;
  betrifft_name?: string | null;
  betrifft_vorname?: string | null;
}): string {
  const name = n.betrifft_vorname?.trim() || n.betrifft_name?.trim();
  return name ? `${name}: ${n.titel}` : n.titel;
}

/** Abstand in Kalendertagen (Berlin) von a nach b */
function tageZwischen(a: Date, b: Date): number {
  const tag = (d: Date) => Date.parse(berlinDay(d) + "T00:00:00Z");
  return Math.round((tag(b) - tag(a)) / 86_400_000);
}

/**
 * Nachrichten nach Tagen gruppiert (Berlin): Heute, Gestern, Diese Woche
 * (die letzten sieben Tage), Früher. Leere Gruppen fallen weg; die
 * Reihenfolge innerhalb bleibt, wie sie kam.
 */
export function groupNotifications<T extends { angelegt_am: string }>(
  list: readonly T[],
  now: Date = new Date(),
): { label: string; items: T[] }[] {
  const gruppen = [
    { label: "Heute", items: [] as T[] },
    { label: "Gestern", items: [] as T[] },
    { label: "Diese Woche", items: [] as T[] },
    { label: "Früher", items: [] as T[] },
  ];
  for (const n of list) {
    const tage = tageZwischen(new Date(n.angelegt_am), now);
    const i = tage <= 0 ? 0 : tage === 1 ? 1 : tage < 7 ? 2 : 3;
    gruppen[i]!.items.push(n);
  }
  return gruppen.filter((g) => g.items.length > 0);
}
