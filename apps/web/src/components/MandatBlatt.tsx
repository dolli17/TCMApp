"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import type { MandatVorschau } from "@tcm/core";
import { mandatSpeichern } from "@/app/konto/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { MandatFelder, useMandatEingabe } from "@/components/MandatFelder";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";

interface BlattProps {
  /** „Mandat hinzufügen“ oder „Mandat wechseln“ (mandatAktion im Kern). */
  titel: string;
  vorschau: MandatVorschau;
  /** Was vorher zu sagen ist: laufende Einzüge, wer bisher zahlt, dass das alte Mandat endet. */
  hinweise: string[];
}

/**
 * Das eigene SEPA-Mandat hinzufügen oder wechseln (TCM-123): ein Knopf auf
 * /konto/bank und das Blatt dazu, mit den Feldern des Onboardings. Über
 * ?mandat=neu steht es gleich offen; dorthin führt die rote Karte im Konto.
 */
export function MandatBlatt({ offen: anfangsOffen, ...props }: BlattProps & { offen: boolean }) {
  const router = useRouter();
  const [offen, setOffen] = useState(anfangsOffen);

  function schliessen() {
    setOffen(false);
    // Ohne den Parameter öffnet ein Neuladen das Blatt nicht noch einmal.
    if (anfangsOffen) router.replace("/konto/bank", { scroll: false });
  }

  return (
    <>
      <button type="button" className="knopf haupt breit" onClick={() => setOffen(true)}>{props.titel}</button>
      {offen && (
        <FensterKnopf titel={props.titel} offen onSchliessen={schliessen}>
          <Formular
            {...props}
            fertig={(text) => {
              schliessen();
              meldungZeigen({ ok: true, text });
              router.refresh();
            }}
          />
        </FensterKnopf>
      )}
    </>
  );
}

function Formular({ titel, vorschau, hinweise, fertig }: BlattProps & { fertig: (text: string) => void }) {
  const form = useMandatEingabe(vorschau);
  const [fehler, setFehler] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <form
      className="mandat-formular"
      onSubmit={(e) => {
        e.preventDefault();
        starte(async () => {
          const r = await mandatSpeichern(form.eingabe);
          if (r.ok) fertig(r.meldung);
          else setFehler(r.meldung);
        });
      }}
    >
      {hinweise.map((h) => <p key={h} className="hinweis">{h}</p>)}
      {fehler && <Rueckmeldung meldung={{ ok: false, text: fehler }} />}
      <MandatFelder mandatstext={vorschau.mandatstext ?? ""} form={form} />
      <div className="fenster-fuss haftend">
        <button className="knopf haupt block" disabled={laeuft || !form.bereit}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…">{titel}</KnopfInhalt>
        </button>
      </div>
    </form>
  );
}
