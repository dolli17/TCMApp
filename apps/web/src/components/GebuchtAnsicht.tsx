"use client";

import { useEffect, useId, useRef } from "react";
import platz from "@tcm/ui/motive/tcm_platz.svg";
import ball from "@tcm/ui/motive/tcm_ball.svg";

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

/** Die Bestätigung ist schon während des Ballflugs lesbar und bedienbar. */
export function GebuchtAnsicht({ gebucht, onFertig, onMitspieler }: {
  gebucht: Gebucht;
  onFertig: () => void;
  onMitspieler: () => void;
}) {
  const zeile = useId();
  const titel = useRef<HTMLHeadingElement>(null);
  // Der Fokus geht auf den Titel: der Screenreader sagt an, was passiert ist.
  useEffect(() => { titel.current?.focus({ preventScroll: true }); }, []);

  return (
    <div className="gebucht">
      <svg className="gebucht-bild" viewBox="0 0 320 214" aria-hidden="true" focusable="false">
        <image href={platz.src} width="320" height="214" />
        <ellipse className="gebucht-schatten" rx="11" ry="3.8" />
        <image className="gebucht-ball" href={ball.src} x="-10.6" y="-10.6" width="21.2" height="21.2" />
      </svg>
      <div className="gebucht-text">
        <h2 ref={titel} tabIndex={-1} aria-describedby={zeile}>
          <svg className="gebucht-haken" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M6.5 12.5l3.8 3.8 7.4-8.3" pathLength={1} />
          </svg>
          {gebucht.titel}
        </h2>
        <p id={zeile} className="gebucht-zeile">{gebucht.zeile}</p>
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
