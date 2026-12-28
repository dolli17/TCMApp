import { expect, test, type Locator, type Page } from "@playwright/test";
import { KUENDIGUNG_TEXT as K } from "@tcm/core";
import { aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, platzId, seiteHalten, tagIn } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Geht nach dem Speichern das Blatt zu oder weicht der Knopf, zeigt er vorher den Haken (docs/design/bewegung.md,
 * Abschnitt 3, „Erfolg, und danach geht es weiter“).
 */

type Fenster = Window & { gesagt: string[] };

/** Schreibt mit, was angesagt wird, je Text einmal am Stück. */
async function ansagen(page: Page) {
  await page.evaluate(() => {
    const w = window as unknown as Fenster;
    w.gesagt = [];
    new MutationObserver((l) => {
      for (const m of l) if ((m.target as Element).matches?.("[data-ansage], .toast-ort") && m.addedNodes.length) w.gesagt.push(m.target.textContent!);
    }).observe(document.body, { childList: true, subtree: true });
  });
  return () => page.evaluate(() => (window as unknown as Fenster).gesagt);
}

const toast = (page: Page) => page.locator(".toast-ort .hinweis");
const blatt = (page: Page, name: string) => page.getByRole("dialog", { name, exact: true });
const speichern = (d: Locator) => d.getByRole("button", { name: "Änderungen speichern", exact: true });
/** Ohne die Bewegung beim Drücken. */
const lage = (k: Locator) => k.evaluate((el: HTMLElement) => [el.offsetLeft, el.offsetTop, el.offsetWidth, el.offsetHeight]);

async function platzOeffnen(page: Page, name: string) {
  await page.getByRole("button", { name: `${name} bearbeiten`, exact: true }).click();
  await expect(blatt(page, name)).toBeVisible();
  return blatt(page, name);
}

