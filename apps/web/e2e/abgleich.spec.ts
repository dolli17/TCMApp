import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Abgleich nach dem Schlusspaket, Teil Web (docs/umbau/24-abgleich.md).
 *
 * Je Punkt mit Oberfläche ein Test. Kein Test überspringt still: Fehlt der
 * Zustand aus dem Seed (etwa Wanda Widerruf mit widerrufenem Mandat), scheitert
 * er. Was ein Test an der Datenbank ändert, räumt er am Ende selbst wieder ab
 * (sqlLokal, nur gegen den lokalen Stack).
 */

// ---------------------------------------------------------------------------
// Y-a Getränke bei einer Frist von 0 Minuten
// ---------------------------------------------------------------------------

test.describe("Y-a Getränke", () => {
  let vorher = "";
  test.beforeEach(() => {
    vorher = sqlWert(`select wert::text from public.einstellungen where schluessel = 'getraenke.storno_minuten'`, "Minuten lesen");
  });
  test.afterEach(() => {
    sqlLokal(`update public.einstellungen set wert = '${vorher}'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten zurück");
  });

  test("bei 0 Minuten: „Eine Entnahme nimmt der Vorstand zurück.“", async ({ page }) => {
    expect(vorher).not.toBe("");
    sqlLokal(`update public.einstellungen set wert = '0'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten auf 0");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.locator(".gruppen-fuss", { hasText: "Eine Entnahme" })).toHaveText("Eine Entnahme nimmt der Vorstand zurück.");
    await expect(page.locator("main")).not.toContainText("selbst zurücknehmen");
  });

  test("bei 1 Minute steht „1 Minute lang“", async ({ page }) => {
    expect(vorher).not.toBe("");
    sqlLokal(`update public.einstellungen set wert = '1'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten auf 1");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.locator(".gruppen-fuss", { hasText: "Eine Entnahme" })).toHaveText(
      "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
    );
  });
});

// ---------------------------------------------------------------------------
// Y-b Abrechnung bei nicht aktivem Mandat
// ---------------------------------------------------------------------------

test.describe("Y-b Abrechnung", () => {
  test.use({ viewport: { width: 1280, height: 900 } });
  const zeile = (page: Page) => page.locator("a.abr-mandat small");

  test("widerrufenes Mandat: das letzte Mandat mit seiner Marke, wie auf /konto/bank", async ({ page }) => {
    // Wanda Widerruf aus dem Seed: Mandat auf Papier, widerrufen, kein neues.
    expect(sqlWert(
      `select string_agg(stand::text, ',') from public.mandate where person_id = '${PERSON_ID.widerruf}'`,
      "Mandate von Wanda",
    )).toBe("widerrufen");
    await anmelden(page, NUTZER.widerruf);
    await page.goto("/konto/abrechnung");
    await expect(zeile(page)).toHaveText("Mandat widerrufen · IBAN •••• 0015");
    await expect(page.locator("main")).not.toContainText("Noch kein Mandat");
    await page.goto("/konto/bank");
    await expect(page.locator(".mandat .kopf .marke-klein")).toHaveText("Mandat widerrufen");
  });

  test("nie ein Mandat: „Noch kein Mandat – der Vorstand meldet sich.“", async ({ page }) => {
    expect(sqlWert(`select count(*) from public.mandate where person_id = '${PERSON_ID.clara}'`, "Mandate von Clara")).toBe("0");
    await anmelden(page, NUTZER.clara);
    await page.goto("/konto/abrechnung");
    await expect(zeile(page)).toHaveText("Noch kein Mandat – der Vorstand meldet sich.");
  });

  test.describe("Ladefehler", () => {
    // mein_mandat scheitert, solange authenticated sie nicht ausführen darf.
    // Nur im lokalen Stack; das Recht kommt danach genau so zurück.
    test.beforeEach(() => sqlLokal(`revoke execute on function public.mein_mandat() from authenticated;`, "mein_mandat sperren"));
    test.afterEach(() => sqlLokal(`grant execute on function public.mein_mandat() to authenticated;`, "mein_mandat freigeben"));

    test("nach einem Ladefehler keine Zeile, der Kasten bleibt der Weg zu /konto/bank", async ({ page }) => {
      await anmelden(page, NUTZER.clara);
      await page.goto("/konto/abrechnung");
      const kasten = page.locator("a.abr-mandat");
      await expect(kasten).toHaveAttribute("href", "/konto/bank");
      await expect(kasten.locator("b")).toHaveText("SEPA-Lastschrift");
      await expect(kasten.locator("small")).toHaveCount(0);
      await expect(page.locator("main")).not.toContainText("Noch kein Mandat");
    });
  });
});
