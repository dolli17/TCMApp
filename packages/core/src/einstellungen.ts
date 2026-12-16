/**
 * Einstellungen, wie die Oberflaeche sie zeigt (Teil 11, Abschnitt 7)
 *
 * Bezeichnung und Beschreibung kommen aus der Tabelle einstellungen (Teil 9,
 * Entscheidung 6). Hier stehen nur die Reihenfolge der Seite, welches Feld
 * eine Einstellung bekommt, die Vorpruefung und das Objekt fuer
 * einstellungen_setzen.
 *
 * Die Vorpruefung nimmt dieselben Saetze wie private.einstellung_pruefen
 * (letzter Stand in 20270101002900_sammel.sql), auch bei den Grenzen der
 * Euro-Felder: Beide nennen sie in Euro, die Datenbank mit
 * private.euro_anzeige in der Form von formatCents. Sie verhindert nur, dass
 * ein offensichtlich falscher Wert erst in der Datenbank scheitert; was gilt,
 * entscheidet einstellungen_setzen.
 */

import type { Json } from "./database.types";
import type { Row } from "./client";
import { isValidIban } from "./iban";
import { formatCents, parseAmountToCents } from "./money";

/** Eine Zeile der Tabelle einstellungen, so weit die Oberflaeche sie braucht. */
export type EinstellungZeile = Pick<
  Row<"einstellungen">,
  "schluessel" | "wert" | "art" | "bezeichnung" | "beschreibung" | "nur_verwaltung" | "minimum" | "maximum"
>;

// ---------------------------------------------------------------------------
// Gruppen der Seite
// ---------------------------------------------------------------------------

export interface EinstellungsGruppe {
  /** Der Teil des Schluessels vor dem Punkt. */
  id: string;
  titel: string;
  /** Schluessel in der Reihenfolge der Anzeige. */
  schluessel: readonly string[];
}

/** Reihenfolge und Gruppierung der Seite. */
export const EINSTELLUNGS_GRUPPEN: readonly EinstellungsGruppe[] = [
  {
    id: "buchung",
    titel: "Platzbuchung",
    schluessel: [
      "buchung.vorlauf_tage", "buchung.max_offen", "buchung.oeffnung", "buchung.schluss",
      "buchung.raster_minuten", "buchung.anzeige_minuten", "buchung.gastgebuehr_cent", "buchung.namen_sichtbar",
    ],
  },
  {
    id: "einzug",
    titel: "Einzug",
    schluessel: [
      "einzug.automatisch", "einzug.tag", "einzug.vorlauf_tage", "einzug.mindestbetrag_cent", "einzug.eingezogen_nach_tagen",
    ],
  },
  {
    id: "sepa",
    titel: "Lastschrift und Bankdatei",
    schluessel: [
      "sepa.glaeubiger_name", "sepa.glaeubiger_id", "sepa.glaeubiger_iban", "sepa.glaeubiger_bic", "sepa.pain_version",
    ],
  },
  { id: "getraenke", titel: "Getränke", schluessel: ["getraenke.storno_minuten"] },
  { id: "arbeitsdienst", titel: "Arbeitsdienst", schluessel: ["arbeitsdienst.stundensatz_cent"] },
  { id: "schluessel", titel: "Schlüssel", schluessel: ["schluessel.pfand_cent"] },
  {
    id: "antrag",
    titel: "Mitgliedsanträge",
    schluessel: ["antrag.personen_hoechstens", "antrag.spam_tage", "antrag.abgelehnt_monate"],
  },
  { id: "konto", titel: "Konten", schluessel: ["konto.erinnerung_monate"] },
  { id: "minderjaehrige", titel: "Minderjährige", schluessel: ["minderjaehrige.erlaubt"] },
  { id: "protokoll", titel: "Protokoll", schluessel: ["protokoll.aufbewahrung_tage"] },
];

/** Titel der Gruppe fuer Schluessel, die in keiner Gruppe stehen. */
export const WEITERE_EINSTELLUNGEN = "Weitere";

/**
 * Die Zeilen der Tabelle in Gruppen, wie die Seite sie zeigt. Gruppen ohne
 * Zeile fallen weg (ein Mitglied sieht etwa sepa.* nicht). Was in keiner
 * Gruppe steht, kommt am Ende unter „Weitere“, nach Schluessel sortiert; so
 * fehlt nach einer neuen Migration nichts.
 */
