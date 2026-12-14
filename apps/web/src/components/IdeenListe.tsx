"use client";

import { useState } from "react";
import { stimmeSetzen } from "@/app/konto/ideen/aktionen";
import { HerzKapsel } from "@/components/HerzKapsel";
import { meldungZeigen } from "@/components/Rueckmeldung";

/** Eine Zeile aus ideen(); die Beschreibung kann fehlen. */
export interface Idee {
  id: string;
  titel: string;
  beschreibung: string | null;
  angelegt_am: string;
  stimmen: number;
  meine_stimme: boolean;
  ist_eigene: boolean;
}

const DATUM = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric" });

/**
 * Die Ideen als Karten (Entwurf B, Entscheidung 14.12.2026): Titel, die ganze
 * Beschreibung, unten links das Datum oder bei der eigenen die Marke „Deine
 * Idee“, rechts die Herz-Kapsel.
 *
 * Die Stimme wechselt sofort (optimistisch). Lehnt die Datenbank ab, springt
 * die Karte auf den alten Stand zurück und ihr Satz steht im Toast. Die
 * Reihenfolge bleibt beim Abstimmen stehen; sie ändert sich erst beim
 * nächsten Laden, damit keine Karte unter dem Finger wegspringt.
 */
export function IdeenListe({ ideen }: { ideen: Idee[] }) {
  // Nur die Abweichungen vom geladenen Stand; neu Geladenes gewinnt sonst.
  const [stand, setStand] = useState<Record<string, { an: boolean; zahl: number }>>({});

  async function wechseln(idee: Idee, dafuer: boolean) {
    const vorher = stand[idee.id] ?? { an: idee.meine_stimme, zahl: idee.stimmen };
    setStand((s) => ({ ...s, [idee.id]: { an: dafuer, zahl: Math.max(0, vorher.zahl + (dafuer ? 1 : -1)) } }));
    const e = await stimmeSetzen(idee.id, dafuer);
    if (e.ok) {
      setStand((s) => ({ ...s, [idee.id]: { an: dafuer, zahl: e.stimmen } }));
    } else {
      setStand((s) => ({ ...s, [idee.id]: vorher }));
      meldungZeigen({ ok: false, text: e.meldung });
    }
  }

  return (
    <ul className="ideen-liste">
      {ideen.map((i) => {
        const jetzt = stand[i.id] ?? { an: i.meine_stimme, zahl: i.stimmen };
        return (
          <li key={i.id} className="karte idee-karte">
            <h2>{i.titel}</h2>
            {i.beschreibung && <p className="idee-text">{i.beschreibung}</p>}
            <div className="idee-fuss">
              {i.ist_eigene ? (
                <span className="statusmarke gelb">Deine Idee</span>
              ) : (
                <time dateTime={i.angelegt_am} className="tnum">{DATUM.format(new Date(i.angelegt_am))}</time>
              )}
              <HerzKapsel an={jetzt.an} zahl={jetzt.zahl} titel={i.titel} onWechsel={(d) => void wechseln(i, d)} />
            </div>
          </li>
        );
      })}
    </ul>
  );
}
