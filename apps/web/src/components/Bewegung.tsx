"use client";

import { useEffect, useRef, useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";

/**
 * Bewegung zwischen den Seiten (Board „Animationen“, Paket 2). Hängt einmal
 * im Root-Layout und zeichnet nur den Ladebalken.
 *
 * - Ladebalken: ein dünner blauer Balken oben läuft los, sobald man auf
 *   einen Link zu einer anderen Seite klickt, und füllt sich, wenn sie da
 *   ist. Ohne loading.tsx (die löste eine Flut an Vorab-Ladungen aus) ist
 *   das die sofortige Rückmeldung: es tut sich was.
 * - Einblenden: der Inhalt der neuen Seite gleitet in 200 ms von 4 px unten
 *   herauf. Seitenleiste und Kopf bleiben stehen.
 * - Reiter: bei Reitern und Segmenten gleitet die Markierung zum neuen
 *   Eintrag, statt umzuspringen.
 *
 * - Knöpfe mit `data-laden` zeigen den Kreisel, solange ihre Aktion läuft.
 *
 * Wer „Bewegung reduzieren“ eingestellt hat, bekommt nur das Überblenden.
 */

const EASE = "cubic-bezier(.2, .8, .2, 1)";
const REITER = ".reiter, .segtoggle, .verlauf-reiter, .serien-reiter, .va-arten, .einstellungen-nav, .profil-nav";

function wenigBewegung() {
  return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

// --- Ladebalken: Start von außen, etwa nach router.push -------------------
const starter = new Set<() => void>();
/** Lässt den Ladebalken loslaufen, wenn eine Seite per Code gewechselt wird. */
export function ladebalkenStarten() {
  starter.forEach((s) => s());
}

function zielIstAndereSeite(a: HTMLAnchorElement, e: MouseEvent): boolean {
  // Kein defaultPrevented: Next.js' Link verhindert den Standard selbst und
  // navigiert dann; wir hören in der Capture-Phase davor.
  if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return false;
  if (a.target && a.target !== "_self") return false;
  if (a.hasAttribute("download")) return false;
  const href = a.getAttribute("href");
  if (!href || href.startsWith("#") || href.startsWith("mailto:") || href.startsWith("tel:")) return false;
  const ziel = new URL(a.href, location.href);
  if (ziel.origin !== location.origin) return false;
  return ziel.pathname !== location.pathname || ziel.search !== location.search;
}

function Ladebalken() {
  const pfad = usePathname();
  const suche = useSearchParams();
  const [stand, setStand] = useState<"aus" | "laeuft" | "fertig">("aus");
  const sicherung = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const ausblenden = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);

  useEffect(() => {
    const starten = () => {
      clearTimeout(ausblenden.current);
      setStand("laeuft");
      // Bleibt die Seite aus (gleiche Adresse, Abbruch), nicht ewig laufen lassen.
      clearTimeout(sicherung.current);
      sicherung.current = setTimeout(() => setStand("fertig"), 10_000);
    };
    const klick = (e: MouseEvent) => {
      const a = (e.target as Element | null)?.closest?.("a[href]") as HTMLAnchorElement | null;
      if (a && zielIstAndereSeite(a, e)) starten();
    };
    starter.add(starten);
    document.addEventListener("click", klick, true);
    return () => { starter.delete(starten); document.removeEventListener("click", klick, true); };
  }, []);

  // Die neue Seite ist da: Balken füllen und ausblenden.
  useEffect(() => {
    clearTimeout(sicherung.current);
    setStand((s) => (s === "laeuft" ? "fertig" : s));
  }, [pfad, suche]);

  useEffect(() => {
    if (stand !== "fertig") return;
    ausblenden.current = setTimeout(() => setStand("aus"), 400);
    return () => clearTimeout(ausblenden.current);
  }, [stand]);

  return <div className="ladebalken" data-stand={stand} aria-hidden="true" />;
}

// --- Einblenden der neuen Seite ------------------------------------------
function SeitenEinblendung() {
  const pfad = usePathname();
  const erster = useRef(true);

  useEffect(() => {
    if (erster.current) { erster.current = false; return; }
    const main = document.getElementById("inhalt");
    if (!main) return;
    const wenig = wenigBewegung();
    for (const kind of Array.from(main.children) as HTMLElement[]) {
      // Feste Leisten (Buchen, Eintragen, Toast) nicht mitbewegen
      const lage = getComputedStyle(kind).position;
      if (lage === "fixed" || lage === "sticky") continue;
      kind.animate(
        wenig
          ? [{ opacity: 0 }, { opacity: 1 }]
          : [{ opacity: 0, transform: "translateY(4px)" }, { opacity: 1, transform: "none" }],
        { duration: wenig ? 120 : 200, easing: EASE },
      );
    }
  }, [pfad]);

  return null;
}

// --- Reiter: die Markierung gleitet --------------------------------------
interface Lage { left: number; top: number; width: number; height: number }

function schluessel(c: Element) {
  return `${c.className}|${c.getAttribute("aria-label") ?? ""}`;
}
function lageIn(el: Element, c: Element): Lage {
  const r = el.getBoundingClientRect();
  const b = c.getBoundingClientRect();
  // Bezug ist die Innenkante (padding box), an der absolute Kinder sitzen
  return { left: r.left - b.left - c.clientLeft + c.scrollLeft, top: r.top - b.top - c.clientTop + c.scrollTop, width: r.width, height: r.height };
}
function aktivIn(c: Element) {
  return c.querySelector<HTMLElement>(':scope > [aria-current="page"], :scope > * > [aria-current="page"]');
}

/** Was die Markierung des aktiven Eintrags ist: Fläche oder Strich unten. */
function markierung(el: HTMLElement, lage: Lage): { lage: Lage; farbe: string; radius: string } | null {
  const s = getComputedStyle(el);
  const transparent = (f: string) => f === "transparent" || /rgba\(.*,\s*0\)$/.test(f);
  if (!transparent(s.backgroundColor)) return { lage, farbe: s.backgroundColor, radius: s.borderRadius };
  const strich = parseFloat(s.borderBottomWidth);
  if (strich > 0 && !transparent(s.borderBottomColor)) {
    return { lage: { ...lage, top: lage.top + lage.height - strich, height: strich }, farbe: s.borderBottomColor, radius: "0" };
  }
  return null;
}

function ReiterGleiten() {
  useEffect(() => {
    const offen = new Map<string, { lage: Lage; zeit: number }>();

    const klick = (e: MouseEvent) => {
      const ziel = (e.target as Element | null)?.closest?.("a, button");
      const c = ziel?.closest(REITER);
      if (!c || !ziel || ziel.getAttribute("aria-current") === "page") return;
      const alt = aktivIn(c);
      if (alt) offen.set(schluessel(c), { lage: lageIn(alt, c), zeit: Date.now() });
    };

    let geplant = 0;
    const pruefen = () => {
      geplant = 0;
      if (offen.size === 0 || wenigBewegung()) { offen.clear(); return; }
      for (const c of Array.from(document.querySelectorAll<HTMLElement>(REITER))) {
        const k = schluessel(c);
        const alt = offen.get(k);
        if (!alt) continue;
        const neu = aktivIn(c);
        if (!neu) continue;
        offen.delete(k);
        const neuLage = lageIn(neu, c);
        if (Math.abs(neuLage.left - alt.lage.left) < 1 && Math.abs(neuLage.top - alt.lage.top) < 1) continue;
        const m = markierung(neu, neuLage);
        const v = m && markierung(neu, alt.lage);
        if (!m || !v) continue;
        const geist = document.createElement("span");
        geist.className = "reiter-geist";
        Object.assign(geist.style, { background: m.farbe, borderRadius: m.radius });
        c.classList.add("reiter-gleitet");
        c.prepend(geist);
        const px = (l: Lage) => ({ left: `${l.left}px`, top: `${l.top}px`, width: `${l.width}px`, height: `${l.height}px` });
        geist.animate([px(v.lage), px(m.lage)], { duration: 260, easing: EASE, fill: "forwards" }).finished
          .catch(() => {})
          .finally(() => { geist.remove(); c.classList.remove("reiter-gleitet"); });
      }
      // Was nach 5 s nicht angekommen ist, verfällt
      const jetzt = Date.now();
      offen.forEach((w, k) => { if (jetzt - w.zeit > 5000) offen.delete(k); });
    };

    const beobachter = new MutationObserver(() => {
      if (offen.size && !geplant) geplant = requestAnimationFrame(pruefen);
    });
    beobachter.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ["aria-current"] });
    document.addEventListener("click", klick, true);
    return () => {
      beobachter.disconnect();
      document.removeEventListener("click", klick, true);
      if (geplant) cancelAnimationFrame(geplant);
    };
  }, []);
  return null;
}

