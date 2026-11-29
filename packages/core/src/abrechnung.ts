/**
 * Die Abrechnung im Konto: was offen ist, als eine Zeile „Offen · N Posten“
 * (docs/design/ios-stil.md, Abschnitt 4; TCM-42).
 *
 * Eine gescheiterte Abfrage ist nicht „nichts offen“ (B14) - und auch keine
 * Teilsumme: Schlägt eine der beiden Quellen fehl, zeigt das Konto weder
 * Anzahl noch Summe, nur den Fehler.
 */

/**
 * Offen ist, was noch eingezogen oder bezahlt werden muss. „returned“ zählt
 * mit: eine zurückgebuchte Lastschrift ist Geld, das der Verein nicht
 * bekommen hat - die Forderung steht wieder offen.
 */
export function istOffeneForderung(f: { status: string }): boolean {
  return f.status === "open" || f.status === "notified" || f.status === "returned";
}

export type AbrechnungKurz =
  | { art: "fehler" }
  | { art: "stand"; posten: number; summeCents: number; zurueck: number };

/**
 * Der Stand für die Zeile im Konto. `fehler` ist gesetzt, wenn die
 * Forderungen oder die Getränke des Monats sich nicht laden ließen.
 * Die Getränke des laufenden Monats sind noch keine Forderung, zählen aber
 * als ein Posten mit, damit die Summe die ehrliche Zahl ist.
 */
export function abrechnungKurz(eingabe: {
  fehler: boolean;
  forderungen: readonly { status: string; amount_cents: number }[];
  getraenkeLaufendCents: number;
}): AbrechnungKurz {
  if (eingabe.fehler) return { art: "fehler" };
  const offen = eingabe.forderungen.filter(istOffeneForderung);
  return {
    art: "stand",
    posten: offen.length + (eingabe.getraenkeLaufendCents > 0 ? 1 : 0),
    summeCents: offen.reduce((s, f) => s + f.amount_cents, 0) + eingabe.getraenkeLaufendCents,
    zurueck: offen.filter((f) => f.status === "returned").length,
  };
}

/** Hinweis bei zurückgebuchten Lastschriften, im Konto wie in der Abrechnung. */
export function ruecklastschriftText(anzahl: number): string | null {
  if (anzahl <= 0) return null;
  const wer = anzahl === 1 ? "Eine Lastschrift kam zurück" : `${anzahl} Lastschriften kamen zurück`;
  return `${wer} – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.`;
}
