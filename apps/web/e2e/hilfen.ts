import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { expect, test, type Locator, type Page, type Route } from "@playwright/test";
import { createServerClient } from "@supabase/ssr";

/**
 * Gemeinsames Rüstzeug der E2E-Tests: Konten und feste Kennungen aus
 * supabase/seed.sql, Anmelden, Termine im Belegungsplan.
 */

/** Das Passwort aller Konten im Seed; gilt nur lokal (supabase/seed.sql, Kopf). */
export const PASSWORT = process.env.DEV_PASSWORD || "tcm-lokal-2026";

/**
 * Die Konten aus supabase/seed.sql (Kopfkommentar). Die Adressen stehen dort
 * fest, deshalb hier auch; die früheren Variablen DEV_USER_* gibt es nicht
 * mehr. Ein alter Wert in einer .env.local (etwa neu@tcm.local) liefe sonst
 * still ins Leere.
 *
 *   admin       Adam Admin, App Admin (volle Rechte)
 *   vorstand    Vera Vorstand, Vorstand (volle Rechte)
 *   platzwart   Paul Platzwart, Platzrechte
 *   mitglied    Anna Aufschlag, Mitglied ohne Rolle
 *   bernd       Bernd Block, gekündigt zum Jahresende, Rückläufer
 *   clara       Clara Cross, ohne Mandat
 *   eltern      Eva Elternteil, kein Mitglied, Kontoinhaberin der Mandate von Kai und Lina
 *   kind        Kai Elternteil, ein Kind, mit eigenem Zugang und eigenem Mandat
 *   neu         Nora Neu, Onboarding offen
 *   kind_neu    Ida Elternteil, ein Kind, mit eigenem Zugang, Onboarding offen
 *   ausgetreten Otto Ausgetreten, Mitgliedschaft beendet, Zugang bleibt
 *   gesperrt    Gerd Gesperrt, vom Vorstand gesperrt
 *   widerruf    Wanda Widerruf, Mitglied, ihr Mandat ist widerrufen (IBAN-Ende 0015)
 *   kiosk       das Thekengerät „Theke Clubheim“
 */
export const NUTZER = {
  admin: "admin@tcm.local",
  vorstand: "vorstand@tcm.local",
  platzwart: "platzwart@tcm.local",
  mitglied: "anna@tcm.local",
  bernd: "bernd@tcm.local",
  clara: "clara@tcm.local",
  eltern: "eltern@tcm.local",
  kind: "kai@tcm.local",
  neu: "nora@tcm.local",
  kind_neu: "ida@tcm.local",
  ausgetreten: "ausgetreten@tcm.local",
  gesperrt: "gesperrt@tcm.local",
  widerruf: "widerruf@tcm.local",
  kiosk: "theke@tcm.local",
};

/**
 * Feste Kennungen der Personen aus supabase/seed.sql
 * (00000000-0000-4000-a000-0000000000xx). Bei jedem db reset dieselben,
 * deshalb dürfen Tests direkt auf /admin/mitglieder/<id> gehen.
 */
export const PERSON_ID = {
  vorstand: "00000000-0000-4000-a000-000000000001",
  admin: "00000000-0000-4000-a000-000000000002",
  platzwart: "00000000-0000-4000-a000-000000000003",
  mitglied: "00000000-0000-4000-a000-000000000004",
  bernd: "00000000-0000-4000-a000-000000000005",
  clara: "00000000-0000-4000-a000-000000000006",
  eltern: "00000000-0000-4000-a000-000000000007",
  kind: "00000000-0000-4000-a000-000000000008",
  ausgetreten: "00000000-0000-4000-a000-000000000010",
  gesperrt: "00000000-0000-4000-a000-000000000011",
  neu: "00000000-0000-4000-a000-000000000012",
  pia: "00000000-0000-4000-a000-000000000013",
  kind_neu: "00000000-0000-4000-a000-000000000014",
  widerruf: "00000000-0000-4000-a000-000000000015",
} as const;

/**
 * Der alte Name, für die Specs, die noch nicht umgezogen sind. Die Schlüssel
 * mia, max und kira gibt es nicht mehr (MITSPIELER, EINZUG_PERSON).
 */
export const MITGLIED_ID = PERSON_ID;

/** Feste Kennungen der Plätze (00000000-0000-4000-c000-0000000000xx): Platz 1 bis Platz 8. */
export function platzId(nr: number): string {
  return `00000000-0000-4000-c000-${String(nr).padStart(12, "0")}`;
}

