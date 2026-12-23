import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";

/**
 * Aufgeklappte Menüs schließen sich wieder: ein Klick daneben oder Escape
 * genügt. Vorher blieben die Treffer der Suche und die Aufklappmenüs
 * (Mehr am Mitglied, Filter) stehen, bis man die Seite verließ.
 */
test.describe("Menüs schließen bei Klick daneben", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Treffer der Suche verschwinden bei Klick daneben und mit Escape", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    const suche = page.getByRole("searchbox", { name: "Suchen oder springen" });
    const treffer = page.locator(".verwaltung-suche-treffer");

    await suche.fill("n");
    await expect(treffer).toBeVisible();
    await page.locator("main").click({ position: { x: 600, y: 600 } });
    await expect(treffer).toBeHidden();

    // Zurück ins Feld: die Treffer kommen wieder
    await suche.click();
    await expect(treffer).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(treffer).toBeHidden();
  });

  test("Treffer und Mitgliedersuche lassen sich mit der Tastatur öffnen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    const suche = page.getByRole("searchbox", { name: "Suchen oder springen" });
    await expect(suche).toHaveAttribute("placeholder", "Suchen");
    await suche.fill("pl");
    await suche.press("Tab");
    const treffer = page.getByRole("button", { name: "Plätze", exact: true });
    await expect(treffer).toBeFocused();
    // Escape schließt die Liste und lässt im Feld weitertippen.
    await page.keyboard.press("Escape");
    await expect(treffer).toBeHidden();
    await expect(suche).toBeFocused();
    await suche.fill("plä");
    await suche.press("Tab");
    await expect(treffer).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL(/\/admin\/plaetze$/);

    await suche.fill("pl");
    await suche.press("Tab");
    await page.keyboard.press("Tab");
    await expect(page.getByRole("button", { name: "Mitglieder: „pl“" })).toBeFocused();
    await page.keyboard.press("Space");
    await expect(page).toHaveURL(/\/admin\/mitglieder\?q=pl$/);
  });

  test("Mehr am Mitglied schließt bei Klick daneben", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}`);
    const mehr = page.locator("details.akte-mehr");
    await mehr.locator("summary").click();
    await expect(mehr).toHaveAttribute("open", "");
    await page.locator("main h1:visible").first().click();
    await expect(mehr).not.toHaveAttribute("open", "");
  });

  test("Filter in der Mitgliederliste schließt bei Klick daneben", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");
    const filter = page.locator("details.filter-menue").first();
    await filter.locator("summary").click();
    await expect(filter).toHaveAttribute("open", "");
    await page.locator("main h1:visible").first().click();
    await expect(filter).not.toHaveAttribute("open", "");
  });
});

/**
 * Beim Tippen nur ein Rahmen: sitzt ein Feld in einer umrahmten Hülle
 * (Notiz, Suche), zeigt die Hülle den Fokus, das Feld selbst keinen Ring.
 */
test.describe("Fokus ohne Ring im Ring", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Notiz und Suche: Ring an der Hülle, nicht am Feld", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}`);
    for (const [huelle, feld] of [[".notiz-feld", ".notiz-feld input"], [".verwaltung-suche", ".verwaltung-suche input"]] as const) {
      await page.locator(feld).focus();
      await expect(page.locator(feld)).toHaveCSS("box-shadow", "none");
      await expect(page.locator(feld)).toHaveCSS("outline-style", "none");
      await expect(page.locator(huelle)).not.toHaveCSS("box-shadow", "none");
    }
  });
});
