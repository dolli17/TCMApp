import { expect, test, type Locator, type Page } from "@playwright/test";
import { anmelden, PERSON_ID, NUTZER, PASSWORT, testName, ZAHLERIN, erfolgIn } from "./hilfen";
import { istLokalerStack, sqlLokal } from "./lokale-db";
import {
  alsKonto, blatt, diesesJahr, forderungAnlegen, forderungErledigen, forderungOeffnen, mitgliedAnlegen, mitgliedBeenden, zeileIn,
} from "./verwaltung-hilfen";

/**
 * Die Geld-Abläufe der Verwaltung, die bisher kein Test auslöste:
 * Beitragsarten pflegen, Jahresbeiträge erzeugen, Forderung abhaken,
 * Arbeitsdienst eintragen und abrechnen, Einzug bis zum Abschluss,
 * Getränkemonat in einem Schritt abrechnen.
 *
 * Alles hier wirkt sonst auf den ganzen Verein (ein Beitragslauf stellt jedem
 * Mitglied eine Forderung). Deshalb arbeitet jeder Test in einem Ausschnitt,
 * in dem nur seine eigenen Datensätze stehen:
 *
 *   Jahresbeiträge   ein eigenes Mitglied im laufenden Jahr; „Jetzt nachziehen“
 *                    erzeugt nur, was zum heutigen Tag fehlt
 *   Arbeitsdienst    eine eigene Beitragsart, ein eigenes Mitglied, das Vorjahr
 *   Einzug           eine eigene Forderung der Art „Sonstiges“ für die Zahlerin
 *   Getränkemonat    ein eigener, vergangener Monat mit einer Entnahme
 */

/** Die eine Beitragsart der Tests. Löschen kann die Oberfläche keine, also bleibt es bei dieser. */
const ART = { code: "zztest_e2e", name: "ZZTest Beitragsart" };

/** Die neueste Erfolgsmeldung: am Formular, wenn sie dort bleibt, sonst im Toast. */
function erfolg(page: Page): Locator {
  return page.locator(".hinweis.erfolg").last();
}

/** Die Zeile der Test-Beitragsart unter Kasse › Beitragsarten. */
function artZeile(page: Page): Locator {
  return zeileIn(page, "Beitragsarten", ART.code);
}

/** Das Blatt der Test-Beitragsart öffnen. */
async function artOeffnen(page: Page): Promise<Locator> {
  await artZeile(page).locator("button.listenzeile").click();
  const fenster = blatt(page);
  await expect(fenster).toBeVisible();
  return fenster;
}

/**
 * Die Test-Beitragsart sicherstellen: anlegen, falls es sie noch nicht gibt,
 * und wieder anbieten, falls ein früherer Lauf sie stillgelegt hat.
 * Gibt zurück, ob sie neu angelegt wurde.
 */
async function beitragsartBereitstellen(page: Page): Promise<boolean> {
  await page.goto("/admin/einstellungen/beitraege");
  await expect(page.getByRole("heading", { name: "Arten und Preise" })).toBeVisible();

  let neu = false;
  if ((await artZeile(page).count()) === 0) {
    neu = true;
    await page.getByRole("button", { name: "Neue Beitragsart" }).click();
    const fenster = blatt(page);
    // Ohne Code und Namen bleibt der Knopf gesperrt und sagt, warum.
    await expect(fenster.getByRole("button", { name: "Beitragsart anlegen" })).toBeDisabled();
    await fenster.getByLabel("Code").fill(ART.code);
    await fenster.getByLabel("Name").fill(ART.name);
    await fenster.getByRole("button", { name: "Beitragsart anlegen" }).click();
    await expect(erfolg(page)).toHaveText("Beitragsart angelegt.", { timeout: 20_000 });
  }
  await expect(artZeile(page)).toHaveCount(1);

  if ((await artZeile(page).locator(".statusmarke", { hasText: "still" }).count()) > 0) {
    const fenster = await artOeffnen(page);
    await fenster.getByRole("button", { name: "Wieder anbieten" }).click();
    await expect(erfolg(page)).toHaveText("Beitragsart ist wieder verfügbar.", { timeout: 20_000 });
  }
  return neu;
}

