"use client";

import { useLayoutEffect, useRef, type ReactNode } from "react";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import type { Meldung } from "@/components/Rueckmeldung";
import { nichtGehalten } from "@/lib/abschluss";

/** So lange nach dem Wechsel auf „verdrängen“ gilt kein Klick, und nach einem zu frühen noch einmal. */
const RUHE_MS = 400;

/**
 * Sperren in zwei Stufen. Liegen Buchungen im Weg (`zahl`), ist das weder Haken noch Fehler: Derselbe Knopf heißt dann
 * „N Buchungen verdrängen“. Der zweite Klick eines Doppelklicks und eine gehaltene Enter-Taste verdrängen nie.
 */
export function SperrKnopf({ zahl, laeuft, aus, onKlick, ...inhalt }: {
  zahl: number | null;
  laeuft: boolean;
  /** Es fehlt noch etwas. */
  aus: boolean;
  onKlick: () => void;
  ladetext: string;
  erfolg: Meldung | null;
  children: ReactNode;
}) {
  const seit = useRef(0);
  useLayoutEffect(() => { seit.current = performance.now(); }, [zahl, laeuft]);
  return (
    <button
      type="button"
      className={`knopf ${zahl === null ? "haupt" : "gefahr"} gross block`}
      disabled={laeuft || aus}
      onKeyDown={nichtGehalten}
      onClick={(e) => {
        const frueh = zahl !== null && (e.detail > 1 || performance.now() - seit.current < RUHE_MS);
        if (frueh) seit.current = performance.now();
        else onKlick();
      }}
    >
      <KnopfInhalt laedt={laeuft} {...inhalt}>
        {zahl === null ? inhalt.children : `${zahl} ${zahl === 1 ? "Buchung" : "Buchungen"} verdrängen`}
      </KnopfInhalt>
    </button>
  );
}
