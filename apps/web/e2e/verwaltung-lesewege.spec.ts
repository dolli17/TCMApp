import { expect, test, type Locator, type Page } from "@playwright/test";
import { aktionenHalten, anmelden, erfolgIn, NUTZER, PASSWORT, testName } from "./hilfen";
import { istLokalerStack, sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto, blatt, diesesJahr, mitgliedLoeschen, zeileIn } from "./verwaltung-hilfen";

/**
 * Was die Datenbank schon konnte, die Verwaltung aber nirgends anbot
 * (TCM-134): Schlüssel und Pfand, Sperre eines Mandats, Beitragsgemeinschaft,
 * Zahlung zurücknehmen, Anteil im Eintrittsjahr und Rechtstexte.
 */

const tag = (versatz: number) =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date(Date.now() + versatz * 86_400_000));
const heute = () => tag(0);

/** Ein Mitglied ohne Zugang, Eintritt 2020, über person_anlegen. */
async function mitglied(nachname: string, vorname = "Test"): Promise<{ id: string; adresse: string }> {
  const supabase = await alsKonto(NUTZER.admin);
  const { data, error } = await supabase.rpc("person_anlegen", {
    p_daten: { vorname, nachname, geschlecht: "divers", geburtsdatum: "1990-05-17" },
    p_mitgliedschaft: { beginn: "2020-01-01" },
  });
  if (error) throw error;
  return { id: data, adresse: `/admin/mitglieder/${data}` };
}

function rueckfrage(page: Page, name: string): Locator {
  return page.getByRole("dialog", { name });
}