/** Einem Mitglied für ein Jahr eine Beitragsart zuordnen (Mitglied › Beiträge). */
async function beitragZuordnen(page: Page, adresse: string, jahr: number, art: RegExp) {
  await page.goto(`${adresse}?teil=beitraege&jahr=${jahr}`);
  const karte = page.locator('section[aria-label="Beitragsarten"]');
  await expect(karte.getByRole("heading", { name: `Beiträge ${jahr}` })).toBeVisible();
  await karte.getByRole("button", { name: "Beitragsart zuordnen" }).click();
  const auswahl = karte.getByLabel("Beitragsart");
  const wert = await auswahl.locator("option", { hasText: art }).first().getAttribute("value");
  await auswahl.selectOption(wert!);
  await karte.getByRole("button", { name: "Zuordnen" }).click();
  await expect(erfolgIn(karte)).toContainText("zugeordnet", { timeout: 20_000 });
}

/** Eine Gläubiger-IBAN, falls keine gesetzt ist: ohne sie entsteht keine Bankdatei. Der Seed setzt eine. */
async function setzeGlaeubigerIban() {
  const supabase = await alsKonto(NUTZER.admin);
  const { data } = await supabase.from("einstellungen").select("wert").eq("schluessel", "sepa.glaeubiger_iban").maybeSingle();
  if (!data?.wert) {
    const { error } = await supabase.rpc("einstellungen_setzen", {
      p_werte: { "sepa.glaeubiger_iban": "DE89370400440532013000" },
    });
    expect(error).toBeNull();
  }
}

/**
 * Einen Einzug nur aus „Sonstiges“ anlegen und auf seiner Seite landen.
 * Die anderen Arten bleiben draußen; so kommen sich die Tests nicht in die Quere.
 */
async function einzugAusSonstigem(page: Page): Promise<string> {
  await page.goto("/admin/finanzen/einzuege/neu");
  await expect(page.getByRole("heading", { name: "Einzug vorbereiten" })).toBeVisible();
  for (const box of await page.getByRole("checkbox").all()) {
    if (await box.isChecked()) await box.uncheck();
  }
  await page.getByRole("checkbox", { name: /Sonstiges/ }).first().check();
  const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
  await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });

  await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
  await page.getByRole("dialog", { name: "Rückfrage" }).getByRole("button", { name: "Ja, ankündigen" }).click();
  await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });
  await expect(page.locator(".lauf-arten .statusmarke")).toHaveText("Angekündigt");
  return page.url().split("/").pop()!;
}

