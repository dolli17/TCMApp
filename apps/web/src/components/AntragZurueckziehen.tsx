"use client";

import { useState, type ReactNode } from "react";
import { antragZurueckziehen } from "@/app/antrag/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "@/components/Rueckfrage";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { istAlt, mitNeuemStand, neuLaden, useStand } from "@/lib/finanzen";

/**
 * Der eigene offene Antrag (`children`) mit „Antrag zurückziehen“ darunter (Teil 21, W7), mit Rückfrage. Ohne offenen
 * Antrag steht da `sonst`, meist wieder das Formular. Das entscheidet dieses Bauteil und nicht die Seite: Die nähme den
 * Antrag schon weg, bevor der Haken steht.
 */
export function AntragZurueckziehen({ sonst, ...neu }: { antraege: { antrag_id: string }[]; children: ReactNode; sonst: ReactNode }) {
  const { meldung, laeuft, abschicken } = useAbschluss("eigener Antrag");
  const { antraege: [antrag], children } = useGehalten(neu, meldung);
  const [frage, setFrage] = useState(false);
  const zu = () => setFrage(false);
  useStand(neu.antraege);

  if (!antrag) return sonst;
  const zurueckziehen = () => abschicken(async () => {
    const e = await mitNeuemStand(
      antragZurueckziehen(antrag.antrag_id),
      "Sieh unter „Mitglied werden“ nach, ob „Dein Antrag“ noch dasteht, bevor du es noch einmal versuchst.",
    );
    if (e.ok) void neuLaden(); // ging derweil jemand weiter, verwirft Next die Seite aus der Antwort
    return e;
  }, zu, undToast(zu));

  return (
    <section className="gruppen-abschnitt" aria-labelledby="h-antrag">
      {children}
      <button type="button" className="gefahr-link" onClick={() => istAlt() || setFrage(true)} {...gesperrt(laeuft)}>
        Antrag zurückziehen
      </button>
      {frage && (
        <Rueckfrage name="Antrag zurückziehen" gefahr onAbbrechen={zu}>
          <p>Der Antrag wird gelöscht, der Vorstand sieht ihn nicht mehr. Wirklich zurückziehen?</p>
          <div className="knopfreihe">
            <button type="button" className="knopf gefahr" disabled={laeuft} onClick={zurueckziehen}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird zurückgezogen…">Ja, zurückziehen</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise" onClick={zu} {...gesperrt(laeuft, meldung)}>Nein</button>
          </div>
        </Rueckfrage>
      )}
    </section>
  );
}
