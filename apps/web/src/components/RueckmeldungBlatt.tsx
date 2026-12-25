"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition, type FormEvent } from "react";
import { RUECKMELDUNG_GRENZEN, type Rueckmeldungsart } from "@tcm/core";
import { rueckmeldungAnlegen } from "@/app/konto/ideen/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { GruppenZeile, IconKachel } from "@/components/Gruppe";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KontoSymbol } from "@/components/KontoSymbole";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { meldungZeigen, Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";

// Die Hinweise lauten wie in iOS und Android (IdeenLogik dort).
const TEXT: Record<Rueckmeldungsart, { titel: string; senden: string; titelHinweis: string; hinweis: string }> = {
  idee: {
    titel: "Idee vorschlagen", senden: "Idee senden",
    titelHinweis: "Kurz, worum es geht", hinweis: "Was wünschst du dir, und wobei würde es dir helfen?",
  },
  fehler: {
    titel: "Fehler melden", senden: "Fehler senden",
    titelHinweis: "Kurz, was nicht geht", hinweis: "Was hast du gemacht, und was ist passiert?",
  },
};

/**
 * Das Blatt „Idee vorschlagen“ / „Fehler melden“ (TCM-101). Oben das Segment
 * „Idee | Fehler“; Titel und Hauptknopf folgen ihm. Vorab prüft das Formular
 * nur Länge und Pflicht (rueckmeldungSchema in der Aktion), alles andere
 * die Datenbank. Nach dem Senden schließt das Blatt, ein Toast dankt.
 *
 * `als` bestimmt, was das Blatt öffnet: der Hauptknopf der Liste, eine Zeile
 * der Gruppe „App“ im Konto oder der leise Knopf im Leerzustand.
 */
export function RueckmeldungBlatt({
  start,
  als,
}: {
  start: Rueckmeldungsart;
  als: "knopf" | "zeile" | "leise";
}) {
  const router = useRouter();
  const [offen, setOffen] = useState(false);
  const [art, setArt] = useState<Rueckmeldungsart>(start);
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();
  const text = TEXT[art];

  function oeffnen() {
    setArt(start);
    setMeldung(null);
    setOffen(true);
  }

  // onSubmit statt action: Eine Formular-Action leert die Felder nach jedem
  // Durchlauf, auch wenn die Datenbank ablehnt (etwa nach 5 Meldungen am Tag).
  function abschicken(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    fd.set("art", art);
    starte(async () => {
      const r = await rueckmeldungAnlegen(fd);
      if (!r.ok) return setMeldung({ ok: false, text: r.meldung });
      setMeldung(null);
      setOffen(false);
      meldungZeigen({ ok: true, text: r.meldung });
      if (art === "idee") router.refresh();
    });
  }

  const ausloeser =
    als === "zeile" ? (
      <GruppenZeile
        titel={TEXT[start].titel}
        onClick={oeffnen}
        kachel={<IconKachel><KontoSymbol name="kaefer" /></IconKachel>}
      />
    ) : (
      <button type="button" className={als === "knopf" ? "knopf haupt ideen-vorschlagen" : "knopf leise klein"} onClick={oeffnen}>
        {TEXT[start].titel}
      </button>
    );

  return (
    <>
      {ausloeser}
      {offen && (
        <FensterKnopf titel={text.titel} offen onSchliessen={() => setOffen(false)}>
          <form onSubmit={abschicken} className="rueckmeldung-form">
            <div className="segtoggle rueckmeldung-art" role="group" aria-label="Art">
              {(["idee", "fehler"] as const).map((a) => (
                <button key={a} type="button" aria-pressed={art === a} onClick={() => { setArt(a); setMeldung(null); }}>
                  {a === "idee" ? "Idee" : "Fehler"}
                </button>
              ))}
            </div>
            {meldung && <Rueckmeldung meldung={meldung} />}
            <div className="formraster">
              <HinweisFeld className="breit" name="Titel" hinweis={text.titelHinweis}>
                {(angaben) => (
                  <input
                    {...angaben}
                    name="titel"
                    required
                    minLength={RUECKMELDUNG_GRENZEN.titelMin}
                    maxLength={RUECKMELDUNG_GRENZEN.titelMax}
                    autoComplete="off"
                  />
                )}
              </HinweisFeld>
              <HinweisFeld className="breit" name={<>Beschreibung <small className="freiwillig">(freiwillig)</small></>} hinweis={text.hinweis}>
                {(angaben) => <textarea {...angaben} name="beschreibung" rows={5} maxLength={RUECKMELDUNG_GRENZEN.beschreibungMax} />}
              </HinweisFeld>
            </div>
            <p className="gruppen-fuss rueckmeldung-hinweis">
              Ideen sehen alle Mitglieder, ohne deinen Namen. Fehler sieht nur der Vorstand.
            </p>
            <div className="fenster-fuss haftend">
              <button className="knopf haupt block" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird gesendet…">{text.senden}</KnopfInhalt>
              </button>
            </div>
          </form>
        </FensterKnopf>
      )}
    </>
  );
}
