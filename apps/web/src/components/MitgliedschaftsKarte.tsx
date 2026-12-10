"use client";

import Link from "next/link";
import { useState, useTransition } from "react";
import { berlinDay, isoDateLabel, kuendigungStand, type AkteMitgliedschaft } from "@tcm/core";
import {
  kuendigungBestaetigen,
  mitgliedschaftBeenden,
  mitgliedschaftEndeAufheben,
  zahlerSetzen,
} from "@/app/admin/mitglieder/[id]/aktionen";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Personensuche, type Person } from "@/components/Personensuche";
import { Rueckmeldung } from "@/components/Rueckmeldung";

interface Props {
  personId: string;
  /** Neueste zuerst, wie person_akte sie liefert. */
  mitgliedschaften: AkteMitgliedschaft[];
  minderjaehrig: boolean;
  /** Für den Zahler: wer im Verein gewählt werden kann (verzeichnis). */
  verzeichnis: Person[];
}

/**
 * Mitgliedschaft: Nummer, Eintritt, Ende, Kündigung und wer zahlt.
 *
 * Eine Kündigung reicht die Person selbst ein; hier bestätigt sie der
 * Vorstand (kuendigung_bestaetigen). Ein Ende ohne Kündigung trägt der
 * Vorstand direkt ein (mitgliedschaft_beenden); solange der Austritt nicht
 * vollzogen ist, lässt es sich aufheben. Den Austritt selbst vollzieht die
 * Datenbank nach dem letzten Tag.
 *
 * Das Beenden ist zweistufig: erst das Formular, dann der Knopf, der es
 * wirklich tut. Kein window.confirm.
 */
