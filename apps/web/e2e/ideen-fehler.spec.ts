import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Ideen & Fehler im Web (TCM-101): Vorschlagen, Abstimmen, Fehler melden,
 * die Tabelle der Verwaltung und wer sie sehen darf, dazu das Aussehen
 * (web.md, Abschnitt 7).
 *
 * Höchstens 5 Meldungen je Person in 24 Stunden zählt die Datenbank auch
 * für Entferntes. Deshalb räumt der Test seine Einträge (Titel mit „E2E “)
 * vorher und nachher hart aus dem lokalen Stack.
 */

const STEMPEL = Date.now();
const FREMDE_IDEE = `E2E Idee von Bernd ${STEMPEL}`;
const FREMDER_FEHLER = `E2E Fehler von Bernd ${STEMPEL}`;

function aufraeumen() {
  sqlLokal("delete from public.rueckmeldungen where titel like 'E2E %';", "Ideen und Fehler der E2E wegräumen");
}

/** Die Karte einer Idee in der Liste. */
function karte(page: Page, titel: string) {
  return page.locator(".idee-karte").filter({ has: page.getByRole("heading", { name: titel, exact: true }) });
}

/** Die Antwort der nächsten Server Action; die Kapsel zeigt die Stimme schon vorher. */
function stimmeGespeichert(page: Page) {
  return page.waitForResponse((r) => r.request().method() === "POST" && !!r.request().headers()["next-action"]);
}