test.describe("Knopf: Haken, dann schließt das Blatt", () => {
  // Die Tests ändern ihn. Bricht einer ab, fehlte Platz 8 sonst allen anderen.
  test.afterEach(() => sqlLokal(`update public.plaetze set name = 'Platz 8', zusatz = 'Sandplatz' where id = '${platzId(8)}'`, "Platz 8 zurücksetzen"));

  test("bis dahin ändert sich nichts, und es gibt genau eine Rückmeldung", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page), gesagt = await ansagen(page);

    const d = await platzOeffnen(page, "Platz 8");
    await d.getByLabel("Name", { exact: true }).fill("Platz 8 umbenannt");
    const k = speichern(d);
    await k.click();
    await expect(k.locator(".knopf-balken")).toHaveCSS("opacity", "1");
    const vorher = await lage(k);
    await k.dblclick({ force: true });
    await page.keyboard.press("Enter");
    await aktion.antworte();
    await haken.steht();

    // Die Seite ist schon neu geladen. Titel, Knopf, sein Platz und die Eingabe bleiben trotzdem stehen.
    await expect(page.locator(".schalter-knopf").first()).toBeEnabled();
    await expect(blatt(page, "Platz 8")).toBeVisible();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    expect(await lage(k)).toEqual(vorher);
    await k.dblclick({ force: true });
    await page.keyboard.press("Enter");
    await d.getByLabel("Name", { exact: true }).click({ force: true });
    await page.keyboard.type("x");
    await expect(d.getByLabel("Name", { exact: true })).toHaveValue("Platz 8 umbenannt");
    await expect(k).toHaveAttribute("aria-disabled", "true");
    await expect(k).toBeFocused();
    await expect(toast(page)).toHaveCount(0);

    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Platz 8 umbenannt bearbeiten" })).toBeVisible();
    await expect.poll(gesagt).toEqual(["Wird gespeichert…", "Platz gespeichert."]);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);

    // Zurück zum alten Namen. Escape geht sofort und ohne Rückfrage, und der Wechsel trifft kein anderes Blatt.
    const e = await platzOeffnen(page, "Platz 8 umbenannt");
    await e.getByLabel("Name", { exact: true }).fill("Platz 8");
    await speichern(e).click();
    await aktion.antworte();
    await haken.steht();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Platz gespeichert.");
    await platzOeffnen(page, "Platz 8");
    await haken.weiter();
    await expect(blatt(page, "Platz 8")).toBeVisible();
    await expect(toast(page)).toHaveCount(1);
  });

  test("eine späte Antwort schließt kein anderes Blatt, eine verlorene lässt alles stehen", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page);

    await speichern(await platzOeffnen(page, "Platz 7")).click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await page.getByRole("button", { name: "Doppel bearbeiten", exact: true }).click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText("Platz gespeichert.");
    await expect(blatt(page, "„Doppel“ bearbeiten")).toBeVisible();
    await expect(blatt(page, "„Doppel“ bearbeiten").getByRole("button", { name: "Speichern" })).not.toHaveAttribute("data-stand", /./);
    await page.keyboard.press("Escape");

    const d = await platzOeffnen(page, "Platz 6");
    await d.getByLabel("Zusatz").fill("ZZTest");
    await speichern(d).click();
    await aktion.verliere();
    await expect(d.locator(".hinweis.fehler")).toContainText("Es kam keine Antwort.");
    await expect(d.getByLabel("Zusatz")).toHaveValue("ZZTest");
    await expect(speichern(d)).toBeEnabled();
    // Nicht gespeichert, also fragt Escape weiter nach.
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog", { name: "Eingaben verwerfen?" })).toBeVisible();
    await page.getByRole("button", { name: "Weiter bearbeiten" }).click();

    await d.getByLabel("Zusatz").fill("Sandplatz");
    await speichern(d).click();
    await aktion.antworte();
    await haken.steht();
    await expect(d.locator(".hinweis:visible")).toHaveCount(0);
    await haken.weiter();
    await expect(d).toHaveCount(0);
  });

  test("ab dem Abschicken ändert sich im Blatt nichts mehr, nach einem Fehler geht es weiter", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page);
    await page.getByRole("button", { name: "Doppel bearbeiten", exact: true }).click();
    const d = blatt(page, "„Doppel“ bearbeiten"), k = d.getByRole("button", { name: "Speichern" });
    const name = d.getByLabel("Name"), dauer = d.getByLabel("Dauer in Minuten"), art = d.getByLabel("Wofür"), zaehlt = d.getByLabel("Zählt auf das Buchungskontingent");
    const stand = async () => [await name.inputValue(), await dauer.inputValue(), await art.inputValue(), await zaehlt.isChecked()];
    /** Klicken, tippen, wählen. Das letzte „z“ kommt wie von der Tastatur am Telefon: Es lässt sich nicht vorher anhalten. */
    const aendern = async () => {
      await name.click({ force: true });
      await name.focus();
      await page.keyboard.press("End");
      await page.keyboard.type("x");
      await page.keyboard.insertText("y");
      await name.evaluate(() => document.execCommand("insertText", false, "z"));
      await dauer.focus();
      await page.keyboard.press("ArrowUp");
      await zaehlt.click({ force: true });
      await zaehlt.focus();
      await page.keyboard.press("Space");
      await art.selectOption("sperrung");
    };
    await name.fill("Doppel ");
    await zaehlt.setChecked(true);
    await dauer.fill("75");
    const gesendet = await stand();
    await k.click();
    await aktion.unterwegs();
    await aendern();
    expect(await stand()).toEqual(gesendet);
    await expect(name).toBeEnabled(); // nichts wird grau

    await aktion.verliere();
    await expect(d.locator(".hinweis.fehler")).toContainText("Es kam keine Antwort.");
    expect(await stand()).toEqual(gesendet);
    await aendern();
    await expect(name).toHaveValue("Doppel xyz");
    await expect(art).toHaveValue("sperrung");

    // Abgeschickt ist nicht verloren: Escape fragt nicht. Das Ergebnis sagt dann der Toast.
    await k.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await aktion.verliere();
    await expect(toast(page)).toContainText("Es kam keine Antwort.");
  });

  test("bis die neuen Werte da sind, geht das Blatt nicht wieder auf: Sonst überschriebe das nächste Speichern sie", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const aktion = await aktionenHalten(page);
    const stift = page.getByRole("button", { name: "Platz 8 bearbeiten", exact: true });
    const d = await platzOeffnen(page, "Platz 8");
    await d.getByLabel("Zusatz").fill("Halle");
    await speichern(d).click();
    await aktion.unterwegs();
    await d.getByRole("button", { name: "Schließen" }).click();
    await expect(stift).toBeFocused();
    await stift.click({ force: true });
    await expect(page.getByRole("dialog")).toHaveCount(0);

    /** Was in der Zeile steht, sobald sich der Stift wieder drücken lässt. */
    const danach = await stift.evaluateHandle((k) => ({ zeile: new Promise<string>((f) => {
      new MutationObserver(() => { if (!k.matches(":disabled, [aria-disabled=true]")) f(k.closest("li")!.innerText); }).observe(k, { attributes: true });
    }) }));
    await aktion.antworte();
    expect(await danach.evaluate((d) => d.zeile)).toContain("Halle");
    await expect(stift).toBeFocused();

    await speichern(await platzOeffnen(page, "Platz 8")).click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await aktion.verliere();
    await expect(toast(page)).toContainText("Es kam keine Antwort.");

    await platzOeffnen(page, "Platz 8");
    await d.getByLabel("Name", { exact: true }).fill("Platz 8 neu");
    await speichern(d).click();
    await aktion.antworte();
    await expect(d).toHaveCount(0);
    await expect(page.locator(".hinweis.fehler")).toHaveCount(0); // vom vorigen Versuch
    expect(sqlWert(`select name || ', ' || zusatz from public.plaetze where id = '${platzId(8)}'`, "Platz 8 lesen")).toBe("Platz 8 neu, Halle");
  });

  for (const [wie, medien] of [["weniger Bewegung", { reducedMotion: "reduce" }], ["Kontrastmodus", { forcedColors: "active" }]] as const) {
    test(`${wie}: derselbe Ablauf`, async ({ page }) => {
      await page.emulateMedia(medien);
      const haken = await hakenHalten(page);
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/einstellungen/buchen");
      const d = await platzOeffnen(page, "Platz 7");
      await speichern(d).click();
      await haken.steht();
      // Kein Verwandeln, aber am Ende derselbe Kreis.
      await expect.poll(() => speichern(d).locator(".knopf-form", { has: page.locator(".knopf-ergebnis") })
        .evaluate((el: HTMLElement) => el.offsetWidth - el.offsetHeight)).toBe(0);
      await expect(d).toBeVisible();
      await haken.weiter();
      await expect(d).toHaveCount(0);
      await expect(toast(page)).toHaveCount(0);
    });
  }
});

