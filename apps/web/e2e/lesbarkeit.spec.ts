import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT, testName } from "./hilfen";
import { alsKonto, mitgliedAnlegen, mitgliedBeenden } from "./verwaltung-hilfen";

/**
 * Kleine Fehler der Oberfläche aus TCM-90: Uhrzeit in Safari nicht wählbar,
 * Notiz und Grund einer Sperrung im Dunkeln nicht lesbar, die Trefferliste
 * der Personensuche verdeckt das Suchfeld.
 */

async function dunkel(page: Page) {
  await page.evaluate(() => {
    localStorage.setItem("tcm-theme", "dunkel");
    document.documentElement.setAttribute("data-theme", "dunkel");
  });
}

/**
 * Kontrast zwischen Schrift und Grund eines Elements. Halbdurchsichtige
 * Flächen werden mit denen der Vorfahren verrechnet, bis eine deckt.
 */
async function kontrast(el: Locator): Promise<number> {
  return el.evaluate((knoten) => {
    const rgba = (s: string) => {
      const t = s.match(/[\d.]+/g)!.map(Number);
      return { r: t[0]!, g: t[1]!, b: t[2]!, a: t[3] ?? 1 };
    };
    const ebenen: { r: number; g: number; b: number; a: number }[] = [];
    for (let k: Element | null = knoten; k; k = k.parentElement) {
      const f = rgba(getComputedStyle(k).backgroundColor);
      if (f.a > 0) ebenen.push(f);
      if (f.a >= 1) break;
    }
    let grund = { r: 255, g: 255, b: 255 };
    for (const f of ebenen.reverse()) {
      grund = { r: f.r * f.a + grund.r * (1 - f.a), g: f.g * f.a + grund.g * (1 - f.a), b: f.b * f.a + grund.b * (1 - f.a) };
    }
    const schrift = rgba(getComputedStyle(knoten).color);
    const hell = (c: { r: number; g: number; b: number }) => {
      const k = (v: number) => {
        const x = v / 255;
        return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
      };
      return 0.2126 * k(c.r) + 0.7152 * k(c.g) + 0.0722 * k(c.b);
    };
    const [a, b] = [hell(schrift), hell(grund)].sort((x, y) => y - x);
    return (a! + 0.05) / (b! + 0.05);
  });
}

test.describe("Lesbarkeit und Bedienung (TCM-90)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1440, height: 900 } });

  test("Veranstaltung: die Uhrzeit hat eine eigene Kapsel und ändert den Wert", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/veranstaltungen/neu");

    const zeit = page.getByLabel("Uhrzeit Beginn");
    // Ohne Datum gibt es keine Uhrzeit.
    await expect(zeit).toBeDisabled();
    await page.getByLabel("Beginn", { exact: true }).fill("2026-12-18T18:30");
    await expect(zeit).toBeEnabled();
    await expect(zeit).toHaveValue("18:30");

    await zeit.fill("20:15");
    await expect(page.getByLabel("Beginn", { exact: true })).toHaveValue("2026-12-18T20:15");
    // Genau „Beginn“: das Label des Anmeldeschlusses sagt „bis zum Beginn“.
    const kasten = page.locator("label").filter({ has: page.getByText("Beginn", { exact: true }) });
    await expect(kasten.locator(".kapsel-feld:not(.kapsel-zeit)")).toHaveAttribute("data-wert", "18.12.2026");
    // Sichtbar und groß genug zum Tippen.
    await expect(zeit).toHaveCSS("opacity", "1");
    expect((await zeit.boundingBox())!.height).toBeGreaterThanOrEqual(44);
  });

  test("Notiz für den Vorstand ist im Dunkeln lesbar", async ({ page }) => {
    const nachname = testName("Notiz");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);
    try {
      await page.goto(adresse);
      await page.getByLabel("Notiz für den Vorstand").fill("Schlüssel für Platz 3 abgeholt");
      await page.locator(".notiz-feld").getByRole("button", { name: "Speichern" }).click();
      const notiz = page.locator(".verlauf-notiz", { hasText: "Schlüssel für Platz 3 abgeholt" });
      await expect(notiz).toBeVisible({ timeout: 20_000 });

      await dunkel(page);
      expect(await kontrast(notiz)).toBeGreaterThanOrEqual(4.5);
    } finally {
      // Mit Notiz hat das Mitglied eine Geschichte: beenden statt löschen.
      await mitgliedBeenden(page, adresse, nachname);
    }
  });

  test("Grund einer Sperrung in der Belegung ist im Dunkeln lesbar", async ({ page }) => {
    const admin = await alsKonto(NUTZER.admin);
    const { data: plaetze } = await admin.from("courts").select("id").eq("active", true).order("position").limit(1);
    expect(plaetze).toHaveLength(1);
    const tag = new Date(Date.now() + 23 * 864e5).toISOString().slice(0, 10);
    const titel = testName("Lesbar");
    const { error } = await admin.rpc("create_blocking", {
      p_court_ids: plaetze!.map((p) => p.id),
      p_von: `${tag}T09:00:00Z`,
      p_bis: `${tag}T11:00:00Z`,
      p_type_code: "platzpflege",
      p_title: titel,
      p_force: true,
    });
    expect(error).toBeNull();
    const { data: buchungen } = await admin.from("bookings").select("id").eq("title", titel).neq("status", "cancelled");

    try {
      await anmelden(page, NUTZER.admin);
      await page.goto(`/admin/plaetze?tag=${tag}`);
      await dunkel(page);
      const sperre = page.locator(".beleg.gesperrt").first();
      await expect(sperre).toBeVisible();
      for (const teil of [sperre.locator(".v-titel"), sperre.locator(".v-zeit")]) {
        expect(await kontrast(teil)).toBeGreaterThanOrEqual(4.5);
      }
    } finally {
      for (const b of buchungen ?? []) await admin.rpc("cancel_booking", { p_booking_id: b.id });
    }
  });

  test("Mannschaft: die Trefferliste steht unter dem Suchfeld", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder/mannschaften");
    await page.getByRole("button", { name: "Mannschaft anlegen" }).click();
    const formular = page.locator('form[aria-label="Mannschaft"]');
    await formular.getByLabel("Name").fill(testName("Team"));
    await formular.getByRole("button", { name: "Speichern" }).click();
    await page.waitForURL(/\/admin\/mitglieder\/mannschaften\?bearbeiten=/, { timeout: 20_000 });

    const aufstellung = page.locator('section[aria-label="Aufstellung"]');
    const feld = aufstellung.getByLabel("Mitglied", { exact: true });
    await feld.fill("Xyzniemand");
    const liste = aufstellung.getByRole("listbox", { name: "Gefundene Mitglieder" });
    await expect(liste).toContainText("Niemand gefunden");
    const f = (await feld.boundingBox())!;
    const l = (await liste.boundingBox())!;
    expect(l.y).toBeGreaterThanOrEqual(f.y + f.height);

    // Aufräumen
    await formular.getByRole("button", { name: "Mannschaft löschen" }).click();
    await formular.getByRole("button", { name: "Wirklich löschen" }).click();
    await page.waitForURL(/\/admin\/mitglieder\/mannschaften$/, { timeout: 20_000 });
  });
});
