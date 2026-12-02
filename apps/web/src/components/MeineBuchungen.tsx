"use client";

import { useState, useTransition } from "react";
import { bookingActions } from "@tcm/core";
import { austragen, stornieren } from "@/app/plan/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Rueckfrage } from "./Rueckfrage";

export interface MeineBuchung {
  booking_id: string;
  court_name: string | null;
  starts_at: string;
  ends_at: string;
  type_code: string;
  type_name: string;
  title: string | null;
  kind: "booking" | "blocking";
  owner_name: string | null;
  players: string[];
  bin_bucher: boolean;
}

const TAG = new Intl.DateTimeFormat("de-DE", {
  weekday: "long",
  day: "2-digit",
  month: "long",
  timeZone: "Europe/Berlin",
});

const UHR = new Intl.DateTimeFormat("de-DE", {
  hour: "2-digit",
  minute: "2-digit",
  timeZone: "Europe/Berlin",
});

/**
 * Die eigenen Termine als Liste.
 *
 * Der Unterschied zwischen "gebucht" und "eingetragen" ist hier kein Detail,
 * sondern bestimmt, was man tun darf: der Bucher storniert die ganze Buchung,
 * ein Mitspieler traegt nur sich selbst aus. Beides hinter demselben Knopf zu
 * verstecken waere die Einladung, versehentlich vier Leuten den Platz zu
 * nehmen.
 */
export function MeineBuchungen({ buchungen, jetzt }: {
  buchungen: MeineBuchung[];
  /** Zeitpunkt der Seite als ISO-Zeitstempel - ab Spielbeginn gibt es nichts mehr zu stornieren. */
  jetzt: string;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [nachfrage, setNachfrage] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  function ausfuehren(id: string, was: "storno" | "austragen") {
    starte(async () => {
      const e = was === "storno" ? await stornieren(id) : await austragen(id);
      setMeldung({ ok: e.ok, text: e.meldung });
      setNachfrage(null);
    });
  }

  return (
    <>
      {meldung && (
        <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">
          {meldung.text}
        </div>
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
          const von = new Date(b.starts_at);
          const bis = new Date(b.ends_at);
          const offen = nachfrage === b.booking_id;
          // Wer gebucht hat, storniert; wer eingetragen ist, traegt sich aus -
          // beides nur bis Spielbeginn, so wie cancel_booking und leave_booking.
          // Austragen storniert die ganze Buchung, deshalb sagt die Nachfrage
          // das ausdruecklich.
          const darf = bookingActions({ startsAt: b.starts_at, own: b.bin_bucher, joined: !b.bin_bucher, now: new Date(jetzt) });
          const moeglich = b.bin_bucher ? darf.cancel : darf.leave;
          const vorbei = bis.getTime() <= new Date(jetzt).getTime();

          return (
            <li key={b.booking_id} className="karte spiel-karte termin">
              {/* Entwurf "Meine & offene Spiele": groß die Zeit, rechts die Marke,
                  darunter Tag, Platz und Mitspieler; im Fuß die eine Handlung. */}
              <div className="kopf">
                <b className="zeit dpl tnum">{UHR.format(von)} – {UHR.format(bis)}</b>
                <span className="dein-marker">{b.bin_bucher ? "Dein Spiel" : "Du bist dabei"}</span>
              </div>
              <p className="wo">
                <strong>{TAG.format(von)}</strong> · {b.court_name ?? "Platz"} ·{" "}
                {b.kind === "blocking" ? (b.title ?? b.type_name) : b.type_name}
                {!b.bin_bucher && b.owner_name ? ` · gebucht von ${b.owner_name}` : ""}
                {b.players.length > 0 ? ` · mit ${b.players.join(", ")}` : ""}
              </p>

              <div className="fuss">
                {!moeglich ? (
                  <span className="mit">{vorbei ? "Vorbei" : "Läuft"}</span>
                ) : (
                  <>
                    <span className="mit">{b.bin_bucher ? "Stornieren geht bis Spielbeginn" : ""}</span>
                    <button
                      type="button"
                      className="leise-rot"
                      disabled={laeuft}
                      onClick={() => setNachfrage(b.booking_id)}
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
                            : "Trägst du dich aus, wird die ganze Buchung storniert. Alle Beteiligten werden benachrichtigt."}
                        </span>
                        <span className="knopfreihe">
                          <button
                            type="button"
                            className="knopf gefahr klein"
                            disabled={laeuft}
                            onClick={() => ausfuehren(b.booking_id, b.bin_bucher ? "storno" : "austragen")}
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
            </li>
          );
        })}
      </ul>
    </>
  );
}
