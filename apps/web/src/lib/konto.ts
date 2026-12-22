import {
  KEIN_MANDAT_OHNE_FORMULAR_TEXT, KEIN_MANDAT_TEXT, mandatAktion, mandatHinweis, mandatVorschauLesen, meinMandatLesen, stundenText,
  istOffeneForderung, type ArbeitsdienstZeile, type ForderungZeile, type MandatHinweis,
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

/** Nur bestätigte Einzugstermine beschriften. Ein Rückläufer kann noch das alte Datum tragen. */
export function abrechnungsAnteile(
  forderungen: readonly Pick<ForderungZeile, "stand" | "einzugstag" | "betrag_cent">[],
  laufend: number,
) {
  const termine = new Map<string, number>();
  let zurueck = 0;
  let undatiert = 0;
  for (const f of forderungen.filter(istOffeneForderung)) {
    if (f.stand === "ruecklaeufer" || f.stand === "zur_klaerung") zurueck += f.betrag_cent;
    else if (f.einzugstag && (f.stand === "angekuendigt" || f.stand === "im_einzug")) {
      termine.set(f.einzugstag, (termine.get(f.einzugstag) ?? 0) + f.betrag_cent);
    } else undatiert += f.betrag_cent;
  }
  const zeilen = Array.from(termine.keys()).sort().map((tag) => ({
    titel: `Einzug am ${datumDe(tag)}`,
    cent: termine.get(tag) ?? 0,
  }));
  if (zurueck) zeilen.push({ titel: "Zurückgebucht", cent: zurueck });
  if (undatiert) zeilen.push({ titel: "Ohne Einzugstermin", cent: undatiert });
  if (laufend) zeilen.push({ titel: "Getränke · läuft noch", cent: laufend });
  return zeilen;
}

/** "2026-12-31" -> "31.12.2026" */
export function datumDe(iso: string | null | undefined): string {
  if (!iso) return "";
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

/**
 * Der Hinweis auf der Karte „Offen“, wenn das Mandat fehlt (mandatHinweis im
 * Kern), aus der Antwort von mein_mandat. Jede Person zahlt selbst (TCM-129).
 * Den Knopf gibt es nur, wenn das Formular auch geht (mandat_vorschau), wie in
 * den Apps; sonst fehlt auch die Aufforderung im Satz. Das Konto kennt kein
 * Alter (19.12.2026). Null, wenn sich mein_mandat nicht laden ließ; fehlt nur
 * mandat_vorschau, kommt der Satz ohne Knopf.
 */
export function ohneMandatHinweis(e: {
  mandat: { data: unknown; error: unknown };
  /** mandat_vorschau; ohne sie gibt es keinen Knopf. */
  vorschau: { data: unknown; error: unknown };
  forderungen: readonly { stand: string }[];
  getraenkeLaufendCents: number;
}): MandatHinweis | null {
  const eigenes = e.mandat.error ? null : meinMandatLesen(e.mandat.data);
  const hinweis = mandatHinweis({
    mandat: eigenes && { stand: eigenes.mandat?.stand ?? null },
    forderungen: e.forderungen,
    getraenkeLaufendCents: e.getraenkeLaufendCents,
  });
  const vorschau = e.vorschau.error ? null : mandatVorschauLesen(e.vorschau.data);
  const formularGeht = mandatAktion({ stand: eigenes?.mandat?.stand ?? null, vorschau }).knopf !== null;
  if (!hinweis || formularGeht) return hinweis;
  return { text: hinweis.text === KEIN_MANDAT_TEXT ? KEIN_MANDAT_OHNE_FORMULAR_TEXT : hinweis.text, knopf: false };
}
