import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";

/**
 * Bewegung der Eingabefelder (docs/design/web.md, „Textfeld im Kasten“;
 * kasten-felder.css): Im leeren Feld steht der Name groß in der Mitte, beim
 * Antippen gleitet er in 200 ms klein nach oben, leer verlassen gleitet er
 * zurück. Der Kasten und alles daneben bleiben stehen, vorbelegte Werte zeigen
 * den kleinen Namen ohne Bewegung.
 */

const NAME = "span:first-child";

/** Der Kasten zum Eingabefeld. */
function kasten(feld: Locator): Locator {
  return feld.locator("xpath=ancestor::label[1]");
}

/** Größe des Namens (1 = klein oben) und sein Abstand von der Mitte aus Name und Eingabe. */
async function nameStand(feld: Locator): Promise<{ groesse: number; ausDerMitte: number }> {
  return kasten(feld).evaluate((label, name) => {
    const span = label.querySelector<HTMLElement>(`:scope > ${name}`)!;
    const eingabe = label.querySelector<HTMLElement>(":scope > input, :scope > textarea")!;
    const s = span.getBoundingClientRect();
    const mitte = (label.getBoundingClientRect().top + parseFloat(getComputedStyle(label).paddingTop) + eingabe.getBoundingClientRect().bottom) / 2;
    return { groesse: new DOMMatrix(getComputedStyle(span).transform).a, ausDerMitte: s.top + s.height / 2 - mitte };
  }, NAME);
}

async function erwarteGross(feld: Locator, faktor = 1.25) {
  await expect.poll(async () => (await nameStand(feld)).groesse, { message: "Name groß" }).toBeCloseTo(faktor, 2);
  expect(Math.abs((await nameStand(feld)).ausDerMitte)).toBeLessThanOrEqual(1);
}

async function erwarteKlein(feld: Locator) {
  await expect.poll(async () => (await nameStand(feld)).groesse, { message: "Name klein" }).toBeCloseTo(1, 2);
}

/** Zählt ab dem Laden, welche Eigenschaften eines Feldnamens sich weich ändern. */
async function uebergaengeMerken(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { uebergaenge: string[] };
    w.uebergaenge = [];
    document.addEventListener("transitionrun", (e) => {
      const ziel = e.target as HTMLElement;
      if (ziel.matches?.("label > span:first-child")) w.uebergaenge.push(e.propertyName);
    }, true);
  });
}
const uebergaenge = (page: Page) => page.evaluate(() => (window as unknown as { uebergaenge: string[] }).uebergaenge.splice(0));

async function farbe(page: Page, token: string): Promise<string> {
  return page.evaluate((n) => {
    const probe = document.body.appendChild(document.createElement("span"));
    probe.style.color = `var(${n})`;
    const wert = getComputedStyle(probe).color;
    probe.remove();
    return wert;
  }, token);
}

