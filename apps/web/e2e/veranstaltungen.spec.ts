import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PASSWORT, PERSON_ID, testName } from "./hilfen";
import { alsKonto, diesesJahr } from "./verwaltung-hilfen";

/**
 * Veranstaltungen in der Verwaltung: anlegen, Anmeldungen, Korrektur,
 * Absage, Arbeitseinsatz mit bestätigter Teilnahme.
 *
 * Die Gebühr entsteht nicht mit der Anmeldung, sondern mit dem Lauf nach dem
 * Anmeldeschluss; bis dahin gibt es keine Forderung.
 *
 * In der Verwaltung meldet sich das Testmitglied direkt ueber die RPC an -
 * dieselbe, die Web und App aufrufen. Der Durchlauf fuer Mitglieder unter
 * /verein/veranstaltungen steht unten.
 */

/** "2026-11-06T19:00" in n Tagen, wie ein datetime-local-Feld es erwartet. */
function inTagen(n: number, uhr = "19:00"): string {
  const tag = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" })
    .format(new Date(Date.now() + n * 86_400_000));
  return `${tag}T${uhr}`;
}

async function anlegen(page: Page, felder: {
  art: "Fest" | "Arbeitseinsatz" | "Termin";
  titel: string;
  beginn: string;
  ende?: string;
  schluss?: string;
  plaetze?: string;
  preis?: string;
  stunden?: string;
}) {
  await page.goto("/admin/veranstaltungen/neu");
  await page.getByRole("button", { name: felder.art, exact: true }).click();
  await page.getByLabel("Titel").fill(felder.titel);
  await page.getByLabel("Beginn", { exact: true }).fill(felder.beginn);
  if (felder.ende) await page.getByLabel("Ende", { exact: true }).fill(felder.ende);
  await page.getByLabel("Ort").fill("Clubhaus");
  if (felder.schluss) await page.getByLabel("Anmeldeschluss").fill(felder.schluss);
  if (felder.plaetze) await page.getByLabel("Plätze höchstens").fill(felder.plaetze);
  if (felder.stunden) await page.getByLabel("Stunden je Teilnahme").fill(felder.stunden);
  if (felder.preis) {
    await page.getByLabel("Es wird eine Gebühr fällig").check();
    await page.getByLabel("Preis pro Person (€)").fill(felder.preis);
  }
  await page.getByRole("button", { name: "Veröffentlichen" }).click();
  await page.waitForURL(/\/admin\/veranstaltungen\/[0-9a-f-]{36}$/, { timeout: 20_000 });
  return page.url().split("/").pop()!;
}

/** Anna Aufschlag (seed.sql) so, wie veranstaltung_teilnehmer sie nennt, und wie die Liste sie zeigt. */
const ANNA = { liste: "Aufschlag, Anna", anzeige: "Anna Aufschlag" };

/** Die Argumente von veranstaltung_speichern, leer wo die Funktion null nimmt. */
function speicherArgumente(werte: {
  id?: string | null;
  titel: string;
  beschreibung?: string;
  ort?: string;
  beginn: Date;
  ende: Date;
  anmeldeschluss: Date;
  plaetze: number | null;
  begleitpersonen: boolean;
  gebuehrCent: number | null;
  veroeffentlichen?: boolean;
}) {
  return {
    p_id: (werte.id ?? null) as unknown as string,
    p_art: "fest" as const,
    p_titel: werte.titel,
    p_beschreibung: werte.beschreibung ?? "",
    p_ort: werte.ort ?? "Clubhaus",
    p_beginn: werte.beginn.toISOString(),
    p_ende: werte.ende.toISOString(),
    p_mit_anmeldung: true,
    p_anmeldeschluss: werte.anmeldeschluss.toISOString(),
    p_plaetze: werte.plaetze as number,
    p_begleitpersonen_erlaubt: werte.begleitpersonen,
    p_gebuehr_cent: werte.gebuehrCent as number,
    p_stunden: null as unknown as number,
    p_veroeffentlichen: werte.veroeffentlichen ?? true,
  };
}

