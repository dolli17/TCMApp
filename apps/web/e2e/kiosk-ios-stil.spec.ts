import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmeldenImFormular, NUTZER, PASSWORT } from "./hilfen";

/**
 * Kiosk im neuen Design (TCM-45; docs/design/ios-stil.md, „Nur im Web“).
 *
 * Dreispaltig und seit Dezember 2026 hell wie die übrigen Seiten: Kacheln,
 * Trefferliste und Kasse sind weiße Karten mit feinem Rand, Titel in der
 * Anzeigeschrift. Stepper und Fingerziele wie in iOS.
 * Was der Kiosk tut (Namen suchen, buchen, danach leer), prüfen ablaeufe und
 * getraenke-korb.
 *
 * Geprüft wird im Querformat eines Tablets, so wie das Gerät an der Theke
 * steht.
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

/**
 * Gemessene Länge auf Hundertstel gerundet. Liegt ein Element auf einer krummen
 * Position, meldet der Browser für 52 px auch einmal 51,99998.
 */
function px(laenge: number): number {
  return Math.round(laenge * 100) / 100;
}

async function kioskOeffnen(page: Page) {
  await anmeldenImFormular(page, NUTZER.kiosk);
  await expect(page).toHaveURL(/\/kiosk/);
  await expect(page.locator(".kiosk")).toBeVisible();
}

/** Eine Karte: Fläche in surf mit feinem Rand, ohne harten Schatten. */
async function istKarte(page: Page, karte: Locator) {
  await expect(karte).toHaveCSS("background-color", await token(page, "--surf"));
  await expect(karte).toHaveCSS("border-top-width", "1px");
  expect(parseFloat(await karte.evaluate((e) => getComputedStyle(e).borderTopLeftRadius))).toBeGreaterThanOrEqual(16);
}

