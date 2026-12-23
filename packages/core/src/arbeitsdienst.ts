/**
 * Arbeitsdienst im Konto (Teil 7)
 *
 * Die Datenbank rechnet Soll, Ist und Betrag: mein_arbeitsdienst(p_jahr)
 * liefert eine Zeile je Jahr (vor der Abrechnung gerechnet, danach aus
 * arbeitsdienst_abrechnungen), meine_arbeitsstunden(p_jahr) die einzelnen
 * Eintraege. Beide lesen die angemeldete Person. Der Kern beschriftet nur.
 */

import { formatCents } from "./money";
import type { MitNull, RpcZeile } from "./rpc-zeilen";
import { stundenText } from "./veranstaltungen";

/** Zeile von mein_arbeitsdienst(p_jahr). forderung_id gibt es erst mit der Abrechnung. */
export type ArbeitsdienstZeile = MitNull<RpcZeile<"mein_arbeitsdienst">, "forderung_id">;

/** Zeile von meine_arbeitsstunden(p_jahr). */
export type ArbeitsstundenZeile = MitNull<RpcZeile<"meine_arbeitsstunden">, "beschreibung" | "veranstaltung_id">;

/**
 * Zeile von arbeitsstunden_verwaltung(p_person, p_jahr) (Teil 21, S10): die
 * Einträge einer Person für die Verwaltung, mit dem Namen dessen, der sie
 * eingetragen hat.
 */
export type ArbeitsstundenVerwaltungZeile = MitNull<
  RpcZeile<"arbeitsstunden_verwaltung">, "beschreibung" | "veranstaltung_id" | "eingetragen_von"
>;

/** "1 Stunde", "2 Stunden", "1,5 Stunden". */
export function stundenAnzahl(h: number): string {
  return h === 1 ? "1 Stunde" : `${stundenText(h)} Stunden`;
}

export type ArbeitsdienstFall = "kein_soll" | "erfuellt" | "fehlt" | "abgerechnet";

export interface ArbeitsdienstText {
  fall: ArbeitsdienstFall;
  /** Kurzzeile fuer das Konto. */
  kurz: string;
  /** Ein Satz dazu. */
  satz: string;
}

/**
 * Kurzzeile und Satz fuer den Arbeitsdienst eines Jahres:
 *
 *   abgerechnet  das Jahr ist abgerechnet, mit oder ohne Betrag
 *   kein_soll    fuer die Person ist kein Arbeitsdienst vorgesehen
 *   erfuellt     Ist erreicht das Soll
 *   fehlt        Stunden fehlen, mit dem Betrag, der dafuer anfiele
 */
export function arbeitsdienstText(
  zeile: Pick<ArbeitsdienstZeile, "jahr" | "soll" | "ist" | "fehlend" | "betrag_cent" | "abgerechnet">,
): ArbeitsdienstText {
  const { jahr, soll, ist, fehlend, betrag_cent: betrag } = zeile;
  const stand = `${stundenText(ist)} von ${stundenAnzahl(soll)}`;
  if (zeile.abgerechnet) {
    if (fehlend > 0 && !betrag) {
      return { fall: "abgerechnet", kurz: `${stand} · abgerechnet`, satz: `Der Arbeitsdienst für ${jahr} ist abgerechnet. Es wurde kein Ersatzbetrag berechnet.` };
    }
    return {
      fall: "abgerechnet",
      kurz: `${stand} · abgerechnet`,
      satz: betrag > 0
        ? `Der Arbeitsdienst für ${jahr} ist abgerechnet: ${stundenAnzahl(fehlend)} ${fehlend === 1 ? "fehlte" : "fehlten"}, `
          + `dafür wurden ${formatCents(betrag)} berechnet.`
        : `Der Arbeitsdienst für ${jahr} ist abgerechnet, es fehlte keine Stunde.`,
    };
  }
  if (soll <= 0) {
    return {
      fall: "kein_soll",
      kurz: "Kein Arbeitsdienst",
      satz: ist > 0
        ? `Für ${jahr} ist für dich kein Arbeitsdienst vorgesehen. Eingetragen sind trotzdem ${stundenAnzahl(ist)}, danke!`
        : `Für ${jahr} ist für dich kein Arbeitsdienst vorgesehen.`,
    };
  }
  if (fehlend <= 0) {
    return {
      fall: "erfuellt",
      kurz: `${stand} · erfüllt`,
      satz: `Du hast deinen Arbeitsdienst für ${jahr} erfüllt.`,
    };
  }
  if (!betrag) {
    const satz = fehlend === 1 ? `Für ${jahr} fehlt noch 1 Stunde.` : `Für ${jahr} fehlen noch ${stundenAnzahl(fehlend)}.`;
    return { fall: "fehlt", kurz: stand, satz };
  }
  return {
    fall: "fehlt",
    kurz: stand,
    satz: fehlend === 1
      ? `Für ${jahr} fehlt noch 1 Stunde. Bleibt sie offen, berechnet der Verein dafür ${formatCents(betrag)}.`
      : `Für ${jahr} fehlen noch ${stundenAnzahl(fehlend)}. Bleiben sie offen, berechnet der Verein dafür ${formatCents(betrag)}.`,
  };
}
