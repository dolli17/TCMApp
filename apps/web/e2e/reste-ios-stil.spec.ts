import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Blätter, Meldungen, Abschnittsköpfe und Reste im iOS-Stil (TCM-57;
 * docs/design/ios-stil.md, Abschnitte 1 und 2).
 *
 * - Abschnittsköpfe in normaler Schreibung, die Unterzeile auf derselben
 *   Flucht wie der Kopf (TCM-53)
 * - Blätter: Abbrechen bzw. Schließen links, Titel klein in der Mitte,
 *   kein runder ✕; Inhalt in Gruppen
 * - Rückmeldung als Kapsel auf surf, ohne ✕
 * - Hinweis im Formular als Zeile mit Symbol auf surf
 * - Segment-Schalter als Kapsel, <details> ohne Browser-▶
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

test.describe("Reste im iOS-Stil (TCM-57)", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Abschnittsköpfe ohne Versalien, Unterzeile auf der Flucht des Kopfs", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      // Karten der Einstellungen wie im Board (VwLastschrift): Titel 20 px
      await page.goto("/admin/einstellungen/lastschrift");
      const abschnitt = page.locator("section.liste-abschnitt.einstellungen").first();
      const kopf = abschnitt.locator(".gruppenkopf h2");
      const unterzeile = abschnitt.locator(".gruppenkopf + .unterzeile");
      await expect(kopf).toHaveCSS("text-transform", "none");
      await expect(kopf).toHaveCSS("font-size", "20px");
      const [k, u] = await Promise.all([kopf.boundingBox(), unterzeile.boundingBox()]);
      expect(Math.abs(k!.x - (u!.x + parseFloat(await unterzeile.evaluate((e) => getComputedStyle(e).paddingLeft))))).toBeLessThan(1);

      // Kopf der Seitenleiste „Verwaltung“ ebenso.
      await expect(page.locator(".seitenleiste .verwaltung-titel")).toHaveCSS("text-transform", "none");

      await page.goto("/");
      for (const k of await page.locator(".home h2").all()) {
        await expect(k).toHaveCSS("text-transform", "none");
      }
    });

    test("Mitglied anlegen: Titel groß links, rundes ✕ rechts (neues Design)", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      await page.getByRole("button", { name: "Neues Mitglied" }).first().click();
      const blatt = page.getByRole("dialog", { name: "Mitglied anlegen" });
      const kopf = blatt.locator(".blatt-kopf");
      await expect(kopf.locator("h2")).toHaveCSS("font-size", "24px");
      await expect(kopf.locator("h2")).toHaveCSS("text-align", "left");
      await expect(kopf.getByRole("button", { name: "Abbrechen" })).toHaveCount(0);
      const zu = kopf.getByRole("button", { name: "Schließen" });
      const [knopf, kopfBox] = await Promise.all([zu.boundingBox(), kopf.boundingBox()]);
      expect(kopfBox!.x + kopfBox!.width - (knopf!.x + knopf!.width)).toBeLessThan(4);
      await zu.click();
      await expect(blatt).toHaveCount(0);
    });

    test("Benachrichtigungen: Titel groß links, rundes ✕ rechts (neues Design)", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/plan/meine");
      await page.locator(".seitenkopf button.glocke").first().click();
      const blatt = page.getByRole("dialog", { name: "Benachrichtigungen" });
      const kopf = blatt.locator(".blatt-kopf");
      await expect(kopf.locator("h2")).toHaveCSS("text-align", "left");
      await expect(kopf.locator("h2")).toHaveCSS("font-size", "24px");
      await expect(kopf.locator(".blatt-zu")).toHaveAccessibleName("Schließen");
      await expect(blatt.locator(".fenster-zu")).toHaveCount(0);
      await kopf.getByRole("button", { name: "Schließen" }).click();
      await expect(blatt).toHaveCount(0);
    });

    test("Segment als Kapsel, Hinweis als Zeile mit Symbol, <details> mit Chevron", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/plan");
      const segment = page.locator(".segtoggle").first();
      const hoehe = (await segment.boundingBox())!.height;
      expect(parseFloat(await segment.evaluate((e) => getComputedStyle(e).borderTopLeftRadius))).toBeGreaterThanOrEqual(hoehe / 2);

      // Hinweis im Formular: surf, Text und Symbol in red-ink.
      const surf = await token(page, "--surf");
      const stil = await page.evaluate(() => {
        const h = document.createElement("div");
        h.className = "hinweis fehler";
        h.textContent = "Probe";
        document.querySelector("main")!.appendChild(h);
        const s = getComputedStyle(h);
        const symbol = getComputedStyle(h, "::before");
        const r = { grund: s.backgroundColor, farbe: s.color, symbol: symbol.content, breite: symbol.width };
        h.remove();
        return r;
      });
      expect(stil.grund).toBe(surf);
      expect(stil.farbe).toBe(await token(page, "--red-ink"));
      expect(stil.symbol).toBe('""');
      expect(stil.breite).toBe("18px");

      // <details>: kein Browser-▶, Chevron per ::after.
      const details = await page.evaluate(() => {
        const d = document.createElement("details");
        d.innerHTML = "<summary>Probe</summary><p>Inhalt</p>";
        document.querySelector("main")!.appendChild(d);
        const s = d.querySelector("summary")!;
        const r = { liste: getComputedStyle(s).listStyleType, chevron: getComputedStyle(s, "::after").content };
        d.remove();
        return r;
      });
      expect(details.liste).toBe("none");
      expect(details.chevron).toBe('""');
    });
  });

  test.describe("Telefon", () => {
    test.use({ viewport: { width: 390, height: 844 } });

  });
});
