"use client";

import { useState } from "react";
import { berlinDay, formatCents, isoDateLabel, schluesselStand, type AkteMitgliedschaft } from "@tcm/core";
import { pfandAbhaken, schluesselAusgeben, schluesselZuruecknehmen } from "@/app/admin/mitglieder/[id]/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { PfandAbhakenFrage } from "@/components/PfandAbhakenFrage";
import { Rueckfrage } from "@/components/Rueckfrage";
import { meldungZeigen, mitAntwort, Rueckmeldung, type Ergebnis } from "@/components/Rueckmeldung";
import { useAbschluss, useGehalten } from "@/lib/abschluss";

/**
 * Schlüssel und Pfand einer Mitgliedschaft (TCM-134): ausgeben, zurücknehmen
 * und den Hinweis zum Pfand abhaken. Welcher Satz und welche Knöpfe hier
 * stehen, sagt schluesselStand im Kern; ob es geht, prüft die Datenbank.
 */
export function SchluesselKarte({
  personId,
  mitgliedschaft: geladen,
  pfandCent,
  frueher = false,
}: {
  personId: string;
  mitgliedschaft: AkteMitgliedschaft;
  /** So viel Pfand fordert die Verwaltung beim Ausgeben. */
  pfandCent: number;
  /** Eine beendete Mitgliedschaft neben der laufenden: Beide Karten brauchen eigene Namen. */
  frueher?: boolean;
}) {
  const [offen, setOffen] = useState<"ausgeben" | "zuruecknehmen" | "abhaken" | null>(null);
  const [vorApp, setVorApp] = useState(false);
  const { meldung, setMeldung, laeuft, starte, abschicken } = useAbschluss();
  const mitgliedschaft = useGehalten(geladen, meldung);

  const titel = frueher ? `Schlüssel, Mitgliedschaft bis ${isoDateLabel(mitgliedschaft.ende ?? "")}` : "Schlüssel";
  const stand = schluesselStand(mitgliedschaft, berlinDay(new Date()));
  const mitPfand = stand.kein_neues_pfand === null && pfandCent > 0;

  function oeffnen(was: typeof offen) {
    setVorApp(false);
    setMeldung(null);
    setOffen(was);
  }

  /** Aus einer Rückfrage: Sie geht immer zu, das Ergebnis kommt als Toast. */
  function tun(aktion: () => Promise<Ergebnis>) {
    starte(async () => {
      const e = await mitAntwort(aktion());
      setOffen(null);
      meldungZeigen({ ok: e.ok, text: e.meldung });
    });
  }

  return (
    <>
      <section className="karte einstellungen" aria-label={titel}>
        <h2 className="dpl">{titel}</h2>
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
          {meldung && <Rueckmeldung meldung={meldung} />}
          <p className="gruppen-fuss blatt-einleitung">
            {stand.kein_neues_pfand ?? (!mitPfand
              ? "Zurzeit verlangt der Verein kein Pfand."
              : vorApp
                ? "Es entsteht keine Forderung."
                : `Der Verein fordert ${formatCents(pfandCent)} Schlüsselpfand, fällig heute.`)}
          </p>
          {mitPfand && (
            <div className="formraster">
              <label className="schalter">
                <input type="checkbox" checked={vorApp} disabled={laeuft} onChange={(e) => setVorApp(e.target.checked)} />
                <span>Pfand schon vor der App bezahlt</span>
              </label>
            </div>
          )}
          <div className="fenster-fuss haftend">
            <button
              type="button"
              className="knopf haupt block"
              disabled={laeuft}
              onClick={() => abschicken(() => schluesselAusgeben(personId, mitgliedschaft.id, mitPfand && vorApp), () => setOffen(null))}
            >
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird ausgegeben…">Ausgeben</KnopfInhalt>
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

      {offen === "abhaken" && stand.hinweis && stand.hinweis_art && (
        <PfandAbhakenFrage
          hinweis={stand.hinweis}
          laeuft={laeuft}
          onAbbrechen={() => setOffen(null)}
          onAbhaken={() => tun(() => pfandAbhaken(personId, mitgliedschaft.id, stand.hinweis_art!))}
        />
      )}
    </>
  );
}
