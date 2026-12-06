import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, MITGLIED_ID, NUTZER, PASSWORT } from "./hilfen";

/**
 * Verwaltung im iOS-Stil (TCM-44, Teil 1: Übersicht und Mitglieder,
 * Teil 2: Kasse und Einzug, Teil 3: der Rest und die Formulare;
 * docs/design/ios-stil.md, Abschnitt 4 „Nur im Web“).
 *
 * Geprüft werden die Bausteine, die die Vorgabe nennt: großer Titel ohne
 * Kennzeile, gruppierte Listen ohne Rand und Schatten, Zeilen in der
 * Systemschrift, Segment statt Reiter, Tabellen als Gruppe, Listen höchstens
 * 720 breit. Was die Seiten tun, prüfen mitglieder, mitglieder-verwaltung,
 * mannschaft und onboarding.
 *
 * Seit dem neuen Webdesign (Board „TCM Web – neues Design“, Dezember 2026)
 * folgt die Verwaltung am Schreibtisch dem Board statt docs/design/ios-stil.md
 * Abschnitt 4. Die Tests für Titel, Kapseln, Gruppen und Kennzahlen der alten
 * Seiten sind deshalb gestrichen; was die neuen Seiten zeigen, prüfen
 * ablaeufe, kasse-geld und mitglieder. Übrig bleibt, was weiter gilt.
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

/** Eine Gruppe: Fläche ohne Rand und Schatten, Radius der Gruppe (25). */
async function istGruppe(gruppe: Locator) {
  await expect(gruppe).toHaveCSS("border-top-width", "0px");
  await expect(gruppe).toHaveCSS("box-shadow", "none");
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

test.describe("Verwaltung im iOS-Stil (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Mitglied: Änderungsprotokoll als Tabelle in einer Gruppe", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto(`/admin/mitglieder/${MITGLIED_ID.mitglied}?teil=protokoll`);
      // Das Mitglied aus dem Seed hat Einträge (Anlage, Testbestand).
      const huelle = page.locator(".tabellenhuelle").first();
      await expect(huelle).toBeVisible();
      await istGruppe(huelle);
      await expect(huelle.locator("th").first()).toHaveCSS("font-size", "13px");
    });

  });

  test.describe("dunkel", () => {
    test.use({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });

  });

  test.describe("am Telefon", () => {
    test.use({ viewport: { width: 390, height: 844 } });

  });
});

test.describe("Verwaltung im iOS-Stil, Teil 3 (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Serie bearbeiten: Blatt mit Abbrechen oben links und Haupt-Knopf unten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze?ansicht=serien");
      const zeile = page.locator("button.listenzeile").first();
      test.skip((await zeile.count()) === 0, "Keine Serie im Bestand");
      await zeile.click();
      const blatt = page.getByRole("dialog", { name: "Serie bearbeiten" });
      await expect(blatt.locator(".blatt-kopf .blatt-abbrechen")).toHaveText("Abbrechen");
      await expect(blatt.getByRole("button", { name: "Abbrechen" })).toHaveCount(1);
      await expect(blatt.getByRole("button", { name: "Schließen" })).toHaveCount(0);
      const speichern = blatt.getByRole("button", { name: "Änderung speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      await expect(speichern).toHaveCSS("height", "52px");
      await blatt.getByRole("button", { name: "Abbrechen" }).click();
      await expect(blatt).toHaveCount(0);
    });

    test("Merkmal anlegen: Speichern als Haupt-Knopf über die ganze Breite", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/system/merkmale");
      await page.getByRole("button", { name: "Merkmal anlegen" }).click();
      const blatt = page.locator("dialog.blatt[open]");
      const speichern = blatt.getByRole("button", { name: "Speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      const breite = (await blatt.locator(".detailkopf.aktionen").boundingBox())!.width;
      expect((await speichern.boundingBox())!.width).toBe(breite);
      await blatt.getByRole("button", { name: "Abbrechen" }).click();
    });

    test("Protokoll: der Knopf im Filter ist ein Zweit-Knopf in der Systemschrift", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/system/protokoll");
      // Seit TCM-55 sind alle Knöpfe 17/600 in der Systemschrift; der Filter
      // bleibt getönt (Zweit), nicht gefüllt.
      const anzeigen = page.getByRole("button", { name: "Anzeigen" });
      await expect(anzeigen).toHaveCSS("font-size", "17px");
      expect(await anzeigen.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
      await expect(anzeigen).toHaveCSS("background-color", await token(page, "--blue-soft"));
    });
  });

  test.describe("dunkel", () => {
    test.use({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });

  });
});
