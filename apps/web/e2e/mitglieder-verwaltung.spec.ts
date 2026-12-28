import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT, PERSON_ID, testName, erfolgIn } from "./hilfen";
import { antragsLink, warteAufMails } from "./mailpit";
import { gefahrenzone, mitgliedAnlegen, mitgliedLoeschen } from "./verwaltung-hilfen";

/**
 * Abläufe der Mitgliederverwaltung, die mitglieder.spec nicht abdeckt: ein
 * Papiermandat erfassen und widerrufen, den Zugang sperren, das Konto löschen,
 * Kündigung bestätigen, Rollen, Spam bei den Anträgen.
 *
 * Archivieren, Mannschaften und Trainer gibt es im neuen Modell nicht mehr:
 * Wer austritt, hat eine beendete Mitgliedschaft; Trainer ist eine
 * Beitragsart.
 */

test.describe("Person: Bank, Zugang und Konto löschen", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("ein Papiermandat erfassen: nur die letzten vier Stellen bleiben sichtbar", async ({ page }) => {
    const nachname = testName("Konto");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse}?teil=bank`);
    const karte = page.locator('section[aria-label="Bankverbindung und Mandat"]');
    await expect(karte).toContainText("Keine Bankverbindung erfasst");
    await karte.getByRole("button", { name: "Mandat erfassen" }).click();
    await karte.getByLabel("IBAN").fill("DE89370400440532013000");
    await karte.getByLabel("Kontoinhaber").fill(`Test ${nachname}`);
    await karte.getByRole("button", { name: "Mandat erfassen" }).click();
    await expect(karte.getByRole("textbox", { name: "IBAN" })).toHaveCount(0, { timeout: 20_000 });

    await page.reload();
    await expect(karte).toContainText("IBAN •••• 3000");
    await expect(karte).not.toContainText("3704 0044");
    await expect(karte.locator(".liste-gruppe .hinweis-rechts.gruen")).toBeVisible();

    await mitgliedLoeschen(page, adresse, nachname);
  });

  test("Zugang sperren und die Sperre wieder aufheben", async ({ page }) => {
    const nachname = testName("Sperre");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse}?teil=zugang`);
    const karte = page.locator('section[aria-label="Zugang"]');

    // Sperren fragt nach; Abbrechen sperrt nichts.
    await karte.getByRole("button", { name: "Zugang sperren" }).click();
    const frage = karte.getByRole("dialog", { name: "Zugang sperren" });
    await frage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(karte.getByRole("button", { name: "Zugang sperren" })).toBeVisible();

    await karte.getByRole("button", { name: "Zugang sperren" }).click();
    await frage.getByRole("button", { name: "Wirklich sperren" }).click();
    await expect(erfolgIn(karte)).toContainText("gesperrt", { timeout: 20_000 });

    await page.reload();
    await karte.getByRole("button", { name: "Sperre aufheben" }).click();
    await expect(erfolgIn(karte)).toContainText("aufgehoben", { timeout: 20_000 });
    await expect(karte.getByRole("button", { name: "Zugang sperren" })).toBeVisible();

    await mitgliedLoeschen(page, adresse, nachname);
  });

  test("Konto löschen: erst mit getipptem Nachnamen, und nicht bei laufender Mitgliedschaft", async ({ page }) => {
    const nachname = testName("Loeschen");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    // Mit laufender Mitgliedschaft sagt die Datenbank, was dagegen spricht.
    let zone = await gefahrenzone(page, adresse);
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    const loeschen = zone.getByRole("button", { name: "Endgültig löschen" });
    await expect(loeschen).toBeDisabled();
    await zone.getByLabel(/Nachnamen tippen/).fill("Falsch");
    await expect(loeschen).toBeDisabled();
    await zone.getByLabel(/Nachnamen tippen/).fill(nachname);
    await loeschen.click();
    await expect(zone.locator(".hinweis.fehler")).toContainText("Mitgliedschaft läuft noch", { timeout: 20_000 });

    // Nach dem Austritt geht es; der Name ist danach weg.
    await mitgliedLoeschen(page, adresse, nachname);
    zone = await gefahrenzone(page, adresse);
    await expect(page.locator('section[aria-label="Konto löschen"] h2')).toHaveText("Konto gelöscht");
    await page.goto(`/admin/mitglieder?filter=alle&q=${encodeURIComponent(nachname)}`);
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"] li')).toHaveCount(0);
  });

  test("das eigene Konto löscht der Vorstand nicht über die Verwaltung", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const zone = await gefahrenzone(page, `/admin/mitglieder/${PERSON_ID.admin}`);
    await expect(zone).toContainText("Das eigene Konto löschst du unter Konto");
    await expect(zone.getByRole("button", { name: /^Konto löschen/ })).toHaveCount(0);
  });
});