test.describe("Verwaltung: Schlüssel, Geld und Rechtstexte", () => {
  test.skip(!NUTZER.admin || !PASSWORT || !istLokalerStack(), "Braucht den lokalen Stack und die Testkonten");
  test.beforeEach(async ({ page }) => { await anmelden(page, NUTZER.admin); });

  test("Schlüssel ausgeben, zurücknehmen und den Hinweis in der Liste abhaken", async ({ page }) => {
    const nachname = testName("Schluessel");
    const { adresse } = await mitglied(nachname);
    await page.goto(`${adresse}?teil=mitgliedschaft`);
    const karte = page.getByRole("region", { name: "Schlüssel", exact: true });
    await expect(karte).toContainText("Kein Schlüssel ausgegeben.");

    // Mit Pfand: Es entsteht eine Forderung, beim Zurücknehmen fällt sie weg.
    await karte.getByRole("button", { name: "Schlüssel ausgeben" }).click();
    await expect(blatt(page)).toContainText(/Der Verein fordert 50,00\s€ Schlüsselpfand, fällig heute\./);
    await blatt(page).getByRole("button", { name: "Ausgeben", exact: true }).click();
    await expect(blatt(page)).toHaveCount(0);
    await expect(karte).toContainText("Schlüssel ausgegeben, Pfand noch offen.");
    await karte.getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    const zurueck = rueckfrage(page, "Schlüssel zurücknehmen?");
    await expect(zurueck).toContainText("Das offene Pfand wird storniert.");
    // Erst beim zweiten Mal klappt es: Der Fehler des ersten Versuchs geht damit.
    const fehler = page.locator(".toast-ort .hinweis.fehler"), aktion = await aktionenHalten(page);
    await zurueck.getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    await aktion.verliere();
    await expect(fehler).toContainText("Es kam keine Antwort.");
    await karte.getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    await zurueck.getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    await aktion.antworte();
    await expect(karte).toContainText("Kein Schlüssel ausgegeben.");
    await expect(fehler).toHaveCount(0);
    await page.unrouteAll({ behavior: "wait" });

    // Altbestand: keine Forderung, beim Zurücknehmen bleibt ein Hinweis.
    await karte.getByRole("button", { name: "Schlüssel ausgeben" }).click();
    await blatt(page).getByText("Pfand schon vor der App bezahlt").click();
    await expect(blatt(page)).toContainText("Es entsteht keine Forderung.");
    await blatt(page).getByRole("button", { name: "Ausgeben", exact: true }).click();
    await expect(karte).toContainText("Schlüssel ausgegeben, Pfand schon vor der App bezahlt.");
    await karte.getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    await rueckfrage(page, "Schlüssel zurücknehmen?").getByRole("button", { name: "Schlüssel zurücknehmen" }).click();
    await expect(karte).toContainText("Pfand zurückzahlen");

    // Die Aufgabe auf der Startseite führt zur Liste, dort wird abgehakt.
    await page.goto("/admin");
    await page.locator('a[href="/admin/mitglieder/pfand"]').first().click();
    await expect(page.getByRole("heading", { name: "Schlüsselpfand", level: 1 })).toBeVisible();
    const zeile = zeileIn(page, "Hinweise zum Schlüsselpfand", nachname);
    await expect(zeile).toContainText(/Pfand zurückzahlen · 50,00\s€/);
    // Die Rückfrage geht auch bei einem Fehler zu. Der Grund kommt als Toast: Über einer langen Liste sähe ihn niemand.
    const abhaken = async () => {
      await zeile.getByRole("button", { name: `Hinweis zu Test ${nachname} abhaken` }).click();
      await rueckfrage(page, "Hinweis abhaken?").getByRole("button", { name: "Abhaken" }).click();
    };
    const inDerListe = await aktionenHalten(page);
    await abhaken();
    await inDerListe.verliere();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(fehler).toContainText("Es kam keine Antwort.");
    await expect(page.locator(".hinweis.fehler")).toHaveCount(1);
    await abhaken();
    await inDerListe.antworte();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(zeile).toHaveCount(0);
    await expect(fehler).toHaveCount(0);
    await page.unrouteAll({ behavior: "wait" });

    await mitgliedLoeschen(page, adresse, nachname);
  });

  test("die Sperre eines Mandats aufheben", async ({ page }) => {
    const nachname = testName("Sperre");
    const { id, adresse } = await mitglied(nachname);
    const supabase = await alsKonto(NUTZER.admin);
    const { error } = await supabase.rpc("mandat_erfassen", {
      p_person: id, p_iban: "DE89370400440532013000", p_inhaber: `Test ${nachname}`, p_erteilt_am: heute(),
    });
    expect(error).toBeNull();
    // Gesperrt wird sonst nur mit einer Rückgabe der Bank.
    sqlLokal(
      `update public.mandate set stand = 'gesperrt', gesperrt_am = now(), sperrgrund = 'Konto erloschen (AC04)' where person_id = '${id}';`,
      "Mandat sperren",
    );

    await page.goto(`${adresse}?teil=bank`);
    const karte = page.getByRole("region", { name: "Bankverbindung und Mandat" });
    await expect(karte).toContainText("Konto erloschen (AC04)");
    await karte.getByRole("button", { name: "Sperre aufheben" }).click();
    await rueckfrage(page, "Sperre aufheben?").getByRole("button", { name: "Sperre aufheben" }).click();
    await expect(karte.getByRole("button", { name: "Sperre aufheben" })).toHaveCount(0);
    await expect(karte.getByRole("button", { name: "Widerrufen" })).toBeVisible();

    await mitgliedLoeschen(page, adresse, nachname);
  });

  test("eine Beitragsgemeinschaft bilden und auflösen", async ({ page }) => {
    const nachname = testName("Paar");
    const a = await mitglied(nachname, "Alex");
    const b = await mitglied(nachname, "Bo");

    await page.goto(`${a.adresse}?teil=beitraege`);
    const karte = page.getByRole("region", { name: "Beitragsarten", exact: true });
    await karte.getByRole("button", { name: "Beitragsgemeinschaft bilden" }).click();
    await expect(blatt(page)).toContainText(`Der Beitrag wechselt für beide zum 01.01.${diesesJahr() + 1}.`);
    const partner = await blatt(page).locator("datalist option").evaluateAll(
      (o, name) => o.map((x) => (x as HTMLOptionElement).value).find((v) => v.startsWith(name)), `Bo ${nachname}`);
    expect(partner).toBeTruthy();
    await blatt(page).getByLabel("Partner").fill(partner!);
    // Danach gibt es keine Beitragsart mehr zu wählen. Das Blatt zeigt trotzdem bis zum Schluss, was gewählt war.
    await page.evaluate(() => new MutationObserver(() => {
      if (document.querySelector("dialog[open]")?.textContent?.includes("Es gibt keine aktive")) document.body.dataset.leer = "";
    }).observe(document.body, { childList: true, subtree: true }));
    await blatt(page).getByRole("button", { name: "Beitragsgemeinschaft bilden" }).click();
    await expect(blatt(page)).toHaveCount(0);
    await expect(page.locator("body")).not.toHaveAttribute("data-leer");
    await expect(karte).toContainText(`Beitragsgemeinschaft mit Bo ${nachname}`);
    // In einer Gemeinschaft lehnt die Datenbank den einzelnen Wechsel ab.
    await expect(karte.getByRole("button", { name: /^Beitragsart (wechseln|zuordnen)$/ })).toHaveCount(0);

    await page.goto(`${b.adresse}?teil=beitraege`);
    await expect(karte).toContainText(`Beitragsgemeinschaft mit Alex ${nachname}`);
    await karte.getByRole("button", { name: "Beitragsgemeinschaft auflösen" }).click();
    await rueckfrage(page, "Beitragsgemeinschaft auflösen?").getByRole("button", { name: "Auflösen" }).click();
    await expect(karte.getByRole("button", { name: "Beitragsgemeinschaft bilden" })).toBeVisible();

    // Löschen geht erst, wenn der Arbeitsdienst abgerechnet ist; der Austritt
    // zu gestern nimmt beide sofort aus der Liste der Mitglieder.
    const supabase = await alsKonto(NUTZER.admin);
    for (const { id } of [a, b]) {
      const { data } = await supabase.from("mitgliedschaften").select("id").eq("person_id", id).single();
      const { error } = await supabase.rpc("mitgliedschaft_beenden", {
        p_id: data!.id, p_ende: tag(-1), p_grund: "Test",
      });
      expect(error).toBeNull();
    }
  });

  test("Kennzahlen wechseln den Stand ohne Neuladen", async ({ page }) => {
    await page.goto("/admin/finanzen");
    for (const stand of ["offen", "angekuendigt", "bezahlt"]) {
      await page.locator(`.stand-karte[href$="stand=${stand}"]`).click();
      await expect(page.getByRole("combobox", { name: "Stand", exact: true })).toHaveValue(stand);
      await expect(page.getByRole("combobox", { name: "Zeitraum" })).toHaveValue("");
    }
  });

  test("eine Zahlung zurücknehmen, vom Mitglied aus geöffnet", async ({ page }) => {
    const nachname = testName("Zahlung");
    const { id, adresse } = await mitglied(nachname);
    const supabase = await alsKonto(NUTZER.admin);
    const { data: forderung, error } = await supabase.rpc("forderung_anlegen", {
      p_person: id, p_art: "sonstiges", p_betrag_cent: 1250, p_bezeichnung: `${nachname} Rechnung`,
    });
    expect(error).toBeNull();

    await page.goto(`${adresse}?teil=forderungen`);
    await page.getByRole("link", { name: new RegExp(`${nachname} Rechnung`) }).click();
    const detail = page.getByRole("complementary", { name: `Forderung von Test ${nachname}` });
    await expect(detail).toBeVisible();
    await detail.getByRole("link", { name: `Test ${nachname}` }).click();
    await page.getByRole("navigation", { name: "Verlauf filtern" }).getByRole("link", { name: "Geld" }).click();
    await expect(page).toHaveURL(/verlauf=geld/);
    await page.getByRole("link", { name: "Zurück zu Forderungen" }).click();
    await expect(page).toHaveURL(`/admin/finanzen?abschnitt=forderungen&forderung=${forderung}&von=${id}`);
    await expect(detail).toContainText(`${nachname} Rechnung`);
    await expect(detail.getByRole("button", { name: "Zahlung zurücknehmen" })).toHaveCount(0);
    await detail.getByRole("button", { name: "Übernehmen" }).click();

    const zurueck = detail.getByRole("group", { name: "Zahlung zurücknehmen" });
    await expect(zurueck).toContainText("Danach ist die Forderung wieder offen.");
    await expect(zurueck.getByRole("button", { name: "Zahlung zurücknehmen" })).toBeDisabled();
    await zurueck.getByLabel("Grund").fill("falsche Person");
    await zurueck.getByRole("button", { name: "Zahlung zurücknehmen" }).click();
    await expect(erfolgIn(page).filter({ hasText: "Zahlung zurückgenommen." })).toBeVisible();
    await expect(detail.getByRole("list", { name: "Verlauf" })).toContainText("falsche Person");
    await expect(detail.locator(".fz-detail-kopf")).toContainText("Offen");

    // Ein Erlass geht denselben Weg zurück.
    await detail.getByRole("radio", { name: /^Erlassen/ }).check();
    await detail.getByLabel("Grund").fill("Kulanz");
    await detail.getByRole("button", { name: "Übernehmen" }).click();
    const erlass = detail.getByRole("group", { name: "Erlass zurücknehmen" });
    // Der Grund des Erlasses steht hier nicht schon drin.
    await expect(erlass.getByLabel("Grund")).toHaveValue("");
    await erlass.getByLabel("Grund").fill("doch fällig");

    // Inzwischen hat jemand anders den Erlass zurückgenommen und eine Überweisung gebucht: Die bleibt.
    for (const [rpc, p] of [
      ["zahlung_zuruecknehmen", { p_forderung: forderung!, p_grund: "Kollege" }],
      ["zahlung_erfassen", { p_forderung: forderung!, p_weg: "ueberweisung" }],
    ] as const) expect((await supabase.rpc(rpc, p)).error).toBeNull();
    await erlass.getByRole("button", { name: "Erlass zurücknehmen" }).click();
    await expect(detail).toContainText("Zu dieser Forderung gibt es inzwischen eine andere Buchung.");
    await expect(detail.locator(".fz-detail-kopf")).toContainText("Bezahlt");
    await zurueck.getByLabel("Grund").fill("Test");
    await zurueck.getByRole("button", { name: "Zahlung zurücknehmen" }).click();
    await expect(detail.locator(".fz-detail-kopf")).toContainText("Offen");
    await detail.getByRole("radio", { name: /^Stornieren/ }).check();
    await detail.getByLabel("Grund").fill("Test");
    await detail.getByRole("button", { name: "Übernehmen" }).click();
    await expect(detail.locator(".fz-detail-kopf")).toContainText("Storniert");
    await mitgliedLoeschen(page, adresse, nachname);
  });

  test("den Anteil im Eintrittsjahr setzen und wieder entfernen", async ({ page }) => {
    // „Trainer“ hat im Seed keine Staffel.
    const beschreibung = sqlWert("select coalesce(quote_literal(beschreibung), 'null') from public.beitragsarten where code = 'trainer'", "Beschreibung merken");
    const leeren = () => sqlLokal(
      `delete from public.beitragsstaffeln s using public.beitragsarten a where a.id = s.beitragsart_id and a.code = 'trainer';
       update public.beitragsarten set beschreibung = ${beschreibung} where code = 'trainer';`,
      "Staffel und Beschreibung wie im Seed",
    );
    leeren();
    try {
      await page.goto("/admin/einstellungen/beitraege");
      const zeile = zeileIn(page, "Beitragsarten", /^Trainer/);
      await zeile.getByRole("button").click();
      const staffel = blatt(page).getByRole("region", { name: "Anteil im Eintrittsjahr" });
      await staffel.getByRole("button", { name: "Zeile hinzufügen" }).click();
      const erste = staffel.getByRole("group", { name: "Zeile 1" });
      await erste.getByLabel("von Monat").selectOption({ label: "Juli" });
      await staffel.getByRole("button", { name: "Anteil speichern" }).click();
      await expect(staffel.getByRole("alert")).toHaveText("Der Anteil ist eine ganze Zahl zwischen 0 und 100.");
      await erste.getByLabel("Anteil in %").fill("50");
      await staffel.getByRole("button", { name: "Anteil speichern" }).click();
      await expect(erfolgIn(page)).toHaveText("Anteil im Eintrittsjahr gespeichert.");
      await expect(zeile).toContainText("Eintritt Juli bis Dezember: 50 %");

      // Eine entfernte Zeile ist eine Eingabe: Escape fragt nach, und eine
      // gespeicherte Beschreibung nimmt sie nicht mit. Die Meldung steht im Blatt.
      await zeile.getByRole("button").click();
      await staffel.getByRole("button", { name: "Zeile 1 entfernen" }).click();
      await page.keyboard.press("Escape");
      await rueckfrage(page, "Eingaben verwerfen?").getByRole("button", { name: "Weiter bearbeiten" }).click();
      await blatt(page).getByLabel("Beschreibung").fill("ZZTest Beschreibung");
      await blatt(page).getByRole("button", { name: "Änderungen speichern" }).click();
      await expect(blatt(page).getByRole("status")).toHaveText("Beitragsart gespeichert.");
      await expect(staffel.getByRole("group", { name: "Zeile 1" })).toHaveCount(0);
      // Die Beschreibung ist gespeichert, offen ist nichts mehr: Das Blatt schließt.
      await staffel.getByRole("button", { name: "Anteil speichern" }).click();
      await expect(blatt(page)).toHaveCount(0);
      await expect(zeile).not.toContainText("Eintritt Juli");
    } finally {
      leeren();
    }
  });

  test("Rechtstexte: neue Fassung veröffentlichen und berichtigen", async ({ page }) => {
    const zuruecksetzen = () => sqlLokal(
      `begin;
       delete from public.rechtstexte where code = 'beitragsordnung' and fassung > 1;
       update public.rechtstexte set aktiv = true where code = 'beitragsordnung' and fassung = 1;
       commit;`,
      "Beitragsordnung wie im Seed",
    );
    zuruecksetzen();
    try {
      await page.goto("/admin/einstellungen/rechtstexte");
      const ordnung = page.getByRole("list", { name: "Beitragsordnung" });
      await ordnung.getByRole("button", { name: "Beitragsordnung: Neue Fassung" }).click();
      const marke = testName("Text");
      await blatt(page).getByLabel("Text").fill(`## ${marke}\nDas gilt:\n- erster Punkt\n- **zweiter** Punkt`);

      // Ohne Speichern schließt Escape das Blatt nicht still, auch nach einer abgebrochenen Rückfrage.
      await blatt(page).getByRole("button", { name: "Veröffentlichen" }).click();
      const frage = rueckfrage(page, "Neue Fassung veröffentlichen?");
      await frage.getByRole("button", { name: "Abbrechen" }).click();
      await page.keyboard.press("Escape");
      await rueckfrage(page, "Eingaben verwerfen?").getByRole("button", { name: "Weiter bearbeiten" }).click();

      await blatt(page).getByRole("button", { name: "Veröffentlichen" }).click();
      await frage.getByRole("button", { name: "Veröffentlichen" }).click();
      await expect(erfolgIn(page)).toHaveText("Die neue Fassung gilt jetzt.");
      const gilt = ordnung.getByRole("listitem").filter({ hasText: "gilt" });
      await expect(gilt).toContainText("Fassung 2");
      await expect(gilt).toContainText("Niemand hat zugestimmt");
      await expect(ordnung.getByRole("listitem").filter({ hasText: "Fassung 1" })).toContainText("früher");

      await ordnung.getByRole("button", { name: "Beitragsordnung: Text bearbeiten" }).click();
      await blatt(page).getByLabel("Titel").fill("Beitragsordnung ZZTest");
      await blatt(page).getByRole("button", { name: "Speichern" }).click();
      await expect(erfolgIn(page)).toHaveText("Text gespeichert.");
      // Wer Fassung 2 noch vor sich hat, soll nicht dem geänderten Text zustimmen.
      await expect(gilt).toContainText("Fassung 3");
      await gilt.getByRole("button").click();
      await expect(blatt(page).getByRole("heading", { name: marke })).toBeVisible();
      await expect(blatt(page).locator("article li")).toHaveCount(2);
      await expect(blatt(page).locator("article p")).toHaveText("Das gilt:");

      // Auch die öffentliche Seite zeigt sofort den neuen Text.
      await page.goto("/beitragsordnung");
      await expect(page.getByRole("heading", { name: "Beitragsordnung ZZTest." })).toBeVisible();
    } finally {
      zuruecksetzen();
    }
  });
});
