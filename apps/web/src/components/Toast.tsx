"use client";

import { useEffect } from "react";
import { meldungZeigen, type Meldung } from "@/components/Rueckmeldung";

export type { Meldung };

/**
 * Die Rückmeldung nach einer Aktion, unten über der schwebenden Leiste (U16).
 *
 * Gezeigt wird sie am gemeinsamen Ort im Root-Layout (`ToastOrt` in
 * Rueckmeldung.tsx), damit nie zwei Toasts übereinander liegen. Diese
 * Komponente reicht nur die Meldung dorthin weiter, Erfolg wie Fehler.
 */
export function Toast({ meldung }: { meldung: Meldung | null }) {
  useEffect(() => {
    if (meldung) meldungZeigen(meldung);
    // Nur bei einer neuen Meldung, nicht bei jedem Zeichnen
  }, [meldung]);
  return null;
}
