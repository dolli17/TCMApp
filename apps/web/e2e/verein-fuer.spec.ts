import { expect, test } from "@playwright/test";
import { anmelden, erfolgIn, NUTZER, PASSWORT, PERSON_ID, testName } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * „Für“ im Verein (docs/design/web.md, Entscheidung 13.12.2026): Die Seite
 * wählt die Person, nicht der Umschalter. Eva vertritt Kai und Lina und meldet
 * Kai zu einem Fest an; ihre eigene Sicht bleibt davon unberührt.
 */

test.describe("Für im Verein", () => {
  test.skip(!NUTZER.admin || !NUTZER.eltern || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Eva meldet Kai an, ohne umzuschalten", async ({ page }) => {
    const titel = testName("Kinderfest");
    const admin = await alsKonto(NUTZER.admin);
    const beginn = new Date(Date.now() + 21 * 86_400_000);
    beginn.setUTCHours(15, 0, 0, 0);
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", {
      p_id: null as unknown as string,
      p_art: "fest",
      p_titel: titel,
      p_beschreibung: "",
      p_ort: "Clubhaus",
      p_beginn: beginn.toISOString(),
      p_ende: new Date(beginn.getTime() + 3 * 3_600_000).toISOString(),
      p_mit_anmeldung: true,
      p_anmeldeschluss: new Date(beginn.getTime() - 2 * 86_400_000).toISOString(),
      p_plaetze: 20,
      p_begleitpersonen_erlaubt: false,
      p_gebuehr_cent: null as unknown as number,
      p_stunden: null as unknown as number,
      p_veroeffentlichen: true,
    });
    expect(error).toBeNull();

    try {
      await anmelden(page, NUTZER.eltern);
      await page.goto("/verein/veranstaltungen");

      // Eva ist kein Mitglied: Veranstaltungen gibt es nur für Personen mit
      // Mitgliedschaft (veranstaltungen_fuer_mich). Kai steht vorn und ist gewählt.
      const fuer = page.getByRole("navigation", { name: "Für", exact: true });
      await expect(fuer.getByRole("link")).toHaveText(["Kai", "Lina"]);
      await expect(fuer.getByRole("link", { name: "Kai" })).toHaveAttribute("aria-current", "true");
      await expect(page.getByRole("heading", { name: "Anmeldungen von Kai" })).toBeVisible();
      await fuer.getByRole("link", { name: "Lina" }).click();
      await expect(page).toHaveURL(new RegExp(`fuer=${PERSON_ID.lina}`));
      await expect(page.getByRole("heading", { name: "Anmeldungen von Lina" })).toBeVisible();
      // Kai ist vorgewählt: die Adresse braucht dann kein ?fuer=.
      await fuer.getByRole("link", { name: "Kai" }).click();
      await expect(page).not.toHaveURL(/fuer=/);
      await expect(page.getByRole("heading", { name: "Anmeldungen von Kai" })).toBeVisible();

      // Der Link ins Detail nimmt die Wahl mit.
      await page.getByRole("link", { name: new RegExp(titel) }).first().click();
      await expect(page.getByRole("heading", { level: 1, name: titel })).toBeVisible();
      const anmeldenFuer = page.getByRole("navigation", { name: "Anmelden für" });
      await expect(anmeldenFuer.getByRole("link", { name: "Kai" })).toHaveAttribute("aria-current", "true");
      await expect(page.getByRole("heading", { name: "Kai anmelden" })).toBeVisible();

      await page.getByRole("button", { name: /· Kai$/ }).click();
      await expect(erfolgIn(page)).toContainText("Angemeldet");
      await expect(page.getByRole("heading", { name: "Kai ist angemeldet" })).toBeVisible();

      // Kai selbst sieht sich angemeldet.
      const kai = await alsKonto(NUTZER.kind);
      const { data: sicht } = await kai.rpc("veranstaltungen_fuer_mich").eq("id", id!).single();
      expect(sicht).toMatchObject({ mein_stand: "angemeldet" });

      // Für Lina ist nichts angemeldet; die Wahl lebt nur in der Adresse.
      await anmeldenFuer.getByRole("link", { name: "Lina" }).click();
      await expect(page).toHaveURL(new RegExp(`fuer=${PERSON_ID.lina}`));
      await expect(page.getByRole("heading", { name: "Lina anmelden" })).toBeVisible();
      await expect(page.locator(".handeln-hinweis")).toHaveCount(0);

      // Abmelden für Kai
      await anmeldenFuer.getByRole("link", { name: "Kai" }).click();
      await page.getByRole("button", { name: /^Abmelden/ }).click();
      await page.getByRole("button", { name: "Ja, abmelden" }).click();
      await expect(erfolgIn(page)).toContainText("Abgemeldet");
      await expect(page.getByRole("heading", { name: "Kai anmelden" })).toBeVisible();
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
  });

  test("Arbeitsdienst nennt das gewählte Kind", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/verein/arbeitsdienst");
    await expect(page.locator(".ad-stand")).toContainText("Stand von Kai");
    await expect(page.locator(".ad-stand")).not.toContainText(/für dich|Du hast/);
  });

  test("Getränke: Eva ist kein Mitglied, vorgewählt ist Kai", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/verein/getraenke");
    const fuer = page.getByRole("navigation", { name: "Für", exact: true });
    // Nur Personen mit Mitgliedschaft: Kai und Lina, Kai zuerst und gewählt.
    await expect(fuer.getByRole("link")).toHaveText(["Kai", "Lina"]);
    await expect(fuer.getByRole("link", { name: "Kai" })).toHaveAttribute("aria-current", "true");
    await expect(page.locator(".monat-karte .kicker")).toHaveText("Monat von Kai");
    await fuer.getByRole("link", { name: "Lina" }).click();
    await expect(page.locator(".monat-karte .kicker")).toHaveText("Monat von Lina");
  });
});
