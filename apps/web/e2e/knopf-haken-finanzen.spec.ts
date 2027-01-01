import { expect, test, type Locator, type Page, type Request, type Route } from "@playwright/test";
import {
  ABRISS_URL, aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, seiteHalten, serverMitAbriss, testName,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto, diesesJahr } from "./verwaltung-hilfen";

/**
 * Der Haken vor dem Schließen bei Forderungen, Beitragsarten und den Läufen (docs/design/bewegung.md, Abschnitt 3).
 * Der Baustein selbst steht in knopf-haken.spec.ts. Hier geht es um Geld: Der Haken bestätigt das Abgeschickte, nichts
 * wird doppelt gebucht, und nach einer verlorenen Antwort zeigt die Seite, was wirklich in der Datenbank steht.
 */

let abriss: Awaited<ReturnType<typeof serverMitAbriss>>;
test.use({ baseURL: ABRISS_URL });
test.beforeAll(async () => { abriss = await serverMitAbriss(); });
test.beforeEach(() => abriss.verliere(""));
test.afterAll(() => abriss?.ende());

const toast = (page: Page) => page.locator(".toast-ort .hinweis");
const dialog = (page: Page, name: string) => page.getByRole("dialog", { name, exact: true });
const knopf = (wo: Page | Locator, name: string | RegExp) => wo.getByRole("button", { name, exact: true });
/**
 * Einmal gezählt und nicht gewartet: Ein überflüssiger Toast ginge nach 4 s von selbst. Das Abbild eines Blatts, das
 * gerade hinausgleitet, zählt nicht: Darin steht noch bis zu 240 ms die alte Meldung.
 */
const keineMeldung = async (page: Page) => expect(await page.locator(".hinweis:visible:not(.blatt-geist *)").count()).toBe(0);
/** Der nächste Klick auf einer alten Seite bucht, öffnet und exportiert nichts, sondern holt die ganze Seite. */
async function holtDieSeite(page: Page, k: Locator, aktion: Awaited<ReturnType<typeof aktionenHalten>>) {
  const vorher = aktion.anzahl(), neu = page.waitForEvent("load"), dateien: string[] = [];
  page.on("download", (d) => dateien.push(d.suggestedFilename()));
  await k.click();
  await neu;
  expect([aktion.anzahl(), dateien]).toEqual([vorher, []]);
}
/** Ob seitdem jemand die ganze Seite geholt hat. */
async function dieselbeSeite(page: Page) {
  const griff = await page.evaluateHandle(() => document.body);
  return () => griff.evaluate((b) => b.isConnected).catch(() => false);
}
/**
 * Klickt auf einen Link, während `aktion` noch unterwegs ist. Die nächste Seite steht dann schon fest, kommt aber erst mit
 * `kommtAn`: So lange hat Next die Aktion verworfen und noch nichts Neues angefangen.
 */
async function geheWeiter(page: Page, link: string) {
  const offen: (() => Promise<void>)[] = [];
  let frei = false;
  await page.route((url) => url.searchParams.has("_rsc"), async (route: Route) => {
    if (frei) return route.fallback();
    const response = await route.fetch();
    offen.push(() => route.fulfill({ response }));
  });
  await page.getByRole("link", { name: link, exact: true }).click();
  await expect.poll(() => offen.length).toBeGreaterThan(0);
  return {
    async kommtAn() {
      await page.evaluate(() => new Promise((f) => requestAnimationFrame(() => requestAnimationFrame(f)))); // die Antwort ist verarbeitet
      frei = true;
      for (const los of offen.splice(0)) await los();
    },
  };
}
const lage = (k: Locator) => k.evaluate((el: HTMLElement) => [el.offsetLeft, el.offsetTop, el.offsetWidth, el.offsetHeight]);
/** Geschütztes Leerzeichen wie in formatCents. */
const euro = (cent: number) => new Intl.NumberFormat("de-DE", { style: "currency", currency: "EUR" }).format(cent / 100);
const nachziehen = () => sqlLokal("select private.beitraege_nachziehen();", "Beiträge nachziehen");