/** Jedes Blatt, das sich nach dem Speichern schließt, und was es dazu braucht. */
const BLAETTER: { konto: string; pfad: string; auf: string; ab: string; ausfuellen?: (d: Locator) => Promise<unknown> }[] = [
  { konto: NUTZER.vorstand, pfad: "/admin/einstellungen/buchen", auf: "Platz 7 bearbeiten", ab: "Änderungen speichern" },
  { konto: NUTZER.vorstand, pfad: "/admin/einstellungen/buchen", auf: "Doppel bearbeiten", ab: "Speichern" },
  { konto: NUTZER.vorstand, pfad: "/admin/einstellungen/theke", auf: "Theke Clubheim", ab: "Änderungen speichern" },
  { konto: NUTZER.vorstand, pfad: "/admin/plaetze?ansicht=serien", auf: "Jugendtraining, ", ab: "Änderung speichern" },
  { konto: NUTZER.vorstand, pfad: `/admin/mitglieder/${PERSON_ID.clara}?teil=zugang`, auf: "Zugang sperren", ab: "Wirklich sperren" },
  {
    konto: NUTZER.vorstand, pfad: `/admin/mitglieder/${PERSON_ID.widerruf}?teil=austritt`, auf: "Konto löschen …", ab: "Endgültig löschen",
    ausfuellen: (d) => d.getByLabel(/Nachnamen tippen/).fill("Widerruf"),
  },
  {
    konto: NUTZER.vorstand, pfad: `/admin/mitglieder/${PERSON_ID.ausgetreten}`, auf: "Wieder aufnehmen", ab: "Wieder aufnehmen",
    ausfuellen: (d) => d.getByLabel("Beitragsart").selectOption({ index: 1 }),
  },
  {
    konto: NUTZER.vorstand, pfad: `/admin/mitglieder/${PERSON_ID.widerruf}?teil=beitraege`, auf: "Beitragsgemeinschaft bilden", ab: "Beitragsgemeinschaft bilden",
    ausfuellen: async (d) => {
      await d.getByLabel("Partner").fill((await d.locator("datalist option").first().getAttribute("value"))!);
      await d.getByLabel("Beitragsart").selectOption({ index: 1 });
    },
  },
  { konto: NUTZER.mitglied, pfad: "/konto/loeschen", auf: K.absenden, ab: K.bestaetigen },
  { konto: NUTZER.mitglied, pfad: "/konto", auf: "Fehler melden", ab: "Fehler senden", ausfuellen: (d) => d.getByLabel("Titel").fill("E2E Sperre") },
  {
    konto: NUTZER.clara, pfad: "/konto/bank", auf: "Mandat hinzufügen", ab: "Mandat hinzufügen",
    ausfuellen: async (d) => {
      await d.getByLabel("IBAN").fill("DE89 3704 0044 0532 0130 00");
      await d.getByLabel("Kontoinhaber").fill("Clara Cross");
      await d.getByRole("checkbox").check();
    },
  },
];

