import { expect, test, type Locator, type Page, type Route } from "@playwright/test";
import { anmelden, hakenHalten, NUTZER, platzId } from "./hilfen";
import { sqlLokal } from "./lokale-db";

/**
 * Geht nach dem Speichern das Blatt zu oder weicht der Knopf, zeigt er vorher den Haken (docs/design/bewegung.md,
 * Abschnitt 3, „Erfolg, und danach geht es weiter“).
 */

type Fenster = Window & { gesagt: string[] };

/** Hält jede Server-Aktion fest, bis der Test sie laufen oder abreißen lässt. */
async function aktionenHalten(page: Page) {
  const offen: Route[] = [];
  let gesamt = 0;
  await page.route("**/*", async (route) => {
    if (!route.request().headers()["next-action"]) return route.fallback();
    gesamt++;
    offen.push(route);
  });
  const naechste = async () => {
    await expect.poll(() => offen.length).toBeGreaterThan(0);
    return offen.shift()!;
  };
  return {
    anzahl: () => gesamt,
    unterwegs: () => expect.poll(() => offen.length).toBeGreaterThan(0),
    /** Antwort und neu geladene Seite kommen zusammen an. */
    async antworte() {
      const route = await naechste();
      await route.fulfill({ response: await route.fetch() });
    },
    verliere: async () => (await naechste()).abort("connectionreset"),
  };
}

/** Schreibt mit, was angesagt wird, je Text einmal am Stück. */
async function ansagen(page: Page) {
  await page.evaluate(() => {
    const w = window as unknown as Fenster;
    w.gesagt = [];
    new MutationObserver((l) => {
      for (const m of l) if ((m.target as Element).matches?.("[data-ansage], .toast-ort") && m.addedNodes.length) w.gesagt.push(m.target.textContent!);
    }).observe(document.body, { childList: true, subtree: true });
  });
  return () => page.evaluate(() => (window as unknown as Fenster).gesagt);
}

const toast = (page: Page) => page.locator(".toast-ort .hinweis");
const blatt = (page: Page, name: string) => page.getByRole("dialog", { name, exact: true });
const speichern = (d: Locator) => d.getByRole("button", { name: "Änderungen speichern", exact: true });
/** Ohne die Bewegung beim Drücken. */
const lage = (k: Locator) => k.evaluate((el: HTMLElement) => [el.offsetLeft, el.offsetTop, el.offsetWidth, el.offsetHeight]);

async function platzOeffnen(page: Page, name: string) {
  await page.getByRole("button", { name: `${name} bearbeiten`, exact: true }).click();
  await expect(blatt(page, name)).toBeVisible();
  return blatt(page, name);
}

test.describe("Knopf: Haken, dann schließt das Blatt", () => {
  // Der erste Test benennt ihn um. Bricht er ab, fehlte Platz 8 sonst allen anderen.
  test.afterEach(() => sqlLokal(`update public.plaetze set name = 'Platz 8' where id = '${platzId(8)}'`, "Platz 8 zurücksetzen"));

  test("bis dahin ändert sich nichts, und es gibt genau eine Rückmeldung", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page), gesagt = await ansagen(page);

    const d = await platzOeffnen(page, "Platz 8");
    await d.getByLabel("Name", { exact: true }).fill("Platz 8 umbenannt");
    const k = speichern(d);
    await k.click();
    await expect(k.locator(".knopf-balken")).toHaveCSS("opacity", "1");
    const vorher = await lage(k);
    await k.dblclick({ force: true });
    await page.keyboard.press("Enter");
    await aktion.antworte();
    await haken.steht();

    // Die Seite ist schon neu geladen. Titel, Knopf, sein Platz und die Eingabe bleiben trotzdem stehen.
    await expect(page.locator(".schalter-knopf").first()).toBeEnabled();
    await expect(blatt(page, "Platz 8")).toBeVisible();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    expect(await lage(k)).toEqual(vorher);
    await k.dblclick({ force: true });
    await page.keyboard.press("Enter");
    await d.getByLabel("Name", { exact: true }).click({ force: true });
    await page.keyboard.type("x");
    await expect(d.getByLabel("Name", { exact: true })).toHaveValue("Platz 8 umbenannt");
    await expect(k).toHaveAttribute("aria-disabled", "true");
    await expect(k).toBeFocused();
    await expect(toast(page)).toHaveCount(0);

    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Platz 8 umbenannt bearbeiten" })).toBeVisible();
    await expect.poll(gesagt).toEqual(["Wird gespeichert…", "Platz gespeichert."]);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);

    // Zurück zum alten Namen. Escape geht sofort und ohne Rückfrage, und der Wechsel trifft kein anderes Blatt.
    const e = await platzOeffnen(page, "Platz 8 umbenannt");
    await e.getByLabel("Name", { exact: true }).fill("Platz 8");
    await speichern(e).click();
    await aktion.antworte();
    await haken.steht();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Platz gespeichert.");
    await platzOeffnen(page, "Platz 8");
    await haken.weiter();
    await expect(blatt(page, "Platz 8")).toBeVisible();
    await expect(toast(page)).toHaveCount(1);
  });

  test("eine späte Antwort schließt kein anderes Blatt, eine verlorene lässt alles stehen", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page);

    await speichern(await platzOeffnen(page, "Platz 7")).click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    const d = await platzOeffnen(page, "Platz 6");
    await aktion.antworte();
    await expect(toast(page)).toHaveText("Platz gespeichert.");
    await expect(d).toBeVisible();
    await expect(speichern(d)).toBeEnabled();
    await expect(speichern(d)).not.toHaveAttribute("data-stand", /./);

    await d.getByLabel("Zusatz").fill("ZZTest");
    await speichern(d).click();
    await aktion.verliere();
    await expect(d.locator(".hinweis.fehler")).toContainText("Es kam keine Antwort.");
    await expect(d.getByLabel("Zusatz")).toHaveValue("ZZTest");
    await expect(speichern(d)).toBeEnabled();
    // Nicht gespeichert, also fragt Escape weiter nach.
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog", { name: "Eingaben verwerfen?" })).toBeVisible();
    await page.getByRole("button", { name: "Weiter bearbeiten" }).click();

    await d.getByLabel("Zusatz").fill("");
    await speichern(d).click();
    await aktion.antworte();
    await haken.steht();
    await expect(d.locator(".hinweis")).toHaveCount(0);
    await haken.weiter();
    await expect(d).toHaveCount(0);
  });

  for (const [wie, medien] of [["weniger Bewegung", { reducedMotion: "reduce" }], ["Kontrastmodus", { forcedColors: "active" }]] as const) {
    test(`${wie}: derselbe Ablauf`, async ({ page }) => {
      await page.emulateMedia(medien);
      const haken = await hakenHalten(page);
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/einstellungen/buchen");
      const d = await platzOeffnen(page, "Platz 7");
      await speichern(d).click();
      await haken.steht();
      // Kein Verwandeln, aber am Ende derselbe Kreis.
      await expect.poll(() => speichern(d).locator(".knopf-form", { has: page.locator(".knopf-ergebnis") })
        .evaluate((el: HTMLElement) => el.offsetWidth - el.offsetHeight)).toBe(0);
      await expect(d).toBeVisible();
      await haken.weiter();
      await expect(d).toHaveCount(0);
      await expect(toast(page)).toHaveCount(0);
    });
  }
});

