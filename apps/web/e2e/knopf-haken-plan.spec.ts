import { expect, test, type Cookie, type Locator, type Page } from "@playwright/test";
import {
  ABRISS_URL, aktionenHalten, anmelden, freieStunde, hakenHalten, mitspielerWaehlen, NUTZER, PERSON_ID, platzId, serverMitAbriss, tagIn, waehleUndBuche,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Der Haken vor dem Wechsel im Platzplan, auch beim Sperren (docs/design/bewegung.md, Abschnitt 3; web.md, „Laden und
 * Ergebnis“). Der Baustein selbst steht in knopf-haken.spec.ts. Hier geht es darum, dass jede Meldung zu ihrer Buchung
 * gehört, nichts doppelt entsteht und niemand aus Versehen Buchungen verdrängt. Was im Plan als Beweis zählt, steht in
 * src/lib/plan.test.ts.
 *
 * Ein Test geht mehrere Stellen nacheinander durch und meldet sich je Konto nur einmal an: Die CI hat für alle Specs
 * zusammen 60 Minuten.
 *
 * Alles an einem Mittwoch in vier bis fünf Wochen, wie in verwaltung-schmal.spec.ts, meist um 12 Uhr: Wo Anna mitspielt,
 * zu anderen Zeiten, denn zweimal gleichzeitig geht nicht. Damit sich dort sperren
 * und umsetzen lässt, reicht der Vorlauf hier weiter als sonst. Gebucht wird auf Platz 7 in fünf Tagen ab 14 Uhr.
 */

let abriss: Awaited<ReturnType<typeof serverMitAbriss>>;
test.use({ baseURL: ABRISS_URL, actionTimeout: 10_000 });
test.beforeAll(async () => { vorlauf(40); abriss = await serverMitAbriss(); });
test.afterAll(async () => { sqlLokal(`${WEG} ${PLATZRECHTE}`, "Plan aufräumen"); vorlauf(7); await abriss?.ende(); });
const vorlauf = (tage: number) => sqlLokal(`update public.einstellungen set wert = '${tage}' where schluessel = 'buchung.vorlauf_tage'`, "Vorlauf setzen");

const TAG = [28, 29, 30, 31, 32, 33, 34].map(tagIn).find((t) => new Date(`${t}T12:00:00Z`).getUTCDay() === 3)!;
const TAG_DANACH = [29, 30, 31, 32, 33, 34, 35].map(tagIn).find((t) => t > TAG)!;
const BUCHTAG = tagIn(5);
const id = (nr: number) => `00000000-0000-4000-e300-${String(nr).padStart(12, "0")}`;
/** Anna gehört die erste (mit Clara) und die dritte (sucht noch), in der zweiten steht sie drin. Den Rest bucht Bernd. */
const ANNAS = id(1), DABEI = id(2), ANNA_SUCHT = id(3), TERMIN = id(4), FREMD = id(5), OFFEN = id(6), SPERRE = id(7);
const PLATZ: Record<string, number> = { [ANNAS]: 1, [DABEI]: 2, [ANNA_SUCHT]: 3, [TERMIN]: 4, [FREMD]: 5, [OFFEN]: 6, [SPERRE]: 7 };
const ALLE = Object.keys(PLATZ).map((i) => `'${i}'`).join();
const WEG = `
  delete from public.benachrichtigungen where belegung_id in (select id from public.belegungen where id in (${ALLE}) or titel like 'ZZPlan%');
  delete from public.belegungen where id in (${ALLE}) or titel like 'ZZPlan%'
    or titel is null and sorte = 'sperrung' and lower(zeit) = ('${TAG} 12:00'::timestamp at time zone 'Europe/Berlin')
    or person_id = '${PERSON_ID.mitglied}' and platz_id = '${platzId(7)}' and lower(zeit) >= ('${BUCHTAG} 14:00'::timestamp at time zone 'Europe/Berlin')
      and lower(zeit) < ('${BUCHTAG} 18:00'::timestamp at time zone 'Europe/Berlin');`;

/** Ohne Platzrechte sagt die Datenbank Nein, und im Plan ändert sich dabei nichts. */
const PLATZRECHTE = `insert into public.rollen (person_id, rolle, erteilt_von) values ('${PERSON_ID.platzwart}', 'platzwart', '${PERSON_ID.vorstand}') on conflict do nothing;`;
const OHNE_PLATZRECHTE = `delete from public.rollen where person_id = '${PERSON_ID.platzwart}'`;

let draht: Awaited<ReturnType<typeof live>>;
test.beforeEach(async ({ page }) => {
  draht = await live(page);
  abriss.verliere("");
  sqlLokal(`${WEG} ${PLATZRECHTE}
    insert into public.belegungen (id, platz_id, zeit, sorte, belegungsart_id, person_id, titel, sucht_mitspieler, serie_id)
    select v.id::uuid, v.platz::uuid, tstzrange(b.beginn, b.beginn + interval '1 hour'), a.sorte, a.id, v.person::uuid, v.titel, v.sucht,
           case when v.id = '${TERMIN}' then (select id from public.serien order by titel desc limit 1) end
      from (values
        ('${ANNAS}', 12, '${platzId(1)}', 'einzel', '${PERSON_ID.mitglied}', null, false),
        ('${DABEI}', 18, '${platzId(2)}', 'einzel', '${PERSON_ID.bernd}', null, false),
        ('${ANNA_SUCHT}', 14, '${platzId(3)}', 'doppel', '${PERSON_ID.mitglied}', null, true),
        ('${TERMIN}', 12, '${platzId(4)}', 'training', null, 'ZZPlan Training', false),
        ('${FREMD}', 12, '${platzId(5)}', 'einzel', '${PERSON_ID.bernd}', null, false),
        ('${OFFEN}', 16, '${platzId(6)}', 'einzel', '${PERSON_ID.bernd}', null, true),
        ('${SPERRE}', 12, '${platzId(7)}', 'platzpflege', null, 'ZZPlan Linien', false)
      ) v (id, stunde, platz, art, person, titel, sucht)
      join public.belegungsarten a on a.schluessel = v.art
      cross join lateral (select ('${TAG}'::date + make_time(v.stunde, 0, 0)) at time zone 'Europe/Berlin' as beginn) b;
    insert into public.mitspieler (belegung_id, person_id) values
      ('${ANNAS}', '${PERSON_ID.clara}'), ('${DABEI}', '${PERSON_ID.mitglied}'), ('${FREMD}', '${PERSON_ID.clara}');
  `, "Plan vorbereiten");
});

/** Jemand anders sperrt eine Stunde. */
const fremdSperren = (platz: number, uhr: string, tag = TAG, titel = "ZZPlan Fremd") => sqlLokal(`
  insert into public.belegungen (platz_id, zeit, sorte, belegungsart_id, titel)
  select '${platzId(platz)}', tstzrange(b, b + interval '1 hour'), sorte, id, '${titel}' from public.belegungsarten,
    lateral (select '${tag} ${uhr}'::timestamp at time zone 'Europe/Berlin' as b) t where schluessel = 'platzpflege'`, "Fremd sperren");

const toast = (page: Page) => page.locator(".toast-ort .hinweis");
const blatt = (page: Page) => page.locator("dialog.fenster");
const block = (page: Page, welche: string) => page.locator(`[data-belegung="${welche}"]`);
const knopf = (wo: Page | Locator, name: string | RegExp) => wo.getByRole("button", { name, exact: true });
const lage = (k: Locator) => k.evaluate((el) => { const { x, y, width, height } = el.getBoundingClientRect(); return [x, y, width, height].map(Math.round); });
const keineMeldung = async (page: Page) => expect(await page.locator(".hinweis:is(.erfolg, .fehler, .toast-ort *):visible, .blatt-fehler:visible").allInnerTexts()).toEqual([]);
const groesse = (page: Page, width: number) => page.setViewportSize({ width, height: width < 1024 ? 844 : 900 });
/** „Platz 3 am 2.1. um 12:00“ */
const ort = (platz: number, tag = TAG, uhr = "12:00") => `Platz ${platz} am ${Number(tag.slice(8))}.${Number(tag.slice(5, 7))}. um ${uhr}`;
const NACHSEHEN = (satz: string) => `Es kam keine Antwort. ${satz} Lade neu und sieh zuerst im Plan nach.`;

/** Was in der Datenbank steht: „5 2027-01-27 12:00-13:00 Clara 2“, also Platz, Zeit, Mitspieler, „storniert“ und wie viele Nachrichten es dazu gab */
const stand = (welche: string) => sqlWert(`
  select concat_ws(' ', right(platz_id::text, 1), to_char(lower(zeit) at time zone 'Europe/Berlin', 'YYYY-MM-DD HH24:MI') || to_char(upper(zeit) at time zone 'Europe/Berlin', '-HH24:MI'),
    (select string_agg(p.vorname, ' ' order by p.vorname) from public.mitspieler m join public.personen p on p.id = m.person_id where m.belegung_id = b.id),
    case when storniert_am is not null then 'storniert' end, (select count(*) from public.benachrichtigungen n where n.belegung_id = b.id))
  from public.belegungen b where id = '${welche}'`, "Buchung lesen");
const suche = () => sqlWert(`select sucht_mitspieler || ' ' || coalesce(suche_lk_von::text, '-') from public.belegungen where id = '${ANNA_SUCHT}'`, "Suche lesen");
/** Die Plätze mit einer geltenden Sperrung dieses Namens, um 12 Uhr */
const gesperrte = (titel: string | null = "ZZPlan Regen") => sqlWert(
  `select coalesce(string_agg(right(platz_id::text, 1), ' ' order by platz_id), '') from public.belegungen where titel is not distinct from ${titel ? `'${titel}'` : "null"}
     and sorte = 'sperrung' and storniert_am is null and lower(zeit) = ('${TAG} 12:00'::timestamp at time zone 'Europe/Berlin')`, "Sperrungen lesen");

const angemeldet = new Map<string, Cookie[]>();
async function anmeldenAls(page: Page, konto: keyof typeof NUTZER) {
  const da = angemeldet.get(konto);
  if (da) return page.context().addCookies(da);
  await anmelden(page, NUTZER[konto]);
  angemeldet.set(konto, await page.context().cookies());
}

/** Der Plan des Tages, bedienbar: Vorher täte ein Klick nichts. Danach zählt jeder. */
async function plan(page: Page, konto: keyof typeof NUTZER, width: number, tag = TAG, pfad = "/plan") {
  await groesse(page, width);
  await anmeldenAls(page, konto);
  await page.goto(`${pfad}?tag=${tag}`);
  await expect(async () => {
    expect(await page.locator(".raster-scroller").evaluate((el) => Object.keys(el).some((n) => n.startsWith("__reactProps")))).toBe(true);
  }).toPass();
}
async function oeffne(page: Page, welche: string, ...weg: (string | RegExp)[]) {
  await block(page, welche).click();
  await expect(blatt(page)).toBeVisible();
  for (const name of weg) await knopf(blatt(page), name).click();
  return blatt(page);
}
/** Sperren ab 12 Uhr, am Rechner: Das Blatt geht mit der Wahl der Zeit auf. */
async function sperrenOeffnen(page: Page, grund: string, platz: string, ...weitere: string[]) {
  await freieStunde(page, platz, "12:00").click();
  const b = blatt(page);
  await knopf(b, /^Stattdessen sperren/).click();
  await b.getByLabel("Grund (freiwillig)").fill(grund);
  for (const p of weitere) await knopf(b, p).click();
  return b;
}

/**
 * Der Draht für Änderungen von anderen. Jeder Test hat ihn: Was `beforeEach` anlegt, meldete der Plan sonst manchmal erst,
 * wenn die Seite schon offen ist. `steht` wartet, bis er Änderungen wirklich erfährt, das dauert nach einem Neustart.
 * Von den Änderungen selbst erfährt er erst nach `los`, nach `halt` wieder nicht.
 * Was in derselben Sekunde kommt, fasst der Plan zusammen und lädt am Ende noch einmal: Darauf wartet `halt`. Sonst zeigte
 * der Plan im nächsten Schritt je nach Tempo schon den neuen Stand.
 */
async function live(page: Page) {
  const warten: (() => void)[] = [];
  let frei = false, abonniert = false, laedt = 0;
  page.on("request", (r) => { if (r.headers().rsc) laedt++; });
  for (const fertig of ["requestfinished", "requestfailed"] as const) page.on(fertig as "requestfinished", (r) => { if (r.headers().rsc) laedt--; });
  await page.routeWebSocket(/realtime/, (ws) => {
    ws.connectToServer().onMessage((m) => {
      abonniert ||= String(m).includes("Subscribed to PostgreSQL");
      if (frei || !/"(INSERT|UPDATE|DELETE)"/.test(String(m))) ws.send(m); else warten.push(() => ws.send(m));
    });
  });
  return {
    steht: () => expect.poll(() => abonniert, { timeout: 30_000 }).toBe(true),
    los: () => { frei = true; warten.splice(0).forEach((sende) => sende()); },
    halt: async () => {
      frei = false;
      await page.waitForTimeout(1100); // DROSSEL_MS in PlanAbo
      await expect.poll(() => laedt).toBe(0);
    },
  };
}

type Aktion = Awaited<ReturnType<typeof aktionenHalten>>;
interface Schritt {
  was: string;
  /** Bis zum Knopf, der abschickt */
  hin: (aktion: Aktion) => Promise<unknown>;
  knopf: string;
  /** Block, der danach aufleuchtet und den Fokus hat; ohne: das Raster */
  ziel?: Locator;
  toast?: string;
  /** Was in der Datenbank steht, und was dort stehen soll */
  steht: () => string;
  soll: string;
}
const aufPlatz = (page: Page, platz: number, was: string) => page.locator(`.spalte[aria-label="Platz ${platz}"] ${was}`);
const zielWaehlen = async (b: Locator, platz: string) => {
  await b.getByRole("radio", { name: platz }).check();
  await b.getByLabel("Grund", { exact: true }).fill("ZZPlan nass");
};

/** Ein Doppelklick schickt einmal ab, das Blatt bleibt bis zum Haken, geht dann zu, und eine Meldung kommt nur, wenn sie mehr sagt. */
async function bisZumHaken(page: Page, haken: Awaited<ReturnType<typeof hakenHalten>>, schritte: Schritt[]) {
  const absturz: string[] = [], aktion = await aktionenHalten(page);
  page.on("pageerror", (e) => absturz.push(e.message));
  for (const s of schritte) await test.step(s.was, async () => {
    await s.hin(aktion);
    const k = knopf(blatt(page), s.knopf), bisher = aktion.anzahl();
    await k.scrollIntoViewIfNeeded();
    const vorher = await lage(k);
    await k.dblclick();
    await aktion.antworte();
    await haken.steht();
    // Der Plan dahinter ist schon neu, das Blatt noch nicht. Unter der Maus neigt sich der Knopf, das sind ein paar Pixel.
    const nachher = await lage(k);
    expect(nachher.map((n, i) => Math.abs(n - vorher[i]!) <= 5)).toEqual([true, true, true, true]);
    await expect(k).toHaveAttribute("data-stand", "erfolg");
    await haken.weiter();
    await expect(blatt(page)).toHaveCount(0);
    if (s.ziel) {
      await expect(s.ziel).toHaveClass(/markiert/);
      await expect(s.ziel).toBeFocused();
    } else await expect(page.locator(".raster-scroller")).toBeFocused();
    if (s.toast) await expect(toast(page)).toHaveText(s.toast);
    else await keineMeldung(page);
    expect([s.steht(), aktion.anzahl() - bisher, absturz]).toEqual([s.soll, 1, []]);
  });
}

test("Mitglied am Telefon: erst der Haken, dann geht das Blatt zu", async ({ page }) => {
  const haken = await hakenHalten(page);
  await plan(page, "mitglied", 390);
  await bisZumHaken(page, haken, [
    {
      was: "Mitspieler tauschen", hin: async () => {
        const b = await oeffne(page, ANNAS, "Bearbeiten");
        await knopf(b, "Clara Cross entfernen").click(); // im Einzel ist nur einer erlaubt
        await mitspielerWaehlen(b, "Vera Vorstand");
      },
      knopf: "Mitspieler speichern", ziel: block(page, ANNAS), steht: () => stand(ANNAS), soll: `1 ${TAG} 12:00-13:00 Vera 2`,
    },
    {
      was: "Suche anpassen", hin: () => oeffne(page, ANNA_SUCHT, "Bearbeiten").then((b) => b.getByLabel("LK von").fill("5")), knopf: "Suche anpassen",
      ziel: block(page, ANNA_SUCHT), steht: suche, soll: "true 5.0",
    },
    {
      was: "Mitspielen", hin: () => oeffne(page, OFFEN), knopf: "Mitspielen", ziel: block(page, OFFEN),
      steht: () => stand(OFFEN), soll: `6 ${TAG} 16:00-17:00 Anna 1`,
    },
    {
      was: "Stornieren bei 320 px", hin: async () => {
        await groesse(page, 320);
        const k = knopf(await oeffne(page, ANNAS, "Buchung stornieren"), "Wirklich stornieren");
        expect(await k.evaluate((el) => {
          const text = document.createRange(), aussen = el.getBoundingClientRect();
          text.selectNodeContents(el);
          const { left, right } = text.getBoundingClientRect();
          return left - aussen.left >= 8 && aussen.right - right >= 8;
        }), "steht ganz im Knopf").toBe(true);
      },
      knopf: "Wirklich stornieren", steht: () => stand(ANNAS), soll: `1 ${TAG} 12:00-13:00 Vera storniert 3`,
    },
    {
      was: "Austragen", hin: () => oeffne(page, DABEI, "Mich austragen"), knopf: "Wirklich austragen",
      toast: `${ort(2, TAG, "18:00")}: Du bist ausgetragen. Die Buchung ist storniert.`, steht: () => stand(DABEI), soll: `2 ${TAG} 18:00-19:00 Anna storniert 1`,
    },
  ]);
});

test("Platzrechte am Rechner: erst der Haken, dann geht das Blatt zu", async ({ page }) => {
  const haken = await hakenHalten(page);
  await plan(page, "platzwart", 1280);
  await bisZumHaken(page, haken, [
    {
      was: "Sperrung ändern", hin: async () => {
        const b = await oeffne(page, SPERRE, "Bearbeiten");
        await b.getByRole("radio", { name: "Verbandsspiel" }).check();
        await b.getByLabel("Grund (freiwillig)").fill("ZZPlan Pokal");
        await b.getByLabel("Bis").fill("14:00");
      },
      knopf: "Änderungen speichern", ziel: block(page, SPERRE).filter({ hasText: /Verbandsspiel.*ZZPlan Pokal/ }), steht: () => stand(SPERRE), soll: `7 ${TAG} 12:00-14:00 0`,
    },
    {
      was: "Sperren ohne Grund", hin: () => sperrenOeffnen(page, "", "Platz 8", "Platz 6"), knopf: "Sperren",
      ziel: aufPlatz(page, 8, ".beleg.gesperrt").filter({ hasText: "Platzpflege" }), steht: () => gesperrte(null), soll: "6 8",
    },
    {
      was: "Umsetzen", hin: () => oeffne(page, FREMD, "Umsetzen").then((b) => zielWaehlen(b, "Platz 3")), knopf: "Hierhin umsetzen",
      ziel: aufPlatz(page, 3, `[data-belegung="${FREMD}"]`), steht: () => stand(FREMD), soll: `3 ${TAG} 12:00-13:00 Clara 2`,
    },
    {
      was: "Umsetzen auf einen anderen Tag", hin: async (aktion) => {
        const b = await oeffne(page, OFFEN, "Umsetzen");
        await b.locator(`fieldset.umsetz-tage input[value="${TAG_DANACH}"]`).check();
        await aktion.antworte(); // die Belegung dieses Tags
        await zielWaehlen(b, "Platz 8");
      },
      knopf: "Hierhin umsetzen", toast: `${ort(6, TAG, "16:00")}: Die Buchung ist umgesetzt, jetzt ${ort(8, TAG_DANACH, "16:00")}.`,
      steht: () => stand(OFFEN), soll: `8 ${TAG_DANACH} 16:00-17:00 1`,
    },
  ]);
});

test("Die Antwort bleibt aus: Der Plan beweist es, oder das Blatt sagt, was zu prüfen ist", async ({ page }) => {
  await plan(page, "platzwart", 1280);
  let gesendet = 0;
  page.on("request", (r) => { if (r.headers()["next-action"]) gesendet++; });

  await test.step("Mitspielen", async () => {
    const b = await oeffne(page, OFFEN);
    abriss.verliere("rpc/buchung_mitspielen");
    await knopf(b, "Mitspielen").click();
    await expect(b).toHaveCount(0);
    await keineMeldung(page);
    await expect(block(page, OFFEN)).toHaveClass(/markiert/);
    expect(stand(OFFEN)).toBe(`6 ${TAG} 16:00-17:00 Paul 1`);
  });
  await test.step("Stornieren: Steht die Buchung nicht mehr im Plan, geht aus dem Blatt nichts mehr hinaus", async () => {
    const b = await oeffne(page, FREMD, "Buchung stornieren"), k = knopf(b, "Wirklich stornieren"), fehler = b.locator(".blatt-fehler");
    await b.getByLabel("Grund", { exact: true }).fill("ZZPlan Regen");
    abriss.verliere("rpc/buchung_stornieren");
    await k.click();
    await expect(fehler).toHaveText(`${NACHSEHEN("Die Buchung ist vielleicht schon storniert.")} Diese Buchung steht nicht mehr im Plan.`);
    abriss.verliere("");
    const bisher = gesendet;
    await k.click();
    await expect(fehler).toHaveText("Hier lässt sich nichts mehr ändern. Diese Buchung steht nicht mehr im Plan.");
    expect([gesendet - bisher, stand(FREMD)]).toEqual([0, `5 ${TAG} 12:00-13:00 Clara storniert 2`]);
  });
});

/** Gilt auf Platz 7: so viele Buchungen von Anna um diese Zeit */
const gebucht = (uhr: string) => sqlWert(`select count(*) from public.belegungen where person_id = '${PERSON_ID.mitglied}' and storniert_am is null
  and lower(zeit) = ('${BUCHTAG} ${uhr}'::timestamp at time zone 'Europe/Berlin')`, "Buchungen zählen");
/** Bis zum Knopf. Ein Mitspieler steht noch nicht fest. */
async function buchen(page: Page, uhr: string) {
  const b = await waehleUndBuche(page, freieStunde(page, "Platz 7", uhr));
  await b.getByLabel("Mitspieler gesucht").check();
  return { b, k: knopf(b, "Platz 7 buchen"), fertig: b.getByRole("heading", { name: "Platz 7 ist gebucht" }) };
}

test("Buchen, die Antwort bleibt aus: Es entsteht nichts doppelt, und mit dem neuen Plan kommt die Bestätigung", async ({ page }) => {
  await plan(page, "mitglied", 390, BUCHTAG);
  await draht.steht();
  const aktion = await aktionenHalten(page);

  await test.step("weder Antwort noch neuer Plan, der zweite Versuch bekommt ein Nein", async () => {
    const { b, k, fertig } = await buchen(page, "14:00");
    abriss.verliere("rpc/buchung_anlegen");
    await k.click();
    await aktion.antworte();
    await aktion.verliere(); // das Nachsehen im Plan
    await expect(b.locator(".blatt-fehler")).toHaveText(NACHSEHEN("Der Platz ist vielleicht schon gebucht."));
    await expect(b.getByLabel("Mitspieler gesucht")).toBeChecked();
    abriss.verliere("");
    await k.click();
    await aktion.antworte();
    await aktion.verliere();
    await expect(b.locator(".blatt-fehler")).toHaveText("Dieser Platz ist zu der Zeit bereits belegt.");
    await aktion.laufen();
    await page.keyboard.press("Shift"); // Wer 8 s nichts tut, liest sonst: „Der Plan wurde aktualisiert.“
    draht.los();
    await expect(fertig).toBeInViewport({ timeout: 20_000 });
    await keineMeldung(page);
    expect(gebucht("14:00")).toBe("1");
    // Unten am Daumen, und danach leuchtet die Buchung im Plan.
    const zu = knopf(b, "Fertig");
    await expect(zu).toBeInViewport();
    expect((await zu.boundingBox())!.y).toBeGreaterThan(844 / 2);
    await zu.click();
    await expect(b).toHaveCount(0);
    await expect(aufPlatz(page, 7, ".beleg.markiert")).toBeFocused();
  });

  await test.step("steht sie beim Nachsehen im Plan, kommt die Bestätigung sofort", async () => {
    const { b, k, fertig } = await buchen(page, "15:00");
    abriss.verliere("rpc/buchung_anlegen");
    await k.click();
    await expect(fertig).toBeVisible();
    await keineMeldung(page);
    expect(gebucht("15:00")).toBe("1");
    await knopf(b, "Fertig").click();
  });
});

test("Buchen und weiterklicken: Das Ergebnis kommt als Toast mit Platz und Zeit, ein Nein steht im Blatt", async ({ page }) => {
  await plan(page, "mitglied", 1280, BUCHTAG);
  const aktion = await aktionenHalten(page);

  await test.step("ist der Platz schon weg, bleiben die Eingaben", async () => {
    const { b, k } = await buchen(page, "14:00");
    await k.click();
    await aktion.unterwegs();
    fremdSperren(7, "14:00", BUCHTAG);
    await aktion.antworte();
    await expect(b.locator(".blatt-fehler")).toHaveText("Dieser Platz ist zu der Zeit bereits belegt.");
    await expect(b.getByLabel("Mitspieler gesucht")).toBeChecked();
    expect(gebucht("14:00")).toBe("0");
    await knopf(b, "Schließen").click();
  });

  await test.step("das Blatt beim Senden schließen", async () => {
    const { b, k } = await buchen(page, "15:00");
    await k.click();
    await aktion.unterwegs();
    await knopf(b, "Schließen").click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${ort(7, BUCHTAG, "15:00")}: Platz gebucht.`); // nicht „Diese Zeit ist nicht mehr verfügbar“
    await expect(aufPlatz(page, 7, ".beleg.markiert")).toBeVisible();
  });

  await test.step("auf den Tag tippen, der schon dasteht", async () => {
    const { b, k } = await buchen(page, "16:00");
    await k.click();
    await aktion.unterwegs();
    await page.locator(`a[href*="tag=${BUCHTAG}"]`).first().click();
    await aktion.laufen();
    await expect(b).toHaveCount(0);
    await expect(toast(page)).toHaveText(`${ort(7, BUCHTAG, "16:00")}: Platz gebucht.`);
  });
});

test("Weiterklicken: Jede Meldung nennt ihre Buchung, keine landet im falschen Blatt, und nichts hängt", async ({ page }) => {
  const haken = await hakenHalten(page); // Er wäre sonst manchmal noch vor dem nächsten Tag zu sehen, dann kommt kein Toast.
  await plan(page, "platzwart", 1280);
  const aktion = await aktionenHalten(page), b = blatt(page), art = b.locator(".blatt-art");
  const stornieren = async () => {
    aktion.halten();
    await oeffne(page, FREMD, "Buchung stornieren");
    await b.getByLabel("Grund", { exact: true }).fill("ZZPlan Regen");
    await knopf(b, "Wirklich stornieren").click();
    await aktion.unterwegs();
  };
  const andererTag = async () => {
    await page.getByRole("link", { name: /[Nn]ächster Tag/ }).click();
    await aktion.laufen(); // Erst dann wechselt der Tag, wie immer schon.
    await expect(page).toHaveURL(new RegExp(`tag=${TAG_DANACH}`));
    await expect(b).toHaveCount(0);
  };

  await test.step("ein Nein, während ein anderes Blatt offen ist", async () => {
    sqlLokal(OHNE_PLATZRECHTE, "Platzrechte nehmen");
    await stornieren();
    await block(page, SPERRE).click();
    await expect(art).toContainText("Platzpflege");
    await aktion.laufen();
    await expect(toast(page)).toHaveText(new RegExp(`^${ort(5)}: `));
    await expect(toast(page)).toHaveClass(/fehler/);
    await expect(b.locator(".blatt-fehler")).toHaveCount(0);
    await toast(page).click(); // Der nächste Schritt erwartet denselben Satz.
    await expect(toast(page)).toHaveCount(0);
  });
  await test.step("ein Nein beim Tageswechsel", async () => {
    await stornieren();
    await andererTag();
    await expect(toast(page)).toHaveText(new RegExp(`^${ort(5)}: `));
    await expect(toast(page)).toHaveClass(/fehler/);
    expect(stand(FREMD)).toBe(`5 ${TAG} 12:00-13:00 Clara 0`);
  });
  await test.step("ein Erfolg beim Tageswechsel", async () => {
    sqlLokal(PLATZRECHTE, "Platzrechte geben");
    await page.goBack();
    await expect(page).toHaveURL(new RegExp(`tag=${TAG}`));
    await stornieren();
    await andererTag();
    await expect(toast(page)).toHaveText(`${ort(5)}: Buchung storniert.`);
    await page.goBack();
    await expect(page).toHaveURL(new RegExp(`tag=${TAG}`));
    await expect(block(page, FREMD)).toHaveCount(0);
  });
  await test.step("ein Erfolg, während ein anderes Blatt offen ist", async () => {
    aktion.halten();
    await oeffne(page, SPERRE, "Sperrung aufheben", "Wirklich aufheben");
    await aktion.unterwegs();
    await block(page, OFFEN).click();
    await aktion.laufen();
    await expect(toast(page)).toHaveText(`${ort(7)}: Die Sperrung ist aufgehoben.`);
    await expect(art).toContainText("gebucht von Bernd Block");
    await expect(block(page, SPERRE)).toHaveCount(0);
    expect(stand(SPERRE)).toBe(`7 ${TAG} 12:00-13:00 storniert 0`);
  });
  await test.step("während der Haken steht", async () => {
    await oeffne(page, TERMIN, "Fällt diese Woche aus");
    await b.getByLabel("Grund").fill("ZZPlan Regen");
    await knopf(b, "Termin wirklich absagen").click();
    await haken.steht();
    await block(page, OFFEN).click();
    await expect(toast(page)).toHaveText(`${ort(4)}: Der Termin ist abgesagt.`);
    await haken.weiter();
    await expect(art).toContainText("gebucht von Bernd Block");
    await expect(knopf(b, "Umsetzen")).toBeEnabled();
    expect(stand(TERMIN)).toBe(`4 ${TAG} 12:00-13:00 storniert 0`);
  });
});

test("Mitglied am Telefon: das Blatt schließen, der Schalter für die Suche, das Spiel beginnt", async ({ page }) => {
  // Zu dritt: Mit weniger ließe sich die Suche eines Doppels nicht beenden.
  sqlLokal(`insert into public.mitspieler (belegung_id, person_id) values ('${ANNA_SUCHT}', '${PERSON_ID.bernd}'), ('${ANNA_SUCHT}', '${PERSON_ID.clara}')`, "Mitspieler setzen");
  // Nur die Uhr des Plans geht vor: Sonst meldete die App wegen Untätigkeit ab.
  await page.addInitScript(() => {
    const echt = window.setInterval as (...was: unknown[]) => number;
    window.setInterval = ((tu: () => void, ms: number, ...rest: unknown[]) => {
      if (ms === 60_000) (window as unknown as { minute: () => void }).minute = tu;
      return echt(tu, ms, ...rest);
    }) as typeof window.setInterval;
  });
  await plan(page, "mitglied", 390);
  const aktion = await aktionenHalten(page), b = blatt(page);

  await test.step("geschlossen: Dieselbe Buchung geht erst mit der Antwort wieder auf", async () => {
    await oeffne(page, OFFEN, "Mitspielen");
    await aktion.unterwegs();
    await knopf(b, "Schließen").click();
    await expect(b).toHaveCount(0);
    await expect(block(page, OFFEN)).toHaveAttribute("aria-disabled", "true");
    await block(page, OFFEN).click({ force: true });
    await expect(b).toHaveCount(0);
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${ort(6, TAG, "16:00")}: Du bist eingetragen. Viel Spaß!`);
    await expect(block(page, OFFEN)).toHaveClass(/markiert/);
    await block(page, OFFEN).click();
    await expect(b).toContainText("Du bist dabei");
    await knopf(b, "Schließen").click();
    expect([stand(OFFEN), aktion.anzahl()]).toEqual([`6 ${TAG} 16:00-17:00 Anna 1`, 1]);
  });

  await test.step("der Schalter schließt das Blatt gleich, ein Fehler steht darin", async () => {
    const schalter = b.getByRole("switch", { name: /Mitspieler gesucht/ });
    // Ist Claras Zeile zugeklappt, bleibt sie zu, bis sie abgebaut wird: Sonst rutscht der Schalter weg, und der Klick geht daneben.
    await page.evaluate(() => {
      const echt = Element.prototype.animate;
      Element.prototype.animate = function (...was) {
        const a = echt.apply(this, was);
        if (this.matches(".zeile-geist")) {
          a.finish();
          document.body.dataset.zugeklappt = `${this.getBoundingClientRect().height}`;
        }
        return a;
      };
    });
    // Ungespeicherte Mitspieler gingen mit ihm verloren.
    await oeffne(page, ANNA_SUCHT, "Bearbeiten", "Clara Cross entfernen");
    await expect(page.locator("body")).toHaveAttribute("data-zugeklappt", "0");
    await expect(b.getByText("Speichere zuerst die Mitspieler. Die Suche stellst du danach ein.")).toBeVisible();
    await expect(schalter).toHaveCount(0);
    await mitspielerWaehlen(b, "Clara Cross");
    await schalter.click();
    await aktion.verliere();
    await aktion.verliere(); // das Nachsehen im Plan
    await expect(b.locator(".blatt-fehler")).toHaveText(NACHSEHEN("Die Suche ist vielleicht schon geändert."));
    await expect(schalter).toBeChecked();
    await expect(schalter).toBeEnabled();
    await schalter.click();
    await aktion.antworte();
    await expect(b).toHaveCount(0);
    await expect(toast(page)).toHaveText(`${ort(3, TAG, "14:00")}: Die Buchung ist nicht mehr ausgeschrieben.`);
    await expect(block(page, ANNA_SUCHT)).toBeFocused();
    expect(suche()).toBe("false -");
  });

  await test.step("beginnt das Spiel bei offener Rückfrage, wird aus Stornieren nicht Austragen", async () => {
    await oeffne(page, ANNAS, "Buchung stornieren");
    await expect(knopf(b, "Wirklich stornieren")).toBeEnabled();
    await page.evaluate((dann) => {
      const echt = Date.now;
      Date.now = () => dann;
      (window as unknown as { minute: () => void }).minute();
      Date.now = echt;
    }, Date.parse(`${TAG}T11:20:00Z`)); // 12:20 Uhr, es ist Winterzeit oder schon eine Stunde später
    await expect(b.getByText("Die Spielzeit läuft bereits")).toBeVisible();
    await expect(b.getByRole("button", { name: /^Wirklich/ })).toHaveCount(0);
  });
});

