"use client";

import { useState } from "react";
import { ROLLEN, hatVolleRechte, type Rolle, type RollenInfo } from "@tcm/core";
import { rolleSetzen } from "@/app/admin/mitglieder/[id]/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { useAbschluss } from "@/lib/abschluss";

interface Props {
  mitgliedId: string;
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
  const { meldung, setMeldung, laeuft, starte, abschicken } = useAbschluss();
  // Volle Rechte gehen nur über eine Rückfrage, in beide Richtungen.
  const [frage, setFrage] = useState<{ rolle: Rolle; erteilen: boolean } | null>(null);
  // Die Schalter springen sofort um und gehen bei einem Fehler zurück.
  const [rollen, setRollen] = useState<string[]>(props.rollen);

  function rolle(r: Rolle, erteilen: boolean) {
    const vorher = rollen;
    setRollen(erteilen ? [...vorher, r] : vorher.filter((x) => x !== r));
    const setzen = async () => {
      const e = await rolleSetzen(props.mitgliedId, r, erteilen);
      if (!e.ok) setRollen(vorher);
      const voll = erteilen && e.ok && hatVolleRechte([r]);
      return voll ? { ok: true, meldung: `${e.meldung} ${props.vorname} hat jetzt volle Rechte.`, mehr: true } : e;
    };
    const zu = () => setFrage(null);
    if (frage) return abschicken(setzen, zu, zu);
    starte(async () => {
      const e = await setzen();
      setMeldung({ ok: e.ok, text: e.meldung });
    });
  }

  // Die letzte Rolle mit vollen Rechten im Verein bleibt gesperrt. Wer
  // Vorstand und App Admin zugleich ist, darf eine davon abgeben.
  const volleRollen = rollen.filter((r) => hatVolleRechte([r]));
  const gesperrt = (r: RollenInfo) =>
    r.vollRechte && props.einzigeVolleRechte && volleRollen.length === 1 && volleRollen[0] === r.rolle;

  function rollenZeile(r: RollenInfo) {
    const hat = rollen.includes(r.rolle);
    const ohneLogin = r.brauchtZugang && !props.hatLogin && !hat;
    const sperre = gesperrt(r);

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
            onAbbrechen={() => setFrage(null)}
          >
            <span>
              {frage.erteilen
                ? `${props.vorname} bekommt volle Rechte: Mitglieder, Kasse, Einstellungen.`
                : `${props.vorname} verliert die vollen Rechte als ${r.label}.`}
            </span>
            <span className="knopfreihe">
              <button className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)} autoFocus>
                Abbrechen
              </button>
              {frage.erteilen ? (
                <button className="knopf klein" disabled={laeuft} onClick={() => rolle(r.rolle, true)}>
                  <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird erteilt…">Wirklich erteilen</KnopfInhalt>
                </button>
              ) : (
                <button className="knopf gefahr klein" disabled={laeuft} onClick={() => rolle(r.rolle, false)}>
                  <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird entzogen…">Wirklich entziehen</KnopfInhalt>
                </button>
              )}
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
              if (r.vollRechte) {
                setMeldung(null);
                setFrage({ rolle: r.rolle, erteilen: e.target.checked });
              } else rolle(r.rolle, e.target.checked);
            }}
          />
        )}
      </div>
    );
  }

  return (
    <section id="rollen" className="karte einstellungen" aria-label="Rollen">
      <h2 className="dpl">Rollen</h2>

      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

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
