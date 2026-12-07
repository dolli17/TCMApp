"use client";

import { useEffect, useRef } from "react";

/** Was nach dem Buchen im Blatt steht (wie Gebucht in der iOS-App). */
export interface Gebucht {
  /** „Platz 5 ist gebucht“ */
  titel: string;
  /** „Donnerstag, 19. November · 10:00 – 11:00“ */
  zeile: string;
  /** „Einzel · 1 Platz ist noch frei“ */
  art: string;
  /** Noch Plätze frei: dann „Mitspieler eintragen“. */
  frei: boolean;
  courtId: string;
  /** Beginn als Zeitstempel in ms, um die Buchung im Plan wiederzufinden. */
  startsAt: number;
}

const TAG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" });

/** Die Bestätigung aus den Angaben des Formulars bilden, bevor der Server antwortet. */
export function gebuchtAus(a: {
  platzName: string | undefined; datum: string; startMin: number; dauerMin: number;
  artName: string | undefined; maxSpieler: number; mitspieler: number; gaeste: number;
  courtId: string; startsAt: number;
}): Gebucht {
  const uhr = (m: number) => `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
  const frei = Math.max(0, a.maxSpieler - 1 - a.mitspieler - a.gaeste);
  return {
    titel: `${a.platzName?.trim() || "Der Platz"} ist gebucht`,
    zeile: `${TAG.format(new Date(`${a.datum}T12:00:00Z`))} · ${uhr(a.startMin)} – ${uhr(a.startMin + a.dauerMin)}`,
    art: [a.artName, frei > 0 ? (frei === 1 ? "1 Platz ist noch frei" : `${frei} Plätze sind noch frei`) : null]
      .filter(Boolean).join(" · "),
    frei: frei > 0,
    courtId: a.courtId,
    startsAt: a.startsAt,
  };
}

/**
 * Bestätigung nach dem Buchen, im selben Blatt (iOS: GebuchtAnsicht): der
 * Kreis wächst, der Platz steigt auf, der Haken springt auf und zeichnet
 * sich, ein Ball fliegt ein und tippt auf. Darunter, was gebucht ist, unten
 * „Fertig“. Die Bewegung steht in bewegung.css; bei reduzierter Bewegung
 * steht alles sofort da, ohne Ball.
 */
export function GebuchtAnsicht({ gebucht, onFertig, onMitspieler }: {
  gebucht: Gebucht;
  onFertig: () => void;
  onMitspieler: () => void;
}) {
  const titel = useRef<HTMLHeadingElement>(null);
  // Der Fokus geht auf den Titel: der Screenreader sagt an, was passiert ist.
  useEffect(() => { titel.current?.focus({ preventScroll: true }); }, []);

  return (
    <div className="gebucht">
      <div className="gebucht-bild" aria-hidden="true">
        <span className="gebucht-kreis" />
        <svg className="gebucht-platz" viewBox="0 0 64 44" focusable="false">
          <rect x="0" y="0" width="64" height="44" rx="7" fill="currentColor" />
          <path d="M8 8h48v28H8zM32 8v28M8 15h48M8 29h48M20 15v14M44 15v14M20 22h24"
            fill="none" stroke="#fff" strokeWidth="2.4" strokeLinejoin="round" />
        </svg>
        <span className="gebucht-haken">
          <svg viewBox="0 0 24 24" focusable="false">
            <path d="M6.5 12.5l3.8 3.8 7.4-8.3" pathLength={1} />
          </svg>
        </span>
        <span className="gebucht-ball">
          <svg viewBox="0 0 54 54" focusable="false">
            <circle cx="27" cy="27" r="27" fill="#f8b800" />
            <path d="M3 19Q23 15 33 33Q43 51 51 53" fill="none" stroke="#fff" strokeWidth="4" strokeLinecap="round" />
          </svg>
        </span>
      </div>
      <div className="gebucht-text">
        <h2 ref={titel} tabIndex={-1}>{gebucht.titel}</h2>
        <p className="gebucht-zeile">{gebucht.zeile}</p>
        {gebucht.art && <p className="gebucht-art">{gebucht.art}</p>}
      </div>
      <div className="gebucht-knoepfe">
        <button type="button" className="knopf haupt gross block" onClick={onFertig}>Fertig</button>
        {gebucht.frei && (
          <button type="button" className="knopf leise block" onClick={onMitspieler}>Mitspieler eintragen</button>
        )}
      </div>
    </div>
  );
}
