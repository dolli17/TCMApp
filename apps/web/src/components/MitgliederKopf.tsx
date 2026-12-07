"use client";

import { useState } from "react";
import { MitgliedAnlegenFenster } from "@/components/MitgliedAnlegenFenster";
import type { Beitragsart } from "@/lib/beitragsarten";

/**
 * Der Knopf „Neues Mitglied“, der das Anlegefenster öffnet (Board VwMitglieder).
 *
 * Eigene Komponente, damit die Mitgliederliste eine Server-Komponente bleiben
 * kann – nur dieser Knopf braucht Zustand. Mit `offen` steht das Fenster beim
 * Laden schon offen (?neu=1 aus „Schnell“ im Eingang).
 */
export function MitgliederKopf({ beitragsarten, offen: anfangs = false }: { beitragsarten: Beitragsart[]; offen?: boolean }) {
  const [offen, setOffen] = useState(anfangs);

  return (
    <>
      <button className="knopf haupt" onClick={() => setOffen(true)}>
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
          <path d="M10 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM3 21a7 7 0 0 1 12-5M18 14v6M15 17h6" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
        Neues Mitglied
      </button>
      {offen && (
        <MitgliedAnlegenFenster beitragsarten={beitragsarten} onSchliessen={() => setOffen(false)} />
      )}
    </>
  );
}
