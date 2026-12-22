import { expect, test, type Page } from "@playwright/test";
import { alsKonto } from "./verwaltung-hilfen";
import { anmelden, NUTZER, PASSWORT, testName } from "./hilfen";

/**
 * Verein und Konto im iOS-Stil (TCM-42, docs/design/ios-stil.md, Abschnitt 4).
 *
 * Geprüft wird die Gliederung: welche Gruppen in welcher Reihenfolge stehen,
 * wohin die Zeilen führen, und die Maße, die die Vorgabe nennt (Kalender-
 * Kachel 46×50, Avatar 60, Stepper). Was die Seiten tun, prüfen die Abläufe
 * (ablaeufe, getraenke-korb, veranstaltungen, konto-tennis).
 */

async function hell(page: Page) {
  await page.evaluate(() => {
    localStorage.setItem("tcm-theme", "hell");
    document.documentElement.setAttribute("data-theme", "hell");
  });
}

/** Die Abschnittsköpfe der Seite in ihrer Reihenfolge. */
async function koepfe(page: Page): Promise<string[]> {
  return (await page.locator("main h2").allTextContents()).map((t) => t.trim());
}

test.describe("Verein und Konto im iOS-Stil (TCM-42)", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 390, height: 844 } });

  test("Verein: drei Reiter, /verein merkt sich den Arbeitsdienst", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const segment = page.getByRole("navigation", { name: "Bereich" });
    await expect(segment.getByRole("link")).toHaveText(["Getränke", "Veranstaltungen", "Arbeitsdienst"]);

    await segment.getByRole("link", { name: "Arbeitsdienst" }).click();
    await page.waitForURL(/\/verein\/arbeitsdienst$/);
    await expect(segment.getByRole("link", { name: "Arbeitsdienst" })).toHaveAttribute("aria-current", "page");
    const jahr = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4);
    // Vom Stand zuerst zu den nächsten Einsätzen, dann zu den bestätigten Stunden.
    const reihe = await koepfe(page);
    const einsaetze = reihe.findIndex((k) => /^Kommende Einsätze/.test(k));
    expect(einsaetze, reihe.join(" | ")).toBeGreaterThanOrEqual(0);
    const geleistet = reihe.indexOf(`Geleistet ${jahr}`);
    expect(geleistet, reihe.join(" | ")).toBeGreaterThanOrEqual(0);
    expect(geleistet, reihe.join(" | ")).toBeGreaterThan(einsaetze);
    const stand = reihe.findIndex((k) => /^Dein Stand/.test(k));
    if (stand >= 0) expect(stand).toBeLessThan(einsaetze);

    // Vergangene Einsätze stehen als Liste darunter, nicht hinter einem Link.
    const vergangen = reihe.indexOf("Vergangene Einsätze");
    if (vergangen >= 0) expect(vergangen).toBeGreaterThan(einsaetze);

    await page.goto("/verein");
    await expect(page).toHaveURL(/\/verein\/arbeitsdienst$/);
  });

  test("Verein am Telefon und Tablet: Reiter passen, Zeitraum und Eintragen bleiben erreichbar", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    for (const breite of [320, 390, 768, 1023]) {
      await page.setViewportSize({ width: breite, height: 900 });
      for (const bereich of ["arbeitsdienst", "veranstaltungen", "getraenke"]) {
        await page.goto(`/verein/${bereich}`);
        const reiter = page.getByRole("navigation", { name: "Bereich" }).getByRole("link");
        await expect(reiter).toHaveCount(3);
        await page.evaluate(() => document.fonts.ready.then(() => undefined));
        expect(await reiter.evaluateAll((links) => links.every((a) => a.scrollWidth <= a.clientWidth))).toBe(true);
        expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(breite);

        if (bereich === "veranstaltungen") {
          await page.getByRole("link", { name: "Vergangene Veranstaltungen" }).click();
          await expect(page).toHaveURL(/vergangen=1/);
          await page.getByRole("link", { name: "Kommende Veranstaltungen" }).click();
          await expect(page).toHaveURL(/verein\/veranstaltungen$/);
        }
      }

      await page.getByRole("button", { name: /eins mehr/ }).first().click();
      const eintragen = page.getByRole("button", { name: /^Eintragen/ });
      await expect(eintragen).toBeInViewport();
      await expect(eintragen).toBeEnabled();
      await expect(page.getByText(/Mit \+ sammelst du/)).toBeVisible();
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(breite);
      await page.getByRole("button", { name: /eins weniger/ }).first().click();
    }
  });

  test("Getränkekachel am Rechner zählt je Klick genau einmal", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 });
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const kachel = page.locator(".getraenke-liste li").first();
    await kachel.click({ position: { x: 12, y: 30 } });
    await expect(kachel.locator("output")).toHaveText("1");
    await kachel.locator(".mehr").click();
    await expect(kachel.locator("output")).toHaveText("2");
    await kachel.locator(".weniger").click();
    await expect(kachel.locator("output")).toHaveText("1");
    await kachel.locator(".weniger").click();
    await expect(kachel.locator("output")).toHaveCount(0);
  });

  test("Getränke: Dein Monat, Gruppen je Kategorie, Stepper und Korbleiste", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await hell(page);

    // Dein Monat zuerst, dann die Kategorien des Seeds, Zuletzt am Ende
    const reihe = await koepfe(page);
    expect(reihe[0]).toBe("Dein Monat");
    expect(reihe.slice(1, 3)).toEqual(["Getränke", "Essen & Snacks"]);
    expect(reihe.at(-1)).toBe("Zuletzt");
    // Der Name beginnt mit dem sichtbaren Text (WCAG 2.5.3).
    const monat = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "Europe/Berlin" }).format(new Date());
    await expect(page.getByRole("link", { name: new RegExp(`^${monat} · läuft noch`) })).toHaveAttribute("href", "#zuletzt");
    await expect(page.getByText("Wird mit der Monatsabrechnung eingezogen.").first()).toBeVisible();

    // Ohne Menge nur das Plus, mit Menge die Kapsel −/Zahl/+ in blueSoft
    const zeile = page.locator("main .getraenke-liste li").first();
    const mehr = zeile.getByRole("button", { name: /eins mehr/ });
    await expect(zeile.getByRole("button", { name: /eins weniger/ })).toHaveCount(0);
    await mehr.click();
    await expect(mehr).toBeFocused();
    const kapsel = zeile.locator(".stepper");
    // blue-soft hell: #E8F1F8
    expect(await kapsel.evaluate((el) => getComputedStyle(el).backgroundColor)).toBe("rgb(232, 241, 248)");
    await expect(zeile.getByLabel("1 gewählt, noch nicht eingetragen")).toBeVisible();

    const leiste = page.getByRole("region", { name: "Gewählte Getränke" });
    await expect(leiste).toContainText("1 Getränk");
    await expect(leiste.getByRole("button", { name: "Eintragen" })).toBeVisible();

    // Zurück auf null: Leiste weg, der Fokus steht wieder auf dem Plus
    await zeile.getByRole("button", { name: /eins weniger/ }).click();
    await expect(leiste).toHaveCount(0);
    await expect(mehr).toBeFocused();
  });

  test("Veranstaltungen: Gruppen je Monat mit Kalender-Kachel", async ({ page }) => {
    const titel = testName("Sommermannschaftsmeisterschaft mit anschließendem Grillfest");
    const admin = await alsKonto(NUTZER.admin);
    const beginn = new Date(Date.now() + 12 * 86_400_000);
    beginn.setUTCHours(17, 0, 0, 0);
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", {
      p_id: null as unknown as string,
      p_art: "termin",
      p_titel: titel,
      p_beschreibung: "",
      p_ort: "Clubhaus",
      p_beginn: beginn.toISOString(),
      p_ende: new Date(beginn.getTime() + 2 * 3_600_000).toISOString(),
      p_mit_anmeldung: false,
      p_anmeldeschluss: null as unknown as string,
      p_plaetze: null as unknown as number,
      p_begleitpersonen_erlaubt: false,
      p_gebuehr_cent: null as unknown as number,
      p_stunden: null as unknown as number,
      p_veroeffentlichen: true,
    });
    expect(error).toBeNull();

    try {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/verein/veranstaltungen");
      const zeile = page.locator(".event-zeile", { hasText: titel });
      await expect(zeile).toHaveAttribute("href", `/verein/veranstaltungen/${id}`);
      // Die Zeile steht in einer Gruppe, deren Kopf der Monat ist.
      const monat = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "Europe/Berlin" }).format(beginn);
      const gruppe = page.getByRole("region", { name: new RegExp(monat) }).filter({ has: zeile });
      await expect(gruppe).toHaveCount(1);
      const kachel = await zeile.locator(".kalender-kachel").boundingBox();
      expect(Math.round(kachel!.width)).toBe(46);
      expect(Math.round(kachel!.height)).toBe(50);

      await page.getByRole("link", { name: "Vergangene Veranstaltungen" }).click();
      await page.waitForURL(/vergangen=1$/);
      await expect(page.getByText(titel)).toHaveCount(0);
      await expect(page.getByRole("link", { name: "Kommende Veranstaltungen" })).toBeVisible();
      await page.setViewportSize({ width: 768, height: 900 });
      await page.goto(`/verein/veranstaltungen/${id}`);
      await expect(page.locator(".event-titelzeile p")).toBeVisible();
      await expect(page.locator(".eck-liste dt", { hasText: "Wann" })).toHaveCount(0);
      await expect(page.locator("#anmeldung")).toBeInViewport();
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
    await page.setViewportSize({ width: 320, height: 844 });
    await page.goto("/verein/veranstaltungen");
    const abgesagt = page.getByRole("region", { name: /^Abgesagt · .*\d{4}$/ }).locator(".event-zeile", { hasText: titel });
    await expect(abgesagt).toBeVisible();
    expect(await abgesagt.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
  });

  test("Konto: Profilzeile, Abrechnung, Rechtliches, Abmelden, Kündigen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await expect(page.getByRole("heading", { level: 1, name: "Konto" })).toBeVisible();

    // Board Konto: Profil, Abrechnung, Persönlich, Rechtliches, Abmelden, Kündigen
    const main = page.locator("main");
    const bereiche = await main.locator("section[aria-labelledby], section[aria-label]").evaluateAll((els) =>
      els.map((el) => el.getAttribute("aria-label") ?? document.getElementById(el.getAttribute("aria-labelledby") ?? "")?.textContent?.trim() ?? ""),
    );
    const erwartet = ["Profil", "Abrechnung", "Persönlich", "Rechtliches", "Abmelden"];
    expect(bereiche.filter((b) => erwartet.includes(b))).toEqual(erwartet);
    const persoenlich = page.getByRole("navigation", { name: "Persönlich" });
    for (const name of [/^Meine Daten/, /^Notfallkontakt/, /^Tennis/, /^Bankverbindung/, /^Einwilligungen/, /^Einstellungen/]) {
      await expect(persoenlich.getByRole("link", { name })).toBeVisible();
    }
    const rechtliches = page.getByRole("navigation", { name: "Rechtliches" });
    for (const href of ["/datenschutz", "/impressum"]) {
      await expect(rechtliches.locator(`a[href="${href}"]`)).toBeVisible();
    }
    await expect(page.getByRole("region", { name: "Abmelden" }).getByRole("button", { name: "Abmelden" })).toBeVisible();
    await expect(main.locator('a[href="/konto/loeschen"]').last()).toBeVisible();

    // Abrechnung: „Gesamt offen · N Posten“ oder „Nichts offen“, und der Weg zur Übersicht
    const abrechnung = page.getByRole("region", { name: "Abrechnung" });
    await expect(abrechnung).toContainText(/Gesamt offen · \d+ Posten|Nichts offen/);
    await abrechnung.getByRole("link", { name: "Abrechnung ansehen" }).click();
    await page.waitForURL(/\/konto\/abrechnung$/);
    await expect(page.getByRole("heading", { level: 1, name: "Abrechnung" })).toBeVisible();
    await expect(page.locator("main .forderungen").first()).toContainText(/Zusammen|Nichts offen\./);
    await expect(page.getByRole("link", { name: "Zurück zum Konto" })).toBeVisible();

    // Die Profilkarte führt zu den Einstellungen; die Seite trägt den Namen
    // des Mitglieds (docs/begriffe.md).
    await page.goto("/konto");
    const profil = page.getByRole("region", { name: "Profil" });
    const titel = ((await profil.getByRole("heading", { level: 2 }).textContent()) ?? "").trim();
    expect(titel.length).toBeGreaterThan(0);
    await profil.getByRole("link", { name: "Kontoeinstellungen öffnen" }).click();
    await page.waitForURL(/\/konto\/profil$/);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(titel);
    const erscheinungsbild = page.getByRole("group", { name: "Erscheinungsbild" });
    await expect(erscheinungsbild).toBeVisible();
    // Bei 390 passt der Umschalter ganz auf den Bildschirm.
    const lage = await erscheinungsbild.boundingBox();
    expect(lage!.x).toBeGreaterThanOrEqual(0);
    expect(lage!.x + lage!.width).toBeLessThanOrEqual(390);
    // Einwilligungen stehen bei Persönlich; unter Einstellungen bleibt das Erscheinungsbild.
    await expect(page.getByRole("link", { name: "Einwilligungen" })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "Zurück zum Konto" })).toHaveAttribute("href", "/konto");
    // Die Navigation des Rechners steht am Telefon nicht zusätzlich über der Seite.
    await expect(page.getByRole("navigation", { name: "Profil" })).toBeHidden();
  });

  test("Konto am Telefon hat Feldkästen und Platz für die Glocke", async ({ page }) => {
    await page.setViewportSize({ width: 320, height: 800 });
    await anmelden(page, NUTZER.mitglied);
    for (const ziel of ["daten", "notfall", "tennis"]) {
      await page.goto(`/konto/${ziel}`);
      await expect(page.locator(".kasten-felder .formraster > label").first()).toHaveCSS("border-top-style", "solid");
    }
    await page.goto("/konto/bank");
    const titel = await page.locator("h1.pagetitle").boundingBox();
    expect(titel!.y >= 60 || titel!.x + titel!.width <= 260).toBeTruthy();
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  });
});

