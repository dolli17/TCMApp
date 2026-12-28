"use client";

import { useLayoutEffect, useRef, useState, useTransition } from "react";
import { ausloeser } from "@/components/KnopfBewegung";
import { meldungZeigen, mitAntwort, type Ergebnis, type Meldung } from "@/components/Rueckmeldung";

/**
 * Speichern, und danach geht das Blatt zu oder das Formular weicht (docs/design/web.md, „Laden und Ergebnis“).
 *
 * Der geklickte Knopf zeigt erst den Haken, dann kommt `danach`: KnopfInhalt braucht dafür `laedt` und die
 * `meldung` als `erfolg`. Gehört die Antwort zu einem Blatt, das inzwischen zu ist, gibt es nur noch den Toast.
 * `danach` schlösse sonst eines, das jemand derweil geöffnet hat.
 */
export function useAbschluss() {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();

  /** `sonst`: was bei einem Fehler zugeht, etwa die Rückfrage. Das Formular bleibt sonst, wie es ist. */
  function abschicken(aktion: () => Promise<Ergebnis>, danach: () => void, sonst?: () => void) {
    const knopf = ausloeser();
    starte(async () => {
      const e = await mitAntwort(aktion());
      const neu: Meldung = { ok: e.ok, text: e.meldung };
      if (!knopf?.isConnected) return meldungZeigen(neu);
      if (!e.ok) {
        sonst?.();
        return setMeldung(neu);
      }
      if (e.sofort) {
        danach();
        return meldungZeigen(neu);
      }
      setMeldung({ ...neu, amKnopf: !e.mehr, danach: (jetzt) => { setMeldung(null); if (jetzt) danach(); } });
    });
  }

  return { meldung, setMeldung, laeuft, starte, abschicken };
}

/**
 * Nach dem Speichern ist der neue Stand sofort da. Blatt oder Karte zeigen aber noch den alten, bis der Haken stand:
 * Sonst hieße der Knopf plötzlich anders oder rutschte weg.
 */
export function useGehalten<T>(wert: T, meldung: Meldung | null): T {
  const alt = useRef(wert);
  const halten = !!meldung?.danach;
  useLayoutEffect(() => { if (!halten) alt.current = wert; });
  return halten ? alt.current : wert;
}
