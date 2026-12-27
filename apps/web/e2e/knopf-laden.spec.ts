import { createRequire } from "node:module";
import { join } from "node:path";
import { expect, test, type Locator, type Page, type Route } from "@playwright/test";
import { anmelden, erwarteKapsel, NUTZER, PASSWORT, PERSON_ID } from "./hilfen";

/**
 * Der Knopf lädt, zeigt sein Ergebnis und nennt bei einem Fehler den Grund
 * (docs/design/bewegung.md, Abschnitt 3 bis 5). Die Antworten von Auth sind
 * hier nachgestellt: langsam, verloren, abgelehnt oder nicht von Auth.
 */

const KEINE_VERBINDUNG = "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut.";
const FALSCH = "E-Mail-Adresse oder Passwort stimmt nicht.";
const knopf = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
/** Next.js hat selbst eine Live-Region mit role=alert. */
const grund = (page: Page) => page.locator(".knopf-mit-grund").getByRole("alert");
const stand = (k: Locator) => k.evaluate((el: HTMLElement) => el.dataset.stand ?? "ruhe");
const hatFokus = (k: Locator) => k.evaluate((el) => document.activeElement === el);

/** Hält Anfragen an Auth fest, bis der Test sie beantwortet. */
async function auth(page: Page, pfad: string) {
  const offen: Route[] = [];
  let gesamt = 0;
  await page.route(`**/auth/v1/${pfad}**`, (route) => { gesamt++; offen.push(route); });
  return {
    anzahl: () => gesamt,
    async antworte(wie: "verloren" | { status: number; body: string; contentType?: string }) {
      await expect.poll(() => offen.length).toBeGreaterThan(0);
      const route = offen.shift()!;
      if (wie === "verloren") await route.abort("connectionreset");
      else await route.fulfill({ contentType: "application/json", ...wie });
    },
  };
}
const nein = { status: 400, body: JSON.stringify({ code: "invalid_credentials", message: "Invalid login credentials" }) };

async function loginBereit(page: Page) {
  await page.goto("/login");
  await page.waitForLoadState("networkidle");
  await page.getByLabel("E-Mail").fill(NUTZER.mitglied);
  await page.getByLabel("Passwort", { exact: true }).fill("falsch-2026");
}

/** Schreibt mit, was eine Ansage-Region der Reihe nach sagt. */
async function ansagen(page: Page) {
  await page.evaluate(() => {
    const w = window as unknown as { gesagt: string[] };
    w.gesagt = [];
    new MutationObserver((l) => {
      for (const m of l) {
        const ort = m.target as Element;
        if (ort.matches?.("[data-ansage]") && ort.textContent) w.gesagt.push(ort.textContent);
        m.addedNodes.forEach((n) => { if (n instanceof Element && n.matches("[role=alert]")) w.gesagt.push(n.textContent!); });
      }
    }).observe(document.body, { childList: true, subtree: true });
  });
  return () => page.evaluate(() => (window as unknown as { gesagt: string[] }).gesagt);
}

