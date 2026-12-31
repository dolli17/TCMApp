"use client";

import Link from "next/link";
import { useState, useTransition } from "react";
import { sperrungenAufheben } from "@/app/admin/plaetze/aktionen";
import { toast } from "@/components/Rueckmeldung";
import { gesperrt, nichtGehalten } from "@/lib/abschluss";
import { mitNeuemStand } from "@/lib/finanzen";
import { plaetzeText } from "@/lib/plan";

export interface SperrungZeile {
  /** Alle Buchungen dieser Sperrung, eine je Platz */
  ids: string[];
  titel: string;
  plaetze: string[];
  von: string;
  bis: string;
}

export interface SperrungGruppe {
  art: string;
  zeilen: SperrungZeile[];
}

const ZONE = "Europe/Berlin";
const TAG = new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, weekday: "short", day: "numeric", month: "numeric" });
const UHR = new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, hour: "2-digit", minute: "2-digit" });
const SCHLUESSEL = new Intl.DateTimeFormat("sv-SE", { timeZone: ZONE });

/** „Sa 14.6. · 09:00–13:00“, über mehrere Tage „Sa 14.6. 09:00 – Mo 16.6. 18:00“ */
function zeitraum(von: string, bis: string): string {
  const a = new Date(von);
  const b = new Date(bis);
  if (SCHLUESSEL.format(a) === SCHLUESSEL.format(b)) return `${TAG.format(a)} · ${UHR.format(a)}–${UHR.format(b)}`;
  return `${TAG.format(a)} ${UHR.format(a)} – ${TAG.format(b)} ${UHR.format(b)}`;
}

/**
 * Kommende Sperrungen nach Kategorie (Board VwSperrungen). Eine Zeile ist
 * eine Sperrung, auch wenn sie mehrere Plätze belegt; „Aufheben“ gibt alle
 * frei. Bearbeiten geht im Belegungsplan, der Link führt zum Tag.
 */
export function SperrungenListe({ gruppen }: { gruppen: SperrungGruppe[] }) {
  return (
    <div className="sperr-gruppen">
      {gruppen.map((g) => (
        <section key={g.art} className="sperr-gruppe" aria-label={g.art}>
          <h2>{g.art} <span>{g.zeilen.length}</span></h2>
          <ul className="liste-gruppe">
            {g.zeilen.map((z) => <SperrungEintrag key={z.ids.join()} z={z} />)}
          </ul>
        </section>
      ))}
    </div>
  );
}

/** Die Rückfrage bekommt den Fokus und rückt über die feste Navigation (Abstand in neues-design.css). */
function zeige(knopf: HTMLButtonElement | null) {
  knopf?.focus({ preventScroll: true });
  knopf?.scrollIntoView({ block: "nearest" });
}

function SperrungEintrag({ z }: { z: SperrungZeile }) {
  const [gefragt, setGefragt] = useState(false);
  const [laeuft, starte] = useTransition();
  const tag = SCHLUESSEL.format(new Date(z.von)), wo = `${plaetzeText(z.plaetze)} · ${zeitraum(z.von, z.bis)}`;

  return (
    <li className="sperr-zeile">
      <div className="sperr-text">
        <b>{z.titel}</b>
        <small>{wo}</small>
      </div>
      <div className="sperr-knoepfe">
        {gefragt ? (
          <>
            <button type="button" className="knopf leise klein" onClick={() => setGefragt(false)} {...gesperrt(laeuft)}>Behalten</button>
            <button data-laden
              ref={zeige}
              type="button"
              className="knopf gefahr klein"
              disabled={laeuft}
              onKeyDown={nichtGehalten}
              onClick={(ev) => ev.detail < 2 && starte(async () => { // nicht mit dem zweiten Klick auf „Aufheben“
                const r = await mitNeuemStand(sperrungenAufheben(z.ids), "Die Sperrung ist vielleicht schon aufgehoben. Lade neu und sieh zuerst in der Liste nach.");
                toast({ ok: r.ok, text: `${z.titel} (${wo}): ${r.meldung}` }); // nicht in der Zeile: Die ist dann oft schon weg
                setGefragt(false);
              })}
            >
              Wirklich aufheben
            </button>
          </>
        ) : (
          <>
            <Link className="knopf leise klein" href={`/admin/plaetze?tag=${tag}`}>Im Plan</Link>
            <button type="button" className="knopf leise klein" aria-label={`${z.titel} aufheben`} onClick={() => setGefragt(true)}>Aufheben</button>
          </>
        )}
      </div>
    </li>
  );
}
