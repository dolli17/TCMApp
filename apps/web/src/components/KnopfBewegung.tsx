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

/**
 * Knöpfe tauchen ein (docs/design/bewegung.md, Abschnitt 2). Aussehen und
 * Bewegung stehen in bewegung.css; hier kommt nur dazu, was CSS nicht weiß:
 * die Breite, damit jeder Knopf um dieselben 4 px schmaler wird, und der Finger.
 */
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

export function KnopfBewegung() {
  useEffect(druecken, []);
  return null;
}
