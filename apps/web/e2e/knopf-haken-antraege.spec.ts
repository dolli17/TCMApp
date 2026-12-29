import { expect, test, type Locator, type Page, type Request } from "@playwright/test";
import {
  ABRISS_URL, aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, seiteHalten, serverMitAbriss, tagIn, testName,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Der Haken vor dem Wechsel bei Mitgliedsanträgen und Rückmeldungen (docs/design/bewegung.md, Abschnitt 3).
 * Der Baustein selbst steht in knopf-haken.spec.ts. Hier entstehen Personen und Mitgliedschaften: Die Karte gehört bis
 * zum Haken dem einen Antrag, und nach einer verlorenen Antwort zeigt die Seite, was wirklich in der Datenbank steht.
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
/** Vorher tut ein Klick nichts oder zeigt keinen Haken: React muss den Knopf haben, und KnopfBewegung muss zuhören. */
const gestartet = (k: Locator, maus = k) => expect(async () => {
  await k.page().mouse.move(0, 0);
  await maus.hover();
  await expect(maus).toHaveAttribute("data-maus", "", { timeout: 1000 });
  expect(await k.evaluate((el) => Object.keys(el).some((n) => n.startsWith("__reactProps")))).toBe(true);
}).toPass();
/** Einmal gezählt und nicht gewartet: Ein überflüssiger Toast ginge nach 4 s von selbst. */
const keineMeldung = async (page: Page) => expect(await page.locator(".hinweis:visible").count()).toBe(0);
/** Zählt, wie oft ein Text in eine Live-Region kam, also vorgelesen wird. Vor dem ersten Seitenaufruf aufrufen. */
async function mithoeren(page: Page) {
  await page.addInitScript(() => {
    const gesagt: string[] = (window as unknown as { gesagt: string[] }).gesagt = [];
    new MutationObserver((alle) => alle.forEach(({ target, addedNodes }) => addedNodes.forEach((n) => {
      if (n.textContent && (target as Element).closest?.("[aria-live], [role=status], [role=alert]")) gesagt.push(n.textContent);
    }))).observe(document, { childList: true, subtree: true });
  });
  return (text: string) => page.evaluate((t) => (window as unknown as { gesagt: string[] }).gesagt.filter((g) => g.includes(t)).length, text);
}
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

test.describe("Knopf: Haken bei Mitgliedsanträgen", () => {
  const SEED = "00000000-0000-4000-c000-000000000001";
  const angelegt: string[] = [], bestehend: string[] = [];

  /** Ein bestätigter Antrag. Der älteste steht in der Liste oben, also vor dem aus dem Seed. */
  function antrag(vorname: string, vorTagen: number, email: string | null = null) {
    const nachname = testName("Haken"), name = `${vorname} ${nachname}`;
    const id = sqlWert(
      `with a as (insert into public.mitgliedsantraege (email, eingegangen_am, bestaetigt_am)
                  values ('antrag@example.com', now() - interval '${vorTagen} days', now()) returning id)
       insert into public.antragspersonen (antrag_id, vorname, nachname, geschlecht, geburtsdatum, email, strasse, plz, ort)
       select id, '${vorname}', '${nachname}', 'divers', '1990-05-17', ${email ? `'${email}'` : "null"}, 'Hauptstraße 1', '77815', 'Muckensturm' from a
       returning antrag_id;`, "Antrag anlegen");
    angelegt.push(id);
    return { id, name, nachname };
  }
  /** Eine Akte mit derselben Adresse wie im Antrag, aber anderem Namen und Geburtstag. */
  function bestehende(email: string, geburtsdatum: string) {
    const nachname = testName("Vorher");
    const id = sqlWert(`insert into public.personen (vorname, nachname, geburtsdatum, email) values ('Ali', '${nachname}', '${geburtsdatum}', '${email}') returning id`, "Bestehende Person anlegen");
    bestehend.push(id);
    return { id, name: `Ali ${nachname}` };
  }
  test.afterEach(async () => {
    const supabase = await alsKonto(NUTZER.admin);
    sqlLokal(`update public.mitgliedsantraege set spam_am = null where id = '${SEED}'`, "Seed-Antrag zurück");
    for (const id of angelegt.splice(0)) {
      const person = sqlWert(`select coalesce(person_id::text, '') from public.antragspersonen where antrag_id = '${id}'`, "Person suchen");
      if (person) {
        sqlLokal(`update public.mitgliedschaften set beginn = '2020-01-01', ende = current_date - 1 where person_id = '${person}'`, "Austritt eintragen");
        await supabase.rpc("konto_loeschen_verwaltung", { p_person_id: person });
      }
      sqlLokal(`delete from public.mitgliedsantraege where id = '${id}'`, "Antrag wegräumen");
    }
    for (const id of bestehend.splice(0)) {
      sqlLokal(`delete from public.personen p where id = '${id}' and not exists (select 1 from public.mitgliedschaften m where m.person_id = p.id)`, "Nicht aufgenommene Person wegräumen");
    }
  });

  const mitgliedschaften = (nachname: string) => sqlWert(
    `select count(*) from public.mitgliedschaften m join public.personen p on p.id = m.person_id where p.nachname = '${nachname}'`, "Mitgliedschaften zählen");
  const stand = (id: string) => sqlWert(
    `select p.stand || coalesce(' ' || p.hinweis, '') || case when a.spam_am is null then '' else ' spam' end
     from public.mitgliedsantraege a join public.antragspersonen p on p.antrag_id = a.id where a.id = '${id}'`, "Stand lesen");

  async function oeffnen(page: Page, a: { id: string; name: string }) {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/mitglieder/antraege?filter=offen&antrag=${a.id}`);
    const karte = page.getByRole("complementary", { name: "Entscheidung" }), liste = page.getByRole("list", { name: "Anträge" });
    await expect(karte.getByRole("heading")).toHaveText(`${a.name} aufnehmen`);
    await gestartet(knopf(karte, "Aufnehmen"));
    return {
      karte, liste, titel: karte.getByRole("heading"), k: knopf(karte, "Aufnehmen"), ablehnen: knopf(karte, "Wirklich ablehnen"),
      nummer: karte.getByLabel("Mitgliedsnummer"), grund: karte.getByLabel("Grund (nur für die Akte)"), fehler: karte.locator(".hinweis.fehler"),
      zeile: (wer: { name: string }) => liste.getByRole("link", { name: wer.name }),
      /** Die Zahl an „Offen“ wechselt sofort: der Beleg, dass die Seite hinter dem Haken schon neu ist. */
      offen: page.getByRole("navigation", { name: "Filter" }).getByRole("link", { name: /^Offen/ }),
    };
  }
  const zu = (a: { id: string }) => (url: URL) => url.searchParams.get("antrag") === a.id;
  const NACHSEHEN = (name: string) => `${name}: Es kam keine Antwort. Sieh unter „Erledigt“ nach, bevor du es noch einmal versuchst. `
    + "Steht der Antrag dort als aufgenommen, prüfe in der Akte, ob die Einladung raus ist.";

  test("aufnehmen: erst der Haken, dann die Karte mit der Nummer, und die bleibt", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), haken = await hakenHalten(page);
    const { karte, titel, k, nummer, zeile } = await oeffnen(page, a), aktion = await aktionenHalten(page);
    await expect(nummer).toHaveValue("");
    const vorher = await lage(k);
    await k.dblclick();
    await aktion.unterwegs();
    await nummer.focus();
    await page.keyboard.type("7");
    await page.keyboard.press("Enter");
    await expect(nummer).toHaveValue("");
    await expect(knopf(karte, "Antrag ist Spam")).toBeDisabled(); // sonst entschiede man ihn zweimal
    await aktion.antworte();
    await haken.steht();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    expect(await lage(k)).toEqual(vorher);
    await keineMeldung(page);
    await haken.weiter();
    await expect(titel).toHaveText(a.name);
    await expect(karte.locator(".hinweis")).toContainText(/^Aufgenommen mit Nummer \S+\. Keine Einladung:/);
    await expect(toast(page)).toHaveCount(0);
    await expect(knopf(karte, "Antrag ist Spam")).toHaveCount(0);
    await expect(zeile(a)).toHaveAttribute("aria-current", "true"); // neu geladen wird erst mit „Weiter“
    expect([mitgliedschaften(a.nachname), aktion.anzahl()]).toEqual(["1", 1]);
    await knopf(karte, "Weiter").click();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
  });

  test("anders als erwartet kommt die Karte sofort, ohne Haken", async ({ page }) => {
    const a = antrag("Kim", 9, `${testName("ohne")}@example.com`.toLowerCase()), b = antrag("Lea", 8, `${testName("weg")}@example.com`.toLowerCase());
    await hakenHalten(page); // ein Haken bliebe hier stehen
    const { karte, titel, k } = await oeffnen(page, a);
    await k.click();
    await expect(titel).toHaveText(a.name);
    await expect(karte.locator(".hinweis")).toContainText(/^Aufgenommen mit Nummer \S+\. Zugang für .* Testadresse/);

    // Aufgenommen ist die Person. Ob auch die Einladung ging, weiß hier niemand.
    abriss.verliere("member-login");
    await knopf(karte, "Weiter").click();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await k.click();
    await expect(titel).toHaveText(b.name);
    await expect(karte.locator(".hinweis")).toContainText(/^Aufgenommen mit Nummer \S+\. Ob die Einladung raus ist, steht nicht fest: Sieh in der Akte unter „Zugang“ nach\.$/);
    await expect(toast(page)).toHaveCount(0);
  });

  test("abgelehnte Angaben: Der Grund steht über dem Knopf, die Eingaben bleiben, danach steht er nicht mehr da", async ({ page }) => {
    const a = antrag("Kim", 9), haken = await hakenHalten(page), { karte, titel, k, nummer, fehler } = await oeffnen(page, a);
    const vergeben = sqlWert(`select nummer from public.mitgliedschaften where person_id = '${PERSON_ID.clara}'`, "Nummer lesen");
    await nummer.fill(vergeben);
    await karte.getByLabel("Mitglied ab").fill("2026-02-01");
    await k.click();
    await expect(fehler).toHaveText(`${a.name}: Diese Mitgliedsnummer ist schon vergeben.`);
    await expect(fehler).toBeInViewport({ ratio: 1 });
    await expect(nummer).toHaveValue(vergeben);
    await expect(karte.getByLabel("Mitglied ab")).toHaveValue("2026-02-01");
    await expect(toast(page)).toHaveCount(0);

    const neu = `ZZ${Date.now().toString().slice(-6)}`;
    await nummer.fill(neu);
    const vorher = await lage(k);
    await nummer.press("Enter");
    await haken.steht();
    expect(await lage(k)).toEqual(vorher);
    await keineMeldung(page);
    await haken.weiter();
    await expect(titel).toHaveText(a.name);
    await expect(karte.locator(".hinweis")).toContainText(`Aufgenommen mit Nummer ${neu}.`);
    expect(sqlWert(`select beginn from public.mitgliedschaften where nummer = '${neu}'`, "Beginn lesen")).toBe("2026-02-01");
  });

  for (const [wie, was] of [["", "reißt ab"], ["leer ", "ist leer"]] as const) {
    test(`aufnehmen, und die Antwort der Datenbank ${was}: Die Seite zeigt, was gilt, und sagt, was zu prüfen ist`, async ({ page }) => {
      const a = antrag("Kim", 9), b = antrag("Lea", 8), { titel, k, zeile } = await oeffnen(page, a);
      abriss.verliere(`${wie}rpc/antragsperson_annehmen`);
      await k.click();
      await expect(toast(page)).toHaveText(NACHSEHEN(a.name));
      await expect(titel).toHaveText(`${b.name} aufnehmen`);
      await expect(zeile(a)).toHaveCount(0);
      await expect(k).toBeEnabled();
      expect([mitgliedschaften(a.nachname), mitgliedschaften(b.nachname)]).toEqual(["1", "0"]);
      await page.getByRole("navigation", { name: "Filter" }).getByRole("link", { name: /^Erledigt/ }).click();
      await expect(zeile(a)).toContainText("Aufgenommen");
    });
  }

  test("kam gar nichts an, bleiben die Eingaben, und der zweite Versuch nimmt den Fehler mit", async ({ page }) => {
    const a = antrag("Kim", 9), haken = await hakenHalten(page), { karte, titel, k, nummer, zeile } = await oeffnen(page, a);
    const aktion = await aktionenHalten(page), neu = `ZZ${Date.now().toString().slice(-6)}`;
    await nummer.fill(neu);
    await k.click();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(NACHSEHEN(a.name));
    await aktion.unterwegs(); // Bis der neue Stand da ist, ruht der alte.
    await expect(k).toBeDisabled();
    await expect(knopf(karte, "Ablehnen …")).toBeDisabled();
    await expect(knopf(karte, "Antrag ist Spam")).toBeDisabled();
    await nummer.press("Enter");
    await aktion.antworte(); // noch offen
    await expect(k).toBeEnabled();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await expect(nummer).toHaveValue(neu);
    expect(aktion.anzahl()).toBe(2);
    // Nachsehen, wie es die Meldung sagt, auf einem Umweg zurück und dann noch einmal.
    await page.getByRole("navigation", { name: "Filter" }).getByRole("link", { name: /^Erledigt/ }).click();
    await expect(page).toHaveURL(/filter=erledigt/);
    await expect(zeile(a)).toHaveCount(0);
    await page.getByRole("link", { name: "Alle Mitglieder" }).click();
    await expect(page.getByRole("heading", { name: "Mitglieder", exact: true })).toBeVisible();
    await page.getByRole("link", { name: /^Anträge/ }).click();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await nummer.fill(neu);
    await k.click();
    await aktion.antworte();
    await haken.steht();
    await keineMeldung(page);
    await haken.weiter();
    await expect(karte.locator(".hinweis")).toContainText(`Aufgenommen mit Nummer ${neu}.`);
    expect(mitgliedschaften(a.nachname)).toBe("1");
  });

  for (const was of ["aufnehmen", "ablehnen"]) {
    test(`kommt nach dem Weiterklicken der neue Stand nicht, geht der nächste Antrag trotzdem hinaus, wie er dasteht: ${was}`, async ({ page }) => {
      const a = antrag("Kim", 9), b = antrag("Lea", 8), { karte, titel, k, ablehnen, nummer, grund, zeile } = await oeffnen(page, a);
      const aktion = await aktionenHalten(page), neu = `ZZ${Date.now().toString().slice(-6)}`, beginn = tagIn(20);
      await k.click();
      await aktion.unterwegs();
      await zeile(b).click();
      await aktion.antworte();
      await aktion.verliere(); // der neue Stand
      await expect(titel).toHaveText(`${b.name} aufnehmen`);
      if (was === "aufnehmen") {
        await nummer.fill(neu);
        await karte.getByLabel("Mitglied ab").fill(beginn);
        await karte.locator("select[name=beitragsart]").selectOption({ label: "Erwachsener" });
        await nummer.press("Enter");
      } else {
        await knopf(karte, "Ablehnen …").click();
        await grund.fill("zu spät");
        await ablehnen.click();
      }
      await aktion.antworte();
      if (was === "aufnehmen") await expect(karte.locator(".hinweis")).toContainText(`Aufgenommen mit Nummer ${neu}.`);
      else await expect(toast(page)).toContainText(`${b.name}: Abgelehnt.`);
      expect(aktion.anzahl()).toBe(3);
      expect(stand(b.id)).toBe(was === "aufnehmen" ? "angenommen" : "abgelehnt zu spät");
      if (was === "aufnehmen") expect(sqlWert(
        `select concat_ws(' ', m.nummer, m.beginn, b.name) from public.mitgliedschaften m join public.personen p on p.id = m.person_id
         join public.beitragszuordnungen z on z.mitgliedschaft_id = m.id join public.beitragsarten b on b.id = z.beitragsart_id
         where p.nachname = '${b.nachname}'`, "Mitgliedschaft lesen")).toBe(`${neu} ${beginn} Erwachsener`);
    });
  }

  for (const handgriff of ["Aufnehmen", "Wirklich ablehnen", "Als Spam markieren"]) {
    test(`steht der Antrag noch da, obwohl er schon aufgenommen ist, entsteht nichts doppelt, und die Meldung sagt es: ${handgriff}`, async ({ page }) => {
      const a = antrag("Kim", 9), b = antrag("Lea", 8), { karte, titel, k, zeile } = await oeffnen(page, a), aktion = await aktionenHalten(page);
      abriss.verliere("rpc/antragsperson_annehmen");
      await k.click();
      await aktion.antworte();
      await aktion.verliere(); // der neue Stand
      await expect(toast(page)).toHaveText(NACHSEHEN(a.name));
      await expect(k).toBeEnabled();
      abriss.verliere("");
      if (handgriff === "Wirklich ablehnen") await knopf(karte, "Ablehnen …").click();
      if (handgriff === "Als Spam markieren") await knopf(karte, "Antrag ist Spam").click();
      await knopf(page, handgriff).click();
      await aktion.laufen();
      await expect(toast(page)).toHaveText(`${a.name}: Dieser Antrag wurde bereits bearbeitet.`);
      await expect(titel).toHaveText(`${b.name} aufnehmen`);
      await expect(zeile(a)).toHaveCount(0);
      await expect(page.getByRole("dialog")).toHaveCount(0);
      expect([stand(a.id), mitgliedschaften(a.nachname)]).toEqual(["angenommen", "1"]);
      expect(sqlWert(`select count(*) from public.personen where nachname = '${a.nachname}'`, "Personen zählen")).toBe("1");
    });
  }

  test("ablehnen: Liste und Karte wechseln erst mit dem Haken, der Grund geht nicht zum nächsten Antrag", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), haken = await hakenHalten(page);
    const { karte, titel, ablehnen, grund, zeile, offen } = await oeffnen(page, a), aktion = await aktionenHalten(page);
    const vorher = await offen.innerText();
    await knopf(karte, "Ablehnen …").click();
    await grund.fill("zu spät");
    const platz = await lage(ablehnen);
    await ablehnen.dblclick();
    await aktion.unterwegs();
    await grund.focus();
    await page.keyboard.type("x");
    await expect(grund).toHaveValue("zu spät");
    await aktion.antworte();
    await haken.steht();
    await expect.poll(() => offen.innerText()).not.toBe(vorher); // die Seite dahinter ist schon neu
    await expect(titel).toHaveText(`${a.name} ablehnen`);
    await expect(zeile(a)).toHaveAttribute("aria-current", "true");
    await expect(ablehnen).toHaveAttribute("data-stand", "erfolg");
    expect(await lage(ablehnen)).toEqual(platz);
    await keineMeldung(page);
    await haken.weiter();
    await expect(toast(page)).toHaveText(`${a.name}: Abgelehnt. Eine Absage schreibt der Vorstand persönlich.`);
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
    await knopf(karte, "Ablehnen …").click();
    await expect(grund).toHaveValue("");
    expect([stand(a.id), stand(b.id), aktion.anzahl()]).toEqual(["abgelehnt zu spät", "neu", 1]);
  });

  test("ablehnen: Nach einem Nein bleibt der Grund stehen, nach einem Abriss zeigt die Seite den Stand", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), { karte, titel, ablehnen, grund, fehler } = await oeffnen(page, a);
    const lang = "x".repeat(501);
    await knopf(karte, "Ablehnen …").click();
    await grund.fill(lang);
    await ablehnen.click();
    await expect(fehler).toHaveText(`${a.name}: Der Hinweis darf höchstens 500 Zeichen lang sein.`);
    await expect(fehler).toBeInViewport({ ratio: 1 });
    await expect(grund).toHaveValue(lang);
    await grund.fill("doch kürzer");
    abriss.verliere("leer rpc/antragsperson_ablehnen"); // ohne Fehler und ohne den Status der Datenbank ist es kein Erfolg
    await ablehnen.click();
    await expect(toast(page)).toHaveText(`${a.name}: Es kam keine Antwort. Sieh unter „Erledigt“ nach, ob der Antrag schon abgelehnt ist, bevor du es noch einmal versuchst.`);
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    expect(stand(a.id)).toBe("abgelehnt doch kürzer");
  });

  test("der letzte offene Antrag: Erst nach dem Haken ist die Ansicht leer", async ({ page }) => {
    const a = antrag("Kim", 9), haken = await hakenHalten(page), { karte, titel, ablehnen } = await oeffnen(page, a);
    sqlLokal(`update public.mitgliedsantraege set spam_am = now() where id = '${SEED}'`, "Seed-Antrag beiseite");
    await knopf(karte, "Ablehnen …").click();
    await ablehnen.click();
    await haken.steht();
    await expect(page.getByText("Gerade wartet kein Antrag")).toBeVisible();
    await expect(titel).toHaveText(`${a.name} ablehnen`);
    await haken.weiter();
    await expect(toast(page)).toContainText(`${a.name}: Abgelehnt.`);
    await expect(page.getByText("Keine Anträge in dieser Ansicht.")).toBeVisible();
  });

  test("Spam: Haken in der Rückfrage, und wer sie beim Senden schließt, liest den Namen", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), c = antrag("Mio", 7), haken = await hakenHalten(page);
    const { karte, titel, k, zeile, offen } = await oeffnen(page, a), aktion = await aktionenHalten(page);
    const frage = dialog(page, "Antrag als Spam markieren"), ja = knopf(frage, "Als Spam markieren"), spam = knopf(karte, "Antrag ist Spam");
    const vorher = await offen.innerText();
    await spam.click();
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(knopf(frage, "Abbrechen")).toBeDisabled();
    await aktion.antworte();
    await haken.steht();
    await expect(knopf(frage, "Abbrechen")).toBeEnabled();
    await expect.poll(() => offen.innerText()).not.toBe(vorher);
    await expect(frage).toContainText(a.name);
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await keineMeldung(page);

    await spam.click();
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(k).toBeDisabled();
    await expect(spam).toBeDisabled();
    await expect(karte.locator("[data-stand]")).toHaveCount(0); // kein anderer Knopf übernimmt den Balken
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${b.name}: Als Spam gekennzeichnet.`);
    await expect(titel).toHaveText(`${c.name} aufnehmen`);
    await expect(zeile(b)).toHaveCount(0);
    await expect(k).toBeEnabled();
    expect([stand(a.id), stand(b.id), stand(c.id), aktion.anzahl()]).toEqual(["neu spam", "neu spam", "neu", 2]);

    // Ohne Antwort geht die Rückfrage zu, und der Grund steht auf der Seite.
    abriss.verliere("antrag_als_spam");
    await spam.click();
    await ja.click();
    await aktion.laufen();
    await expect(toast(page)).toHaveText(`${c.name}: Es kam keine Antwort. Sieh unter „Spam“ nach, bevor du es noch einmal versuchst.`);
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(zeile(c)).toHaveCount(0);
  });

  test("inzwischen anderswo entschieden: Die Meldung nennt den Antrag, und die Seite zeigt den neuen Stand", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), c = antrag("Mio", 7), { titel, k, zeile } = await oeffnen(page, a);
    sqlLokal(`update public.antragspersonen set stand = 'abgelehnt', entschieden_am = now() where antrag_id = '${a.id}'`, "Anderswo ablehnen");
    await k.click();
    await expect(toast(page)).toHaveText(`${a.name}: Dieser Antrag wurde bereits bearbeitet.`);
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
    sqlLokal(`update public.mitgliedsantraege set spam_am = now() where id = '${b.id}'`, "Anderswo als Spam markieren");
    await k.click();
    await expect(toast(page)).toHaveText(`${b.name}: Dieser Antrag wurde bereits bearbeitet.`);
    await expect(titel).toHaveText(`${c.name} aufnehmen`);

    // Der Toast geht mit dem nächsten Ergebnis.
    await k.click();
    await expect(titel).toHaveText(c.name);
    await expect(toast(page)).toHaveCount(0);
  });

  test("wer beim Senden schon weiterklickt, liest beim nächsten Antrag, um wen es ging", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8, `${testName("weg")}@example.com`.toLowerCase()), c = antrag("Mio", 7), haken = await hakenHalten(page);
    const { karte, titel, k, nummer, zeile } = await oeffnen(page, a), aktion = await aktionenHalten(page), finn = { name: "Finn Familie" };
    /** Abschicken und weiterklicken: Der Link wartet auf die Antwort, dann steht dort gleich der andere Antrag. */
    const weiter = async (wohin: { name: string }, meldung: string | RegExp) => {
      await k.click();
      await aktion.unterwegs();
      await zeile(wohin).click();
      await aktion.antworte();
      await expect(toast(page)).toContainText(meldung);
      await aktion.antworte(); // der neue Stand: Den aus der Antwort verwirft Next
      await expect(titel).toHaveText(`${wohin.name} aufnehmen`);
      await expect(k).toBeEnabled();
      await expect(karte.locator(".hinweis")).toHaveCount(0);
    };
    await weiter(b, `${a.name}: Aufgenommen mit Nummer`);
    await expect(zeile(a)).toHaveCount(0);
    await weiter(c, new RegExp(`^${b.name}: Aufgenommen mit Nummer .* Testadresse`)); // anders als erwartet, also ohne Haken
    await expect(zeile(b)).toHaveCount(0);
    await nummer.fill(sqlWert(`select nummer from public.mitgliedschaften where person_id = '${PERSON_ID.clara}'`, "Nummer lesen"));
    await weiter(finn, `${c.name}: Diese Mitgliedsnummer ist schon vergeben.`);
    expect([a, b, c].map((x) => stand(x.id))).toEqual(["angenommen", "angenommen", "neu"]);

    // Zurück und noch einmal: Mit dem Haken ist der Fehler weg. Auf ihn wartet der Link dann nicht mehr.
    await zeile(c).click();
    await expect(titel).toHaveText(`${c.name} aufnehmen`);
    await k.click();
    await aktion.antworte();
    await haken.steht();
    await keineMeldung(page);
    await zeile(finn).click();
    await expect(toast(page)).toContainText(`${c.name}: Aufgenommen mit Nummer`);
    await expect(titel).toHaveText(`${finn.name} aufnehmen`);
    await expect(zeile(c)).toHaveCount(0);
    expect([stand(c.id), stand(SEED)]).toEqual(["angenommen", "neu"]);
  });

  test("kommt ein Nein, während der nächste Antrag noch lädt, geht es dort weiter, und der Grund steht einmal da", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), c = antrag("Mio", 7), gesagt = await mithoeren(page);
    const { titel, k, zeile } = await oeffnen(page, a), aktion = await aktionenHalten(page), zuB = await linkHalten(page, zu(b));
    sqlLokal(`update public.antragspersonen set stand = 'abgelehnt', entschieden_am = now() where antrag_id = '${a.id}'`, "Anderswo ablehnen");
    const nein = `${a.name}: Dieser Antrag wurde bereits bearbeitet.`;
    await k.click();
    await aktion.unterwegs();
    await zeile(b).click();
    await zuB.angefragt;
    await aktion.antworte();
    await expect(toast(page)).toHaveText(nein);
    await aktion.laufen();
    zuB.weiter();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
    await expect(k).toBeEnabled();
    await expect(toast(page)).toHaveText(nein);
    expect(await gesagt(nein)).toBe(1);
    await zeile(c).click();
    await expect(titel).toHaveText(`${c.name} aufnehmen`);
  });

  test("kommt ein Nein zu den Angaben, während schon eine andere Seite lädt, steht es dort einmal und geht mit dem nächsten Ergebnis", async ({ page }) => {
    const a = antrag("Kim", 9), haken = await hakenHalten(page), gesagt = await mithoeren(page), { titel, k, nummer } = await oeffnen(page, a);
    const aktion = await aktionenHalten(page), mitglieder = await linkHalten(page, (url) => url.pathname === "/admin/mitglieder");
    const nein = `${a.name}: Diese Mitgliedsnummer ist schon vergeben.`;
    await nummer.fill(sqlWert(`select nummer from public.mitgliedschaften where person_id = '${PERSON_ID.clara}'`, "Nummer lesen"));
    await k.click();
    await aktion.unterwegs();
    await page.getByRole("link", { name: "Alle Mitglieder" }).click();
    await mitglieder.angefragt;
    await aktion.antworte();
    await expect(page.locator(".hinweis.fehler")).toHaveText(nein); // noch am Formular
    await aktion.laufen();
    mitglieder.weiter();
    await expect(page.getByRole("heading", { name: "Mitglieder", exact: true })).toBeVisible();
    await expect(toast(page)).toHaveText(nein);
    expect(await gesagt(nein)).toBe(1); // als Toast, am Formular zählt mithoeren nicht
    await page.getByRole("link", { name: /^Anträge/ }).click();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await expect(toast(page)).toHaveText(nein);
    await k.click();
    await haken.steht();
    await keineMeldung(page);
  });

  test("lädt der nächste Antrag noch, wenn der Haken steht, wird das Ergebnis trotzdem nur einmal angesagt", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 1400 }); // Liste und Knopf zugleich im Bild, sonst gäbe es keinen Haken
    const a = antrag("Kim", 9), b = antrag("Lea", 8, `${testName("weg")}@example.com`.toLowerCase()), c = antrag("Mio", 7);
    const haken = await hakenHalten(page), gesagt = await mithoeren(page), { karte, titel, k, zeile } = await oeffnen(page, a);
    const aktion = await aktionenHalten(page), zuB = await linkHalten(page, zu(b));
    await k.click();
    await aktion.unterwegs();
    await zeile(b).click();
    await zuB.angefragt;
    await aktion.antworte();
    await haken.steht();
    await haken.weiter();
    await expect(titel).toHaveText(a.name);
    await expect.poll(() => gesagt(`${a.name}: Aufgenommen mit Nummer`)).toBe(1);
    zuB.weiter();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await aktion.antworte(); // Der neue Stand kommt nach der Meldung, falls es noch eine gäbe.
    await expect(zeile(a)).toHaveCount(0);
    expect(await gesagt(`${a.name}: Aufgenommen mit Nummer`)).toBe(1);

    // Anders als erwartet: Gut möglich, dass die Karte gleich wieder weg ist. Der Toast sagt es an, die Karte nicht noch einmal.
    const zuC = await linkHalten(page, zu(c));
    await k.click();
    await aktion.unterwegs();
    await zeile(c).click();
    await zuC.angefragt;
    await aktion.antworte();
    await expect(titel).toHaveText(b.name);
    await expect(karte.locator(".hinweis")).toContainText("Testadresse");
    await expect(karte.getByRole("status")).toHaveCount(0);
    await expect(toast(page)).toContainText(`${b.name}: Aufgenommen mit Nummer`);
    zuC.weiter();
    await expect(titel).toHaveText(`${c.name} aufnehmen`);
    await aktion.antworte();
    await expect(zeile(b)).toHaveCount(0);
    expect(await gesagt(`${b.name}: Aufgenommen mit Nummer`)).toBe(1);
  });

  test("aufgenommen als bestehende Person: Karte, Ansage und Akte nennen deren Namen und nicht den aus dem Antrag", async ({ page }) => {
    const email = `${testName("gleich")}@example.com`.toLowerCase(), a = antrag("Kim", 9, email), ali = bestehende(email, "1990-05-17");
    const haken = await hakenHalten(page), gesagt = await mithoeren(page), { karte, titel, k } = await oeffnen(page, a);
    await karte.locator("select[name=person]").selectOption(ali.id);
    sqlLokal(`update public.personen set email = null where id = '${ali.id}'`, "Ohne Adresse keine Einladung, also mit Haken");
    await k.click();
    await haken.steht();
    await haken.weiter();
    await expect(titel).toHaveText(ali.name);
    await expect(karte.locator(".hinweis")).toContainText(/^Aufgenommen mit Nummer \S+\./);
    await expect.poll(() => gesagt(`${ali.name}: Aufgenommen mit Nummer`)).toBe(1);
    expect(await gesagt(a.name)).toBe(0);
    await knopf(karte, "Zur Akte").click();
    await expect(page).toHaveURL(new RegExp(`/admin/mitglieder/${ali.id}$`));
  });

  test("ein Nein zu den Angaben nennt die gewählte Person, alles andere den Antrag, unter dem er in der Liste steht", async ({ page }) => {
    const email = `${testName("gleich")}@example.com`.toLowerCase(), a = antrag("Kim", 9, email), ali = bestehende(email, "2015-05-17");
    const { karte, k, fehler } = await oeffnen(page, a), aktion = await aktionenHalten(page), wer = karte.locator("select[name=person]");
    await wer.selectOption(ali.id);
    await k.click();
    await aktion.antworte();
    await expect(fehler).toHaveText(`${ali.name}: Diese Person ist minderjährig. Dem Antrag fehlt die Zustimmung einer erziehungsberechtigten Person.`);
    await k.click();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(NACHSEHEN(a.name));
    await aktion.laufen();
    await expect(k).toBeEnabled();
    await expect(wer).toHaveValue(ali.id);
    sqlLokal(`update public.antragspersonen set stand = 'abgelehnt', entschieden_am = now() where antrag_id = '${a.id}'`, "Anderswo ablehnen");
    await k.click();
    await expect(toast(page)).toHaveText(`${a.name}: Dieser Antrag wurde bereits bearbeitet.`);
  });

  test("Spam klappt nach einem Umweg: Der alte Fehler geht mit dem Haken, auch wenn die Rückfrage schon zu war", async ({ page }) => {
    const a = antrag("Kim", 9), haken = await hakenHalten(page), { karte, titel, k } = await oeffnen(page, a), aktion = await aktionenHalten(page);
    const ja = knopf(dialog(page, "Antrag als Spam markieren"), "Als Spam markieren"), spam = knopf(karte, "Antrag ist Spam");
    await spam.click();
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await aktion.verliere();
    await aktion.antworte();
    await expect(toast(page)).toContainText(`${a.name}: Es kam keine Antwort.`);
    await expect(k).toBeEnabled();
    await page.getByRole("link", { name: "Alle Mitglieder" }).click();
    await expect(page.getByRole("heading", { name: "Mitglieder", exact: true })).toBeVisible();
    await page.getByRole("link", { name: /^Anträge/ }).click();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await spam.click();
    await ja.click();
    await aktion.antworte();
    await haken.steht();
    await keineMeldung(page);
  });

  test("wer beim Senden schon unter „Erledigt“ nachsieht, liest dort, wie es ausging", async ({ page }) => {
    const a = antrag("Kim", 0, `${testName("weg")}@example.com`.toLowerCase()), { titel, k } = await oeffnen(page, a);
    let steht = () => {}, frei = () => {};
    const geschrieben = new Promise<void>((r) => { steht = r; }), weiter = new Promise<void>((r) => { frei = r; });
    await page.route("**/*", async (route) => {
      if (!route.request().headers()["next-action"]) return route.fallback();
      const response = await route.fetch();
      steht();
      await weiter;
      await route.fulfill({ response });
    });
    await k.click();
    await geschrieben; // nur die Antwort fehlt noch
    await page.getByRole("navigation", { name: "Filter" }).getByRole("link", { name: /^Erledigt/ }).click();
    frei();
    await expect(toast(page)).toContainText(new RegExp(`^${a.name}: Aufgenommen mit Nummer .* Testadresse`));
    await expect(titel).toHaveText("Aufgenommen"); // derselbe Antrag, die Karte ist nur nicht neu
  });

  for (const [was, meldung] of [["Aufnehmen", "Aufgenommen mit Nummer"], ["Wirklich ablehnen", "Abgelehnt."]] as const) {
    test(`wer beim Senden die Seite verlässt, sieht auch dort den neuen Stand: ${was}`, async ({ page }) => {
      const a = antrag("Kim", 9), { karte } = await oeffnen(page, a), aktion = await aktionenHalten(page);
      const antraege = page.getByRole("link", { name: /^Anträge/ }), vorher = await antraege.innerText();
      if (was !== "Aufnehmen") await knopf(karte, "Ablehnen …").click();
      await knopf(karte, was).click();
      await aktion.unterwegs();
      // Die nächste Seite ist fertig geladen, bevor etwas gespeichert ist. Next bricht jeden Teil ab, sobald er gelesen ist.
      const offen = new Set<Request>();
      let begonnen = false;
      page.on("request", (r) => { if (new URL(r.url()).pathname === "/admin/mitglieder" && !r.headers()["next-router-prefetch"]) begonnen = !!offen.add(r); });
      for (const ende of ["requestfinished", "requestfailed"] as const) page.on(ende as "requestfinished", (r) => offen.delete(r));
      await page.getByRole("link", { name: "Alle Mitglieder" }).click();
      await expect.poll(() => begonnen && !offen.size).toBe(true);
      await aktion.antworte();
      await expect(toast(page)).toContainText(`${a.name}: ${meldung}`);
      await aktion.antworte();
      await expect(page.getByRole("heading", { name: "Mitglieder", exact: true })).toBeVisible();
      await expect.poll(() => antraege.innerText()).not.toBe(vorher);
    });
  }

  test("wer beim Senden denselben Antrag noch einmal anklickt, behält ihn danach nicht", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 1400 }); // Liste und Knopf zugleich im Bild, sonst gäbe es keinen Haken
    const a = antrag("Kim", 9), b = antrag("Lea", 8), haken = await hakenHalten(page);
    const { karte, titel, ablehnen, zeile } = await oeffnen(page, a), aktion = await aktionenHalten(page);
    await knopf(karte, "Ablehnen …").click();
    await ablehnen.click();
    await aktion.unterwegs();
    await zeile(a).click();
    await aktion.antworte();
    await haken.steht();
    await haken.weiter();
    await aktion.antworte();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
  });

  test("hörte beim Klick auf „Aufnehmen“ noch niemand zu, kommt die Karte mit der Nummer trotzdem", async ({ page }) => {
    await page.addInitScript(() => { // KnopfBewegung bekommt keinen Klick mit, React schon
      const an = document.addEventListener.bind(document);
      document.addEventListener = (typ: string, f: EventListener, wie?: AddEventListenerOptions) => { if (typ !== "click" || !wie?.signal) an(typ, f, wie); };
    });
    const a = antrag("Kim", 9), { karte, titel, k } = await oeffnen(page, a);
    await k.click();
    await expect(titel).toHaveText(a.name);
    await expect(karte.locator(".hinweis")).toContainText(/^Aufgenommen mit Nummer \S+\./);
    await expect(knopf(karte, "Weiter")).toBeEnabled();
  });

  test("lädt die Seite nach dem Haken noch, ruht der alte Antrag, und nichts spielt zweimal", async ({ page }) => {
    const a = antrag("Kim", 9), b = antrag("Lea", 8), haken = await hakenHalten(page), { karte, titel, ablehnen, zeile } = await oeffnen(page, a);
    await knopf(karte, "Ablehnen …").click();
    const seite = await seiteHalten(page);
    await ablehnen.click();
    await haken.steht();
    await haken.weiter();
    await expect(toast(page)).toContainText(`${a.name}: Abgelehnt.`);
    await expect(ablehnen).not.toHaveAttribute("data-stand"); // der Haken ist ganz zu Ende
    await expect(ablehnen).toBeDisabled();
    await expect(knopf(karte, "Zurück")).toBeDisabled();
    await expect(knopf(karte, "Antrag ist Spam")).toBeDisabled();
    await seite.weiter();
    await expect(titel).toHaveText(`${b.name} aufnehmen`);
    await expect(zeile(a)).toHaveCount(0);
    await expect(karte.locator("[data-stand]")).toHaveCount(0);
    expect(stand(b.id)).toBe("neu");
  });

  test("ein Klick vor dem Start der App verlässt den Antrag nicht", async ({ page }) => {
    const a = antrag("Kim", 9), { titel, k, nummer } = await oeffnen(page, a);
    await page.route("**/_next/static/chunks/**", () => {}); // sie kommen nie an
    await page.reload({ waitUntil: "commit" });
    await nummer.fill("ZZ1");
    await k.click();
    await expect(titel).toHaveText(`${a.name} aufnehmen`);
    await expect(nummer).toHaveValue("ZZ1");
    expect(new URL(page.url()).searchParams.get("antrag")).toBe(a.id);
  });
});