test.describe("Verein und Konto am Rechner (Boards VereinGetraenke, KontoStart)", () => {
  test.skip(!NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");
  test.use({ viewport: { width: 1440, height: 900 } });

  test("Getränke: die helle Kapsel − 0 + steht von Anfang an, ohne gefüllten Kreis", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await hell(page);

    const zeile = page.locator("main .getraenke-liste li").first();
    const kapsel = zeile.locator(".stepper");
    const mehr = zeile.getByRole("button", { name: /eins mehr/ });
    // Weiße Kapsel mit Rand, das Plus ohne Fläche (kein blauer Kreis)
    expect(await kapsel.evaluate((el) => getComputedStyle(el).backgroundColor)).toBe("rgb(255, 255, 255)");
    expect(await kapsel.evaluate((el) => getComputedStyle(el).borderTopStyle)).toBe("solid");
    expect(await mehr.evaluate((el) => getComputedStyle(el, "::before").content)).toBe("none");
    expect(await mehr.evaluate((el) => getComputedStyle(el).backgroundColor)).toBe("rgba(0, 0, 0, 0)");
    await expect(kapsel).toContainText("0");
    expect((await mehr.boundingBox())!.width).toBe(40);

    // Mit Menge wird der Rand blau, das Minus ist ein Knopf.
    await mehr.click();
    await expect(zeile.getByLabel("1 gewählt, noch nicht eingetragen")).toBeVisible();
    expect(await kapsel.evaluate((el) => getComputedStyle(el).borderTopColor)).toBe("rgb(20, 102, 168)");
    await zeile.getByRole("button", { name: /eins weniger/ }).click();
    await expect(page.getByRole("region", { name: "Gewählte Getränke" })).toHaveCount(0);
  });

  test("Einwilligungen: Ja/Nein ist derselbe Schalter (44 × 26), die Mail-Wahl ein Auswahlfeld", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/einwilligungen");
    const fotos = page.getByRole("switch", { name: "Fotos und Veröffentlichung" });
    await expect(fotos).toHaveCSS("width", "44px");
    await expect(fotos).toHaveCSS("height", "26px");
    await expect(page.getByRole("combobox", { name: "E-Mail-Benachrichtigungen" })).toBeVisible();
    await expect(page.locator(".einwilligungs-karten .segtoggle")).toHaveCount(0);
  });

  test("Konto: in der blauen Karte ist auch der Betrag weiß", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await hell(page);

    const karte = page.locator(".konto-geld");
    await expect(karte).toBeVisible();
    for (const el of await karte.locator("p, .geld-summe").all()) {
      expect(await el.evaluate((e) => getComputedStyle(e).color)).toBe("rgb(255, 255, 255)");
    }
  });
});
