import { expect, test, type Locator, type Page } from "@playwright/test";
import { forderungenUebersichtLesen } from "@tcm/core";

/**
 * End-to-End gegen die laufende Anwendung und die echte Datenbank.
 *
 * Der Bestand ist synthetisch, deshalb sind echte Buchungen hier unbedenklich.
 * Der Gewinn: RLS, die Regeln in create_booking und die Fehlerübersetzung
 * werden mitgetestet - nichts davon wäre mit Mocks zu haben.
 */

import {
  alsListendatum,
  anmelden,
  freieStunde,
  erwarteKapsel,
  mitspielerWaehlen,
  MITSPIELER,
  NUTZER,
  oeffneFreieStunde,
  tagIn,
  waehleUndBuche,
  EINZUG_PERSON,
  aktionenHalten, erfolgIn, gebuchtFertig } from "./hilfen";
import { FREMDE_BUCHUNG } from "./testbestand-zuruecksetzen";
import { alsKonto } from "./verwaltung-hilfen";

/*
 * Feste Termine (T3): jeder Buchungstest hat seinen eigenen Platz und Tag im
 * Fenster, das der Seed frei hält (11–15 Uhr). Das globalSetup räumt dort die
 * Buchungen der Testkonten weg. Kein Test sucht mehr „die erste freie Zelle“
 * oder überspringt sich, wenn keine da ist.
 *
 *   Tag +1  Platz 1 11:00  Mitspielerpflicht (ohne Buchung)
 *           Platz 8 12:00  fremde Buchung aus dem globalSetup
 *           Platz 3 13:00  axe mit anstehender Buchung, hell (barrierefreiheit.spec.ts)
 *           Platz 3 14:00  dasselbe, dunkel
 *           Platz 7 13:00  eigene Buchung bei ausgeschalteten Namen (namen-sichtbar.spec.ts)
 *   Tag +2  Platz 1 11:00  Escape schließt (ohne Buchung)
 *           Platz 2 11:00  Admin storniert fremd mit Grund
 *           Platz 3, 4     buchungsregeln.spec.ts
 *   Tag +3  Platz 1 11:30  :30 buchen und stornieren
 *           Platz 6 11:00  Realtime
 *           Platz 7 14:00  Bestätigung unten am Telefon (darstellung.spec.ts)
 *           Platz 8 14:00  Rückmeldung als Kapsel (reste-ios-stil.spec.ts)
 *   Tag +4  Platz 1 11:00  Mitspieler austauschen
 *           Platz 5 11:00  Sperrung fragt vor dem Verdrängen (sperrt den Tag)
 *   Tag +5  Platz 2 11:30  angebrochene Stunden (11:30 und 12:30)
 *           Platz 7 11:00  einzelne Stunde sperren
 *           Platz 7 12:00  Gäste entfernen (knopf-bewegung.spec.ts)
 *           Platz 6 12:00  Umsetzen auf belegtes Ziel
 *           Platz 8 13:00  Bestätigung nach dem Buchen (bewegung.spec.ts)
 *   Tag +6  Platz 3 11:00  Meine Buchungen und Glocke
 *           Platz 4 11:00  offene Spiele und Gäste
 *           Platz 8 11:00  Sperrung bearbeiten
 *           Platz 5 12:00  Umsetzen
 */

/** Die Buchung im Raster öffnen, über ihre Beschriftung. */
async function oeffneBuchung(page: Page, platz: string, zeit: string) {
  await page.getByRole("button", { name: `Buchung ${zeit} auf ${platz} verwalten` }).click();
  const fenster = page.locator("dialog.fenster");
  await expect(fenster).toBeVisible();
  return fenster;
}

/**
 * Die eigene Buchung im Raster stornieren.
 *
 * Gewartet wird, bis die Buchung aus dem Raster verschwunden ist, nicht auf
 * die Meldung: nach einem ersten Storno steht „storniert“ schon da, und der
 * Test liefe weiter, bevor der zweite durch ist - die Buchung blieb dann
 * liegen und stand dem nächsten Test im Weg.
 */
async function storniere(page: Page, platz: string, zeit: string) {
  const fenster = await oeffneBuchung(page, platz, zeit);
  await fenster.getByRole("button", { name: "Buchung stornieren" }).click();
  await fenster.getByRole("button", { name: "Wirklich stornieren" }).click();
  await expect(
    page.getByRole("button", { name: `Buchung ${zeit} auf ${platz} verwalten` }),
  ).toHaveCount(0, { timeout: 15_000 });
  await expect(page.locator(".hinweis.erfolg")).toContainText("storniert");
}

/**
 * Einen Tag weiter: die Datums-Kachel rechts neben der gewählten. Früher gab
 * es dafür einen Link "Folgetag", seit dem Umbau stehen die Tage als Kacheln.
 */
async function naechsterTag(page: Page) {
  const kacheln = page.locator(".datums-kacheln a");
  const aktuell = await kacheln.evaluateAll((els) =>
    els.findIndex((e) => e.getAttribute("aria-current") === "date"),
  );
  await kacheln.nth(aktuell + 1).click();
}

/** Das Suchfeld für Mitspieler - es öffnet sich über "+ Mitglied". */
async function suchfeld(fenster: Locator) {
  const feld = fenster.getByLabel("Mitspieler suchen");
  if (!(await feld.isVisible())) await fenster.getByRole("button", { name: "Mitglied" }).click();
  return feld;
}

test.describe("Anmeldung", () => {
  test("ohne Anmeldung wird auf die Loginseite umgeleitet", async ({ page }) => {
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/login/);
  });

  test("falsches Passwort wird abgewiesen, ohne zu verraten ob es die Adresse gibt", async ({
    page,
  }) => {
    await page.goto("/login");
    await page.getByLabel("E-Mail").fill(NUTZER.mitglied);
    await page.getByLabel("Passwort", { exact: true }).fill("definitiv-falsch");
    await page.getByRole("button", { name: "Anmelden" }).click();

    const meldung = page.locator(".knopf-mit-grund").getByRole("alert");
    await expect(meldung).toBeVisible();
    await expect(meldung).toContainText("stimmt nicht");
    await expect(page).toHaveURL(/\/login/);
  });

  test("nach dem Anmelden erscheint die Startseite", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await expect(page).toHaveURL((u) => u.pathname === "/");
    await expect(page.getByRole("heading", { level: 1, name: /^Hallo, / })).toBeVisible();
    // Ausgedünnte Startseite: der laufende Monat steht im Konto, Neuigkeiten hinter der Glocke.
    for (const abschnitt of ["Als Nächstes", "Jetzt frei", "Offene Spiele"]) {
      await expect(page.getByRole("heading", { level: 2, name: abschnitt })).toBeAttached();
    }
    await expect(page.getByRole("link", { name: "Platz buchen" }).first()).toBeVisible();
    // Start steht als erster Eintrag im Menue und ist hier aktiv.
    const nav = page.getByRole("navigation", { name: "Hauptmenü" }).first();
    await expect(nav.getByRole("link").first()).toHaveAttribute("aria-current", "page");
    await expect(nav.getByRole("link").first()).toHaveText("Start");
  });

  test("Mitglied kann sich anmelden und sieht die Plätze", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto(`/plan?tag=${tagIn(1)}`);
    await expect(page.getByRole("heading", { level: 1, name: "Plätze", exact: true })).toBeVisible();
    await expect(page.locator(".plan-raster .raster")).toBeVisible();
    // Acht Plaetze, jeder mit eigenem Spaltenkopf
    await expect(page.locator(".raster .spalten-kopf")).toHaveCount(8);
  });
});

test.describe("Ein Konto pro Browser", () => {
  test("meldet sich in Tab 2 ein anderes Konto an, meldet sich Tab 1 ab", async ({ page, context }) => {
    await anmelden(page, NUTZER.mitglied);
    const tab2 = await context.newPage();
    await anmelden(tab2, NUTZER.admin);

    await expect(page).toHaveURL(/\/login\?grund=anderes-konto/, { timeout: 10_000 });
    await expect(page.locator("main").getByRole("status")).toContainText("anderes Konto");
    // Tab 2 bleibt im neuen Konto
    await tab2.goto("/admin");
    await expect(tab2.getByRole("navigation", { name: "Verwaltungsmenü" })).toBeVisible();
  });

  test("meldet sich Tab 2 ab, geht auch Tab 1 zur Anmeldung", async ({ page, context }) => {
    await anmelden(page, NUTZER.mitglied);
    const tab2 = await context.newPage();
    await tab2.goto("/konto");
    // Die rote Zeile am Ende des Kontos meldet gleich ab (Board KontoStart).
    await tab2.getByRole("button", { name: "Abmelden" }).first().click();
    await expect(tab2).toHaveURL(/\/login/);

    await expect(page).toHaveURL(/\/login\?grund=abgemeldet/, { timeout: 10_000 });
  });

  test("zwei Tabs mit demselben Konto bleiben angemeldet", async ({ page, context }) => {
    await anmelden(page, NUTZER.mitglied);
    const tab2 = await context.newPage();
    await tab2.goto("/plan");
    await expect(tab2.getByRole("heading", { level: 1, name: "Plätze", exact: true })).toBeVisible();
    await page.waitForTimeout(3_000);
    await expect(page).not.toHaveURL(/\/login/);
  });
});

test.describe("Abmelden nach Inaktivität", () => {
  test("nach 30 Minuten ohne Aktivität wird abgemeldet", async ({ page }) => {
    await page.clock.install();
    await anmelden(page, NUTZER.mitglied);
    await page.clock.fastForward("31:00");

    await expect(page).toHaveURL(/\/login\?grund=inaktiv/);
    await expect(page.locator("main").getByRole("status")).toContainText("ohne Aktivität abgemeldet");
    // Auch wirklich abgemeldet, nicht nur umgeleitet
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/login/);
  });

  test("wer etwas tut, bleibt angemeldet", async ({ page }) => {
    await page.clock.install();
    await anmelden(page, NUTZER.mitglied);
    await page.clock.fastForward("20:00");
    await page.mouse.click(5, 5);
    await page.clock.fastForward("20:00");

    await expect(page).not.toHaveURL(/\/login/);
    await expect(page.getByRole("heading", { level: 1, name: /^Hallo, / })).toBeVisible();
  });

  test("ein alter Stempel meldet schon beim Seitenaufruf ab", async ({ page, context }) => {
    // Der Rechner war zugeklappt: kein Timer lief, die Middleware muss es merken.
    await anmelden(page, NUTZER.mitglied);
    const herkunft = new URL(page.url()).origin;
    // Erst weg von der App - sonst bemerkt die offene Seite den Stempel selbst
    // und leitet um, bevor die Middleware gefragt wird.
    await page.goto("about:blank");
    await context.addCookies([
      { name: "tcm_aktiv", value: String(Date.now() - 31 * 60_000), url: herkunft },
    ]);
    await page.goto("/plan");

    await expect(page).toHaveURL(/\/login\?grund=inaktiv&weiter=%2Fplan/);
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/login/);
  });

  test("der Kiosk bleibt angemeldet", async ({ page }) => {
    await page.clock.install();
    await anmelden(page, NUTZER.kiosk);
    await expect(page).toHaveURL(/\/kiosk/);
    await page.clock.fastForward("31:00");

    await expect(page).toHaveURL(/\/kiosk/);
  });
});

