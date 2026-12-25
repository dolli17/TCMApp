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

const stellschraube = (el: Element, name: string) => getComputedStyle(el).getPropertyValue(name).trim();

/** Der Knopf unter dem Ziel, wenn er in bewegung.css (Abschnitt 1) eintaucht. */
function knopfAn(ziel: EventTarget | null): HTMLElement | null {
  const k = ziel instanceof Element ? ziel.closest<HTMLElement>("button, a") : null;
  return k && stellschraube(k, "--knopf") === "1" ? k : null;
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
  let seit = 0;
  let ort = { x: start.clientX, y: start.clientY };

  const weg = () => {
    clearTimeout(uhr);
    hoerer.abort();
    delete k.dataset.druck;
  };
  const warten = () => {
    clearTimeout(uhr);
    uhr = setTimeout(() => { k.dataset.druck = "tief"; seit = performance.now(); }, WARTEN_MS);
  };
  const auf = (typ: "pointerup" | "pointercancel" | "pointermove", tu: (e: PointerEvent) => void) =>
    document.addEventListener(typ, (e) => { if (e.pointerId === start.pointerId) tu(e); }, { capture: true, signal: hoerer.signal });

  auf("pointerup", () => {
    const rest = seit ? MINDESTENS_MS - (performance.now() - seit) : MINDESTENS_MS;
    if (rest <= 0) return weg();
    hoerer.abort();
    clearTimeout(uhr);
    k.dataset.druck = "tipp";
    uhr = setTimeout(weg, rest);
  });
  auf("pointercancel", weg);
  auf("pointermove", ({ clientX: x, clientY: y }) => {
    const r = k.getBoundingClientRect();
    if (x < r.left - SPIELRAUM || x > r.right + SPIELRAUM || y < r.top - SPIELRAUM || y > r.bottom + SPIELRAUM) return weg();
    if (!seit && Math.hypot(x - ort.x, y - ort.y) > STILL) { ort = { x, y }; warten(); }
  });

  k.dataset.druck = "wartet";
  warten();
  return weg;
}

/** Drücken: die Breite, damit jeder Knopf um dieselben 4 px schmaler wird, und der Finger. */
function druecken(): () => void {
  /** Es gibt höchstens einen laufenden Druck, den des ersten Fingers. */
  let beenden = () => {};
  const ende = () => beenden();

  const runter = (e: PointerEvent | KeyboardEvent) => {
    const mitFinger = "pointerType" in e && e.pointerType === "touch";
    if (mitFinger && !e.isPrimary) return;
    if (mitFinger) beenden();
    const k = knopfAn(e.target);
    if (!k) return;
    k.style.setProperty("--knopf-breite", String(k.offsetWidth));
    if (mitFinger && !k.matches(":disabled, [aria-disabled=true]")) beenden = finger(k, e);
  };
  document.addEventListener("pointerdown", runter, true);
  document.addEventListener("keydown", runter, true);
  window.addEventListener("blur", ende);
  return () => {
    beenden();
    document.removeEventListener("pointerdown", runter, true);
    document.removeEventListener("keydown", runter, true);
    window.removeEventListener("blur", ende);
  };
}

/**
 * Neigen: ein Zuhörer für alle Knöpfe, höchstens eine Messung je Bild. Er
 * sagt nur dem Knopf unter der Maus, wo sie steht; das Nachlaufen und den Weg
 * zurück macht CSS. Verlässt die Maus den Knopf oder sperrt er sich, gilt die
 * Regel dort von selbst nicht mehr.
 */
function neigen(): () => void {
  let knopf: HTMLElement | null = null;
  let bild = 0;

  const wechsel = (neu: HTMLElement | null) => {
    if (knopf && knopf !== neu) delete knopf.dataset.maus;
    knopf = neu;
  };
  const messen = ({ pointerType, target, clientX, clientY }: PointerEvent) => {
    const k = pointerType === "mouse" ? knopfAn(target) : null;
    wechsel(k && stellschraube(k, "--knopf-neigung") === "1" ? k : null);
    if (!knopf) return;
    // Gemessen wird von der Ruhelage aus, sonst liefe der Knopf seiner eigenen Bewegung nach.
    const r = knopf.getBoundingClientRect();
    const jetzt = new DOMMatrix(getComputedStyle(knopf).transform);
    const seite = (abstand: number, groesse: number) => Math.max(-1, Math.min(1, abstand / (groesse / 2))).toFixed(3);
    knopf.style.setProperty("--knopf-breite", String(knopf.offsetWidth));
    knopf.style.setProperty("--maus-x", seite(clientX - (r.left + r.width / 2 - jetzt.m41), knopf.offsetWidth));
    knopf.style.setProperty("--maus-y", seite(clientY - (r.top + r.height / 2 - jetzt.m42), knopf.offsetHeight));
    knopf.dataset.maus = "";
  };
  const wandert = (e: PointerEvent) => {
    cancelAnimationFrame(bild);
    bild = requestAnimationFrame(() => messen(e));
  };
  const hinaus = (e: PointerEvent) => { if (!e.relatedTarget) wechsel(null); };

  document.addEventListener("pointermove", wandert, { passive: true });
  document.addEventListener("pointerout", hinaus);
  return () => {
    cancelAnimationFrame(bild);
    wechsel(null);
    document.removeEventListener("pointermove", wandert);
    document.removeEventListener("pointerout", hinaus);
  };
}

/**
 * Knöpfe tauchen ein und neigen sich zur Maus (docs/design/bewegung.md,
 * Abschnitt 2). Aussehen und Bewegung stehen in bewegung.css; von hier kommt
 * nur, was CSS nicht weiß.
 */
export function KnopfBewegung() {
  useEffect(druecken, []);
  useEffect(neigen, []);
  return null;
}
