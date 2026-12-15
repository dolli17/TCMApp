"use client";

import { useState } from "react";

/** Das Herz der Ideen, als Umriss oder gefüllt (Farbe aus der Kapsel). */
export function Herz({ voll }: { voll: boolean }) {
  return (
    <svg className="herz" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M12 20.6l-1.3-1.2C5.9 15.1 3 12.4 3 8.9 3 6.1 5.2 4 7.9 4c1.6 0 3.1.8 4.1 2 1-1.2 2.5-2 4.1-2C18.8 4 21 6.1 21 8.9c0 3.5-2.9 6.2-7.7 10.5L12 20.6z"
        fill={voll ? "currentColor" : "none"}
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export function herzenText(zahl: number): string {
  return `${zahl} ${zahl === 1 ? "Herz" : "Herzen"}`;
}

/**
 * Herz-Kapsel (docs/design/web.md, Abschnitt 3; Entscheidung 14.12.2026):
 * die eigene Stimme für eine Idee. Nicht abgestimmt grau mit Umriss, abgestimmt
 * in Vereinsblau mit gefülltem Herz, nie Rot. Ein Knopf mit `aria-pressed`;
 * der Name nennt die Idee und die Zahl, den Zustand sagt `aria-pressed`.
 *
 * Beim Geben springt das Herz kurz, beim Zurücknehmen schrumpft es leicht
 * (bewegung.css, `prefers-reduced-motion` schaltet beides ab).
 */
export function HerzKapsel({
  an,
  zahl,
  titel,
  onWechsel,
}: {
  an: boolean;
  zahl: number;
  /** Titel der Idee, damit jeder Knopf einen eigenen Namen hat */
  titel: string;
  /** `false` heißt: Der Tipp fällt weg (noch eine Stimme unterwegs), das Herz bleibt still. */
  onWechsel: (dafuer: boolean) => boolean;
}) {
  const [bewegung, setBewegung] = useState<"springt" | "schrumpft" | null>(null);
  return (
    <button
      type="button"
      className={`herz-kapsel${an ? " an" : ""}${bewegung ? ` ${bewegung}` : ""}`}
      aria-pressed={an}
      aria-label={`Herz für „${titel}“, ${herzenText(zahl)}`}
      onClick={() => {
        if (onWechsel(!an)) setBewegung(an ? "schrumpft" : "springt");
      }}
      onAnimationEnd={() => setBewegung(null)}
    >
      <Herz voll={an} />
      <span className="tnum" aria-hidden="true">{zahl}</span>
    </button>
  );
}
