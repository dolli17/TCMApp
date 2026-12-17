import Image from "next/image";
import Link from "next/link";
import logo from "@tcm/ui/logo.png";
import logoWeiss from "@tcm/ui/logo-weiss.png";

const SEITEN = [
  { pfad: "/satzung", name: "Satzung" },
  { pfad: "/beitragsordnung", name: "Beitragsordnung" },
  { pfad: "/datenschutz", name: "Datenschutz" },
  { pfad: "/impressum", name: "Impressum" },
] as const;

/**
 * Rahmen der Rechtstexte im neuen Design (Satzung, Beitragsordnung,
 * Datenschutz, Impressum)
 *
 * Wie ein Dokument: oben links das Logo (nur ohne Seitenleiste), die Reiter
 * zwischen den vier Texten als Kapseln, der Titel groß links, darunter die
 * Fassung als Marke. Der Text steht in einer weißen Karte mit ruhiger
 * Lesebreite.
 */
export function Rechtsseite({
  pfad,
  titel,
  unterzeile,
  fassung,
  children,
}: {
  pfad: (typeof SEITEN)[number]["pfad"];
  titel: string;
  unterzeile: string;
  /** „Version 1, gültig ab …“, als Marke unter dem Titel */
  fassung?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="rechtsseite neu">
      <div className="rechts-oben">
        <Link href="/" className="rechts-logo" aria-label="TC Muckensturm – zur App">
          <Image src={logo} alt="" width={150} priority className="logo-hell" />
          <Image src={logoWeiss} alt="" width={150} priority className="logo-dunkel" />
        </Link>
        <nav className="rechts-reiter" aria-label="Rechtliches">
          {SEITEN.map((s) => (
            <Link key={s.pfad} href={s.pfad} aria-current={s.pfad === pfad ? "page" : undefined}>
              {s.name}
            </Link>
          ))}
        </nav>
      </div>
      <header className="rechts-kopf">
        <h1>{titel}</h1>
        <p>{unterzeile}</p>
        {fassung && <span className="rechts-fassung">{fassung}</span>}
      </header>
      <article className="rechtstext rechts-text">{children}</article>
      <p className="rechts-fuss">
        <Link href="/">Zur App</Link>
      </p>
    </div>
  );
}
