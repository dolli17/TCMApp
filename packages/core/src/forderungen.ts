import type { Enums } from "./client";

/**
 * Werte des Geldwegs und ihre Beschriftungen - eine Quelle fuer alle
 * Oberflaechen (Teil 11, Abschnitt 2).
 *
 * Die Schluessel heissen wie in der Datenbank (Regel 2): die Enums aus
 * database.types.ts und die Staende, die private.forderung_stand berechnet.
 * Bezeichnung und Ton stehen je Wert in einem Record; der Ton ist die Farbe
 * der Marke.
 *
 * Meldet die Datenbank einen Stand in Worten ("Das geht im Stand
 * Angekuendigt nicht.", private.einzugsstand_wort), steht hier dasselbe Wort.
 */

/** Art einer Forderung (Enum forderungsart). */
export type Forderungsart = Enums<"forderungsart">;

/** Farbe einer kleinen Marke. */
export type GeldTon = "blau" | "gold" | "grau" | "gruen" | "gelb" | "rot";

/** Bezeichnung und Ton eines Werts. */
export interface Beschriftung {
  bezeichnung: string;
  ton: GeldTon;
}

/** Reihenfolge wie im Enum forderungsart. */
export const CHARGE_KINDS: readonly Forderungsart[] = [
  "beitrag", "schluesselpfand", "getraenke", "gastgebuehr", "veranstaltung", "arbeitsdienst", "bankgebuehr", "sonstiges",
];

export const CHARGE_KIND_LABEL: Record<Forderungsart, string> = {
  beitrag: "Beitrag",
  schluesselpfand: "Pfand",
  getraenke: "Getränke",
  gastgebuehr: "Gastgebühr",
  veranstaltung: "Veranstaltung",
  arbeitsdienst: "Arbeitsdienst",
  bankgebuehr: "Bankgebühr",
  sonstiges: "Sonstiges",
};

/**
 * Farbe der Marke. Die beiden grossen Posten des Jahres bekommen eine eigene
 * Farbe, der Rest unterscheidet sich ueber den Text.
 */
export type ChargeKindTon = "blau" | "gold" | "grau";

export const CHARGE_KIND_TON: Record<Forderungsart, ChargeKindTon> = {
  beitrag: "blau",
  schluesselpfand: "grau",
  getraenke: "gold",
  gastgebuehr: "grau",
  veranstaltung: "grau",
  arbeitsdienst: "grau",
  bankgebuehr: "grau",
  sonstiges: "grau",
};

/** Arten in der Reihenfolge des Enums, unbekannte Werte fallen heraus. */
export function sortChargeKinds(kinds: readonly string[] | null | undefined): Forderungsart[] {
  const vorhanden = new Set(kinds ?? []);
  return CHARGE_KINDS.filter((k) => vorhanden.has(k));
}

/**
 * Kurztext fuer eine Auswahl von Arten, etwa an einem Einzug, der nur
 * bestimmte Arten einzieht (einzuege.arten): null, leer oder alle Arten =
 * "alle Arten".
 */
export function chargeKindsText(kinds: readonly string[] | null | undefined): string {
  const sortiert = sortChargeKinds(kinds);
  if (!kinds || sortiert.length === 0 || sortiert.length === CHARGE_KINDS.length) {
    return "alle Arten";
  }
  return sortiert.map((k) => CHARGE_KIND_LABEL[k]).join(", ");
}

/**
 * Stand einer Forderung, berechnet in private.forderung_stand (Teil 4,
 * Abschnitt 3). Die Liste der Werte kommt aus dieser Funktion; der Test liest
 * sie aus der Migration.
 */
export type Forderungsstand =
  | "storniert" | "erlassen" | "bezahlt" | "im_einzug" | "angekuendigt" | "zur_klaerung" | "ruecklaeufer" | "offen";

