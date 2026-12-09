/**
 * Beschreibungen der Merkmale in der richtigen Anrede (U71).
 *
 * Die Beschreibung eines Merkmals steht in der Datenbank
 * (merkmalsarten.beschreibung, geliefert von meine_merkmale() und
 * person_merkmale() als code und beschreibung) und ist fuer beide Sichten
 * dieselbe. Das passt nicht immer: im Konto liest das Mitglied ueber sich
 * selbst und wird geduzt, in der Verwaltung liest der Vorstand ueber jemand
 * anderen.
 *
 * Fuer die Merkmale, deren Ausgangstext eine Sicht nicht trifft, steht hier
 * der Text je Sicht. Alles andere - auch was der Vorstand selbst anlegt -
 * zeigt weiter die Beschreibung aus der Datenbank. Aendert der Vorstand den
 * Text eines dieser Merkmale, gilt seiner, sobald er nicht mehr der
 * Ausgangstext ist (siehe AUSGANG).
 *
 * mailbenachrichtigung (20270101002600_benachrichtigungen.sql) ist neutral
 * geschrieben und passt fuer beide Sichten; es braucht keinen Ersatz.
 */

export type MerkmalSicht = "mitglied" | "verwaltung";

/** Die Ausgangstexte aus Seed und Migrationen, an denen ein Ersatz haengt. Der Test prueft sie. */
export const MERKMAL_AUSGANG: Readonly<Record<string, string>> = {
  foto:
    "Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? " +
    "Bei Minderjährigen erteilt der Elternteil die Einwilligung.",
};

const ERSATZ: Record<string, Partial<Record<MerkmalSicht, string>>> = {
  foto: {
    mitglied:
      "Dürfen wir dich auf Fotos der Website, in Aushängen und in der Presse zeigen? " +
      "Bei Minderjährigen willigt der Elternteil ein.",
  },
};

/** Die Beschreibung eines Merkmals (code, beschreibung aus meine_merkmale) in der Anrede der Sicht. */
export function merkmalBeschreibung(code: string, beschreibung: string | null, sicht: MerkmalSicht): string {
  if (beschreibung == null) return "";
  const ersatz = ERSATZ[code]?.[sicht];
  const ausgang = MERKMAL_AUSGANG[code];
  if (ersatz && ausgang && beschreibung.trim() === ausgang) return ersatz;
  return beschreibung;
}
