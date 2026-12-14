"use client";

import { useState, useTransition } from "react";
import { bookingActions, type Database } from "@tcm/core";
import { austragen, stornieren } from "@/app/plan/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Rueckfrage } from "./Rueckfrage";
import { Avatare, DatumKachel, LANGDATUM, UHR, relativerTag } from "./SpielKarteTeile";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Zeile aus meine_buchungen; was dort leer sein kann, ist nullable. */
export interface MeineBuchung {
  belegung_id: string;
  platz_name: string | null;
  beginn: string;
  ende: string;
  art_schluessel: string;
  art_name: string;
  titel: string | null;
  sorte: Database["public"]["Enums"]["belegungssorte"];
  bucher_name: string | null;
  /** Mitspieler ohne den Bucher */
  spieler: string[];
  bin_bucher: boolean;
  /** Termin eines Kindes (Handeln ohne Umschalter): sein Name statt „Du“, Aktionen mit seinem Kopf. */
  fuer?: { personId: string; vorname: string; name?: string } | null;
}

/**
 * Die eigenen Termine als Liste.
 *
 * Der Unterschied zwischen "gebucht" und "eingetragen" ist hier kein Detail,
 * sondern bestimmt, was man tun darf: der Bucher storniert die ganze Buchung,
 * ein Mitspieler traegt nur sich selbst aus. Beides hinter demselben Knopf zu
 * verstecken waere die Einladung, versehentlich vier Leuten den Platz zu
 * nehmen.
 */
export function MeineBuchungen({ buchungen, jetzt, ich = null, gesucht = [] }: {
  buchungen: MeineBuchung[];
  /** Zeitpunkt der Seite als ISO-Zeitstempel - ab Spielbeginn gibt es nichts mehr zu stornieren. */
  jetzt: string;
  /** Voller Name der handelnden Person - in der Liste der Mitspieler steht dafür „Du“. */
  ich?: string | null;
  /** Buchungen, die gerade Mitspieler suchen (offene_spiele). */
  gesucht?: string[];
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [nachfrage, setNachfrage] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  function ausfuehren(id: string, was: "storno" | "austragen", fuer?: string | null) {
    starte(async () => {
      const e = was === "storno" ? await stornieren(id, undefined, fuer) : await austragen(id, fuer);
      setMeldung({ ok: e.ok, text: e.meldung });
      setNachfrage(null);
    });
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      {/*
        Die Meldung steht vor der Leeransicht, nicht dahinter: wer seinen
        letzten Termin storniert, sah sonst nur eine leere Liste und erfuhr
        nie, ob die Stornierung durchging - die Liste war ja auch vorher schon
        fast leer.
      */}
      {buchungen.length === 0 && (
        <Leerzustand
          text="Für dich steht gerade nichts an."
          aktion={{ href: "/plan", label: "Freie Plätze ansehen" }}
        />
      )}

      <ul className="terminliste gruppe">
        {buchungen.map((b) => {
          const von = new Date(b.beginn);
          const bis = new Date(b.ende);
          const offen = nachfrage === b.belegung_id;
          // Wer gebucht hat, storniert; wer eingetragen ist, traegt sich aus -
          // beides nur bis Spielbeginn, so wie buchung_stornieren und buchung_austragen.
          // Austragen storniert die ganze Buchung, deshalb sagt die Nachfrage
          // das ausdruecklich.
          const darf = bookingActions({ startsAt: b.beginn, own: b.bin_bucher, joined: !b.bin_bucher, now: new Date(jetzt) });
          const moeglich = b.bin_bucher ? darf.cancel : darf.leave;
          const vorbei = bis.getTime() <= new Date(jetzt).getTime();

          return (
            <li key={b.belegung_id} className="karte spiel-karte termin">
              {/* Board Spiele: Datumskachel, Zeit groß, rechts die Marke,
                  darunter Tag, Platz, Spielform und die Spieler. */}
              <DatumKachel d={von} />
              <div className="spiel-text">
                <div className="kopf">
                  <b className="zeit dpl tnum">{UHR.format(von)} – {UHR.format(bis)}</b>
                  <span className="dein-marker">
                    {b.fuer
                      ? b.bin_bucher ? `Gebucht für ${b.fuer.vorname}` : `${b.fuer.vorname} ist dabei`
                      : b.bin_bucher ? "Dein Spiel" : "Du bist dabei"}
                  </span>
                </div>
                <p className="wo">
                  <span className="sr-only">{LANGDATUM.format(von)} · </span>
                  <span aria-hidden="true">{relativerTag(von, new Date(jetzt))} · </span>
                  {b.platz_name ?? "Platz"} · {b.sorte === "sperrung" ? (b.titel ?? b.art_name) : b.art_name}
                </p>
                <div className="spieler-zeile">
                  <Avatare
                    ich={b.fuer ? (b.fuer.name ?? b.fuer.vorname) : true}
                    eng
                    namen={[
                      ...(!b.bin_bucher && b.bucher_name ? [b.bucher_name] : []),
                      ...b.spieler.filter((p) => p !== (b.fuer ? b.fuer.name : ich)),
                    ]}
                  />
                  <span className="mit-wem">
                    {b.bin_bucher
                      ? b.spieler.length > 0
                        ? `mit ${b.spieler.join(", ")}`
                        : gesucht.includes(b.belegung_id) ? "Mitspieler gesucht" : "noch ohne Mitspieler"
                      : `gebucht von ${b.bucher_name ?? "unbekannt"}`}
                  </span>
                </div>
              <div className="fuss">
                {!moeglich ? (
                  <span className="mit">{vorbei ? "Vorbei" : "Läuft"}</span>
                ) : (
                  <>
                    <button data-laden
                      type="button"
                      className="leise-rot"
                      disabled={laeuft}
                      onClick={() => setNachfrage(b.belegung_id)}
                    >
                      {b.bin_bucher ? "Stornieren" : "Austragen"}
                    </button>
                    {offen && (
                      <Rueckfrage
                        name={b.bin_bucher ? "Stornieren" : "Austragen"}
                        gefahr
                        onAbbrechen={() => setNachfrage(null)}
                      >
                        <span>
                          {b.bin_bucher
                            ? "Die Buchung wird storniert. Alle Beteiligten werden benachrichtigt."
                            : b.fuer
                              ? `Trägst du ${b.fuer.vorname} aus, wird die ganze Buchung storniert. Alle Beteiligten werden benachrichtigt.`
                              : "Trägst du dich aus, wird die ganze Buchung storniert. Alle Beteiligten werden benachrichtigt."}
                        </span>
                        <span className="knopfreihe">
                          <button data-laden
                            type="button"
                            className="knopf gefahr klein"
                            disabled={laeuft}
                            onClick={() => ausfuehren(b.belegung_id, b.bin_bucher ? "storno" : "austragen", b.fuer?.personId)}
                          >
                            {b.bin_bucher ? "Wirklich stornieren" : "Austragen und stornieren"}
                          </button>
                          <button
                            type="button"
                            className="knopf leise klein"
                            disabled={laeuft}
                            onClick={() => setNachfrage(null)}
                          >
                            Abbrechen
                          </button>
                        </span>
                      </Rueckfrage>
                    )}
                  </>
                )}
              </div>
              </div>
            </li>
          );
        })}
      </ul>
    </>
  );
}