async function nachtragenBeiSchmalemFenster(page: Page) {
  const vorher = page.viewportSize();
  await page.setViewportSize({ width: 1024, height: 800 });
  const karte = page.locator(".va-karte.teilnehmer");
  await expect(karte.getByLabel("Mitglied nachtragen")).toBeVisible();
  await expect(karte.locator("#nachtragen .formraster")).toBeVisible();
  await expect.poll(() => karte.evaluate((el) => {
    const rand = el.getBoundingClientRect().right;
    return Array.from(el.querySelectorAll("input, button")).every((feld) => feld.getBoundingClientRect().right <= rand);
  })).toBe(true);
  if (vorher) await page.setViewportSize(vorher);
}

test.describe("Veranstaltungen verwalten", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Fest mit Gebühr: Anmeldung, Korrektur, Absage – die Gebühr erst nach dem Anmeldeschluss", async ({ page }) => {
    const titel = testName("Fest");
    await anmelden(page, NUTZER.admin);
    const id = await anlegen(page, {
      art: "Fest", titel, beginn: inTagen(20), ende: inTagen(20, "23:30"),
      schluss: inTagen(15, "23:59"), plaetze: "10", preis: "12,50",
    });

    await expect(page.getByRole("heading", { level: 1, name: titel })).toBeVisible();
    await expect(page.getByText("Anmeldung offen")).toBeVisible();

    // Das Mitglied meldet sich mit einer Begleitperson an.
    const mitglied = await alsKonto(NUTZER.mitglied);
    const { data: stand, error } = await mitglied.rpc("veranstaltung_anmelden", {
      p_veranstaltung: id, p_begleitpersonen: 1, p_bemerkung: "vegetarisch",
    });
    expect(error).toBeNull();
    expect(stand).toBe("angemeldet");

    // Vor dem Anmeldeschluss gibt es noch keine Forderung, nur den Betrag.
    const { data: eigene } = await mitglied.rpc("veranstaltungen_fuer_mich").eq("id", id).single();
    expect(eigene).toMatchObject({ mein_stand: "angemeldet", meine_gebuehr_cent: 2500, meine_forderung_id: null });

    await page.reload();
    // Board VwVeranstaltung: eine Zeile je Anmeldung, Aktionen hinter „···“
    const zeile = page.getByRole("list", { name: "Teilnehmer" }).locator("> li")
      .filter({ hasText: ANNA.anzeige });
    await expect(zeile).toContainText("vegetarisch");
    await nachtragenBeiSchmalemFenster(page);
    await expect(zeile).toContainText("+1 Begleitung");
    await expect(zeile).toContainText("nach dem Anmeldeschluss");

    // Der Vorstand korrigiert: keine Begleitperson.
    await zeile.getByLabel(/^Aktionen für/).click();
    await zeile.getByRole("menuitem", { name: /ändern$/ }).click();
    const vorher = page.viewportSize();
    await page.setViewportSize({ width: 1024, height: 800 });
    for (const feld of [/^Begleitpersonen von/, /^Bemerkung von/]) {
      const breite = await zeile.getByLabel(feld).evaluate((el) => {
        const stil = getComputedStyle(el);
        return el.clientWidth - parseFloat(stil.paddingLeft) - parseFloat(stil.paddingRight);
      });
      expect(breite).toBeGreaterThan(100);
    }
    await zeile.getByLabel(/^Begleitpersonen von/).fill("0");
    await page.getByRole("button", { name: "Sichern" }).click();
    await expect(page.getByRole("status")).toContainText("Geändert");
    await expect(zeile).not.toContainText("+1 Begleitung");
    if (vorher) await page.setViewportSize(vorher);

    // Die Liste zeigt das Fest unter Kommend.
    await page.goto("/admin/veranstaltungen");
    const listenzeile = page.getByRole("link", { name: new RegExp(titel) });
    await expect(listenzeile).toContainText("1 / 10 angemeldet");

    // Export als CSV.
    await page.goto(`/admin/veranstaltungen/${id}`);
    const download = page.waitForEvent("download");
    await page.getByRole("link", { name: "Liste exportieren" }).click();
    const datei = await download;
    expect(datei.suggestedFilename()).toMatch(/\.csv$/);

    // Absagen: es gab noch keine Gebühr, also bleibt auch keine stehen.
    await page.getByRole("button", { name: "Absagen" }).click();
    await page.getByRole("button", { name: "Ja, absagen" }).click();
    await expect(page.getByRole("status")).toContainText("Abgesagt");
    await expect(page.locator(".verwaltung-kopf .statusmarke")).toHaveText(["Abgesagt"]);
    const { data: danach } = await mitglied.rpc("veranstaltungen_fuer_mich").eq("id", id).single();
    expect(danach).toMatchObject({ stand: "abgesagt", meine_forderung_id: null });
  });

  test("Arbeitseinsatz: Teilnahme bestätigen schreibt die Stunden gut, Zurücknehmen nimmt sie weg", async ({ page }) => {
    const titel = testName("Dienst");
    const admin = await alsKonto(NUTZER.admin);
    const jahr = diesesJahr();

    await anmelden(page, NUTZER.admin);
    // Gleich nach Neujahr: an jedem Tag vorbei, und die Stunden zählen für dieses Jahr („gestern“ täte das am 1. Januar nicht).
    const id = await anlegen(page, {
      art: "Arbeitseinsatz", titel, beginn: `${jahr}-01-01T00:00`, ende: `${jahr}-01-01T00:01`, stunden: "3",
    });
    await expect(page.getByText("Teilnahme bestätigen").first()).toBeVisible();

    const liste = "/admin/veranstaltungen?reiter=vergangen&art=arbeitseinsatz";
    await page.goto(liste);
    await page.locator(".va-tabelle").getByRole("link", { name: new RegExp(titel) }).click();
    await page.getByRole("link", { name: "Bearbeiten", exact: true }).click();
    await page.getByRole("link", { name: `Zurück zu ${titel}` }).click();
    await page.getByRole("link", { name: "Zurück zu den Veranstaltungen" }).click();
    await expect(page).toHaveURL(liste);
    await page.locator(".va-tabelle").getByRole("link", { name: new RegExp(titel) }).click();

    // Spontan mitgeholfen: der Vorstand trägt nach.
    await page.getByLabel("Mitglied nachtragen").fill(ANNA.liste);
    await page.getByRole("button", { name: "Anmelden", exact: true }).click();
    await expect(page.getByRole("list", { name: "Teilnehmer" }).locator("> li").filter({ hasText: ANNA.anzeige })).toBeVisible();

    await nachtragenBeiSchmalemFenster(page);

    // Das Stundenfeld ist mit den Stunden des Einsatzes vorbelegt.
    const stundenFeld = page.getByLabel(`Stunden von ${ANNA.liste}`);
    await expect(stundenFeld).toHaveValue("3");
    await page.getByLabel(`Teilnahme von ${ANNA.liste} bestätigen`).check();
    await expect(page.getByRole("status")).toContainText("Bestätigt");

    // Nachträglich berichtigen: weniger Stunden; die Grenzen prüft die Datenbank.
    await stundenFeld.fill("30");
    await page.getByRole("button", { name: "Sichern" }).click();
    await expect(page.getByRole("status").filter({ hasText: "zwischen 1 und 24" })).toBeVisible();
    // Nur ganze Stunden (Teil 21, W5): das Feld nimmt ganze Zahlen, 2,5 weist schon die Oberfläche ab.
    await expect(stundenFeld).toHaveAttribute("step", "1");
    await expect(stundenFeld).toHaveAttribute("min", "1");
    await stundenFeld.fill("2.5");
    await page.getByRole("button", { name: "Sichern" }).click();
    await expect(page.getByRole("status").filter({ hasText: "Arbeitsstunden sind immer ganze Stunden." })).toBeVisible();
    await stundenFeld.fill("2");
    await page.getByRole("button", { name: "Sichern" }).click();
    await expect(page.getByRole("status").filter({ hasText: "Die Stunden sind berichtigt." })).toBeVisible();
    await expect(stundenFeld).toHaveValue("2");

    const { data: teilnehmer } = await admin.rpc("veranstaltung_teilnehmer", { p_veranstaltung: id });
    const anna = (teilnehmer ?? []).find((t) => t.person_id === PERSON_ID.mitglied);
    expect(anna?.bestaetigt_am).toBeTruthy();
    expect(Number(anna?.stunden)).toBe(2);

    try {
      // Das Mitglied sieht den Einsatz im Reiter Arbeitsdienst (TCM-42): unter
      // „Vergangene Einsätze“ und gutgeschrieben unter „Geleistet“. In der
      // Liste der Veranstaltungen steht er nicht.
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/verein/arbeitsdienst?vergangen=1");
      await expect(page.getByRole("navigation", { name: "Bereich" }).getByRole("link", { name: "Arbeitsdienst" }))
        .toHaveAttribute("aria-current", "page");
      await expect(page.getByRole("heading", { name: /^Vergangene Einsätze/ })).toBeVisible();
      await expect(page.getByRole("link", { name: new RegExp(titel) })).toHaveAttribute("href", `/verein/veranstaltungen/${id}`);
      const geleistet = page.getByRole("region", { name: `Geleistet ${jahr}` });
      await expect(geleistet.locator("li", { hasText: "2 h" }).first()).toBeVisible();

      await page.goto("/verein/veranstaltungen?vergangen=1");
      await expect(page.getByRole("heading", { level: 1, name: "Verein" })).toBeVisible();
      await expect(page.getByRole("heading", { name: /^Vergangene Veranstaltungen/ }).first()).toBeVisible();
      await expect(page.getByRole("link", { name: new RegExp(titel) })).toHaveCount(0);
    } finally {
      // Aufräumen: Bestätigung zurücknehmen, Einsatz absagen.
      if (anna) await admin.rpc("arbeitseinsatz_bestaetigung_zuruecknehmen", { p_anmeldung: anna.anmeldung_id });
      await admin.rpc("veranstaltung_absagen", { p_id: id });
    }
  });

  test("Mitglieder sehen keine Verwaltung und keine Namen", async ({ page }) => {
    const mitglied = await alsKonto(NUTZER.mitglied);
    // Ohne volle Rechte lehnt die Datenbank ab.
    const { data, error } = await mitglied.rpc("veranstaltungen_uebersicht");
    expect(error).not.toBeNull();
    expect(data ?? []).toHaveLength(0);

    await anmelden(page, NUTZER.mitglied);
    await page.goto("/admin/veranstaltungen");
    await expect(page.getByText("Dieser Bereich der Verwaltung ist dem Vorstand und den App Admins vorbehalten.")).toBeVisible();
  });
});

