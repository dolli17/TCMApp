import { expect, test, type Locator, type Page } from "@playwright/test";
import { ABRISS_URL, aktionenHalten, anmelden, hakenHalten, NUTZER, PERSON_ID, serverMitAbriss, testName } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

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

const angelegt: string[] = [];
/** Ein Fest in 20 Tagen, veröffentlicht und mit Anmeldung. */
function fest(zweck: string, { plaetze = null, gebuehr = null, stand = "veroeffentlicht" }: {
  plaetze?: number | null; gebuehr?: number | null; stand?: "entwurf" | "veroeffentlicht";
} = {}) {
  const titel = testName(zweck);
  const id = sqlWert(
    `insert into public.veranstaltungen (art, titel, ort, beginn, ende, stand, mit_anmeldung, anmeldeschluss, plaetze, begleitpersonen_erlaubt, gebuehr_cent, veroeffentlicht_am)
     values ('fest', '${titel}', 'Clubhaus', now() + interval '20 days', now() + interval '20 days 4 hours', '${stand}', true, now() + interval '15 days',
             ${plaetze ?? "null"}, true, ${gebuehr ?? "null"}, ${stand === "entwurf" ? "null" : "now()"}) returning id`, "Fest anlegen");
  angelegt.push(id);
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

test.afterEach(() => {
  const ids = angelegt.splice(0).map((id) => `'${id}'`).join(", ") || "null";
  sqlLokal(
    `delete from public.benachrichtigungen where veranstaltung_id in (${ids});
     delete from public.anmeldungen where veranstaltung_id in (${ids});
     delete from public.veranstaltungen where id in (${ids});`, "Veranstaltungen wegräumen");
});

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

  test("anmelden: erst der Haken, dann die Karte", async ({ page }) => {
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
  });

  test("angekündigte Warteliste: auch dafür der Haken", async ({ page }) => {
    const v = fest("Warteliste", { plaetze: 1 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    eintragen(v, PERSON_ID.clara, "angemeldet");
    const { k, karte } = await oeffnen(page, v, "Auf die Warteliste");
    await k.click();
    await haken.steht();
    await expect(k).toBeVisible();
    await haken.weiter();
    await expect(karte).toContainText("Du stehst auf der Warteliste");
    await expect.poll(() => gesagt(`${v.titel}: Du stehst auf der Warteliste.`)).toBe(1);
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

  test("anmelden ohne Antwort: Eingaben bleiben, und steht es doch da, sagt es die Seite", async ({ page }) => {
    const v = fest("Offen", { plaetze: 10 }), haken = await hakenHalten(page);
    const { k, seite, karte, fehler, bemerkung, mehr, begleitung } = await oeffnen(page, v, "Anmelden"), aktion = await aktionenHalten(page);
    await mehr.click();
    await bemerkung.fill("vegetarisch");
    // Die Anfrage kommt nie an, und auch das Nachladen scheitert.
    await gestartet(k);
    await k.click();
    await aktion.verliere();
    await expect(fehler).toHaveText(`${v.titel}: ${ANMELDEN_OFFEN}`);
    await aktion.verliere();
    await expect(k).toBeEnabled();
    await expect(bemerkung).toHaveValue("vegetarisch");
    await expect(begleitung).toHaveText("1");
    expect(anmeldung(v)).toBe("keine");
    // Angekommen, aber die Antwort geht zwischen Datenbank und Server verloren.
    abriss.verliere("veranstaltung_anmelden");
    await k.click();
    await aktion.antworte();
    await expect(fehler).toHaveText(`${v.titel}: ${ANMELDEN_OFFEN}`);
    await expect(k).toBeVisible();
    await aktion.laufen();
    await expect(karte).toContainText("Du bist angemeldet");
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist angemeldet.`);
    await expect(fehler).toHaveCount(0);
    expect(await haken.anzahl()).toBe(0);
    expect(anmeldung(v)).toBe("angemeldet +1 vegetarisch");
    // Der Entwurf für eine Änderung beginnt mit dem, was gesendet wurde.
    await knopf(seite, "Anmeldung ändern").click();
    await expect(bemerkung).toHaveValue("vegetarisch");
  });

  test("anmelden abgelehnt: Der Grund bleibt, die Seite zeigt den neuen Stand; ein zweiter Versuch räumt ihn weg", async ({ page }) => {
    const v = fest("Nein", { plaetze: 10 }), haken = await hakenHalten(page);
    const { k, fehler, bemerkung, karte } = await oeffnen(page, v, "Anmelden");
    await bemerkung.fill("vegetarisch");
    sqlLokal(`update public.veranstaltungen set begleitpersonen_erlaubt = false where id = '${v.id}'`, "Ohne Begleitung");
    await knopf(page, "Eine Begleitperson mehr").click();
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`${v.titel}: Bei dieser Veranstaltung sind keine Begleitpersonen vorgesehen.`);
    await expect(bemerkung).toHaveValue("vegetarisch");
    sqlLokal(`update public.veranstaltungen set begleitpersonen_erlaubt = true where id = '${v.id}'`, "Mit Begleitung");
    await expect(k).toBeEnabled();
    await k.click();
    await haken.steht();
    await expect(fehler).toBeHidden();
    await haken.weiter();
    await expect(karte).toContainText("Du + 1 Begleitperson");
    await expect(fehler).toHaveCount(0);
  });

  test("ändern: Haken, dann die Karte; wer dabei nachrückt, liest es sofort", async ({ page }) => {
    const v = fest("Aendern", { plaetze: 2 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    eintragen(v, PERSON_ID.clara, "angemeldet", 1);
    eintragen(v, PERSON_ID.mitglied, "wartend");
    const { seite, k: oeffner, karte, bemerkung } = await oeffnen(page, v, "Anmeldung ändern");
    const k = knopf(seite, "Änderung sichern");
    await oeffner.click();
    await bemerkung.fill("komme später");
    await gestartet(k);
    sqlLokal(`update public.veranstaltungen set ort = 'Halle' where id = '${v.id}'`, "Ort ändern");
    await k.click();
    await haken.steht();
    // Zurück im Netz, während der Haken noch steht: Er läuft weiter, und die Seite wechselt erst danach.
    await expect(page.getByRole("region", { name: "Eckdaten" })).toContainText("Halle"); // der neue Stand ist schon da
    await page.evaluate(() => window.dispatchEvent(new Event("online")));
    await page.waitForLoadState("networkidle");
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(karte).toContainText("Bemerkung: komme später");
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
  });

  test("ändern ohne Antwort: Es wird nichts behauptet, die Eingaben bleiben", async ({ page }) => {
    const v = fest("Aendernoffen", { plaetze: 10 });
    eintragen(v, PERSON_ID.mitglied, "wartend");
    const { seite, k: oeffner, fehler, bemerkung } = await oeffnen(page, v, "Anmeldung ändern");
    const k = knopf(seite, "Änderung sichern");
    await oeffner.click();
    await bemerkung.fill("komme später");
    abriss.verliere("anmeldung_aendern");
    await gestartet(k);
    await k.click();
    await expect(fehler).toHaveText(`${v.titel}: ${AENDERN_OFFEN}`);
    await expect(k).toBeEnabled(); // der neue Stand ist da
    // Beim Zurückkehren lädt die Warteliste nach. Der Grund bleibt, bis es einen neuen gibt.
    await page.evaluate(() => window.dispatchEvent(new Event("online")));
    await page.waitForLoadState("networkidle");
    await expect(fehler).toHaveText(`${v.titel}: ${AENDERN_OFFEN}`);
    await expect(bemerkung).toHaveValue("komme später");
    abriss.verliere("");
    await k.click();
    await expect(seite.getByText("Bemerkung: komme später")).toBeVisible();
    await expect(fehler).toHaveCount(0);
  });

  test("abmelden: Haken in der Rückfrage, dann wieder das leere Formular", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    const v = fest("Abmelden", { plaetze: 10 }), haken = await hakenHalten(page), gesagt = await mithoeren(page);
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    const { seite, k: oeffner, karte, begleitung } = await oeffnen(page, v, "Abmelden"), frage = dialog(page, "Abmelden");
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
  });

  test("abmelden: Nein und fehlende Antwort stehen in der Karte, Escape beim Senden lässt nichts hängen", async ({ page }) => {
    const v = fest("Abmeldennein", { plaetze: 10 });
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    const { seite, k: oeffner, karte, fehler, begleitung } = await oeffnen(page, v, "Abmelden"), frage = dialog(page, "Abmelden");
    const ja = knopf(frage, "Ja, abmelden");
    abriss.verliere("502 veranstaltung_abmelden");
    const aktion = await aktionenHalten(page);
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await aktion.antworte();
    await expect(frage).toHaveCount(0);
    await expect(fehler).toHaveText(`${v.titel}: ${ABMELDEN_OFFEN}`);
    await expect(karte).toBeVisible();
    await aktion.laufen();
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist abgemeldet.`);
    await expect(fehler).toHaveCount(0);
    await expect(begleitung).toHaveText("0");

    abriss.verliere("");
    eintragen(v, PERSON_ID.mitglied, "angemeldet", 2);
    await page.reload();
    await gestartet(oeffner, knopf(seite, "Anmeldung ändern"));
    eintragen(v, PERSON_ID.mitglied, "abgemeldet");
    await oeffner.click();
    await gestartet(ja, knopf(frage, "Nein"));
    await ja.click();
    await expect(fehler).toHaveText(`${v.titel}: Du bist nicht angemeldet.`);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(fehler).toBeVisible();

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
    await expect(toast(page)).toHaveText(`${v.titel}: Du bist abgemeldet.`);
    await expect(seite.getByRole("heading")).toHaveText("Anmelden");
    await expect(begleitung).toHaveText("0");
  });

  test("weiter, bevor die Antwort da ist: nichts hängt, und die Meldung nennt die Veranstaltung", async ({ page }) => {
    const v = fest("Weiter", { plaetze: 10 }), w = fest("Andere", { plaetze: 10 }), gesagt = await mithoeren(page);
    const { k } = await oeffnen(page, v, "Anmelden"), liste = (url: URL) => url.pathname === "/verein/veranstaltungen";
    const aktion = await aktionenHalten(page), seite = await linkHalten(page, liste);
    await k.click();
    await aktion.unterwegs();
    await page.getByRole("link", { name: "Zurück zu den Veranstaltungen" }).click();
    await seite.angefragt;
    seite.weiter();
    await aktion.antworte();
    await aktion.laufen();
    const andere = page.getByRole("link", { name: new RegExp(w.titel) }).first();
    await expect(andere).toBeVisible();
    await expect.poll(() => gesagt(`${v.titel}: Du bist angemeldet.`)).toBe(1); // als Toast, oder der Haken stand noch
    await andere.click();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(w.titel);
    await gestartet(k);
    await expect(k).toBeEnabled();
    expect(anmeldung(w)).toBe("keine");

    // Zurück im Browser, während noch gesendet wird.
    const zweite = await aktionenHalten(page);
    await k.click();
    await zweite.unterwegs();
    await page.goBack();
    await zweite.antworte();
    await zweite.laufen();
    await expect(andere).toBeVisible();
    await expect.poll(() => gesagt(`${w.titel}: Du bist angemeldet.`)).toBe(1);
    await expect(andere).toContainText("Angemeldet"); // die Liste ist nicht mehr von vorher
  });
});
