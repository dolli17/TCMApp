import { expect, test } from "@playwright/test";
import { anmelden, erfolgIn, NUTZER, PERSON_ID } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Konto „Familie“ (Entscheidung 13.12.2026): kein Umschalter mehr. Das Konto
 * zeigt je vertretene Person und je Person, für die man zahlt, eine Zeile;
 * sie führt zu /konto/familie/<id>. Konten aus dem Seed: Eva vertritt Kai,
 * Lina und Ida, Paul zahlt für Pia.
 */

test.describe("Familie", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("ohne weitere Personen gibt es keine Familie und keinen Umschalter", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await expect(page.getByRole("navigation", { name: "Familie" })).toHaveCount(0);
    await expect(page.locator(".person-umschalter, .handeln-hinweis")).toHaveCount(0);
  });

  test("Eva öffnet Kais Konto und kommt zurück", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    // Kein Umschalter in der Seitenleiste.
    await expect(page.locator(".seitenleiste .person-umschalter")).toHaveCount(0);

    await page.goto("/konto");
    const familie = page.getByRole("navigation", { name: "Familie" });
    await expect(familie.getByRole("link", { name: /Kai Elternteil/ })).toBeVisible();
    await familie.getByRole("link", { name: /Kai Elternteil/ }).click();
    await expect(page).toHaveURL(new RegExp(`/konto/familie/${PERSON_ID.kind}$`));
    await expect(page.locator(".konto-profil h2")).toHaveText("Kai Elternteil");
    await expect(page.getByRole("navigation", { name: "Konto" })).toBeVisible();

    // Links im Konto bleiben bei Kai.
    await page.getByRole("link", { name: /Meine Daten/ }).first().click();
    await expect(page).toHaveURL(new RegExp(`/konto/familie/${PERSON_ID.kind}/daten$`));
    await page.getByRole("navigation", { name: "Konto" }).getByRole("link", { name: "Übersicht" }).click();
    await expect(page).toHaveURL(new RegExp(`/konto/familie/${PERSON_ID.kind}$`));

    // Das eigene Konto ist wieder Evas, ohne etwas zurückzusetzen.
    await page.goto("/konto");
    await expect(page.locator(".konto-profil h2")).toHaveText("Eva Elternteil");
    // Die übrigen Seiten zeigen nie Kai: kein Hinweis „Du handelst für …“.
    await page.goto("/");
    await expect(page.locator(".handeln-hinweis")).toHaveCount(0);
  });

  test("für eine Person, für die man nur zahlt, gibt es nur ihre Abrechnung", async ({ page }) => {
    await anmelden(page, NUTZER.platzwart);
    await page.goto("/konto");
    const zeile = page.getByRole("navigation", { name: "Familie" }).getByRole("link", { name: /Pia Platzwart/ });
    await expect(zeile).toContainText("Nur Abrechnung");
    await zeile.click();
    await expect(page).toHaveURL(new RegExp(`/konto/familie/${PERSON_ID.pia}/abrechnung$`));
    // Am Rechner steht der Titel im Kopf mit den Reitern; Reiter gibt es hier keine,
    // denn unter Profil oder Übersicht stünden Pauls eigene Daten.
    await expect(page.locator(".konto-reiter-kopf .pagetitle")).toHaveText("Abrechnung von Pia");
    await expect(page.getByRole("navigation", { name: "Konto" })).toHaveCount(0);
    await expect(page.locator(".unterseite-kopf a.rueck-kreis")).toHaveAttribute("href", "/konto");

    // Jede andere Seite von Pia führt auf ihre Abrechnung, auch Kündigen/Löschen.
    for (const rest of ["", "/daten", "/profil", "/loeschen"]) {
      await page.goto(`/konto/familie/${PERSON_ID.pia}${rest}`);
      await expect(page).toHaveURL(new RegExp(`/konto/familie/${PERSON_ID.pia}/abrechnung$`));
    }
  });

  test("eine nicht erlaubte Kennung in der Adresse führt aufs eigene Konto", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    // Auch Löschen: nie still für die eigene Person.
    for (const rest of ["", "/daten", "/loeschen"]) {
      await page.goto(`/konto/familie/${PERSON_ID.kind}${rest}`);
      await expect(page).toHaveURL(/\/konto$/);
    }
    await expect(page.locator(".konto-profil h2")).not.toHaveText("Kai Elternteil");
  });

  test("ein mitgeschickter Kopf x-tcm-wahl wirkt nicht", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.setExtraHTTPHeaders({ "x-tcm-wahl": PERSON_ID.kind });
    await page.goto("/konto");
    await expect(page.locator(".konto-profil h2")).toHaveText("Eva Elternteil");
  });

  test("Eva speichert Kais Notfallkontakt auf seiner Seite", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto(`/konto/familie/${PERSON_ID.kind}/notfall`);
    await expect(page.locator(".konto-reiter-kopf .pagetitle")).toHaveText("Konto von Kai");
    const karte = page.locator('section[aria-label="Notfallkontakt"]');
    const name = `Oma ${Date.now() % 100000}`;
    await karte.getByLabel("Name").fill(name);
    await karte.getByLabel("Telefon").fill("0170 1234567");
    await karte.getByRole("button", { name: "Speichern" }).click();
    await expect(erfolgIn(karte)).toContainText("gespeichert");
    // Kai sieht den Kontakt, Eva nicht in ihrem eigenen.
    const kai = await alsKonto(NUTZER.kind);
    const { data } = await kai.rpc("mein_profil");
    expect(JSON.stringify(data)).toContain(name);
    await page.goto("/konto/notfall");
    await expect(page.locator('section[aria-label="Notfallkontakt"]').getByLabel("Name")).not.toHaveValue(name);
  });

  test("ein altes Cookie des Umschalters wirkt nicht mehr und wird gelöscht", async ({ page, context }) => {
    await anmelden(page, NUTZER.eltern);
    await context.addCookies([{ name: "tcm-person", value: PERSON_ID.kind, domain: "localhost", path: "/" }]);
    await page.goto("/konto");
    await expect(page.locator(".konto-profil h2")).toHaveText("Eva Elternteil");
    await expect.poll(async () => (await context.cookies()).some((c) => c.name === "tcm-person")).toBe(false);
  });
});