test.describe("Knopf: Haken bei „Antrag zurückziehen“", () => {
  const weg = () => sqlLokal(`delete from public.mitgliedsantraege where antragsteller_id = '${PERSON_ID.eltern}'`, "Anträge von Eva löschen");
  test.beforeEach(weg);
  test.afterEach(weg);
  const anzahl = () => sqlWert(`select count(*) from public.mitgliedsantraege where antragsteller_id = '${PERSON_ID.eltern}'`, "Anträge zählen");

  async function oeffnen(page: Page) {
    const { error } = await (await alsKonto(NUTZER.eltern)).rpc("antrag_aus_konto", { p_daten: {} });
    if (error) throw error;
    await page.goto("/antrag");
    const frage = dialog(page, "Antrag zurückziehen");
    await gestartet(knopf(page, "Antrag zurückziehen"), page.locator(".glocke"));
    return {
      frage, ja: knopf(frage, "Ja, zurückziehen"), nein: knopf(frage, "Nein"), ausloeser: knopf(page, "Antrag zurückziehen"),
      steht: page.getByRole("region", { name: "Dein Antrag" }), stellen: knopf(page, "Antrag stellen"),
    };
  }
  const NACHSEHEN = "Es kam keine Antwort. Sieh unter „Mitglied werden“ nach, ob „Dein Antrag“ noch dasteht, bevor du es noch einmal versuchst.";

  test("Haken in der Rückfrage, dann kommt wieder das Formular", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.eltern);
    const { frage, ja, nein, ausloeser, steht, stellen } = await oeffnen(page), aktion = await aktionenHalten(page);
    await ausloeser.click();
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(nein).toBeDisabled();
    await aktion.antworte();
    await haken.steht();
    await expect(nein).toBeEnabled();
    await expect(ausloeser).toBeEnabled(); // die Seite dahinter ist schon neu
    await expect(steht).toBeAttached();
    await expect(frage).toBeVisible();
    await expect(ja).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(steht).toHaveCount(0);
    await expect(stellen).toBeVisible();
    await keineMeldung(page);
    expect([anzahl(), aktion.anzahl()]).toEqual(["0", 1]);

    // Derselbe Weg noch einmal: Der neue Antrag steht frisch da.
    await aktion.laufen();
    await stellen.click();
    await expect(steht).toBeVisible();
    await ausloeser.click();
    await expect(ja).toBeEnabled();
  });

  test("klappt es nach einem Umweg, geht der alte Fehler mit dem Haken", async ({ page }) => {
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.eltern);
    const { ja, ausloeser } = await oeffnen(page), aktion = await aktionenHalten(page);
    await ausloeser.click();
    await ja.click();
    await aktion.verliere();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(NACHSEHEN);
    await expect(ausloeser).toBeEnabled();
    await page.getByRole("link", { name: "Verein", exact: true }).click();
    await expect(page).toHaveURL(/\/verein/);
    await page.getByRole("link", { name: "Mitglied werden", exact: true }).first().click();
    await ausloeser.click();
    await ja.click();
    await aktion.antworte();
    await haken.steht();
    await keineMeldung(page);
  });

  test("kommt ein Nein, während schon die nächste Seite lädt, steht es dort einmal, und nichts hängt", async ({ page }) => {
    const gesagt = await mithoeren(page), nein = "Dieser Antrag wurde bereits bearbeitet.";
    await anmelden(page, NUTZER.eltern);
    const { ja, ausloeser, stellen } = await oeffnen(page), aktion = await aktionenHalten(page);
    const verein = await linkHalten(page, (url) => url.pathname.startsWith("/verein"));
    sqlLokal(`update public.antragspersonen p set stand = 'abgelehnt' from public.mitgliedsantraege a where a.id = p.antrag_id and a.antragsteller_id = '${PERSON_ID.eltern}'`, "Anderswo ablehnen");
    await ausloeser.click();
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await page.getByRole("link", { name: "Verein", exact: true }).click();
    await verein.angefragt;
    await aktion.antworte();
    await expect(toast(page)).toHaveText(nein);
    await aktion.laufen();
    verein.weiter();
    await expect(page).toHaveURL(/\/verein/);
    await page.getByRole("link", { name: "Mitglied werden", exact: true }).first().click();
    await expect(stellen).toBeEnabled();
    await expect(toast(page)).toHaveText(nein);
    expect(await gesagt(nein)).toBe(1);
  });

  test("ohne Antwort oder schon entschieden: Die Seite zeigt, was gilt", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    const { ja, ausloeser, steht, stellen } = await oeffnen(page), aktion = await aktionenHalten(page);
    await ausloeser.click();
    await ja.click();
    await aktion.verliere();
    await aktion.verliere();
    await expect(toast(page)).toHaveText(NACHSEHEN);
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(ausloeser).toBeEnabled();
    const neu = page.waitForEvent("load"); // auch der neue Stand kam nicht
    await ausloeser.click();
    await neu;
    await expect(steht).toBeVisible();
    await gestartet(ausloeser, page.locator(".glocke"));
    await aktion.laufen();

    abriss.verliere("leer antrag_zurueckziehen");
    await ausloeser.click();
    await ja.click();
    await expect(toast(page)).toHaveText(NACHSEHEN);
    await expect(stellen).toBeVisible();
    expect(anzahl()).toBe("0");

    abriss.verliere("");
    await oeffnen(page);
    sqlLokal(`update public.antragspersonen p set stand = 'abgelehnt' from public.mitgliedsantraege a where a.id = p.antrag_id and a.antragsteller_id = '${PERSON_ID.eltern}'`, "Anderswo ablehnen");
    await ausloeser.click();
    await ja.click();
    await expect(toast(page)).toHaveText("Dieser Antrag wurde bereits bearbeitet.");
    await expect(stellen).toBeVisible();
  });
});