export function einstellungenGruppieren<Z extends { schluessel: string }>(
  zeilen: readonly Z[],
): { id: string; titel: string; zeilen: Z[] }[] {
  const nachSchluessel = new Map(zeilen.map((z) => [z.schluessel, z]));
  const vergeben = new Set<string>();
  const gruppen: { id: string; titel: string; zeilen: Z[] }[] = [];
  for (const g of EINSTELLUNGS_GRUPPEN) {
    const drin = g.schluessel.flatMap((s) => {
      const z = nachSchluessel.get(s);
      if (!z) return [];
      vergeben.add(s);
      return [z];
    });
    if (drin.length > 0) gruppen.push({ id: g.id, titel: g.titel, zeilen: drin });
  }
  const rest = zeilen
    .filter((z) => !vergeben.has(z.schluessel))
    .sort((a, b) => a.schluessel.localeCompare(b.schluessel));
  if (rest.length > 0) gruppen.push({ id: "weitere", titel: WEITERE_EINSTELLUNGEN, zeilen: rest });
  return gruppen;
}

// ---------------------------------------------------------------------------
// Eingabefeld
// ---------------------------------------------------------------------------

/** Formate der Bankdatei, die einstellung_pruefen annimmt. */
const PAIN_VERSIONEN = ["pain.008.001.08", "pain.008.001.02"] as const;

/** Was Minderjaehrige selbst duerfen: die Werte, die einstellung_pruefen annimmt. */
const MINDERJAEHRIGE_ERLAUBT: readonly { wert: string; bezeichnung: string }[] = [
  { wert: "plaetze_buchen", bezeichnung: "Plätze buchen" },
  { wert: "getraenke", bezeichnung: "Getränke buchen" },
  { wert: "veranstaltungen", bezeichnung: "Zu Veranstaltungen anmelden" },
];

export type EinstellungsEingabe =
  /** Ganzzahl; Grenzen aus der Tabelle. */
  | { feld: "zahl"; minimum: number | null; maximum: number | null }
  /** Kommazahl (art dezimal). */
  | { feld: "kommazahl" }
  /** Betrag in Cent, eingegeben in Euro; Grenzen in Cent. */
  | { feld: "euro"; minimum: number | null; maximum: number | null }
  | { feld: "text" }
  | { feld: "schalter" }
  /** HH:MM */
  | { feld: "uhrzeit" }
  /** YYYY-MM-DD */
  | { feld: "datum" }
  /** Ein Wert aus einer festen Auswahl. */
  | { feld: "auswahl"; optionen: readonly { wert: string; bezeichnung: string }[] }
  /** Mehrere Werte; mit Optionen als Haekchen, ohne als freie Liste. */
  | { feld: "liste"; optionen: readonly { wert: string; bezeichnung: string }[] | null };

/** Welches Feld die Oberflaeche zeigt, aus art und Schluessel. */
export function einstellungsEingabe(zeile: Pick<EinstellungZeile, "schluessel" | "art" | "minimum" | "maximum">): EinstellungsEingabe {
  if (zeile.schluessel === "sepa.pain_version") {
    return { feld: "auswahl", optionen: PAIN_VERSIONEN.map((v) => ({ wert: v, bezeichnung: v })) };
  }
  switch (zeile.art) {
    case "ganzzahl":
      return zeile.schluessel.endsWith("_cent")
        ? { feld: "euro", minimum: zeile.minimum, maximum: zeile.maximum }
        : { feld: "zahl", minimum: zeile.minimum, maximum: zeile.maximum };
    case "dezimal":
      return { feld: "kommazahl" };
    case "wahrheitswert":
      return { feld: "schalter" };
    case "uhrzeit":
      return { feld: "uhrzeit" };
    case "datum":
      return { feld: "datum" };
    case "liste":
      return { feld: "liste", optionen: zeile.schluessel === "minderjaehrige.erlaubt" ? MINDERJAEHRIGE_ERLAUBT : null };
    default:
      return { feld: "text" };
  }
}

/** Was ein Eingabefeld haelt: Text, Schalter oder Liste. */
export type EinstellungsEingabeWert = string | boolean | readonly string[];

