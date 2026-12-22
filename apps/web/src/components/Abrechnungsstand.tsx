import { formatCents, type ForderungZeile } from "@tcm/core";
import { abrechnungsAnteile, postenText } from "@/lib/konto";

/** Das Konto und die Detailseite nennen zum Datum jeweils nur den Teilbetrag. */
export function Abrechnungsstand({ forderungen, laufend, posten, summe }: {
  forderungen: ForderungZeile[];
  laufend: number;
  posten: number;
  summe: number;
}) {
  const anteile = abrechnungsAnteile(forderungen, laufend);
  return (
    <>
      <p className="geld-kicker">{posten === 0 ? "Nichts offen" : `Gesamt offen · ${postenText(posten)}`}</p>
      <p className="geld-summe tnum">{formatCents(summe)}</p>
      {anteile.length > 0 && (
        <dl className="geld-anteile">
          {anteile.map(({ titel, cent }) => (
            <div key={titel}>
              <dt>{titel}</dt>
              <dd className="tnum">{formatCents(cent)}</dd>
            </div>
          ))}
        </dl>
      )}
    </>
  );
}
