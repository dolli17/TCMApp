"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { formatCents } from "@tcm/core";
import { wiederAufnehmen } from "@/app/admin/mitglieder/[id]/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";
import type { Beitragsart } from "@/lib/beitragsarten";

/**
 * „Wieder aufnehmen“ in der Akte einer ausgetretenen Person (Teil 21, W1).
 *
 * Ein Blatt mit Beginn und Beitragsart; die Regeln (Beginn nach dem alten
 * Ende, Beitragsart passend) prüft mitgliedschaft_anlegen. Jede Person zahlt
 * selbst (TCM-129).
 */
export function WiederAufnehmen({
  personId,
  name,
  heute,
  fruehestens,
  beitragsarten,
}: {
  personId: string;
  name: string;
  heute: string;
  /** Der Tag nach dem Ende der letzten Mitgliedschaft. */
  fruehestens: string;
  beitragsarten: Beitragsart[];
}) {
  const router = useRouter();
  const [offen, setOffen] = useState(false);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await wiederAufnehmen(personId, String(fd.get("beginn") ?? ""), String(fd.get("beitragsart") ?? ""));
      if (!e.ok) return setMeldung({ ok: false, text: e.meldung });
      setMeldung(null);
      setOffen(false);
      meldungZeigen({ ok: true, text: e.meldung });
      router.refresh();
    });
  }

  return (
    <>
      <button type="button" className="knopf haupt breit wieder-aufnehmen" onClick={() => setOffen(true)}>
        Wieder aufnehmen
      </button>
      {offen && (
        <FensterKnopf titel="Wieder aufnehmen" unterzeile={name} offen onSchliessen={() => setOffen(false)}>
          <form action={abschicken}>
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
                <KnopfInhalt laedt={laeuft} ladetext="Wird aufgenommen…">Wieder aufnehmen</KnopfInhalt>
              </button>
            </div>
          </form>
        </FensterKnopf>
      )}
    </>
  );
}
