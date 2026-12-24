"use client";

import Link from "next/link";
import { useEffect } from "react";
import { VEREIN_REITER, VEREIN_REITER_COOKIE, type VereinReiter } from "@/lib/verein";

/**
 * Kopf des Bereichs "Verein": großer Titel, darunter das Segment
 * Getränke | Veranstaltungen | Arbeitsdienst (docs/design/ios-stil.md,
 * Abschnitt 4). Echte Seiten mit eigener Adresse, wie PlanSegmente.
 *
 * Merkt sich den Reiter, auf dem man steht: /verein führt beim nächsten Mal
 * wieder hierher.
 *
 * Auf der Seite einer Veranstaltung (`detail`) ist deren Titel die Überschrift
 * und „Verein“ nur der Bereich, wie „Konto“ über den Kontoseiten.
 */
export function VereinSegmente({ aktiv, unter, detail = false }: { aktiv: VereinReiter; unter?: string; detail?: boolean }) {
  useEffect(() => {
    document.cookie = `${VEREIN_REITER_COOKIE}=${aktiv}; path=/; max-age=31536000; samesite=lax`;
  }, [aktiv]);

  return (
    <>
      {/* Neues Webdesign (Boards Verein): Titel links, Segment rechts daneben */}
      <header className="plan-kopf plaetze-kopf">
        <div className="kopf-text">
          {detail ? <p className="pagetitle">Verein</p> : <h1 className="pagetitle">Verein</h1>}
          {unter && <p className="unterzeile">{unter}</p>}
        </div>
        <nav className="segtoggle plan-segmente verein-segmente" aria-label="Bereich">
          {VEREIN_REITER.map(({ reiter, label }) => (
            <Link key={reiter} href={`/verein/${reiter}`} aria-current={aktiv === reiter ? "page" : undefined}>
              {label}
            </Link>
          ))}
        </nav>
      </header>
    </>
  );
}
