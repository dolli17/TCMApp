import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, oeffneFreieStunde, PASSWORT, PERSON_ID, tagIn } from "./hilfen";

/**
 * Bewegung und Rückmeldung (Pakete 1 und 2):
 * - Knöpfe laden mit Kreisel und zeigen danach ein Häkchen
 * - Erfolg kommt unten als Toast, mit „Rückgängig“, wo es geht
 * - Ladebalken beim Seitenwechsel, die neue Seite blendet ein
 * - die Markierung eines Reiters gleitet zum neuen Eintrag
 * Pakete 3 und 4:
 * - eine neue Zeile leuchtet auf, der Monatsbetrag zählt hoch
 * - nach dem Buchen zeigt das Blatt die Bestätigung wie in der iOS-App
 *
 * Was nur kurz zu sehen ist, zeichnet ein Beobachter in der Seite auf, damit
 * der Test nicht vom genauen Zeitpunkt abhängt.
 */

/** Zeichnet Ladebalken, Einblenden und Reiter-Geist auf, bevor die Seite lädt. */
async function aufzeichnen(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { spur: string[] };
    w.spur = [];
    const animiere = Element.prototype.animate;
    Element.prototype.animate = function (this: Element, ...args: Parameters<Element["animate"]>) {
      if (this.parentElement?.id === "inhalt") w.spur.push("einblenden");
      return animiere.apply(this, args);
    };
    new MutationObserver((liste) => {
      for (const m of liste) {
        const el = m.target as Element;
        if (m.type === "attributes" && el.classList?.contains("ladebalken")) w.spur.push(`balken:${el.getAttribute("data-stand")}`);
        if (m.type === "attributes" && m.attributeName === "class" && el.classList?.contains("neu-leuchten")) w.spur.push("leuchten");
        m.addedNodes.forEach((n) => { if ((n as Element).classList?.contains("reiter-geist")) w.spur.push("geist"); });
      }
    }).observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ["data-stand", "class"] });
  });
}
const spur = (page: Page) => page.evaluate(() => (window as unknown as { spur: string[] }).spur);

