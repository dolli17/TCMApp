import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Knöpfe und Rückfragen im iOS-Stil (TCM-55; docs/design/ios-stil.md,
 * Abschnitt 2 „Knöpfe“ und „Rückfrage“, Abschnitt 6).
 *
 * Knöpfe: Systemschrift, Kapsel, drei Stufen (Haupt gefüllt, Zweit getönt
 * ohne Rand, Leise nur Text). Gefahr klein ist roter Text ohne Fläche.
 * Space Grotesk bleibt nur für „Buchen“.
 * Rückfragen: Aktionsblatt von unten am Telefon, kleines Blatt in der Mitte
 * am Schreibtisch, „Abbrechen“ zuletzt, Escape schließt.
 */

/** Wert eines Tokens auf :root, so wie der Browser ihn auflöst. */
async function token(page: Page, name: string): Promise<string> {
  return page.evaluate((n) => {
    const probe = document.createElement("span");
    probe.style.color = `var(${n})`;
    document.body.appendChild(probe);
    const farbe = getComputedStyle(probe).color;
    probe.remove();
    return farbe;
  }, name);
}

/** Legt Knöpfe mit den gegebenen Klassen in die Seite und liest ihre Stile. */
async function knopfStile(page: Page, klassen: string[]) {
  return page.evaluate((liste) => {
    const ort = document.createElement("div");
    document.querySelector("main")!.appendChild(ort);
    const stile = liste.map((k) => {
      const b = document.createElement("button");
      b.className = k;
      b.textContent = "Probe";
      ort.appendChild(b);
      const s = getComputedStyle(b);
      return {
        klasse: k,
        schrift: s.fontFamily,
        groesse: s.fontSize,
        gewicht: s.fontWeight,
        grund: s.backgroundColor,
        farbe: s.color,
        rand: s.borderTopWidth,
        radius: s.borderTopLeftRadius,
        hoehe: b.getBoundingClientRect().height,
      };
    });
    ort.remove();
    return Object.fromEntries(stile.map((s) => [s.klasse, s]));
  }, klassen);
}

