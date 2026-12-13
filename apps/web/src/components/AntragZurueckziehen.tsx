"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { antragZurueckziehen } from "@/app/antrag/aktionen";
import { Rueckfrage } from "@/components/Rueckfrage";
import { Rueckmeldung, meldungZeigen } from "@/components/Rueckmeldung";

/**
 * „Antrag zurückziehen“ unter dem eigenen offenen Antrag (Teil 21, W7), mit
 * Rückfrage. Danach steht auf der Seite wieder das Formular.
 */
export function AntragZurueckziehen({ antragId }: { antragId: string }) {
  const router = useRouter();
  const [frage, setFrage] = useState(false);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <>
      {meldung && <Rueckmeldung meldung={meldung} />}
      <button type="button" className="gefahr-link" onClick={() => { setMeldung(null); setFrage(true); }}>
        Antrag zurückziehen
      </button>
      {frage && (
        <Rueckfrage name="Antrag zurückziehen" gefahr onAbbrechen={() => setFrage(false)}>
          <p>Der Antrag wird gelöscht, der Vorstand sieht ihn nicht mehr. Wirklich zurückziehen?</p>
          <div className="knopfreihe">
            <button
              data-laden type="button" className="knopf gefahr" disabled={laeuft}
              onClick={() => starte(async () => {
                const r = await antragZurueckziehen(antragId);
                setFrage(false);
                if (r.ok) {
                  meldungZeigen({ ok: true, text: r.meldung });
                  router.refresh();
                } else {
                  setMeldung({ ok: false, text: r.meldung });
                }
              })}
            >
              Ja, zurückziehen
            </button>
            <button type="button" className="knopf leise" onClick={() => setFrage(false)}>Nein</button>
          </div>
        </Rueckfrage>
      )}
    </>
  );
}
