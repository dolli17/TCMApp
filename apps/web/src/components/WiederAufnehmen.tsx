"use client";

import { useState } from "react";
import { formatCents, isoDateLabel } from "@tcm/core";
import { wiederAufnehmen } from "@/app/admin/mitglieder/[id]/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";
import type { Beitragsart } from "@/lib/beitragsarten";

/**
 * „Wieder aufnehmen“ in der Akte einer ausgetretenen Person (Teil 21, W1).
 *
 * Ein Blatt mit Beginn und Beitragsart; die Regeln (Beginn nach dem alten
 * Ende, Beitragsart passend) prüft mitgliedschaft_anlegen. Jede Person zahlt
 * selbst (TCM-129).
 *
 * Nach dem Speichern ist niemand mehr ausgetreten. Die Karte bringt das Blatt
 * deshalb selbst mit und bleibt stehen, bis es zu ist (useGehalten).
 */
export function WiederAufnehmen(props: {
  personId: string;
  name: string;
  heute: string;
  /** Letzter Tag der alten Mitgliedschaft; null, solange eine läuft. */
  ende: string | null;
  /** Der Tag nach dem Ende der letzten Mitgliedschaft. */
  fruehestens: string;
  beitragsarten: Beitragsart[];
}) {
  const [offen, setOffen] = useState(false);
  const { meldung, setMeldung, laeuft, absenden } = useAbschluss();
  const { personId, name, heute, ende, fruehestens, beitragsarten } = useGehalten(props, meldung);
  if (!ende) return null;

  const aufnehmen = absenden((fd) => wiederAufnehmen(personId, String(fd.get("beginn") ?? ""), String(fd.get("beitragsart") ?? "")), () => setOffen(false));

  return (
    <section className="akte-karte wieder-karte" aria-labelledby="h-akte-wieder">
      <h2 id="h-akte-wieder">Ausgetreten</h2>
      <p className="geld-info">Mitglied bis {isoDateLabel(ende)}</p>
      <button type="button" className="knopf haupt breit wieder-aufnehmen" onClick={() => { setMeldung(null); setOffen(true); }} {...gesperrt(laeuft)}>
        Wieder aufnehmen
      </button>
      {offen && (
        <FensterKnopf titel="Wieder aufnehmen" unterzeile={name} offen onSchliessen={() => setOffen(false)}>
          <form onSubmit={aufnehmen}>
            <p className="gruppen-fuss blatt-einleitung">
              {name} bekommt eine neue Mitgliedschaft mit neuer Nummer. Die Texte für Mitglieder bestätigt
              die Person danach im Onboarding erneut.
            </p>
            {meldung && <Rueckmeldung meldung={meldung} />}
            <div className="formraster">
              <label>
                <span>Beginn</span>
                <KapselFeld type="date" name="beginn" required min={fruehestens} defaultValue={heute < fruehestens ? fruehestens : heute} />
              </label>
              <label>
                <span>Beitragsart</span>
                <select name="beitragsart" required defaultValue="">
                  <option value="" disabled>
                    Bitte wählen
                  </option>
                  {beitragsarten.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}
                      {b.preis_cent !== null ? ` – ${formatCents(b.preis_cent)}` : ""}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <div className="fenster-fuss haftend">
              <button className="knopf haupt block" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird aufgenommen…">Wieder aufnehmen</KnopfInhalt>
              </button>
            </div>
          </form>
        </FensterKnopf>
      )}
    </section>
  );
}
