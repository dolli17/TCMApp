import type { Json } from "@tcm/core";

/**
 * Werte aus der Tabelle einstellungen für die Finanzen. Es gibt keine RPC,
 * die Einstellungen liest; die Tabelle ist für die Verwaltung lesbar (RLS).
 * Gepflegt werden sie unter Einstellungen › Lastschrift.
 */

/** Ohne diese Angaben lässt sich keine Bankdatei erzeugen (einzug_datei_daten). */
export const GLAEUBIGER_PFLICHT = [
  { schluessel: "sepa.glaeubiger_name", text: "der Name des Vereins" },
  { schluessel: "sepa.glaeubiger_id", text: "die Gläubiger-Identifikationsnummer" },
  { schluessel: "sepa.glaeubiger_iban", text: "die IBAN des Vereinskontos" },
] as const;

/** Der Wert als Text: ein JSON-Text ohne Anführungszeichen, null und Fehlendes leer. */
export function einstellungText(zeilen: readonly { schluessel: string; wert: Json }[], schluessel: string): string {
  const wert = zeilen.find((z) => z.schluessel === schluessel)?.wert;
  if (wert === null || wert === undefined) return "";
  return typeof wert === "string" ? wert.trim() : String(wert);
}