/**
 * Feste Mitspieler für Buchungstests. Im Seed haben beide nur das Doppel
 * übermorgen um 17 Uhr auf Platz 2 (zusammen) und keine Buchung im Fenster der
 * Tests (08:00 und 11–15 Uhr).
 */
export const MITSPIELER = { bernd: "Bernd Block", clara: "Clara Cross" };

/** Eine Person mit Mandat auf Papier für die Kasse (Vera Vorstand). */
export const EINZUG_PERSON = "Vera Vorstand";

/**
 * Anmelden wie ein Mitglied, danach steht die erste Seite da. Für Tests, die das Formular, die Weiterleitung oder diese
 * Seite prüfen, auch nebenbei (Zuhörer für Fehler, zweiter Tab). Jedes Konto aus NUTZER, das Tests anmelden, geht
 * mindestens einmal diesen Weg.
 */
export async function anmeldenImFormular(page: Page, email: string) {
  await page.goto("/login");
  await page.getByLabel("E-Mail").fill(email);
  await page.getByLabel("Passwort", { exact: true }).fill(PASSWORT);
  await page.getByRole("button", { name: "Anmelden" }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 20_000 });
}

/**
 * Anmelden, wo es nur Vorbereitung ist: ohne Formular und Startseite, mit denselben Cookies wie dort. Danach steht noch
 * keine Seite da. Jeder Aufruf bekommt eine eigene Sitzung: Abmelden, Sperren oder ein neues Passwort trifft keinen
 * anderen Test.
 */
export async function anmelden(page: Page, email: string) {
  // Eine offene Seite des vorigen Kontos bemerkte den Wechsel (KontoWaechter) und bräche den nächsten Aufruf ab.
  if (page.url() !== "about:blank") await page.goto("about:blank");
  const context = page.context(), url = test.info().project.use.baseURL!;
  const supabase = createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "", process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "", {
    cookies: {
      getAll: () => context.cookies(url),
      setAll: (alle) => context.addCookies(alle.map(({ name, value, options }) => ({
        name, value, url, sameSite: "Lax", expires: Math.floor(Date.now() / 1000) + (options.maxAge ?? 0),
      }))),
    },
  });
  const { error } = await supabase.auth.signInWithPassword({ email, password: PASSWORT });
  if (error) throw error;
  await context.addCookies([{ name: "tcm_aktiv", value: String(Date.now()), url, sameSite: "Lax" }]);
}

/**
 * Ein Name, den es garantiert nur einmal gibt.
 *
 * Die Tests legen echte Personen an und räumen sie selbst wieder ab. Bricht
 * ein Lauf mittendrin ab, bleibt der Datensatz liegen – mit Zeitstempel im
 * Namen ist dann wenigstens erkennbar, woher er stammt, und der nächste Lauf
 * kollidiert nicht mit ihm.
 */
export function testName(zweck: string): string {
  return `ZZTest${zweck}${Date.now().toString().slice(-8)}`;
}

/**
 * Ein Tag ("2026-08-14") so, wie ihn die Terminlisten anzeigen.
 *
 * Platz und Uhrzeit allein reichen zum Wiederfinden nicht: eine Person kann
 * weitere Buchungen auf demselben Platz zur selben Uhrzeit haben, nur an
 * anderen Tagen - und ein `.first()` darauf trifft die falsche.
 */
export function alsListendatum(tag: string): string {
  return new Intl.DateTimeFormat("de-DE", {
    weekday: "long",
    day: "2-digit",
    month: "long",
    timeZone: "Europe/Berlin",
  }).format(new Date(`${tag}T12:00:00Z`));
}

