import type { ChargeKind } from "./sepa/types";

/**
 * Forderungsarten - eine Quelle fuer alle Oberflaechen.
 *
 * Vorher lagen die Bezeichnungen in vier Kopien (Web und App, Verwaltung und
 * Konto) und wichen voneinander ab ("Beitrag" hier, "Mitgliedsbeitrag" dort).
 * In der Kasse war die Art nur im Detailblatt zu sehen; jetzt steht sie als
 * Marke an jeder Forderung und jeder Lastschrift.
 */

/** Reihenfolge wie im Vereinsjahr: was am meisten Geld bewegt, zuerst. */
export const CHARGE_KINDS: readonly ChargeKind[] = [
  "fee", "drinks", "work_duty", "event", "guest", "deposit", "misc",
];

export const CHARGE_KIND_LABEL: Record<ChargeKind, string> = {
  fee: "Beitrag",
  drinks: "Getränke",
  work_duty: "Arbeitsdienst",
  event: "Veranstaltung",
  guest: "Gastgebühr",
  deposit: "Pfand",
  misc: "Sonstiges",
};

/**
 * Farbe der Marke. Die Palette hat fuer kleine Marken Blau, Gold und Grau:
 * die beiden grossen Posten des Jahres bekommen eine eigene Farbe, der Rest
 * unterscheidet sich ueber den Text.
 */
export type ChargeKindTon = "blau" | "gold" | "grau";

export const CHARGE_KIND_TON: Record<ChargeKind, ChargeKindTon> = {
  fee: "blau",
  drinks: "gold",
  work_duty: "grau",
  event: "grau",
  guest: "grau",
  deposit: "grau",
  misc: "grau",
};

/** Arten in Vereinsreihenfolge, unbekannte Werte fallen heraus. */
export function sortChargeKinds(kinds: readonly string[] | null | undefined): ChargeKind[] {
  const vorhanden = new Set(kinds ?? []);
  return CHARGE_KINDS.filter((k) => vorhanden.has(k));
}

/**
 * Kurztext fuer eine Auswahl von Arten, etwa im Namen eines Laufs:
 * null oder alle Arten = "alle Arten".
 */
export function chargeKindsText(kinds: readonly string[] | null | undefined): string {
  const sortiert = sortChargeKinds(kinds);
  if (!kinds || sortiert.length === 0 || sortiert.length === CHARGE_KINDS.length) {
    return "alle Arten";
  }
  return sortiert.map((k) => CHARGE_KIND_LABEL[k]).join(", ");
}

/**
 * Vorschlag fuer den Namen eines Lastschriftlaufs.
 *
 * Frueher stand dort der Platzhalter "Beitragslauf 2027" - obwohl ein Lauf
 * alle angekuendigten Arten einzieht. Der Name sagt jetzt, wann und was.
 */
export function debitBatchTitle(
  collectionDate: string,
  kinds?: readonly string[] | null,
): string {
  const [jahr, monat, tag] = collectionDate.split("-");
  const datum = jahr && monat && tag ? `${tag}.${monat}.${jahr}` : collectionDate;
  const arten = chargeKindsText(kinds);
  return arten === "alle Arten" ? `Lastschrift ${datum}` : `Lastschrift ${datum} · ${arten}`;
}

/**
 * Stand einer Forderung, wie ihn die Datenbank fuehrt (`charge_status`).
 */
export type ChargeStatus = "open" | "notified" | "submitted" | "settled" | "returned" | "waived";

/**
 * Die Filter-Chips im Reiter Forderungen (TCM-71). Sie fassen die Staende
 * so zusammen, wie der Vorstand fragt: Wer schuldet noch? Was steckt im
 * Einzug? Was ist zurueckgekommen? Was ist erledigt?
 *
 * „Angekuendigt" ist fuer den Vorstand noch offen; erlassene Forderungen
 * haben keinen eigenen Chip und stehen nur unter „Alle".
 */
export type ForderungChip = "offen" | "einzug" | "ruecklaeufer" | "bezahlt";

export const FORDERUNG_CHIPS: readonly { wert: ForderungChip; label: string; status: readonly ChargeStatus[] }[] = [
  { wert: "offen", label: "Offen", status: ["open", "notified"] },
  { wert: "einzug", label: "Im Einzug", status: ["submitted"] },
  { wert: "ruecklaeufer", label: "Rückläufer", status: ["returned"] },
  { wert: "bezahlt", label: "Bezahlt", status: ["settled"] },
];

/** Der Chip, unter dem eine Forderung steht; erlassene stehen nur unter „Alle". */
export function forderungChip(status: string): ForderungChip | null {
  return FORDERUNG_CHIPS.find((c) => (c.status as readonly string[]).includes(status))?.wert ?? null;
}

/** Die Staende der Datenbank hinter einem Chip. */
export function forderungChipStatus(chip: ForderungChip): readonly ChargeStatus[] {
  return FORDERUNG_CHIPS.find((c) => c.wert === chip)!.status;
}

/**
 * Liest `?stand=` aus der Adresse. Neue Werte sind die Chips; die alten
 * Werte (`open`, `returned`, …) aus Lesezeichen und Links leiten um.
 * Unbekanntes zeigt alle.
 */
export function forderungStandAusAdresse(
  wert: string | null | undefined,
): { stand: ForderungChip | null; umleiten: boolean } {
  if (!wert) return { stand: null, umleiten: false };
  if (FORDERUNG_CHIPS.some((c) => c.wert === wert)) return { stand: wert as ForderungChip, umleiten: false };
  // Schreibweise aus dem Ticket und mit Umlaut
  if (wert === "rückläufer" || wert === "rueckläufer") return { stand: "ruecklaeufer", umleiten: true };
  const chip = forderungChip(wert);
  return chip ? { stand: chip, umleiten: true } : { stand: null, umleiten: false };
}

/**
 * Marke einer Forderung in der Liste: Text nach docs/begriffe.md, Ton nach
 * TCM-71 (offen gold, im Einzug blau, Ruecklaeufer rot, bezahlt gruen).
 */
export const FORDERUNG_MARKE: Record<ChargeStatus, { text: string; ton: "gold" | "blau" | "rot" | "gruen" | "grau" }> = {
  open: { text: "offen", ton: "gold" },
  notified: { text: "offen", ton: "gold" },
  submitted: { text: "im Einzug", ton: "blau" },
  returned: { text: "Rückläufer", ton: "rot" },
  settled: { text: "bezahlt", ton: "gruen" },
  waived: { text: "erlassen", ton: "grau" },
};
