import { expect, test, type Locator, type Page } from "@playwright/test";
import { chargeKindsText } from "@tcm/core";
import {
  ABRISS_URL, aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, seiteHalten, serverMitAbriss,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Der Haken vor dem Wechsel beim Lastschrift-Einzug (docs/design/bewegung.md, Abschnitt 3).
 * Der Baustein selbst steht in knopf-haken.spec.ts. Hier geht es um echte Abbuchungen: Hinaus geht nur, was in der
 * Rückfrage stand, nichts entsteht zweimal, und nach einer verlorenen Antwort zeigt die Seite, was in der Datenbank steht.
 */

let abriss: Awaited<ReturnType<typeof serverMitAbriss>>;
test.use({ baseURL: ABRISS_URL });
test.beforeAll(async () => { abriss = await serverMitAbriss(); });
test.beforeEach(() => abriss.verliere(""));
test.afterAll(() => abriss?.ende());

const ZWECK = "ZZTestEinzug";
const toast = (page: Page) => page.locator(".toast-ort .hinweis");
/** Die Zeile über dem Einzug, die stehen bleibt. */
const zeile = (page: Page) => page.locator(".lastschriftlauf > .hinweis.erfolg");
const dialog = (page: Page, name: string) => page.getByRole("dialog", { name, exact: true });
const knopf = (wo: Page | Locator, name: string | RegExp) => wo.getByRole("button", { name, exact: true });
const lage = (k: Locator) => k.evaluate((el: HTMLElement) => [el.offsetLeft, el.offsetTop, el.offsetWidth, el.offsetHeight]);
/** Einmal gezählt und nicht gewartet: Ein überflüssiger Toast ginge nach 4 s von selbst. */
const keineMeldung = async (page: Page) => expect(await page.locator(".hinweis.erfolg:visible, .hinweis.fehler:visible").count()).toBe(0);
/** Geschütztes Leerzeichen wie in formatCents. */
const euro = (cent: number) => new Intl.NumberFormat("de-DE", { style: "currency", currency: "EUR" }).format(cent / 100);
const umfang = (n: number, cent: number) => `${n} ${n === 1 ? "Lastschrift" : "Lastschriften"}, ${euro(cent)}`;
const deutsch = (iso: string) => iso.split("-").reverse().join(".");

/** Holt den neuen Stand, ohne die Seite zu verlassen. */
const neuLaden = (page: Page) => page.evaluate(() => (window as unknown as { next: { router: { refresh: () => void } } }).next.router.refresh());

/** Hält die Seite hinter einem Link zurück: Sie lädt noch, wenn die Antwort kommt. */
async function linkHalten(page: Page, dorthin: (url: URL) => boolean) {
  let da = () => {}, weiter = () => {};
  const angefragt = new Promise<void>((r) => { da = r; }), frei = new Promise<void>((r) => { weiter = r; });
  await page.route(dorthin, async (route) => {
    const kopf = route.request().headers();
    if (kopf["next-action"] || kopf["next-router-prefetch"]) return route.fallback();
    da();
    await frei;
    await route.fallback();
  });
  return { angefragt, weiter };
}

let seit = "";
const aufraeumen = () => sqlLokal(
  `begin;
   set local session_replication_role = replica;
   create temp table e on commit drop as select id from public.einzuege where bezeichnung like '${ZWECK}%';
   create temp table l on commit drop as select id from public.lastschriften where einzug_id in (select id from e);
   delete from public.rueckgaben where lastschrift_id in (select id from l);
   delete from public.lastschrift_posten where lastschrift_id in (select id from l);
   delete from public.lastschriften where id in (select id from l);
   delete from public.einzuege where id in (select id from e);
   delete from public.zahlungen where forderung_id in (select id from public.forderungen where bezeichnung like '${ZWECK}%');
   delete from public.forderungen where bezeichnung like '${ZWECK}%';
   delete from public.benachrichtigungen where art::text like 'lastschrift%' and angelegt_am >= '${seit}';
   commit;`, "Einzüge wegräumen");
test.beforeEach(() => { seit = sqlWert("select clock_timestamp()", "Beginn merken"); aufraeumen(); });
test.afterEach(aufraeumen);

async function forderung(cent: number, person: string = PERSON_ID.vorstand, zweck = ZWECK, art: "sonstiges" | "gastgebuehr" | "veranstaltung" = "sonstiges") {
  const { error } = await (await alsKonto(NUTZER.admin)).rpc("forderung_anlegen", {
    p_person: person, p_art: art, p_betrag_cent: cent, p_bezeichnung: zweck,
  });
  if (error) throw error;
}
/** Wie aus einem zweiten Fenster: ein Einzug über alles, was `forderung` anlegt. */
async function einziehen() {
  const db = await alsKonto(NUTZER.admin);
  const { data: tag } = await db.rpc("naechster_einzugstag").throwOnError();
  const { data: id } = await db.rpc("einzug_vorbereiten", { p_einzugstag: tag!, p_arten: ["sonstiges", "gastgebuehr"], p_bezeichnung: ZWECK }).throwOnError();
  return { id: id!, tag: tag! };
}
const einzuege = () => sqlWert(`select count(*) from public.einzuege where bezeichnung like '${ZWECK}%'`, "Einzüge zählen");
const nachrichten = (art: string, person: string = PERSON_ID.vorstand) => sqlWert(
  `select count(*) from public.benachrichtigungen where art = '${art}' and betrifft_id = '${person}' and angelegt_am >= '${seit}'`, "Nachrichten zählen");
const inDerDatenbank = (id: string) => sqlWert(
  `select stand || ' ' || coalesce(datei_pfad, '-') || ' ' || anzahl || ' ' || summe_cent from public.einzuege where id = '${id}'`, "Einzug lesen");

test.describe("Knopf: Haken beim Ankündigen", () => {
  const NACHSEHEN = (tag: string) => `Einzug am ${deutsch(tag)}: Es kam keine Antwort. Sieh unter „Einzüge“ nach, ob der Einzug schon da ist, bevor du es noch einmal versuchst.`;

  async function oeffnen(page: Page, alleArten = false) {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/finanzen?abschnitt=einzuege");
    // Ohne neu zu laden: Sonst verließe „Zurück“ die App.
    await expect(async () => {
      await page.evaluate((wohin) => (window as unknown as { next: { router: { push: (wohin: string) => void } } }).next.router.push(wohin), `/admin/finanzen/einzuege/neu${alleArten ? "" : "?art=sonstiges"}`);
    }).toPass();
    const fuss = page.getByRole("region", { name: "Ankündigen" }), d = dialog(page, "Rückfrage");
    await page.getByLabel("Bezeichnung").fill(ZWECK);
    await expect(knopf(fuss, "Ankündigen und Einzug anlegen")).toBeEnabled({ timeout: 20_000 });
    const tag = await page.getByLabel("Abbuchungstag").inputValue();
    let gesendet = 0;
    page.on("request", (r) => { if (r.headers()["next-action"] && r.postData()?.includes(ZWECK)) gesendet++; });
    return {
      fuss, d, tag, ja: knopf(d, "Ja, ankündigen"), gesendet: () => gesendet,
      auswahl: page.getByRole("checkbox", { name: /^Sonstiges/ }),
      fragen: () => knopf(fuss, "Ankündigen und Einzug anlegen").click(),
    };
  }
  const beimEinzug = /\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/;
  const angelegt = (tag: string, n: number, cent: number) => `Der Einzug am ${deutsch(tag)} ist angelegt: ${umfang(n, cent)}. Die Ankündigungen sind verschickt.`;

  test("erst der Haken, dann der neue Einzug, und die Meldung nennt, was wirklich entstanden ist", async ({ page }) => {
    await forderung(1250);
    const haken = await hakenHalten(page), { fuss, d, ja, tag, auswahl, fragen, gesendet } = await oeffnen(page);
    const stehtDa = await fuss.locator(".titel").innerText();
    await fragen();
    await expect(d).toContainText(`${umfang(1, 1250)}, Abbuchung am ${deutsch(tag)} – wirklich ankündigen?`);
    const aktion = await aktionenHalten(page), dort = await linkHalten(page, (url) => beimEinzug.test(url.pathname)), vorher = await lage(ja);
    await ja.dblclick();
    await aktion.unterwegs();
    await page.keyboard.press("Enter");
    await expect(knopf(d, "Abbrechen")).toBeDisabled(); // stoppen lässt es sich nicht mehr
    await aktion.antworte();
    await haken.steht();
    // Die Forderung ist angekündigt und fiele aus Auswahl und Vorschau: Bis zur nächsten Seite bleibt beides.
    await expect(d).toContainText(umfang(1, 1250));
    await expect(auswahl).toBeChecked();
    expect(await lage(ja)).toEqual(vorher);
    await keineMeldung(page);
    await expect(page).toHaveURL(/\/einzuege\/neu/);
    await haken.weiter();
    await dort.angefragt;
    await expect(auswahl).toBeChecked();
    await expect(auswahl).toBeDisabled();
    await expect(fuss.locator(".titel")).toHaveText(stehtDa);
    await expect(knopf(fuss, "Ankündigen und Einzug anlegen")).toBeDisabled();
    await aktion.laufen();
    dort.weiter();
    await expect(page).toHaveURL(beimEinzug);
    await expect(page.locator(".ez-summe")).toHaveText(euro(1250));
    await expect(toast(page)).toHaveText(angelegt(tag, 1, 1250));
    expect([einzuege(), nachrichten("lastschrift_angekuendigt"), gesendet()]).toEqual(["1", "1", 1]);
  });

  for (const wann of ["beim Senden", "beim Haken"]) {
    test(`wer die Rückfrage ${wann} schließt, landet trotzdem beim neuen Einzug`, async ({ page }) => {
      await forderung(1250);
      const haken = await hakenHalten(page), { d, ja, tag, fragen } = await oeffnen(page), aktion = await aktionenHalten(page);
      await fragen();
      await ja.click();
      await aktion.unterwegs();
      if (wann === "beim Haken") {
        await aktion.antworte();
        await haken.steht();
      }
      await page.keyboard.press("Escape");
      await expect(d).toHaveCount(0);
      await aktion.laufen();
      await expect(page).toHaveURL(beimEinzug);
      await expect(toast(page)).toHaveText(angelegt(tag, 1, 1250));
    });
  }

  for (const [wie, gehen] of [
    ["über einen Link", (page: Page) => page.getByRole("link", { name: "Forderungen", exact: true }).first().click()],
    ["mit „Zurück“ im Browser", (page: Page) => page.evaluate(() => history.back())],
  ] as const) {
    test(`wer beim Senden ${wie} weitergeht, bleibt dort, und nichts hängt`, async ({ page }) => {
      await forderung(1250);
      const { ja, tag, fragen } = await oeffnen(page), aktion = await aktionenHalten(page);
      const dort = await linkHalten(page, (url) => url.pathname === "/admin/finanzen");
      await fragen();
      await ja.click();
      await aktion.unterwegs();
      await page.keyboard.press("Escape");
      await gehen(page);
      await aktion.antworte();
      await expect(toast(page)).toHaveText(angelegt(tag, 1, 1250));
      await aktion.laufen();
      dort.weiter();
      await expect(page).toHaveURL(/\/admin\/finanzen(\?|$)/);
      await page.getByRole("link", { name: "Einzüge", exact: true }).first().click();
      await expect(page.locator(`a[href$="${sqlWert(`select id from public.einzuege where bezeichnung = '${ZWECK}'`, "Einzug suchen")}"]`)).toBeVisible();
      await expect(page).toHaveURL(/abschnitt=einzuege/);
    });
  }

  test("kommt sie nicht an, bleiben die Eingaben, und nach dem zweiten Versuch steht kein Fehler mehr da", async ({ page }) => {
    await forderung(1250);
    const haken = await hakenHalten(page), { d, ja, tag, auswahl, fragen } = await oeffnen(page), aktion = await aktionenHalten(page);
    await fragen();
    await ja.click();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(NACHSEHEN(tag));
    await expect(d).toHaveCount(0);
    await aktion.laufen();
    await expect(page.getByLabel("Bezeichnung")).toHaveValue(ZWECK);
    await expect(page.getByLabel("Abbuchungstag")).toHaveValue(tag);
    await expect(auswahl).toBeChecked();
    expect(einzuege()).toBe("0");
    await fragen();
    await ja.click();
    await haken.steht();
    await keineMeldung(page);
    await haken.weiter();
    await expect(page).toHaveURL(beimEinzug);
    await expect(page.locator(".hinweis.fehler:visible")).toHaveCount(0);
  });

  // Ein 502 geht denselben Weg wie der Abriss, siehe „Als eingereicht vermerken“.
  for (const wie of ["", "leer "]) {
    test(`ist er angelegt, und nur die Antwort fehlt${wie && ` (${wie.trim()})`}, zeigt die Seite es und legt keinen zweiten an`, async ({ page }) => {
      await forderung(1250);
      const { fuss, ja, tag, fragen } = await oeffnen(page);
      abriss.verliere(`${wie}rpc/einzug_vorbereiten`);
      await fragen();
      await ja.click();
      await expect(toast(page)).toHaveText(NACHSEHEN(tag));
      await expect(page).toHaveURL(/\/einzuege\/neu/);
      await expect(fuss).not.toContainText(euro(1250)); // der neue Stand: Die Forderung ist schon angekündigt
      await expect(fuss.getByRole("button")).toBeDisabled();
      expect([einzuege(), nachrichten("lastschrift_angekuendigt")]).toEqual(["1", "1"]);
    });
  }

  test("kam etwas dazu, oder ein anderes Fenster hat schon angekündigt, geht nichts hinaus, bis die neue Zahl bestätigt ist", async ({ page }) => {
    await forderung(1250);
    const { fuss, d, ja, tag, auswahl, fragen } = await oeffnen(page);
    await fragen();
    await forderung(700);
    await ja.click();
    await expect(toast(page)).toHaveText(
      `Einzug am ${deutsch(tag)}: Dieser Versuch hat nichts angekündigt. Inzwischen sind es ${umfang(1, 1950)} statt ${umfang(1, 1250)}. Sieh dir die Vorschau noch einmal an.`);
    expect([einzuege(), nachrichten("lastschrift_angekuendigt")]).toEqual(["0", "0"]);
    await expect(page.locator(".kachel.gruen small")).toHaveText(euro(1950));
    // Der Fehler bleibt stehen, darf aber nicht über der neuen Zahl und dem Knopf liegen.
    const [unten, oben] = await Promise.all([toast(page).boundingBox(), fuss.boundingBox()]);
    expect(unten!.y + unten!.height).toBeLessThanOrEqual(oben!.y);
    await expect(page.getByLabel("Bezeichnung")).toHaveValue(ZWECK);
    await expect(page.getByLabel("Abbuchungstag")).toHaveValue(tag);
    await expect(auswahl).toBeChecked();

    // Jetzt kündigt das andere Fenster an. Offen wäre nur noch, was danach kam: ein zweiter Einzug, eine zweite Ankündigung.
    await fragen();
    await expect(d).toContainText(umfang(1, 1950));
    await einziehen();
    await forderung(800); // sonst lehnte es schon die Datenbank ab
    await ja.click();
    await expect(toast(page)).toContainText(`Inzwischen sind es ${umfang(1, 800)} statt ${umfang(1, 1950)}.`);
    expect([einzuege(), nachrichten("lastschrift_angekuendigt")]).toEqual(["1", "1"]);
    await fragen();
    await expect(d).toContainText(umfang(1, 800));
    await ja.click();
    await expect(page).toHaveURL(beimEinzug);
    await expect(toast(page)).toHaveText(angelegt(tag, 1, 800));
  });

  test.describe("alle Arten sind gewählt, und eine neue kommt dazu", () => {
    const gast = (page: Page) => page.locator(".einzug-gruppe", { hasText: "Gastgebühr" });
    const gastgebuehr = () => forderung(300, PERSON_ID.vorstand, ZWECK, "gastgebuehr");
    async function vorbereitet(page: Page) {
      await forderung(1250);
      await forderung(500, PERSON_ID.widerruf, ZWECK, "veranstaltung"); // ohne gültiges Mandat: angehakt, aber nie eine Lastschrift
      const form = await oeffnen(page, true);
      await expect(gast(page)).toHaveCount(0);
      await form.fragen();
      return form;
    }
    /** Der neue Einzug mit allem, was in ihm steckt, auch aus anderen Specs: Er war so bestätigt, und Seite und Nachrichten passen dazu. */
    async function stimmt(page: Page, bestaetigt: string, eigene: string[]) {
      await expect(page).toHaveURL(beimEinzug);
      const posten: { l: string; art: string; cent: number; eigen: boolean }[] = JSON.parse(sqlWert(
        `select json_agg(json_build_object('l', l.id, 'art', f.art, 'cent', x.betrag_cent, 'eigen', f.bezeichnung = '${ZWECK}'))
         from public.lastschriften l join public.lastschrift_posten x on x.lastschrift_id = l.id
         join public.forderungen f on f.id = x.forderung_id where l.einzug_id = '${page.url().split("/").pop()}'`, "Posten lesen"));
      const n = new Set(posten.map((p) => p.l)).size, arten = chargeKindsText([...new Set(posten.map((p) => p.art))]);
      expect(posten.filter((p) => p.eigen).map((p) => `${p.art} ${p.cent}`).sort()).toEqual(eigene);
      expect(bestaetigt).toContain(umfang(n, posten.reduce((s, p) => s + p.cent, 0)));
      expect(sqlWert(`select count(*) from public.benachrichtigungen where art = 'lastschrift_angekuendigt' and angelegt_am >= '${seit}'`, "Ankündigungen zählen")).toBe(String(n));
      expect(sqlWert(`select private.forderung_stand(id) from public.forderungen where bezeichnung = '${ZWECK}' and art = 'gastgebuehr'`, "Gastgebühr lesen"))
        .toBe(eigene.includes("gastgebuehr 300") ? "angekuendigt" : "offen");
      // Titel und Karte nennen, was eingezogen wird, nicht, was nur angehakt war.
      expect(arten).not.toContain("Veranstaltung");
      await expect(page.locator(".lauf-arten")).toContainText(`Lastschriften für ${arten} ·`);
      await expect(page.locator(".ez-unter .marke-klein")).toHaveText(arten.split(", "));
    }

    test("lädt die Seite sie bei offener Rückfrage nach, geht trotzdem nur hinaus, was in ihr steht", async ({ page }) => {
      const { d, ja } = await vorbereitet(page), bestaetigt = await d.innerText(), summe = page.locator(".kachel.gruen small");
      const cent = async () => Number((await summe.innerText()).replace(/\D/g, "")), vorher = await cent();
      await gastgebuehr();
      await neuLaden(page);
      await expect.poll(cent).toBe(vorher + 300); // die neue Vorschau ist da
      expect(await d.innerText()).toBe(bestaetigt);
      await ja.click();
      await stimmt(page, bestaetigt, ["sonstiges 1250"]);
    });

    for (const [wie, wo, eigene] of [
      ["zeigt die Seite sie nach dem Nein, geht sie mit", "", ["gastgebuehr 300", "sonstiges 1250", "sonstiges 700"]],
      ["laden die Arten nach dem Nein nicht, geht sie auch beim zweiten Absenden nicht mit", "rpc/forderungen_uebersicht", ["sonstiges 1250", "sonstiges 700"]],
    ] as const) {
      test(wie, async ({ page }) => {
        const { d, ja, fragen } = await vorbereitet(page);
        await forderung(700);
        await gastgebuehr();
        abriss.verliere(wo);
        await ja.click();
        await expect(toast(page)).toContainText("Dieser Versuch hat nichts angekündigt. Inzwischen sind es");
        if (wo) await expect(page.getByText("Die Forderungen ließen sich nicht laden.")).toBeVisible();
        else await expect(gast(page).getByRole("checkbox")).toBeChecked();
        expect(einzuege()).toBe("0");
        await fragen();
        const bestaetigt = await d.innerText();
        await ja.click();
        await stimmt(page, bestaetigt, [...eigene]);
      });
    }
  });

  test("kommt die Vorschau gekürzt an, geht nichts hinaus, bis alle Personen dastehen", async ({ page }) => {
    await forderung(700, PERSON_ID.mitglied);
    const { fuss, d, ja, tag, fragen } = await oeffnen(page);
    await fragen();
    await expect(d).toContainText(umfang(1, 700));
    await forderung(1250); // Vera steht als Letzte in der Liste
    abriss.verliere("kurz rpc/einzug_vorschau");
    await ja.click();
    await expect(toast(page)).toHaveText(
      `Einzug am ${deutsch(tag)}: Dieser Versuch hat nichts angekündigt. Die Vorschau zeigt nicht alle Personen. Wähle weniger Arten auf einmal.`);
    await expect(page.locator(".einzug-schritt .hinweis.fehler")).toContainText("Die Vorschau zeigt nicht alle Personen.");
    await expect(knopf(fuss, "Ankündigen und Einzug anlegen")).toBeDisabled();
    expect(einzuege()).toBe("0");
    const aktion = await aktionenHalten(page);
    await knopf(page, "Erneut versuchen").click();
    await aktion.unterwegs();
    abriss.verliere("");
    await aktion.laufen();
    await fragen();
    await expect(d).toContainText(umfang(2, 1950));
    await ja.click();
    await expect(toast(page)).toHaveText(angelegt(tag, 2, 1950));
  });

  test("lässt sich die Vorschau nicht prüfen und danach auch die Seite nicht laden, geht nichts hinaus, und das Formular bleibt", async ({ page }) => {
    await forderung(1250);
    const { ja, tag, auswahl, fragen } = await oeffnen(page);
    await fragen();
    abriss.verliere("einzug"); // einzug_vorschau, naechster_einzugstag und die Einstellungen
    await ja.click();
    await expect(toast(page)).toContainText("Dieser Versuch hat nichts angekündigt.");
    // Die Einstellungen liest der Client der Datenbank von selbst bis zu viermal, das dauert 7 s.
    await expect(page.getByText("Die Forderungen ließen sich nicht laden.")).toBeVisible({ timeout: 20_000 });
    await expect(auswahl).toBeChecked();
    await expect(page.getByText("Gerade ist nichts einzuziehen")).toHaveCount(0);
    expect(einzuege()).toBe("0");
    abriss.verliere("");
    await expect(page.getByLabel("Bezeichnung")).toBeEnabled();
    await knopf(page, "Erneut versuchen").click();
    await expect(page.getByLabel("Bezeichnung")).toHaveValue(ZWECK);
    await expect(page.getByLabel("Abbuchungstag")).toHaveValue(tag);
    await fragen();
    await ja.click();
    await expect(page).toHaveURL(beimEinzug);
  });

  test("entsteht trotzdem ein anderer Einzug als angekündigt, sagt es die Meldung sofort und ohne Haken", async ({ page }) => {
    await forderung(1250);
    // Zwischen dem Prüfen und dem Anlegen kommt noch eine Forderung dazu.
    sqlLokal(
      `create function public.zz_dazwischen() returns trigger language plpgsql security definer set search_path = '' as $$
       begin
         insert into public.forderungen (person_id, art, bezeichnung, betrag_cent, faellig_ab)
         values ('${PERSON_ID.mitglied}', 'sonstiges', '${ZWECK} dazwischen', 700, current_date);
         return new;
       end $$;
       create trigger zz_dazwischen after insert on public.einzuege for each row execute function public.zz_dazwischen();`, "Forderung dazwischenschieben");
    try {
      await hakenHalten(page);
      const { ja, tag, fragen } = await oeffnen(page);
      await fragen();
      await ja.click();
      await expect(page).toHaveURL(beimEinzug);
      await expect(toast(page)).toHaveText(
        `Der Einzug am ${deutsch(tag)} ist angelegt, aber anders als in der Vorschau: ${umfang(2, 1950)} statt ${umfang(1, 1250)}. Die Ankündigungen sind verschickt.`);
      expect(await page.evaluate(() => (window as unknown as { angehalten: Animation[] }).angehalten.length)).toBe(0); // kein Haken
    } finally {
      sqlLokal("drop trigger zz_dazwischen on public.einzuege; drop function public.zz_dazwischen();", "Trigger wegräumen");
    }
  });

  test("lassen sich Zahl und Summe danach nicht lesen, nennt die Meldung keine", async ({ page }) => {
    await forderung(1250);
    const { ja, tag, fragen } = await oeffnen(page);
    abriss.verliere("rest/v1/einzuege?");
    await fragen();
    await ja.click();
    await expect(page).toHaveURL(beimEinzug);
    await expect(toast(page)).toHaveText(`Der Einzug am ${deutsch(tag)} ist angelegt. Die Ankündigungen sind verschickt.`);
  });
});

test.describe("Knopf: Haken im Einzug", () => {
  type Stand = "entwurf" | "datei_erzeugt" | "eingereicht";
  /** Legt einen Einzug über Vera (12,50 €) an, auf Wunsch auch über Anna (7,00 €, Gastgebühr), und bringt ihn auf den Stand. */
  async function einzug(stand: Stand = "entwurf", zuZweit = false) {
    await forderung(1250);
    if (zuZweit) await forderung(700, PERSON_ID.mitglied, ZWECK, "gastgebuehr");
    const e = await einziehen();
    if (stand !== "entwurf") await datei(e.id, "eins", zuZweit);
    if (stand === "eingereicht") await (await alsKonto(NUTZER.admin)).rpc("einzug_eingereicht", { p_einzug: e.id }).throwOnError();
    const wer = (cent: number) => `Einzug am ${deutsch(e.tag)} über ${euro(cent)}`;
    return { ...e, werMit: wer, wer: wer(zuZweit ? 1950 : 1250) };
  }
  /** Wie aus einem anderen Fenster. */
  async function datei(id: string, name: string, zuZweit = false) {
    await (await alsKonto(NUTZER.admin)).rpc("einzug_datei_vermerken", {
      p_einzug: id, p_pfad: `${id}/${name}.xml`, p_summe_cent: zuZweit ? 1950 : 1250, p_anzahl: zuZweit ? 2 : 1,
    }).throwOnError();
  }
  async function neueDatei(id: string, name = "zwei") {
    await (await alsKonto(NUTZER.admin)).rpc("einzug_datei_verwerfen", { p_einzug: id }).throwOnError();
    await datei(id, name);
  }
  async function oeffnen(page: Page, id: string) {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/finanzen/einzuege/${id}`);
    return { d: dialog(page, "Rückfrage"), marke: page.locator(".lauf-arten .statusmarke"), schritte: page.locator(".ez-bereit") };
  }
  const NACHSEHEN = (wer: string, stand: string) => `${wer}: Es kam keine Antwort. Sieh nach, ob der Einzug noch auf „${stand}“ steht, bevor du es noch einmal versuchst.`;

  test("Bankdatei erzeugen: erst der Haken, dann bleibt die Zeile, und der Weg zum Herunterladen ist da", async ({ page }) => {
    const { id, wer } = await einzug(), haken = await hakenHalten(page), { d, marke, schritte } = await oeffnen(page, id);
    const herunterladen = page.getByRole("link", { name: "Bankdatei herunterladen" });
    await knopf(page, "Bankdatei erzeugen").click();
    const ja = knopf(d, "Ja, Bankdatei erzeugen"), aktion = await aktionenHalten(page), vorher = await lage(ja);
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(knopf(d, "Abbrechen")).toBeDisabled();
    await expect(page.locator(`[aria-label="Vera Vorstand: Lastschrift verwerfen"]`)).toHaveAttribute("aria-disabled", "true");
    await aktion.antworte();
    await haken.steht();
    await expect(knopf(d, "Abbrechen")).toBeEnabled();
    await expect(marke).toHaveText("Angekündigt");
    await expect(schritte.locator("button").first()).toHaveText("Bankdatei erzeugen");
    await expect(herunterladen).toHaveCount(0);
    expect(await lage(ja)).toEqual(vorher);
    await keineMeldung(page);
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(zeile(page)).toHaveText(`${wer}: Die Datei ist erzeugt (1 Lastschrift). Jetzt herunterladen und im Onlinebanking einreichen.`);
    await expect(toast(page)).toHaveCount(0); // sie bleibt stehen, ein Toast ginge nach 4 s
    await expect(herunterladen).toBeInViewport();
    expect(aktion.anzahl()).toBe(1);
    const geladen = page.waitForEvent("download");
    await herunterladen.click();
    expect((await geladen).suggestedFilename()).toMatch(/\.xml$/);

    // Eingereicht sagt schon der Stand: nur der Haken, und erst mit ihm geht die Aufforderung.
    await aktion.laufen();
    await knopf(page, "Als eingereicht vermerken").click();
    await knopf(d, "Ja, eingereicht").click();
    await haken.steht();
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(zeile(page)).toBeVisible();
    await haken.weiter();
    await expect(marke).toHaveText("Eingereicht");
    await keineMeldung(page);
  });

  test("lädt der Einzug nach dem Erzeugen nicht, und derweil wird die Datei eingereicht, fordert die Zeile nicht mehr dazu auf", async ({ page }) => {
    const { id } = await einzug(), { d, marke } = await oeffnen(page, id);
    abriss.verliere("rpc/einzug$"); // nur das Laden
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await expect(page.getByText("Der Einzug ließ sich nicht laden.")).toBeVisible();
    await (await alsKonto(NUTZER.admin)).rpc("einzug_eingereicht", { p_einzug: id }).throwOnError();
    abriss.verliere("");
    await knopf(page, "Erneut versuchen").click();
    await expect(marke).toHaveText("Eingereicht");
    await expect(zeile(page)).toHaveCount(0);
  });

  test("wer die Rückfrage beim Erzeugen schließt, liest trotzdem, wie es weitergeht", async ({ page }) => {
    const { id } = await einzug(), { d, marke } = await oeffnen(page, id), aktion = await aktionenHalten(page);
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(d).toHaveCount(0);
    await expect(knopf(page, "Bankdatei erzeugen")).toBeDisabled(); // sonst ginge sie zweimal hinaus
    await expect(knopf(page, "Einzug abbrechen")).toBeDisabled();
    await aktion.antworte();
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(zeile(page)).toContainText("Jetzt herunterladen und im Onlinebanking einreichen.");
  });

  test("reißt das Erzeugen ab, steht da, was gilt, und es gilt nie mehr als eine Datei", async ({ page }) => {
    const { id, wer } = await einzug(), { d, marke } = await oeffnen(page, id);
    for (const [wo, satz] of [
      ["rpc/einzug_datei_daten", "Es kam keine Antwort."], ["storage/v1/object/sepa", "Die Datei ließ sich nicht ablegen."],
      ["rpc/einzug_datei_vermerken", "Es kam keine Antwort."],
    ] as const) {
      abriss.verliere(wo);
      await knopf(page, "Bankdatei erzeugen").click();
      await knopf(d, "Ja, Bankdatei erzeugen").click();
      await expect(toast(page)).toContainText(`${wer}: ${satz}`);
      await expect(d).toHaveCount(0);
      await expect(zeile(page)).toHaveCount(0);
      if (!wo.endsWith("vermerken")) {
        await expect(marke).toHaveText("Angekündigt");
        expect(inDerDatenbank(id)).toBe("entwurf - 1 1250");
      }
    }
    // Der Vermerk kam an, nur seine Antwort nicht: Die Datei gilt, und eine zweite lässt sich nicht erzeugen.
    await expect(toast(page)).toHaveText(NACHSEHEN(wer, "Angekündigt"));
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(knopf(page, "Bankdatei erzeugen")).toHaveCount(0);
    const antwort = await page.request.get(`/admin/finanzen/einzuege/${id}/datei`);
    expect([antwort.status(), (await antwort.text()).includes("12.50")]).toEqual([200, true]);
  });

  test.describe("ein altes Fenster trifft nicht die neue Datei", () => {
    const ANDERE = "Inzwischen gibt es eine andere Bankdatei. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.";
    test("Datei verwerfen und als eingereicht vermerken", async ({ page }) => {
      const { id, wer } = await einzug("datei_erzeugt"), { d, marke } = await oeffnen(page, id);
      for (const [name, ja, neu] of [
        ["Datei verwerfen", "Ja, Datei verwerfen", "zwei"], ["Als eingereicht vermerken", "Ja, eingereicht", "drei"],
      ] as const) {
        await knopf(page, name).click();
        await neueDatei(id, neu);
        await knopf(d, ja).click();
        await expect(toast(page)).toHaveText(`${wer}: ${ANDERE}`);
        await expect(d).toHaveCount(0);
        expect(inDerDatenbank(id)).toBe(`datei_erzeugt ${id}/${neu}.xml 1 1250`);
        if (neu === "zwei") await toast(page).click(); // sonst stünde derselbe Satz beim nächsten schon da
      }
      // Mit dem neuen Stand gilt dieselbe Rückfrage der neuen Datei.
      await knopf(page, "Als eingereicht vermerken").click();
      await knopf(d, "Ja, eingereicht").click();
      await expect(marke).toHaveText("Eingereicht");
      await expect(toast(page)).toHaveCount(0);
    });

    test("Abbrechen, und der Grund bleibt stehen", async ({ page }) => {
      const { id, wer } = await einzug(), { marke } = await oeffnen(page, id);
      await knopf(page, "Einzug abbrechen").click();
      const blatt = dialog(page, "Einzug abbrechen"), grund = blatt.getByLabel("Grund (freiwillig)"), fehler = blatt.locator(".hinweis.fehler");
      await grund.fill("falscher Tag");
      await datei(id, "eins");
      await knopf(blatt, "Einzug abbrechen").click();
      await expect(fehler).toHaveText(`${wer}: Inzwischen gibt es eine Bankdatei. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.`);
      await expect(marke).toHaveText("Bankdatei erzeugt");
      await expect(blatt).toContainText(`Bankdatei erzeugt · ${umfang(1, 1250)}`); // Ihr gilt der nächste Klick
      await neueDatei(id);
      await expect(knopf(blatt, "Einzug abbrechen")).toBeEnabled();
      await knopf(blatt, "Einzug abbrechen").click();
      await expect(fehler).toHaveText(`${wer}: ${ANDERE}`);
      await expect(grund).toHaveValue("falscher Tag");
      expect([inDerDatenbank(id), nachrichten("lastschrift_entfaellt")]).toEqual([`datei_erzeugt ${id}/zwei.xml 1 1250`, "0"]);
    });

    test("auch eine andere Zahl oder Summe zählt, und die verworfene Datei", async ({ page }) => {
      const { id, wer, werMit } = await einzug("entwurf", true), { d } = await oeffnen(page, id);
      await knopf(page, "Bankdatei erzeugen").click();
      const l = sqlWert(`select id from public.lastschriften where einzug_id = '${id}' and person_id = '${PERSON_ID.mitglied}'`, "Lastschrift suchen");
      await (await alsKonto(NUTZER.admin)).rpc("lastschrift_verwerfen", { p_id: l }).throwOnError();
      await knopf(d, "Ja, Bankdatei erzeugen").click();
      await expect(toast(page)).toHaveText(`${wer}: Inzwischen sind es ${umfang(1, 1250)}. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.`);
      expect(inDerDatenbank(id)).toBe("entwurf - 1 1250");

      // Auch wenn sie erst nach dem Prüfen kleiner wird: Dann passt die Datei nicht mehr zur Rückfrage.
      const betrag = (cent: number) => sqlLokal(`set session_replication_role = replica; update public.lastschriften set betrag_cent = ${cent} where einzug_id = '${id}' and stand = 'geplant'`, "Betrag ändern");
      betrag(1000);
      await knopf(page, "Bankdatei erzeugen").click();
      await knopf(d, "Ja, Bankdatei erzeugen").click();
      await expect(toast(page)).toHaveText(`${werMit(1250)}: Inzwischen sind es ${umfang(1, 1000)}. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.`);
      expect(sqlWert(`select count(*) from storage.objects where bucket_id = 'sepa' and name like '${id}/%'`, "Dateien zählen")).toBe("0");
      betrag(1250);
      await datei(id, "eins");
      await page.reload();
      await knopf(page, "Als eingereicht vermerken").click();
      await (await alsKonto(NUTZER.admin)).rpc("einzug_datei_verwerfen", { p_einzug: id }).throwOnError();
      await knopf(d, "Ja, eingereicht").click();
      await expect(toast(page)).toHaveText(`${werMit(1250)}: Die Bankdatei ist inzwischen verworfen. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.`);
      expect(inDerDatenbank(id)).toBe("entwurf - 1 1250");
    });

    test("lässt sich der Einzug nicht prüfen, geschieht nichts, und der Satz sagt es", async ({ page }) => {
      const { id, wer } = await einzug("datei_erzeugt"), { d } = await oeffnen(page, id);
      await knopf(page, "Datei verwerfen").click();
      abriss.verliere("rest/v1/einzuege?");
      await knopf(d, "Ja, Datei verwerfen").click();
      // Lesen wiederholt der Client der Datenbank von selbst, bis zu dreimal in 7 s.
      await expect(toast(page)).toHaveText(`${wer}: Der Einzug ließ sich nicht prüfen. Dieser Versuch hat nichts geändert, probiere es noch einmal.`, { timeout: 20_000 });
      expect(inDerDatenbank(id)).toBe(`datei_erzeugt ${id}/eins.xml 1 1250`);
    });
  });

  test("Datei verwerfen und als eingereicht vermerken: Fehlt nur die Antwort, zeigt die Seite, was gilt", async ({ page }) => {
    const { id, wer } = await einzug("datei_erzeugt"), { d, marke } = await oeffnen(page, id);
    for (const [name, ja, stand, wo] of [
      ["Datei verwerfen", "Ja, Datei verwerfen", "Angekündigt", "leer rpc/einzug_datei_verwerfen"],
      ["Als eingereicht vermerken", "Ja, eingereicht", "Eingereicht", "502 rpc/einzug_eingereicht"],
    ] as const) {
      abriss.verliere(wo);
      await knopf(page, name).click();
      await knopf(d, ja).click();
      await expect(toast(page)).toHaveText(NACHSEHEN(wer, "Bankdatei erzeugt"));
      await expect(marke).toHaveText(stand);
      await expect(knopf(page, name)).toHaveCount(0);
      if (stand === "Eingereicht") break;
      await datei(id, "zwei");
      await page.reload();
    }
  });

  test("weist die Prüfung die Bankdatei zurück, bleiben die Mängel bis zum nächsten Versuch stehen, auch wenn der Einzug danach nicht lädt", async ({ page }) => {
    const { id, wer } = await einzug(), haken = await hakenHalten(page), { d, marke } = await oeffnen(page, id);
    const referenz = (wert: string) => sqlLokal(`set session_replication_role = replica; update public.lastschriften set mandatsreferenz = '${wert}' where einzug_id = '${id}'`, "Referenz ändern");
    const maengel = page.locator(".lastschriftlauf > .hinweis.fehler");
    referenz("ZZ#1");
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await toast(page).click();
    await expect(toast(page)).toHaveCount(0);
    await expect(maengel).toContainText(`${wer}: Die Bankdatei kann nicht erzeugt werden:`);
    await expect(maengel).toContainText(/Vera Vorstand: .*ZZ#1/);
    await expect(marke).toHaveText("Angekündigt");
    abriss.verliere("rpc/einzug$"); // nur das Laden
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await expect(page.getByText("Der Einzug ließ sich nicht laden.")).toBeVisible();
    abriss.verliere("");
    await knopf(page, "Erneut versuchen").click();
    await expect(maengel).toContainText(/Vera Vorstand: .*ZZ#1/);
    referenz("ZZ1");
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await haken.steht();
    await expect(maengel).toHaveCount(0);
    await haken.weiter();
    await expect(marke).toHaveText("Bankdatei erzeugt");
  });

  test("kam auch der neue Stand nicht, holt der nächste Klick die ganze Seite", async ({ page }) => {
    const { id } = await einzug("datei_erzeugt"), { d, marke } = await oeffnen(page, id);
    abriss.verliere("rpc/einzug_eingereicht");
    const aktion = await aktionenHalten(page);
    await knopf(page, "Als eingereicht vermerken").click();
    await knopf(d, "Ja, eingereicht").click();
    await aktion.antworte();
    await aktion.verliere();
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(knopf(page, "Datei verwerfen")).toBeEnabled();
    const neu = page.waitForEvent("load"), vorher = aktion.anzahl();
    await knopf(page, "Datei verwerfen").click();
    await neu;
    await expect(marke).toHaveText("Eingereicht");
    await expect(d).toHaveCount(0);
    expect(aktion.anzahl()).toBe(vorher);
  });

  test("Einzug abbrechen: ohne Antwort bleibt der Grund, danach Haken und Zeile, und jede Person erfährt es einmal", async ({ page }) => {
    const { id, wer } = await einzug(), haken = await hakenHalten(page), { marke } = await oeffnen(page, id);
    await knopf(page, "Einzug abbrechen").click();
    const blatt = dialog(page, "Einzug abbrechen"), k = knopf(blatt, "Einzug abbrechen"), fehler = blatt.locator(".hinweis.fehler");
    await blatt.getByLabel("Grund (freiwillig)").fill("falscher Tag");
    const aktion = await aktionenHalten(page);
    await k.click();
    await aktion.verliere();
    await aktion.laufen();
    await expect(fehler).toHaveText(NACHSEHEN(wer, "Angekündigt"));
    await expect(k).toBeInViewport({ ratio: 1 });
    await expect(blatt.getByLabel("Grund (freiwillig)")).toHaveValue("falscher Tag");
    await expect(k).toBeEnabled();
    const vorher = await lage(k);
    await k.click();
    await haken.steht();
    expect(await lage(k)).toEqual(vorher);
    await expect(marke).toHaveText("Angekündigt");
    await keineMeldung(page);
    await haken.weiter();
    await expect(blatt).toHaveCount(0);
    await expect(marke).toHaveText("Abgebrochen");
    await expect(zeile(page)).toHaveText(`${wer}: Der Einzug ist abgebrochen. Alle Betroffenen sind benachrichtigt.`);
    await expect(page.getByText("Grund: falscher Tag")).toBeVisible();
    expect(nachrichten("lastschrift_entfaellt")).toBe("1");
  });

  test("ist er abgebrochen, und nur die Antwort fehlt, benachrichtigt der zweite Versuch niemanden noch einmal", async ({ page }) => {
    const { id, tag, wer } = await einzug(), { marke } = await oeffnen(page, id);
    abriss.verliere("rpc/einzug_abbrechen");
    await knopf(page, "Einzug abbrechen").click();
    const blatt = dialog(page, "Einzug abbrechen"), k = knopf(blatt, "Einzug abbrechen"), fehler = blatt.locator(".hinweis.fehler");
    await k.click();
    await expect(fehler).toHaveText(NACHSEHEN(wer, "Angekündigt"));
    await expect(marke).toHaveText("Abgebrochen");
    abriss.verliere("");
    await expect(k).toBeEnabled();
    await k.click();
    await expect(fehler).toHaveText(`Einzug am ${deutsch(tag)}: Das geht im Stand Abgebrochen nicht.`);
    expect(nachrichten("lastschrift_entfaellt")).toBe("1");
  });

  test("lädt der Einzug danach nicht, bleibt der Grund, bis das Blatt zu ist, und der zweite Versuch sagt den Stand", async ({ page }) => {
    const { id, wer } = await einzug(), { marke } = await oeffnen(page, id);
    abriss.verliere("rpc/einzug"); // Abbrechen und Nachladen
    await knopf(page, "Einzug abbrechen").click();
    const blatt = dialog(page, "Einzug abbrechen"), k = knopf(blatt, "Einzug abbrechen"), fehler = blatt.locator(".hinweis.fehler");
    await blatt.getByLabel("Grund (freiwillig)").fill("falscher Tag");
    await k.click();
    await expect(fehler).toHaveText(NACHSEHEN(wer, "Angekündigt"));
    await expect(k).toBeEnabled(); // der neue Stand kam, aber ohne den Einzug
    await expect(blatt.getByLabel("Grund (freiwillig)")).toHaveValue("falscher Tag");
    await k.click();
    await expect(fehler).toHaveText(`${wer}: Der Einzug steht inzwischen auf „Abgebrochen“. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.`);
    await expect(k).toBeEnabled();
    await page.keyboard.press("Escape");
    await knopf(page, "Verwerfen").click();
    await expect(page.getByText("Der Einzug ließ sich nicht laden.")).toBeVisible();
    abriss.verliere("");
    await knopf(page, "Erneut versuchen").click();
    await expect(marke).toHaveText("Abgebrochen");
    expect(nachrichten("lastschrift_entfaellt")).toBe("1");
  });

  test("„Bank hat die Datei abgelehnt“: Haken und Zeile, und niemand bekommt eine Nachricht", async ({ page }) => {
    const { id, wer } = await einzug("eingereicht"), haken = await hakenHalten(page), { marke } = await oeffnen(page, id);
    await knopf(page, "Bank hat die Datei abgelehnt").click();
    await knopf(dialog(page, "Bank hat die Datei abgelehnt"), "Bank hat die Datei abgelehnt").click();
    await haken.steht();
    await expect(marke).toHaveText("Eingereicht");
    await haken.weiter();
    await expect(marke).toHaveText("Abgebrochen");
    await expect(zeile(page)).toHaveText(`${wer}: Vermerkt: Die Bank hat die Datei abgelehnt. Die Forderungen sind wieder offen.`);
    expect(nachrichten("lastschrift_entfaellt")).toBe("0");
  });

  test("Lastschrift verwerfen: Der Haken steht am Knopf, die Zeile nennt die Person", async ({ page }) => {
    const { id } = await einzug("entwurf", true), haken = await hakenHalten(page);
    await oeffnen(page, id);
    const vera = knopf(page, "Vera Vorstand: Lastschrift verwerfen"), anna = knopf(page, "Anna Aufschlag: Lastschrift verwerfen");
    await vera.click();
    const blatt = dialog(page, "Lastschrift verwerfen"), k = knopf(blatt, "Lastschrift verwerfen"), aktion = await aktionenHalten(page);
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(page.locator(".ez-summe")).toHaveText(euro(1950));
    await expect(page.locator('[aria-label="Vera Vorstand: Lastschrift verwerfen"]')).toHaveCount(1);
    await haken.weiter();
    await expect(blatt).toHaveCount(0);
    await expect(page.locator(".ez-summe")).toHaveText(euro(700));
    await expect(page.locator(".lauf-arten")).toContainText("Lastschriften für Gastgebühr ·");
    await expect(page.locator(".ez-unter .marke-klein")).toHaveText(["Gastgebühr"]);
    await expect(vera).toHaveCount(0);
    await expect(zeile(page)).toHaveText(`Vera Vorstand, ${euro(1250)}: Die Lastschrift ist verworfen. Ihre Forderungen sind wieder offen.`);
    expect([aktion.anzahl(), nachrichten("lastschrift_entfaellt")]).toEqual([1, "1"]);

    // Fehlt nur die Antwort, steht es am Blatt, und das nächste Blatt weiß davon nichts mehr.
    abriss.verliere("leer rpc/lastschrift_verwerfen");
    await aktion.laufen();
    await anna.click();
    await expect(blatt.locator(".hinweis.fehler")).toHaveCount(0);
    await k.click();
    await expect(blatt.locator(".hinweis.fehler")).toHaveText(
      `Anna Aufschlag, ${euro(700)}: Es kam keine Antwort. Sieh in der Liste nach, ob sie schon auf „Entfallen“ steht, bevor du es noch einmal versuchst.`);
    await expect(page.locator(".lauf-arten .statusmarke")).toHaveText("Abgebrochen");
    await expect(page.locator(".lauf-arten")).toContainText("Lastschriften für Gastgebühr, Sonstiges ·"); // nicht „alle Arten“
    expect(nachrichten("lastschrift_entfaellt", PERSON_ID.mitglied)).toBe("1");
  });

  test("Lastschrift verwerfen: Wurde sie inzwischen kleiner, nennt erst das Blatt den neuen Betrag", async ({ page }) => {
    await forderung(700, PERSON_ID.vorstand, `${ZWECK} zweite`);
    const { id } = await einzug();
    await oeffnen(page, id);
    await knopf(page, "Vera Vorstand: Lastschrift verwerfen").click();
    const blatt = dialog(page, "Lastschrift verwerfen"), k = knopf(blatt, "Lastschrift verwerfen");
    await expect(blatt).toContainText(euro(1950));
    const f = sqlWert(`select id from public.forderungen where bezeichnung = '${ZWECK} zweite'`, "Forderung suchen");
    await (await alsKonto(NUTZER.admin)).rpc("forderung_erlassen", { p_forderung: f, p_grund: "ZZTest" }).throwOnError();
    await k.click();
    await expect(blatt.locator(".hinweis.fehler")).toContainText(`Inzwischen sind es ${umfang(1, 1250)}. Dieser Versuch hat nichts geändert`);
    await expect(blatt).toContainText(`Vera Vorstand · ${euro(1250)}`);
    await expect(k).toBeEnabled();
    await k.click();
    await expect(zeile(page)).toHaveText(`Vera Vorstand, ${euro(1250)}: Die Lastschrift ist verworfen. Ihre Forderungen sind wieder offen.`);
  });

  test("Rückgabe erfassen: Ein Nein lässt die Eingaben stehen, und der Grund wandert nicht zur nächsten Lastschrift", async ({ page }) => {
    const { id } = await einzug("eingereicht", true), haken = await hakenHalten(page);
    await oeffnen(page, id);
    const blatt = dialog(page, "Rückgabe erfassen"), k = knopf(blatt, "Rückgabe erfassen"), fehler = blatt.locator(".hinweis.fehler");
    const grund = blatt.getByLabel("Grund der Rückgabe"), gebuehr = blatt.getByLabel("Bankgebühr in Euro");
    await knopf(page, "Vera Vorstand: Rückgabe erfassen").click();
    await blatt.getByRole("radio", { name: /^Zur Klärung/ }).check();
    await grund.fill("nicht gedeckt");
    await gebuehr.fill("drei");
    await k.click();
    await expect(fehler).toHaveText("Bitte die Bankgebühr in Euro angeben, etwa 3,50.");
    await expect(fehler).toBeInViewport({ ratio: 1 });
    await gebuehr.fill("3,50");
    const aktion = await aktionenHalten(page);
    await k.click();
    await aktion.verliere();
    await aktion.laufen();
    await expect(fehler).toHaveText(
      `Vera Vorstand, ${euro(1250)}: Es kam keine Antwort. Sieh in der Liste nach, ob sie schon auf „Zurückgegeben“ steht, bevor du es noch einmal versuchst.`);
    await expect(grund).toHaveValue("nicht gedeckt");
    await expect(gebuehr).toHaveValue("3,50");
    await expect(blatt.getByRole("radio", { name: /^Zur Klärung/ })).toBeChecked();
    await expect(k).toBeEnabled();
    const vorher = await lage(k);
    await k.click();
    await haken.steht();
    expect(await lage(k)).toEqual(vorher);
    await keineMeldung(page);
    await expect(page.locator('[aria-label="Vera Vorstand: Rückgabe erfassen"]')).toHaveCount(1);
    await haken.weiter();
    await expect(zeile(page)).toHaveText(`Vera Vorstand, ${euro(1250)}: Rückgabe erfasst. Die Forderungen stehen zur Klärung, die Person ist benachrichtigt.`);
    expect(sqlWert(`select count(*) || ' ' || max(bankgebuehr_cent) from public.rueckgaben where grund = 'nicht gedeckt'`, "Rückgaben zählen")).toBe("1 350");

    abriss.verliere("leer rpc/rueckgabe_erfassen");
    await knopf(page, "Anna Aufschlag: Rückgabe erfassen").click();
    await expect(grund).toHaveValue("");
    await expect(fehler).toHaveCount(0);
    await k.click();
    await expect(fehler).toContainText("Es kam keine Antwort.");
    abriss.verliere("");
    await expect(k).toBeEnabled();
    await k.click();
    await expect(fehler).toHaveText(`Anna Aufschlag, ${euro(700)}: Zurückgeben lässt sich nur eine eingereichte oder eingezogene Lastschrift.`);
    expect(nachrichten("lastschrift_zurueck", PERSON_ID.mitglied)).toBe("1");
    await page.keyboard.press("Escape");
    await expect(blatt).toHaveCount(0);

    // Klären: Bis zum Haken bleibt die Zeile „Zur Klärung“.
    await knopf(page, "Vera Vorstand: Rückgabe klären").click();
    const klaeren = dialog(page, "Rückgabe klären"), uebernehmen = knopf(klaeren, "Klärung übernehmen");
    abriss.verliere("leer rpc/rueckgabe_aufloesen");
    await uebernehmen.click();
    await expect(klaeren.locator(".hinweis.fehler")).toHaveText(
      `Vera Vorstand, ${euro(1250)}: Es kam keine Antwort. Sieh in der Liste nach, ob sie noch „Zur Klärung“ steht, bevor du es noch einmal versuchst.`);
    abriss.verliere("");
    await expect(uebernehmen).toBeEnabled();
    await uebernehmen.click();
    await expect(klaeren.locator(".hinweis.fehler")).toHaveText(`Vera Vorstand, ${euro(1250)}: Diese Rückgabe ist schon aufgelöst.`);
  });

  test("Rückgabe klären: Haken, dann die Zeile mit der Person, und sie bleibt, bis sich am Einzug etwas ändert", async ({ page }) => {
    const { id } = await einzug("eingereicht", true), haken = await hakenHalten(page);
    /** Wie aus einem anderen Fenster. */
    const zurueck = async (person: string) => (await alsKonto(NUTZER.admin)).rpc("rueckgabe_erfassen", {
      p_lastschrift: sqlWert(`select id from public.lastschriften where einzug_id = '${id}' and person_id = '${person}'`, "Lastschrift suchen"),
      p_angaben: { folge: "melden", grund: "nicht gedeckt" },
    }).throwOnError();
    await zurueck(PERSON_ID.vorstand);
    await oeffnen(page, id);
    await knopf(page, "Vera Vorstand: Rückgabe klären").click();
    const blatt = dialog(page, "Rückgabe klären");
    await blatt.getByRole("radio", { name: /^Anders bezahlt/ }).check();
    await knopf(blatt, "Klärung übernehmen").click();
    await haken.steht();
    await expect(page.locator('[aria-label="Vera Vorstand: Rückgabe klären"]')).toHaveCount(1);
    await expect(blatt.getByRole("radio", { name: /^Anders bezahlt/ })).toBeChecked();
    await haken.weiter();
    await expect(blatt).toHaveCount(0);
    await expect(knopf(page, "Vera Vorstand: Rückgabe klären")).toHaveCount(0);
    await expect(zeile(page)).toHaveText(`Vera Vorstand, ${euro(1250)}: Geklärt: als bezahlt vermerkt.`);

    const nachTagen = (n: number) => sqlLokal(
      `set session_replication_role = replica; update public.einstellungen set wert = '${n}' where schluessel = 'einzug.eingezogen_nach_tagen'`, "Frist ändern");
    const frist = Number(sqlWert("select wert from public.einstellungen where schluessel = 'einzug.eingezogen_nach_tagen'", "Frist lesen"));
    try {
      nachTagen(frist + 1); // daran ist zu sehen, dass die Seite neu ist
      await neuLaden(page);
      await expect(page.getByText(`Gilt ${frist + 1} Bankarbeitstage nach der Abbuchung als eingezogen`)).toBeVisible();
      await expect(zeile(page)).toBeVisible();
    } finally {
      nachTagen(frist);
    }
    await zurueck(PERSON_ID.mitglied);
    await neuLaden(page);
    await expect(knopf(page, "Anna Aufschlag: Rückgabe klären")).toBeVisible();
    await expect(zeile(page)).toHaveCount(0);
  });

  test("wer beim Senden zu einem anderen Einzug geht, liest dort, welcher gemeint ist, und nichts hängt", async ({ page }) => {
    const { id, wer } = await einzug("datei_erzeugt"), anderer = sqlWert("select id from public.einzuege where stand = 'abgeschlossen' limit 1", "Anderen Einzug suchen");
    const { d, marke } = await oeffnen(page, anderer);
    // Über die Liste, damit „Zurück“ und die Links in der App bleiben.
    await page.getByRole("link", { name: "Zurück zu den Einzügen" }).click();
    await page.locator(`a[href$="/einzuege/${id}"]`).click();
    await expect(marke).toHaveText("Bankdatei erzeugt");
    const aktion = await aktionenHalten(page), dort = await linkHalten(page, (url) => url.pathname === "/admin/finanzen");
    await knopf(page, "Als eingereicht vermerken").click();
    await knopf(d, "Ja, eingereicht").click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await page.getByRole("link", { name: "Zurück zu den Einzügen" }).click();
    await dort.angefragt;
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${wer}: Der Einzug ist als eingereicht vermerkt.`);
    await aktion.laufen();
    dort.weiter();
    await page.locator(`a[href$="/einzuege/${anderer}"]`).click();
    await expect(marke).toHaveText("Abgeschlossen");
    await expect(zeile(page)).toHaveCount(0);
  });

  test("lädt die neue Seite noch, geht es nach dem Haken trotzdem weiter", async ({ page }) => {
    const { id } = await einzug("datei_erzeugt"), { d, marke } = await oeffnen(page, id), seite = await seiteHalten(page);
    await knopf(page, "Datei verwerfen").click();
    await knopf(d, "Ja, Datei verwerfen").click();
    await expect(d).toHaveCount(0);
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(knopf(page, "Als eingereicht vermerken")).toBeDisabled(); // mit dem alten Stand geht nichts mehr hinaus
    await seite.weiter(1);
    await expect(marke).toHaveText("Angekündigt");
    await expect(knopf(page, "Bankdatei erzeugen")).toBeEnabled();

    // Die Zeile gilt dem Stand, der erst danach kommt, und erscheint mit ihm.
    await knopf(page, "Bankdatei erzeugen").click();
    await knopf(d, "Ja, Bankdatei erzeugen").click();
    await expect(d).toHaveCount(0);
    await expect(marke).toHaveText("Angekündigt");
    await expect(zeile(page)).toHaveCount(0);
    await seite.weiter(1);
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await expect(knopf(page, "Als eingereicht vermerken")).toBeEnabled();
    await expect(zeile(page)).toContainText("Jetzt herunterladen und im Onlinebanking einreichen.");
  });
});
