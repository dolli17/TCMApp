"use client";

import { useEffect, useRef, useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";
import { KnopfBewegung } from "./KnopfBewegung";
// Damit jede Seite `neuLaden` kennt. Wo Next eine Aktion erst weiterreichen muss, bringt sie keinen neuen Stand mit.
import "@/lib/finanzen";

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
const REITER = ".segtoggle, .verlauf-reiter, .serien-reiter, .va-arten, .einstellungen-nav, .profil-nav";

function wenigBewegung() {
  return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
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
    document.addEventListener("click", klick, true);
    return () => document.removeEventListener("click", klick, true);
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

/* ---------------------------------------------------------------------------
   Paket 3: Zeilen, die nach einer Aktion dazukommen oder verschwinden
   --------------------------------------------------------------------------- */

const ZEILE = "li, tr, .verlauf-notiz";
/** Listen, die sich beim Tippen oder Blättern ändern, nicht durch eine Aktion. */
const OHNE_ZEILEN = ".trefferliste, .toast-ort, .plan-raster, .tagesleiste, [role=listbox], details, nav, .zeile-geist, .blatt-geist, .gebucht";
const AKTION_MS = 6000;

/**
 * Nach einer Aktion (Klick, Absenden): eine neue Zeile leuchtet kurz auf,
 * eine entfernte klappt zu, statt schlagartig zu verschwinden. Ändert sich
 * die Adresse (Seite, Filter), passiert nichts; ebenso, wenn mehr als zwei
 * Zeilen auf einmal kommen oder gehen – dann ist es ein Neuaufbau.
 */
function ListenBewegung() {
  useEffect(() => {
    if (wenigBewegung()) return;
    let aktion = 0;
    let adresse = location.href;
    const merken = () => { aktion = Date.now(); };
    const taste = (e: KeyboardEvent) => { if (e.key === "Enter" || e.key === " ") merken(); };
    document.addEventListener("pointerdown", merken, true);
    document.addEventListener("submit", merken, true);
    document.addEventListener("keydown", taste, true);

    const leuchten = (el: HTMLElement) => {
      el.classList.add("neu-leuchten");
      el.addEventListener("animationend", () => el.classList.remove("neu-leuchten"), { once: true });
    };
    const zuklappen = (alt: HTMLElement, eltern: Element, danach: Node | null) => {
      if (!eltern.isConnected) return;
      const geist = alt.cloneNode(true) as HTMLElement;
      geist.classList.remove("neu-leuchten");
      geist.classList.add("zeile-geist");
      geist.setAttribute("aria-hidden", "true");
      geist.inert = true;
      geist.removeAttribute("id");
      geist.querySelectorAll("[id]").forEach((e) => e.removeAttribute("id"));
      eltern.insertBefore(geist, danach && danach.parentNode === eltern ? danach : null);
      const h = geist.offsetHeight;
      if (!h) { geist.remove(); return; }
      const a = geist.animate(
        [
          { height: `${h}px`, opacity: 1 },
          { height: "0px", opacity: 0, paddingTop: "0px", paddingBottom: "0px", marginTop: "0px", marginBottom: "0px", borderWidth: "0px" },
        ],
        // Ohne `forwards` wäre die Zeile bis zu `onfinish` noch einmal ganz da: Alles darunter rutschte weg, und ein Klick ginge daneben.
        { duration: 220, easing: EASE, fill: "forwards" },
      );
      a.onfinish = a.oncancel = () => geist.remove();
    };

    const mo = new MutationObserver((eintraege) => {
      if (location.href !== adresse) { adresse = location.href; return; }
      if (Date.now() - aktion > AKTION_MS) return;
      const neu: HTMLElement[] = [];
      const weg: { el: HTMLElement; eltern: Element; danach: Node | null }[] = [];
      for (const e of eintraege) {
        const eltern = e.target;
        if (!(eltern instanceof Element) || !eltern.closest("main, dialog") || eltern.closest(OHNE_ZEILEN)) continue;
        e.addedNodes.forEach((n) => {
          if (!(n instanceof HTMLElement)) return;
          // Nach „Erneut versuchen“ kommt nur der fehlende Abschnitt hinzu.
          if (n.matches(".home-abschnitt") && !wenigBewegung()) {
            n.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 180, easing: "ease-out" });
          }
          if (n.matches(ZEILE) && !n.classList.contains("zeile-geist")) neu.push(n);
        });
        e.removedNodes.forEach((n) => {
          if (!(n instanceof HTMLLIElement) || n.classList.contains("zeile-geist")) return;
          // Gäste sehen alle gleich aus: Zuklappen darf die letzte Zeile, dann liegt unter dem Zeiger sofort der nächste.
          weg.push({ el: n, eltern, danach: n.matches(".gast") ? null : e.nextSibling });
        });
      }
      if (neu.length > 0 && neu.length <= 2 && weg.length === 0) neu.forEach(leuchten);
      if (weg.length > 0 && weg.length <= 2 && neu.length === 0) weg.forEach((w) => zuklappen(w.el, w.eltern, w.danach));
    });
    mo.observe(document.body, { childList: true, subtree: true });
    return () => {
      mo.disconnect();
      document.removeEventListener("pointerdown", merken, true);
      document.removeEventListener("submit", merken, true);
      document.removeEventListener("keydown", taste, true);
    };
  }, []);
  return null;
}

