import { lkNormalisieren } from "./mitspielerFilter";

/**
 * LK und nuLiga-ID - im Onboarding und danach im Konto (Vereinsentscheidung
 * vom 02.11.2026). Beide Stellen schreiben über person_aendern(p_aenderung)
 * und prüfen hier dasselbe vor dem Senden.
 */

/** Höchstlänge der nuLiga-ID, wie personen_nuliga_id_laenge sie prüft. */
export const NULIGA_ID_MAX = 40;

export const NULIGA_ID_FEHLER = `Die nuLiga-ID darf höchstens ${NULIGA_ID_MAX} Zeichen haben.`;

/** Warum die LK zählt - steht im Konto über dem Formular. */
export const LK_WICHTIG_TEXT = "Die LK bestimmt, welche Mitspielersuchen du siehst.";

/** Die Tennis-Angaben einer Person, wie mein_profil sie liefert. */
export interface TennisAngaben {
  lk: string | null;
  nuliga_id: string | null;
}

/** Die Änderung für person_aendern. Leere Eingabe heißt null. */
export interface TennisAenderung {
  lk: string | null;
  nuliga_id: string | null;
}

export type TennisEingabe = { ok: true; aenderung: TennisAenderung } | { ok: false; meldung: string };

/**
 * Eingaben prüfen und normalisieren. Es gehen immer beide Werte an die
 * Datenbank; null löscht den Wert.
 */
export function tennisEingabePruefen(eingabe: {
  lk: string | null | undefined;
  nuliga_id: string | null | undefined;
}): TennisEingabe {
  const lk = lkNormalisieren(eingabe.lk);
  if (!lk.ok) return { ok: false, meldung: lk.meldung };
  const nuliga = (eingabe.nuliga_id ?? "").trim();
  if (nuliga.length > NULIGA_ID_MAX) return { ok: false, meldung: NULIGA_ID_FEHLER };
  return {
    ok: true,
    aenderung: { lk: lk.wert, nuliga_id: nuliga === "" ? null : nuliga },
  };
}

/** "LK14,5 · nuLiga 12345678" oder "Noch keine Angaben". */
export function tennisKurzfassung(t: TennisAngaben | null | undefined): string {
  const teile: string[] = [];
  const lk = t?.lk?.trim();
  const nuliga = t?.nuliga_id?.trim();
  if (lk) teile.push(lk);
  if (nuliga) teile.push(`nuLiga ${nuliga}`);
  return teile.length > 0 ? teile.join(" · ") : "Noch keine Angaben";
}
