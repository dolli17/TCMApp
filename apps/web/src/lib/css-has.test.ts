import { readFileSync, readdirSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * `body:has(.leiste) .inhalt` rechnet bei jeder Änderung im Inhalt das Aussehen der ganzen Seite neu, in der Kasse
 * 14.000 Elemente je Häkchen. Steht `:has()` am Ende (`.inhalt:has(.leiste)`), trifft es nur das eine Element.
 */
const ORDNER = new URL("../app/", import.meta.url);
/** Rahmen und Wurzel einer Seite: Darunter liegt alles, was sich ändern kann. Dazu Anker ohne Klasse. */
const BREIT = /^(\*|html|body|main)?$|^(html|body|main)\b|:root|\.(huelle|inhalt|neu|auth|kiosk|verwaltung|verwaltung-rahmen)(?![\w-])/;

/** Teilt außerhalb von Klammern, `[,]` in einzelne Selektoren, Kombinatoren in Glieder. */
function teile(text: string, trenner: RegExp): string[] {
  const stuecke = [""];
  let tiefe = 0;
  for (const z of text) {
    if (z === "(" || z === "[") tiefe++;
    if (z === ")" || z === "]") tiefe--;
    if (tiefe === 0 && trenner.test(z)) stuecke.push("");
    else stuecke[stuecke.length - 1] += z;
  }
  return stuecke.map((s) => s.trim()).filter(Boolean);
}

function ohneKlammern(glied: string): string {
  let vorher: string;
  do { vorher = glied; glied = glied.replace(/:[\w-]+\([^()]*\)/g, ""); } while (glied !== vorher);
  return glied;
}

/** Alle Selektoren, verschachtelte ausgeschrieben (`.a { & .b {} }` ist `.a .b`). */
function selektoren(css: string): string[] {
  const offen: string[][] = [[""]];
  const alle: string[] = [];
  for (const [, kopf, z] of css.replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/([^{};]*)([{};])/g)) {
    if (z === "}") offen.pop();
    if (z !== "{") continue;
    const eltern = offen.at(-1)!;
    const at = kopf!.trim().startsWith("@");
    const neu = at ? eltern : teile(kopf!, /,/).flatMap((s) => eltern.map((e) => (s.includes("&") ? s.replaceAll("&", e) : `${e} ${s}`).trim()));
    if (!at) alle.push(...neu);
    offen.push(neu);
  }
  return alle;
}

/** Dazu `:has(~ …)`: Damit übersieht Chromium Änderungen. */
const breiteAnker = (css: string) => selektoren(css)
  .filter((s) => /:has\((.*[(,])?\s*~/.test(s) || teile(s, /[\s>+~]/).slice(0, -1).some((g) => g.includes(":has(") && BREIT.test(ohneKlammern(g))));

describe("CSS: kein :has() am Seitenrahmen, das auf etwas darunter zielt", () => {
  it("erkennt breite Anker und lässt schmale durch", () => {
    expect(breiteAnker(`
      body:has(.leiste) .toast-ort, .inhalt:not(:has(.x)) > .kopf { top: 0 }
      @media (min-width: 1px) { .plaetze.neu:has(.liste) .legende { top: 0 } }
      .inhalt:has(> main > .neu), .zurueck:has(+ .liste) { top: 0 }
      .toast-ort:has(~ .huelle .leiste), .b:has(.x, ~ .y) { top: 0 }
      .inhalt:has(.y) { top: 0; & .kopf { top: 0 } }
      .seitenleiste:has(.menue) ~ .inhalt .glocke { top: 0 }
    `)).toEqual(["body:has(.leiste) .toast-ort", ".inhalt:not(:has(.x)) > .kopf", ".plaetze.neu:has(.liste) .legende", ".toast-ort:has(~ .huelle .leiste)", ".b:has(.x, ~ .y)", ".inhalt:has(.y) .kopf"]);
  });

  it("in keiner CSS-Datei der App", () => {
    const funde = readdirSync(ORDNER).filter((d) => d.endsWith(".css"))
      .flatMap((d) => breiteAnker(readFileSync(new URL(d, ORDNER), "utf8")).map((s) => `${d}: ${s}`));
    expect(funde).toEqual([]);
  });
});
