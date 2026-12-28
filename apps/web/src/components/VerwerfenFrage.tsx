"use client";

import { useEffect, useRef, useState, type RefObject, type SyntheticEvent } from "react";
import { Rueckfrage } from "./Rueckfrage";

/** Der Teil eines Blatts, der für sich gespeichert wird. An ihm steht, dass etwas eingegeben ist. */
const teil = (el: Element) => el.closest<HTMLElement>("form, section, dialog");
/** Nur das hat jemand zu verlieren. Was abgeschickt ist (`data-geaendert="abgeschickt"`), nicht. */
const GEAENDERT = '[data-geaendert=""]';

/**
 * Was der Knopf abschickt, gilt nicht mehr als geändert. Nach einem Fehler wieder; was jemand derweil eingibt, bleibt
 * geändert, auch wenn das Abgeschickte gespeichert ist.
 */
export function vermerken(k: Element, was: "abgeschickt" | "gespeichert" | "fehler") {
  const wo = teil(k);
  if (wo?.dataset.geaendert !== (was === "abgeschickt" ? "" : "abgeschickt")) return;
  if (was === "gespeichert") delete wo.dataset.geaendert;
  else wo.dataset.geaendert = was === "fehler" ? "" : was;
}

/**
 * Schutz vor verlorenen Eingaben in einem Fenster (U60)
 *
 * Ein Klick neben das Fenster und Escape schließen es nur, solange nichts
 * eingegeben wurde. Sonst fragt ein Aktionsblatt nach, wie die übrigen
 * Rückfragen. "Abbrechen" im Kopf des Blatts schließt weiter sofort – das
 * ist eine ausdrückliche Entscheidung. Der harmlose Knopf der Rückfrage heißt
 * deshalb "Weiter bearbeiten", nicht ebenfalls "Abbrechen".
 *
 * Die Rückgabe `fenster` kommt als Props an das <dialog> (samt `onClose`, das
 * den Aufrufer weiterreicht), `rueckfrage` wird unter dem Fensterkopf
 * eingesetzt.
 */
export function useVerwerfenFrage(dialog: RefObject<HTMLDialogElement | null>, onClose: () => void) {
  const [frage, setFrage] = useState(false);
  // Der Fokus landet auf dem harmlosen Knopf, Enter verwirft also nichts.
  const zurueck = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (frage) zurueck.current?.focus();
  }, [frage]);

  /** Was gerade jemand zu verlieren hätte: das ganze Blatt oder Teile davon. */
  const geaendert = () => {
    const d = dialog.current;
    return d ? [d, ...d.querySelectorAll<HTMLElement>(GEAENDERT)].filter((el) => el.matches(GEAENDERT)) : [];
  };

  function schliessenVersuchen() {
    if (geaendert().length > 0) setFrage(true);
    else dialog.current?.close();
  }

  const fenster = {
    onClose: (e: SyntheticEvent) => {
      // React reicht „close“ wie ein sprudelndes Ereignis weiter: schließt
      // eine Rückfrage im Fenster, käme es sonst hier an und schlösse das
      // Fenster mit.
      if (e.target !== dialog.current) return;
      // Das nächste Öffnen beginnt leer.
      geaendert().forEach((el) => delete el.dataset.geaendert);
      setFrage(false);
      onClose();
    },
    onInput: (e: SyntheticEvent) => {
      const wo = teil(e.target as Element);
      if (wo) wo.dataset.geaendert = "";
    },
    // Abgeschickt ist nicht verloren. Ein Formular mit `action` leert React danach sogar, auch nach einem Fehler.
    onSubmit: (e: SyntheticEvent) => geaendert().forEach((el) => {
      if (e.isDefaultPrevented()) el.dataset.geaendert = "abgeschickt";
      else delete el.dataset.geaendert;
    }),
    onClick: (e: SyntheticEvent) => {
      // Das Ziel ist nur dann der Dialog selbst, wenn wirklich daneben
      // geklickt wurde.
      if (e.target === dialog.current) schliessenVersuchen();
    },
    onCancel: (e: SyntheticEvent) => {
      e.preventDefault();
      schliessenVersuchen();
    },
  };

  const rueckfrage = frage ? (
    <Rueckfrage name="Eingaben verwerfen?" onAbbrechen={() => setFrage(false)}>
      <span>Eingaben verwerfen? Was du hier eingetragen hast, wird nicht gespeichert.</span>
      <span className="knopfreihe">
        <button type="button" className="knopf gefahr klein" onClick={() => dialog.current?.close()}>
          Verwerfen
        </button>
        <button type="button" ref={zurueck} className="knopf leise klein" onClick={() => setFrage(false)}>
          Weiter bearbeiten
        </button>
      </span>
    </Rueckfrage>
  ) : null;

  return { fenster, rueckfrage };
}
