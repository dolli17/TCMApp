import Link from "next/link";

/**
 * Kopf einer Unterseite des Kontos: zurück zum Konto (oder mit `zuProfil`
 * zum Profil, wo Persönliches und Einstellungen stehen; TCM-42), darunter der Titel und
 * gegebenenfalls ein Satz dazu. Die Karte darunter wiederholt den Titel nicht
 * (U56) - sie bekommt `ohneTitel`.
 */
export function KontoUnterseite({
  titel,
  text,
  zuProfil = false,
  children,
}: {
  titel: string;
  text?: string;
  /** Die Seite liegt hinter dem Profil (Persönlich, Einstellungen). */
  zuProfil?: boolean;
  children: React.ReactNode;
}) {
  return (
    <div className="konto-unterseite">
      <header className="unterseite-kopf">
        {zuProfil ? (
          <Link href="/konto/profil" className="zurueck">‹ Profil</Link>
        ) : (
          <Link href="/konto" className="zurueck">‹ Konto</Link>
        )}
        <h1 className="pagetitle">{titel}</h1>
        {text && <p className="unterzeile">{text}</p>}
      </header>
      {children}
    </div>
  );
}
