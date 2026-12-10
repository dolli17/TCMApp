"use client";

import { useState, useTransition } from "react";
import Link from "next/link";
import { ROLLEN, hatVolleRechte, isoDateLabel, type AkteVertretung, type Rolle, type RollenInfo } from "@tcm/core";
import { rolleSetzen, vertretungBeenden, vertretungSetzen } from "@/app/admin/mitglieder/[id]/aktionen";
import { Personensuche, type Person } from "@/components/Personensuche";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

interface Props {
  mitgliedId: string;
  vorname: string;
  hatLogin: boolean;
  /** Rollen aus person_akte */
  rollen: string[];
  /** Hat außer dieser Person niemand volle Rechte? Dann bleibt die letzte Rolle gesperrt. */
  einzigeVolleRechte: boolean;
  selbst: boolean;
  minderjaehrig: boolean;
  /** Laufende Vertretungen, in denen die Person vertritt oder vertreten wird. */
  vertretungen: AkteVertretung[];
  /** Wer als Vertreter gewählt werden kann (verzeichnis). */
  verzeichnis: Person[];
}

/**
 * Rollen und Vertretungen.
 *
 * Vorstand, App Admin und Platzwart sind Rollen (rolle_setzen). Trainer ist
 * kein Recht mehr, sondern eine Beitragsart; Mannschaften gibt es in der App
 * nicht mehr.
 *
 * Eine minderjährige Person wird von einer volljährigen vertreten
 * (vertretung_setzen, bis zum 18. Geburtstag). Der Vertreter handelt in der
 * App für sie.
 */
export function ZugehoerigkeitKarte(props: Props) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  // Volle Rechte gehen nur über eine Rückfrage, in beide Richtungen.
  const [frage, setFrage] = useState<{ rolle: Rolle; erteilen: boolean } | null>(null);
  // Die Schalter springen sofort um und gehen bei einem Fehler zurück.
  const [rollen, setRollen] = useState<string[]>(props.rollen);
  const [vertreterWahl, setVertreterWahl] = useState<string | null>(null);
  const [vertretungOffen, setVertretungOffen] = useState(false);

  function rolle(r: Rolle, erteilen: boolean) {
    const vorher = rollen;
    setRollen(erteilen ? [...vorher, r] : vorher.filter((x) => x !== r));
    starte(async () => {
      const e = await rolleSetzen(props.mitgliedId, r, erteilen);
      const voll = erteilen && e.ok && hatVolleRechte([r]);
      setMeldung({ ok: e.ok, text: voll ? `${e.meldung} ${props.vorname} hat jetzt volle Rechte.` : e.meldung });
      setFrage(null);
      if (!e.ok) setRollen(vorher);
    });
  }

  function vertretung(aktion: () => Promise<{ ok: boolean; meldung: string }>) {
    starte(async () => {
      const e = await aktion();
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) {
        setVertretungOffen(false);
        setVertreterWahl(null);
      }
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
                  <KnopfInhalt laedt={laeuft} ladetext="Wird erteilt…">Wirklich erteilen</KnopfInhalt>
                </button>
              ) : (
                <button className="knopf gefahr klein" disabled={laeuft} onClick={() => rolle(r.rolle, false)}>
                  <KnopfInhalt laedt={laeuft} ladetext="Wird entzogen…">Wirklich entziehen</KnopfInhalt>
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
    <section className="karte einstellungen" aria-label="Rollen und Vertretung">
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

      <h3 className="dpl">Vertretung</h3>
      {props.vertretungen.length === 0 && (
        <p className="beschreibung">
          {props.minderjaehrig ? "Niemand vertritt diese Person. Ein Kind braucht einen Vertreter." : "Keine Vertretung."}
        </p>
      )}
      {props.vertretungen.map((v) => {
        const vertritt = v.vertreter_id === props.mitgliedId;
        const andere = vertritt ? { id: v.vertretene_id, name: v.vertretene_name } : { id: v.vertreter_id, name: v.vertreter_name };
        return (
          <div className="einstellung" key={v.id}>
            <span className="titel">
              {vertritt ? "Vertritt " : "Vertreten von "}
              <Link href={`/admin/mitglieder/${andere.id}`}>{andere.name}</Link>
            </span>
            <span className="beschreibung">{v.gueltig_bis ? `Bis ${isoDateLabel(v.gueltig_bis)}` : "Ohne Ende"}</span>
            <button
              data-laden
              className="knopf leise klein"
              disabled={laeuft}
              onClick={() => vertretung(() => vertretungBeenden(props.mitgliedId, v.id))}
            >
              Beenden
            </button>
          </div>
        );
      })}
      {props.minderjaehrig &&
        (vertretungOffen ? (
          <div className="formraster">
            <Personensuche
              label="Vertreter"
              verzeichnis={props.verzeichnis}
              gewaehlt={vertreterWahl}
              onWahl={setVertreterWahl}
              ausschluss={[props.mitgliedId]}
              disabled={laeuft}
            />
            <p className="beschreibung">Eine bestehende Vertretung endet dabei. Die neue gilt bis zum 18. Geburtstag.</p>
            <div className="knopfreihe">
              <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setVertretungOffen(false)}>
                Abbrechen
              </button>
              <button
                type="button"
                className="knopf klein"
                disabled={laeuft || !vertreterWahl}
                onClick={() => vertreterWahl && vertretung(() => vertretungSetzen(props.mitgliedId, props.mitgliedId, vertreterWahl))}
              >
                <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…">Speichern</KnopfInhalt>
              </button>
            </div>
          </div>
        ) : (
          <button className="knopf leise" disabled={laeuft} onClick={() => setVertretungOffen(true)}>
            {props.vertretungen.some((v) => v.vertretene_id === props.mitgliedId) ? "Vertreter wechseln" : "Vertreter eintragen"}
          </button>
        ))}
    </section>
  );
}
