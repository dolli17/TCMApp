"use client";

import { useRef, useTransition } from "react";
import { personWaehlen } from "@/app/person-aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";

/** Eine Person im Umschalter, fertig beschriftet (umschalterText aus dem Kern). */
export interface UmschalterPerson {
  id: string;
  text: string;
  /** art = zahler: nur die Abrechnung, kein Handeln */
  nurAbrechnung: boolean;
}

/**
 * Für wen handle ich? (lib/person.ts) Ein Aufklappmenü wie FilterMenue: der
 * Knopf nennt die gewählte Person, darin die eigene Person und die
 * Vertretenen, darunter mit der Zwischenzeile „Nur Abrechnung“ die Personen,
 * für die man nur zahlt. Sitzt in der Seitenleiste über dem Konto und am
 * Telefon oben auf der Seite „Konto“. Nur, wenn es mehr als eine Person gibt.
 */
export function PersonUmschalter({
  personen,
  gewaehlt,
}: {
  personen: UmschalterPerson[];
  gewaehlt: string;
}) {
  const menue = useRef<HTMLDetailsElement>(null);
  const [laeuft, starte] = useTransition();
  if (personen.length < 2) return null;

  const aktuell = personen.find((p) => p.id === gewaehlt) ?? personen[0]!;
  const handeln = personen.filter((p) => !p.nurAbrechnung);
  const zahlen = personen.filter((p) => p.nurAbrechnung);

  function waehle(id: string) {
    if (menue.current) menue.current.open = false;
    if (id === aktuell.id) return;
    starte(() => personWaehlen(id));
  }

  const zeile = (p: UmschalterPerson) => (
    <li key={p.id}>
      <button
        type="button"
        aria-current={p.id === aktuell.id ? "true" : undefined}
        disabled={laeuft}
        onClick={() => waehle(p.id)}
      >
        <span>{p.text}</span>
        {p.id === aktuell.id && (
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="m5 12 5 5 9-10" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        )}
      </button>
    </li>
  );

  return (
    <details
      ref={menue}
      className="person-umschalter"
      onKeyDown={(e) => {
        if (e.key === "Escape" && menue.current?.open) {
          menue.current.open = false;
          menue.current.querySelector("summary")?.focus();
        }
      }}
    >
      <summary aria-label={`Person wählen, gewählt: ${aktuell.text}`}>
        <span className="umschalter-wer">
          <small>{aktuell.nurAbrechnung ? "Nur Abrechnung" : "Person"}</small>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gewechselt…">{aktuell.text}</KnopfInhalt>
        </span>
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m7 10 5 5 5-5" fill="currentColor" /></svg>
      </summary>
      <div className="umschalter-liste">
        <ul aria-label="Personen">{handeln.map(zeile)}</ul>
        {zahlen.length > 0 && (
          <>
            <p className="umschalter-zwischen" id="umschalter-nur-abrechnung">Nur Abrechnung</p>
            <ul aria-labelledby="umschalter-nur-abrechnung">{zahlen.map(zeile)}</ul>
          </>
        )}
      </div>
    </details>
  );
}

/**
 * Der schmale Hinweis oben auf jeder Mitgliederseite, solange für eine andere
 * Person gehandelt wird. „Zurück zu mir“ wählt die eigene Person.
 */
export function HandelnHinweis({ vorname, eigeneId }: { vorname: string; eigeneId: string }) {
  const [laeuft, starte] = useTransition();
  return (
    <div className="handeln-hinweis" role="status">
      <span>Du handelst für {vorname}</span>
      <button type="button" className="knopf klein" disabled={laeuft} onClick={() => starte(() => personWaehlen(eigeneId))}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird gewechselt…">Zurück zu mir</KnopfInhalt>
      </button>
    </div>
  );
}