test("Knopf: Haken, dann geht die Leiste „Ungespeicherte Änderungen“", async ({ page }) => {
  const haken = await hakenHalten(page);
  await anmelden(page, NUTZER.vorstand);
  await page.goto("/admin/einstellungen/lastschrift");
  const karte = page.getByRole("region", { name: "Einzug", exact: true }), feld = karte.getByLabel("Mindestbetrag je Person");
  const leiste = karte.getByRole("region", { name: "Ungespeicherte Änderungen" }), k = leiste.getByRole("button", { name: "Speichern" });
  const vorher = await feld.inputValue();

  await feld.fill("viel");
  await k.click();
  await expect(karte).toContainText("Nichts wurde gespeichert.");

  // Nichts zu tun ist kein Erfolg: kein Haken, gleich weiter. Der alte Fehler ist damit erledigt.
  await feld.fill(`${vorher} `);
  await k.click();
  await expect(toast(page)).toHaveText("Keine Änderungen.");
  await expect(karte).not.toContainText("Nichts wurde gespeichert.");
  await expect(leiste).toBeHidden();

  for (const [eingabe, danach] of [["7,5", "7,50"], [vorher, vorher]] as const) {
    await feld.fill(eingabe);
    await k.click();
    await haken.steht();
    await expect(toast(page)).toHaveCount(0, { timeout: 1500 }); // auch „Keine Änderungen.“ ist weg, bevor es von selbst ginge
    await expect(k.locator("svg")).toHaveCSS("width", "18px"); // die Knöpfe hier haben keine Klasse .knopf
    await expect(page.getByRole("button", { name: "Verwerfen" })).toBeEnabled(); // fertig geladen
    await expect(feld).toHaveValue(eingabe);
    await feld.press("9");
    await leiste.getByRole("button", { name: "Verwerfen" }).click();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(leiste).toBeHidden();
    await expect(feld).toHaveValue(danach);
  }
  await expect(toast(page)).toHaveCount(0);
});

test.describe("Knopf: Haken am Telefon", () => {
  const DANK = "Danke, dein Fehler ist beim Vorstand angekommen.";
  test.use({ viewport: { width: 390, height: 844 } });
  // Höchstens fünf Meldungen am Tag: Auch frühere Läufe zählen mit.
  const aufraeumen = () => sqlLokal("delete from public.rueckmeldungen where titel = 'E2E Haken'", "Gemeldete Fehler wegräumen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  async function gemeldet(page: Page) {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.widerruf);
    await page.goto("/konto");
    await page.getByRole("button", { name: "Fehler melden" }).click();
    const d = blatt(page, "Fehler melden");
    await d.getByLabel("Titel").fill("E2E Haken");
    await d.getByRole("button", { name: "Fehler senden" }).click();
    await haken.steht();
    await expect(d).toBeVisible();
    await expect(toast(page)).toHaveCount(0);
    return { haken, d };
  }

  test("sagt die Meldung mehr als der Haken, kommt sie danach", async ({ page }) => {
    const { haken, d } = await gemeldet(page);
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveText(DANK);
  });

  for (const [wie, tu] of [
    ["dreht", (page: Page) => page.setViewportSize({ width: 844, height: 390 })],
    ["aus einem anderen Tab zurückkommt", (page: Page) => page.evaluate(() => { document.dispatchEvent(new Event("visibilitychange")); })],
  ] as const) {
    test(`wer ${wie}, wartet nicht mehr`, async ({ page }) => {
      const { d } = await gemeldet(page);
      await tu(page);
      await expect(d).toHaveCount(0);
      await expect(toast(page)).toHaveText(DANK);
    });
  }
});