/** Klickt den Knopf im selben Moment noch einmal, in dem er „verdrängen“ heißt: schneller, als es jemand liest. */
const sofortNoch = (k: Locator, detail: number) => k.evaluate((el, detail) => {
  new MutationObserver((_, o) => {
    if (!/verdrängen/.test(el.textContent ?? "") || (el as HTMLButtonElement).disabled) return;
    o.disconnect();
    el.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail }));
  }).observe(el, { childList: true, subtree: true, characterData: true, attributes: true });
}, detail);

/**
 * Ein weggetippter Toast wird nach 160 ms abgebaut. Hier geschieht das erst in dem Moment, in dem nach dem Haken die
 * nächste Meldung kommt, aber noch nicht gezeichnet ist.
 */
const spaetAbbauen = (page: Page) => page.addInitScript(() => {
  const an = window.setTimeout, aus = window.clearTimeout, abbau = new Map<number, () => void>(), echt = Element.prototype.animate;
  window.setTimeout = ((tu: () => void, ms?: number, ...rest: unknown[]) => {
    if (ms !== 160) return an(tu, ms, ...rest);
    abbau.set(-1, tu);
    return -1;
  }) as typeof window.setTimeout;
  window.clearTimeout = ((nr: number) => { if (!abbau.delete(nr)) aus(nr); }) as typeof window.clearTimeout;
  Element.prototype.animate = function (...was) {
    const a = echt.apply(this, was), { port1, port2 } = new MessageChannel();
    port1.onmessage = () => abbau.forEach((tu) => tu());
    a.addEventListener("finish", () => { if (a.onfinish && this.closest(".knopf-ergebnis")) port2.postMessage(0); });
    return a;
  };
});

