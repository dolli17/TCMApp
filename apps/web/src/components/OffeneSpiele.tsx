"use client";

import { useState, useTransition } from "react";
import { bookingActions, offenesSpielText, partnerFilterAusZeile, partnerFilterText } from "@tcm/core";
import { mitspielen } from "@/app/plan/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Avatare, LANGDATUM, UHR, relativerTag } from "./SpielKarteTeile";

export interface OffenesSpiel {
  booking_id: string;
  court_name: string | null;
  starts_at: string;
  ends_at: string;
  type_code: string;
  type_name: string;
  owner_name: string | null;
  owner_member_id: string | null;
  players: string[];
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
  eigene = [],
  jetzt,
  ich = null,
}: {
  spiele: OffenesSpiel[];
  /** Buchungen, die das angemeldete Mitglied selbst gebucht hat */
  eigene?: string[];
  /** Zeitpunkt der Seite als ISO-Zeitstempel - ab Spielbeginn nimmt join_booking niemanden mehr. */
  jetzt: string;
  /** Voller Name des Mitglieds - in den Avataren steht dafür „Du“. */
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
        <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">
          {meldung.text}
        </div>
      )}

      <ul className="terminliste gruppe">
        {spiele.map((s) => {
          const von = new Date(s.starts_at);
          const bis = new Date(s.ends_at);
          const eigenes = eigene.includes(s.booking_id);
          const text = offenesSpielText(s, eigenes);
          const zusatz = partnerFilterText(partnerFilterAusZeile(s));
          const darf = bookingActions({
            startsAt: s.starts_at, own: eigenes, joined: s.bin_dabei, partnerWanted: true, free: s.frei,
            now: new Date(jetzt),
          });

          return (
            <li key={s.booking_id} className="karte offen-karte termin">
              {/* Board Spiele: „Morgen, 18:00“, Platz und Spielform, rechts die
                  LK; darunter die Spieler mit freien Plätzen, unten wer sucht. */}
              <div className="kopf">
                <div className="wann">
                  <b className="dpl tnum">
                    <span className="sr-only">{LANGDATUM.format(von)}, </span>
                    <span aria-hidden="true">{relativerTag(von, new Date(jetzt), true)}, </span>
                    {UHR.format(von)}
                    <span className="sr-only"> bis {UHR.format(bis)}</span>
                  </b>
                  <small>{s.court_name ?? "Platz"} · {s.type_name}</small>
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
                  ...(!eigenes && s.owner_name ? [s.owner_name] : []),
                  ...s.players.filter((p) => p && p !== ich),
                ]}
                frei={s.frei}
              />
              <div className="fuss">
                <strong>{text.kopf}</strong>
                {text.dabei && <span className="sr-only">{text.dabei}</span>}
                {s.bin_dabei || eigenes ? (
                  <span className="dein-marker">Du bist dabei</span>
                ) : !darf.join ? null : (
                  <button
                    type="button"
                    className="knopf haupt klein"
                    disabled={laeuft}
                    onClick={() => beitreten(s.booking_id)}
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
