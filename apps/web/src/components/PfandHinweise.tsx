"use client";

import { useState, useTransition } from "react";
import { formatCents, isoDateLabel, type Database } from "@tcm/core";
import { pfandAbhaken } from "@/app/admin/mitglieder/[id]/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Listenzeile } from "@/components/Listenzeile";
import { PfandAbhakenFrage } from "@/components/PfandAbhakenFrage";
import { meldungZeigen } from "@/components/Rueckmeldung";

export type PfandHinweis = Database["public"]["Functions"]["pfand_hinweise"]["Returns"][number];

const ART: Record<string, string> = {
  zurueckzahlen: "Pfand zurückzahlen",
  zurueckfordern: "Schlüssel zurückfordern",
};

/** Die offenen Hinweise zum Schlüsselpfand (pfand_hinweise), der älteste zuerst. */
export function PfandHinweise({ hinweise }: { hinweise: PfandHinweis[] }) {
  const [frage, setFrage] = useState<PfandHinweis | null>(null);
  const [laeuft, starte] = useTransition();
  const text = (h: PfandHinweis) => ART[h.art] ?? h.art;

  if (hinweise.length === 0) {
    return <Leerzustand text="Kein Hinweis zum Schlüsselpfand offen." aktion={{ href: "/admin/mitglieder", label: "Zu den Mitgliedern" }} />;
  }

  return (
    <>
      <ul className="liste-gruppe" aria-label="Hinweise zum Schlüsselpfand">
        {hinweise.map((h) => (
          <li key={h.mitgliedschaft_id} className="pfand-zeile">
            <Listenzeile
              href={`/admin/mitglieder/${h.person_id}?teil=mitgliedschaft`}
              titel={h.name}
              kontext={[h.nummer ? `Nr. ${h.nummer}` : null, `seit ${isoDateLabel(h.seit)}`].filter(Boolean).join(" · ")}
              hinweis={`${text(h)}${h.art === "zurueckzahlen" && h.betrag_cent > 0 ? ` · ${formatCents(h.betrag_cent)}` : ""}`}
              hinweisTon="gold"
            />
            <div className="zeilen-aktionen">
              <button
                type="button" className="knopf leise klein" disabled={laeuft}
                aria-label={`Hinweis zu ${h.name} abhaken`} onClick={() => setFrage(h)}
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
          hinweis={text(frage)}
          laeuft={laeuft}
          onAbbrechen={() => setFrage(null)}
          onAbhaken={() => starte(async () => {
            const e = await pfandAbhaken(frage.person_id, frage.mitgliedschaft_id);
            setFrage(null);
            meldungZeigen({ ok: e.ok, text: e.meldung });
          })}
        />
      )}
    </>
  );
}
