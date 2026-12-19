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

import { type LaufendeLastschrift, type MandatVorschau, type MeinMandat } from "./abrechnung";
import { formatCents } from "./money";
import { LASTSCHRIFT_NICHT_EINGERICHTET_TEXT } from "./onboarding";

const KEIN_EINZUG = "Lastschrifteinzug nicht möglich.";

export const MANDAT_HINZUFUEGEN = "Mandat hinzufügen";
export const MANDAT_WECHSELN = "Mandat wechseln";

/** Der Satz der roten Karte, wenn die Person selbst ein Mandat hinzufügen kann. */
export const KEIN_MANDAT_TEXT = `Kein Mandat, ${KEIN_EINZUG} Bitte Mandat hinzufügen.`;

/** Derselbe Fall, wenn das Formular nicht geht (mandat_vorschau): ohne Aufforderung, weil es keinen Knopf gibt. */
export const KEIN_MANDAT_OHNE_FORMULAR_TEXT = `Kein Mandat, ${KEIN_EINZUG}`;

/**
 * Der Hinweis unter dem Feld Kontoinhaber. Das Feld ist für jede Person
 * Pflicht und leer, ohne Vorschlag (Entscheidung Lucas, 19.12.2026).
 */
export const MANDAT_INHABER_HINWEIS =
  "So, wie er bei der Bank steht. Das Konto kann auch jemand anderem gehören, zum Beispiel einem Elternteil.";

/** Wie mandat_erteilen: ein gesperrtes Mandat ersetzt nur die Verwaltung. */
export const MANDAT_GESPERRT_TEXT = "Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand.";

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
 * Jede Person zahlt selbst, auch ein Kind; es fügt sein Mandat selbst hinzu
 * (TCM-129).
 */
export function mandatHinweis(e: {
  /** mein_mandat der angemeldeten Person; null, wenn es sich nicht laden ließ. */
  mandat: { stand: string | null } | null;
  forderungen: readonly { stand: string }[];
  getraenkeLaufendCents: number;
}): MandatHinweis | null {
  const wartet = e.getraenkeLaufendCents > 0 || e.forderungen.some((f) => WARTET_AUF_EINZUG.has(f.stand));
  if (!wartet) return null;
  if (!e.mandat || e.mandat.stand === "aktiv") return null;
  if (e.mandat.stand === "gesperrt") {
    return { text: `Dein Mandat ist gesperrt, ${KEIN_EINZUG} Bitte wende dich an den Vorstand.`, knopf: false };
  }
  return { text: KEIN_MANDAT_TEXT, knopf: true };
}

/**
 * Was unter „Bankverbindung & Mandat“ geht: der Knopf mit seiner Aufschrift
 * oder der Satz, warum nicht. Dieselben Regeln prüft mandat_erteilen.
 * `vorschau` null: nicht geladen, dann wie nicht eingerichtet.
 */
export function mandatAktion(e: {
  stand: string | null;
  vorschau: Pick<MandatVorschau, "moeglich" | "mandatstext"> | null;
}): { knopf: string | null; text: string | null } {
  const nur = (text: string) => ({ knopf: null, text });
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
