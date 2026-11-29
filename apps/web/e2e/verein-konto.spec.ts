import { expect, test, type Page } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, PASSWORT, testName } from "./hilfen";

/**
 * Verein und Konto im iOS-Stil (TCM-42, docs/design/ios-stil.md, Abschnitt 4).
 *
 * Geprüft wird die Gliederung: welche Gruppen in welcher Reihenfolge stehen,
 * wohin die Zeilen führen, und die Maße, die die Vorgabe nennt (Kalender-
 * Kachel 46×50, Avatar 60, Stepper). Was die Seiten tun, prüfen die Abläufe
 * (ablaeufe, getraenke-korb, veranstaltungen, konto-tennis, mannschaft).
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
    // Dein Stand (nur mit Soll) → Kommende Einsätze → Geleistet
    const reihe = await koepfe(page);
    const einsaetze = reihe.findIndex((k) => /^Kommende Einsätze/.test(k));
    expect(einsaetze, reihe.join(" | ")).toBeGreaterThanOrEqual(0);
    expect(reihe.indexOf(`Geleistet ${jahr}`), reihe.join(" | ")).toBeGreaterThan(einsaetze);
    const stand = reihe.findIndex((k) => /^Dein Stand/.test(k));
    if (stand >= 0) expect(stand).toBeLessThan(einsaetze);

    // Vergangene Einsätze als Zeile in blue-ink und zurück
    await page.getByRole("link", { name: "Vergangene Einsätze" }).click();
    await page.waitForURL(/\/verein\/arbeitsdienst\?vergangen=1$/);
    await expect(page.getByRole("link", { name: "Kommende Einsätze" })).toBeVisible();

    await page.goto("/verein");
    await expect(page).toHaveURL(/\/verein\/arbeitsdienst$/);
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
    await expect(page.getByText("Wird mit der Monatsabrechnung eingezogen.")).toBeVisible();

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
    test.skip(!NUTZER.admin, "Admin fehlt in .env.local");
    const titel = testName("Kachel");
    const admin = createClient(
      process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
      { auth: { persistSession: false } },
    );
    const { error: anmeldefehler } = await admin.auth.signInWithPassword({ email: NUTZER.admin, password: PASSWORT });
    expect(anmeldefehler).toBeNull();
    const beginn = new Date(Date.now() + 12 * 86_400_000);
    beginn.setUTCHours(17, 0, 0, 0);
    const { data: id, error } = await admin.rpc("event_speichern", {
      p_id: null as unknown as string,
      p_kind: "termin",
      p_title: titel,
      p_description: "",
      p_location: "Clubhaus",
      p_starts_at: beginn.toISOString(),
      p_ends_at: new Date(beginn.getTime() + 2 * 3_600_000).toISOString(),
      p_registration_enabled: false,
      p_registration_deadline: null as unknown as string,
      p_max_participants: null as unknown as number,
      p_companions_allowed: false,
      p_fee_cents: null as unknown as number,
      p_work_hours: null as unknown as number,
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
    } finally {
      await admin.rpc("event_absagen", { p_id: id! });
    }
  });

  test("Konto: Profilzeile, Abrechnung, Rechtliches, Abmelden, Kündigen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await expect(page.getByRole("heading", { level: 1, name: "Konto" })).toBeVisible();

    // Reihenfolge der Links und Knöpfe im Inhalt
    const main = page.locator("main");
    const ziele = await main.locator("a.gruppen-zeile, button.gruppen-zeile").evaluateAll((els) =>
      els.map((el) => el.getAttribute("href") ?? el.textContent?.trim() ?? ""),
    );
    const erwartet = ["/konto/profil", "/konto/abrechnung", "/datenschutz", "/impressum", "Abmelden", "/konto/loeschen"];
    const gefunden = ziele.filter((z) => erwartet.includes(z) || z === "/verein/arbeitsdienst");
    // Der Arbeitsdienst steht zwischen Abrechnung und Datenschutz, wenn es ein Soll gibt.
    expect(gefunden.filter((z) => z !== "/verein/arbeitsdienst")).toEqual(erwartet);
    if (gefunden.includes("/verein/arbeitsdienst")) {
      expect(gefunden.indexOf("/verein/arbeitsdienst")).toBe(2);
    }

    // Profilzeile: Avatar 60
    const avatar = await main.locator(".profil-zeile .avatar").boundingBox();
    expect(Math.round(avatar!.width)).toBe(60);
    expect(Math.round(avatar!.height)).toBe(60);

    // Abrechnung: eine Zeile „Offen · N Posten“ oder „Nichts offen“
    await expect(page.getByRole("heading", { name: "Abrechnung" })).toBeVisible();
    await expect(main.locator('a[href="/konto/abrechnung"]')).toHaveText(/^(Offen\s*\d+ Posten|Nichts offen)/);
    await main.locator('a[href="/konto/abrechnung"]').click();
    await page.waitForURL(/\/konto\/abrechnung$/);
    await expect(page.getByRole("heading", { level: 1, name: "Abrechnung" })).toBeVisible();
    await expect(page.locator("main .forderungen").first()).toContainText(/Zusammen|Nichts offen\./);
    await expect(page.getByRole("link", { name: "‹ Konto" })).toBeVisible();

    // Die Profilzeile führt zu Persönlich und Einstellungen; die Seite trägt
    // den Namen des Mitglieds (docs/begriffe.md), die Unterseiten führen dorthin zurück.
    await page.goto("/konto");
    const titel = ((await main.locator(".profil-zeile .titel b").textContent()) ?? "").trim();
    expect(titel.length).toBeGreaterThan(0);
    await main.locator('a[href="/konto/profil"]').click();
    await page.waitForURL(/\/konto\/profil$/);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(titel);
    expect(await koepfe(page)).toEqual(["Persönlich", "Einstellungen"]);
    await expect(page.getByRole("group", { name: "Erscheinungsbild" })).toBeVisible();
    // Bei 390 passt der Umschalter nicht neben den Titel: er steht als eigene
    // Zeile darunter, bündig mit dem Text und ganz innerhalb der Gruppe.
    const lage = await page.locator(".erscheinungsbild-zeile").evaluate((el) => {
      const zeile = el.getBoundingClientRect();
      const titel = el.querySelector(".titel")!.getBoundingClientRect();
      const umschalter = el.querySelector(".segtoggle")!.getBoundingClientRect();
      return { titelLinks: titel.left, titelUnten: titel.bottom, links: umschalter.left, oben: umschalter.top, rechts: umschalter.right, zeileRechts: zeile.right, zeileUnten: zeile.bottom, unten: umschalter.bottom };
    });
    expect(lage.oben).toBeGreaterThanOrEqual(lage.titelUnten);
    expect(Math.round(lage.links)).toBe(Math.round(lage.titelLinks));
    expect(lage.rechts).toBeLessThanOrEqual(lage.zeileRechts - 12);
    expect(lage.unten).toBeLessThanOrEqual(lage.zeileUnten);
    await page.getByRole("link", { name: "Meine Daten" }).click();
    await page.waitForURL(/\/konto\/daten$/);
    await page.getByRole("link", { name: `‹ ${titel}` }).click();
    await page.waitForURL(/\/konto\/profil$/);
  });
});
