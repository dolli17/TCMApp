"use client";

import { useEffect } from "react";

/** So lange liegt ein Finger (oder Stift) still, bis der Knopf eintaucht: Wer scrollt, ist bis dahin unterwegs. */
const WARTEN_MS = 90;
/** So lange ist ein eingetauchter Knopf mindestens zu sehen, auch nach einem sehr kurzen Tipp. */
const MINDESTENS_MS = 90;
/** Bewegt sich der Finger weiter als das (px), fängt das Warten von vorn an. */
const STILL = 5;
/** So weit (px) darf der Finger neben den Knopf geraten. */
const SPIELRAUM = 8;

/** Der Knopf unter dem Ziel, wenn er in bewegung.css (Abschnitt 1) eintaucht. */
function knopfAn(ziel: EventTarget | null): HTMLElement | null {
  const k = ziel instanceof Element ? ziel.closest<HTMLElement>("button, a") : null;
  return k && getComputedStyle(k).getPropertyValue("--knopf").trim() === "1" ? k : null;
}

const gesperrt = (k: HTMLElement) => k.matches(":disabled, [aria-disabled=true]");

/** Mit der Breite wird jeder Knopf um dieselben 4 px schmaler, mit dem Rahmen steht sein Abbild überall gleich weit über. */
export function massNehmen(k: HTMLElement) {
  k.style.setProperty("--knopf-breite", String(k.offsetWidth));
  k.style.setProperty("--knopf-rahmen", getComputedStyle(k).borderTopWidth);
}

/** Wie der Knopf heißt. Balken und Kapsel (lib/knopf-vorgang.ts) ändern daran nichts. */
const aufschrift = (k: HTMLElement) => k.getAttribute("aria-label") ?? (k.querySelector(".knopf-label") ?? k).textContent;

/** Nimmt das Abbild weg (es hält die Trefferfläche), sobald der Knopf wieder ruht. */
export async function ruhen(k: HTMLElement) {
  while (!k.matches("[data-druck], [data-maus], [data-stand]")) {
    const laufend = k.getAnimations().filter((a) => a instanceof CSSTransition && a.playState === "running");
    if (!laufend.length) return void delete k.dataset.abbild;
    await Promise.allSettled(laufend.map((a) => a.finished)); // abgebrochen oder ersetzt: noch einmal nachsehen
  }
}

let geklickt: Element | null = null;
let fokus: Element | null = null; // beim letzten Klick

/**
 * Hat dieser Knopf ausgelöst, was gerade beginnt? Mehrere Knöpfe teilen sich oft einen
 * Ladezustand. Ist der geklickte schon weg (eine Rückfrage, die sich schließt), gilt jeder.
 */
export const ausgeloest = (k: HTMLElement) => !geklickt?.getClientRects().length || k.contains(geklickt);

/** Der Knopf, der gerade etwas abschickt, auch nach Enter im Feld (das klickt ihn). Nur im Handler selbst fragen. */
export const ausloeser = () => geklickt?.closest("button");

/** Chrome nimmt einem Knopf den Fokus, sobald React ihn sperrt. Hatte er ihn beim Klick, bekommt er ihn zurück. */
export function fokusZurueck(k: HTMLElement) {
  if (fokus === k && document.activeElement === document.body) k.focus({ preventScroll: true });
}

/**
 * Ein Finger oder Stift auf einem Knopf, vom Aufsetzen bis zum Ende. `:active` taugt
 * dafür nicht: Safari auf dem iPhone setzt es sofort und auch beim Scrollen.
 * Deshalb taucht der Knopf erst nach 90 ms ein. Beginnt vorher das Scrollen,
 * war nichts zu sehen; ist der Tipp kürzer, zeigt er sich nach dem Loslassen.
 * Der Klick selbst bleibt der des Browsers. Gibt zurück, wie man abbricht.
 */