/** Der gespeicherte Wert als Wert fuer das Eingabefeld. */
export function einstellungsEingabeWert(zeile: Pick<EinstellungZeile, "schluessel" | "art" | "wert" | "minimum" | "maximum">): EinstellungsEingabeWert {
  const e = einstellungsEingabe(zeile);
  const w = zeile.wert;
  switch (e.feld) {
    case "schalter":
      return w === true;
    case "liste":
      return Array.isArray(w) ? w.filter((x): x is string => typeof x === "string") : [];
    case "euro":
      return centsAlsEingabe(w);
    default:
      return w === null || w === undefined ? "" : typeof w === "object" ? JSON.stringify(w) : String(w);
  }
}

/** 1500 -> "15,00", fuer ein Eingabefeld ohne Waehrungszeichen */
export function centsAlsEingabe(wert: unknown): string {
  const cents = typeof wert === "number" ? wert : Number(wert);
  if (!Number.isInteger(cents)) return "";
  const vorzeichen = cents < 0 ? "-" : "";
  const abs = Math.abs(cents);
  return `${vorzeichen}${Math.floor(abs / 100)},${String(abs % 100).padStart(2, "0")}`;
}

/** "15,00" -> "1500"; null, wenn es kein Betrag ist. */
export function euroEingabeAlsCents(eingabe: string): string | null {
  try {
    return String(parseAmountToCents(eingabe));
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Vorpruefung und Aenderung
// ---------------------------------------------------------------------------

type Umwandlung = { ok: true; wert: Json } | { ok: false; meldung: string };

const GANZZAHL_GRENZE = 2147483647;

function kein(text: string, zeile: Pick<EinstellungZeile, "bezeichnung">): Umwandlung {
  return { ok: false, meldung: `„${text}“ ist kein gültiger Wert für ${zeile.bezeichnung}.` };
}

function alsText(eingabe: EinstellungsEingabeWert): string {
  if (typeof eingabe === "string") return eingabe;
  if (typeof eingabe === "boolean") return String(eingabe);
  return JSON.stringify(eingabe);
}

/**
 * Wandelt eine Eingabe in den Wert, den einstellungen_setzen erwartet, und
 * prueft ihn wie private.einstellung_pruefen: erst die Art, dann die Laenge
 * bei Text, dann die Grenzen, dann die Regeln einzelner Schluessel.
 */
function umwandeln(zeile: EinstellungZeile, eingabe: EinstellungsEingabeWert): Umwandlung {
  const e = einstellungsEingabe(zeile);
  const roh = alsText(eingabe);
  const t = typeof eingabe === "string" ? eingabe.trim() : roh;
  let wert: Json;

  switch (e.feld) {
    case "zahl":
    case "euro": {
      const cent = e.feld === "euro" ? euroEingabeAlsCents(t) : /^-?\d+$/.test(t) ? t : null;
      const n = cent === null ? NaN : Number(cent);
      if (!Number.isInteger(n) || Math.abs(n) > GANZZAHL_GRENZE) return kein(t, zeile);
      const { minimum: min, maximum: max } = zeile;
      // Euro-Felder nennen die Grenzen in Euro, wie private.einstellung_pruefen
      // (Paket 5, S2); die Bezeichnung kommt aus der Tabelle.
      const grenze = (g: number) => (e.feld === "euro" ? formatCents(g) : String(g));
      if (min !== null && max !== null && (n < min || n > max)) {
        return { ok: false, meldung: `${zeile.bezeichnung} muss zwischen ${grenze(min)} und ${grenze(max)} liegen.` };
      }
      if (min !== null && n < min) return { ok: false, meldung: `${zeile.bezeichnung} muss mindestens ${grenze(min)} sein.` };
      if (max !== null && n > max) return { ok: false, meldung: `${zeile.bezeichnung} darf höchstens ${grenze(max)} sein.` };
      return { ok: true, wert: n };
    }
    case "kommazahl": {
      const n = Number(t.replace(",", "."));
      if (t === "" || !Number.isFinite(n)) return kein(t, zeile);
      return { ok: true, wert: n };
    }
    case "schalter":
      if (typeof eingabe === "boolean") return { ok: true, wert: eingabe };
      if (t === "true" || t === "false") return { ok: true, wert: t === "true" };
      return kein(t, zeile);
    case "uhrzeit":
      return /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(t) ? { ok: true, wert: t } : kein(t, zeile);
    case "datum": {
      if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(t)) return kein(t, zeile);
      const [j, m, d] = t.split("-").map(Number) as [number, number, number];
      const tag = new Date(Date.UTC(j, m - 1, d));
      const echt = tag.getUTCFullYear() === j && tag.getUTCMonth() === m - 1 && tag.getUTCDate() === d;
      return echt ? { ok: true, wert: t } : kein(t, zeile);
    }
    case "liste": {
      if (!Array.isArray(eingabe)) return kein(t, zeile);
      const liste = eingabe as readonly string[];
      if (e.optionen) {
        const erlaubt = new Set(e.optionen.map((o) => o.wert));
        const fremd = liste.find((x) => !erlaubt.has(x));
        if (fremd !== undefined) return kein(fremd, zeile);
        // Jeder Eintrag einmal, in fester Reihenfolge, wie die Datenbank speichert.
        return { ok: true, wert: [...new Set(liste)].sort() };
      }
      return { ok: true, wert: [...liste] };
    }
    case "auswahl":
      if (!e.optionen.some((o) => o.wert === t)) return kein(t, zeile);
      wert = t;
      break;
    case "text":
      if (typeof eingabe !== "string") return kein(roh, zeile);
      if (t.length > 200) return { ok: false, meldung: `${zeile.bezeichnung} darf höchstens 200 Zeichen lang sein.` };
      wert = t;
      break;
  }

  if (zeile.schluessel === "sepa.glaeubiger_iban") {
    // Wie private.iban_normalisieren: ohne Leerraum, gross geschrieben; leer bleibt leer.
    const iban = t.replace(/\s/g, "").toUpperCase();
    if (iban === "") return { ok: true, wert: "" };
    if (!isValidIban(iban)) return { ok: false, meldung: "Die IBAN des Vereins ist ungültig." };
    return { ok: true, wert: iban };
  }
  return { ok: true, wert };
}

/**
 * Vorpruefung einer Eingabe nach art, minimum und maximum, mit denselben
 * Saetzen wie private.einstellung_pruefen. null heisst: gueltig.
 */
export function einstellungsEingabeFehler(zeile: EinstellungZeile, wert: EinstellungsEingabeWert): string | null {
  const u = umwandeln(zeile, wert);
  return u.ok ? null : u.meldung;
}

function gleich(a: Json | undefined, b: Json | undefined): boolean {
  return JSON.stringify(a ?? null) === JSON.stringify(b ?? null);
}

export interface EinstellungenAenderung {
  /** Fuer einstellungen_setzen(p_werte): nur die geaenderten Schluessel. Leer heisst: nichts zu speichern. */
  werte: Record<string, Json>;
  /** Je Schluessel der Satz, warum die Eingabe nicht passt. Ist hier etwas, nicht speichern. */
  fehler: { schluessel: string; meldung: string }[];
}

/**
 * Baut aus den Eingaben der Seite das Objekt fuer einstellungen_setzen: nur
 * Schluessel, deren Wert sich geaendert hat, in der Form, die die Datenbank
 * erwartet (Zahl, Wahrheitswert, Text, Liste; Euro als Cent). Eingaben zu
 * unbekannten Schluesseln fallen weg. Prueft zuletzt, wie die Datenbank,
 * dass die Oeffnung vor dem Schluss liegt.
 */
export function einstellungenAenderung(
  zeilen: readonly EinstellungZeile[],
  eingaben: Readonly<Record<string, EinstellungsEingabeWert>>,
): EinstellungenAenderung {
  const werte: Record<string, Json> = {};
  const fehler: EinstellungenAenderung["fehler"] = [];
  for (const zeile of zeilen) {
    if (!Object.hasOwn(eingaben, zeile.schluessel)) continue;
    const u = umwandeln(zeile, eingaben[zeile.schluessel]!);
    if (!u.ok) fehler.push({ schluessel: zeile.schluessel, meldung: u.meldung });
    else if (!gleich(u.wert, zeile.wert)) werte[zeile.schluessel] = u.wert;
  }

  const jetzt = (s: string) => {
    if (Object.hasOwn(werte, s)) return werte[s];
    return zeilen.find((z) => z.schluessel === s)?.wert;
  };
  const oeffnung = jetzt("buchung.oeffnung");
  const schluss = jetzt("buchung.schluss");
  const geaendert = Object.hasOwn(werte, "buchung.oeffnung") || Object.hasOwn(werte, "buchung.schluss");
  if (geaendert && typeof oeffnung === "string" && typeof schluss === "string" && oeffnung >= schluss) {
    fehler.push({ schluessel: "buchung.schluss", meldung: "Die Öffnung muss vor dem Schluss liegen." });
  }
  return { werte, fehler };
}
