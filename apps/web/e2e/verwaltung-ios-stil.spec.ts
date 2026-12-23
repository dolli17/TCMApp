import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, MITGLIED_ID, NUTZER, PASSWORT } from "./hilfen";

/**
 * Verwaltung im iOS-Stil (TCM-44, Teil 1: Übersicht und Mitglieder,
 * Teil 2: Kasse und Einzug, Teil 3: der Rest und die Formulare;
 * docs/design/ios-stil.md, Abschnitt 4 „Nur im Web“).
 *
 * Geprüft werden die Bausteine, die die Vorgabe nennt: großer Titel ohne
 * Kennzeile, gruppierte Listen ohne Rand und Schatten, Zeilen in der
 * Systemschrift, Segment statt Reiter, Tabellen als Gruppe, Listen höchstens
 * 720 breit. Was die Seiten tun, prüfen mitglieder, mitglieder-verwaltung,
 * mannschaft und onboarding.
 *
 * Seit dem neuen Webdesign (Board „TCM Web – neues Design“, Dezember 2026)
 * folgt die Verwaltung am Schreibtisch dem Board statt docs/design/ios-stil.md
 * Abschnitt 4. Die Tests für Titel, Kapseln, Gruppen und Kennzahlen der alten
 * Seiten sind deshalb gestrichen; was die neuen Seiten zeigen, prüfen
 * ablaeufe, kasse-geld und mitglieder. Übrig bleibt, was weiter gilt.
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

/** Eine Gruppe: Fläche ohne Rand und Schatten, Radius der Gruppe (25). */
async function istGruppe(gruppe: Locator) {
  await expect(gruppe).toHaveCSS("border-top-width", "0px");
  await expect(gruppe).toHaveCSS("box-shadow", "none");
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

test.describe("Verwaltung im iOS-Stil (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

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


});

test.describe("Verwaltung im iOS-Stil, Teil 3 (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Serie bearbeiten: Blatt mit ✕ oben rechts und Haupt-Knopf unten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze?ansicht=serien");
      // Die Serien stehen seit dem Umbau als Tabelle; der Seed hat zwei.
      await page.getByRole("table", { name: "Serien" }).getByRole("button", { name: / bearbeiten$/ }).first().click();
      const blatt = page.getByRole("dialog", { name: "Serie bearbeiten" });
      await expect(blatt.locator(".blatt-kopf .blatt-zu")).toHaveAccessibleName("Schließen");
      await expect(blatt.getByRole("button", { name: "Abbrechen" })).toHaveCount(0);
      const speichern = blatt.getByRole("button", { name: "Änderung speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      await expect(speichern).toHaveCSS("height", "48px");
      await blatt.getByRole("button", { name: "Schließen" }).click();
      await expect(blatt).toHaveCount(0);
    });

    test("Merkmal anlegen: Speichern als Haupt-Knopf über die ganze Breite", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/einstellungen/mitgliederfelder");
      await page.getByRole("button", { name: "Merkmal anlegen" }).click();
      const blatt = page.locator("dialog.blatt[open]");
      const speichern = blatt.getByRole("button", { name: "Speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      const breite = (await blatt.locator(".detailkopf.aktionen").boundingBox())!.width;
      expect((await speichern.boundingBox())!.width).toBe(breite);
      await blatt.getByRole("button", { name: "Schließen" }).click();
    });

    test("Protokoll: Filter als Kapselleiste, Anzeigen als Haupt-Knopf, Einträge nach Tagen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/einstellungen/protokoll");
      const anzeigen = page.getByRole("button", { name: "Anzeigen" });
      await expect(anzeigen).toHaveCSS("background-color", await token(page, "--blue"));
      // Bereich und Person als runde Kapseln in einer Leiste
      await expect(page.getByLabel("Bereich")).toHaveCSS("border-top-left-radius", "999px");
      // Einträge stehen unter einer Tagesüberschrift, die Uhrzeit rechts
      const tag = page.locator(".protokoll-tag").first();
      await expect(tag.locator("h2")).toBeVisible();
      await expect(tag.locator(".protokoll-eintrag time").first()).toHaveText(/^\d{2}:\d{2}$/);
    });
  });

});