function finger(k: HTMLElement, start: PointerEvent): () => void {
  const hoerer = new AbortController();
  let uhr: ReturnType<typeof setTimeout>;
  let bild = 0;
  let ort = { x: start.clientX, y: start.clientY };
  let unten = false, gezeigt = false, losgelassen = false;

  const weg = () => {
    clearTimeout(uhr);
    cancelAnimationFrame(bild);
    hoerer.abort();
    delete k.dataset.druck;
    void ruhen(k);
  };
  const eintauchen = () => {
    unten = true;
    k.dataset.druck = "tief";
    // Ab dem nächsten Bild zählen: Rechnet die Seite nach dem Tipp erst einmal, wäre sonst nichts zu sehen.
    bild = requestAnimationFrame(() => {
      uhr = setTimeout(() => { gezeigt = true; if (losgelassen) weg(); }, MINDESTENS_MS);
    });
  };
  const warten = () => {
    clearTimeout(uhr);
    uhr = setTimeout(eintauchen, WARTEN_MS);
  };
  const auf = (typ: "pointerup" | "pointercancel" | "pointermove", tu: (e: PointerEvent) => void) =>
    document.addEventListener(typ, (e) => { if (e.pointerId === start.pointerId) tu(e); }, { capture: true, signal: hoerer.signal });

  auf("pointerup", () => {
    if (gezeigt || gesperrt(k)) return weg(); // zu sehen war er schon, oder er hat sich inzwischen gesperrt
    losgelassen = true;
    hoerer.abort();
    if (!unten) { clearTimeout(uhr); eintauchen(); }
    k.dataset.druck = "tipp";
  });
  auf("pointercancel", weg);
  auf("pointermove", ({ clientX: x, clientY: y }) => {
    const r = k.getBoundingClientRect();
    if (x < r.left - SPIELRAUM || x > r.right + SPIELRAUM || y < r.top - SPIELRAUM || y > r.bottom + SPIELRAUM) return weg();
    if (!unten && Math.hypot(x - ort.x, y - ort.y) > STILL) { ort = { x, y }; warten(); }
  });

  k.dataset.abbild = "";
  k.dataset.druck = "wartet";
  warten();
  return weg;
}

/** Die Leertaste auf einem Knopf, bis sie hochgeht oder der Knopf den Fokus verliert. Gibt zurück, wie man abbricht. */
function leertaste(k: HTMLElement): () => void {
  const hoerer = new AbortController();
  const weg = () => {
    hoerer.abort();
    delete k.dataset.druck;
    void ruhen(k);
  };
  document.addEventListener("keyup", (e) => { if (e.key === " " || e.code === "Space") weg(); }, { capture: true, signal: hoerer.signal });
  k.addEventListener("blur", weg, { signal: hoerer.signal });
  k.dataset.abbild = "";
  massNehmen(k); // Erst dazwischen messen: Das legt das Abbild in Ruhe an, sonst entstünde es schon in der Endlage.
  k.dataset.druck = "tief";
  return weg;
}

/** Merkt am Knopf, wo die Maus steht (−1 bis 1). Er läuft ihr in CSS nach. */
function neigen(k: HTMLElement, x: number, y: number) {
  // Gemessen wird von der Ruhelage aus, sonst liefe der Knopf seiner eigenen Bewegung nach.
  const r = k.getBoundingClientRect();
  const jetzt = new DOMMatrix(getComputedStyle(k).transform);
  const seite = (abstand: number, groesse: number) => Math.max(-1, Math.min(1, abstand / (groesse / 2))).toFixed(3);
  const waagerecht = seite(x - (r.left + r.width / 2 - jetzt.m41), k.offsetWidth);
  const senkrecht = seite(y - (r.top + r.height / 2 - jetzt.m42), k.offsetHeight);
  massNehmen(k);
  k.style.setProperty("--maus-x", waagerecht);
  k.style.setProperty("--maus-y", senkrecht);
}

