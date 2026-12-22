import Image from "next/image";
import Link from "next/link";
import zeichen from "@tcm/ui/motive/tcm_zeichen.svg";
import ball from "@tcm/ui/motive/tcm_ball.svg";
import anlage from "@tcm/ui/anlage.svg";
import postfach from "@tcm/ui/motive/tcm_postfach.svg";
import abgelaufen from "@tcm/ui/motive/tcm_abgelaufen.svg";
import tor from "@tcm/ui/motive/tcm_tor.svg";

const bilder = { postfach, abgelaufen, tor };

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
  anmeldungLaeuft,
  bild,
  klasse,
  vorspann,
  rechtliches = true,
  karte = false,
  children,
}: {
  /** Neues Design (Login, Passwort): Logo, Titel und Felder in einer weißen Karte. */
  karte?: boolean;
  /** Nur die Anmeldung hat einen Ausblick und einen beweglichen Ball. */
  anmeldungLaeuft?: boolean;
  bild?: keyof typeof bilder;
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
        {anmeldungLaeuft !== undefined && <div className="anmelde-ausblick" style={{ backgroundImage: `url(${anlage.src})` }} />}
        {vorspann ?? (bild ? (
          <Image className="anmelde-bild" src={bilder[bild]} alt="" unoptimized />
        ) : (
          <div className="anmelde-logo">
            <Image src={zeichen} alt="TC Muckensturm" width={230} priority unoptimized />
            <span className={anmeldungLaeuft ? "logo-ball springt" : "logo-ball"} style={{ backgroundImage: `url(${ball.src})` }} />
          </div>
        ))}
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
