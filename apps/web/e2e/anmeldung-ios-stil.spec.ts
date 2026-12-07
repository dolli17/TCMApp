import { expect, test, type Page } from "@playwright/test";

/**
 * Anmeldung, Passwort, Antrag und Kein Zugang im iOS-Stil (TCM-56; Vorlage
 * apps/ios/…/Anmeldung/AnmeldeSeite.swift). Das Onboarding prüft
 * onboarding.spec.ts, weil es ein Konto mit offenem Onboarding braucht.
 *
 * Grund wie die anderen Seiten (gruppen-grund), oben das Logo, Titel fett und
 * mittig in der Systemschrift, kein Kicker. Felder als Zeilen einer Gruppe
 * mit Platzhalter, Passwort mit Auge. Breiter Haupt-Knopf, leise Verweise
 * als Text, Datenschutz · Impressum unten. Der Antrag besteht aus Gruppen
 * statt einer Karte mit Rand.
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

async function thema(page: Page, wert: "hell" | "dunkel") {
  await page.evaluate((t) => {
    localStorage.setItem("tcm-theme", t);
    document.documentElement.setAttribute("data-theme", t);
  }, wert);
}

const KARTE = ["/login", "/passwort-vergessen", "/passwort-setzen"];
const OEFFENTLICH = ["/login", "/passwort-vergessen", "/passwort-setzen", "/antrag", "/antrag/danke", "/antrag/bestaetigen", "/kein-zugang"];

for (const [geraet, viewport] of [
  ["Telefon", { width: 390, height: 844 }],
  ["Schreibtisch", { width: 1280, height: 900 }],
] as const) {
  test.describe(`Anmeldeseiten im iOS-Stil – ${geraet} (TCM-56)`, () => {
    test.use({ viewport });

    test("Rahmen: Logo, Titel mittig in der Systemschrift, kein Kicker, Gruppengrund", async ({ page }) => {
      for (const pfad of OEFFENTLICH) {
        await page.goto(pfad);
        for (const t of ["hell", "dunkel"] as const) {
          await thema(page, t);
          const grund = await page.locator(".auth").evaluate((el) => getComputedStyle(el).backgroundColor);
          expect(grund, `${pfad} ${t}`).toBe(await token(page, "--gruppen-grund"));
          // Im Dunkeln das weiße Logo
          await expect(page.locator(`.anmelde-logo img.logo-${t}`), `${pfad} ${t}`).toBeVisible();
        }
        await expect(page.locator(".auth .kicker"), pfad).toHaveCount(0);
        const titel = page.getByRole("heading", { level: 1 });
        // Login und Passwort tragen das neue Design (Titel in der Anzeigeschrift).
        if (!KARTE.includes(pfad)) await expect(titel, pfad).toHaveCSS("font-family", /^system-ui/);
        await expect(titel, pfad).toHaveCSS("font-weight", "700");
        await expect(titel, pfad).toHaveCSS("text-align", "center");
        const fuss = page.locator(".auth .rechtliches");
        await expect(fuss.getByRole("link", { name: "Datenschutz" }), pfad).toBeVisible();
        await expect(fuss.getByRole("link", { name: "Impressum" }), pfad).toBeVisible();
        // Nichts ragt seitlich aus der Seite.
        const breiter = await page.evaluate(() => document.documentElement.scrollWidth > window.innerWidth);
        expect(breiter, pfad).toBe(false);
      }
    });

    test("Anmelden: jedes Feld ein Kasten mit Beschriftung, Auge, breiter Knopf, leise Verweise", async ({ page }) => {
      await page.goto("/login");
      const gruppe = page.locator(".anmelde-gruppe");
      const email = gruppe.getByLabel("E-Mail");
      const passwort = gruppe.getByLabel("Passwort", { exact: true });
      // Die Beschriftung steht sichtbar oben im Kasten, nicht als Platzhalter.
      await expect(gruppe.getByText("E-Mail", { exact: true })).toBeVisible();
      await expect(email).not.toHaveAttribute("placeholder");
      // Das Feld selbst ohne Rand, der Kasten (Zeile) trägt Fläche und Rand.
      await expect(email).toHaveCSS("border-top-width", "0px");
      const kasten = gruppe.locator(".anmelde-zeile").first();
      await expect(kasten).toHaveCSS("background-color", await token(page, "--surf"));
      await expect(kasten).toHaveCSS("border-top-width", "1px");

      // Das Auge zeigt das Passwort und verbirgt es wieder.
      const auge = gruppe.getByRole("button", { name: "Passwort anzeigen" });
      await expect(auge).toHaveAttribute("aria-pressed", "false");
      const ziel = await auge.boundingBox();
      expect(ziel!.width).toBeGreaterThanOrEqual(44);
      expect(ziel!.height).toBeGreaterThanOrEqual(44);
      await passwort.fill("geheim");
      await auge.click();
      await expect(passwort).toHaveAttribute("type", "text");
      await expect(auge).toHaveAttribute("aria-pressed", "true");
      await auge.click();
      await expect(passwort).toHaveAttribute("type", "password");

      const knopf = page.getByRole("button", { name: "Anmelden" });
      await expect(knopf).toHaveCSS("background-color", await token(page, "--blue"));
      const k = await knopf.boundingBox();
      const g = await gruppe.boundingBox();
      expect(k!.height).toBeGreaterThanOrEqual(48);
      expect(Math.abs(k!.width - g!.width)).toBeLessThanOrEqual(2);

      const vergessen = page.getByRole("link", { name: "Passwort vergessen?" });
      await expect(vergessen).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      await expect(vergessen).toHaveCSS("color", await token(page, "--blue-ink"));
      await expect(page.getByText("Noch kein Mitglied?")).toBeVisible();
      await expect(page.getByRole("link", { name: "Antrag stellen" })).toHaveAttribute("href", "/antrag");
    });

    test("Anmelden: Fehler als Zeile der Gruppe", async ({ page }) => {
      await page.goto("/login");
      await page.getByLabel("E-Mail").fill("niemand@tcm.local");
      await page.getByLabel("Passwort", { exact: true }).fill("falsch-falsch");
      await page.getByRole("button", { name: "Anmelden" }).click();
      const fehler = page.locator(".anmelde-gruppe").getByRole("alert");
      await expect(fehler).toBeVisible({ timeout: 15_000 });
      await expect(fehler).toHaveCSS("color", await token(page, "--red-ink"));
    });

    test("Passwort vergessen: ein Feld, Haupt-Knopf, Rückweg als Text", async ({ page }) => {
      await page.goto("/passwort-vergessen");
      await expect(page.locator(".anmelde-gruppe").getByLabel("E-Mail")).toBeVisible();
      await expect(page.getByRole("button", { name: "Link anfordern" })).toHaveCSS("background-color", await token(page, "--blue"));
      await expect(page.getByRole("link", { name: "Zurück zur Anmeldung" })).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
    });

    test("Antrag: Gruppen statt Karte, Geschlecht als Segmente in der Zeile", async ({ page }) => {
      await page.goto("/antrag");
      const blatt = page.locator(".auth .sheet");
      await expect(blatt).toHaveCSS("border-top-width", "0px");
      await expect(blatt).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      const gruppe = page.locator(".auth .formraster").first();
      await expect(gruppe).toHaveCSS("background-color", await token(page, "--surf"));
      // Etikett links in der Zeile, kein Kicker in Versalien
      const etikett = gruppe.locator("label", { has: page.getByLabel("Vorname") }).locator("span").first();
      await expect(etikett).toHaveCSS("text-transform", "none");
      await expect(etikett).toHaveCSS("color", await token(page, "--ink"));
      // Alle drei Segmente sind zu sehen und wählbar (sie waren einmal 0 breit).
      for (const name of ["weiblich", "männlich", "divers"]) {
        const segment = page.locator("fieldset.geschlecht label.segment", { hasText: name });
        const box = await segment.boundingBox();
        expect(box!.width, name).toBeGreaterThan(40);
      }
      await page.getByRole("radio", { name: "divers" }).check();
      await expect(page.getByRole("radio", { name: "divers" })).toBeChecked();
      // Geburtstag als Kapsel mit deutschem Wert
      await page.getByLabel("Geburtstag").fill("2001-04-09");
      await expect(page.locator(".kapsel-feld")).toHaveAttribute("data-wert", "09.04.2001");
      await expect(page.getByRole("button", { name: "Antrag absenden" })).toHaveCSS("background-color", await token(page, "--blue"));
    });
  });
}

test.describe("Antrag bestätigen und Danke (TCM-56)", () => {
  test("Hinweise als Zeile einer Gruppe, Haupt-Knopf breit", async ({ page }) => {
    await page.goto("/antrag/bestaetigen?token=unbekannt");
    const fehler = page.locator(".anmelde-gruppe").getByRole("alert");
    await expect(fehler).toContainText("24 Stunden");
    await expect(fehler).toHaveCSS("color", await token(page, "--red-ink"));
    await expect(page.getByRole("link", { name: "Antrag neu stellen" })).toHaveCSS("background-color", await token(page, "--blue"));

    await page.goto("/antrag/danke");
    const ok = page.locator(".anmelde-gruppe").getByRole("status");
    await expect(ok).toContainText("Wir haben dir eine E-Mail");
    await expect(ok).toHaveCSS("color", await token(page, "--green-ink"));
  });
});
