"use client";

import { useEffect, useLayoutEffect, useRef, useState, useTransition, type FormEvent, type KeyboardEvent } from "react";
import { ausloeser } from "@/components/KnopfBewegung";
import { mitAntwort, toast, toastWeg, type Ergebnis, type Meldung } from "@/components/Rueckmeldung";
import { stilllegen } from "@/lib/knopf-vorgang";

/** Die Nummer des letzten Toasts je Bereich. Sie überlebt den Wechsel auf eine andere Seite, wie der Toast selbst. */
const jeBereich: Record<string, { current: number }> = {};

/**
 * Speichern, und danach geht das Blatt zu oder das Formular weicht (docs/design/web.md, „Laden und Ergebnis“).
 *
 * Der geklickte Knopf zeigt erst den Haken, dann kommt `danach`: KnopfInhalt braucht dafür `laedt` und die
 * `meldung` als `erfolg`. Gehört die Antwort zu einem Blatt, das inzwischen zu ist, gibt es nur noch den Toast.
 * `danach` schlösse sonst eines, das jemand derweil geöffnet hat.
 *
 * Vom Abschicken bis dahin ruht das Blatt (stilllegen): Der Haken stünde sonst neben Eingaben, die niemand gespeichert
 * hat. Wer es vorher schließt, öffnet es erst wieder, wenn `laeuft` vorbei ist (gesperrt): Dann sind auch die neuen
 * Werte da. Mit den alten überschriebe das nächste Speichern, was gerade gespeichert wurde.
 *
 * Eine Rückfrage über einem Blatt gehört zu ihm: Beide ruhen, und wer beim Senden nur die Rückfrage schließt, bekommt
 * die Antwort im Blatt. Nach einem Erfolg geht es zu, sonst schickte man dasselbe noch einmal ab.
 *
 * Mit `bereich` geht der eigene Toast auch dann mit dem nächsten Ergebnis, wenn man dazwischen auf einer anderen Seite war.
 */
export function useAbschluss(bereich?: string) {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();
  const hier = useRef(0);
  /** Der eigene Toast. Beim nächsten Ergebnis geht er: Ein Fehler stünde sonst neben dem Haken des nächsten Versuchs. */
  const gezeigt = bereich ? (jeBereich[bereich] ??= { current: 0 }) : hier;
  /** Der Grund am Formular, solange die Seite noch lädt. War jemand schon auf dem Weg weiter, ginge er mit ihr ungelesen weg. */
  const grund = useRef<Meldung | null>(null), ungelesen = useRef<Meldung | null>(null);
  useEffect(() => { ungelesen.current = laeuft && meldung === grund.current ? meldung : null; });
  useEffect(() => () => { if (ungelesen.current) gezeigt.current = toast(ungelesen.current); }, []);

  /** Nach einem Fehler bleibt alles, wie es war, und die Meldung steht am Formular. Eine Rückfrage geht zu: `sonst` mit undToast. */
  function abschicken(aktion: () => Promise<Ergebnis>, danach: () => void, sonst: (fehler: Meldung) => number | void = setMeldung) {
    const knopf = ausloeser();
    const darunter = knopf?.closest("dialog")?.parentElement?.closest("dialog");
    const darunterOffen = () => !!darunter?.isConnected && darunter.open;
    const ruht = [knopf, darunter].map((el) => el && stilllegen(el));
    const freigeben = () => ruht.forEach((auf) => auf?.());
    grund.current = null;
    starte(async () => {
      const e = await mitAntwort(aktion());
      const neu: Meldung = { ok: e.ok, text: e.meldung };
      // Zu ist es schon, bevor React es abbaut: „close“ kommt erst danach.
      const weg = !knopf?.isConnected || !!knopf.closest("dialog:not([open])"), zu = weg && !darunterOffen();
      toastWeg(gezeigt.current);
      if (!weg && e.ok && !e.sofort) {
        return setMeldung({ ...neu, amKnopf: !e.mehr, danach: (jetzt) => { freigeben(); setMeldung(null); if (jetzt || darunterOffen()) danach(); } });
      }
      freigeben();
      if (!zu && !e.ok) return void (gezeigt.current = sonst(grund.current = neu) ?? 0);
      if (!zu) danach();
      if (weg) gezeigt.current = toast(neu);
      else setMeldung(neu); // Toast der Rueckmeldung, die dafür stehen bleiben muss: Beim nächsten Ergebnis geht er wieder
    });
  }

  /** Dasselbe als `onSubmit`. Nicht als `action`: React leerte die Felder danach auch bei einem Fehler. */
  const absenden = (aktion: (fd: FormData) => Promise<Ergebnis>, danach: () => void) => (ev: FormEvent<HTMLFormElement>) => {
    ev.preventDefault();
    const fd = new FormData(ev.currentTarget);
    abschicken(() => aktion(fd), danach);
  };

  return { meldung, setMeldung, laeuft, starte, abschicken, absenden, gezeigt };
}

/** Der Grund als Toast: Mit der Rückfrage ist man wieder auf der Seite, und deren Meldezeile kann weit außerhalb des Bilds liegen. */
export const undToast = (zu: () => void) => (fehler: Meldung) => { zu(); return toast(fehler); };

/**
 * Für den Auslöser eines Blatts, hinter seinem `onClick`: `{...gesperrt(laeuft)}`. Nicht `disabled`: Schließt jemand
 * das Blatt, bevor die Antwort da ist, bekäme er sonst den Fokus nicht zurück. „Abbrechen“ in einer Rückfrage gibt auch
 * die `meldung` mit: Steht der Haken, geht es wieder, auch wenn die Seite noch lädt.
 */
export const gesperrt = (laeuft: boolean, meldung?: Meldung | null) =>
  (laeuft && !meldung?.danach ? { "aria-disabled": true, onClick: undefined } : {});

/** Für einen Knopf, der erst nachfragt: Eine gehaltene Enter-Taste klickt immer weiter und beantwortete die Frage gleich mit. */
export const nichtGehalten = (e: KeyboardEvent) => { if (e.repeat && e.key === "Enter") e.preventDefault(); };

/**
 * Nach dem Speichern ist der neue Stand sofort da. Blatt oder Karte zeigen aber noch den alten, bis der Haken stand:
 * Sonst hieße der Knopf plötzlich anders oder rutschte weg. Mit `laeuft` auch schon ab dem Klick, wenn sich etwas von
 * selbst ändert, etwa die Uhr im Platzplan.
 */
export function useGehalten<T>(wert: T, meldung: Meldung | null, laeuft = false): T {
  const alt = useRef(wert);
  const halten = laeuft || !!meldung?.danach;
  useLayoutEffect(() => { if (!halten) alt.current = wert; });
  return halten ? alt.current : wert;
}
