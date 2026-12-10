"use client";

import { useState, useTransition } from "react";
import { zugangPausieren } from "@/app/konto/aktionen";
import { meldungZeigen } from "@/components/Rueckmeldung";

/**
 * Schalter „Zugang pausieren“ im Konto des Elternteils, solange ein Kind
 * gewählt ist (Teil 21, W2). Der Stand kommt aus mein_profil
 * (zugang_pausiert_am); geschaltet wird über kinderzugang_pausieren.
 */
export function ZugangPausieren({ vorname, pausiert }: { vorname: string; pausiert: boolean }) {
  const [an, setAn] = useState(pausiert);
  const [laeuft, starte] = useTransition();

  function umschalten() {
    const neu = !an;
    setAn(neu);
    starte(async () => {
      const e = await zugangPausieren(neu);
      if (!e.ok) setAn(!neu);
      meldungZeigen({ ok: e.ok, text: e.meldung });
    });
  }

  return (
    <div className="einwilligungs-karten zugang-pausieren">
      <div className="einstellung">
        <span className="titel" id="zugang-pausieren-titel">Zugang pausieren</span>
        <span className="beschreibung">
          {an
            ? `${vorname} kann sich gerade nicht anmelden. Buchungen und Daten bleiben.`
            : `Solange der Zugang pausiert ist, kann sich ${vorname} nicht anmelden.`}
        </span>
        <span className="schalter-platz">
          <input
            type="checkbox"
            role="switch"
            className="schalter-feld"
            aria-labelledby="zugang-pausieren-titel"
            checked={an}
            disabled={laeuft}
            onChange={umschalten}
          />
        </span>
      </div>
    </div>
  );
}