export function MitgliedschaftsKarte(props: Props) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [beendenOffen, setBeendenOffen] = useState(false);
  const [zahlerOffen, setZahlerOffen] = useState(false);
  const [zahler, setZahler] = useState<string | null>(null);

  const heute = berlinDay(new Date());
  // Der Regelfall im Verein ist der Austritt zum Jahresende (U46).
  const jahresende = `${heute.slice(0, 4)}-12-31`;
  const [ende, setEnde] = useState(jahresende);

  const ms = props.mitgliedschaften[0] ?? null;
  const stand = ms ? kuendigungStand(ms, heute) : null;
  const zahlerName = ms?.zahler_id ? props.verzeichnis.find((p) => p.id === ms.zahler_id) : null;

  function tun(aktion: () => Promise<{ ok: boolean; meldung: string }>, danach?: () => void) {
    starte(async () => {
      const e = await aktion();
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) danach?.();
    });
  }

  if (!ms) {
    return (
      <section className="karte einstellungen" aria-label="Mitgliedschaft">
        <h2 className="dpl">Mitgliedschaft</h2>
        <p className="unterzeile">
          Keine Mitgliedschaft erfasst. Die Person ist im Verein bekannt, etwa als Elternteil oder Zahler,
          aber kein Mitglied.
        </p>
      </section>
    );
  }

  const vollzogen = ms.austritt_vollzogen_am !== null;

  return (
    <section className="karte einstellungen" aria-label="Mitgliedschaft">
      <h2 className="dpl">Mitgliedschaft</h2>

      {meldung && <Rueckmeldung bleibt meldung={meldung} />}

      <p className="unterzeile">
        {ms.nummer ? `Nummer ${ms.nummer}, ` : ""}Eintritt {isoDateLabel(ms.beginn)}.{" "}
        {stand?.text}
        {ms.kuendigung_grund ? ` (${ms.kuendigung_grund})` : ""}
        {vollzogen ? `, Austritt vollzogen am ${isoDateLabel(ms.austritt_vollzogen_am!.slice(0, 10))}` : ""}.
      </p>

      {stand?.stand === "eingereicht" && (
        <div className="einstellung">
          <span className="titel">Kündigung bestätigen</span>
          <span className="beschreibung">
            Die Person hat gekündigt. Mit der Bestätigung bekommt sie eine Nachricht; zurücknehmen kann sie
            dann nur noch der Vorstand.
          </span>
          <button
            data-laden
            className="knopf klein"
            disabled={laeuft}
            onClick={() => tun(() => kuendigungBestaetigen(props.personId, ms.id))}
          >
            Bestätigen
          </button>
        </div>
      )}

      {ms.ende && !vollzogen && (
        <div className="einstellung">
          <span className="titel">Ende aufheben</span>
          <span className="beschreibung">Die Mitgliedschaft läuft dann weiter, als wäre nie gekündigt worden.</span>
          <button
            data-laden
            className="knopf leise klein"
            disabled={laeuft}
            onClick={() => tun(() => mitgliedschaftEndeAufheben(props.personId, ms.id))}
          >
            Aufheben
          </button>
        </div>
      )}

      {!ms.ende &&
        (!beendenOffen ? (
          <button data-laden className="knopf leise" disabled={laeuft} onClick={() => setBeendenOffen(true)}>
            Austritt eintragen
          </button>
        ) : (
          <form action={(fd) => tun(() => mitgliedschaftBeenden(fd), () => setBeendenOffen(false))}>
            <input type="hidden" name="person" value={props.personId} />
            <input type="hidden" name="mitgliedschaft" value={ms.id} />
            <div className="formraster">
              <div className="austritt-datum">
                <label>
                  <span>Austritt zum</span>
                  <KapselFeld type="date" name="ende" required value={ende} onChange={(e) => setEnde(e.target.value)} />
                </label>
                <div className="filterchips" role="group" aria-label="Austritt vorbelegen">
                  <button type="button" aria-pressed={ende === jahresende} onClick={() => setEnde(jahresende)}>
                    zum Jahresende
                  </button>
                  <button type="button" aria-pressed={ende === heute} onClick={() => setEnde(heute)}>
                    sofort
                  </button>
                </div>
              </div>
              <label>
                <span>Grund</span>
                <input type="text" name="grund" placeholder="z. B. Umzug" />
              </label>
            </div>
            <p className="hinweis">Offene Forderungen bleiben bestehen – ein Austritt löscht keine Schulden.</p>
            <div className="fenster-fuss" style={{ padding: 0 }}>
              <button type="button" className="knopf leise" disabled={laeuft} onClick={() => setBeendenOffen(false)}>
                Abbrechen
              </button>
              <button className="knopf gefahr" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird eingetragen…">
                  {ende ? `Zum ${isoDateLabel(ende)} beenden` : "Wirklich beenden"}
                </KnopfInhalt>
              </button>
            </div>
          </form>
        ))}

      {!vollzogen && (
        <div className="einstellung">
          <span className="titel">Wer zahlt</span>
          <span className="beschreibung">
            {ms.zahler_id ? (
              <>
                Es zahlt{" "}
                <Link href={`/admin/mitglieder/${ms.zahler_id}?teil=bank`}>
                  {zahlerName ? `${zahlerName.vorname} ${zahlerName.nachname}` : "eine andere Person"}
                </Link>
                , über deren Mandat.
              </>
            ) : props.minderjaehrig ? (
              "Für eine minderjährige Person zahlt eine volljährige Person. Noch ist niemand eingetragen."
            ) : (
              "Die Person zahlt selbst."
            )}
          </span>
          {!zahlerOffen && (
            <button className="knopf leise klein" disabled={laeuft} onClick={() => setZahlerOffen(true)}>
              {ms.zahler_id ? "Ändern" : "Zahler eintragen"}
            </button>
          )}
        </div>
      )}
      {zahlerOffen && (
        <div className="formraster">
          <Personensuche
            label="Zahler"
            verzeichnis={props.verzeichnis}
            gewaehlt={zahler}
            onWahl={setZahler}
            ausschluss={[props.personId]}
            disabled={laeuft}
          />
          <div className="knopfreihe">
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setZahlerOffen(false)}>
              Abbrechen
            </button>
            {/* Ein Kind hat immer einen Zahler: leeren lässt die Datenbank nicht zu. */}
            {ms.zahler_id && !props.minderjaehrig && (
              <button
                type="button"
                className="knopf leise klein"
                disabled={laeuft}
                onClick={() => tun(() => zahlerSetzen(props.personId, ms.id, null), () => setZahlerOffen(false))}
              >
                Zahlt selbst
              </button>
            )}
            <button
              type="button"
              className="knopf klein"
              disabled={laeuft || !zahler}
              onClick={() => tun(() => zahlerSetzen(props.personId, ms.id, zahler), () => setZahlerOffen(false))}
            >
              <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…">Speichern</KnopfInhalt>
            </button>
          </div>
        </div>
      )}
    </section>
  );
}
