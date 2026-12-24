import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT, tagIn, testName, erfolgIn } from "./hilfen";
import { blatt } from "./verwaltung-hilfen";

/**
 * Plätze, Serien und Veranstaltungen: was bisher kein Test auslöste.
 *
 *   Serie            Vorschau, anlegen, einen Termin absagen, beenden
 *   Plätze           Reihenfolge ändern
 *   Buchungsarten    anlegen bzw. ändern, stilllegen
 *   Veranstaltungen  Entwurf löschen, Entwurf veröffentlichen, Teilnehmer abmelden
 *
 * Die Serie liegt morgen und in acht Tagen um 08:00 auf Platz 6 - die Stunde
 * hält der Seed frei, und kein anderer Test bucht dort.
 */

const SERIE = { platz: "Platz 6", von: "08:00", bis: "09:00" };

/** Eine Buchungsart lässt sich nicht löschen: es bleibt bei dieser einen. */
const BUCHUNGSART = { schluessel: "zztest_art", name: "ZZTest Buchungsart" };

function erfolg(page: Page): Locator {
  return page.locator(".hinweis.erfolg");
}

/** "2026-11-18" als "18.11.", wie die Serientabelle den Zeitraum zeigt. */
function alsDatum(tag: string): string {
  return `${tag.slice(8, 10)}.${tag.slice(5, 7)}.`;
}

function wochentag(tag: string): string {
  return new Intl.DateTimeFormat("de-DE", { weekday: "long", timeZone: "UTC" }).format(new Date(`${tag}T12:00:00Z`));
}

/** Der Block einer Blockung im Raster des Plans, über seinen Titel. */
function block(page: Page, titel: string): Locator {
  return page.locator(`.plan-raster .spalte[aria-label="${SERIE.platz}"] .beleg`, { hasText: titel });
}

/** Die Zeile einer Serie in der Tabelle (Board VwSerien). */
function serienZeile(page: Page, titel: string | RegExp): Locator {
  return page.getByRole("table", { name: "Serien" }).locator("tbody tr").filter({ hasText: titel });
}

/** Die laufende Serie in der Tabelle öffnen und beenden. */
async function serieBeenden(page: Page, zeile: Locator) {
  await zeile.getByRole("button", { name: / bearbeiten$/ }).click();
  const fenster = page.getByRole("dialog", { name: "Serie bearbeiten" });
  await fenster.getByRole("button", { name: "Serie beenden" }).click();
  await page.getByRole("dialog", { name: "Serie beenden" }).getByRole("button", { name: /^\d+ Termine absagen$/ }).click();
}

