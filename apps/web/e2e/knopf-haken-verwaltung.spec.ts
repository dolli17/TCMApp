import { expect, test, type Locator, type Page, type Route } from "@playwright/test";
import { anmeldedienstSatz } from "@tcm/core";
import {
  ABRISS_URL, aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, platzId, seiteHalten, serverMitAbriss, tagIn, testName,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Der Haken vor dem Schließen bei Serien, Rechtstexten, Rollen, Zugang und „Konto löschen“ (docs/design/bewegung.md,
 * Abschnitt 3). Der Baustein selbst steht in knopf-haken.spec.ts; hier geht es um die Fälle dieser Karten: eine
 * Rückfrage über einem Blatt, Aktionen, die man nicht einfach wiederholen darf, und Ergebnisse, die abweichen.
 */

let abriss: Awaited<ReturnType<typeof serverMitAbriss>>;
test.use({ baseURL: ABRISS_URL });
test.beforeAll(async () => { abriss = await serverMitAbriss(); });
test.beforeEach(() => abriss.verliere(""));
test.afterAll(() => abriss?.ende());

const toast = (page: Page) => page.locator(".toast-ort .hinweis");
const dialog = (page: Page, name: string) => page.getByRole("dialog", { name, exact: true });
const knopf = (wo: Page | Locator, name: string | RegExp) => wo.getByRole("button", { name, exact: true });
const lage = (k: Locator) => k.evaluate((el: HTMLElement) => [el.offsetLeft, el.offsetTop, el.offsetWidth, el.offsetHeight]);

test.describe("Knopf: Haken bei Serien", () => {
  const TITEL = "ZZTestHaken";
  const wochentag = (tag: string) => new Date(`${tag}T12:00:00Z`).getUTCDay();
  /** Platz 5, 08 bis 09 Uhr, ab in 40 Tagen: Dort bucht kein anderer Test. */
  const anlegen = (titel: string, beginn: string, bis = tagIn(47)) => sqlLokal(
    `begin;
     select set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-b000-000000000003","role":"authenticated"}', true);
     select public.serie_anlegen('${platzId(5)}', 'training', ${wochentag(tagIn(40))}, time '${beginn}', time '${beginn}' + interval '1 hour', date '${tagIn(39)}', date '${bis}', '${titel}');
     commit;`, "Serie anlegen");
  const aufraeumen = () => sqlLokal(
    `delete from public.belegungen where serie_id in (select id from public.serien where titel like '${TITEL}%');
     delete from public.serien where titel like '${TITEL}%';`, "Serien wegräumen");
  const termine = (titel = TITEL) => sqlWert(`select count(*) from public.belegungen b join public.serien s on s.id = b.serie_id where s.titel = '${titel}' and b.storniert_am is null`, "Termine zählen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  async function oeffnen(page: Page, pfad = "/admin/plaetze?ansicht=serien") {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(pfad);
    const stift = page.getByRole("row").filter({ hasText: TITEL }).getByRole("button", { name: /bearbeiten$/ }).first();
    await stift.click();
    return { stift, d: dialog(page, "Serie bearbeiten"), frage: dialog(page, "Serie beenden") };
  }

  test("beenden: Haken in der Rückfrage, dann gehen beide zu, und die Zahl kommt danach", async ({ page }) => {
    anlegen(TITEL, "08:00");
    const haken = await hakenHalten(page);
    const { d, frage } = await oeffnen(page);
    const aktion = await aktionenHalten(page);
    await knopf(d, "Serie beenden").click();
    const k = knopf(frage, "2 Termine absagen");
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(page.getByRole("row").filter({ hasText: TITEL })).toHaveCount(0); // die Seite dahinter ist schon neu
    await expect(d).toBeVisible();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await expect(knopf(d, "Änderung speichern")).not.toHaveAttribute("data-stand", /./);
    await expect(page.locator(".hinweis.erfolg")).toHaveCount(0);
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Serie beendet. 2 künftige Termine wurden abgesagt.");
    expect(aktion.anzahl()).toBe(1);
  });

  test("Escape beim Senden schließt nur die Rückfrage, das Blatt ruht und geht mit der Antwort zu", async ({ page }) => {
    anlegen(TITEL, "08:00");
    const haken = await hakenHalten(page);
    const { stift, d, frage } = await oeffnen(page);
    const aktion = await aktionenHalten(page);
    await knopf(d, "Serie beenden").click();
    await knopf(frage, "2 Termine absagen").click();
    await aktion.unterwegs();
    await expect(knopf(frage, "Doch nicht")).toBeDisabled();
    await page.keyboard.press("Escape");
    await expect(frage).toHaveCount(0);
    // „Änderung speichern“ legte die Termine mit dem alten Ende gleich wieder an.
    await expect(knopf(d, "Änderung speichern")).toBeDisabled();
    await d.getByLabel("Titel").click({ force: true });
    await page.keyboard.type("x");
    await expect(d.getByLabel("Titel")).toHaveValue(TITEL);
    await aktion.antworte();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Serie beendet. 2 künftige Termine wurden abgesagt.");
    await expect(stift).toHaveCount(0);
    expect([termine(), aktion.anzahl()]).toEqual(["0", 1]);

    // Dasselbe, wenn der Haken schon steht.
    aufraeumen();
    anlegen(TITEL, "08:00");
    await page.reload();
    await stift.click();
    await knopf(d, "Serie beenden").click();
    await knopf(frage, "2 Termine absagen").click();
    await aktion.antworte();
    await haken.steht();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Serie beendet. 2 künftige Termine wurden abgesagt.");
  });

  test("ohne Antwort steht der Grund im Blatt, und Verdrängen gilt nur für einen Versuch", async ({ page }) => {
    anlegen(TITEL, "08:00");
    anlegen(`${TITEL} im Weg`, "10:00");
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/plaetze?ansicht=serien");
    await page.getByRole("button", { name: `${TITEL},` }).click();
    const d = dialog(page, "Serie bearbeiten"), frage = dialog(page, "Serie beenden"), aktion = await aktionenHalten(page);
    const fehler = d.locator(".hinweis.fehler"), speichern = knopf(d, "Änderung speichern"), verdraengen = knopf(d, "2 Buchungen verdrängen");

    await knopf(d, "Serie beenden").click();
    await knopf(frage, "2 Termine absagen").click();
    await aktion.verliere();
    await expect(frage).toHaveCount(0);
    await expect(fehler).toContainText("Es kam keine Antwort.");
    await expect(toast(page)).toHaveCount(0); // er läge hinter dem Blatt

    await d.getByLabel("Von").fill("10:00");
    await d.getByLabel("Bis", { exact: true }).fill("11:00");
    await speichern.click();
    await aktion.antworte();
    await expect(fehler).toContainText("2 Termine kollidieren");
    await verdraengen.click();
    await aktion.verliere();
    await expect(fehler).toContainText("Es kam keine Antwort.");
    await expect(d.getByLabel("Von")).toHaveValue("10:00");
    await speichern.click();
    await aktion.antworte();
    await expect(fehler).toContainText("2 Termine kollidieren");
    expect(termine(`${TITEL} im Weg`)).toBe("2");

    const vorher = await lage(verdraengen);
    await verdraengen.click();
    await aktion.antworte();
    await haken.steht();
    await expect(verdraengen).toHaveAttribute("data-stand", "erfolg");
    expect(await lage(verdraengen)).toEqual(vorher); // auch ohne den Grund darüber
    await expect(verdraengen).toHaveClass(/gefahr/);
    await expect(page.locator(".hinweis:visible")).toHaveCount(0);
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toContainText("Serie geändert: 2 Termine neu angelegt, 2 Buchungen verdrängt.");
  });

  test("bleibt kein Termin übrig, sagt es sofort die Meldung, ohne Haken", async ({ page }) => {
    anlegen(TITEL, "08:00");
    await hakenHalten(page); // ein Haken bliebe hier stehen
    const { d } = await oeffnen(page);
    await d.getByLabel("Läuft bis").fill(tagIn(39));
    await knopf(d, "Änderung speichern").click();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveText("Serie geändert: 0 künftige Termine stehen in der neuen Lage.");
  });

  test("wird die Liste damit leer, kommen Haken und Meldung trotzdem", async ({ page }) => {
    // Beendete Serien anderer Tests: Danach steht unter „Beendet“ nur diese eine.
    sqlLokal(`delete from public.belegungen where serie_id in (select id from public.serien where titel like 'ZZTest%');
              delete from public.serien where titel like 'ZZTest%';`, "Alte Testserien wegräumen");
    anlegen(TITEL, "08:00", tagIn(39)); // noch ohne Termin
    const haken = await hakenHalten(page);
    const { d } = await oeffnen(page, "/admin/plaetze?ansicht=serien&stand=beendet");
    await d.getByLabel("Läuft bis").fill(tagIn(47));
    await knopf(d, "Änderung speichern").click();
    await haken.steht();
    await expect(page.getByText("Noch keine beendeten Serien.")).toBeVisible();
    await expect(d).toBeVisible();
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveText("Serie geändert: 2 künftige Termine stehen in der neuen Lage.");
  });

  test("anlegen ohne Antwort: erst in der Liste nachsehen, die Eingaben bleiben", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/plaetze?ansicht=serien&neu=1");
    const blatt = page.getByRole("complementary", { name: "Neue Serie" });
    await blatt.getByLabel("Titel").fill(TITEL);
    await blatt.getByRole("combobox", { name: "Platz", exact: true }).selectOption({ label: "Platz 5" });
    await blatt.getByLabel("Bis einschließlich").fill(tagIn(46));
    await blatt.getByLabel("Ab").fill(tagIn(40));
    await expect(knopf(blatt, "1 Termin anlegen")).toBeEnabled({ timeout: 20_000 });
    const aktion = await aktionenHalten(page); // erst jetzt: Auch das Zählen der Termine ist eine Server-Aktion
    await knopf(blatt, "1 Termin anlegen").click();
    await aktion.verliere();
    const fehler = blatt.locator(".hinweis.fehler");
    const nachsehen = "Es kam keine Antwort. Die Serie kann trotzdem schon angelegt sein: Lade die Seite neu und sieh in der Liste nach, bevor du sie noch einmal anlegst.";
    await expect(fehler).toHaveText(nachsehen);
    await expect(blatt.getByLabel("Titel")).toHaveValue(TITEL);

    // Dasselbe, wenn sie erst zwischen Server und Datenbank abreißt: Angelegt ist sie da schon.
    abriss.verliere("serie_anlegen");
    await knopf(blatt, "1 Termin anlegen").click();
    await aktion.antworte();
    await expect(knopf(blatt, "1 Termin anlegen")).toBeEnabled();
    await expect(fehler).toHaveText(nachsehen);
    expect([termine(), aktion.anzahl()]).toEqual(["1", 2]);
  });
});

