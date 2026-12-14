import { expect, test } from "@playwright/test";
import {
  anmelden,
  gebuchtFertig,
  MITSPIELER,
  mitspielerWaehlen,
  NUTZER,
  oeffneFreieStunde,
  PERSON_ID,
  platzId,
  tagIn,
} from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * „Buchen für“ (docs/design/web.md, Entscheidung 13.12.2026): Die Person wählt
 * das Buchungsblatt, nicht der Umschalter. Eva ist kein Mitglied, vertritt
 * aber Kai und Lina, beide Mitglied. Vorgewählt ist die erste buchbare Person.
 *
 * Termin: Tag +6, Platz 6 13:00 (im Fenster, das der Seed frei hält).
 */

const TAG = tagIn(6);
const PLATZ = "Platz 6";
const ZEIT = "13:00";

test.describe("Buchen für", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("Eva bucht für Lina, das Spiel trägt Linas Namen und lässt sich stornieren", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    // Ohne Umschalter: Plätze gibt es, weil ein vertretenes Kind Mitglied ist.
    const menue = page.getByRole("navigation", { name: "Hauptmenü" }).first();
    await expect(menue.getByRole("link", { name: "Plätze" })).toBeVisible();

    const fenster = await oeffneFreieStunde(page, TAG, PLATZ, ZEIT);
    const wahl = fenster.getByRole("group", { name: "Buchen für" });
    await expect(wahl.getByRole("radio")).toHaveCount(2);
    await expect(wahl.getByRole("radio", { name: "Kai" })).toBeChecked();
    await wahl.getByRole("radio", { name: "Lina" }).check();
    await expect(wahl.getByRole("radio", { name: "Lina" })).toBeChecked();
    // Lina steht schon als Spielerin im Kreis; dazu ein Mitspieler (Mitspielerpflicht).
    await mitspielerWaehlen(fenster, MITSPIELER.bernd);

    await fenster.getByRole("button", { name: `${PLATZ} für Lina buchen` }).click();
    await gebuchtFertig(page);

    // In der Datenbank hat Lina gebucht, nicht Eva und nicht Kai.
    const bucher = sqlWert(
      `select person_id from public.belegungen
        where platz_id = '${platzId(6)}' and storniert_am is null
          and lower(zeit) = ('${TAG} ${ZEIT}'::timestamp at time zone 'Europe/Berlin')`,
      "Bucher lesen",
    );
    expect(bucher).toBe(PERSON_ID.lina);

    // Im Plan steht das Spiel wie ein eigenes, mit Linas Namen.
    await page.getByRole("button", { name: `Buchung ${ZEIT} auf ${PLATZ} verwalten` }).click();
    const verwalten = page.locator("dialog.fenster");
    await expect(verwalten.locator(".blatt-marke")).toContainText("Spiel von Lina");

    // Das Storno läuft für Lina (eigener Kopf je Aufruf).
    await verwalten.getByRole("button", { name: "Buchung stornieren" }).click();
    await verwalten.getByRole("button", { name: "Wirklich stornieren" }).click();
    await expect(page.getByRole("button", { name: `Buchung ${ZEIT} auf ${PLATZ} verwalten` })).toHaveCount(0, {
      timeout: 15_000,
    });
  });

  test("die Kontingentzeile auf „Termine“ nennt das vorgewählte Kind", async ({ page }) => {
    // Lokal ist das Kontingent unbegrenzt (0), dann fehlt die Zeile. Ein großes
    // Kontingent zeigt sie, ohne dass parallele Tests an die Grenze stoßen.
    const setzen = (wert: number) =>
      sqlLokal(
        `update public.einstellungen set wert = '${wert}'::jsonb where schluessel = 'buchung.max_offen'`,
        "Kontingent setzen",
      );
    setzen(50);
    try {
      await anmelden(page, NUTZER.eltern);
      await page.goto("/plan/spiele");
      // Eva ist kein Mitglied, das Kontingent ist das von Kai (vorgewählt).
      await expect(page.locator(".plan-eckdaten")).toContainText("Kontingent von Kai:");
    } finally {
      setzen(0);
    }
  });

  test("ein normales Mitglied sieht keine Wahl", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    const fenster = await oeffneFreieStunde(page, TAG, PLATZ, ZEIT);
    await expect(fenster.locator(".fuer-wahl")).toHaveCount(0);
    await expect(fenster.getByRole("button", { name: `${PLATZ} buchen` })).toBeVisible();
    await page.keyboard.press("Escape");
  });
});
