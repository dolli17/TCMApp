/**
 * Kündigung und Konto löschen (Teil 8; Apple-Regel 5.1.1(v))
 *
 * Zwei Wege, beide im Konto; jede Person geht sie fuer sich:
 *
 *   Kuendigung      kuendigen(p_grund) reicht sie ein, immer zum 31.12. des
 *                   laufenden Jahres. Der Vorstand bestaetigt in der
 *                   Verwaltung (kuendigung_bestaetigen). Bis dahin nimmt die
 *                   Person sie mit kuendigung_zuruecknehmen() zurueck, danach
 *                   nur noch ueber den Vorstand. Kein Text hier darf so
 *                   klingen, als sei die Kuendigung mit dem Einreichen
 *                   erledigt.
 *   Konto loeschen  tut die Person selbst: konto_loeschen_pruefen() nennt,
 *                   was dagegen steht (fertige Saetze, gehen unveraendert
 *                   durch), konto_loeschen(p_bestaetigung) verlangt den
 *                   Nachnamen. Solange die Mitgliedschaft laeuft, steht sie
 *                   selbst dagegen.
 *
 * Die Datenbank traegt das Ende schon beim Einreichen ein; die Bestaetigung
 * aendert es nicht. Ob bestaetigt ist, steht in kuendigung_bestaetigt_am, das
 * mein_profil() noch nicht liefert (profil.ts, Paket 5).
 */

import type { MeineMitgliedschaft } from "./profil";

/** Grenze von kuendigen(p_grund). */
export const KUENDIGUNG_GRUND_MAX = 500;

export const KUENDIGUNG_TEXT = {
  titel: "Mitgliedschaft kündigen",
  erklaerung: [
    "Die Kündigung gilt zum Jahresende, also zum 31.12. dieses Jahres. Bis dahin bleibst du Mitglied.",
    "Der Vorstand bestätigt die Kündigung. Bis dahin kannst du sie hier zurücknehmen, danach nur noch über den Vorstand.",
  ],
  grundLabel: "Grund (freiwillig)",
  absenden: "Kündigung einreichen",
  bestaetigungFrage: "Möchtest du deine Mitgliedschaft wirklich zum Jahresende kündigen?",
  bestaetigen: "Ja, Kündigung einreichen",
  abbrechen: "Abbrechen",
  eingereicht: "Deine Kündigung ist eingereicht. Der Vorstand bestätigt sie noch; bis dahin kannst du sie zurücknehmen.",
  zuruecknehmen: "Kündigung zurücknehmen",
  zuruecknehmenFrage: "Möchtest du deine Kündigung zurücknehmen? Deine Mitgliedschaft läuft dann weiter.",
  zuruecknehmenBestaetigen: "Ja, zurücknehmen",
  zurueckgenommen: "Deine Kündigung ist zurückgenommen. Deine Mitgliedschaft läuft weiter.",
} as const;

export const KONTO_LOESCHEN_TEXT = {
  titel: "Konto löschen",
  erklaerung: [
    "Damit löschst du dein Konto und deine Anmeldung für App und Web. Danach kannst du dich nicht mehr anmelden.",
    "Was der Verein aufbewahren muss, etwa Beiträge und Lastschriften, bleibt so lange erhalten wie vorgeschrieben.",
    "Solange deine Mitgliedschaft läuft, lässt sich das Konto nicht löschen. Kündige sie zuerst; löschen kannst du es, wenn sie zum Jahresende geendet hat.",
  ],
  bestaetigungLabel: "Zur Bestätigung deinen Nachnamen eingeben",
  absenden: "Konto löschen",
  bestaetigungFrage: "Möchtest du dein Konto wirklich löschen? Das lässt sich nicht rückgängig machen.",
  bestaetigen: "Ja, Konto löschen",
  abbrechen: "Abbrechen",
  geloescht: "Dein Konto ist gelöscht.",
} as const;

/** Satz der Datenbank zu einem zu langen Grund. */
export const KUENDIGUNG_GRUND_ZU_LANG = "Der Grund darf höchstens 500 Zeichen lang sein.";

/** Satz der Datenbank (konto_loeschen_pruefen), solange die Mitgliedschaft läuft. */
export const KONTO_LOESCHEN_LAEUFT_NOCH = "Die Mitgliedschaft läuft noch. Bitte zuerst kündigen.";

