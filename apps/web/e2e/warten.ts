import AxeBuilder from "@axe-core/playwright";
import { expect, type Locator, type Page, type Request } from "@playwright/test";

/**
 * Auf das Ereignis warten, das ein Test braucht. `networkidle` war nur eine Uhr: immer 500 ms Stille, und davor alle
 * Vorab-Ladungen der Links, die an der Seite nichts ändern.
 */

/**
 * React hat jedes Bedienelement übernommen, und die Zuhörer der Knöpfe (components/Bewegung.tsx, neben dem Ladebalken)
 * hängen. Vorher täte ein Klick nichts. Gefragt wird im Leerlauf: Dann sind auch die Effekte durch.
 */
export async function uebernommen(page: Page): Promise<void> {
  await expect.poll(() => page.evaluate(() => new Promise<string[]>((fertig) => requestIdleCallback(() => fertig(
    [document.querySelector(".ladebalken"), ...document.querySelectorAll("main, nav, a, button, input, select, textarea")]
      .filter((el) => !el || !Object.keys(el).some((n) => n.startsWith("__reactProps")))
      .map((el) => el?.outerHTML.slice(0, 100) ?? "kein Ladebalken"),
  )))), { timeout: 20_000, intervals: [20], message: "Noch nicht von React übernommen" }).toEqual([]);
}

/**
 * Lädt eine Seite, bis sie ganz dasteht: von React übernommen, und was sie selbst noch nachgeladen hat, ist gezeichnet.
 * Vorab-Ladungen der Links zählen nicht. Alles aus dem HTML (Bilder, Stile, Schriften) ist mit `goto` schon da.
 */
export async function ladeGanz(page: Page, pfad: string): Promise<void> {
  const offen = new Set<Request>();
  const los = (r: Request) => { if (/^(fetch|xhr)$/.test(r.resourceType()) && !r.headers()["next-router-prefetch"]) offen.add(r); };
  const da = (r: Request) => { offen.delete(r); };
  page.on("request", los).on("requestfinished", da).on("requestfailed", da);
  await page.goto(pfad);
  await uebernommen(page);
  await expect.poll(() => [...offen].map((r) => r.url()), { timeout: 20_000, intervals: [20], message: "Lädt noch" }).toEqual([]);
  await uebernommen(page);
  page.off("request", los).off("requestfinished", da).off("requestfailed", da);
}

/**
 * Ein Klick wirkt und zeigt den Haken: KnopfBewegung hört auf die Maus. `maus` nimmt, wer selbst gesperrt ist.
 * Gerollt wird vorher und ein Bild lang gewartet: Rollt erst `hover`, nimmt KnopfBewegung die Maus gleich wieder weg.
 */
export async function gestartet(k: Locator, maus = k): Promise<void> {
  await k.waitFor({ state: "attached" });
  await uebernommen(k.page());
  await expect(async () => {
    await maus.scrollIntoViewIfNeeded();
    await maus.evaluate(() => new Promise((f) => requestAnimationFrame(f)));
    await k.page().mouse.move(0, 0);
    await maus.hover();
    await expect(maus).toHaveAttribute("data-maus", "", { timeout: 1000 });
  }).toPass({ intervals: [20] });
}

/**
 * axe, das direkt in der Seite auswertet. Sonst öffnet es dafür jedes Mal eine leere zweite. Fremde Rahmen sähe es so
 * nicht, die App hat keine.
 */
export function axe(page: Page): AxeBuilder {
  expect(page.frames(), "axe prüft hier nur die Seite selbst").toHaveLength(1);
  return new AxeBuilder({ page }).setLegacyMode();
}
