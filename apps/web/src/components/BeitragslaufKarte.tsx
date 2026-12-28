"use client";

import { useState, type ReactNode } from "react";
import { formatCents, isoDateLabel } from "@tcm/core";
import { beitraegeNachziehen } from "@/app/admin/finanzen/aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { mitNeuemStand } from "@/lib/finanzen";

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
  anzahl: number;
  summeCent: number;
  /** Stichtag der Vorschau, ISO */
  stichtag: string;
  /** Ein Hinweis über dem Knopf. Er wechselt mit dem Lauf und erst nach dem Haken: Sonst rutschte der Knopf weg. */
  children?: ReactNode;
}) {
  const [gefragt, setGefragt] = useState(false);
  const { meldung, laeuft, abschicken } = useAbschluss();
  const { jahr, aktuellesJahr, anzahl, summeCent, stichtag, children } = useGehalten(geladen, meldung);
  const zurueck = () => setGefragt(false);

  const forderungen = `${anzahl} ${anzahl === 1 ? "Forderung" : "Forderungen"} über ${formatCents(summeCent)}`;

  return (
    <section className="karte" style={{ marginBottom: 18 }}>
      <h2 className="dpl">Stand der Beiträge</h2>
      {children}

      {meldung && <Rueckmeldung meldung={meldung} />}

      {jahr > aktuellesJahr ? (
        <p className="unterzeile">
          Die Beiträge für {jahr} entstehen von selbst in der Nacht zum {isoDateLabel(stichtag)}. Nach
          heutigem Stand sind das {forderungen}.
        </p>
      ) : jahr < aktuellesJahr ? (
        <p className="unterzeile">Die Beiträge für {jahr} sind abgerechnet.</p>
      ) : anzahl === 0 ? (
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
                    beitraegeNachziehen({ anzahl, summeCent }),
                    "Die Forderungen können trotzdem schon erzeugt sein. Lade die Seite neu: Die Karte zeigt, was noch fehlt.",
                  ), zurueck, undToast(zurueck))}
                >
                  <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird erzeugt…">{`${forderungen} erzeugen`}</KnopfInhalt>
                </button>
                <button type="button" className="knopf leise" disabled={laeuft} onClick={zurueck}>
                  Doch nicht
                </button>
              </>
            ) : (
              <button type="button" className="knopf" disabled={laeuft} onClick={() => setGefragt(true)}>
                Jetzt nachziehen
              </button>
            )}
          </div>
        </>
      )}
    </section>
  );
}