test.describe("Serien", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Vorschau, anlegen, einen Termin absagen, Serie beenden", async ({ page }) => {
    test.setTimeout(120_000);
    const titel = testName("Serie");
    const erster = tagIn(1);
    const zweiter = tagIn(8);

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze?ansicht=serien");

    // Was ein abgebrochener Lauf von heute liegen ließ, stünde im Weg: erst beenden.
    const reste = serienZeile(page, /ZZTestSerie/).filter({ hasText: `–${alsDatum(zweiter)}` });
    while ((await reste.count()) > 0) {
      await serieBeenden(page, reste.first());
      await expect(erfolg(page)).toContainText("Serie beendet", { timeout: 20_000 });
      await page.reload();
    }

    // Formular im Seitenblatt: ohne Titel kein Anlegen; der Satz darunter
    // rechnet beim Tippen mit und nennt die Zahl der Termine.
    await page.getByRole("link", { name: "Neue Serie" }).click();
    const formular = page.getByRole("complementary", { name: "Neue Serie" });
    await expect(formular.getByRole("button", { name: wochentag(tagIn(0)) })).toHaveAttribute("aria-pressed", "true");
    // Eine Woche später: Abends ist die vorbelegte Uhrzeit für heute schon vorbei.
    await formular.getByLabel("Bis einschließlich").fill(tagIn(7));
    await formular.getByLabel("Ab").fill(tagIn(7));
    await expect(formular.getByRole("button", { name: "1 Termin anlegen" })).toBeDisabled();
    await formular.getByLabel("Titel").fill(titel);
    await formular.getByRole("combobox", { name: "Platz", exact: true }).selectOption({ label: SERIE.platz });
    await formular.getByRole("button", { name: wochentag(erster), exact: true }).click();
    await expect(formular.getByRole("status").first()).toContainText("Ändere Zeitraum, Wochentag oder Uhrzeit.");
    await expect(formular.getByRole("button", { name: "Serie anlegen" })).toBeDisabled();
    await formular.getByLabel("Von").fill(SERIE.von);
    await formular.getByLabel("Bis", { exact: true }).fill(SERIE.bis);
    await formular.getByLabel("Ab").fill(erster);
    await formular.getByLabel("Bis einschließlich").fill(zweiter);
    await expect(formular.getByRole("status").first()).toContainText("Das sind 2 Termine.", { timeout: 20_000 });

    await formular.getByRole("button", { name: "2 Termine anlegen" }).click();
    await expect(erfolgIn(formular)).toBeVisible({ timeout: 20_000 });

    // In der Tabelle steht sie mit Wochentag, Zeit, Platz und Zeitraum.
    await page.goto("/admin/plaetze?ansicht=serien");
    const zeile = serienZeile(page, titel);
    await expect(zeile).toContainText(wochentag(erster));
    await expect(zeile).toContainText(`${SERIE.von}–${SERIE.bis}`);
    await expect(zeile).toContainText(SERIE.platz);
    await expect(zeile).toContainText(`${alsDatum(erster)}–${alsDatum(zweiter)}`);

    // Im Plan liegt sie an beiden Tagen, und die Stunde ist nicht mehr buchbar.
    for (const tag of [erster, zweiter]) {
      await page.goto(`/plan?tag=${tag}`);
      await expect(block(page, titel)).toHaveCount(1);
      await expect(page.getByRole("button", { name: `${SERIE.platz} um ${SERIE.von} wählen` })).toHaveCount(0);
    }

    // Ein einzelner Termin fällt aus: der erste, mit Grund. Der zweite bleibt.
    await page.goto(`/plan?tag=${erster}`);
    await block(page, titel).click();
    const fenster = blatt(page);
    await fenster.getByRole("button", { name: "Fällt diese Woche aus" }).click();
    await fenster.getByLabel(/^Grund/).fill("ZZTest Ferien");
    await fenster.getByRole("button", { name: "Termin wirklich absagen" }).click();
    await expect(block(page, titel)).toHaveCount(0, { timeout: 20_000 });
    await expect(page.getByRole("button", { name: `${SERIE.platz} um ${SERIE.von} wählen` })).toBeVisible();
    await page.goto(`/plan?tag=${zweiter}`);
    await expect(block(page, titel)).toHaveCount(1);

    // Serie beenden: der verbliebene Termin wird abgesagt, der Plan ist wieder frei.
    await page.goto("/admin/plaetze?ansicht=serien");
    await serieBeenden(page, zeile);
    await expect(erfolg(page)).toHaveText("Serie beendet. 1 künftige Termin wurde abgesagt.", { timeout: 20_000 });
    await page.goto(`/plan?tag=${zweiter}`);
    await expect(page.locator(".plan-raster")).toBeVisible();
    await expect(block(page, titel)).toHaveCount(0);
    await page.goto("/admin/plaetze?ansicht=serien");
    // Beendet steht sie nicht mehr unter „Laufend“.
    await expect(zeile).toHaveCount(0);
  });

  test("ein normales Mitglied kann einen Serientermin nicht absagen", async ({ page }) => {
    // Das Jugendtraining aus dem Seed: Dienstag 18:30 auf Platz 8.
    await anmelden(page, NUTZER.mitglied);
    let gefunden = false;
    for (let tag = 0; tag < 8 && !gefunden; tag++) {
      await page.goto(`/plan?tag=${tagIn(tag)}`);
      const training = page.locator(".plan-raster .beleg", { hasText: "18:30–20:00" }).first();
      if ((await training.count()) === 0) continue;
      gefunden = true;
      // Für Mitglieder ist der Block höchstens Anzeige: ein Klick bietet kein Absagen an.
      await training.click({ timeout: 3_000 }).catch(() => undefined);
      await expect(page.getByRole("button", { name: "Fällt diese Woche aus" })).toHaveCount(0);
      await expect(page.getByRole("button", { name: "Termin wirklich absagen" })).toHaveCount(0);
    }
    expect(gefunden, "In den nächsten 8 Tagen liegt kein Training über 18:30").toBe(true);
  });
});