test("Sperren in zwei Stufen: Erst fragen, und weder Doppelklick noch gehaltene Enter-Taste verdrängen", async ({ page }) => {
  await spaetAbbauen(page);
  await plan(page, "platzwart", 1280);
  const aktion = await aktionenHalten(page), b = blatt(page), k = b.locator(".blatt-fuss .knopf"), wo = `Plätze 5, 8 am ${ort(5).split(" am ")[1]}`;

  await test.step("das Blatt schließen, bevor die Zahl da ist", async () => {
    await sperrenOeffnen(page, "ZZPlan Regen", "Platz 8", "Platz 5");
    await k.click();
    await aktion.unterwegs();
    await knopf(b, "Schließen").click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${wo}: Noch nichts geändert. 1 Buchung liegt im Weg.`);
  });

  for (const wie of ["Taste", "Maus"] as const) await test.step(wie, async () => {
    // Beim zweiten Mal steht das Blatt noch offen: Mit einem anderen Ende beginnt es von vorn.
    if (wie === "Taste") await sperrenOeffnen(page, "ZZPlan Regen", "Platz 8", "Platz 5");
    else await b.getByLabel("Bis").fill("13:30");
    await expect(k).toHaveText("Sperren");
    const bisher = aktion.anzahl();
    await sofortNoch(k, wie === "Maus" ? 2 : 0);
    await k.focus();
    if (wie === "Maus") await k.click();
    else await page.keyboard.down("Enter");
    await aktion.antworte();
    await expect(k).toHaveText("1 Buchung verdrängen");
    await expect(b.getByText("1 Buchung liegt im Weg.")).toBeVisible();
    await expect(b.locator(".blatt-fehler")).toHaveCount(0); // weder Fehler noch Erfolg
    await expect(k).not.toHaveAttribute("data-stand", /./);
    // Später, aber noch derselbe Doppelklick: Wie schnell er ist, weiß nur der Browser.
    await page.waitForTimeout(500);
    if (wie === "Maus") await k.evaluate((el) => el.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail: 2 })));
    else await page.keyboard.down("Enter"); // immer noch gehalten
    await page.waitForTimeout(100);
    await page.keyboard.up("Enter");
    expect([aktion.anzahl() - bisher, stand(FREMD), gesperrte()]).toEqual([1, `5 ${TAG} 12:00-13:00 Clara 0`, ""]);
  });

  await test.step("verdrängen", async () => {
    await page.waitForTimeout(500); // Auch nach dem zweiten Klick eines Doppelklicks gilt kurz keiner (RUHE_MS).
    await k.click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${wo}: 2 Plätze gesperrt, 1 Buchung verdrängt.`);
    await expect(b).toHaveCount(0);
    expect([stand(FREMD), gesperrte()]).toEqual([`5 ${TAG} 12:00-13:00 Clara storniert 2`, "5 8"]);
  });

  await test.step("auch beim Ändern einer Sperrung, und die neue Meldung geht nicht mit der alten unter", async () => {
    await toast(page).click();
    await expect(toast(page)).toHaveClass(/geht/);
    await oeffne(page, SPERRE, "Bearbeiten", "Platz 7", "Platz 1");
    await k.click();
    await aktion.antworte();
    await expect(k).toHaveText("1 Buchung verdrängen");
    await expect(k).toBeFocused();
    await page.waitForTimeout(500);
    await k.click();
    await aktion.antworte();
    await expect(toast(page)).toHaveText(`${ort(7)}: Sperrung geändert, 1 Buchung verdrängt.`);
    expect([stand(SPERRE), stand(ANNAS)]).toEqual([`1 ${TAG} 12:00-13:00 0`, `1 ${TAG} 12:00-13:00 Clara storniert 2`]);
  });
});