test.describe("Verwaltung bei wenig Platz", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  async function ohneUeberlauf(bereich: Locator) {
    await expect(bereich).toBeVisible();
    await expect.poll(() => bereich.evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(1);
  }

  test("Serien als Liste und neues Blatt am Telefon", async ({ page }) => {
    await page.setViewportSize({ width: 320, height: 640 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze?ansicht=serien");
    await ohneUeberlauf(page.locator("html"));
    await ohneUeberlauf(page.locator(".serien-tabelle"));
    await page.getByRole("link", { name: "Neue Serie" }).click();
    const blatt = page.getByRole("dialog", { name: "Neue Serie" });
    await ohneUeberlauf(blatt);
    await expect(blatt.locator(".kapsel-feld input[type=time][step='1800']")).toHaveCount(2);
    await expect(blatt.locator(".kapsel-feld input[type=date]")).toHaveCount(2);
    await blatt.getByLabel("Titel", { exact: true }).fill("Training");
    const von = blatt.getByLabel("Von", { exact: true });
    await von.focus();
    await expect(von).toHaveCSS("opacity", "1");
    await blatt.getByLabel("Ab", { exact: true }).fill("");
    await expect(blatt.getByText("Bitte Zeitraum und Uhrzeiten ergänzen.")).toBeVisible();
    await expect(blatt.getByRole("button", { name: /anlegen$/ })).toBeDisabled();
    await blatt.getByRole("button", { name: /anlegen$/ }).scrollIntoViewIfNeeded();
    await expect(blatt.getByRole("button", { name: /anlegen$/ })).toBeInViewport();
    await blatt.getByRole("button", { name: "Schließen" }).click();
    await expect(page).toHaveURL(/ansicht=serien$/);
  });

  test("Belegung zeigt freie Stunden und ausreichend große Platzknöpfe", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze");
    await ohneUeberlauf(page.locator(".status-verwaltung").first());
    await page.goto("/admin/plaetze?sperren=1");
    const plaetze = page.locator(".sperrformular .chipwahl");
    await ohneUeberlauf(plaetze);
    for (const knopf of await plaetze.getByRole("button").all()) {
      const masse = await knopf.boundingBox();
      expect(Math.min(masse!.width, masse!.height)).toBeGreaterThanOrEqual(44);
    }
  });

  test("Plätze am Telefon: Segment führt zu Belegung, Serien und Sperrungen", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze");
    const segment = page.getByRole("navigation", { name: "Ansicht" });
    await expect(segment.getByRole("link", { name: "Belegung" })).toHaveAttribute("aria-current", "page");
    // Statt der einzelnen Wechselknöpfe; die Hauptaktion bleibt im Kopf.
    await expect(page.locator(".verwaltung-kopf").getByRole("link", { name: "Serien" })).toBeHidden();
    // Am Telefon heißt der Knopf kurz „Sperren“ (knopfKurz).
    await expect(page.locator(".verwaltung-kopf").getByRole("button", { name: /^(Plätze )?sperren$/i })).toBeVisible();
    await ohneUeberlauf(segment);

    await segment.getByRole("link", { name: "Sperrungen" }).click();
    await page.waitForURL(/ansicht=sperrungen/);
    await expect(page.getByRole("heading", { name: "Sperrungen", level: 1 })).toBeVisible();
    await expect(segment.getByRole("link", { name: "Sperrungen" })).toHaveAttribute("aria-current", "page");
    await expect(page.locator(".verwaltung-kopf").getByRole("link", { name: "Belegung" })).toBeHidden();
    for (const link of await segment.getByRole("link").all()) {
      expect((await link.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    }

    await segment.getByRole("link", { name: "Serien" }).click();
    await page.waitForURL(/ansicht=serien/);
    await expect(segment.getByRole("link", { name: "Serien" })).toHaveAttribute("aria-current", "page");

    // Am Rechner führt das Untermenü, das Segment entfällt.
    await page.setViewportSize({ width: 1280, height: 900 });
    await expect(segment).toBeHidden();
    await expect(page.locator(".verwaltung-kopf").getByRole("link", { name: "Belegung" })).toBeVisible();
  });

  test("Mitglieder, Aktenreiter und Arbeitsdienst passen neben die Navigation", async ({ page }) => {
    await page.setViewportSize({ width: 1024, height: 800 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");
    await ohneUeberlauf(page.locator(".mitglieder-tabelle"));
    const filter = page.locator(".mitglieder-filter .filter-menue").first();
    await filter.locator("summary").click();
    await ohneUeberlauf(filter.locator(".filter-liste"));
    await filter.locator("summary").press("Escape");
    await page.getByRole("button", { name: "Neues Mitglied" }).first().click();
    const blatt = page.getByRole("dialog", { name: "Mitglied anlegen" });
    await ohneUeberlauf(blatt);
    await expect(blatt.getByRole("button", { name: "Anlegen", exact: true })).toHaveClass(/haupt/);
    await blatt.getByRole("button", { name: "Schließen" }).click();
    await page.goto(`/admin/mitglieder/${MITGLIED_ID.mitglied}`);
    await ohneUeberlauf(page.locator(".verlauf-reiter"));
    await page.getByRole("link", { name: "Person bearbeiten" }).click();
    await expect(page.locator('.kapsel-feld input[name="wert:geburtsdatum"]')).toHaveCount(1);
    await page.goto("/admin/arbeitsdienst");
    await ohneUeberlauf(page.locator(".dienst-tabelle"));
  });
});
