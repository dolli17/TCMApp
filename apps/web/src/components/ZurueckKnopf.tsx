import Link from "next/link";

/**
 * Der eine Rückweg im Web: ein runder Knopf mit Pfeil links neben dem Titel.
 * Der Name nennt das Ziel („Zurück zu Finanzen“), weil der Knopf selbst keinen
 * Text trägt.
 */
export function ZurueckKnopf({ href, label, className }: { href: string; label: string; className?: string }) {
  return (
    <Link href={href} className={`rueck-kreis${className ? ` ${className}` : ""}`} aria-label={label} title={label}>
      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
        <path d="M19 12H5m6-6-6 6 6 6" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </Link>
  );
}
