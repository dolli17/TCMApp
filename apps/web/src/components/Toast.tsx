"use client";

import { useEffect } from "react";
import { meldungZeigen, type Meldung, type ToastAktion } from "@/components/Rueckmeldung";

export type { Meldung };

/**
 * Die Rückmeldung nach einer Aktion, unten über der schwebenden Leiste (U16).
 *
 * Gezeigt wird sie am gemeinsamen Ort im Root-Layout (`ToastOrt` in
 * Rueckmeldung.tsx), damit nie zwei Toasts übereinander liegen. Diese
 * Komponente reicht nur die Meldung dorthin weiter, Erfolg wie Fehler.
 * `onSchliessen` bleibt für Aufrufer, die ihren Zustand selbst leeren.
 */
export function Toast({ meldung, aktion }: {
  meldung: Meldung | null;
  onSchliessen?: () => void;
  aktion?: ToastAktion;
}) {
  useEffect(() => {
    if (meldung) meldungZeigen(meldung, aktion);
    // Nur bei einer neuen Meldung, nicht bei jedem Zeichnen
  }, [meldung]);
  return null;
}
