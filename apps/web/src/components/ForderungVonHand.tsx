"use client";

import { useState } from "react";
import { FensterKnopf } from "@/components/FensterKnopf";
import { ForderungAnlegen, type MitgliedWahl } from "@/components/ForderungAnlegen";
import { Listenzeile } from "@/components/Listenzeile";

/**
 * „Von Hand“ als Zeile unter den Quellen von Forderungen und, mit `alsKnopf`,
 * als zweiter Knopf im Kopf der Finanzen (TCM-67). Der gelbe Knopf im Kopf
 * gehört dem nächsten Schritt (U50); dieser hier ist der leise daneben.
 */
export function ForderungVonHand({
  mitglieder,
  alsKnopf = false,
  anfangsOffen = false,
  vorwahl,
}: {
  mitglieder: MitgliedWahl[];
  alsKnopf?: boolean;
  /** Beim Laden schon offen (?neu=1 aus Eingang oder Mitgliedsseite) */
  anfangsOffen?: boolean;
  /** Das Mitglied steht schon im Feld (?mitglied=…) */
  vorwahl?: string;
}) {
  const [offen, setOffen] = useState(anfangsOffen);

  return (
    <>
      {alsKnopf ? (
        <button type="button" className="knopf haupt" onClick={() => setOffen(true)}>
          <span aria-hidden="true">+</span> Forderung anlegen
        </button>
      ) : (
        <Listenzeile
          titel="Forderung anlegen"
          kontext="Von Hand · etwa Schlüssel, Pfand oder eine Nachberechnung"
          onClick={() => setOffen(true)}
        />
      )}
      {offen && (
        <FensterKnopf titel="Forderung von Hand" offen onSchliessen={() => setOffen(false)}>
          <ForderungAnlegen mitglieder={mitglieder} vorwahl={vorwahl} />
        </FensterKnopf>
      )}
    </>
  );
}
