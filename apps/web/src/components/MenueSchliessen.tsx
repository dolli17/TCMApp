"use client";

import { useEffect } from "react";

/** Aufklappmenüs als <details>; reine Aufklapptexte (Beispiele, Hinweise) bleiben offen. */
const MENUES = "details:is(.filter-menue, .akte-mehr, .mehr-menue, .person-umschalter)[open]";

/**
 * Schließt aufgeklappte Menüs, sobald man daneben klickt oder Escape drückt –
 * so wie man es von Menüs kennt. Ein <details> bleibt sonst offen, bis man
 * erneut auf seinen Knopf trifft. Hängt einmal im Root-Layout und zeichnet nichts.
 */
export function MenueSchliessen() {
  useEffect(() => {
    function klick(e: PointerEvent) {
      const ziel = e.target as Node | null;
      document.querySelectorAll<HTMLDetailsElement>(MENUES).forEach((d) => {
        if (!ziel || !d.contains(ziel)) d.open = false;
      });
    }
    function taste(e: KeyboardEvent) {
      if (e.key !== "Escape") return;
      document.querySelectorAll<HTMLDetailsElement>(MENUES).forEach((d) => {
        const fokusDrin = d.contains(document.activeElement);
        d.open = false;
        if (fokusDrin) d.querySelector("summary")?.focus();
      });
    }
    document.addEventListener("pointerdown", klick);
    document.addEventListener("keydown", taste);
    return () => {
      document.removeEventListener("pointerdown", klick);
      document.removeEventListener("keydown", taste);
    };
  }, []);
  return null;
}