test.describe("Kasse: Beitragsarten und Jahresbeiträge", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("Beitragsart anlegen, ändern, Preis setzen, stilllegen und wieder anbieten", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await beitragsartBereitstellen(page);
    const jahr = diesesJahr();
    const stempel = `ZZTest Lauf ${Date.now().toString().slice(-8)}`;

    // Ändern: der Code steht fest, Name und Beschreibung lassen sich pflegen.
    let fenster = await artOeffnen(page);
    await expect(fenster.getByLabel("Code")).toBeDisabled();
    await expect(fenster.getByLabel("Code")).toHaveValue(ART.code);
    await fenster.getByLabel("Beschreibung").fill(stempel);
    await fenster.getByRole("button", { name: "Änderungen speichern" }).click();
    await expect(erfolg(page)).toHaveText("Beitragsart gespeichert.", { timeout: 20_000 });
    await page.reload();
    fenster = await artOeffnen(page);
    await expect(fenster.getByLabel("Beschreibung")).toHaveValue(stempel);

    // Preis: Unsinn lehnt schon das Blatt ab, ein Betrag fürs Folgejahr steht danach in der Zeile.
    await expect(fenster.getByLabel("Gilt ab Jahr")).toHaveValue(String(jahr + 1));
    await fenster.getByLabel("Jahresbeitrag").fill("viel");
    await fenster.getByRole("button", { name: "Preis setzen" }).click();
    await expect(page.locator(".hinweis.fehler")).toContainText("kein gültiger Betrag");
    const cent = Date.now() % 90 + 10;
    await fenster.getByLabel("Jahresbeitrag").fill(`123,${cent}`);
    await fenster.getByRole("button", { name: "Preis setzen" }).click();
    await expect(erfolg(page)).toHaveText(`Preis ab ${jahr + 1} gesetzt.`, { timeout: 20_000 });
    await expect(artZeile(page)).toContainText(new RegExp(`123,${cent}\\s€ ab ${jahr + 1}`));

    // Stilllegen und wieder anbieten: die Marke in der Zeile zeigt den Stand.
    fenster = await artOeffnen(page);
    await fenster.getByRole("button", { name: "Stilllegen" }).click();
    await expect(erfolg(page)).toContainText("Beitragsart stillgelegt.", { timeout: 20_000 });
    await expect(artZeile(page).locator(".statusmarke")).toHaveText("still");

    fenster = await artOeffnen(page);
    await fenster.getByRole("button", { name: "Wieder anbieten" }).click();
    await expect(erfolg(page)).toHaveText("Beitragsart ist wieder verfügbar.", { timeout: 20_000 });
    await expect(artZeile(page).locator(".statusmarke")).toHaveCount(0);
  });

  test("Jahresbeiträge: fehlende Forderungen nachziehen, ein zweites Mal nicht, als bezahlt vermerken", async ({ page }) => {
    test.setTimeout(120_000);
    const nachname = testName("Jahresbeitrag");
    const jahr = diesesJahr();
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);
    await beitragZuordnen(page, adresse, jahr, /Erwachsener/);

    // Die Karte nennt, was zum heutigen Tag fehlt, und fragt mit Anzahl und Summe nach.
    await page.goto(`/admin/finanzen?abschnitt=beitraege&jahr=${jahr}`);
    await expect(page.getByRole("heading", { name: `Beitragslauf ${jahr}` })).toBeVisible();
    const karte = page.locator("section.karte", { hasText: "Forderungen erzeugen" });
    const bestaetigen = karte.getByRole("button", { name: /^\d+ Forderung(en)? über [\d.]+,\d\d\s€ erzeugen$/ });

    await karte.getByRole("button", { name: "Jetzt nachziehen" }).click();
    await expect(bestaetigen).toBeVisible();
    await karte.getByRole("button", { name: "Doch nicht" }).click();
    await expect(bestaetigen).toHaveCount(0);

    await karte.getByRole("button", { name: "Jetzt nachziehen" }).click();
    await bestaetigen.click();
    await expect(erfolgIn(karte)).toContainText(/^\d+ Forderung(en)? erzeugt/, { timeout: 20_000 });

    // Ein zweiter Lauf fände nichts mehr: die Karte bietet ihn gar nicht erst an.
    await page.reload();
    await expect(karte).toContainText(`Für ${jahr} ist alles berechnet`);
    await expect(karte.getByRole("button", { name: "Jetzt nachziehen" })).toHaveCount(0);

    // Die Forderung steht offen in den Finanzen, mit dem Jahr als Zeitraum.
    let fenster = await forderungOeffnen(page, { art: "beitrag", stand: "offen" }, nachname);
    await expect(fenster.getByRole("list", { name: "Verlauf" })).toBeVisible();
    await expect(fenster).toContainText(String(jahr));
    await expect(fenster.locator(".statusmarke").first()).toHaveText("Offen");

    // Überwiesen statt eingezogen: von Hand als bezahlt vermerken.
    await forderungErledigen(fenster, "bezahlt");
    await expect(erfolgIn(fenster)).toBeVisible({ timeout: 20_000 });

    // Bezahltes zeigt nur noch den Verlauf - kein zweites Abhaken, kein Erlassen.
    fenster = await forderungOeffnen(page, { art: "beitrag", stand: "bezahlt" }, nachname);
    await expect(fenster.locator(".statusmarke").first()).toHaveText("Bezahlt");
    await expect(fenster.getByRole("radio")).toHaveCount(0);
    await expect(fenster.getByRole("button", { name: "Übernehmen" })).toHaveCount(0);
    await mitgliedBeenden(page, adresse, nachname);
  });
});

