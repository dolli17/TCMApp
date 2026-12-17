import Image from "next/image";
import Link from "next/link";
import logo from "@tcm/ui/logo.png";
import logoWeiss from "@tcm/ui/logo-weiss.png";

/**
 * Der Rahmen der Anmeldeseiten im iOS-Stil (TCM-56, Vorlage
 * apps/ios/…/Anmeldung/AnmeldeSeite.swift)
 *
 * Grund wie die anderen Seiten (gruppen-grund). Oben das Vereinslogo (im
 * Dunkeln in Weiß), der Titel fett und mittig, darunter mittig die
 * Unterzeile. Der Inhalt besteht aus Gruppen (.anmelde-gruppe, .formraster),
 * dem breiten Haupt-Knopf und leisen Verweisen. Unten leise Datenschutz ·
 * Impressum. Kein Kicker und kein Titel in Space Grotesk mehr.
 *
 * Mit `vorspann` (Onboarding) steht statt des Logos die Kopfleiste des
 * Assistenten oben, der Titel steht dann links wie ein großer iOS-Titel.
 */
export function AnmeldeBuehne({
  titel,
  unterzeile,
  breit = false,
  klasse,
  vorspann,
  rechtliches = true,
  karte = false,
  children,
}: {
  /** Neues Design (Login, Passwort): Logo, Titel und Felder in einer weißen Karte. */
  karte?: boolean;
  /** Steht anstelle des Logos über dem Titel, etwa Schritt und Fortschritt des Onboardings. */
  vorspann?: React.ReactNode;
  titel: string;
  unterzeile?: string;
  /** Breiteres Formular, etwa für den Mitgliedsantrag */
  breit?: boolean;
  /** Zusaetzliche Klasse fuer den Inhalt, etwa "rechtstext" */
  klasse?: string;
  /** Datenschutz · Impressum unten; fehlt auf den Rechtstexten selbst. */
  rechtliches?: boolean;
  children: React.ReactNode;
}) {
  return (
    <div className={`auth neu${breit ? " antragsseite" : ""}${vorspann ? " mit-vorspann" : ""}${karte ? " auth-karte" : ""}`}>
      <Rahmen karte={karte}>
      <header className="buehne">
        {vorspann ?? (
          <div className="anmelde-logo">
            <Image src={logo} alt="TC Muckensturm" width={230} priority className="logo-hell" />
            <Image src={logoWeiss} alt="TC Muckensturm" width={230} priority className="logo-dunkel" />
          </div>
        )}
        <h1>{titel}</h1>
        {unterzeile && <p>{unterzeile}</p>}
      </header>
      <div className={`sheet${klasse ? ` ${klasse}` : ""}`}>
        {children}
        {rechtliches && (
          <p className="rechtliches">
            <Link href="/datenschutz">Datenschutz</Link> <span aria-hidden="true">·</span> <Link href="/impressum">Impressum</Link>
          </p>
        )}
      </div>
      </Rahmen>
    </div>
  );
}

function Rahmen({ karte, children }: { karte: boolean; children: React.ReactNode }) {
  return karte ? <div className="auth-kasten">{children}</div> : <>{children}</>;
}
