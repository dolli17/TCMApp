"use client";

import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import type { Fehlschlag } from "@/components/KnopfInhalt";
import { KREIS_ROT, nurBlenden, SCHWUNG, WEICH, wenigBewegung } from "@/lib/knopf-vorgang";

/**
 * Ein Knopf (oder eine Gruppe), unter dem bei einem Fehler der Grund aufklappt
 * (docs/design/bewegung.md, Abschnitt 3 und 4).
 *
 *     <KnopfMitGrund fehler={fehler}>
 *       <button disabled={laeuft}><KnopfInhalt laedt={laeuft} fehler={fehler} …>Anmelden</KnopfInhalt></button>
 *     </KnopfMitGrund>
 *
 * `fehler` kommt aus useFehlschlag. Fehler an einem Feld gehören ans Feld.
 */
export function KnopfMitGrund({ fehler, children }: { fehler: Fehlschlag | null; children: ReactNode }) {
  const huelle = useRef<HTMLDivElement>(null);
  const karte = useRef<HTMLSpanElement>(null);
  const grund = useRef<HTMLDivElement>(null);
  const hoehe = useRef(0);
  const klappt = useRef<Animation[]>([]);
  // Beim Zuklappen steht der alte Grund noch da.
  const [steht, setSteht] = useState({ fehler, nr: 0 });
  if (fehler && fehler !== steht.fehler) {
    hoehe.current = grund.current?.offsetHeight ?? 0; // jetzt steht noch der alte Grund da, im Effekt schon der neue
    setSteht({ fehler, nr: steht.nr + 1 });
  }

  useLayoutEffect(() => {
    const g = grund.current, k = karte.current;
    if (!g || !k || !steht.fehler) return;
    const von = fehler ? hoehe.current : g.offsetHeight, deckt = Number(getComputedStyle(k).opacity), soll = fehler ? 1 : 0;
    klappt.current.forEach((a) => a.cancel());
    const nach = fehler ? g.offsetHeight : 0;
    const still = nurBlenden();
    // Erst der rote Kreis, dann zusammen mit dem Weg zurück der Grund
    const zeit = { duration: fehler ? 320 : 200, delay: fehler && !still ? KREIS_ROT : 0, easing: fehler ? WEICH : SCHWUNG, fill: "both" as const };
    klappt.current = [
      still ? g.animate({ opacity: [deckt, soll] }, { ...zeit, duration: 120 }) : g.animate({ height: [`${von}px`, `${nach}px`] }, zeit),
      k.animate({ opacity: [deckt, soll] }, { ...zeit, duration: still ? 120 : 200 }),
    ];
    let gilt = true;
    void Promise.all(klappt.current.map((a) => a.finished)).then(() => {
      if (!gilt) return;
      if (!fehler) return setSteht((s) => ({ ...s, fehler: null }));
      klappt.current[0]?.cancel(); // ab jetzt darf der Grund mit dem Fenster umbrechen
      nachfuehren(huelle.current);
    }, () => {});
    return () => { gilt = false; };
  }, [fehler]);

  return (
    <div ref={huelle} className="knopf-mit-grund">
      <span ref={karte} className="grund-karte" aria-hidden="true" />
      {children}
      <div ref={grund} className="grund">
        {steht.fehler && (
          // Neuer Schlüssel je Versuch: So wird auch derselbe Grund wieder vorgelesen.
          <div key={steht.nr} role="alert">
            <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
              <path d="M10.3 3.9 1.8 18.5A2 2 0 0 0 3.5 21.5h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0ZM12 8.5a1 1 0 0 1 1 1V14a1 1 0 0 1-2 0V9.5a1 1 0 0 1 1-1Zm0 7.5a1.2 1.2 0 1 1 0 2.4 1.2 1.2 0 0 1 0-2.4Z" />
            </svg>
            <span>{steht.fehler.text}</span>
          </div>
        )}
      </div>
    </div>
  );
}

/**
 * Der Grund zu einem Formular. Beim neuen Versuch bleibt er stehen, damit nichts springt;
 * er verschwindet, sobald sich die Eingabe ändert.
 */
export function useFehlschlag() {
  const [fehler, setFehler] = useState<Fehlschlag | null>(null);
  const aenderungen = useRef(0);
  return {
    fehler,
    /** Für `onInput` am Formular. */
    geaendert() {
      aenderungen.current++;
      setFehler(null);
    },
    /**
     * Beim Absenden aufrufen; das Ergebnis zeigt den Grund. Eine Absage zu einer inzwischen
     * geänderten Eingabe zeigt es nicht mehr, eine fehlende Antwort schon (wie in den Apps).
     */
    versuch() {
      const stand = aenderungen.current;
      return (f: Fehlschlag, ohneAntwort: boolean) => {
        if (ohneAntwort || stand === aenderungen.current) setFehler(f);
      };
    },
  };
}

/**
 * Liegt der Grund unter dem Rand, rollt die Seite so weit wie nötig. Dafür muss der Knopf noch im Bild sein oder das
 * Feld, in dem Enter kam. Wer beides weggescrollt hat, bleibt, wo er ist.
 */
function nachfuehren(huelle: HTMLElement | null) {
  const feld = document.activeElement;
  const imBild = [huelle?.querySelector("button"), huelle?.closest("form")?.contains(feld) && feld].some((el) => {
    const r = el ? el.getBoundingClientRect() : null;
    return r && r.bottom > 0 && r.top < innerHeight;
  });
  if (!huelle || !imBild) return;
  huelle.scrollIntoView({ block: "nearest", behavior: wenigBewegung() ? "auto" : "smooth" });
}