test.describe("Knopf: Haken bei Rechtstexten", () => {
  const zuruecksetzen = () => sqlLokal(
    `begin;
     delete from public.rechtstexte where code = 'beitragsordnung' and fassung > 1;
     update public.rechtstexte set aktiv = true where code = 'beitragsordnung' and fassung = 1;
     commit;`, "Beitragsordnung wie im Seed");
  /** Berichtigen geht nur, solange niemand zugestimmt hat: Im Seed haben das schon alle. */
  const neueFassung = () => sqlLokal(
    `begin;
     select set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-b000-000000000001","role":"authenticated"}', true);
     select public.rechtstext_anlegen('beitragsordnung', 'Beitragsordnung', 'ZZTest');
     commit;`, "Fassung 2 anlegen");
  const nummer = (n: number) => sqlLokal(`update public.rechtstexte set fassung = ${n} where code = 'beitragsordnung' and aktiv`, "Jemand anderes ändert den Text");
  const fassungen = () => sqlWert("select count(*) from public.rechtstexte where code = 'beitragsordnung'", "Fassungen zählen");
  const TEXT = `## ZZTest${"\nEin langer Text, den niemand noch einmal tippen will.".repeat(30)}`;
  test.beforeEach(zuruecksetzen);
  test.afterEach(zuruecksetzen);

  async function oeffnen(page: Page, zeile: string) {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/rechtstexte");
    const ausloeser = knopf(page, `Beitragsordnung: ${zeile}`), d = dialog(page, zeile), frage = dialog(page, "Neue Fassung veröffentlichen?");
    await ausloeser.click();
    await d.locator("textarea").fill(TEXT);
    return { ausloeser, d, frage };
  }

  test("veröffentlichen: Haken in der Rückfrage, dann gehen beide zu", async ({ page }) => {
    const haken = await hakenHalten(page);
    const { d, frage } = await oeffnen(page, "Neue Fassung");
    const aktion = await aktionenHalten(page);
    await knopf(d, "Veröffentlichen").click();
    const k = knopf(frage, "Veröffentlichen");
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(page.getByRole("list", { name: "Beitragsordnung" })).toContainText("Fassung 2");
    await expect(frage).toContainText("Sie ersetzt sofort Fassung 1.");
    await expect(knopf(d, "Veröffentlichen").first()).not.toHaveAttribute("data-stand", /./);
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveCount(0);
    expect([fassungen(), aktion.anzahl()]).toEqual(["2", 1]);
  });

  test("Escape beim Senden: Der Text bleibt, bis die Antwort da ist, und niemand veröffentlicht doppelt", async ({ page }) => {
    const { d, frage } = await oeffnen(page, "Neue Fassung");
    const aktion = await aktionenHalten(page), text = d.locator("textarea"), fehler = d.locator(".hinweis.fehler");
    await page.setViewportSize({ width: 1024, height: 560 });
    const senden = async () => {
      await knopf(d, "Veröffentlichen").click();
      await knopf(frage, "Veröffentlichen").click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await expect(frage).toHaveCount(0);
      await expect(knopf(d, "Veröffentlichen")).toBeDisabled();
      await text.press("Control+End"); // am Ende eines langen Texts liegt der Anfang des Blatts nicht mehr im Bild
      await page.keyboard.type("x");
      await expect(text).toHaveValue(TEXT);
    };
    await senden();
    await aktion.verliere();
    await expect(fehler).toHaveText("Es kam keine Antwort. Die neue Fassung kann trotzdem schon gelten: Sieh in einem neuen Tab nach, bevor du sie noch einmal veröffentlichst.");
    await expect(fehler).toBeInViewport({ ratio: 1 });
    await expect(text).toHaveValue(TEXT);
    await page.keyboard.press("Escape");
    await dialog(page, "Eingaben verwerfen?").getByRole("button", { name: "Weiter bearbeiten" }).click();

    await senden();
    await aktion.antworte();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toHaveText("Die neue Fassung gilt jetzt.");
    expect([fassungen(), aktion.anzahl()]).toEqual(["2", 2]);
  });

  test("reißt die Verbindung nach dem Speichern ab, geht das nächste Blatt erst mit dem neuen Text auf", async ({ page }) => {
    neueFassung();
    const { ausloeser, d } = await oeffnen(page, "Text bearbeiten");
    const neu = knopf(page, "Beitragsordnung: Neue Fassung"), text = dialog(page, "Neue Fassung").locator("textarea");
    const aktion = await aktionenHalten(page), laden: Route[] = [];
    await page.route("**/rechtstexte?*", (r) => {
      const kopf = r.request().headers();
      return kopf["rsc"] && !kopf["next-action"] && !kopf["next-router-prefetch"] ? void laden.push(r) : r.fallback();
    });
    /** Ohne Blatt lädt die Seite neu, und erst danach geht „Neue Fassung“ auf, mit dem, was die Datenbank schon hat. */
    const danach = async (stand: string) => {
      await expect(page.getByRole("dialog")).toHaveCount(0);
      await expect.poll(() => laden.length).toBe(1);
      await expect(neu).toBeDisabled();
      await laden.pop()!.continue();
      await neu.click();
      await expect(text).toHaveValue(stand);
      await page.keyboard.press("Escape");
      await expect(page.getByRole("dialog")).toHaveCount(0);
    };
    abriss.verliere("rechtstext_aendern");
    await knopf(d, "Speichern").click();
    await aktion.antworte();
    await expect(d.locator(".hinweis.fehler")).toHaveText("Es kam keine Antwort. Der Text kann trotzdem schon gespeichert sein: Sieh in einem neuen Tab nach, bevor du ihn noch einmal speicherst.");
    await expect(d.locator("textarea")).toHaveValue(TEXT);
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();
    await danach(TEXT);

    // Dasselbe, wenn das Blatt beim Senden schon zugeht.
    await ausloeser.click();
    await d.locator("textarea").fill("## ZZTest zwei");
    await knopf(d, "Speichern").click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(d).toHaveCount(0);
    await aktion.antworte();
    await expect(toast(page)).toContainText("Es kam keine Antwort.");
    await danach("## ZZTest zwei");

    // Und bei einer neuen Fassung.
    abriss.verliere("rechtstext_anlegen");
    await neu.click();
    await text.fill("## ZZTest drei");
    await knopf(dialog(page, "Neue Fassung"), "Veröffentlichen").click();
    await knopf(dialog(page, "Neue Fassung veröffentlichen?"), "Veröffentlichen").click();
    await aktion.antworte();
    await expect(dialog(page, "Neue Fassung").locator(".hinweis.fehler")).toContainText("Die neue Fassung kann trotzdem schon gelten");
    // Auch wer es sich in der Rückfrage anders überlegt und den Grund damit nicht mehr sieht.
    await knopf(dialog(page, "Neue Fassung"), "Veröffentlichen").click();
    await knopf(dialog(page, "Neue Fassung veröffentlichen?"), "Abbrechen").click();
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();
    await danach("## ZZTest drei");
  });

  test("berichtigen: abgelehnt bleibt der Text gleich geschützt, sonst Haken", async ({ page }) => {
    neueFassung();
    const haken = await hakenHalten(page);
    const { ausloeser, d } = await oeffnen(page, "Text bearbeiten");
    nummer(7);
    const seite = await seiteHalten(page), k = knopf(d, "Speichern");
    await k.click();
    await expect(d.locator(".hinweis.fehler")).toContainText("inzwischen");
    await expect(ausloeser).toBeDisabled(); // die Seite lädt noch
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Weiter bearbeiten").click();
    await expect(d.locator("textarea")).toHaveValue(TEXT);
    await seite.weiter();
    await expect(ausloeser).toBeEnabled();
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();

    await ausloeser.click(); // jetzt mit der neuen Nummer
    await d.locator("textarea").fill(TEXT);
    await k.click();
    await haken.steht();
    await seite.weiter();
    await expect(page.getByRole("list", { name: "Beitragsordnung" })).toContainText("Fassung 8");
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveCount(0);
  });
});

