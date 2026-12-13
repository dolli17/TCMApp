import Link from "next/link";
import type { ReactNode } from "react";

/**
 * Ein Link an einem Termin der Startseite (Teil 21, W13). Gehört der Termin
 * einer anderen Person aus dem Kreis, öffnet er ein Ziel unter /verein gleich
 * für sie (?fuer=, wie „Für“ im Verein), ohne den Umschalter zu ändern
 * (Entscheidung 13.12.2026). Die Plätze zeigen die Spiele des Kreises ohnehin.
 */
export function TerminLink({ href, fuer, className, children }: {
  href: string;
  /** Kennung der Person, der der Termin gehört; null: die eigene */
  fuer: string | null;
  className?: string;
  children: ReactNode;
}) {
  const ziel = fuer && href.startsWith("/verein/") ? `${href}${href.includes("?") ? "&" : "?"}fuer=${encodeURIComponent(fuer)}` : href;
  return <Link href={ziel} className={className}>{children}</Link>;
}
