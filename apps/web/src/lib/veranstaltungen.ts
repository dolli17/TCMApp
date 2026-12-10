import type { MitgliedEvent, VerwaltungEvent } from "@tcm/core";

/**
 * Zeilen der Veranstaltungen, wie Seiten und Komponenten sie lesen.
 *
 * Früher mussten Enums und Stunden aus event_verwaltung und
 * events_fuer_mitglied erst benannt werden. veranstaltungen_uebersicht() und
 * veranstaltungen_fuer_mich() liefern sie schon richtig; der Kern sagt in
 * VerwaltungEvent und MitgliedEvent, welche Felder leer sein können. Die beiden
 * Hilfen bleiben, damit Startseite und Verwaltung sie weiter nutzen können.
 */

/** Eine Zeile aus veranstaltungen_uebersicht() (Verwaltung). */
export type EventZeile = VerwaltungEvent;

export function alsEvent(z: VerwaltungEvent): VerwaltungEvent {
  return z;
}

/** Eine Zeile aus veranstaltungen_fuer_mich(). */
export type MitgliedEventZeile = MitgliedEvent;

export function alsMitgliedEvent(z: MitgliedEvent): MitgliedEvent {
  return z;
}
