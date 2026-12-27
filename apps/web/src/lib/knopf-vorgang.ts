import { fokusZurueck, massNehmen, ruhen } from "@/components/KnopfBewegung";

/**
 * Ein Knopf vom Klick bis zum Ergebnis (docs/design/bewegung.md, Abschnitt 3)
 *
 * KnopfInhalt meldet Beginn und Ergebnis; hier steht, was man davon sieht und
 * hört. Der Knopf selbst behält Platz, Trefferfläche, Namen und Fokus. Nur eine
 * Schicht darin (.knopf-form, bewegung.css Abschnitt 2) füllt sich und zieht sich
 * zusammen. Es gibt sie nur, solange etwas läuft.
 */

/** Erst ab hier ist der Balken zu sehen und wird das Laden angesagt. */
const BALKEN_AB = 300;
/** So lange steht das Ergebnis, bevor der Knopf zurückgeht. */
const STEHT = 1500;
/** So lange dauert der rote Kreis; danach klappt der Grund auf (KnopfMitGrund). */
export const KREIS_ROT = 220;

export const WEICH = "cubic-bezier(.2, .8, .2, 1)";
export const SCHWUNG = "cubic-bezier(.65, 0, .25, 1)";
const FEDER = "cubic-bezier(.32, 1.68, .1, .9)";

export const wenigBewegung = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
const kontrastmodus = () => matchMedia("(forced-colors: active)").matches; // dort gibt es keine Flächen, die sich verwandeln
/** Weder Kreis noch Aufklappen, nur 120 ms Überblenden. */
export const nurBlenden = () => kontrastmodus() || wenigBewegung();

/** Schnell voran, dann immer langsamer: Wie lange es dauert, weiß niemand. */
const anteil = (sekunden: number) => 0.04 + 0.88 * (1 - Math.exp(-sekunden / 1.4));
const SCHRITTE = Array.from({ length: 41 }, (_, i) => anteil(i / 4));

