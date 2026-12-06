import Link from "next/link";
import { getCurrentMember } from "@/lib/supabase/server";

/**
 * Kopf einer Unterseite des Kontos: zurück zum Konto (oder mit `zuProfil`
 * zum Profil, wo Persönliches und Einstellungen stehen; TCM-42), darunter der Titel und
 * gegebenenfalls ein Satz dazu. Die Karte darunter wiederholt den Titel nicht
 * (U56) - sie bekommt `ohneTitel`.
 */
export async function KontoUnterseite({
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
  // Zurück geht es zu der Seite, die den Namen des Mitglieds trägt (docs/begriffe.md).
  const angemeldet = zuProfil ? await getCurrentMember() : null;
  const name = [angemeldet?.member?.first_name, angemeldet?.member?.last_name].filter(Boolean).join(" ") || "Zurück";
  return (
    <div className="konto-unterseite neu">
      <header className="unterseite-kopf">
        {zuProfil ? (
          <Link href="/konto/profil" className="zurueck">‹ {name}</Link>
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