test("Es klappt nicht: Der Grund steht im Blatt, die Eingaben bleiben, und der neue Plan entscheidet", async ({ page }) => {
  fremdSperren(8, "17:00"); // Um diese Zeit geht es nur am Tag danach.
  await plan(page, "platzwart", 1280);
  await draht.steht();
  const aktion = await aktionenHalten(page), b = blatt(page), fehler = b.locator(".blatt-fehler"), grund = b.getByLabel("Grund", { exact: true });
  const k = knopf(b, "Hierhin umsetzen"), tag = (t: string) => b.locator(`fieldset.umsetz-tage input[value="${t}"]`);
  const neu = b.locator(".umsetz-karte.neu"), nach = (uhr: string) => new RegExp(`Platz 8 · \\S+ ${uhr}`);
  const nochDa = async () => {
    await expect(grund).toHaveValue("ZZPlan nass");
    await expect(b.getByRole("radio", { name: "Platz 8" })).toBeChecked();
    await expect(k).toBeEnabled();
  };

  await test.step("beim zweiten Besuch des anderen Tags gilt keine Zeit, bis er da ist, und dann die gewählte", async () => {
    await oeffne(page, FREMD, "Umsetzen");
    await tag(TAG_DANACH).check();
    await aktion.antworte();
    await zielWaehlen(b, "Platz 8");
    await b.locator(`fieldset.umsetz-zeiten input[value="${17 * 60}"]`).check();
    await tag(TAG).check();
    await expect(neu).toContainText(nach("12:00"));
    await tag(TAG_DANACH).check();
    await aktion.unterwegs();
    await expect(neu).toContainText("noch wählen");
    await expect(k).toBeDisabled();
    await aktion.verliere();
    await expect(b.locator(".hinweis.fehler")).toContainText("Keine Verbindung zum Server.");
    await expect(k).toBeDisabled();
    await tag(TAG).check();
    await tag(TAG_DANACH).check();
    await aktion.antworte();
    await expect(neu).toContainText(nach("17:00"));
    await nochDa();
  });
  await test.step("ist das Ziel inzwischen belegt, sagt es das Blatt", async () => {
    await k.click();
    await aktion.unterwegs();
    fremdSperren(8, "17:00", TAG_DANACH);
    await aktion.antworte();
    await expect(fehler).toHaveText(/bereits belegt/);
    await expect(fehler).not.toContainText("Platz 5"); // Platz und Zeit stehen schon oben
    await expect(fehler).toBeInViewport({ ratio: 1 });
    await expect(k).toBeFocused();
    await expect(neu).toContainText(nach("17:00"));
    await nochDa();
    expect(stand(FREMD)).toBe(`5 ${TAG} 12:00-13:00 Clara 0`);
  });
  await test.step("zeigt erst der nächste Plan, dass es geklappt hat, geht das Blatt zu", async () => {
    await tag(TAG).check();
    abriss.verliere("rpc/buchung_umsetzen");
    await k.click();
    await aktion.antworte();
    await aktion.verliere(); // das Nachsehen im Plan
    await expect(fehler).toHaveText(NACHSEHEN("Die Buchung ist vielleicht schon umgesetzt."));
    await nochDa();
    fremdSperren(8, "16:00"); // ändert, was zur Wahl steht, aber nicht die Wahl
    draht.los();
    await expect(b).toHaveCount(0, { timeout: 20_000 });
    await expect(toast(page)).toHaveText(`${ort(5)}: Das hat geklappt.`);
    expect(stand(FREMD)).toBe(`8 ${TAG} 12:00-13:00 Clara 2`);
  });
  await test.step("was inzwischen geändert ist, bleibt auch dann stehen", async () => {
    await draht.halt();
    await sperrenOeffnen(page, "ZZPlan Regen", "Platz 6");
    abriss.verliere("rpc/sperrung_anlegen");
    await knopf(b, "Sperren").click();
    await aktion.antworte();
    await aktion.verliere();
    await expect(fehler).toHaveText(NACHSEHEN("Der Platz ist vielleicht schon gesperrt."));
    const anders = b.getByLabel("Grund (freiwillig)");
    await anders.fill("ZZPlan Sturm");
    draht.los();
    await expect(fehler).toHaveText(`Dein Versuch von eben (${ort(6)}) hat doch geklappt.`, { timeout: 20_000 });
    await expect(anders).toHaveValue("ZZPlan Sturm");
    expect(gesperrte()).toBe("6");
  });
  await test.step("liegt sie vielleicht schon an einem anderen Tag, storniert sie das alte Blatt nicht", async () => {
    await draht.halt();
    await oeffne(page, OFFEN, "Umsetzen");
    await tag(TAG_DANACH).check();
    await aktion.antworte();
    await zielWaehlen(b, "Platz 8");
    abriss.verliere("rpc/buchung_umsetzen");
    await k.click();
    await aktion.antworte();
    await aktion.verliere(); // das Nachsehen im Plan
    await expect(fehler).toHaveText(NACHSEHEN("Die Buchung ist vielleicht schon umgesetzt."));
    abriss.verliere("");
    await aktion.laufen();
    const verlegt = `8 ${TAG_DANACH} 16:00-17:00 1`, wirklich = knopf(b, "Wirklich stornieren");
    await knopf(b, "Doch nicht").click();
    await knopf(b, "Buchung stornieren").click();
    await grund.fill("ZZPlan Regen");
    await wirklich.click(); // Der Plan zeigt noch den alten Stand.
    await expect(fehler).toHaveText("Die Buchung ist vielleicht schon umgesetzt. Lade neu und sieh zuerst im Plan nach.");
    expect(stand(OFFEN)).toBe(verlegt);
    fremdSperren(8, "09:00"); // Das betrifft diesen Tag sicher.
    draht.los();
    await expect(fehler).toContainText("Diese Buchung steht nicht mehr im Plan.", { timeout: 20_000 });
    await wirklich.click();
    await expect(fehler).toHaveText("Hier lässt sich nichts mehr ändern. Diese Buchung steht nicht mehr im Plan.");
    expect(stand(OFFEN)).toBe(verlegt);
  });
});