test.describe("Platzbuchung", () => {
  /** Auf einen kuenftigen Tag wechseln und die Navigation abwarten. */
  async function tageWeiter(page: Page, anzahl: number) {
    await page.goto("/plan");
    for (let i = 0; i < anzahl; i++) {
      const vorher = page.url();
      await naechsterTag(page);
      await page.waitForURL((u) => u.toString() !== vorher);
    }
  }

  test("Klick auf eine freie Stunde öffnet ein Fenster, Escape schließt es", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await tageWeiter(page, 2);

    const freieZelle = freieStunde(page, "Platz 1", "11:00");
    await expect(freieZelle).toBeVisible();
    await waehleUndBuche(page, freieZelle);

    const fenster = page.locator("dialog.fenster");
    await expect(fenster).toBeVisible();
    // Das native <dialog> bringt Escape mit - genau deshalb wird es benutzt.
    await page.keyboard.press("Escape");
    await expect(fenster).toHaveCount(0);
  });

  test("Die Dauer der gewählten Spielart entscheidet, ob die halbe Stunde noch passt", async ({ page }) => {
    // Auf Platz 8 beginnt um 12 Uhr die feste fremde Buchung.
    const admin = await alsKonto(NUTZER.admin);
    const kurz = {
      p_schluessel: "e2e_kurz", p_name: "Kurze Runde", p_sorte: "buchung" as const, p_dauer_minuten: 30,
      p_min_spieler: 1, p_max_spieler: 2, p_mitspieler_pflicht: false, p_zaehlt_kontingent: true, p_position: 99,
    };
    const { error } = await admin.rpc("belegungsart_speichern", kurz);
    expect(error).toBeNull();
    try {
      await anmelden(page, NUTZER.mitglied);
      const f = await oeffneFreieStunde(page, tagIn(FREMDE_BUCHUNG.inTagen), FREMDE_BUCHUNG.platz, "11:00");
      const halb = f.getByRole("radio", { name: "11:30" });
      await expect(halb).toBeDisabled();
      await f.getByRole("radio", { name: "Kurze Runde" }).check();
      await expect(halb).toBeEnabled();
      await halb.check();
      await expect(f.locator(".fenster-kopf h2")).toContainText("11:30 – 12:00");
      await f.getByRole("radio", { name: "Einzel" }).check();
      await expect(halb).toBeDisabled();
      await expect(f).toContainText("Diese Zeit ist nicht mehr frei");
    } finally {
      const { error } = await admin.rpc("belegungsart_speichern", { ...kurz, p_aktiv: false });
      expect(error).toBeNull();
    }
  });

  test("im Fenster :30 wählen, Mitspieler tippen, buchen und wieder stornieren", async ({
    page,
  }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(3), "Platz 1", "11:00");

    // Beginn zur halben Stunde
    await fenster.getByRole("radio", { name: "11:30" }).check();

    // Mitspieler durch Tippen finden statt aus 300 Namen zu scrollen
    await mitspielerWaehlen(fenster, MITSPIELER.bernd);
    await expect(fenster.locator(".spieler-kreise .gewaehlt")).toHaveCount(1);

    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    await storniere(page, "Platz 1", "11:30");
  });

  test("Mitspieler einer eigenen Buchung austauschen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(4), "Platz 1", "11:00");
    await mitspielerWaehlen(fenster, MITSPIELER.bernd);
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    const verwalten = await oeffneBuchung(page, "Platz 1", "11:00");
    // Bernd entfernen. Beim Einzel ist genau ein Mitspieler erlaubt, deshalb
    // muss erst Platz gemacht werden. Die Spieler ändert man unter „Bearbeiten“.
    await verwalten.getByRole("button", { name: "Bearbeiten" }).click();
    await expect(verwalten.locator(".spieler-zeilen")).toContainText(MITSPIELER.bernd);
    await verwalten.getByRole("button", { name: `${MITSPIELER.bernd} entfernen` }).click();

    // Ein anderer Mitspieler als der eben entfernte - sonst aendert sich
    // nichts und der Speichern-Knopf bleibt zu Recht gesperrt.
    await mitspielerWaehlen(verwalten, MITSPIELER.clara);
    await verwalten.getByRole("button", { name: "Mitspieler speichern" }).click();

    await expect(page.locator(".hinweis.erfolg")).toContainText("aktualisiert", {
      timeout: 15_000,
    });

    // Aufraeumen, damit der naechste Lauf denselben Slot wieder frei findet
    await storniere(page, "Platz 1", "11:00");
  });

  test("Mitspielerpflicht wird durchgesetzt", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, tagIn(1), "Platz 1", "11:00");

    // Ohne Mitspieler ist der Buchen-Knopf gesperrt; die Datenbank wuerde es
    // ebenfalls ablehnen, aber der Benutzer soll es vorher sehen.
    await expect(fenster.getByRole("button", { name: /buchen/i })).toBeDisabled();
  });

  test("das Raster zeigt Stunden von 08 bis 20 Uhr", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");

    const zeiten = page.locator(".raster-zeiten .stunde");
    await expect(zeiten).toHaveCount(13);
    await expect(zeiten.first()).toHaveText("08");
    await expect(zeiten.last()).toHaveText("20");
  });

  /**
   * Zwei Defekte auf einmal, weil sie dieselbe Stelle betreffen:
   *
   * 1. Pro Zelle wurde nur die erste Belegung gezeichnet. Zwei Buchungen, die
   *    dieselbe Anzeigestunde beruehren (08:30-09:30 und 09:30-10:30), sahen
   *    aus wie eine - die zweite fehlte im Plan vollstaendig.
   * 2. War :00 belegt, liess sich :30 nicht mehr anklicken, obwohl der Platz
   *    zu der Zeit frei stand.
   *
   * Platz 2 ist an Tag +5 von 11 bis 15 Uhr frei: der Seed bucht dort nie.
   */
  test("angebrochene Stunden: Reststunde bleibt buchbar, beide Buchungen sichtbar", async ({
    page,
  }) => {
    await anmelden(page, NUTZER.mitglied);
    const platz = "Platz 2";
    const spalte = page.locator(`.plan-raster .spalte[aria-label="${platz}"]`);

    async function imFensterBuchen(uhrzeit: string) {
      const fenster = page.locator("dialog.fenster");
      await expect(fenster).toBeVisible();
      await fenster.getByRole("radio", { name: uhrzeit }).check();
      await mitspielerWaehlen(fenster, MITSPIELER.bernd);
      await fenster.getByRole("button", { name: /buchen/i }).click();
      await gebuchtFertig(page);
    }

    await oeffneFreieStunde(page, tagIn(5), platz, "11:00");
    await imFensterBuchen("11:30");

    // 12:00 ist jetzt angebrochen, 12:30 bleibt buchbar.
    await expect(freieStunde(page, platz, "12:00")).toHaveCount(0);
    await waehleUndBuche(page, freieStunde(page, platz, "12:30"));
    await imFensterBuchen("12:30");

    // Beide Buchungen stehen als eigene Blöcke im Raster, nicht nur die erste.
    await expect(spalte.locator(".beleg")).toHaveCount(2);
    await expect(spalte.locator(".beleg").first()).toContainText("11:30–12:30");
    await expect(spalte.locator(".beleg").last()).toContainText("12:30–13:30");

    // Aufraeumen, damit der naechste Lauf denselben Platz wieder frei findet.
    await storniere(page, platz, "11:30");
    await storniere(page, platz, "12:30");
  });

  test("ein Training über 18:30–20:00 belegt 18 und 19 Uhr", async ({ page }) => {
    // Eine Belegung, die nicht auf der vollen Stunde beginnt, darf nicht
    // zwischen die Stunden fallen - sonst sähe der 18-Uhr-Platz frei aus,
    // obwohl er es nicht ist. Im Raster steht sie als ein Block über die ganze
    // Dauer, und keine Startzeit, die in sie hineinreicht, ist buchbar.
    await anmelden(page, NUTZER.mitglied);

    const heute = new Date();
    let gefunden = false;

    for (let tag = 0; tag < 14 && !gefunden; tag++) {
      const d = new Date(heute);
      d.setDate(d.getDate() + tag);
      await page.goto(`/plan?tag=${d.toISOString().slice(0, 10)}`);

      const training = page.locator(".plan-raster .beleg", { hasText: "18:30–20:00" }).first();
      if ((await training.count()) === 0) continue;
      gefunden = true;

      // Serientermine sind Training: schraffiert, nicht als Sperrung.
      await expect(training).toHaveClass(/serie/);

      const spalte = training.locator("xpath=ancestor::div[contains(@class,'spalte')]");
      const platz = (await spalte.getAttribute("aria-label")) ?? "";
      for (const uhr of ["18:00", "18:30", "19:00", "19:30"]) {
        await expect(
          spalte.getByRole("button", { name: `${platz} um ${uhr} wählen` }),
          `${uhr} dürfte auf ${platz} nicht buchbar sein`,
        ).toHaveCount(0);
      }
    }

    expect(gefunden, "In den nächsten 14 Tagen liegt kein Training über 18:30").toBe(true);
  });
});

