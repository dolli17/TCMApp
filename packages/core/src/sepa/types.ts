/**
 * SEPA-Basislastschrift (CORE)
 *
 * Begriffe, die im Code auftauchen und leicht zu verwechseln sind:
 *
 * - Glaeubiger-ID (Creditor Identifier): identifiziert den Verein, wird bei der
 *   Bundesbank beantragt und gilt dauerhaft. Aendert sie sich, verlieren alle
 *   Mandate ihre Gueltigkeit - deshalb wird sie beim Umzug in
 *   die App unveraendert uebernommen.
 * - Mandatsreferenz: vergibt der Verein selbst, muss zusammen mit der
 *   Glaeubiger-ID eindeutig sein.
 * - Mandatsdatum: Tag der Unterschrift. Wird bei jedem Einzug mitgeschickt.
 * - Sequenztyp: Seit November 2016 darf auch die erste Lastschrift eines
 *   Mandats als RCUR eingereicht werden. Die Datei kennt nur RCUR (Teil 4,
 *   Abschnitt 2.2); ein Feld dafuer gibt es nicht mehr.
 *
 * Ob ein Mandat fuer den Einzug gilt (Stand, Verfall nach 36 Monaten, Datum
 * vor dem Einzugstag), prueft die Datenbank in einzug_datei_daten und
 * einzug_eingereicht. Der Kern prueft nur die Form der Datei.
 *
 * Die Typen hier sind die eigene Form des Kerns fuer buildPain008, keine
 * Zeilen der Datenbank. Aus der Antwort von einzug_datei_daten macht sie
 * einzugDateiLesen (einzug.ts).
 */

export type PainVersion = "pain.008.001.02" | "pain.008.001.08";

export interface Creditor {
  /** Name, wie er auf dem Kontoauszug des Mitglieds erscheint. */
  name: string;
  /** Glaeubiger-ID, z.B. DE98ZZZ09999999999 */
  creditorId: string;
  iban: string;
  bic?: string | undefined;
}

export interface Mandate {
  reference: string;
  /** Tag der Unterschrift, ISO-Datum. */
  signedOn: string;
}

export interface DebtorItem {
  /** Kennung der Lastschrift (lastschriften.kennung), landet als EndToEndId in der Datei. */
  endToEndId: string;
  debtorName: string;
  debtorIban: string;
  debtorBic?: string | undefined;
  amountCents: number;
  /** Erscheint als Verwendungszweck auf dem Kontoauszug. */
  remittanceInfo: string;
  mandate: Mandate;
}

export interface DirectDebitBatch {
  messageId: string;
  paymentInfoId: string;
  /** Faelligkeitstag. Muss die Vorlauffrist der Bank einhalten. */
  collectionDate: string;
  creationDateTime: string;
  creditor: Creditor;
  painVersion: PainVersion;
  items: DebtorItem[];
}

export interface ValidationIssue {
  endToEndId: string | null;
  debtorName: string | null;
  severity: "error" | "warning";
  message: string;
}