test.describe("Knopf: Haken bei Rollen", () => {
  const ohneRolle = () => sqlLokal(`delete from public.rollen where person_id = '${PERSON_ID.clara}'`, "Claras Rollen wegräumen");
  test.beforeEach(ohneRolle);
  test.afterEach(ohneRolle);

  test("volle Rechte erteilen und entziehen, eine verlorene Antwort nimmt den Schalter zurück", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/${PERSON_ID.clara}?teil=mitgliedschaft`);
    const karte = page.getByRole("region", { name: "Rollen" }), aktion = await aktionenHalten(page);
    const vorstand = karte.getByRole("checkbox", { name: "Vorstand" }), platzwart = karte.getByRole("checkbox", { name: "Platzwart" });
    const erteilen = knopf(dialog(page, "Vorstand erteilen"), "Wirklich erteilen");

    await vorstand.click();
    await erteilen.click();
    await aktion.verliere();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(toast(page)).toContainText("Es kam keine Antwort.");
    await expect(vorstand).not.toBeChecked();

    await vorstand.click();
    await erteilen.click();
    await aktion.unterwegs();
    await expect(knopf(dialog(page, "Vorstand erteilen"), "Abbrechen")).toBeDisabled();
    await aktion.antworte();
    await haken.steht();
    await expect(toast(page)).toHaveCount(0); // auch der Fehler des ersten Versuchs ist weg
    await haken.weiter();
    await expect(toast(page)).toHaveText("Clara Cross: Vorstand vergeben. Clara hat jetzt volle Rechte.");
    await expect(vorstand).toBeChecked();

    await vorstand.click();
    const entziehen = knopf(dialog(page, "Vorstand entziehen"), "Wirklich entziehen");
    await entziehen.click();
    await aktion.antworte();
    await haken.steht();
    await haken.weiter();
    await expect(toast(page)).toHaveText("Clara Cross: Vorstand entzogen."); // nicht mehr „hat jetzt volle Rechte“
    await expect(vorstand).not.toBeChecked();
    await expect(vorstand).toBeEnabled();

    // Ohne Rückfrage kein Haken: Der Schalter zeigt es selbst.
    await platzwart.click();
    await expect(platzwart).toBeChecked();
    await aktion.verliere();
    await expect(toast(page)).toContainText("Es kam keine Antwort.");
    await expect(platzwart).not.toBeChecked();
    await platzwart.click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText("Clara Cross: Platzwart vergeben.");
    await expect(platzwart).toBeChecked();
  });

  test("„Abbrechen“ geht wieder, sobald der Haken steht, auch wenn die Seite noch lädt", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/${PERSON_ID.clara}?teil=mitgliedschaft`);
    const seite = await seiteHalten(page), vorstand = page.getByRole("checkbox", { name: "Vorstand" });
    await vorstand.click();
    const frage = dialog(page, "Vorstand erteilen");
    await knopf(frage, "Wirklich erteilen").click();
    await haken.steht();
    await expect(knopf(frage, "Abbrechen")).toBeEnabled();
    await knopf(frage, "Abbrechen").click();
    await expect(frage).toHaveCount(0);
    await expect(toast(page)).toHaveText("Clara Cross: Vorstand vergeben. Clara hat jetzt volle Rechte.");
    await expect(vorstand).toBeDisabled(); // die Seite lädt noch
    await seite.weiter();
    await expect(vorstand).toBeEnabled();
    await expect(vorstand).toBeChecked();
  });
});

