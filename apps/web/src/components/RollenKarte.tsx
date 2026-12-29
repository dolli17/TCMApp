"use client";

import { useOptimistic, useState } from "react";
import { ROLLEN, hatVolleRechte, type Rolle, type RollenInfo } from "@tcm/core";
import { rolleSetzen } from "@/app/admin/mitglieder/[id]/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort } from "@/components/Rueckmeldung";
import { gesperrt, undToast, useAbschluss } from "@/lib/abschluss";

interface Props {
  mitgliedId: string;
  /** Steht in jeder Meldung: Sie kann auch in der Akte von jemand anderem ankommen. */
  name: string;
  vorname: string;
  hatLogin: boolean;
  /** Rollen aus person_akte */
  rollen: string[];
  /** Hat außer dieser Person niemand volle Rechte? Dann bleibt die letzte Rolle gesperrt. */
  einzigeVolleRechte: boolean;
  selbst: boolean;
}

/**
 * Rollen.
 *
 * Vorstand, App Admin und Platzwart sind Rollen (rolle_setzen). Trainer ist
 * kein Recht mehr, sondern eine Beitragsart; Mannschaften gibt es in der App
 * nicht mehr.
 */
export function RollenKarte(props: Props) {
  const { meldung, laeuft, abschicken } = useAbschluss();
  // Volle Rechte gehen nur über eine Rückfrage, in beide Richtungen.
  const [frage, setFrage] = useState<{ rolle: Rolle; erteilen: boolean } | null>(null);
  const frageZu = () => setFrage(null);
  // Die Schalter springen sofort um und gehen bei einem Fehler von selbst zurück.
  const [rollen, setRollen] = useOptimistic(props.rollen);

  async function setzen(r: Rolle, erteilen: boolean) {
    setRollen(erteilen ? [...rollen, r] : rollen.filter((x) => x !== r));
    const e = await mitAntwort(rolleSetzen(props.mitgliedId, r, erteilen));
    return { ...e, meldung: `${props.name}: ${e.meldung}` };
  }

  const bestaetigt = (r: Rolle, erteilen: boolean) => abschicken(async () => {
    const e = await setzen(r, erteilen);
    // Auch der Entzug mit Toast: Sonst stünde neben dem Haken noch der vom Erteilen gerade eben.
    return e.ok ? { ...e, meldung: erteilen ? `${e.meldung} ${props.vorname} hat jetzt volle Rechte.` : e.meldung, mehr: true } : e;
  }, frageZu, undToast(frageZu));

  // Die letzte Rolle mit vollen Rechten im Verein bleibt gesperrt. Wer
  // Vorstand und App Admin zugleich ist, darf eine davon abgeben.
  const volleRollen = rollen.filter((r) => hatVolleRechte([r]));
  const letzte = (r: RollenInfo) =>
    r.vollRechte && props.einzigeVolleRechte && volleRollen.length === 1 && volleRollen[0] === r.rolle;

  function rollenZeile(r: RollenInfo) {
    const hat = rollen.includes(r.rolle);
    const ohneLogin = r.brauchtZugang && !props.hatLogin && !hat;
    const sperre = letzte(r);

    return (
      <div className="einstellung" key={r.rolle}>
        <span className="titel">{r.label}</span>
        <span className="beschreibung">
          {sperre
            ? `${props.selbst ? "Du hast" : "Diese Person hat"} als einzige volle Rechte. Bitte zuerst jemand anderen zum Vorstand oder App Admin machen.`
            : ohneLogin
              ? "Braucht einen Zugang. Zuerst einladen."
              : r.beschreibung}
        </span>
        {frage?.rolle === r.rolle ? (
          <Rueckfrage
            name={`${r.label} ${frage.erteilen ? "erteilen" : "entziehen"}`}
            gefahr={!frage.erteilen}
            onAbbrechen={frageZu}
          >
            <span>
              {frage.erteilen
                ? `${props.vorname} bekommt volle Rechte: Mitglieder, Kasse, Einstellungen.`
                : `${props.vorname} verliert die vollen Rechte als ${r.label}.`}
            </span>
            <span className="knopfreihe">
              <button className="knopf leise klein" onClick={frageZu} autoFocus {...gesperrt(laeuft, meldung)}>
                Abbrechen
              </button>
              <button className={`knopf klein${frage.erteilen ? "" : " gefahr"}`} disabled={laeuft} onClick={() => bestaetigt(r.rolle, frage.erteilen)}>
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext={frage.erteilen ? "Wird erteilt…" : "Wird entzogen…"}>
                  {frage.erteilen ? "Wirklich erteilen" : "Wirklich entziehen"}
                </KnopfInhalt>
              </button>
            </span>
          </Rueckfrage>
        ) : (
          <input
            type="checkbox"
            className="schalter-feld"
            aria-label={r.label}
            checked={hat}
            disabled={laeuft || sperre || ohneLogin}
            onChange={(e) => {
              // Volle Rechte erteilen oder entziehen nur mit Rückfrage:
              // das eine öffnet Mitglieder und Kasse, das andere sperrt
              // womöglich jemanden aus. Alles andere geht sofort.
              const erteilen = e.target.checked;
              if (r.vollRechte) setFrage({ rolle: r.rolle, erteilen });
              else abschicken(() => setzen(r.rolle, erteilen), () => {}); // kein Knopf, also gleich der Toast
            }}
          />
        )}
      </div>
    );
  }

  return (
    <section id="rollen" className="karte einstellungen" aria-label="Rollen">
      <h2 className="dpl">Rollen</h2>

      <div className="einstellung">
        <span className="titel">Spieler</span>
        <span className="beschreibung">
          Jede Person mit Zugang bucht Plätze und sieht ihre eigenen Daten. Die Rollen darunter
          kommen dazu.
        </span>
      </div>

      {ROLLEN.map(rollenZeile)}
    </section>
  );
}
