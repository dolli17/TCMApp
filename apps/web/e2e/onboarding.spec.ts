import { expect, test, type Page } from "@playwright/test";
import {
  LK_FELD_FEHLER,
  LK_FELD_LABEL,
  ONBOARDING_ELTERNTEIL_NOCH_OFFEN,
  ONBOARDING_ELTERNTEIL_TITEL,
  ONBOARDING_SCHRITT_TITEL as TITEL,
} from "@tcm/core";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { istLokalerStack, sqlLokal } from "./lokale-db";

/**
 * Pflicht-Onboarding nach dem ersten Login.
 *
 * Nora Neu (NUTZER.neu) setzt das globalSetup vor jedem Lauf zurück
 * (onboarding-zuruecksetzen.ts). Ein minderjähriges Konto mit offenem
 * Onboarding hat der Seed nicht mehr.
 */

test.describe.configure({ mode: "serial" });

/** Eine gültige Test-IBAN (Prüfziffer stimmt). */
const IBAN = "DE89 3704 0044 0532 0130 00";

async function schritt(page: Page, titel: string) {
  await expect(page.getByRole("heading", { level: 1, name: `${titel}.` })).toBeVisible({ timeout: 20_000 });
}

test.describe("Onboarding", () => {
  test("Nora: gesperrt bis zum Mandat, danach ist alles offen", async ({ page }) => {
    await anmelden(page, NUTZER.neu);
    await expect(page).toHaveURL(/\/onboarding/);

    // Die Sperre: jeder andere Pfad führt zurück ins Onboarding.
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/onboarding/);
    await page.goto("/konto");
    await expect(page).toHaveURL(/\/onboarding/);
    // Kein Menü der App im Onboarding, aber Abmelden.
    await expect(page.locator(".seitenleiste")).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Abmelden" })).toBeVisible();
    // Die Rechtstexte bleiben lesbar.
    await page.goto("/satzung");
    await expect(page.getByRole("heading", { level: 1, name: "Satzung." })).toBeVisible();
    await expect(page.getByText(/Version 1, gültig ab/)).toBeVisible();

    // Schritt: Deine Daten - vorbelegt, nur bestätigen.
    await page.goto("/onboarding");
    await schritt(page, TITEL.stammdaten);
    await expect(page.getByLabel("Vorname")).toHaveValue("Nora");
    // Im Seed fehlt die Telefonnummer; ohne sie lehnt die Datenbank ab.
    await expect(page.getByText(/Es fehlt noch: .*Telefon oder Mobilnummer/)).toBeVisible();
    for (const name of ["Mobil", "Festnetz"]) {
      await expect(page.getByRole("textbox", { name, exact: true })).toHaveAccessibleDescription("Eine der beiden Nummern genügt.");
    }
    await page.getByLabel("Mobil").fill("0170 1234567");
    // Wie der Assistent in iOS: oben die Fortschrittslinie mit einem Stück je
    // Schritt, darüber klein "Konto einrichten · Schritt n von m", der Titel
    // groß links, jedes Feld ein Kasten.
    await expect(page.locator(".onboarding-kicker")).toHaveText("Konto einrichten · Schritt 1 von 4");
    await expect(page.locator(".onboarding-leiste-titel")).toHaveText("Schritt 1 von 4");
    await expect(page.locator(".onboarding-schritte li")).toHaveCount(4);
    await expect(page.getByRole("heading", { level: 1 })).toHaveCSS("text-align", "left");
    const kasten = page.locator(".onboarding-inhalt .formraster label", { has: page.getByLabel("Vorname") });
    await expect(kasten).toHaveCSS("border-top-width", "1px");
    // Im ersten Schritt gibt es kein "Zurück".
    await expect(page.getByRole("link", { name: "Zurück", exact: true })).toHaveCount(0);
    await page.getByRole("button", { name: "Daten bestätigen" }).click();

    // Schritt: Rechtliches - erst mit allen drei Häkchen.
    await schritt(page, TITEL.rechtliches);
    const weiter = page.getByRole("button", { name: "Zustimmen und weiter" });
    await expect(weiter).toBeDisabled();
    await page.getByLabel(/Ich akzeptiere die Satzung/).check();
    await page.getByLabel(/Ich akzeptiere die Beitragsordnung/).check();
    await page.getByLabel(/Datenschutzerklärung zur Kenntnis genommen/).check();
    await weiter.click();

    // Schritt: Notfallkontakt - bei Erwachsenen freiwillig.
    await schritt(page, TITEL.notfallkontakt);
    // "Zurück" rund oben links, "Überspringen" als Textknopf ohne Fläche.
    await expect(page.getByRole("link", { name: "Zurück", exact: true })).toHaveAttribute("href", "/onboarding?schritt=rechtliches");
    await expect(page.getByRole("button", { name: "Überspringen" })).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
    await page.getByRole("button", { name: "Überspringen" }).click();

    // Schritt: Mandat
    await schritt(page, TITEL.mandat);
    await expect(page.locator(".mandatstext")).toContainText("Ich ermächtige");
    await expect(page.locator("dt", { hasText: "Beitragsart" })).toBeVisible();
    await expect(page.getByRole("textbox", { name: /^Kontoinhaber/ })).toHaveValue("Nora Neu");

    const knopf = page.getByRole("button", { name: "Mandat erteilen und Konto freischalten" });
    await page.getByLabel("IBAN").fill("DE89370400440532013001");
    await page.getByLabel("IBAN").blur();
    await expect(page.getByText("Diese IBAN ist nicht gültig")).toBeVisible();
    await page.getByLabel(/Ich erteile dieses SEPA-Lastschriftmandat/).check();
    await expect(knopf).toBeDisabled();

    await page.getByLabel("IBAN").fill(IBAN);
    await expect(page.getByText("Diese IBAN ist nicht gültig")).toHaveCount(0);
    await knopf.click();

    // Freigeschaltet: jetzt die freiwilligen Schritte, alle überspringbar.
    await schritt(page, TITEL.einwilligungen);
    await expect(page.getByText("Schritt 1 von 3", { exact: true })).toBeVisible();
    await expect(page.getByText("Freiwillig – du kannst jeden Schritt überspringen.")).toBeVisible();
    // Nichts vorausgewählt.
    for (const box of await page.locator(".schalter input[type=checkbox]").all()) {
      await expect(box).not.toBeChecked();
    }
    // Jeder der drei Schritte ließe sich überspringen. Hier wird ausgefüllt und
    // gespeichert, damit auch das Speichern einmal durchläuft.
    await expect(page.getByRole("button", { name: "Überspringen" })).toBeVisible();
    await page.getByRole("switch", { name: /^Fotos und Veröffentlichung/ }).check();
    await page.getByRole("button", { name: "Speichern und weiter" }).click();

    await schritt(page, TITEL.tennis);
    await expect(page.getByRole("button", { name: "Überspringen" })).toBeVisible();
    // Eine unmögliche LK lehnt schon das Formular ab.
    await page.getByLabel(LK_FELD_LABEL).fill("30");
    await page.getByRole("button", { name: "Speichern und weiter" }).click();
    await expect(page.getByText(LK_FELD_FEHLER)).toBeVisible();
    await page.getByLabel(LK_FELD_LABEL).fill("18,4");
    await page.getByLabel("nuLiga-ID").fill("e2e-onboarding");
    await page.getByRole("button", { name: "Speichern und weiter" }).click();

    await schritt(page, TITEL.einstellungen);
    await expect(page.getByRole("button", { name: "Überspringen" })).toBeVisible();
    // Ohne Wahl gilt "Nur Wichtiges" (private.mail_vorliebe).
    await expect(page.getByRole("radio", { name: "Nur Wichtiges" })).toBeChecked();
    await page.getByRole("radio", { name: "Keine E-Mails" }).check();
    await page.getByRole("button", { name: "Speichern und loslegen" }).click();
    await page.waitForURL((u) => u.pathname === "/", { timeout: 20_000 });

    // Was im Onboarding gewählt wurde, steht danach im Konto.
    await page.goto("/konto/einwilligungen");
    await expect(page.getByRole("switch", { name: "Fotos und Veröffentlichung" })).toBeChecked();
    await expect(page.getByRole("switch", { name: "Vereinsnachrichten per E-Mail" })).not.toBeChecked();
    const mails = page.getByRole("combobox", { name: "E-Mail-Benachrichtigungen" });
    await expect(mails.locator("option:checked")).toHaveText("Keine E-Mails");

    await page.goto("/konto/tennis");
    const tennis = page.locator('section[aria-label="Tennis"]');
    await expect(tennis.getByLabel(LK_FELD_LABEL)).toHaveValue("LK18,4");
    await expect(tennis.getByLabel("nuLiga-ID")).toHaveValue("e2e-onboarding");

    // Jetzt ist der Plan erreichbar, und das Onboarding führt zurück nach Home.
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/plan/);
    await page.goto("/onboarding");
    await expect(page).toHaveURL((u) => u.pathname === "/");

    // Das Mandat steht unter Konto → Bank, ohne Hinweis auf Überweisung.
    await page.goto("/konto/bank");
    await expect(page.getByText("Erteilt am")).toBeVisible();
    await expect(page.getByText("•••• 3000")).toBeVisible();
    await expect(page.getByText(/TCM-/)).toBeVisible();
    await expect(page.getByText(/Überweisung/)).toHaveCount(0);
  });

  // TCM-111: Ida ist minderjährig, hat einen eigenen Zugang und ein offenes
  // Onboarding, Eva vertritt sie. Ihre Daten darf sie nicht selbst ändern
  // (minderjaehrige.erlaubt ohne daten_aendern). Früher stand hier das
  // Formular „Deine Daten“, und jedes Absenden endete mit „Deine Daten ändert
  // dein Elternteil.“ Der Test ändert nichts an Ida.
  test("Kind Ida: Hinweis statt Formular, Abmelden und Noch einmal prüfen", async ({ page }) => {
    await anmelden(page, NUTZER.kind_neu);
    await expect(page).toHaveURL(/\/onboarding/);
    const titel = page.getByRole("heading", { level: 1, name: `${ONBOARDING_ELTERNTEIL_TITEL}.` });
    await expect(titel).toBeVisible({ timeout: 20_000 });
    await expect(titel).toHaveCSS("font-family", /Space Grotesk/);
    await expect(page.getByText(/unter Familie an/)).toBeVisible();
    // Kein Formular und kein Fortschritt, auch nicht mit Schritt in der Adresse.
    await expect(page.getByLabel("Vorname")).toHaveCount(0);
    await expect(page.locator(".onboarding-schritte")).toHaveCount(0);
    await page.goto("/onboarding?schritt=stammdaten");
    await expect(titel).toBeVisible();
    await expect(page).toHaveURL(/\/onboarding$/);
    await expect(page.getByLabel("Vorname")).toHaveCount(0);
    // Die übrige App bleibt gesperrt.
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/onboarding/);

    // Noch einmal prüfen: Eva ist noch nicht fertig, Ida bleibt hier.
    await page.getByRole("button", { name: "Noch einmal prüfen" }).click();
    await expect(page.getByRole("status").filter({ hasText: ONBOARDING_ELTERNTEIL_NOCH_OFFEN })).toBeVisible();
    await expect(titel).toBeVisible();

    // Abmelden führt zur Anmeldung.
    await page.getByRole("button", { name: "Abmelden" }).click();
    await expect(page).toHaveURL(/\/login/);
  });

  // TCM-111, Prüfung zu PR #284: Steht ein Schritt in der Adresse, der nach
  // dem Abschluss erreichbar ist (tennis, einwilligungen, einstellungen),
  // führte „Noch einmal prüfen“ nach dem Abschluss durch das Elternteil in
  // diesen Schritt statt in die App. Der Test schließt nur Idas Onboarding
  // per psql ab und öffnet es danach wieder.
  test.describe("Kind Ida: Elternteil ist fertig", () => {
    test.skip(!istLokalerStack(), "setzt Idas Onboarding per psql, nur gegen den lokalen Stack");
    const IDA = PERSON_ID.kind_neu;
    test.afterEach(() =>
      sqlLokal(
        `update public.personen set onboarding_abgeschlossen_am = null where id = '${IDA}';`,
        "Idas Onboarding ließ sich nicht wieder öffnen",
      ),
    );

    test("Noch einmal prüfen führt in die App, auch mit Schritt in der Adresse", async ({ page }) => {
      await anmelden(page, NUTZER.kind_neu);
      await page.goto("/onboarding?schritt=tennis");
      const titel = page.getByRole("heading", { level: 1, name: `${ONBOARDING_ELTERNTEIL_TITEL}.` });
      await expect(titel).toBeVisible({ timeout: 20_000 });

      // Eva schließt ab (hier per psql).
      sqlLokal(
        `update public.personen set onboarding_abgeschlossen_am = now() where id = '${IDA}';`,
        "Idas Onboarding ließ sich nicht abschließen",
      );
      await page.getByRole("button", { name: "Noch einmal prüfen" }).click();
      await expect(page.getByRole("heading", { level: 1, name: "Hallo, Ida" })).toBeVisible({ timeout: 20_000 });
      await expect(page).not.toHaveURL(/\/onboarding/);
    });
  });

  test("Bestand: mitglied@ sieht kein Onboarding", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await expect(page).not.toHaveURL(/\/onboarding/);
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/plan/);
    await page.goto("/onboarding");
    await expect(page).toHaveURL((u) => u.pathname === "/");
  });

  test("Satzung und Beitragsordnung sind ohne Anmeldung lesbar", async ({ page }) => {
    await page.goto("/beitragsordnung");
    await expect(page.getByRole("heading", { level: 1, name: "Beitragsordnung." })).toBeVisible();
    await page.goto("/datenschutz");
    await expect(page.getByText(/Version 1, gültig ab/)).toBeVisible();
  });
});
