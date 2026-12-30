import { randomUUID } from "node:crypto";
import { createClient } from "@supabase/supabase-js";
import { expect, test, type Page, type Route } from "@playwright/test";
import { freieStunde, gebuchtFertig, mitspielerWaehlen, NUTZER, anmelden, oeffneFreieStunde, PASSWORT, PERSON_ID, platzId, tagIn } from "./hilfen";
import { sqlLokal } from "./lokale-db";

/**
 * Der Wechsel des Tages im Platzplan (components/TagesPlan.tsx). Eigene Termine: Platz 7, 13:00 und 14:00, heute + 2 bis 5.
 */

const beginn = (tag: string, uhr: string) => {
  // Mittags liegt keine Umstellung: Der Versatz des Tages gilt auch für die Uhrzeit.
  const berlin = Number(new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", hour: "2-digit" }).format(new Date(`${tag}T12:00:00Z`)).slice(0, 2));
  return `${tag}T${uhr}:00+0${berlin - 12}:00`;
};

/** Handelt an der Oberfläche vorbei: jemand anders, an einem anderen Gerät. */
async function als(email: string) {
  const supabase = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, { auth: { persistSession: false } });
  expect((await supabase.auth.signInWithPassword({ email, password: PASSWORT })).error).toBeNull();
  return async (name: string, parameter: object) => {
    const { data, error } = await supabase.rpc(name, parameter);
    expect(error, name).toBeNull();
    return data as string;
  };
}
const buchung = (tag: string, uhr: string, mitspieler: string = PERSON_ID.clara) => ({
  p_platz: platzId(7), p_beginn: beginn(tag, uhr), p_art: "einzel", p_mitspieler: [mitspieler], p_gaeste: [], p_sucht: false,
});

const kachel = (page: Page, tag: string) => page.locator(`.datums-kacheln a[href$="${tag === tagIn(0) ? "/plan" : tag}"]`);
const gewaehlt = (page: Page, tag: string) => expect(kachel(page, tag)).toHaveAttribute("aria-current", "date");
const block = (page: Page, id: string) => page.locator(`[data-belegung="${id}"]`);
const oeffne = async (page: Page, tag: string) => {
  await page.goto(`/plan?tag=${tag}`);
  await expect(page.locator(".plan-raster .raster")).toBeVisible();
};
/** Fragen des Browsers nach einem Tagesplan, erst ab hier. */
function fragen(page: Page) {
  const tage: string[] = [];
  page.on("request", (r) => { if (r.method() === "POST" && r.url().endsWith("/rpc/tagesplan")) tage.push(r.postDataJSON().p_tag); });
  return tage;
}

test("was derweil an einem anderen Tag geschah, steht nach dem Zurückwechseln da, auch eine verlegte Buchung", async ({ page }) => {
  const [erster, zweiter] = [tagIn(3), tagIn(5)];
  const bernd = await als(NUTZER.bernd), admin = await als(NUTZER.admin);
  const verlegt = await bernd("buchung_anlegen", buchung(erster, "13:00"));
  let neu = "";
  try {
    await anmelden(page, NUTZER.mitglied);
    await oeffne(page, erster);
    await expect(block(page, verlegt)).toBeVisible();
    await kachel(page, zweiter).click();
    await gewaehlt(page, zweiter);
    await page.waitForTimeout(1500); // Realtime hört zu, die Nachbartage sind da

    neu = await bernd("buchung_anlegen", buchung(erster, "14:00", PERSON_ID.vorstand));
    await page.waitForTimeout(1500);
    await kachel(page, erster).click();
    await gewaehlt(page, erster);
    await expect(block(page, neu)).toBeVisible();

    // Beim Verlegen nennt das Ereignis nur den neuen Tag. Am alten muss die Buchung verschwinden, offen oder nicht.
    await admin("buchung_umsetzen", { p_id: verlegt, p_platz: platzId(7), p_beginn: beginn(zweiter, "13:00"), p_grund: "ZZTest" });
    await expect(block(page, verlegt)).toHaveCount(0);
    await kachel(page, zweiter).click();
    await expect(block(page, verlegt)).toBeVisible();
    await admin("buchung_umsetzen", { p_id: neu, p_platz: platzId(7), p_beginn: beginn(zweiter, "14:00"), p_grund: "ZZTest" });
    await expect(block(page, neu)).toBeVisible();
    await page.goBack();
    await gewaehlt(page, erster);
    await expect(block(page, neu)).toHaveCount(0);
  } finally {
    for (const id of [verlegt, neu]) if (id) await bernd("buchung_stornieren", { p_id: id });
  }
});

test("am Telefon: heute, übermorgen und zurück auf heute zeigt, was inzwischen für heute gebucht wurde", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const id = randomUUID();
  try {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");
    await page.waitForTimeout(1500);
    await kachel(page, tagIn(2)).click();
    await gewaehlt(page, tagIn(2));
    await page.waitForTimeout(1500);
    // An den Regeln vorbei: Zu jeder Uhrzeit, auch wenn die Stunde schon vorbei ist.
    sqlLokal(`insert into public.belegungen (id, platz_id, zeit, sorte, belegungsart_id, person_id)
      select '${id}', '${platzId(7)}', tstzrange('${beginn(tagIn(0), "13:00")}', '${beginn(tagIn(0), "14:00")}'), 'buchung', a.id, '${PERSON_ID.vorstand}'
        from public.belegungsarten a where a.schluessel = 'einzel';`, "Eine Buchung für heute");
    await page.waitForTimeout(1500);
    await kachel(page, tagIn(0)).click();
    await gewaehlt(page, tagIn(0));
    await expect(block(page, id)).toBeAttached();
  } finally {
    sqlLokal(`delete from public.belegungen where id = '${id}';`, "Buchung für heute wieder weg");
  }
});

