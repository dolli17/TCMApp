import type { Json } from "@tcm/core";

/**
 * Werte aus der Tabelle einstellungen für die Finanzen. Es gibt keine RPC,
 * die Einstellungen liest; die Tabelle ist für die Verwaltung lesbar (RLS).
 * Gepflegt werden sie unter Einstellungen › Lastschrift.
 */

/**
 * Die Gläubigerdaten (private.glaeubiger_vollstaendig): Ohne Name und
 * Gläubiger-ID lässt sich kein Einzug ankündigen (einzug_vorbereiten), ohne
 * die IBAN keine Bankdatei erzeugen (einzug_datei_daten).
 */
export const GLAEUBIGER_PFLICHT = [
  { schluessel: "sepa.glaeubiger_name", text: "der Name des Vereins", schon_zum_ankuendigen: true },
  { schluessel: "sepa.glaeubiger_id", text: "die Gläubiger-Identifikationsnummer", schon_zum_ankuendigen: true },
  { schluessel: "sepa.glaeubiger_iban", text: "die IBAN des Vereinskontos", schon_zum_ankuendigen: false },
] as const;

/** Der Satz zu fehlenden Gläubigerdaten, je nachdem, was fehlt. */
export function glaeubigerHinweis(fehlend: readonly (typeof GLAEUBIGER_PFLICHT)[number][]): string {
  const was = fehlend.map((f) => f.text).join(" und ");
  return fehlend.some((f) => f.schon_zum_ankuendigen)
    ? `Es fehlt noch ${was}. Ohne diese Angabe lässt sich kein Einzug ankündigen.`
    : `Es fehlt noch ${was}. Ankündigen geht, aber ohne diese Angabe lässt sich keine Bankdatei erzeugen.`;
}

/** Eine Zahl aus den Einstellungen; Fehlendes oder Unsinn ergibt die Vorgabe. */
export function einstellungZahl(zeilen: readonly { schluessel: string; wert: Json }[], schluessel: string, vorgabe: number): number {
  const n = Number(einstellungText(zeilen, schluessel));
  return einstellungText(zeilen, schluessel) !== "" && Number.isFinite(n) ? n : vorgabe;
}

/** Der Wert als Text: ein JSON-Text ohne Anführungszeichen, null und Fehlendes leer. */
export function einstellungText(zeilen: readonly { schluessel: string; wert: Json }[], schluessel: string): string {
  const wert = zeilen.find((z) => z.schluessel === schluessel)?.wert;
  if (wert === null || wert === undefined) return "";
  return typeof wert === "string" ? wert.trim() : String(wert);
}
