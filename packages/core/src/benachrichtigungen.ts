/**
 * Benachrichtigungen: Symbol, Ziel und Gruppierung nach Tagen
 *
 * Aus home.ts hierher gezogen (Umbau Phase 2, Paket 0), inhaltlich
 * unveraendert bis auf den entfallenen Mannschafts-Zweig. Die neuen Arten und
 * Felder zieht Paket 3 nach. Gerechnet wird in Europe/Berlin, wie ueberall.
 */

import { berlinDay } from "./home";

/** Abstand in Kalendertagen (Berlin) von a nach b */
function tageZwischen(a: Date, b: Date): number {
  const tag = (d: Date) => Date.parse(berlinDay(d) + "T00:00:00Z");
  return Math.round((tag(b) - tag(a)) / 86_400_000);
}

/** Welches Symbol eine Nachricht bekommt, nach ihrer Art (notifications.kind). */
export type NotificationSymbol = "platz" | "storno" | "geld" | "person" | "glocke";

export function notificationSymbol(kind: string): NotificationSymbol {
  if (kind === "booking_cancelled" || kind === "booking_displaced" || kind === "booking_removed") return "storno";
  if (kind === "event_cancelled") return "storno";
  if (kind.startsWith("booking_") || kind === "player_left") return "platz";
  if (kind.startsWith("charge_")) return "geld";
  if (kind.startsWith("application_") || kind.startsWith("team_")) return "person";
  return "glocke";
}

/**
 * Wohin eine Nachricht fuehrt: zur Veranstaltung, wenn sie eine nennt
 * (notifications.event_id), sonst nirgends. Die Pfade unterscheiden sich
 * zwischen Web und App, weil die App die Liste als Reiter und das Detail
 * als eigenen Bildschirm hat.
 */
export function notificationZiel(
  n: { event_id?: string | null },
): { web: string; app: string } | null {
  if (!n.event_id) return null;
  return {
    web: `/verein/veranstaltungen/${n.event_id}`,
    app: `/verein/veranstaltung/${n.event_id}`,
  };
}

/**
 * Wohin eine Nachricht im Web fuehrt, samt Linktext. Wie notificationZiel,
 * nur mit dem Pfad des Webs. notificationZiel bleibt unveraendert, weil die
 * nativen Apps den App-Pfad daraus portiert haben (Startseite.notificationZiel).
 */
export function notificationWebZiel(
  n: { kind?: string | null; event_id?: string | null },
): { href: string; text: string } | null {
  const ziel = notificationZiel(n);
  return ziel ? { href: ziel.web, text: "Zur Veranstaltung" } : null;
}

/**
 * Nachrichten nach Tagen gruppiert (Berlin): Heute, Gestern, Diese Woche
 * (die letzten sieben Tage), Frueher. Leere Gruppen fallen weg; die
 * Reihenfolge innerhalb bleibt, wie sie kam (neueste zuerst).
 */
export function groupNotifications<T extends { created_at: string }>(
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
    const tage = tageZwischen(new Date(n.created_at), now);
    const i = tage <= 0 ? 0 : tage === 1 ? 1 : tage < 7 ? 2 : 3;
    gruppen[i]!.items.push(n);
  }
  return gruppen.filter((g) => g.items.length > 0);
}