test.describe("Knopf: Solange die Antwort aussteht, geht dasselbe Blatt nicht noch einmal auf", () => {
  for (const { konto, pfad, auf, ab, ausfuellen } of BLAETTER) {
    test(`${auf} (${pfad.split("?")[0]!.replace(/[0-9a-f-]{36}/, "…")})`, async ({ page }) => {
      await anmelden(page, konto);
      await page.goto(pfad);
      const aktion = await aktionenHalten(page);
      const ausloeser = page.getByRole("button", { name: auf }).first(), d = page.getByRole("dialog");
      await ausloeser.click();
      await ausfuellen?.(d);
      await d.getByRole("button", { name: ab, exact: true }).click();
      await aktion.unterwegs();
      // „Abbrechen“ in der Rückfrage sähe aus, als ließe sich das Abgeschickte noch stoppen.
      const abbrechen = d.getByRole("button", { name: "Abbrechen", exact: true }), rueckfrage = (await abbrechen.count()) > 0;
      if (rueckfrage) {
        await expect(abbrechen).toBeDisabled();
        await abbrechen.press("Enter");
        await abbrechen.click({ force: true });
      }
      await expect(d).toHaveCount(1);
      await page.keyboard.press("Escape");
      await expect(d).toHaveCount(0);
      if (!rueckfrage) await expect(ausloeser).toBeFocused(); // auch gesperrt; eine Rückfrage gibt den Fokus nie zurück
      await expect(ausloeser).toBeDisabled();
      await ausloeser.click({ force: true });
      await expect(d).toHaveCount(0);
      // Die Antwort bleibt aus: So ist danach nichts gespeichert.
      await aktion.verliere();
      await expect(page.locator(".hinweis.fehler")).toContainText("Es kam keine Antwort.");
      await expect(ausloeser).toBeEnabled();
      expect(aktion.anzahl()).toBe(1);
    });
  }
});

test("Knopf: Was nicht mit abgeschickt ist, geht mit Escape nicht verloren", async ({ page }) => {
  await anmelden(page, NUTZER.vorstand);
  await page.goto("/admin/einstellungen/theke");
  const aktion = await aktionenHalten(page);
  await page.getByRole("button", { name: "Theke Clubheim" }).click();
  const d = page.getByRole("dialog", { name: "Theke Clubheim" }), frage = page.getByRole("dialog", { name: "Eingaben verwerfen?" });
  await d.getByLabel("Ort", { exact: true }).fill("Terrasse");
  await d.getByLabel("Passwort").fill("nur ein Entwurf");
  await d.getByRole("button", { name: "Änderungen speichern" }).click();
  await aktion.unterwegs();
  await page.keyboard.press("Escape");
  // Das Blatt ruht, die Rückfrage darin nicht.
  await frage.getByRole("button", { name: "Weiter bearbeiten" }).click();
  await expect(frage).toHaveCount(0);
  await expect(d.getByLabel("Passwort")).toHaveValue("nur ein Entwurf");
  await page.keyboard.press("Escape");
  await frage.getByRole("button", { name: "Verwerfen", exact: true }).click();
  await expect(d).toHaveCount(0);
  await aktion.verliere();
  await expect(page.locator(".hinweis.fehler")).toContainText("Es kam keine Antwort.");
});