test("ein bekannter Tag steht ohne Netz da, eine späte Antwort landet nie an einem anderen, und ein Fehler ist zu sehen", async ({ page }) => {
  const [erster, nachbar, fern] = [tagIn(2), tagIn(3), tagIn(5)];
  await anmelden(page, NUTZER.mitglied);
  const tage = fragen(page);
  await oeffne(page, erster);
  await expect.poll(() => [...tage].sort()).toEqual([tagIn(1), nachbar]);

  // Ab hier bleibt jede Antwort aus, bis der Test sie schickt.
  const offen = new Map<string, Route>();
  await page.route("**/rpc/tagesplan", (r) => void offen.set(r.request().postDataJSON().p_tag, r));
  await kachel(page, nachbar).click();
  await gewaehlt(page, nachbar);
  await expect(page).toHaveURL(new RegExp(`/plan\\?tag=${nachbar}$`));

  // Ein unbekannter Tag: Bis er da ist, bleibt der bisherige stehen, wie beim Laden einer Seite.
  await kachel(page, fern).click();
  await expect.poll(() => offen.has(fern)).toBe(true);
  await gewaehlt(page, nachbar);
  await kachel(page, erster).click();
  await gewaehlt(page, erster);
  const uebermorgens = await page.locator("[data-belegung]").evaluateAll((els) => els.map((e) => e.getAttribute("data-belegung")));
  await offen.get(fern)!.fulfill({ json: [] });
  await page.waitForTimeout(300);
  await gewaehlt(page, erster);
  expect(await page.locator("[data-belegung]").evaluateAll((els) => els.map((e) => e.getAttribute("data-belegung")))).toEqual(uebermorgens);

  // Zurück und vor im Browser, und beim Neuladen kommt derselbe Tag vom Server.
  await page.goBack();
  await gewaehlt(page, fern);
  await page.goForward();
  await gewaehlt(page, erster);

  // Scheitert das Auffrischen, steht es da, und der Plan bleibt.
  await page.unroute("**/rpc/tagesplan");
  await page.route("**/rpc/tagesplan", (r) => r.abort());
  await kachel(page, erster).click();
  const fehler = page.getByRole("alert").filter({ hasText: "Die Belegung ließ sich nicht laden." });
  await expect(fehler).toContainText("Keine Verbindung");
  await expect(page.locator(".plan-raster .raster")).toBeVisible();
  await page.unroute("**/rpc/tagesplan");
  await fehler.getByRole("button", { name: "Erneut versuchen" }).click();
  await expect(fehler).toHaveCount(0);

  await page.reload();
  await gewaehlt(page, erster);
});

test("nach der eigenen Buchung lädt der Plan nicht noch einmal, nach einer fremden nur der Tag", async ({ page }) => {
  const tag = tagIn(4), bernd = await als(NUTZER.bernd);
  let fremd = "";
  await anmelden(page, NUTZER.mitglied);
  const fenster = await oeffneFreieStunde(page, tag, "Platz 7", "13:00");
  await mitspielerWaehlen(fenster, "Clara Cross");
  const tage = fragen(page), seiten: string[] = [];
  page.on("request", (r) => { if (r.headers()["next-action"] || r.headers()["rsc"] && !r.headers()["next-router-prefetch"]) seiten.push(r.url()); });
  try {
    await page.waitForTimeout(1500);
    tage.length = 0;
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);
    await page.waitForTimeout(2500); // so lange dürfte das Echo über Realtime höchstens brauchen
    expect([seiten.length, tage]).toEqual([1, []]);

    fremd = await bernd("buchung_anlegen", buchung(tag, "14:00", PERSON_ID.vorstand));
    await expect(block(page, fremd)).toBeVisible();
    expect([seiten.length, tage]).toEqual([1, [tag]]);
  } finally {
    if (fremd) await bernd("buchung_stornieren", { p_id: fremd });
    const anna = await als(NUTZER.mitglied);
    for (const b of (await anna("meine_buchungen", {})) as unknown as { belegung_id: string; platz_name: string; beginn: string }[]) {
      if (b.platz_name === "Platz 7" && Date.parse(b.beginn) === Date.parse(beginn(tag, "13:00"))) await anna("buchung_stornieren", { p_id: b.belegung_id });
    }
  }
  await expect(freieStunde(page, "Platz 7", "13:00")).toBeVisible();
});

test("reißt Realtime ab, gilt danach kein gemerkter Tag mehr", async ({ page }) => {
  const tag = tagIn(3), bernd = await als(NUTZER.bernd);
  let trenne = () => {};
  let stumm = false;
  await page.routeWebSocket(/\/realtime\//, (ws) => {
    const server = ws.connectToServer();
    ws.onMessage((m) => { if (!stumm) server.send(m); });
    server.onMessage((m) => { if (!stumm) ws.send(m); });
    trenne = () => { void server.close(); void ws.close({ code: 1012 }); };
  });
  let id = "";
  try {
    await anmelden(page, NUTZER.mitglied);
    await oeffne(page, tag);
    await page.waitForTimeout(1500);
    stumm = true;
    id = await bernd("buchung_anlegen", buchung(tag, "13:00"));
    await page.waitForTimeout(1500);
    await expect(block(page, id)).toHaveCount(0);
    stumm = false;
    trenne();
    await expect(block(page, id)).toBeVisible({ timeout: 20_000 });
  } finally {
    if (id) await bernd("buchung_stornieren", { p_id: id });
  }
});
