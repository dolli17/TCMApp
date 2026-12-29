"use client";

import { useState } from "react";
import { FensterKnopf } from "@/components/FensterKnopf";
import { ForderungAnlegen, type PersonWahl } from "@/components/ForderungAnlegen";
import { Listenzeile } from "@/components/Listenzeile";
import { gesperrt, useAbschluss } from "@/lib/abschluss";
import { istAlt, neuLaden, useStand } from "@/lib/finanzen";

/**
 * „Von Hand“ als Zeile und, mit `alsKnopf`, als Knopf im Kopf der Finanzen
 * (TCM-67).
 */
export function ForderungVonHand({
  personen,
  alsKnopf = false,
  nachrangig = false,
  anfangsOffen = false,
  vorwahl,
}: {
  personen: PersonWahl[];
  alsKnopf?: boolean;
  nachrangig?: boolean;
  /** Beim Laden schon offen (?neu=1 aus Eingang oder Akte der Person) */
  anfangsOffen?: boolean;
  /** Die Person steht schon im Feld (?person=…) */
  vorwahl?: string;
}) {
  const [offen, setOffen] = useState(anfangsOffen);
  const abschluss = useAbschluss();
  const { meldung, setMeldung, laeuft, starte } = abschluss;
  useStand(personen);
  const oeffnen = () => { setMeldung(null); setOffen(!istAlt()); };

  function schliessen() {
    setOffen(false);
    // Auch nach einem Fehler kann sie angelegt sein. Bis die Liste das zeigt, geht das Blatt nicht wieder auf.
    if (laeuft || meldung) starte(neuLaden);
  }

  return (
    <>
      {alsKnopf ? (
        <button type="button" className={nachrangig ? "knopf leise" : "knopf haupt"} onClick={oeffnen} {...gesperrt(laeuft)}>
          <span aria-hidden="true">+</span> Forderung anlegen
        </button>
      ) : (
        <Listenzeile
          titel="Forderung anlegen"
          kontext="Von Hand · etwa ein Schlüssel oder eine Nachberechnung"
          onClick={oeffnen}
          gesperrt={laeuft}
        />
      )}
      {offen && (
        <FensterKnopf titel="Forderung von Hand" offen onSchliessen={schliessen}>
          <ForderungAnlegen personen={personen} vorwahl={vorwahl} abschluss={abschluss} onFertig={() => setOffen(false)} />
        </FensterKnopf>
      )}
    </>
  );
}