test("Knopf: Ein Passwortentwurf übersteht das Speichern von Name und Ort", async ({ page }) => {
  const zurueck = () => sqlLokal("update public.kiosk_geraete set name = 'Theke Clubheim' where name = 'Theke Clubheim ZZ'", "Theke zurücksetzen");
  await anmelden(page, NUTZER.vorstand);
  await page.goto("/admin/einstellungen/theke");
  await page.getByRole("button", { name: "Theke Clubheim" }).click();
  const d = page.getByRole("dialog"), k = d.getByRole("button", { name: "Änderungen speichern" });
  try {
    await d.getByLabel("Name", { exact: true }).fill("Theke Clubheim ZZ");
    await d.getByLabel("Passwort").fill("nur ein Entwurf");
    await k.click();
    await expect(d.locator(".hinweis.erfolg")).toHaveText("Thekengerät gespeichert. Das neue Passwort ist noch nicht gesetzt.");
    await expect(blatt(page, "Theke Clubheim ZZ")).toBeVisible();
    await expect(d.getByLabel("Passwort")).toHaveValue("nur ein Entwurf");
    await page.keyboard.press("Escape");
    await blatt(page, "Eingaben verwerfen?").getByRole("button", { name: "Weiter bearbeiten" }).click();

    // Ohne Entwurf geht das Blatt zu wie sonst.
    await d.getByLabel("Passwort").fill("");
    await k.click();
    await expect(d).toHaveCount(0);
  } finally {
    zurueck();
  }
});

test("Knopf: „Preis setzen“ lässt den nächsten Betrag stehen, den jemand derweil tippt", async ({ page }) => {
  await anmelden(page, NUTZER.vorstand);
  await page.goto("/admin/einstellungen/getraenke");
  const aktion = await aktionenHalten(page);
  await page.getByRole("list", { name: "Getränke" }).getByRole("button").first().click();
  const preis = page.getByRole("region", { name: "Preis" }), feld = preis.getByLabel("Neuer Preis");
  const geplant = preis.locator(".getraenk-preis-geplant"), k = preis.getByRole("button", { name: "Preis setzen" });
  await preis.getByLabel("Gültig ab").fill(tagIn(12));
  await feld.fill("9,97");
  await k.click();
  await aktion.unterwegs();
  await feld.fill("9,96");
  await aktion.antworte();
  await expect(geplant).toContainText("9,97");
  await expect(feld).toHaveValue("9,96");
  await expect(k).toBeEnabled();

  await k.click();
  await aktion.antworte();
  await expect(geplant).toContainText("9,96");
  await expect(feld).toHaveValue("");
  await geplant.getByRole("button", { name: "Zurücknehmen" }).click();
  await aktion.antworte();
  await expect(geplant).toHaveCount(0);
});

test("Knopf: Nach einer Ablehnung sind die Eingaben gleich wieder geschützt, nicht erst mit der neuen Seite", async ({ page }) => {
  await anmelden(page, NUTZER.vorstand);
  await page.goto(`/admin/mitglieder/${PERSON_ID.widerruf}?teil=beitraege`);
  const seite = await seiteHalten(page);
  const ausloeser = page.getByRole("button", { name: "Beitragsgemeinschaft bilden" }).first();
  const d = blatt(page, "Beitragsgemeinschaft bilden"), frage = blatt(page, "Eingaben verwerfen?");
  await ausloeser.click();
  // Clara steckt schon in einer Beitragsgemeinschaft, das lehnt die Datenbank ab.
  const clara = await d.locator("datalist option").evaluateAll((o) => o.map((x) => (x as HTMLOptionElement).value).find((v) => v.startsWith("Clara Cross")));
  await d.getByLabel("Partner").fill(clara!);
  await d.getByLabel("Beitragsart").selectOption({ index: 1 });
  await d.getByLabel("Hinweis (freiwillig)").fill("Entwurf");
  await d.getByRole("button", { name: "Beitragsgemeinschaft bilden" }).click();
  await expect(d.locator(".hinweis.fehler")).toContainText("schon in einer Beitragsgemeinschaft");
  await expect(ausloeser).toBeDisabled(); // die Seite lädt noch
  for (const schliessen of [() => page.keyboard.press("Escape"), () => page.mouse.click(5, 5)]) {
    await schliessen();
    await frage.getByRole("button", { name: "Weiter bearbeiten" }).click();
    await expect(frage).toHaveCount(0);
  }
  await seite.weiter();
  await expect(ausloeser).toBeEnabled();
  await page.keyboard.press("Escape");
  await expect(frage).toBeVisible();
  await expect(d.getByLabel("Hinweis (freiwillig)")).toHaveValue("Entwurf");
});