test.describe("Knopf: Haken bei Forderungen", () => {
  const ZWECK = "ZZTestHaken";
  const aufraeumen = () => sqlLokal(
    `begin;
     set local session_replication_role = replica;
     delete from public.rueckgaben where grund = '${ZWECK}';
     delete from public.lastschrift_posten where forderung_id in (select id from public.forderungen where bezeichnung like '${ZWECK}%');
     delete from public.lastschriften where kennung = '${ZWECK}';
     delete from public.einzuege where bezeichnung = '${ZWECK}';
     delete from public.zahlungen where forderung_id in (select id from public.forderungen where bezeichnung like '${ZWECK}%');
     delete from public.forderungen where bezeichnung like '${ZWECK}%';
     commit;`, "Forderungen wegräumen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  async function forderung(zweck: string, cent = 1250, person: string = PERSON_ID.clara) {
    const { data, error } = await (await alsKonto(NUTZER.admin)).rpc("forderung_anlegen", {
      p_person: person, p_art: "sonstiges", p_betrag_cent: cent, p_bezeichnung: zweck,
    });
    if (error) throw error;
    return data;
  }
  const anzahl = () => sqlWert(`select count(*) from public.forderungen where bezeichnung like '${ZWECK}%'`, "Forderungen zählen");
  const buchungen = () => sqlWert(
    `select count(*) from public.zahlungen z join public.forderungen f on f.id = z.forderung_id where f.bezeichnung like '${ZWECK}%'`, "Zahlungen zählen");
  /** Die Kennzahlen über der Tabelle wechseln sofort: der Beleg, dass die Seite hinter dem Haken schon neu ist. */
  async function neueSeite(page: Page) {
    const zahlen = page.locator(".stand-kennzahlen"), alt = await zahlen.innerText();
    return { istDa: () => expect.poll(() => zahlen.innerText()).not.toBe(alt) };
  }
  const zeile = (page: Page, zweck = ZWECK) => page.getByRole("row").filter({ has: page.getByText(zweck, { exact: true }) });

  test.describe("von Hand anlegen", () => {
    async function ausfuellen(page: Page) {
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/finanzen?abschnitt=forderungen");
      const ausloeser = page.getByRole("button", { name: "Forderung anlegen" }).first(), d = dialog(page, "Forderung von Hand");
      await ausloeser.click();
      await d.getByLabel("Person").fill("Clara Cross");
      await d.getByLabel("Betrag in Euro").fill("12,50");
      await d.getByLabel("Beschreibung").fill(ZWECK);
      return { ausloeser, d, k: knopf(d, "Forderung anlegen"), fehler: d.locator(".hinweis.fehler") };
    }
    const NACHSEHEN = `Es kam keine Antwort. Die Forderung über ${euro(1250)} für Clara Cross kann trotzdem schon angelegt sein: Sieh in einem neuen Tab in der Liste nach, bevor du sie noch einmal anlegst.`;

    test("Haken, dann geht das Blatt zu, und die Meldung nennt Betrag und Person", async ({ page }) => {
      const haken = await hakenHalten(page), { ausloeser, d, k } = await ausfuellen(page);
      const aktion = await aktionenHalten(page);
      await k.dblclick();
      await aktion.unterwegs();
      await d.getByLabel("Betrag in Euro").click({ force: true });
      await page.keyboard.type("9");
      await aktion.antworte();
      await haken.steht();
      await expect(zeile(page)).toBeVisible(); // die Liste dahinter ist schon neu
      await expect(d.getByLabel("Betrag in Euro")).toHaveValue("12,50");
      await expect(page.locator(".hinweis.erfolg")).toHaveCount(0);
      await page.evaluate(() => new MutationObserver((alle) => alle.forEach((m) => m.addedNodes.forEach((n) => {
        if (n instanceof Element && n.matches(".blatt-geist")) document.body.dataset.art = n.querySelector("select")!.value;
      }))).observe(document.body, { childList: true }));
      await haken.weiter();
      await expect(d).toHaveCount(0);
      await expect(page.locator("body")).toHaveAttribute("data-art", "sonstiges"); // auch noch, während es hinausgleitet
      await expect(toast(page)).toHaveText(`Die Forderung über ${euro(1250)} für Clara Cross ist angelegt.`);
      expect([anzahl(), aktion.anzahl()]).toEqual(["1", 1]);
      await ausloeser.click();
      await expect(d.getByLabel("Beschreibung")).toHaveValue("");
    });

    test("ohne Antwort: erst nachsehen, die Eingaben bleiben, und das nächste Blatt wartet auf den neuen Stand", async ({ page }) => {
      const haken = await hakenHalten(page), { ausloeser, d, k, fehler } = await ausfuellen(page);
      let aktion = await aktionenHalten(page);
      await k.click();
      await aktion.verliere();
      await expect(fehler).toHaveText(NACHSEHEN);
      await expect(fehler).toBeInViewport({ ratio: 1 });
      expect(anzahl()).toBe("0");

      // Dasselbe, wenn sie erst zwischen Server und Datenbank abreißt oder von unterwegs kommt: Angelegt ist sie da schon.
      abriss.verliere("502 rpc/forderung_anlegen");
      await k.click();
      await aktion.antworte();
      await expect(k).toBeEnabled();
      await expect(fehler).toHaveText(NACHSEHEN);
      await expect(d.getByLabel("Beschreibung")).toHaveValue(ZWECK);
      expect(anzahl()).toBe("1");
      await expect(zeile(page)).toHaveCount(0);
      await page.keyboard.press("Escape");
      await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();
      await expect(d).toHaveCount(0);
      await expect(ausloeser).toBeDisabled();
      // Kommt auch die Liste nicht neu, holt der nächste Klick die ganze Seite: In der alten sähe man vergeblich nach.
      await aktion.verliere();
      await expect(ausloeser).toBeEnabled();
      await aktion.laufen();
      const neu = page.waitForEvent("load");
      await ausloeser.click();
      await neu;
      await expect(zeile(page)).toBeVisible();

      // Wer beim Senden schließt, liest auf der Seite, um welche es geht.
      abriss.verliere("rpc/forderung_anlegen");
      await ausloeser.click();
      await d.getByLabel("Person").fill("Clara Cross");
      await d.getByLabel("Betrag in Euro").fill("12,50");
      await d.getByLabel("Beschreibung").fill(`${ZWECK} zwei`);
      aktion = await aktionenHalten(page);
      await k.click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await expect(d).toHaveCount(0);
      await aktion.laufen();
      await expect(toast(page)).toHaveText(NACHSEHEN);
      await expect(zeile(page, `${ZWECK} zwei`)).toBeVisible();

      // Klappt der zweite Versuch, steht kein Fehler des ersten mehr da.
      abriss.verliere("");
      await expect(ausloeser).toBeEnabled();
      await ausloeser.click();
      await d.getByLabel("Person").fill("Niemand");
      await d.getByLabel("Betrag in Euro").fill("12,50");
      await d.getByLabel("Beschreibung").fill(`${ZWECK} drei`);
      await k.click();
      await expect(fehler).toHaveText("Bitte eine Person aus der Liste wählen.");
      await d.getByLabel("Person").fill("Clara Cross");
      const vorher = await lage(k);
      await k.click();
      await haken.steht();
      expect(await lage(k)).toEqual(vorher);
      await expect(page.locator(".hinweis.fehler:visible")).toHaveCount(0);
      await haken.weiter();
      await expect(toast(page)).toContainText("ist angelegt.");
    });

    test("eine Antwort ohne die neue Forderung ist kein Erfolg", async ({ page }) => {
      const { k, fehler } = await ausfuellen(page);
      abriss.verliere("leer rpc/forderung_anlegen");
      await k.click();
      await expect(fehler).toHaveText(NACHSEHEN);
    });
  });

  test.describe("im Detail", () => {
    async function oeffnen(page: Page, zweck = ZWECK, person = "Clara Cross") {
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/finanzen?abschnitt=forderungen");
      const name = knopf(page, `${person}, ${zweck} öffnen`), d = page.getByRole("complementary", { name: `Forderung von ${person}` });
      const verlauf = d.getByRole("list", { name: "Verlauf" });
      await name.click();
      await expect(verlauf).toContainText("Angelegt");
      return { name, d, verlauf, k: knopf(d, "Übernehmen"), stand: d.locator(".fz-detail-kopf .statusmarke"), marke: zeile(page, zweck).locator(".statusmarke") };
    }

    test("bezahlt und wieder zurück: Das Detail wechselt erst mit dem Haken", async ({ page }) => {
      await forderung(ZWECK);
      const haken = await hakenHalten(page), { d, verlauf, k, stand, marke } = await oeffnen(page);
      let gesendet = 0;
      page.on("request", (r) => { if (r.headers()["next-action"] && r.postData()?.includes("von Hand als bezahlt vermerkt")) gesendet++; });
      const vorher = await lage(k), seite = await neueSeite(page);
      await k.dblclick();
      await haken.steht();
      await seite.istDa();
      await expect(marke).toHaveText("Offen"); // sonst ordnete sich die Tabelle um, und der Knopf rutschte weg
      await expect(stand).toHaveText("Offen");
      await expect(verlauf).not.toContainText("Bezahlt");
      await expect(k).toHaveAttribute("data-stand", "erfolg");
      expect(await lage(k)).toEqual(vorher);
      await haken.weiter();
      await expect(stand).toHaveText("Bezahlt");
      await expect(marke).toHaveText("Bezahlt");
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");
      await expect(k).toHaveCount(0);
      await expect(d).toBeFocused();
      await keineMeldung(page);
      expect([buchungen(), gesendet]).toEqual(["1", 1]);

      const zurueck = knopf(d, "Zahlung zurücknehmen");
      await d.getByLabel("Grund").fill("falsche Person");
      await zurueck.click();
      await haken.steht();
      await expect(stand).toHaveText("Bezahlt");
      await expect(zurueck).toHaveAttribute("data-stand", "erfolg");
      await expect(d.getByLabel("Grund")).toHaveValue("falsche Person");
      await haken.weiter();
      await expect(stand).toHaveText("Offen");
      await expect(verlauf).toContainText("falsche Person");

      // Der Grund gehört zu der einen Buchung, nicht zur nächsten.
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await expect(d.getByLabel("Grund")).toHaveValue("");
      await keineMeldung(page);
    });

    test("der Grund einer Rücknahme gehört zu dieser einen Zahlung", async ({ page }) => {
      const id = await forderung(ZWECK), db = await alsKonto(NUTZER.admin);
      const { d, k, stand } = await oeffnen(page), grund = d.getByLabel("Grund"), zurueck = knopf(d, "Zahlung zurücknehmen");
      await k.click();
      await expect(stand).toHaveText("Bezahlt");
      await grund.fill("irrtümlich überwiesen");
      await zurueck.click();
      await expect(stand).toHaveText("Offen");
      await d.getByLabel("Wie bezahlt").selectOption("bar");
      await k.click();
      await expect(stand).toHaveText("Bezahlt");
      await expect(grund).toHaveValue("");

      // Scheitert es, bleibt er stehen. Gilt inzwischen eine andere Zahlung, nicht.
      await grund.fill("doch nicht bar");
      const aktion = await aktionenHalten(page), fehler = d.locator(".hinweis.fehler");
      await zurueck.click();
      await aktion.verliere();
      for (let i = 0; i < 2; i++) await aktion.antworte(); // die Tabelle und die Akte, beide noch mit derselben Zahlung
      await aktion.laufen();
      await expect(fehler).toContainText("Es kam keine Antwort.");
      await expect(zurueck).toBeEnabled();
      await expect(grund).toHaveValue("doch nicht bar");
      await db.rpc("zahlung_zuruecknehmen", { p_forderung: id, p_grund: "Umbuchung" }).throwOnError();
      await db.rpc("zahlung_erfassen", { p_forderung: id, p_weg: "ueberweisung" }).throwOnError();
      await zurueck.click();
      await expect(fehler).not.toContainText("Es kam keine Antwort.");
      await expect(stand).toHaveText("Bezahlt");
      await expect(grund).toHaveValue("");
      await expect(zurueck).toBeDisabled();
      expect(buchungen()).toBe("5");
    });

    test("bucht nach einer verlorenen Antwort jemand anders, bleibt das Detail nicht hinter der Tabelle zurück", async ({ page }) => {
      const id = await forderung(ZWECK), db = await alsKonto(NUTZER.admin);
      await db.rpc("zahlung_erfassen", { p_forderung: id, p_weg: "bar" }).throwOnError();
      const { d, verlauf, stand, marke } = await oeffnen(page), zurueck = knopf(d, "Zahlung zurücknehmen");
      await d.getByLabel("Grund").fill("falsche Person");
      const aktion = await aktionenHalten(page);
      await zurueck.click();
      await aktion.verliere();
      // Zwischen den beiden Anfragen für den neuen Stand steht die Forderung einmal wieder offen.
      await db.rpc("zahlung_zuruecknehmen", { p_forderung: id, p_grund: "Umbuchung" }).throwOnError();
      await aktion.antworte();
      await db.rpc("zahlung_erfassen", { p_forderung: id, p_weg: "ueberweisung" }).throwOnError();
      await aktion.unterwegs();
      await expect(zurueck).toBeDisabled(); // frei erst, wenn beide da sind
      await aktion.laufen();
      await expect(knopf(page, "CSV")).toBeEnabled();
      await expect(verlauf).toContainText("Umbuchung");
      await expect(stand).toHaveText("Bezahlt");
      await expect(marke).toHaveText("Bezahlt");
      await expect(zurueck).toBeVisible();
      expect(buchungen()).toBe("3");
    });

    test("nimmt derweil jemand anders zurück, bleibt nach dem Haken die jüngere Akte stehen", async ({ page }) => {
      const id = await forderung(ZWECK);
      const haken = await hakenHalten(page), { verlauf, k, stand, marke } = await oeffnen(page);
      const gebucht = await neueSeite(page), aktion = await aktionenHalten(page);
      await k.click();
      await aktion.antworte();
      await aktion.antworte(); // die Akte zur Buchung: bezahlt
      await haken.steht();
      await gebucht.istDa();
      const zurueck = await neueSeite(page);
      await (await alsKonto(NUTZER.admin)).rpc("zahlung_zuruecknehmen", { p_forderung: id, p_grund: "Umbuchung" }).throwOnError();
      await aktion.antworte(); // die zur neuen Seite: wieder offen, und damit lädt auch die Tabelle noch einmal
      await zurueck.istDa();
      await aktion.unterwegs(); // die nächste bleibt liegen
      await haken.weiter();
      await expect(marke).toHaveText("Offen");
      await expect(stand).toHaveText("Offen");
      await expect(verlauf).toContainText("Umbuchung");
      await aktion.laufen();
      await expect(k).toBeEnabled();
    });

    test("lädt die Akte lange, steht nie wieder der alte Stand da, und nichts geht zweimal hinaus", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} zwei`);
      const haken = await hakenHalten(page), { d, verlauf, k, stand, marke } = await oeffnen(page), aktion = await aktionenHalten(page);
      let gesendet = 0;
      page.on("request", (r) => { if (r.headers()["next-action"] && r.postData()?.includes("von Hand als bezahlt vermerkt")) gesendet++; });
      await k.click();
      await aktion.antworte();
      await aktion.unterwegs(); // die Akte, und auf sie wartet auch die Tabelle
      await expect(k).toHaveAttribute("data-stand", "laedt");
      await expect(k).toBeDisabled();
      await k.click({ force: true });
      const gebucht = await neueSeite(page);
      await aktion.antworte();
      await haken.steht();
      await gebucht.istDa();
      await aktion.unterwegs(); // die Akte zur neuen Zeile. Die zur Buchung ist schon da
      const leer = await verlauf.evaluateHandle((ol) => {
        const je = { leer: false };
        new MutationObserver(() => { je.leer ||= !ol.childElementCount; }).observe(ol, { childList: true });
        return je;
      });
      await haken.weiter();
      await expect(marke).toHaveText("Bezahlt");
      expect(await stand.innerText()).toBe("Bezahlt");
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");
      await expect(d).toBeFocused();
      expect(await leer.evaluate((je) => je.leer)).toBe(false);
      await aktion.antworte();

      // Ging derweil jemand weiter, und die Seite behält das Detail, holt Next die Tabelle selbst und die Akte zur Buchung nie.
      await knopf(page, `Clara Cross, ${ZWECK} zwei öffnen`).click();
      await aktion.antworte();
      await expect(k).toBeEnabled();
      await k.click();
      await aktion.unterwegs();
      const seite = await geheWeiter(page, "Finanzen"), zwei = zeile(page, `${ZWECK} zwei`).locator(".statusmarke");
      await aktion.antworte();
      await haken.steht();
      await seite.kommtAn();
      await expect(knopf(page, "CSV")).toBeEnabled();
      await aktion.unterwegs(); // die Akte zur neuen Zeile
      await expect(stand).toHaveText("Offen");
      await haken.weiter();
      await expect(zwei).toHaveText("Bezahlt");
      expect(await stand.innerText()).toBe("Bezahlt");
      await expect(k).toHaveCount(0);
      await aktion.antworte();
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");
      await expect(knopf(d, "Zahlung zurücknehmen")).toBeVisible();
      expect([gesendet, buchungen()]).toEqual([2, "2"]);
    });

    test("ist die nächste Seite schon da und kommt nur die Tabelle nicht neu, gilt trotzdem die neue Akte", async ({ page }) => {
      await forderung(ZWECK);
      const haken = await hakenHalten(page), { verlauf, k, stand } = await oeffnen(page), aktion = await aktionenHalten(page);
      await k.click();
      await aktion.unterwegs();
      const seite = await geheWeiter(page, "Finanzen");
      // Nach der Seite lädt Next von selbst noch einmal, hier noch vor der Buchung.
      let seiten = 0;
      const neu = page.waitForResponse((r) => r.url().includes("_rsc=") && !r.request().headers()["next-router-prefetch"] && ++seiten === 2);
      await seite.kommtAn();
      await neu;
      await aktion.antworte();
      await aktion.verliere(); // die Tabelle
      await aktion.laufen();
      await haken.steht();
      await haken.weiter();
      await expect(stand).toHaveText("Bezahlt");
      await expect(k).toHaveCount(0);
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");
      expect(buchungen()).toBe("1");
    });

    test("ein Fehler steht nicht mehr da, wenn es danach klappt, und weggeklickt kommt er nicht wieder", async ({ page }) => {
      await forderung(ZWECK);
      const { d, verlauf, k, stand, name } = await oeffnen(page), aktion = await aktionenHalten(page);
      await k.click();
      for (let i = 0; i < 3; i++) await aktion.verliere(); // die Buchung, die Tabelle und die Akte
      await expect(toast(page)).toContainText("Es kam keine Antwort.");
      await knopf(d, "Erneut versuchen").click();
      for (let i = 0; i < 2; i++) await aktion.antworte();
      await expect(k).toBeEnabled();
      await k.click();
      for (let i = 0; i < 2; i++) await aktion.antworte();
      await expect(stand).toHaveText("Bezahlt");
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");
      await expect(page.getByText("Es kam keine Antwort.")).toHaveCount(0);
      await aktion.antworte(); // die Akte zur neuen Zeile

      await d.getByLabel("Grund").fill("falsche Person");
      await knopf(d, "Zahlung zurücknehmen").click();
      await aktion.verliere();
      await aktion.antworte();
      await aktion.unterwegs(); // die Akte
      await page.getByRole("link", { name: "Beitragslauf", exact: true }).click();
      await aktion.verliere();
      await aktion.laufen();
      await expect(page.getByRole("heading", { name: `Beitragslauf ${diesesJahr()}` })).toBeVisible();
      await expect(toast(page)).toContainText("Es kam keine Antwort.");
      await toast(page).click();
      await expect(toast(page)).toHaveCount(0);
      await page.getByRole("link", { name: "Forderungen", exact: true }).click();
      await name.click();
      await expect(stand).toHaveText("Bezahlt");
      await expect(d.getByLabel("Grund")).toBeEnabled();
      await keineMeldung(page);
      expect(buchungen()).toBe("1");
    });

    test("lädt die Seite noch, bewegt sich der Knopf für den Rückweg nicht mit", async ({ page }) => {
      await forderung(ZWECK);
      const haken = await hakenHalten(page), { d, k, stand } = await oeffnen(page), seite = await seiteHalten(page);
      await k.click();
      await haken.steht();
      await haken.weiter();
      await expect(stand).toHaveText("Bezahlt");
      const zurueck = knopf(d, "Zahlung zurücknehmen");
      await expect(zurueck).toBeVisible();
      expect(await d.locator("[data-stand]").count()).toBe(0); // sonst sagte er „Wird zurückgenommen…“ an
      await seite.weiter(2); // zur Buchung und zur Akte
      await d.getByLabel("Grund").fill("falsche Person");
      await expect(zurueck).toBeEnabled();
    });

    for (const breite of [1280, 1600]) {
      test(`wer bei ${breite} px schon die nächste sucht, tippt nach dem Haken weiter`, async ({ page }) => {
        await page.setViewportSize({ width: breite, height: 900 });
        await forderung(ZWECK);
        const haken = await hakenHalten(page), { k, stand } = await oeffnen(page), suche = page.getByPlaceholder("Person oder Zweck");
        const aktion = await aktionenHalten(page);
        await k.click();
        await aktion.unterwegs();
        await suche.click();
        await page.keyboard.type("Cla");
        await k.scrollIntoViewIfNeeded();
        await aktion.laufen();
        await haken.steht();
        await haken.weiter();
        await expect(stand).toHaveText("Bezahlt");
        await page.keyboard.type("ra");
        await expect(suche).toHaveValue("Clara");
      });
    }

    test("nach einer verlorenen Antwort steht da, was gebucht ist, und kein zweiter Versuch baut auf dem alten Stand auf", async ({ page }) => {
      await forderung(ZWECK);
      const { d, verlauf, k, stand, marke } = await oeffnen(page), fehler = d.locator(".hinweis.fehler");
      const nachsehen = `Clara Cross, ${euro(1250)}: Es kam keine Antwort. Sieh im Verlauf nach, ob es schon gebucht ist, bevor du es noch einmal versuchst.`;
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await d.getByLabel("Grund").fill("Kulanz");
      const aktion = await aktionenHalten(page);
      await k.evaluate((el) => el.scrollIntoView({ block: "end" })); // unter dem Knopf wäre der Grund nicht zu sehen
      await k.click();
      await aktion.verliere(); // kam gar nicht erst an
      await expect(k).toBeDisabled();
      await aktion.laufen();
      await expect(fehler).toHaveText(nachsehen);
      await expect(fehler).toBeInViewport({ ratio: 0.4 });
      await expect(d.getByLabel("Grund")).toHaveValue("Kulanz");
      await expect(k).toBeEnabled();

      abriss.verliere("rpc/forderung_erlassen");
      await k.click();
      await expect(stand).toHaveText("Erlassen");
      await expect(marke).toHaveText("Erlassen");
      await expect(verlauf).toContainText("Kulanz");
      await expect(fehler).toHaveText(nachsehen);
      await expect(k).toHaveCount(0);
      await expect(d).toBeFocused();
      await expect(d.getByLabel("Grund")).toHaveValue(""); // gehört nicht zum Zurücknehmen
      expect(buchungen()).toBe("1");

      abriss.verliere("rpc/zahlung_zuruecknehmen");
      await d.getByLabel("Grund").fill("doch fällig");
      await knopf(d, "Erlass zurücknehmen").click();
      await expect(stand).toHaveText("Offen");
      await expect(marke).toHaveText("Offen");
      abriss.verliere("");
      await d.getByRole("radio", { name: /^Als bezahlt vermerken/ }).check();
      await k.click();
      await expect(stand).toHaveText("Bezahlt");
      await expect(page.locator(".hinweis.fehler")).toHaveCount(0);
      expect(buchungen()).toBe("3");
    });

    test("ist auch der neue Stand nicht zu holen, geht es erst mit ihm weiter", async ({ page }) => {
      await forderung(ZWECK);
      const { d, verlauf, k, stand } = await oeffnen(page), erneut = knopf(d, "Erneut versuchen"), grund = d.getByLabel("Grund");
      const nachsehen = `Clara Cross, ${euro(1250)}: Es kam keine Antwort. Sieh im Verlauf nach, ob es schon gebucht ist, bevor du es noch einmal versuchst.`;
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await grund.fill("Kulanz");
      const aktion = await aktionenHalten(page);
      await k.click();
      for (let i = 0; i < 3; i++) await aktion.verliere(); // die Buchung, die Tabelle und die Akte
      await expect(toast(page)).toHaveText(nachsehen);
      await expect(verlauf).toHaveCount(0);
      await expect(k).toBeDisabled();
      await expect(grund).toBeDisabled();
      await aktion.laufen();
      await erneut.click();
      await expect(verlauf).toContainText("Angelegt");
      await expect(erneut).toHaveCount(0);
      await expect(grund).toHaveValue("Kulanz");
      await expect(k).toBeEnabled();

      // Antwortet die Datenbank gar nicht mehr, ist auch das Detail weg. Der Grund übersteht das.
      abriss.verliere("rpc/forderung");
      await k.click();
      await expect(page.getByText("Die Finanzen ließen sich nicht laden.")).toBeVisible();
      await expect(toast(page)).toHaveText(nachsehen);
      expect(buchungen()).toBe("1");
      abriss.verliere("");
      await knopf(page, "Erneut versuchen").click();
      await knopf(page, `Clara Cross, ${ZWECK} öffnen`).click();
      await expect(stand).toHaveText("Erlassen");
    });

    test("die Handgriffe warten auf die Akte, auch beim nächsten Öffnen, und eine jüngere bleibt stehen", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} zwei`);
      const haken = await hakenHalten(page), { verlauf, k, stand } = await oeffnen(page);
      const seite = await neueSeite(page), aktion = await aktionenHalten(page);
      await k.click();
      await aktion.antworte();
      await aktion.verliere(); // die Akte zur Buchung
      await haken.steht();
      await seite.istDa();
      await aktion.antworte(); // die zur neuen Seite
      await haken.weiter();
      await expect(verlauf).toContainText("von Hand als bezahlt vermerkt");

      const zwei = knopf(page, `Clara Cross, ${ZWECK} zwei öffnen`);
      await zwei.click();
      await aktion.unterwegs();
      await expect(stand).toHaveText("Offen");
      await expect(k).toBeDisabled();
      await aktion.antworte();
      await expect(k).toBeEnabled();
    });

    test("kommt die Tabelle nicht neu, holt der nächste Klick die Seite, statt auf der alten weiterzumachen", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} zwei`);
      const { d, k, stand, marke } = await oeffnen(page), aktion = await aktionenHalten(page);
      const zwei = knopf(page, `Clara Cross, ${ZWECK} zwei öffnen`);
      abriss.verliere("rpc/zahlung_erfassen");
      await k.click();
      for (const was of ["antworte", "verliere", "antworte"] as const) await aktion[was](); // die Buchung, die Tabelle und die Akte
      await expect(stand).toHaveText("Bezahlt");
      await expect(marke).toHaveText("Offen");
      await knopf(d, "Schließen").click(); // das geht immer
      await expect(d).toHaveCount(0);
      await holtDieSeite(page, zwei, aktion);
      await expect(marke).toHaveText("Bezahlt");
      expect(buchungen()).toBe("1");
    });

    test("kommt nach einem Nein nur die Tabelle nicht neu, geht es im Detail mit dem berichtigten Grund weiter", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} zwei`);
      const { d, verlauf, k, stand, marke } = await oeffnen(page), grund = d.getByLabel("Grund"), fehler = d.locator(".hinweis.fehler");
      const aktion = await aktionenHalten(page), dieselbe = await dieselbeSeite(page);
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await grund.fill("K".repeat(501));
      await k.click();
      for (const was of ["antworte", "verliere", "antworte"] as const) await aktion[was](); // die Buchung, die Tabelle und die Akte
      await expect(fehler).toContainText("500");
      await grund.fill("Kulanz");
      await k.click();
      await aktion.laufen();
      await expect(stand).toHaveText("Erlassen");
      await expect(verlauf).toContainText("Kulanz");
      await expect(marke).toHaveText("Erlassen");

      // Mit der Buchung kam auch die Tabelle neu. Ab da holt kein Klick mehr die ganze Seite.
      await knopf(page, `Clara Cross, ${ZWECK} zwei öffnen`).click();
      await expect(stand).toHaveText("Offen");
      await expect(k).toBeEnabled();
      expect([await dieselbe(), buchungen()]).toEqual([true, "1"]);
    });

    test("bis die Tabelle neu ist, lässt sich aus der alten nichts exportieren und nichts noch einmal buchen", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} zwei`);
      const { d, k, stand, marke } = await oeffnen(page), seite = await seiteHalten(page), dieselbe = await dieselbeSeite(page);
      const csv = knopf(page, "CSV"), leiste = page.getByRole("region", { name: "Auswahl" }), bezahlt = knopf(leiste, "Als bezahlt vermerken");
      await page.getByRole("checkbox", { name: `Clara Cross, ${ZWECK} auswählen` }).check();
      abriss.verliere("rpc/zahlung_erfassen");
      await k.click();
      await expect(stand).toHaveText("Bezahlt"); // die Akte
      await expect(marke).toHaveText("Offen");
      for (const ruht of [csv, bezahlt, knopf(leiste, "Erlassen …"), knopf(leiste, "Exportieren")]) await expect(ruht).toBeDisabled();
      await seite.weiter(3);
      await expect(csv).toBeEnabled();
      expect(await marke.innerText()).toBe("Bezahlt"); // nicht gewartet: frei erst mit den neuen Zeilen
      await expect(leiste).toContainText("1 ist nicht mehr offen");
      await expect(bezahlt).toBeDisabled();

      // Nach einem Nein, zu dem alles neu kam, holt kein Klick die ganze Seite, auch nicht, solange sie noch lädt.
      abriss.verliere("");
      const grund = d.getByLabel("Grund"), anlegen = dialog(page, "Forderung von Hand");
      await knopf(page, `Clara Cross, ${ZWECK} zwei öffnen`).click();
      await seite.weiter(2); // die Akte zur neuen Tabelle und diese
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await grund.fill("K".repeat(501));
      await k.click();
      await expect(d.locator(".hinweis.fehler")).toContainText("500");
      await knopf(page, "Forderung anlegen").click();
      await expect(anlegen).toBeVisible();
      await page.keyboard.press("Escape");
      await seite.weiter(3);
      const datei = page.waitForEvent("download");
      await csv.click();
      await datei;
      await expect(grund).toHaveValue("K".repeat(501));
      expect([await dieselbe(), buchungen()]).toEqual([true, "1"]);
    });

    test("wer beim Senden schließt, liest, um welche es geht, und öffnet erst mit dem neuen Stand wieder", async ({ page }) => {
      await forderung(ZWECK);
      await forderung(`${ZWECK} andere`, 990);
      const { name, d, k, stand } = await oeffnen(page);
      const aktion = await aktionenHalten(page);
      await k.click();
      await aktion.unterwegs();
      await knopf(d, "Schließen").click();
      await expect(d).toHaveCount(0);
      await expect(name).toBeDisabled();
      await name.click({ force: true });
      await expect(d).toHaveCount(0);
      await aktion.laufen();
      await expect(toast(page)).toHaveText(`Clara Cross, ${euro(1250)}: Die Forderung ist als bezahlt vermerkt.`);
      await expect(name).toBeEnabled();
      await name.click();
      await expect(stand).toHaveText("Bezahlt");
      await expect(k).toHaveCount(0);

      // Mit dem Fehler der einen hat die andere nichts zu tun.
      abriss.verliere("rpc/forderung_stornieren");
      await knopf(page, `Clara Cross, ${ZWECK} andere öffnen`).click();
      await d.getByRole("radio", { name: /^Stornieren/ }).check();
      await d.getByLabel("Grund").fill("Test");
      await k.click();
      await expect(d.locator(".hinweis.fehler")).toContainText(`Clara Cross, ${euro(990)}: Es kam keine Antwort.`);
      await name.click();
      await expect(d.locator(".fz-wofuer")).not.toContainText("andere");
      await expect(page.locator(".hinweis.fehler")).toHaveCount(0);
    });

    test("kommt das Nein, während schon die nächste Seite lädt, steht es dort einmal, und nichts hängt", async ({ page }) => {
      nachziehen(); // Fehlen Beiträge, zeigt der Beitragslauf dafür selbst einen roten Kasten.
      await forderung(ZWECK);
      const { d, k, name } = await oeffnen(page), aktion = await aktionenHalten(page);
      await d.getByRole("radio", { name: /^Erlassen/ }).check();
      await d.getByLabel("Grund").fill("K".repeat(501));
      await k.click();
      await aktion.unterwegs();
      const seite = await geheWeiter(page, "Beitragslauf");
      await aktion.antworte();
      await aktion.laufen();
      await seite.kommtAn();
      await expect(page.getByRole("heading", { name: `Beitragslauf ${diesesJahr()}` })).toBeVisible();
      await expect(page.locator(".hinweis.fehler")).toHaveCount(1);
      await expect(toast(page)).toContainText(`Clara Cross, ${euro(1250)}: `);
      await expect(toast(page)).toContainText("500");
      await toast(page).click();
      await expect(toast(page)).toHaveCount(0);
      await page.getByRole("link", { name: "Forderungen", exact: true }).click();
      await name.click();
      await expect(k).toBeEnabled();
      await keineMeldung(page);
    });

    test("geklärt gilt es für alle Forderungen der Lastschrift, das sagt danach die Meldung", async ({ page }) => {
      const eins = await forderung(ZWECK, 1250, PERSON_ID.bernd), zwei = await forderung(`${ZWECK} zwei`, 700, PERSON_ID.bernd);
      sqlLokal(
        `begin;
         set local session_replication_role = replica;
         with e as (insert into public.einzuege (einzugstag, bezeichnung, stand, datei_pfad) values (current_date - 10, '${ZWECK}', 'abgeschlossen', 'e2e/haken.xml') returning id),
         l as (insert into public.lastschriften (einzug_id, person_id, betrag_cent, kennung, mandat_id, mandatsreferenz, mandat_erteilt_am, bankverbindung_id, stand)
           select e.id, m.person_id, 1950, '${ZWECK}', m.id, m.referenz, m.erteilt_am, m.bankverbindung_id, 'zurueckgegeben'
             from public.mandate m, e where m.person_id = '${PERSON_ID.bernd}' limit 1 returning id),
         p as (insert into public.lastschrift_posten (lastschrift_id, forderung_id, betrag_cent, gilt)
           select l.id, f.id, f.betrag_cent, false from l, public.forderungen f where f.id in ('${eins}', '${zwei}'))
         insert into public.rueckgaben (lastschrift_id, datum, grund, folge) select id, current_date, '${ZWECK}', 'melden' from l;
         commit;`, "Rückgabe zur Klärung anlegen");
      const haken = await hakenHalten(page), { d, k, stand, marke } = await oeffnen(page, ZWECK, "Bernd Block");
      await expect(stand).toHaveText("Zur Klärung");
      const seite = await neueSeite(page);
      await k.click();
      await haken.steht();
      await seite.istDa();
      await expect(stand).toHaveText("Zur Klärung");
      await expect(d.getByRole("radio", { name: /^Im nächsten Einzug erneut/ })).toBeChecked();
      await haken.weiter();
      await expect(toast(page)).toHaveText("Bernd Block: Geklärt. Was von der Lastschrift noch offen ist, lässt sich wieder einziehen.");
      await expect(stand).not.toHaveText("Zur Klärung");
      await expect(marke).not.toHaveText("Zur Klärung");
      await expect(zeile(page, `${ZWECK} zwei`).locator(".statusmarke")).not.toHaveText("Zur Klärung");
    });
  });

  test.describe("mehrere auf einmal", () => {
    async function auswaehlen(page: Page) {
      for (const n of [1, 2, 3]) await forderung(`${ZWECK} ${n}`, 1000 * n);
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/finanzen?abschnitt=forderungen&stand=offen");
      for (const n of [1, 2]) await page.getByRole("checkbox", { name: `Clara Cross, ${ZWECK} ${n} auswählen` }).check();
      const leiste = page.getByRole("region", { name: "Auswahl" });
      return { leiste, bezahlt: knopf(leiste, "Als bezahlt vermerken") };
    }

    test("Haken, dann geht die Leiste, und die Meldung zählt die abgeschickten", async ({ page }) => {
      const haken = await hakenHalten(page), { leiste, bezahlt } = await auswaehlen(page);
      await knopf(page, `Clara Cross, ${ZWECK} 1 öffnen`).click();
      await expect(page.getByRole("list", { name: "Verlauf" })).toContainText("Angelegt");
      const aktion = await aktionenHalten(page), vorher = await lage(bezahlt);
      const seite = await neueSeite(page);
      await bezahlt.dblclick();
      await aktion.unterwegs();
      await expect(leiste.locator("[data-stand]")).toHaveCount(1); // „Erlassen …“ bewegt sich nicht mit
      await page.getByRole("checkbox", { name: `Clara Cross, ${ZWECK} 3 auswählen` }).click({ force: true });
      await expect(leiste).toContainText("2 ausgewählt");
      await bezahlt.scrollIntoViewIfNeeded(); // außerhalb des Bilds gäbe es keinen Haken
      await aktion.antworte();
      await haken.steht();
      // Bezahlt stehen sie nicht mehr unter „offen“. Fielen die Zeilen jetzt schon weg, rutschte der Knopf mit dem Haken.
      await seite.istDa();
      await expect(zeile(page, `${ZWECK} 1`)).toBeVisible();
      await expect(leiste).toContainText(`2 ausgewählt · ${euro(3000)}`);
      expect(await lage(bezahlt)).toEqual(vorher);
      await expect(bezahlt).toBeInViewport(); // auch mit einer davon im Detail: Das holt sich niemand her
      await haken.weiter();
      await expect(toast(page)).toHaveText("2 Forderungen sind als bezahlt vermerkt.");
      await expect(zeile(page, `${ZWECK} 1`)).toHaveCount(0);
      await expect(leiste).toHaveCount(0);
      await aktion.antworte(); // zum neuen Stand holt das Detail seine Akte
      expect([buchungen(), aktion.anzahl()]).toEqual(["2", 2]);

      await page.getByRole("checkbox", { name: `Clara Cross, ${ZWECK} 3 auswählen` }).check();
      await knopf(leiste, "Erlassen …").click();
      await leiste.getByLabel("Grund für alle").fill("Kulanz");
      await knopf(leiste, "1 erlassen").click();
      await expect(knopf(leiste, "Zurück")).toBeDisabled(); // sonst lüde danach „Als bezahlt vermerken“
      await aktion.antworte();
      await haken.steht();
      await expect(knopf(leiste, "1 erlassen")).toHaveAttribute("data-stand", "erfolg");
      await haken.weiter();
      await expect(toast(page)).toHaveText("1 Forderung ist erlassen.");
    });

    test("nach einer verlorenen Antwort zeigt die Liste, was gebucht ist", async ({ page }) => {
      const { leiste, bezahlt } = await auswaehlen(page);
      const nachsehen = "Es kam keine Antwort. Lade die Seite neu und sieh in der Liste nach, was schon gebucht ist, bevor du es noch einmal versuchst.";
      const aktion = await aktionenHalten(page);
      await bezahlt.click();
      await aktion.verliere();
      await aktion.laufen();
      await expect(toast(page)).toHaveText(nachsehen);
      await expect(leiste).toContainText("2 ausgewählt");
      expect(buchungen()).toBe("0");

      abriss.verliere("rpc/zahlungen_erfassen");
      await page.getByRole("combobox", { name: "Stand", exact: true }).selectOption("");
      await bezahlt.click();
      await expect(zeile(page, `${ZWECK} 1`).locator(".statusmarke")).toHaveText("Bezahlt");
      await expect(toast(page)).toHaveText(nachsehen);
      await expect(leiste).toContainText("2 sind nicht mehr offen");
      await expect(bezahlt).toBeDisabled();
      expect(buchungen()).toBe("2");
    });

    test("kommt auch die Liste nicht neu, holt der nächste Klick die Seite", async ({ page }) => {
      const { leiste, bezahlt } = await auswaehlen(page), aktion = await aktionenHalten(page);
      abriss.verliere("leer rpc/zahlungen_erfassen"); // ohne Anzahl ist es kein Erfolg
      await bezahlt.click();
      await aktion.antworte();
      await aktion.verliere();
      await expect(toast(page)).toContainText("Es kam keine Antwort.");
      await expect(leiste).toContainText("2 ausgewählt");
      await holtDieSeite(page, bezahlt, aktion);
      await expect(zeile(page, `${ZWECK} 3`)).toBeVisible();
      await expect(zeile(page, `${ZWECK} 1`)).toHaveCount(0);

      for (const k of [knopf(leiste, "Erlassen …"), knopf(page, "CSV")]) {
        await page.getByRole("checkbox", { name: `Clara Cross, ${ZWECK} 3 auswählen` }).check();
        await bezahlt.click();
        for (let i = 0; i < 2; i++) await aktion.verliere(); // auch angekommen ist sie nicht
        await expect(toast(page)).toContainText("Es kam keine Antwort.");
        await holtDieSeite(page, k, aktion);
      }
      expect(buchungen()).toBe("2");
    });
  });
});

test.describe("Knopf: Haken bei Beitragsarten", () => {
  const CODE = "zz_haken", NAME = "ZZTestHaken Art";
  const aufraeumen = () => sqlLokal(
    `begin;
     set local session_replication_role = replica;
     delete from public.beitragsstaffeln where beitragsart_id in (select id from public.beitragsarten where code = '${CODE}');
     delete from public.beitragspreise where beitragsart_id in (select id from public.beitragsarten where code = '${CODE}');
     delete from public.beitragsarten where code = '${CODE}';
     commit;`, "Beitragsart wegräumen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  const teile = (page: Page, name: string) => {
    const d = dialog(page, name);
    return {
      d, speichern: knopf(d, "Änderungen speichern"), preis: d.getByLabel("Jahresbeitrag in Euro"), setzen: knopf(d, "Preis setzen"),
      staffel: d.getByRole("region", { name: "Anteil im Eintrittsjahr" }), meldung: d.locator(".hinweis:visible"),
    };
  };
  const zeile = (page: Page) => page.getByRole("list", { name: "Beitragsarten" }).getByRole("button").filter({ hasText: NAME });

  async function angelegt(page: Page) {
    const { error } = await (await alsKonto(NUTZER.admin)).rpc("beitragsart_speichern", { p_id: null as unknown as string, p_daten: { code: CODE, name: NAME } });
    if (error) throw error;
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/beitraege");
    await zeile(page).click();
    return teile(page, NAME);
  }

  test("anlegen: Haken; ohne Antwort erst nachsehen", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/beitraege");
    const neu = knopf(page, "Neue Beitragsart"), d = dialog(page, "Neue Beitragsart"), k = knopf(d, "Beitragsart anlegen");
    const ausfuellen = async () => {
      await neu.click();
      await d.getByLabel("Code").fill(CODE);
      await d.getByLabel("Name").fill(NAME);
    };
    await ausfuellen();
    let aktion = await aktionenHalten(page);
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(zeile(page)).toBeVisible();
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await keineMeldung(page);
    expect(aktion.anzahl()).toBe(1);
    await aktion.laufen();

    aufraeumen();
    await page.reload();
    await ausfuellen();
    aktion = await aktionenHalten(page);
    abriss.verliere("rpc/beitragsart_speichern");
    await k.click();
    await aktion.antworte();
    await expect(d.locator(".hinweis.fehler")).toHaveText(`${NAME}: Es kam keine Antwort. Die Beitragsart kann trotzdem schon angelegt sein: Sieh in einem neuen Tab in der Liste nach, bevor du sie noch einmal anlegst.`);
    await expect(d.getByLabel("Name")).toHaveValue(NAME);
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();
    await expect(neu).toBeDisabled();
    await aktion.laufen();
    await expect(zeile(page)).toBeVisible();
    await expect(neu).toBeEnabled();
    await keineMeldung(page);
  });

  test("Name, Preis und Anteil: Haken am geklickten Knopf, das Blatt bleibt bis dahin, wie es war", async ({ page }) => {
    const haken = await hakenHalten(page), { d, speichern, preis, setzen, staffel } = await angelegt(page);
    const jahr = diesesJahr() + 1;
    const wechselt = async (k: Locator, liste: RegExp, danach?: string) => {
      const vorher = await lage(k);
      await k.click();
      await haken.steht();
      await expect(zeile(page)).toHaveText(liste);
      await expect(k).toHaveAttribute("data-stand", "erfolg");
      await expect(d.locator("[data-stand]")).toHaveCount(1);
      expect(await lage(k)).toEqual(vorher);
      await haken.weiter();
      await expect(page.getByRole("dialog")).toHaveCount(0);
      if (danach) {
        await expect(toast(page)).toHaveText(danach);
        await toast(page).click();
        await expect(toast(page)).toHaveCount(0);
      } else await keineMeldung(page);
      await zeile(page).click();
    };
    await preis.fill("viel");
    await setzen.click();
    await expect(d.locator(".hinweis.fehler")).toContainText("kein gültiger Betrag");
    await preis.fill("123,45");
    await wechselt(setzen, new RegExp(`123,45\\s€ ab ${jahr}`), `${NAME}: Preis ab ${jahr} auf ${euro(12345)} gesetzt.`);
    await d.getByLabel("Gilt ab Jahr").fill(String(jahr + 2));
    await preis.fill("130");
    await wechselt(setzen, new RegExp(`123,45\\s€ ab ${jahr}`), `${NAME}: Preis ab ${jahr + 2} auf ${euro(13000)} gesetzt.`); // steht noch nicht in der Liste
    await knopf(staffel, "Zeile hinzufügen").click();
    await staffel.getByLabel("Anteil in %").fill("50");
    await wechselt(knopf(staffel, "Anteil speichern"), /50\s%/);
    await knopf(staffel, "Zeile 1 entfernen").click();
    await wechselt(knopf(staffel, "Anteil speichern"), /^((?!%).)*$/s); // ohne Zeile gäbe es den Knopf gar nicht mehr
    await expect(staffel.getByRole("group")).toHaveCount(0);
    await d.getByLabel("Name").fill(`${NAME} neu`);
    await wechselt(speichern, new RegExp(`${NAME} neu`)); // die Überschrift heißt bis zum Schluss wie vorher
    await expect(dialog(page, `${NAME} neu`)).toBeVisible();
  });

  test("steht woanders noch ein Entwurf, bleibt das Blatt offen, und Escape fragt danach", async ({ page }) => {
    await hakenHalten(page); // ein Haken bliebe hier stehen
    const { d, speichern, preis, setzen, meldung } = await angelegt(page);
    await d.getByLabel("Beschreibung").fill("ZZTest Text");
    await preis.fill("99,00");
    await speichern.click();
    await expect(meldung).toHaveText(`${NAME}: Beitragsart gespeichert.`);
    await expect(preis).toHaveValue("99,00");
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Weiter bearbeiten").click();
    await d.getByLabel("Beschreibung").fill("ZZTest anderer Text");
    await setzen.click();
    await expect(meldung).toHaveText(`${NAME}: Preis ab ${diesesJahr() + 1} auf ${euro(9900)} gesetzt.`);
    await expect(preis).toHaveValue("");
    await expect(d.getByLabel("Beschreibung")).toHaveValue("ZZTest anderer Text");
    await page.keyboard.press("Escape");
    await expect(dialog(page, "Eingaben verwerfen?")).toBeVisible();
  });

  test("was jemand nach dem Speichern ändert, während die Seite noch lädt, geht mit dem nächsten Speichern nicht verloren", async ({ page }) => {
    const { d, speichern, preis, setzen, staffel, meldung } = await angelegt(page), seite = await seiteHalten(page);
    const text = d.getByLabel("Beschreibung"), jahr = diesesJahr() + 1;
    await preis.fill("92,00");
    await knopf(staffel, "Zeile hinzufügen").click();
    await staffel.getByLabel("Anteil in %").fill("50");
    await knopf(staffel, "Anteil speichern").click();
    await expect(meldung).toHaveText(`${NAME}: Anteil im Eintrittsjahr gespeichert.`);
    await knopf(staffel, "Zeile 1 entfernen").click();
    await seite.weiter();
    await setzen.click();
    await expect(meldung).toHaveText(`${NAME}: Preis ab ${jahr} auf ${euro(9200)} gesetzt.`);
    await seite.weiter();
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Weiter bearbeiten").click();
    await knopf(staffel, "Anteil speichern").click();
    await expect(d).toHaveCount(0);
    await seite.weiter();

    await zeile(page).click();
    await preis.fill("93,00");
    await text.fill("ZZTest Text");
    await speichern.click();
    await expect(meldung).toHaveText(`${NAME}: Beitragsart gespeichert.`);
    await text.fill("");
    await seite.weiter();
    await setzen.click();
    await expect(meldung).toHaveText(`${NAME}: Preis ab ${jahr} auf ${euro(9300)} gesetzt.`);
  });

  test("nach einer schnellen Korrektur steht nirgends mehr der erste Preis", async ({ page }) => {
    const { d, preis, setzen, meldung } = await angelegt(page), jahr = diesesJahr() + 1;
    await preis.fill("95,00");
    await setzen.click();
    await expect(toast(page)).toHaveText(`${NAME}: Preis ab ${jahr} auf ${euro(9500)} gesetzt.`);
    await zeile(page).click();
    expect(await toast(page).count()).toBe(0); // nicht gewartet: Nach 4 s ginge er von selbst
    await d.getByLabel("Beschreibung").fill("ZZTest Text");
    await preis.fill("99,00");
    await setzen.click();
    await expect(meldung).toHaveText(`${NAME}: Preis ab ${jahr} auf ${euro(9900)} gesetzt.`);
  });

  test("stilllegen: gleich zu, die Meldung nennt die Art, auch ohne Antwort", async ({ page }) => {
    await hakenHalten(page);
    const { d, preis, meldung } = await angelegt(page);
    await knopf(d, "Stilllegen").click();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toHaveText(`${NAME}: Beitragsart stillgelegt.`);
    await zeile(page).click();
    abriss.verliere("rpc/beitragsart_aktiv_setzen");
    await knopf(d, "Wieder anbieten").click();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toContainText(`${NAME}: Keine Verbindung zum Server.`);
    await expect(zeile(page).locator(".statusmarke")).toHaveCount(0);
    await zeile(page).click();
    await expect(d.locator(".hinweis")).toHaveCount(0);

    // Vom ersten Ergebnis ist auch dann nichts übrig, wenn das Blatt wegen eines Entwurfs offen blieb.
    abriss.verliere("");
    await preis.fill("99,00");
    await knopf(d, "Stilllegen").click();
    await expect(meldung).toHaveText(`${NAME}: Beitragsart stillgelegt.`);
    await preis.fill("");
    abriss.verliere("rpc/beitragsart_aktiv_setzen");
    await knopf(d, "Wieder anbieten").click();
    await expect(d).toHaveCount(0);
    await expect(toast(page)).toContainText("Keine Verbindung zum Server.");
    await expect(page.getByText("Beitragsart stillgelegt.")).toHaveCount(0);
  });

  test("ohne Antwort bleibt der Entwurf, und das nächste Blatt zeigt, was gespeichert ist", async ({ page }) => {
    const { d, speichern } = await angelegt(page), aktion = await aktionenHalten(page), text = d.getByLabel("Beschreibung");
    await text.fill("ZZTest gespeichert");
    abriss.verliere("rpc/beitragsart_speichern");
    await speichern.click();
    await aktion.antworte();
    await expect(d.locator(".hinweis.fehler")).toContainText(`${NAME}: Keine Verbindung zum Server.`);
    await expect(text).toHaveValue("ZZTest gespeichert");
    await page.keyboard.press("Escape");
    await knopf(dialog(page, "Eingaben verwerfen?"), "Verwerfen").click();
    await expect(zeile(page)).toBeDisabled();
    // Kommt auch der neue Stand nicht, geht mit dem alten kein Blatt mehr auf: Der nächste Klick holt die Seite.
    await aktion.verliere();
    await expect(zeile(page)).toBeEnabled();
    await holtDieSeite(page, zeile(page), aktion);
    await zeile(page).click();
    await expect(text).toHaveValue("ZZTest gespeichert");
  });
});

test.describe("Knopf: Haken bei den Läufen", () => {
  const CODE = "zz_haken_lauf", NACHNAME = "ZZTestHakenLauf", MONAT = "2021-03-01";
  /** Zwei eigene Mitglieder: Die Seite zählt nur, was bei ihnen fehlt, alle anderen sind berechnet. */
  let mitglieder: string[] = [];
  const leute = `(select id from public.personen where nachname like '${NACHNAME}%')`;
  const unsere = `(select m.id from public.mitgliedschaften m join public.personen p on p.id = m.person_id where p.nachname like '${NACHNAME}%')`;
  /** Dem Mitglied fehlt der Beitrag dieses Jahres wieder. */
  const fehlt = (person: string, art = "erwachsener") => sqlLokal(
    `begin;
     set local session_replication_role = replica;
     delete from public.forderungen where art = 'beitrag' and person_id = '${person}';
     delete from public.beitragszuordnungen where mitgliedschaft_id in (select id from public.mitgliedschaften where person_id = '${person}');
     insert into public.beitragszuordnungen (mitgliedschaft_id, beitragsart_id, gueltig_ab)
       select m.id, a.id, m.beginn from public.mitgliedschaften m, public.beitragsarten a where m.person_id = '${person}' and a.code = '${art}';
     commit;`, "Der Beitrag fehlt wieder");
  const erzeugt = () => sqlWert(
    `select count(*) || ' über ' || coalesce(sum(betrag_cent), 0) from public.forderungen where art = 'beitrag' and mitgliedschaft_id in ${unsere}`, "Beiträge zählen");
  const aufraeumen = () => sqlLokal(
    `begin;
     set local session_replication_role = replica;
     delete from public.forderungen where person_id in ${leute};
     delete from public.entnahmen where person_id in ${leute};
     delete from public.abrechnungsmonate where monat = '${MONAT}';
     delete from public.beitragszuordnungen where mitgliedschaft_id in ${unsere};
     delete from public.beitragsarten where code = '${CODE}';
     commit;`, "Beiträge und Getränke der Testmitglieder wegräumen");
  const preisVon = (art: string) => Number(sqlWert(
    `select private.beitragspreis(id, extract(year from private.heute())::integer) from public.beitragsarten where code = '${art}'`, "Preis lesen"));
  let preis = 0, EINE = "";
  const SATZ = "Es kam keine Antwort. Die Forderungen können trotzdem schon erzeugt sein. Lade die Seite neu und sieh unter "
    + `„Beitragslauf ${diesesJahr()}“ nach, was noch fehlt.`;
  const NEIN = "Das dürfen nur Vorstand und App Admin.";
  /** Die Datenbank lehnt den Lauf ab, den `aktion` gerade festhält. */
  async function lehntAb(aktion: Awaited<ReturnType<typeof aktionenHalten>>) {
    const vorstand = (sql: string) => sqlLokal(`begin; set local session_replication_role = replica; ${sql} commit;`, "Rolle Vorstand");
    await aktion.unterwegs();
    vorstand(`delete from public.rollen where person_id = '${PERSON_ID.vorstand}' and rolle = 'vorstand';`);
    try {
      await aktion.antworte();
    } finally {
      vorstand(`insert into public.rollen (person_id, rolle) values ('${PERSON_ID.vorstand}', 'vorstand');`);
    }
  }

  test.beforeAll(async () => {
    const supabase = await alsKonto(NUTZER.admin);
    mitglieder = [];
    preis = preisVon("erwachsener");
    EINE = `1 Forderung über ${euro(preis)}`;
    for (const vorname of ["Erste", "Zweite"]) {
      const nachname = testName("HakenLauf");
      const { data, error } = await supabase.rpc("person_anlegen", {
        p_daten: { vorname, nachname, geschlecht: "divers", geburtsdatum: "1990-05-17", email: `${vorname}.${nachname}@example.com`.toLowerCase() },
        p_mitgliedschaft: { beginn: "2020-01-01" },
      });
      if (error) throw error;
      mitglieder.push(data);
    }
  });
  test.beforeEach(() => {
    aufraeumen();
    nachziehen();
    fehlt(mitglieder[0]!);
  });
  test.afterEach(aufraeumen);
  test.afterAll(() => sqlLokal(`update public.mitgliedschaften set ende = current_date - 1 where id in ${unsere}`, "Austritt eintragen"));

  async function karteOeffnen(page: Page) {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/finanzen?abschnitt=beitraege");
    const karte = page.locator("section.karte").filter({ hasText: "Stand der Beiträge" });
    return { karte, nochmal: knopf(karte, "Jetzt nachziehen"), erzeugen: knopf(karte, `${EINE} erzeugen`) };
  }

  test("Beiträge nachziehen: Haken bei genau der angekündigten Zahl und Summe, bis dahin bleibt alles stehen", async ({ page }) => {
    const haken = await hakenHalten(page), { karte, nochmal, erzeugen } = await karteOeffnen(page), aktion = await aktionenHalten(page);
    const hinweis = page.getByText("1 Person hat kein gültiges SEPA-Mandat.");
    await nochmal.click();
    const vorher = await lage(erzeugen);
    await expect(hinweis).toBeVisible();
    await erzeugen.dblclick();
    await aktion.unterwegs();
    await expect(knopf(karte, "Doch nicht")).toBeDisabled();
    await aktion.antworte();
    await haken.steht();
    expect(await toast(page).count()).toBe(0); // nicht warten: Ein Erfolg ginge nach 4 s von selbst
    await expect(page.locator(".kennzahl").first()).toContainText("0"); // die Seite ist schon neu
    await expect(knopf(karte, "Doch nicht")).toBeDisabled();
    await expect(erzeugen).toBeVisible();
    await expect(hinweis).toBeVisible();
    expect(await lage(erzeugen)).toEqual(vorher);
    await haken.weiter();
    await expect(karte).toContainText("ist alles berechnet");
    await expect(hinweis).toHaveCount(0);
    await expect(toast(page)).toHaveText(`${EINE} erzeugt.`);
    expect([erzeugt(), aktion.anzahl()]).toEqual([`1 über ${preis}`, 1]);
  });

  test("wer beim Senden das Jahr wechselt, sieht alles vom neuen, und der Toast nennt das Ergebnis", async ({ page }) => {
    await hakenHalten(page); // ein Haken hielte die alte Karte fest
    const { karte, nochmal, erzeugen } = await karteOeffnen(page), aktion = await aktionenHalten(page), jahr = diesesJahr() + 1;
    await nochmal.click();
    await erzeugen.click();
    await aktion.unterwegs();
    await page.getByRole("link", { name: `${jahr} ›` }).click();
    await aktion.laufen();
    await expect(page.getByRole("heading", { name: `Beitragslauf ${jahr}` })).toBeVisible();
    await expect(karte).toContainText(`Die Beiträge für ${jahr} entstehen von selbst`);
    await expect(toast(page)).toHaveText(`${EINE} erzeugt.`);
  });

  test("lädt die Seite nach dem Haken noch, lässt sich so lange nichts noch einmal nachziehen", async ({ page }) => {
    const haken = await hakenHalten(page), { karte, nochmal, erzeugen } = await karteOeffnen(page), seite = await seiteHalten(page);
    await nochmal.click();
    await erzeugen.click();
    await haken.steht();
    await haken.weiter();
    await expect(toast(page)).toHaveText(`${EINE} erzeugt.`);
    await expect(nochmal).toBeDisabled();
    await seite.weiter(1);
    await expect(karte).toContainText("ist alles berechnet");
  });

  test("kommt es anders als angekündigt, nennt die Meldung sofort, was entstanden ist, ohne Haken", async ({ page }) => {
    await hakenHalten(page); // ein Haken bliebe hier stehen
    const { karte, nochmal, erzeugen } = await karteOeffnen(page), fertig = () => expect(karte.getByRole("button")).toHaveCount(0);
    await nochmal.click();
    nachziehen(); // jemand anderes ist schneller
    await erzeugen.click();
    await expect(toast(page)).toHaveText("Es wurde keine neue Forderung erzeugt.");
    await fertig();

    fehlt(mitglieder[0]!);
    await page.reload();
    await nochmal.click();
    fehlt(mitglieder[1]!);
    await erzeugen.click();
    await expect(toast(page)).toHaveText(`2 Forderungen über ${euro(2 * preis)} erzeugt.`);
    await fertig();
    expect(erzeugt()).toBe(`2 über ${2 * preis}`);

    // Gleich viele, aber eine andere Summe.
    fehlt(mitglieder[0]!);
    await page.reload();
    await nochmal.click();
    fehlt(mitglieder[0]!, "erwachsener_passiv");
    await erzeugen.click();
    await expect(toast(page)).toHaveText(`1 Forderung über ${euro(preisVon("erwachsener_passiv"))} erzeugt.`);
    await fertig();

    // Zahl und Summe stimmen, aber eine Mitgliedschaft bekommt keinen Beitrag.
    sqlLokal(`insert into public.beitragsarten (code, name) values ('${CODE}', 'ZZTest ohne Preis')`, "Beitragsart ohne Preis");
    fehlt(mitglieder[0]!);
    fehlt(mitglieder[1]!, CODE);
    await page.reload();
    await nochmal.click();
    await erzeugen.click();
    await expect(toast(page)).toHaveText(`${EINE} erzeugt. 1 Mitgliedschaft ohne Preis ausgelassen.`);
    await fertig();
  });

  test("nach einem Nein geht es gleich weiter, ohne auf den neuen Stand zu warten", async ({ page }) => {
    // Hängt der Lauf an einem anderen fest und bricht ab, hinge die Vorschau dahinter genauso, und die Seite ginge verloren.
    const haken = await hakenHalten(page), { nochmal, erzeugen } = await karteOeffnen(page), aktion = await aktionenHalten(page);
    await nochmal.click();
    await erzeugen.click();
    await lehntAb(aktion);
    await expect(toast(page)).toHaveText(NEIN);
    await expect(nochmal).toBeEnabled();
    expect([erzeugt(), aktion.anzahl()]).toEqual(["0 über 0", 1]);
    await nochmal.click();
    await erzeugen.click();
    await aktion.antworte();
    await haken.steht();
    await expect(toast(page)).toHaveCount(0);
    await haken.weiter();
    await expect(toast(page)).toHaveText(`${EINE} erzeugt.`);
  });

  test("ohne Antwort zeigt die Karte, was noch fehlt, und erst mit neuen Daten geht es weiter", async ({ page }) => {
    await hakenHalten(page);
    const { karte, nochmal, erzeugen } = await karteOeffnen(page), aktion = await aktionenHalten(page);
    await nochmal.click();
    await erzeugen.click();
    await aktion.verliere();
    await aktion.verliere(); // auch der neue Stand kommt nicht
    await expect(toast(page)).toHaveText(SATZ);
    await expect(erzeugen).toHaveCount(0);
    expect(erzeugt()).toBe("0 über 0");
    // Mit neuen Daten geht es weiter, auch ohne die ganze Seite neu zu holen.
    const dieselbe = await dieselbeSeite(page), jahr = diesesJahr();
    await page.getByRole("link", { name: `${jahr + 1} ›` }).click();
    await expect(karte).toContainText(`Die Beiträge für ${jahr + 1} entstehen von selbst`);
    await page.getByRole("link", { name: `‹ ${jahr}`, exact: true }).click();
    await nochmal.click();
    await expect(erzeugen).toBeVisible();
    expect(await dieselbe()).toBe(true);
    await erzeugen.click();
    await aktion.verliere();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(SATZ);
    await holtDieSeite(page, nochmal, aktion);
  });

  test("ist der Lauf durch und nur die Antwort fehlt, steht kein Haken, und die Karte zeigt den neuen Stand", async ({ page }) => {
    await hakenHalten(page);
    const { karte, nochmal, erzeugen } = await karteOeffnen(page);
    // Abgerissen, von unterwegs (502) oder ohne die Zeile mit Zahl und Summe.
    for (const art of ["", "502 ", "leer "]) {
      abriss.verliere(`${art}rpc/beitraege_nachziehen_jetzt`);
      fehlt(mitglieder[0]!);
      await page.reload();
      await nochmal.click();
      await erzeugen.click();
      await expect(toast(page)).toHaveText(SATZ);
      await expect(karte).toContainText("ist alles berechnet");
      expect(erzeugt()).toBe(`1 über ${preis}`);
    }
  });

  test.describe("Monatslauf", () => {
    let automatik = "true";
    const MONATSLAUF = "Der Monatslauf ist durch. Ist ein Schritt gescheitert, steht es in deinen Benachrichtigungen.";
    // Sonst legte er einen Einzug an, der die Tests danach stört.
    test.beforeEach(() => {
      automatik = sqlWert("select wert from public.einstellungen where schluessel = 'einzug.automatisch'", "Automatik lesen") || "true";
      sqlLokal("update public.einstellungen set wert = 'false' where schluessel = 'einzug.automatisch'", "Automatik aus");
    });
    test.afterEach(() => sqlLokal(`update public.einstellungen set wert = '${automatik}' where schluessel = 'einzug.automatisch'`, "Automatik zurück"));

    async function oeffnen(page: Page) {
      await anmelden(page, NUTZER.vorstand);
      await page.goto("/admin/getraenke");
      const frage = dialog(page, "Monatslauf jetzt starten");
      return { ausloeser: knopf(page, "Monatslauf jetzt starten"), frage, k: knopf(frage, "Ja, starten") };
    }

    test("Haken in der Rückfrage, und bis dahin startet kein zweiter", async ({ page }) => {
      const haken = await hakenHalten(page), { ausloeser, frage, k } = await oeffnen(page), aktion = await aktionenHalten(page);
      await ausloeser.click();
      await k.dblclick();
      await aktion.unterwegs();
      await expect(knopf(frage, "Abbrechen")).toBeDisabled();
      await aktion.antworte();
      await haken.steht();
      expect(await toast(page).count()).toBe(0);
      await expect(frage).toBeVisible();
      await haken.weiter();
      await expect(frage).toHaveCount(0);
      await expect(toast(page)).toHaveText(MONATSLAUF);
      await expect(ausloeser).toBeEnabled();
      expect([erzeugt(), aktion.anzahl()]).toEqual([`1 über ${preis}`, 1]);
    });

    test("wer die Rückfrage beim Senden schließt, liest das Ergebnis auf der Seite", async ({ page }) => {
      const { ausloeser, frage, k } = await oeffnen(page), aktion = await aktionenHalten(page);
      await ausloeser.click();
      await k.click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await expect(frage).toHaveCount(0);
      await expect(ausloeser).toBeDisabled();
      await aktion.antworte();
      await expect(toast(page)).toHaveText(MONATSLAUF);
      await expect(ausloeser).toBeEnabled();
    });

    test("wer beim Senden zu den Forderungen weitergeht, sieht dort die neuen", async ({ page }) => {
      const { ausloeser, frage, k } = await oeffnen(page), aktion = await aktionenHalten(page);
      await ausloeser.click();
      await k.click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await expect(frage).toHaveCount(0);
      // Ihre Seite ist fertig geladen, bevor der Lauf beginnt. Next holt sie in Teilen und bricht jeden ab, sobald er gelesen ist.
      const offen = new Set<Request>();
      let begonnen = false;
      page.on("request", (r) => { if (r.method() === "GET" && r.url().includes("abschnitt=forderungen")) begonnen = !!offen.add(r); });
      for (const ende of ["requestfinished", "requestfailed"] as const) page.on(ende as "requestfinished", (r) => offen.delete(r));
      await page.getByRole("link", { name: "Forderungen", exact: true }).click();
      await expect.poll(() => begonnen && !offen.size).toBe(true);
      await aktion.laufen();
      await expect(toast(page)).toHaveText(MONATSLAUF);
      await expect(page.getByRole("row").filter({ hasText: NACHNAME })).toContainText(euro(preis));
    });

    test("fehlt die Antwort, während schon die Forderungen laden, zeigen sie den neuen Stand, und nichts hängt", async ({ page }) => {
      const { ausloeser, frage, k } = await oeffnen(page), aktion = await aktionenHalten(page), dieselbe = await dieselbeSeite(page);
      abriss.verliere("rpc/monatslauf_jetzt");
      await ausloeser.click();
      await k.click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await expect(frage).toHaveCount(0);
      const seite = await geheWeiter(page, "Forderungen"); // so, wie sie vor dem Lauf waren
      await aktion.antworte();
      await aktion.laufen();
      await seite.kommtAn();
      const neue = page.getByRole("row").filter({ hasText: NACHNAME });
      await expect(neue).toContainText(euro(preis));
      await expect(page.locator(".hinweis.fehler")).toHaveCount(1);
      await expect(toast(page)).toHaveText("Es kam keine Antwort. Der Monatslauf kann trotzdem durch sein. Ein zweiter bucht nichts doppelt.");
      await neue.getByRole("button", { name: /öffnen$/ }).click();
      await expect(page.getByRole("list", { name: "Verlauf" })).toContainText("Angelegt");
      expect(await dieselbe()).toBe(true);
    });

    test("kommen Antwort und neuer Stand nicht, holt der Klick auf einen Monat die ganze Seite", async ({ page }) => {
      sqlLokal(
        `begin;
         set local session_replication_role = replica;
         insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, monat, angelegt_am)
           select '${mitglieder[0]}', id, 1, 150, 'theke', '${MONAT}', '${MONAT} 18:00+01' from public.getraenke limit 1;
         commit;
         select private.getraenke_abrechnen(private.heute());`, "Getränkemonat abrechnen");
      const { ausloeser, k } = await oeffnen(page), aktion = await aktionenHalten(page);
      await ausloeser.click();
      await k.click();
      await aktion.verliere();
      await aktion.verliere();
      await expect(toast(page)).toContainText("Es kam keine Antwort.");
      await holtDieSeite(page, page.getByRole("button", { name: /März 2021/ }), aktion);
      await expect(page.getByRole("dialog")).toHaveCount(0);
    });

    test("ohne Antwort sagt die Meldung, was ein zweiter Lauf tut, nach einem Nein geht es gleich weiter", async ({ page }) => {
      await hakenHalten(page);
      const { ausloeser, frage, k } = await oeffnen(page), aktion = await aktionenHalten(page);
      await ausloeser.click();
      await k.click();
      await lehntAb(aktion);
      await expect(toast(page)).toHaveText(NEIN);
      await expect(ausloeser).toBeEnabled();
      expect(aktion.anzahl()).toBe(1);
      await aktion.laufen();
      for (const art of ["", "502 ", "leer "]) {
        abriss.verliere(`${art}rpc/monatslauf_jetzt`);
        fehlt(mitglieder[0]!);
        await ausloeser.click();
        await k.click();
        await expect(frage).toHaveCount(0);
        await expect(toast(page)).toHaveText("Es kam keine Antwort. Der Monatslauf kann trotzdem durch sein. Ein zweiter bucht nichts doppelt.");
        expect(erzeugt()).toBe(`1 über ${preis}`);
        await toast(page).click();
        await expect(toast(page)).toHaveCount(0);
      }
    });
  });
});
