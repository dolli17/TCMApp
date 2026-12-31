import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, anmeldenImFormular, gebuchtFertig, NUTZER, oeffneFreieStunde, tagIn, wechseltOhneDruck } from "./hilfen";

/**
 * Knöpfe tauchen beim Drücken ein und neigen sich zur Maus
 * (docs/design/bewegung.md, Abschnitt 2 und 5). Geprüft am Knopf „Anmelden“;
 * die Regeln gelten für alle Knöpfe gemeinsam (bewegung.css, Abschnitt 1).
 */

/** Zählt Klicks, die am Knopf ankommen, und hält ihre Aktion an. */
async function klicksZaehlen(knopf: Locator) {
  await knopf.evaluate((k) => {
    const w = window as unknown as { klicks: number };
    w.klicks = 0;
    document.addEventListener("click", (e) => {
      if (k.contains(e.target as Node)) w.klicks++;
      e.preventDefault();
      e.stopPropagation();
    }, true);
  });
}
const klicks = (page: Page) => page.evaluate(() => (window as unknown as { klicks: number }).klicks);

interface Kasten { x: number; y: number; width: number; height: number }
const kasten = async (k: Locator) => (await k.boundingBox())!;
const mitte = (k: Kasten) => ({ x: k.x + k.width / 2, y: k.y + k.height / 2 });
/** Je ein Punkt knapp innerhalb der vier Ränder. */
const raender = (k: Kasten) => ({
  links: { x: k.x + 0.5, y: mitte(k).y }, rechts: { x: k.x + k.width - 0.5, y: mitte(k).y },
  oben: { x: mitte(k).x, y: k.y + 0.5 }, unten: { x: mitte(k).x, y: k.y + k.height - 0.5 },
});
/** Bis auf Rundung derselbe Kasten. */
const gleich = (a: Kasten, b: Kasten) =>
  (["x", "y", "width", "height"] as const).every((f) => Math.abs(a[f] - b[f]) < 0.02);

const anmeldeKnopf = async (page: Page) => {
  await page.goto("/login");
  await page.waitForLoadState("networkidle"); // die Zuhörer hängen
  const knopf = page.getByRole("button", { name: "Anmelden" });
  await klicksZaehlen(knopf);
  return knopf;
};