for (const { geraet, faktor, ...rahmen } of [
  // Mit Touch ist die Eingabe 16 px groß (Safari), sonst 15 px.
  { geraet: "Telefon", viewport: { width: 390, height: 844 }, hasTouch: true, faktor: 4 / 3 },
  { geraet: "Schreibtisch", viewport: { width: 1280, height: 900 }, hasTouch: false, faktor: 1.25 },
]) {
  test.describe(`Eingabefelder – ${geraet}`, () => {
    test.use(rahmen);

    test("der Name gleitet beim Antippen hoch, das Feld ist sofort beschreibbar, nichts daneben bewegt sich", async ({ page }) => {
      await uebergaengeMerken(page);
      await page.goto("/login");
      const email = page.getByLabel("E-Mail");
      const passwort = page.getByLabel("Passwort", { exact: true });
      await erwarteGross(email, 4 / 3);
      await erwarteGross(passwort, 4 / 3);
      await expect(kasten(email).locator(NAME)).toHaveCSS("color", await farbe(page, "--muted"));
      expect(await uebergaenge(page), "beim Laden bewegt sich nichts").toEqual([]);

      // Jedes Bild der Bewegung mitschreiben: Kästen, Eingaben und Knöpfe bleiben auf den Punkt stehen.
      await page.evaluate(() => {
        const w = window as unknown as { lagen: string[] };
        w.lagen = [];
        const messen = () => {
          w.lagen.push(JSON.stringify([...document.querySelectorAll(".anmelde-zeile, .anmelde-zeile input, .auth button, .auth a")].map((e) => {
            const r = e.getBoundingClientRect();
            return [r.x, r.y, r.width, r.height];
          })));
          requestAnimationFrame(messen);
        };
        messen();
      });
      const { x, y, width, height } = (await kasten(email).boundingBox())!;
      await page.mouse.click(x + width / 2, y + height / 2);
      await expect(email).toBeFocused();
      // Ohne auf das Ende der Bewegung zu warten
      await page.keyboard.type("a");
      await expect(email).toHaveValue("a");
      await erwarteKlein(email);
      await expect(kasten(email).locator(NAME)).toHaveCSS("color", await farbe(page, "--blue-ink"));
      expect(await uebergaenge(page)).toContain("transform");
      const lauf = await kasten(email).locator(NAME).evaluate((el) => getComputedStyle(el).transition);
      expect(lauf).toContain("transform 0.2s");

      // Gelöscht und leer verlassen: der Name gleitet zurück, das nächste Feld ist dran.
      await page.keyboard.press("Backspace");
      await erwarteKlein(email);
      await page.keyboard.press("Tab");
      await expect(passwort).toBeFocused();
      await erwarteGross(email, 4 / 3);
      await erwarteKlein(passwort);
      expect((await uebergaenge(page)).filter((n) => n === "transform"), "ein Name zurück, einer hoch").toHaveLength(2);

      // Mit Inhalt verlassen: der Name bleibt klein und wird wieder leise.
      await passwort.fill("geheim");
      await page.keyboard.press("Shift+Tab");
      await expect(email).toBeFocused();
      await erwarteKlein(passwort);
      await expect(kasten(passwort).locator(NAME)).toHaveCSS("color", await farbe(page, "--muted"));

      const lagen = await page.evaluate(() => (window as unknown as { lagen: string[] }).lagen);
      expect(lagen.length).toBeGreaterThan(5);
      expect(new Set(lagen).size, "Kästen, Eingaben und Knöpfe stehen still").toBe(1);
    });

    test("vorbelegte Werte zeigen den kleinen Namen sofort und ohne Bewegung", async ({ page }) => {
      await uebergaengeMerken(page);
      await anmelden(page, NUTZER.clara);
      await page.goto("/konto/daten");
      const vorname = page.getByLabel("Vorname");
      await expect(vorname).toHaveValue("Clara");
      await erwarteKlein(vorname);
      expect(await uebergaenge(page), "beim Laden bewegt sich nichts").toEqual([]);

      // Ein Passwortmanager trägt ein, ohne das Feld anzutippen: ebenfalls ohne Gleiten.
      const telefon = page.getByLabel("Telefon", { exact: true });
      await erwarteGross(telefon, faktor);
      await telefon.evaluate((el: HTMLInputElement) => { el.value = "07777 1234"; });
      await erwarteKlein(telefon);
      expect(await uebergaenge(page)).not.toContain("transform");
    });
  });
}

test("Fehler am Feld bleibt stehen, bis die Eingabe stimmt", async ({ page }) => {
  await page.goto("/login");
  const email = page.getByLabel("E-Mail");
  const zeile = page.locator(".anmelde-zeile").filter({ has: email });
  await page.getByRole("button", { name: "Anmelden" }).click();
  await expect(email).toHaveAccessibleDescription("Bitte gib deine E-Mail-Adresse ein.");
  await email.pressSequentially("anna");
  await expect(email).toHaveAccessibleDescription("Bitte gib eine gültige E-Mail-Adresse ein.");
  await expect(zeile).toHaveCSS("border-top-color", await farbe(page, "--red"));
  await email.pressSequentially("@tcm.local");
  await expect(page.locator("form").getByRole("alert")).toHaveCount(0);
  await expect(zeile).toHaveCSS("border-top-color", await farbe(page, "--blue"));
});

test("Neues Passwort: der Fehler bleibt stehen, bis die Eingabe stimmt", async ({ page }) => {
  await anmelden(page, NUTZER.clara);
  // Angemeldet und ohne Link ändert die Seite das eigene Passwort; gespeichert wird hier nichts.
  await page.goto("/passwort-setzen");
  const erstes = page.getByLabel("Neues Passwort");
  const zweites = page.getByLabel("Noch einmal");
  const fehler = page.locator("form").getByRole("alert");
  await erstes.fill("kurz");
  await page.getByRole("button", { name: "Passwort speichern" }).click();
  await expect(erstes).toBeFocused();
  await expect(fehler).toHaveText("Bitte mindestens acht Zeichen wählen.");
  await erstes.pressSequentially("123");
  await expect(fehler).toBeVisible();
  await erstes.pressSequentially("4");
  await expect(fehler).toHaveCount(0);

  await zweites.fill("kurz");
  await page.getByRole("button", { name: "Passwort speichern" }).click();
  await expect(zweites).toBeFocused();
  await expect(fehler).toHaveText("Die beiden Eingaben stimmen nicht überein.");
  await zweites.pressSequentially("123");
  await expect(fehler).toBeVisible();
  await zweites.pressSequentially("4");
  await expect(fehler).toHaveCount(0);
});

