/**
 * Rollen im Verein
 *
 * Vorstand, App Admin und Platzwart stehen in der Tabelle rollen (Enum
 * rolle). Trainer und Mannschaftsfuehrer gibt es nicht mehr.
 *
 * Reine Darstellung. Was eine Rolle darf, entscheidet die Datenbank
 * (private.hat_volle_rechte fuer volle Rechte, private.darf_plaetze fuer die
 * Plaetze). Fuer die eigene Person gilt ich().volle_rechte (ich.ts); die
 * Funktionen hier sind fuer die Anzeige fremder Personen.
 */

import type { Enums } from "./client";

export type Rolle = Enums<"rolle">;

export interface RollenInfo {
  rolle: Rolle;
  label: string;
  beschreibung: string;
  /** Sieht und aendert alles. */
  vollRechte: boolean;
  /** Sperren, Serien und fremde Buchungen verwalten. */
  platzRechte: boolean;
  /**
   * Nur fuer eine Person mit Zugang (Konto zum Anmelden). Die Datenbank lehnt
   * die Rolle sonst ab (rolle_setzen: "Vorstand oder App Admin wird nur, wer
   * einen Zugang hat.").
   */
  brauchtZugang: boolean;
}

/** Die vergebbaren Rollen in der Reihenfolge, in der die Oberflaeche sie zeigt. */
export const ROLLEN: readonly RollenInfo[] = [
  {
    rolle: "vorstand",
    label: "Vorstand",
    beschreibung: "Volle Rechte: Mitglieder, Beiträge, Serien, Einstellungen und jede fremde Buchung.",
    vollRechte: true,
    platzRechte: true,
    brauchtZugang: true,
  },
  {
    rolle: "app_admin",
    label: "App Admin",
    beschreibung: "Volle Rechte wie der Vorstand, für die technische Betreuung der App.",
    vollRechte: true,
    platzRechte: true,
    brauchtZugang: true,
  },
  {
    rolle: "platzwart",
    label: "Platzwart",
    beschreibung:
      "Kümmert sich um die Plätze: Sperren, Serien und fremde Buchungen. Keine Mitglieder, Kasse oder Einstellungen.",
    vollRechte: false,
    platzRechte: true,
    brauchtZugang: false,
  },
];

const VOLL: readonly string[] = ROLLEN.filter((r) => r.vollRechte).map((r) => r.rolle);

const PLATZ: readonly string[] = ROLLEN.filter((r) => r.platzRechte).map((r) => r.rolle);

/** Vorstand oder App Admin: darf alles. Fuer die eigene Person gilt ich().volle_rechte. */
export function hatVolleRechte(rollen: readonly string[]): boolean {
  return rollen.some((r) => VOLL.includes(r));
}

/** Vorstand, App Admin oder Platzwart: darf Sperren, Serien und fremde Buchungen verwalten. */
export function hatPlatzRechte(rollen: readonly string[]): boolean {
  return rollen.some((r) => PLATZ.includes(r));
}

/** Bezeichnung einer Rolle; Unbekanntes bleibt als Text stehen. */
export function rollenLabel(rolle: string): string {
  return ROLLEN.find((r) => r.rolle === rolle)?.label ?? rolle;
}

/** Die Rollen einer Person als Marken, in der Reihenfolge von ROLLEN. */
export function rollenMarken(rollen: readonly string[] | null | undefined): string[] {
  const liste = rollen ?? [];
  return ROLLEN.filter((r) => liste.includes(r.rolle)).map((r) => r.label);
}
