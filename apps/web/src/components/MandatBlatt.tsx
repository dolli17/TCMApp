"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import type { MandatVorschau } from "@tcm/core";
import { mandatSpeichern } from "@/app/konto/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { MandatFelder, useMandatEingabe } from "@/components/MandatFelder";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";

interface BlattProps {
  /** „Mandat hinzufügen“ oder „Mandat wechseln“ (mandatAktion im Kern). */
  titel: string;
  vorschau: MandatVorschau;
  /** Was vorher zu sagen ist: laufende Einzüge, dass das alte Mandat endet. */
  hinweise: string[];
}

/**
 * Das eigene SEPA-Mandat hinzufügen oder wechseln (TCM-123): ein Knopf auf
 * /konto/bank und das Blatt dazu, mit den Feldern des Onboardings. Über
 * ?mandat=neu steht es gleich offen; dorthin führt die rote Karte im Konto.
 */
export function MandatBlatt({ offen: anfangsOffen, ...stand }: BlattProps & { offen: boolean }) {
  const router = useRouter();
  const [offen, setOffen] = useState(anfangsOffen);
  const abschluss = useAbschluss();
  // Aus „hinzufügen“ wird mit dem Speichern „wechseln“, aber erst, wenn das Blatt zu ist.
  const props = useGehalten(stand, abschluss.meldung);

  const schliessen = () => setOffen(false);

  // Ohne den Parameter öffnet ein Neuladen das Blatt nicht noch einmal. Er geht erst nach der Antwort: Wechselt die
  // Adresse vorher, verwirft Next mit ihr auch die neuen Werte, und der Knopf hieße weiter „Mandat hinzufügen“.
  const erledigt = anfangsOffen && !offen && !abschluss.laeuft;
  useEffect(() => { if (erledigt) router.replace("/konto/bank", { scroll: false }); }, [erledigt, router]);

  return (
    <>
      <button type="button" className="knopf haupt breit" onClick={() => { abschluss.setMeldung(null); setOffen(true); }} {...gesperrt(abschluss.laeuft)}>
        {props.titel}
      </button>
      {offen && (
        <FensterKnopf titel={props.titel} offen onSchliessen={schliessen}>
          <Formular {...props} {...abschluss} fertig={schliessen} />
        </FensterKnopf>
      )}
    </>
  );
}

function Formular({ titel, vorschau, hinweise, meldung, laeuft, absenden, fertig }: BlattProps & ReturnType<typeof useAbschluss> & { fertig: () => void }) {
  const form = useMandatEingabe();

  return (
    <form
      className="mandat-formular"
      onSubmit={absenden(() => mandatSpeichern(form.eingabe), fertig)}
    >
      {hinweise.map((h) => <p key={h} className="hinweis">{h}</p>)}
      {meldung && <Rueckmeldung meldung={meldung} />}
      <MandatFelder mandatstext={vorschau.mandatstext ?? ""} form={form} />
      <div className="fenster-fuss haftend">
        <button className="knopf haupt block" disabled={laeuft || !form.bereit}>
          <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gespeichert…">{titel}</KnopfInhalt>
        </button>
      </div>
    </form>
  );
}
