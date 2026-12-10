"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { formatCents } from "@tcm/core";
import { wiederAufnehmen } from "@/app/admin/mitglieder/[id]/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Personensuche, type Person } from "@/components/Personensuche";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";
import type { Beitragsart } from "@/lib/beitragsarten";

/**
 * „Wieder aufnehmen“ in der Akte einer ausgetretenen Person (Teil 21, W1).
 *
 * Ein Blatt mit Beginn, Beitragsart und Zahler; die Regeln (Beginn nach dem
 * alten Ende, Beitragsart passend, Zahler volljährig) prüft
 * mitgliedschaft_anlegen. Der Zahler der letzten Mitgliedschaft ist
 * vorgewählt; leer heißt: die Person zahlt selbst.
 */
export function WiederAufnehmen({
  personId,
  name,
  heute,
  fruehestens,
  beitragsarten,
  verzeichnis,
  bisherigerZahler,
}: {
  personId: string;
  name: string;
  heute: string;
  /** Der Tag nach dem Ende der letzten Mitgliedschaft. */
  fruehestens: string;
  beitragsarten: Beitragsart[];
  verzeichnis: Person[];
  bisherigerZahler: string | null;
}) {
  const router = useRouter();
  const [offen, setOffen] = useState(false);
  const [zahler, setZahler] = useState<string | null>(bisherigerZahler);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await wiederAufnehmen(personId, String(fd.get("beginn") ?? ""), String(fd.get("beitragsart") ?? ""), zahler);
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
              <Personensuche
                label="Zahler"
                verzeichnis={verzeichnis}
                gewaehlt={zahler}
                onWahl={setZahler}
                ausschluss={[personId]}
                platzhalter="Leer: zahlt selbst"
                disabled={laeuft}
              />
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
