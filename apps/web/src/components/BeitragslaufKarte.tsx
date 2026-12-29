"use client";

import { useState, type ReactNode } from "react";
import { formatCents, isoDateLabel } from "@tcm/core";
import { beitraegeNachziehen } from "@/app/admin/finanzen/aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { istAlt, mitNeuemStand, useStand } from "@/lib/finanzen";

/**
 * Wann die Beiträge eines Jahres entstehen und der Knopf, der sie von Hand
 * nachzieht.
 *
 * Die Beiträge entstehen von selbst mit dem nächtlichen Lauf: zum 01.01. für
 * alle, bei einem Eintritt im Lauf des Jahres am nächsten Morgen. Von Hand lässt sich nur
 * nachziehen, was zum heutigen Tag fehlt (beitraege_nachziehen_jetzt); das
 * ist beliebig oft wiederholbar und erzeugt nichts doppelt. Für ein künftiges
 * Jahr gibt es deshalb keinen Knopf, nur die Vorschau.
 *
 * Bewusst mit Zwischenschritt: die Nachfrage nennt Zahl und Summe aus der
 * Vorschau, damit der Vorstand vorher sieht, was gleich entsteht.
 */
export function BeitragslaufKarte(geladen: {
  jahr: number;
  aktuellesJahr: number;
  /** Aus beitraege_vorschau: was entstehen würde */
  geplant: { anzahl: number; summe_cent: number };
  /** Stichtag der Vorschau, ISO */
  stichtag: string;
  /** Der Hinweis über der Karte. Er geht mit dem Lauf, aber erst nach dem Haken: Sonst rutschte der Knopf weg. */
  children?: ReactNode;
}) {
  const [gefragt, setGefragt] = useState(false);
  const { meldung, laeuft, abschicken } = useAbschluss();
  const { jahr, aktuellesJahr, geplant, stichtag, children } = useGehalten(geladen, meldung);
  const zurueck = () => setGefragt(false);
  useStand(geladen.geplant);

  const forderungen = `${geplant.anzahl} ${geplant.anzahl === 1 ? "Forderung" : "Forderungen"} über ${formatCents(geplant.summe_cent)}`;

  return (
    <>
      {children}
      <section className="karte" style={{ marginBottom: 18 }}>
        <h2 className="dpl">Stand der Beiträge</h2>

        {meldung && <Rueckmeldung meldung={meldung} />}

        {jahr > aktuellesJahr ? (
          <p className="unterzeile">
            Die Beiträge für {jahr} entstehen von selbst in der Nacht zum {isoDateLabel(stichtag)}. Nach
            heutigem Stand sind das {forderungen}.
          </p>
        ) : jahr < aktuellesJahr ? (
          <p className="unterzeile">Die Beiträge für {jahr} sind abgerechnet.</p>
        ) : geplant.anzahl === 0 ? (
          <p className="unterzeile">Für {jahr} ist alles berechnet. Neue Mitglieder kommen am Morgen nach dem Eintritt dazu.</p>
        ) : (
          <>
            <p className="unterzeile">
              Zum heutigen Tag fehlen noch {forderungen}. Sie entstehen sonst morgen früh von selbst;
              eingezogen wird damit noch nichts.
            </p>
            <div className="fenster-fuss">
              {gefragt ? (
                <>
                  <button
                    type="button"
                    className="knopf haupt"
                    disabled={laeuft}
                    onClick={() => abschicken(() => mitNeuemStand(
                      beitraegeNachziehen(geplant),
                      `Die Forderungen können trotzdem schon erzeugt sein. Lade die Seite neu und sieh unter „Beitragslauf ${jahr}“ nach, was noch fehlt.`,
                      false,
                    ), zurueck, undToast(zurueck))}
                  >
                    <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird erzeugt…">{`${forderungen} erzeugen`}</KnopfInhalt>
                  </button>
                  <button type="button" className="knopf leise" disabled={laeuft || !!meldung?.danach} onClick={zurueck}>
                    Doch nicht
                  </button>
                </>
              ) : (
                <button type="button" className="knopf" disabled={laeuft} onClick={() => setGefragt(!istAlt())}>
                  Jetzt nachziehen
                </button>
              )}
            </div>
          </>
        )}
      </section>
    </>
  );
}
