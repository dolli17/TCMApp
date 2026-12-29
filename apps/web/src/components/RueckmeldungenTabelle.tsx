"use client";

import { useLayoutEffect, useState } from "react";
import { RUECKMELDUNGSART_TEXT, type Rueckmeldungsart } from "@tcm/core";
import { rueckmeldungEntfernen } from "@/app/admin/einstellungen/ideen-fehler/aktionen";
import { Herz, herzenText } from "@/components/HerzKapsel";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Leerzustand } from "@/components/Leerzustand";
import { Rueckfrage } from "@/components/Rueckfrage";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { istAlt, mitNeuemStand, neuLaden, useStand } from "@/lib/finanzen";

/** Eine Zeile aus rueckmeldungen_uebersicht(); was fehlen kann, ist nullable. */
export interface RueckmeldungZeile {
  id: string;
  art: Rueckmeldungsart;
  titel: string;
  beschreibung: string | null;
  angelegt_am: string;
  person_name: string | null;
  stimmen: number;
  plattform: string | null;
  app_version: string | null;
}

const DATUM = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric" });
const PLATTFORM: Record<string, string> = { web: "Web", ios: "iOS", android: "Android" };

/**
 * Ideen & Fehler in der Verwaltung (TCM-101): eine schlichte Tabelle nach
 * web.md („Tabelle“). Einzige Aktion ist „Entfernen“, mit Rückfrage. Kein
 * Detail rechts, kein Stand, keine Antwort (mit Lucas entschieden).
 */
export function RueckmeldungenTabelle({ leer, ...neu }: {
  zeilen: RueckmeldungZeile[];
  /** Steht statt der Tabelle da. Nicht die Seite entscheidet das: Sie nähme den letzten Eintrag schon vor dem Haken weg. */
  leer: string;
}) {
  const { meldung, laeuft, abschicken } = useAbschluss("Rückmeldungen");
  const zeilen = useGehalten(neu.zeilen, meldung);
  const [frage, setFrage] = useState<RueckmeldungZeile | null>(null);
  const zu = () => setFrage(null);
  useStand(neu.zeilen);
  useLayoutEffect(zu, [leer]); // andere Ansicht, etwa mit „Zurück“ im Browser

  const entfernen = (z: RueckmeldungZeile) => abschicken(async () => {
    const e = await mitNeuemStand(rueckmeldungEntfernen(z.id), "Sieh unter „Ideen & Fehler“ nach, ob der Eintrag noch dasteht, bevor du es noch einmal versuchst.");
    if (e.ok) void neuLaden(); // ging derweil jemand weiter, verwirft Next die Seite aus der Antwort
    return { ...e, meldung: e.ok ? `„${z.titel}“ ist entfernt.` : `„${z.titel}“: ${e.meldung}` };
  }, zu, undToast(zu));

  if (!zeilen.length) return <Leerzustand text={leer} />;
  return (
    <>
      <div className="rueckmeldungen-tabelle">
        <table aria-label="Ideen und Fehler">
          <thead>
            <tr>
              <th scope="col">Datum</th>
              <th scope="col">Art</th>
              <th scope="col">Titel und Text</th>
              <th scope="col">Von</th>
              <th scope="col">Stimmen</th>
              <th scope="col"><span className="sr-only">Aktion</span></th>
            </tr>
          </thead>
          <tbody>
            {zeilen.map((z) => {
              const herkunft = [z.plattform ? (PLATTFORM[z.plattform] ?? z.plattform) : null, z.app_version].filter(Boolean).join(" ");
              return (
                <tr key={z.id}>
                  <td className="tnum datum">{DATUM.format(new Date(z.angelegt_am))}</td>
                  <td>
                    <span className={`statusmarke ${z.art === "idee" ? "blau" : "grau"}`}>{RUECKMELDUNGSART_TEXT[z.art]}</span>
                  </td>
                  <td className="titel-text">
                    <b>{z.titel}</b>
                    {z.beschreibung && <p>{z.beschreibung}</p>}
                    {herkunft && <small>{herkunft}</small>}
                  </td>
                  <td className="von">{z.person_name ?? "Gelöschtes Konto"}</td>
                  <td>
                    {z.art === "idee" && (
                      <span className="stimmen tnum">
                        <Herz voll={false} />
                        <span aria-hidden="true">{z.stimmen}</span>
                        <span className="sr-only">{herzenText(z.stimmen)}</span>
                      </span>
                    )}
                  </td>
                  <td>
                    <button type="button" className="knopf leise klein" aria-label={`„${z.titel}“ entfernen`} onClick={() => istAlt() || setFrage(z)} {...gesperrt(laeuft)}>
                      Entfernen
                    </button>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>

      {frage && (
        <Rueckfrage name={`${RUECKMELDUNGSART_TEXT[frage.art]} entfernen`} gefahr onAbbrechen={zu}>
          <span>
            „{frage.titel}“ verschwindet aus {frage.art === "idee" ? "der Liste der Mitglieder und " : ""}dieser Liste. Das Entfernen steht im Protokoll.
          </span>
          <span className="knopfreihe">
            <button type="button" className="knopf gefahr klein" disabled={laeuft} onClick={() => entfernen(frage)}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird entfernt…">Entfernen</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise klein" onClick={zu} {...gesperrt(laeuft, meldung)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
    </>
  );
}