test.describe("Ideen & Fehler", () => {
  test.beforeAll(async () => {
    aufraeumen();
    const bernd = await alsKonto(NUTZER.bernd);
    for (const [art, titel] of [["idee", FREMDE_IDEE], ["fehler", FREMDER_FEHLER]] as const) {
      const { error } = await bernd.rpc("rueckmeldung_anlegen", { p_art: art, p_titel: titel, p_plattform: "android", p_version: "9.9.9" });
      if (error) throw error;
    }
  });

  test.afterAll(() => aufraeumen());

  test("viele Ideen lassen sich nach Titel und Beschreibung durchsuchen", async ({ page }) => {
    sqlLokal(`insert into public.rueckmeldungen (art, titel, beschreibung)
      select 'idee', 'E2E Suchtest ' || n, 'Treffer-' || n from generate_series(1, 10) n`, "Suchideen anlegen");
    try {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto/ideen");
      const suche = page.getByRole("searchbox", { name: "Ideen suchen" });
      await suche.fill(" treffer-7 ");
      await expect(page.locator(".idee-karte")).toHaveCount(1);
      await suche.fill("suchtest 8");
      await expect(karte(page, "E2E Suchtest 8")).toBeVisible();
      await suche.fill("kein-suchtreffer");
      await expect(page.getByText("Keine passende Idee gefunden.")).toBeVisible();
    } finally {
      sqlLokal("delete from public.rueckmeldungen where titel like 'E2E Suchtest %'", "Suchideen entfernen");
    }
  });

  test("Mitglied schlägt eine Idee vor und hat sofort die eigene Stimme", async ({ page }) => {
    const titel = `E2E Idee von Anna ${STEMPEL}`;
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await page.getByRole("navigation", { name: "App" }).getByRole("link", { name: "Ideen" }).click();
    await expect(page).toHaveURL(/\/konto\/ideen$/);
    await expect(page.getByRole("heading", { level: 1, name: "Ideen" })).toBeVisible();

    await expect(page.getByText(/Nur die Verwaltung sieht deinen Namen/)).toBeVisible();
    await page.getByRole("button", { name: "Idee vorschlagen" }).click();
    const blatt = page.getByRole("dialog", { name: "Idee vorschlagen" });
    await expect(blatt.getByRole("button", { name: "Idee", exact: true })).toHaveAttribute("aria-pressed", "true");
    await expect(blatt.getByText("Ideen sehen alle Mitglieder, ohne deinen Namen. Fehler sieht nur der Vorstand.")).toBeVisible();
    await blatt.getByLabel("Titel").fill(titel);
    await blatt.getByLabel(/Beschreibung/).fill("Zeile eins.\nZeile zwei.");
    await blatt.getByRole("button", { name: "Idee senden" }).click();

    await expect(page.getByText("Danke, deine Idee steht jetzt in der Liste.")).toBeVisible();
    await expect(blatt).toBeHidden();
    const k = karte(page, titel);
    await expect(k).toBeVisible();
    await expect(k.getByText("Zeile zwei.")).toBeVisible();
    await expect(k.getByText("Deine Idee")).toBeVisible();
    const herz = k.getByRole("button", { name: /^Herz für/ });
    await expect(herz).toHaveAttribute("aria-pressed", "true");
    await expect(herz).toHaveAccessibleName(`Herz für „${titel}“, 1 Herz`);
  });

  test("Stimme geben und zurücknehmen ändert Zahl und aria-pressed", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen?sortierung=neu");
    await expect(page.getByRole("link", { name: "Neu" })).toHaveAttribute("aria-current", "page");
    const k = karte(page, FREMDE_IDEE);
    // Fremde Idee: Datum statt Marke
    await expect(k.getByText("Deine Idee")).toHaveCount(0);
    await expect(k.locator("time")).toHaveText(/^\d{2}\.\d{2}\.\d{4}$/);
    const herz = k.getByRole("button", { name: /^Herz für/ });
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    await expect(herz).toHaveAccessibleName(`Herz für „${FREMDE_IDEE}“, 1 Herz`);

    let antwort = stimmeGespeichert(page);
    await herz.click();
    await expect(herz).toHaveAttribute("aria-pressed", "true");
    await expect(herz).toHaveAccessibleName(`Herz für „${FREMDE_IDEE}“, 2 Herzen`);
    // Steht auch nach dem Neuladen
    await antwort;
    await page.reload();
    await expect(herz).toHaveAttribute("aria-pressed", "true");
    await expect(herz).toHaveText("2");

    antwort = stimmeGespeichert(page);
    await herz.click();
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    await expect(herz).toHaveAccessibleName(`Herz für „${FREMDE_IDEE}“, 1 Herz`);
    await antwort;
    await page.reload();
    await expect(herz).toHaveAttribute("aria-pressed", "false");
  });

  test("am Telefon öffnet sich Fehler melden auch nach dem Scrollen am unteren Bildschirmrand", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    const melden = page.getByRole("navigation", { name: "App" }).getByRole("button", { name: "Fehler melden" });
    await expect(melden).toBeVisible();
    await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
    await melden.click();
    const blatt = page.getByRole("dialog", { name: "Fehler melden" });
    await expect(blatt).toBeVisible();
    expect(await page.evaluate(() => window.scrollY)).toBeGreaterThan(0);
    // Nach dem Einfahren muss das Blatt ohne weiteres Scrollen erreichbar sein.
    await expect.poll(() => blatt.evaluate((el) => Math.round(el.getBoundingClientRect().bottom))).toBe(844);
    const schliessen = blatt.getByRole("button", { name: "Schließen" });
    await expect(schliessen).toBeInViewport({ ratio: 1 });
    await expect(blatt.getByLabel("Titel")).toBeInViewport({ ratio: 1 });
    await expect(blatt.getByLabel(/Beschreibung/)).toBeInViewport({ ratio: 1 });
    await schliessen.click();
    await expect(blatt).toBeHidden();
  });

  test("ein gemeldeter Fehler steht nicht in der Liste", async ({ page }) => {
    const titel = `E2E Fehler von Anna ${STEMPEL}`;
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    await page.getByRole("navigation", { name: "App" }).getByRole("button", { name: "Fehler melden" }).click();
    const blatt = page.getByRole("dialog", { name: "Fehler melden" });
    await expect(blatt.getByRole("button", { name: "Fehler", exact: true })).toHaveAttribute("aria-pressed", "true");
    await blatt.getByLabel("Titel").fill(titel);
    await blatt.getByRole("button", { name: "Fehler senden" }).click();
    await expect(page.getByText("Danke, dein Fehler ist beim Vorstand angekommen.")).toBeVisible();

    await page.goto("/konto/ideen?sortierung=neu");
    await expect(karte(page, FREMDE_IDEE)).toBeVisible();
    await expect(page.getByText(titel)).toHaveCount(0);
    await expect(page.getByText(FREMDER_FEHLER)).toHaveCount(0);
  });

  test("das Segment im Blatt wechselt Titel und Knopf, zu kurze Titel lehnt es ab", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen");
    await page.getByRole("button", { name: "Idee vorschlagen" }).click();
    // Die Platzhalter folgen der Art und lauten wie in iOS und Android.
    const idee = page.getByRole("dialog", { name: "Idee vorschlagen" });
    await expect(idee.getByLabel("Titel")).toHaveAttribute("placeholder", "Kurz, worum es geht");
    await expect(idee.getByLabel(/Beschreibung/)).toHaveAttribute("placeholder", "Was wünschst du dir, und wobei würde es dir helfen?");
    await page.getByRole("dialog").getByRole("button", { name: "Fehler", exact: true }).click();
    const blatt = page.getByRole("dialog", { name: "Fehler melden" });
    await expect(blatt.getByRole("button", { name: "Fehler senden" })).toBeVisible();
    await expect(blatt.getByLabel("Titel")).toHaveAttribute("placeholder", "Kurz, was nicht geht");
    await expect(blatt.getByLabel(/Beschreibung/)).toHaveAttribute("placeholder", "Was hast du gemacht, und was ist passiert?");
    // „(freiwillig)“ steht hinter der Bezeichnung, nicht in einer eigenen Zeile darunter.
    expect(await blatt.locator(".freiwillig").evaluate((el) => getComputedStyle(el).display)).toBe("inline");
    // Am Browser vorbei, damit der Satz aus dem Formular kommt
    await blatt.getByLabel("Titel").evaluate((el) => el.removeAttribute("minlength"));
    await blatt.getByLabel("Titel").fill("ab");
    await blatt.getByRole("button", { name: "Fehler senden" }).click();
    await expect(blatt.getByText("Der Titel braucht mindestens 3 Zeichen.")).toBeVisible();
    // Abgelehnt heißt nicht verloren: die Eingabe steht noch da.
    await expect(blatt.getByLabel("Titel")).toHaveValue("ab");
  });

  test("lehnt die Datenbank die Stimme ab, springt die Kapsel zurück und der Satz steht im Toast", async ({ page }) => {
    const titel = `E2E Idee zum Entfernen ${STEMPEL}`;
    const bernd = await alsKonto(NUTZER.bernd);
    const { data: id, error } = await bernd.rpc("rueckmeldung_anlegen", { p_art: "idee", p_titel: titel });
    if (error) throw error;
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen?sortierung=neu");
    const herz = karte(page, titel).getByRole("button", { name: /^Herz für/ });
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    // Während die Seite offen ist, entfernt die Verwaltung die Idee.
    sqlLokal(`update public.rueckmeldungen set entfernt_am = now() where id = '${id}';`, "Idee entfernen");
    await herz.click();
    await expect(page.getByText("Diese Idee gibt es nicht.")).toBeVisible();
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    await expect(herz).toHaveText("1");
  });

  test("zwei schnelle Tipps: die Kapsel landet auf dem Stand der Datenbank", async ({ page }) => {
    const titel = `E2E Idee Doppeltipp ${STEMPEL}`;
    const bernd = await alsKonto(NUTZER.bernd);
    const { data: id, error } = await bernd.rpc("rueckmeldung_anlegen", { p_art: "idee", p_titel: titel });
    if (error) throw error;
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen?sortierung=neu");
    const herz = karte(page, titel).getByRole("button", { name: /^Herz für/ });
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    // Beide Stimmen lehnt die Datenbank ab; die Antworten kommen erst nach
    // dem zweiten Tipp, wie bei einem langsamen Netz.
    sqlLokal(`update public.rueckmeldungen set entfernt_am = now() where id = '${id}';`, "Idee entfernen");
    let gesendet = 0;
    await page.route("**/konto/ideen**", async (route) => {
      if (route.request().method() !== "POST" || !route.request().headers()["next-action"]) return route.continue();
      gesendet += 1;
      await new Promise((r) => setTimeout(r, 1000));
      await route.continue();
    });
    await herz.click();
    await herz.click();
    await expect(page.getByText("Diese Idee gibt es nicht.")).toBeVisible();
    // Die Datenbank hat keine Stimme, also auch die Kapsel nicht.
    await expect(herz).toHaveAttribute("aria-pressed", "false");
    await expect(herz).toHaveText("1");
    // Solange die Antwort aussteht, fällt ein weiterer Tipp weg (wie in den Apps).
    expect(gesendet).toBe(1);
  });

  test("ohne Verbindung springt die Kapsel zurück und der Toast sagt es", async ({ page }) => {
    const fehler: string[] = [];
    page.on("pageerror", (e) => fehler.push(e.message));
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen?sortierung=neu");
    const herz = karte(page, FREMDE_IDEE).getByRole("button", { name: /^Herz für/ });
    const vorher = await herz.getAttribute("aria-pressed");
    const zahl = await herz.textContent();
    await page.route("**/konto/ideen**", (route) =>
      route.request().method() === "POST" && route.request().headers()["next-action"] ? route.abort("internetdisconnected") : route.continue(),
    );
    await herz.click();
    await expect(page.getByText("Das hat nicht geklappt. Bitte versuch es noch einmal.")).toBeVisible();
    await expect(herz).toHaveAttribute("aria-pressed", vorher ?? "false");
    await expect(herz).toHaveText(zahl ?? "");
    expect(fehler).toEqual([]);
  });

  test("Enter während des Sendens schickt das Blatt nur einmal ab", async ({ page }) => {
    const titel = `E2E Idee Enter ${STEMPEL}`;
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen");
    let gesendet = 0;
    await page.route("**/konto/ideen**", async (route) => {
      if (route.request().method() !== "POST" || !route.request().headers()["next-action"]) return route.continue();
      gesendet += 1;
      await new Promise((r) => setTimeout(r, 1000));
      await route.continue();
    });
    await page.getByRole("button", { name: "Idee vorschlagen" }).click();
    const feld = page.getByRole("dialog", { name: "Idee vorschlagen" }).getByLabel("Titel");
    await feld.fill(titel);
    await feld.press("Enter");
    await feld.press("Enter");
    await feld.press("Enter");
    await expect(page.getByText("Danke, deine Idee steht jetzt in der Liste.")).toBeVisible();
    expect(gesendet).toBe(1);
    expect(sqlWert(`select count(*) from public.rueckmeldungen where titel = '${titel}';`, "Ideen zählen")).toBe("1");
  });

  test("Escape mit Eingaben fragt nach, ohne Eingaben schließt das Blatt sofort", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen");
    await page.getByRole("button", { name: "Idee vorschlagen" }).click();
    const blatt = page.getByRole("dialog", { name: "Idee vorschlagen" });
    await expect(blatt).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(blatt).toBeHidden();

    await page.getByRole("button", { name: "Idee vorschlagen" }).click();
    await blatt.getByLabel("Titel").fill("Halb getippt");
    await page.keyboard.press("Escape");
    const frage = page.getByRole("dialog", { name: "Eingaben verwerfen?" });
    await expect(frage).toBeVisible();
    await frage.getByRole("button", { name: "Weiter bearbeiten" }).click();
    await expect(blatt.getByLabel("Titel")).toHaveValue("Halb getippt");
    await page.keyboard.press("Escape");
    await frage.getByRole("button", { name: "Verwerfen" }).click();
    await expect(blatt).toBeHidden();
  });

  test("ohne Ideen steht der Leerzustand mit der Handlung", async ({ page }) => {
    // Alle Ideen kurz ausblenden und danach genau diese wieder zeigen.
    const ids = sqlWert(
      "with e as (update public.rueckmeldungen set entfernt_am = now() where art = 'idee' and entfernt_am is null returning id) select coalesce(string_agg(id::text, ','), '') from e;",
      "Ideen ausblenden",
    );
    try {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto/ideen");
      const leer = page.locator(".leerzustand");
      await expect(leer).toContainText("Noch hat niemand eine Idee vorgeschlagen.");
      await expect(page.getByRole("button", { name: "Idee vorschlagen" })).toHaveCount(1);
      await leer.getByRole("button", { name: "Idee vorschlagen" }).click();
      await expect(page.getByRole("dialog", { name: "Idee vorschlagen" })).toBeVisible();
    } finally {
      if (ids) {
        const liste = ids.split(",").map((i) => `'${i}'`).join(",");
        sqlLokal(`update public.rueckmeldungen set entfernt_am = null, entfernt_von = null where id in (${liste});`, "Ideen wieder zeigen");
      }
    }
  });

  test("am Telefon steht der Hauptknopf unter der Liste, das Segment über die ganze Breite", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen");
    const liste = (await page.locator(".ideen-liste").boundingBox())!;
    const knopf = (await page.getByRole("button", { name: "Idee vorschlagen" }).boundingBox())!;
    const segment = (await page.locator(".ideen-sortierung").boundingBox())!;
    expect(knopf.y).toBeGreaterThan(liste.y + liste.height - 1);
    expect(segment.width).toBeGreaterThan(330);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
  });

  test("auf der Seite einer Familienperson gibt es die Gruppe App nicht", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto("/konto");
    await expect(page.getByRole("navigation", { name: "App" })).toBeVisible();
    // Familie folgt direkt dem Profil, App steht vor Rechtliches.
    const koepfe = await page.locator(".konto-spalten .gruppen-kopf").allTextContents();
    expect(koepfe.indexOf("App")).toBeGreaterThan(koepfe.indexOf("Persönlich"));
    expect(koepfe[0]).toBe("Familie");
    expect(koepfe.indexOf("App")).toBe(koepfe.indexOf("Rechtliches") - 1);
    await page.goto(`/konto/familie/${PERSON_ID.kind}`);
    await expect(page.getByText("Konto von Kai").first()).toBeVisible();
    await expect(page.getByRole("navigation", { name: "App" })).toHaveCount(0);
  });

  test("Vorstand sieht Ideen und Fehler mit Namen und entfernt einen Eintrag", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/protokoll");
    await page.getByRole("navigation", { name: "Einstellungen" }).getByRole("link", { name: "Ideen & Fehler" }).click();
    await expect(page).toHaveURL(/\/admin\/einstellungen\/ideen-fehler$/);
    await expect(page.getByRole("heading", { level: 1, name: "Ideen & Fehler" })).toBeVisible();

    const tabelle = page.getByRole("table", { name: "Ideen und Fehler" });
    const idee = tabelle.getByRole("row").filter({ hasText: FREMDE_IDEE });
    const fehler = tabelle.getByRole("row").filter({ hasText: FREMDER_FEHLER });
    await expect(idee).toContainText("Bernd");
    await expect(idee).toContainText("Android 9.9.9");
    await expect(idee.locator(".statusmarke.blau")).toHaveText("Idee");
    await expect(fehler.locator(".statusmarke.grau")).toHaveText("Fehler");
    await expect(fehler.locator(".stimmen")).toHaveCount(0);
    // Am Schreibtisch passt die Tabelle samt „Entfernen“ ohne seitliches Wischen.
    const rahmen = page.locator(".rueckmeldungen-tabelle");
    expect(await rahmen.evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(1);

    await page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Fehler/ }).click();
    await expect(page).toHaveURL(/art=fehler/);
    await expect(fehler).toBeVisible();
    await expect(idee).toHaveCount(0);

    await fehler.getByRole("button", { name: `„${FREMDER_FEHLER}“ entfernen` }).click();
    const frage = page.getByRole("dialog", { name: "Fehler entfernen" });
    await frage.getByRole("button", { name: "Entfernen" }).click();
    await expect(page.getByText(`„${FREMDER_FEHLER}“ ist entfernt.`)).toBeVisible();
    await expect(fehler).toHaveCount(0);
  });

  test("App Admin sieht die Seite auch", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/ideen-fehler");
    await expect(page.getByRole("table", { name: "Ideen und Fehler" })).toContainText(FREMDE_IDEE);
  });

  for (const wer of ["mitglied", "platzwart"] as const) {
    test(`${wer === "mitglied" ? "ein Mitglied" : "der Platzwart"} kommt nicht auf die Seite der Verwaltung`, async ({ page }) => {
      await anmelden(page, NUTZER[wer]);
      await page.goto("/admin/einstellungen/ideen-fehler");
      await expect(page.getByText("Dieser Bereich der Verwaltung ist dem Vorstand und den App Admins vorbehalten.")).toBeVisible();
      await expect(page.getByRole("table", { name: "Ideen und Fehler" })).toHaveCount(0);
    });
  }

  test("Aussehen: Titel, Karte, Herz-Kapsel und Marke", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen");
    const stil = (sel: string, eig: string) => page.locator(sel).first().evaluate((el, e) => getComputedStyle(el).getPropertyValue(e), eig);

    expect(await stil("h1.pagetitle", "font-family")).toContain("Space Grotesk");
    expect(await stil(".idee-karte", "border-top-style")).toBe("solid");
    expect(await stil(".idee-karte", "box-shadow")).toBe("none");
    expect(await stil(".idee-karte h2", "font-family")).toContain("Space Grotesk");
    // Gelb heißt „deins“
    expect(await stil(".idee-fuss .statusmarke.gelb", "border-left-color")).toBe("rgb(255, 210, 31)");

    const aus = page.locator(".herz-kapsel[aria-pressed=false]").first();
    const an = page.locator(".herz-kapsel[aria-pressed=true]").first();
    for (const k of [aus, an]) {
      const box = await k.boundingBox();
      expect(box!.height).toBeGreaterThanOrEqual(44);
      expect(box!.width).toBeGreaterThanOrEqual(44);
    }
    expect(await aus.evaluate((el) => getComputedStyle(el).backgroundColor)).toBe("rgb(241, 245, 249)");
    // Abgestimmt: blau, nie rot
    expect(await an.evaluate((el) => getComputedStyle(el).backgroundColor)).toBe("rgb(232, 241, 248)");
    expect(await an.locator(".herz").evaluate((el) => getComputedStyle(el).color)).toBe("rgb(20, 102, 168)");
    expect(await an.locator(".herz path").getAttribute("fill")).toBe("currentColor");
    expect(await aus.locator(".herz path").getAttribute("fill")).toBe("none");

    // Am Schreibtisch höchstens 720 breit
    const liste = await page.locator(".ideen-liste").boundingBox();
    expect(liste!.width).toBeLessThanOrEqual(720);
  });

  test("Bewegung reduzieren schaltet das Springen des Herzens ab", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/ideen?sortierung=neu");
    const herz = karte(page, FREMDE_IDEE).getByRole("button", { name: /^Herz für/ });
    const vorher = await herz.getAttribute("aria-pressed");
    // Erst nach der Antwort zurück: Solange die Stimme unterwegs ist, fällt ein Tipp weg.
    const antwort = stimmeGespeichert(page);
    await herz.click();
    await expect(herz).toHaveAttribute("aria-pressed", vorher === "true" ? "false" : "true");
    expect(await herz.locator(".herz").evaluate((el) => getComputedStyle(el).animationName)).toBe("none");
    await antwort;
    // Zurück auf den alten Stand
    await herz.click();
    await expect(herz).toHaveAttribute("aria-pressed", vorher ?? "false");
  });
});
