"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { monatslaufStarten } from "@/app/admin/finanzen/aktionen";
import { Rueckfrage } from "@/components/Rueckfrage";
import { meldungZeigen } from "@/components/Rueckmeldung";

/**
 * Notweg „Monatslauf jetzt starten“ (Teil 21, W8): Der Monatslauf läuft sonst
 * nachts von selbst. Von Hand nur mit Rückfrage; ein zweiter Lauf im selben
 * Monat ändert nichts (monatslauf_jetzt).
 */
export function MonatslaufStarten() {
  const router = useRouter();
  const [frage, setFrage] = useState(false);
  const [laeuft, starte] = useTransition();

  return (
    <>
      <button type="button" className="knopf leise" onClick={() => setFrage(true)}>Monatslauf jetzt starten</button>
      {frage && (
        <Rueckfrage name="Monatslauf jetzt starten" onAbbrechen={() => setFrage(false)}>
          <p>
            Der Monatslauf läuft sonst in der Nacht von selbst. Er rechnet vergangene Getränkemonate ab, zieht
            fehlende Beiträge nach, legt bei eingeschalteter Automatik den Einzug an und erinnert, wer kein Mandat
            hat. Jetzt starten?
          </p>
          <div className="knopfreihe">
            <button
              data-laden type="button" className="knopf haupt" disabled={laeuft}
              onClick={() => starte(async () => {
                const r = await monatslaufStarten();
                setFrage(false);
                meldungZeigen({ ok: r.ok, text: r.meldung });
                if (r.ok) router.refresh();
              })}
            >
              Ja, starten
            </button>
            <button type="button" className="knopf leise" onClick={() => setFrage(false)}>Abbrechen</button>
          </div>
        </Rueckfrage>
      )}
    </>
  );
}