test("Ändert jemand anders den Plan, sagt es das offene Blatt, und kein Klick trifft, was hier niemand sieht", async ({ page }) => {
  draht.los();
  await plan(page, "platzwart", 1280);
  await draht.steht();
  const b = await oeffne(page, FREMD, "Buchung stornieren"), fehler = b.locator(".blatt-fehler");
  const verlegen = (um: string, platz = "platz_id") => sqlLokal(`update public.belegungen set platz_id = ${platz},
    zeit = tstzrange(lower(zeit) + interval '${um}', upper(zeit) + interval '${um}') where id = '${FREMD}'`, "Fremd verlegen");

  await test.step("verlegt am selben Tag", async () => {
    await expect(knopf(b, "Wirklich stornieren")).toBeVisible();
    await expect(fehler).toHaveCount(0);
    verlegen("2 hours", `'${platzId(8)}'`);
    await expect(fehler).toHaveText(`Diese Buchung steht jetzt anders im Plan: ${ort(8, TAG, "14:00")}, bis 15:00.`, { timeout: 20_000 });
    await expect(b.getByRole("button", { name: /^Wirklich/ })).toHaveCount(0); // gefragt war nach dem alten Platz
  });
  await test.step("verlegt auf einen anderen Tag", async () => {
    verlegen("1 day");
    await expect(fehler).toHaveText("Diese Buchung steht nicht mehr im Plan.", { timeout: 20_000 });
    await expect(b.locator(".blatt-art")).toContainText("gebucht von Bernd Block");
    await knopf(b, "Buchung stornieren").click();
    await b.getByLabel("Grund").fill("ZZPlan nass");
    await knopf(b, "Wirklich stornieren").click();
    await expect(fehler).toHaveText("Hier lässt sich nichts mehr ändern. Diese Buchung steht nicht mehr im Plan.");
    expect(stand(FREMD)).toBe(`8 ${TAG_DANACH} 14:00-15:00 Clara 0`);
  });
  await test.step("ein belegtes Ziel fällt aus der Wahl, statt dass sie weiterspringt", async () => {
    await oeffne(page, OFFEN, "Umsetzen");
    await zielWaehlen(b, "Platz 8");
    const k = knopf(b, "Hierhin umsetzen"), neu = b.locator(".umsetz-karte.neu");
    await expect(neu).toContainText(/Platz 8 · \S+ 16:00/); // Der Tag hängt davon ab, wann der Test läuft.
    fremdSperren(8, "16:00");
    await expect(neu).toContainText("noch wählen", { timeout: 20_000 });
    await expect(k).toBeDisabled();
    await expect(b.getByLabel("Grund", { exact: true })).toHaveValue("ZZPlan nass");
    await b.locator(`fieldset.umsetz-zeiten input[value="${17 * 60}"]`).check();
    await k.click();
    await expect(b).toHaveCount(0);
    expect(stand(OFFEN)).toBe(`8 ${TAG} 17:00-18:00 1`);
  });
});