test.describe("Kiosk im neuen Design (TCM-45)", () => {
  test.skip(!NUTZER.kiosk || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1180, height: 820 }, hasTouch: true });

  test("Schmale Kasse bleibt beim Drehen erreichbar und behält den Korb", async ({ page }) => {
    await page.setViewportSize({ width: 320, height: 480 });
    await kioskOeffnen(page);
    const suche = page.getByPlaceholder("Name eingeben…");
    await suche.fill("Aufschlag");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();
    await expect(page.locator(".kiosk-was")).toBeFocused();
    await page.keyboard.press("Tab");
    await expect(page.getByRole("button", { name: /Person ändern/ })).toBeFocused();
    const mehr = page.locator(".kiosk-mehr button");
    await expect(mehr).toBeVisible();
    const hinweis = (await mehr.boundingBox())!;
    expect(px(hinweis.height)).toBeGreaterThanOrEqual(52);
    expect(hinweis.y + hinweis.height).toBeLessThanOrEqual((await page.locator(".kiosk-kacheln").boundingBox())!.y);
    await page.locator(".kachel-knopf").first().click();
    const kasse = page.getByRole("button", { name: /Zur Kasse/ });
    await expect(kasse).toBeInViewport({ ratio: 1 });
    await kasse.click();
    await expect(page.locator("#k3")).toBeFocused();
    const los = page.getByRole("button", { name: "Für Anna eintragen" });
    for (const width of [320, 390, 768, 820, 1024, 390]) {
      await page.setViewportSize({ width, height: 360 });
      if (width === 1024) {
        await expect(suche).toBeVisible();
        await suche.focus();
        await expect(page.locator(".kiosk-was")).toBeVisible();
      }
      await expect(los).toBeEnabled();
      await los.scrollIntoViewIfNeeded();
      await expect(los).toBeInViewport({ ratio: 1 });
      await expect(page.locator(".posten li")).toContainText("× 1");
      expect(await page.locator(".kiosk").evaluate(e => e.scrollWidth <= e.clientWidth)).toBe(true);
    }
    await expect(page.locator("#k3")).toBeFocused();
    await page.getByRole("button", { name: "Getränke ändern" }).click();
    await page.getByRole("button", { name: /Person ändern/ }).click();
    await expect(suche).toBeFocused();
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();
    await expect(page.locator(".kiosk-stepper .zahl")).toHaveText("1");
    await expect(page.locator(".kiosk-was .uebernommen")).toHaveCount(0);
    await page.getByRole("button", { name: /Person ändern/ }).click();
    await suche.fill("Cross");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Clara" }).click();
    await expect(page.locator(".kiosk-was .uebernommen")).toContainText("Auswahl übernommen");
    await expect(page.getByRole("button", { name: "Clara Cross Person ändern", exact: true })).toBeVisible();
    await expect(page.getByRole("status").filter({ hasText: "Auswahl übernommen" })).toHaveCount(1);
    // Die Suche noch einmal öffnen und dieselbe Person bestätigen ändert den Korb nicht.
    await page.getByRole("button", { name: /Person ändern/ }).click();
    await page.locator(".kiosk-treffer button").filter({ hasText: "Clara" }).click();
    await expect(page.locator(".kiosk-was .uebernommen")).toContainText("Auswahl übernommen");
    await kasse.click();
    await expect(page.locator(".kiosk-eintragen .wer")).toHaveText("Clara Cross");
    await expect(page.locator(".kiosk-eintragen .uebernommen")).toContainText("1 Artikel");

    // Clara ersetzt das Getränk. Auch beim Wechsel zurück zu Anna stammt der Korb von jemand anderem.
    await page.getByRole("button", { name: "Getränke ändern" }).click();
    await page.locator(".kachel-knopf").nth(1).click();
    await page.locator(".kiosk-stepper .weniger").first().click();
    await page.getByRole("button", { name: /Person ändern/ }).click();
    await suche.fill("Aufschlag");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();
    await expect(page.locator(".kiosk-was .uebernommen")).toContainText("1 Artikel");
    await page.getByRole("button", { name: "Von vorn" }).click();
    await expect(suche).toBeFocused();
    await expect(suche).toHaveValue("");
    await expect(page.locator(".kiosk-stepper")).toHaveCount(0);
  });

  test("hell wie die übrigen Seiten, Kasse als Karte", async ({ page }) => {
    await page.emulateMedia({ colorScheme: "light" });
    await kioskOeffnen(page);
    const kiosk = page.locator(".kiosk");
    await expect(kiosk).toHaveCSS("background-color", await token(page, "--gruppen-grund"));
    await expect(page.locator(".kiosk-kopf .logo-hell")).toBeVisible();
    await istKarte(page, page.locator(".kiosk-eintragen"));
  });

  test("drei Spalten nebeneinander, großer Titel in der Anzeigeschrift", async ({ page }) => {
    await kioskOeffnen(page);

    const spalten = [page.locator(".kiosk-wer"), page.locator(".kiosk-was"), page.locator(".kiosk-eintragen")];
    const boxen = await Promise.all(spalten.map((s) => s.boundingBox()));
    const [wer, was, eintragen] = boxen;
    if (!wer || !was || !eintragen) throw new Error("Eine der drei Spalten fehlt");
    expect(wer.x + wer.width).toBeLessThanOrEqual(was.x);
    expect(was.x + was.width).toBeLessThanOrEqual(eintragen.x);
    // Alle drei passen ohne Scrollen auf den Schirm
    expect(eintragen.x + eintragen.width).toBeLessThanOrEqual(1180);

    const titel = page.getByRole("heading", { level: 1, name: "Getränke an der Theke" });
    await expect(titel).toHaveCSS("font-size", "30px");
    await expect(titel).toHaveCSS("font-weight", "700");
    expect(await titel.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/Space Grotesk/);

    // Namen brechen nicht mitten im Wort: jede Kachel ist breit genug für ihren Namen.
    for (const name of await page.locator(".kiosk-kacheln .name").all()) {
      const passt = await name.evaluate((e) => e.scrollWidth <= e.clientWidth + 1);
      expect(passt, await name.textContent() ?? "").toBe(true);
    }
    // Das Plus deckt den Preis nicht zu.
    const erste = page.locator(".kiosk-kacheln li").first();
    const preis = (await erste.locator(".preis").boundingBox())!;
    const plus = (await erste.locator(".kiosk-plus").boundingBox())!;
    expect(preis.x + preis.width).toBeLessThanOrEqual(plus.x);

    // „Von vorn“ ist ein Zweit-Knopf als Pille mit Rand.
    const vonVorn = page.getByRole("button", { name: "Von vorn" });
    await expect(vonVorn).toHaveCSS("background-color", await token(page, "--surf"));
    await expect(vonVorn).toHaveCSS("border-top-width", "1px");
    expect(px((await vonVorn.boundingBox())!.height)).toBeGreaterThanOrEqual(52);
  });

  test("Suche als Kasten, Treffer als Karte, gewählt in blue", async ({ page }) => {
    await kioskOeffnen(page);

    const feld = page.locator(".kiosk-suche");
    await expect(feld).toHaveCSS("border-top-width", "1px");
    // Mehrere Personen heißen Elternteil: mehrere Treffer für die Trennlinie.
    await page.getByPlaceholder("Name eingeben…").fill("Elternteil");

    const liste = page.locator(".kiosk-treffer");
    const zeilen = liste.locator("button");
    await expect(zeilen.first()).toBeVisible();
    await istKarte(page, liste);
    // Zeilen ohne eigenen Rand und mindestens 52 hoch (Finger)
    await expect(zeilen.first()).toHaveCSS("border-top-width", "0px");
    expect(px((await zeilen.first().boundingBox())!.height)).toBeGreaterThanOrEqual(52);
    // Trennlinie ab dem Namen, nicht über die volle Breite
    if ((await zeilen.count()) > 1) {
      const einzug = await zeilen.nth(1).evaluate((e) => getComputedStyle(e, "::before").left);
      expect(parseFloat(einzug)).toBeGreaterThan(40);
    }

    const kai = zeilen.filter({ hasText: "Kai" });
    await kai.click();
    await expect(kai).toHaveAttribute("aria-pressed", "true");
    await expect(kai.locator(".avatar")).toHaveCSS("background-color", await token(page, "--blue"));
  });

  test("Kacheln als Karten, Stepper wie in iOS: Plus, dann Kapsel −/Zahl/+", async ({ page }) => {
    await kioskOeffnen(page);

    const eintrag = page.locator(".kiosk-kacheln li").first();
    const kachel = eintrag.locator(".kachel-knopf");
    await istKarte(page, kachel);

    // Ohne Menge: ein gefülltes Plus in blue, kein Minus
    const plus = eintrag.locator(".kiosk-plus");
    await expect(plus).toBeVisible();
    await expect(plus).toHaveCSS("background-color", await token(page, "--blue"));
    await expect(eintrag.getByRole("button", { name: /eins weniger/ })).toHaveCount(0);

    // Tippen auf das Plus zählt eins dazu: es lässt den Klick zur Kachel
    // durch (pointer-events: none), deshalb ohne Prüfung auf das Ziel.
    await plus.click({ force: true });
    const kapsel = eintrag.locator(".kiosk-stepper");
    await expect(kapsel).toBeVisible();
    await expect(kapsel).toHaveCSS("background-color", await token(page, "--blue"));
    await expect(kapsel.locator(".zahl")).toHaveText("1");
    await expect(plus).toHaveCount(0);
    // Gewählt: Rand und Ring in blue
    await expect(kachel).toHaveCSS("box-shadow", /inset/);

    // Das Plus der Kapsel zählt weiter, das Minus nimmt weg.
    await kapsel.locator(".plus").click({ force: true });
    await expect(kapsel.locator(".zahl")).toHaveText("2");
    const weniger = eintrag.getByRole("button", { name: /eins weniger/ });
    const box = (await weniger.boundingBox())!;
    expect(px(box.height)).toBeGreaterThanOrEqual(52);
    expect(px(box.width)).toBeGreaterThanOrEqual(52);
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
    await page.getByPlaceholder("Name eingeben…").fill("Aufschlag");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();
    await page.locator(".kiosk-kacheln .kachel-knopf").first().click();

    const spalte = page.locator(".kiosk-eintragen");
    const posten = spalte.locator(".posten li");
    await expect(posten).toHaveCount(1);
    expect(px((await posten.first().boundingBox())!.height)).toBeGreaterThanOrEqual(44);

    const summe = spalte.locator(".zusammen b");
    await expect(summe).toHaveCSS("font-size", "36px");
    await expect(summe).toHaveCSS("font-variant-numeric", "tabular-nums");
    await expect(spalte.locator(".zusammen span")).toHaveCSS("text-transform", "none");

    const los = page.getByRole("button", { name: /^Für .+ eintragen$/ });
    await expect(los).toBeEnabled();
    await expect(los).toHaveCSS("background-color", await token(page, "--blue"));
    const box = (await los.boundingBox())!;
    expect(px(box.height)).toBeGreaterThanOrEqual(56);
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
    await page.getByPlaceholder("Name eingeben…").fill("Aufschlag");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();
    await page.locator(".kiosk-kacheln .kachel-knopf").first().click();

    const ergebnis = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
    const schwer = ergebnis.violations
      .filter((v) => v.impact === "critical" || v.impact === "serious")
      .map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
    expect(schwer).toEqual([]);

    await page.getByRole("button", { name: "Von vorn" }).click();
  });
});
