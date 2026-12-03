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

/** Eine Zeile: Etikett links (17, ink, ohne Versalien), Feld rechts daneben ohne Fläche und Rand. */
async function istZeile(page: Page, zeile: Locator, feld: Locator) {
  const etikett = zeile.locator("> span").first();
  await expect(etikett).toHaveCSS("font-size", "17px");
  await expect(etikett).toHaveCSS("text-transform", "none");
  await expect(etikett).toHaveCSS("color", await token(page, "--ink"));
  expect(await etikett.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);

  await expect(feld).toHaveCSS("border-top-width", "0px");
  await expect(feld).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");

  // Etikett und Feld stehen nebeneinander, nicht übereinander.
  const a = (await etikett.boundingBox())!;
  const b = (await feld.boundingBox())!;
  expect(b.x).toBeGreaterThan(a.x + a.width - 1);
  expect(Math.abs(a.y + a.height / 2 - (b.y + b.height / 2))).toBeLessThan(12);
}

/** Das Formular als Gruppe: Fläche surf, Rand 1 in rahmen, Radius der Gruppe. */
async function istFormGruppe(page: Page, gruppe: Locator) {
  await expect(gruppe).toHaveCSS("border-top-width", "1px");
  await expect(gruppe).toHaveCSS("border-top-color", await token(page, "--rahmen"));
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

/** Eine Kapsel für Datum oder Uhrzeit: grau, rund, Text in deutscher Schreibweise. */
async function istKapsel(kapsel: Locator, text: string | RegExp) {
  await expect(kapsel).toHaveAttribute("data-wert", text);
  await expect(kapsel).not.toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
  await expect(kapsel).toHaveCSS("border-top-left-radius", "17px");
  // Das native Feld liegt unsichtbar darüber.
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

      test("Meine Daten: Gruppe mit Zeilen, Etikett links, keine Kicker", async ({ page }) => {
        await anmelden(page, NUTZER.mitglied);
        await page.goto("/konto/daten");
        await hell(page);

        const gruppe = page.locator("main .formraster").first();
        await istFormGruppe(page, gruppe);
        const zeile = gruppe.locator("label", { hasText: "Vorname" });
        await istZeile(page, zeile, page.getByLabel("Vorname"));
        await istZeile(page, gruppe.locator("label", { hasText: "Ort" }), page.getByLabel("Ort"));

        // Keine 52er-Pille mehr: die Zeile ist mindestens 44 hoch, das Feld darin flacher.
        expect((await zeile.boundingBox())!.height).toBeGreaterThanOrEqual(44);
        expect((await page.getByLabel("Vorname").boundingBox())!.height).toBeLessThan(52);

        // Fokus bleibt sichtbar.
        await page.getByLabel("Vorname").focus();
        await expect(page.getByLabel("Vorname")).toHaveCSS("outline-style", "solid");
      });
    });
  }

  test.describe("Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Neue Veranstaltung: Datum und Uhrzeit als Kapsel mit deutschem Wert", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen/neu");
      await hell(page);

      // Titel und Beschreibung stehen jetzt mit Beginn, Ende und Ort in einer Gruppe.
      const gruppe = page.locator("main .formraster").first();
      await istFormGruppe(page, gruppe);
      await istZeile(page, gruppe.locator("label", { hasText: "Titel" }), page.getByLabel("Titel"));

      const beginn = gruppe.locator("label", { hasText: "Beginn" }).locator(".kapsel-feld");
      await istKapsel(beginn, "Datum wählen");
      await expect(beginn).toHaveCSS("color", await token(page, "--muted"));
      await page.getByLabel("Beginn", { exact: true }).fill("2026-12-18T18:30");
      await istKapsel(beginn, "18.12.2026, 18:30");
      await expect(beginn).toHaveCSS("color", await token(page, "--ink"));
      // Das native Feld trägt den Wert weiter im Format des Browsers.
      await expect(page.getByLabel("Beginn", { exact: true })).toHaveValue("2026-12-18T18:30");

      // Die Kapsel steht rechts in der Zeile.
      const zeile = (await gruppe.locator("label", { hasText: "Beginn" }).boundingBox())!;
      const kapsel = (await beginn.boundingBox())!;
      expect(zeile.x + zeile.width - (kapsel.x + kapsel.width)).toBeLessThan(24);

      // Ja/Nein: Schalter rechts vom Text, keine eckigen Häkchen.
      const schalter = page.getByRole("switch", { name: "Mitglieder melden sich an" });
      const text = page.locator("label.schalter", { hasText: "Mitglieder melden sich an" }).locator("span");
      expect((await schalter.boundingBox())!.x).toBeGreaterThan((await text.boundingBox())!.x);
      await expect(schalter).toHaveCSS("border-top-left-radius", "16px");
    });

    test("Protokoll: Auswahl als Menüzeile, Datum als Kapsel, auch aus der Adresse", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/einstellungen/protokoll?von=2026-11-01");
      await hell(page);

      const bereich = page.getByLabel("Bereich");
      await expect(bereich).toHaveCSS("color", await token(page, "--muted"));
      await expect(bereich).toHaveCSS("text-align", "right");
      await expect(bereich).toHaveCSS("border-top-width", "0px");

      // Der Wert aus der Adresse steht deutsch in der Kapsel (ungesteuertes Feld).
      const von = page.locator("label", { hasText: "Von" }).locator(".kapsel-feld");
      await istKapsel(von, "01.11.2026");
      await page.getByLabel("Bis").fill("2026-11-30");
      await istKapsel(page.locator("label", { hasText: "Bis" }).locator(".kapsel-feld"), "30.11.2026");

      // Zurücksetzen leert Feld und Kapsel, auch ohne neues Laden der Seite.
      await page.getByRole("link", { name: "Zurücksetzen" }).click();
      await page.waitForURL((u) => !u.search.includes("von="));
      await istKapsel(page.locator("label", { hasText: "Von" }).locator(".kapsel-feld"), "Datum wählen");
      await expect(page.getByRole("textbox", { name: "Von" })).toHaveValue("");
    });

    test("Suche: graue Fläche ohne Rand, das Feld darin ohne eigenen Abstand", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      await hell(page);

      const suche = page.locator("main .suchfeld").first();
      await expect(suche).toHaveCSS("border-top-width", "0px");
      await expect(suche).not.toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      const feld = suche.locator("input");
      await expect(feld).toHaveCSS("padding-left", "0px");
      await expect(feld).toHaveCSS("border-top-width", "0px");
    });

    test("Buchungsregeln: Uhrzeit als Kapsel, Feld rechts ohne Rand", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze");
      await hell(page);

      const oeffnung = page.locator(".einstellung", { hasText: "Öffnungszeit" }).locator(".kapsel-feld");
      await istKapsel(oeffnung, /^\d{2}:\d{2}$/);
      const raster = page.getByLabel("Buchungsraster in Minuten");
      await expect(raster).toHaveCSS("border-top-width", "0px");
      await expect(raster).toHaveCSS("text-align", "right");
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