test.describe("Knöpfe: Trefferfläche", () => {
  for (const breite of [390, 1280]) {
    test(`ein Klick am äußersten Rand kommt an (${breite} px)`, async ({ page }) => {
      await page.setViewportSize({ width: breite, height: 900 });
      const knopf = await anmeldeKnopf(page);
      const k = await kasten(knopf);
      const verloren: string[] = [];
      for (const [rand, { x, y }] of Object.entries(raender(k))) {
        const vorher = await klicks(page);
        await page.mouse.move(x, y);
        await page.mouse.down();
        await page.waitForTimeout(150); // ganz eingetaucht
        await page.mouse.up();
        await page.mouse.click(x, y); // während er zurückfedert
        await page.mouse.dblclick(x, y);
        if (await klicks(page) !== vorher + 4) verloren.push(rand);
      }
      expect(verloren).toEqual([]);
    });
  }

  // Geneigt ragt der Knopf selbst über seinen Platz, je breiter, desto weiter. Klicks fängt nur das Abbild.
  test("auch breit und geneigt trifft er innen überall und 3 px daneben nicht mehr", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 850 });
    const knopf = await anmeldeKnopf(page);
    await knopf.evaluate((k) => { k.style.cssText = "position: fixed; left: 320px; top: 400px; width: 640px; border: 0"; }); // ohne Rahmen reichte das Abbild einmal weiter
    const k = await kasten(knopf);
    const { x, y } = mitte(k);
    const [rechts, unten] = [k.x + k.width, k.y + k.height];

    /** Die Kanten, an denen innen etwas fehlt oder 3 px daneben noch trifft (ohne die runden Enden). */
    const falsch = () => knopf.evaluate(async (el, k) => {
      await new Promise(requestAnimationFrame); // so oft hört der Knopf auf die Maus
      for (let l; (l = el.getAnimations({ subtree: true })).length;) await Promise.allSettled(l.map((a) => a.finished));
      const rund = k.height / 2;
      const kanten: [string, number, number, number, number][] = [
        ["links", k.x, k.y + rund, -1, 0], ["rechts", k.x + k.width, k.y + rund, 1, 0],
      ];
      for (let x = k.x + rund; x <= k.x + k.width - rund; x += 7) {
        kanten.push(["oben", x, k.y, 0, -1], ["unten", x, k.y + k.height, 0, 1]);
      }
      const wo = (abstand: number, trifft: boolean) => [...new Set(kanten
        .filter(([, x, y, dx, dy]) => el.contains(document.elementFromPoint(x + dx * abstand, y + dy * abstand)) === trifft)
        .map(([kante]) => kante))];
      return { innenFehlt: wo(-0.5, false), aussenZuWeit: wo(3, true) };
    }, k);

    const { links: ganzLinks, rechts: ganzRechts } = raender(k);
    const orte = { ganzLinks, ganzRechts, linksOben: { x: k.x + 30, y: k.y + 1 }, rechtsUnten: { x: rechts - 30, y: unten - 1 } };
    for (const [ort, zeiger] of Object.entries(orte)) {
      await page.mouse.move(x, y);
      await page.mouse.move(zeiger.x, zeiger.y);
      await expect(knopf).toHaveAttribute("data-maus");
      expect(await falsch(), `${ort}, geneigt`).toEqual({ innenFehlt: [], aussenZuWeit: [] });
      await page.mouse.down();
      expect(await falsch(), `${ort}, gedrückt`).toEqual({ innenFehlt: [], aussenZuWeit: [] });
      await page.mouse.move(x, unten + 60); // wegziehen, damit kein Klick entsteht
      await page.mouse.up();
    }

    await page.mouse.move(rechts - 1, y);
    await falsch(); // bis er steht
    await page.mouse.click(rechts + 4, y);
    expect(await klicks(page)).toBe(0);
    await page.mouse.click(rechts - 1, y);
    expect(await klicks(page)).toBe(1);
  });

  test("die Zahl an der Glocke ragt über den Kreis und trifft auch gedrückt überall", async ({ page }) => {
    await anmeldenImFormular(page, NUTZER.mitglied);
    await page.waitForLoadState("networkidle");
    const glocke = page.locator(".seitenkopf .glocke");
    await klicksZaehlen(glocke);
    for (const text of ["3", "9+"]) {
      await page.mouse.move(5, 400);
      await expect(glocke).not.toHaveAttribute("data-abbild"); // gemessen wird die Ruhelage
      // Ohne ungelesene Nachricht fehlt die Zahl; ihre Lage kommt allein aus dem CSS.
      const punkte = await glocke.evaluate((k, text) => {
        const zahl = k.querySelector(".glocke-zahl") ?? k.appendChild(Object.assign(document.createElement("span"), { className: "glocke-zahl tnum" }));
        zahl.textContent = text;
        k.dataset.zahl = ""; // dass die Glocke es selbst setzt, prüft ablaeufe.spec.ts
        const { left, right, top, bottom } = zahl.getBoundingClientRect();
        const treffer: { x: number; y: number }[] = [];
        for (let x = left + 0.5; x < right; x++) for (let y = top + 0.5; y < bottom; y++) {
          if (k.contains(document.elementFromPoint(x, y))) treffer.push({ x, y });
        }
        return treffer;
      }, text);
      expect(punkte.length).toBeGreaterThan(200);
      const oben = punkte.reduce((a, b) => (b.y < a.y || (b.y === a.y && b.x > a.x) ? b : a)); // oberste Reihe, ganz rechts
      const vorher = await klicks(page);
      await page.mouse.move(oben.x, oben.y);
      await page.mouse.down();
      await page.waitForTimeout(200); // ganz eingetaucht
      const daneben = await glocke.evaluate((k, punkte) => punkte.filter((p) => !k.contains(document.elementFromPoint(p.x, p.y))).length, punkte);
      await page.mouse.up();
      expect(daneben).toBe(0);
      expect(await klicks(page)).toBe(vorher + 1);
    }
  });

  test.describe(() => {
    test.use({ hasTouch: true });
    for (const mit of ["Maus", "Finger", "Leertaste"] as const) {
      test(`die Ränder treffen in jedem Bild, bis er wieder ruht (${mit})`, async ({ page }) => {
        const knopf = await anmeldeKnopf(page);
        const k = await kasten(knopf);
        const { x, y } = mitte(k);
        const ganzUnten = () => expect.poll(async () => k.width - (await kasten(knopf)).width).toBeCloseTo(4, 1);
        if (mit === "Maus") {
          await page.mouse.move(x, y);
          await page.mouse.down();
          await ganzUnten();
        }
        // Ein Klick wäre zu selten: Die Lücke dauerte nur wenige Bilder.
        const lauf = await knopf.evaluateHandle((k, punkte) => {
          const ergebnis = { daneben: [] as string[], bewegt: false, ruht: false };
          const bild = () => {
            const inBewegung = k.matches("[data-abbild]");
            ergebnis.bewegt ||= inBewegung;
            for (const [rand, p] of Object.entries(punkte)) {
              if (!k.contains(document.elementFromPoint(p.x, p.y))) ergebnis.daneben.push(rand);
            }
            // Das Abbild macht die Gegenbewegung, auch schon im ersten Bild.
            const mass = (teil?: string) => parseFloat(getComputedStyle(k, teil).scale) || 1;
            if (Math.abs(mass() * mass("::before") - 1) > 0.003) ergebnis.daneben.push(`${mass()} gegen ${mass("::before")}`);
            ergebnis.ruht = ergebnis.bewegt && !inBewegung;
            if (!ergebnis.ruht) requestAnimationFrame(bild);
          };
          bild();
          return ergebnis;
        }, raender(k));
        if (mit === "Maus") {
          await page.mouse.up();
          await page.mouse.move(5, 5);
        } else if (mit === "Finger") {
          await page.touchscreen.tap(x, y);
        } else {
          await knopf.focus();
          await page.keyboard.down("Space");
          await ganzUnten();
          await page.keyboard.up("Space");
        }
        await expect.poll(() => lauf.evaluate((e) => e.ruht)).toBe(true);
        expect(await lauf.evaluate((e) => e.daneben)).toEqual([]);
        expect(gleich(await kasten(knopf), k)).toBe(true);
        expect(await klicks(page)).toBe(1);
      });
    }
  });
});

