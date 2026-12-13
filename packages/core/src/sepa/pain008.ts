/**
 * pain.008 erzeugen
 *
 * Unterstuetzt zwei Fassungen, weil die deutsche Kreditwirtschaft gerade von
 * .02 auf .08 umstellt und beide je nach Bank noch akzeptiert werden. Welche
 * eure Bank beim Upload nimmt, steht in den Einstellungen unter
 * sepa.pain_version - falsch geraten heisst, die Datei wird ohne brauchbare
 * Meldung abgelehnt.
 *
 * Unterschiede zwischen den Versionen, die hier eine Rolle spielen:
 *   .02  Bankleitzahl-Element heisst BIC, Namen max. 70 Zeichen
 *   .08  heisst BICFI, sonst gleiche Struktur an den benutzten Stellen
 */

import { centsToAmountString, sumCents } from "../money";
import { normalizeIban } from "../iban";
import type { DirectDebitBatch, PainVersion } from "./types";
import { hasErrors, validateBatch } from "./validation";

/** XML-Sonderzeichen ersetzen. Umlaute schreibt sepaText vorher um. */
export function escapeXml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

/**
 * Feld auf die zulaessige Laenge kuerzen und Steuerzeichen entfernen.
 * Zeilenumbrueche in einem Namen wuerden die Datei ungueltig machen.
 */
function field(value: string, maxLength: number): string {
  const clean = value.replace(/[\r\n\t]+/g, " ").replace(/\s{2,}/g, " ").trim();
  return escapeXml(clean.slice(0, maxLength));
}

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

/** Ein Freitextfeld (Name, Verwendungszweck): erst umschreiben, dann kürzen. */
function textField(value: string, maxLength: number): string {
  return field(sepaText(value), maxLength);
}

function isoDate(value: string): string {
  return new Date(value).toISOString().slice(0, 10);
}

function isoDateTime(value: string): string {
  return new Date(value).toISOString().replace(/\.\d{3}Z$/, "Z");
}

export function painNamespace(version: PainVersion): string {
  return `urn:iso:std:iso:20022:tech:xsd:${version}`;
}

/**
 * Erzeugt die Lastschriftdatei.
 *
 * Bricht ab, wenn die Pruefung Fehler meldet - eine Datei mit einer falschen
 * IBAN darf gar nicht erst entstehen. Ob die Mandate gelten, hat die
 * Datenbank schon in einzug_datei_daten geprueft.
 *
 * Ohne BIC (bic undefined) schreibt sie den Zweig <Othr><Id>NOTPROVIDED</Id>,
 * nie NOTPROVIDED als BIC.
 */
