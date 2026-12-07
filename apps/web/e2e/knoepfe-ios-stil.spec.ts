import { expect, test } from "@playwright/test";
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

test.describe("Knöpfe und Rückfragen im iOS-Stil (TCM-55)", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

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
      await expect(weiter).toHaveCSS("background-color", "rgb(255, 255, 255)");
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