/** Ein Tag ab heute, in Berliner Zeit, als JJJJ-MM-TT. */
export function tagIn(tage: number): string {
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const d = new Date(`${heute}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + tage);
  return d.toISOString().slice(0, 10);
}

/**
 * Ein fester Termin im Raster des Belegungsplans (Breitbild).
 *
 * Die Tests buchen nur im Fenster, das der Seed frei hält: 08:00 und 11–15 Uhr,
 * jeder Test auf seinem eigenen Platz und Tag. Das globalSetup räumt die
 * Buchungen dort vorher weg (testbestand-zuruecksetzen.ts). Ausnahme im Seed:
 * Platz 8 ist in vier Tagen von 16 bis 18 Uhr gesperrt, außerhalb der Fenster.
 */
export function freieStunde(page: Page, platz: string, uhr: string): Locator {
  return page
    .locator(`.plan-raster .spalte[aria-label="${platz}"]`)
    .getByRole("button", { name: `${platz} um ${uhr} wählen` });
}

/**
 * Eine freie Zeit wählen und über die Buchen-Leiste unten das Blatt öffnen
 * (iOS-Stil, TCM-40: erst wählen, dann „Buchen“).
 */
export async function waehleUndBuche(page: Page, zelle: Locator) {
  await zelle.click();
  const fenster = page.locator("dialog.fenster");
  // Am Rechner öffnet die Wahl das Blatt direkt rechts neben dem Plan (Board
  // Plätze); am Telefon kommt erst die Leiste mit „Buchen“.
  const leiste = page.getByRole("region", { name: "Auswahl" });
  await expect(fenster.or(leiste)).toBeVisible();
  if (!(await fenster.isVisible())) await leiste.getByRole("button", { name: /buchen$/ }).click();
  await expect(fenster).toBeVisible();
  return fenster;
}

/** Den Plan eines Tages öffnen, den festen Termin wählen und das Blatt öffnen. */
export async function oeffneFreieStunde(page: Page, tag: string, platz: string, uhr: string) {
  await page.goto(`/plan?tag=${tag}`);
  const zelle = freieStunde(page, platz, uhr);
  await expect(zelle, `${platz} um ${uhr} am ${tag} ist nicht frei`).toBeVisible();
  await waehleUndBuche(page, zelle);
  const fenster = page.locator("dialog.fenster");
  await expect(fenster).toBeVisible();
  return fenster;
}

/** Einen festen Mitspieler über die Suche im Buchungsblatt eintragen. */
export async function mitspielerWaehlen(fenster: Locator, name: string) {
  const feld = fenster.getByLabel("Mitspieler suchen");
  if (!(await feld.isVisible())) await fenster.getByRole("button", { name: "Mitglied" }).click();
  await feld.fill(name);
  const [vorname, nachname] = name.split(" ");
  const treffer = fenster.locator(".trefferliste li button").filter({ hasText: `${vorname} ${nachname}` });
  await expect(treffer).toHaveCount(1);
  await treffer.click();
}

/**
 * Die Erfolgsmeldung nach einer Aktion: unten im Toast, oder im offenen
 * Fenster, wenn die Aktion dort lief (components/Rueckmeldung.tsx).
 */
export function erfolgIn(bereich: Page | Locator): Locator {
  const seite = "goto" in bereich ? bereich : bereich.page();
  return seite.locator(".toast-ort .hinweis.erfolg").or(bereich.locator(".hinweis.erfolg"));
}

/**
 * Wartet, bis dieser Knopf selbst zeigt, dass es geklappt hat (components/KnopfInhalt.tsx): Haken oder Text
 * ist zu sehen, alles liegt im Knopf, nichts darüber, und daneben steht nicht noch eine Erfolgsmeldung (hinter
 * einem Dialog darf noch die von vorher stehen).
 */
export async function erwarteKapsel(knopf: Locator, timeout = 15_000) {
  await expect.poll(() => knopf.evaluateAll((alle) => {
    const [k] = alle, flaeche = k?.querySelector(".knopf-form"), inhalt = flaeche?.querySelector(".knopf-ergebnis");
    if (alle.length > 1) return "mehrere Knöpfe";
    if (k?.getAttribute("data-stand") !== "erfolg" || !flaeche || !inhalt || getComputedStyle(inhalt).opacity !== "1") return "keine Kapsel";
    const zuSehen = (el: Element) => el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && el.getBoundingClientRect().width > 0;
    if (![...inhalt.querySelectorAll("path, span")].some((el) => zuSehen(el) && parseFloat(getComputedStyle(el).strokeDashoffset) === 0)) return "weder Haken noch Text";
    const liegtIn = (innen: Element, aussen: Element) => {
      const i = innen.getBoundingClientRect(), a = aussen.getBoundingClientRect();
      return i.width > 0 && i.left >= a.left - 2 && i.right <= a.right + 2 && i.top >= a.top - 2 && i.bottom <= a.bottom + 2;
    };
    if (!liegtIn(flaeche, k) || !liegtIn(inhalt, flaeche)) return "liegt daneben";
    const r = k.getBoundingClientRect();
    if (!k.contains(document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2))) return "verdeckt";
    return [...(k.closest("dialog") ?? document).querySelectorAll(".hinweis.erfolg")].some(zuSehen) ? "steht zweimal da" : "steht im Knopf";
  }), { timeout, intervals: [50] }).toBe("steht im Knopf");
}

/**
 * Hält den Haken im Knopf an, bis der Test ihn mit `weiter` zu Ende spielen lässt: So hängt nichts daran, wie
 * schnell der Rechner ist. Vor dem ersten Seitenaufruf aufrufen.
 */
export async function hakenHalten(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { angehalten: Animation[] }, echt = Element.prototype.animate;
    w.angehalten = [];
    Element.prototype.animate = function (...was) {
      const a = echt.apply(this, was);
      if (this.closest(".knopf-ergebnis")) {
        a.pause();
        w.angehalten.push(a);
      }
      return a;
    };
  });
  const anzahl = () => page.evaluate(() => (window as unknown as { angehalten: Animation[] }).angehalten.length);
  return {
    steht: () => expect.poll(anzahl, { timeout: 15_000, intervals: [20] }).toBeGreaterThan(0),
    /** 0: Bis jetzt kam seit dem letzten `weiter` keiner. */
    anzahl,
    /** Bringt sie ans Ende und wartet, bis es auch der Knopf erfahren hat. */
    weiter: () => page.evaluate(async () => {
      const alle = (window as unknown as { angehalten: Animation[] }).angehalten.splice(0);
      alle.forEach((a) => a.finish());
      await Promise.allSettled(alle.map((a) => a.finished));
      await new Promise((f) => requestAnimationFrame(() => requestAnimationFrame(f)));
    }),
  };
}

/** Hält jede Server-Aktion fest, bis der Test sie laufen oder abreißen lässt. */
export async function aktionenHalten(page: Page) {
  const offen: Route[] = [];
  let gesamt = 0, frei = false;
  await page.route("**/*", async (route) => {
    if (frei || !route.request().headers()["next-action"]) return route.fallback();
    gesamt++;
    offen.push(route);
  });
  const naechste = async () => {
    await expect.poll(() => offen.length, { intervals: [20] }).toBeGreaterThan(0);
    return offen.shift()!;
  };
  return {
    anzahl: () => gesamt,
    unterwegs: () => expect.poll(() => offen.length, { intervals: [20] }).toBeGreaterThan(0),
    /** Antwort und neu geladene Seite kommen zusammen an, auf Wunsch mit einem anderen Satz. */
    async antworte(statt?: [alt: string, neu: string]) {
      const route = await naechste(), response = await route.fetch();
      await route.fulfill({ response, body: statt && (await response.text()).replace(...statt) });
    },
    verliere: async () => (await naechste()).abort("connectionreset"),
    /** Ab jetzt geht jede Aktion durch, auch die gerade festgehaltene. */
    async laufen() {
      frei = true;
      for (const route of offen.splice(0)) await route.fallback();
    },
    halten: () => { frei = false; },
  };
}

/** Hier läuft der Server aus serverMitAbriss: `test.use({ baseURL: ABRISS_URL })`. */
export const ABRISS_URL = process.env.ABRISS_URL ?? "http://localhost:3137";

/**
 * Startet denselben Build ein zweites Mal, mit abriss.mjs. Nach `verliere("person_sperren")` kommt jede Anfrage mit
 * diesem Stück in der Adresse noch in der Datenbank an, ihre Antwort aber nicht mehr beim Server. Mit "" ist alles heil.
 */
export async function serverMitAbriss() {
  const datei = join(mkdtempSync(join(tmpdir(), "abriss-")), "wo"), web = join(__dirname, "..");
  const verliere = (wo: string) => writeFileSync(datei, wo);
  verliere("");
  await expect(fetch(ABRISS_URL), `${ABRISS_URL} ist schon belegt`).rejects.toThrow();
  const server = spawn(process.execPath, [join(web, "node_modules/next/dist/bin/next"), "start", "-p", new URL(ABRISS_URL).port], {
    cwd: web, stdio: "ignore",
    env: { ...process.env, ABRISS: datei, NODE_OPTIONS: `--import=${pathToFileURL(join(__dirname, "abriss.mjs")).href}` },
  });
  const beendet = once(server, "exit");
  await expect.poll(() => fetch(`${ABRISS_URL}/login`).then((r) => r.ok, () => false), { timeout: 40_000 }).toBe(true);
  return { verliere, ende: () => { server.kill("SIGKILL"); return beendet; } };
}

/**
 * Lässt das Ergebnis einer Server-Aktion gleich durch und hält die neu geladene Seite dahinter zurück, bis der Test
 * sie mit `weiter` schickt: So kommt beides an, wenn die Seite langsam lädt. Nach dem Seitenaufruf aufrufen.
 * Folgt auf die Aktion gleich die nächste (der neue Stand, die Akte im Detail einer Forderung), schickt `weiter(2)` beide,
 * sobald sie da sind. Ein Ergebnis ist hier `{ ok: … }` oder ein bloßes `true` (finanzenNeuLaden).
 */
export async function seiteHalten(page: Page) {
  await page.evaluate(() => {
    const echt = window.fetch, offen: (() => void)[] = [];
    (window as unknown as { seite: (n: number) => boolean }).seite = (n) => {
      if (offen.length < n) return false;
      for (const los of offen.splice(0)) los();
      return true;
    };
    window.fetch = async (...was) => {
      const antwort = await echt(...was);
      if (!new Headers(was[1]?.headers).has("next-action")) return antwort;
      const alles = new Uint8Array(await antwort.arrayBuffer());
      // Je Zeile „<Nummer>:<Inhalt>“, ein Zeichen je Byte. Nach der mit dem Ergebnis ist Schluss.
      const text = new TextDecoder("latin1").decode(alles), schnitt = text.indexOf("\n", text.search(/^\w+:(\{"ok":|true$)/m)) + 1;
      return new Response(new ReadableStream({
        start(strom) {
          strom.enqueue(alles.slice(0, schnitt));
          offen.push(() => { strom.enqueue(alles.slice(schnitt)); strom.close(); });
        },
      }), antwort);
    };
  });
  return {
    weiter: (seiten = 0) => expect.poll(() => page.evaluate((n) => (window as unknown as { seite: (n: number) => boolean }).seite(n), seiten)).toBe(true),
  };
}

/**
 * Nach dem Buchen: das Blatt zeigt die Bestätigung (wie in der iOS-App);
 * „Fertig“ schließt es.
 */
export async function gebuchtFertig(page: Page) {
  const fenster = page.locator("dialog.fenster");
  await expect(fenster.getByRole("heading", { name: /ist gebucht$/ })).toBeVisible({ timeout: 15_000 });
  await fenster.getByRole("button", { name: "Fertig", exact: true }).click();
  await expect(fenster).toHaveCount(0);
}

/**
 * Drückt einen Knopf, den React durch den Klick für einen anderen weiterbenutzt
 * („Zurück“ wird „Als bezahlt vermerken“): Schon das erste Bild mit der neuen
 * Aufschrift zeigt ihn in Ruhe, ohne den Druck des vorigen.
 */
export async function wechseltOhneDruck(page: Page, knopf: Locator, mit: "Maus" | "Finger"): Promise<void> {
  await knopf.scrollIntoViewIfNeeded();
  await page.mouse.move(1, 1);
  const lage = await knopf.evaluateHandle((k) => {
    const vorher = k.textContent;
    return { danach: new Promise((fertig) => {
      const bild = () => {
        if (k.textContent === vorher) return void requestAnimationFrame(bild);
        setTimeout(() => { // gleich nach dem Zeichnen
          const { translate, scale, transform } = getComputedStyle(k);
          fertig({ derselbe: k.isConnected, druck: k.getAttribute("data-druck"), translate, scale, transform,
            breite: (k as HTMLElement).style.getPropertyValue("--knopf-breite") === String((k as HTMLElement).offsetWidth) });
        });
      };
      requestAnimationFrame(bild);
    }) };
  });
  const k = (await knopf.boundingBox())!;
  const [x, y] = [k.x + k.width / 2 + 5, k.y + k.height / 2];
  if (mit === "Maus") {
    await page.mouse.move(x, y);
    await page.mouse.down();
    await page.waitForTimeout(150); // ganz eingetaucht
    await page.mouse.up();
  } else {
    const finger = await page.context().newCDPSession(page);
    await finger.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
    await finger.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await finger.detach();
  }
  expect(await lage.evaluate((l) => l.danach), mit).toEqual({ derselbe: true, druck: null, translate: "none", scale: "none", transform: "none", breite: true });
}