test.describe("Knöpfe: Drücken", () => {
  test("taucht 2 px ein, wird 4 px schmaler und kommt genau zurück; nichts daneben bewegt sich", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const daneben = page.getByRole("link", { name: "Passwort vergessen?" });
    const [ruhe, nachbar] = [await kasten(knopf), await kasten(daneben)];

    await page.mouse.move(mitte(ruhe).x, mitte(ruhe).y);
    await page.mouse.down();
    await expect.poll(async () => ruhe.width - (await kasten(knopf)).width).toBeCloseTo(4, 1);
    const unten = await kasten(knopf);
    expect(mitte(unten).x).toBeCloseTo(mitte(ruhe).x, 1);
    expect(mitte(unten).y - mitte(ruhe).y).toBeCloseTo(2, 1);
    await expect(knopf).toHaveCSS("box-shadow", /inset/);
    expect(gleich(await kasten(daneben), nachbar)).toBe(true);

    await page.mouse.up();
    await page.mouse.move(5, 5);
    await expect.poll(async () => gleich(await kasten(knopf), ruhe)).toBe(true);
    await expect(knopf).toHaveCSS("box-shadow", "none");
    expect(await klicks(page)).toBe(1);
  });

  test("Wegziehen lässt den Knopf los und löst nichts aus", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const ruhe = await kasten(knopf);
    await page.mouse.move(mitte(ruhe).x, mitte(ruhe).y);
    await page.mouse.down();
    await expect.poll(async () => ruhe.width - (await kasten(knopf)).width).toBeCloseTo(4, 1);
    await page.mouse.move(5, 5);
    await expect.poll(async () => gleich(await kasten(knopf), ruhe)).toBe(true);
    await page.mouse.up();
    expect(await klicks(page)).toBe(0);
  });

  test("ein gesperrter Knopf bewegt sich nicht", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    await knopf.evaluate((k: HTMLButtonElement) => { k.disabled = true; });
    const ruhe = await kasten(knopf);
    await page.mouse.move(mitte(ruhe).x + 60, mitte(ruhe).y);
    await page.mouse.down();
    await page.waitForTimeout(200);
    expect(gleich(await kasten(knopf), ruhe)).toBe(true);
    await expect(knopf).toHaveCSS("box-shadow", "none");
    await page.mouse.up();
  });

  test("Bewegung reduzieren: kein Eintauchen und keine Neigung, nur der Schatten", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    const knopf = await anmeldeKnopf(page);
    const ruhe = await kasten(knopf);
    await page.mouse.move(mitte(ruhe).x + 100, mitte(ruhe).y);
    await page.mouse.down();
    await expect(knopf).toHaveCSS("box-shadow", /inset 0px 2px 5px|2px 5px 0px inset/);
    expect(gleich(await kasten(knopf), ruhe)).toBe(true);
    await expect(knopf).toHaveCSS("transform", "none");
    // Im Kontrastmodus gibt es keine Schatten.
    await page.emulateMedia({ reducedMotion: "reduce", forcedColors: "active" });
    await expect(knopf).toHaveCSS("opacity", "0.82");
    await page.mouse.up();
  });

  test("entfernter Gast: der nächste behält seinen eigenen Knopf und bekommt den Fokus", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(5), "Platz 7", "12:00");
    await fenster.getByRole("radio", { name: "Doppel" }).check();
    for (let i = 0; i < 2; i++) await fenster.getByRole("button", { name: /Gast mitbringen/ }).click();
    const zweiter = await fenster.getByRole("button", { name: "Gast 2 entfernen" }).elementHandle();
    await fenster.getByRole("button", { name: "Gast 1 entfernen" }).press("Enter");
    await expect(fenster.getByRole("button", { name: /^Gast \d entfernen$/ })).toHaveCount(1);
    const uebrig = await fenster.getByRole("button", { name: "Gast 1 entfernen" }).elementHandle();
    expect(await page.evaluate(([a, b]) => a === b && a === document.activeElement, [zweiter, uebrig])).toBe(true);
  });

  test("entfernter Gast im Blatt „Wer spielt mit?“: unter dem Zeiger liegt sofort der nächste", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(5), "Platz 7", "12:00");
    await fenster.getByRole("radio", { name: "Doppel" }).check();
    await fenster.getByLabel("Mitspieler gesucht").check();
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);
    const buchung = page.getByRole("button", { name: "Buchung 12:00 auf Platz 7 verwalten" });
    await buchung.click();
    await fenster.getByRole("button", { name: "Bearbeiten" }).click();
    for (let i = 0; i < 2; i++) await fenster.getByRole("button", { name: /Gast mitbringen/ }).click();
    // Träfe der zweite Klick das zuklappende Abbild der Zeile, ginge er verloren.
    const darunter = await fenster.getByRole("button", { name: "Gast 1 entfernen" }).evaluate(async (k: HTMLElement) => {
      const r = k.getBoundingClientRect();
      k.click();
      await new Promise((fertig) => requestAnimationFrame(() => requestAnimationFrame(fertig)));
      return document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2)?.closest("button")?.getAttribute("aria-label");
    });
    // Erst aufräumen, damit der nächste Lauf die Stunde auch nach einem Fehlschlag frei findet
    await fenster.getByRole("button", { name: "Zurück" }).click();
    await fenster.getByRole("button", { name: "Buchung stornieren" }).click();
    await fenster.getByRole("button", { name: "Wirklich stornieren" }).click();
    await expect(buchung).toHaveCount(0, { timeout: 15_000 });
    expect(darunter).toBe("Gast 1 entfernen");
  });
});

