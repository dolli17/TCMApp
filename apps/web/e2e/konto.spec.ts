import { expect, test } from "@playwright/test";
import { KONTO_LOESCHEN_LAEUFT_NOCH, KONTO_LOESCHEN_TEXT as L, KUENDIGUNG_TEXT as K } from "@tcm/core";
import { anmelden, NUTZER, PASSWORT, testName, erfolgIn } from "./hilfen";

/**
 * Mitgliedschaft kündigen und die Kündigung zurücknehmen (kuendigen,
 * kuendigung_zuruecknehmen; Apple-Regel 5.1.1(v), U44).
 *
 * Der Test geht beide Wege nacheinander, so steht die Mitgliedschaft am Ende
 * wieder wie vorher. Das Löschen des Kontos prüft er nicht: Solange die
 * Mitgliedschaft läuft, steht dort nur der Satz der Datenbank.
 */
test.describe("Mitgliedschaft kündigen", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Erklärung, Rückfrage, Kündigung eingereicht, zurückgenommen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await page.getByRole("link", { name: K.titel }).click();
    await page.waitForURL(/\/konto\/loeschen$/);

    const karte = page.locator(`section[aria-label="${K.titel}"]`);
    await expect(karte).toContainText(K.erklaerung[0]);

    // Erst die Rückfrage, Abbrechen sendet nichts.
    await karte.getByLabel(K.grundLabel).fill(testName("Kuendigung"));
    await karte.getByRole("button", { name: K.absenden }).click();
    await expect(karte).toContainText(K.bestaetigungFrage);
    await karte.getByRole("button", { name: K.abbrechen }).first().click();
    await expect(karte.getByRole("button", { name: K.bestaetigen })).toHaveCount(0);

    await karte.getByRole("button", { name: K.absenden }).click();
    await karte.getByRole("button", { name: K.bestaetigen }).click();
    await expect(erfolgIn(karte)).toHaveText(K.eingereicht, { timeout: 15_000 });
    // Eingereicht: kein Formular mehr, dafür der Weg zurück.
    await expect(karte.getByRole("button", { name: K.absenden })).toHaveCount(0);
    await expect(karte).toContainText("der Vorstand bestätigt sie noch");

    await karte.getByRole("button", { name: K.zuruecknehmen }).click();
    await expect(karte).toContainText(K.zuruecknehmenFrage);
    await karte.getByRole("button", { name: K.zuruecknehmenBestaetigen }).click();
    await expect(erfolgIn(karte)).toHaveText(K.zurueckgenommen, { timeout: 15_000 });
    await expect(karte.getByRole("button", { name: K.absenden })).toBeVisible();
  });

  test("Konto löschen: dass man erst kündigen muss, liest nur, wer Mitglied ist, und nur einmal", async ({ page }) => {
    const erstKuendigen = L.erklaerung[2];
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/loeschen");
    const karte = page.locator(`section[aria-label="${L.titel}"]`);
    await expect(karte.getByRole("listitem").filter({ hasText: erstKuendigen })).toHaveCount(1);
    await expect(karte.getByText(erstKuendigen)).toHaveCount(1);
    await expect(karte).not.toContainText(KONTO_LOESCHEN_LAEUFT_NOCH);

    await page.context().clearCookies();
    await anmelden(page, NUTZER.eltern);
    await page.goto("/konto/loeschen");
    await expect(karte.getByLabel(L.bestaetigungLabel)).toBeVisible();
    await expect(karte).not.toContainText("Kündige sie zuerst");
  });
});
