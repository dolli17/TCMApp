import { expect, test, type Page } from "@playwright/test";

/**
 * Darstellung: Theme-Wahl und die beiden Layoutzustände.
 *
 * Diese Tests greifen bewusst nicht auf Klassennamen zu, wo eine Rolle oder
 * eine Beschriftung reicht - sonst brechen sie beim nächsten Designwechsel
 * wieder, ohne dass etwas kaputt wäre.
 */

import { anmelden as anmeldenAls, freieStunde, mitspielerWaehlen, MITSPIELER, NUTZER, tagIn, waehleUndBuche } from "./hilfen";
import { FREMDE_BUCHUNG } from "./testbestand-zuruecksetzen";

/** Der Tag nach heute in Europe/Berlin, JJJJ-MM-TT. 11–15 Uhr hält der Seed dort frei. */
const morgen = () => tagIn(1);

const MITGLIED = NUTZER.mitglied;
const ADMIN = NUTZER.admin;

/** Ohne Angabe meldet sich hier das normale Mitglied an. */
async function anmelden(page: Page, email: string = MITGLIED) {
  await anmeldenAls(page, email);
}

test.describe("Theme", () => {
  test("die Wahl bleibt nach dem Neuladen erhalten", async ({ page }) => {
    await anmelden(page);
    await page.goto("/konto/profil");

    await page.getByRole("group", { name: "Erscheinungsbild" }).getByRole("button", { name: "Dunkel" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dunkel");

    // Der eigentliche Punkt: nach dem Neuladen muss das Attribut sofort da
    // sein. Setzt es erst React, blitzt beim Laden das helle Theme auf.
    await page.reload();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dunkel");
  });

  test("zurück auf Systemeinstellung entfernt die Übersteuerung", async ({ page }) => {
    await anmelden(page);
    await page.goto("/konto/profil");

    const gruppe = page.getByRole("group", { name: "Erscheinungsbild" });
    await gruppe.getByRole("button", { name: "Hell" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "hell");

    await gruppe.getByRole("button", { name: "System" }).click();
    await expect(page.locator("html")).not.toHaveAttribute("data-theme", /.+/);
  });

  test("das dunkle Theme färbt tatsächlich um", async ({ page }) => {
    await anmelden(page);
    await page.goto("/konto/profil");
    const gruppe = page.getByRole("group", { name: "Erscheinungsbild" });

    await gruppe.getByRole("button", { name: "Hell" }).click();
    const hell = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);

    await gruppe.getByRole("button", { name: "Dunkel" }).click();
    const dunkel = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);

    expect(hell).not.toBe(dunkel);
    // #07111D - der Hintergrund des dunklen Themes
    expect(dunkel).toBe("rgb(7, 17, 29)");
  });
});

test.describe("Anmeldeseiten", () => {
  test("folgen dem gewählten Theme: hell ist der Gruppengrund", async ({ page }) => {
    // Keine erzwungen dunkle Bühne; seit TCM-56 der Grund wie die anderen Seiten.
    await page.goto("/login");
    await page.evaluate(() => {
      localStorage.setItem("tcm-theme", "hell");
      document.documentElement.setAttribute("data-theme", "hell");
    });
    const grund = await page.locator(".auth").evaluate((el) => getComputedStyle(el).backgroundColor);
    // #F1F4F8 - gruppenGrund des hellen Themes
    expect(grund).toBe("rgb(241, 244, 248)");
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Willkommen zurück auf dem Platz.");
    await expect(page.getByRole("link", { name: "Antrag stellen" })).toBeVisible();
  });
});

test.describe("Layout", () => {
  test("Plätze bei 768 px: Glocke, alle Nummern und ausreichend große Startzeiten", async ({ page }) => {
    await page.setViewportSize({ width: 768, height: 900 });
    await anmelden(page);
    await page.goto(`/plan?tag=${morgen()}`);
    await expect(page.locator(".glocke")).toBeInViewport({ ratio: 1 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(768);
    const nummern = page.locator(".spalten-kopf .kurz");
    await expect(nummern).toHaveCount(8);
    await expect(nummern.last()).toHaveText("8");
    await expect(nummern.last()).toBeInViewport({ ratio: 1 });
    const zeit = await freieStunde(page, "Platz 8", "11:00").boundingBox();
    expect(zeit!.width).toBeGreaterThanOrEqual(44);
    expect(zeit!.height).toBeGreaterThanOrEqual(44);

    await freieStunde(page, "Platz 8", "11:00").click();
    const leiste = page.getByRole("region", { name: "Auswahl" });
    await expect(leiste).toBeVisible();
    const raster = page.locator(".raster-scroller");
    await expect.poll(async () => {
      const box = (await raster.boundingBox())!;
      return (await leiste.boundingBox())!.y - (box.y + box.height);
    }).toBeGreaterThanOrEqual(0);
  });

  test("Platzplan nutzt am Rechner die Resthöhe und zeigt auf hohen Bildschirmen den ganzen Tag", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 800 });
    await anmelden(page);
    await page.goto(`/plan?tag=${morgen()}`);
    const karte = page.locator(".plan-raster .raster");
    const raster = karte.locator(".raster-scroller");
    await expect(karte).toBeVisible();
    const unten = await karte.evaluate((el) => innerHeight - el.getBoundingClientRect().bottom);
    expect(unten).toBeGreaterThanOrEqual(20);
    expect(unten).toBeLessThanOrEqual(28);
    // Im Seed öffnet der Verein 13 Stunden, von 8 bis 21 Uhr.
    const tag = raster.locator(".raster-koerper");
    const vorher = (await tag.boundingBox())!.height;
    expect(vorher).toBeGreaterThanOrEqual(13 * 44);
    expect((await raster.boundingBox())!.height).toBeGreaterThanOrEqual(9 * 44);
    await page.setViewportSize({ width: 1440, height: 1000 });
    expect(await raster.evaluate((el) => el.scrollHeight - el.clientHeight)).toBeLessThanOrEqual(1);
    const nachher = (await tag.boundingBox())!.height;
    expect(nachher).toBeGreaterThan(vorher);
    expect(nachher).toBeLessThanOrEqual(13 * 56);
  });

  test("Heute scrollt nur das Raster zur Uhrzeit und behält den Fokus außerhalb", async ({ page }) => {
    await anmelden(page);
    await page.goto("/plan");
    const raster = page.locator(".raster-scroller");
    const jetzt = raster.locator(".jetzt-linie");
    if (await jetzt.count()) await expect(jetzt).toBeInViewport();
    await expect(page.locator(".plan-segmente")).toBeInViewport();
    await expect(raster).not.toBeFocused();
    expect(await raster.evaluate((el) => el.contains(document.activeElement))).toBe(false);
    await page.goto(`/plan?tag=${morgen()}`);
    expect(await raster.evaluate((el) => el.scrollTop)).toBe(0);
  });

  // "/" ist Home - mit wischbaren Reihen bis an den Rand besonders anfaellig.
  const SEITEN = ["/", "/plan", "/plan/spiele", "/verein/getraenke", "/verein/veranstaltungen", "/verein/arbeitsdienst", "/konto", "/konto/profil", "/konto/abrechnung", "/konto/daten", "/konto/tennis"];

  test.describe("Telefon (390px)", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("Bottom-Navigation statt Seitenleiste", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");

      await expect(page.locator(".schwebeleiste")).toBeVisible();
      await expect(page.locator(".seitenleiste")).toBeHidden();
    });

    test("die Plätze zeigen am Telefon denselben Belegungsplan", async ({ page }) => {
      // Das Raster ist auch auf dem Telefon die Startansicht. Die Liste ist optional.
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);

      await expect(page.locator(".plan-raster .raster")).toBeVisible();
      await expect(page.locator(".raster .spalten-kopf")).toHaveCount(8);
      await expect(page.getByRole("button", { name: "Nur freie Zeiten" })).toHaveAttribute("aria-pressed", "false");
    });

    test("Der Tageswechsel verwirft die Auswahl ohne Warnung über einen belegten Platz", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${tagIn(3)}`);
      await freieStunde(page, "Platz 8", "12:00").click();
      const leiste = page.getByRole("region", { name: "Auswahl" });
      await expect(leiste).toContainText("Platz 8 · 12:00");
      // An diesem Tag hat Platz 8 um 12 Uhr die feste fremde Buchung.
      const belegt = `/plan?tag=${FREMDE_BUCHUNG.tag}`;
      await page.locator(`.datums-kacheln a[href="${belegt}"]`).click();
      await expect(page.locator(".datums-kacheln [aria-current=date]")).toHaveAttribute("href", belegt);
      await expect(leiste).toHaveCount(0);
      await expect(page.getByText("Diese Zeit ist nicht mehr verfügbar.", { exact: false })).toHaveCount(0);
    });

    test("die Buchungsleiste lässt die gewählte freie Zeit sichtbar", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      await page.getByRole("button", { name: "Nur freie Zeiten" }).click();
      const wahl = page.getByRole("button", { name: "Platz 1 um 11:30 wählen" });
      // Die Zeit liegt unmittelbar über der unteren Navigation.
      await wahl.evaluate((el) => {
        el.scrollIntoView({ block: "end", behavior: "instant" });
        window.scrollBy({ top: 94, behavior: "instant" });
      });
      await wahl.click();
      const leiste = page.getByRole("region", { name: "Auswahl" });
      await expect(leiste).toContainText("Platz 1 · 11:30");
      await expect(leiste.getByRole("button", { name: /buchen$/ })).toBeFocused();
      await expect.poll(() => wahl.evaluate((el) => {
        const oben = document.querySelector(".buchen-leiste")!.getBoundingClientRect().top;
        return el.getBoundingClientRect().bottom <= oben;
      })).toBe(true);
    });

    test("eine halbe Stunde ist am Telefon mindestens 44 Pixel hoch", async ({ page }) => {
      // U18: mit dem Finger zu treffen.
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);

      const slot = await page.locator(".frei-slot").first().boundingBox();
      expect(slot!.height).toBeGreaterThanOrEqual(44);
    });

    for (const pfad of SEITEN) {
      test(`${pfad} scrollt nicht waagerecht`, async ({ page }) => {
        await anmelden(page);
        await page.goto(pfad);

        const ueberbreite = await page.evaluate(
          () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
        );
        expect(ueberbreite, `${pfad} ist ${ueberbreite}px zu breit`).toBeLessThanOrEqual(0);
      });
    }

    test("nach dem Buchen steht die Bestätigung im Blatt, nach „Fertig“ ist die Zeile markiert (U16)", async ({ page }) => {
      // Fester Termin: Tag +3, Platz 7, 14:00 - im Fenster, das der Seed frei
      // hält, und von keinem anderen Test belegt (siehe ablaeufe.spec.ts).
      await anmelden(page);
      await page.goto(`/plan?tag=${tagIn(3)}`);
      const eigen = page.locator('.spalte[aria-label="Platz 7"] .beleg.eigen');
      await waehleUndBuche(page, page.getByRole("button", { name: "Platz 7 um 14:00 wählen" }));
      const fenster = page.locator("dialog.fenster");
      await expect(fenster).toBeVisible();
      await mitspielerWaehlen(fenster, MITSPIELER.clara);
      await fenster.getByRole("button", { name: /buchen/i }).click();

      // Das Blatt zeigt die Bestätigung im Bild, „Fertig“ steht unten am Daumen.
      const fertig = fenster.getByRole("button", { name: "Fertig", exact: true });
      await expect(fenster.getByRole("heading", { name: "Platz 7 ist gebucht" })).toBeInViewport({ timeout: 15_000 });
      await expect(fertig).toBeInViewport();
      expect((await fertig.boundingBox())!.y).toBeGreaterThan(844 / 2);
      await fertig.click();
      await expect(eigen).toHaveClass(/markiert/);
      // Der Fokus steht auf der neuen Buchung, nicht auf body (TCM-40).
      await expect(eigen).toBeFocused();

      // Aufräumen
      await eigen.click();
      await fenster.getByRole("button", { name: "Buchung stornieren" }).click();
      await fenster.getByRole("button", { name: "Wirklich stornieren" }).click();
      await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("storniert", { timeout: 15_000 });
      await expect(eigen).toHaveCount(0);
    });

    test("die schwebende Leiste eines Admins sprengt die Breite nicht", async ({ page }) => {
      // Ein Admin hat die vier Haupteinträge und dazu den Tab „Verwaltung“
      // (docs/design/clubhaus/verwaltung, Regel 1); die Glocke sitzt im
      // Seitenkopf. Das Dokument darf sich in keinem Fall mitverschieben.
      await anmelden(page, ADMIN);
      await page.goto("/plan");

      // Start, Plätze, Verein, Konto, Verwaltung
      await expect(page.locator(".schwebeleiste a")).toHaveCount(5);
      await expect(page.locator(".seitenkopf .glocke")).toHaveCount(1);
      await expect(page.locator('a[aria-label="Platz buchen"]')).toHaveCount(0);
      const ueberbreite = await page.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
      );
      expect(ueberbreite, `Die Seite ist ${ueberbreite}px zu breit`).toBeLessThanOrEqual(0);
    });

    test("die Tabs eines Admins bleiben auch bei 320 px in der Leiste", async ({ page }) => {
      // „Verwaltung“ ist der längste Tab (U7). Er darf weder abgeschnitten
      // werden noch aus dem Bildschirm ragen. Einen runden Buchen-Knopf
      // neben der Leiste gibt es nicht mehr (U43).
      await anmelden(page, ADMIN);
      await page.goto("/plan");
      for (const breite of [320, 360, 390]) {
        await page.setViewportSize({ width: breite, height: 700 });
        const mass = await page.evaluate(() => {
          const leiste = document.querySelector(".schwebeleiste")!.getBoundingClientRect();
          const tabs = [...document.querySelectorAll<HTMLElement>(".schwebeleiste a")];
          return {
            leisteRechts: leiste.right,
            tabRechts: Math.max(...tabs.map((a) => a.getBoundingClientRect().right)),
            fensterRechts: document.documentElement.clientWidth,
            beschnitten: tabs.filter((a) => a.scrollWidth > a.clientWidth).map((a) => a.textContent),
          };
        });
        expect(mass.tabRechts, `${breite}px: Tab ragt aus der Leiste`).toBeLessThanOrEqual(mass.leisteRechts);
        expect(mass.leisteRechts, `${breite}px: Leiste ragt aus dem Bildschirm`).toBeLessThanOrEqual(mass.fensterRechts);
        expect(mass.beschnitten, `${breite}px`).toEqual([]);
      }
    });

    test("ein Admin erreicht die Verwaltung über den Tab „Verwaltung“", async ({ page }) => {
      await anmelden(page, ADMIN);
      await page.goto("/konto");
      const tab = page.locator(".schwebeleiste").getByRole("link", { name: "Verwaltung" });
      await tab.click();
      await page.waitForURL(/\/admin$/);
      // Auch in einem Bereich der Verwaltung bleibt der Tab hervorgehoben.
      await page.goto("/admin/finanzen");
      await expect(tab).toHaveAttribute("aria-current", "page");
    });

    test("ein normales Mitglied hat keinen Tab „Verwaltung“", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");
      await expect(page.locator(".schwebeleiste a")).toHaveCount(4);
    });

    test("das Buchungsfenster passt auf 390 Pixel", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");

      // Eine freie Zeit im Raster oeffnet das Blatt. Morgen, damit noch etwas frei ist.
      await page.goto(`/plan?tag=${morgen()}`);
      const slot = page.locator(".plan-raster button.frei-slot").first();
      await expect(slot).toBeVisible();
      await waehleUndBuche(page, slot);

      const fenster = page.locator("dialog.fenster");
      await expect(fenster).toBeVisible();

      const breite = await fenster.evaluate((el) => el.getBoundingClientRect().width);
      expect(breite).toBeLessThanOrEqual(390);

      const ueberbreite = await page.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
      );
      expect(ueberbreite, `Die Seite ist ${ueberbreite}px zu breit`).toBeLessThanOrEqual(0);
    });
  });

  test.describe("Rechner (1440px)", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Seitenleiste statt Bottom-Navigation", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");

      await expect(page.locator(".seitenleiste")).toBeVisible();
      await expect(page.locator(".schwebeleiste")).toBeHidden();
      // Das Logo oben sagt, wohin es führt.
      await expect(page.locator(".seitenleiste").getByRole("link", { name: "TC Muckensturm, zur Startseite" })).toHaveAttribute("href", "/");
    });

    test("der Belegungsplan zeigt das volle Raster", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");

      await expect(page.locator(".plan-raster .raster")).toBeVisible();
    });

    test("eine freie Zeit mit der Tastatur wählen öffnet das Blatt rechts neben dem Plan", async ({ page }) => {
      await anmelden(page);
      // Morgen statt heute: am Abend ist heute keine Stunde mehr frei.
      await page.setViewportSize({ width: 1440, height: 800 });
      await page.goto(`/plan?tag=${morgen()}`);

      const uhr = "11:00";
      const frei = freieStunde(page, "Platz 1", uhr);
      await expect(frei).toBeVisible();

      // Enter wählt die Zeit; am Rechner steht das Blatt sofort daneben (Board Plätze).
      await frei.focus();
      await page.keyboard.press("Enter");
      await expect(frei).toHaveAttribute("aria-pressed", "true");
      const fenster = page.locator("dialog.fenster");
      await expect(fenster).toBeVisible();
      await expect(fenster.locator(".fenster-kopf h2")).toContainText(uhr);
      await expect(page.getByRole("region", { name: "Auswahl" })).toBeHidden();

      // Rechts neben dem Raster, nicht darüber
      const [raster, blatt] = await Promise.all([
        page.locator(".plan-raster .raster").boundingBox(),
        fenster.boundingBox(),
      ]);
      expect(blatt!.x).toBeGreaterThanOrEqual(raster!.x + raster!.width);
      await expect(fenster).toBeInViewport({ ratio: 1 });

      await page.keyboard.press("Escape");
      await expect(fenster).toHaveCount(0);
      await expect(frei).toHaveAttribute("aria-pressed", "false");
    });

    test("Nur freie Zeiten öffnet genau die gewählte halbe Stunde", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${FREMDE_BUCHUNG.tag}`);
      const filter = page.getByRole("button", { name: "Nur freie Zeiten" });
      await filter.click();
      const liste = page.getByRole("region", { name: "Freie Zeiten", exact: true });
      await expect(liste.getByRole("button", { name: "Platz 8 um 12:00 wählen" })).toHaveCount(0);
      const zeit = liste.getByRole("button", { name: "Platz 1 um 11:30 wählen" });
      const blatt = await waehleUndBuche(page, zeit);
      await expect(blatt.locator(".fenster-kopf")).toContainText("Platz 1");
      await expect(blatt.locator(".fenster-kopf h2")).toContainText("11:30");

      await zeit.click();
      await expect(zeit).toHaveAttribute("aria-pressed", "false");
      await expect(blatt).toHaveCount(0);
      await zeit.click();
      await expect(blatt).toBeVisible();
      await filter.click();
      await expect(blatt).toHaveCount(0);
    });

    test("„Jetzt frei“ öffnet das Blatt für genau diesen Platz (U68)", async ({ page }) => {
      await anmelden(page);
      await page.goto("/");

      // Am späten Abend ist heute nichts mehr frei - dann gibt es keine Karte.
      // Am Telefon liegen die Kapseln in einer Reihe zum Wischen.
      const karten = page.locator(".frei-reihe a:visible");
      test.skip((await karten.count()) === 0, "heute ist kein Platz mehr frei");
      const karte = karten.last();
      expect((await karte.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      expect(await karte.getAttribute("href")).toMatch(/^\/plan\?buchen=jetzt&platz=/);
      const name = await karte.locator("b").first().innerText();

      await karte.click();
      const fenster = page.locator("dialog.fenster");
      await expect(fenster).toBeVisible();
      await expect(fenster.locator(".fenster-kopf")).toContainText(name);
      // Die Parameter sind aus der Adresse verschwunden: Neuladen öffnet nichts.
      await expect(page).toHaveURL(/\/plan$/);
    });

    for (const pfad of SEITEN) {
      test(`${pfad} scrollt nicht waagerecht`, async ({ page }) => {
        await anmelden(page);
        await page.goto(pfad);

        const ueberbreite = await page.evaluate(
          () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
        );
        expect(ueberbreite, `${pfad} ist ${ueberbreite}px zu breit`).toBeLessThanOrEqual(0);
      });
    }
  });
});

