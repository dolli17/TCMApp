import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, MITGLIED_ID, NUTZER, PASSWORT, ZAHLERIN } from "./hilfen";
import { alsKonto, forderungAnlegen } from "./verwaltung-hilfen";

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
 */

async function hell(page: Page) {
  await page.evaluate(() => {
    localStorage.setItem("tcm-theme", "hell");
    document.documentElement.setAttribute("data-theme", "hell");
  });
}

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

/** Kontrast zweier Farben nach WCAG (rgb(…) oder rgba(…) ohne Transparenz). */
function kontrast(a: string, b: string): number {
  const hell = (farbe: string) => {
    const [r, g, bl] = farbe.match(/[\d.]+/g)!.slice(0, 3).map((v) => Number(v) / 255);
    const lin = (v: number) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
    return 0.2126 * lin(r!) + 0.7152 * lin(g!) + 0.0722 * lin(bl!);
  };
  const [x, y] = [hell(a), hell(b)].sort((p, q) => q - p);
  return (x! + 0.05) / (y! + 0.05);
}

/**
 * Eine nicht gewählte Filter-Kapsel hat einen Rand in rahmen, der sich vom
 * Grund mit mindestens 3:1 abhebt (WCAG 1.4.11, Entscheidung in TCM-44).
 */
async function kapselMitRand(page: Page, kapsel: Locator) {
  await expect(kapsel).toHaveCSS("border-top-width", "1px");
  await expect(kapsel).toHaveCSS("border-top-color", await token(page, "--rahmen"));
  const rand = await kapsel.evaluate((e) => getComputedStyle(e).borderTopColor);
  const grund = await token(page, "--gruppen-grund");
  expect(kontrast(rand, grund)).toBeGreaterThanOrEqual(3);
  // Die gewählte Kapsel ist genauso hoch: der Rand in blue gehört zur Fläche.
  expect((await kapsel.boundingBox())!.height).toBe(32);
}

/** Eine Gruppe: Fläche ohne Rand und Schatten, Radius der Gruppe (25). */
async function istGruppe(gruppe: Locator) {
  await expect(gruppe).toHaveCSS("border-top-width", "0px");
  await expect(gruppe).toHaveCSS("box-shadow", "none");
  await expect(gruppe).toHaveCSS("border-top-left-radius", "25px");
}

/**
 * Ein Knopf der Rückfrage steht im Aktionsblatt (TCM-55): Kapsel über die
 * ganze Breite, 50 hoch, Systemschrift – nicht wie die Knöpfe des Schritts 44.
 */