test.describe("Getränke", () => {
  test("Mitglied bucht ein Getränk und nimmt es zurück", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    // Die alte Adresse aus Lesezeichen fuehrt in den Bereich Verein.
    await page.goto("/getraenke");
    await expect(page).toHaveURL(/\/verein\/getraenke$/);

    // Je Kategorie eine Gruppe, darüber „Dein Monat“ (TCM-42)
    await expect(page.getByRole("region", { name: /^Dein Monat/ })).toBeVisible();

    const vorher = await page.locator(".zuletzt li").count();
    // Sammeln und auf einmal eintragen
    await page.getByRole("button", { name: /eins mehr/ }).first().click();
    await page.getByRole("button", { name: "Eintragen" }).click();

    await expect(page.locator(".hinweis.erfolg")).toContainText("Eingetragen", { timeout: 15_000 });
    await expect(page.locator(".zuletzt li")).toHaveCount(vorher + 1);
    // U16: die Meldung ist im Bild, die neue Zeile hervorgehoben
    await expect(page.locator(".toast-ort .hinweis.erfolg")).toBeInViewport();
    await expect(page.locator(".zuletzt li.markiert")).toHaveCount(1);

    // Innerhalb des Zeitfensters muss die Ruecknahme moeglich sein
    await page.locator(".zuletzt li").first().getByRole("button", { name: "Zurücknehmen" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("Zurückgenommen", {
      timeout: 15_000,
    });
  });
});

test.describe("Berechtigungen", () => {
  test("Platzwart erreicht die Belegung auch aus einer gesperrten Verwaltungsseite", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.platzwart);
    await page.goto("/admin");
    await expect(page).toHaveURL(/\/admin\/plaetze$/);
    await expect(page.locator("h1")).toHaveText("Belegung");
    await page.goto("/admin/finanzen");
    await expect(page.locator(".hinweis.fehler")).toContainText(/vorbehalten/);
    await page.getByRole("link", { name: "Verwaltung", exact: true }).click();
    await expect(page.locator("h1")).toHaveText("Belegung");
  });

  test("normales Mitglied sieht keine Verwaltungspunkte", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const nav = page.getByRole("navigation", { name: "Hauptmenü" }).first();
    // Seit dem Umbau steht dort ein Eintrag statt fünf.
    await expect(nav.getByRole("link", { name: "Verwaltung" })).toHaveCount(0);
  });

  test("wer kein Mitglied ist, sieht auf Start, Plätzen und im Verein den Weg zum Antrag", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    for (const [pfad, text] of [
      ["/", "Plätze buchen und Getränke eintragen können nur Mitglieder."],
      ["/plan", "Plätze buchen können nur Mitglieder."],
      ["/plan/spiele", "Plätze buchen können nur Mitglieder."],
      ["/verein/getraenke", "Getränke über die App gibt es für Mitglieder."],
      ["/verein/veranstaltungen", "Veranstaltungen ansehen können nur Mitglieder."],
      ["/verein/veranstaltungen/00000000-0000-4000-a000-000000000000", "Veranstaltungen ansehen können nur Mitglieder."],
      ["/verein/arbeitsdienst", "Zum Arbeitsdienst anmelden können sich nur Mitglieder."],
    ] as const) {
      await page.goto(pfad);
      // Dass etwas Mitgliedern vorbehalten ist, ist kein Ladefehler.
      await expect(page.locator(".fehlerzustand")).toHaveCount(0);
      const leer = page.locator(".leerzustand").filter({ hasText: text });
      await expect(leer).toBeVisible();
      await expect(leer.getByRole("link", { name: "Mitglied werden" })).toHaveAttribute("href", "/antrag");
    }
    // Termine anderer Personen (Kai bucht im Seed) stehen nicht auf der Startseite.
    await page.goto("/");
    await expect(page.locator(".home-spalten")).not.toContainText("Kai");
  });

  for (const pfad of [
    "/admin",
    "/admin/mitglieder",
    "/admin/finanzen",
    "/admin/plaetze",
    "/admin/getraenke",
    "/admin/einstellungen/allgemein",
    "/admin/einstellungen/mitgliederfelder",
    "/admin/einstellungen/lastschrift",
    "/admin/arbeitsdienst",
  ]) {
    test(`normales Mitglied kommt nicht an ${pfad}`, async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto(pfad);
      await expect(page.locator(".hinweis.fehler")).toContainText(/vorbehalten/);
      await expect(page.getByRole("link", { name: "Zum Start" })).toHaveAttribute("href", "/");
    });
  }

  test("Admin sieht die Mitgliederliste", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");
    await expect(page.getByRole("heading", { name: "Mitglieder" })).toBeVisible();
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"] li').first()).toBeVisible();
  });

  test("Admin sieht die Jahresbeiträge mit Mandatslage", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen?abschnitt=beitraege");
    await expect(page.getByRole("heading", { name: /Beitragslauf/ }).first()).toBeVisible();
    // Die Mandatslage steht als Kachel: Personen ohne Mandat, deren Beiträge warten.
    // (Die Gläubigerdaten setzt der Seed, ein Hinweis darauf erscheint deshalb nicht.)
    await expect(page.getByText("Ohne Mandat", { exact: true })).toBeVisible();
  });

  test("Admin kann Serien anlegen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze?ansicht=serien");
    await expect(page.getByRole("navigation", { name: "Serien filtern" }).getByRole("link", { name: /^Laufend/ })).toBeVisible();
    // Das Formular steht im Blatt hinter dem Kopfknopf.
    await page.getByRole("link", { name: "Neue Serie" }).click();
    // Die Vorschau rechnet beim Tippen mit; angelegt wird über den Knopf darunter.
    const blatt = page.getByRole("complementary", { name: "Neue Serie" });
    // Eine Woche später: Abends ist die vorbelegte Uhrzeit für heute schon vorbei.
    await blatt.getByLabel("Bis einschließlich").fill(tagIn(7));
    await blatt.getByLabel("Ab").fill(tagIn(7));
    await expect(blatt.getByRole("status").first()).toContainText("Das ist 1 Termin.");
    await expect(blatt.getByRole("button", { name: "1 Termin anlegen" })).toBeVisible();
  });

  // Die fremde Buchung legt das globalSetup an (Bernd Block mit Clara Cross, testbestand-zuruecksetzen.ts).
  test("Admin kann jede fremde Buchung öffnen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/plan?tag=${tagIn(FREMDE_BUCHUNG.inTagen)}`);

    const fenster = await oeffneBuchung(page, FREMDE_BUCHUNG.platz, FREMDE_BUCHUNG.zeit);
    await expect(fenster).toContainText("mit Platzrechten");
    await page.keyboard.press("Escape");
  });

  test("normales Mitglied kann eine fremde Buchung nicht öffnen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto(`/plan?tag=${tagIn(FREMDE_BUCHUNG.inTagen)}`);
    // Die Buchung steht im Plan ...
    await expect(
      page.locator(`.plan-raster .spalte[aria-label="${FREMDE_BUCHUNG.platz}"] .beleg`).first(),
    ).toBeVisible();
    // ... aber fremde Belegungen sind <span>, keine Schaltflaeche - es gibt nichts zu klicken.
    await expect(page.locator(".plan-raster button.beleg.belegt")).toHaveCount(0);
  });
});

test.describe("Admin-Dashboard", () => {
  test("Einstellung ändern, neu laden, Wert steht", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Die Buchungsregeln stehen in den Einstellungen unter „Buchen & Plätze“.
    await page.goto("/admin/einstellungen/buchen");

    const feld = page.getByRole("spinbutton", { name: "Buchungsvorlauf in Tagen" });
    await expect(feld).toBeVisible();
    const alt = await feld.inputValue();
    const neu = alt === "7" ? "8" : "7";

    const speichern = page.getByRole("form", { name: "Regeln fürs Buchen" }).getByRole("button", { name: "Speichern" });
    await feld.fill(neu);
    await speichern.click();
    await erwarteKapsel(speichern);

    await page.reload();
    await expect(page.getByRole("spinbutton", { name: "Buchungsvorlauf in Tagen" })).toHaveValue(neu);

    // Wieder zuruecksetzen, damit der naechste Lauf denselben Ausgangspunkt hat
    await page.getByRole("spinbutton", { name: "Buchungsvorlauf in Tagen" }).fill(alt);
    await speichern.click();
    await erwarteKapsel(speichern);
  });

  test("das Kontingent erklärt, dass 0 unbegrenzt bedeutet", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/buchen");
    await expect(page.getByRole("form", { name: "Regeln fürs Buchen" })).toContainText("0 heißt unbegrenzt");
  });
});

test.describe("Kiosk", () => {
  test("Kiosk-Gerät landet an der Theke und sieht die Namensliste", async ({ page }) => {
    await anmelden(page, NUTZER.kiosk);
    await expect(page).toHaveURL(/\/kiosk/);
    await expect(page.getByRole("heading", { name: /Theke/, level: 1 })).toBeVisible();

    // Namensauswahl vorhanden: die Suche liefert Trefferzeilen
    await page.getByPlaceholder("Name eingeben…").fill("a");
    await expect(page.locator(".kiosk-treffer button").first()).toBeVisible();

    // Aber keine Mitgliederverwaltung: das Thekengerät darf nur an die Theke,
    // die Middleware schickt es dorthin zurück (17-web-grundlage.md, Abschnitt 4).
    await page.goto("/admin/mitglieder");
    await expect(page).toHaveURL(/\/kiosk/);
  });

  test("Kiosk bucht ein Getränk auf ein Mitglied", async ({ page }) => {
    await anmelden(page, NUTZER.kiosk);
    await page.goto("/kiosk");

    // Ein festes Mitglied statt des ersten Treffers zu "a".
    await page.getByPlaceholder("Name eingeben…").fill("Aufschlag");
    await page.locator(".kiosk-treffer button").filter({ hasText: "Anna" }).click();

    // Tippen zählt eins dazu, eingetragen wird erst über den gelben Knopf
    await page.locator(".kiosk-kacheln .kachel-knopf").first().click();
    await page.getByRole("button", { name: /^Für .+ eintragen$/ }).click();

    await expect(page.locator(".hinweis.erfolg")).toContainText("Eingetragen", {
      timeout: 15_000,
    });
  });
});

/**
 * Meine Buchungen und die Glocke.
 *
 * Das Zusammenspiel laesst sich nur ueber zwei Konten pruefen: der eine traegt
 * ein, der andere muss es erfahren. Der Admin uebernimmt hier die Rolle des
 * Buchers, weil er als einziger neben dem Mitglied ein bekanntes Konto hat.
 */
