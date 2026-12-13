import Link from "next/link";

export interface FuerZeilenPerson {
  id: string;
  /** „Ich“ oder der Vorname (fuerText im Kern). */
  text: string;
}

/**
 * „Für“ oben auf den Seiten im Verein (Entscheidung 13.12.2026, web.md
 * Abschnitt 3): Kapseln „Ich“, dann die vertretenen Personen. Die Wahl steht
 * in der Adresse (?fuer=), vorgewählt ist die erste Person, ohne Parameter.
 * Erst ab zwei Personen; sonst gibt es nichts zu wählen.
 */
export function FuerZeile({
  titel = "Für",
  personen,
  aktiv,
  pfad,
}: {
  titel?: string;
  personen: FuerZeilenPerson[];
  aktiv: string | null;
  /** Adresse der Seite ohne ?fuer=. */
  pfad: string;
}) {
  if (personen.length < 2) return null;
  return (
    <nav className="fuer-zeile" aria-label={titel}>
      <span className="fuer-titel" aria-hidden="true">{titel}</span>
      {personen.map((p, i) => (
        <Link
          key={p.id}
          className="fuer-kapsel"
          href={i === 0 ? pfad : `${pfad}${pfad.includes("?") ? "&" : "?"}fuer=${encodeURIComponent(p.id)}`}
          aria-current={p.id === aktiv ? "true" : undefined}
          scroll={false}
        >
          {p.text}
        </Link>
      ))}
    </nav>
  );
}

/** ?fuer= für Links zu Unterseiten, wenn nicht die erste Person gewählt ist. */
export function fuerParameter(personen: FuerZeilenPerson[], aktiv: string | null): string {
  return aktiv && personen[0]?.id !== aktiv ? `fuer=${encodeURIComponent(aktiv)}` : "";
}