/** Satz der Datenbank, wenn der Nachname zur Bestätigung nicht passt. */
export const KONTO_LOESCHEN_BESTAETIGUNG_FALSCH = "Zur Bestätigung bitte den Nachnamen eingeben.";

export type KuendigungEingabe = { ok: true; grund: string | null } | { ok: false; meldung: string };

/** Vorpruefung fuer kuendigen(p_grund): leer heisst kein Grund, hoechstens 500 Zeichen. */
export function kuendigungPruefen(grund: string | null | undefined): KuendigungEingabe {
  const t = (grund ?? "").trim();
  if (t.length > KUENDIGUNG_GRUND_MAX) return { ok: false, meldung: KUENDIGUNG_GRUND_ZU_LANG };
  return { ok: true, grund: t || null };
}

/**
 * Vorpruefung fuer konto_loeschen(p_bestaetigung) wie die Datenbank: der
 * Nachname, ohne Ruecksicht auf Gross- und Kleinschreibung und Leerraum
 * aussen.
 */
export function kontoLoeschenPruefen(
  eingabe: string | null | undefined,
  nachname: string,
): { ok: true } | { ok: false; meldung: string } {
  return (eingabe ?? "").trim().toLowerCase() === nachname.toLowerCase()
    ? { ok: true }
    : { ok: false, meldung: KONTO_LOESCHEN_BESTAETIGUNG_FALSCH };
}

export type KuendigungStandArt = "laeuft" | "eingereicht" | "bestaetigt" | "beendet";

export interface KuendigungStand {
  stand: KuendigungStandArt;
  /** Zeile im Konto. */
  text: string;
  /** Die Person kann die Kuendigung selbst zuruecknehmen. */
  zuruecknehmbar: boolean;
  /** Die Person kann kuendigen. */
  kuendbar: boolean;
}

const BERLIN_TAG = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" });

function tag(wert: string | Date): string {
  return typeof wert === "string" ? wert.slice(0, 10) : BERLIN_TAG.format(wert);
}

/** "2026-12-31" -> "31.12.2026" */
function datum(iso: string): string {
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

/**
 * Der Stand der Kuendigung fuer die Zeile im Konto, aus
 * mein_profil().mitgliedschaft. Ohne Mitgliedschaft null.
 *
 *   laeuft       kein Ende eingetragen, kuendbar
 *   eingereicht  gekuendigt_am gesetzt, noch nicht bestaetigt, zuruecknehmbar
 *   bestaetigt   vom Vorstand bestaetigt; auch ein Ende, das der Vorstand
 *                ohne Kuendigung eingetragen hat
 *   beendet      das Ende liegt vor heute (das Ende ist der letzte Tag)
 */
export function kuendigungStand(
  mitgliedschaft: Pick<MeineMitgliedschaft, "ende" | "gekuendigt_am" | "kuendigung_bestaetigt_am"> | null,
  heute: string | Date = new Date(),
): KuendigungStand | null {
  if (!mitgliedschaft) return null;
  const { ende, gekuendigt_am, kuendigung_bestaetigt_am } = mitgliedschaft;
  if (ende && ende.slice(0, 10) < tag(heute)) {
    return { stand: "beendet", text: `Mitgliedschaft beendet am ${datum(ende)}`, zuruecknehmbar: false, kuendbar: false };
  }
  if (gekuendigt_am && !kuendigung_bestaetigt_am) {
    return {
      stand: "eingereicht",
      text: ende
        ? `Kündigung zum ${datum(ende)} eingereicht, der Vorstand bestätigt sie noch`
        : "Kündigung eingereicht, der Vorstand bestätigt sie noch",
      zuruecknehmbar: true,
      kuendbar: false,
    };
  }
  if (gekuendigt_am) {
    return {
      stand: "bestaetigt",
      text: ende ? `Kündigung zum ${datum(ende)} vom Vorstand bestätigt` : "Kündigung vom Vorstand bestätigt",
      zuruecknehmbar: false,
      kuendbar: false,
    };
  }
  if (ende) {
    return { stand: "bestaetigt", text: `Mitgliedschaft endet am ${datum(ende)}`, zuruecknehmbar: false, kuendbar: false };
  }
  return { stand: "laeuft", text: "Nicht gekündigt", zuruecknehmbar: false, kuendbar: true };
}
