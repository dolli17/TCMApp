import { expect, test } from "@playwright/test";
import { anmelden, NUTZER } from "./hilfen";

/**
 * Einstellungen als eigener Bereich (TCM-72): die Seite mit ihren Gruppen,
 * die Umleitungen von „System“ und die umgezogenen Seiten Merkmale und
 * Protokoll unter der neuen Adresse. Reihenfolge und Trenner der Seitenleiste
 * prüft ablaeufe.spec.ts („Verwaltung“).
 */
test.describe("Einstellungen", () => {
  test("zeigt Titel, Untertitel und die Gruppen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen");

    await expect(page.locator("main h1.pagetitle")).toHaveText("Einstellungen");
    await expect(page.getByText("Was man einmal einrichtet. Änderungen wirken sofort für alle.")).toBeVisible();
    const gruppen = page.locator("main .gruppenkopf h2");
    await expect(gruppen).toHaveText(["Verein", "Finanzen", "Plätze", "Getränke", "Mitglieder", "Nachvollziehen"]);

    // Je Gruppe die Zeilen, die das Ticket verlangt.
    const zeilen = (gruppe: string) => page.getByRole("list", { name: gruppe, exact: true }).getByRole("link");
    await expect(zeilen("Verein")).toHaveCount(4);
    for (const [gruppe, titel, ziel] of [
      ["Verein", "Name und Kontakt", "/admin/einstellungen/verein"],
      ["Verein", "Rollen und Rechte", "/admin/einstellungen/rollen"],
      ["Verein", "Datenschutz", "/admin/einstellungen/datenschutz"],
      ["Verein", "Benachrichtigungen", "/admin/einstellungen/benachrichtigungen"],
      ["Finanzen", "Beitragsarten", "/admin/finanzen?abschnitt=arten"],
      ["Finanzen", "Regeln", "/admin/finanzen?abschnitt=regeln"],
      ["Finanzen", "Arbeitsdienst", "/admin/einstellungen/arbeitsdienst"],
      ["Plätze", "Plätze und Buchungsregeln", "/admin/plaetze"],
      ["Getränke", "Getränkekarte", "/admin/getraenke"],
      ["Mitglieder", "Merkmale", "/admin/einstellungen/merkmale"],
      ["Nachvollziehen", "Protokoll", "/admin/einstellungen/protokoll"],
    ] as const) {
      await expect(zeilen(gruppe).filter({ hasText: titel }).first(), titel).toHaveAttribute("href", ziel);
    }
    // „Name und Kontakt“ nennt den Namen des Zahlungsempfängers.
    await expect(zeilen("Verein").filter({ hasText: "Name und Kontakt" })).toContainText("TC Muckensturm");
    // Kein Schlüssel und kein „System“ auf der Seite.
    await expect(page.locator("main")).not.toContainText(/sepa\.|System/);
  });

  test("Name und Kontakt zeigt nur den Namen des Vereins", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/verein");
    await expect(page.locator("main h1.pagetitle")).toHaveText("Name und Kontakt");
    await expect(page.locator(".einstellungs-formular .einstellung")).toHaveCount(1);
    await expect(page.locator("main a.zurueck").first()).toHaveAttribute("href", "/admin/einstellungen");
  });

  test("Rollen und Rechte erklärt die Rollen und führt zur Mitgliederliste", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen");
    await page.getByRole("link", { name: /^Rollen und Rechte/ }).click();
    await page.waitForURL(/\/admin\/einstellungen\/rollen$/);

    const rollen = page.getByRole("list", { name: "Rollen" });
    for (const rolle of ["Vorstand", "App Admin", "Platzwart", "Mitglied"]) {
      await expect(rollen.getByText(rolle, { exact: true })).toBeVisible();
    }
    await page.getByRole("link", { name: /Zur Mitgliederliste/ }).click();
    await page.waitForURL(/\/admin\/mitglieder$/);
  });

  test("/admin/system und Unterseiten leiten auf die neuen Adressen um", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    for (const [alt, neu] of [
      // ?umzug=system: siehe next.config.ts (keine Schleife mit der alten 308).
      ["/admin/system", /\/admin\/einstellungen\?umzug=system$/],
      ["/admin/system/merkmale", /\/admin\/einstellungen\/merkmale\?umzug=system$/],
      ["/admin/system/protokoll", /\/admin\/einstellungen\/protokoll\?umzug=system$/],
      // Filter aus einem Lesezeichen gehen mit.
      ["/admin/system/protokoll?bereich=finanzen", /\/admin\/einstellungen\/protokoll\?.*bereich=finanzen/],
      // Der Datumsfilter `von` bleibt erhalten (der Zusatz heißt deshalb `umzug`).
      ["/admin/system/protokoll?von=2026-11-01", /\/admin\/einstellungen\/protokoll\?.*von=2026-11-01/],
      ["/admin/mitglieder/merkmale", /\/admin\/einstellungen\/merkmale$/],
    ] as const) {
      await page.goto(alt);
      await expect(page, alt).toHaveURL(neu);
      await expect(page.locator("main h1.pagetitle"), alt).toBeVisible();
    }
  });

  test("Merkmale und Protokoll führen unter der neuen Adresse zurück zu den Einstellungen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    for (const [pfad, titel] of [
      ["/admin/einstellungen/merkmale", "Merkmale"],
      ["/admin/einstellungen/protokoll", "Protokoll"],
    ] as const) {
      await page.goto(pfad);
      await expect(page.locator("main h1.pagetitle")).toHaveText(titel);
      await page.locator("main a.zurueck").first().click();
      await page.waitForURL(/\/admin\/einstellungen$/);
    }
  });

  test("eine unbekannte Unterseite gibt es nicht", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/gibtsnicht");
    await expect(page.getByText("Diesen Eintrag gibt es nicht.")).toBeVisible();
  });

  test.describe("Telefon (390px)", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("die Liste „Bereiche“ folgt der Seitenleiste, Einstellungen abgesetzt", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin");
      const bereiche = page.getByRole("navigation", { name: "Bereiche der Verwaltung" }).getByRole("link");
      await expect(bereiche).toHaveText([
        /^Mitglieder/, "Plätze & Serien", "Veranstaltungen", "Arbeitsdienst", "Finanzen", "Getränke",
      ]);
      const einstellungen = page.getByRole("navigation", { name: "Einstellungen der Verwaltung" });
      await expect(einstellungen.getByRole("link")).toHaveText(["Einstellungen"]);
      await einstellungen.getByRole("link").click();
      await page.waitForURL(/\/admin\/einstellungen$/);
    });
  });
});
