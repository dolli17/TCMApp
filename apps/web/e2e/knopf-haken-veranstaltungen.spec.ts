import { expect, test, type Locator, type Page, type Request } from "@playwright/test";
import { ABRISS_URL, aktionenHalten, anmelden, erwarteKapsel, hakenHalten, NUTZER, PERSON_ID, serverMitAbriss, testName } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Der Haken vor dem Wechsel bei Veranstaltungen und in der Getränkekarte (docs/design/bewegung.md, Abschnitt 3).
 * Der Baustein selbst steht in knopf-haken.spec.ts. Hier geht es um Zusage oder Warteliste, um Rundnachrichten, die nur
 * einmal hinausdürfen, und um lange Formulare, deren Eingaben nie verloren gehen.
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
const keineMeldung = async (page: Page) => expect(await page.locator(":is(.hinweis.erfolg, .hinweis.fehler):visible").count()).toBe(0);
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
/** Bis eine Anfrage durch ist. Auch „failed“: Next bricht eine gelesene Antwort oft noch ab. */
const durch = (page: Page, welche: (r: Request) => boolean) => Promise.race([page.waitForEvent("requestfinished", welche), page.waitForEvent("requestfailed", welche)]);
/** Zurück im Netz: Die Warteliste lädt nach, und die Antwort ist da. */
async function wiederImNetz(page: Page) {
  const antwort = durch(page, (r) => !!r.headers()["next-action"]);
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  await antwort;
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

/** So beginnt alles, was diese Spec anlegt. Aufgeräumt wird nur das: Mit „ZZTestHaken“ beginnen auch Namen anderer Specs. */
const EIGEN = "HakenVa";
/** Ein Fest in 20 Tagen, veröffentlicht und mit Anmeldung. */
function fest(zweck: string, { plaetze = null, gebuehr = null, stand = "veroeffentlicht" }: {
  plaetze?: number | null; gebuehr?: number | null; stand?: "entwurf" | "veroeffentlicht";
} = {}) {
  const titel = testName(`${EIGEN}${zweck}`);
  const id = sqlWert(
    `insert into public.veranstaltungen (art, titel, ort, beginn, ende, stand, mit_anmeldung, anmeldeschluss, plaetze, begleitpersonen_erlaubt, gebuehr_cent, veroeffentlicht_am)
     values ('fest', '${titel}', 'Clubhaus', now() + interval '20 days', now() + interval '20 days 4 hours', '${stand}', true, now() + interval '15 days',
             ${plaetze ?? "null"}, true, ${gebuehr ?? "null"}, ${stand === "entwurf" ? "null" : "now()"}) returning id`, "Fest anlegen");
  return { id, titel };
}
/** Trägt jemanden ein oder um, an den Regeln vorbei: So ändert sich der Stand hinter dem Rücken der offenen Seite. */
const eintragen = (v: { id: string }, person: string, stand: "angemeldet" | "wartend" | "abgemeldet", begleitung = 0) => sqlLokal(
  `insert into public.anmeldungen (veranstaltung_id, person_id, stand, begleitpersonen, wartend_seit, abgemeldet_am)
   values ('${v.id}', '${person}', '${stand}', ${begleitung}, ${stand === "wartend" ? "now()" : "null"}, ${stand === "abgemeldet" ? "now()" : "null"})
   on conflict (veranstaltung_id, person_id) do update set stand = excluded.stand, begleitpersonen = excluded.begleitpersonen,
     wartend_seit = excluded.wartend_seit, abgemeldet_am = excluded.abgemeldet_am`, "Anmeldung eintragen");
const anmeldung = (v: { id: string }, person: string = PERSON_ID.mitglied) => sqlWert(
  `select coalesce((select stand || ' +' || begleitpersonen || coalesce(' ' || bemerkung, '') from public.anmeldungen where veranstaltung_id = '${v.id}' and person_id = '${person}'), 'keine')`,
  "Anmeldung lesen");

/** Räumt auch weg, was ein Test im Formular angelegt hat. */
test.afterEach(() => sqlLokal(
  `begin;
   set local session_replication_role = replica;
   create temp table weg on commit drop as select id from public.veranstaltungen where titel like 'ZZTest${EIGEN}%';
   create temp table geld on commit drop as select f.id from public.forderungen f join public.anmeldungen a on a.id = f.anmeldung_id where a.veranstaltung_id in (select id from weg);
   delete from public.zahlungen where forderung_id in (select id from geld);
   delete from public.forderungen where id in (select id from geld);
   delete from public.benachrichtigungen where veranstaltung_id in (select id from weg);
   delete from public.anmeldungen where veranstaltung_id in (select id from weg);
   delete from public.veranstaltungen where id in (select id from weg);
   delete from public.mitgliedschaften where person_id in (select id from public.personen where nachname like 'ZZTest${EIGEN}%');
   delete from public.personen where nachname like 'ZZTest${EIGEN}%';
   delete from public.getraenkepreise where getraenk_id in (select id from public.getraenke where name like 'ZZTest${EIGEN}%');
   delete from public.getraenke where name like 'ZZTest${EIGEN}%';
   commit;`, "Veranstaltungen und Getränke wegräumen"));

test.describe("Knopf: Haken bei der eigenen Anmeldung", () => {
  async function oeffnen(page: Page, v: { id: string; titel: string }, knopfName: string) {
    if (page.url() === "about:blank") await anmelden(page, NUTZER.mitglied);
    await page.goto(`/verein/veranstaltungen/${v.id}`);
    const seite = page.locator("#anmeldung"), k = knopf(seite, knopfName);
    await gestartet(k, seite.locator(".knopf").first());
    return {
      seite, k, karte: seite.locator(".event-mein"), fehler: seite.locator(".hinweis.fehler"),
      bemerkung: seite.getByLabel("Bemerkung"), mehr: knopf(seite, "Eine Begleitperson mehr"),
      begleitung: seite.locator(".zaehler output"),
    };
  }
  const ANMELDEN_OFFEN = "Es kam keine Antwort. Du bist vielleicht schon angemeldet. Ein zweiter Versuch meldet dich nicht doppelt an.";
  const AENDERN_OFFEN = "Es kam keine Antwort. Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht.";
  const ABMELDEN_OFFEN = "Es kam keine Antwort. Du bist vielleicht schon abgemeldet. Lade neu und sieh zuerst nach.";

  test("anmelden, auch angekündigt auf die Warteliste: erst der Haken, dann die Karte", async ({ page }) => {
    const v = fest("Zusage", { plaetze: 10, gebuehr: 1250 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    const { seite, karte, bemerkung, mehr, begleitung } = await oeffnen(page, v, "Verbindlich anmelden · 12,50 €");
    await mehr.click();
    await bemerkung.fill("vegetarisch");
    const k = knopf(seite, "Verbindlich anmelden · 25,00 €"), aktion = await aktionenHalten(page);
    await gestartet(k);
    const vorher = await lage(k);
    await k.dblclick();
    await aktion.unterwegs();
    await bemerkung.press("x");
    await bemerkung.press("Enter");
    await mehr.click();
    await expect(bemerkung).toHaveValue("vegetarisch"); // sonst stünde der Haken neben einer Bemerkung, die niemand gespeichert hat
    await expect(begleitung).toHaveText("1");
    await aktion.antworte();
    await haken.steht();
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(k).toBeVisible();
    expect(await lage(k)).toEqual(vorher);
    await keineMeldung(page);
    await haken.weiter();
    await expect(karte).toContainText("Du bist angemeldet");
    await expect(karte).toContainText("Du + 1 Begleitperson");
    await expect.poll(() => gesagt(`${v.titel}: Du bist angemeldet.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    expect(anmeldung(v)).toBe("angemeldet +1 vegetarisch");
    await aktion.laufen();

    const w = fest("Warteliste", { plaetze: 1 });
    eintragen(w, PERSON_ID.clara, "angemeldet");
    const zweite = await oeffnen(page, w, "Auf die Warteliste");
    await zweite.k.click();
    await haken.steht();
    await expect(zweite.k).toBeVisible();
    await haken.weiter();
    await expect(karte).toContainText("Du stehst auf der Warteliste");
    await expect.poll(() => gesagt(`${w.titel}: Du stehst auf der Warteliste.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
  });

  test("anders als angekündigt: sofort und ohne Haken", async ({ page }) => {
    const haken = await hakenHalten(page);
    for (const fall of [
      { plaetze: 1, name: "Anmelden", begleitung: 0, clara: "angemeldet", satz: "Für dich war kein Platz mehr frei. Du stehst auf der Warteliste." },
      { plaetze: 2, name: "Anmelden", begleitung: 1, clara: "angemeldet", satz: "Für euch alle war kein Platz mehr frei. Du stehst auf der Warteliste." },
      { plaetze: 1, name: "Auf die Warteliste", begleitung: 0, clara: "abgemeldet", satz: "Es war doch noch Platz: Du bist angemeldet." },
    ] as const) {
      const v = fest("Anders", { plaetze: fall.plaetze });
      if (fall.clara === "abgemeldet") eintragen(v, PERSON_ID.clara, "angemeldet");
      const { k, karte, mehr } = await oeffnen(page, v, fall.name);
      if (fall.begleitung) await mehr.click();
      await gestartet(k);
      eintragen(v, PERSON_ID.clara, fall.clara);
      await k.click();
      await expect(toast(page)).toHaveText(`${v.titel}: ${fall.satz}`);
      await expect(karte).toContainText(fall.clara === "abgemeldet" ? "Du bist angemeldet" : "Du stehst auf der Warteliste");
      expect(await haken.anzahl()).toBe(0);
    }
  });

  test("anmelden ohne Antwort: Die Eingaben bleiben, auch wenn das Nachladen scheitert; danach gilt, was in der Datenbank steht", async ({ page }) => {
    const v = fest("Offen", { plaetze: 10 }), haken = await hakenHalten(page);
    const { k, seite, karte, fehler, bemerkung, mehr, begleitung } = await oeffnen(page, v, "Anmelden"), erste = await aktionenHalten(page);
    await mehr.click();
    await bemerkung.fill("vegetarisch");
    // Angekommen, aber die Antwort geht zwischen Datenbank und Server verloren.
    abriss.verliere("veranstaltung_anmelden");
    await gestartet(k);
    await k.click();
    await erste.antworte();
    await expect(fehler).toHaveText(`${v.titel}: ${ANMELDEN_OFFEN}`);
    await expect(k).toBeVisible();
    await erste.laufen();
    await expect(karte).toContainText("Du bist angemeldet");
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist angemeldet.`);
    await expect(fehler).toHaveCount(0);
    expect(await haken.anzahl()).toBe(0);
    expect(anmeldung(v)).toBe("angemeldet +1 vegetarisch");
    // Der Entwurf für eine Änderung beginnt mit dem, was gesendet wurde.
    await knopf(seite, "Anmeldung ändern").click();
    await expect(bemerkung).toHaveValue("vegetarisch");

    // Störung: Auch das Nachladen scheitert.
    eintragen(v, PERSON_ID.mitglied, "abgemeldet");
    await page.reload();
    await gestartet(k, seite.locator(".knopf").first());
    await mehr.click();
    await bemerkung.fill("vegetarisch");
    abriss.verliere("502 /rpc/");
    await gestartet(k);
    const aktion = await aktionenHalten(page);
    await k.click();
    await aktion.antworte();
    await expect(fehler).toHaveText(`${v.titel}: ${ANMELDEN_OFFEN}`);
    await aktion.antworte();
    await expect(k).toBeEnabled();
    await expect(bemerkung).toHaveValue("vegetarisch");
    await expect(begleitung).toHaveText("1");
    // Derweil in der App geändert: Die Seite weiß davon erst nach dem Nein, und die Änderung beginnt nicht mit alten Eingaben.
    abriss.verliere("");
    await aktion.laufen();
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    await k.click();
    await expect(fehler).toHaveText(`${v.titel}: Du bist schon angemeldet.`);
    await expect(karte).toContainText("Du + 2 Begleitpersonen");
    await knopf(seite, "Anmeldung ändern").click();
    await expect(begleitung).toHaveText("2");
    await expect(bemerkung).toHaveValue("vegetarisch");
  });

  test("anmelden abgelehnt: Der Grund bleibt, die Seite zeigt den neuen Stand; ein zweiter Versuch räumt ihn weg", async ({ page }) => {
    const v = fest("Nein", { plaetze: 10 }), haken = await hakenHalten(page);
    const { k, fehler, bemerkung, karte } = await oeffnen(page, v, "Anmelden");
    await bemerkung.fill("vegetarisch");
    sqlLokal(`update public.veranstaltungen set begleitpersonen_erlaubt = false, ort = 'Halle' where id = '${v.id}'`, "Ohne Begleitung");
    await knopf(page, "Eine Begleitperson mehr").click();
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`${v.titel}: Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.`);
    await expect(bemerkung).toHaveValue("vegetarisch");
    await expect(page.getByRole("region", { name: "Eckdaten" })).toContainText("Halle"); // der neue Stand ist da
    await knopf(page, "Eine Begleitperson weniger").click(); // das Feld bleibt, bis es auf 0 steht
    await k.click();
    await haken.steht();
    await expect(fehler).toBeHidden();
    await haken.weiter();
    await expect(karte).toContainText("Bemerkung: vegetarisch");
    await expect(fehler).toHaveCount(0);
  });

  test("ändern: Ohne Antwort bleiben die Eingaben, dann Haken und Karte; wer dabei nachrückt, liest es sofort", async ({ page }) => {
    const v = fest("Aendern", { plaetze: 2 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    eintragen(v, PERSON_ID.clara, "angemeldet", 1);
    eintragen(v, PERSON_ID.mitglied, "wartend");
    const { seite, k: oeffner, karte, fehler, bemerkung } = await oeffnen(page, v, "Anmeldung ändern");
    const k = knopf(seite, "Änderung sichern");
    await oeffner.click();
    await bemerkung.fill("komme später");
    abriss.verliere("anmeldung_aendern");
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`${v.titel}: ${AENDERN_OFFEN}`);
    await expect(k).toBeEnabled(); // der neue Stand ist da
    // Beim Zurückkehren lädt die Warteliste nach. Der Grund bleibt, bis es einen neuen gibt.
    await wiederImNetz(page);
    await expect(fehler).toHaveText(`${v.titel}: ${AENDERN_OFFEN}`);
    await expect(bemerkung).toHaveValue("komme später");
    abriss.verliere("");
    sqlLokal(`update public.veranstaltungen set ort = 'Halle' where id = '${v.id}'`, "Ort ändern");
    await k.click();
    await haken.steht();
    // Zurück im Netz, während der Haken noch steht: Er läuft weiter, und die Seite wechselt erst danach.
    await expect(page.getByRole("region", { name: "Eckdaten" })).toContainText("Halle"); // der neue Stand ist schon da
    await wiederImNetz(page);
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(karte).toContainText("Bemerkung: komme später");
    await expect(fehler).toHaveCount(0);
    await expect(k).toHaveCount(0);
    await expect.poll(() => gesagt(`${v.titel}: Geändert – du stehst weiter auf der Warteliste.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);

    await oeffner.click();
    await bemerkung.fill("komme früher");
    eintragen(v, PERSON_ID.clara, "abgemeldet");
    await gestartet(k);
    await k.click();
    await expect(toast(page)).toHaveText(`${v.titel}: Geändert – du bist jetzt angemeldet.`);
    await expect(karte).toContainText("Du bist angemeldet");
    await expect(karte).toContainText("Bemerkung: komme früher");
    expect(await haken.anzahl()).toBe(0);

    // Beim Ändern in der App erst abgemeldet, dann neu angemeldet: Das Formular geht nicht mit den alten Eingaben wieder auf.
    eintragen(v, PERSON_ID.mitglied, "wartend");
    await page.reload();
    await gestartet(oeffner);
    await oeffner.click();
    eintragen(v, PERSON_ID.mitglied, "abgemeldet");
    await wiederImNetz(page);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    eintragen(v, PERSON_ID.mitglied, "wartend", 1);
    await knopf(seite, "Anmelden").click();
    await expect(karte).toContainText("Du + 1 Begleitperson");
    await expect(k).toHaveCount(0);
  });

  test("abmelden: Haken in der Rückfrage, dann wieder das leere Formular; ein Nein und eine fehlende Antwort stehen in der Karte", async ({ page }) => {
    test.setTimeout(90_000);
    await page.setViewportSize({ width: 390, height: 844 });
    const v = fest("Abmelden", { plaetze: 10 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    const { seite, k: oeffner, karte, fehler, begleitung } = await oeffnen(page, v, "Abmelden"), frage = dialog(page, "Abmelden");
    const ja = knopf(frage, "Ja, abmelden"), aktion = await aktionenHalten(page);
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(knopf(frage, "Nein")).toHaveAttribute("aria-disabled", "true"); // sonst sähe es aus, als ließe es sich noch stoppen
    await aktion.antworte();
    await haken.steht();
    await expect(karte).toContainText("Du bist angemeldet");
    await haken.weiter();
    await expect(frage).toHaveCount(0);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(begleitung).toHaveText("0");
    await expect.poll(() => gesagt(`${v.titel}: Du bist abgemeldet.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    await aktion.laufen();

    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    await page.reload();
    await gestartet(oeffner, knopf(seite, "Anmeldung ändern"));
    abriss.verliere("leer veranstaltung_abmelden");
    const erste = await aktionenHalten(page);
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await erste.antworte();
    await expect(frage).toHaveCount(0);
    await expect(fehler).toHaveText(`${v.titel}: ${ABMELDEN_OFFEN}`);
    await expect(karte).toBeVisible();
    await erste.laufen();
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist abgemeldet.`);
    await expect(fehler).toHaveCount(0);
    await expect(begleitung).toHaveText("0");

    abriss.verliere("");
    // Derweil in der App abgemeldet: Auch dann beginnt die nächste Anmeldung leer.
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    sqlLokal(`update public.anmeldungen set bemerkung = 'vegetarisch' where veranstaltung_id = '${v.id}'`, "Bemerkung setzen");
    await page.reload();
    await gestartet(oeffner, knopf(seite, "Anmeldung ändern"));
    eintragen(v, PERSON_ID.mitglied, "abgemeldet");
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await expect(fehler).toHaveText(`${v.titel}: Du bist nicht angemeldet.`);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(fehler).toBeVisible();
    await expect(begleitung).toHaveText("0");
    await expect(seite.getByLabel("Bemerkung")).toHaveValue("");

    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    await page.reload();
    await gestartet(oeffner, knopf(seite, "Anmeldung ändern"));
    const zweite = await aktionenHalten(page);
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await zweite.unterwegs();
    await page.keyboard.press("Escape");
    await expect(frage).toHaveCount(0);
    await expect(oeffner).toHaveAttribute("aria-disabled", "true");
    await expect(knopf(seite, "Anmeldung ändern")).toHaveAttribute("aria-disabled", "true");
    await zweite.antworte();
    await zweite.laufen();
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist abgemeldet.`);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(begleitung).toHaveText("0");

    // Derweil ist die Veranstaltung abgesagt: Behauptet wird nichts.
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    await page.reload();
    await gestartet(oeffner, knopf(seite, "Anmeldung ändern"));
    const dritte = await aktionenHalten(page);
    sqlLokal(`update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = '${v.id}'`, "Absagen");
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await dritte.verliere();
    await dritte.laufen();
    await expect(seite).toContainText("Diese Veranstaltung ist abgesagt.");
    await expect(fehler).toHaveText(`${v.titel}: ${ABMELDEN_OFFEN}`);
    expect(await gesagt("Du bist abgemeldet.")).toBe(0);
  });

  test("weiter, bevor die Antwort da ist: nichts hängt, und die Meldung nennt die Veranstaltung", async ({ page }) => {
    const v = fest("Weiter", { plaetze: 10 }), w = fest("Andere", { plaetze: 10 }), gesagt = await mithoeren(page);
    const { k } = await oeffnen(page, v, "Anmelden"), liste = (url: URL) => url.pathname === "/verein/veranstaltungen";
    const aktion = await aktionenHalten(page), seite = await linkHalten(page, liste);
    await k.click();
    await aktion.unterwegs();
    await page.getByRole("link", { name: "Zurück zu den Veranstaltungen" }).click();
    await seite.angefragt;
    await aktion.antworte();
    seite.weiter();
    await aktion.laufen();
    const andere = page.getByRole("link", { name: new RegExp(w.titel) }).first();
    await expect(andere).toBeVisible();
    await expect.poll(() => gesagt(`${v.titel}: Du bist angemeldet.`)).toBe(1); // als Toast, oder der Haken stand noch
    await andere.click();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(w.titel);
    await gestartet(k);
    await expect(k).toBeEnabled();
    expect(anmeldung(w)).toBe("keine");

    // Zurück im Browser, während noch gesendet wird. Next lädt die Liste dabei selbst einmal neu, und das ist zu früh.
    const zweite = await aktionenHalten(page);
    await k.click();
    await zweite.unterwegs();
    const geladen = durch(page, (r) => liste(new URL(r.url())) && r.headers()["rsc"] === "1" && !r.headers()["next-router-prefetch"]);
    await page.goBack();
    await geladen;
    await zweite.antworte();
    await zweite.laufen();
    await expect(andere).toBeVisible();
    await expect.poll(() => gesagt(`${w.titel}: Du bist angemeldet.`)).toBe(1);
    await expect(andere).toContainText("Angemeldet"); // die Liste ist nicht mehr von vorher
  });
});

test.describe("Knopf: Haken bei Veranstaltungen in der Verwaltung", () => {
  const stand = (v: { id: string }) => sqlWert(`select coalesce((select stand::text from public.veranstaltungen where id = '${v.id}'), 'weg')`, "Stand lesen");
  const jeKonto = (titel: string) => sqlWert(
    `select coalesce(max(n), 0) from (select count(*) n from public.benachrichtigungen b join public.veranstaltungen v on v.id = b.veranstaltung_id where v.titel = '${titel}' group by b.empfaenger_id) t`, "Nachrichten je Person zählen");
  const nachrichten = (titel: string) => Number(sqlWert(
    `select count(*) from public.benachrichtigungen b join public.veranstaltungen v on v.id = b.veranstaltung_id where v.titel = '${titel}'`, "Nachrichten zählen"));
  const anzahl = (titel: string) => Number(sqlWert(`select count(*) from public.veranstaltungen where titel = '${titel}'`, "Veranstaltungen zählen"));

  async function oeffnen(page: Page, v: { id: string; titel: string }, k: (kopf: Locator) => Locator) {
    if (page.url() === "about:blank") await anmelden(page, NUTZER.vorstand);
    await page.goto(`/admin/veranstaltungen/${v.id}`);
    const kopf = page.locator(".veranstaltung-aktionen");
    await gestartet(k(kopf), kopf.locator(".knopf:not(.gefahr-leise)").first());
    return {
      kopf, k: k(kopf), marke: kopf.locator(".statusmarke"), fehler: kopf.locator(".hinweis.fehler"), frage: dialog(page, "Rückfrage"),
      nachricht: kopf.getByLabel("Mitglieder benachrichtigen"),
    };
  }
  const VEROEFFENTLICHT = "Die Veranstaltung ist veröffentlicht.";
  const benachrichtigt = (titel: string) => `${titel}: ${VEROEFFENTLICHT} ${nachrichten(titel)} Mitglieder sind benachrichtigt.`;

  test("veröffentlichen: erst der Haken, dann der neue Stand und die Zahl der Benachrichtigten", async ({ page }) => {
    // Mit kurzem Titel passt „Anmeldung offen“ nicht mehr daneben: Käme es vor dem Haken, bräche die Zeile mit den Knöpfen um.
    const v = { ...fest("Raus", { stand: "entwurf" }), titel: `ZZTest${EIGEN}` }, haken = await hakenHalten(page), gesagt = await mithoeren(page);
    sqlLokal(`update public.veranstaltungen set titel = '${v.titel}' where id = '${v.id}'`, "Titel kürzen");
    await page.setViewportSize({ width: 1440, height: 900 });
    const { kopf, k, marke, nachricht } = await oeffnen(page, v, (kopf) => knopf(kopf, "Veröffentlichen")), aktion = await aktionenHalten(page);
    const vorher = await lage(k);
    await k.dblclick();
    await aktion.unterwegs();
    await expect(knopf(kopf, "Löschen")).toHaveAttribute("aria-disabled", "true");
    await nachricht.click({ force: true });
    await expect(nachricht).toBeChecked(); // schon abgeschickt
    await aktion.antworte();
    await haken.steht();
    await expect(marke).toHaveText("Entwurf");
    expect(await lage(k)).toEqual(vorher);
    await keineMeldung(page);
    await haken.weiter();
    await expect(marke).toHaveText("Veröffentlicht");
    expect(nachrichten(v.titel)).toBeGreaterThan(1);
    await expect(toast(page)).toHaveText(benachrichtigt(v.titel));
    expect(aktion.anzahl()).toBe(1);

    // Ohne Nachricht genügt der Haken.
    const still = fest("Still", { stand: "entwurf" });
    await aktion.laufen();
    const zweite = await oeffnen(page, still, (kopf) => knopf(kopf, "Veröffentlichen"));
    await zweite.nachricht.uncheck();
    await zweite.k.click();
    await haken.steht();
    await haken.weiter();
    await expect(zweite.marke).toHaveText("Veröffentlicht");
    await expect.poll(() => gesagt(`${still.titel}: ${VEROEFFENTLICHT}`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(nachrichten(still.titel)).toBe(0);
  });

  test("veröffentlichen ohne Antwort: Behauptet wird nichts, auch nicht über die Nachricht", async ({ page }) => {
    const haken = await hakenHalten(page), ENTWURF = (kopf: Locator) => knopf(kopf, "Veröffentlichen");
    // Der Stand ist gewechselt, aber zur Rundnachricht kam es nicht mehr.
    const v = fest("Ungewiss", { stand: "entwurf" }), erste = await oeffnen(page, v, ENTWURF);
    abriss.verliere("veranstaltung_veroeffentlichen");
    await erste.k.click();
    await expect(erste.fehler).toHaveText(`${v.titel}: Es kam keine Antwort. Steht dort „Veröffentlicht“, hat es geklappt, nur die Nachricht an die Mitglieder ging vielleicht nicht hinaus.`);
    await expect(erste.marke).toHaveText("Veröffentlicht");
    await expect(erste.fehler).toBeVisible();
    abriss.verliere("");
    const still = fest("Ungewissstill", { stand: "entwurf" }), zweite = await oeffnen(page, still, ENTWURF);
    abriss.verliere("leer veranstaltung_veroeffentlichen");
    await zweite.nachricht.uncheck();
    await zweite.k.click();
    await expect(zweite.fehler).toHaveText(`${still.titel}: Es kam keine Antwort. Steht dort „Veröffentlicht“, hat es geklappt.`);
    // Veröffentlicht ist sie, nur ob die Nachricht hinausging, weiß niemand. Eine Null hieße etwas anderes.
    abriss.verliere("");
    const w = fest("Nachricht", { stand: "entwurf" }), dritte = await oeffnen(page, w, ENTWURF);
    abriss.verliere("leer veranstaltung_ankuendigen");
    await dritte.k.click();
    await expect(dritte.fehler).toHaveText(`${w.titel}: ${VEROEFFENTLICHT} Ob die Mitglieder benachrichtigt sind, ist nicht sicher.`);
    await expect(dritte.marke).toHaveText("Veröffentlicht");
    expect(await haken.anzahl()).toBe(0);
  });

  test("absagen: Haken in der Rückfrage, dann steht da, was storniert und was zu erstatten ist; ohne Antwort oder Zahlen wird nichts erfunden", async ({ page }) => {
    const v = fest("Absage", { gebuehr: 1250 }), haken = await hakenHalten(page);
    for (const person of [PERSON_ID.clara, PERSON_ID.mitglied, PERSON_ID.bernd]) eintragen(v, person, "angemeldet");
    sqlLokal(`update public.veranstaltungen set anmeldeschluss = now() - interval '1 hour' where id = '${v.id}'; select private.veranstaltung_gebuehren_nachholen('${v.id}');`, "Gebühren erzeugen");
    const forderung = sqlWert(`select f.id from public.forderungen f join public.anmeldungen a on a.id = f.anmeldung_id where a.veranstaltung_id = '${v.id}' and a.person_id = '${PERSON_ID.clara}'`, "Gebühr lesen");
    expect((await (await alsKonto(NUTZER.admin)).rpc("zahlung_erfassen", { p_forderung: forderung, p_weg: "bar" })).error).toBeNull();
    const { kopf, k, marke, frage } = await oeffnen(page, v, (kopf) => knopf(kopf, "Absagen")), ja = knopf(frage, "Ja, absagen");
    const aktion = await aktionenHalten(page);
    await k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.dblclick();
    await aktion.unterwegs();
    await expect(knopf(frage, "Abbrechen")).toHaveAttribute("aria-disabled", "true");
    await aktion.antworte();
    await haken.steht();
    await expect(marke).toHaveText("Veröffentlicht");
    await keineMeldung(page);
    await haken.weiter();
    await expect(frage).toHaveCount(0);
    await expect(marke).toHaveText("Abgesagt");
    await expect(toast(page)).toHaveText(`${v.titel}: Abgesagt. 2 Gebühren sind storniert. Eine bleibt stehen, weil sie schon bezahlt oder im Einzug ist – bitte in den Finanzen erstatten.`);
    await expect(knopf(kopf, "Absagen")).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    await aktion.laufen();

    // Auch der Grund bleibt als Toast.
    for (const wie of ["veranstaltung_absagen", "leer veranstaltung_absagen"]) {
      abriss.verliere("");
      const w = fest("Absageoffen"), { k, marke, frage } = await oeffnen(page, w, (kopf) => knopf(kopf, "Absagen"));
      abriss.verliere(wie);
      await k.click();
      await gestartet(knopf(frage, "Ja, absagen"), knopf(frage, "Abbrechen"));
      await knopf(frage, "Ja, absagen").click();
      await expect(toast(page)).toHaveText(`${w.titel}: Es kam keine Antwort. Steht dort „Abgesagt“, hat es geklappt. Sieh dann in den Finanzen nach, ob noch Gebühren zu erstatten sind.`);
      await expect(frage).toHaveCount(0);
      await expect(marke).toHaveText("Abgesagt");
    }
    expect(await haken.anzahl()).toBe(0);
  });

  test("löschen: Haken, dann die Liste; auch wer die Rückfrage vorher schließt, steht nicht vor einer leeren Seite", async ({ page }) => {
    const haken = await hakenHalten(page), gesagt = await mithoeren(page), LOESCHEN = (kopf: Locator) => knopf(kopf, "Löschen");
    const liste = page.getByRole("heading", { level: 1, name: "Veranstaltungen" }), leer = page.getByText("Diesen Eintrag gibt es nicht.");
    const v = fest("Weg", { stand: "entwurf" }), { kopf, k, frage } = await oeffnen(page, v, LOESCHEN);
    const aktion = await aktionenHalten(page), seite = await linkHalten(page, (url) => url.pathname === "/admin/veranstaltungen"), ja = knopf(frage, "Ja, löschen");
    await k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(v.titel);
    await expect(leer).toHaveCount(0);
    await haken.weiter();
    await seite.angefragt;
    await expect(frage).toHaveCount(0);
    await expect(k).toHaveAttribute("aria-disabled", "true"); // die Liste lädt noch
    await expect(knopf(kopf, "Veröffentlichen")).toBeDisabled();
    seite.weiter();
    await expect(liste).toBeVisible();
    await expect(page).toHaveURL(/\/admin\/veranstaltungen(\?|$)/);
    await expect.poll(() => gesagt(`${v.titel}: Der Entwurf ist gelöscht.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    expect(stand(v)).toBe("weg");
    // Zurück im Browser: Die gelöschte steht nicht noch einmal da.
    await page.goBack();
    await expect(leer).toBeVisible();

    // Rückfrage beim Senden geschlossen.
    const w = fest("Wegzwei", { stand: "entwurf" });
    await oeffnen(page, w, LOESCHEN);
    await k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await expect(frage).toHaveCount(0);
    await aktion.antworte();
    await expect(liste).toBeVisible();
    await expect(toast(page)).toHaveText(`${w.titel}: Der Entwurf ist gelöscht.`);
  });

  test("löschen und derweil weitergehen: Man bleibt, wo man hinwollte. Ein Nein nennt den Entwurf", async ({ page }) => {
    const v = fest("Wegweiter", { stand: "entwurf" }), LOESCHEN = (kopf: Locator) => knopf(kopf, "Löschen"), gesagt = await mithoeren(page);
    const { k, frage } = await oeffnen(page, v, LOESCHEN), ja = knopf(frage, "Ja, löschen"), aktion = await aktionenHalten(page);
    await k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.click();
    await aktion.unterwegs();
    await page.keyboard.press("Escape");
    await page.getByRole("link", { name: "Bearbeiten", exact: true }).click();
    await aktion.antworte();
    await aktion.laufen();
    await expect.poll(() => gesagt(`${v.titel}: Der Entwurf ist gelöscht.`)).toBe(1);
    await expect(page).toHaveURL(/bearbeiten/);

    const w = fest("Wegnein", { stand: "entwurf" }), zweite = await oeffnen(page, w, LOESCHEN);
    eintragen(w, PERSON_ID.clara, "angemeldet");
    await zweite.k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.click();
    await expect(toast(page)).toHaveText(`${w.titel}: Nur ein Entwurf ohne Anmeldungen lässt sich löschen.`);
    await expect(frage).toHaveCount(0);
    await expect(zweite.k).toHaveCount(0); // der neue Stand

    const x = fest("Wegoffen", { stand: "entwurf" }), dritte = await oeffnen(page, x, LOESCHEN);
    abriss.verliere("leer veranstaltung_loeschen");
    await dritte.k.click();
    await gestartet(ja, knopf(frage, "Abbrechen"));
    await ja.click();
    await expect(toast(page)).toHaveText(`${x.titel}: Es kam keine Antwort. Steht der Entwurf nicht mehr in der Liste, ist er gelöscht.`);
    await expect(page.getByText("Diesen Eintrag gibt es nicht.")).toBeVisible();
    await expect(toast(page)).toBeVisible();
  });

  test("Mitglied nachtragen: Haken, dann steht es in der Liste und das Formular ist leer", async ({ page }) => {
    const v = fest("Nachtrag"), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    await oeffnen(page, v, (kopf) => knopf(kopf, "Absagen"));
    const form = page.getByRole("form", { name: "Teilnehmer nachtragen" }), k = knopf(form, "Anmelden"), aktion = await aktionenHalten(page);
    const name = form.getByLabel("Mitglied nachtragen"), begleitung = form.getByLabel("Begleitpersonen"), bemerkung = form.getByLabel("Bemerkung");
    const liste = page.getByRole("region", { name: "Teilnehmer" }), fehler = form.locator(".hinweis.fehler");
    await name.fill("Niemand");
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText("Bitte ein Mitglied aus der Liste wählen.");
    await name.fill("Cross, Clara");
    await begleitung.fill("2");
    await bemerkung.fill("vegetarisch");
    const vorher = await lage(k);
    await k.dblclick();
    await aktion.unterwegs();
    await bemerkung.press("x");
    await expect(bemerkung).toHaveValue("vegetarisch");
    await page.getByLabel("Teilnehmer suchen").fill("a"); // das ruht nicht mit
    await expect(page.getByLabel("Teilnehmer suchen")).toHaveValue("a");
    await aktion.antworte();
    await haken.steht();
    await expect(liste).toContainText("Noch niemand angemeldet.");
    expect(await lage(k)).toEqual(vorher);
    await expect(fehler).toBeHidden();
    await expect(name).toHaveValue("Cross, Clara");
    await haken.weiter();
    await expect(liste).toContainText("Clara Cross");
    for (const [feld, wert] of [[name, ""], [begleitung, "0"], [bemerkung, ""]] as const) await expect(feld).toHaveValue(wert);
    await expect(fehler).toHaveCount(0);
    await expect.poll(() => gesagt("Clara Cross: Angemeldet.")).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    await aktion.laufen();

    // Ein Nein und eine fehlende Antwort stehen am Formular, die Eingaben bleiben.
    eintragen(v, PERSON_ID.mitglied, "angemeldet");
    await name.fill("Aufschlag, Anna");
    await bemerkung.fill("kommt später");
    await k.click();
    await expect(fehler).toHaveText("Anna Aufschlag: Dieses Mitglied ist schon angemeldet.");
    await expect(bemerkung).toHaveValue("kommt später");
    // Auch das Nachladen scheitert. Das nach dem Nein davor muss fertig sein, sonst träfe es dieses und die Seite wäre weg.
    await expect(k).toBeEnabled();
    abriss.verliere("leer /rpc/");
    await name.fill("Block, Bernd");
    const stoerung = await aktionenHalten(page);
    await k.click();
    await stoerung.antworte();
    await expect(fehler).toHaveText("Bernd Block: Es kam keine Antwort. Steht der Name in der Liste, ist die Anmeldung da. Ein zweiter Versuch meldet niemanden doppelt an.");
    await stoerung.antworte();
    await expect(k).toBeEnabled();
    await expect(name).toHaveValue("Block, Bernd");
    await expect(bemerkung).toHaveValue("kommt später");
    abriss.verliere("");
    await stoerung.laufen();
    await k.click();
    await expect(fehler).toHaveText("Bernd Block: Dieses Mitglied ist schon angemeldet.");
    await page.getByLabel("Teilnehmer suchen").fill("");
    await expect(liste).toContainText("Bernd Block");
    await k.click();
    await expect(fehler).toHaveText("Bernd Block steht schon in der Liste.");
    await expect(bemerkung).toHaveValue("kommt später");
  });

  test("nachtragen nach einem Nein oder ohne Antwort: Der zweite Versuch meint dieselbe Person", async ({ page }) => {
    const v = fest("Zwilling"), haken = await hakenHalten(page), nach = testName(`${EIGEN}Zwilling`), name = `${nach}, Test`;
    const mitglied = (vorname: string, nr: number) => sqlLokal(
      `with p as (insert into public.personen (vorname, nachname, geburtsdatum) values ('${vorname}', '${nach}', '1980-01-0${nr}') returning id)
       insert into public.mitgliedschaften (person_id, nummer, beginn) select id, '${nach.slice(-12)}-${nr}', '2020-01-01' from p`, "Mitglied anlegen");
    for (const nr of [1, 2]) mitglied("Test", nr);
    const { marke } = await oeffnen(page, v, (kopf) => knopf(kopf, "Absagen"));
    const form = page.getByRole("form", { name: "Teilnehmer nachtragen" }), k = knopf(form, "Anmelden"), fehler = form.locator(".hinweis.fehler");
    const feld = form.getByLabel("Mitglied nachtragen"), begleitung = form.getByLabel("Begleitpersonen"), da = page.getByRole("list", { name: "Teilnehmer" }).getByRole("listitem");
    // Begleitpersonen gibt es inzwischen nicht mehr. Das Feld bleibt, bis es auf 0 steht.
    sqlLokal(`update public.veranstaltungen set begleitpersonen_erlaubt = false, ort = 'Halle' where id = '${v.id}'`, "Ohne Begleitung");
    await feld.fill(name);
    await begleitung.fill("2");
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`Test ${nach}: Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.`);
    await expect(page.locator(".verwaltung-kopf")).toContainText("Halle"); // der neue Stand ist da
    await begleitung.fill("-1"); // vertippt
    await begleitung.fill("0");
    abriss.verliere("502 anmeldung_anlegen");
    await k.click();
    await expect(da).toHaveCount(1);
    abriss.verliere("");
    await expect(k).toBeEnabled();
    await feld.press("End");
    await feld.press("Space"); // immer noch derselbe Name
    await k.click();
    await expect(fehler).toHaveText(`Test ${nach} steht schon in der Liste.`);
    await expect(da).toHaveCount(1);
    // Neu eingetippt ist die andere gemeint.
    await feld.fill("");
    await feld.fill(name);
    await k.click();
    await haken.steht();
    await haken.weiter();
    await expect(da).toHaveCount(2);

    // Die gemeinte Person ist inzwischen ausgetreten, eine andere heißt genauso: Die wird es nicht von selbst.
    const gleich = `${nach}, Neu`, bemerkung = form.getByLabel("Bemerkung");
    mitglied("Neu", 3);
    await page.reload();
    await gestartet(k);
    await feld.fill(gleich);
    await bemerkung.fill("ohne Nüsse");
    sqlLokal(`update public.mitgliedschaften set ende = '2021-01-01' where nummer = '${nach.slice(-12)}-3'`, "Austreten");
    mitglied("Neu", 4);
    await k.click();
    await expect(fehler).toHaveText(`Neu ${nach}: Kein aktives Mitglied.`);
    await expect(k).toBeEnabled(); // die neue Liste ist da
    await k.click();
    await expect(fehler).toHaveText(`Neu ${nach} steht nicht mehr zur Wahl. Bitte wähle das Mitglied neu aus der Liste.`);
    await expect(feld).toHaveValue("");
    await expect(bemerkung).toHaveValue("ohne Nüsse");
    await expect(da).toHaveCount(2);
    await feld.fill(gleich);
    await k.click();
    await haken.steht();
    await haken.weiter();
    await expect(da).toHaveCount(3);

    // Derweil abgesagt: Der Grund bleibt stehen.
    sqlLokal(`update public.veranstaltungen set stand = 'abgesagt', abgesagt_am = now() where id = '${v.id}'`, "Absagen");
    await feld.fill("Block, Bernd");
    await k.click();
    await expect(marke).toHaveText("Abgesagt");
    await expect(fehler).toHaveText("Bernd Block: Anmelden geht nur bei einer veröffentlichten Veranstaltung.");
  });

  test.describe("Formular", () => {
    const form = (page: Page) => page.locator(".veranstaltungs-formular");
    const BEGINN = `${new Date(Date.now() + 200 * 864e5).toISOString().slice(0, 10)}T18:00`;
    async function neu(page: Page, zweck: string, liste?: string) {
      const titel = testName(`${EIGEN}${zweck}`);
      if (page.url() === "about:blank") await anmelden(page, NUTZER.vorstand);
      await page.goto(liste ?? "/admin/veranstaltungen/neu");
      if (liste) await page.getByRole("link", { name: "Neue Veranstaltung" }).first().click();
      const f = form(page), k = knopf(f, "Veröffentlichen"), entwurf = knopf(f, "Als Entwurf speichern");
      await gestartet(k);
      await f.getByLabel("Titel").fill(titel);
      await f.getByLabel("Beschreibung").fill("Mit Grill und Musik.");
      await f.getByLabel("Beginn", { exact: true }).fill(BEGINN);
      await f.getByLabel("Ort").fill("Clubhaus");
      return { titel, k, entwurf, fehler: f.locator(".hinweis.fehler"), beschreibung: f.getByLabel("Beschreibung") };
    }
    const AKTE = /\/admin\/veranstaltungen\/[0-9a-f-]{36}$/;

    test("veröffentlichen: Haken, dann die Veranstaltung, und dort steht die Zahl der Benachrichtigten", async ({ page }) => {
      const haken = await hakenHalten(page), { titel, k, entwurf, beschreibung } = await neu(page, "Neu");
      const aktion = await aktionenHalten(page), seite = await linkHalten(page, (url) => AKTE.test(url.pathname));
      await gestartet(k);
      const vorher = await lage(k);
      await k.dblclick();
      await aktion.unterwegs();
      await beschreibung.press("x");
      await expect(beschreibung).toHaveValue("Mit Grill und Musik.");
      await expect(entwurf).toBeDisabled();
      await expect(entwurf).not.toHaveAttribute("data-stand"); // es bewegt sich nur der geklickte
      await k.scrollIntoViewIfNeeded(); // das Tippen rollte ihn weg: Einen Haken, den niemand sieht, gibt es nicht
      await aktion.antworte();
      await haken.steht();
      expect(await lage(k)).toEqual(vorher);
      await keineMeldung(page);
      await haken.weiter();
      await seite.angefragt;
      // Solange die Veranstaltung lädt, entsteht keine zweite.
      await expect(k).toBeDisabled();
      await expect(entwurf).toBeDisabled();
      await form(page).getByLabel("Titel").press("Enter");
      await expect(toast(page)).toHaveText(benachrichtigt(titel));
      await expect(toast(page)).toHaveCount(0, { timeout: 10_000 });
      seite.weiter();
      await expect(page).toHaveURL(AKTE);
      await expect(page.getByRole("heading", { level: 1 })).toHaveText(titel);
      await expect(toast(page)).toHaveText(benachrichtigt(titel)); // hier noch einmal: Dort konnte ihn niemand mehr lesen
      expect(aktion.anzahl()).toBe(1);
      expect(anzahl(titel)).toBe(1);
    });
    test("Entwurf und Speichern: Haken, dann die Veranstaltung; ein Nein bleibt am Formular", async ({ page }) => {
      const haken = await hakenHalten(page), gesagt = await mithoeren(page), { titel, k, entwurf, fehler } = await neu(page, "Entwurf");
      await form(page).getByLabel("Titel").fill("");
      await entwurf.click();
      await expect(fehler).toBeVisible();
      await form(page).getByLabel("Titel").fill(titel);
      await gestartet(entwurf);
      await entwurf.click();
      await haken.steht();
      await expect(entwurf).toHaveAttribute("data-stand", "erfolg");
      await expect(k).not.toHaveAttribute("data-stand");
      await expect(fehler).toBeHidden();
      await haken.weiter();
      await expect(page).toHaveURL(AKTE);
      await expect(page.locator(".statusmarke").first()).toHaveText("Entwurf");
      await expect.poll(() => gesagt(`${titel}: Gespeichert.`)).toBe(1);
      await expect(toast(page)).toHaveCount(0);
      expect(anzahl(titel)).toBe(1);

      const v = fest("Aendern", { plaetze: 10 }), speichern = knopf(form(page), "Speichern"), plaetze = form(page).getByLabel("Plätze höchstens");
      eintragen(v, PERSON_ID.clara, "angemeldet", 4);
      await page.goto(`/admin/veranstaltungen/${v.id}/bearbeiten`);
      await gestartet(speichern);
      await plaetze.fill("2");
      await speichern.click();
      await expect(fehler).toHaveText(`${v.titel}: Es sind schon 5 Personen angemeldet. Weniger Plätze gehen nicht.`);
      await expect(plaetze).toHaveValue("2");
      await plaetze.fill("6");
      await expect(speichern).toBeEnabled();
      await speichern.click();
      await haken.steht();
      await expect(fehler).toBeHidden();
      await haken.weiter();
      await expect(page).toHaveURL(AKTE);
      await expect(page.getByText("von 6 Plätzen")).toBeVisible();
      await expect(page.locator(".hinweis.fehler")).toHaveCount(0);
    });

    test("neu und keine Antwort: Alles Eingetippte bleibt, und da steht, wo nachzusehen ist. Ist nur die Nachricht ungewiss, geht es weiter", async ({ page }) => {
      const haken = await hakenHalten(page), { titel, k, entwurf, fehler, beschreibung } = await neu(page, "Verloren"), aktion = await aktionenHalten(page);
      await gestartet(k);
      await form(page).getByLabel("Titel").press("Enter");
      await aktion.verliere(); // kam nie an
      const DOPPELT = "Steht sie dort schon, legt ein zweiter Versuch sie doppelt an";
      await expect(fehler).toHaveText(`${titel}: Es kam keine Antwort. Sieh zuerst in einem neuen Tab in der Liste der Veranstaltungen unter „Kommend“ nach: ${DOPPELT}, und alle bekommen eine zweite Nachricht.`);
      // Der Satz steht unten am langen Formular. Er kommt ins Bild, und ein zweites Enter schickt nichts mehr ab.
      await expect(fehler).toBeInViewport({ ratio: 1 });
      await expect(k).toBeEnabled();
      await page.keyboard.press("Enter");
      await expect(k).toBeEnabled();
      expect(aktion.anzahl()).toBe(1);
      await aktion.laufen();
      await form(page).getByLabel("Mitglieder beim Veröffentlichen benachrichtigen").uncheck();
      await form(page).getByLabel("Beginn", { exact: true }).fill("2020-07-10T18:00");
      abriss.verliere("veranstaltung_speichern");
      await k.click();
      await expect(fehler).toHaveText(`${titel}: Es kam keine Antwort. Sieh zuerst in einem neuen Tab in der Liste der Veranstaltungen unter „Vergangen“ nach: ${DOPPELT}.`);
      await expect(k).toBeEnabled();
      await entwurf.click();
      await expect(fehler).toHaveText(`${titel}: Es kam keine Antwort. Sieh zuerst in einem neuen Tab in der Liste der Veranstaltungen unter „Entwürfe“ nach: ${DOPPELT}.`);
      await expect(page).toHaveURL(/\/neu$/);
      await expect(beschreibung).toHaveValue("Mit Grill und Musik.");
      await expect(form(page).getByLabel("Beginn", { exact: true })).toHaveValue("2020-07-10T18:00");
      await expect(form(page).getByLabel("Ort")).toHaveValue("Clubhaus");

      const zuletzt = `${titel}zuletzt`;
      await form(page).getByLabel("Titel").fill(zuletzt);
      await form(page).getByLabel("Beginn", { exact: true }).fill(BEGINN);
      await form(page).getByLabel("Mitglieder beim Veröffentlichen benachrichtigen").check();
      abriss.verliere("veranstaltung_ankuendigen");
      await expect(k).toBeEnabled();
      await k.click();
      await expect(page).toHaveURL(AKTE);
      await expect(page.getByRole("heading", { level: 1 })).toHaveText(zuletzt);
      await expect(toast(page)).toHaveClass(/fehler/);
      await expect(toast(page)).toHaveText(`${zuletzt}: ${VEROEFFENTLICHT} Ob die Mitglieder benachrichtigt sind, ist nicht sicher.`);
      expect(await haken.anzahl()).toBe(0);
      expect(anzahl(zuletzt)).toBe(1);
    });

    test("Entwurf veröffentlichen ohne Antwort: Der zweite Versuch holt die Nachricht nach und schickt sie nur einmal", async ({ page }) => {
      const v = fest("Nachholen", { stand: "entwurf" }), haken = await hakenHalten(page), k = knopf(form(page), "Veröffentlichen"), fehler = form(page).locator(".hinweis.fehler");
      await anmelden(page, NUTZER.vorstand);
      await page.goto(`/admin/veranstaltungen/${v.id}/bearbeiten`);
      await gestartet(k);
      await form(page).getByLabel("Beschreibung").fill("Mit Grill und Musik.");
      abriss.verliere("veranstaltung_speichern");
      await k.click();
      await expect(fehler).toHaveText(`${v.titel}: Es kam keine Antwort. Deine Eingaben sind vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht, die Nachricht geht nur einmal hinaus.`);
      expect(stand(v)).toBe("veroeffentlicht");
      expect(nachrichten(v.titel)).toBe(0);
      await expect(form(page).getByLabel("Beschreibung")).toHaveValue("Mit Grill und Musik.");
      abriss.verliere("");
      await expect(k).toBeEnabled();
      await k.click();
      await haken.steht();
      await haken.weiter();
      await expect(page).toHaveURL(AKTE);
      await expect(toast(page)).toHaveText(benachrichtigt(v.titel));
      expect(nachrichten(v.titel)).toBeGreaterThan(1);
      expect(jeKonto(v.titel)).toBe("1");
    });

    test("beim Senden oder während des Hakens weitergehen: Es entsteht keine zweite, und niemand wird zurückgeholt", async ({ page }) => {
      const haken = await hakenHalten(page), gesagt = await mithoeren(page), erste = await neu(page, "Weiter"), aktion = await aktionenHalten(page);
      await gestartet(erste.k);
      await erste.k.click();
      await aktion.unterwegs();
      await page.getByRole("link", { name: "Eingang" }).first().click();
      await aktion.antworte();
      await aktion.laufen();
      await expect(page).toHaveURL(/\/admin(\/eingang)?$/);
      await expect.poll(() => gesagt(benachrichtigt(erste.titel))).toBe(1);
      await expect(page).toHaveURL(/\/admin(\/eingang)?$/);
      expect(anzahl(erste.titel)).toBe(1);

      const { titel, k, entwurf } = await neu(page, "Hakenweiter");
      const seite = await linkHalten(page, (url) => /\/admin(\/eingang)?$/.test(url.pathname));
      await gestartet(k);
      await k.click();
      await haken.steht();
      await page.getByRole("link", { name: "Eingang" }).first().click();
      await seite.angefragt;
      await haken.weiter();
      await expect(k).not.toHaveAttribute("data-stand");
      await expect(k).toBeDisabled(); // das Formular steht noch da, bis die andere Seite kommt
      await expect(entwurf).toBeDisabled();
      seite.weiter();
      await expect(page).toHaveURL(/\/admin(\/eingang)?$/);
      expect(anzahl(titel)).toBe(1);
    });

    test("anlegen und wieder löschen, zurück im Browser, während der Haken steht: Die Liste dahinter ist neu", async ({ page }) => {
      const haken = await hakenHalten(page), { titel, entwurf } = await neu(page, "Zurueck", "/admin/veranstaltungen?reiter=entwuerfe");
      const eintrag = page.getByRole("link", { name: new RegExp(titel) }), liste = page.getByRole("heading", { level: 1, name: "Veranstaltungen" });
      await gestartet(entwurf);
      await entwurf.click();
      await haken.steht();
      await page.goBack();
      await expect(liste).toBeVisible();
      await expect(toast(page)).toHaveText(`${titel}: Gespeichert.`);
      await eintrag.click();
      const frage = dialog(page, "Rückfrage"), ja = knopf(frage, "Ja, löschen"), k = knopf(page, "Löschen");
      await gestartet(k, knopf(page, "Veröffentlichen"));
      await k.click();
      await gestartet(ja, knopf(frage, "Abbrechen"));
      await haken.weiter(); // der vorige zählt nicht mehr
      await ja.click();
      await haken.steht();
      await page.goBack();
      await expect(liste).toBeVisible();
      await expect(toast(page)).toHaveText(`${titel}: Der Entwurf ist gelöscht.`);
      await expect(eintrag).toHaveCount(0);
    });

  });
});

test.describe("Knopf: Haken in der Getränkekarte", () => {
  const SEITE = "/admin/einstellungen/getraenke";
  const anzahl = (name: string) => Number(sqlWert(`select count(*) from public.getraenke where name = '${name}'`, "Getränke zählen"));
  const oeffner = (page: Page) => page.locator(".knopf.haupt", { hasText: "Getränk anlegen" }).first();
  const zeile = (page: Page, name: string) => page.getByRole("list", { name: "Getränke" }).getByRole("button", { name: new RegExp(`^${name} `) });
  const NACHSEHEN = "Es kam keine Antwort. Sieh zuerst in der Getränkekarte nach, ob es schon angelegt ist.";
  const SCHADET_NICHT = "Es kam keine Antwort. Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht.";
  /** Ein Getränk zu 1,50 €, an der Verwaltung vorbei. */
  function getraenk(zweck: string) {
    const name = testName(`${EIGEN}${zweck}`);
    sqlLokal(`with g as (insert into public.getraenke (name, position) values ('${name}', 999) returning id)
              insert into public.getraenkepreise (getraenk_id, gueltig_ab, preis_cent) select id, current_date, 150 from g`, "Getränk anlegen");
    return name;
  }

  test("anlegen: Kapsel, und das Blatt bleibt leer für das nächste offen; ohne Antwort bleiben die Eingaben", async ({ page }) => {
    test.setTimeout(90_000);
    const name = testName(`${EIGEN}Limo`), zweites = `${name}zwei`, d = dialog(page, "Getränk anlegen"), k = knopf(d, "Getränk anlegen");
    await anmelden(page, NUTZER.vorstand);
    await page.goto(SEITE);
    async function senden() {
      await gestartet(oeffner(page));
      await oeffner(page).click();
      await d.getByLabel("Name").fill(name);
      await d.getByLabel("Preis in €").fill("2,50");
      await gestartet(k);
      await k.dblclick();
    }
    // Beim Senden geschlossen, und die Antwort fehlt: Der Grund geht mit dem nächsten Ergebnis.
    const erste = await aktionenHalten(page);
    await senden();
    await erste.unterwegs();
    await knopf(d, "Schließen").click();
    await expect(d).toHaveCount(0);
    await erste.verliere();
    await expect(toast(page)).toHaveText(`${name}: ${NACHSEHEN}`);
    await erste.laufen();

    const aktion = await aktionenHalten(page);
    await senden();
    await aktion.antworte();
    await erwarteKapsel(k);
    await expect(d.getByLabel("Name")).toHaveValue("");
    await expect(page.locator(".hinweis:visible", { hasText: name })).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    expect(anzahl(name)).toBe(1);
    await aktion.laufen();

    await d.getByLabel("Name").fill(name);
    await d.getByLabel("Preis in €").fill("3,00");
    await d.getByLabel("Beschreibung").fill("0,5 Liter");
    await k.click();
    await expect(d.locator(".hinweis.fehler")).toHaveText(`${name}: Ein Getränk mit diesem Namen gibt es schon.`);
    await d.getByLabel("Name").fill(zweites);
    abriss.verliere("getraenk_speichern");
    await k.click();
    await expect(d.locator(".hinweis.fehler")).toHaveText(`${zweites}: ${NACHSEHEN}`);
    await expect(d.getByLabel("Name")).toHaveValue(zweites);
    await expect(d.getByLabel("Preis in €")).toHaveValue("3,00");
    await expect(d.getByLabel("Beschreibung")).toHaveValue("0,5 Liter");
    abriss.verliere("");
    await knopf(d, "Schließen").click();
    await expect(zeile(page, zweites)).toBeVisible(); // die Karte dahinter ist jetzt neu
    expect(anzahl(zweites)).toBe(1);
  });

  test("ändern: Haken, dann geht das Blatt zu; ohne Antwort bleibt es offen, und Preis und Stilllegen gehen weiter", async ({ page }) => {
    test.setTimeout(90_000);
    const name = getraenk("Tee"), anderes = getraenk("Kaffee"), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    await anmelden(page, NUTZER.vorstand);
    await page.goto(SEITE);
    const d = page.getByRole("dialog").filter({ hasText: "Getränk bearbeiten" }), k = knopf(d, "Änderungen speichern"), fehler = d.locator(".hinweis.fehler");
    await gestartet(zeile(page, name), oeffner(page));
    await zeile(page, name).click();
    await d.getByLabel("Beschreibung").fill("0,3 Liter");
    await gestartet(k);
    const aktion = await aktionenHalten(page);
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    await expect(d).toBeVisible();
    await expect(k).toBeVisible();
    await haken.weiter();
    await expect(d).toHaveCount(0);
    await expect(zeile(page, name)).toContainText("0,3 Liter");
    await expect.poll(() => gesagt(`${name}: Getränk gespeichert.`)).toBe(1);
    await expect(toast(page)).toHaveCount(0);
    expect(aktion.anzahl()).toBe(1);
    await aktion.laufen();

    await zeile(page, name).click();
    await d.getByLabel("Name").fill(anderes);
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`${anderes}: Ein Getränk mit diesem Namen gibt es schon.`);
    await expect(d.getByLabel("Name")).toHaveValue(anderes);
    await d.getByLabel("Name").fill(`${name}neu`);
    abriss.verliere("getraenk_speichern");
    await k.click();
    await expect(fehler).toHaveText(`${name}neu: ${SCHADET_NICHT}`);
    await expect(d.getByLabel("Name")).toHaveValue(`${name}neu`);
    abriss.verliere("");
    // Geschlossen: Mit dem alten Namen geht kein Blatt auf, solange die Karte lädt und auch nicht, wenn das scheitert.
    const laden = await aktionenHalten(page);
    await knopf(d, "Schließen").click();
    await laden.unterwegs();
    await expect(zeile(page, name)).toHaveAttribute("aria-disabled", "true");
    await laden.verliere();
    await laden.laufen();
    await expect(zeile(page, name)).not.toHaveAttribute("aria-disabled");
    await zeile(page, name).click();
    await expect(zeile(page, `${name}neu`)).toBeVisible();
    await expect(d).toHaveCount(0);

    await gestartet(zeile(page, `${name}neu`), oeffner(page));
    await zeile(page, `${name}neu`).click();
    await d.getByLabel("Beschreibung").fill("0,4 Liter");
    await gestartet(k);
    abriss.verliere("getraenk_speichern");
    await k.click();
    await expect(fehler).toBeVisible();
    abriss.verliere("");
    const preis = d.getByRole("region", { name: "Preis" }), setzen = knopf(preis, "Preis setzen");
    await preis.getByLabel("Neuer Preis in €").fill("1,80");
    await gestartet(setzen);
    await setzen.click();
    await haken.steht();
    await haken.weiter();
    await expect(preis.locator(".getraenk-preis-jetzt b")).toHaveText(/^1,80\s€$/);
    await expect(d.getByLabel("Beschreibung")).toHaveValue("0,4 Liter");
    await knopf(d, "Stilllegen").click();
    await expect(d).toHaveCount(0);
    await expect(page.locator(".hinweis.erfolg:visible")).toHaveText("Getränk stillgelegt.");
    for (const da of ["0,4 Liter", "1,80", "stillgelegt"]) await expect(zeile(page, `${name}neu`)).toContainText(da);
  });

  test("zurück im Browser beim Senden oder nach einer fehlenden Antwort: Danach ist die Karte neu", async ({ page }) => {
    test.setTimeout(90_000);
    const name = getraenk("Weg"), zweites = testName(`${EIGEN}Wegzwei`), gesagt = await mithoeren(page);
    await anmelden(page, NUTZER.vorstand);
    // Über den Link von nebenan: Dann bleibt die App stehen, und der Browser zeigt die Karte beim Wiederkommen aus dem Speicher.
    await page.goto("/admin/einstellungen/arbeitsdienst");
    const link = page.getByRole("navigation", { name: "Einstellungen" }).getByRole("link", { name: "Getränke", exact: true });
    await expect.poll(() => link.evaluate((el) => Object.keys(el).some((n) => n.startsWith("__reactProps")))).toBe(true);
    await link.click();
    /** Mit `aktion`: Die Antwort kommt erst unterwegs, und erst mit ihr wechselt die Seite. Vorwärts geht es, wenn der neue Stand geladen ist. */
    const wegUndWieder = async (aktion?: Awaited<ReturnType<typeof aktionenHalten>>, meldung = "") => {
      const geladen = durch(page, (r) => !!r.headers()["next-action"] && r.url().endsWith("arbeitsdienst"));
      await page.goBack();
      await expect(page).toHaveURL(/arbeitsdienst$/);
      await aktion?.antworte();
      await aktion?.laufen();
      await expect(page.getByRole("heading", { level: 1, name: "Arbeitsdienst" })).toBeVisible();
      if (meldung) await expect.poll(() => gesagt(meldung)).toBe(1);
      await geladen;
      await page.goForward();
      await expect(page.getByRole("heading", { level: 1, name: "Getränke" })).toBeVisible();
    };
    const d = dialog(page, name), k = knopf(d, "Änderungen speichern"), a = dialog(page, "Getränk anlegen"), anlegen = knopf(a, "Getränk anlegen");
    await gestartet(zeile(page, name), oeffner(page));
    await zeile(page, name).click();
    await d.getByLabel("Beschreibung").fill("0,3 Liter");
    await gestartet(k);
    const erste = await aktionenHalten(page);
    await k.click();
    await erste.unterwegs();
    await wegUndWieder(erste, `${name}: Getränk gespeichert.`);
    await expect(zeile(page, name)).toContainText("0,3 Liter");

    await gestartet(oeffner(page));
    await oeffner(page).click();
    await a.getByLabel("Name").fill(zweites);
    await a.getByLabel("Preis in €").fill("2,50");
    await gestartet(anlegen);
    const zweite = await aktionenHalten(page);
    await anlegen.click();
    await zweite.unterwegs();
    await wegUndWieder(zweite, `${zweites}: Getränk angelegt.`);
    await expect(zeile(page, zweites)).toBeVisible();
    expect(anzahl(zweites)).toBe(1);

    // Auch ein Nein geht unterwegs nicht verloren.
    await gestartet(oeffner(page));
    await oeffner(page).click();
    await a.getByLabel("Name").fill(zweites);
    await a.getByLabel("Preis in €").fill("2,50");
    await gestartet(anlegen);
    const dritte = await aktionenHalten(page);
    await anlegen.click();
    await dritte.unterwegs();
    await wegUndWieder(dritte, `${zweites}: Ein Getränk mit diesem Namen gibt es schon.`);

    await zeile(page, name).click();
    await d.getByLabel("Name").fill(`${name}neu`);
    await gestartet(k);
    abriss.verliere("getraenk_speichern");
    await k.click();
    await expect(d.locator(".hinweis.fehler")).toBeVisible();
    abriss.verliere("");
    await wegUndWieder();
    await expect(zeile(page, `${name}neu`)).toBeVisible();
  });
});