export const FORDERUNGSSTAND: Record<Forderungsstand, Beschriftung> = {
  offen: { bezeichnung: "Offen", ton: "gelb" },
  angekuendigt: { bezeichnung: "Angekündigt", ton: "blau" },
  im_einzug: { bezeichnung: "Im Einzug", ton: "blau" },
  bezahlt: { bezeichnung: "Bezahlt", ton: "gruen" },
  erlassen: { bezeichnung: "Erlassen", ton: "grau" },
  storniert: { bezeichnung: "Storniert", ton: "grau" },
  ruecklaeufer: { bezeichnung: "Rückläufer", ton: "rot" },
  zur_klaerung: { bezeichnung: "Zur Klärung", ton: "rot" },
};

/**
 * Stand eines Einzugs (Enum einzugsstand). Die Woerter sind die von
 * private.einzugsstand_wort, mit denen die Datenbank "Das geht im Stand <Stand>
 * nicht." meldet.
 */
export const EINZUGSSTAND: Record<Enums<"einzugsstand">, Beschriftung> = {
  entwurf: { bezeichnung: "Angekündigt", ton: "gelb" },
  datei_erzeugt: { bezeichnung: "Bankdatei erzeugt", ton: "gelb" },
  eingereicht: { bezeichnung: "Eingereicht", ton: "blau" },
  abgeschlossen: { bezeichnung: "Abgeschlossen", ton: "gruen" },
  abgebrochen: { bezeichnung: "Abgebrochen", ton: "grau" },
};

/** Stand einer Lastschrift (Enum lastschriftstand). */
export const LASTSCHRIFTSTAND: Record<Enums<"lastschriftstand">, Beschriftung> = {
  geplant: { bezeichnung: "Angekündigt", ton: "gelb" },
  eingereicht: { bezeichnung: "Eingereicht", ton: "blau" },
  eingezogen: { bezeichnung: "Eingezogen", ton: "gruen" },
  zurueckgegeben: { bezeichnung: "Zurückgegeben", ton: "rot" },
  verworfen: { bezeichnung: "Entfallen", ton: "grau" },
};

/** Stand eines Mandats (Enum mandatsstand). */
export const MANDATSSTAND: Record<Enums<"mandatsstand">, Beschriftung> = {
  aktiv: { bezeichnung: "Aktiv", ton: "gruen" },
  gesperrt: { bezeichnung: "Gesperrt", ton: "rot" },
  widerrufen: { bezeichnung: "Widerrufen", ton: "grau" },
  erloschen: { bezeichnung: "Erloschen", ton: "grau" },
};

/** Weg einer Zahlung (Enum zahlungsweg). */
export const ZAHLUNGSWEG: Record<Enums<"zahlungsweg">, Beschriftung> = {
  lastschrift: { bezeichnung: "Lastschrift", ton: "blau" },
  ueberweisung: { bezeichnung: "Überweisung", ton: "grau" },
  bar: { bezeichnung: "Bar", ton: "grau" },
  erlass: { bezeichnung: "Erlass", ton: "grau" },
};

/** Folge einer Rueckgabe (Enum rueckgabefolge), wie sie die Verwaltung waehlt. */
export const RUECKGABEFOLGE: Record<Enums<"rueckgabefolge">, Beschriftung> = {
  erneut: { bezeichnung: "Erneut einziehen", ton: "gelb" },
  bezahlt: { bezeichnung: "Anders bezahlt", ton: "gruen" },
  storniert: { bezeichnung: "Storniert", ton: "grau" },
  melden: { bezeichnung: "Zur Klärung", ton: "rot" },
};

/**
 * Beschriftung eines Werts, auch fuer einen Wert, den der Kern noch nicht
 * kennt: dann der Wert selbst, grau. So fehlt nach einer neuen Migration
 * nichts in der Anzeige.
 */
export function beschriftung(tabelle: Readonly<Record<string, Beschriftung>>, wert: string): Beschriftung {
  return Object.hasOwn(tabelle, wert) ? tabelle[wert]! : { bezeichnung: wert, ton: "grau" };
}
