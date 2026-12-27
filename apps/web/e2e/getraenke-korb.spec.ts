import { expect, test } from "@playwright/test";

/**
 * Der Getränke-Korb (U17, B18) und der Kiosk nach einer Buchung (B8).
 *
 * U17: Mit "+" ist nichts gebucht. Wer die Seite mit vollem Korb verlässt,
 * wird gefragt, und der Korb ist bei der Rückkehr noch da.
 * B18: Während des Sendens ist die Karte gesperrt.
 * B8: Nach der Buchung sind Korb und Person am Kiosk sofort leer; wer in der
 * Bestätigung schon tippt, beginnt neu, und der Timer nimmt ihm nichts weg.
 */

import { anmelden, NUTZER } from "./hilfen";

test.describe("Getränke-Korb", () => {
  test("ein voller Korb fragt beim Verlassen und ist bei der Rückkehr noch da", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");

    // Am Rechner steht der Korb rechts als Karte (Board Getränke); die
    // Leiste unten gibt es nur am Telefon.
    const leiste = page.getByRole("region", { name: "Noch nicht eingetragen" });
    const mehr = page.getByRole("button", { name: /eins mehr/ }).first();
    await mehr.click();
    await mehr.click();
    await expect(leiste).toContainText("2×");
    await expect(leiste).toContainText("2 Getränke · 1 Sorte");
    const zweite = page.getByRole("button", { name: /eins mehr/ }).nth(1);
    await zweite.click();
    await expect(leiste).toContainText("3 Getränke · 2 Sorten");
    await page.setViewportSize({ width: 390, height: 844 });
    const mobil = page.getByRole("region", { name: "Gewählte Getränke" });
    await expect(mobil).toContainText("3 Getränke · 2 Sorten");
    await expect(mobil).toContainText("Noch nicht eingetragen");
    const eintragen = mobil.getByRole("button", { name: "Eintragen" });
    for (const width of [390, 320]) {
      await page.setViewportSize({ width, height: 844 });
      await expect(eintragen).toBeInViewport({ ratio: 1 });
      const zeilen = await eintragen.locator(".knopf-label").evaluate((text) => {
        const bereich = document.createRange();
        bereich.selectNodeContents(text);
        return bereich.getClientRects().length;
      });
      expect(zeilen, `„Eintragen“ bleibt bei ${width} px in einer Zeile`).toBe(1);
    }
    await page.setViewportSize({ width: 1280, height: 800 });
    await page.getByRole("button", { name: /eins weniger/ }).nth(1).click();

    const veranstaltungen = page.getByRole("navigation", { name: "Bereich" }).getByRole("link", { name: "Veranstaltungen" });

    // Abbrechen: man bleibt bei den Getränken. Gefragt wird im Aktionsblatt,
    // nicht mit window.confirm (TCM-55).
    let browserDialog = false;
    page.on("dialog", (d) => {
      browserDialog = true;
      void d.dismiss();
    });
    const frage = page.getByRole("dialog", { name: "Seite verlassen?" });
    await veranstaltungen.click();
    await expect(frage).toBeVisible();
    await expect(frage).toContainText("noch nicht eingetragen");
    await frage.getByRole("button", { name: "Weiter auswählen" }).click();
    await expect(frage).toHaveCount(0);
    await expect(page).toHaveURL(/\/verein\/getraenke$/);
    await expect(leiste).toContainText("2×");

    // Escape schließt das Blatt ebenfalls, ohne die Seite zu verlassen.
    await veranstaltungen.click();
    await expect(frage).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(frage).toHaveCount(0);
    await expect(page).toHaveURL(/\/verein\/getraenke$/);

    // Bestätigen: man geht, der Korb bleibt gemerkt.
    await veranstaltungen.click();
    await frage.getByRole("button", { name: "Seite verlassen" }).click();
    await expect(page).toHaveURL(/\/verein\/veranstaltungen$/);
    expect(browserDialog, "Keine Rückfrage des Browsers mehr").toBe(false);

    await page.getByRole("navigation", { name: "Bereich" }).getByRole("link", { name: "Getränke" }).click();
    await expect(page).toHaveURL(/\/verein\/getraenke$/);
    await expect(leiste).toContainText("2×");

    // Aufräumen: leerer Korb, keine Rückfrage mehr.
    const weniger = page.getByRole("button", { name: /eins weniger/ }).first();
    await weniger.click();
    await weniger.click();
    await expect(leiste).toContainText("Wähle links, was du genommen hast.");
    await veranstaltungen.click();
    await expect(page).toHaveURL(/\/verein\/veranstaltungen$/);
    await expect(frage, "Ohne Korb darf es keine Rückfrage geben").toHaveCount(0);
    expect(browserDialog).toBe(false);
  });

  test("Eine verlorene Bestätigung stellt kein schon gebuchtes Getränk erneut in den Korb", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const mehr = page.getByRole("button", { name: /eins mehr/ });
    const erster = (await mehr.first().getAttribute("aria-label"))!.split(": eins mehr")[0]!;
    const zweiter = (await mehr.nth(1).getAttribute("aria-label"))!.split(": eins mehr")[0]!;
    const zuletzt = page.locator(".zuletzt li");
    const vorher = await zuletzt.count();
    await mehr.first().click();
    await mehr.nth(1).click();

    // Die erste Entnahme ist gebucht, dann fällt auch das Netz für „Zuletzt“ aus.
    const pfad = "**/verein/getraenke**";
    let gesendet = false;
    await page.route(pfad, async (route) => {
      if (gesendet || route.request().method() !== "POST") return route.abort("internetdisconnected");
      gesendet = true;
      await route.fetch();
      await route.abort("connectionreset");
    });
    await page.getByRole("button", { name: /^Eintragen/ }).click();
    const meldung = page.locator(".hinweis.fehler");
    await expect(meldung).toContainText(`1× ${erster} nicht bestätigt`);
    await expect(meldung).toContainText(`Nicht eingetragen: 1× ${zweiter}`);
    const erneut = page.locator("#zuletzt").getByRole("button", { name: "Erneut versuchen" });
    await expect(erneut).toBeVisible();
    await expect(page.locator(".getraenke-monat")).toBeHidden();
    await expect(meldung).toBeInViewport({ ratio: 1 });
    await expect(page.locator(".eintrag-fehlt")).toHaveText("Nicht eingetragen");
    await expect(page.locator(".korb-karte li span")).toHaveText([`1× ${zweiter}`]);
    // Auch am Telefon darf der Prüfhinweis den Knopf nicht verdecken.
    await page.setViewportSize({ width: 390, height: 844 });
    await page.unroute(pfad);
    await erneut.click();
    await expect(zuletzt).toHaveCount(vorher + 1);
    await expect(zuletzt.first()).toContainText(erster);
    await expect(page.getByRole("region", { name: "Gewählte Getränke" })).toContainText("1 Getränk · 1 Sorte");

    await zuletzt.first().getByRole("button", { name: "Zurücknehmen" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("Zurückgenommen");
  });

  test("während des Sendens ist die Karte gesperrt", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");

    // Server-Aktionen gehen als POST an die Seite - kurz aufhalten, damit
    // der Zustand "wird eingetragen" sichtbar bleibt.
    await page.route("**/verein/getraenke", async (route) => {
      if (route.request().method() === "POST") await new Promise((r) => setTimeout(r, 1500));
      await route.continue();
    });

    const vorher = await page.locator(".zuletzt li").count();
    const mehr = page.getByRole("button", { name: /eins mehr/ }).first();
    await mehr.click();
    await page.getByRole("button", { name: "Eintragen" }).click();

    await expect(page.getByRole("button", { name: "Eintragen" })).toHaveAttribute("data-stand", "laedt");
    await expect(mehr).toBeDisabled();
    await expect(page.getByRole("button", { name: /eins weniger/ }).first()).toBeDisabled();

    await expect(page.locator(".hinweis.erfolg")).toContainText("Eingetragen", { timeout: 15_000 });
    await expect(page.locator(".zuletzt li")).toHaveCount(vorher + 1);
    await expect(mehr).toBeEnabled();

    // Aufräumen: die Buchung wieder zurücknehmen.
    await page.unroute("**/verein/getraenke");
    await page.locator(".zuletzt li").first().getByRole("button", { name: "Zurücknehmen" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("Zurückgenommen", { timeout: 15_000 });
  });
});

test.describe("Kiosk nach der Buchung", () => {
  test("Korb und Person sind sofort leer, der Nächste bucht in einen neuen Korb", async ({ page }) => {
    await anmelden(page, NUTZER.kiosk);
    await page.goto("/kiosk");

    const suche = page.getByPlaceholder("Name eingeben…");
    const treffer = page.locator(".kiosk-treffer button");
    const kachel = page.locator(".kiosk-kacheln .kachel-knopf").first();
    const posten = page.locator(".kiosk-eintragen .posten li");

    // Der Erste bucht zwei.
    await suche.fill("a");
    await treffer.first().click();
    await kachel.click();
    await kachel.click();
    await page.getByRole("button", { name: /^Für .+ eintragen$/ }).click();
    await expect(page.locator(".kiosk-fertig")).toContainText("Eingetragen", { timeout: 15_000 });

    // Noch in der Bestätigung: nichts mehr gewählt, niemand mehr ausgewählt.
    await expect(page.locator(".kiosk-kacheln li.an")).toHaveCount(0);
    await expect(suche).toHaveValue("");

    // Der Nächste wählt sich und tippt eins - in einen leeren Korb.
    await suche.fill("e");
    const name = ((await treffer.nth(1).locator(".name").textContent()) ?? "").trim();
    await treffer.nth(1).click();
    await kachel.click();
    await expect(page.locator(".kiosk-fertig")).toHaveCount(0);
    await expect(page.locator(".kiosk-eintragen .wer")).toHaveText(name);
    await expect(posten).toHaveCount(1);
    await expect(posten.first()).toContainText("× 1");

    // Der alte Timer (2,5 s) darf den neuen Vorgang nicht zurücksetzen.
    await page.waitForTimeout(3_000);
    await expect(page.locator(".kiosk-eintragen .wer")).toHaveText(name);
    await expect(posten.first()).toContainText("× 1");

    // Nicht buchen - von vorn.
    await page.getByRole("button", { name: "Von vorn" }).click();
    await expect(posten).toHaveCount(0);
  });
});
