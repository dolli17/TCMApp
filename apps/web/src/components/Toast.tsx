"use client";

import { useEffect } from "react";

export interface Meldung { ok: boolean; text: string }

/** So lange bleibt eine Erfolgsmeldung stehen. Fehler bleiben, bis man sie schließt. */
const ERFOLG_MS = 8000;

/**
 * Die Rückmeldung nach einer Aktion, unten über der schwebenden Leiste (U16).
 *
 * Vorher stand sie über dem Plan und der Getränkekarte - wer weiter unten
 * gebucht hatte, sah sie nicht und wusste nicht, ob es geklappt hat. Unten
 * liegt sie dort, wo der Daumen gerade war.
 *
 * Aussehen wie `bestaetigung` in iOS (Gruppenliste.swift, TCM-57): Kapsel auf
 * `surf` mit Schatten, Symbol und Text in green-ink bzw. red-ink, kein ✕.
 * Erfolg geht nach 8 s von selbst, ein Fehler bleibt stehen (WCAG 2.2.1).
 * Antippen oder Escape schließt sie; Escape nur, wenn kein Blatt offen ist,
 * sonst schließt das Blatt zuerst.
 *
 * Die Klassen hinweis erfolg/fehler bleiben, damit Tests gleich bleiben. Der
 * Ort ist eine Live-Region, die immer da ist: eine Region, die erst mit dem
 * Text entsteht, lesen manche Screenreader nicht vor.
 */
export function Toast({ meldung, onSchliessen }: { meldung: Meldung | null; onSchliessen: () => void }) {
  useEffect(() => {
    if (!meldung) return;
    const uhr = meldung.ok ? setTimeout(onSchliessen, ERFOLG_MS) : undefined;
    const taste = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !document.querySelector("dialog[open]")) onSchliessen();
    };
    window.addEventListener("keydown", taste);
    return () => {
      if (uhr) clearTimeout(uhr);
      window.removeEventListener("keydown", taste);
    };
  }, [meldung]);

  return (
    <div className="toast-ort" role="status" aria-live="polite">
      {meldung && (
        <div className={`hinweis toast ${meldung.ok ? "erfolg" : "fehler"}`} onClick={onSchliessen}>
          <svg className="toast-symbol" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            {meldung.ok ? (
              <>
                <circle cx="12" cy="12" r="10" fill="currentColor" />
                <path d="M7.5 12.5l3 3 6-6.5" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
              </>
            ) : (
              <>
                <path d="M12 2.8 1.9 20.5h20.2z" fill="currentColor" strokeLinejoin="round" />
                <path d="M12 9.5v5M12 17.4v.1" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" />
              </>
            )}
          </svg>
          <span>{meldung.text}</span>
        </div>
      )}
    </div>
  );
}
