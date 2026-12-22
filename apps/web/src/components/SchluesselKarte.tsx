"use client";

import { useState, useTransition } from "react";
import { berlinDay, formatCents, isoDateLabel, schluesselStand, type AkteMitgliedschaft } from "@tcm/core";
import { pfandAbhaken, schluesselAusgeben, schluesselZuruecknehmen } from "@/app/admin/mitglieder/[id]/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { PfandAbhakenFrage } from "@/components/PfandAbhakenFrage";
import { Rueckfrage } from "@/components/Rueckfrage";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";

/**
 * Schlüssel und Pfand einer Mitgliedschaft (TCM-134): ausgeben, zurücknehmen
 * und den Hinweis zum Pfand abhaken. Welcher Satz und welche Knöpfe hier
 * stehen, sagt schluesselStand im Kern; ob es geht, prüft die Datenbank.
 */
export function SchluesselKarte({
  personId,
  mitgliedschaft,
  pfandCent,
}: {
  personId: string;
  mitgliedschaft: AkteMitgliedschaft;
  /** So viel Pfand fordert die Verwaltung beim Ausgeben. */
  pfandCent: number;
}) {
  const [offen, setOffen] = useState<"ausgeben" | "zuruecknehmen" | "abhaken" | null>(null);
  const [vorApp, setVorApp] = useState(false);
  const [fehler, setFehler] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  const stand = schluesselStand(mitgliedschaft, berlinDay(new Date()));
  const mitPfand = !stand.pfand_liegt_vor && pfandCent > 0;

  function oeffnen(was: typeof offen) {
    setVorApp(false);
    setFehler(null);
    setOffen(was);
  }

  function tun(aktion: () => Promise<{ ok: boolean; meldung: string }>) {
    starte(async () => {
      const e = await aktion();
      // Das Blatt bleibt bei einem Fehler offen, eine Rückfrage geht immer zu.
      if (!e.ok && offen === "ausgeben") return setFehler(e.meldung);
      setOffen(null);
      meldungZeigen({ ok: e.ok, text: e.meldung });
    });
  }

  return (
    <>
      <section className="karte einstellungen" aria-label="Schlüssel">
        <h2 className="dpl">Schlüssel</h2>
        <p className="unterzeile">{stand.text}.</p>

        {stand.hinweis && (
          <div className="einstellung">
            <span className="titel">{stand.hinweis}</span>
            <span className="beschreibung">
              {mitgliedschaft.pfand_rueckgabe_am ? `Offen seit ${isoDateLabel(mitgliedschaft.pfand_rueckgabe_am)}.` : ""}
            </span>
            <button type="button" className="knopf klein" disabled={laeuft} onClick={() => oeffnen("abhaken")}>
              Abhaken
            </button>
          </div>
        )}

        {stand.aktionen.includes("ausgeben") && (
          <button type="button" className="knopf" disabled={laeuft} onClick={() => oeffnen("ausgeben")}>
            Schlüssel ausgeben
          </button>
        )}
        {stand.aktionen.includes("zuruecknehmen") && (
          <button type="button" className="knopf leise" disabled={laeuft} onClick={() => oeffnen("zuruecknehmen")}>
            Schlüssel zurücknehmen
          </button>
        )}
      </section>

      {/* Neben der Karte: Sonst gälten im Blatt deren Regeln für Formulare. */}
      {offen === "ausgeben" && (
        <FensterKnopf titel="Schlüssel ausgeben" offen onSchliessen={() => setOffen(null)}>
          {fehler && <Rueckmeldung meldung={{ ok: false, text: fehler }} />}
          <p className="gruppen-fuss blatt-einleitung">
            {stand.pfand_liegt_vor
              ? "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung."
              : !mitPfand
                ? "Zurzeit verlangt der Verein kein Pfand."
                : vorApp
                  ? "Es entsteht keine Forderung."
                  : `Der Verein fordert ${formatCents(pfandCent)} Schlüsselpfand, fällig heute.`}
          </p>
          {mitPfand && (
            <div className="formraster">
              <label className="schalter">
                <input type="checkbox" checked={vorApp} onChange={(e) => setVorApp(e.target.checked)} />
                <span>Pfand schon vor der App bezahlt</span>
              </label>
            </div>
          )}
          <div className="fenster-fuss haftend">
            <button
              data-laden
              type="button"
              className="knopf haupt block"
              disabled={laeuft}
              onClick={() => tun(() => schluesselAusgeben(personId, mitgliedschaft.id, mitPfand && vorApp))}
            >
              <KnopfInhalt laedt={laeuft} ladetext="Wird ausgegeben…">Ausgeben</KnopfInhalt>
            </button>
          </div>
        </FensterKnopf>
      )}

      {offen === "zuruecknehmen" && (
        <Rueckfrage name="Schlüssel zurücknehmen?" onAbbrechen={() => setOffen(null)}>
          <span>
            <strong>Schlüssel zurücknehmen?</strong> {stand.folge}
          </span>
          <span className="knopfreihe">
            <button
              data-laden
              type="button"
              className="knopf haupt klein"
              disabled={laeuft}
              onClick={() => tun(() => schluesselZuruecknehmen(personId, mitgliedschaft.id))}
            >
              Schlüssel zurücknehmen
            </button>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setOffen(null)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}

      {offen === "abhaken" && stand.hinweis && (
        <PfandAbhakenFrage
          hinweis={stand.hinweis}
          laeuft={laeuft}
          onAbbrechen={() => setOffen(null)}
          onAbhaken={() => tun(() => pfandAbhaken(personId, mitgliedschaft.id))}
        />
      )}
    </>
  );
}
