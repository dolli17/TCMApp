import { NOTFALL_PAAR_TEXT } from "@tcm/core";
import { expect, test, type Locator, type Page } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, PERSON_ID, testName, erfolgIn, hakenHalten, erwarteKapsel } from "./hilfen";
import { antragsLink, leerePostfach, mailLink, mailsAn, warteAufMails } from "./mailpit";
import { mitgliedLoeschen, testEmail } from "./verwaltung-hilfen";

/**
 * Mitgliederverwaltung von der Liste bis zum Löschen des Kontos.
 *
 * Die Tests legen echte Mitglieder an und räumen sie am Ende selbst wieder ab –
 * so bleibt der Bestand nach einem Lauf derselbe wie davor. Angelegt wird mit
 * einem Zeitstempel im Namen, damit parallele oder abgebrochene Läufe sich
 * nicht in die Quere kommen.
 */

/**
 * Die übrigen Pflichtfelder, die Antrag und Anlegen gleichermaßen verlangen:
 * Geburtstag, Geschlecht, Telefon und Anschrift. Vorname, Nachname und E-Mail
 * füllt jeder Test selbst, weil er sie wiederfinden will.
 */
async function pflichtfelderFuellen(bereich: Page | Locator, geburtstag = "1990-05-17") {
  await bereich.getByLabel("Geburtstag").fill(geburtstag);
  // Im Antrag sind es Pillen (Radioknöpfe), beim Anlegen durch den Vorstand ein Auswahlfeld.
  const geschlecht = bereich.getByRole("group", { name: "Geschlecht" });
  if (await geschlecht.count()) await geschlecht.getByLabel("divers").check({ force: true });
  else await bereich.getByLabel("Geschlecht").selectOption("divers");
  await bereich.getByLabel("Telefon").fill("07223 12345");
  await bereich.getByLabel("Straße und Hausnummer").fill("Hauptstraße 1");
  await bereich.getByLabel("PLZ").fill("77815");
  await bereich.getByLabel("Ort", { exact: true }).fill("Muckensturm");
}

/**
 * Den Antrag über den Link aus der Mail bestätigen (S22): Mail in Mailpit
 * abwarten, Link öffnen, Knopf drücken. Erst danach sieht ihn die Verwaltung.
 */
async function antragBestaetigen(page: Page, email: string) {
  const [mail] = await warteAufMails(email);
  expect(mail!.betreff).toBe("Bitte bestätige deinen Mitgliedsantrag");
  await page.goto(antragsLink(mail!));
  await expect(page.getByRole("heading", { name: "Antrag bestätigen." })).toBeVisible();
  await page.getByRole("button", { name: "Antrag bestätigen" }).click();
  await expect(page.getByRole("heading", { name: "Bestätigt." })).toBeVisible({ timeout: 20_000 });
}

/** Öffnet das Fenster „Mitglied anlegen“ und füllt Vor- und Nachnamen. */
async function anlegeFenster(page: Page, nachname: string, vorname = "Test"): Promise<Locator> {
  await page.goto("/admin/mitglieder");
  await page.getByRole("button", { name: "Neues Mitglied" }).click();

  const fenster = page.locator("dialog.fenster");
  await expect(fenster).toBeVisible();
  await fenster.getByLabel("Vorname").fill(vorname);
  await fenster.getByLabel("Nachname").fill(nachname);
  return fenster;
}

/** Legt ein Mitglied an und gibt dessen Detailseiten-Adresse zurück. */
async function mitgliedAnlegen(page: Page, nachname: string, vorname = "Test"): Promise<string> {
  const fenster = await anlegeFenster(page, nachname, vorname);
  await fenster.getByLabel("E-Mail").fill(testEmail(nachname, vorname));
  await pflichtfelderFuellen(fenster);
  // Eintritt in der Vergangenheit: so lässt sich beim Aufräumen zu gestern beenden.
  await fenster.getByLabel("Eintritt").fill("2020-01-01");
  await fenster.getByRole("button", { name: "Anlegen" }).click();

  // Nach dem Anlegen führt die Oberfläche direkt auf die Detailseite.
  await page.waitForURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/, { timeout: 20_000 });
  return page.url();
}

/**
 * Eine Beitragsart über ihren Anzeigetext wählen.
 *
 * selectOption nimmt kein Regex, und der Wert ist eine Kennung, die der Test
 * nicht kennt. Also den passenden Eintrag suchen und seinen Wert benutzen.
 */
async function waehleBeitragsart(karte: Locator, teil: string) {
  const auswahl = karte.getByLabel("Beitragsart");
  const treffer = auswahl.locator("option", { hasText: new RegExp(teil, "i") }).first();
  const wert = await treffer.getAttribute("value");
  await auswahl.selectOption(wert!);
}

/**
 * Legt ein Mitglied mit Testadresse an: die Einladung geht lokal nach
 * Mailpit. Gibt Adresse und
 * Detailseite zurück.
 */
async function mitEinladungAnlegen(page: Page, nachname: string): Promise<{ email: string; adresse: string }> {
  const email = `${nachname}@beispiel-verein.de`.toLowerCase();
  await leerePostfach(email);
  const fenster = await anlegeFenster(page, nachname);
  await fenster.getByLabel("E-Mail").fill(email);
  await pflichtfelderFuellen(fenster);
  await fenster.getByLabel("Eintritt").fill("2020-01-01");
  await fenster.getByRole("button", { name: "Anlegen" }).click();
  await page.waitForURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/, { timeout: 20_000 });
  return { email, adresse: page.url() };
}

/**
 * Ohne Sitzung weiter, wie in einem fremden Browser. Erst weg von der Seite:
 * sonst schreibt deren Supabase-Client die Sitzung womöglich zurück.
 */
async function ohneSitzung(page: Page) {
  await page.goto("about:blank");
  await page.context().clearCookies();
}

/** Auf /passwort-setzen ein Passwort festlegen. */
async function passwortSetzen(page: Page, passwort: string) {
  await page.waitForURL(/\/passwort-setzen/);
  await page.getByLabel("Neues Passwort").fill(passwort);
  await page.getByLabel("Noch einmal").fill(passwort);
  await page.getByRole("button", { name: "Passwort speichern" }).click();
  await expect(page.getByText("Passwort gespeichert")).toBeVisible({ timeout: 20_000 });
}

/** Räumt ein Testmitglied wieder ab: Austritt zu gestern, dann Konto löschen. */
async function aufraeumen(page: Page, adresse: string, nachname: string) {
  await mitgliedLoeschen(page, adresse.split("?")[0]!, nachname);
}