test.describe("Knopf: Haken bei Rückmeldungen", () => {
  const TITEL = "ZZTestHaken";
  let beiseite = "";
  function aufraeumen() {
    if (beiseite) sqlLokal(`update public.rueckmeldungen set entfernt_am = null where id = any('{${beiseite}}')`, "Andere zurück");
    beiseite = "";
    sqlLokal(`delete from public.rueckmeldungen where titel like '${TITEL}%'`, "Rückmeldungen wegräumen");
  }
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  async function oeffnen(page: Page, ...titel: string[]) {
    sqlLokal(titel.map((t) => `insert into public.rueckmeldungen (art, titel) values ('fehler', '${t}');`).join("\n"), "Rückmeldungen anlegen");
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/ideen-fehler?art=fehler");
    const frage = dialog(page, "Fehler entfernen");
    await gestartet(knopf(page, `„${titel[0]}“ entfernen`));
    return { frage, ja: knopf(frage, "Entfernen"), zeile: (t: string) => page.getByRole("row").filter({ hasText: t }), ausloeser: (t: string) => knopf(page, `„${t}“ entfernen`) };
  }
  const entfernt = (titel: string) => sqlWert(`select count(*) from public.rueckmeldungen where titel = '${titel}' and entfernt_am is not null`, "Entfernte zählen");

  test("Haken in der Rückfrage, die Zeile geht erst danach", async ({ page }) => {
    const [eins, zwei, drei] = [`${TITEL} eins`, `${TITEL} zwei`, `${TITEL} drei`], haken = await hakenHalten(page);
    const { frage, ja, zeile, ausloeser } = await oeffnen(page, eins, zwei, drei), aktion = await aktionenHalten(page);
    const zahl = page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Fehler/ }), vorher = await zahl.innerText();
    await ausloeser(eins).click();
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(knopf(frage, "Abbrechen")).toBeDisabled();
    await aktion.antworte();
    await haken.steht();
    await expect.poll(() => zahl.innerText()).not.toBe(vorher); // die Seite dahinter ist schon neu
    await expect(page.locator("tr", { hasText: eins })).toHaveCount(1);
    await expect(ja).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(zeile(eins)).toHaveCount(0);
    await keineMeldung(page);
    expect([entfernt(eins), entfernt(zwei), aktion.anzahl()]).toEqual(["1", "0", 1]);

    // Wer beim Senden schließt, liest auf der Seite, welcher Eintrag es war.
    await ausloeser(zwei).click();
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(ausloeser(zwei)).toBeDisabled();
    await page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Alle/ }).click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`„${zwei}“ ist entfernt.`);
    await expect(ausloeser(drei)).toBeDisabled(); // bis der neue Stand da ist
    await aktion.antworte();
    await expect(page).not.toHaveURL(/art=fehler/);
    await expect(zeile(zwei)).toHaveCount(0);
    await expect(ausloeser(drei)).toBeEnabled();
  });

  test("der letzte Eintrag der Ansicht: Erst nach dem Haken ist sie leer", async ({ page }) => {
    beiseite = sqlWert("with weg as (update public.rueckmeldungen set entfernt_am = now() where art = 'fehler' and entfernt_am is null returning id) select coalesce(string_agg(id::text, ','), '') from weg", "Andere beiseite");
    const haken = await hakenHalten(page), { ja, ausloeser } = await oeffnen(page, TITEL);
    await ausloeser(TITEL).click();
    await ja.click();
    await haken.steht();
    await expect(page.locator("tr", { hasText: TITEL })).toHaveCount(1);
    await haken.weiter();
    await expect(page.getByText("Keine Fehler gemeldet.")).toBeVisible();
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });

  test("„Zurück“ im Browser schließt die Rückfrage, und sie geht nicht von selbst wieder auf", async ({ page }) => {
    const { frage, zeile, ausloeser } = await oeffnen(page, TITEL), ansichten = page.getByRole("navigation", { name: "Ansichten" });
    await ansichten.getByRole("link", { name: /^Ideen/ }).click();
    await expect(zeile(TITEL)).toHaveCount(0);
    await ansichten.getByRole("link", { name: /^Fehler/ }).click();
    await ausloeser(TITEL).click();
    await expect(frage).toBeVisible();
    await page.goBack();
    await expect(page).toHaveURL(/art=idee/);
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await page.goForward();
    await expect(zeile(TITEL)).toBeVisible();
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });

  test("klappt es nach einem Umweg, geht der alte Fehler mit dem Haken", async ({ page }) => {
    const haken = await hakenHalten(page), { ja, ausloeser } = await oeffnen(page, TITEL), aktion = await aktionenHalten(page);
    await ausloeser(TITEL).click();
    await ja.click();
    await aktion.verliere();
    await aktion.antworte();
    await expect(toast(page)).toContainText(`„${TITEL}“: Es kam keine Antwort.`);
    await expect(ausloeser(TITEL)).toBeEnabled();
    const mehr = page.getByRole("navigation", { name: "Einstellungen" });
    await mehr.getByRole("link", { name: /^Rechtstexte/ }).click();
    await expect(page).not.toHaveURL(/ideen-fehler/);
    await mehr.getByRole("link", { name: /^Ideen/ }).click();
    await ausloeser(TITEL).click();
    await ja.click();
    await aktion.antworte();
    await haken.steht();
    await keineMeldung(page);
  });

  test("kommt ein Nein, während schon die nächste Seite lädt, steht es dort einmal, und nichts hängt", async ({ page }) => {
    const [eins, zwei] = [`${TITEL} eins`, `${TITEL} zwei`], gesagt = await mithoeren(page), nein = `„${eins}“: Diesen Eintrag gibt es nicht.`;
    const { ja, zeile, ausloeser } = await oeffnen(page, eins, zwei), aktion = await aktionenHalten(page);
    const alle = await linkHalten(page, (url) => url.pathname.endsWith("/ideen-fehler") && !url.searchParams.has("art"));
    sqlLokal(`update public.rueckmeldungen set entfernt_am = now() where titel = '${eins}'`, "Anderswo entfernen");
    await ausloeser(eins).click();
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Alle/ }).click();
    await alle.angefragt;
    await aktion.antworte();
    await expect(toast(page)).toHaveText(nein);
    await aktion.laufen();
    alle.weiter();
    await expect(page).not.toHaveURL(/art=fehler/);
    await expect(zeile(eins)).toHaveCount(0);
    await expect(ausloeser(zwei)).toBeEnabled();
    await expect(toast(page)).toHaveText(nein);
    expect(await gesagt(nein)).toBe(1);
    await ausloeser(zwei).click();
    await expect(ja).toBeEnabled();
  });

  test("ohne Antwort oder schon entfernt: Die Liste zeigt, was gilt, und die Meldung nennt den Eintrag", async ({ page }) => {
    const [eins, zwei] = [`${TITEL} eins`, `${TITEL} zwei`], { ja, zeile, ausloeser } = await oeffnen(page, eins, zwei);
    abriss.verliere("502 rueckmeldung_entfernen");
    await ausloeser(eins).click();
    await ja.click();
    await expect(toast(page)).toHaveText(`„${eins}“: Es kam keine Antwort. Sieh unter „Ideen & Fehler“ nach, ob der Eintrag noch dasteht, bevor du es noch einmal versuchst.`);
    await expect(zeile(eins)).toHaveCount(0);
    abriss.verliere("");
    sqlLokal(`update public.rueckmeldungen set entfernt_am = now() where titel = '${zwei}'`, "Anderswo entfernen");
    await ausloeser(zwei).click();
    await ja.click();
    await expect(toast(page)).toHaveText(`„${zwei}“: Diesen Eintrag gibt es nicht.`);
    await expect(zeile(zwei)).toHaveCount(0);
  });
});