test.describe("Knöpfe und Rückfragen im iOS-Stil (TCM-55)", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("drei Stufen in der Systemschrift, Gefahr klein als roter Text", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto");
      const s = await knopfStile(page, [
        "knopf haupt", "knopf", "knopf leise", "knopf klein", "knopf gefahr", "knopf gefahr klein", "knopf gefahr-leise",
      ]);
      for (const k of Object.values(s)) {
        expect(k.schrift, k.klasse).toMatch(/^system-ui/);
        expect(k.rand, k.klasse).toBe("0px");
        expect(k.radius, k.klasse).toBe("999px");
      }
      // Haupt gefüllt, Zweit getönt, Leise ohne Fläche
      expect(s["knopf haupt"]!.grund).toBe(await token(page, "--blue"));
      expect(s["knopf haupt"]!.groesse).toBe("17px");
      expect(s["knopf haupt"]!.gewicht).toBe("600");
      expect(s["knopf haupt"]!.hoehe).toBeGreaterThanOrEqual(50);
      expect(s["knopf"]!.grund).toBe(await token(page, "--blue-soft"));
      expect(s["knopf"]!.farbe).toBe(await token(page, "--blue-ink"));
      expect(s["knopf leise"]!.grund).toBe("rgba(0, 0, 0, 0)");
      expect(s["knopf leise"]!.farbe).toBe(await token(page, "--blue-ink"));
      expect(s["knopf leise"]!.groesse).toBe("15px");
      expect(s["knopf klein"]!.groesse).toBe("15px");
      expect(s["knopf klein"]!.gewicht).toBe("600");
      // Gefahr: groß rot gefüllt, klein und leise nur roter Text
      expect(s["knopf gefahr"]!.grund).toBe(await token(page, "--red"));
      expect(s["knopf gefahr klein"]!.grund).toBe("rgba(0, 0, 0, 0)");
      expect(s["knopf gefahr klein"]!.farbe).toBe(await token(page, "--red-ink"));
      expect(s["knopf gefahr-leise"]!.grund).toBe("rgba(0, 0, 0, 0)");
      expect(s["knopf gefahr-leise"]!.farbe).toBe(await token(page, "--red-ink"));
    });

    test("„Platz buchen“ in der Seitenleiste ist eine Kapsel in Space Grotesk", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto");
      const buchen = page.locator(".seitenleiste .buchen-gross");
      await expect(buchen).toBeVisible();
      await expect(buchen).toHaveCSS("border-top-left-radius", "999px");
      await expect(buchen).toHaveCSS("height", "50px");
      await expect(buchen).toHaveCSS("font-weight", "600");
      // Neues Design: Knöpfe und Titel in Space Grotesk
      expect(await buchen.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^"?Space Grotesk/);
    });

    test("Abmelden fragt in einem kleinen Blatt in der Mitte", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto");
      await page.locator(".seitenleiste button.abmelden").click();
      const blatt = page.getByRole("dialog", { name: "Wirklich abmelden?" });
      await expect(blatt).toBeVisible();
      const box = (await blatt.boundingBox())!;
      // Mitte des Fensters, schmal
      expect(Math.abs(box.x + box.width / 2 - 720)).toBeLessThan(4);
      expect(box.width).toBeLessThanOrEqual(400);
      // Die Aktion vor „Abbrechen“, beide 50 hoch über die ganze Breite
      const abmelden = blatt.getByRole("button", { name: "Abmelden" });
      const abbrechen = blatt.getByRole("button", { name: "Abbrechen" });
      const [a, b] = [(await abmelden.boundingBox())!, (await abbrechen.boundingBox())!];
      expect(a.y).toBeLessThan(b.y);
      expect(a.height).toBe(50);
      await expect(abmelden).toHaveCSS("background-color", await token(page, "--red"));
      await abbrechen.click();
      await expect(blatt).toHaveCount(0);
      await expect(page).toHaveURL(/\/konto$/);
    });
  });

  test.describe("Telefon", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("die Rückfrage der Getränkekarte kommt als Aktionsblatt von unten", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/verein/getraenke");
      const mehr = page.getByRole("button", { name: /eins mehr/ }).first();
      await mehr.click();
      await expect(page.getByRole("region", { name: "Gewählte Getränke" })).toContainText("1 Getränk");

      await page.getByRole("navigation", { name: "Bereich" }).getByRole("link", { name: "Veranstaltungen" }).click();
      const blatt = page.getByRole("dialog", { name: "Seite verlassen?" });
      await expect(blatt).toBeVisible();
      // Unten bündig über die ganze Breite
      await expect
        .poll(async () => {
          const box = (await blatt.boundingBox())!;
          return [Math.round(box.x), Math.round(box.width), Math.round(box.y + box.height)];
        })
        .toEqual([0, 390, 844]);
      await expect(blatt).toHaveCSS("border-bottom-left-radius", "0px");
      await expect(blatt).toHaveCSS("border-top-left-radius", "25px");

      const verlassen = blatt.getByRole("button", { name: "Seite verlassen" });
      const weiter = blatt.getByRole("button", { name: "Weiter auswählen" });
      expect((await verlassen.boundingBox())!.y).toBeLessThan((await weiter.boundingBox())!.y);
      await expect(weiter).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      // Der Fokus steht auf dem harmlosen Knopf.
      await expect(weiter).toBeFocused();

      await page.keyboard.press("Escape");
      await expect(blatt).toHaveCount(0);
      await expect(page).toHaveURL(/\/verein\/getraenke$/);

      // Aufräumen: Korb leeren
      await page.getByRole("button", { name: /eins weniger/ }).first().click();
      await expect(page.getByRole("region", { name: "Gewählte Getränke" })).toHaveCount(0);
    });
  });
});
