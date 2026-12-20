import {
  KEIN_MANDAT_OHNE_FORMULAR_TEXT, KEIN_MANDAT_TEXT, mandatAktion, mandatHinweis, mandatVorschauLesen, meinBeitragLesen, meinMandatLesen, stundenText, type ArbeitsdienstZeile, type Ich, type MandatHinweis,
} from "@tcm/core";

/**
 * Kleine Lesehilfen für Konto und Arbeitsdienst, wie `KontoLogik` in iOS
 * (docs/design/ios-stil.md, Abschnitt 4; TCM-42). Keine Geschäftsregeln und
 * keine Sätze: Soll, Ist und Betrag rechnet die Datenbank
 * (mein_arbeitsdienst), den Satz dazu liefert arbeitsdienstText im Kern.
 */

/** Zahlen für den Balken aus einer Zeile von mein_arbeitsdienst. */
export function dienstStand(d: Pick<ArbeitsdienstZeile, "ist" | "soll">) {
  const ist = Number(d.ist ?? 0);
  const soll = Number(d.soll ?? 0);
  return {
    ist,
    soll,
    /** "5 / 8 h" bzw. "5 h" ohne Soll */
    wert: soll > 0 ? `${stundenText(ist)} / ${stundenText(soll)} h` : `${stundenText(ist)} h`,
    erledigt: soll > 0 && ist >= soll,
  };
}

/** "1 Posten" / "3 Posten" */
export function postenText(n: number): string {
  return `${n} Posten`;
}

/**
 * Die Getränke des laufenden Monats, die noch keine Forderung sind: Zeilen
 * von meine_entnahmen ohne forderung_id. Die übrigen stecken schon in
 * meine_forderungen und zählten sonst doppelt.
 */
export function laufendeEntnahmen<T extends { forderung_id: string | null }>(zeilen: readonly T[]): T[] {
  return zeilen.filter((z) => !z.forderung_id);
}

/** "2026-12-31" -> "31.12.2026" */
export function datumDe(iso: string | null | undefined): string {
  if (!iso) return "";
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

/**
 * Der Hinweis auf der Karte „Offen“, wenn das Mandat fehlt (mandatHinweis im
 * Kern), aus den Antworten von mein_mandat und mein_beitrag (wer zahlt). Den
 * Knopf gibt es nur, wenn das Formular auch geht (mandat_vorschau), wie in den
 * Apps; sonst fehlt auch die Aufforderung im Satz. Das Konto selbst kennt kein
 * Alter (19.12.2026). Null, wenn sich mein_mandat nicht laden ließ; fehlt nur
 * mandat_vorschau, kommt der Satz ohne Knopf.
 */
export function ohneMandatHinweis(e: {
  ich: Ich;
  mandat: { data: unknown; error: unknown };
  /** mandat_vorschau; ohne sie gibt es keinen Knopf. */
  vorschau: { data: unknown; error: unknown };
  beitrag: { data: unknown; error: unknown };
  forderungen: readonly { stand: string }[];
  getraenkeLaufendCents: number;
}): MandatHinweis | null {
  const eigenes = e.mandat.error ? null : meinMandatLesen(e.mandat.data);
  const hinweis = mandatHinweis({
    ich: { id: e.ich.person?.id ?? "", minderjaehrig: false },
    andere: false,
    mandat: eigenes && { stand: eigenes.mandat?.stand ?? null, braucht_mandat: eigenes.braucht_mandat },
    zahler: e.beitrag.error ? null : meinBeitragLesen(e.beitrag.data).zahler,
    forderungen: e.forderungen,
    getraenkeLaufendCents: e.getraenkeLaufendCents,
  });
  const vorschau = e.vorschau.error ? null : mandatVorschauLesen(e.vorschau.data);
  const formularGeht = mandatAktion({ stand: eigenes?.mandat?.stand ?? null, vorschau }).knopf !== null;
  if (!hinweis || formularGeht) return hinweis;
  return { text: hinweis.text === KEIN_MANDAT_TEXT ? KEIN_MANDAT_OHNE_FORMULAR_TEXT : hinweis.text, knopf: false };
}