test("Verwaltung am Telefon: ganze Namen im Plan, „Wirklich aufheben“ ganz im Bild", async ({ page }) => {
  await plan(page, "platzwart", 320, TAG, "/admin/plaetze");
  for (const width of [320, 768]) await test.step(`nur Anzeige, ${width} px: Die Namen stehen ganz da und werden einmal vorgelesen`, async () => {
    await groesse(page, width);
    const el = block(page, FREMD), titel = el.locator(".v-titel");
    await expect(titel).toHaveText("Block / Cross");
    expect(await el.evaluate((d) => d.tagName)).toBe("DIV");
    const gelesen = await page.locator('.spalte[aria-label="Platz 5"]').ariaSnapshot();
    expect(gelesen).toContain("Bernd Block, Clara Cross");
    expect([gelesen.match(/Block/g)?.length, gelesen.match(/Cross/g)?.length]).toEqual([1, 1]);
    expect(await titel.evaluate((t) => {
      const wo = t.parentElement!.getBoundingClientRect(), text = document.createRange();
      text.selectNodeContents(t);
      return [...text.getClientRects()].every((r) => r.left >= wo.left && r.right <= wo.right && r.top >= wo.top - 2 && r.bottom <= wo.bottom + 2)
        && t.scrollWidth <= t.clientWidth && t.scrollHeight <= t.clientHeight + 1;
    })).toBe(true);
    // Was auch umgebrochen nicht passt, beginnt oben und endet unten im Abschnitt, statt an beiden Enden.
    expect(await titel.evaluate((t) => {
      const kurz = t.textContent;
      t.textContent = "Mustermann / Doppel +2";
      const oben = t.getBoundingClientRect().top - t.parentElement!.getBoundingClientRect().top;
      t.textContent = kurz;
      return oben;
    })).toBeGreaterThanOrEqual(0);
  });

  await test.step("Sperrungen bei 320 px", async () => {
    await page.setViewportSize({ width: 320, height: 640 });
    await page.goto("/admin/plaetze?ansicht=sperrungen&zeit=alle");
    const zeile = page.getByRole("listitem").filter({ hasText: "ZZPlan Linien" });
    const auf = knopf(zeile, "ZZPlan Linien aufheben"), ja = knopf(zeile, "Wirklich aufheben");
    // Ganz unten im Fenster, wie es ein Finger gerade noch trifft
    await auf.evaluate((el) => {
      const nav = [...document.querySelectorAll("nav")].map((n) => n.getBoundingClientRect()).find((r) => r.bottom > innerHeight - 40 && r.top > innerHeight / 2);
      document.body.style.paddingBottom = "600px";
      window.scrollBy({ top: el.getBoundingClientRect().bottom - (nav?.top ?? innerHeight), behavior: "instant" });
    });
    await expect(async () => { // vorher täte die Taste nichts
      expect(await auf.evaluate((el) => Object.keys(el).some((n) => n.startsWith("__reactProps")))).toBe(true);
    }).toPass();
    await auf.focus();
    await page.keyboard.down("Enter");
    await expect(ja).toBeFocused();
    await page.keyboard.down("Enter"); // gehalten: Das ist noch kein Ja
    await page.keyboard.up("Enter");
    await expect.poll(() => ja.evaluate((el) => {
      const r = el.getBoundingClientRect(), text = document.createRange();
      text.selectNodeContents(el);
      const t = text.getBoundingClientRect();
      const frei = [[r.left + 4, r.top + r.height / 2], [r.right - 4, r.top + r.height / 2], [r.x + r.width / 2, r.bottom - 2], [r.x + r.width / 2, r.top + 2]]
        .every(([x, y]) => el.contains(document.elementFromPoint(x!, y!)));
      return { frei, imKnopf: t.left >= r.left && t.right <= r.right, imBild: r.left >= 0 && r.right <= innerWidth, zeilen: text.getClientRects().length };
    })).toEqual({ frei: true, imKnopf: true, imBild: true, zeilen: 1 });
    await expect(ja).toBeEnabled();
    expect(stand(SPERRE)).toBe(`7 ${TAG} 12:00-13:00 0`);
    abriss.verliere("rpc/sperrung_aufheben");
    await ja.click();
    await expect(toast(page)).toHaveText(/^ZZPlan Linien \(Platz 7 · \S+ \d+\.\d+\. · 12:00–13:00\): Es kam keine Antwort. Die Sperrung ist vielleicht schon aufgehoben. Lade neu und sieh zuerst in der Liste nach\.$/);
    await expect(zeile).toHaveCount(0);
    expect(stand(SPERRE)).toBe(`7 ${TAG} 12:00-13:00 storniert 0`);
  });
});
