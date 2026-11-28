"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { useVerwerfenFrage } from "@/components/VerwerfenFrage";

/**
 * Ein Formular als Blatt (docs/design/clubhaus/verwaltung, Regel 5)
 *
 * Am Telefon faehrt es von unten herein wie das Buchungsblatt, am Desktop
 * steht es mittig. Natives <dialog> wie im Anlegefenster: Fokusfalle, Escape und Inertheit des
 * Hintergrunds kommen mit. Das Formular selbst bleibt, wie es ist - es wird
 * nur als Kind hineingereicht.
 *
 * Zwei Arten:
 * - mit `knopf`: der gelbe Kopfknopf, der das Fenster oeffnet;
 * - mit `offen` und `zurueck`: das Fenster steht beim Laden offen (etwa
 *   ?bearbeiten=…) und fuehrt beim Schliessen auf die Adresse ohne Auswahl.
 */
export function FensterKnopf({
  titel,
  unterzeile,
  knopf,
  knopfKurz,
  offen: anfangsOffen = false,
  zurueck,
  breit = false,
  onSchliessen,
  children,
}: {
  titel: string;
  unterzeile?: string;
  knopf?: string;
  /** Kurzer Knopftext am Telefon, etwa "Serie" statt "Serie anlegen" */
  knopfKurz?: string;
  offen?: boolean;
  zurueck?: string;
  breit?: boolean;
  /** Fuer Fenster, deren Offen-Zustand der Aufrufer haelt */
  onSchliessen?: () => void;
  children: ReactNode;
}) {
  const [offen, setOffen] = useState(anfangsOffen);
  const dialog = useRef<HTMLDialogElement>(null);
  const router = useRouter();
  const suche = useSearchParams().toString();
  const anfangsSuche = useRef(suche);

  useEffect(() => {
    const el = dialog.current;
    if (offen && el && !el.open) el.showModal();
  }, [offen]);

  // Springt ein Formular nach dem Speichern weiter (etwa ?bearbeiten=…), ist
  // das Anlegefenster erledigt - sonst stuenden zwei Fenster uebereinander.
  useEffect(() => {
    if (knopf && suche !== anfangsSuche.current) {
      anfangsSuche.current = suche;
      setOffen(false);
    }
  }, [knopf, suche]);

  function geschlossen() {
    setOffen(false);
    onSchliessen?.();
    if (zurueck) router.push(zurueck);
  }
  const { fenster, rueckfrage } = useVerwerfenFrage(dialog, geschlossen);

  return (
    <>
      {knopf && (
        <button type="button" className="knopf haupt" onClick={() => setOffen(true)}>
          <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
            <path d="M12 5v14M5 12h14" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" />
          </svg>
          {knopfKurz ? (
            <>
              <span className="text-lang">{knopf}</span>
              <span className="text-kurz">{knopfKurz}</span>
            </>
          ) : (
            knopf
          )}
        </button>
      )}
      {offen && (
        <dialog
          ref={dialog}
          className={`fenster blatt${breit ? " breit" : ""}`}
          aria-label={titel}
          {...fenster}
        >
          <span className="griff" aria-hidden="true" />
          {/* Kopf wie das iOS-Blatt (docs/design/ios-stil.md, Abschnitt 6):
              Abbrechen links, Titel klein in der Mitte. Bestätigt wird mit
              dem Haupt-Knopf unten im Formular. Die leere dritte Spalte
              hält den Titel in der Mitte. */}
          <div className="fenster-kopf blatt-kopf">
            <button type="button" className="blatt-abbrechen" onClick={() => dialog.current?.close()}>
              Abbrechen
            </button>
            <div className="blatt-kopf-titel">
              <h2>{titel}</h2>
              {unterzeile && <p>{unterzeile}</p>}
            </div>
            <span aria-hidden="true" />
          </div>
          {rueckfrage}
          <div className="fenster-inhalt">{children}</div>
        </dialog>
      )}
    </>
  );
}