/**
 * Blätter und Fenster gleiten beim Schließen hinaus, statt zu verschwinden.
 * Viele Fenster nimmt React einfach aus dem DOM; deshalb merkt sich das hier
 * bei jedem Klick und jeder Taste Lage und Aussehen der offenen Fenster und
 * lässt beim Schließen ein Abbild an derselben Stelle hinausgleiten: am
 * Telefon nach unten, sonst blendet es aus.
 */
function BlattGeist() {
  useEffect(() => {
    if (wenigBewegung()) return;
    type Lage = { rect: DOMRect; modal: boolean; scroll: number; stil: string };
    const lagen = new WeakMap<HTMLDialogElement, Lage>();
    const zuletzt = new WeakMap<HTMLDialogElement, number>();
    const merken = () => {
      document.querySelectorAll<HTMLDialogElement>("dialog[open]").forEach((d) => {
        const cs = getComputedStyle(d);
        lagen.set(d, {
          rect: d.getBoundingClientRect(),
          modal: d.matches(":modal"),
          scroll: d.scrollTop,
          stil: `padding:${cs.padding};border-radius:${cs.borderRadius};background:${cs.backgroundColor};`
            + `box-shadow:${cs.boxShadow};border:${cs.border};color:${cs.color};`,
        });
      });
    };
    const geist = (d: HTMLDialogElement) => {
      const l = lagen.get(d);
      if (!l || l.rect.width === 0 || Date.now() - (zuletzt.get(d) ?? 0) < 600) return;
      zuletzt.set(d, Date.now());
      const r = l.rect;
      const g = document.createElement("div");
      g.className = `${d.className} blatt-geist`;
      g.setAttribute("aria-hidden", "true");
      g.inert = true;
      d.childNodes.forEach((c) => g.appendChild(c.cloneNode(true)));
      // Eine Auswahl spränge im Abbild auf den ersten Eintrag: cloneNode nimmt nur bei Eingaben den Wert mit.
      const auswahlen = d.querySelectorAll("select");
      g.querySelectorAll("select").forEach((s, i) => { s.selectedIndex = auswahlen[i]!.selectedIndex; });
      g.querySelectorAll("[id]").forEach((e) => e.removeAttribute("id"));
      g.querySelectorAll("dialog").forEach((e) => e.remove());
      g.style.cssText = `${l.stil}left:${r.left}px;top:${r.top}px;width:${r.width}px;height:${r.height}px;max-height:none;`;
      let grund: HTMLDivElement | null = null;
      if (l.modal) {
        grund = document.createElement("div");
        grund.className = "blatt-geist-grund";
        document.body.appendChild(grund);
      }
      document.body.appendChild(g);
      g.scrollTop = l.scroll;
      const unten = r.bottom >= innerHeight - 2 && r.width >= innerWidth - 2;
      const dauer = unten ? 240 : 160;
      const a = g.animate(
        unten
          ? [{ transform: "none" }, { transform: "translateY(100%)" }]
          : [{ opacity: 1, transform: "none" }, { opacity: 0, transform: "translateY(6px) scale(.97)" }],
        { duration: dauer, easing: unten ? "cubic-bezier(.4, 0, 1, 1)" : "ease-in" },
      );
      grund?.animate([{ opacity: 1 }, { opacity: 0 }], { duration: dauer, easing: "ease-in" });
      a.onfinish = a.oncancel = () => { g.remove(); grund?.remove(); };
      d.querySelectorAll<HTMLDialogElement>("dialog[open]").forEach(geist); // die Rückfrage darüber, von ihrem eigenen Platz
    };
    const zu = (e: Event) => { if (e.target instanceof HTMLDialogElement) geist(e.target); };
    const mo = new MutationObserver((eintraege) => {
      for (const e of eintraege) {
        e.removedNodes.forEach((n) => {
          if (!(n instanceof Element)) return;
          const ds = n.matches("dialog[open]") ? [n] : [...n.querySelectorAll("dialog[open]")];
          ds.forEach((d) => geist(d as HTMLDialogElement));
        });
      }
    });
    document.addEventListener("pointerdown", merken, true);
    document.addEventListener("keydown", merken, true);
    document.addEventListener("close", zu, true);
    mo.observe(document.body, { childList: true, subtree: true });
    return () => {
      mo.disconnect();
      document.removeEventListener("pointerdown", merken, true);
      document.removeEventListener("keydown", merken, true);
      document.removeEventListener("close", zu, true);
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
      <KnopfBewegung />
      <KnopfLaden />
      <ListenBewegung />
      <BlattGeist />
    </>
  );
}
