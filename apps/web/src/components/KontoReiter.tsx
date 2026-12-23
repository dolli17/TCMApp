import Link from "next/link";
import { KontoSymbol, type KontoSymbolName } from "@/components/KontoSymbole";

export type KontoReiterName = "uebersicht" | "profil" | "abrechnung";

const UNTERZEILE: Record<KontoReiterName, string> = {
  uebersicht: "Persönliches und Einstellungen",
  profil: "Daten, Tennis, Bank und Einstellungen",
  abrechnung: "Was offen ist und was schon bezahlt wurde",
};

const REITER: { name: KontoReiterName; href: string; label: string }[] = [
  { name: "uebersicht", href: "/konto", label: "Übersicht" },
  { name: "profil", href: "/konto/daten", label: "Profil" },
  { name: "abrechnung", href: "/konto/abrechnung", label: "Abrechnung" },
];

/**
 * Kopf des Kontos am Rechner (Boards Konto): Titel, Satz je Reiter und rechts
 * der Schalter Übersicht · Profil · Abrechnung. Am Telefon bleibt der Kopf der
 * Unterseite mit „‹ Konto“ wie in iOS; dieser hier ist dort ausgeblendet.
 */
export function KontoReiter({ aktiv }: { aktiv: KontoReiterName }) {
  return (
    <header className="plan-kopf plaetze-kopf konto-kopf konto-reiter-kopf">
      <div className="kopf-text">
        {aktiv === "uebersicht" ? <h1 className="pagetitle">Konto</h1> : <p className="pagetitle">Konto</p>}
        <p className="unterzeile">{UNTERZEILE[aktiv]}</p>
      </div>
      <nav className="segtoggle plan-segmente konto-segmente" aria-label="Konto">
        {REITER.map((r) => (
          <Link key={r.name} href={r.href} aria-current={r.name === aktiv ? "page" : undefined}>{r.label}</Link>
        ))}
      </nav>
    </header>
  );
}

/**
 * Links neben den Seiten unter „Profil“ (Board Konto Profil). Der letzte
 * Eintrag heißt „Mitgliedschaft kündigen“ oder, ohne laufende
 * Mitgliedschaft, „Konto löschen“ (KontoUnterseite).
 */
export function ProfilNav({ aktiv, endeText }: { aktiv: string; endeText: string }) {
  // Dieselben Symbole wie in der Übersicht (konto/page.tsx, „Persönlich“)
  const eintraege: { href: string; label: string; symbol: KontoSymbolName }[] = [
    { href: "/konto/daten", label: "Meine Daten", symbol: "person" },
    { href: "/konto/notfall", label: "Notfallkontakt", symbol: "notfall" },
    { href: "/konto/tennis", label: "Tennis", symbol: "tennis" },
    { href: "/konto/bank", label: "Bankverbindung & Mandat", symbol: "karte" },
    { href: "/konto/einwilligungen", label: "Einwilligungen", symbol: "hand" },
    { href: "/konto/profil", label: "Einstellungen", symbol: "halbkreis" },
  ];
  return (
    <nav className="profil-nav" aria-label="Profil">
      {eintraege.map((e) => (
        <Link key={e.href} href={e.href} aria-current={aktiv === e.href ? "page" : undefined}>
          <KontoSymbol name={e.symbol} />
          {e.label}
        </Link>
      ))}
      <Link href="/konto/loeschen" className="gefahr" aria-current={aktiv === "/konto/loeschen" ? "page" : undefined}>
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M14 4h5v16h-5M10 8l-4 4 4 4M6 12h10" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" /></svg>
        {endeText}
      </Link>
    </nav>
  );
}