test.describe("Arbeitsdienst", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  /** Das Feld der Test-Beitragsart unter Einstellungen › Arbeitsdienst. */
  function sollFeld(page: Page, jahr: number): Locator {
    return page.getByRole("region", { name: `Soll je Beitragsart ${jahr}` }).getByLabel(`Soll-Stunden für ${ART.name}`);
  }

  /** Das Soll steht in den Einstellungen (Board: „Soll je Beitragsart“ im Kopf führt dorthin). */
  async function sollSetzen(page: Page, jahr: number, stunden: string) {
    await page.goto(`/admin/einstellungen/arbeitsdienst?jahr=${jahr}`);
    const karte = page.getByRole("region", { name: `Soll je Beitragsart ${jahr}` });
    if ((await sollFeld(page, jahr).inputValue()) === stunden) return;
    await sollFeld(page, jahr).fill(stunden);
    await karte.getByRole("region", { name: "Ungespeicherte Änderungen" }).getByRole("button", { name: "Speichern" }).click();
    await expect(erfolg(page)).toHaveText("Das Soll ist gespeichert.", { timeout: 20_000 });
    await page.reload();
    await expect(sollFeld(page, jahr)).toHaveValue(stunden, { timeout: 20_000 });
  }

  test("Soll: scheitert eine Beitragsart nach einer gespeicherten, bleiben Fehler und Eingabe stehen", async ({ page }) => {
    test.setTimeout(90_000);
    const jahr = diesesJahr();
    await anmelden(page, NUTZER.admin);
    await beitragsartBereitstellen(page);
    await page.goto(`/admin/einstellungen/arbeitsdienst?jahr=${jahr}`);
    const karte = page.getByRole("region", { name: `Soll je Beitragsart ${jahr}` });
    const leiste = karte.getByRole("region", { name: "Ungespeicherte Änderungen" });
    // Die erste Beitragsart wird gespeichert, die Test-Beitragsart danach scheitert (über 200 Stunden).
    const erste = karte.getByRole("spinbutton").first();
    test.skip((await erste.getAttribute("aria-label")) === `Soll-Stunden für ${ART.name}`, "Test-Beitragsart steht vorn");
    const vorher = await erste.inputValue();
    await erste.fill(String(Number(vorher) + 0.5));
    await sollFeld(page, jahr).evaluate((el) => el.removeAttribute("max"));
    await sollFeld(page, jahr).fill("300");
    await leiste.getByRole("button", { name: "Speichern" }).click();
    await expect(karte.locator(".hinweis.fehler")).toContainText(`${ART.name}:`, { timeout: 20_000 });
    // Auch nachdem die Seite die gespeicherte erste Beitragsart neu geladen hat
    await page.waitForTimeout(1500);
    await expect(karte.locator(".hinweis.fehler")).toContainText(`${ART.name}:`);
    await expect(sollFeld(page, jahr)).toHaveValue("300");

    // Aufräumen: erste Beitragsart zurück, die Test-Beitragsart unverändert
    await page.goto(`/admin/einstellungen/arbeitsdienst?jahr=${jahr}`);
    await erste.fill(vorher);
    await leiste.getByRole("button", { name: "Speichern" }).click();
    await expect(erfolg(page)).toBeVisible({ timeout: 20_000 });
  });

  test("Soll-Stunden setzen, Einsatz eintragen, Vorjahr abrechnen", async ({ page }) => {
    test.setTimeout(150_000);
    const nachname = testName("Dienst");
    const jahr = diesesJahr();
    const vorjahr = jahr - 1;

    await anmelden(page, NUTZER.admin);
    await beitragsartBereitstellen(page);

    // Der Knopf im Kopf des Arbeitsdienstes führt in die Einstellungen.
    await page.goto("/admin/arbeitsdienst");
    await page.getByRole("link", { name: "Soll je Beitragsart" }).click();
    await expect(page).toHaveURL(new RegExp(`/admin/einstellungen/arbeitsdienst\\?jahr=${jahr}$`));

    // Laufendes Jahr: Soll setzen und wieder auf 0.
    await sollSetzen(page, jahr, "5");
    await sollSetzen(page, jahr, "0");

    // Vorjahr
    await page.goto(`/admin/einstellungen/arbeitsdienst?jahr=${vorjahr}`);
    if ((await sollFeld(page, vorjahr).inputValue()) !== "6") await sollSetzen(page, vorjahr, "6");

    // Ein Mitglied mit dieser Beitragsart im Vorjahr schuldet die 6 Stunden.
    const adresse = await mitgliedAnlegen(page, nachname);
    await beitragZuordnen(page, adresse, vorjahr, new RegExp(ART.name));

    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}&stand=alle&q=${nachname}`);
    const zeile = zeileIn(page, `Arbeitsdienst ${vorjahr}`, nachname);
    await expect(zeile).toContainText("0 / 6 Std");
    await expect(zeile.locator(".betrag")).toHaveText("6 Std");

    // Einsatz eintragen rechts neben der Tabelle: das Jahr ergibt sich aus dem Tag.
    await zeile.getByRole("link").click();
    const mitglied = page.getByRole("complementary", { name: /^Arbeitsdienst von / });
    await expect(mitglied).toContainText(nachname);
    await mitglied.getByLabel("Stunden").fill("2");
    await mitglied.getByLabel("Am").fill(`${vorjahr}-06-14`);
    await mitglied.getByLabel("Was wurde gemacht").fill("ZZTest Platzaufbau");
    await mitglied.getByRole("button", { name: "Eintragen" }).click();
    await expect(erfolg(page)).toHaveText("2 Stunden eingetragen.", { timeout: 20_000 });
    await expect(zeile).toContainText("2 / 6 Std");
    await expect(zeile.locator(".betrag")).toHaveText("4 Std");
    await expect(mitglied.getByRole("list", { name: "Einsätze" })).toContainText("ZZTest Platzaufbau");

    // Jahresausgleich: erst die Rückfrage, dann wird aus den vier Stunden eine Forderung.
    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}`);
    const ausgleich = page.getByRole("region", { name: `Jahresausgleich ${vorjahr}` });
    const bestaetigen = ausgleich.getByRole("button", { name: /^\d+ Forderung(en)? über [\d.]+,\d\d\s€ erzeugen$/ });
    await ausgleich.getByRole("button", { name: "Jahr abrechnen …" }).click();
    await expect(bestaetigen).toBeVisible();
    await ausgleich.getByRole("button", { name: "Doch nicht" }).click();
    await expect(bestaetigen).toHaveCount(0);
    await ausgleich.getByRole("button", { name: "Jahr abrechnen …" }).click();
    await bestaetigen.click();
    await expect(erfolg(page)).toContainText(/^\d+ Mitglied(er)? abgerechnet, \d+ Forderung(en)? entstanden\.$/, {
      timeout: 20_000,
    });
    await expect(ausgleich).toContainText(`Für ${vorjahr} ist bereits alles abgerechnet.`);

    // Abgerechnet heißt eingefroren: das Mitglied nimmt keinen Einsatz mehr an.
    await page.goto(`/admin/arbeitsdienst?jahr=${vorjahr}&stand=alle&q=${nachname}`);
    await expect(zeile.locator(".statusmarke")).toHaveText("abgerechnet");
    await expect(page.getByRole("complementary", { name: /^Arbeitsdienst von / }).getByRole("button", { name: "Eintragen" })).toHaveCount(0);

    // Die Forderung steht in der Kasse und nennt die fehlenden Stunden.
    const fenster = await forderungOeffnen(page, { art: "arbeitsdienst", stand: "offen" }, nachname);
    await expect(fenster).toContainText(`Arbeitsdienst ${vorjahr}: 4 von 6 Stunden nicht geleistet`);

    // Aufräumen: Forderung erlassen, Mitglied archivieren und anonymisieren.
    await forderungErledigen(fenster, "erlassen");
    await expect(erfolgIn(fenster)).toContainText("erlassen", { timeout: 20_000 });
    await mitgliedBeenden(page, adresse, nachname);
  });
});

