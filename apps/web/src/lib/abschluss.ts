"use client";

import { useLayoutEffect, useRef, useState, useTransition, type FormEvent } from "react";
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
      // Zu ist es schon, bevor React es abbaut: „close“ kommt erst danach.
      if (!knopf?.isConnected || knopf.closest("dialog:not([open])")) return meldungZeigen(neu);
      if (!e.ok) {
        sonst?.();
        return setMeldung(neu);
      }
      if (e.sofort) {
        danach();
        return setMeldung(neu); // Toast der Rueckmeldung, die dafür stehen bleiben muss: Beim nächsten Ergebnis geht er wieder
      }
      setMeldung({ ...neu, amKnopf: !e.mehr, danach: (jetzt) => { setMeldung(null); if (jetzt) danach(); } });
    });
  }

  /** Dasselbe als `onSubmit`. Nicht als `action`: React leerte die Felder danach auch bei einem Fehler. */
  const absenden = (aktion: (fd: FormData) => Promise<Ergebnis>, danach: () => void) => (ev: FormEvent<HTMLFormElement>) => {
    ev.preventDefault();
    const form = ev.currentTarget, fd = new FormData(form), geaendert = form.dataset.geaendert;
    // Mit dem Abschicken vergisst das Fenster die Eingaben (useVerwerfenFrage). Nach einem Fehler gibt es sie noch.
    abschicken(() => aktion(fd), danach, () => { if (geaendert != null) form.dataset.geaendert = geaendert; });
  };

  return { meldung, setMeldung, laeuft, starte, abschicken, absenden };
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
