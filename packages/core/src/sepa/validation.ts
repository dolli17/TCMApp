/**
 * Pruefungen vor dem Erzeugen einer Bankdatei
 *
 * Was hier durchrutscht, faellt spaetestens der Bank auf - dann aber als
 * abgelehnte Sammeleinreichung, oft ohne brauchbare Fehlermeldung und mit
 * Gebuehren. Deshalb wird lieber hier abgebrochen.
 *
 * Geprueft wird nur die Form der Datei: IBAN, Betrag, Laengen und erlaubte
 * Zeichen, Glaeubiger-ID, Einzugstag, doppelte Kennungen. Ob ein Mandat gilt
 * (Stand, Verfall, Datum), prueft die Datenbank in einzug_datei_daten und
 * einzug_eingereicht (Teil 11, Abschnitt 5.3).
 */

import { isValidIban, normalizeIban } from "../iban";
import type { DirectDebitBatch, DebtorItem, ValidationIssue } from "./types";
import { sepaText } from "./zeichensatz";

/** Zeichen, die eine Kennung in der Datei haben darf (SEPA-Grundzeichensatz ohne Leerzeichen). */
const KENNUNG = /^[A-Za-z0-9/\-?:().,'+]+$/;

/**
 * Zeichen einer Mandatsreferenz: derselbe Zeichensatz, dazu Leerzeichen.
 * SEPA erlaubt sie, die Datenbank prueft nur die Laenge, und eine von Hand
 * erfasste oder importierte Referenz wie "TCM 2019 017" soll die Bankdatei
 * nicht blockieren (Entscheidung Lucas, PR #233).
 */
const MANDATSREFERENZ = /^[A-Za-z0-9/\-?:().,'+ ]+$/;

export function validateBatch(
  batch: DirectDebitBatch,
  reference: Date = new Date(),
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];

  const add = (
    severity: ValidationIssue["severity"],
    message: string,
    item?: DebtorItem,
  ) =>
    issues.push({
      endToEndId: item?.endToEndId ?? null,
      debtorName: item?.debtorName ?? null,
      severity,
      message,
    });

  // --- Glaeubiger ---
  if (!batch.creditor.creditorId?.trim()) {
    add(
      "error",
      "Die Gläubiger-Identifikationsnummer fehlt. Sie steht im bisherigen " +
        "Vereinsprogramm eBuSy und muss unverändert übernommen werden, damit " +
        "die bestehenden Mandate gültig bleiben.",
    );
  } else if (!/^[A-Z]{2}\d{2}[A-Z0-9]{3}[A-Z0-9]{1,28}$/.test(
    batch.creditor.creditorId.replace(/\s/g, "").toUpperCase(),
  )) {
    add("error", `Die Gläubiger-ID „${batch.creditor.creditorId}“ hat kein gültiges Format.`);
  }

  if (!batch.creditor.name?.trim()) {
    add("error", "Der Name des Zahlungsempfängers fehlt.");
  }

  if (!isValidIban(batch.creditor.iban)) {
    add("error", "Die IBAN des Vereinskontos ist ungültig.");
  }

  // --- Kopf ---
  for (const [was, wert] of [["Nachrichtenkennung", batch.messageId], ["Kennung des Zahlungsblocks", batch.paymentInfoId]] as const) {
    if (!wert?.trim()) add("error", `Die ${was} fehlt.`);
    else if (wert.length > 35) add("error", `Die ${was} „${wert}“ ist länger als 35 Zeichen.`);
    else if (!KENNUNG.test(wert)) add("error", `Die ${was} „${wert}“ enthält Zeichen, die die Bank nicht annimmt.`);
  }

  // --- Einzugstag ---
  const faellig = new Date(batch.collectionDate);
  if (Number.isNaN(faellig.getTime())) {
    add("error", "Der Abbuchungstag ist ungültig.");
  } else if (faellig < startOfDay(reference)) {
    add("error", "Der Abbuchungstag liegt in der Vergangenheit.");
  }

  // --- Lastschriften ---
  if (batch.items.length === 0) {
    add("error", "Der Einzug enthält keine Lastschrift.");
  }

  const kennungen = new Set<string>();
  const referenzen = new Set<string>();
  for (const item of batch.items) {
    if (item.amountCents <= 0) {
      add("error", "Der Betrag muss größer als null sein.", item);
    }
    if (!Number.isInteger(item.amountCents)) {
      add("error", "Der Betrag muss ganzzahlig in Cent vorliegen.", item);
    }
    if (!isValidIban(item.debtorIban)) {
      add("error", `Die IBAN von ${item.debtorName} ist ungültig.`, item);
    }
    // Gemessen wird, was in der Datei steht: Zeichen außerhalb des
    // SEPA-Zeichensatzes fallen dort weg (etwa Ø, Ł, kyrillisch).
    if (!item.debtorName?.trim()) {
      add("error", "Der Name des Kontoinhabers fehlt.", item);
    } else if (!sepaText(item.debtorName)) {
      add("error", `Der Kontoinhaber „${item.debtorName}“ enthält keine Zeichen, die die Bank annimmt.`, item);
    }

    const referenz = item.mandate.reference?.trim() ?? "";
    if (!referenz) {
      add("error", "Die Mandatsreferenz fehlt.", item);
    } else if (referenz.length > 35) {
      add("error", `Die Mandatsreferenz „${referenz}“ ist länger als 35 Zeichen.`, item);
    } else if (!MANDATSREFERENZ.test(referenz)) {
      add("error", `Die Mandatsreferenz „${referenz}“ enthält Zeichen, die die Bank nicht annimmt.`, item);
    }
    if (Number.isNaN(new Date(item.mandate.signedOn).getTime())) {
      add("error", `Das Datum des Mandats von ${item.debtorName} ist ungültig.`, item);
    }

    // Doppelte Mandatsreferenz in einer Datei: die Bank kann Rueckgaben dann
    // nicht eindeutig zuordnen.
    const ref = referenz.toUpperCase();
    if (ref && referenzen.has(ref)) {
      add("error", `Die Mandatsreferenz „${item.mandate.reference}“ kommt mehrfach vor.`, item);
    }
    referenzen.add(ref);

    // Eine zu lange Kennung wuerde beim Schreiben gekuerzt - und zwar am Ende,
    // wo das Unterscheidende steht. Aus 300 Lastschriften wuerden 300 mit
    // derselben Kennung, ohne dass es jemandem auffiele. Deshalb ein Fehler
    // und keine Warnung.
    if (!item.endToEndId.trim()) {
      add("error", "Die Kennung fehlt.", item);
    } else if (item.endToEndId.length > 35) {
      add(
        "error",
        `Die Kennung „${item.endToEndId}“ ist ${item.endToEndId.length} Zeichen lang. ` +
          "Erlaubt sind 35; längere würden gekürzt und damit mehrdeutig.",
        item,
      );
    } else if (!KENNUNG.test(item.endToEndId)) {
      add("error", `Die Kennung „${item.endToEndId}“ enthält Zeichen, die die Bank nicht annimmt.`, item);
    }
    if (item.endToEndId.trim() && kennungen.has(item.endToEndId)) {
      add("error", `Die Kennung „${item.endToEndId}“ kommt mehrfach vor.`, item);
    }
    kennungen.add(item.endToEndId);

    if (item.remittanceInfo.length > 140) {
      add("warning", "Der Verwendungszweck wird auf 140 Zeichen gekürzt.", item);
    }
    if (normalizeIban(item.debtorIban) === normalizeIban(batch.creditor.iban)) {
      add("warning", "Der Zahlungspflichtige hat dieselbe IBAN wie der Verein.", item);
    }
  }

  return issues;
}

export function hasErrors(issues: readonly ValidationIssue[]): boolean {
  return issues.some((i) => i.severity === "error");
}

function startOfDay(d: Date): Date {
  const x = new Date(d);
  x.setHours(0, 0, 0, 0);
  return x;
}