test.describe("Schriften", () => {
  test("Die Schriften kommen vom eigenen Server, nicht von Google", async ({ page }) => {
    // Ein Aufruf an fonts.gstatic.com wuerde die IP jedes Mitglieds an Google
    // schicken - in Deutschland abgemahnt und fuer einen Verein vermeidbar.
    const fremdeAufrufe: string[] = [];
    page.on("request", (r) => {
      const url = r.url();
      if (/fonts\.(googleapis|gstatic)\.com/.test(url)) fremdeAufrufe.push(url);
    });

    await page.goto("/login");
    await page.waitForLoadState("networkidle");

    expect(fremdeAufrufe, "Aufrufe an Google Fonts").toEqual([]);
  });
});

test.describe("Grundgerüst im iOS-Stil (TCM-35)", () => {
  // Hell erzwingen: die Farben unten sind die des hellen Themes.
  async function hell(page: Page) {
    await page.evaluate(() => {
      localStorage.setItem("tcm-theme", "hell");
      document.documentElement.setAttribute("data-theme", "hell");
    });
  }

  test.describe("Telefon (390px)", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("weißer Grund, DM Sans und kein Kicker über dem Titel", async ({ page }) => {
      await anmelden(page);
      // Neues Webdesign: alle Seiten des Mitglieds auf weißem Grund in DM Sans.
      for (const pfad of ["/verein/getraenke", "/konto", "/konto/profil"]) {
        await page.goto(pfad);
        await hell(page);
        const stil = await page.evaluate(() => {
          const s = getComputedStyle(document.body);
          return { grund: s.backgroundColor, schrift: s.fontFamily };
        });
        expect(stil.grund, pfad).toBe("rgb(255, 255, 255)");
        expect(stil.schrift, pfad).toMatch(/^"?DM Sans/);
        await expect(page.locator("main").getByText("TC Muckensturm", { exact: true }), pfad).toHaveCount(0);
      }
    });

    test("nirgends Systemschrift: Text in DM Sans, Titel und Zahlen in Space Grotesk", async ({ page }) => {
      await anmelden(page);
      for (const pfad of ["/", "/plan", "/verein/getraenke", "/verein/veranstaltungen", "/konto", "/konto/einwilligungen", "/konto/abrechnung"]) {
        await page.goto(pfad);
        const fremd = await page.evaluate(() => {
          const funde: string[] = [];
          const lauf = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
          while (lauf.nextNode()) {
            const text = lauf.currentNode.textContent?.trim();
            const e = lauf.currentNode.parentElement;
            if (!text || !e?.checkVisibility()) continue;
            const schrift = getComputedStyle(e).fontFamily;
            if (!/^"?(DM Sans|Space Grotesk)/.test(schrift)) funde.push(`${text.slice(0, 40)}: ${schrift}`);
          }
          return funde;
        });
        expect(fremd, pfad).toEqual([]);
      }
    });

    test("Tab-Leiste über die volle Breite, aktiver Tab ohne Pille", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan");
      await hell(page);
      const mass = await page.evaluate(() => {
        const leiste = document.querySelector(".schwebeleiste")!.getBoundingClientRect();
        const aktiv = document.querySelector<HTMLElement>('.schwebeleiste a[aria-current="page"]')!;
        return {
          links: leiste.left,
          rechts: leiste.right,
          unten: leiste.bottom,
          breite: document.documentElement.clientWidth,
          hoehe: window.innerHeight,
          flaeche: getComputedStyle(aktiv).backgroundColor,
          farbe: getComputedStyle(aktiv).color,
        };
      });
      expect(mass.links).toBe(0);
      expect(mass.rechts).toBe(mass.breite);
      expect(mass.unten).toBe(mass.hoehe);
      expect(mass.flaeche).toBe("rgba(0, 0, 0, 0)");
      // blueInk hell: #1466A8
      expect(mass.farbe).toBe("rgb(20, 102, 168)");
    });

    test("der Segment-Schalter ist eine graue Schiene mit weißer Wahl", async ({ page }) => {
      await anmelden(page);
      await page.goto("/verein/getraenke");
      await hell(page);
      const segment = page.getByRole("navigation", { name: "Bereich" });
      const stil = await segment.evaluate((el) => ({
        schiene: getComputedStyle(el).backgroundColor,
        wahl: getComputedStyle(el.querySelector('a[aria-current="page"]')!).backgroundColor,
      }));
      // Neues Webdesign: chip hell #F1F5F9, surf hell #FFFFFF
      expect(stil.schiene).toBe("rgb(241, 245, 249)");
      expect(stil.wahl).toBe("rgb(255, 255, 255)");
    });

    test("im Kopf steht nur die Glocke, als grauer Kreis", async ({ page }) => {
      await anmelden(page);
      await page.goto("/");
      await hell(page);
      const kopf = page.locator(".seitenkopf");
      await expect(kopf.getByRole("link", { name: "Konto" })).toHaveCount(0);
      const glocke = kopf.locator("button.glocke");
      await expect(glocke).toBeVisible();
      const stil = await glocke.evaluate((el) => {
        const s = getComputedStyle(el);
        return { flaeche: s.backgroundColor, rand: s.borderTopWidth, breite: s.width, radius: s.borderTopLeftRadius };
      });
      // chip hell: #F1F5F9 (neues Design)
      expect(stil.flaeche).toBe("rgb(241, 245, 249)");
      expect(stil.rand).toBe("0px");
      expect(stil.breite).toBe("48px");
      expect(stil.radius).toBe("50%");
    });
  });

  test.describe("Rechner (1440px)", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("ein Blatt hat den Titel groß links und das ✕ oben rechts", async ({ page }) => {
      await anmelden(page, ADMIN);
      await page.goto("/admin/plaetze");
      await page.getByRole("button", { name: "Plätze sperren" }).click();
      const blatt = page.getByRole("dialog", { name: "Plätze sperren" });
      await expect(blatt).toBeVisible();

      const zu = blatt.locator(".blatt-kopf").getByRole("button", { name: "Schließen" });
      const titel = blatt.locator(".blatt-kopf h2");
      const [knopf, kopf, ueberschrift] = await Promise.all([
        zu.boundingBox(),
        blatt.locator(".blatt-kopf").boundingBox(),
        titel.boundingBox(),
      ]);
      expect(ueberschrift!.x - kopf!.x).toBeLessThan(4);
      expect(kopf!.x + kopf!.width - (knopf!.x + knopf!.width)).toBeLessThan(4);
      await expect(titel).toHaveCSS("font-size", "24px");

      await zu.click();
      await expect(blatt).toHaveCount(0);
    });

    test("die Seitenleiste markiert den Eintrag hellblau", async ({ page }) => {
      await anmelden(page);
      await page.goto("/konto");
      await hell(page);
      const aktiv = page.locator('.seitenleiste .menue a[aria-current="page"]');
      await expect(aktiv).toHaveCount(1);
      // nav-aktiv hell: #E8F1F8, Schrift nav-aktiv-ink #1466A8 (neues Design)
      const stil = await aktiv.evaluate((el) => ({ flaeche: getComputedStyle(el).backgroundColor, farbe: getComputedStyle(el).color }));
      expect(stil.flaeche).toBe("rgb(232, 241, 248)");
      expect(stil.farbe).toBe("rgb(20, 102, 168)");
    });
  });
});