async function kleinerKnopf(knopf: Locator) {
  await expect(knopf).toHaveClass(/\bklein\b/);
  await expect(knopf).toHaveCSS("height", "50px");
  await expect(knopf).toHaveCSS("border-top-left-radius", "999px");
  expect(await knopf.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
}

/** Großer Titel: 34/700 in der Systemschrift, keine Kennzeile darüber. */
async function grosserTitel(page: Page, text: string) {
  const titel = page.locator("main h1.pagetitle");
  await expect(titel).toHaveText(text);
  await expect(titel).toHaveCSS("font-size", "34px");
  await expect(titel).toHaveCSS("font-weight", "700");
  expect(await titel.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
  await expect(page.locator("main header .kicker")).toHaveCount(0);
}

test.describe("Verwaltung im iOS-Stil (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Übersicht: großer Titel mit Datum, Kennzahlen und Aufgaben als Gruppen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin");
      await hell(page);

      await grosserTitel(page, "Verwaltung");
      // Das Datum steht als Unterzeile unter dem Titel, nicht darüber.
      const heute = new Intl.DateTimeFormat("de-DE", {
        weekday: "long", day: "numeric", month: "long", timeZone: "Europe/Berlin",
      }).format(new Date());
      await expect(page.locator("main header .unterzeile")).toHaveText(heute);

      // Kennzahlen: Kachel ohne Rand, Zahl als große Zahl (34, gleich breit)
      const mitglieder = page.locator(".kennzahl", { hasText: "Mitglieder" }).first();
      await istGruppe(mitglieder);
      const wert = mitglieder.locator(".wert");
      await expect(wert).toHaveCSS("font-size", "34px");
      await expect(wert).toHaveCSS("font-variant-numeric", "tabular-nums");

      // Bezeichnung der Kennzahl in der Systemschrift, ohne Versalien
      await expect(mitglieder.locator(".label")).toHaveCSS("text-transform", "none");

      // Die dringendste Aufgabe ist eine Gruppe (ohne Rand, Radius 25) ohne
      // Zierlinien; ihr Titel als Summe (22/700).
      const aufgabe = page.locator(".aufgabe-gross");
      if (await aufgabe.count()) {
        await istGruppe(aufgabe);
        await expect(aufgabe.locator(".linien")).toHaveCount(0);
        await expect(aufgabe.locator(".titel")).toHaveCSS("font-size", "22px");
        await expect(aufgabe.locator(".kicker")).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      }
    });

    test("Mitglieder: Segment, Suche, Filter-Kapseln und Zeilen in der Systemschrift", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      await hell(page);

      await grosserTitel(page, "Mitglieder");
      // Segment statt Reiter
      const segment = page.getByRole("navigation", { name: "Mitglieder" });
      await expect(segment).toHaveClass(/segtoggle/);
      await expect(segment.getByRole("link")).toHaveText(["Alle", /^Anträge/, "Mannschaften"]);

      // Suchfeld wie in iOS: graue Fläche ohne Rand
      await expect(page.locator(".suchfeld")).toHaveCSS("border-top-width", "0px");
      // Filter als Kapseln: gewählt in blue, sonst mit Rand in rahmen
      const filter = page.getByRole("navigation", { name: "Filter" });
      const gewaehlt = filter.locator('a[aria-current="true"]');
      await expect(gewaehlt).toHaveText("Alle");
      await expect(gewaehlt).toHaveCSS("background-color", await token(page, "--blue"));
      await expect(gewaehlt).toHaveCSS("border-top-color", await token(page, "--blue"));
      expect((await gewaehlt.boundingBox())!.height).toBe(32);
      await kapselMitRand(page, filter.getByRole("link", { name: "Jugend" }));

      // Liste als Gruppe, Zeile mit Titel 17/600, Chevron in line-2
      const liste = page.getByRole("list", { name: "Mitglieder" });
      await istGruppe(liste);
      const zeile = liste.locator(".listenzeile").first();
      const titel = zeile.locator(".titel");
      await expect(titel).toHaveCSS("font-size", "17px");
      await expect(titel).toHaveCSS("font-weight", "600");
      expect((await zeile.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      // Die Trennlinie beginnt am Namen, nicht am Rand (16 + Avatar 40 + 12).
      const linie = await liste.locator("> li").nth(1).evaluate((e) => getComputedStyle(e, "::before").left);
      expect(linie).toBe("68px");
      // Bestand ohne Versalien
      await expect(page.locator(".bestand-wahl > span")).toHaveCSS("text-transform", "none");
    });

    test("Anträge und Mannschaften: Listen höchstens 720 breit", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      for (const [pfad, titel] of [
        ["/admin/mitglieder/antraege", "Aufnahmeanträge"],
        ["/admin/mitglieder/mannschaften", "Mannschaften"],
      ] as const) {
        await page.goto(pfad);
        await grosserTitel(page, titel);
        const breite = (await page.locator("main .verwaltung").boundingBox())!.width;
        expect(breite, pfad).toBeLessThanOrEqual(720);
        expect(breite, pfad).toBeGreaterThan(600);
      }
    });

    test("Mitglied: Änderungsprotokoll als Tabelle in einer Gruppe", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto(`/admin/mitglieder/${MITGLIED_ID.mitglied}?teil=protokoll`);
      // Das Mitglied aus dem Seed hat Einträge (Anlage, Testbestand).
      const huelle = page.locator(".tabellenhuelle").first();
      await expect(huelle).toBeVisible();
      await istGruppe(huelle);
      await expect(huelle.locator("th").first()).toHaveCSS("font-size", "13px");
    });

    test("Finanzen: Kennzahlen als Kacheln, Filter-Kapseln mit Rand, Gruppen statt Karten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/finanzen");
      await hell(page);

      await grosserTitel(page, "Finanzen");
      // Segment statt Reiter
      await expect(page.getByRole("navigation", { name: "Finanzen" })).toHaveClass(/segtoggle/);

      // Kennzahlen (in der Übersicht): Kachel ohne Rand, Zahl als große Zahl (34, gleich breit)
      const kennzahl = page.locator(".kasse-kennzahlen .kennzahl").first();
      await istGruppe(kennzahl);
      await expect(kennzahl.locator(".wert")).toHaveCSS("font-size", "34px");
      await expect(kennzahl.locator(".wert")).toHaveCSS("font-variant-numeric", "tabular-nums");
      await expect(kennzahl.locator(".label")).toHaveCSS("text-transform", "none");

      await page.goto("/admin/finanzen?abschnitt=forderungen");

      // Filter der Forderungen: gewählt in blue, sonst mit Rand
      const art = page.getByRole("navigation", { name: "Art" });
      await expect(art.locator('a[aria-current="true"]')).toHaveText("Alle Arten");
      await expect(art.locator('a[aria-current="true"]')).toHaveCSS("background-color", await token(page, "--blue"));
      expect((await art.locator('a[aria-current="true"]').boundingBox())!.height).toBe(32);
      await kapselMitRand(page, art.getByRole("link", { name: "Getränke" }));

      // Quellen als Gruppe mit Zeilen
      await istGruppe(page.getByRole("list", { name: "Abrechnungen" }));

      // Einzüge: „So läuft das Geld“ als Gruppe, Überschrift als Summe
      await page.goto("/admin/finanzen?abschnitt=einzuege");
      const geld = page.locator(".geld-erklaerung");
      await istGruppe(geld);
      const h = geld.getByRole("heading", { name: "So läuft das Geld" });
      await expect(h).toHaveCSS("font-size", "22px");
      expect(await h.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
      await expect(geld.locator("li").nth(1)).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
    });

    test("Jahresbeiträge: Jahr als Kapseln, Kennzahlen und Positionen als Gruppen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/finanzen?abschnitt=beitraege");
      await hell(page);

      const jahr = page.getByRole("navigation", { name: "Jahr" });
      await expect(jahr.locator('a[aria-current="true"]')).toHaveCSS("background-color", await token(page, "--blue"));
      await kapselMitRand(page, jahr.getByRole("link").first());
      await istGruppe(page.locator(".kennzahl", { hasText: "Summe" }));
      await istGruppe(page.getByRole("list", { name: "Positionen" }));
      // Der Lauf selbst ist eine Gruppe, nicht mehr eine Karte mit Rand.
      await istGruppe(page.locator(".karte", { has: page.getByRole("heading", { name: /Forderungen/ }) }).first());
    });

    test("Einzug vorbereiten: Schritte als Gruppen, Auswahl als Zeilen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/finanzen/einzuege/neu");
      await hell(page);

      await grosserTitel(page, "Einzug vorbereiten");
      const schritte = page.locator(".einzug-schritt");
      await expect(schritte).toHaveCount(3);
      for (const schritt of await schritte.all()) await istGruppe(schritt);
      const h = schritte.first().locator(".einzug-kopf h2");
      await expect(h).toHaveCSS("font-size", "22px");
      expect(await h.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
      // Die Nummer des Schritts in blue, weiß darauf
      await expect(schritte.first().locator(".nr")).toHaveCSS("background-color", await token(page, "--blue"));

      // Jede wählbare Gruppe ist eine Zeile ohne sichtbaren Rahmen, mindestens 44 hoch.
      // Der Rand ist da, aber durchsichtig: gewählt wird er blue, ohne dass die Zeile springt.
      const gruppe = page.locator(".einzug-gruppe:not(.an)").first();
      if (await gruppe.count()) {
        await expect(gruppe).toHaveCSS("border-left-color", "rgba(0, 0, 0, 0)");
        expect((await gruppe.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      }
    });

    test("Lastschriftlauf: großer Titel ohne Kennzeile, Gruppen statt Karten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/finanzen?abschnitt=einzuege");
      // Nur Einzüge, nicht „Einzug vorbereiten“ (…/einzuege/neu) im Kopf
      const lauf = page
        .locator('a[href^="/admin/finanzen/einzuege/"]:not([href^="/admin/finanzen/einzuege/neu"])')
        .first();
      // Einen Einzug legen kasse-geld und ablaeufe an; ohne ihn gibt es nichts zu prüfen.
      test.skip((await lauf.count()) === 0, "Kein Einzug im Bestand");
      await lauf.click();
      await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/);
      await hell(page);

      const titel = page.locator("main h1.pagetitle");
      await expect(titel).toHaveCSS("font-size", "34px");
      expect(await titel.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
      await expect(page.locator(".lauf-titel .kicker")).toHaveCount(0);
      // Rückweg wie im VerwaltungsKopf: blue-ink, mindestens 44 hoch
      const zurueck = page.getByRole("link", { name: "‹ Einzüge" });
      await expect(zurueck).toHaveCSS("color", await token(page, "--blue-ink"));
      expect((await zurueck.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      // Werte der Zusammenfassung in der Systemschrift
      const wert = page.locator(".zusammenfassung dd").first();
      expect(await wert.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);

      // Je Mitglied: Gruppe mit Zeilen; Angaben und Verlauf: Gruppen statt Karten
      await istGruppe(page.getByRole("list", { name: "Je Mitglied" }));
      for (const karte of await page.locator(".lastschriftlauf .karte").all()) await istGruppe(karte);

      const schritt = page.locator(".naechster-schritt");
      if (await schritt.count()) {
        await istGruppe(schritt);
        await expect(schritt.locator(".linien")).toBeHidden();
        await expect(schritt).toHaveCSS("background-color", await token(page, "--surf"));
      }
    });

    test("Einzug bis eingereicht: gewählte Gruppe, Rückfrage, Knöpfe des nächsten Schritts", async ({ page }) => {
      test.setTimeout(90_000);
      // Ohne Gläubiger-IBAN entsteht keine Bankdatei (wie in kasse-geld).
      const supabase = await alsKonto(NUTZER.admin);
      const { data } = await supabase.from("settings").select("value").eq("key", "sepa.creditor_iban").maybeSingle();
      if (!data?.value) {
        const { error } = await supabase.rpc("set_setting", { p_key: "sepa.creditor_iban", p_value: "DE89370400440532013000" });
        expect(error).toBeNull();
      }
      await anmelden(page, NUTZER.admin);
      const beschreibung = `ZZTest Sonstiges iOS-Stil ${Date.now().toString().slice(-6)}`;
      await forderungAnlegen(page, { mitglied: ZAHLERIN, art: "misc", betrag: "7,20", beschreibung });

      await page.goto("/admin/finanzen/einzuege/neu");
      await hell(page);
      for (const box of await page.getByRole("checkbox").all()) {
        if (await box.isChecked()) await box.uncheck();
      }
      await page.getByRole("checkbox", { name: /Sonstiges/ }).first().check();

      // Die gewählte Gruppe: Kapsel in blueSoft mit Rand in blue, wie die gewählte Filter-Kapsel.
      const gewaehlt = page.locator(".einzug-gruppe.an");
      await expect(gewaehlt).toHaveCount(1);
      await expect(gewaehlt).toHaveCSS("background-color", await token(page, "--blue-soft"));
      await expect(gewaehlt).toHaveCSS("border-left-color", await token(page, "--blue"));
      await expect(gewaehlt).toHaveCSS("border-left-width", "1px");
      expect(parseFloat(await gewaehlt.evaluate((e) => getComputedStyle(e).borderTopLeftRadius))).toBeGreaterThan(20);
      // Nicht gewählte Zeilen bleiben ohne Fläche und ohne seitlichen Rand.
      const frei = page.locator(".einzug-gruppe:not(.an)").first();
      if (await frei.count()) {
        await expect(frei).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
        await expect(frei).toHaveCSS("border-left-color", "rgba(0, 0, 0, 0)");
      }

      const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
      await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });
      const anlegen = page.getByRole("button", { name: "Ankündigen und Einzug anlegen" });
      await expect(anlegen).toHaveCSS("height", "44px");
      await anlegen.click();

      // Die Knöpfe der Rückfrage stehen im Aktionsblatt; nur die Knöpfe des Schritts sind 44 hoch.
      const rueckfrage = page.getByRole("dialog", { name: "Rückfrage" });
      await expect(rueckfrage).toBeVisible();
      for (const knopf of await rueckfrage.getByRole("button").all()) await kleinerKnopf(knopf);
      await rueckfrage.getByRole("button", { name: "Ja, ankündigen" }).click();
      await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });
      await hell(page);

      const marke = page.locator(".lauf-titel .statusmarke");
      await expect(marke).toHaveText("Angekündigt");
      await expect(page.getByRole("button", { name: "Bankdatei erzeugen" })).toHaveCSS("height", "44px");
      await page.getByRole("button", { name: "Bankdatei erzeugen" }).click();
      await expect(rueckfrage).toBeVisible();
      for (const knopf of await rueckfrage.getByRole("button").all()) await kleinerKnopf(knopf);
      await rueckfrage.getByRole("button", { name: "Ja, Bankdatei erzeugen" }).click();
      await expect(marke).toHaveText("Bankdatei erzeugt", { timeout: 20_000 });

      // „Bankdatei herunterladen“ ist jetzt der Hauptknopf (TCM-70); der leise
      // „Als eingereicht vermerken“ wird beim Darüberfahren eine Stufe dunkler.
      const kasten = page.locator(".naechster-schritt");
      await expect(kasten.getByRole("link", { name: "Bankdatei herunterladen" })).toHaveClass(/\bhaupt\b/);
      const vermerken = kasten.getByRole("button", { name: "Als eingereicht vermerken" });
      await page.mouse.move(0, 0);
      await expect(vermerken).toHaveCSS("background-color", await token(page, "--surf-2"));
      await vermerken.hover();
      await expect(vermerken).toHaveCSS("background-color", await token(page, "--surf-3"));

      await vermerken.click();
      await rueckfrage.getByRole("button", { name: "Ja, eingereicht" }).click();
      await expect(marke).toHaveText("Eingereicht", { timeout: 20_000 });
    });
  });

  test.describe("dunkel", () => {
    test.use({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });

    test("Mitglieder: gewählter Filter in blue, Gruppe in surf", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      const gewaehlt = page.getByRole("navigation", { name: "Filter" }).locator('a[aria-current="true"]');
      await expect(gewaehlt).toHaveCSS("background-color", await token(page, "--blue"));
      await expect(gewaehlt).toHaveCSS("color", await token(page, "--on-brand"));
      const liste = page.getByRole("list", { name: "Mitglieder" });
      await istGruppe(liste);
      await expect(liste).toHaveCSS("background-color", await token(page, "--surf"));
    });

    test("Filter-Kapseln heben sich mit dem Rand vom Grund ab (Mitglieder und Finanzen)", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/mitglieder");
      await kapselMitRand(page, page.getByRole("navigation", { name: "Filter" }).getByRole("link", { name: "Jugend" }));
      await page.goto("/admin/finanzen?abschnitt=forderungen");
      await kapselMitRand(page, page.getByRole("navigation", { name: "Art" }).getByRole("link", { name: "Getränke" }));
      await page.goto("/admin/finanzen");
      await istGruppe(page.locator(".kasse-kennzahlen .kennzahl").first());
    });
  });

  test.describe("am Telefon", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("Übersicht: Bereiche als Gruppe mit Symbol-Kacheln in blue", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin");
      await hell(page);

      await grosserTitel(page, "Verwaltung");
      const bereiche = page.getByRole("navigation", { name: "Bereiche der Verwaltung" });
      await istGruppe(bereiche);
      const kachel = bereiche.locator(".symbolkachel").first();
      await expect(kachel).toHaveCSS("width", "29px");
      await expect(kachel).toHaveCSS("border-top-left-radius", "7px");
      await expect(kachel).toHaveCSS("background-color", await token(page, "--blue"));

      // Rückweg in eine Unterseite und zurück
      await bereiche.getByRole("link", { name: /^Mitglieder/ }).click();
      await page.waitForURL(/\/admin\/mitglieder$/);
      const zurueck = page.getByRole("link", { name: "‹ Verwaltung" });
      await expect(zurueck).toBeVisible();
      expect((await zurueck.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    });
  });
});