test("Knöpfe: Tauscht der Klick die Aufschrift, zeigt der neue Knopf nicht den Druck des vorigen", async ({ page }) => {
  // Ebenso geprüft: Sperrungen (sperrungen.spec.ts) und Beitragslauf (kasse-geld.spec.ts).
  await anmelden(page, NUTZER.admin);
  await page.goto("/admin/finanzen?abschnitt=forderungen&stand=offen");
  await page.waitForLoadState("networkidle");
  await page.locator("tbody .fz-haken input").first().check();
  const leiste = page.getByRole("region", { name: "Auswahl" });
  for (const mit of ["Maus", "Finger"] as const) {
    await wechseltOhneDruck(page, leiste.getByRole("button", { name: "Erlassen …" }), mit);
    await expect(leiste.getByLabel("Grund für alle")).toBeVisible();
    await wechseltOhneDruck(page, leiste.getByRole("button", { name: "Zurück" }), mit);
    await expect(leiste.getByRole("button", { name: "Als bezahlt vermerken" })).toBeVisible();
  }
});

test.describe("Knöpfe: Neigung zur Maus", () => {
  /** Wohin der Knopf gerade gewandert ist (px) und wie weit er gedreht ist (Grad, ohne Richtung). */
  const lage = (knopf: Locator) => knopf.evaluate((k) => {
    const m = new DOMMatrix(getComputedStyle(k).transform);
    const grad = (sinus: number) => Math.abs(Math.asin(sinus) * 180 / Math.PI);
    return { x: m.m41, y: m.m42, hochachse: grad(m.m13), querachse: grad(m.m23) };
  });

  test("folgt dem Zeiger bis 3 und 2 px, neigt sich und ist danach vollständig in Ruhe", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const ruhe = await kasten(knopf);
    const m = mitte(ruhe);

    await page.mouse.move(ruhe.x + ruhe.width - 1, m.y);
    await expect.poll(async () => (await lage(knopf)).x).toBeGreaterThan(2.9);
    // Bis 6°, breite Knöpfe um die Hochachse entsprechend weniger.
    await expect.poll(async () => (await lage(knopf)).hochachse).toBeCloseTo(6 * Math.min(1, 150 / ruhe.width), 1);
    await expect(knopf).toHaveCSS("box-shadow", /5px 14px/);

    // Auf die andere Seite und in die Mitte: Bezug ist die Ruhelage, nicht der gewanderte Knopf.
    await page.mouse.move(ruhe.x + 1, m.y);
    await expect.poll(async () => (await lage(knopf)).x).toBeLessThan(-2.9);
    await page.mouse.move(m.x, m.y);
    await expect.poll(async () => Math.abs((await lage(knopf)).x)).toBeLessThan(0.1);
    await page.mouse.move(m.x, ruhe.y + ruhe.height - 1);
    await expect.poll(async () => (await lage(knopf)).y).toBeGreaterThan(1.8);
    await expect.poll(async () => (await lage(knopf)).querachse).toBeGreaterThan(5.5);

    await page.mouse.move(5, 5);
    await expect(knopf).toHaveCSS("transform", "none");
    await expect(knopf).toHaveCSS("box-shadow", "none");
    await expect(knopf).not.toHaveAttribute("data-maus");
    expect(gleich(await kasten(knopf), ruhe)).toBe(true);
  });

  test("sperrt er sich unter der Maus, bleibt er nicht schief", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const ruhe = await kasten(knopf);
    await page.mouse.move(ruhe.x + 2, mitte(ruhe).y);
    await expect.poll(async () => (await lage(knopf)).x).toBeLessThan(-2.5);
    await knopf.evaluate((k: HTMLButtonElement) => { k.disabled = true; });
    await expect(knopf).toHaveCSS("transform", "none");
    await page.mouse.move(ruhe.x + 9, mitte(ruhe).y);
    await page.waitForTimeout(200);
    await expect(knopf).toHaveCSS("transform", "none");
  });

  test("scrollt er unter der ruhenden Maus weg, bleibt nichts an ihm hängen", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 500 });
    const knopf = await anmeldeKnopf(page);
    await knopf.scrollIntoViewIfNeeded();
    const m = mitte(await kasten(knopf));
    await page.mouse.move(m.x + 100, m.y);
    await expect(knopf).toHaveAttribute("data-maus");
    await page.evaluate(() => scrollBy(0, 100));
    await expect(knopf).not.toHaveAttribute("data-abbild");
    await expect(knopf).toHaveCSS("transform", "none");
  });

  for (const [was, klasse] of [["kleiner", "klein"], ["roter", "gefahr"]] as const) {
    test(`ein ${was} Knopf neigt sich nicht`, async ({ page }) => {
      const knopf = await anmeldeKnopf(page);
      await knopf.evaluate((k, klasse) => k.classList.add(klasse), klasse);
      const k = await kasten(knopf);
      await page.mouse.move(k.x + 5, mitte(k).y);
      await page.waitForTimeout(300);
      await expect(knopf).toHaveCSS("transform", "none");
    });
  }
});