test.describe("Start und Plätze im iOS-Stil (TCM-40)", () => {
  async function hell(page: Page) {
    await page.evaluate(() => {
      localStorage.setItem("tcm-theme", "hell");
      document.documentElement.setAttribute("data-theme", "hell");
    });
  }

  test.describe("Telefon (390px)", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("Start: Datum über dem Titel, zwei Kacheln, höchstens sechs freie Plätze", async ({ page }) => {
      await anmelden(page);
      await page.goto("/");
      await expect(page.getByRole("heading", { level: 1, name: /^Hallo, / })).toBeVisible();
      // Das Datum steht klein über dem Gruß; Großbuchstaben macht die CSS.
      await expect(page.locator(".home-kopf .kicker-datum")).toHaveText(/^\S+, \d{1,2}\. \S+$/);

      const verweis = page.locator(".kopf-verweis").first();
      expect((await verweis.boundingBox())!.height).toBeGreaterThanOrEqual(44);

      // Reihenfolge der Abschnitte wie in iOS
      // textContent statt innerText: liest den Text unabhängig von CSS.
      const koepfe = await page.locator(".home h2").allTextContents();
      const index = (t: string) => koepfe.findIndex((k) => k.includes(t));
      expect(index("Jetzt frei")).toBeGreaterThan(0);
      expect(index("Offene Spiele")).toBeGreaterThan(index("Jetzt frei"));

      const aktionen = page.getByRole("navigation", { name: "Schnellaktionen" });
      await expect(aktionen.getByRole("link")).toHaveCount(2);
      await expect(aktionen.getByRole("link", { name: "Platz buchen" })).toBeVisible();
      await expect(aktionen.getByRole("link", { name: "Getränk eintragen" })).toBeVisible();

      await expect(page.locator(".termin-leer a")).toHaveCount(0);
      for (const zeit of await page.locator(".offen-zeile time").all()) {
        await expect(zeit).toHaveText(/(Heute|Morgen|[A-Za-z]+tag|Mittwoch).*\d{2}:\d{2}/);
      }
      expect(await page.locator(".frei-reihe a").count()).toBeLessThanOrEqual(6);
      // Sind mehr als sechs frei, führt „Alle N anzeigen“ zur Belegung.
      // allTextContents wartet nicht: am Abend ist nichts frei und der Zusatz fehlt.
      const zusatz = (await page.locator("#h-frei .kopf-zusatz").allTextContents()).join("");
      const anzahl = Number(/(\d+)/.exec(zusatz)?.[1] ?? 0);
      const alle = page.getByRole("link", { name: /^Alle \d+ anzeigen$/ });
      if (anzahl > 6) await expect(alle).toHaveAttribute("href", "/plan");
      else await expect(alle).toHaveCount(0);
    });

    test("Langer Kontotitel lässt Platz für Rückweg und Glocke", async ({ page }) => {
      await anmelden(page);
      await page.goto("/konto/bank");
      const [knopf, titel, glocke] = await Promise.all([
        page.locator(".unterseite-kopf .rueck-kreis").boundingBox(),
        page.locator(".unterseite-kopf .pagetitle").boundingBox(),
        page.locator(".seitenkopf .glocke").boundingBox(),
      ]);
      expect(Math.min(knopf!.width, knopf!.height)).toBeGreaterThanOrEqual(44);
      expect(knopf!.x + knopf!.width).toBeLessThan(glocke!.x);
      expect(titel!.y).toBeGreaterThanOrEqual(Math.max(knopf!.y + knopf!.height, glocke!.y + glocke!.height));
    });

    test("Plätze: Unterzeile, Segment vor der Datumsleiste, Kreis für den Tag", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      await hell(page);
      await expect(page.locator(".plan-kopf .unterzeile")).toHaveText(/^\d+ Plätze · \d{2} bis \d{2} Uhr$/);

      const [segment, leiste] = await Promise.all([
        page.locator(".plan-segmente").boundingBox(),
        page.locator(".datums-kacheln").boundingBox(),
      ]);
      expect(segment!.y).toBeLessThan(leiste!.y);
      for (const link of await page.locator(".plan-segmente a").all()) {
        expect((await link.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      }

      const kreis = page.locator('.datums-kacheln a[aria-current="date"] b');
      const stil = await kreis.evaluate((el) => {
        const s = getComputedStyle(el);
        return { grund: s.backgroundColor, breite: el.getBoundingClientRect().width, radius: s.borderRadius };
      });
      // blue hell: #1466A8
      expect(stil.grund).toBe("rgb(20, 102, 168)");
      expect(Math.round(stil.breite)).toBe(38);
      expect(stil.radius).toBe("50%");
    });

    test("Plätze: Legende zeigt alle Arten, Spalten sind mindestens 34 breit", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      const legende = page.getByRole("list", { name: "Legende" });
      // Wörter wie im Board Plätze
      for (const art of ["frei", "belegt", "Du", "sucht Mitspieler", "Training", "gesperrt", "vorbei"]) {
        await expect(legende.getByText(art, { exact: true })).toBeVisible();
      }
      const breiten = await page.locator(".raster .spalten-kopf").evaluateAll((els) =>
        els.map((e) => e.getBoundingClientRect().width),
      );
      expect(breiten.length).toBeGreaterThan(0);
      for (const b of breiten) expect(b).toBeGreaterThanOrEqual(34);
    });

    test("Plätze: eine freie Zeit wählen zeigt die Buchen-Leiste, Escape verwirft sie", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      const slot = page.locator(".plan-raster button.frei-slot").first();
      await slot.click();
      await expect(slot).toHaveAttribute("aria-pressed", "true");

      const leiste = page.getByRole("region", { name: "Auswahl" });
      await expect(leiste).toBeVisible();
      await expect(leiste).toContainText(/Platz \d+ · \d{2}:\d{2} – \d{2}:\d{2}/);
      await expect(leiste).toContainText(/frei bis \d{2}:\d{2}/);
      // Die Leiste liegt über der Tab-Leiste, nicht dahinter.
      const [box, tabs] = await Promise.all([leiste.boundingBox(), page.locator(".schwebeleiste").boundingBox()]);
      expect(box!.y + box!.height).toBeLessThanOrEqual(tabs!.y);

      // Escape verwirft die Wahl, der Fokus geht zurück auf die Zeit im Raster.
      await page.keyboard.press("Escape");
      await expect(leiste).toHaveCount(0);
      await expect(slot).toBeFocused();
      await expect(slot).toHaveAttribute("aria-pressed", "false");
    });

    test("Plätze: der Kopf bleibt beim Scrollen stehen", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      const kopf = page.locator(".raster-kopf-huelle");
      const oben = (await kopf.boundingBox())!.y;
      const wegNachUnten = await page.locator(".raster-scroller").evaluate((el) => {
        el.scrollTop = 900;
        return el.scrollTop;
      });
      expect(wegNachUnten).toBeGreaterThan(0);
      expect((await kopf.boundingBox())!.y).toBe(oben);
    });

    test("Buchungsblatt wie im Board: Kicker, Zeit groß, Schließen rechts, „Platz N buchen“ unten", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      const fenster = await waehleUndBuche(page, page.locator(".plan-raster button.frei-slot").first());
      const kopf = fenster.locator(".blatt-kopf");
      await expect(kopf.locator(".blatt-kicker")).toHaveText("Neue Buchung");
      await expect(kopf.locator(".blatt-ort")).toContainText("Morgen");
      await expect(kopf.locator("h2")).toHaveText(/^\d{2}:\d{2} – \d{2}:\d{2}$/);
      const zu = kopf.getByRole("button", { name: "Schließen" });
      const [knopf, kopfBox] = await Promise.all([zu.boundingBox(), kopf.boundingBox()]);
      expect(kopfBox!.x + kopfBox!.width - (knopf!.x + knopf!.width)).toBeLessThan(4);
      await expect(fenster.locator(".blatt-fuss").getByRole("button", { name: /^Platz \d+ buchen$/ })).toBeVisible();
      await expect(fenster.locator(".blatt-fuss")).toContainText("Stornieren geht bis Spielbeginn.");

      await zu.click();
      await expect(fenster).toHaveCount(0);
    });

    test("Meine & offene Spiele: Titel Plätze, Deine Termine und Offene Spiele als Gruppen", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan/spiele");
      await expect(page.getByRole("heading", { level: 1, name: "Plätze" })).toBeVisible();
      await expect(page.getByRole("heading", { level: 2, name: /^Deine Termine/ })).toBeVisible();
      await expect(page.getByRole("heading", { level: 2, name: "Offene Spiele" })).toBeVisible();
      await expect(page.locator(".plan-segmente a[aria-current=page]")).toHaveText("Meine & offene Spiele");
    });
  });

  test.describe("Rechner (1440px)", () => {
    test.use({ viewport: { width: 1440, height: 900 } });

    test("Start im neuen Design: weißer Grund, DM Sans, Titel in Space Grotesk, Glocke neben dem Gruß", async ({ page }) => {
      await anmelden(page);
      await page.goto("/");
      await hell(page);
      const stil = await page.evaluate(() => ({
        grund: getComputedStyle(document.body).backgroundColor,
        text: getComputedStyle(document.body).fontFamily,
        titel: getComputedStyle(document.querySelector(".home h1")!).fontFamily,
      }));
      expect(stil.grund).toBe("rgb(255, 255, 255)");
      expect(stil.text).toMatch(/^"?DM Sans/);
      expect(stil.titel).toMatch(/^"?Space Grotesk/);

      // Die Glocke steht rechts in der Höhe des Kopfs, nicht in einer Zeile darüber.
      const [kopf, glocke] = await Promise.all([
        page.locator(".home-kopf").boundingBox(),
        page.locator(".seitenkopf .glocke").boundingBox(),
      ]);
      expect(glocke!.y).toBeGreaterThanOrEqual(kopf!.y - 1);
      expect(glocke!.y).toBeLessThan(kopf!.y + kopf!.height);
      expect(glocke!.x).toBeGreaterThan(kopf!.x + kopf!.width / 2);

      // Die zwei Kacheln stehen nebeneinander.
      const kacheln = page.locator(".home-aktionen a");
      const [a, b] = await Promise.all([kacheln.nth(0).boundingBox(), kacheln.nth(1).boundingBox()]);
      expect(Math.abs(a!.y - b!.y)).toBeLessThan(2);
    });

    test("Plätze im neuen Design: Segment neben dem Titel, Tage als Kacheln, Raster als weiße Karte", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      await hell(page);
      expect(await page.evaluate(() => getComputedStyle(document.body).backgroundColor)).toBe("rgb(255, 255, 255)");

      // Segment rechts neben Titel und Unterzeile, nicht darunter
      const [titel, segment] = await Promise.all([
        page.locator(".plaetze-kopf .kopf-text").boundingBox(),
        page.locator(".plan-segmente").boundingBox(),
      ]);
      expect(segment!.x).toBeGreaterThan(titel!.x + titel!.width);
      expect(segment!.y).toBeLessThan(titel!.y + titel!.height);

      // Der gewählte Tag ist eine blaue Kachel 56 × 64, kein Kreis
      const tag = page.locator('.datums-kacheln a[aria-current="date"]');
      const kachel = await tag.evaluate((el) => ({
        grund: getComputedStyle(el).backgroundColor,
        breite: Math.round(el.getBoundingClientRect().width),
        hoehe: Math.round(el.getBoundingClientRect().height),
      }));
      expect(kachel).toEqual({ grund: "rgb(20, 102, 168)", breite: 56, hoehe: 64 });

      // Raster: weiß mit Rand, Radius der Karte
      const raster = page.locator(".plan-raster .raster");
      await expect(raster).toHaveCSS("background-color", "rgb(255, 255, 255)");
      await expect(raster).toHaveCSS("border-top-left-radius", "24px");
    });

    test("Verein im neuen Design: Segment neben dem Titel, Getränke als Kacheln, Monat und Zuletzt rechts", async ({ page }) => {
      await anmelden(page);
      await page.goto("/verein/getraenke");
      await hell(page);
      expect(await page.evaluate(() => getComputedStyle(document.body).backgroundColor)).toBe("rgb(255, 255, 255)");

      const [titel, segment] = await Promise.all([
        page.locator(".plaetze-kopf .kopf-text").boundingBox(),
        page.getByRole("navigation", { name: "Bereich" }).boundingBox(),
      ]);
      expect(segment!.x).toBeGreaterThan(titel!.x + titel!.width);
      expect(segment!.y).toBeLessThan(titel!.y + titel!.height);

      // Die Karte links in zwei Spalten, Dein Monat und Zuletzt rechts daneben
      const [erste, zweite] = await Promise.all([
        page.locator(".getraenke-liste li").nth(0).boundingBox(),
        page.locator(".getraenke-liste li").nth(1).boundingBox(),
      ]);
      expect(Math.round(zweite!.y)).toBe(Math.round(erste!.y));
      const monat = await page.locator(".getraenke-monat").boundingBox();
      const zuletzt = await page.locator("#zuletzt").boundingBox();
      expect(monat!.x).toBeGreaterThan(zweite!.x + zweite!.width);
      expect(zuletzt!.x).toBe(monat!.x);
      expect(zuletzt!.y).toBeGreaterThan(monat!.y);
      // Nur die Aktion im Korb trägt die kräftige Vereinsfarbe.
      const monatKarte = page.locator(".monat-karte");
      await expect(monatKarte).toBeVisible();
      await expect(monatKarte).toHaveCSS("background-color", "rgb(232, 241, 248)");
      await expect(page.locator(".korb-karte .knopf.haupt")).toBeVisible();
    });

    test("Veranstaltungen: Deine Anmeldungen rechts, Arbeitsdienst mit kommenden Einsätzen vor dem Verlauf", async ({ page }) => {
      await anmelden(page);
      await page.goto("/verein/veranstaltungen");
      const seite = page.getByRole("complementary", { name: "Deine Anmeldungen" });
      await expect(seite).toBeVisible();
      const [liste, rechts] = await Promise.all([
        page.locator(".verein-haupt").boundingBox(),
        seite.boundingBox(),
      ]);
      expect(rechts!.x).toBeGreaterThan(liste!.x + liste!.width);

      await page.goto("/verein/arbeitsdienst");
      const geleistet = await page.locator(".ad-geleistet").boundingBox();
      const einsaetze = await page.locator("section.ad-abschnitt", { has: page.locator("#h-kommend") }).boundingBox();
      expect(geleistet!.y).toBeGreaterThan(einsaetze!.y + einsaetze!.height);
      if (await page.locator(".ad-stand").count()) {
        const stand = await page.locator(".ad-stand").boundingBox();
        const motiv = await page.locator(".ad-oben .vereinsbild").boundingBox();
        expect(motiv!.x).toBeGreaterThan(stand!.x + stand!.width);
        expect(stand!.y + stand!.height).toBeLessThan(einsaetze!.y);
      }
    });

    test("Meine & offene Spiele stehen am Schreibtisch nebeneinander", async ({ page }) => {
      await anmelden(page);
      await page.goto("/plan/spiele");
      const [meine, offen] = await Promise.all([
        page.locator(".spiele-abschnitt.meine").boundingBox(),
        page.locator(".spiele-abschnitt.offen").boundingBox(),
      ]);
      expect(offen!.x).toBeGreaterThan(meine!.x + meine!.width);
      expect(Math.abs(offen!.y - meine!.y)).toBeLessThan(4);
    });

    test("Start nutzt am Schreibtisch zwei Spalten", async ({ page }) => {
      await anmelden(page);
      await page.goto("/");
      const spalten = page.locator(".home-spalte");
      await expect(spalten).toHaveCount(2);
      const [links, rechts] = await Promise.all([spalten.nth(0).boundingBox(), spalten.nth(1).boundingBox()]);
      expect(rechts!.x).toBeGreaterThan(links!.x + links!.width);
      expect(Math.abs(rechts!.y - links!.y)).toBeLessThan(4);
    });
  });

  test.describe("Telefon (320px), Spalten passen nicht", () => {
    test.use({ viewport: { width: 320, height: 640 } });

    test("beim Wischen bleiben Zeitspalte und Kopf stehen", async ({ page }) => {
      await anmelden(page);
      await page.goto(`/plan?tag=${morgen()}`);
      const scroller = page.locator(".raster-scroller");
      const kopf = page.locator(".raster-kopf-huelle");

      // 8 Plätze à 34 plus Zeitspalte 48 passen nicht in 320 - es muss gewischt werden.
      const [breit, sichtbar] = await scroller.evaluate((el) => [el.scrollWidth, el.clientWidth]);
      expect(breit).toBeGreaterThan(sichtbar);
      const breiten = await page.locator(".raster .spalten-kopf").evaluateAll((els) =>
        els.map((e) => e.getBoundingClientRect().width),
      );
      for (const b of breiten) expect(b).toBeGreaterThanOrEqual(34);

      // Waagerecht wischen: der Kopf läuft mit, die Zeitspalte bleibt links.
      const zeitVorher = (await page.locator(".raster-zeiten").boundingBox())!.x;
      const platz1Vorher = (await page.locator(".raster .spalten-kopf").first().boundingBox())!.x;
      // Ganz nach rechts wischen; wie weit das geht, hängt von der Breite ab.
      const weg = await scroller.evaluate((el) => { el.scrollLeft = el.scrollWidth; return el.scrollLeft; });
      expect(weg).toBeGreaterThan(0);
      await expect.poll(() => kopf.evaluate((el) => el.scrollLeft)).toBe(weg);
      expect((await page.locator(".raster-zeiten").boundingBox())!.x).toBe(zeitVorher);
      const platz1Nachher = (await page.locator(".raster .spalten-kopf").first().boundingBox())!.x;
      expect(Math.abs(platz1Vorher - weg - platz1Nachher)).toBeLessThan(2);
      const spalte1 = (await page.locator(".plan-raster .spalte").first().boundingBox())!.x;
      expect(Math.abs(spalte1 - (await page.locator(".raster .spalten-kopf").first().boundingBox())!.x)).toBeLessThan(2);

      // Senkrecht scrollen: der Kopf bleibt oben stehen.
      const oben = (await kopf.boundingBox())!.y;
      const wegNachUnten = await page.locator(".raster-scroller").evaluate((el) => {
        el.scrollTop = 900;
        return el.scrollTop;
      });
      expect(wegNachUnten).toBeGreaterThan(0);
      expect((await kopf.boundingBox())!.y).toBe(oben);

      // Die Seite selbst scrollt nicht waagerecht.
      const ueberbreite = await page.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
      );
      expect(ueberbreite).toBeLessThanOrEqual(0);
    });
  });
});
