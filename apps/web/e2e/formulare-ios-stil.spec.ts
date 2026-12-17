import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Formularfelder als Zeilen wie in iOS (TCM-54; docs/design/ios-stil.md,
 * Abschnitt 2: Formularzeile, Datum und Uhrzeit, Auswahl, Ja/Nein,
 * Feldfehler).
 *
 * Geprüft wird das Aussehen: das Formular ist eine Gruppe mit Rand, jedes Feld
 * eine Zeile mit dem Etikett links in der Systemschrift und der Eingabe rechts
 * ohne Fläche und Rand. Datum und Uhrzeit stehen als graue Kapsel mit dem Wert
 * in deutscher Schreibweise, auch wenn der Browser englisch eingestellt ist.
 * Was die Formulare tun, prüfen konto, veranstaltungen, protokoll und
 * plaetze-serien.
 */

async function hell(page: Page) {
  await page.evaluate(() => {
    localStorage.setItem("tcm-theme", "hell");
    document.documentElement.setAttribute("data-theme", "hell");
  });
}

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

/** Datum im neuen Design (Kastenfeld, Kapselleiste): deutscher Wert, natives Feld unsichtbar darüber. */
async function istDatumswert(kapsel: Locator, text: string | RegExp) {
  await expect(kapsel).toHaveAttribute("data-wert", text);
  await expect(kapsel.locator("input")).toHaveCSS("opacity", "0");
}

test.describe("Formularfelder im iOS-Stil (TCM-54)", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  for (const [geraet, viewport] of [
    ["Telefon", { width: 390, height: 844 }],
    ["Schreibtisch", { width: 1440, height: 900 }],
  ] as const) {
    test.describe(`${geraet}`, () => {
      test.use({ viewport });

    });
  }

  test.describe("Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Neue Veranstaltung: Kastenfelder, Datum mit deutschem Wert", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen/neu");
      await hell(page);

      // Neues Design: jedes Feld ein Kasten mit Rand, die Beschriftung oben darin.
      const gruppe = page.locator("main .formraster").first();
      const titelKasten = gruppe.locator("label", { hasText: "Titel" });
      await expect(titelKasten).toHaveCSS("border-top-width", "1px");
      await expect(titelKasten).toHaveCSS("border-top-left-radius", "14px");
      await expect(page.getByLabel("Titel")).toHaveCSS("text-align", "left");

      // Datum und Uhrzeit als zwei Werte wie in iOS (TCM-90).
      const beginn = gruppe.locator("label", { hasText: "Beginn" }).locator(".kapsel-feld:not(.kapsel-zeit)");
      await istDatumswert(beginn, "Datum wählen");
      await expect(beginn).toHaveCSS("color", await token(page, "--muted"));
      await page.getByLabel("Beginn", { exact: true }).fill("2026-12-18T18:30");
      await istDatumswert(beginn, "18.12.2026");
      // Deutsche Anzeige, beim Bearbeiten das native Feld für Safari.
      await istDatumswert(gruppe.locator("label", { hasText: "Beginn" }).locator(".kapsel-zeit"), "18:30");
      await page.getByLabel("Uhrzeit Beginn").focus();
      await expect(page.getByLabel("Uhrzeit Beginn")).toHaveValue("18:30");
      await expect(page.getByLabel("Uhrzeit Beginn")).toHaveCSS("opacity", "1");
      await expect(beginn).toHaveCSS("color", await token(page, "--ink"));
      // Das native Feld trägt den Wert weiter im Format des Browsers.
      await expect(page.getByLabel("Beginn", { exact: true })).toHaveValue("2026-12-18T18:30");

      // Beginn und Ende stehen am Schreibtisch nebeneinander.
      const b = (await gruppe.locator("label", { hasText: "Beginn" }).boundingBox())!;
      const e = (await gruppe.locator("label", { hasText: "Ende" }).boundingBox())!;
      expect(Math.abs(b.y - e.y)).toBeLessThan(2);

      // Ja/Nein: Schalter rechts vom Text, keine eckigen Häkchen.
      const schalter = page.getByRole("switch", { name: "Mitglieder melden sich an" });
      const text = page.locator("label.schalter", { hasText: "Mitglieder melden sich an" }).locator("span");
      expect((await schalter.boundingBox())!.x).toBeGreaterThan((await text.boundingBox())!.x);
      await expect(schalter).toHaveCSS("border-top-left-radius", "13px");
      await expect(schalter).toHaveCSS("width", "44px");
    });

    test("Protokoll: Auswahl als Kapsel, Datum mit deutschem Wert, auch aus der Adresse", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/einstellungen/protokoll?von=2026-11-01");
      await hell(page);

      const bereich = page.getByLabel("Bereich");
      await expect(bereich).toHaveCSS("color", await token(page, "--ink"));
      await expect(bereich).toHaveCSS("border-top-width", "1px");
      await expect(bereich).toHaveCSS("border-top-left-radius", "999px");

      // Der Wert aus der Adresse steht deutsch in der Kapsel (ungesteuertes Feld).
      const von = page.locator("label", { hasText: "Von" }).locator(".kapsel-feld");
      await istDatumswert(von, "01.11.2026");
      await page.getByLabel("Bis").fill("2026-11-30");
      await istDatumswert(page.locator("label", { hasText: "Bis" }).locator(".kapsel-feld"), "30.11.2026");

      // Zurücksetzen leert Feld und Kapsel, auch ohne neues Laden der Seite.
      await page.getByRole("link", { name: "Zurücksetzen" }).click();
      await page.waitForURL((u) => !u.search.includes("von="));
      await istDatumswert(page.locator("label", { hasText: "Von" }).locator(".kapsel-feld"), "Datum wählen");
      await expect(page.getByRole("textbox", { name: "Von" })).toHaveValue("");
    });

    test("Feldfehler: roter Fußtext ohne roten Rand", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto/daten");
      await hell(page);

      // Ein Fehler, wie ihn die Formulare unter ein Feld schreiben.
      const feld = page.getByLabel("Vorname");
      await feld.evaluate((e) => {
        e.setAttribute("aria-invalid", "true");
        const fehler = document.createElement("span");
        fehler.className = "feldfehler";
        fehler.textContent = "Bitte ausfüllen.";
        e.after(fehler);
      });
      const fehler = page.locator(".feldfehler", { hasText: "Bitte ausfüllen." });
      await expect(fehler).toHaveCSS("font-size", "13px");
      await expect(fehler).toHaveCSS("color", await token(page, "--red-ink"));
      await expect(feld).toHaveCSS("border-top-width", "0px");
      // Der Fehler steht unter der Zeile, nicht neben dem Feld.
      expect((await fehler.boundingBox())!.y).toBeGreaterThan((await feld.boundingBox())!.y);
    });
  });
});
