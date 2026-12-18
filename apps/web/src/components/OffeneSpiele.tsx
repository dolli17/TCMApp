"use client";

import { useState, useTransition } from "react";
import { bookingActions, dayLabel, offenesSpielText, partnerFilterAusZeile, partnerFilterText } from "@tcm/core";
import { mitspielen } from "@/app/plan/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Avatare, LANGDATUM, UHR } from "./SpielKarteTeile";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Zeile aus offene_spiele; was dort leer sein kann, ist nullable. */
export interface OffenesSpiel {
  belegung_id: string;
  platz_name: string | null;
  beginn: string;
  ende: string;
  art_schluessel: string;
  art_name: string;
  bucher_name: string | null;
  bucher_id: string | null;
  /** Die eigene Buchung. */
  ist_eigene: boolean;
  /** Mitspieler ohne den Bucher */
  spieler: string[];
  frei: number;
  bin_dabei: boolean;
  /** "Nur für …" der Suche; null = offen */
  lk_von?: number | string | null;
  lk_bis?: number | string | null;
  fuer?: string | null;
}

/**
 * Wer noch jemanden zum Spielen sucht.
 *
 * Das ist die Funktion, die den groessten Unterschied macht: bei 300
 * Mitgliedern scheitern Partien nicht am Platz, sondern daran, dass zwei
 * Leute nichts voneinander wissen. Ein Klick traegt ein - keine Anfrage, keine
 * Zusage, kein Rundruf in der Gruppe.
 */
export function OffeneSpiele({
  spiele,
  jetzt,
  ich = null,
}: {
  spiele: OffenesSpiel[];
  /** Zeitpunkt der Seite als ISO-Zeitstempel - ab Spielbeginn nimmt buchung_mitspielen niemanden mehr. */
  jetzt: string;
  /** Der eigene volle Name - in den Avataren steht dafür „Du“. */
  ich?: string | null;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function beitreten(id: string) {
    starte(async () => {
      const e = await mitspielen(id);
      setMeldung({ ok: e.ok, text: e.meldung });
    });
  }

  if (spiele.length === 0) {
    return (
      <Leerzustand
        text="Gerade sucht niemand Mitspieler. Wenn du selbst buchst, schalte im Buchungsblatt „Mitspieler gesucht“ ein – dann steht deine Buchung hier."
        aktion={{ href: "/plan", label: "Zur Belegung" }}
      />
    );
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      <ul className="terminliste gruppe">
        {spiele.map((s) => {
          const von = new Date(s.beginn);
          const bis = new Date(s.ende);
          const eigenes = s.ist_eigene;
          const text = offenesSpielText(s, eigenes);
          const zusatz = partnerFilterText(partnerFilterAusZeile(s));
          const darf = bookingActions({
            startsAt: s.beginn, own: eigenes, joined: s.bin_dabei, partnerWanted: true, free: s.frei,
            now: new Date(jetzt),
          });

          return (
            <li key={s.belegung_id} className="karte offen-karte termin">
              {/* Board Spiele: „Morgen, 18:00“, Platz und Spielform, rechts die
                  LK; darunter die Spieler mit freien Plätzen, unten wer sucht. */}
              <div className="kopf">
                <div className="wann">
                  <b className="dpl tnum">
                    <span className="sr-only">{LANGDATUM.format(von)}, </span>
                    <span aria-hidden="true">{dayLabel(s.beginn, new Date(jetzt))}</span>
                    <time dateTime={s.beginn}>{UHR.format(von)} – {UHR.format(bis)}</time>
                  </b>
                  <small>{s.platz_name ?? "Platz"} · {s.art_name}</small>
                </div>
                {zusatz ? (
                  <span className="lk-marke offen-filter">{zusatz}</span>
                ) : (
                  <span className="lk-marke">alle LK</span>
                )}
              </div>
              <Avatare
                ich={s.bin_dabei || eigenes}
                namen={[
                  ...(!eigenes && s.bucher_name ? [s.bucher_name] : []),
                  ...s.spieler.filter((p) => p && p !== ich),
                ]}
                frei={s.frei}
              />
              <div className="fuss">
                <strong>{text.kopf}</strong>
                {text.dabei && <span className="sr-only">{text.dabei}</span>}
                {s.bin_dabei || eigenes ? (
                  <span className="dein-marker">
                    {eigenes ? "Dein Spiel" : "Du bist dabei"}
                  </span>
                ) : !darf.join ? null : (
                  <button data-laden
                    type="button"
                    className="knopf haupt klein"
                    disabled={laeuft}
                    onClick={() => beitreten(s.belegung_id)}
                  >
                    Mitspielen
                  </button>
                )}
              </div>
            </li>
          );
        })}
      </ul>
    </>
  );
}
