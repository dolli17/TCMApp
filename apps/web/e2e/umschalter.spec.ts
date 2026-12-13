import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER } from "./hilfen";

/**
 * Der Umschalter (apps/web/src/lib/person.ts): Ein Elternteil handelt für
 * sein Kind, ein Zahler sieht die Abrechnung der Person, für die er zahlt.
 * Konten aus dem Seed: Eva vertritt Kai und Lina, Paul zahlt für Pia.
 */

const umschalter = (page: Page) => page.locator(".seitenleiste details.person-umschalter");
const hinweis = (page: Page) => page.locator(".handeln-hinweis");

test.describe("Umschalter", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("ohne weitere Personen gibt es keinen Umschalter", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await expect(page.locator(".seitenleiste")).toBeVisible();
    await expect(umschalter(page)).toHaveCount(0);
  });

  test("ein Elternteil handelt für sein Kind und kommt zurück", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    const menue = page.getByRole("navigation", { name: "Hauptmenü" }).first();
    // Eva ist kein Mitglied: keine Plätze, dafür der Weg zum Antrag.
    await expect(menue.getByRole("link", { name: "Plätze" })).toHaveCount(0);
    await expect(menue.getByRole("link", { name: "Mitglied werden" })).toBeVisible();

    await umschalter(page).locator("summary").click();
    const liste = umschalter(page).locator(".umschalter-liste");
    await expect(liste.getByRole("button", { name: "Ich (Eva)" })).toHaveAttribute("aria-current", "true");
    await liste.getByRole("button", { name: "Kai Elternteil" }).click();

    await expect(hinweis(page)).toContainText("Du handelst für Kai");
    // Kai ist Mitglied: jetzt gibt es die Plätze.
    await expect(menue.getByRole("link", { name: "Plätze" })).toBeVisible();

    // Die Verwaltung handelt nie für andere; Eva hat keine, also nur der Rückweg.
    await hinweis(page).getByRole("button", { name: "Zurück zu mir" }).click();
    await expect(hinweis(page)).toHaveCount(0);
    await expect(menue.getByRole("link", { name: "Plätze" })).toHaveCount(0);
  });

  test("für eine Person, für die man nur zahlt, gibt es keinen Hinweis", async ({ page }) => {
    await anmelden(page, NUTZER.platzwart);
    await umschalter(page).locator("summary").click();
    const liste = umschalter(page).locator(".umschalter-liste");
    await expect(liste.getByText("Nur Abrechnung")).toBeVisible();
    await liste.getByRole("button", { name: "Pia Platzwart" }).click();

    await expect(umschalter(page).locator("summary")).toContainText("Pia Platzwart");
    await expect(hinweis(page)).toHaveCount(0);

    // Aufräumen: zurück zur eigenen Person.
    await umschalter(page).locator("summary").click();
    await umschalter(page).getByRole("button", { name: "Ich (Paul)" }).click();
    await expect(umschalter(page).locator("summary")).toContainText("Ich (Paul)");
  });

  test("das Abmelden vergisst die Wahl", async ({ page, context }) => {
    await anmelden(page, NUTZER.eltern);
    await umschalter(page).locator("summary").click();
    await umschalter(page).getByRole("button", { name: "Lina Elternteil" }).click();
    await expect(hinweis(page)).toContainText("Du handelst für Lina");
    await expect.poll(async () => (await context.cookies()).some((c) => c.name === "tcm-person")).toBe(true);

    await page.goto("/konto");
    await page.getByRole("button", { name: "Abmelden" }).last().click();
    await page.waitForURL(/\/login/);
    await expect.poll(async () => (await context.cookies()).some((c) => c.name === "tcm-person")).toBe(false);
  });
});