test.describe("Veranstaltungen für Mitglieder", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Start: wer auf der Warteliste steht, sieht die Zusage erst nach dem Nachrücken", async ({ page }) => {
    const titel = testName("Warteliste");
    const admin = await alsKonto(NUTZER.admin);
    // In drei Stunden: so steht es sicher unter „Demnächst im Verein“.
    const beginn = new Date(Date.now() + 3 * 3_600_000);
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", speicherArgumente({
      titel, beginn, ende: new Date(beginn.getTime() + 2 * 3_600_000),
      anmeldeschluss: new Date(beginn.getTime() - 3_600_000),
      plaetze: 1, begleitpersonen: false, gebuehrCent: 1250,
    }));
    expect(error).toBeNull();

    try {
      // Der Vorstand vergibt den einen Platz an Clara, Anna landet auf der Warteliste.
      const { data: ersteAnmeldung, error: ersterFehler } = await admin.rpc("anmeldung_anlegen", {
        p_veranstaltung: id!, p_person: PERSON_ID.clara,
      });
      expect(ersterFehler).toBeNull();
      await anmelden(page, NUTZER.mitglied);
      await page.goto(`/verein/veranstaltungen/${id}`);
      const eckdaten = page.getByRole("region", { name: "Eckdaten" });
      await expect(eckdaten).not.toContainText("zahlt trotzdem");
      await expect(page.locator(".gebuehr-hinweis")).toContainText("nur, wenn du nachrückst");
      await page.getByRole("button", { name: "Auf die Warteliste" }).click();
      await expect(page.locator(".event-mein.wartet")).toBeVisible();
      await page.goto("/");
      const kachel = page.locator(".event-kachel", { hasText: titel });
      await expect(kachel.locator(".dabei-marke")).toHaveText("Warteliste");
      await expect(kachel.locator(".dabei-marke")).toHaveClass(/\bgelb\b/);
      await page.goto(`/verein/veranstaltungen/${id}`);
      await expect(page.locator(".event-mein.wartet")).toContainText("Platz 1 von 1 auf der Warteliste");
      await expect(page.locator(".event-mein .betrag")).toHaveCount(0);
      await expect(eckdaten).toContainText("nur, wenn du nachrückst");
      await expect(page.locator(".veranstaltung-mitglied .vereinsbild img")).toBeVisible();

      // Beim Aufwecken ist das Netz noch weg. Der bisherige Stand bleibt sichtbar.
      const pfad = `**/verein/veranstaltungen/${id}**`;
      await page.route(pfad, (route) => route.abort("internetdisconnected"));
      await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
      await expect(page.locator(".event-mein.wartet")).toContainText("Die Warteliste ließ sich nicht aktualisieren");
      await page.unroute(pfad);

      // Inzwischen wird Claras Platz frei. Beim Zurückkehren zur Detailseite
      // sollen sowohl der neue Stand als auch der Preis ohne Neuladen stimmen.
      const { error: abmeldung } = await admin.rpc("anmeldung_abmelden", { p_anmeldung: ersteAnmeldung! });
      expect(abmeldung).toBeNull();
      await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
      const zusage = page.locator(".event-mein.angemeldet");
      await expect(zusage).toContainText("Du bist angemeldet");
      await expect(zusage).not.toContainText("Die Warteliste ließ sich nicht aktualisieren");
      await expect(zusage.locator(".betrag")).toContainText("12,50");
      await expect(eckdaten).not.toContainText("nur, wenn du nachrückst");
      await expect(eckdaten).toContainText("zahlt trotzdem");
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
  });

  test("Arbeitsdienst steht nur im Reiter Arbeitsdienst, nicht unter Veranstaltungen, auch nicht bei den Anmeldungen", async ({ page }) => {
    const titel = testName("Einsatz");
    const admin = await alsKonto(NUTZER.admin);
    const tag = 86_400_000;
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", {
      ...speicherArgumente({
        titel,
        beginn: new Date(Date.now() + 12 * tag),
        ende: new Date(Date.now() + 12 * tag + 4 * 3_600_000),
        anmeldeschluss: new Date(Date.now() + 10 * tag),
        plaetze: null, begleitpersonen: false, gebuehrCent: null,
      }),
      p_art: "arbeitseinsatz",
      p_stunden: 3,
    });
    expect(error).toBeNull();
    try {
      const mitglied = await alsKonto(NUTZER.mitglied);
      const { error: anmeldeFehler } = await mitglied.rpc("veranstaltung_anmelden", { p_veranstaltung: id!, p_begleitpersonen: 0 });
      expect(anmeldeFehler).toBeNull();

      await anmelden(page, NUTZER.mitglied);
      await page.goto("/verein/arbeitsdienst");
      await expect(page.getByRole("link", { name: new RegExp(titel) }).first()).toBeVisible();

      await page.goto("/verein/veranstaltungen");
      await expect(page.getByRole("heading", { level: 1, name: "Verein" })).toBeVisible();
      await expect(page.getByRole("heading", { name: /Anmeldungen/ }).first()).toBeVisible();
      await expect(page.getByRole("link", { name: new RegExp(titel) })).toHaveCount(0);
      await expect(page.getByText("Arbeitsdienst, mit Stunden")).toHaveCount(0);
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
  });

  test("anmelden mit Begleitperson, ändern, Gebühr erst nach dem Anmeldeschluss, abmelden", async ({ page }) => {
    const titel = testName("Sommerfest");
    const admin = await alsKonto(NUTZER.admin);
    const beginn = new Date(Date.now() + 20 * 86_400_000);
    beginn.setUTCHours(17, 0, 0, 0);
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", speicherArgumente({
      titel, beschreibung: "Mit Grill und Musik.", beginn,
      ende: new Date(beginn.getTime() + 4 * 3_600_000),
      anmeldeschluss: new Date(beginn.getTime() - 5 * 86_400_000),
      plaetze: 10, begleitpersonen: true, gebuehrCent: 1250,
    }));
    expect(error).toBeNull();

    try {
      await anmelden(page, NUTZER.mitglied);

      // Ohne gemerkten Reiter führt "Verein" zu den Getränken.
      await page.goto("/verein");
      await expect(page).toHaveURL(/\/verein\/getraenke$/);
      await page.getByRole("navigation", { name: "Bereich" }).getByRole("link", { name: "Veranstaltungen" }).click();
      await expect(page).toHaveURL(/\/verein\/veranstaltungen$/);

      const karte = page.getByRole("link", { name: new RegExp(titel) });
      await expect(karte).toContainText("noch 10 Plätze frei");
      await karte.click();
      await expect(page.getByRole("heading", { level: 1, name: titel })).toBeVisible();
      // Der Titel der Veranstaltung ist die einzige Überschrift der Seite, nicht auch „Verein“.
      await expect(page.getByRole("heading", { level: 1 })).toHaveCount(1);
      await expect(page.getByText("0 angemeldet · noch 10 frei")).toBeVisible();
      await expect(page.getByText(/danach bleibt die Gebühr/)).toBeVisible();

      // Anmelden mit einer Begleitperson
      await page.getByRole("button", { name: "Eine Begleitperson mehr" }).click();
      await page.getByLabel("Bemerkung").fill("vegetarisch");
      await page.getByRole("button", { name: /^Verbindlich anmelden · 25,00/ }).click();
      await expect(page.locator(".event-mein.angemeldet")).toContainText("Du bist angemeldet");
      await expect(page.getByText("Du + 1 Begleitperson")).toBeVisible();
      await expect(page.getByText("2 angemeldet · noch 8 frei")).toBeVisible();
      // Vor dem Lauf: Betrag und Fälligkeit, noch keine Forderung.
      await expect(page.locator(".event-mein .betrag")).toContainText("25,00");
      await expect(page.locator(".event-mein .betrag")).toContainText("nach dem Anmeldeschluss");

      // Begleitperson wieder streichen
      await page.getByRole("button", { name: "Anmeldung ändern" }).click();
      await page.getByRole("button", { name: "Eine Begleitperson weniger" }).click();
      await page.getByRole("button", { name: /^Änderung sichern/ }).click();
      await expect(page.getByText("Du allein")).toBeVisible();
      await expect(page.locator(".event-mein .betrag")).toContainText("12,50");

      // "Verein" merkt sich den Reiter; die Startseite zeigt den Stand.
      await page.goto("/verein");
      await expect(page).toHaveURL(/\/verein\/veranstaltungen$/);
      await expect(page.locator(".event-zeile", { hasText: titel })).toContainText("Angemeldet");
      await page.setViewportSize({ width: 320, height: 844 });
      const ueberblick = page.locator(".verein-veranstaltungen summary");
      await expect(ueberblick).toBeInViewport();
      await ueberblick.click();
      const anmeldung = page.locator("details").getByRole("link", { name: new RegExp(titel) });
      await expect(anmeldung).toBeVisible();
      const datum = new Intl.DateTimeFormat("de-DE", { dateStyle: "long", timeZone: "Europe/Berlin" }).format(beginn);
      await expect(anmeldung).toHaveAccessibleName(new RegExp(datum.replace(".", "[.]")));
      const zeile = page.locator(".event-zeile", { hasText: titel });
      expect(await zeile.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
      for (const thema of ["hell", "dunkel"]) {
        await page.evaluate((wert) => document.documentElement.dataset.theme = wert, thema);
        await expect(zeile.locator(".kalender-kachel small")).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      }
      await page.setViewportSize({ width: 1280, height: 900 });
      // Am Schreibtisch steht sie auch rechts unter „Deine Anmeldungen“.
      await expect(
        page.getByRole("complementary", { name: "Deine Anmeldungen" }).getByRole("link", { name: new RegExp(titel) }),
      ).toBeVisible();
      await page.goto("/");
      // Die Startseite zeigt die nächsten zwei Veranstaltungen als Kacheln.
      // Welche, hängt von den übrigen Festen im Bestand ab.
      await expect(page.locator(".event-kachel").first()).toBeVisible();

      // Abmelden vor dem Anmeldeschluss: kostenlos.
      await page.goto(`/verein/veranstaltungen/${id}`);
      await page.getByRole("button", { name: /^Abmelden \(bis .* kostenlos\)/ }).click();
      await page.getByRole("button", { name: "Ja, abmelden" }).click();
      await expect(page.getByRole("heading", { name: "Anmelden" })).toBeVisible();

      const mitglied = await alsKonto(NUTZER.mitglied);
      const { data: rest } = await mitglied.rpc("veranstaltungen_fuer_mich").eq("id", id!).single();
      expect(rest).toMatchObject({ mein_stand: "abgemeldet", meine_forderung_id: null });
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
  });
});