const zeichen = (pfad: string, breite: number) =>
  `<svg viewBox="0 0 24 24"><path d="${pfad}" pathLength="1" fill="none" stroke="currentColor" stroke-width="${breite}" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
const HAKEN = zeichen("M5 12.5l4.5 4.5L19 7.5", 2.8);
const RUF = zeichen("M12 5v9M12 18.8v.2", 3);

function neu(klasse: string, html = "") {
  const el = document.createElement("span");
  el.className = klasse;
  el.setAttribute("aria-hidden", "true");
  el.innerHTML = html;
  return el;
}

/**
 * Eine höfliche Ansage. Der Ort muss vor dem Text da sein und im offenen
 * Dialog liegen, denn alles dahinter ist für Screenreader stumm. Er steht
 * vorn, damit `:last-child` im Dialog dasselbe trifft wie ohne ihn.
 */
export function ansageOrt(k: HTMLElement) {
  const wo = k.closest("dialog") ?? document.body;
  let ort = wo.querySelector<HTMLElement>(":scope > [data-ansage]");
  if (!ort) {
    ort = document.createElement("div");
    ort.className = "sr-only";
    ort.dataset.ansage = "";
    ort.setAttribute("aria-live", "polite");
    wo.prepend(ort);
  }
  return ort;
}

/** Ist die Mitte im Bild, und liegt nichts darüber (feste Leiste, Dialog)? */
function zuSehen(k: HTMLElement) {
  const r = k.getBoundingClientRect();
  return k.contains(document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2));
}

/**
 * Sperrt gegen den zweiten Klick und gegen Enter im Feld (das klickt den Knopf).
 * `disabled` täte das auch, nähme dem Knopf aber den Fokus; `statt` nimmt es deshalb
 * weg, solange React es gesetzt hält. Gibt zurück, wie man öffnet: Danach steht alles
 * wieder so, wie React es kennt.
 */
function sperren(k: HTMLButtonElement, statt = false) {
  const aria = k.getAttribute("aria-disabled"), disabled = statt && k.disabled;
  const halt = (e: Event) => { e.preventDefault(); e.stopImmediatePropagation(); };
  k.addEventListener("click", halt, true);
  k.setAttribute("aria-disabled", "true");
  if (disabled) {
    k.disabled = false;
    fokusZurueck(k);
  }
  return () => {
    k.removeEventListener("click", halt, true);
    if (aria === null) k.removeAttribute("aria-disabled");
    else k.setAttribute("aria-disabled", aria);
    if (disabled) k.disabled = true;
  };
}

export type KnopfVorgang = ReturnType<typeof knopfVorgang>;

/** Beginnt einen Vorgang: Der Knopf bleibt unten, ist gesperrt und füllt sich ab 300 ms. */
export function knopfVorgang(k: HTMLButtonElement, ladetext: string) {
  const kontrast = kontrastmodus(), still = nurBlenden();
  const uhren: ReturnType<typeof setTimeout>[] = [];
  const bewegungen: Animation[] = [];
  const schichten: Element[] = [];
  const nach = (ms: number, tu: () => void) => void uhren.push(setTimeout(tu, ms));
  const bewege = (el: Element, bilder: Keyframe[] | PropertyIndexedKeyframes, dauer: number, warten = 0, kurve = WEICH) => {
    const a = el.animate(bilder, { duration: dauer, delay: warten, easing: kurve, fill: "forwards" });
    bewegungen.push(a);
    return a;
  };
  /** Wie `bewege`, gilt aber schon vor dem ersten Bild: Bis dahin ist von `el` nichts zu sehen. */
  const zeige = (el: Element, bilder: PropertyIndexedKeyframes, dauer: number, warten: number) => {
    const a = bewege(el, bilder, dauer, warten);
    a.effect!.updateTiming({ fill: "both" });
    return a;
  };
  const dazu = (el: HTMLElement, wo: Element = k) => {
    wo.append(el);
    schichten.push(el);
    return el;
  };

  const seit = performance.now();
  const entsperren = sperren(k, true);
  /** „voll“ (gefüllter Knopf), „getoent“ oder leer: Text- und Symbolknöpfe behalten den Kreisel. */
  const art = getComputedStyle(k).getPropertyValue("--knopf-balken").trim();
  k.dataset.abbild = "";
  massNehmen(k);
  k.dataset.stand = art ? "laedt" : "kreisel";

  const label = k.querySelector<HTMLElement>(".knopf-label")!;
  const alt = label.cloneNode(true) as HTMLElement;
  const form = dazu(neu(art ? "knopf-form" : "knopf-kreisel"));
  const balken = neu("knopf-balken");
  if (art) dazu(balken, form);
  if (art === "voll" && !kontrast) balken.classList.add("dunkel");
  /** Im gefüllten Knopf weicht ein dunkler Grund nach rechts, im getönten kommt die Füllung von links. */
  const stelle = (a: number) => `${(balken.classList.contains("dunkel") ? a : a - 1) * 100}%`;
  const fuellt = bewege(balken, { translate: SCHRITTE.map(stelle) }, 10_000, BALKEN_AB, "linear");
  bewege(balken, { opacity: [0, 1] }, 120, BALKEN_AB);

  const ort = ansageOrt(k);
  let gesagt: Text | undefined;
  const sage = (text: string) => ort.replaceChildren(gesagt = document.createTextNode(text));
  /** Nur die eigene Ansage: Am selben Ort kann inzwischen die eines anderen Knopfs stehen. */
  const verstumme = () => gesagt?.remove();
  nach(BALKEN_AB, () => sage(ladetext));

  let oeffnen = () => {};
  let verdeckt: Animation | undefined;
  /** Grund und Rand des Knopfs. Ab jetzt zeichnet sie die Schicht, der Knopf selbst ist durchsichtig. */
  function flaeche() {
    verdeckt?.cancel();
    const s = getComputedStyle(k);
    const bild = { backgroundColor: s.backgroundColor, boxShadow: `inset 0 0 0 ${s.borderTopWidth} ${s.borderTopColor}` };
    const leer = "transparent";
    verdeckt = k.animate({ backgroundColor: [leer, leer], borderColor: [leer, leer], boxShadow: ["none", "none"] }, { duration: 1, fill: "forwards" });
    return bild;
  }
  const farbe = (name: string) => ({ backgroundColor: `var(${name})`, boxShadow: "inset 0 0 0 0 transparent" });

  /** Alles weg, der Knopf ist wieder er selbst. */
  function ende() {
    uhren.splice(0).forEach(clearTimeout);
    bewegungen.splice(0).forEach((a) => a.cancel());
    verdeckt?.cancel();
    schichten.splice(0).forEach((el) => el.remove());
    oeffnen();
    oeffnen = () => {};
    k.removeEventListener("click", ende, true);
    removeEventListener("resize", neueBreite);
    delete k.dataset.stand;
    verstumme();
    void ruhen(k);
  }
  const b = () => k.offsetWidth, h = () => k.offsetHeight;
  let breite = 0;
  let gedreht = ende;
  function neueBreite() { if (b() !== breite) gedreht(); }
  /** Die Schicht `w` breit, in der Mitte des Knopfs. */
  const mass = (w: number) => {
    const rand = parseFloat(getComputedStyle(k).borderTopWidth);
    return { inset: `${-rand}px ${(b() - w) / 2 - rand}px` };
  };

  /** Beschriftung raus. Heißt der Knopf inzwischen anders, geht die alte und nicht die neue. */
  function wortRaus(dauer = 80) {
    if (label.textContent !== alt.textContent) {
      const geist = dazu(neu("knopf-ergebnis"));
      geist.append(alt);
      bewege(geist, { opacity: [1, 0] }, dauer);
      bewege(label, { opacity: [0, 0] }, 0);
    } else bewege(label, { opacity: [1, 0] }, dauer);
  }

  return {
    entsperren,
    ende,

    /**
     * Kreis mit Haken, dann Kapsel mit kurzem Text, dann zurück. Gesperrt, bis die Kapsel steht.
     * `gesehen` kommt einmal, sobald der Haken gezeichnet ist. War der Knopf dann oder schon am
     * Anfang nicht zu sehen, geht er still zurück. Nach `ende` kommt es nicht mehr.
     */
    erfolg(text: string, gesehen: (ja: boolean) => void) {
      if (!art || !zuSehen(k)) { // ohne Fläche keine Kapsel
        ende();
        return gesehen(false);
      }
      let offen = true;
      /** Kommt vom Ende der Animation, nicht von der Uhr: Stockt der Rechner, sähe den Haken sonst niemand. Sagt, ob es weitergeht. */
      const hakenSteht = () => {
        if (!offen) return true;
        offen = false;
        const ja = zuSehen(k);
        if (ja) sage(text);
        else ende();
        gesehen(ja);
        return ja;
      };
      uhren.splice(0).forEach(clearTimeout);
      const voll = !still && performance.now() - seit > BALKEN_AB ? 180 : 0;
      oeffnen = sperren(k);
      k.dataset.stand = "erfolg";
      breite = b();
      addEventListener("resize", neueBreite);
      const frei = () => {
        oeffnen();
        oeffnen = () => {};
        k.addEventListener("click", ende, true); // ein neuer Klick beendet die Bewegung sofort
      };

      const da = dazu(neu("knopf-ergebnis", HAKEN), form);
      const wort = neu("");
      wort.textContent = text;
      da.append(wort);
      const kapsel = da.offsetWidth + 30;
      if (kapsel > breite) wort.remove(); // schmaler Knopf: der Haken genügt

      /** Ohne Formen: Der ganze Knopf wird grün. */
      const ruhig = (dauer: number) => {
        const grund = flaeche();
        wortRaus(dauer);
        bewege(balken, { opacity: 0 }, dauer);
        bewege(form, [grund, farbe("--green-satt")], dauer);
        bewege(da, { opacity: [0, 1] }, dauer).onfinish = () => {
          if (!hakenSteht()) return;
          frei();
          nach(STEHT, () => {
            gedreht = ende;
            bewege(form, [farbe("--green-satt"), flaeche()], 120);
            bewege(da, { opacity: [1, 0] }, 120);
            bewege(label, { opacity: [0, 1] }, 120);
            nach(120, ende);
          });
        };
      };
      /** Die Maße stimmen nicht mehr. Das Ergebnis bleibt trotzdem stehen, sonst sähe es niemand. */
      gedreht = () => {
        uhren.splice(0).forEach(clearTimeout);
        bewegungen.splice(0).forEach((a) => a.cancel());
        breite = b();
        if (da.offsetWidth + 30 > breite) wort.remove();
        ruhig(0);
      };

      if (voll) bewege(balken, { translate: [getComputedStyle(balken).translate, stelle(1)] }, voll);
      else fuellt.pause();
      nach(voll, () => {
        if (still) return ruhig(120);
        const grund = flaeche();
        wortRaus();
        bewege(balken, { opacity: 0 }, 80);
        bewege(form, [grund, farbe("--green-satt")], 260);
        const kreis = mass(h()), mitte = "-50% -50%";
        bewege(form, [{ ...mass(breite), scale: 1 }, { ...kreis, scale: 0.94 }], 340, 0, SCHWUNG);
        bewege(form, { scale: [0.94, 1] }, 240, 340, FEDER);
        bewege(da, { opacity: [0, 1], translate: ["-9px -50%", "-9px -50%"] }, 60, 300);
        const haken = zeige(da.querySelector("path")!, { strokeDashoffset: [1, 0] }, 240, 340);
        if (wort.isConnected) {
          bewege(form, [kreis, mass(kapsel)], 440, 580);
          bewege(da, { translate: ["-9px -50%", mitte] }, 440, 580);
          zeige(wort, { opacity: [0, 1] }, 120, 580 + 200);
        }
        haken.onfinish = () => {
          if (!hakenSteht()) return;
          nach(440, frei);
          nach(440 + STEHT, () => {
            gedreht = ende;
            bewege(da, { opacity: [1, 0] }, 80);
            bewege(form, [farbe("--green-satt"), flaeche()], 260);
            // Die Feder als festes Maß: 9 % des Wegs wären bei breiten Knöpfen über 20 px.
            bewege(form, [mass(wort.isConnected ? kapsel : h()), { ...mass(breite + 6), offset: 0.45, easing: "ease-in-out" }, mass(breite)], 480);
            bewege(label, { opacity: [0, 1] }, 120, 150);
            nach(480, ende);
          });
        };
      });
    },

    /** Der Balken hält an, roter Kreis mit „!“, dann zurück. Der Knopf ist schon wieder frei. */
    fehler() {
      if (!art) return ende();
      uhren.splice(0).forEach(clearTimeout);
      verstumme(); // den Grund sagt KnopfMitGrund an
      fuellt.pause();
      k.dataset.stand = "fehler";
      k.addEventListener("click", ende, true);
      if (still) {
        bewege(balken, { opacity: 0 }, 120);
        if (label.textContent !== alt.textContent) bewege(label, { opacity: [0, 1] }, 120);
        return nach(120, ende);
      }
      breite = b();
      addEventListener("resize", neueBreite);
      const da = dazu(neu("knopf-ergebnis", RUF), form);
      const kreis = mass(h()), grund = flaeche();
      wortRaus();
      bewege(balken, { opacity: 0 }, 160);
      bewege(form, [grund, farbe("--red")], 160);
      bewege(form, [mass(breite), kreis], KREIS_ROT, 0, SCHWUNG);
      bewege(da, { opacity: [0, 1] }, 60, 80);
      nach(KREIS_ROT, () => {
        bewege(da, { opacity: [1, 0] }, 60);
        bewege(form, [farbe("--red"), flaeche()], 200);
        bewege(form, [kreis, mass(breite)], 320);
        bewege(label, { opacity: [0, 1] }, 120, 150);
        nach(320, ende);
      });
    },
  };
}
