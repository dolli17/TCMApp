"use client";

import { useState, useTransition } from "react";
import { berlinDay, formatCents, isoDateLabel } from "@tcm/core";
import { beitragsgemeinschaftBilden } from "@/app/admin/mitglieder/[id]/finanz-aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import type { PersonWahl } from "@/components/ForderungAnlegen";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { meldungZeigen, mitAntwort, Rueckmeldung, useNochOffen } from "@/components/Rueckmeldung";
import { SperrGrund } from "@/components/SperrGrund";
import type { Beitragsart } from "@/lib/beitragsarten";

/**
 * Zwei Mitglieder zu einer Beitragsgemeinschaft verbinden (TCM-134). Ob
 * beide dürfen und welcher Beitrag ab wann gilt, entscheidet
 * beitragsgemeinschaft_bilden.
 */
export function BeitragsgemeinschaftBlatt({
  personId,
  mitgliedschaftId,
  personen,
  paarArten,
  onSchliessen,
}: {
  personId: string;
  mitgliedschaftId: string;
  /** Alle Mitglieder außer der Person selbst; der Name enthält die Nummer. */
  personen: PersonWahl[];
  paarArten: Beitragsart[];
  onSchliessen: () => void;
}) {
  const [name, setName] = useState("");
  const [art, setArt] = useState(paarArten.length === 1 ? paarArten[0]!.id : "");
  const [abDiesemJahr, setAbDiesemJahr] = useState(false);
  const [hinweis, setHinweis] = useState("");
  const [fehler, setFehler] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();
  const nochOffen = useNochOffen();

  const partner = personen.find((p) => p.name === name.trim());
  const naechsterJanuar = `${Number(berlinDay(new Date()).slice(0, 4)) + 1}-01-01`;
  const grund = paarArten.length === 0
    ? "Es gibt keine aktive Beitragsart für Paare."
    : !partner ? "Erst ein Mitglied aus der Liste wählen."
    : art === "" ? "Erst eine Beitragsart wählen." : null;

  function bilden() {
    if (!partner || art === "") return;
    setFehler(null);
    starte(async () => {
      const e = await mitAntwort(beitragsgemeinschaftBilden({
        personId, mitgliedschaftId, partnerId: partner.id, beitragsartId: art, abDiesemJahr, hinweis,
      }));
      if (!e.ok) return nochOffen.current ? setFehler(e.meldung) : meldungZeigen({ ok: false, text: e.meldung });
      onSchliessen();
      meldungZeigen({ ok: true, text: e.meldung });
    });
  }

  return (
    <FensterKnopf titel="Beitragsgemeinschaft bilden" offen onSchliessen={onSchliessen}>
      {fehler && <Rueckmeldung meldung={{ ok: false, text: fehler }} />}
      <div className="formraster">
        <HinweisFeld className="breit" name="Partner" hinweis="Namen tippen und in der Liste wählen.">
          {(angaben) => (
            <>
              <input
                {...angaben}
                list="gemeinschaft-personen" value={name} disabled={laeuft} autoComplete="off"
                onChange={(e) => setName(e.target.value)}
              />
              <datalist id="gemeinschaft-personen">
                {personen.map((p) => <option key={p.id} value={p.name} />)}
              </datalist>
            </>
          )}
        </HinweisFeld>
        <label className="breit">
          <span>Beitragsart</span>
          <select value={art} disabled={laeuft} onChange={(e) => setArt(e.target.value)}>
            <option value="" disabled>Bitte wählen</option>
            {paarArten.map((b) => {
              const preis = abDiesemJahr ? b.preis_cent : b.folgepreis_cent;
              return <option key={b.id} value={b.id}>{b.name}{preis !== null ? ` – ${formatCents(preis)}` : ""}</option>;
            })}
          </select>
        </label>
        <label className="schalter">
          <input type="checkbox" checked={abDiesemJahr} disabled={laeuft} onChange={(e) => setAbDiesemJahr(e.target.checked)} />
          <span>Schon ab diesem Jahr</span>
        </label>
        <label className="breit">
          <span>Hinweis (freiwillig)</span>
          <input placeholder=" " type="text" value={hinweis} disabled={laeuft} maxLength={500} onChange={(e) => setHinweis(e.target.value)} />
        </label>
      </div>
      <p className="blatt-erklaerung">
        {abDiesemJahr
          ? "Die Beitragsart gilt für beide schon in diesem Jahr. Beide brauchen dafür schon eine Beitragsart. Ein offener Beitrag wird neu berechnet. Ist er bezahlt, erlassen oder bei der Bank, bleibt er stehen, und du gleichst den Unterschied von Hand aus."
          : `Der Beitrag wechselt für beide zum ${isoDateLabel(naechsterJanuar)}. Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft.`}
      </p>
      <div className="fenster-fuss haftend">
        <button data-laden type="button" className="knopf haupt block" disabled={laeuft || grund !== null} onClick={bilden}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gebildet…">Beitragsgemeinschaft bilden</KnopfInhalt>
        </button>
        {!laeuft && <SperrGrund grund={grund} />}
      </div>
    </FensterKnopf>
  );
}