test.describe("Nachrichten zu Veranstaltungen", () => {
  test.skip(!NUTZER.admin || !NUTZER.mitglied || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Veröffentlichen erreicht Mitglieder, Verlegen und Absage die Angemeldeten, mit Link", async ({ page }) => {
    const titel = testName("Nachrichtenfest");
    const mitglied = await alsKonto(NUTZER.mitglied);
    const admin = await alsKonto(NUTZER.admin);
    const nachrichten = async () => {
      const { data } = await mitglied.rpc("meine_benachrichtigungen", { p_limit: 100 });
      return (data ?? []).filter((n) => n.titel.endsWith(titel));
    };

    // Veröffentlichen mit dem Haken (Vorgabe an)
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/veranstaltungen/neu");
    await expect(page.getByLabel("Mitglieder beim Veröffentlichen benachrichtigen")).toBeChecked();
    const id = await anlegen(page, { art: "Fest", titel, beginn: inTagen(21), schluss: inTagen(14, "23:59") });

    let liste = await nachrichten();
    expect(liste.map((n) => n.art)).toEqual(["veranstaltung_neu"]);
    expect(liste[0]!.veranstaltung_id).toBe(id);
    expect(liste[0]!.titel).toBe(`Neu im Verein: ${titel}`);

    // Angemeldet, dann verlegt: eine Nachricht, erneutes Speichern keine zweite.
    await mitglied.rpc("veranstaltung_anmelden", { p_veranstaltung: id, p_begleitpersonen: 0 });
    const { data: e } = await admin.rpc("veranstaltungen_uebersicht").eq("id", id).single();
    const speichern = (ort: string) => admin.rpc("veranstaltung_speichern", {
      p_id: id, p_art: e!.art, p_titel: e!.titel, p_beschreibung: e!.beschreibung,
      p_ort: ort, p_beginn: e!.beginn, p_ende: e!.ende,
      p_mit_anmeldung: e!.mit_anmeldung, p_anmeldeschluss: e!.anmeldeschluss,
      p_plaetze: e!.plaetze, p_begleitpersonen_erlaubt: e!.begleitpersonen_erlaubt,
      p_gebuehr_cent: e!.gebuehr_cent, p_stunden: e!.stunden,
    });
    expect((await speichern("Halle")).error).toBeNull();
    expect((await speichern("Halle")).error).toBeNull();
    liste = await nachrichten();
    expect(liste.filter((n) => n.art === "veranstaltung_geaendert")).toHaveLength(1);

    // Absage über die Verwaltung
    await page.goto(`/admin/veranstaltungen/${id}`);
    await page.getByRole("button", { name: "Absagen" }).click();
    await page.getByRole("button", { name: "Ja, absagen" }).click();
    await expect(page.getByRole("status")).toContainText("Abgesagt");

    // Das Mitglied findet die Absage unter der Glocke und kommt zur Veranstaltung.
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/plan");
    await page.locator(".seitenkopf button.glocke").click();
    const eintrag = page.locator("dialog.fenster .nachrichtenliste li", { hasText: `Abgesagt: ${titel}` });
    await expect(eintrag).toContainText(/f(ae|ä)llt aus/);
    await eintrag.getByRole("link", { name: "Zur Veranstaltung" }).click();
    await expect(page).toHaveURL(new RegExp(`/verein/veranstaltungen/${id}$`));
    await expect(page.getByText("Diese Veranstaltung ist abgesagt.")).toBeVisible();
  });
});