test.describe("Knöpfe: Finger", () => {
  test.use({ viewport: { width: 390, height: 500 }, hasTouch: true, isMobile: true });

  /** Zeichnet auf, wie weit der Knopf je Bild eingetaucht ist. */
  const tiefen = (knopf: Locator, ms: number) => knopf.evaluate((k, ms) => new Promise<number>((fertig) => {
    let tief = 0;
    const start = performance.now();
    const bild = () => {
      tief = Math.max(tief, parseFloat(getComputedStyle(k).translate.split(" ")[1] ?? "0"));
      if (performance.now() - start < ms) requestAnimationFrame(bild); else fertig(tief);
    };
    bild();
  }), ms);

  test("auch ein sehr kurzer Tipp ist zu sehen und löst einmal aus", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const m = mitte(await kasten(knopf));
    // Am Druck gemessen, nicht an einzelnen Bildern: Unter Last fällt keines in die tiefste Stelle.
    const druck = await knopf.evaluateHandle((k) => {
      const ergebnis = { ziel: "", dauer: 0 };
      let seit = 0;
      new MutationObserver(() => {
        if (k.dataset.druck !== "tipp") { if (seit) ergebnis.dauer ||= performance.now() - seit; return; }
        seit = performance.now();
        const lauf = k.getAnimations().find((a) => a instanceof CSSTransition && a.transitionProperty === "translate");
        ergebnis.ziel = String((lauf?.effect as KeyframeEffect).getKeyframes().at(-1)?.translate);
      }).observe(k, { attributeFilter: ["data-druck"] });
      return ergebnis;
    });
    await page.touchscreen.tap(m.x, m.y);
    await expect.poll(() => druck.evaluate((e) => e.dauer)).toBeGreaterThanOrEqual(90);
    expect(await druck.evaluate((e) => e.ziel)).toBe("0px 2px");
    await expect(knopf).not.toHaveAttribute("data-druck");
    await expect(knopf).toHaveCSS("translate", "none");
    await expect(knopf).toHaveCSS("transform", "none"); // geneigt wird nur mit der Maus
    await expect(knopf).not.toHaveAttribute("data-abbild");
    expect(await klicks(page)).toBe(1);
  });

  test("wer beim Scrollen einen Knopf streift, bewegt ihn nicht", async ({ page }) => {
    const knopf = await anmeldeKnopf(page);
    const m = mitte(await kasten(knopf));
    const finger = await page.context().newCDPSession(page);
    const setze = (type: "touchStart" | "touchMove" | "touchEnd", y?: number) =>
      finger.send("Input.dispatchTouchEvent", { type, touchPoints: y === undefined ? [] : [{ x: m.x, y }] });
    const tief = tiefen(knopf, 500);
    // Ohne auf jede Antwort zu warten: Unter Last läge der Finger sonst 90 ms still.
    const zug = [setze("touchStart", m.y)];
    for (let weg = 8; weg <= 120; weg += 8) zug.push(setze("touchMove", m.y - weg));
    await Promise.all([...zug, setze("touchEnd")]);
    expect(await tief).toBe(0);
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(20);
    await expect(knopf).not.toHaveAttribute("data-druck");
    expect(await klicks(page)).toBe(0);
  });
});
