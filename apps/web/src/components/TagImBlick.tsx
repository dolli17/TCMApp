"use client";

import { useEffect } from "react";

/**
 * Holt den gewählten Tag der Tagesleiste in den sichtbaren Bereich. Die Leiste
 * reicht so weit wie die Vorlaufzeit; ohne das stünde etwa der 12. außerhalb
 * und keine Kachel wäre markiert.
 */
export function TagImBlick({ datum }: { datum: string }) {
  useEffect(() => {
    const kachel = document.querySelector<HTMLElement>('.datums-kacheln [aria-current="date"]');
    const leiste = kachel?.parentElement;
    if (!kachel || !leiste) return;
    const rechts = kachel.offsetLeft + kachel.offsetWidth - leiste.clientWidth;
    if (kachel.offsetLeft < leiste.scrollLeft) leiste.scrollLeft = kachel.offsetLeft;
    else if (rechts > leiste.scrollLeft) leiste.scrollLeft = rechts;
  }, [datum]);
  return null;
}