/**
 * Knöpfe tauchen ein und neigen sich zur Maus (docs/design/bewegung.md,
 * Abschnitt 2). Aussehen und Bewegung stehen in bewegung.css; von hier kommt
 * nur, was CSS nicht weiß: Breite und Rahmen, Finger, Leertaste und Maus. Ein Satz
 * Zuhörer am Dokument reicht für alle Knöpfe.
 */
function zuhoeren(): () => void {
  /** Es gibt höchstens einen laufenden Druck: der erste Finger oder die Leertaste. */
  let beenden = () => {};
  /** Der Knopf unter der Maus. Sein :hover zählt; das eines Fingers bliebe nach dem Tipp stehen. */
  let knopf: HTMLElement | null = null;
  let bild = 0;

  const wechsel = (neu: HTMLElement | null) => {
    if (knopf === neu) return;
    if (knopf) {
      delete knopf.dataset.maus;
      void ruhen(knopf);
    }
    knopf = neu;
    if (knopf) knopf.dataset.abbild = "";
  };
  const darueber = (e: PointerEvent) => {
    cancelAnimationFrame(bild);
    wechsel(e.pointerType === "mouse" ? knopfAn(e.target) : null);
    if (!knopf) return;
    neigen(knopf, e.clientX, e.clientY);
    knopf.dataset.maus = "";
  };

  const runter = (e: PointerEvent) => {
    if (!e.isPrimary) return;
    beenden();
    darueber(e);
    if (e.pointerType === "mouse" || e.button !== 0) return;
    const k = knopfAn(e.target);
    if (!k || gesperrt(k)) return;
    massNehmen(k);
    beenden = finger(k, e);
  };
  const taste = (e: KeyboardEvent) => {
    if (e.key !== " " || e.repeat) return;
    const k = knopfAn(e.target);
    if (!(k instanceof HTMLButtonElement) || gesperrt(k)) return;
    beenden();
    beenden = leertaste(k);
  };
  /** Höchstens einmal je Bild. */
  const wandert = (e: PointerEvent) => {
    if (e.pointerType !== "mouse") return;
    cancelAnimationFrame(bild);
    bild = requestAnimationFrame(() => darueber(e));
  };
  const ohneMaus = () => {
    cancelAnimationFrame(bild);
    wechsel(null);
  };
  /** Die Maus ist nicht mehr am Knopf, auch wenn nur die Seite sich bewegt hat. */
  const hinaus = (e: PointerEvent) => {
    if (!(e.relatedTarget instanceof Node && knopf?.contains(e.relatedTarget))) ohneMaus();
  };
  const ende = () => {
    beenden();
    ohneMaus();
  };
  /**
   * Heißt der Knopf durch den Klick anders, hat React ihn für einen anderen weiterbenutzt („Zurück“
   * wird „Als bezahlt vermerken“). Den hat niemand gedrückt: Er ruht schon im nächsten Bild.
   */
  const klick = (e: MouseEvent) => {
    geklickt = e.target instanceof Element ? e.target.closest("button, a") ?? e.target : null;
    fokus = document.activeElement;
    const k = knopfAn(e.target);
    if (!k) return;
    const vorher = aufschrift(k);
    requestAnimationFrame(() => {
      if (aufschrift(k) === vorher) return;
      ende();
      massNehmen(k);
      for (const a of k.getAnimations({ subtree: true })) if (a instanceof CSSTransition) a.finish();
    });
  };

  const hoerer = new AbortController();
  const { signal } = hoerer;
  document.addEventListener("pointerdown", runter, { capture: true, signal });
  document.addEventListener("keydown", taste, { capture: true, signal });
  document.addEventListener("click", klick, { capture: true, signal });
  document.addEventListener("pointermove", wandert, { passive: true, signal });
  document.addEventListener("pointerout", hinaus, { signal });
  document.addEventListener("scroll", ohneMaus, { capture: true, passive: true, signal });
  window.addEventListener("blur", ende, { signal });
  return () => {
    hoerer.abort();
    ende();
  };
}

export function KnopfBewegung() {
  useEffect(zuhoeren, []);
  return null;
}