test.describe("Knopf: Laden", () => {
  test("bleibt er selbst, behält den Fokus und schickt nichts doppelt", async ({ page }) => {
    const antwort = await auth(page, "token");
    await loginBereit(page);
    const gesagt = await ansagen(page);
    const k = knopf(page, "Anmelden");
    const vorher = await k.evaluate((el: HTMLElement) => [el.offsetWidth, el.offsetHeight, getComputedStyle(el).backgroundColor]);

    await k.click();
    await expect.poll(() => stand(k)).toBe("laedt");
    expect(await hatFokus(k)).toBe(true);
    await k.dblclick({ force: true });
    await page.keyboard.press("Enter");
    await page.keyboard.press("Space");
    await page.getByLabel("E-Mail").press("Enter");
    await k.focus();
    await expect(k).toBeDisabled();
    await expect(k.locator(".knopf-balken")).toHaveCSS("opacity", "1");
    expect(await gesagt()).toEqual(["Anmelden…"]);
    expect(antwort.anzahl()).toBe(1);
    expect(await hatFokus(k)).toBe(true);
    await page.mouse.move(0, 0);
    await expect.poll(() => k.evaluate((el: HTMLElement) => [el.offsetWidth, el.offsetHeight, getComputedStyle(el).backgroundColor])).toEqual(vorher);

    await antwort.antworte(nein);
    await expect(grund(page)).toHaveText(FALSCH);
    await expect(k).toBeEnabled();
    expect(await hatFokus(k)).toBe(true);
    expect(await gesagt()).toEqual(["Anmelden…", FALSCH]);
    await expect.poll(() => stand(k)).toBe("ruhe");
  });

  test("eine schnelle Antwort zeigt keinen Balken und sagt kein Laden an", async ({ page }) => {
    const antwort = await auth(page, "token");
    await loginBereit(page);
    const gesagt = await ansagen(page);
    await knopf(page, "Anmelden").click();
    await antwort.antworte(nein);
    await expect(grund(page)).toHaveText(FALSCH);
    expect(await gesagt()).toEqual([FALSCH]);
  });

  test("nur der gedrückte Knopf lädt, auch wenn sich mehrere einen Zustand teilen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    const mehr = page.getByRole("button", { name: /eins mehr/ }).first();
    const eintragen = page.getByRole("button", { name: /^Eintragen/ });
    await mehr.click();
    await eintragen.click();
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("Eingetragen", { timeout: 15_000 });

    // Eine neue Auswahl steht bereit, während der alte Eintrag zurückgenommen wird.
    await mehr.click();
    await expect(eintragen).toBeEnabled();
    let weiter = () => {};
    const warten = new Promise<void>((r) => { weiter = r; });
    await page.route("**/verein/getraenke", async (route) => {
      if (route.request().method() === "POST") await warten;
      await route.continue();
    });
    const zurueck = page.locator(".zuletzt li").first().getByRole("button", { name: "Zurücknehmen" });
    await zurueck.click();
    await expect(zurueck).toHaveAttribute("data-laedt", "");
    await expect(eintragen).toBeDisabled();
    expect(await stand(eintragen)).toBe("ruhe");
    weiter();
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toContainText("Zurückgenommen", { timeout: 15_000 });
    await expect(eintragen).toBeEnabled();
  });
});

test.describe("Knopf: Fehler beim Anmelden", () => {
  test("ohne Antwort lädt er zum Wiederholen ein, bis sich die Eingabe ändert", async ({ page }) => {
    const antwort = await auth(page, "token");
    await loginBereit(page);
    const huelle = page.locator(".knopf-mit-grund");
    const hoehe = () => huelle.evaluate((el: HTMLElement) => el.offsetHeight);
    const ruhe = await hoehe();

    await knopf(page, "Anmelden").click();
    await antwort.antworte("verloren");
    await expect(grund(page)).toHaveText(KEINE_VERBINDUNG);
    const nochmal = knopf(page, "Erneut versuchen");
    await expect(nochmal).toBeEnabled();
    await expect.poll(hoehe).toBeGreaterThan(ruhe + 20);
    await expect.poll(() => stand(nochmal)).toBe("ruhe");
    await expect.poll(() => huelle.locator(".grund").evaluate((el) => el.getAnimations().length)).toBe(0);
    const offen = await hoehe();

    // Beim zweiten Versuch bleibt der Platz, danach steht der neue Grund da, genau einer.
    await nochmal.click();
    await expect.poll(() => stand(nochmal)).toBe("laedt");
    expect(await hoehe()).toBe(offen);
    await antwort.antworte(nein);
    await expect(grund(page)).toHaveText(FALSCH);
    await expect(grund(page)).toHaveCount(1);
    await expect(knopf(page, "Anmelden")).toBeEnabled();

    await page.getByLabel("Passwort", { exact: true }).press("x");
    await expect(grund(page)).toHaveCount(0);
    await expect.poll(hoehe).toBe(ruhe);

    // Eine Absage zu einer inzwischen geänderten Eingabe sagt nichts mehr, eine fehlende Antwort schon.
    // Solange er lädt, behält der Knopf seinen Namen, auch wenn der alte Grund beim Tippen geht.
    for (const [name, wie, gruende] of [["Anmelden", nein, 0], ["Anmelden", "verloren", 1], ["Erneut versuchen", nein, 0]] as const) {
      await knopf(page, name).click();
      await expect.poll(() => stand(knopf(page, name))).toBe("laedt");
      await page.getByLabel("Passwort", { exact: true }).press("y");
      await expect(grund(page)).toHaveCount(0);
      expect(await stand(knopf(page, name))).toBe("laedt");
      await antwort.antworte(wie);
      await expect(huelle.getByRole("button")).toBeEnabled();
      await expect(grund(page)).toHaveCount(gruende);
    }
  });

  test("ein Gateway ist keine Antwort, „zu viele Versuche“ schon", async ({ page }) => {
    const antwort = await auth(page, "token");
    await loginBereit(page);
    const html = (status: number) => ({ status, body: "<html>Gateway</html>", contentType: "text/html" });
    for (const [wie, name, text] of [
      [html(200), "Erneut versuchen", "Der Server ist gerade nicht erreichbar"],
      [{ status: 408, body: '{"message":"Timeout"}' }, "Erneut versuchen", "Keine Verbindung zum Server"],
      [{ status: 200, body: "{}" }, "Erneut versuchen", "Der Server ist gerade nicht erreichbar"],
      [{ status: 500, body: '{"code":"unexpected_failure"}' }, "Anmelden", "Der Server ist gerade nicht erreichbar"],
      [html(429), "Anmelden", "Zu viele Versuche"],
    ] as const) {
      await page.locator(".knopf-mit-grund button").click();
      await antwort.antworte(wie);
      await expect(grund(page), JSON.stringify(wie)).toContainText(text);
      await expect(knopf(page, name), JSON.stringify(wie)).toBeEnabled();
      await page.getByLabel("Passwort", { exact: true }).press("x");
      await expect(grund(page)).toHaveCount(0);
    }
    await expect(page).toHaveURL(/\/login/);
  });

  test("klappt der zweite Versuch, geht es weiter", async ({ page }) => {
    await loginBereit(page);
    await page.route("**/auth/v1/token**", (route) => route.abort(), { times: 1 });
    await page.getByLabel("Passwort", { exact: true }).fill(PASSWORT);
    await knopf(page, "Anmelden").click();
    await knopf(page, "Erneut versuchen").click();
    await page.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 20_000 });
  });

  test("schmal heißt er „Noch einmal“, sonst behält er seinen Namen", async ({ page }) => {
    const antwort = await auth(page, "token");
    await page.setViewportSize({ width: 200, height: 700 });
    await loginBereit(page);
    await knopf(page, "Anmelden").click();
    await antwort.antworte("verloren");
    await expect(knopf(page, "Noch einmal")).toBeVisible();
    await page.setViewportSize({ width: 390, height: 700 });
    await expect(knopf(page, "Erneut versuchen")).toBeVisible();
    await page.setViewportSize({ width: 170, height: 700 });
    await expect(knopf(page, "Anmelden")).toBeVisible();
  });
});

