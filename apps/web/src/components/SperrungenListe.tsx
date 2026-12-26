"use client";

import Link from "next/link";
import { useState, useTransition, type MouseEvent } from "react";
import { sperrungenAufheben } from "@/app/admin/plaetze/aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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

/** „Platz 3“, „Plätze 1–3“ bei lückenloser Folge, sonst „Plätze 1, 4, 6“ */
function plaetzeText(namen: string[]): string {
  if (namen.length === 1) return namen[0]!;
  const nummern = namen.map((n) => Number(n.replace(/\D+/g, "")));
  const folge = nummern.every((n, i) => Number.isFinite(n) && n > 0 && (i === 0 || n === nummern[i - 1]! + 1));
  return folge ? `Plätze ${nummern[0]}–${nummern[nummern.length - 1]}` : `Plätze ${nummern.every((n) => n > 0) ? nummern.join(", ") : namen.join(", ")}`;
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

function SperrungEintrag({ z }: { z: SperrungZeile }) {
  const [gefragt, setGefragt] = useState(false);
  /** Mit der Tastatur umgeschaltet: Der Fokus geht mit, statt mit dem Knopf zu verschwinden. */
  const [tastatur, setTastatur] = useState(false);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const tag = SCHLUESSEL.format(new Date(z.von));

  function fragen(e: MouseEvent, an: boolean) {
    setTastatur(e.detail === 0);
    setGefragt(an);
  }

  return (
    <li className="sperr-zeile">
      <div className="sperr-text">
        <b>{z.titel}</b>
        <small>{plaetzeText(z.plaetze)} · {zeitraum(z.von, z.bis)}</small>
        {meldung && <Rueckmeldung meldung={meldung} />}
      </div>
      <div className="sperr-knoepfe">
        {gefragt ? (
          <>
            <button type="button" className="knopf leise klein" onClick={(e) => fragen(e, false)}>Behalten</button>
            {/* Eigener Schlüssel: Sonst zeigte er noch den Druck auf „Aufheben“. */}
            <button key="wirklich" data-laden autoFocus={tastatur}
              type="button"
              className="knopf gefahr klein"
              disabled={laeuft}
              onClick={() => starte(async () => {
                const r = await sperrungenAufheben(z.ids);
                setMeldung({ ok: r.ok, text: r.meldung });
                setTastatur(false);
                setGefragt(false);
              })}
            >
              Wirklich aufheben
            </button>
          </>
        ) : (
          <>
            <Link className="knopf leise klein" href={`/admin/plaetze?tag=${tag}`}>Im Plan</Link>
            <button autoFocus={tastatur} type="button" className="knopf leise klein" aria-label={`${z.titel} aufheben`} onClick={(e) => fragen(e, true)}>Aufheben</button>
          </>
        )}
      </div>
    </li>
  );
}
