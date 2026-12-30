/**
 * Geprüftes Konto als Kopfzeile der Anfrage
 *
 * Die Middleware hat vor jeder Seite schon getUser() und ich() gefragt. Sie
 * reicht das Ergebnis hier weiter, damit ichHolen (lib/supabase/server.ts)
 * nicht beides noch einmal fragt. Nur bei GET: Nach einer Aktion wird frisch
 * gelesen, sonst zeigte die Seite den Stand von davor.
 *
 * Wer den Kopf selbst mitschickt, erreicht nichts: Die Middleware setzt oder
 * löscht ihn bei jeder Anfrage, und ihr matcher lässt keine Anfrage aus, die
 * ihn trägt.
 */

import { ichLesen, type Ich } from "@tcm/core";

export const KONTO_KOPF = "x-tcm-konto";

/** ich fehlt auf öffentlichen Seiten und wenn der Aufruf gescheitert ist. */
export interface GeprueftesKonto {
  id: string;
  ich?: Ich;
}

/** Prozent-kodiert, weil Kopfzeilen keine Umlaute tragen. */
export function kontoSchreiben(konto: GeprueftesKonto): string {
  return encodeURIComponent(JSON.stringify(konto));
}

export function kontoLesen(kopf: string | null): GeprueftesKonto | null {
  if (!kopf) return null;
  const { id, ich } = JSON.parse(decodeURIComponent(kopf)) as GeprueftesKonto;
  return { id, ich: ich && ichLesen(ich) };
}
