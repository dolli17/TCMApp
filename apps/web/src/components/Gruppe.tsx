import Link from "next/link";
import type { ReactNode } from "react";

/**
 * Bausteine der gruppierten Liste im iOS-Stil (docs/design/ios-stil.md,
 * Abschnitt 2; TCM-35). Gegenstück zu `Gruppenliste.swift` in iOS und
 * `bildschirme/Gruppen.kt` in Android. Das Aussehen steht in
 * `app/ios-stil.css`.
 */

/** Eine Gruppe je Abschnitt: Kopf darüber, Fußtext darunter in muted. */
export function Gruppe({
  kopf,
  fuss,
  id,
  als = "ul",
  label,
  children,
}: {
  kopf?: string;
  fuss?: ReactNode;
  /** Kennung des Kopfs, damit die Gruppe danach benannt ist */
  id?: string;
  /** `nav` für Listen aus Links, `div` für freie Inhalte */
  als?: "ul" | "nav" | "div";
  label?: string;
  children: ReactNode;
}) {
  const Behaelter = als;
  return (
    <section className="gruppen-abschnitt" aria-labelledby={kopf && id ? id : undefined}>
      {kopf && (
        <h2 className="gruppen-kopf" id={id}>
          {kopf}
        </h2>
      )}
      <Behaelter className="gruppe" aria-label={label}>
        {children}
      </Behaelter>
      {fuss && <p className="gruppen-fuss">{fuss}</p>}
    </section>
  );
}

/**
 * Eine Zeile der Gruppe: Titel links, Wert rechts in muted, Chevron in
 * line-2. Externe Links tragen einen Pfeil schräg nach oben.
 */
export function GruppenZeile({
  titel,
  wert,
  unterzeile,
  kachel,
  href,
  extern = false,
  onClick,
  gefahr = false,
  gesperrt = false,
}: {
  titel: ReactNode;
  wert?: ReactNode;
  unterzeile?: ReactNode;
  kachel?: ReactNode;
  href?: string;
  extern?: boolean;
  onClick?: () => void;
  gefahr?: boolean;
  /** Bleibt ein Knopf samt Fokus, tut aber nichts (`gesperrt` in lib/abschluss.ts) */
  gesperrt?: boolean;
}) {
  const inhalt = (
    <>
      {kachel}
      <span className="titel">
        {titel}
        {unterzeile && <small>{unterzeile}</small>}
      </span>
      {wert !== undefined && <span className="wert">{wert}</span>}
      {(href || onClick) && <ZeilenPfeil extern={extern} />}
    </>
  );
  const klasse = `gruppen-zeile${gefahr ? " rot" : ""}`;

  if (href && extern) {
    return (
      <a href={href} className={klasse} target="_blank" rel="noopener noreferrer">
        {inhalt}
      </a>
    );
  }
  if (href) {
    return (
      <Link href={href} className={klasse}>
        {inhalt}
      </Link>
    );
  }
  if (onClick) {
    return (
      <button type="button" className={klasse} onClick={gesperrt ? undefined : onClick} aria-disabled={gesperrt || undefined}>
        {inhalt}
      </button>
    );
  }
  return <div className={klasse}>{inhalt}</div>;
}

/** Chevron nach rechts, bei externen Links der Pfeil schräg nach oben. */
export function ZeilenPfeil({ extern = false }: { extern?: boolean }) {
  return (
    <svg className="pfeil" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d={extern ? "M8 16 16 8M9 8h7v7" : "m9 6 6 6-6 6"}
        fill="none"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

/**
 * Symbol-Kachel (IconKachel): 29×29, weißes Symbol auf blue. `leise` für
 * Rechtliches, `gefahr` für Zerstörendes.
 */
export function IconKachel({ ton = "blau", children }: { ton?: "blau" | "leise" | "gefahr"; children: ReactNode }) {
  return (
    <span className={`icon-kachel${ton === "blau" ? "" : ` ${ton}`}`} aria-hidden="true">
      {children}
    </span>
  );
}

/** Laden: Kreisel ohne Gruppe, der Text für Screenreader. */
export function Laden({ text = "Wird geladen…" }: { text?: string }) {
  return (
    <div className="laden" role="status">
      <span className="kreisel" aria-hidden="true" />
      <span className="sr-only">{text}</span>
    </div>
  );
}