test.describe("Knopf: Fehler bei Link und Passwort", () => {
  test("Link anfordern: ohne Antwort erst ins Postfach sehen", async ({ page }) => {
    const antwort = await auth(page, "recover");
    await page.goto("/passwort-vergessen");
    await page.waitForLoadState("networkidle");
    await page.getByLabel("E-Mail").fill("anna@example.com");
    const k = knopf(page, "Link anfordern");
    for (const wie of ["verloren", { status: 504, body: "" }, { status: 200, body: "null" }] as const) {
      await k.click();
      await antwort.antworte(wie);
      await expect(grund(page)).toHaveText("Keine Antwort erhalten. Sieh zuerst in dein Postfach, bevor du einen neuen Link anforderst.");
      await expect(k).toBeEnabled();
      await page.getByLabel("E-Mail").pressSequentially("x");
      await expect(grund(page)).toHaveCount(0);
    }
    await k.click();
    await antwort.antworte({ status: 200, body: "{}" });
    await expect(page.locator(".anmelde-hinweis.erfolg")).toContainText("Wenn zu dieser Adresse");
  });

  test("Passwort speichern: ohne Antwort gilt es vielleicht schon", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    let antwort: { status: number; body: string } | null = null;
    let anzahl = 0;
    await page.route("**/auth/v1/user**", (route) => {
      if (route.request().method() !== "PUT") return route.continue();
      anzahl++;
      return antwort ? route.fulfill({ contentType: "application/json", ...antwort }) : route.abort();
    });
    await page.goto("/passwort-setzen");
    await page.getByLabel("Neues Passwort").fill("Nie-gespeichert-26");
    await page.getByLabel("Noch einmal").fill("Nie-gespeichert-2");
    const k = knopf(page, "Passwort speichern");

    // Was die Seite selbst prüft, bleibt am Feld.
    await k.click();
    await expect(page.locator(".anmelde-hinweis.fehler")).toHaveText("Die beiden Eingaben stimmen nicht überein.");
    await expect(grund(page)).toHaveCount(0);
    await page.getByLabel("Noch einmal").press("6");

    const offen = "Keine Antwort erhalten. Dein neues Passwort gilt vielleicht schon. Melde dich damit an, bevor du es noch einmal festlegst.";
    await k.click();
    await expect(grund(page)).toHaveText(offen);
    for (const [i, body] of ["{}", JSON.stringify({ id: PERSON_ID.admin })].entries()) {
      antwort = { status: 200, body };
      await k.click();
      await expect.poll(() => anzahl).toBe(i + 2);
      await expect(k).toBeEnabled();
      await expect(grund(page), body).toHaveText(offen);
    }
    antwort = { status: 422, body: '{"error_code":"same_password"}' };
    await k.click();
    await expect(grund(page)).toHaveText("Das neue Passwort muss sich vom bisherigen unterscheiden.");
    await expect(k).toBeEnabled();
  });
});

