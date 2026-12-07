"use client";

import { useRef } from "react";

export interface FilterWahl { wert: string; label: string; anzahl?: number }

/**
 * Ein Filter als Aufklappmenü mit Häkchen (Board VwMitglieder): der Knopf
 * nennt die Wahl („Beitragsart: Jugend, Student“), darin die Werte mit ihrer
 * Anzahl, unten „Zurücksetzen“ und „Fertig“. Steht in einem GET-Formular;
 * „Fertig“ schickt es ab, die Wahl landet als wiederholter Parameter in der
 * Adresse.
 */
export function FilterMenue({ name, titel, werte, gewaehlt, einzeln }: {
  name: string;
  titel: string;
  werte: FilterWahl[];
  gewaehlt: string[];
  /** Nur ein Wert zur Zeit (Mandat, Login) */
  einzeln?: boolean;
}) {
  const menue = useRef<HTMLDetailsElement>(null);
  const aktiv = gewaehlt.length > 0;
  const text = aktiv
    ? `${titel}: ${werte.filter((w) => gewaehlt.includes(w.wert)).map((w) => w.label).join(", ")}`
    : titel;

  return (
    <details
      ref={menue}
      className={`filter-menue${aktiv ? " aktiv" : ""}`}
      onKeyDown={(e) => {
        if (e.key === "Escape" && menue.current?.open) {
          menue.current.open = false;
          menue.current.querySelector("summary")?.focus();
        }
      }}
    >
      <summary>
        <span>{text}</span>
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m7 10 5 5 5-5" fill="currentColor" /></svg>
      </summary>
      <div className="filter-liste" role="group" aria-label={titel}>
        {werte.map((w) => (
          <label key={w.wert}>
            <input
              type={einzeln ? "radio" : "checkbox"}
              name={name}
              value={w.wert}
              defaultChecked={gewaehlt.includes(w.wert)}
            />
            <span>{w.label}</span>
            {w.anzahl !== undefined && <small className="tnum">{w.anzahl}</small>}
          </label>
        ))}
        <div className="filter-fuss">
          <button
            type="button"
            className="textknopf"
            onClick={() => {
              menue.current?.querySelectorAll<HTMLInputElement>("input").forEach((i) => { i.checked = false; });
            }}
          >
            Zurücksetzen
          </button>
          <button type="submit" className="textknopf blau">Fertig</button>
        </div>
      </div>
    </details>
  );
}
