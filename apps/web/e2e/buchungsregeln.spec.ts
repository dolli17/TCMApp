import { expect, test, type Page } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
import { berlinTime } from "@tcm/core";
import { anmelden, mitspielerWaehlen, MITSPIELER, NUTZER, oeffneFreieStunde, PASSWORT, tagIn, gebuchtFertig } from "./hilfen";

/**
 * Buchungsregeln im Client (B11, B12, B13): der Plan bietet nur an, was
 * buchung_anlegen, buchung_stornieren, buchung_austragen und buchung_mitspielen auch
 * annehmen. Die Regeln selbst stehen in @tcm/core und sind dort mit
 * Unit-Tests abgedeckt, auch fuer die Zeitumstellung am 25.10. Hier geht es
 * darum, dass Web sie wirklich benutzt.
 */

/** Tag und Minuten seit Mitternacht in Berliner Zeit. */
function berlin(zeitpunkt: Date): { tag: string; minuten: number } {
  const teile = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Europe/Berlin", hour12: false,
    year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit",
  }).formatToParts(zeitpunkt);
  const teil = (name: string) => teile.find((t) => t.type === name)?.value ?? "0";
  return {
    tag: `${teil("year")}-${teil("month")}-${teil("day")}`,
    minuten: (Number(teil("hour")) % 24) * 60 + Number(teil("minute")),
  };
}

/** "Platz 1 um 14:30 wählen" -> 870 */
function minuteAusLabel(label: string | null): number {
  const [, h, m] = /(\d{2}):(\d{2})/.exec(label ?? "") ?? [];
  return Number(h) * 60 + Number(m);
}

/*
 * Feste Termine im Fenster, das der Seed frei hält (T3, siehe ablaeufe.spec.ts):
 *   Tag +2  Platz 4 11:00  Doppel mit einem Mitspieler (ohne Buchung)
 *           Platz 3 11:00  begonnene Buchung
 */

/** Die Tage, die der Plan als Kacheln anbietet - heute plus buchung.vorlauf_tage. */
async function tage(page: Page): Promise<number> {
  return page.locator(".datums-kacheln a").count();
}

