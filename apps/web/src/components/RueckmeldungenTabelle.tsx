"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { RUECKMELDUNGSART_TEXT, type Rueckmeldungsart } from "@tcm/core";
import { rueckmeldungEntfernen } from "@/app/admin/einstellungen/ideen-fehler/aktionen";
import { Herz, herzenText } from "@/components/HerzKapsel";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { meldungZeigen } from "@/components/Rueckmeldung";
import { Rueckfrage } from "@/components/Rueckfrage";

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
export function RueckmeldungenTabelle({ zeilen }: { zeilen: RueckmeldungZeile[] }) {
  const router = useRouter();
  const [frage, setFrage] = useState<RueckmeldungZeile | null>(null);
  const [laeuft, starte] = useTransition();

  function entfernen(z: RueckmeldungZeile) {
    starte(async () => {
      const e = await rueckmeldungEntfernen(z.id);
      setFrage(null);
      meldungZeigen({ ok: e.ok, text: e.ok ? `„${z.titel}“ ist entfernt.` : e.meldung });
      if (e.ok) router.refresh();
    });
  }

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
                    <button type="button" className="knopf gefahr-leise klein" onClick={() => setFrage(z)} aria-label={`„${z.titel}“ entfernen`}>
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
        <Rueckfrage name={`${RUECKMELDUNGSART_TEXT[frage.art]} entfernen`} gefahr onAbbrechen={() => setFrage(null)}>
          <span>
            „{frage.titel}“ verschwindet aus {frage.art === "idee" ? "der Liste der Mitglieder und " : ""}dieser Liste. Das Entfernen steht im Protokoll.
          </span>
          <span className="knopfreihe">
            <button type="button" className="knopf gefahr klein" disabled={laeuft} onClick={() => entfernen(frage)}>
              <KnopfInhalt laedt={laeuft} ladetext="Wird entfernt…">Entfernen</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise klein" onClick={() => setFrage(null)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
    </>
  );
}