/**
 * Ein Feldname über dem Feld: Nebentext 15 in der Systemschrift, ohne
 * Versalien (Teil 3; vorher ein Kicker in Versalien). Steht das Feld in
 * einer Gruppe (.formraster), ist der Name das Etikett links in der Zeile:
 * 17 wie eine Zeile (TCM-54, formulare-ios-stil.spec.ts).
 */
async function feldname(feld: Locator) {
  const inGruppe = await feld.evaluate((e) => e.closest(".formraster") !== null);
  await expect(feld).toHaveCSS("text-transform", "none");
  await expect(feld).toHaveCSS("font-size", inGruppe ? "17px" : "15px");
  await expect(feld).toHaveCSS("letter-spacing", "normal");
  expect(await feld.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
}

/** Der Name einer Einstellung ist der Titel der Zeile: 17/600, ohne Versalien. */
async function einstellungsTitel(titel: Locator) {
  await expect(titel).toHaveCSS("text-transform", "none");
  await expect(titel).toHaveCSS("font-size", "17px");
  await expect(titel).toHaveCSS("font-weight", "600");
  expect(await titel.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
}

test.describe("Verwaltung im iOS-Stil, Teil 3 (TCM-44)", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test.describe("am Schreibtisch", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Veranstaltungen: großer Titel, Segment, Liste als Gruppe", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen");
      await hell(page);

      await grosserTitel(page, "Veranstaltungen");
      await expect(page.getByRole("navigation", { name: "Veranstaltungen" })).toHaveClass(/segtoggle/);
      const liste = page.getByRole("list", { name: "Veranstaltungen" });
      // Ohne Veranstaltung im Bestand steht der Leerzustand da, auch er ist eine Gruppe.
      if (await liste.count()) await istGruppe(liste);
      else await expect(page.locator(".leerzustand")).toHaveCSS("border-top-width", "0px");
    });

    test("Neue Veranstaltung: Abschnitte als Gruppen, Feldnamen ohne Versalien, Haupt-Knopf unten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen/neu");
      await hell(page);

      await expect(page.locator("main h1.pagetitle")).toHaveText("Neue Veranstaltung");
      const formular = page.locator(".veranstaltungs-formular");
      for (const abschnitt of await formular.locator("> section.karte").all()) await istGruppe(abschnitt);
      const h = formular.getByRole("heading", { name: "Was und wann" });
      await expect(h).toHaveCSS("font-size", "22px");
      expect(await h.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);

      // Feldnamen: „Titel“ statt „TITEL“
      await feldname(formular.locator("label", { has: page.getByRole("textbox", { name: "Titel" }) }).locator("> span").first());
      await feldname(formular.locator(".art-wahl-veranstaltung legend"));

      // Art als Kapseln: gewählt in blue, sonst mit Rand
      const art = formular.locator(".art-wahl-veranstaltung");
      const fest = art.getByRole("button", { name: "Fest" });
      await expect(fest).toHaveAttribute("aria-pressed", "true");
      await expect(fest).toHaveCSS("background-color", await token(page, "--blue"));
      await kapselMitRand(page, art.getByRole("button", { name: "Termin" }));

      // Haupt-Knopf über die ganze Breite des Formulars, der Entwurf leise darunter
      const breite = (await formular.boundingBox())!.width;
      const haupt = page.getByRole("button", { name: "Veröffentlichen" });
      const entwurf = page.getByRole("button", { name: "Als Entwurf speichern" });
      const hauptBox = (await haupt.boundingBox())!;
      expect(hauptBox.width).toBe(breite);
      expect(hauptBox.height).toBe(52);
      expect((await entwurf.boundingBox())!.y).toBeGreaterThan(hauptBox.y);
      await expect(entwurf).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      // Die Formularseite ist eine Liste, also höchstens 720 breit.
      expect(breite).toBeLessThanOrEqual(720);
    });

    test("Veranstaltung: Rückweg, Kennzahlen und Stand als Gruppen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen");
      const eintrag = page.getByRole("list", { name: "Veranstaltungen" }).locator("a").first();
      // Veranstaltungen legt veranstaltungen.spec an; ohne sie gibt es nichts zu prüfen.
      test.skip((await eintrag.count()) === 0, "Keine Veranstaltung im Bestand");
      await eintrag.click();
      await page.waitForURL(/\/admin\/veranstaltungen\/[0-9a-f-]{36}$/);
      await hell(page);

      const titel = page.locator("main h1.pagetitle");
      await expect(titel).toHaveCSS("font-size", "34px");
      const zurueck = page.getByRole("link", { name: "‹ Veranstaltungen" });
      await expect(zurueck).toHaveCSS("color", await token(page, "--blue-ink"));
      expect((await zurueck.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      await istGruppe(page.getByRole("region", { name: "Stand" }));
      const kennzahl = page.locator(".kennzahl").first();
      if (await kennzahl.count()) {
        await istGruppe(kennzahl);
        await expect(kennzahl.locator(".wert")).toHaveCSS("font-size", "34px");
        await expect(kennzahl.locator(".label")).toHaveCSS("text-transform", "none");
      }
    });

    test("Arbeitsdienst: Kennzahlen, Jahr als Kapseln, Einsatz im Blatt mit Haupt-Knopf", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/arbeitsdienst");
      await hell(page);

      await grosserTitel(page, "Arbeitsdienst");
      const kennzahl = page.locator(".kennzahl").first();
      await istGruppe(kennzahl);
      await expect(kennzahl.locator(".wert")).toHaveCSS("font-size", "34px");
      await expect(kennzahl.locator(".wert")).toHaveCSS("font-variant-numeric", "tabular-nums");
      await expect(kennzahl.locator(".label")).toHaveCSS("text-transform", "none");

      const jahr = page.getByRole("navigation", { name: "Jahr" });
      await expect(jahr.locator('a[aria-current="true"]')).toHaveCSS("background-color", await token(page, "--blue"));
      await kapselMitRand(page, jahr.getByRole("link").first());
      await kapselMitRand(page, page.getByRole("navigation", { name: "Stand" }).getByRole("link", { name: "Offen" }));

      // Jahresausgleich: Gruppe statt Karte
      const ausgleich = page.locator(".karte", { has: page.getByRole("heading", { name: /^Jahresausgleich/ }) });
      await istGruppe(ausgleich);

      // Einsatz eintragen: Blatt mit Abbrechen oben links und „Eintragen“ als Haupt-Knopf unten.
      await page.getByRole("button", { name: /: Einsatz eintragen$/ }).first().click();
      const blatt = page.locator("dialog.blatt[open]");
      await expect(blatt).toBeVisible();
      await expect(blatt.getByRole("button", { name: "Abbrechen" })).toHaveCount(1);
      const eintragen = blatt.getByRole("button", { name: "Eintragen" });
      await expect(eintragen).toHaveClass(/\bhaupt\b/);
      await expect(eintragen).toHaveCSS("height", "52px");
      await feldname(blatt.locator("label", { has: page.getByRole("spinbutton") }).locator("> span").first());
      await blatt.getByRole("button", { name: "Abbrechen" }).click();
      await expect(blatt).toHaveCount(0);
    });

    test("Getränke: nächster Schritt als Gruppe, Feldnamen und Einstellungen ohne Versalien", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/getraenke");
      await hell(page);

      await grosserTitel(page, "Getränke");
      const schritt = page.locator(".naechster-schritt");
      await istGruppe(schritt);
      await expect(schritt).toHaveCSS("background-color", await token(page, "--surf"));
      await expect(schritt.locator(".titel")).toHaveCSS("font-size", "22px");

      await istGruppe(page.getByRole("list", { name: "Getränke", exact: true }));
      await istGruppe(page.getByRole("list", { name: "Getränkemonate" }));
      // „Preis ändern“: Gruppe statt Karte, Feldnamen ohne Versalien
      const preis = page.locator(".karte", { has: page.getByRole("heading", { name: "Preis ändern" }) });
      await istGruppe(preis);
      await feldname(preis.locator("label > span").first());
      // Regeln der Abrechnung: der Name als Titel der Zeile
      await einstellungsTitel(page.locator(".einstellung > .titel", { hasText: "Mindestbetrag" }));
    });

    test("Plätze & Serien, Beitragsarten und Regeln: Einstellungen ohne Versalien", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze");
      await hell(page);
      await grosserTitel(page, "Plätze & Serien");
      await expect(page.getByRole("navigation", { name: "Plätze und Serien" })).toHaveClass(/segtoggle/);
      await einstellungsTitel(page.locator(".einstellung > .titel").first());

      await page.goto("/admin/finanzen?abschnitt=arten");
      await istGruppe(page.getByRole("list", { name: "Beitragsarten" }));
      await page.getByRole("list", { name: "Beitragsarten" }).getByRole("button", { name: /Neue Beitragsart/ }).click();
      const blatt = page.locator("dialog.blatt[open]");
      await feldname(blatt.locator("label > span").first());
      await blatt.getByRole("button", { name: "Abbrechen" }).click();

      await page.goto("/admin/finanzen?abschnitt=regeln");
      await einstellungsTitel(page.locator(".einstellung > .titel").first());
    });

    test("System, Merkmale und Protokoll: großer Titel, Einstellungen ohne Versalien", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/system");
      await hell(page);
      await grosserTitel(page, "System");
      await einstellungsTitel(page.locator(".einstellung > .titel", { hasText: "Stundensatz" }));

      await page.goto("/admin/system/merkmale");
      await expect(page.locator("main h1.pagetitle")).toHaveText("Merkmale");
      await expect(page.locator("main h1.pagetitle")).toHaveCSS("font-size", "34px");
      await page.goto("/admin/system/protokoll");
      await expect(page.locator("main h1.pagetitle")).toHaveText("Protokoll");
      for (const feld of await page.locator("main label > span:first-child").all()) await feldname(feld);
    });
    test("Mitglied: Karten als Gruppen, die Gefahrenzone behält ihren roten Rand", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto(`/admin/mitglieder/${MITGLIED_ID.mitglied}?teil=stammdaten`);
      await hell(page);
      const karte = page.locator("main .verwaltung .karte").first();
      await istGruppe(karte);

      await page.goto(`/admin/mitglieder/${MITGLIED_ID.mitglied}?teil=austritt`);
      const zone = page.getByRole("region", { name: "Datensatz beenden" });
      await expect(zone).toHaveCSS("border-top-width", "1px");
      expect(await zone.evaluate((e) => getComputedStyle(e).borderTopColor)).not.toBe(await token(page, "--line"));
    });

    test("Serie bearbeiten: Blatt mit Abbrechen oben links und Haupt-Knopf unten", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze?ansicht=serien");
      const zeile = page.locator("button.listenzeile").first();
      test.skip((await zeile.count()) === 0, "Keine Serie im Bestand");
      await zeile.click();
      const blatt = page.getByRole("dialog", { name: "Serie bearbeiten" });
      await expect(blatt.locator(".blatt-kopf .blatt-abbrechen")).toHaveText("Abbrechen");
      await expect(blatt.getByRole("button", { name: "Abbrechen" })).toHaveCount(1);
      await expect(blatt.getByRole("button", { name: "Schließen" })).toHaveCount(0);
      const speichern = blatt.getByRole("button", { name: "Änderung speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      await expect(speichern).toHaveCSS("height", "52px");
      await blatt.getByRole("button", { name: "Abbrechen" }).click();
      await expect(blatt).toHaveCount(0);
    });

    test("Merkmal anlegen: Speichern als Haupt-Knopf über die ganze Breite", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/system/merkmale");
      await page.getByRole("button", { name: "Merkmal anlegen" }).click();
      const blatt = page.locator("dialog.blatt[open]");
      const speichern = blatt.getByRole("button", { name: "Speichern" });
      await expect(speichern).toHaveClass(/\bhaupt\b/);
      const breite = (await blatt.locator(".detailkopf.aktionen").boundingBox())!.width;
      expect((await speichern.boundingBox())!.width).toBe(breite);
      await blatt.getByRole("button", { name: "Abbrechen" }).click();
    });

    test("Protokoll: der Knopf im Filter ist ein Zweit-Knopf in der Systemschrift", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/system/protokoll");
      // Seit TCM-55 sind alle Knöpfe 17/600 in der Systemschrift; der Filter
      // bleibt getönt (Zweit), nicht gefüllt.
      const anzeigen = page.getByRole("button", { name: "Anzeigen" });
      await expect(anzeigen).toHaveCSS("font-size", "17px");
      expect(await anzeigen.evaluate((e) => getComputedStyle(e).fontFamily)).toMatch(/^system-ui/);
      await expect(anzeigen).toHaveCSS("background-color", await token(page, "--blue-soft"));
    });
  });

  test.describe("dunkel", () => {
    test.use({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });

    test("Neue Veranstaltung und Getränke: Kapseln mit Rand, Gruppen in surf", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/veranstaltungen/neu");
      await kapselMitRand(page, page.locator(".art-wahl-veranstaltung").getByRole("button", { name: "Termin" }));
      const abschnitt = page.locator(".veranstaltungs-formular > section.karte").first();
      await istGruppe(abschnitt);
      await expect(abschnitt).toHaveCSS("background-color", await token(page, "--surf"));

      await page.goto("/admin/getraenke");
      await expect(page.locator(".naechster-schritt")).toHaveCSS("background-color", await token(page, "--surf"));
    });
  });
});