test.describe("Plätze und Buchungsarten", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("die Reihenfolge der Plätze ändern", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Plätze und Buchungsarten stehen in den Einstellungen (Board VwBuchen).
    await page.goto("/admin/einstellungen/buchen");
    const abschnitt = page.getByRole("region", { name: "Plätze", exact: true });

    // Ein eigener Platz, damit die Spalten der echten Plätze stehen bleiben.
    const name = `ZZPlatz${Date.now().toString().slice(-6)}`;
    await abschnitt.getByRole("button", { name: "Platz", exact: true }).click();
    const anlegen = page.getByRole("dialog", { name: "Neuen Platz anlegen" });
    await anlegen.getByLabel("Name", { exact: true }).fill(name);
    await anlegen.getByLabel("Kurzname").fill("ZZ");
    await anlegen.getByRole("button", { name: "Platz anlegen" }).click();
    await expect(erfolg(page)).toContainText("angelegt", { timeout: 15_000 });

    const namen = async () =>
      (await abschnitt.getByRole("list", { name: "Plätze" }).locator("> li .titel").allTextContents()).map((t) => t.trim());
    // Die Liste kommt erst nach der Meldung neu vom Server.
    await expect.poll(async () => (await namen()).includes(name), { timeout: 15_000 }).toBe(true);
    const vorher = await namen();
    const stelle = vorher.indexOf(name);
    expect(stelle).toBeGreaterThan(0);

    const oeffnen = async () => {
      await abschnitt.getByRole("button", { name: `${name} bearbeiten` }).click();
      return page.getByRole("dialog", { name });
    };

    // Eins nach vorne: der Platz tauscht mit seinem Nachbarn.
    await (await oeffnen()).getByRole("button", { name: "Im Plan weiter nach vorne" }).click();
    await expect(erfolg(page)).toHaveText("Reihenfolge gespeichert.", { timeout: 15_000 });
    await page.reload();
    const getauscht = [...vorher];
    [getauscht[stelle - 1], getauscht[stelle]] = [getauscht[stelle]!, getauscht[stelle - 1]!];
    expect(await namen()).toEqual(getauscht);

    // Und zurück: der Plan steht wieder wie vorher.
    await (await oeffnen()).getByRole("button", { name: "Im Plan weiter nach hinten" }).click();
    await expect(erfolg(page)).toHaveText("Reihenfolge gespeichert.", { timeout: 15_000 });
    await page.reload();
    expect(await namen()).toEqual(vorher);

    // Aufräumen: löschen lässt sich ein Platz nicht, also stilllegen.
    await (await oeffnen()).getByRole("button", { name: "Stilllegen" }).click();
    await expect(erfolg(page)).toContainText("stillgelegt", { timeout: 15_000 });
  });

  test("Buchungsart anlegen oder ändern, stilllegen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/buchen");
    const abschnitt = page.getByRole("region", { name: "Buchungsarten" });
    const tabelle = abschnitt.getByRole("table", { name: "Buchungsarten" });
    const zeile = tabelle.locator("tbody tr").filter({ hasText: BUCHUNGSART.name });
    const name = `${BUCHUNGSART.name} ${Date.now().toString().slice(-6)}`;

    // Erster Lauf: anlegen. Jeder weitere: dieselbe Art wieder öffnen.
    if ((await zeile.count()) === 0) {
      await abschnitt.getByRole("button", { name: "Buchungsart", exact: true }).click();
      const neu = page.getByRole("dialog", { name: "Neue Buchungsart" });
      await expect(neu.getByRole("button", { name: "Speichern" })).toBeDisabled();
      await neu.getByLabel("Code").fill(BUCHUNGSART.schluessel);
      await neu.getByLabel("Name").fill(BUCHUNGSART.name);
      await neu.getByLabel("Wofür").selectOption("sperrung");
      await neu.getByRole("button", { name: "Speichern" }).click();
      await expect(erfolg(page)).toHaveText("Buchungsart gespeichert.", { timeout: 15_000 });
    }
    await expect(zeile).toHaveCount(1);

    // Ändern: der Code steht fest; Name und „aktiv“ lassen sich pflegen. Eine
    // Sperrart hat keine Dauer und keine Spielerzahlen (nur Buchungsarten).
    await zeile.getByRole("button", { name: / bearbeiten$/ }).click();
    const fenster = blatt(page);
    await expect(fenster.getByLabel("Code")).toBeDisabled();
    await expect(fenster.getByLabel("Code")).toHaveValue(BUCHUNGSART.schluessel);
    await fenster.getByLabel("Name").fill(name);
    await expect(fenster.getByLabel("Dauer in Minuten")).toHaveCount(0);
    await fenster.getByLabel(/^Aktiv/).check();
    await fenster.getByRole("button", { name: "Speichern" }).click();
    await expect(erfolg(page)).toHaveText("Buchungsart gespeichert.", { timeout: 15_000 });
    await expect(zeile.locator("th .arten-name")).toHaveText(name);
    await expect(zeile).toContainText("Sperre");
    await expect(zeile.getByRole("switch", { name: `${name} aktiv` })).toBeChecked();

    // Stilllegen: die Art bleibt für alte Buchungen stehen, wird aber nicht mehr angeboten.
    await zeile.getByRole("switch", { name: `${name} aktiv` }).click();
    await expect(erfolg(page)).toHaveText("Buchungsart gespeichert.", { timeout: 15_000 });
    await expect(zeile.getByRole("switch", { name: `${name} aktiv` })).not.toBeChecked();

    await page.goto("/admin/plaetze?ansicht=serien");
    await page.getByRole("link", { name: "Neue Serie" }).click();
    await expect(
      page.getByRole("complementary", { name: "Neue Serie" }).getByLabel("Art").locator("option", { hasText: BUCHUNGSART.name }),
    ).toHaveCount(0);
  });
});

