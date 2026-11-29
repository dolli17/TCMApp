import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Kiosk im iOS-Stil (TCM-45; docs/design/ios-stil.md, „Nur im Web“).
 *
 * Der Kiosk bleibt immer dunkel und dreispaltig, Kacheln, Listen, Knöpfe und
 * Stepper haben die Formen aus Abschnitt 2, Schrift ist die Systemschrift.
 * Was der Kiosk tut (Namen suchen, buchen, danach leer), prüfen ablaeufe und
 * getraenke-korb.
 *
 * Geprüft wird im Querformat eines Tablets, so wie das Gerät an der Theke
 * steht.
 */

// Farben aus .immer-dunkel (packages/ui/src/tokens.css), wie der Browser sie ausgibt.
const DUNKEL = {
  grund: "rgb(7, 17, 29)",
  surf: "rgb(14, 26, 41)",
  blue: "rgb(36, 120, 190)",
  blueSoft: "rgba(58, 155, 224, 0.18)",
};

async function kioskOeffnen(page: Page) {
  await anmelden(page, NUTZER.kiosk);
  await expect(page).toHaveURL(/\/kiosk/);
  await expect(page.locator(".kiosk")).toBeVisible();
}

/** Eine Gruppe: Fläche in surf ohne Rand und Schatten, Radius der Gruppe (25). */
async function istGruppe(gruppe: Locator) {
  await expect(gruppe).toHaveCSS("background-color", DUNKEL.surf);
  await expect(gruppe).toHaveCSS("border-top-width", "0px");
  await expect(gruppe).toHaveCSS("box-shadow", "none");
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

test.describe("Kiosk im iOS-Stil (TCM-45)", () => {
  test.skip(!NUTZER.kiosk || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1180, height: 820 }, hasTouch: true });

  for (const schema of ["light", "dark"] as const) {
    test(`bleibt dunkel, auch wenn das Tablet ${schema === "light" ? "hell" : "dunkel"} ist`, async ({ page }) => {
      await page.emulateMedia({ colorScheme: schema });
      await kioskOeffnen(page);
      // Auch die ausdrückliche Wahl „hell“ ändert am Kiosk nichts.
      await page.evaluate(() => document.documentElement.setAttribute("data-theme", "hell"));

      const kiosk = page.locator(".kiosk");
      await expect(kiosk).toHaveCSS("background-color", DUNKEL.grund);
      await expect(kiosk).toHaveCSS("color-scheme", "dark");
      // Auf dunklem Grund das weiße Logo
      await expect(page.locator(".kiosk-kopf .logo-dunkel")).toBeVisible();
      await expect(page.locator(".kiosk-kopf .logo-hell")).toBeHidden();
      // Auch die Spalte „Eintragen“ ist dunkel, keine helle Insel mehr.
      await istGruppe(page.locator(".kiosk-eintragen"));
    });
  }

  test("drei Spalten nebeneinander, großer Titel in der Systemschrift", async ({ page }) => {
    await kioskOeffnen(page);

    const spalten = [page.locator(".kiosk-wer"), page.locator(".kiosk-was"), page.locator(".kiosk-eintragen")];
    const boxen = await Promise.all(spalten.map((s) => s.boundingBox()));
    expect(boxen.every(Boolean)).toBe(true);
    const [wer, was, eintragen] = boxen.map((b) => b!);
    expect(wer.x + wer.width).toBeLessThanOrEqual(was.x);
    expect(was.x + was.width).toBeLessThanOrEqual(eintragen.x);
    // Alle drei passen ohne Scrollen auf den Schirm
    expect(eintragen.x + eintragen.width).toBeLessThanOrEqual(1180);

    const titel = page.getByRole("heading", { level: 1, name: "Getränke an der Theke" });
    await expect(titel).toHaveCSS("font-size", "34px");
    await expect(titel).toHaveCSS("font-weight", "700");
    for (const el of [titel, page.locator(".kiosk-kacheln .name").first(), page.getByPlaceholder("Name eingeben…")]) {
      expect(await el.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
    }

    // „Von vorn“ ist ein Zweit-Knopf als Pille (blueSoft, ohne Rand).
    const vonVorn = page.getByRole("button", { name: "Von vorn" });
    await expect(vonVorn).toHaveCSS("background-color", DUNKEL.blueSoft);
    await expect(vonVorn).toHaveCSS("border-top-width", "0px");
    expect((await vonVorn.boundingBox())!.height).toBeGreaterThanOrEqual(48);
  });

  test("Suche ohne Rand, Treffer als gruppierte Liste, gewählt in blue", async ({ page }) => {
    await kioskOeffnen(page);

    const feld = page.locator(".kiosk-suche");
    await expect(feld).toHaveCSS("border-top-width", "0px");
    await page.getByPlaceholder("Name eingeben…").fill("Mitspiel");

    const liste = page.locator(".kiosk-treffer");
    const zeilen = liste.locator("button");
    await expect(zeilen.first()).toBeVisible();
    await istGruppe(liste);
    // Zeilen ohne eigenen Rand und mindestens 48 hoch (Finger)
    await expect(zeilen.first()).toHaveCSS("border-top-width", "0px");
    expect((await zeilen.first().boundingBox())!.height).toBeGreaterThanOrEqual(48);
    // Trennlinie ab dem Namen, nicht über die volle Breite
    if ((await zeilen.count()) > 1) {
      const einzug = await zeilen.nth(1).evaluate((e) => getComputedStyle(e, "::before").left);
      expect(parseFloat(einzug)).toBeGreaterThan(40);
    }

    const max = zeilen.filter({ hasText: "Max" });
    await max.click();
    await expect(max).toHaveAttribute("aria-pressed", "true");
    await expect(max.locator(".avatar")).toHaveCSS("background-color", DUNKEL.blue);
  });

  test("Kacheln ohne Rand, Stepper wie in iOS: Plus, dann Kapsel −/Zahl/+", async ({ page }) => {
    await kioskOeffnen(page);

    const eintrag = page.locator(".kiosk-kacheln li").first();
    const kachel = eintrag.locator(".kachel-knopf");
    await istGruppe(kachel);

    // Ohne Menge: ein gefülltes Plus in blue, kein Minus
    const plus = eintrag.locator(".kiosk-plus");
    await expect(plus).toBeVisible();
    await expect(plus).toHaveCSS("background-color", DUNKEL.blue);
    await expect(eintrag.getByRole("button", { name: /eins weniger/ })).toHaveCount(0);

    // Tippen auf das Plus zählt eins dazu: es lässt den Klick zur Kachel
    // durch (pointer-events: none), deshalb ohne Prüfung auf das Ziel.
    await plus.click({ force: true });
    const kapsel = eintrag.locator(".kiosk-stepper");
    await expect(kapsel).toBeVisible();
    await expect(kapsel).toHaveCSS("background-color", DUNKEL.blueSoft);
    await expect(kapsel.locator(".zahl")).toHaveText("1");
    await expect(plus).toHaveCount(0);
    // Gewählt: Ring in blue, die Kachel behält ihre Größe
    await expect(kachel).toHaveCSS("box-shadow", /inset/);

    // Das Plus der Kapsel zählt weiter, das Minus nimmt weg.
    await kapsel.locator(".plus").click({ force: true });
    await expect(kapsel.locator(".zahl")).toHaveText("2");
    const weniger = eintrag.getByRole("button", { name: /eins weniger/ });
    const box = (await weniger.boundingBox())!;
    expect(box.height).toBeGreaterThanOrEqual(44);
    expect(box.width).toBeGreaterThanOrEqual(44);
    // Das Minus liegt unter der Mitte der Kachel: ein Tipp mitten auf eine
    // gewählte Kachel zählt dazu und nimmt nie weg.
    const flaeche = (await kachel.boundingBox())!;
    expect(box.y).toBeGreaterThan(flaeche.y + flaeche.height / 2);
    await kachel.click();
    await expect(kapsel.locator(".zahl")).toHaveText("3");
    await weniger.click();
    await expect(kapsel.locator(".zahl")).toHaveText("2");
    await weniger.click();
    await expect(kapsel.locator(".zahl")).toHaveText("1");
    await weniger.click();
    await expect(eintrag.locator(".kiosk-plus")).toBeVisible();
    await expect(page.locator(".kiosk-eintragen .posten li")).toHaveCount(0);
  });

  test("mit dem Finger: Tippen aufs Plus zählt dazu, langes Drücken nimmt weg", async ({ page }) => {
    await kioskOeffnen(page);
    const eintrag = page.locator(".kiosk-kacheln li").first();
    const kachel = eintrag.locator(".kachel-knopf");
    const zahl = eintrag.locator(".kiosk-stepper .zahl");

    // Tippen mitten aufs gefüllte Plus: der Tipp fällt auf die Kachel durch.
    const plus = (await eintrag.locator(".kiosk-plus").boundingBox())!;
    await page.touchscreen.tap(plus.x + plus.width / 2, plus.y + plus.height / 2);
    await expect(zahl).toHaveText("1");
    // Und aufs Plus der Kapsel
    const kapselPlus = (await eintrag.locator(".kiosk-stepper .plus").boundingBox())!;
    await page.touchscreen.tap(kapselPlus.x + kapselPlus.width / 2, kapselPlus.y + kapselPlus.height / 2);
    await expect(zahl).toHaveText("2");

    // Der Name des Knopfs beginnt mit dem sichtbaren Text (WCAG 2.5.3).
    await expect(kachel).toHaveAccessibleName(/^\S.* \d+,\d{2}\s€ hinzufügen, 2 gewählt$/);

    // Langes Drücken auf die Kachel (über 500 ms) nimmt eins weg.
    const box = (await kachel.boundingBox())!;
    await page.mouse.move(box.x + 30, box.y + 20);
    await page.mouse.down();
    await page.waitForTimeout(800);
    await page.mouse.up();
    await expect(zahl).toHaveText("1");

    await page.getByRole("button", { name: "Von vorn" }).click();
  });

  test("Eintragen: Posten als Zeilen, Summe als große Zahl, Haupt-Knopf als Pille", async ({ page }) => {
    await kioskOeffnen(page);
    await page.getByPlaceholder("Name eingeben…").fill("Mitspiel");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Max" }).click();
    await page.locator(".kiosk-kacheln .kachel-knopf").first().click();

    const spalte = page.locator(".kiosk-eintragen");
    const posten = spalte.locator(".posten li");
    await expect(posten).toHaveCount(1);
    expect((await posten.first().boundingBox())!.height).toBeGreaterThanOrEqual(44);

    const summe = spalte.locator(".zusammen b");
    await expect(summe).toHaveCSS("font-size", "34px");
    await expect(summe).toHaveCSS("font-variant-numeric", "tabular-nums");
    await expect(spalte.locator(".zusammen span")).toHaveCSS("text-transform", "uppercase");

    const los = page.getByRole("button", { name: /^Für .+ eintragen$/ });
    await expect(los).toBeEnabled();
    await expect(los).toHaveCSS("background-color", DUNKEL.blue);
    const box = (await los.boundingBox())!;
    expect(box.height).toBeGreaterThanOrEqual(56);
    // Pille: Radius mindestens die halbe Höhe
    expect(parseFloat(await los.evaluate((e) => getComputedStyle(e).borderTopLeftRadius))).toBeGreaterThanOrEqual(
      box.height / 2,
    );

    // Nicht buchen - von vorn.
    await page.getByRole("button", { name: "Von vorn" }).click();
    await expect(posten).toHaveCount(0);
  });

  test("axe findet keine schweren Verstöße, auch mit gewählten Getränken", async ({ page }) => {
    await kioskOeffnen(page);
    await page.getByPlaceholder("Name eingeben…").fill("Mitspiel");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Max" }).click();
    await page.locator(".kiosk-kacheln .kachel-knopf").first().click();

    const ergebnis = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
    const schwer = ergebnis.violations
      .filter((v) => v.impact === "critical" || v.impact === "serious")
      .map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
    expect(schwer).toEqual([]);

    await page.getByRole("button", { name: "Von vorn" }).click();
  });
});
