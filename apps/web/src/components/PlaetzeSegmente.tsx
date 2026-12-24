import Link from "next/link";

/** Die drei Ansichten der Plätze in der Verwaltung: Untermenü der Seitenleiste und Segment am Telefon. */
export const PLAETZE_ANSICHTEN = [
  { ansicht: "belegung", href: "/admin/plaetze", label: "Belegung" },
  { ansicht: "serien", href: "/admin/plaetze?ansicht=serien", label: "Serien" },
  { ansicht: "sperrungen", href: "/admin/plaetze?ansicht=sperrungen", label: "Sperrungen" },
] as const;

export type PlaetzeAnsicht = (typeof PLAETZE_ANSICHTEN)[number]["ansicht"];

/**
 * Unter 768 px fehlt das Untermenü der Seitenleiste. Dort führt dieses
 * Segment zwischen Belegung, Serien und Sperrungen (wie `VereinSegmente`);
 * ab 768 px blendet die CSS es aus.
 */
export function PlaetzeSegmente({ aktiv }: { aktiv: PlaetzeAnsicht }) {
  return (
    <nav className="segtoggle plan-segmente plaetze-segmente" aria-label="Ansicht">
      {PLAETZE_ANSICHTEN.map(({ ansicht, href, label }) => (
        <Link key={ansicht} href={href} aria-current={aktiv === ansicht ? "page" : undefined}>
          {label}
        </Link>
      ))}
    </nav>
  );
}
