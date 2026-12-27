"use client";

import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { ausgeloest } from "@/components/KnopfBewegung";
import { meldungZeigen, type Meldung } from "@/components/Rueckmeldung";
import { ansageOrt, knopfVorgang, type KnopfVorgang } from "@/lib/knopf-vorgang";

/** Warum es nicht geklappt hat. Je Versuch ein neues Objekt, denn jeder zählt für sich. */
export interface Fehlschlag {
  text: string;
  /** Noch einmal schadet nicht: Der Knopf heißt „Erneut versuchen“. */
  erneut?: boolean;
  /** Wo die Seite beim Absenden stand. Setzt useFehlschlag, für KnopfMitGrund. */
  scrollY?: number;
}

/** „Wird gespeichert…“ → „Gespeichert“, „Speichert …“ → „Gespeichert“. */
function erfolgAus(ladetext: string): string {
  const wort = /^Wird ([^\s…]+)/.exec(ladetext)?.[1];
  return wort ? wort.charAt(0).toUpperCase() + wort.slice(1) : "Gespeichert";
}

type Erfolg = { erfolg?: undefined; verdeckt?: undefined } | {
  /** Die Meldung des Formulars. Der Knopf zeigt sie, wenn sie `amKnopf` trägt: nur wo er stehen bleibt und sie nicht mehr sagt als „hat geklappt“. */
  erfolg: Meldung | null;
  /** Den Haken konnte niemand sehen, der Knopf geht still zurück: Diese Meldung sagt es, ohne `amKnopf`. */
  verdeckt: (meldung: Meldung) => void;
};

/**
 * Der Inhalt eines Knopfs, der etwas abschickt (docs/design/web.md, „Laden und Ergebnis“).
 *
 * Solange die Aktion läuft, bleibt die Beschriftung stehen und der Knopf unten; ab 300 ms
 * füllt ihn ein Balken. Mit `erfolg` zeigt er danach Haken und Kapsel, mit einem neuen
 * `fehler` den roten Kreis. Ohne beides geht er einfach zurück, das Ergebnis steht dann
 * woanders. Teilen sich mehrere Knöpfe ein `laedt`, bewegt sich nur der geklickte.
 *
 * Gesehen ist ein Erfolg erst, wenn der Haken steht und der Knopf dabei zu sehen ist. Sonst
 * sagt es die Meldung: über `verdeckt`, und ist der Knopf ganz weg, als Toast.
 *
 * Der Knopf braucht `disabled`, solange `laedt` gilt: Vor dem Start der App, und für
 * die übrigen Knöpfe. Am geklickten macht lib/knopf-vorgang.ts daraus eine Sperre, die
 * ihm den Fokus lässt.
 */
export function KnopfInhalt({ laedt, ladetext, erfolg, verdeckt, fehler, children }: {
  laedt: boolean;
  /** „Wird gespeichert…“: wird angesagt, wenn es länger als 300 ms dauert; daraus entsteht der Text der Kapsel. */
  ladetext: string;
  /** Der Grund steht in KnopfMitGrund. */
  fehler?: Fehlschlag | null;
  children: ReactNode;
} & Erfolg) {
  const ort = useRef<HTMLSpanElement>(null);
  const vorgang = useRef<KnopfVorgang | null>(null);
  const bekannt = useRef(fehler);
  const letzter = useRef(erfolg);
  /** Der Erfolg, bis der Haken zu sehen war oder die Meldung es sagt. */
  const ungesehen = useRef<Meldung | null>(null);
  // Was beim Klick auf dem Knopf stand, bleibt bis zum Ergebnis, auch wenn jemand derweil tippt.
  const beschriftung = useRef<ReactNode>(null);
  if (!laedt || !beschriftung.current) beschriftung.current = fehler?.erneut ? <Erneut>{children}</Erneut> : children;

  // Die Meldung ist oft vor dem Ende von `laedt` da: Beim Seitenwechsel wartet React damit auf die neue Seite.
  useLayoutEffect(() => {
    if (erfolg === letzter.current) return; // React blendet den Knopf nur wieder ein
    letzter.current = erfolg;
    ungesehen.current = erfolg?.amKnopf ? erfolg : null;
  }, [erfolg]);

  /** Als ungesehen gilt er, bis die neue Meldung wirklich da ist: Geht das Blatt gerade zu, sagt es noch der Toast. */
  const sagen = () => { if (ungesehen.current) verdeckt?.({ ...ungesehen.current, amKnopf: false }); };

  // Vor dem nächsten Bild: Sonst wäre der Knopf kurz grau und der Fokus weg.
  useLayoutEffect(() => {
    const k = ort.current?.closest("button");
    if (!k) return;
    ansageOrt(k);
    if (laedt) {
      sagen(); // ein Nachbar mit demselben `laedt` war schneller als der Haken
      vorgang.current?.ende();
      vorgang.current = ausgeloest(k) ? knopfVorgang(k, ladetext) : null;
      bekannt.current = fehler;
      return vorgang.current?.entsperren;
    }
    const v = vorgang.current, neu = ungesehen.current;
    vorgang.current = null; // jedes Ergebnis nur einmal: Der Effekt läuft auch, wenn React den Knopf nur wieder einblendet
    const gesehen = (ja: boolean) => {
      if (ungesehen.current !== neu) return;
      if (ja) ungesehen.current = null;
      else sagen();
    };
    if (neu && v) v.erfolg(erfolgAus(ladetext), gesehen);
    else if (neu) sagen();
    else if (fehler && fehler !== bekannt.current) v?.fehler();
    else v?.ende();
    return v?.ende;
  }, [laedt]);

  useEffect(() => () => vorgang.current?.ende(), []);

  // Seite gewechselt oder Blatt zu, bevor der Haken stand: Das Formular kann nichts mehr sagen.
  useLayoutEffect(() => () => {
    if (ungesehen.current) meldungZeigen(ungesehen.current);
    ungesehen.current = null;
  }, []);

  return (
    <span ref={ort} className="knopf-inhalt">
      <span className="knopf-label">{beschriftung.current}</span>
    </span>
  );
}

const ERNEUT = [
  <>
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3L19.5 9M19.5 4.5V9H15" fill="none" stroke="currentColor" strokeWidth="2.3" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
    Erneut versuchen
  </>,
  "Erneut versuchen",
  "Noch einmal",
];

/** Das Erste, was in eine Zeile passt; sonst der eigene Name, der umbrechen darf. */
function Erneut({ children }: { children: ReactNode }) {
  const ort = useRef<HTMLSpanElement>(null);
  const [stand, setStand] = useState({ stufe: 0 }); // je Messung ein neues Objekt, auch wenn die Stufe gleich bleibt

  useLayoutEffect(() => {
    const k = ort.current?.closest("button");
    if (!ort.current || !k) return;
    const s = getComputedStyle(k);
    if (ort.current.offsetWidth > k.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight)) setStand({ stufe: stand.stufe + 1 });
  }, [stand]);

  useEffect(() => {
    const vonVorn = () => setStand({ stufe: 0 });
    window.addEventListener("resize", vonVorn);
    return () => window.removeEventListener("resize", vonVorn);
  }, []);

  return stand.stufe < ERNEUT.length ? <span ref={ort} className="knopf-erneut">{ERNEUT[stand.stufe]}</span> : children;
}