test.describe("Meine Buchungen und Benachrichtigungen", () => {
  test("eingetragen werden, benachrichtigt werden, austragen storniert die Buchung", async ({
    page,
  }) => {
    // 1. Wie heisst das Testmitglied? Der Name steht im Konto oben.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto");
    const name = ((await page.getByRole("region", { name: "Profil" }).getByRole("heading", { level: 2 }).textContent()) ?? "").trim();
    expect(name.length, "Der Name des Testmitglieds ist nicht lesbar").toBeGreaterThan(2);
    // Voller Name, nicht nur der Nachname: "Bauer" gibt es im Testbestand
    // mehrfach, und der erste Treffer waere die falsche Person.
    const [vorname, ...rest] = name.split(" ");
    const alsListenzeile = `${vorname} ${rest.join(" ")}`;

    // 2. Der Admin bucht und traegt das Mitglied als Mitspieler ein.
    await anmelden(page, NUTZER.admin);
    const tag = tagIn(6);
    const listendatum = alsListendatum(tag);
    const fenster = await oeffneFreieStunde(page, tag, "Platz 3", "11:00");
    await (await suchfeld(fenster)).fill(name);
    const treffer = fenster
      .locator(".trefferliste li button")
      .filter({ hasText: alsListenzeile })
      .first();
    await expect(treffer).toBeVisible();
    await treffer.click();
    await expect(fenster.getByRole("button", { name: `${name} entfernen` })).toBeVisible();

    const platz = "Platz 3";
    const startzeit = "11:00";
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    // 3. Das Mitglied sieht die Glocke und findet die Buchung bei sich.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan/meine");

    const glocke = page.locator(".seitenkopf button.glocke");
    await expect(glocke.locator(".glocke-zahl")).toBeVisible();
    await expect(glocke).toHaveAttribute("data-zahl"); // daran hängt ihre Trefferfläche (bewegung.css)
    await glocke.click();

    const nachrichten = page.locator("dialog.fenster .nachrichtenliste li");
    await expect(nachrichten.first()).toContainText("Du bist als Mitspieler eingetragen", {
      timeout: 15_000,
    });
    await expect(nachrichten.first()).toHaveClass(/neu/);
    await page.getByRole("button", { name: "Markierungen ausblenden" }).click();
    await expect(nachrichten.first()).not.toHaveClass(/neu/);
    await page.getByRole("button", { name: "Markierungen zeigen" }).click();
    await expect(nachrichten.first()).toHaveClass(/neu/);
    await expect(glocke.locator(".glocke-zahl")).toHaveCount(0);
    await expect(glocke).not.toHaveAttribute("data-zahl");
    await page.keyboard.press("Escape");

    // Als Mitspieler steht dort Austragen, nicht Stornieren.
    const termin = page
      .locator("section.meine .termin")
      .filter({ hasText: platz })
      .filter({ hasText: startzeit })
      .filter({ hasText: listendatum })
      .first();
    await expect(termin).toBeVisible();
    await expect(termin.getByRole("button", { name: "Austragen" })).toBeVisible();

    // 4. Ein alter Link zum inzwischen eigenen Termin löst keinen Fehlalarm aus.
    const mitglied = await alsKonto(NUTZER.mitglied);
    const { data: termine, error } = await mitglied.rpc("meine_buchungen", {});
    expect(error).toBeNull();
    const id = termine?.find((t) => t.platz_name === platz && t.beginn.startsWith(tag))?.belegung_id;
    expect(id).toBeTruthy();
    await page.goto(`/plan/spiele?spiel=${id}`);
    await expect(termin).toBeVisible();
    await expect(page).toHaveURL(/\/plan\/spiele$/);
    await expect(page.getByText("Dieses Spiel ist nicht mehr offen.")).toHaveCount(0);
    await expect(page.locator(".seitenkopf .glocke-zahl")).toHaveCount(0);

    // 5. Das Mitglied traegt sich aus. Das storniert die ganze Buchung, und
    //    die Nachfrage sagt das vorher. Raeumt zugleich auf.
    const meiner = page
      .locator("section.meine .termin")
      .filter({ hasText: platz })
      .filter({ hasText: startzeit })
      .filter({ hasText: listendatum })
      .first();
    await meiner.getByRole("button", { name: "Austragen" }).click();
    const nachfrage = meiner.getByRole("dialog", { name: "Austragen" });
    await expect(nachfrage).toContainText("ganze Buchung storniert");
    await expect(nachfrage).toContainText("Alle Beteiligten werden");
    await nachfrage.getByRole("button", { name: "Austragen und stornieren" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("storniert", { timeout: 15_000 });
    await expect(meiner).toHaveCount(0);

    // 6. Der Bucher erfaehrt, wer sich ausgetragen hat und dass storniert ist.
    await anmelden(page, NUTZER.admin);
    await page.goto("/plan/meine");
    const [jahr, monat, tagImMonat] = tag.split("-");
    const austragen = `${name} hat sich ausgetragen. Die Buchung am ${tagImMonat}.${monat}.${jahr} um ${startzeit} Uhr auf ${platz} ist storniert.`;
    await page.locator(".seitenkopf button.glocke").click();
    await expect(
      page.locator("dialog.fenster .nachrichtenliste li").filter({ hasText: austragen }).first(),
    ).toBeVisible({ timeout: 15_000 });
    await page.keyboard.press("Escape");
    await expect(
      page
        .locator("section.meine .termin")
        .filter({ hasText: platz })
        .filter({ hasText: startzeit })
        .filter({ hasText: listendatum }),
    ).toHaveCount(0);
  });
});

/**
 * Mitspieler gesucht und der Gast-Knopf.
 *
 * Beides zusammen in einem Test, weil beides an derselben Buchung haengt: der
 * Admin schreibt eine Buchung mit Gast aus, das Mitglied tritt bei, der
 * Admin erfährt es und storniert.
 */
test.describe("Offene Spiele und Gäste", () => {
  test("ausschreiben, beitreten, mit Gast, stornieren", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Sechs Tage, nicht sieben: der Vorlauf betraegt 7 x 24 Stunden ab jetzt,
    // und eine Buchung am Vormittag des siebten Tages liegt je nach Uhrzeit
    // dahinter.
    const tag = tagIn(6);
    const listendatum = alsListendatum(tag);
    const platz = "Platz 4";
    const startzeit = "11:00";
    const fenster = await oeffneFreieStunde(page, tag, platz, startzeit);

    // Doppel: vier Plätze, damit nach Bucher, Gast und Beitretendem noch Luft
    // bleibt und die Buchung ausgeschrieben werden kann.
    await fenster.getByRole("radio", { name: "Doppel" }).check();
    await fenster.getByRole("button", { name: /Gast mitbringen/ }).click();
    await expect(fenster.locator(".spieler-kreise .avatar.gast")).toHaveCount(1);
    await expect(fenster.locator(".gasthinweis")).toContainText("10,00 €");

    await fenster.getByLabel("Mitspieler gesucht").check();
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    // Der Plan markiert die Buchung als offen. Fuer den Bucher bleibt sie
    // "Deine Buchung" (gelb) und traegt die Marke "sucht 1".
    await expect(page.locator(".plan-raster .beleg.eigen .sucht-marke").first()).toBeVisible();

    // Die Gastgebühr entsteht erst mit Spielbeginn (Lauf
    // gastgebuehren_erzeugen); vorher steht nichts in der Abrechnung, und ein
    // Storno davor lässt gar keine entstehen. pgTAP prüft den Lauf.

    // Ein anderes Mitglied findet das offene Spiel und trägt sich ein.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan/offen");
    const spiel = page
      .locator("section.offen .termin")
      .filter({ hasText: platz })
      .filter({ hasText: startzeit })
      .filter({ hasText: listendatum })
      .first();
    await expect(spiel).toBeVisible();
    // Die Kopfzeile nennt, wer sucht (O22) - nicht "Du", das ist ein anderes Mitglied
    await expect(spiel.locator("strong")).toHaveText(/^(?!Du ).+ sucht (einen|\d+) Mitspieler$/);
    await spiel.getByRole("button", { name: "Mitspielen" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("eingetragen", { timeout: 15_000 });

    // Der Bucher wird benachrichtigt und storniert; die Gebühr wird erlassen.
    await anmelden(page, NUTZER.admin);
    await page.goto("/plan/meine");
    await expect(page.locator(".seitenkopf .glocke-zahl")).toBeVisible();

    const eigener = page
      .locator("section.meine .termin")
      .filter({ hasText: platz })
      .filter({ hasText: startzeit })
      .filter({ hasText: listendatum })
      .first();
    await eigener.getByRole("button", { name: "Stornieren" }).click();
    await eigener.getByRole("button", { name: "Wirklich stornieren" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("storniert", { timeout: 15_000 });
  });
});

/**
 * Platzverwaltung.
 *
 * Der Kern ist die zweistufige Sperrung: erst zählen, dann fragen, dann
 * verdrängen. Eine Sperrung, die zehn Buchungen wortlos wegräumt, wäre die
 * Art von Funktion, die man nach dem ersten Einsatz wieder ausbaut.
 */
test.describe("Plätze und Sperrungen", () => {
  test("normales Mitglied kommt nicht an die Platzverwaltung", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/admin/plaetze");
    await expect(page.locator(".hinweis.fehler")).toBeVisible();
  });

  test("Platz anlegen, umbenennen, stilllegen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Die Plätze stehen in den Einstellungen unter „Buchen & Plätze“.
    await page.goto("/admin/einstellungen/buchen");

    const name = `ZZPlatz${Date.now().toString().slice(-6)}`;
    const abschnitt = page.getByRole("region", { name: "Plätze", exact: true });
    await abschnitt.getByRole("button", { name: "Platz", exact: true }).click();
    const anlegen = page.getByRole("dialog", { name: "Neuen Platz anlegen" });
    // exact, sonst trifft "Name" auch das Feld "Kurzname".
    await anlegen.getByLabel("Name", { exact: true }).fill(name);
    await anlegen.getByLabel("Kurzname").fill("ZZ");
    await anlegen.getByRole("button", { name: "Platz anlegen" }).click();
    await expect(anlegen).toHaveCount(0, { timeout: 15_000 });

    // Jeder Platz ist eine Zeile; der Schalter nimmt ihn aus dem Plan.
    const zeile = abschnitt.getByRole("list", { name: "Plätze" }).getByRole("listitem").filter({ hasText: name });
    const imPlan = zeile.getByRole("switch", { name: `${name} im Plan` });
    await expect(imPlan).toBeChecked();

    await imPlan.click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("stillgelegt", { timeout: 15_000 });
    // Stillgelegte Plätze stehen zugeklappt unter der Liste.
    await abschnitt.locator("details.still-plaetze summary").click();
    await expect(
      abschnitt.getByRole("list", { name: "Stillgelegte Plätze" }).getByRole("switch", { name: `${name} im Plan` }),
    ).not.toBeChecked();
  });

  test("Sperrung fragt vor dem Verdrängen und blockiert danach den Slot", async ({ page }) => {
    // Erst eine Buchung anlegen, die im Weg liegt.
    await anmelden(page, NUTZER.mitglied);
    const tag = tagIn(4);
    const fenster = await oeffneFreieStunde(page, tag, "Platz 5", "11:00");
    await mitspielerWaehlen(fenster, MITSPIELER.clara);
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    // Jetzt den ganzen Tag auf allen Plätzen sperren.
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze");

    // Das Sperrformular steht im Fenster hinter dem Kopfknopf.
    await page.getByRole("button", { name: "Plätze sperren" }).click();
    const sperren = page.locator("dialog.fenster section", { hasText: "Plätze sperren" }).first();
    await sperren.getByRole("button", { name: "Alle" }).click();
    await sperren.getByLabel("Tag").fill(tag);
    await sperren.getByLabel("Kategorie").selectOption("platzpflege");
    await sperren.getByLabel("Grund").fill("ZZTest Platzpflege");
    await sperren.getByRole("button", { name: "Sperren" }).click();

    // Ohne Bestätigung passiert nichts – der Knopf nennt die Zahl.
    const verdraengen = page.getByRole("button", { name: /verdrängen/ });
    await expect(verdraengen).toBeVisible({ timeout: 15_000 });
    await verdraengen.click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("gesperrt", { timeout: 15_000 });

    // Der Tag ist im Plan durchgehend blockiert.
    await page.goto(`/plan?tag=${tag}`);
    await expect(page.locator(".plan-raster button.frei-slot")).toHaveCount(0);
    await expect(page.locator(".plan-raster .beleg.gesperrt").first()).toContainText("ZZTest Platzpflege");

    // Aufräumen: sonst bleibt der Tag für jeden weiteren Lauf gesperrt, und die
    // Tests davor würden sich still selbst überspringen. Nebenbei belegt das,
    // dass ein Admin eine Blockung auch wieder aufheben kann.
    const blockungen = page.locator(".plan-raster button.beleg.gesperrt");
    for (let runde = 0; runde < 20; runde++) {
      const vorher = await blockungen.count();
      if (vorher === 0) break;
      await blockungen.first().click();
      const fenster = page.locator("dialog.fenster");
      if (runde === 0) {
        await expect(fenster.locator(".blatt-art")).toContainText("Platzpflege");
        await expect(fenster.locator(".vereinsbild img")).toBeVisible();
      }
      // Bei einer Blockung heißt der Knopf „Sperrung aufheben“ – dort sitzt
      // niemand, dessen Buchung storniert würde.
      await fenster.getByRole("button", { name: "Sperrung aufheben" }).click();
      await fenster.getByRole("button", { name: "Wirklich aufheben" }).click();
      // Auf den neu gerenderten Plan warten statt auf die Erfolgsmeldung: die
      // steht schon da, während die Tabelle noch die alte ist, und der nächste
      // Klick ginge dann ins Leere.
      await expect.poll(() => blockungen.count(), { timeout: 15_000 }).toBeLessThan(vorher);
    }
    await expect(blockungen).toHaveCount(0);
  });
});

/**
 * Realtime.
 *
 * Zwei getrennte Browsersitzungen, sonst ist es kein Beweis: die eine bucht,
 * die andere muss es ohne Neuladen erfahren. Der Test greift bewusst nicht in
 * die Datenbank – er prüft den Weg, den die Mitglieder auch gehen.
 */
test.describe("Der Plan aktualisiert sich von selbst", () => {
  test("was der eine bucht, sieht der andere ohne Neuladen", async ({ browser }) => {
    const zuschauer = await browser.newContext();
    const bucher = await browser.newContext();
    const seiteA = await zuschauer.newPage();
    const seiteB = await bucher.newPage();

    try {
      await anmelden(seiteA, NUTZER.mitglied);
      await anmelden(seiteB, NUTZER.admin);

      // Beide auf denselben Tag, der Bucher auf seinen festen Termin.
      const tag = tagIn(3);
      await seiteA.goto(`/plan?tag=${tag}`);
      await expect(seiteA.locator(".plan-raster .raster")).toBeVisible();

      const belegtVorher = await seiteA.locator(".plan-raster .beleg").count();

      const fenster = await oeffneFreieStunde(seiteB, tag, "Platz 6", "11:00");
      await mitspielerWaehlen(fenster, MITSPIELER.clara);
      await fenster.getByRole("button", { name: /buchen/i }).click();
      await gebuchtFertig(seiteB);

      // Ohne jede Interaktion auf Seite A: der Hinweis erscheint und der Plan
      // zeigt eine Belegung mehr.
      await expect(seiteA.getByText("Der Plan wurde aktualisiert.")).toBeVisible({
        timeout: 20_000,
      });
      await expect(seiteA.locator(".plan-raster .beleg")).toHaveCount(belegtVorher + 1, {
        timeout: 20_000,
      });

      // Aufräumen
      await storniere(seiteB, "Platz 6", "11:00");
    } finally {
      await zuschauer.close();
      await bucher.close();
    }
  });
});

/**
 * Was in Stufe D liegen geblieben war.
 *
 * Drei Dinge, die der Vorstand im Alltag braucht: einen Grund beim Stornieren
 * einer fremden Buchung, das Sperren einer einzelnen Stunde ohne Umweg über
 * das Verwaltungsmenü, und das Ändern einer Serie statt Beenden-und-neu.
 */
test.describe("Serien ändern, sperren, Gründe nennen", () => {
  test("Admin storniert fremd mit Grund, das Mitglied liest ihn in der Glocke", async ({
    page,
  }) => {
    // Das Mitglied bucht.
    await anmelden(page, NUTZER.mitglied);
    const tag = tagIn(2);
    const fenster = await oeffneFreieStunde(page, tag, "Platz 2", "11:00");
    await mitspielerWaehlen(fenster, MITSPIELER.clara);
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);

    // Der Admin storniert sie mit Grund.
    await anmelden(page, NUTZER.admin);
    await page.goto(`/plan?tag=${tag}`);
    const verwalten = await oeffneBuchung(page, "Platz 2", "11:00");
    await verwalten.getByRole("button", { name: "Buchung stornieren" }).click();
    // Ohne Grund bleibt der Knopf gesperrt – bei einer fremden Buchung ist er Pflicht.
    await expect(verwalten.getByRole("button", { name: "Wirklich stornieren" })).toBeDisabled();
    await verwalten.getByLabel("Grund").fill("ZZTest Platz unbespielbar");
    await verwalten.getByRole("button", { name: "Wirklich stornieren" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("storniert", { timeout: 15_000 });

    // Das Mitglied findet den Grund in der Nachricht.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");
    await page.locator(".seitenkopf button.glocke").click();
    await expect(page.locator("dialog.fenster .nachrichtenliste li").first()).toContainText(
      "ZZTest Platz unbespielbar",
      { timeout: 15_000 },
    );
  });

  test("eine einzelne Stunde direkt aus dem Plan sperren", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const tag = tagIn(5);
    const fenster = await oeffneFreieStunde(page, tag, "Platz 7", "11:00");
    await fenster.getByRole("button", { name: "Stattdessen sperren" }).click();
    await fenster.getByLabel("Grund (freiwillig)").fill("ZZTest Regen");
    await fenster.getByRole("button", { name: "Sperren", exact: true }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("gesperrt", { timeout: 15_000 });

    const blockung = page.locator(".plan-raster .beleg.gesperrt", { hasText: "ZZTest Regen" }).first();
    await expect(blockung).toBeVisible();

    // Aufräumen – eine Sperrung ohne Serie heißt „Sperrung aufheben“.
    await page.goto(`/plan?tag=${tag}`);
    await page.locator(".plan-raster button.beleg.gesperrt", { hasText: "ZZTest Regen" }).first().click();
    const auf = page.locator("dialog.fenster");
    await auf.getByRole("button", { name: "Sperrung aufheben" }).click();
    await auf.getByRole("button", { name: "Wirklich aufheben" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("aufgehoben", { timeout: 15_000 });
  });

  test("Sperrung ohne Grund anlegen, bearbeiten und aufheben", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const tag = tagIn(6);
    const fenster = await oeffneFreieStunde(page, tag, "Platz 8", "11:00");

    // Sperren ohne Grund, nur mit Kategorie: im Block steht die Kategorie.
    await fenster.getByRole("button", { name: "Stattdessen sperren" }).click();
    await fenster.getByRole("radio", { name: "Verbandsspiel" }).check();
    await fenster.getByRole("button", { name: "Sperren", exact: true }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("gesperrt", { timeout: 15_000 });
    const blockung = page.locator(".plan-raster button.beleg.gesperrt", { hasText: "Verbandsspiel" }).first();
    await expect(blockung).toBeVisible();

    // Bearbeiten: andere Kategorie, ein Grund, eine halbe Stunde länger.
    await blockung.click();
    const blatt = page.locator("dialog.fenster");
    await blatt.getByRole("button", { name: "Bearbeiten" }).click();
    await blatt.getByRole("radio", { name: "Platzpflege" }).check();
    await blatt.getByLabel("Grund (freiwillig)").fill("ZZTest Nässe");
    const bis = blatt.getByLabel("Bis");
    const [h, m] = (await bis.inputValue()).split(":").map(Number);
    const neu = h! * 60 + m! + 30;
    await bis.fill(`${String(Math.floor(neu / 60)).padStart(2, "0")}:${String(neu % 60).padStart(2, "0")}`);
    await blatt.getByRole("button", { name: "Änderungen speichern" }).click();

    // Bis 12:30 ist Platz 8 frei, es muss also nichts verdrängt werden.
    await expect(page.locator(".hinweis.erfolg")).toContainText("Sperrung geändert", { timeout: 15_000 });

    // Oben die Kategorie, darunter der Grund.
    await page.goto(`/plan?tag=${tag}`);
    const geaendert = page.locator(".plan-raster button.beleg.gesperrt", { hasText: "ZZTest Nässe" }).first();
    await expect(geaendert.locator(".wer")).toContainText("Platzpflege");
    await expect(geaendert.locator(".mit")).toContainText("ZZTest Nässe");

    // Aufräumen und dabei das Aufheben prüfen.
    await geaendert.click();
    const auf = page.locator("dialog.fenster");
    await auf.getByRole("button", { name: "Sperrung aufheben" }).click();
    await auf.getByRole("button", { name: "Wirklich aufheben" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("aufgehoben", { timeout: 15_000 });
    await expect(page.locator(".plan-raster .beleg.gesperrt", { hasText: "ZZTest Nässe" })).toHaveCount(0);
  });

  test("Serie bearbeiten statt beenden und neu anlegen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze?ansicht=serien");

    // Die Serien stehen als Tabelle; je Zeile ein Knopf „… bearbeiten“.
    const serien = page.getByRole("table", { name: "Serien" });
    // Das Jugendtraining aus dem Seed; das globalSetup stellt seinen Titel her.
    const zeile = serien.getByRole("row").filter({ hasText: "Jugendtraining" }).first();
    await expect(zeile).toBeVisible();
    const vorher = ((await zeile.locator("th b").first().textContent()) ?? "").trim();

    await zeile.getByRole("button", { name: /bearbeiten$/ }).click();

    const fenster = page.getByRole("dialog", { name: "Serie bearbeiten" });
    await expect(fenster).toBeVisible();
    const neu = `${vorher} ZZ`;
    await fenster.getByLabel("Titel").fill(neu);
    await fenster.getByRole("button", { name: "Änderung speichern" }).click();

    await expect(page.locator(".hinweis.erfolg")).toContainText("geändert", { timeout: 20_000 });
    await expect(serien.getByRole("row").filter({ hasText: neu })).toHaveCount(1);

    // Zurückbenennen, damit der nächste Lauf denselben Bestand vorfindet.
    await serien.getByRole("row").filter({ hasText: neu }).getByRole("button", { name: /bearbeiten$/ }).click();
    const nochmal = page.getByRole("dialog", { name: "Serie bearbeiten" });
    await nochmal.getByLabel("Titel").fill(vorher);
    await nochmal.getByRole("button", { name: "Änderung speichern" }).click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("geändert", { timeout: 20_000 });
  });
});

/**
 * Der Vorstandsbereich.
 *
 * Vorher standen fünf Verwaltungspunkte nebeneinander im Menü und
 * Zusammengehörendes lag an verschiedenen Orten — die Buchungsregeln in einer
 * allgemeinen Einstellungsliste, die Buchungsarten bei den Plätzen. Dieser Test
 * prüft, dass jetzt ein Punkt ins Reiterband führt und die Regeln bei ihrer
 * Sache stehen.
 */
test.describe("Verwaltung", () => {
  test("die Seitenleiste führt in fünf Bereiche, Einstellungen unten", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");

    // Board „TCM Web – neues Design“, Verwaltung: fünf Bereiche, im aktiven
    // die Unterpunkte; die Einstellungen stehen unten für sich.
    const nav = page.getByRole("navigation", { name: "Verwaltungsmenü" });
    for (const name of ["Eingang", "Mitglieder", "Plätze", "Veranstaltungen", "Finanzen"]) {
      await expect(nav.getByRole("link", { name: new RegExp(`^${name}`) })).toBeVisible();
    }
    await expect(nav.getByRole("link", { name: "Arbeitsdienst" })).toBeVisible();
    await expect(page.getByRole("navigation", { name: "Einstellungen" }).getByRole("link", { name: "Einstellungen" })).toBeVisible();
    await nav.getByRole("link", { name: /^Eingang/ }).click();
    await page.waitForURL(/\/admin$/);
  });

  test("die Buchungsregeln stehen in den Einstellungen bei den Plätzen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/plaetze");

    // Belegung mit Sperren und dem Weg zu den Serien im Kopf
    await expect(page.getByRole("button", { name: "Plätze sperren" })).toBeVisible();
    await expect(page.locator(".verwaltung-kopf").getByRole("link", { name: "Serien" })).toBeVisible();

    // Plätze, Buchungsarten und Regeln stehen in den Einstellungen
    await page.goto("/admin/einstellungen/buchen");
    await expect(page.getByRole("heading", { name: "Buchungsarten" })).toBeVisible();
    await expect(page.getByRole("form", { name: "Regeln fürs Buchen" })).toBeVisible();
    // Deutsche Namen statt Schlüssel (U12)
    await expect(page.getByLabel("Öffnungszeit", { exact: true })).toBeVisible();
    await expect(page.getByLabel("Gastgebühr (€)")).toBeVisible();
    await expect(page.getByText("booking.opening_time")).toHaveCount(0);
  });

  test("die Lastschrift steht in den Einstellungen, der Beitragslauf mit Jahresschalter in den Finanzen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    await expect(page.getByRole("heading", { name: "Lastschrift & Bank", level: 1 })).toBeVisible();
    // Die Bezeichnungen kommen aus der Tabelle einstellungen (W6).
    await expect(page.getByLabel("Gläubiger-Identifikationsnummer", { exact: true })).toBeVisible();
    await expect(page.getByLabel("Format der Bankdatei")).toBeVisible();
    await expect(page.getByText("sepa.glaeubiger_id")).toHaveCount(0);

    const jahr = new Date().getFullYear();
    await page.goto("/admin/finanzen?abschnitt=beitraege");
    await page.getByRole("link", { name: `‹ ${jahr - 1}` }).click();
    await expect(page.getByRole("heading", { name: `Beitragslauf ${jahr - 1}` })).toBeVisible();
  });

  test("die Finanzen führen über die Seitenleiste: Forderungen, Einzüge, Getränkemonate, Beitragslauf", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen");

    // Board Finanzen: die Unterpunkte stehen in der Seitenleiste.
    const menue = page.getByRole("navigation", { name: "Verwaltungsmenü" });
    for (const name of ["Forderungen", "Einzüge", "Getränkemonate", "Beitragslauf"]) {
      await expect(menue.getByRole("link", { name, exact: true })).toBeVisible();
    }
    await expect(page.getByRole("heading", { name: "Finanzen", level: 1 })).toBeVisible();
    await expect(page.getByRole("region", { name: "Nächster Einzug" })).toBeVisible();
    await expect(page.getByRole("region", { name: "Forderungen" })).toBeVisible();

    // Im Kopf: „Forderung anlegen“ öffnet das Formular für eine Forderung von Hand
    await page.locator(".verwaltung-kopf .aktionen").getByRole("button", { name: "Forderung anlegen" }).click();
    const fenster = page.locator("dialog.fenster");
    await expect(fenster.getByLabel("Betrag in Euro")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(fenster).toHaveCount(0);

    await menue.getByRole("link", { name: "Einzüge", exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/finanzen\?abschnitt=einzuege$/);
    await expect(page.getByRole("heading", { name: "Laufend" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "So läuft das Geld" })).toBeVisible();

    await menue.getByRole("link", { name: "Getränkemonate", exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/getraenke$/);
    await expect(page.getByRole("heading", { name: "Getränkemonate", level: 1 })).toBeVisible();

    // Beitragsarten und Lastschrift richtet man in den Einstellungen ein,
    // nicht mehr am Ende der Finanzen.
    await page.goto("/admin/finanzen?abschnitt=einzuege");
    await expect(page.locator('.liste-gruppe[aria-label="Einrichtung der Finanzen"]')).toHaveCount(0);
  });

  test("der nächste Einzug steht oben in den Finanzen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen");

    const karte = page.getByRole("region", { name: "Nächster Einzug" });
    await expect(karte).toContainText(/Nächster Einzug/);
    await expect(page.locator('.stand-karte[href$="stand=angekuendigt"] small')).toHaveText(/^\d+ Forderung(en)? insgesamt$/);
    // Im Testbestand steht ein Einzug im Entwurf an.
    const link = karte.getByRole("link", { name: "Einzug prüfen" });
    await expect(link).toBeVisible();
    const tag = await karte.locator("time").getAttribute("datetime");
    const datum = new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" })
      .format(new Date(`${tag}T12:00:00Z`));
    const [betrag, anzahl, stand] = (await karte.locator(".text > span").innerText()).split(" · ");
    await link.click();
    await expect(page.getByRole("heading", { name: `Einzug am ${datum}`, exact: true })).toBeVisible();
    await expect(page.locator(".ez-summe")).toHaveText(betrag!);
    await expect(page.locator(".ez-unter")).toContainText(`in ${anzahl},`);
    await expect(page.locator(".ez-kopf .statusmarke")).toHaveText(stand!);
  });

  test("der Beitragslauf eines künftigen Jahres sagt, wann die Beiträge entstehen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Seit dem Umbau entstehen die Beiträge von selbst im nächtlichen Lauf
    // (BeitragslaufKarte); für ein künftiges Jahr nennt die Karte den Stichtag
    // und die Vorschau, statt einen Knopf zum Erzeugen anzubieten.
    await page.goto("/admin/finanzen?abschnitt=beitraege&jahr=2029");

    await expect(page.getByRole("heading", { name: "Stand der Beiträge" })).toBeVisible();
    await expect(
      page.locator("section.karte", { hasText: "Stand der Beiträge" }),
    ).toContainText(/Die Beiträge für 2029 entstehen von selbst in der Nacht zum 01\.01\.2029\. Nach heutigem Stand sind das \d+ Forderungen/);
  });

  test("ein Einzug lässt keinen Abbuchungstag vor Ablauf der Frist zu", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen/einzuege/neu");
    await expect(page.getByRole("heading", { name: "Einzug vorbereiten" })).toBeVisible();

    // Das Feld nimmt kein zu frühes Datum an - die Frist wird nicht erst beim
    // Absenden geprüft. Vorgeschlagen ist der nächste Einzugstag
    // (naechster_einzugstag), der nie vor der Frist liegt.
    const feld = page.getByLabel("Abbuchungstag");
    const min = await feld.getAttribute("min");
    const inDreizehnTagen = new Date(Date.now() + 13 * 86_400_000).toISOString().slice(0, 10);
    expect(min).not.toBeNull();
    expect(min! > inDreizehnTagen).toBe(true);
    expect((await feld.inputValue()) >= min!).toBe(true);
  });

  test("Die Vorschau zum alten Tag verschwindet, bis die neue Antwort da ist", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen/einzuege/neu");
    const feld = page.getByLabel("Abbuchungstag");
    const fuss = page.getByRole("region", { name: "Ankündigen" });
    const zahlen = page.locator(".einzug-wer");
    await expect(zahlen).toBeVisible({ timeout: 20_000 });
    const datum = new Date(`${await feld.inputValue()}T12:00:00Z`);
    datum.setUTCDate(datum.getUTCDate() + 7);
    let antwortFreigeben!: () => void;
    const warten = new Promise<void>((aufloesen) => { antwortFreigeben = aufloesen; });
    await page.route("**/admin/finanzen/einzuege/neu", async (route) => {
      if (route.request().method() === "POST") await warten;
      await route.continue();
    });
    try {
      await feld.fill(datum.toISOString().slice(0, 10));
      await expect(fuss).toContainText("Vorschau wird aktualisiert");
      await expect(zahlen).toHaveCount(0);
      await expect(fuss.getByRole("button")).toBeDisabled();
      await feld.fill("");
      await expect(fuss).toContainText("Abbuchungstag wählen");
    } finally {
      antwortFreigeben();
    }
    await feld.fill(datum.toISOString().slice(0, 10));
    await expect(zahlen).toBeVisible({ timeout: 20_000 });
    await expect(fuss).not.toContainText("Vorschau wird aktualisiert");
  });

  test("Forderungen lassen sich nach Stand filtern", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen?abschnitt=forderungen&stand=ruecklaeufer");

    // Der Stand aus der Adresse ist vorgewählt; die Tabelle zeigt nur ihn.
    const stand = page.getByLabel("Stand");
    await expect(stand).toHaveValue("ruecklaeufer");
    await stand.selectOption("offen");
    const tabelle = page.getByRole("table", { name: "Forderungen" });
    if (await tabelle.count()) {
      const marken = tabelle.locator("tbody .statusmarke");
      for (let i = 0; i < Math.min(await marken.count(), 20); i++) {
        await expect(marken.nth(i)).toHaveText("Offen");
      }
    } else {
      await expect(page.getByText("Keine Forderungen in dieser Ansicht.")).toBeVisible();
    }
  });

  test("der Arbeitsdienst ist ein eigener Bereich", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Der Arbeitsdienst steht in der Seitenleiste unter „Mitglieder“ (Board Verwaltung).
    await page.goto("/admin/mitglieder");

    await page.getByRole("navigation", { name: "Verwaltungsmenü" }).getByRole("link", { name: "Arbeitsdienst" }).click();
    await page.waitForURL(/\/admin\/arbeitsdienst$/);

    await expect(page.getByRole("heading", { name: /^Arbeitsdienst \d{4}$/, level: 1 })).toBeVisible();
    // Ohne das Soll schuldet niemand etwas — der Kopf führt in die Einstellungen.
    await expect(page.getByRole("link", { name: "Soll je Beitragsart" })).toHaveAttribute("href", /^\/admin\/einstellungen\/arbeitsdienst\?jahr=\d{4}$/);

    // Suche und Stand-Chips (U48)
    const stand = page.getByRole("navigation", { name: "Stand" });
    await stand.getByRole("link", { name: /^Erfüllt/ }).click();
    await expect(page).toHaveURL(/stand=erfuellt/);
    await expect(page.getByLabel("Arbeitsdienst durchsuchen")).toBeVisible();

    // Das laufende Jahr lässt sich nicht abrechnen: es können noch Stunden kommen.
    await expect(
      page.getByRole("region", { name: /^Jahresausgleich/ }).getByRole("button", { name: "Jahr abrechnen …" }),
    ).toBeDisabled();
  });

  test("die Merkmale stehen in den Einstellungen unter Mitgliederfelder", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/allgemein");

    await page.locator("main").getByRole("navigation", { name: "Einstellungen" }).getByRole("link", { name: "Mitgliederfelder" }).click();
    await page.waitForURL(/\/admin\/einstellungen\/mitgliederfelder$/);
    await expect(page.getByRole("heading", { name: "Mitgliederfelder", level: 1 })).toBeVisible();
    await expect(page.getByRole("button", { name: "Merkmal anlegen" })).toBeVisible();
  });

  test("die Getränkekarte steht in den Einstellungen, die Getränkemonate in den Finanzen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/getraenke");
    await expect(page.getByRole("heading", { name: "Getränkemonate", level: 1 })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Getränkekarte" })).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Getränk anlegen" })).toHaveCount(0);

    await page.goto("/admin/einstellungen/getraenke");
    await expect(page.getByRole("heading", { name: "Getränkekarte" })).toBeVisible();
    await expect(page.getByRole("region", { name: "Strichliste" })).toBeVisible();

    // Ein neues Getränk ohne Preis waere unsichtbar und unbuchbar - der Knopf
    // bleibt deshalb gesperrt, bis ein Preis dasteht.
    await page.getByRole("button", { name: "Getränk anlegen" }).click();
    const fenster = page.locator("dialog.fenster");
    await fenster.getByLabel("Name").fill("ZZTest Limonade");
    await expect(fenster.getByRole("button", { name: "Getränk anlegen" })).toBeDisabled();
  });

  test("ein geplanter Preis steht im Blatt des Getränks und lässt sich zurücknehmen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/getraenke");

    // Das erste Getränk der Karte öffnen: der Preis wird direkt dort geändert.
    const liste = page.locator('.liste-gruppe[aria-label="Getränke"]');
    const zeile = liste.locator("li").first();
    const preisVorher = await zeile.locator(".betrag").innerText();
    await zeile.getByRole("button").first().click();
    const blatt = page.locator("dialog.fenster[open]");
    const preis = blatt.getByRole("region", { name: "Preis" });

    // Zehn Tage voraus: die Erhoehung darf heute noch nichts kosten.
    const stichtag = new Date(Date.now() + 10 * 86_400_000).toISOString().slice(0, 10);
    await preis.getByLabel("Neuer Preis").fill("9,99");
    await preis.getByLabel("Gültig ab").fill(stichtag);
    await preis.getByRole("button", { name: "Preis setzen" }).click();
    await expect(preis.locator(".hinweis.erfolg")).toContainText("gilt ab", { timeout: 20_000 });

    // Ohne diese Zeile bliebe eine terminierte Erhoehung bis zum Stichtag
    // unsichtbar - und wuerde ein zweites Mal eingetragen.
    const geplant = preis.locator(".getraenk-preis-geplant");
    await expect(geplant).toContainText("9,99");
    await geplant.getByRole("button", { name: "Zurücknehmen" }).click();
    await expect(preis.locator(".hinweis.erfolg")).toContainText("zurückgenommen", { timeout: 20_000 });
    await expect(geplant).toHaveCount(0);

    // Wer nach dem Abschicken weitertippt, hat wieder etwas zu verlieren.
    const verwerfen = page.getByRole("dialog", { name: "Eingaben verwerfen?" });
    const aktion = await aktionenHalten(page);
    await preis.getByLabel("Neuer Preis").fill("9,99");
    await preis.getByRole("button", { name: "Preis setzen" }).click();
    await aktion.unterwegs();
    await preis.getByLabel("Gültig ab").fill(new Date(Date.now() + 20 * 86_400_000).toISOString().slice(0, 10));
    await aktion.antworte();
    await expect(preis.locator(".hinweis.erfolg")).toContainText("gilt ab", { timeout: 20_000 });
    await page.keyboard.press("Escape");
    await expect(verwerfen).toBeVisible();
    await verwerfen.getByRole("button", { name: "Verwerfen" }).click();
    await expect(page.getByRole("dialog")).toHaveCount(0);

    // Sonst ist alles gespeichert, und Escape schließt ohne Rückfrage.
    await zeile.getByRole("button").first().click();
    await preis.getByLabel("Neuer Preis").fill("9,98");
    await preis.getByLabel("Gültig ab").fill(stichtag);
    await preis.getByRole("button", { name: "Preis setzen" }).click();
    await aktion.antworte();
    await expect(geplant).toContainText("9,98", { timeout: 20_000 });
    await geplant.getByRole("button", { name: "Zurücknehmen" }).click();
    await aktion.antworte();
    await expect(geplant).toHaveCount(0, { timeout: 20_000 });
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);

    // Der heutige Preis war zu keinem Zeitpunkt betroffen.
    await expect(zeile.locator(".betrag")).toHaveText(preisVorher);
    await expect(liste).not.toContainText("9,99");
  });

  test("die Einzüge sagen, was zum Einziehen noch fehlt", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/kasse/lastschriften");

    // Die Einzüge sind ein Reiter der Finanzen; alte Adressen leiten dorthin.
    await expect(page).toHaveURL(/\/admin\/finanzen\?abschnitt=einzuege/);
    await expect(page.getByRole("heading", { name: "Laufend" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Abgeschlossen" })).toBeVisible();
    // „Einzug vorbereiten“ steht nur im Kopf, wenn es etwas einzuziehen gibt
    // (U50); das prüft „der Hauptknopf der Kasse ist der nächste Schritt“.

    // Ohne Gläubiger-ID und Vereins-IBAN lässt sich keine Datei bauen. Das muss
    // in der Übersicht stehen und nicht erst beim Klick auf „erzeugen" - einmal,
    // als Hinweis mit dem Weg ins Feld (U50, TCM-67).
    await page.goto("/admin/finanzen");
    const fehlt = page.locator(".hinweis.gold");
    if (await fehlt.count()) {
      await expect(fehlt).toHaveCount(1);
      await expect(fehlt).toContainText(/Gläubiger|IBAN/);
      await fehlt.getByRole("link", { name: "Jetzt eintragen" }).click();
      await expect(page).toHaveURL(/\/admin\/einstellungen\/lastschrift#(iban|glaeubiger-id)$/);
      await expect(page.locator(":focus")).toHaveAttribute("id", /^(iban|glaeubiger-id)$/);
    }
  });

  test("alte Kassen-Adressen führen zu den Finanzen", async ({ page }) => {
    test.slow(); // zwölf Seitenaufrufe
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/kasse?abschnitt=lauf");
    await expect(page).toHaveURL(/\/admin\/finanzen\?abschnitt=beitraege$/);
    await expect(page.getByRole("heading", { name: /^Beitragslauf \d{4}/ })).toBeVisible();
    await page.goto("/admin/kasse?abschnitt=getraenke");
    await expect(page).toHaveURL(/\/admin\/getraenke$/);
    await expect(page.getByRole("heading", { name: "Getränkemonate", level: 1 })).toBeVisible();
    // Jeder Abschnitt der Kasse, auch die von früher, landet bei den Finanzen (TCM-67)
    for (const [alt, neu] of [
      ["", /\/admin\/finanzen$/],
      ["?abschnitt=start", /\/admin\/finanzen$/],
      ["?abschnitt=lastschriften", /\/admin\/finanzen\?abschnitt=einzuege$/],
      ["?abschnitt=einzuege", /\/admin\/finanzen\?abschnitt=einzuege$/],
      ["?abschnitt=getraenkemonate&monat=2026-01", /\/admin\/getraenke$/],
      ["?abschnitt=abrechnen", /\/admin\/finanzen\?abschnitt=forderungen$/],
      ["?abschnitt=forderungen&art=fee&stand=open", /\/admin\/finanzen\?abschnitt=forderungen&art=fee&stand=open$/],
      ["?abschnitt=arten", /\/admin\/einstellungen\/beitraege$/],
      ["?abschnitt=regeln#iban", /\/admin\/einstellungen\/lastschrift#iban$/],
      ["?abschnitt=einstellungen", /\/admin\/finanzen$/],
    ] as const) {
      await page.goto(`/admin/kasse${alt}`);
      await expect(page).toHaveURL(neu);
    }
    // Die Unterseiten ziehen mit
    await page.goto("/admin/kasse/einzug?gruppe=fee%7C2026%7C");
    await expect(page).toHaveURL(/\/admin\/finanzen\/einzuege\/neu\?gruppe=fee%7C2026%7C$/);
    await expect(page.getByRole("heading", { name: "Einzug vorbereiten" })).toBeVisible();
    const id = "00000000-0000-0000-0000-000000000000";
    // Die Seite „Einzug vorbereiten“ schreibt ihre Auswahl noch in die
    // Adresse; erst danach weiter, sonst bricht der Aufruf ab.
    await page.waitForLoadState("networkidle");
    await page.goto(`/admin/kasse/lastschriften/${id}`, { waitUntil: "commit" });
    await expect(page).toHaveURL(new RegExp(`/admin/finanzen/einzuege/${id}$`));
  });

  test("Forderungen zeigen ihre Art und lassen sich danach filtern", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/finanzen?abschnitt=forderungen");

    // Die Art ist ein Auswahlfeld; jede Zeile nennt sie unter dem Zweck.
    const art = page.getByRole("region", { name: "Forderungen" }).getByRole("combobox", { name: "Art" });
    await expect(art).toHaveValue("");
    await art.selectOption("beitrag");
    const tabelle = page.getByRole("table", { name: "Forderungen" });
    if (await tabelle.count()) {
      // Ohne Fälligkeit steht die Art in der Zeile; mit Fälligkeit der Tag.
      await expect(tabelle.locator("tbody tr").first()).toBeVisible();
    } else {
      await expect(page.getByText("Keine Forderungen in dieser Ansicht.")).toBeVisible();
    }
  });

  test("ein Einzug kündigt an und legt die Lastschrift in einem Schritt an", async ({ page }) => {
    await anmelden(page, NUTZER.admin);

    // Eine eigene Forderung, damit der Test nicht vom Bestand abhängt. Pfand
    // entsteht seit dem Umbau nur mit dem Schlüssel, nicht von Hand.
    await page.goto("/admin/finanzen?abschnitt=forderungen");
    await page.getByRole("button", { name: /Forderung anlegen/ }).first().click();
    const fenster = page.locator("dialog.fenster");
    await fenster.getByLabel("Person").fill(EINZUG_PERSON);
    await fenster.getByLabel("Art").selectOption("sonstiges");
    await fenster.getByLabel("Betrag in Euro").fill("12,50");
    await fenster.getByLabel("Beschreibung").fill("ZZTest Sonstiges Einzug");
    await fenster.getByRole("button", { name: "Forderung anlegen" }).click();
    await expect(erfolgIn(fenster)).toBeVisible({ timeout: 20_000 });

    // „Einzug vorbereiten“ bietet sie als eigene Gruppe an
    await page.goto("/admin/finanzen/einzuege/neu");
    await page.getByRole("checkbox", { name: /^Sonstiges/ }).first().check();

    // Ein Tag, ein Name, eine Vorschau
    // Für „Sonstiges“ schlägt die Seite keinen Namen vor.
    await page.getByLabel("Bezeichnung").fill("ZZTest Einzug");
    const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
    await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });

    await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
    await page.getByRole("dialog", { name: "Rückfrage" }).getByRole("button", { name: "Ja, ankündigen" }).click();
    await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });

    // Angekündigt - und die Datei ist sofort dran, ohne auf die Frist zu warten
    await expect(page.locator(".lauf-arten .statusmarke")).toHaveText("Angekündigt");
    await expect(page.getByRole("complementary", { name: "Bankdatei erzeugen und im Onlinebanking einreichen" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Bankdatei erzeugen" })).toBeEnabled();

    // Bis zur Datei lässt sich eine Lastschrift verwerfen; die Forderung ist dann
    // wieder offen. War es die letzte, bricht die Datenbank den Einzug ab.
    await page.getByRole("button", { name: `${EINZUG_PERSON}: Lastschrift verwerfen` }).click();
    await page.locator("dialog.fenster").getByRole("button", { name: "Lastschrift verwerfen" }).click();
    await expect(page.locator(".hinweis.erfolg").last()).toContainText("wieder offen", { timeout: 20_000 });
    await expect(page.locator(".lauf-arten .statusmarke")).toHaveText("Abgebrochen", { timeout: 20_000 });
  });

  test("eine Forderung im Einzugsentwurf erlassen nimmt sie aus dem Einzug (B1)", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const beschreibung = `ZZTest Sonstiges Erlassen ${Date.now().toString().slice(-6)}`;

    await page.goto("/admin/finanzen?abschnitt=forderungen");
    await page.getByRole("button", { name: /Forderung anlegen/ }).first().click();
    const fenster = page.locator("dialog.fenster");
    await fenster.getByLabel("Person").fill(EINZUG_PERSON);
    await fenster.getByLabel("Art").selectOption("sonstiges");
    await fenster.getByLabel("Betrag in Euro").fill("13,70");
    await fenster.getByLabel("Beschreibung").fill(beschreibung);
    await fenster.getByRole("button", { name: "Forderung anlegen" }).click();
    await expect(erfolgIn(fenster)).toBeVisible({ timeout: 20_000 });

    await page.goto("/admin/finanzen/einzuege/neu");
    await page.getByRole("checkbox", { name: /^Sonstiges/ }).first().check();
    const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
    await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });
    await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
    await page.getByRole("dialog", { name: "Rückfrage" }).getByRole("button", { name: "Ja, ankündigen" }).click();
    await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });

    // Angekündigt und im Entwurf - in den Finanzen trotzdem erlassbar
    await page.goto("/admin/finanzen?abschnitt=forderungen&stand=angekuendigt&art=sonstiges");
    await page.getByLabel("Zeitraum").selectOption("");
    await page.getByRole("button", { name: new RegExp(`${beschreibung} öffnen`) }).click();
    const blatt = page.getByRole("complementary", { name: /^Forderung von/ });
    await expect(blatt).toContainText("wird sie dort herausgenommen");
    await blatt.getByRole("radio", { name: /^Erlassen/ }).check();
    await blatt.getByLabel("Grund").fill("ZZTest Versehen");
    await blatt.getByRole("button", { name: "Übernehmen" }).click();
    await expect(blatt.locator(".fz-detail-kopf .statusmarke")).toHaveText("Erlassen", { timeout: 20_000 });

    // Die Datenbank: erlassen und kein geltender Posten mehr im Einzug
    const supabase = await alsKonto(NUTZER.admin);
    const { data: forderung } = await supabase
      .from("forderungen").select("id").like("bezeichnung", `${beschreibung}%`).single();
    const { data: erlassen } = await supabase.rpc("forderungen_uebersicht", { p_filter: { stand: "erlassen" } });
    expect(forderungenUebersichtLesen(erlassen).some((f) => f.id === forderung!.id)).toBe(true);
    const { count } = await supabase
      .from("lastschrift_posten").select("id", { count: "exact", head: true })
      .eq("forderung_id", forderung!.id).eq("gilt", true);
    expect(count).toBe(0);
  });

  test("Ankündigen, Datei und Einreichen fragen nach; abschließen erst nach der Frist", async ({ page }) => {
    // Die Gläubiger-IBAN setzt der Seed (sepa.glaeubiger_iban).
    await anmelden(page, NUTZER.admin);

    await page.goto("/admin/finanzen?abschnitt=forderungen");
    await page.getByRole("button", { name: /Forderung anlegen/ }).first().click();
    const fenster = page.locator("dialog.fenster");
    await fenster.getByLabel("Person").fill(EINZUG_PERSON);
    await fenster.getByLabel("Art").selectOption("sonstiges");
    await fenster.getByLabel("Betrag in Euro").fill("7,50");
    await fenster.getByLabel("Beschreibung").fill("ZZTest Sonstiges Rückfrage");
    await fenster.getByRole("button", { name: "Forderung anlegen" }).click();
    await expect(erfolgIn(fenster)).toBeVisible({ timeout: 20_000 });

    await page.goto("/admin/finanzen/einzuege/neu");
    await page.getByRole("checkbox", { name: /^Sonstiges/ }).first().check();
    const tag = await page.getByLabel("Abbuchungstag").inputValue();
    const abbuchung = tag.split("-").reverse().join(".");
    const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
    await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });

    // Ankündigen: erst die Rückfrage mit Anzahl, Summe und Tag; Abbrechen schickt nichts
    const rueckfrage = page.getByRole("dialog", { name: "Rückfrage" });
    await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
    await expect(rueckfrage).toContainText(/\d+ Lastschrift(en)?, [\d.]+,\d\d\s€, Abbuchung am/);
    await expect(rueckfrage).toContainText(`${abbuchung} – wirklich ankündigen?`);
    await rueckfrage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(rueckfrage).toHaveCount(0);
    await expect(page).toHaveURL(/\/admin\/finanzen\/einzuege\/neu/);

    await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, ankündigen" }).click();
    await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });
    const marke = page.locator(".lauf-arten .statusmarke");
    await expect(marke).toHaveText("Angekündigt");

    // Datei: Rückfrage, Abbrechen lässt den Einzug offen
    await page.getByRole("button", { name: "Bankdatei erzeugen" }).click();
    await expect(rueckfrage).toContainText(`Abbuchung am ${abbuchung} – Bankdatei jetzt erzeugen?`);
    await rueckfrage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(marke).toHaveText("Angekündigt");
    await page.getByRole("button", { name: "Bankdatei erzeugen" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, Bankdatei erzeugen" }).click();
    await expect(page.locator(".hinweis.erfolg").last()).toContainText("Die Datei ist erzeugt", { timeout: 20_000 });
    await expect(marke).toHaveText("Bankdatei erzeugt");

    // Eingereicht: ebenfalls erst nach Rückfrage
    await page.getByRole("button", { name: "Als eingereicht vermerken" }).click();
    await expect(rueckfrage).toContainText(`Abbuchung am ${abbuchung} – wirklich als eingereicht vermerken?`);
    await rueckfrage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(marke).toHaveText("Bankdatei erzeugt");
    await page.getByRole("button", { name: "Als eingereicht vermerken" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, eingereicht" }).click();
    await expect(marke).toHaveText("Eingereicht", { timeout: 20_000 });

    // Abschließen von Hand gibt es nicht mehr: nach der Frist schließt sich
    // der Einzug selbst (kasse-geld.spec.ts prüft das mit zurückgedrehtem Tag).
    await expect(page.getByRole("button", { name: /Abschließen/ })).toHaveCount(0);
    await expect(page.getByText("Danach schließt sich der Einzug von selbst ab")).toBeVisible();

    // Rückgaben lassen sich erfassen; das gibt die Forderung auch wieder frei
    await page.getByRole("button", { name: `${EINZUG_PERSON}: Rückgabe erfassen` }).first().click();
    const blatt = page.getByRole("dialog", { name: "Rückgabe erfassen" });
    await blatt.getByLabel("Grund der Rückgabe").fill("ZZTest Konto nicht gedeckt");
    await blatt.getByRole("button", { name: "Rückgabe erfassen" }).click();
    await expect(page.locator(".hinweis.erfolg").last()).toContainText("Rückgabe erfasst", { timeout: 20_000 });
  });

  test("die Lastschriftdatei ist keinem normalen Mitglied zugänglich", async ({ page }) => {
    // Der Route Handler läuft nicht durch app/admin/layout.tsx — er muss sich
    // selbst schützen. Vergisst man das, liegt eine Datei mit dreihundert
    // IBANs offen im Netz.
    await anmelden(page, NUTZER.mitglied);
    const antwort = await page.request.get(
      "/admin/finanzen/einzuege/00000000-0000-0000-0000-000000000000/datei",
    );
    expect(antwort.status()).toBe(403);
  });

  test("alte Adressen leiten auf die neuen um", async ({ page }) => {
    await anmelden(page, NUTZER.admin);

    for (const [alt, neu] of [
      ["/admin/serien", "/admin/plaetze"],
      ["/admin/system", "/admin/einstellungen/allgemein"],
      ["/admin/einstellungen/merkmale", "/admin/einstellungen/mitgliederfelder"],
      ["/admin/mitglieder/merkmale", "/admin/einstellungen/mitgliederfelder"],
      ["/admin/mitglieder/arbeitsdienst", "/admin/arbeitsdienst"],
      ["/admin/beitraege", "/admin/finanzen"],
    ]) {
      await page.goto(alt!);
      await expect(page).toHaveURL(new RegExp(`${neu}$`));
    }
  });
});

