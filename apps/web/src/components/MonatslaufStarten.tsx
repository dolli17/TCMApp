"use client";

import { useState } from "react";
import { monatslaufStarten } from "@/app/admin/finanzen/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "@/components/Rueckfrage";
import { gesperrt, undToast, useAbschluss } from "@/lib/abschluss";
import { mitNeuemStand } from "@/lib/finanzen";

/**
 * Notweg „Monatslauf jetzt starten“ (Teil 21, W8): Der Monatslauf läuft sonst
 * nachts von selbst. Von Hand nur mit Rückfrage; ein zweiter Lauf im selben
 * Monat ändert nichts (monatslauf_jetzt).
 */
export function MonatslaufStarten() {
  const [frage, setFrage] = useState(false);
  const { meldung, laeuft, abschicken } = useAbschluss();
  const zu = () => setFrage(false);

  return (
    <>
      <button type="button" className="knopf leise" onClick={() => setFrage(true)} {...gesperrt(laeuft)}>Monatslauf jetzt starten</button>
      {frage && (
        <Rueckfrage name="Monatslauf jetzt starten" onAbbrechen={zu}>
          <p>
            Der Monatslauf läuft sonst in der Nacht von selbst. Er rechnet vergangene Getränkemonate ab, zieht
            fehlende Beiträge nach, legt bei eingeschalteter Automatik den Einzug an und erinnert, wer kein Mandat
            hat. Jetzt starten?
          </p>
          <div className="knopfreihe">
            <button
              type="button" className="knopf haupt" disabled={laeuft}
              onClick={() => abschicken(() => mitNeuemStand(
                monatslaufStarten(),
                "Der Monatslauf kann trotzdem durch sein. Noch einmal starten schadet nicht: Ein zweiter Lauf im selben Monat ändert nichts.",
              ), zu, undToast(zu))}
            >
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gestartet…">Ja, starten</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise" onClick={zu} {...gesperrt(laeuft, meldung)}>Abbrechen</button>
          </div>
        </Rueckfrage>
      )}
    </>
  );
}
