"use client";

import { useState } from "react";
import { FensterKnopf } from "@/components/FensterKnopf";
import { ForderungAnlegen, type PersonWahl } from "@/components/ForderungAnlegen";
import { Listenzeile } from "@/components/Listenzeile";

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

  return (
    <>
      {alsKnopf ? (
        <button type="button" className={nachrangig ? "knopf leise" : "knopf haupt"} onClick={() => setOffen(true)}>
          <span aria-hidden="true">+</span> Forderung anlegen
        </button>
      ) : (
        <Listenzeile
          titel="Forderung anlegen"
          kontext="Von Hand · etwa ein Schlüssel oder eine Nachberechnung"
          onClick={() => setOffen(true)}
        />
      )}
      {offen && (
        <FensterKnopf titel="Forderung von Hand" offen onSchliessen={() => setOffen(false)}>
          <ForderungAnlegen personen={personen} vorwahl={vorwahl} />
        </FensterKnopf>
      )}
    </>
  );
}