test.describe("Knopf: Haken bei Zugang und Konto löschen", () => {
  const angelegt: string[] = [];
  test.afterEach(async () => {
    const supabase = await alsKonto(NUTZER.admin);
    for (const id of angelegt.splice(0)) await supabase.rpc("konto_loeschen_verwaltung", { p_person_id: id }); // schon gelöscht ist auch recht
  });

  /** Ein Ausgetretener mit Adresse und ohne Zugang, dessen Konto sich löschen lässt. */
  async function person(nachname: string) {
    const supabase = await alsKonto(NUTZER.admin);
    const { data, error } = await supabase.rpc("person_anlegen", {
      p_daten: { vorname: "Test", nachname, geschlecht: "divers", geburtsdatum: "1990-05-17", email: `${nachname}@example.com`.toLowerCase() },
      p_mitgliedschaft: { beginn: "2020-01-01" },
    });
    if (error) throw error;
    sqlLokal(`update public.mitgliedschaften set ende = current_date - 1 where person_id = '${data}'`, "Austritt eintragen");
    angelegt.push(data);
    return `/admin/mitglieder/${data}`;
  }

  test("einladen, sperren und aufheben mit Haken", async ({ page }) => {
    const nachname = testName("Haken"), adresse = await person(nachname), email = `${nachname}@example.com`.toLowerCase();
    const ohneMail = anmeldedienstSatz.testadresseEingerichtet(email);
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.admin);
    await page.goto(`${adresse}?teil=zugang`);
    const karte = page.getByRole("region", { name: "Zugang" }), aktion = await aktionenHalten(page);
    const keineMail = `Test ${nachname}: Es kam keine Antwort. Die Mail kann trotzdem unterwegs sein: Lade die Seite neu und sieh im Änderungsprotokoll nach, bevor du es noch einmal versuchst.`;

    await knopf(karte, "Einladen").click();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(keineMail);
    await knopf(karte, "Einladen").dblclick();
    await aktion.antworte([ohneMail, anmeldedienstSatz.eingeladen(email)]); // an Testadressen geht keine Mail
    await haken.steht();
    // Die Karte wechselt erst mit dem Haken: Der Knopf rutschte sonst weg.
    await expect(karte).toContainText("kein Zugang");
    await expect(knopf(karte, "Einladung erneut senden")).toHaveCount(0);
    await haken.weiter();
    await expect(karte).toContainText("aktiv");
    await expect(page.locator(".hinweis")).toHaveCount(0);

    await knopf(karte, "Zugang sperren").click();
    const frage = dialog(page, "Zugang sperren"), sperren = knopf(frage, "Wirklich sperren");
    await sperren.click();
    await aktion.antworte();
    await haken.steht();
    await expect(karte.locator(".marke-klein.rot")).toHaveCount(0);
    await expect(sperren).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(karte.locator(".marke-klein.rot")).toHaveText("gesperrt");
    await expect(toast(page)).toHaveCount(0);

    await knopf(karte, "Sperre aufheben").click();
    await aktion.antworte();
    await haken.steht();
    await haken.weiter();
    await expect(knopf(karte, "Zugang sperren")).toBeEnabled();
    await expect(page.locator(".hinweis")).toHaveCount(0);

    // Escape beim Senden: Kein anderer Knopf der Karte übernimmt den Balken.
    await knopf(karte, "Passwort zurücksetzen lassen").click();
    await knopf(dialog(page, "Passwort zurücksetzen"), "Mail senden").click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(knopf(karte, "Passwort zurücksetzen lassen")).toBeDisabled();
    await expect(karte.locator("[data-stand]")).toHaveCount(0);
    await aktion.verliere();
    await expect(toast(page)).toHaveText(keineMail);
    expect(aktion.anzahl()).toBe(5);
  });

  test("einladen ohne Mail: sofort die Meldung, ohne Haken", async ({ page }) => {
    const nachname = testName("HakenOhne"), adresse = await person(nachname);
    await hakenHalten(page); // ein Haken bliebe hier stehen
    await anmelden(page, NUTZER.admin);
    await page.goto(`${adresse}?teil=zugang`);
    const karte = page.getByRole("region", { name: "Zugang" });
    await knopf(karte, "Einladen").click();
    await expect(toast(page)).toHaveText(`Test ${nachname}: ${anmeldedienstSatz.testadresseEingerichtet(`${nachname}@example.com`.toLowerCase())}`);
    await expect(karte).toContainText("aktiv");
  });

  test("reißt die Verbindung hinter dem Server ab, zeigt die Karte, was gilt, und der Grund bleibt stehen", async ({ page }) => {
    const adresse = await person(testName("HakenAbriss"));
    await anmelden(page, NUTZER.admin);
    await page.goto(`${adresse}?teil=zugang`);
    const karte = page.getByRole("region", { name: "Zugang" });
    // Nur der Anmeldedienst antwortet nicht mehr. Den Stand liest die Karte aus der Datenbank.
    abriss.verliere("member-login");
    await knopf(karte, "Einladen").click();
    await expect(karte.locator(".marke-klein.gruen")).toHaveText("aktiv");
    await expect(toast(page)).toContainText("Es kam keine Antwort. Die Mail kann trotzdem unterwegs sein");

    abriss.verliere("anmeldungen_stand");
    await page.reload();
    await expect(page.getByText("Der Stand des Zugangs ließ sich nicht laden.")).toBeVisible();

    abriss.verliere("person_sperren");
    await page.reload();
    await knopf(karte, "Zugang sperren").click();
    await knopf(dialog(page, "Zugang sperren"), "Wirklich sperren").click();
    await expect(toast(page)).toContainText("Keine Verbindung zum Server.");
    await expect(karte.locator(".marke-klein.rot")).toHaveText("gesperrt");
    await knopf(karte, "Sperre aufheben").click();
    await expect(knopf(karte, "Zugang sperren")).toBeEnabled();
    await expect(karte.locator(".marke-klein.gruen")).toHaveText("aktiv");
    await expect(toast(page)).toContainText("Keine Verbindung zum Server.");
  });

  test("Konto löschen: Wer derweil weitergeht, liest auch bei jemand anderem, um wen es geht", async ({ page }) => {
    const nachname = testName("HakenWechsel"), adresse = await person(nachname), frage = dialog(page, "Konto löschen");
    await anmelden(page, NUTZER.admin);
    const aktion = await aktionenHalten(page);
    const abschickenUndGehen = async () => {
      await page.goto(`${adresse}?teil=austritt`);
      await page.getByRole("button", { name: /^Konto löschen/ }).click();
      await frage.getByLabel(/Nachnamen tippen/).fill(nachname);
      await knopf(frage, "Endgültig löschen").click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await page.getByRole("link", { name: "Mitglieder", exact: true }).click(); // wechselt erst mit der Antwort
    };
    await abschickenUndGehen();
    await aktion.verliere();
    await page.locator(`a[href="/admin/mitglieder/${PERSON_ID.clara}"]`).click();
    await expect(page.getByRole("heading", { level: 1, name: /Clara/ })).toBeVisible();
    await expect(toast(page)).toHaveText(`Es kam keine Antwort. Sieh in der Akte von Test ${nachname} nach: Steht dort „Konto gelöscht“, ist es schon passiert.`);
    await abschickenUndGehen();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`Das Konto von Test ${nachname} ist gelöscht.`);
    await expect(page).toHaveURL(/\/admin\/mitglieder$/);
  });

  test("Konto löschen: abgelehnt steht der Grund in der Rückfrage, sonst Haken bis zum neuen Stand", async ({ page }) => {
    const nachname = testName("HakenWeg"), adresse = await person(nachname);
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.admin);

    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?teil=austritt`);
    const zone = page.getByRole("region", { name: "Konto löschen" }), frage = dialog(page, "Konto löschen");
    const loeschen = knopf(frage, "Endgültig löschen"), name = frage.getByLabel(/Nachnamen tippen/), grund = frage.getByLabel(/^Grund/);
    const aktion = await aktionenHalten(page);
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    await grund.fill("ZZTest Wunsch");
    await name.fill("Aufschlag");
    await loeschen.click();
    await aktion.antworte();
    await expect(frage.locator(".hinweis.fehler")).toContainText("Mitgliedschaft läuft noch");
    await expect(frage.locator(".hinweis.fehler")).toBeInViewport({ ratio: 1 });
    await expect(grund).toHaveValue("ZZTest Wunsch");
    await loeschen.click();
    await aktion.verliere();
    await expect(frage.locator(".hinweis.fehler")).toHaveText("Es kam keine Antwort. Sieh in der Akte von Anna Aufschlag nach: Steht dort „Konto gelöscht“, ist es schon passiert.");

    await page.goto(`${adresse}?teil=austritt`);
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    await name.fill(nachname);
    await loeschen.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(page.locator(".unterseite-kopf .unterzeile")).not.toContainText(nachname); // die Seite ist schon neu
    await expect(frage).toContainText(`Konto von Test ${nachname}`);
    await expect(name).toHaveValue(nachname);
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(zone.getByRole("heading")).toHaveText("Konto gelöscht");
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(3);
  });
});
