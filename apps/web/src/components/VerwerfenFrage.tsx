"use client";

import { useEffect, useRef, useState, type RefObject, type SyntheticEvent } from "react";
import { Rueckfrage } from "./Rueckfrage";

/** Der Teil eines Blatts, der für sich gespeichert wird. An ihm steht, dass etwas eingegeben ist. */
const teil = (el: Element) => el.closest<HTMLElement>("form, section, dialog");
const GEAENDERT = "[data-geaendert]";

function vergessen(wo: HTMLElement | null | undefined) {
  if (wo) for (const el of [wo, ...wo.querySelectorAll<HTMLElement>(GEAENDERT)]) delete el.dataset.geaendert;
}

/** Gespeichert, also gibt es im Teil dieses Knopfs nichts mehr zu verwerfen. Eine Rückfrage steht für alles, worüber sie liegt. */
export function istGespeichert(k: Element) {
  const frage = k.closest(".rueckfrage-blatt")?.parentElement;
  if (frage) vergessen(teil(frage));
  else delete teil(k)?.dataset.geaendert;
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

  function schliessenVersuchen() {
    const d = dialog.current;
    if (d?.matches(GEAENDERT) || d?.querySelector(GEAENDERT)) setFrage(true);
    else d?.close();
  }

  const fenster = {
    onClose: (e: SyntheticEvent) => {
      // React reicht „close“ wie ein sprudelndes Ereignis weiter: schließt
      // eine Rückfrage im Fenster, käme es sonst hier an und schlösse das
      // Fenster mit.
      if (e.target !== dialog.current) return;
      // Das nächste Öffnen beginnt leer.
      vergessen(dialog.current);
      setFrage(false);
      onClose();
    },
    onInput: (e: SyntheticEvent) => {
      const wo = teil(e.target as Element);
      if (wo) wo.dataset.geaendert = "";
    },
    // Abgeschickt ist nicht verloren: React leert das Formular danach ohnehin.
    onSubmit: () => vergessen(dialog.current),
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