test.describe("Veranstaltungen: Entwurf, Veröffentlichen, Abmelden", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  /** "2026-11-06T19:00" in n Tagen, wie ein datetime-local-Feld es erwartet. */
  function inTagen(n: number, uhr = "19:00"): string {
    return `${tagIn(n)}T${uhr}`;
  }

  /** Einen Termin als Entwurf speichern und auf seiner Seite landen. */
  async function entwurf(page: Page, titel: string): Promise<string> {
    await page.goto("/admin/veranstaltungen/neu");
    await page.getByRole("button", { name: "Fest", exact: true }).click();
    await page.getByLabel("Titel").fill(titel);
    await page.getByLabel("Beginn", { exact: true }).fill(inTagen(25));
    await page.getByLabel("Ende", { exact: true }).fill(inTagen(25, "23:00"));
    await page.getByLabel("Ort").fill("Clubhaus");
    await page.getByRole("button", { name: "Als Entwurf speichern" }).click();
    await page.waitForURL(/\/admin\/veranstaltungen\/[0-9a-f-]{36}$/, { timeout: 20_000 });
    return page.url();
  }

  test("ein Entwurf lässt sich löschen", async ({ page }) => {
    const titel = testName("Entwurf");
    await anmelden(page, NUTZER.admin);
    const adresse = await entwurf(page, titel);
    await expect(page.getByRole("heading", { level: 1, name: titel })).toBeVisible();

    // Löschen fragt im Knopf nach; Abbrechen löscht nichts.
    const rueckfrage = page.getByRole("dialog", { name: "Rückfrage" });
    await page.getByRole("button", { name: "Löschen", exact: true }).click();
    await expect(rueckfrage).toContainText("Den Entwurf endgültig löschen?");
    await rueckfrage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(rueckfrage).toHaveCount(0);

    await page.getByRole("button", { name: "Löschen", exact: true }).click();
    await rueckfrage.getByRole("button", { name: "Ja, löschen" }).click();
    await page.waitForURL(/\/admin\/veranstaltungen$/, { timeout: 20_000 });
    await expect(page.getByRole("link", { name: new RegExp(titel) })).toHaveCount(0);

    // Die Seite des Entwurfs gibt es nicht mehr.
    const antwort = await page.goto(adresse);
    expect(antwort?.status()).toBe(404);
  });

  test("einen Entwurf veröffentlichen, einen Teilnehmer nachtragen und wieder abmelden", async ({ page }) => {
    const titel = testName("Abend");
    await anmelden(page, NUTZER.admin);
    const adresse = await entwurf(page, titel);
    const id = adresse.split("/").pop()!;

    // Ein Entwurf ist für Mitglieder unsichtbar.
    await page.goto("/verein/veranstaltungen");
    await expect(page.getByText(titel)).toHaveCount(0);

    // Der eigene Knopf auf der Seite des Entwurfs, ohne Nachricht an alle Mitglieder.
    await page.goto(`${adresse}?reiter=entwuerfe`);
    const zurueck = page.getByRole("link", { name: "Zurück zu den Veranstaltungen" });
    await expect(zurueck).toHaveAttribute("href", "/admin/veranstaltungen?reiter=entwuerfe");
    await page.getByLabel("Mitglieder benachrichtigen").uncheck();
    await page.getByRole("button", { name: "Veröffentlichen" }).click();
    await expect(page.getByRole("status")).toBeVisible({ timeout: 20_000 });
    await expect(page.getByText("Anmeldung offen")).toBeVisible();
    await expect(page.getByRole("button", { name: "Veröffentlichen" })).toHaveCount(0);
    // Der Rückweg führt dorthin, wo die Veranstaltung jetzt steht: Kommend.
    await expect(zurueck).toHaveAttribute("href", "/admin/veranstaltungen");
    // Veröffentlichtes lässt sich nur noch absagen, nicht mehr löschen.
    await expect(page.getByRole("button", { name: "Löschen", exact: true })).toHaveCount(0);
    await page.goto("/verein/veranstaltungen");
    await expect(page.getByText(titel).first()).toBeVisible();

    // Nachtragen und wieder abmelden.
    await page.goto(adresse);
    await page.getByLabel("Mitglied nachtragen").fill("Cross, Clara");
    await page.getByRole("button", { name: "Anmelden", exact: true }).click();
    await expect(page.getByRole("status")).toContainText("Angemeldet", { timeout: 20_000 });
    const liste = page.getByRole("list", { name: "Teilnehmer" });
    const zeile = liste.locator("> li").filter({ hasText: "Clara Cross" });
    await expect(zeile).toHaveCount(1);

    await zeile.getByLabel("Aktionen für Cross, Clara").click();
    await zeile.getByRole("menuitem", { name: "Cross, Clara abmelden" }).click();
    await zeile.getByRole("button", { name: "Ja, abmelden" }).click();
    await expect(page.getByRole("status")).toContainText("Abgemeldet", { timeout: 20_000 });
    // Die Anmeldung bleibt als Beleg unter „Abgemeldet“ stehen, ohne Aktionen.
    await page.getByRole("navigation", { name: "Teilnehmer filtern" }).getByRole("button", { name: /^Abgemeldet/ }).click();
    await expect(zeile).toHaveCount(1);
    await expect(zeile.getByLabel("Aktionen für Cross, Clara")).toHaveCount(0);

    // Aufräumen: absagen (löschen geht nach dem Veröffentlichen nicht mehr).
    await page.getByRole("button", { name: "Absagen" }).click();
    await page.getByRole("button", { name: "Ja, absagen" }).click();
    await expect(page.locator(".verwaltung-kopf .statusmarke")).toHaveText(["Abgesagt"], { timeout: 20_000 });
    expect(id).toMatch(/^[0-9a-f-]{36}$/);
  });
});
