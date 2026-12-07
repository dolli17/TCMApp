import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import type { ReactNode } from "react";

/**
 * Der Kopf einer Verwaltungsseite (docs/design/clubhaus/verwaltung):
 * Rueckweg (am Telefon "‹ Verwaltung"), Titel, eine Unterzeile; rechts die
 * eine Hauptaktion in Gelb (Regel 4) - am Telefon kompakt in der Titelzeile.
 *
 * Eine Unterseite (mit `zurueck`) sieht aus wie die des Mitglieds: blauer
 * Rueckweg mit vollem Tippziel, keine Kennzeile darueber - der Rueckweg sagt
 * schon, wo man ist (U63).
 *
 * Im iOS-Stil (TCM-44, docs/design/ios-stil.md Abschnitt 2) steht über dem
 * großen Titel keine Kennzeile mehr; am Schreibtisch sagt die Seitenleiste,
 * wo man ist.
 */
export function VerwaltungsKopf({
  titel,
  unterzeile,
  zurueck,
  marke,
  ohneZurueck,
  children,
}: {
  titel: string;
  unterzeile?: ReactNode;
  zurueck?: { href: string; text: string };
  /** Statusmarke neben dem Titel */
  marke?: ReactNode;
  /** Kein Rueckweg, etwa fuer den Platzwart, der die Uebersicht nicht sehen darf */
  ohneZurueck?: boolean;
  children?: ReactNode;
}) {
  return (
    <header className={`verwaltung-kopf${zurueck ? " unterseite" : ""}`}>
      <div>
        <div className="titelzeile titel-mit-zurueck">
          {ohneZurueck ? null : zurueck ? (
            <ZurueckKnopf href={zurueck.href} label={`Zurück zu ${zurueck.text}`} />
          ) : (
            // Am Telefon fehlt die Seitenleiste: der Weg zurück zur Übersicht
            <ZurueckKnopf href="/admin" label="Zurück zur Verwaltung" className="nur-telefon" />
          )}
          <h1 className="pagetitle">{titel}</h1>
          {marke}
        </div>
        {unterzeile && <p className="unterzeile">{unterzeile}</p>}
      </div>
      {children && <div className="aktionen">{children}</div>}
    </header>
  );
}