test("Knopf: Haken, dann geht die Leiste „Ungespeicherte Änderungen“", async ({ page }) => {
  const haken = await hakenHalten(page);
  await anmelden(page, NUTZER.vorstand);
  await page.goto("/admin/einstellungen/lastschrift");
  const karte = page.getByRole("region", { name: "Einzug", exact: true }), feld = karte.getByLabel("Mindestbetrag je Person");
  const leiste = karte.getByRole("region", { name: "Ungespeicherte Änderungen" }), k = leiste.getByRole("button", { name: "Speichern" });
  const vorher = await feld.inputValue();

  await feld.fill("viel");
  await k.click();
  await expect(karte).toContainText("Nichts wurde gespeichert.");

  // Nichts zu tun ist kein Erfolg: kein Haken, gleich weiter. Der alte Fehler ist damit erledigt.
  await feld.fill(`${vorher} `);
  await k.click();
  await expect(toast(page)).toHaveText("Keine Änderungen.");
  await expect(karte).not.toContainText("Nichts wurde gespeichert.");
  await expect(leiste).toBeHidden();

  for (const [eingabe, danach] of [["7,5", "7,50"], [vorher, vorher]] as const) {
    await feld.fill(eingabe);
    await k.click();
    await haken.steht();
    await expect(toast(page)).toHaveCount(0, { timeout: 1500 }); // auch „Keine Änderungen.“ ist weg, bevor es von selbst ginge
    await expect(k.locator("svg")).toHaveCSS("width", "18px"); // die Knöpfe hier haben keine Klasse .knopf
    await expect(page.getByRole("button", { name: "Verwerfen" })).toBeEnabled(); // fertig geladen
    await expect(feld).toHaveValue(eingabe);
    await feld.press("9");
    await leiste.getByRole("button", { name: "Verwerfen" }).click();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(leiste).toBeHidden();
    await expect(feld).toHaveValue(danach);
  }
  await expect(toast(page)).toHaveCount(0);
});

test.describe("Knopf: Haken am Telefon", () => {
  const DANK = "Danke, dein Fehler ist beim Vorstand angekommen.";
  test.use({ viewport: { width: 390, height: 844 } });
  // Höchstens fünf Meldungen am Tag: Auch frühere Läufe zählen mit.
  const aufraeumen = () => sqlLokal("delete from public.rueckmeldungen where titel = 'E2E Haken'", "Gemeldete Fehler wegräumen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  async function gemeldet(page: Page) {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.widerruf);
    await page.goto("/konto");
    await page.getByRole("button", { name: "Fehler melden" }).click();
    const d = blatt(page, "Fehler melden");
    await d.getByLabel("Titel").fill("E2E Haken");
    await d.getByRole("button", { name: "Fehler senden" }).click();
    await haken.steht();
    await expect(d).toBeVisible();
    await expect(toast(page)).toHaveCount(0);
    return { haken, d };
  }

  test("sagt die Meldung mehr als der Haken, kommt sie danach", async ({ page }) => {
    const { haken, d } = await gemeldet(page);
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveText(DANK);
  });

  for (const [wie, tu] of [
    ["dreht", (page: Page) => page.setViewportSize({ width: 844, height: 390 })],
    ["aus einem anderen Tab zurückkommt", (page: Page) => page.evaluate(() => { document.dispatchEvent(new Event("visibilitychange")); })],
    ["einen Browser hat, der die Bewegung abbricht", (page: Page) => page.evaluate(() => document.getAnimations().forEach((a) => a.cancel()))],
  ] as const) {
    test(`wer ${wie}, wartet nicht mehr`, async ({ page }) => {
      const { d } = await gemeldet(page);
      await tu(page);
      await expect(d).toHaveCount(0);
      await expect(toast(page)).toHaveText(DANK);
    });
  }
});
