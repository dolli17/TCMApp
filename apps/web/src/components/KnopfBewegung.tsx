"use client";

import { useEffect } from "react";

/** So lange liegt ein Finger still, bis der Knopf eintaucht: Wer scrollt, ist bis dahin unterwegs. */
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

/** Mit der Breite wird jeder Knopf um dieselben 4 px schmaler. */
const breiteMerken = (k: HTMLElement) => k.style.setProperty("--knopf-breite", String(k.offsetWidth));

/** Nimmt das Abbild weg (es hält die Trefferfläche), sobald der Knopf wieder ruht. */
async function ruhen(k: HTMLElement) {
  while (!k.matches("[data-druck], [data-zeiger]")) {
    const laufend = k.getAnimations().filter((a) => a instanceof CSSTransition && a.playState === "running");
    if (!laufend.length) return void delete k.dataset.abbild;
    await Promise.allSettled(laufend.map((a) => a.finished)); // abgebrochen oder ersetzt: noch einmal nachsehen
  }
}

/**
 * Ein Finger auf einem Knopf, vom Aufsetzen bis zum Ende. `:active` taugt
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
    if (gezeigt) return weg();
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

/** Merkt am Knopf, wo die Maus steht (−1 bis 1). Er läuft ihr in CSS nach. */
function neigen(k: HTMLElement, x: number, y: number) {
  // Gemessen wird von der Ruhelage aus, sonst liefe der Knopf seiner eigenen Bewegung nach.
  const r = k.getBoundingClientRect();
  const jetzt = new DOMMatrix(getComputedStyle(k).transform);
  const seite = (abstand: number, groesse: number) => Math.max(-1, Math.min(1, abstand / (groesse / 2))).toFixed(3);
  k.style.setProperty("--maus-x", seite(x - (r.left + r.width / 2 - jetzt.m41), k.offsetWidth));
  k.style.setProperty("--maus-y", seite(y - (r.top + r.height / 2 - jetzt.m42), k.offsetHeight));
  breiteMerken(k);
}

/**
 * Knöpfe tauchen ein und neigen sich zur Maus (docs/design/bewegung.md,
 * Abschnitt 2). Aussehen und Bewegung stehen in bewegung.css; von hier kommt
 * nur, was CSS nicht weiß: die Breite, der Finger und die Maus. Ein Satz
 * Zuhörer am Dokument reicht für alle Knöpfe.
 */
function zuhoeren(): () => void {
  /** Es gibt höchstens einen laufenden Druck, den des ersten Fingers. */
  let beenden = () => {};
  /** Der Knopf unter der Maus. Sein :hover zählt; das eines Fingers bliebe nach dem Tipp stehen. */
  let knopf: HTMLElement | null = null;
  let bild = 0;

  const wechsel = (neu: HTMLElement | null) => {
    if (knopf === neu) return;
    if (knopf) {
      delete knopf.dataset.zeiger;
      void ruhen(knopf);
    }
    knopf = neu;
    if (knopf) knopf.dataset.abbild = "";
  };
  const darueber = (e: PointerEvent) => {
    wechsel(e.pointerType === "touch" ? null : knopfAn(e.target));
    if (!knopf) return;
    neigen(knopf, e.clientX, e.clientY);
    knopf.dataset.zeiger = e.pointerType === "mouse" ? "maus" : "stift";
  };

  const runter = (e: PointerEvent) => {
    if (e.pointerType !== "touch") {
      beenden();
      darueber(e);
    } else if (e.isPrimary) {
      beenden();
      const k = knopfAn(e.target);
      if (!k || k.matches(":disabled, [aria-disabled=true]")) return;
      breiteMerken(k);
      beenden = finger(k, e);
    }
  };
  const taste = (e: KeyboardEvent) => {
    const k = knopfAn(e.target);
    if (!k) return;
    breiteMerken(k);
    if (e.key !== " " || e.repeat) return;
    k.dataset.abbild = "";
    // Ein Bild später hat der Browser den Knopf losgelassen, und er federt zurück.
    document.addEventListener("keyup", () => requestAnimationFrame(() => ruhen(k)), { capture: true, once: true });
  };
  /** Höchstens einmal je Bild. */
  const wandert = (e: PointerEvent) => {
    cancelAnimationFrame(bild);
    bild = requestAnimationFrame(() => darueber(e));
  };
  /** Auch ohne Mausbewegung: Die Seite scrollt unter ihr weg, oder die Maus verlässt das Fenster. */
  const hinaus = (e: PointerEvent) => {
    if (e.relatedTarget instanceof Node && knopf?.contains(e.relatedTarget)) return;
    cancelAnimationFrame(bild);
    wechsel(null);
  };
  const ende = () => beenden();

  document.addEventListener("pointerdown", runter, true);
  document.addEventListener("keydown", taste, true);
  document.addEventListener("pointermove", wandert, { passive: true });
  document.addEventListener("pointerout", hinaus);
  window.addEventListener("blur", ende);
  return () => {
    beenden();
    cancelAnimationFrame(bild);
    wechsel(null);
    document.removeEventListener("pointerdown", runter, true);
    document.removeEventListener("keydown", taste, true);
    document.removeEventListener("pointermove", wandert);
    document.removeEventListener("pointerout", hinaus);
    window.removeEventListener("blur", ende);
  };
}

export function KnopfBewegung() {
  useEffect(zuhoeren, []);
  return null;
}