test.describe("Bewegung und Rückmeldung", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Seitenwechsel: Ladebalken läuft und füllt sich, die Seite blendet ein", async ({ page }) => {
    await aufzeichnen(page);
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/");
    await page.locator(".seitenleiste").getByRole("link", { name: "Verein" }).click();
    await expect(page).toHaveURL(/\/verein/);
    await expect.poll(() => spur(page)).toEqual(expect.arrayContaining(["balken:laeuft", "balken:fertig", "einblenden"]));
    await expect(page.locator(".ladebalken")).toHaveAttribute("data-stand", "aus");
  });

  test("Reiter: die Markierung gleitet zum neuen Eintrag", async ({ page }) => {
    await aufzeichnen(page);
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const reiter = page.locator("nav.verein-segmente");
    await reiter.locator('a:not([aria-current="page"])').first().click();
    await expect(reiter.locator('[aria-current="page"]')).toHaveCount(1);
    await expect.poll(() => spur(page)).toContain("geist");
    await expect(page.locator(".reiter-geist")).toHaveCount(0);
  });

  test("Speichern: Kreisel im Knopf, danach Häkchen und Toast", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?teil=stammdaten`);
    await page.route("**/admin/mitglieder/**", async (route) => {
      if (route.request().method() === "POST") await new Promise((r) => setTimeout(r, 800));
      await route.continue();
    });
    const karte = page.getByRole("region", { name: "Notfallkontakt" });
    const feld = karte.getByLabel("Verhältnis");
    const alt = await feld.inputValue();
    await feld.fill(alt === "Mutter" ? "Vater" : "Mutter");
    // Der einzige Knopf der Karte; sein Name wechselt beim Speichern.
    const knopf = karte.getByRole("button");
    // Die Breite im Layout: Nach dem Klick federt der Knopf noch zurück.
    const breiteJetzt = () => knopf.evaluate((k: HTMLElement) => k.offsetWidth);
    const breite = await breiteJetzt();
    await knopf.click();

    await expect(knopf.locator(".knopf-inhalt")).toHaveAttribute("data-zustand", "laedt");
    await expect(knopf).toHaveAccessibleName("Wird gespeichert…");
    expect(await breiteJetzt()).toBe(breite);

    await expect(knopf.locator(".knopf-inhalt")).toHaveAttribute("data-zustand", "fertig", { timeout: 15_000 });
    await expect(knopf).toHaveAccessibleName("Gespeichert");
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toBeVisible();
    // Nach gut einer Sekunde steht wieder „Speichern“ im Knopf
    await expect(knopf).toHaveAccessibleName("Speichern", { timeout: 5_000 });
  });

  test("Getränk: „Rückgängig“ im Toast nimmt die Buchung zurück", async ({ page }) => {
    await aufzeichnen(page);
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const vorher = await page.locator(".zuletzt li").count();
    const summe = page.locator(".monat-karte .summe");
    const betrag = async () => Number((await summe.innerText()).replace(/[^\d]/g, ""));
    const summeVorher = await betrag();
    await page.getByRole("button", { name: /eins mehr/ }).first().click();
    await page.getByRole("button", { name: "Eintragen" }).click();

    const toast = page.locator(".toast-ort .hinweis.erfolg");
    await expect(toast).toContainText("Eingetragen", { timeout: 15_000 });
    await expect(page.locator(".zuletzt li")).toHaveCount(vorher + 1);
    // Die neue Zeile leuchtet auf, der Monatsbetrag zählt auf den neuen Wert hoch
    await expect.poll(() => spur(page)).toContain("leuchten");
    await expect.poll(betrag).toBeGreaterThan(summeVorher);
    await toast.getByRole("button", { name: "Rückgängig" }).click();
    await expect(toast).toContainText("Zurückgenommen", { timeout: 15_000 });
    // Die zurückgenommene Zeile bleibt sichtbar, lässt sich aber nicht mehr zurücknehmen
    await expect(page.locator(".zuletzt li").first().getByRole("button", { name: "Zurücknehmen" })).toHaveCount(0, { timeout: 15_000 });
  });

  test("Aktion mit data-laden: nur der gedrückte Knopf zeigt den Kreisel", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}`);
    await page.route("**/admin/mitglieder/**", async (route) => {
      if (route.request().method() === "POST") await new Promise((r) => setTimeout(r, 800));
      await route.continue();
    });
    // Eine Notiz anlegen und wieder löschen: „Wirklich löschen“ lädt mit Kreisel
    const text = `Bewegungstest ${Date.now()}`;
    await page.getByLabel("Notiz für den Vorstand").fill(text);
    await page.locator(".notiz-feld").getByRole("button").click();
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("Notiz gespeichert", { timeout: 15_000 });
    const eintrag = page.locator(".verlauf-eintrag", { hasText: text });
    await eintrag.getByRole("button", { name: "Notiz löschen" }).click();
    const loeschen = eintrag.getByRole("button", { name: "Wirklich löschen" });
    await loeschen.click();
    await expect(loeschen).toHaveAttribute("data-laedt", "");
    await expect(loeschen).toHaveAttribute("aria-busy", "true");
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("Notiz gelöscht", { timeout: 15_000 });
    await expect(page.locator(".verlauf-eintrag", { hasText: text })).toHaveCount(0);

    // „Rückgängig“ legt sie wieder an
    await page.locator(".toast-ort").getByRole("button", { name: "Rückgängig" }).click();
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("Notiz wiederhergestellt", { timeout: 15_000 });
    await expect(page.locator(".verlauf-eintrag", { hasText: text })).toHaveCount(1, { timeout: 15_000 });
  });

  test("Buchen: das Blatt zeigt die Bestätigung, „Mitspieler eintragen“ öffnet die Buchung", async ({ page }) => {
    // Fester Termin: Tag +5, Platz 8, 13:00 (Liste in ablaeufe.spec.ts)
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(5), "Platz 8", "13:00");
    await fenster.getByLabel("Mitspieler gesucht").check();
    await fenster.getByRole("button", { name: /buchen/i }).click();

    await expect(fenster.getByRole("heading", { name: "Platz 8 ist gebucht" })).toBeFocused({ timeout: 15_000 });
    await expect(fenster.locator(".gebucht-zeile")).toContainText("13:00 – 14:00");
    await expect(fenster.getByRole("heading", { name: "Platz 8 ist gebucht" })).toHaveAccessibleDescription(/13:00 – 14:00/);
    await expect(fenster.locator(".gebucht-art")).toContainText("ist noch frei");
    await expect(fenster.locator(".gebucht-haken path")).toHaveCSS("stroke-dashoffset", "0px");
    await page.emulateMedia({ reducedMotion: "reduce" });
    await expect(fenster.locator(".gebucht-ball")).toBeVisible();
    await expect(fenster.locator(".gebucht-ball")).toHaveCSS("animation-name", "none");
    // Kein Toast: die Bestätigung steht im Blatt
    await expect(page.locator(".toast-ort .hinweis")).toHaveCount(0);

    await fenster.getByRole("button", { name: "Mitspieler eintragen" }).click();
    await expect(page.getByRole("dialog", { name: "Buchung verwalten" })).toBeVisible();
    await fenster.getByRole("button", { name: "Schließen", exact: true }).click();
    await expect(fenster).toHaveCount(0);
    await expect(page.getByText("Diese Zeit ist nicht mehr verfügbar.", { exact: false })).toHaveCount(0);
  });
});
