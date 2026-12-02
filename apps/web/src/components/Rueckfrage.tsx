"use client";

import { useEffect, useRef, type ReactNode, type SyntheticEvent } from "react";

/**
 * Rückfrage als Aktionsblatt (TCM-55, docs/design/ios-stil.md Abschnitt 2)
 *
 * Wie `confirmationDialog` in iOS: am Telefon ein Blatt von unten, am
 * Schreibtisch ein kleines Blatt in der Mitte. Darin der Text, darunter die
 * Knöpfe untereinander, die zerstörende Aktion in Rot und „Abbrechen“ (der
 * leise Knopf) immer zuletzt. Ersetzt `window.confirm` und die Rückfragen,
 * die bisher als Kasten in der Seite aufklappten.
 *
 * Das Blatt ist ein natives modales <dialog>: Fokusfalle und Escape bringt der
 * Browser mit. Es bleibt an seiner Stelle im DOM, nur gezeichnet wird es in
 * der obersten Ebene; Formulare und Ereignisse der Umgebung wirken also wie
 * vorher. Escape und ein Klick daneben rufen `onAbbrechen`. Der Fokus steht
 * nach dem Öffnen im ersten Eingabefeld oder auf dem leisen Knopf.
 *
 * Die Knöpfe bringt der Aufrufer selbst mit (meist in einer `.knopfreihe`),
 * damit Zustände wie „Wird gesperrt…“ und Sperren bleiben, wo sie sind.
 */
export function Rueckfrage({
  name,
  beschriftetVon,
  gefahr = false,
  onAbbrechen,
  children,
}: {
  /** Zugänglicher Name des Blatts, etwa „Zugang sperren“. */
  name?: string;
  /** Statt `name`: Id des Elements, das das Blatt benennt. */
  beschriftetVon?: string;
  /** Rote Fläche hinter dem Text, wenn die Aktion nicht umkehrbar ist. */
  gefahr?: boolean;
  onAbbrechen: () => void;
  children: ReactNode;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  // Der Aufrufer kann onAbbrechen bei jedem Rendern neu erzeugen; das Blatt
  // soll deswegen nicht neu öffnen.
  const abbrechen = useRef(onAbbrechen);
  abbrechen.current = onAbbrechen;

  useEffect(() => {
    const el = dialog.current;
    if (el && !el.open) {
      el.showModal();
      // showModal setzt den Fokus auf den ersten Knopf, oft die zerstörende
      // Aktion; autoFocus von React kam vor dem Öffnen und ist verloren.
      // Deshalb: zuerst ein Eingabefeld, sonst der leise Knopf („Abbrechen“),
      // damit Enter nichts zerstört.
      el.querySelector<HTMLElement>(
        "input:not([type=hidden]):not(:disabled), textarea:not(:disabled), .knopf.leise:not(:disabled)",
      )?.focus();
    }
    return () => {
      if (el?.open) el.close();
    };
  }, []);

  function aufheben(e: SyntheticEvent) {
    // Ein umgebendes Fenster soll Escape und den Klick nicht noch einmal sehen.
    e.stopPropagation();
  }

  return (
    <dialog
      ref={dialog}
      className={`rueckfrage-blatt${gefahr ? " gefahr" : ""}`}
      aria-label={beschriftetVon ? undefined : name}
      aria-labelledby={beschriftetVon}
      onCancel={(e) => {
        e.preventDefault();
        aufheben(e);
        abbrechen.current();
      }}
      onClick={(e) => {
        aufheben(e);
        // Nur ein Klick auf den Grund neben dem Blatt trifft das <dialog> selbst.
        if (e.target === dialog.current) abbrechen.current();
      }}
    >
      <div className="rueckfrage">{children}</div>
    </dialog>
  );
}