test("Hinweis im Kasten, Fehler darunter, beides einmal vorgelesen", async ({ page }) => {
  await anmelden(page, NUTZER.widerruf);
  await page.goto("/konto/bank?mandat=neu");
  const iban = page.getByRole("textbox", { name: "IBAN", exact: true });
  await expect(page.getByRole("textbox", { name: "Kontoinhaber", exact: true })).toHaveAccessibleDescription(/^So, wie er bei der Bank steht\./);
  await expect(iban).toHaveAccessibleDescription("");
  const hoehe = (await kasten(iban).boundingBox())!.height;
  await iban.fill("DE00");
  await iban.blur();
  await expect(page.locator("form").getByRole("alert"), "der Fehler erscheint erst beim Verlassen").toHaveText(/^Diese IBAN ist nicht gültig\./);
  await expect(iban).toHaveAccessibleName("IBAN");
  await expect(iban).toHaveAccessibleDescription("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.");
  expect((await kasten(iban).boundingBox())!.height, "der Fehler steht unter dem Kasten").toBe(hoehe);
  // Der rote Rand gewinnt auch, während man korrigiert.
  await iban.focus();
  await expect(kasten(iban)).toHaveCSS("border-top-color", await farbe(page, "--red"));
  await iban.fill("DE89 3704 0044 0532 0130 00");
  await expect(iban).toHaveAccessibleDescription("");
  await expect(kasten(iban)).toHaveCSS("border-top-color", await farbe(page, "--blue"));
});

test("Bewegung reduzieren: der Name blendet über und gleitet nicht", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await uebergaengeMerken(page);
  await page.goto("/login");
  const email = page.getByLabel("E-Mail");
  await erwarteGross(email, 4 / 3);
  await expect(kasten(email).locator(NAME)).toHaveCSS("opacity", "1");
  expect(await uebergaenge(page)).toEqual([]);
  // Jedes Bild mitschreiben: Der Name steht nur groß oder klein da, nie dazwischen.
  await kasten(email).locator(NAME).evaluate((el) => {
    const w = window as unknown as { groessen: number[] };
    w.groessen = [];
    const messen = () => {
      w.groessen.push(Math.round(new DOMMatrix(getComputedStyle(el).transform).a * 100) / 100);
      requestAnimationFrame(messen);
    };
    messen();
  });
  await email.click();
  await erwarteKlein(email);
  await expect(kasten(email).locator(NAME)).toHaveCSS("opacity", "1");
  const gelaufen = await uebergaenge(page);
  expect(gelaufen).toContain("--feld-blende");
  expect(gelaufen).not.toContain("transform");
  expect(await page.evaluate(() => [...new Set((window as unknown as { groessen: number[] }).groessen)])).toEqual([1.33, 1]);
  // Zurück genauso: Beim Verlassen steht der Name noch klein da und wechselt erst, wenn er ausgeblendet ist.
  expect(await kasten(email).locator(NAME).evaluate((el) => {
    (document.activeElement as HTMLElement).blur();
    return new DOMMatrix(getComputedStyle(el).transform).a;
  })).toBe(1);
  await erwarteGross(email, 4 / 3);
});

test("Suche: Lupe und Platzhalter bleiben, der Platzhalter blendet beim Antippen aus", async ({ page }) => {
  await anmelden(page, NUTZER.admin);
  await page.goto("/admin/mitglieder");
  const suche = page.getByLabel("Mitglieder durchsuchen");
  await expect(suche).toHaveAttribute("placeholder", "Name oder E-Mail");
  const deckkraft = () => suche.evaluate((el) => getComputedStyle(el, "::placeholder").opacity);
  expect(await deckkraft()).toBe("1");
  await suche.focus();
  await expect.poll(deckkraft).toBe("0");
  await suche.blur();
  await expect.poll(deckkraft).toBe("1");
});

test("jedes Textfeld im Kasten macht mit, und kein Name ragt heraus", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 800 });
  /** Textfelder ohne Kennzeichen und Namen, die über den Kasten hinausragen. */
  const auffaellig = () => page.locator(".kasten-felder .formraster label:not(.schalter, .schalter-zeile, .segment)").evaluateAll((labels) =>
    labels.flatMap((label) => {
      const feld = label.querySelector<HTMLInputElement>(":scope > input:not([type=hidden], [type=checkbox], [type=radio]), :scope > textarea");
      const name = label.querySelector<HTMLElement>(":scope > span:first-child");
      if (!feld || !name || feld.readOnly) return [];
      const k = label.getBoundingClientRect(), n = name.getBoundingClientRect();
      return feld.placeholder === " " && n.left >= k.left && n.right <= k.right && n.top >= k.top && n.bottom <= k.bottom ? [] : [name.innerText];
    }));
  await page.goto("/antrag");
  await page.getByLabel("Geburtstag").fill("2015-04-09");
  await expect(page.getByLabel("Eigene E-Mail (freiwillig)")).toBeVisible();
  expect(await auffaellig()).toEqual([]);

  await anmelden(page, NUTZER.admin);
  await page.setViewportSize({ width: 1280, height: 900 });
  for (const pfad of ["/konto/daten", "/konto/notfall", "/konto/tennis", `/admin/mitglieder/${PERSON_ID.clara}?teil=stammdaten`, "/admin/veranstaltungen/neu"]) {
    await page.goto(pfad);
    await expect(page.locator(".kasten-felder .formraster").first(), pfad).toBeVisible();
    expect(await auffaellig(), pfad).toEqual([]);
  }
});
