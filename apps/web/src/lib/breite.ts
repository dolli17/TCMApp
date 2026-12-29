import { useSyncExternalStore } from "react";

const RECHNER = "(min-width: 1024px)";

/** Ab 1024 px gilt die Ansicht für den Rechner: Das Blatt steht neben dem Plan, die Verwaltung ist vollständig. */
export const amRechner = () => window.matchMedia(RECHNER).matches;

function beiWechsel(melden: () => void) {
  const breite = window.matchMedia(RECHNER);
  breite.addEventListener("change", melden);
  return () => breite.removeEventListener("change", melden);
}

/**
 * Dasselbe beim Zeichnen. Der Server kennt die Breite nicht und zeichnet wie am Handy: So steht dort nie kurz ein
 * Knopf, der gleich keiner mehr ist.
 */
export const useAmRechner = () => useSyncExternalStore(beiWechsel, amRechner, () => false);