test.describe("Knopf: Erfolg", () => {
  test("Kapsel statt Toast, bis dahin gesperrt; ein neuer Klick beendet sie", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.clara}?teil=stammdaten`);
    await page.waitForLoadState("networkidle");
    let anzahl = 0;
    await page.route("**/admin/mitglieder/**", async (route) => {
      if (route.request().method() === "POST") {
        anzahl++;
        await new Promise((r) => setTimeout(r, 800));
      }
      await route.continue();
    });
    const karte = page.getByRole("region", { name: "Notfallkontakt" });
    const feld = karte.getByLabel("Verhältnis");
    const k = karte.getByRole("button", { name: "Speichern" });
    const breite = await k.evaluate((el: HTMLElement) => el.offsetWidth);
    const gesagt = await ansagen(page);

    await feld.fill(await feld.inputValue() === "Mutter" ? "Vater" : "Mutter");
    await k.click();
    await expect.poll(() => stand(k)).toBe("laedt");
    await expect.poll(() => stand(k), { timeout: 15_000, intervals: [50] }).toBe("erfolg");
    expect(await hatFokus(k)).toBe(true);
    await feld.press("Enter"); // die Kapsel steht noch nicht
    expect(await k.evaluate((el: HTMLElement) => el.offsetWidth)).toBe(breite);
    await expect(k).toBeEnabled();
    expect(await stand(k)).toBe("erfolg");
    expect(anzahl).toBe(1);
    expect(await gesagt()).toEqual(["Wird gespeichert…", "Gespeichert"]);
    await expect(page.locator(".toast-ort .hinweis")).toHaveCount(0);

    // Jetzt nimmt er wieder Klicks an. „Nichts geändert.“ steht wie bisher am Formular.
    await k.click();
    await expect.poll(() => stand(k)).toBe("laedt");
    await expect(karte.locator(".hinweis.fehler")).toHaveText("Nichts geändert.", { timeout: 15_000 });
    await expect.poll(() => stand(k)).toBe("ruhe");
    await expect(k.locator(".knopf-form")).toHaveCount(0);
  });

  test("wer das Gerät dreht, sieht die Bestätigung trotzdem", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 800 });
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/notfall");
    await page.waitForLoadState("networkidle");
    const feld = page.getByLabel("Verhältnis");
    const k = page.getByRole("button", { name: "Speichern" });
    const breite = () => k.evaluate((el: HTMLElement) => el.offsetWidth);
    const vorher = await breite();

    await feld.fill(await feld.inputValue() === "Mutter" ? "Vater" : "Mutter");
    await k.click();
    await expect.poll(() => stand(k), { timeout: 15_000, intervals: [30] }).toBe("erfolg");
    await page.setViewportSize({ width: 800, height: 390 });
    expect(await breite()).not.toBe(vorher);
    await expect(k.locator(".knopf-form > .knopf-ergebnis")).toHaveCSS("opacity", "1");
    await expect(k.locator(".knopf-form > .knopf-ergebnis")).toHaveText("Gespeichert");
    await expect.poll(() => stand(k)).toBe("ruhe");
  });

  test("auch ohne verschachteltes CSS bleibt alles im Knopf", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/notfall");
    await page.waitForLoadState("networkidle");
    // Firefox bis 116, Chrome bis 111 und Safari bis 16.4 überspringen verschachtelte Regeln.
    await page.evaluate(() => {
      const leere = (regeln: CSSRuleList) => {
        for (const r of regeln) {
          if (r instanceof CSSStyleRule) while (r.cssRules.length) r.deleteRule(0);
          else if (r instanceof CSSGroupingRule) leere(r.cssRules);
        }
      };
      for (const s of document.styleSheets) leere(s.cssRules);
    });
    const feld = page.getByLabel("Verhältnis");
    await feld.fill(await feld.inputValue() === "Mutter" ? "Vater" : "Mutter");
    await page.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(page);
  });

  test("blendet React den Knopf aus und wieder ein, bleibt er nicht gesperrt", async ({ page }) => {
    await page.setContent('<main style="--knopf-balken: voll"></main>');
    await page.addScriptTag({ content: await modell() });
    const setze = (teil: object) => page.evaluate((t) => (window as unknown as { setze(t: object): void }).setze(t), teil);
    const klicks = () => page.evaluate(() => (window as unknown as { klicks: number }).klicks);
    const gesagt = await ansagen(page);
    const k = page.getByRole("button", { includeHidden: true });
    const fertig = { laedt: false, erfolg: true };
    for (const [i, ablauf] of [[fertig, { weg: true }], [{ weg: true }, fertig]].entries()) {
      await k.click();
      expect(await stand(k)).toBe("laedt");
      for (const teil of ablauf) await setze(teil);
      await setze({ weg: false });
      await expect.poll(() => stand(k)).toBe("ruhe");
      await expect(k).toBeEnabled();
      expect(await gesagt()).toEqual(Array(i + 1).fill("Gespeichert"));
      expect(await klicks()).toBe(i + 1);
    }
    await k.click();
    expect(await klicks()).toBe(3);
  });
});

/**
 * KnopfInhalt in echtem React mit einem Suspense-Rand darum. In der App selbst blendet
 * heute nichts ein Formular so aus, deshalb das kleine Modell. esbuild kommt mit Vitest.
 */
async function modell(): Promise<string> {
  const aus = (paket: string, ort: string) => createRequire(ort).resolve(paket);
  const { build } = createRequire(aus("vite", aus("vitest", __filename)))("esbuild");
  const web = join(__dirname, "..");
  const { outputFiles } = await build({
    stdin: { resolveDir: web, loader: "tsx", contents: `
      import { Suspense, use, useState } from "react";
      import { flushSync } from "react-dom";
      import { createRoot } from "react-dom/client";
      import { KnopfInhalt } from "@/components/KnopfInhalt";
      const nie = new Promise(() => {});
      function Knopf({ laedt = false, erfolg = false, weg = false }) {
        if (weg) use(nie);
        const klick = () => { window.klicks++; window.setze({ laedt: true, erfolg: false }); };
        return <button disabled={laedt} onClick={klick}><KnopfInhalt laedt={laedt} erfolg={erfolg} ladetext="Wird gespeichert…">Speichern</KnopfInhalt></button>;
      }
      function Seite() {
        const [s, setS] = useState({});
        window.setze = (teil) => flushSync(() => setS((alt) => ({ ...alt, ...teil })));
        return <Suspense fallback="…"><Knopf {...s} /></Suspense>;
      }
      window.klicks = 0;
      createRoot(document.querySelector("main")).render(<Seite />);
    ` },
    alias: { "@": join(web, "src") }, jsx: "automatic", bundle: true, write: false, logLevel: "error",
    define: { "process.env.NODE_ENV": '"production"' },
  });
  return outputFiles[0].text;
}

for (const [name, contextOptions] of [["weniger Bewegung", { reducedMotion: "reduce" }], ["Kontrastmodus", { forcedColors: "active" }]] as const) test.describe(`Knopf: ${name}`, () => {
  test.use({ contextOptions });
  test("kein Kreis, der Balken läuft, der Grund steht sofort", async ({ page, browserName }) => {
    test.skip(browserName === "webkit" && name === "Kontrastmodus", "WebKit kennt ihn nicht");
    await page.addInitScript(() => {
      const w = window as unknown as { klappt: number };
      const animate = Element.prototype.animate;
      w.klappt = 0;
      Element.prototype.animate = function (bilder, zeit) {
        if (this.matches(".grund") && bilder && "height" in bilder) w.klappt++;
        return animate.call(this, bilder, zeit);
      };
    });
    const antwort = await auth(page, "token");
    await loginBereit(page);
    const k = page.locator(".knopf-mit-grund button");
    await k.click();
    await expect(k.locator(".knopf-balken")).toHaveCSS("opacity", "1");
    const lage = () => k.locator(".knopf-balken").evaluate((el) => getComputedStyle(el).translate);
    const vorher = await lage();
    await expect.poll(lage).not.toBe(vorher);
    await antwort.antworte("verloren");
    await expect(grund(page)).toHaveText(KEINE_VERBINDUNG);
    await expect(k.locator(".knopf-ergebnis")).toHaveCount(0);
    expect(await page.evaluate(() => (window as unknown as { klappt: number }).klappt)).toBe(0);
    await expect(knopf(page, "Erneut versuchen")).toBeEnabled();
  });
});
