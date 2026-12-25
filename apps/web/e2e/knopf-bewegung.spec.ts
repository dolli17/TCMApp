import { expect, test, type Locator, type Page } from "@playwright/test";

/**
 * Knöpfe tauchen beim Drücken ein und neigen sich zur Maus
 * (docs/design/bewegung.md, Abschnitt 2 und 5).
 */

/** Zählt Klicks, die am Knopf ankommen, und hält ihre Aktion an. */
async function klicksZaehlen(knopf: Locator) {
  await knopf.evaluate((k) => {
    const w = window as unknown as { klicks: number };
    w.klicks = 0;
    document.addEventListener("click", (e) => {
      if (k.contains(e.target as Node)) w.klicks++;
      e.preventDefault();
      e.stopPropagation();
    }, true);
  });
}
const klicks = (page: Page) => page.evaluate(() => (window as unknown as { klicks: number }).klicks);

test.describe("Knöpfe: Trefferfläche", () => {
  for (const breite of [390, 1280]) {
    test(`ein Klick am äußersten Rand kommt an (${breite} px)`, async ({ page }) => {
      await page.setViewportSize({ width: breite, height: 900 });
      await page.goto("/login");
      const knopf = page.getByRole("button", { name: "Anmelden" });
      await klicksZaehlen(knopf);
      const k = (await knopf.boundingBox())!;
      const mitte = { x: k.x + k.width / 2, y: k.y + k.height / 2 };
      const raender = {
        links: [k.x + 0.5, mitte.y], rechts: [k.x + k.width - 0.5, mitte.y],
        oben: [mitte.x, k.y + 0.5], unten: [mitte.x, k.y + k.height - 0.5],
      };
      const verloren: string[] = [];
      for (const [rand, [x, y]] of Object.entries(raender) as [string, [number, number]][]) {
        const vorher = await klicks(page);
        await page.mouse.move(x, y);
        await page.mouse.down();
        await page.waitForTimeout(150); // ganz eingetaucht
        await page.mouse.up();
        if (await klicks(page) !== vorher + 1) verloren.push(rand);
      }
      expect(verloren).toEqual([]);
    });
  }
});
