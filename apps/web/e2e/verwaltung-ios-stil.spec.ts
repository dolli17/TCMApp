import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, MITGLIED_ID, NUTZER, PASSWORT } from "./hilfen";

/**
 * Verwaltung im iOS-Stil (TCM-44, Teil 1: Übersicht und Mitglieder;
 * docs/design/ios-stil.md, Abschnitt 4 „Nur im Web“).
 *
 * Geprüft werden die Bausteine, die die Vorgabe nennt: großer Titel ohne
 * Kennzeile, gruppierte Listen ohne Rand und Schatten, Zeilen in der
 * Systemschrift, Segment statt Reiter, Tabellen als Gruppe, Listen höchstens
 * 720 breit. Was die Seiten tun, prüfen mitglieder, mitglieder-verwaltung,
 * mannschaft und onboarding.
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

/** Eine Gruppe: Fläche ohne Rand und Schatten, Radius der Gruppe (25). */
async function istGruppe(gruppe: Locator) {
  await expect(gruppe).toHaveCSS("border-top-width", "0px");
  await expect(gruppe).toHaveCSS("box-shadow", "none");
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

/** Großer Titel: 34/700 in der Systemschrift, keine Kennzeile darüber. */
async function grosserTitel(page: Page, text: string) {
  const titel = page.locator("main h1.pagetitle");
  await expect(titel).toHaveText(text);
  await expect(titel).toHaveCSS("font-size", "34px");
  await expect(titel).toHaveCSS("font-weight", "700");
  expect(await titel.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/system-ui/);
  await expect(page.locator("main header .kicker")).toHaveCount(0);
}

test.describe("Verwaltung im iOS-Stil (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Übersicht: großer Titel mit Datum, Kennzahlen und Aufgaben als Gruppen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin");
      await hell(page);

      await grosserTitel(page, "Verwaltung");
      // Das Datum steht als Unterzeile unter dem Titel, nicht darüber.
      const heute = new Intl.DateTimeFormat("de-DE", {
        weekday: "long", day: "numeric", month: "long", timeZone: "Europe/Berlin",
      }).format(new Date());
      await expect(page.locator("main header .unterzeile")).toHaveText(heute);

      // Kennzahlen: Kachel ohne Rand, Zahl als große Zahl (34, gleich breit)
      const mitglieder = page.locator(".kennzahl", { hasText: "Mitglieder" }).first();
      await istGruppe(mitglieder);
      const wert = mitglieder.locator(".wert");
      await expect(wert).toHaveCSS("font-size", "34px");
      await expect(wert).toHaveCSS("font-variant-numeric", "tabular-nums");

      // Bezeichnung der Kennzahl in der Systemschrift, ohne Versalien
      await expect(mitglieder.locator(".label")).toHaveCSS("text-transform", "none");

      // Die dringendste Aufgabe ist eine Gruppe (ohne Rand, Radius 25) ohne
      // Zierlinien; ihr Titel als Summe (22/700).
      const aufgabe = page.locator(".aufgabe-gross");
      if (await aufgabe.count()) {
        await istGruppe(aufgabe);
        await expect(aufgabe.locator(".linien")).toHaveCount(0);
        await expect(aufgabe.locator(".titel")).toHaveCSS("font-size", "22px");
        await expect(aufgabe.locator(".kicker")).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      }
    });

    test("Mitglieder: Segment, Suche, Filter-Kapseln und Zeilen in der Systemschrift", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      await hell(page);

      await grosserTitel(page, "Mitglieder");
      // Segment statt Reiter
      const segment = page.getByRole("navigation", { name: "Mitglieder" });
      await expect(segment).toHaveClass(/segtoggle/);
      await expect(segment.getByRole("link")).toHaveText(["Alle", /^Anträge/, "Mannschaften"]);

      // Suchfeld wie in iOS: graue Fläche ohne Rand
      await expect(page.locator(".suchfeld")).toHaveCSS("border-top-width", "0px");
      // Filter als Kapseln: gewählt in blue, sonst ohne Rand
      const filter = page.getByRole("navigation", { name: "Filter" });
      const gewaehlt = filter.locator('a[aria-current="true"]');
      await expect(gewaehlt).toHaveText("Alle");
      await expect(gewaehlt).toHaveCSS("background-color", await token(page, "--blue"));
      await expect(filter.getByRole("link", { name: "Jugend" })).toHaveCSS("border-top-width", "0px");

      // Liste als Gruppe, Zeile mit Titel 17/600, Chevron in line-2
      const liste = page.getByRole("list", { name: "Mitglieder" });
      await istGruppe(liste);
      const zeile = liste.locator(".listenzeile").first();
      const titel = zeile.locator(".titel");
      await expect(titel).toHaveCSS("font-size", "17px");
      await expect(titel).toHaveCSS("font-weight", "600");
      expect((await zeile.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      // Die Trennlinie beginnt am Namen, nicht am Rand (16 + Avatar 40 + 12).
      const linie = await liste.locator("> li").nth(1).evaluate((e) => getComputedStyle(e, "::before").left);
      expect(linie).toBe("68px");
      // Bestand ohne Versalien
      await expect(page.locator(".bestand-wahl > span")).toHaveCSS("text-transform", "none");
    });

    test("Anträge und Mannschaften: Listen höchstens 720 breit", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      for (const [pfad, titel] of [
        ["/admin/mitglieder/antraege", "Aufnahmeanträge"],
        ["/admin/mitglieder/mannschaften", "Mannschaften"],
      ] as const) {
        await page.goto(pfad);
        await grosserTitel(page, titel);
        const breite = (await page.locator("main .verwaltung").boundingBox())!.width;
        expect(breite, pfad).toBeLessThanOrEqual(720);
        expect(breite, pfad).toBeGreaterThan(600);
      }
    });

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

    test("Mitglieder: gewählter Filter in blue, Gruppe in surf", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      const gewaehlt = page.getByRole("navigation", { name: "Filter" }).locator('a[aria-current="true"]');
      await expect(gewaehlt).toHaveCSS("background-color", await token(page, "--blue"));
      await expect(gewaehlt).toHaveCSS("color", await token(page, "--on-brand"));
      const liste = page.getByRole("list", { name: "Mitglieder" });
      await istGruppe(liste);
      await expect(liste).toHaveCSS("background-color", await token(page, "--surf"));
    });
  });

  test.describe("am Telefon", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("Übersicht: Bereiche als Gruppe mit Symbol-Kacheln in blue", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin");
      await hell(page);

      await grosserTitel(page, "Verwaltung");
      const bereiche = page.getByRole("navigation", { name: "Bereiche der Verwaltung" });
      await istGruppe(bereiche);
      const kachel = bereiche.locator(".symbolkachel").first();
      await expect(kachel).toHaveCSS("width", "29px");
      await expect(kachel).toHaveCSS("border-top-left-radius", "7px");
      await expect(kachel).toHaveCSS("background-color", await token(page, "--blue"));

      // Rückweg in eine Unterseite und zurück
      await bereiche.getByRole("link", { name: /^Mitglieder/ }).click();
      await page.waitForURL(/\/admin\/mitglieder$/);
      const zurueck = page.getByRole("link", { name: "‹ Verwaltung" });
      await expect(zurueck).toBeVisible();
      expect((await zurueck.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    });
  });
});
