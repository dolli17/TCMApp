"use client";

import { VERBINDUNGSFEHLER_TEXT } from "@tcm/core";
import { useEffect, useLayoutEffect, useRef, useState, type Ref } from "react";

export interface Meldung {
  ok: boolean;
  text: string;
  /** Den Erfolg zeigt schon der Knopf selbst (KnopfInhalt). Eine Rückmeldung je Ergebnis, also bleibt es hier still, solange der Haken zu sehen ist (`verdeckt`). */
  amKnopf?: boolean;
  /**
   * Danach geht es weiter: Das Blatt geht zu, oder der Knopf weicht. Er zeigt nur den Haken, dann ruft KnopfInhalt
   * das hier einmal auf und meldet, was der Haken nicht sagt. `false`: Es ist schon jemand gegangen, nichts mehr wechseln.
   */
  danach?: (jetzt: boolean) => void;
}

/** Was eine Server-Aktion antwortet. */
export interface Ergebnis {
  ok: boolean;
  meldung: string;
  /** Die Meldung sagt mehr als „hat geklappt“ und bleibt deshalb. */
  mehr?: boolean;
  /** Anders als erwartet (nichts zu tun, nur zum Teil gelungen): sofort weiter, ohne Haken. */
  sofort?: boolean;
}

/** Eine Aktion im Toast, etwa „Rückgängig“. Gibt die Meldung danach zurück. */
export interface ToastAktion {
  label: string;
  ausfuehren: () => Promise<Meldung | void> | Meldung | void;
}

interface Eintrag extends Meldung { id: number; aktion?: ToastAktion }

/** So lange bleibt eine Erfolgsmeldung stehen; mit „Rückgängig“ etwas länger. */
const ERFOLG_MS = 4000;
const MIT_AKTION_MS = 8000;
/** Dauer des Ausblendens, wie in bewegung.css */
const RAUS_MS = 160;

let naechsteId = 1;
/** Eine Zahl nimmt den Toast mit dieser Nummer weg, wenn er noch steht. */
const hoerer = new Set<(e: Eintrag | number) => void>();

/** Wie meldungZeigen, gibt aber die Nummer für toastWeg zurück. */
export function toast(meldung: Meldung, aktion?: ToastAktion): number {
  const eintrag: Eintrag = { ...meldung, aktion, id: naechsteId++ };
  hoerer.forEach((h) => h(eintrag));
  return eintrag.id;
}

/** Nimmt genau diesen Toast weg. Steht inzwischen ein fremder da, bleibt der, vor allem mit „Rückgängig“. */
export const toastWeg = (nummer: number) => hoerer.forEach((h) => h(nummer));

/**
 * Zeigt eine Meldung unten als Toast – eine Stelle für die ganze App.
 * Erfolg geht nach 4 s (mit Aktion nach 8 s) von selbst, ein Fehler bleibt
 * stehen, bis man ihn antippt oder Escape drückt (WCAG 2.2.1).
 */
export function meldungZeigen(meldung: Meldung, aktion?: ToastAktion) {
  toast(meldung, aktion);
}

/**
 * Gehört in jede Leiste am unteren Rand: Solange sie da ist, liegt der Toast darüber. Ein Attribut statt
 * `body:has(.leiste)`, denn das berechnet bei jeder Änderung die ganze Seite neu (docs/design/web.md, Abschnitt 6).
 */
export function LeisteUnten({ art }: { art: "buchen" | "eintragen" | "einzug" }) {
  useLayoutEffect(() => {
    document.body.dataset.leiste = art;
    return () => { delete document.body.dataset.leiste; };
  }, [art]);
  return null;
}

/**
 * Der Ort der Toasts, einmal im Root-Layout. Eine Live-Region, die immer da
 * ist: eine Region, die erst mit dem Text entsteht, lesen manche
 * Screenreader nicht vor. Die Klassen hinweis toast erfolg/fehler bleiben,
 * damit Aussehen und Tests gleich bleiben.
 */
