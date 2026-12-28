"use client";

import { useState } from "react";
import { formatCents, isoDateLabel, pfandHinweisText, type Database } from "@tcm/core";
import { pfandAbhaken } from "@/app/admin/mitglieder/[id]/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Listenzeile } from "@/components/Listenzeile";
import { PfandAbhakenFrage } from "@/components/PfandAbhakenFrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { useAbschluss, useGehalten } from "@/lib/abschluss";

export type PfandHinweis = Database["public"]["Functions"]["pfand_hinweise"]["Returns"][number];

/** Die offenen Hinweise zum Schlüsselpfand (pfand_hinweise), der älteste zuerst. */
export function PfandHinweise({ hinweise: geladen }: { hinweise: PfandHinweis[] }) {
  const [frage, setFrage] = useState<PfandHinweis | null>(null);
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss();
  const hinweise = useGehalten(geladen, meldung);
  const zu = () => setFrage(null);

  // Auch über der leeren Liste: Nach einer Ablehnung ist sie schon neu geladen.
  const antwort = meldung && !frage && <Rueckmeldung meldung={meldung} />;

  if (hinweise.length === 0) {
    return <>{antwort}<Leerzustand text="Kein Hinweis zum Schlüsselpfand offen." aktion={{ href: "/admin/mitglieder", label: "Zu den Mitgliedern" }} /></>;
  }

  return (
    <>
      {antwort}
      <ul className="liste-gruppe" aria-label="Hinweise zum Schlüsselpfand">
        {hinweise.map((h) => (
          <li key={h.mitgliedschaft_id}>
            <Listenzeile
              href={`/admin/mitglieder/${h.person_id}?teil=mitgliedschaft`}
              titel={h.name}
              kontext={[h.nummer ? `Nr. ${h.nummer}` : null, `seit ${isoDateLabel(h.seit)}`].filter(Boolean).join(" · ")}
              hinweis={`${pfandHinweisText(h)}${h.art === "zurueckzahlen" && h.betrag_cent > 0 ? ` · ${formatCents(h.betrag_cent)}` : ""}`}
            />
            <div className="zeilen-aktionen">
              <button
                type="button" className="knopf leise klein" disabled={laeuft}
                aria-label={`Hinweis zu ${h.name} abhaken`} onClick={() => { setMeldung(null); setFrage(h); }}
              >
                Abhaken
              </button>
            </div>
          </li>
        ))}
      </ul>
      {frage && (
        <PfandAbhakenFrage
          name={frage.name}
          hinweis={pfandHinweisText(frage)}
          laeuft={laeuft}
          erfolg={meldung}
          onAbbrechen={zu}
          onAbhaken={() => abschicken(() => pfandAbhaken(frage.person_id, frage.mitgliedschaft_id, frage.art), zu, zu)}
        />
      )}
    </>
  );
}
