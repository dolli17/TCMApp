"use client";

import { useEffect, useRef, useState } from "react";
import { formatCents } from "@tcm/core";

/**
 * Ein Betrag, der zum neuen Wert hochzählt, statt umzuspringen (etwa „Dein
 * Monat“ nach dem Eintragen eines Getränks). Beim ersten Anzeigen und bei
 * reduzierter Bewegung steht er sofort da.
 */
export function Hochzaehlen({ cents }: { cents: number }) {
  const [wert, setWert] = useState(cents);
  const vorher = useRef(cents);
  useEffect(() => {
    const von = vorher.current;
    vorher.current = cents;
    if (von === cents) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) { setWert(cents); return; }
    const beginn = performance.now();
    const DAUER = 600;
    let bild = 0;
    const schritt = (t: number) => {
      const p = Math.min(1, (t - beginn) / DAUER);
      setWert(Math.round(von + (cents - von) * (1 - Math.pow(1 - p, 3))));
      if (p < 1) bild = requestAnimationFrame(schritt);
    };
    bild = requestAnimationFrame(schritt);
    return () => { cancelAnimationFrame(bild); setWert(cents); };
  }, [cents]);
  return <>{formatCents(wert)}</>;
}