test.describe("Einzug: verwerfen, abbrechen, abschließen", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");

  test("eine Lastschrift verwerfen, den leeren Einzug abbrechen", async ({ page }) => {
    const beschreibung = `ZZTest Sonstiges Entfernen ${Date.now().toString().slice(-6)}`;
    await anmelden(page, NUTZER.admin);
    await forderungAnlegen(page, { mitglied: ZAHLERIN, art: "sonstiges", betrag: "11,30", beschreibung });
    await einzugAusSonstigem(page);

    // Bis zur Bankdatei lässt sich eine Lastschrift verwerfen; ihre Forderungen sind dann wieder offen.
    await page.getByRole("button", { name: `${ZAHLERIN}: Lastschrift verwerfen` }).click();
    await blatt(page).getByRole("button", { name: "Lastschrift verwerfen" }).click();
    await expect(erfolg(page)).toHaveText("Die Lastschrift ist verworfen. Ihre Forderungen sind wieder offen.", {
      timeout: 20_000,
    });

    // Ein Einzug wird nicht gelöscht, sondern abgebrochen; er bleibt als Beleg stehen.
    await page.getByRole("button", { name: "Einzug abbrechen" }).click();
    await blatt(page).getByRole("button", { name: "Einzug abbrechen" }).click();
    await expect(page.locator(".lauf-arten .statusmarke")).toHaveText("Abgebrochen", { timeout: 20_000 });

    // Die Forderung ist wieder da und nicht mehr angekündigt. Aufräumen: erlassen.
    const fenster = await forderungOeffnen(page, { art: "sonstiges", stand: "offen" }, beschreibung);
    await forderungErledigen(fenster, "erlassen");
    await expect(erfolgIn(fenster)).toContainText("erlassen", { timeout: 20_000 });
  });

  test("nach der Frist schließt sich der Einzug selbst: die Forderung gilt als bezahlt", async ({ page }) => {
    test.skip(!istLokalerStack(), "dreht den Abbuchungstag per psql zurück, nur gegen den lokalen Stack");
    test.setTimeout(120_000);
    const beschreibung = `ZZTest Sonstiges Abschluss ${Date.now().toString().slice(-6)}`;
    await setzeGlaeubigerIban();
    await anmelden(page, NUTZER.admin);
    await forderungAnlegen(page, { mitglied: ZAHLERIN, art: "sonstiges", betrag: "9,40", beschreibung });
    const id = await einzugAusSonstigem(page);

    const marke = page.locator(".lauf-arten .statusmarke");
    const rueckfrage = page.getByRole("dialog", { name: "Rückfrage" });
    await page.getByRole("button", { name: "Bankdatei erzeugen" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, Bankdatei erzeugen" }).click();
    await expect(marke).toHaveText("Bankdatei erzeugt", { timeout: 20_000 });
    await page.getByRole("button", { name: "Als eingereicht vermerken" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, eingereicht" }).click();
    await expect(marke).toHaveText("Eingereicht", { timeout: 20_000 });

    // Einen Knopf zum Abschließen gibt es nicht: Der tägliche Lauf zieht die
    // Lastschriften ein, sobald die Bankarbeitstage nach dem Abbuchungstag
    // um sind. Die Zeit lässt sich nicht vorspulen, der Abbuchungstag schon:
    // zehn Wochen zurück, mit ausgesetzten Triggern nur für diese Zeile.
    await expect(page.getByRole("button", { name: /Abschließen/ })).toHaveCount(0);
    sqlLokal(
      `begin;
       set local session_replication_role = replica;
       update public.einzuege set einzugstag = (now() at time zone 'Europe/Berlin')::date - 70
        where id = '${id}';
       commit;
       select private.geld_taeglich();`,
      "Der Abbuchungstag ließ sich nicht zurückdrehen",
    );
    await page.reload();
    await expect(marke).toHaveText("Abgeschlossen");
    await expect(zeileIn(page, "Je Zahler", ZAHLERIN).locator(".statusmarke")).toHaveText("Eingezogen");

    // Die Forderung ist damit bezahlt.
    const fenster = await forderungOeffnen(page, { art: "sonstiges", stand: "bezahlt" }, beschreibung);
    await expect(fenster.locator(".statusmarke").first()).toHaveText("Bezahlt");
  });
});

test.describe("Getränkemonat", () => {
  test.skip(!NUTZER.admin || !PASSWORT, "Testkonten fehlen in .env.local");
  test.skip(!istLokalerStack(), "legt einen vergangenen Monat per psql an, nur gegen den lokalen Stack");

  /**
   * Der Monat der Tests: sechs Monate zurück. Der Seed bucht nur die letzten
   * 40 Tage, dort steht also sonst nichts. Abrechnen geht je Monat genau
   * einmal - deshalb räumt der Test seinen Monat vorher und
   * nachher per psql weg, sonst liefe er nur ein einziges Mal.
   */
  function testmonat(): { jahr: number; monat: number; label: string; erster: string; titel: string; name: string } {
    const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
    const d = new Date(Date.UTC(Number(heute.slice(0, 4)), Number(heute.slice(5, 7)) - 1 - 6, 15));
    const jahr = d.getUTCFullYear();
    const monat = d.getUTCMonth() + 1;
    return {
      jahr,
      monat,
      label: `${jahr}-${String(monat).padStart(2, "0")}`,
      erster: `${jahr}-${String(monat).padStart(2, "0")}-01`,
      titel: new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric", timeZone: "UTC" }).format(d),
      name: new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "UTC" }).format(d),
    };
  }

  /**
   * Abgerechnete Monate und ihre Entnahmen schützen Trigger; für den
   * Testmonat sind sie ausgesetzt (session_replication_role).
   */
  function wegraeumen(m: { erster: string }) {
    sqlLokal(
      `begin;
       set local session_replication_role = replica;
       delete from public.forderungen
        where id in (select forderung_id from public.entnahmen where monat = '${m.erster}' and forderung_id is not null);
       delete from public.entnahmen where monat = '${m.erster}';
       delete from public.abrechnungsmonate where monat = '${m.erster}';
       commit;`,
      "Der Testmonat ließ sich nicht wegräumen",
    );
  }

  test("Monat in einem Schritt abrechnen, die Forderung steht in der Kasse", async ({ page }) => {
    const m = testmonat();
    wegraeumen(m);
    // Zwei Entnahmen der Zahlerin mitten im Testmonat. Der Trigger lässt
    // keine Buchung in einen vergangenen Monat zu; für diese Zeile ist er aus.
    sqlLokal(
      `begin;
       set local session_replication_role = replica;
       insert into public.entnahmen (person_id, getraenk_id, menge, einzelpreis_cent, quelle, monat, angelegt_am)
       select '${PERSON_ID.vorstand}', g.id, 2, 150, 'theke', '${m.erster}',
              make_timestamptz(${m.jahr}, ${m.monat}, 15, 18, 0, 0, 'Europe/Berlin')
         from (select id from public.getraenke order by position, name limit 1) g;
       commit;`,
      "Der Testmonat ließ sich nicht anlegen",
    );

    try {
      await anmelden(page, NUTZER.admin);
      // Die Getränkemonate stehen unter Finanzen (Board: Finanzen › Getränkemonate).
      await page.goto("/admin/getraenke");
      const zeile = zeileIn(page, "Getränkemonate", m.titel);
      await expect(zeile).toContainText("1 Entnahmen · 1 Mitglieder");
      await expect(zeile).toContainText(/3,00\s€/);

      // Ein Knopf statt „Monat schließen“ und „Forderungen erzeugen“ (TCM-66).
      await zeile.getByRole("button", { name: /Abrechnen$/ }).click();
      const fenster0 = blatt(page);
      await expect(fenster0.getByRole("button", { name: "Monat schließen" })).toHaveCount(0);
      await expect(fenster0.getByRole("button", { name: "Forderungen erzeugen" })).toHaveCount(0);
      await fenster0.getByRole("button", { name: `${m.name} abrechnen`, exact: true }).click();

      // Erst eine Rückfrage mit Mitgliedern und Summe; Abbrechen rechnet nichts ab.
      const rueckfrage = page.locator("dialog.rueckfrage-blatt", { hasText: "Mit dem Abrechnen" });
      await expect(rueckfrage).toContainText("1 Mitglied, 3,00");
      await expect(rueckfrage).toContainText(
        `Mit dem Abrechnen nimmt die Theke für ${m.name} nichts mehr an, und für jedes Mitglied entsteht eine Forderung. Abgebucht wird erst mit dem Einzug.`,
      );
      await rueckfrage.getByRole("button", { name: "Abbrechen" }).click();
      await expect(rueckfrage).toHaveCount(0);
      await expect(zeile).not.toContainText("Forderungen");

      await fenster0.getByRole("button", { name: `${m.name} abrechnen`, exact: true }).click();
      await rueckfrage.getByRole("button", { name: "Ja, abrechnen" }).click();
      // Bis W2 die Karte auf monatslaufStarten umstellt, meldet der Alias den Monatslauf.
      await expect(erfolg(page)).toBeVisible({ timeout: 20_000 });
      await expect(zeile).toContainText("1 Forderungen");

      // Die Forderung nennt Monat und Entnahmen; als Nächstes steht der Einzug an.
      await zeile.getByRole("button", { name: /Einziehen$/ }).click();
      await expect(blatt(page).getByRole("link", { name: "Einzug vorbereiten" })).toHaveAttribute(
        "href",
        // Seit dem Umbau wählt ?art= die Art vor (W5); die Karte stellt W2 um.
        new RegExp(`/admin/finanzen/einzuege/neu\\?art=getraenke`),
      );
      const fenster = await forderungOeffnen(page, { art: "getraenke", stand: "offen" }, `${m.label} (1 Entnahmen)`);
      await expect(fenster).toContainText(ZAHLERIN);
      await expect(fenster.locator(".fz-betrag")).toHaveText(/3,00\s€/);
    } finally {
      wegraeumen(m);
    }
  });
});
