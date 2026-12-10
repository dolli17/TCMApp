import { expect, test } from "@playwright/test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { anmelden, NUTZER } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Verwaltungsprotokoll (O27): eine Aktion des Admins steht danach als Satz
 * auf Einstellungen → Protokoll, und die Filter grenzen richtig ein.
 *
 * Die Aktion läuft über die RPC mit dem Token des Admins, wie aus der
 * Oberfläche; ein eigenes Merkmal, damit der Eintrag eindeutig ist und kein
 * anderer Test von ihm abhängt. Merkmale gehören zum Bereich „Verein“.
 */

const ADMIN_NAME = "Adam Admin";

function heuteBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}

test.describe("Verwaltungsprotokoll", () => {
  let admin: SupabaseClient;
  let code: string;
  let merkmal: string;
  let angelegt = false;

  test.beforeAll(async () => {
    admin = await alsKonto(NUTZER.admin);
    const stempel = Date.now();
    code = `e2e_protokoll_${stempel}`;
    merkmal = `E2E Protokoll ${stempel}`;
    const { error } = await admin.rpc("merkmalsart_speichern", {
      p_code: code,
      p_name: merkmal,
      p_beschreibung: "Nur für den Test des Protokolls.",
      p_wertart: "ja_nein",
    });
    if (error) throw error;
    angelegt = true;
  });

  test.afterAll(async () => {
    if (angelegt) await admin.rpc("merkmalsart_loeschen", { p_code: code });
  });

  test("zeigt die Aktion als Satz und filtert nach Bereich, Person und Zeitraum", async ({ page }) => {
    const satz = `${ADMIN_NAME} hat Merkmal „${merkmal}“ angelegt`;

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/allgemein");
    await page.locator("main").getByRole("navigation", { name: "Einstellungen" }).getByRole("link", { name: "Protokoll", exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/einstellungen\/protokoll$/);
    await expect(page.getByText(satz, { exact: true })).toBeVisible();

    // Anderer Bereich: der Eintrag verschwindet.
    await page.getByLabel("Bereich").selectOption("finanzen");
    await page.getByRole("button", { name: "Anzeigen" }).click();
    await expect(page).toHaveURL(/bereich=finanzen/);
    await expect(page.getByText(satz, { exact: true })).toHaveCount(0);

    // Passender Bereich, die Person und heute: er ist wieder da.
    await page.getByLabel("Bereich").selectOption("verein");
    await page.getByLabel("Person").selectOption({ label: "Admin, Adam" });
    await page.getByRole("textbox", { name: "Von" }).fill(heuteBerlin());
    await page.getByRole("textbox", { name: "Bis" }).fill(heuteBerlin());
    await page.getByRole("button", { name: "Anzeigen" }).click();
    await expect(page).toHaveURL(/bereich=verein.*person=.*von=/);
    await expect(page.getByText(satz, { exact: true })).toBeVisible();

    // Ein Zeitraum in der Vergangenheit: leer, mit dem Weg zurück.
    await page.getByRole("textbox", { name: "Von" }).fill("2020-01-01");
    await page.getByRole("textbox", { name: "Bis" }).fill("2020-01-02");
    await page.getByRole("button", { name: "Anzeigen" }).click();
    await expect(page.getByText("Für diese Auswahl gibt es keine Einträge.")).toBeVisible();
    await page.getByRole("link", { name: "Filter zurücksetzen" }).click();
    await expect(page.getByText(satz, { exact: true })).toBeVisible();
  });
});
