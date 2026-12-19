/**
 * Das SEPA-Mandat im Konto: hinzufügen, wechseln und was dabei zu sagen ist
 * (TCM-123, Entscheidung Lucas, 17.12.2026).
 *
 * Der Verein zieht per Lastschrift ein, überwiesen wird nicht. Ist etwas offen
 * und fehlt das Mandat, wird die Karte „Offen“ rot und sagt, was zu tun ist
 * (mandatHinweis). Unter „Bankverbindung & Mandat“ erteilt die Person es
 * selbst oder wechselt es (mandatAktion); das alte wird dabei widerrufen.
 * Die Apps bauen alles hier nach und prüfen sich an den Golden Files.
 */

import {
  type BeitragsZahler, type LaufendeLastschrift, type MandatVorschau, type MeinMandat,
} from "./abrechnung";
import { formatCents } from "./money";
import { LASTSCHRIFT_NICHT_EINGERICHTET_TEXT } from "./onboarding";

const KEIN_EINZUG = "Lastschrifteinzug nicht möglich.";

export const MANDAT_HINZUFUEGEN = "Mandat hinzufügen";
export const MANDAT_WECHSELN = "Mandat wechseln";

/** Der Satz der roten Karte, wenn die Person selbst ein Mandat hinzufügen kann. */
export const KEIN_MANDAT_TEXT = `Kein Mandat, ${KEIN_EINZUG} Bitte Mandat hinzufügen.`;

/** Derselbe Fall, wenn das Formular nicht geht (mandat_vorschau): ohne Aufforderung, weil es keinen Knopf gibt. */
export const KEIN_MANDAT_OHNE_FORMULAR_TEXT = `Kein Mandat, ${KEIN_EINZUG}`;

/** Wie mandat_erteilen: ein gesperrtes Mandat ersetzt nur die Verwaltung. */
export const MANDAT_GESPERRT_TEXT = "Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand.";

/** Wie mandat_erteilen: erst ab 18. */
export const MANDAT_AB_18_TEXT = "Ein Mandat erteilen Erwachsene. Für dich zahlt ein Elternteil.";

/** Was dem Einzug noch fehlt: angekündigt oder im Einzug heißt, das Mandat dafür steht schon fest. */
const WARTET_AUF_EINZUG: ReadonlySet<string> = new Set(["offen", "ruecklaeufer", "zur_klaerung"]);

export interface MandatHinweis {
  text: string;
  /** Der Knopf „Mandat hinzufügen“: nur, wenn die angemeldete Person es selbst kann. */
  knopf: boolean;
}

/**
 * Der Hinweis auf der Karte „Offen“, im Konto wie in der Abrechnung; mit ihm
 * ist die ganze Karte rot. null: alles in Ordnung, nichts wartet auf einen
 * Einzug, oder es ist nicht bekannt (Ladefehler), dann bleibt die Karte blau.
 */
export function mandatHinweis(e: {
  /** Die angemeldete Person. */
  ich: { id: string; minderjaehrig: boolean };
  /** Die Abrechnung einer anderen Person, für die man zahlt (Zahler, TCM-129). */
  andere: boolean;
  /** mein_mandat der angemeldeten Person; null, wenn es sich nicht laden ließ. */
  mandat: { stand: string | null; braucht_mandat: boolean } | null;
  /** mein_beitrag.zahler der gezeigten Person; null, wenn unbekannt. */
  zahler: BeitragsZahler | null;
  forderungen: readonly { stand: string }[];
  getraenkeLaufendCents: number;
}): MandatHinweis | null {
  const wartet = e.getraenkeLaufendCents > 0 || e.forderungen.some((f) => WARTET_AUF_EINZUG.has(f.stand));
  if (!wartet) return null;

  const { zahler } = e;
  const ichZahle = zahler?.person_id === e.ich.id;
  if (e.andere && !ichZahle) {
    if (!zahler || zahler.hat_mandat) return null;
    return { text: zahler.selbst ? `Kein Mandat, ${KEIN_EINZUG} Bitte wende dich an den Vorstand.` : fremdesMandatFehlt(zahler), knopf: false };
  }

  if (!e.mandat || e.mandat.stand === "aktiv") return null;
  if (!e.andere && zahler && !ichZahle && !e.mandat.braucht_mandat) {
    return zahler.hat_mandat ? null : { text: fremdesMandatFehlt(zahler), knopf: false };
  }
  if (e.ich.minderjaehrig) return { text: `Kein Mandat, ${KEIN_EINZUG} Das Mandat erteilt ein Elternteil.`, knopf: false };
  if (e.mandat.stand === "gesperrt") {
    return { text: `Dein Mandat ist gesperrt, ${KEIN_EINZUG} Bitte wende dich an den Vorstand.`, knopf: false };
  }
  return { text: KEIN_MANDAT_TEXT, knopf: true };
}

