import type { Forderungsstand } from "@tcm/core";

/**
 * Die Stände einer Forderung in der Reihenfolge der Auswahl (ForderungsTabelle,
 * Filter der Seite Finanzen).
 *
 * Liegt nicht in der Client-Komponente: Eine Server-Komponente bekommt aus
 * einem Modul mit "use client" nur Verweise auf Komponenten, keine Werte.
 */
export const STAENDE: readonly Forderungsstand[] = [
  "offen", "angekuendigt", "im_einzug", "ruecklaeufer", "zur_klaerung", "bezahlt", "erlassen", "storniert",
];
