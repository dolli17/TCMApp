/**
 * Der SEPA-Grundzeichensatz (B27). Eigene Datei, damit Bankdatei (pain008)
 * und Prüfung (validation) denselben Text sehen.
 */

const UMLAUTE: Record<string, string> = {
  Ä: "Ae", Ö: "Oe", Ü: "Ue", ä: "ae", ö: "oe", ü: "ue", ß: "ss",
};

/** Zeichen mit naheliegendem Ersatz im SEPA-Zeichensatz. */
const ERSATZ: Record<string, string> = {
  "&": "+", '"': "'", "–": "-", "—": "-", "_": "-", "€": "EUR",
};

/**
 * Text in den SEPA-Grundzeichensatz bringen (B27): a-z A-Z 0-9 / - ? : ( ) . , ' +
 * und Leerzeichen. Umlaute und ß werden umgeschrieben, Akzente fallen weg,
 * alles andere wird zum Leerzeichen. Banken weisen Dateien mit anderen
 * Zeichen ab oder verstümmeln sie.
 */
export function sepaText(value: string): string {
  return value
    .replace(/[ÄÖÜäöüß]/g, (z) => UMLAUTE[z]!)
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[&"–—_€]/g, (z) => ERSATZ[z]!)
    .replace(/[^a-zA-Z0-9/\-?:().,'+ ]/g, " ")
    .replace(/\s{2,}/g, " ")
    .trim();
}