export function ToastOrt() {
  const [eintrag, setEintrag] = useState<Eintrag | null>(null);
  const [geht, setGeht] = useState(false);
  const [aktionLaeuft, setAktionLaeuft] = useState(false);
  const uhr = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);

  useEffect(() => {
    const h = (e: Eintrag | number) => {
      if (typeof e === "number") return setEintrag((steht) => (steht?.id === e ? null : steht));
      clearTimeout(uhr.current); // die Uhr des alten: Blendet er gerade aus, nähme sie sonst den neuen mit
      setGeht(false); setAktionLaeuft(false); setEintrag(e);
    };
    hoerer.add(h);
    return () => { hoerer.delete(h); };
  }, []);

  function schliessen() {
    setGeht(true);
    clearTimeout(uhr.current);
    uhr.current = setTimeout(() => { setEintrag(null); setGeht(false); }, RAUS_MS);
  }

  useEffect(() => {
    if (!eintrag) return;
    clearTimeout(uhr.current);
    if (eintrag.ok) uhr.current = setTimeout(schliessen, eintrag.aktion ? MIT_AKTION_MS : ERFOLG_MS);
    const taste = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !document.querySelector("dialog[open]")) schliessen();
    };
    window.addEventListener("keydown", taste);
    return () => { clearTimeout(uhr.current); window.removeEventListener("keydown", taste); };
  }, [eintrag]);

  async function aktionAusfuehren(a: ToastAktion) {
    setAktionLaeuft(true);
    clearTimeout(uhr.current);
    try {
      const ergebnis = await a.ausfuehren();
      if (ergebnis) meldungZeigen(ergebnis);
      else schliessen();
    } catch {
      meldungZeigen({ ok: false, text: "Das hat nicht geklappt. Bitte versuch es noch einmal." });
    }
  }

  return (
    <div className="toast-ort" role="status" aria-live="polite">
      {eintrag && (
        <div
          key={eintrag.id}
          className={`hinweis toast ${eintrag.ok ? "erfolg" : "fehler"}${geht ? " geht" : ""}`}
          onClick={schliessen}
        >
          <svg className="toast-symbol" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            {eintrag.ok ? (
              <>
                <circle cx="12" cy="12" r="10" fill="currentColor" />
                <path className="toast-haken" d="M7.5 12.5l3 3 6-6.5" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
              </>
            ) : (
              <>
                <path d="M12 2.8 1.9 20.5h20.2z" fill="currentColor" strokeLinejoin="round" />
                <path d="M12 9.5v5M12 17.4v.1" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" />
              </>
            )}
          </svg>
          <span>{eintrag.text}</span>
          {eintrag.aktion && (
            <button
              type="button"
              className="toast-aktion"
              disabled={aktionLaeuft}
              onClick={(e) => { e.stopPropagation(); void aktionAusfuehren(eintrag.aktion!); }}
            >
              {eintrag.aktion.label}
            </button>
          )}
        </div>
      )}
    </div>
  );
}

/**
 * Wartet auf eine Server-Aktion. Reißt die Verbindung ab, wirft sie; ohne das
 * hier ersetzte dann die Fehlerseite das Blatt samt den Eingaben.
 *
 * `pruefen` sagt, wo man nachsieht, wenn ein zweiter Versuch mehr tut als der erste (noch eine Serie, noch eine Mail).
 * Das gilt auch, wenn die Antwort erst zwischen Server und Datenbank verloren geht.
 */
export async function mitAntwort<E extends Ergebnis>(
  aktion: Promise<E>,
  pruefen?: string,
): Promise<E | Ergebnis> {
  const e = await aktion.catch(() => null);
  if (e && !(pruefen && e.meldung === VERBINDUNGSFEHLER_TEXT)) return e;
  return { ok: false, meldung: `Es kam keine Antwort. ${pruefen ?? "Bitte lade die Seite neu und prüfe, ob es gespeichert ist, bevor du es noch einmal versuchst."}` };
}

/**
 * Ob das Blatt noch offen ist, wenn die Antwort kommt. Wer es während des
 * Speicherns schließt, bekommt eine Ablehnung als Toast statt gar nicht.
 */
export function useNochOffen() {
  const offen = useRef(false);
  useEffect(() => {
    offen.current = true;
    return () => { offen.current = false; };
  }, []);
  return offen;
}

/** Die Meldung eines Formulars. Ist es schon weg, wenn die Antwort kommt (Blatt zu), wird sie zum Toast. */
export function useMeldung() {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const offen = useNochOffen();
  return [meldung, (m: Meldung) => (offen.current ? setMeldung(m) : meldungZeigen(m))] as const;
}

/**
 * Die Rückmeldung eines Formulars: Erfolg kommt unten als Toast, ein Fehler
 * bleibt am Formular stehen, dort, wo man ihn beheben kann.
 *
 * Steht das Formular in einem offenen Fenster (dialog), bleibt auch der
 * Erfolg im Fenster: ein modales Fenster liegt über allem, der Toast wäre
 * dahinter nicht zu sehen. Mit `bleibt` steht auch der Erfolg am Formular,
 * für Meldungen, die man lesen muss (neue Mitgliedsnummer, Warnungen).
 *
 * Kommt ein neues Ergebnis, geht der Toast des vorigen. Fremde bleiben, vor
 * allem die mit „Rückgängig“.
 */
export function Rueckmeldung({ meldung, rolle = "status", bleibt = false }: {
  meldung: Meldung | null | undefined;
  rolle?: "status" | "alert";
  bleibt?: boolean;
}) {
  const ort = useRef<HTMLSpanElement>(null);
  const [imFenster, setImFenster] = useState(bleibt);
  const gezeigt = useRef(0);
  const still = !!meldung?.ok && !!(meldung.amKnopf || meldung.danach);
  const grund = useRef("");
  if (meldung && !meldung.danach) grund.current = meldung.ok ? "" : meldung.text;
  useEffect(() => {
    const drin = bleibt || !!ort.current?.closest("dialog[open]");
    setImFenster(drin);
    if (!meldung) return;
    toastWeg(gezeigt.current);
    gezeigt.current = meldung.ok && !drin && !still ? toast(meldung) : 0;
  }, [meldung]);
  // Der Grund des ersten Versuchs geht, sein Platz bleibt bis zum Wechsel: Sonst rutschte der Knopf mit dem Haken weg.
  if (meldung?.danach && grund.current) return <div className="hinweis fehler" style={{ visibility: "hidden" }}>{grund.current}</div>;
  if (!meldung || still) return null;
  if (meldung.ok && !imFenster) return <span ref={ort} hidden />;
  return (
    <div ref={ort as unknown as Ref<HTMLDivElement>} className={`hinweis ${meldung.ok ? "erfolg" : "fehler"} einblenden`} role={rolle}>
      {meldung.text}
    </div>
  );
}