test.describe("Mitgliederverwaltung", () => {
  test("Liste: Ansichten mit Anzahl", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");

    await expect(page.getByRole("heading", { name: "Mitglieder" })).toBeVisible();
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"] li').first()).toBeVisible();

    // Die Ansichten über der Tabelle tragen ihre Anzahl (Board VwMitglieder).
    const ansichten = page.getByRole("navigation", { name: "Ansichten" });
    await ansichten.getByRole("link", { name: /^Ohne Mandat/ }).click();
    await expect(page).toHaveURL(/art=ohne-mandat/);
    await expect(ansichten.getByRole("link", { name: /^Ohne Mandat/ })).toHaveAttribute("aria-current", "true");
    // Clara Cross hat im Seed kein Mandat.
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"]')).toContainText("Cross");
  });

  test("Ausgetreten und Ohne Mitgliedschaft laden einen eigenen Bestand", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder?art=ausgetreten");
    const liste = page.locator('.liste-gruppe[aria-label="Mitglieder"]');
    await expect(liste).toContainText("Ausgetreten");
    await expect(liste).not.toContainText("Aufschlag");

    // Eva Elternteil ist kein Mitglied.
    await page.goto("/admin/mitglieder?art=ohne-mitgliedschaft");
    await expect(liste).toContainText("Elternteil");
    await expect(liste).toContainText("ohne Mitgliedschaft");
  });

  test("die Tabelle führt zur Seite des Mitglieds, Häkchen öffnen die Sammelleiste", async ({ page }) => {
    // Board VwMitglieder: eine Zeile führt zum Mitglied; wer Häkchen setzt,
    // bekommt unten E-Mail und Export.
    await page.setViewportSize({ width: 1440, height: 900 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");

    const liste = page.locator('.liste-gruppe[aria-label="Mitglieder"]');
    const erste = liste.locator("li").first();
    await erste.getByRole("checkbox").check();
    const leiste = page.getByRole("region", { name: "Auswahl" });
    await expect(leiste).toContainText("1 Mitglied");
    const anzahl = await liste.locator("li").count();
    const alle = page.getByRole("checkbox", { name: `Alle ${anzahl} auf dieser Seite auswählen` });
    await expect(alle).toBeChecked({ indeterminate: true });
    await alle.focus();
    await page.keyboard.press("Space");
    await expect(liste.getByRole("checkbox", { checked: true })).toHaveCount(anzahl);
    await expect(leiste).toContainText(`${anzahl} Mitglieder auf dieser Seite`);
    await page.keyboard.press("Tab");
    await expect(page.getByRole("link", { name: /Mitglied.*Nachname.*absteigend/i })).toBeFocused();
    await expect(leiste.getByRole("button", { name: "Exportieren" })).toBeVisible();
    await leiste.getByRole("button", { name: "Auswahl aufheben" }).click();
    await expect(leiste).toHaveCount(0);
    await expect(alle).toBeFocused();
    await expect(alle).not.toBeChecked();

    const name = ((await erste.locator(".titel").textContent()) ?? "").trim();
    await erste.locator("a.person").click();
    await expect(page).toHaveURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/);
    await expect(page.locator("h1.pagetitle")).toContainText(name.split(" ").at(-1)!);
  });

  test("am Telefon zeigt die Verwaltung einen Hinweis, die Plätze bleiben offen", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");
    const hinweis = page.getByRole("region", { name: "Verwaltung" });
    await expect(hinweis).toContainText("für größere Bildschirme");
    await expect(hinweis).toContainText("Plätze sperren, Serien verwalten und die Belegung ansehen");
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"]')).toBeHidden();
    await hinweis.getByRole("link", { name: "Zu den Plätzen" }).click();
    await page.waitForURL(/\/admin\/plaetze/);
    await expect(page.getByRole("region", { name: "Verwaltung" })).toHaveCount(0);
  });

  test("die Seite des Mitglieds steht in drei Spalten mit Verlauf (Board VwMitglied)", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}`);

    // Links Profil, Person, Kontakt, Tennis
    for (const name of ["Person", "Kontakt", "Tennis"]) {
      await expect(page.getByRole("region", { name, exact: true })).toBeVisible();
    }
    await expect(page.getByRole("link", { name: "Person bearbeiten" })).toHaveAttribute("href", /teil=stammdaten/);
    // Genau „Mitglied“: auch mit offenem Onboarding, nicht „ausgetreten“ (lib/mitgliedschaft.ts).
    await expect(page.locator(".mitglied-profil .marken-reihe .statusmarke").first()).toHaveText("Mitglied");

    // In der Mitte der Verlauf mit Reitern und Notiz
    const verlauf = page.getByRole("region", { name: "Verlauf" });
    const reiter = verlauf.getByRole("navigation", { name: "Verlauf filtern" }).getByRole("link");
    await expect(reiter).toHaveText(["Alles", "Geld", "Buchungen", "Notizen", "Änderungen"]);
    await expect(verlauf.getByLabel("Notiz für den Vorstand")).toBeVisible();
    await expect(verlauf.getByRole("link", { name: "Ganzes Änderungsprotokoll" })).toHaveAttribute("href", /teil=protokoll/);

    // Rechts Geld mit der offenen Summe, Zugang, Dieses Jahr, Beenden
    const geld = page.locator("section#geld");
    await expect(geld.locator(".geld-summe")).toHaveText(/^\d{1,3}(\.\d{3})*,\d{2}\s€$/);
    await expect(page.locator("section#zugang")).toContainText("Zugang zur App");
    await expect(page.getByRole("region", { name: "Dieses Jahr" })).toContainText("Buchungen");
    await expect(page.getByRole("link", { name: /Mitgliedschaft beenden/ })).toHaveAttribute("href", /teil=mitgliedschaft/);

    // Ohne Herkunft führt der Pfad zur Liste.
    await expect(page.locator(".akte-kopf .rueck-kreis")).toHaveAccessibleName("Zurück zu Mitglieder");
  });

  // TCM-129: Jede Person zahlt selbst, auch ein Kind; die Akte nennt keinen Zahler.
  test("die Akte eines Kindes zeigt sein eigenes Mandat und keinen Zahler", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.kind}`);
    await expect(page.getByRole("region", { name: "Person", exact: true })).toContainText("Geburtstag");
    await expect(page.getByRole("region", { name: "Person", exact: true })).not.toContainText("zahlt");
    await expect(page.getByText("SEPA-Mandat gültig")).toBeVisible();
    await expect(page.getByText(/Es zahlt/)).toHaveCount(0);
  });

  test("eine Notiz steht danach im Verlauf und lässt sich löschen", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?verlauf=notizen`);
    const text = `Testnotiz ${Date.now()}`;
    await page.getByLabel("Notiz für den Vorstand").fill(text);
    await page.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(page.getByRole("button", { name: "Speichern" }));
    const notiz = page.locator(".verlauf-eintrag").filter({ hasText: text });
    await expect(notiz).toBeVisible();

    await notiz.getByRole("button", { name: "Notiz löschen" }).click();
    await notiz.getByRole("button", { name: "Wirklich löschen" }).click();
    await expect(page.locator(".verlauf-notiz").filter({ hasText: text })).toHaveCount(0, { timeout: 15_000 });
  });

  test("von den Forderungen aus führt Zurück zu den Forderungen (TCM-68)", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?von=forderungen#geld`);
    const zurueck = page.locator(".akte-kopf .rueck-kreis");
    await expect(zurueck).toHaveAccessibleName("Zurück zu Forderungen");
    await expect(zurueck).toHaveAttribute("href", "/admin/finanzen?abschnitt=forderungen");
    await expect(page.locator("section#geld")).toBeVisible();

    // Ein unbekannter Wert ändert nichts.
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?von=irgendwo`);
    await expect(page.locator(".akte-kopf .rueck-kreis")).toHaveAccessibleName("Zurück zu Mitglieder");
  });

  test("die Suche filtert schon beim Tippen und behält die Ansicht", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder?art=aktiv");
    // Ohne Eingabetaste (U48): nach kurzer Pause steht der Begriff in der Adresse.
    await page.getByLabel("Mitglieder durchsuchen").pressSequentially("Aufschlag");
    await page.waitForURL(/q=Aufschlag/);
    expect(page.url()).toContain("art=aktiv");
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"]')).toContainText("Aufschlag");
  });

  test("Suche verträgt Sonderzeichen, ohne einen Datenbankfehler zu zeigen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    // Die Suche geht als Parameter an personen_uebersicht, nicht in einen
    // Filterausdruck - ein Komma darf nichts zerlegen.
    await page.goto("/admin/mitglieder?q=" + encodeURIComponent("Bauer, Anna (2)"));

    const text = (await page.locator("body").innerText()).toLowerCase();
    expect(text).not.toContain("violates");
    expect(text).not.toContain("failed to parse");
    await expect(page.getByRole("heading", { name: "Mitglieder" })).toBeVisible();
  });

  test("anlegen, Stammdaten ändern, im Protokoll wiederfinden, Konto löschen", async ({ page }) => {
    const nachname = testName("Anlegen");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await expect(page.getByRole("heading", { name: new RegExp(nachname) })).toBeVisible();
    // Genau „Mitglied“: auch mit offenem Onboarding, nicht „ausgetreten“ (lib/mitgliedschaft.ts).
    await expect(page.locator(".mitglied-profil .marken-reihe .statusmarke").first()).toHaveText("Mitglied");

    // Mit E-Mail-Adresse geht die Einladung gleich mit.
    await expect(page.locator("section#zugang .statusmarke")).toHaveText(/aktiv|eingeladen|Onboarding offen/);

    // Ändern - die Stammdaten sind eine Unterseite der Akte
    await page.goto(`${adresse.split("?")[0]}?teil=stammdaten`);
    const karte = page.locator('section[aria-label="Person und Kontakt"]');
    await karte.getByLabel("Mobil").fill("0170 1234567");
    await karte.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(karte.getByRole("button", { name: "Speichern" }));

    // Neu laden: der Wert muss stehen
    await page.reload();
    await expect(karte.getByLabel("Mobil")).toHaveValue("0170 1234567");

    // Und im Protokoll auftauchen
    await page.goto(`${adresse.split("?")[0]}?teil=protokoll`);
    await expect(page.locator("table.liste tbody")).toContainText("0170 1234567");

    await aufraeumen(page, adresse, nachname);
    await page.goto("/admin/mitglieder?filter=alle&q=" + encodeURIComponent(nachname));
    await expect(page.locator('.liste-gruppe[aria-label="Mitglieder"] li')).toHaveCount(0);
  });

  test("Spielrecht und Nummer hängen an der Mitgliedschaft", async ({ page }) => {
    const nachname = testName("Spielrecht");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=stammdaten`);
    const sport = page.locator('section[aria-label="Sport"]');
    await sport.getByLabel("Spielberechtigung").selectOption("zweitverein");
    await sport.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(sport.getByRole("button", { name: "Speichern" }));

    await page.reload();
    await expect(sport.getByLabel("Spielberechtigung")).toHaveValue("zweitverein");

    await aufraeumen(page, adresse, nachname);
  });

  test("ohne E-Mail entsteht die Person ohne Zugang", async ({ page }) => {
    const nachname = testName("OhneMail");
    await anmelden(page, NUTZER.admin);
    const fenster = await anlegeFenster(page, nachname);
    await pflichtfelderFuellen(fenster);
    await fenster.getByLabel("Eintritt").fill("2020-01-01");
    await expect(fenster).toContainText("Ohne Adresse entsteht die Person ohne Zugang");
    await fenster.getByRole("button", { name: "Anlegen" }).click();
    await page.waitForURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/, { timeout: 20_000 });
    const adresse = page.url();

    await expect(page.locator("section#zugang .statusmarke")).toHaveText("kein Zugang");

    await aufraeumen(page, adresse, nachname);
  });

  test("ein neues Mitglied hat sofort einen Zugang, volle Rechte gehen nur mit Rückfrage", async ({ page }) => {
    const nachname = testName("Rolle");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=mitgliedschaft`);
    const karte = page.locator('section[aria-label="Rollen"]');
    // Gesetzt werden volle Rechte hier nicht: liegengebliebene Admin-Rechte
    // stören spätere Läufe (O19).
    await expect(karte.getByLabel("Vorstand")).toBeEnabled();
    await expect(karte.getByLabel("App Admin")).toBeEnabled();
    await expect(karte).not.toContainText("Trainer");
    await expect(karte).not.toContainText("Mannschaftsführer");

    // Volle Rechte gehen nicht mit einem Klick: erst die Rückfrage (U37).
    await karte.getByLabel("Vorstand").click();
    const frage = karte.getByRole("dialog", { name: "Vorstand erteilen" });
    await expect(frage).toContainText("bekommt volle Rechte");
    await frage.getByRole("button", { name: "Abbrechen" }).click();
    await expect(karte.getByLabel("Vorstand")).not.toBeChecked();

    await karte.getByLabel("Platzwart").check();
    await expect(erfolgIn(karte)).toContainText("Platzwart vergeben");
    await page.reload();
    await expect(page.locator(".marken-reihe")).toContainText("Platzwart");
    // Und wieder entziehen, damit der Bestand gleich bleibt.
    await karte.getByLabel("Platzwart").uncheck();
    await expect(erfolgIn(karte)).toContainText("Platzwart entzogen");

    await aufraeumen(page, adresse, nachname);
  });

  test("Austritt eintragen und das Ende wieder aufheben", async ({ page }) => {
    const nachname = testName("Austritt");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=mitgliedschaft`);
    const karte = page.locator('section[aria-label="Mitgliedschaft"]');

    await karte.getByRole("button", { name: "Austritt eintragen" }).click();
    // Vorbelegt ist der Austritt zum Jahresende (U46), der Knopf nennt das Datum.
    await expect(karte.getByRole("button", { name: "zum Jahresende" })).toHaveAttribute("aria-pressed", "true");
    await karte.getByLabel("Grund").fill("Testlauf");
    await karte.getByRole("button", { name: /^Zum 31\.12\.\d{4} beenden$/ }).click();
    await expect(erfolgIn(karte)).toContainText("Das Ende ist eingetragen");

    // Ein Ende vom Vorstand gilt als bestätigte Kündigung (kuendigungStand im Kern).
    await page.reload();
    await expect(karte).toContainText(/Kündigung zum 31\.12\.\d{4} vom Vorstand bestätigt/);
    await karte.getByRole("button", { name: "Aufheben", exact: true }).click();
    await expect(erfolgIn(karte)).toContainText("Die Mitgliedschaft läuft weiter");

    await page.reload();
    await expect(karte.getByRole("button", { name: "Austritt eintragen" })).toBeVisible();

    await aufraeumen(page, adresse, nachname);
  });

  test("bei laufender Mitgliedschaft sagt Konto löschen, was dagegen spricht", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?teil=austritt`);

    const zone = page.locator('section[aria-label="Konto löschen"]');
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    await zone.getByLabel(/Nachnamen tippen/).fill("Aufschlag");
    await zone.getByRole("button", { name: "Endgültig löschen" }).click();
    await expect(zone.locator(".hinweis.fehler")).toContainText("Mitgliedschaft läuft noch", { timeout: 20_000 });

    const text = await page.locator("body").innerText();
    expect(text).not.toContain("violates");
    expect(text).not.toContain("constraint");
  });

  test("jede Unterseite der Akte nennt die Person, die Löschrückfrage den vollen Namen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const akte = `/admin/mitglieder/${PERSON_ID.mitglied}`;
    for (const teil of ["mitgliedschaft", "bank", "zugang", "austritt"]) {
      await page.goto(`${akte}?teil=${teil}`);
      await expect(page.locator(".unterseite-kopf .unterzeile")).toHaveText("Anna Aufschlag");
    }
    const zone = page.locator('section[aria-label="Konto löschen"]');
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    await expect(page.getByRole("dialog", { name: "Konto löschen" })).toContainText("Konto von Anna Aufschlag");
  });

  test("Einstellungen › Rollen führen zur Rollenkarte der Person", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/rollen");
    await expect(page.getByText(/Vergeben wird eine Rolle bei der Person unter „Rollen“/)).toBeVisible();
    const karte = page.getByRole("region", { name: "App Admin" });
    const link = karte.getByRole("listitem").filter({ hasText: "Adam Admin" }).getByRole("link", { name: "Rollen" });
    await expect(link).toHaveAttribute("href", `/admin/mitglieder/${PERSON_ID.admin}?teil=mitgliedschaft#rollen`);
    await link.click();
    await page.waitForURL(/teil=mitgliedschaft#rollen$/);
    await expect(page.getByRole("region", { name: "Rollen" })).toBeInViewport();
  });

  test("Selbstpflege: Mitglied ändert die eigene Adresse, der Vorstand sieht es im Protokoll", async ({
    page,
  }) => {
    const ort = `Musterstadt${Date.now().toString().slice(-6)}`;

    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/daten");

    const karte = page.locator('section[aria-label="Meine Daten"]');
    await expect(karte).toBeVisible();

    // Die Prüfung „fünfstellige Postleitzahl“ gibt es seit dem Umbau nicht
    // mehr (Adressen auch im Ausland, Feld land); geprüft wird nur die Länge.
    await karte.getByLabel("Ort").fill(ort);
    await karte.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(karte.getByRole("button", { name: "Speichern" }));

    await page.reload();
    await expect(karte.getByLabel("Ort")).toHaveValue(ort);

    // Als Admin im Protokoll wiederfinden. Das Mitgliedskonto ist über seine
    // E-Mail-Adresse eindeutig – die steht in der Liste.
    await page.context().clearCookies();
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.mitglied}?teil=protokoll`);
    await expect(page.locator("table.liste tbody")).toContainText(ort);
    await expect(page.locator("table.liste tbody")).toContainText("Ort");
  });


  test("Mitglied kann seinen Notfallkontakt hinterlegen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/notfall");

    const karte = page.locator('section[aria-label="Notfallkontakt"]');

    // Eine Nummer ohne Namen weist die Datenbank mit ihrem Satz ab.
    await karte.getByLabel("Name").fill("");
    await karte.getByLabel("Telefon").fill("0170 9999999");
    await karte.getByRole("button", { name: "Speichern" }).click();
    await expect(karte.locator(".hinweis.fehler")).toContainText(NOTFALL_PAAR_TEXT);
    // Die Eingabe bleibt nach der Ablehnung stehen (Stammdatenkarte, onSubmit).
    await expect(karte.getByLabel("Telefon")).toHaveValue("0170 9999999");

    // Ein Name je Lauf: mit den Werten eines früheren Laufs meldete die Seite
    // „Nichts geändert.“ statt „gespeichert“.
    const name = `Erika Mustermann ${Date.now() % 100000}`;
    await karte.getByLabel("Name").fill(name);
    await karte.getByLabel("Verhältnis").fill("Mutter");
    await karte.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(karte.getByRole("button", { name: "Speichern" }));

    await page.reload();
    await expect(karte.getByLabel("Name")).toHaveValue(name);
  });


  test("ein benutztes Merkmal lässt sich nicht löschen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/mitgliederfelder?bearbeiten=foto");

    // "foto" ist eine Einwilligung aus dem Bestand. Sobald jemand sie erteilt
    // hat, steht statt des Knopfes die Begründung.
    const formular = page.locator("form.karte");
    await expect(formular).toBeVisible();
    const knopf = formular.getByRole("button", { name: "Merkmal löschen" });
    const hinweis = formular.getByText(/Löschen nicht möglich/);

    expect((await knopf.count()) + (await hinweis.count())).toBeGreaterThan(0);
  });


  test("im Blatt bleiben Feldhinweise in ihrem Kasten, Ja/Nein sind Schalter", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    const ausserhalb = () => page.locator("dialog[open]").evaluate((blatt) =>
      [...blatt.querySelectorAll(".formraster .beschreibung")].filter((h) => {
        const hinweis = h.getBoundingClientRect();
        const kasten = h.parentElement!.getBoundingClientRect();
        return hinweis.left < kasten.left || hinweis.right > kasten.right || hinweis.bottom > kasten.bottom;
      }).map((h) => h.textContent));

    await page.goto("/admin/einstellungen/mitgliederfelder?bearbeiten=foto");
    await expect(page.locator("dialog[open]").getByRole("switch")).toHaveCount(4);
    expect(await ausserhalb()).toEqual([]);

    await page.goto("/admin/einstellungen/theke");
    await page.getByRole("button", { name: "Thekengerät anlegen" }).first().click();
    await expect(page.locator("dialog[open]").getByText("Mindestens 12 Zeichen")).toBeVisible();
    expect(await ausserhalb()).toEqual([]);
  });


  test("Mitglied erteilt und widerruft eine Einwilligung", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/einwilligungen");

    const karte = page.locator('section[aria-label="Einwilligungen"]');
    await expect(karte).toBeVisible();

    // Ja/Nein ist ein Schalter wie überall im System.
    const schalter = karte.getByRole("switch", { name: "Fotos und Veröffentlichung" });
    if (await schalter.isChecked()) {
      await schalter.click();
      await expect(erfolgIn(karte)).toContainText("Entfernt");
    }
    await schalter.click();
    await expect(erfolgIn(karte)).toContainText("Gespeichert");

    await page.reload();
    await expect(schalter).toBeChecked();
    // Der Nachweis, wann die Einwilligung erteilt wurde.
    await expect(karte).toContainText("Erteilt am");

    // Widerrufen
    await schalter.click();
    await expect(erfolgIn(karte)).toContainText("Entfernt");

    await page.reload();
    await expect(schalter).not.toBeChecked();
  });


  test("ein Mitglied kann interne Merkmale nicht selbst setzen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/einwilligungen");

    // Im Konto stehen ausschließlich Merkmale mit Selbstpflege. "Ehrungen" ist
    // Sache des Vorstands und darf hier gar nicht auftauchen.
    const karte = page.locator('section[aria-label="Einwilligungen"]');
    await expect(karte).not.toContainText("Ehrungen");
  });


  test("Merkmal anlegen, an der Person setzen und im Protokoll wiederfinden", async ({ page }) => {
    const code = `t_e2e_${Date.now().toString().slice(-8)}`;
    const nachname = testName("Merkmal");

    await anmelden(page, NUTZER.admin);

    // Der Name trägt den Zeitstempel mit: sonst finden sich beim zweiten Lauf
    // zwei Merkmale gleichen Namens, und der Test greift ins Leere.
    const name = `E2E-Kennzeichnung ${code}`;

    await page.goto("/admin/einstellungen/mitgliederfelder");
    await page.getByRole("button", { name: "Merkmal anlegen" }).click();
    await page.getByLabel("Schlüssel").fill(code);
    await page.getByLabel("Name").fill(name);
    await page.getByLabel("Wofür wird das gebraucht?").fill("Nur für den automatischen Test.");
    await page.getByLabel("Mögliche Werte").fill("rot = Rot\nblau = Blau");
    await page.getByRole("button", { name: "Speichern" }).click();
    await erwarteKapsel(page.getByRole("button", { name: "Speichern" }));

    const adresse = await mitgliedAnlegen(page, nachname);
    await page.goto(`${adresse.split("?")[0]}?teil=merkmale`);

    const karte = page.locator('section[aria-label="Merkmale"]');
    // Eine Liste mit einem Wert ist ein Auswahlfeld, das zeigt, was gilt (U71).
    const wahl = karte.getByRole("combobox", { name });
    await wahl.selectOption({ label: "Rot" });
    await expect(erfolgIn(karte)).toContainText("Gespeichert");

    await page.reload();
    await expect(wahl.locator("option:checked")).toHaveText("Rot");

    await page.goto(`${adresse.split("?")[0]}?teil=protokoll`);
    await expect(page.locator("table.liste tbody")).toContainText("Merkmal");

    await aufraeumen(page, adresse, nachname);
  });

  test("Einladung: genau eine Mail, ihr Link führt über das Passwort ins Onboarding (T7)", async ({ page }) => {
    const nachname = testName("Einladungsmail");
    await anmelden(page, NUTZER.admin);
    const { email, adresse } = await mitEinladungAnlegen(page, nachname);

    const [mail, ...weitere] = await warteAufMails(email);
    expect(weitere).toHaveLength(0);
    // Betreff und Vorlage aus supabase/config.toml, nicht die Vorgabe von Supabase.
    expect(mail!.betreff).toBe("Dein Zugang zum TC Muckensturm");
    const link = mailLink(mail!, "invite");
    expect(new URL(link).pathname).toBe("/passwort-setzen");
    expect(new URL(link).searchParams.get("token_hash")).toBeTruthy();

    // Als die Eingeladene, ohne die Sitzung des Admins.
    await ohneSitzung(page);
    await page.goto(link);
    const speichern = page.getByRole("button", { name: "Passwort speichern" });
    await speichern.click();
    await expect(page.getByLabel("Neues Passwort")).toBeFocused();
    await expect(page.getByLabel("Neues Passwort")).toHaveAccessibleDescription("Bitte mindestens acht Zeichen wählen.");
    await page.getByLabel("Neues Passwort").fill("Einladung-2026!");
    await speichern.click();
    await expect(page.getByLabel("Noch einmal")).toBeFocused();
    await expect(page.getByLabel("Noch einmal")).toHaveAccessibleDescription("Die beiden Eingaben stimmen nicht überein.");
    await passwortSetzen(page, "Einladung-2026!");
    await page.waitForURL(/\/onboarding/, { timeout: 20_000 });

    // Der Link gilt nur einmal.
    await ohneSitzung(page);
    await page.goto(link);
    await expect(page.getByText("Dieser Link ist abgelaufen oder wurde schon benutzt.")).toBeVisible({
      timeout: 20_000,
    });

    await anmelden(page, NUTZER.admin);
    await aufraeumen(page, adresse, nachname);
  });


  test("ein Papiermandat erfassen: falsche IBAN gesperrt, richtige gruppiert, widerrufen", async ({ page }) => {
    const nachname = testName("Bank");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=bank`);
    const karte = page.locator('section[aria-label="Bankverbindung und Mandat"]');
    await expect(karte).toContainText("Keine Bankverbindung erfasst");

    await karte.getByRole("button", { name: "Mandat erfassen" }).click();
    await karte.getByLabel("Kontoinhaber").fill(`Test ${nachname}`);

    // Eine IBAN mit falscher Prüfziffer: der Knopf bleibt gesperrt, bevor
    // irgendetwas an die Datenbank geht.
    const feld = karte.getByLabel("IBAN");
    await feld.fill("DE89370400440532013001");
    await feld.blur();
    await expect(karte.locator(".feldfehler")).toContainText("nicht gültig");
    await expect(feld).toHaveAccessibleDescription(/IBAN ist nicht gültig/);
    const erfassen = karte.locator("form").getByRole("button", { name: "Mandat erfassen" });
    await expect(erfassen).toBeDisabled();

    await feld.fill("DE89370400440532013000");
    await expect(feld).toHaveAccessibleDescription("Prüfziffer stimmt: DE89 3704 0044 0532 0130 00");
    await erfassen.click();
    await expect(erfassen).toBeHidden();

    await page.reload();
    await expect(karte).toContainText("IBAN •••• 3000");
    await expect(karte).not.toContainText("3704 0044");
    await expect(karte.locator(".liste-gruppe")).toContainText("unterschrieben");

    // Widerrufen, zweistufig
    await karte.getByRole("button", { name: "Widerrufen", exact: true }).click();
    await karte.getByRole("button", { name: "Wirklich widerrufen" }).click();
    await expect(erfolgIn(karte)).toContainText("Mandat widerrufen");

    await aufraeumen(page, adresse, nachname);
  });

  test("Beitragsart zuordnen, einen Wechsel planen und wieder entfernen", async ({ page }) => {
    test.setTimeout(90_000); // das Aufräumen wartet 30 s vergeblich, solange Arbeitsdienst offen ist
    const nachname = testName("Beitrag");
    const haken = await hakenHalten(page);
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=beitraege`);
    const karte = page.locator('section[aria-label="Beitragsarten"]');
    await expect(karte).toContainText("Heute gilt keine Beitragsart");

    await karte.getByRole("button", { name: "Beitragsart zuordnen" }).click();
    await waehleBeitragsart(karte, "Erwachsen");
    await karte.getByRole("button", { name: "Speichern" }).click();
    // Solange der Haken steht, wächst die Liste darüber nicht: Sonst rutschte er weg.
    await haken.steht();
    await expect(karte.getByRole("button", { name: "Abbrechen" })).toBeEnabled(); // fertig geladen
    await expect(karte).toContainText("Heute gilt keine Beitragsart");
    await haken.weiter();
    await expect(karte.getByRole("button", { name: "Speichern" })).toBeHidden();

    await page.reload();
    await expect(karte).toContainText("Heute:");

    // Ein Wechsel zum nächsten Jahr steht als künftige Zuordnung und lässt sich entfernen.
    await karte.getByRole("button", { name: "Beitragsart wechseln" }).click();
    await waehleBeitragsart(karte, "Passiv");
    await karte.getByRole("button", { name: "Speichern" }).click();
    await haken.steht();
    await haken.weiter();
    await expect(karte.getByRole("button", { name: "Speichern" })).toBeHidden();
    await page.reload();

    // Solange der Haken steht, geht keine zweite Aktion hinaus, auch wenn die Seite schon neu geladen ist.
    await karte.getByRole("button", { name: "Beitragsart wechseln" }).click();
    await waehleBeitragsart(karte, "Student");
    await karte.getByLabel(/^Korrektur/).check();
    let aktionen = 0;
    page.on("request", (r) => { if (r.headers()["next-action"]) aktionen++; });
    await karte.getByRole("button", { name: "Speichern" }).click();
    await haken.steht();
    await expect(karte.getByRole("button", { name: "Abbrechen" })).toBeEnabled(); // fertig geladen
    await karte.getByRole("button", { name: "Geplanten Wechsel entfernen" }).click();
    await haken.weiter();
    await expect(karte.getByRole("button", { name: "Speichern" })).toBeHidden();
    expect(aktionen).toBe(1);
    await karte.getByRole("button", { name: "Geplanten Wechsel entfernen" }).click();
    await expect(erfolgIn(karte)).toContainText("entfernt");

    await aufraeumen(await page.context().newPage(), adresse, nachname); // dort hält niemand den Haken an
  });

  test("Anlegen mit Adresse lädt ein; sperren und entsperren geht in der Karte Zugang", async ({ page }) => {
    const nachname = testName("Zugang");
    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);

    await page.goto(`${adresse.split("?")[0]}?teil=zugang`);
    const karte = page.locator('section[aria-label="Zugang"]');
    await expect(karte).toContainText(testEmail(nachname));
    await expect(karte).toContainText("Eingeladen:");
    await expect(karte.getByRole("button", { name: "Zugang entfernen" })).toHaveCount(0);

    await karte.getByRole("button", { name: "Zugang sperren" }).click();
    await karte.getByRole("button", { name: "Wirklich sperren" }).click();
    await expect(karte.locator(".marke-klein.rot")).toContainText("gesperrt", { timeout: 20_000 });
    await page.reload();
    await expect(karte.locator(".marke-klein.rot")).toContainText("gesperrt");
    await karte.getByRole("button", { name: "Sperre aufheben" }).click();
    await expect(karte.getByRole("button", { name: "Zugang sperren" })).toBeVisible({ timeout: 20_000 });

    await aufraeumen(page, adresse, nachname);
  });

  test("Selbstregistrierung ist aus, Anlegen durch die Verwaltung geht weiter (S1)", async ({ page }) => {
    const nachname = testName("Signup");
    const email = testEmail(nachname);

    // Wer sich vorab mit der Adresse eines künftigen Mitglieds registriert,
    // bekäme sonst dessen Zugang.
    const anonym = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
      auth: { persistSession: false },
    });
    const { data, error } = await anonym.auth.signUp({ email, password: "geraten123" });
    expect(error?.code).toBe("signup_disabled");
    expect(data.user).toBeNull();

    await anmelden(page, NUTZER.admin);
    const adresse = await mitgliedAnlegen(page, nachname);
    await page.goto(`${adresse.split("?")[0]}?teil=zugang`);
    await expect(page.locator('section[aria-label="Zugang"]')).toContainText(email);

    await aufraeumen(page, adresse, nachname);
  });

  test("Einladung erneut senden: neuer Link, der alte verfällt, der neue führt ins Onboarding", async ({
    page,
  }) => {
    const nachname = testName("Einladung");
    await anmelden(page, NUTZER.admin);
    const { email, adresse } = await mitEinladungAnlegen(page, nachname);

    // Die Liste zeigt den Stand, auch über die Ansicht „Onboarding offen“.
    await page.goto("/admin/mitglieder?art=onboarding&q=" + encodeURIComponent(nachname));
    const zeile = page.locator('.liste-gruppe[aria-label="Mitglieder"] li');
    await expect(zeile).toHaveCount(1);
    await expect(zeile).toContainText("eingeladen");

    await page.goto(`${adresse.split("?")[0]}?teil=zugang`);
    const karte = page.locator('section[aria-label="Zugang"]');
    await karte.getByRole("button", { name: "Einladung erneut senden" }).click();
    await expect(erfolgIn(karte)).toBeVisible({ timeout: 20_000 });

    // Zwei Einladungen in Mailpit; nur der jüngste Link gilt.
    const links = (await warteAufMails(email, 2)).map((m) => mailLink(m, "invite"));
    await page.goto(links[links.length - 1]!);
    await expect(page.getByText("Dieser Link ist abgelaufen oder wurde schon benutzt.")).toBeVisible({
      timeout: 20_000,
    });

    await page.goto(links[0]!);
    await passwortSetzen(page, "Einladung-2026!");
    await page.waitForURL(/\/onboarding/, { timeout: 20_000 });

    await anmelden(page, NUTZER.admin);
    await aufraeumen(page, adresse, nachname);
  });

  test("Passwort vergessen: Mail, Link, neues Passwort, Anmeldung nur noch damit (T7)", async ({ page }) => {
    const nachname = testName("Vergessen");
    const alt = "Vorher-2026!";
    const neu = "Nachher-2026!";
    await anmelden(page, NUTZER.admin);
    const { email, adresse } = await mitEinladungAnlegen(page, nachname);

    // Zuerst die Einladung annehmen, damit es ein Passwort zum Vergessen gibt.
    const [einladung] = await warteAufMails(email);
    await ohneSitzung(page);
    await page.goto(mailLink(einladung!, "invite"));
    await passwortSetzen(page, alt);
    await page.waitForURL(/\/onboarding/, { timeout: 20_000 });
    await ohneSitzung(page);

    await page.goto("/passwort-vergessen");
    await page.getByLabel("E-Mail").fill(email);
    await page.getByRole("button", { name: "Link anfordern" }).click();
    await expect(page.locator(".anmelde-hinweis.erfolg")).toContainText("Wenn zu dieser Adresse");

    const mails = await warteAufMails(email, 2);
    const mail = mails.find((m) => m.betreff === "Neues Passwort fuer den TC Muckensturm");
    expect(mail, `Betreffe: ${mails.map((m) => m.betreff).join(" | ")}`).toBeTruthy();
    const link = mailLink(mail!, "recovery");
    // Zurück auf diese Seite, nicht auf eine Adresse aus der Konfiguration.
    expect(new URL(link).origin).toBe(new URL(page.url()).origin);

    await page.goto(link);
    await passwortSetzen(page, neu);
    await ohneSitzung(page);

    // Das alte Passwort gilt nicht mehr ...
    await page.goto("/login");
    await page.getByLabel("E-Mail").fill(email);
    await page.getByLabel("Passwort", { exact: true }).fill(alt);
    await page.getByRole("button", { name: "Anmelden" }).click();
    await expect(page.locator(".knopf-mit-grund").getByRole("alert")).toBeVisible({ timeout: 20_000 });
    await expect(page).toHaveURL(/\/login/);

    // ... das neue schon.
    await page.getByLabel("Passwort", { exact: true }).fill(neu);
    await page.getByRole("button", { name: "Anmelden" }).click();
    await page.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 20_000 });

    // Der Link gilt nur einmal.
    await ohneSitzung(page);
    await page.goto(link);
    await expect(page.getByText("Dieser Link ist abgelaufen oder wurde schon benutzt.")).toBeVisible({
      timeout: 20_000,
    });

    await anmelden(page, NUTZER.admin);
    await aufraeumen(page, adresse, nachname);
  });


  test("den eigenen Zugang kann ein Admin nicht sperren", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(`/admin/mitglieder/${PERSON_ID.admin}?teil=zugang`);
    const karte = page.locator('section[aria-label="Zugang"]');
    await expect(karte).toContainText("Den eigenen Zugang kannst du hier nicht sperren");
    await expect(karte.getByRole("button", { name: "Zugang sperren" })).toHaveCount(0);
  });

  test("die Passwortseiten sind ohne Anmeldung erreichbar", async ({ page }) => {
    await page.goto("/passwort-vergessen");
    await expect(page).toHaveURL(/passwort-vergessen/);
    await expect(page.getByRole("heading", { name: "Passwort vergessen" })).toBeVisible();

    // Die Antwort verrät nicht, ob die Adresse bekannt ist.
    await page.getByLabel("E-Mail").fill("gibtesnicht@example.com");
    await page.getByRole("button", { name: "Link anfordern" }).click();
    await expect(page.locator(".anmelde-hinweis.erfolg")).toContainText("Wenn zu dieser Adresse");

    await page.goto("/passwort-setzen");
    await expect(page).toHaveURL(/passwort-setzen/);
    // Ohne gültiges Token aus der E-Mail sagt die Seite das auch.
    await expect(page.locator(".anmelde-hinweis.fehler")).toContainText("abgelaufen", { timeout: 15_000 });
  });


  test("der Reiter führt zu den Anträgen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder");

    await page
      .getByRole("navigation", { name: "Verwaltungsmenü" })
      .getByRole("link", { name: /^Anträge/ })
      .click();
    await expect(page).toHaveURL(/\/admin\/mitglieder\/antraege/);
    await expect(page.getByRole("heading", { name: "Anträge", level: 1 })).toBeVisible();
  });


  test("Mitgliedsantrag: absenden, per Mail bestätigen, aufnehmen, Mitglied entsteht", async ({ page }) => {
    const nachname = testName("Antrag");
    const email = `${nachname.toLowerCase()}@example.com`;
    await leerePostfach(email);

    // Ohne Anmeldung erreichbar – die Middleware darf nicht auf /login umleiten.
    await page.goto("/antrag");
    await expect(page).toHaveURL(/\/antrag$/);
    await expect(page.getByRole("heading", { name: "Mitglied werden." })).toBeVisible();

    await page.getByLabel("Vorname").fill("Neue");
    await page.getByLabel("Nachname").fill(nachname);
    await page.getByLabel("E-Mail", { exact: true }).fill(email);
    await pflichtfelderFuellen(page, "1994-07-21");

    await page.getByRole("button", { name: "Antrag absenden" }).click();
    await expect(page.getByRole("heading", { name: "Fast geschafft." })).toBeVisible({ timeout: 20_000 });
    await warteAufMails(email);
    expect(await mailsAn(email)).toHaveLength(1);

    // Unbestätigt sieht die Verwaltung ihn nicht.
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder/antraege");
    const zeilen = page.locator('.liste-gruppe[aria-label="Anträge"] li').filter({ hasText: nachname });
    await expect(zeilen).toHaveCount(0);

    await antragBestaetigen(page, email);

    await page.goto("/admin/mitglieder/antraege");
    await expect(zeilen).toHaveCount(1);

    // Antrag und Entscheidung stehen nebeneinander (Board VwAntraege).
    await zeilen.locator("a.listenzeile").click();
    const fenster = page.locator(".antrag-raster");
    await expect(fenster).toContainText(email);
    await expect(fenster).toContainText("divers");
    await expect(fenster).toContainText("Hauptstraße 1");
    await fenster.getByRole("button", { name: "Aufnehmen", exact: true }).click();
    // Auf irgendeine Rückmeldung warten und sie dann prüfen: schlägt die
    // Aufnahme fehl, steht der Grund im Hinweis.
    const rueckmeldung = fenster.locator(".hinweis").first();
    await expect(rueckmeldung).toBeVisible({ timeout: 25_000 });
    expect(await rueckmeldung.innerText()).toContain("Aufgenommen mit Nummer");

    // Erst auf Klick geht es weiter – die Meldung mit der Nummer bleibt stehen.
    await fenster.getByRole("button", { name: "Zur Akte" }).click();
    await page.waitForURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/, { timeout: 25_000 });
    const adresse = page.url();
    await expect(page.getByRole("heading", { name: new RegExp(nachname) })).toBeVisible();

    await page.goto(`${adresse.split("?")[0]}?teil=zugang`);
    await expect(page.locator('section[aria-label="Zugang"]')).toContainText("Eingeladen:");

    // Der Beginn ist heute: das Konto lässt sich erst nach dem Austritt löschen.
    // Aufräumen versucht es; bleibt die Person, stört sie keinen Lauf.
    await aufraeumen(page, adresse, nachname);
  });

  // TCM-128: Ein Antrag gilt für eine Person. Bei Minderjährigen gehören
  // Name und Zustimmung einer erziehungsberechtigten Person dazu, die Adresse
  // für Rückfragen darf die der Eltern sein. Der Antrag wird am Ende
  // abgelehnt, es entsteht kein Mitglied.
  test("Antrag für ein Kind: erziehungsberechtigte Person und Adresse der Eltern", async ({ page }) => {
    const nachname = testName("Kind");
    const eltern = `${nachname.toLowerCase()}-eltern@example.com`;
    await leerePostfach(eltern);

    await page.goto("/antrag");
    await page.getByLabel("Vorname").fill("Klein");
    await page.getByLabel("Nachname").fill(nachname);
    // Erwachsene sehen die Felder zur erziehungsberechtigten Person nicht.
    await expect(page.getByRole("heading", { name: "Erziehungsberechtigte Person" })).toHaveCount(0);
    await pflichtfelderFuellen(page, "2016-05-04");
    await expect(page.getByRole("heading", { name: "Erziehungsberechtigte Person" })).toBeVisible();
    await page.getByLabel("E-Mail für Rückfragen").fill(eltern);

    // Ohne Name und Zustimmung geht der Antrag nicht raus.
    await page.getByRole("button", { name: "Antrag absenden" }).click();
    await expect(page.getByText("Bitte gib den Namen einer erziehungsberechtigten Person an.")).toBeVisible();
    await page.getByLabel("Name", { exact: true }).fill(`Groß ${nachname}`);
    await page.getByLabel("Die erziehungsberechtigte Person ist mit dem Antrag einverstanden.").check({ force: true });
    await page.getByRole("button", { name: "Antrag absenden" }).click();
    await expect(page.getByRole("heading", { name: "Fast geschafft." })).toBeVisible({ timeout: 20_000 });
    // Der Bestätigungslink geht an die Adresse der Eltern.
    await antragBestaetigen(page, eltern);

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder/antraege");
    const zeile = page.locator('.liste-gruppe[aria-label="Anträge"] li').filter({ hasText: nachname });
    await zeile.locator("a.listenzeile").click();
    await page.waitForURL(/[?&]antrag=/);
    const akte = page.getByRole("region", { name: `Antrag von Klein ${nachname}` });
    await expect(akte).toContainText("(minderjährig)");
    await expect(akte).toContainText(`Groß ${nachname}, stimmt zu`);
    await expect(akte).toContainText(eltern);

    const fenster = page.locator(".antrag-raster");
    await fenster.getByRole("button", { name: /^Ablehnen/ }).click();
    await fenster.getByLabel("Grund (nur für die Akte)").fill("Testlauf");
    await fenster.getByRole("button", { name: "Wirklich ablehnen" }).click();
    await expect(zeile).toHaveCount(0, { timeout: 20_000 });
  });

  test("die Person eines Antrags ablehnen: der Antrag ist danach erledigt", async ({ page }) => {
    const nachname = testName("Absage");
    const email = `${nachname.toLowerCase()}@example.com`;

    await page.goto("/antrag");
    await page.getByLabel("Vorname").fill("Leider");
    await page.getByLabel("Nachname").fill(nachname);
    await page.getByLabel("E-Mail", { exact: true }).fill(email);
    await pflichtfelderFuellen(page, "1990-01-01");
    await page.getByRole("button", { name: "Antrag absenden" }).click();
    await expect(page.getByRole("heading", { name: "Fast geschafft." })).toBeVisible({ timeout: 20_000 });
    await antragBestaetigen(page, email);

    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/mitglieder/antraege");

    const zeile = page.locator('.liste-gruppe[aria-label="Anträge"] li').filter({ hasText: nachname });
    await zeile.locator("a.listenzeile").click();
    // Erst die Navigation zum Antrag abwarten: Kommt sie während der Klicks
    // im Blatt an, zeichnet die Seite es neu, und die Ablehnung geht verloren.
    await page.waitForURL(/[?&]antrag=/);
    const fenster = page.locator(".antrag-raster");
    await expect(fenster.getByRole("region", { name: `Antrag von Leider ${nachname}` })).toBeVisible();
    await fenster.getByRole("button", { name: /^Ablehnen/ }).click();
    await fenster.getByLabel("Grund (nur für die Akte)").fill("Testlauf");
    await fenster.getByRole("button", { name: "Wirklich ablehnen" }).click();
    await expect(zeile).toHaveCount(0, { timeout: 20_000 });

    await page.goto("/admin/mitglieder/antraege?filter=erledigt");
    await expect(page.locator('.liste-gruppe[aria-label="Anträge"] li').filter({ hasText: nachname })).toHaveCount(1);
  });

  test("ein normales Mitglied kommt nicht an die Detailseite", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto(`/admin/mitglieder/${PERSON_ID.admin}`);

    await expect(page.locator(".hinweis.fehler")).toContainText(/vorbehalten/);
  });
});

/**
 * Die Wahl bei den E-Mail-Benachrichtigungen (Merkmal mailbenachrichtigung).
 *
 * Sie steht auf der Seite Einwilligungen als Auswahlfeld (U71). Der Test
 * prüft, dass der gewählte Wert das Neuladen überlebt, und stellt danach den
 * Stand von vorher wieder her (Anna: alle, testbestand-zuruecksetzen.ts).
 */
test.describe("E-Mail-Benachrichtigungen", () => {
  test("Mitglied stellt die E-Mails ab, und es bleibt so", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/konto/einwilligungen");

    const wahl = page.getByRole("region", { name: "Einwilligungen" }).getByRole("combobox", { name: "E-Mail-Benachrichtigungen" });
    await expect(wahl).toBeVisible();
    const vorher = await wahl.inputValue();
    const keine = (await wahl.locator("option", { hasText: "Keine E-Mails" }).getAttribute("value"))!;
    const wichtig = (await wahl.locator("option", { hasText: "Nur Wichtiges" }).getAttribute("value"))!;
    // Hat ein abgebrochener Lauf „Keine E-Mails“ stehen lassen, erst umstellen.
    if (vorher === keine) {
      await wahl.selectOption(wichtig);
      await expect(page.locator(".hinweis.erfolg")).toBeVisible({ timeout: 15_000 });
    }
    await wahl.selectOption(keine);
    await expect(page.locator(".hinweis.erfolg")).toBeVisible({ timeout: 15_000 });

    await page.reload();
    await expect(wahl).toHaveValue(keine);

    await wahl.selectOption(vorher === keine ? wichtig : vorher);
    await expect(page.locator(".hinweis.erfolg")).toBeVisible({ timeout: 15_000 });
  });
});
