/**
 * Datenbankfehler in verstaendliche Saetze uebersetzen
 *
 * Die RPCs werfen bereits deutsche Meldungen. Was durchkommt, sind die Faelle,
 * die direkt von Postgres stammen - Constraint-Verletzungen, die kein
 * PL/pgSQL-Code abgefangen hat. "conflicting key value violates exclusion
 * constraint belegungen_keine_ueberschneidung" hilft niemandem an der Theke
 * weiter.
 *
 * Meldungen der Datenbank gehen sonst unveraendert durch. Am Wortlaut erkannt
 * wird nur an zwei Stellen: isSlotConflict und istHandelnAbgelehnt (unten).
 * Beide Wortlaute stehen als Konstante hier; ein Test prueft, dass sie in den
 * Migrationen stehen.
 */

export interface PostgresLikeError {
  code?: string;
  message?: string;
  details?: string | null;
  hint?: string | null;
}

/**
 * Constraints, deren Verletzung einen Client roh erreichen kann: Eindeutigkeit
 * und Ausschluss, die zwei gleichzeitige Aufrufe trotz Vorpruefung in der RPC
 * verletzen koennen. Wo die Datenbank fuer denselben Fall schon einen Satz
 * hat, steht hier derselbe Wortlaut. Was eine RPC selbst abfaengt (eigener
 * Ausnahme-Block, on conflict, Sperre), steht nicht hier.
 *
 * Exportiert nur fuer den Test, der prueft, dass jeder Name in den
 * Migrationen vorkommt (errors.test.ts).
 */
export const CONSTRAINT_TEXTE: Readonly<Record<string, string>> = {
  // Personen und Mitgliedschaft
  personen_email_key: "Diese E-Mail-Adresse ist schon vergeben.",
  personen_nuliga_id_key: "Diese nuLiga-ID ist schon vergeben.",
  mitgliedschaften_ohne_ueberschneidung: "Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.",
  vertretungen_eine_je_person: "Diese Person wird bereits von jemand anderem vertreten.",
  // Beitraege und Geld
  beitragszuordnungen_ohne_ueberschneidung:
    "Für diesen Zeitraum hat die Mitgliedschaft schon eine Beitragsart. Bitte lade die Seite neu.",
  forderungen_eine_je_zuordnung_und_zeitraum: "Für diesen Zeitraum gibt es bereits eine Forderung.",
  mandate_eines_je_person: "Für diese Person gibt es schon ein Mandat. Bitte lade die Seite neu.",
  lastschrift_posten_forderung_gilt: "Diese Forderung ist bereits in einem Einzug enthalten.",
  rueckgaben_eine_je_lastschrift: "Für diese Lastschrift ist schon eine Rückgabe erfasst.",
  // Plaetze
  belegungen_keine_ueberschneidung: "Dieser Platz ist zu der Zeit bereits belegt.",
  mitspieler_person_einmal: "Diese Person spielt bei der Buchung schon mit.",
  // Veranstaltungen
  anmeldungen_eine_je_person: "Dieses Mitglied ist schon angemeldet.",
};

const CODE_TEXTE: Record<string, string> = {
  "23P01": "Dieser Platz ist zu der Zeit bereits belegt.",
  "23505": "Dieser Eintrag existiert bereits.",
  "23503": "Ein verknüpfter Datensatz fehlt oder wird noch verwendet.",
  "23514": "Die Eingabe verletzt eine Regel.",
  "42501": "Dafür fehlt dir die Berechtigung.",
  "22023": "Die Eingabe ist ungültig.",
  P0002: "Der gesuchte Datensatz wurde nicht gefunden.",
};

/**
 * Kein Netz oder der Server antwortet nicht. supabase-js meldet das nicht als
 * eigenen Code, sondern reicht den Text des fehlgeschlagenen fetch durch -
 * je nach Laufzeit anders formuliert (Node, Chrome, Firefox, Safari, RN).
 */
const VERBINDUNG = /fetch failed|failed to fetch|networkerror|network request failed|load failed|econnrefused|econnreset|enotfound|etimedout|socket hang up/i;

export const VERBINDUNGSFEHLER_TEXT =
  "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut.";

/** Was übrig bleibt, wenn keine Regel greift: kein englischer Rohtext. */
export const ALLGEMEINER_FEHLER_TEXT = "Das hat nicht geklappt. Bitte versuche es erneut.";

/** Ist der Fehler ein Verbindungsproblem und kein Fehler in der Sache? */
export function isNetworkError(error: PostgresLikeError | null | undefined): boolean {
  if (!error) return false;
  return VERBINDUNG.test(`${error.message ?? ""} ${error.details ?? ""}`);
}

export function translateDbError(error: PostgresLikeError | null | undefined): string {
  if (!error) return "Unbekannter Fehler.";

  if (isNetworkError(error)) return VERBINDUNGSFEHLER_TEXT;

  const haystack = `${error.message ?? ""} ${error.details ?? ""}`;

  for (const [constraint, text] of Object.entries(CONSTRAINT_TEXTE)) {
    if (haystack.includes(constraint)) return text;
  }

  // Meldungen aus den RPCs sind bereits fuer Menschen geschrieben und enden
  // auf einen Punkt. Die werden unveraendert durchgereicht.
  const message = error.message?.trim();
  if (message && /[.!?]$/.test(message) && !message.includes("violates")) {
    return message;
  }

  if (error.code && CODE_TEXTE[error.code]) return CODE_TEXTE[error.code]!;

  // Ein technischer Text ohne bekannten Code ("permission denied for table",
  // PostgREST-Meldungen) hilft niemandem. Er gehört ins Log, nicht vor Augen.
  return message ? ALLGEMEINER_FEHLER_TEXT : "Unbekannter Fehler.";
}

/** Satz der Datenbank, wenn der Platz zu der Zeit schon belegt ist. */
export const PLATZ_BELEGT_TEXT = "Dieser Platz ist zu der Zeit bereits belegt.";

/**
 * Satz der Datenbank, wenn der Kopf x-tcm-person eine Person nennt, fuer die
 * nicht (mehr) gehandelt werden darf (private.betroffene_person).
 */
export const HANDELN_ABGELEHNT_TEXT = "Für diese Person darfst du nicht handeln.";

/** War es ein Konflikt mit einer bestehenden Buchung? Dann laedt der Plan neu. */
export function isSlotConflict(error: PostgresLikeError | null | undefined): boolean {
  if (!error) return false;
  return error.code === "23P01" || (error.message?.includes(PLATZ_BELEGT_TEXT) ?? false);
}

/**
 * Hat die Datenbank das Handeln fuer die gewaehlte Person abgelehnt, etwa weil
 * die Vertretung zwischen zwei Aufrufen geendet hat? Dann setzt der Client den
 * Umschalter auf die eigene Person zurueck (ich.ts).
 */
export function istHandelnAbgelehnt(error: PostgresLikeError | null | undefined): boolean {
  if (!error) return false;
  // Genau der Satz: Im Antrag steht derselbe Satz mit dem Namen davor
  // ("Kai Elternteil: ..."). Das betrifft eine Person im Antrag, nicht den
  // Umschalter.
  return error.code === "42501" && error.message?.trim() === HANDELN_ABGELEHNT_TEXT;
}
