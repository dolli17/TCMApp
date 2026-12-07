"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";

/** So lange steht das Häkchen im Knopf, dann wieder die Beschriftung. */
const ERFOLG_MS = 1400;

/** „Wird gespeichert…“ → „Gespeichert“, „Speichert …“ → „Gespeichert“. */
function erfolgAus(ladetext: string): string {
  const m = /^Wird ([^\s…]+)/.exec(ladetext);
  const wort = m?.[1];
  if (wort) return wort.charAt(0).toUpperCase() + wort.slice(1);
  return "Gespeichert";
}

/**
 * Der Inhalt eines Knopfs, der etwas abschickt.
 *
 * Während die Aktion läuft, steht statt der Beschriftung ein Kreisel im
 * Knopf; die Breite bleibt, nichts springt. Klappt es und ist `erfolg`
 * gesetzt, steht kurz ein Häkchen mit „Gespeichert“ (aus dem Ladetext
 * abgeleitet) darin. Screenreader hören den Ladetext, denn die sichtbare
 * Beschriftung ist dann verborgen und zählt nicht zum Namen des Knopfs.
 *
 * Beschriftung, Kreisel und Häkchen liegen in derselben Rasterzelle, so ist
 * der Knopf immer so breit wie das Längste davon.
 */
export function KnopfInhalt({ laedt, ladetext, erfolg, erfolgtext, children }: {
  laedt: boolean;
  ladetext: string;
  /** Ergebnis der Aktion; nur wenn es feststeht, zeigt der Knopf das Häkchen. */
  erfolg?: boolean;
  erfolgtext?: string;
  children: ReactNode;
}) {
  const [fertig, setFertig] = useState(false);
  const vorher = useRef(laedt);

  useEffect(() => {
    if (vorher.current && !laedt && erfolg) setFertig(true);
    if (laedt) setFertig(false);
    vorher.current = laedt;
  }, [laedt, erfolg]);

  useEffect(() => {
    if (!fertig) return;
    const uhr = setTimeout(() => setFertig(false), ERFOLG_MS);
    return () => clearTimeout(uhr);
  }, [fertig]);

  const zustand = laedt ? "laedt" : fertig ? "fertig" : undefined;
  return (
    <span className="knopf-inhalt" data-zustand={zustand}>
      <span className="knopf-label">{children}</span>
      <span className="knopf-kreisel" aria-hidden="true" />
      {/* Nur wo das Ergebnis feststeht; sonst bliebe der Knopf grundlos breiter */}
      {erfolg !== undefined && (
        <span className="knopf-fertig">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          {erfolgtext ?? erfolgAus(ladetext)}
        </span>
      )}
      {laedt && <span className="sr-only">{ladetext}</span>}
    </span>
  );
}