function fremdesMandatFehlt(z: BeitragsZahler): string {
  return `Kein Mandat von ${name(z)}, ${KEIN_EINZUG}`;
}

function name(z: BeitragsZahler): string {
  return `${z.vorname} ${z.nachname}`.trim();
}

/**
 * Was unter „Bankverbindung & Mandat“ geht: der Knopf mit seiner Aufschrift
 * oder der Satz, warum nicht. Dieselben Regeln prüft mandat_erteilen.
 * `vorschau` null: nicht geladen, dann wie nicht eingerichtet.
 */
export function mandatAktion(e: {
  stand: string | null;
  vorschau: Pick<MandatVorschau, "moeglich" | "volljaehrig" | "mandatstext"> | null;
}): { knopf: string | null; text: string | null } {
  const nur = (text: string) => ({ knopf: null, text });
  if (e.vorschau && !e.vorschau.volljaehrig) return nur(MANDAT_AB_18_TEXT);
  if (e.stand === "gesperrt") return nur(MANDAT_GESPERRT_TEXT);
  if (!e.vorschau?.moeglich || !e.vorschau.mandatstext?.trim()) return nur(LASTSCHRIFT_NICHT_EINGERICHTET_TEXT);
  return { knopf: e.stand === "aktiv" ? MANDAT_WECHSELN : MANDAT_HINZUFUEGEN, text: null };
}

/**
 * Was noch über das bisherige Mandat läuft, weil die Bankdatei schon erzeugt
 * oder eingereicht ist. `vorWechsel`: im Formular, dann zählt alles Laufende;
 * danach nur, was nicht über das heutige Mandat geht. null, wenn nichts läuft.
 */
export function laufendeEinzuegeText(m: Pick<MeinMandat, "laufende_lastschriften"> & { mandat: { id: string } | null }, vorWechsel: boolean): string | null {
  const alte = m.laufende_lastschriften.filter((l) => vorWechsel || l.mandat_id !== m.mandat?.id);
  if (alte.length === 0) return null;
  return `Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: ${alte.map(einzugText).join(", ")}.`;
}

function einzugText(l: LaufendeLastschrift): string {
  const [jahr, monat, tag] = l.einzugstag.split("-");
  const iban = l.iban_ende ? ` (IBAN •••• ${l.iban_ende})` : "";
  return `${formatCents(l.betrag_cent)} am ${tag}.${monat}.${jahr}${iban}`;
}

/**
 * Vor dem eigenen Mandat, wenn bisher jemand anderes zahlt (mein_beitrag.zahler
 * der eigenen Person): Ein eigenes Mandat beendet das (mandat_erteilen).
 */
export function zahlerWechselText(zahler: BeitragsZahler | null): string | null {
  if (!zahler || zahler.selbst) return null;
  return `${name(zahler)} zahlt bisher für dich. Mit einem eigenen Mandat zahlst du ab sofort selbst, und ${zahler.vorname} bekommt eine Nachricht. `
    + `Schon angekündigte Einzüge laufen noch über das Konto von ${zahler.vorname}.`;
}