test.describe("Mitgliedschaft und Rollen", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("die eingereichte Kündigung steht in der Akte zur Bestätigung", async ({ page }) => {
    // Bernd Block ist im Seed zum Jahresende gekündigt.
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.bernd}?teil=mitgliedschaft`);
    const karte = page.locator('section[aria-label="Mitgliedschaft"]');
    await expect(karte).toContainText(/Kündigung/);
    await expect(page.locator(".marken-reihe")).toContainText("gekündigt");
  });

  // TCM-128: Ein Konto ist eine Person, Vertretung gibt es nicht mehr.
  test("die Akte eines Kindes kennt nur Rollen, keine Vertretung", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.kind}?teil=mitgliedschaft`);
    const rollen = page.locator('section[aria-label="Rollen"]');
    await expect(rollen).toContainText("Platzwart");
    await expect(page.getByText(/Vertret/)).toHaveCount(0);
    await expect(page.getByRole("button", { name: /Vertreter/ })).toHaveCount(0);

    await page.goto(`/admin/mitglieder/${PERSON_ID.kind}`);
    await expect(page.getByText(/Vertret/)).toHaveCount(0);

    await page.goto(`/admin/mitglieder/${PERSON_ID.eltern}?teil=mitgliedschaft`);
    await expect(page.getByText(/Vertritt/)).toHaveCount(0);
    // Eva ist kein Mitglied: keine Mitgliedschaft, kein Beitrag.
    await expect(page.locator('section[aria-label="Mitgliedschaft"]')).toContainText("Keine Mitgliedschaft erfasst");
  });

  // TCM-129: Jede Person zahlt selbst, einen Zahler gibt es nicht mehr.
  test("Pia zahlt selbst: kein Zahler an der Mitgliedschaft, ihr eigenes Mandat in Bank & Mandat", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.pia}?teil=mitgliedschaft`);
    const karte = page.locator('section[aria-label="Mitgliedschaft"]');
    await expect(karte).toBeVisible();
    await expect(karte).not.toContainText(/zahlt|Zahler/);

    await page.goto(`/admin/mitglieder/${PERSON_ID.pia}?teil=bank`);
    const bank = page.locator('section[aria-label="Bankverbindung und Mandat"]');
    await expect(bank).toContainText("Pia Platzwart");
    await expect(bank).not.toContainText(/zahlt|Zahlt auch für/);
  });
});

test.describe("Anträge: Spam", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("einen Antrag als Spam kennzeichnen: er steht danach unter Spam", async ({ page }) => {
    const nachname = testName("Spam");
    const email = `${nachname.toLowerCase()}@example.com`;

    await page.goto("/antrag");
    await page.getByLabel("Vorname").fill("Werbung");
    await page.getByLabel("Nachname").fill(nachname);
    await page.getByLabel("E-Mail", { exact: true }).fill(email);
    await page.getByLabel("Geburtstag").fill("1990-01-01");
    await page.getByRole("group", { name: "Geschlecht" }).getByLabel("divers").check({ force: true });
    await page.getByLabel("Telefon").fill("07223 12345");
    await page.getByLabel("Straße und Hausnummer").fill("Hauptstraße 1");
    await page.getByLabel("PLZ").fill("77815");
    await page.getByLabel("Ort", { exact: true }).fill("Muckensturm");
    await page.getByRole("button", { name: "Antrag absenden" }).click();
    await expect(page.getByRole("heading", { name: "Fast geschafft." })).toBeVisible({ timeout: 20_000 });

    // Erst der bestätigte Antrag erscheint in der Verwaltung (S22).
    const [mail] = await warteAufMails(email);
    await page.goto(antragsLink(mail!));
    await page.getByRole("button", { name: "Antrag bestätigen" }).click();
    await expect(page.getByRole("heading", { name: "Bestätigt." })).toBeVisible({ timeout: 20_000 });

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder/antraege");
    const antraege = page.getByRole("list", { name: "Anträge" });
    await antraege.getByRole("link", { name: new RegExp(nachname) }).click();
    await expect(page.getByRole("region", { name: new RegExp(`Antrag von .*${nachname}`) })).toBeVisible();

    // Auch neben der Verwaltungsnavigation bleiben Name, Kontaktdaten und Formular lesbar.
    for (const width of [1024, 1280, 1600]) {
      await page.setViewportSize({ width, height: 900 });
      const masse = await page.locator(".antrag-raster").evaluate((raster) => {
        const rechteck = (selektor: string) => raster.querySelector(selektor)!.getBoundingClientRect();
        const akte = rechteck(".antrag-detail");
        const entscheidung = rechteck(".antrag-entscheidung");
        return {
          name: rechteck(".antrag-kopf h2").width,
          wert: rechteck(".antrag-angaben dd").width,
          formular: entscheidung.width,
          rechts: entscheidung.left >= akte.right,
          darunter: entscheidung.top >= akte.bottom,
          ueberlauf: raster.scrollWidth - raster.clientWidth,
        };
      });
      expect(masse.name).toBeGreaterThanOrEqual(200);
      expect(masse.wert).toBeGreaterThanOrEqual(220);
      expect(masse.formular).toBeGreaterThanOrEqual(300);
      expect(width === 1600 ? masse.rechts : masse.darunter).toBe(true);
      expect(masse.ueberlauf).toBeLessThanOrEqual(1);
    }

    await expect(page.getByRole("link", { name: "Formular ansehen" })).toHaveCount(0);
    await expect(page.locator(".antrag-angaben")).toContainText("01.01.1990");
    await expect(page.locator('.kapsel-feld input[name="beginn"]')).toBeAttached();
    const spam = page.getByRole("button", { name: "Antrag ist Spam" });
    await spam.click();
    const frage = page.getByRole("dialog", { name: "Antrag als Spam markieren" });
    await expect(frage).toContainText(nachname);
    await page.keyboard.press("ArrowDown");
    await frage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(antraege.getByRole("link", { name: new RegExp(nachname) })).toBeVisible();
    await spam.click();
    await frage.getByRole("button", { name: "Als Spam markieren" }).click();

    // Aus den offenen verschwunden, unter „Spam“ geführt, und es ist kein Mitglied entstanden.
    await expect(antraege.getByRole("link", { name: new RegExp(nachname) })).toHaveCount(0, { timeout: 20_000 });
    await page.goto("/admin/mitglieder/antraege?filter=spam");
    await expect(page.getByRole("list", { name: "Anträge" })).toContainText(nachname);
    await page.goto(`/admin/mitglieder?filter=alle&q=${nachname}`);
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"] li')).toHaveCount(0);
  });

  test("ein normales Mitglied kommt nicht an die Anträge", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/admin/mitglieder/antraege");
    await expect(page.locator(".hinweis.fehler")).toContainText(/vorbehalten/);
  });
});