test.describe("Buchungsregeln im Plan", () => {
  test("am letzten Vorlauftag ist nur bis zur jetzigen Uhrzeit frei (B11)", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");
    // Sieben Tage aus dem Seed; das globalSetup stellt den Wert wieder her.
    const vorlauf = (await tage(page)) - 1;
    expect(vorlauf).toBe(7);

    // Die Kacheln sind Berliner Tage, die Datenbank rechnet die Grenze als
    // now() plus buchung.vorlauf_tage mal 24 Stunden. Beides fällt nicht immer auf
    // denselben Tag: in der Woche vor der Umstellung auf Winterzeit liegt die
    // Grenze zwischen 0 und 1 Uhr noch auf dem Vortag der letzten Kachel, vor
    // der Umstellung auf Sommerzeit zwischen 23 und 24 Uhr schon hinter ihr
    // (T9). Darum zählt hier der Zeitpunkt, nicht das Datum: auf der letzten
    // Kachel darf kein freier Beginn hinter der Grenze liegen - egal, ob das
    // alle Zeiten, keine oder die bis zur jetzigen Uhrzeit sind.
    const letzte = page.locator(".datums-kacheln a").last();
    await letzte.click();
    await expect(letzte).toHaveAttribute("aria-current", "date"); // die Adresse wechselt schon vor dem Plan
    const tag = new URL(page.url()).searchParams.get("tag")!;
    const grenze = Date.now() + vorlauf * 86_400_000;

    const labels = await page.locator(".plan-raster button.frei-slot").evaluateAll((els) =>
      els.map((e) => e.getAttribute("aria-label")),
    );
    // Die Grenze darf zwischen dem Lesen der Uhr und dem Zeichnen nicht
    // weiterlaufen und dabei eine Halbstunde mitnehmen - eine Minute Luft.
    for (const label of labels) {
      expect(berlinTime(tag, minuteAusLabel(label)).getTime(), label ?? "").toBeLessThanOrEqual(grenze + 60_000);
    }
  });

  test("ein Doppel mit einem Mitspieler sagt, dass einer fehlt (B12)", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(2), "Platz 4", "11:00");
    await fenster.getByRole("radio", { name: "Doppel" }).check();

    await mitspielerWaehlen(fenster, MITSPIELER.clara);
    await expect(fenster.locator(".spieler-kreise .gewaehlt")).toHaveCount(1);

    // Vorher liess der Knopf das zu, und erst die Datenbank lehnte ab.
    const knopf = fenster.getByRole("button", { name: /buchen/i });
    await expect(knopf).toBeDisabled();
    await expect(fenster.locator(".hinweis.besetzung")).toContainText("Noch 1 Mitspieler wählen");
    await expect(knopf).toHaveAccessibleDescription(/Noch 1 Mitspieler wählen/);
    await expect(fenster.locator(".fussnote")).toHaveText("Stornieren geht bis Spielbeginn.");

    // Der gesperrte Knopf bucht nicht, sondern fuehrt zur Mitspielersuche (U40).
    // force: Playwright wartet sonst, bis der Knopf nicht mehr aria-disabled ist.
    await knopf.click({ force: true });
    await expect(fenster.getByLabel("Mitspieler suchen")).toBeFocused();

    // Wer Mitspieler sucht, darf unterbesetzt buchen - wie buchung_anlegen.
    await fenster.getByRole("switch").check();
    await expect(knopf).toBeEnabled();
    await expect(fenster.locator(".hinweis.besetzung")).toHaveCount(0);
    await expect(fenster.locator(".fussnote")).toHaveText("Stornieren geht bis Spielbeginn.");
  });

  test("eine begonnene Buchung bietet kein Stornieren mehr an (B13)", async ({ page }) => {
    // Gebucht wird mit echter Zeit auf einen festen Termin uebermorgen. Danach
    // springt nur die Uhr im Browser kurz vor Beginn und laeuft darueber - der
    // Test haengt so nicht mehr davon ab, ob heute noch etwas frei ist.
    const tag = tagIn(2);
    const platz = "Platz 3";
    const uhrzeit = "11:00";

    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tag, platz, uhrzeit);
    await mitspielerWaehlen(fenster, MITSPIELER.clara);
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    const buchung = await eigeneBuchung(tag, minuteAusLabel(uhrzeit));
    expect(buchung, "Die Buchung steht nicht in meine_buchungen").not.toBeNull();
    const eigene = page.getByRole("button", { name: `Buchung ${uhrzeit} auf ${platz} verwalten` });

    try {
      // Die Browser-Uhr auf 90 Sekunden vor Beginn. Der Aktivitaetsstempel
      // zieht mit, sonst saehe der Browser zwei Tage Pause und meldete ab.
      const beginn = new Date(buchung!.beginn).getTime();
      await page.clock.install({ time: beginn - 90_000 });
      await page.context().addCookies([
        { name: "tcm_aktiv", value: String(beginn - 90_000), url: new URL(page.url()).origin },
      ]);
      await page.goto(`/plan?tag=${tag}`);

      // Vor Beginn: Stornieren wird angeboten. Das Blatt bleibt offen.
      await eigene.click();
      await expect(fenster).toBeVisible();
      await expect(fenster.getByRole("button", { name: "Buchung stornieren" })).toBeVisible();

      // Ueber den Beginn hinweg: der Plan stellt seine Uhr jede Minute nach
      // (setInterval), zwei Takte spaeter laeuft die Spielzeit.
      await page.clock.fastForward(120_000);
      await expect(fenster).toContainText("Die Spielzeit läuft bereits");
      await expect(fenster.getByRole("button", { name: "Buchung stornieren" })).toHaveCount(0);
      await expect(fenster.getByRole("button", { name: "Mitspieler speichern" })).toHaveCount(0);
      await page.keyboard.press("Escape");

      // Danach ist die begonnene Buchung fuer das Mitglied nur noch Anzeige:
      // kein Knopf mehr, der ein Blatt oeffnet (verwaltbar() im Belegungsplan).
      await expect(eigene).toHaveCount(0);
      await expect(
        page.locator(`.plan-raster .spalte[aria-label="${platz}"] .beleg`, { hasText: "11:00–12:00" }),
      ).toBeVisible();
    } finally {
      // Die Datenbank rechnet mit echter Zeit: dort hat die Buchung noch
      // nicht begonnen, der Bucher kann sie also selbst wieder stornieren.
      if (buchung) await stornieren(buchung.id);
    }
  });
});

/** Als Testmitglied angemeldet an der Datenbank - fuer Nachschlagen und Aufraeumen. */
async function alsMitglied() {
  const supabase = createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    { auth: { persistSession: false } },
  );
  const { error } = await supabase.auth.signInWithPassword({ email: NUTZER.mitglied, password: PASSWORT });
  expect(error).toBeNull();
  return supabase;
}

/** Die eigene Buchung an diesem Tag zu dieser Minute, aus meine_buchungen. */
async function eigeneBuchung(tag: string, minute: number): Promise<{ id: string; beginn: string } | null> {
  const { data } = await (await alsMitglied()).rpc("meine_buchungen", {});
  const zeilen = (data ?? []) as { belegung_id: string; beginn: string; bin_bucher: boolean }[];
  const treffer = zeilen.find((b) => {
    const s = berlin(new Date(b.beginn));
    return b.bin_bucher && s.tag === tag && s.minuten === minute;
  });
  return treffer ? { id: treffer.belegung_id, beginn: treffer.beginn } : null;
}

async function stornieren(belegungId: string): Promise<void> {
  const { error } = await (await alsMitglied()).rpc("buchung_stornieren", { p_id: belegungId });
  expect(error).toBeNull();
}
