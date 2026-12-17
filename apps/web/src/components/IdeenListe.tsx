"use client";

import { useRef, useState } from "react";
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
 * Die Stimme wechselt sofort (optimistisch). Lehnt die Datenbank ab oder
 * kommt keine Antwort, springt die Karte auf den alten Stand zurück und der
 * Satz steht im Toast. Die Reihenfolge bleibt beim Abstimmen stehen; sie
 * ändert sich erst beim nächsten Laden, damit keine Karte unter dem Finger
 * wegspringt.
 */
export function IdeenListe({ ideen }: { ideen: Idee[] }) {
  const [suche, setSuche] = useState("");
  const mitSuche = ideen.length >= 10;
  const begriff = mitSuche ? suche.trim().toLowerCase() : "";
  const treffer = begriff
    ? ideen.filter((i) => i.titel.toLowerCase().includes(begriff) || i.beschreibung?.toLowerCase().includes(begriff))
    : ideen;

  // Nur die Abweichungen vom geladenen Stand. Kommen neue Daten vom Server
  // (router.refresh nach „Idee vorschlagen“), gelten wieder diese.
  const [stand, setStand] = useState<Record<string, { an: boolean; zahl: number }>>({});
  const [geladen, setGeladen] = useState(ideen);
  if (geladen !== ideen) {
    setGeladen(ideen);
    setStand({});
  }
  // Je Idee höchstens eine Stimme unterwegs, wie in den Apps (iOS `laufend`,
  // Android `unterwegs`): Ein weiterer Tipp fällt weg, bis die Antwort da
  // ist. So ist `vorher` immer ein Stand, den die Datenbank bestätigt hat.
  const laufend = useRef(new Set<string>());

  /** Gibt zurück, ob der Tipp zählt; die Antwort der Datenbank kommt später. */
  function wechseln(idee: Idee, dafuer: boolean): boolean {
    if (laufend.current.has(idee.id)) return false;
    laufend.current.add(idee.id);
    void abstimmen(idee, dafuer);
    return true;
  }

  async function abstimmen(idee: Idee, dafuer: boolean) {
    const vorher = stand[idee.id] ?? { an: idee.meine_stimme, zahl: idee.stimmen };
    setStand((s) => ({ ...s, [idee.id]: { an: dafuer, zahl: Math.max(0, vorher.zahl + (dafuer ? 1 : -1)) } }));
    try {
      const e = await stimmeSetzen(idee.id, dafuer);
      if (e.ok) {
        setStand((s) => ({ ...s, [idee.id]: { an: dafuer, zahl: e.stimmen } }));
      } else {
        setStand((s) => ({ ...s, [idee.id]: vorher }));
        meldungZeigen({ ok: false, text: e.meldung });
      }
    } catch {
      // Netz weg oder Fehler im Server: Die Stimme gilt als nicht gesetzt.
      setStand((s) => ({ ...s, [idee.id]: vorher }));
      meldungZeigen({ ok: false, text: "Das hat nicht geklappt. Bitte versuch es noch einmal." });
    } finally {
      laufend.current.delete(idee.id);
    }
  }

  return (
    <div className="ideen-ergebnisse">
      {mitSuche && (
        <input type="search" aria-label="Ideen suchen" placeholder="Ideen suchen" value={suche} onChange={(e) => setSuche(e.target.value)} />
      )}
      {mitSuche && <div role="status">{treffer.length === 0 && <p>Keine passende Idee gefunden.</p>}</div>}
      <ul className="ideen-liste">
        {treffer.map((i) => {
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
                <HerzKapsel an={jetzt.an} zahl={jetzt.zahl} titel={i.titel} onWechsel={(d) => wechseln(i, d)} />
              </div>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