export function buildPain008(
  batch: DirectDebitBatch,
  reference: Date = new Date(),
): string {
  const issues = validateBatch(batch, reference);
  if (hasErrors(issues)) {
    const texte = issues
      .filter((i) => i.severity === "error")
      .map((i) => `- ${i.debtorName ? `${i.debtorName}: ` : ""}${i.message}`)
      .join("\n");
    throw new Error(`Die Bankdatei kann nicht erzeugt werden:\n${texte}`);
  }

  const v = batch.painVersion;
  const bicTag = v === "pain.008.001.02" ? "BIC" : "BICFI";
  const nameMax = 70;

  const ctrlSum = centsToAmountString(sumCents(batch.items.map((i) => i.amountCents)));
  const anzahl = batch.items.length;

  // Ein Block fuer alle Lastschriften: Seit November 2016 darf auch die erste
  // Lastschrift eines Mandats RCUR sein, einen anderen Sequenztyp gibt es
  // nicht mehr (Teil 4, Abschnitt 2.2).
  const seqTyp = "RCUR";

  const transaktionen = batch.items
    .map((item) => {
      const dbtrAgt = item.debtorBic
        ? `        <DbtrAgt>\n          <FinInstnId>\n            <${bicTag}>${field(item.debtorBic, 11)}</${bicTag}>\n          </FinInstnId>\n        </DbtrAgt>\n`
        : `        <DbtrAgt>\n          <FinInstnId>\n            <Othr>\n              <Id>NOTPROVIDED</Id>\n            </Othr>\n          </FinInstnId>\n        </DbtrAgt>\n`;

      return (
        `      <DrctDbtTxInf>\n` +
        `        <PmtId>\n` +
        `          <EndToEndId>${field(item.endToEndId, 35)}</EndToEndId>\n` +
        `        </PmtId>\n` +
        `        <InstdAmt Ccy="EUR">${centsToAmountString(item.amountCents)}</InstdAmt>\n` +
        `        <DrctDbtTx>\n` +
        `          <MndtRltdInf>\n` +
        `            <MndtId>${field(item.mandate.reference, 35)}</MndtId>\n` +
        `            <DtOfSgntr>${isoDate(item.mandate.signedOn)}</DtOfSgntr>\n` +
        `            <AmdmntInd>false</AmdmntInd>\n` +
        `          </MndtRltdInf>\n` +
        `        </DrctDbtTx>\n` +
        dbtrAgt +
        `        <Dbtr>\n` +
        `          <Nm>${textField(item.debtorName, nameMax)}</Nm>\n` +
        `        </Dbtr>\n` +
        `        <DbtrAcct>\n` +
        `          <Id>\n` +
        `            <IBAN>${normalizeIban(item.debtorIban)}</IBAN>\n` +
        `          </Id>\n` +
        `        </DbtrAcct>\n` +
        `        <RmtInf>\n` +
        `          <Ustrd>${textField(item.remittanceInfo, 140)}</Ustrd>\n` +
        `        </RmtInf>\n` +
        `      </DrctDbtTxInf>\n`
      );
    })
    .join("");

  const cdtrAgt = batch.creditor.bic
    ? `      <CdtrAgt>\n        <FinInstnId>\n          <${bicTag}>${field(batch.creditor.bic, 11)}</${bicTag}>\n        </FinInstnId>\n      </CdtrAgt>\n`
    : `      <CdtrAgt>\n        <FinInstnId>\n          <Othr>\n            <Id>NOTPROVIDED</Id>\n          </Othr>\n        </FinInstnId>\n      </CdtrAgt>\n`;

  return (
    `<?xml version="1.0" encoding="UTF-8"?>\n` +
    `<Document xmlns="${painNamespace(v)}" ` +
    `xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">\n` +
    `  <CstmrDrctDbtInitn>\n` +
    `    <GrpHdr>\n` +
    `      <MsgId>${field(batch.messageId, 35)}</MsgId>\n` +
    `      <CreDtTm>${isoDateTime(batch.creationDateTime)}</CreDtTm>\n` +
    `      <NbOfTxs>${anzahl}</NbOfTxs>\n` +
    `      <CtrlSum>${ctrlSum}</CtrlSum>\n` +
    `      <InitgPty>\n` +
    `        <Nm>${textField(batch.creditor.name, nameMax)}</Nm>\n` +
    `      </InitgPty>\n` +
    `    </GrpHdr>\n` +
    `    <PmtInf>\n` +
    `      <PmtInfId>${field(batch.paymentInfoId, 35)}</PmtInfId>\n` +
    `      <PmtMtd>DD</PmtMtd>\n` +
    `      <BtchBookg>true</BtchBookg>\n` +
    `      <NbOfTxs>${anzahl}</NbOfTxs>\n` +
    `      <CtrlSum>${ctrlSum}</CtrlSum>\n` +
    `      <PmtTpInf>\n` +
    `        <SvcLvl>\n` +
    `          <Cd>SEPA</Cd>\n` +
    `        </SvcLvl>\n` +
    `        <LclInstrm>\n` +
    `          <Cd>CORE</Cd>\n` +
    `        </LclInstrm>\n` +
    `        <SeqTp>${seqTyp}</SeqTp>\n` +
    `      </PmtTpInf>\n` +
    `      <ReqdColltnDt>${isoDate(batch.collectionDate)}</ReqdColltnDt>\n` +
    `      <Cdtr>\n` +
    `        <Nm>${textField(batch.creditor.name, nameMax)}</Nm>\n` +
    `      </Cdtr>\n` +
    `      <CdtrAcct>\n` +
    `        <Id>\n` +
    `          <IBAN>${normalizeIban(batch.creditor.iban)}</IBAN>\n` +
    `        </Id>\n` +
    `      </CdtrAcct>\n` +
    cdtrAgt +
    `      <ChrgBr>SLEV</ChrgBr>\n` +
    `      <CdtrSchmeId>\n` +
    `        <Id>\n` +
    `          <PrvtId>\n` +
    `            <Othr>\n` +
    `              <Id>${field(batch.creditor.creditorId, 35)}</Id>\n` +
    `              <SchmeNm>\n` +
    `                <Prtry>SEPA</Prtry>\n` +
    `              </SchmeNm>\n` +
    `            </Othr>\n` +
    `          </PrvtId>\n` +
    `        </Id>\n` +
    `      </CdtrSchmeId>\n` +
    transaktionen +
    `    </PmtInf>\n` +
    `  </CstmrDrctDbtInitn>\n` +
    `</Document>\n`
  );
}

/**
 * Summe und Zahl der Lastschriften der Datei, fuer
 * einzug_datei_vermerken(p_einzug, p_pfad, p_summe_cent, p_anzahl). Die
 * Datenbank vergleicht sie mit dem Einzug und weist eine Datei ab, die nicht
 * passt.
 */
export function dateiSummen(batch: DirectDebitBatch): { summe_cent: number; anzahl: number } {
  return { summe_cent: sumCents(batch.items.map((i) => i.amountCents)), anzahl: batch.items.length };
}

/** Dateiname nach dem Muster TCM-Lastschrift-2026-01-15.xml */
export function pain008Filename(batch: DirectDebitBatch): string {
  return `TCM-Lastschrift-${isoDate(batch.collectionDate)}.xml`;
}

/**
 * Ablageort der Datei im Bucket sepa: `<Lauf>/<Versuch>/<Dateiname>`.
 *
 * Je Versuch ein eigener Ordner (B7). Der Bucket kennt bewusst kein
 * Überschreiben, eine abgelegte Datei ist ein Beleg. Scheitert nach dem
 * Ablegen etwas, etwa das Abhaken des Laufs, lief ein zweiter Versuch unter
 * demselben Pfad sonst für immer gegen das fehlende Änderungsrecht. Welche
 * Datei gilt, steht danach in einzuege.datei_pfad (einzug_datei_vermerken).
 */
export function lastschriftPfad(batchId: string, dateiname: string, versuch: string): string {
  return `${batchId}/${versuch}/${dateiname}`;
}