/**
 * Buchung umsetzen.
 *
 * Steht ein Platz unter Wasser, legt die Platzverwaltung die Buchung auf einen
 * freien Platz, statt sie zu stornieren. Bucher und Mitspieler erfahren es
 * über die Glocke; ist das Ziel inzwischen belegt, sagt das Blatt es, statt
 * still zu scheitern.
 */
test.describe("Buchung umsetzen", () => {
  /** Einen festen Termin buchen, mit einem festen Mitspieler. */
  async function bucheFesteZeit(page: Page, tag: string, platz: string, zeit: string, mitspieler: string) {
    const fenster = await oeffneFreieStunde(page, tag, platz, zeit);
    await mitspielerWaehlen(fenster, mitspieler);
    await fenster.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(page);
    return { platz, zeit };
  }

  const oeffne = oeffneBuchung;

  /** Was im Umsetzbereich gerade gewählt ist. */
  async function gewaehltesZiel(fenster: Locator) {
    const platz = (await fenster.locator("fieldset.umsetz-plaetze input:checked").getAttribute("aria-label")) ?? "";
    const minute = Number(await fenster.locator("fieldset.umsetz-zeiten input:checked").getAttribute("value"));
    const zeit = `${String(Math.floor(minute / 60)).padStart(2, "0")}:${String(minute % 60).padStart(2, "0")}`;
    return { platz, zeit };
  }

  test("der Admin setzt eine fremde Buchung um, das Mitglied liest „verlegt“ in der Glocke", async ({
    page,
  }) => {
    const tag = tagIn(6);

    // Das Mitglied bucht.
    await anmelden(page, NUTZER.mitglied);
    const alt = await bucheFesteZeit(page, tag, "Platz 5", "12:00", MITSPIELER.bernd);

    // Der Admin setzt sie um – ohne Grund geht es bei einer fremden Buchung nicht.
    await anmelden(page, NUTZER.admin);
    await page.goto(`/plan?tag=${tag}`);
    const fenster = await oeffne(page, alt.platz, alt.zeit);
    await fenster.getByRole("button", { name: "Umsetzen", exact: true }).click();

    const ziel = await gewaehltesZiel(fenster);
    // Vorgewählt ist ein anderer Platz zur selben Zeit.
    expect(ziel.platz).not.toBe(alt.platz);
    expect(ziel.zeit).toBe(alt.zeit);

    const knopf = fenster.getByRole("button", { name: "Hierhin umsetzen" });
    await expect(knopf).toBeDisabled();
    await fenster.getByLabel("Grund", { exact: true }).fill("ZZTest Platz unter Wasser");
    await knopf.click();
    await expect(page.locator(".hinweis.erfolg")).toContainText("umgesetzt", { timeout: 15_000 });
    await expect(
      page.getByRole("button", { name: `Buchung ${ziel.zeit} auf ${ziel.platz} verwalten` }),
    ).toBeVisible();

    // Das Mitglied liest es in der Glocke, mit Grund.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");
    await page.locator(".seitenkopf button.glocke").click();
    const nachricht = page.locator("dialog.fenster .nachrichtenliste li").first();
    await expect(nachricht).toContainText("verlegt", { timeout: 15_000 });
    await expect(nachricht).toContainText("ZZTest Platz unter Wasser");
    await page.keyboard.press("Escape");

    // Aufräumen: das Mitglied storniert die eigene Buchung am neuen Platz.
    await page.goto(`/plan?tag=${tag}`);
    await storniere(page, ziel.platz, ziel.zeit);
  });

  test("ist das Ziel inzwischen belegt, zeigt das Blatt den Fehler", async ({ page, context }) => {
    // Nicht Tag +7: eine Buchung am Vormittag liegt dort je nach Uhrzeit
    // hinter dem Vorlauf von 7 x 24 Stunden.
    const tag = tagIn(5);
    const zielTag = tagIn(6);

    await anmelden(page, NUTZER.admin);
    const alt = await bucheFesteZeit(page, tag, "Platz 6", "12:00", MITSPIELER.bernd);

    // Umsetzen auf einen anderen Tag: dessen Belegung lädt das Blatt nach.
    const fenster = await oeffne(page, alt.platz, alt.zeit);
    await fenster.getByRole("button", { name: "Umsetzen", exact: true }).click();
    await fenster.locator(`fieldset.umsetz-tage input[value="${zielTag}"]`).check();
    await expect(fenster.locator("fieldset.umsetz-zeiten input:checked")).toHaveCount(1, { timeout: 15_000 });
    const ziel = await gewaehltesZiel(fenster);

    // Währenddessen bucht jemand genau dieses Ziel – hier der Admin im zweiten Tab.
    const zweiter = await context.newPage();
    await zweiter.goto(`/plan?tag=${zielTag}`);
    await waehleUndBuche(zweiter, zweiter.getByRole("button", { name: `${ziel.platz} um ${ziel.zeit} wählen` }));
    const buchen = zweiter.locator("dialog.fenster");
    await mitspielerWaehlen(buchen, MITSPIELER.clara);
    await buchen.getByRole("button", { name: /buchen/i }).click();
    await gebuchtFertig(zweiter);

    // Das Blatt im ersten Tab weiß davon nichts – die Datenbank schon.
    await fenster.getByRole("button", { name: "Hierhin umsetzen" }).click();
    await expect(fenster.locator(".blatt-fehler")).toContainText("bereits belegt", { timeout: 15_000 });

    // Aufräumen: beide Buchungen wieder weg.
    await storniere(zweiter, ziel.platz, ziel.zeit);
    await zweiter.close();

    await page.goto(`/plan?tag=${tag}`);
    await storniere(page, alt.platz, alt.zeit);
  });
});
