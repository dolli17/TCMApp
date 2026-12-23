"use client";

import { useRouter } from "next/navigation";
import { useEffect, useTransition } from "react";
import { KnopfInhalt } from "@/components/KnopfInhalt";

/**
 * Etwas ließ sich nicht laden (U1, B14).
 *
 * Ein Ladefehler darf nicht aussehen wie "nichts da": eine leere Liste sagt
 * "keine Forderungen", obwohl die Abfrage nur gescheitert ist. Deshalb steht
 * an jeder solchen Stelle dieser Zustand - mit dem Grund und einem Knopf, der
 * die Seite neu vom Server holt.
 *
 * Für Server-Komponenten reicht `text` (translateDbError); die
 * Fehlergrenzen (error.tsx) geben `erneut` mit, das zusätzlich die Grenze
 * zurücksetzt.
 */
export function Fehlerzustand({
  titel = "Das ließ sich nicht laden.",
  text = "Bitte versuche es gleich noch einmal.",
  erneut,
  nachladen,
  kompakt = false,
}: {
  titel?: string;
  text?: string;
  /** Ohne Angabe: die Seite neu vom Server holen. */
  erneut?: () => void;
  /** Eigene Abfrage, wenn die Seite auch ohne Netz offen bleiben soll. */
  nachladen?: () => Promise<void>;
  /** Innerhalb eines Abschnitts statt als ganze Seite. */
  kompakt?: boolean;
}) {
  const router = useRouter();
  const [laeuft, starte] = useTransition();

  function nochmal() {
    starte(() => {
      if (nachladen) return nachladen();
      router.refresh();
      erneut?.();
    });
  }

  return (
    <div className={`fehlerzustand${kompakt ? " kompakt" : ""}`} role="alert">
      {/* Entwurf "Fehlerzustand": Symbol im Kreis, Titel, ein Satz, ein neutraler Knopf */}
      {kompakt && (
        // Im Abschnitt eine Zeile wie in iOS (FehlerZeile): Warnsymbol in red-ink
        <span className="warnsymbol" aria-hidden="true">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" focusable="false">
            <path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0zM12 9v4M12 17h.01" />
          </svg>
        </span>
      )}
      {!kompakt && (
        <span className="symbolkreis" aria-hidden="true">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" focusable="false">
            <path d="M7 18a4 4 0 0 1-.6-7.9A6 6 0 0 1 17.6 9 4.5 4.5 0 0 1 17.5 18H7zM4 4l16 16" />
          </svg>
        </span>
      )}
      <p className="titel">{titel}</p>
      <p>{text}</p>
      <button type="button" className={kompakt ? "knopf leise klein" : "knopf leise"} onClick={nochmal} disabled={laeuft}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird geladen…">Erneut versuchen</KnopfInhalt>
      </button>
    </div>
  );
}

/** Der Inhalt jeder error.tsx: ein Fehler, den keine Seite selbst abgefangen hat. */
export function SeitenFehler({
  error,
  reset,
  titel,
}: {
  error: Error & { digest?: string };
  reset: () => void;
  titel: string;
}) {
  // Die eigentliche Meldung steht im Serverlog; im Build kommt hier ohnehin
  // nur ein allgemeiner Text an. Die Kennung hilft beim Suchen danach.
  useEffect(() => console.error(error), [error]);
  return (
    <Fehlerzustand
      titel={titel}
      text={
        error.digest
          ? `Ein unerwarteter Fehler ist aufgetreten. Bitte versuche es erneut. (Kennung ${error.digest})`
          : "Ein unerwarteter Fehler ist aufgetreten. Bitte versuche es erneut."
      }
      erneut={reset}
    />
  );
}