// --- Kreisel in Knöpfen mit data-laden ----------------------------------
/**
 * Ein Knopf mit `data-laden`, der sich direkt nach dem Klick sperrt, wartet
 * auf seine Aktion: er bekommt `data-laedt` und `aria-busy`, die CSS zeigt
 * den Kreisel statt der Beschriftung. Wird er wieder frei, endet das. So
 * zeigt nur der gedrückte Knopf den Kreisel, auch wenn sich mehrere Knöpfe
 * denselben Ladezustand teilen. Knöpfe mit KnopfInhalt regeln das selbst.
 */
function KnopfLaden() {
  useEffect(() => {
    let zuletzt: { knopf: HTMLButtonElement; zeit: number } | null = null;
    const merken = (knopf: HTMLButtonElement | null | undefined) => {
      if (knopf?.hasAttribute("data-laden") && !knopf.disabled && !knopf.querySelector(".knopf-inhalt")) {
        zuletzt = { knopf, zeit: Date.now() };
      }
    };
    const klick = (e: MouseEvent) => merken((e.target as Element | null)?.closest?.("button"));
    const absenden = (e: SubmitEvent) => merken(e.submitter as HTMLButtonElement | null);
    const beobachter = new MutationObserver((eintraege) => {
      for (const m of eintraege) {
        const k = m.target as HTMLButtonElement;
        if (k.tagName !== "BUTTON") continue;
        if (k.disabled && zuletzt?.knopf === k && Date.now() - zuletzt.zeit < 1500) {
          k.setAttribute("data-laedt", "");
          k.setAttribute("aria-busy", "true");
          zuletzt = null;
        } else if (!k.disabled && k.hasAttribute("data-laedt")) {
          k.removeAttribute("data-laedt");
          k.removeAttribute("aria-busy");
        }
      }
    });
    beobachter.observe(document.body, { subtree: true, attributes: true, attributeFilter: ["disabled"] });
    document.addEventListener("click", klick, true);
    document.addEventListener("submit", absenden, true);
    return () => {
      beobachter.disconnect();
      document.removeEventListener("click", klick, true);
      document.removeEventListener("submit", absenden, true);
    };
  }, []);
  return null;
}

export function Bewegung() {
  return (
    <>
      <Ladebalken />
      <SeitenEinblendung />
      <ReiterGleiten />
      <KnopfLaden />
    </>
  );
}
