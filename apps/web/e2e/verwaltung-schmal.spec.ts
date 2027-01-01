import { expect, test, type Page } from "@playwright/test";
import { aktionenHalten, anmelden, anmeldenImFormular, freieStunde, NUTZER, PERSON_ID, platzId, tagIn, waehleUndBuche } from "./hilfen";
import { sqlLokal } from "./lokale-db";

/**
 * Unter 1024 px gelten Platzrechte nur für Sperrungen und Serien: Mit einer Buchung können Vorstand und Platzwart
 * dort nur, was jedes Mitglied kann (docs/design/web.md, „Verwaltung am Telefon“). Ab 1024 px verwalten sie alles.
 *
 * Alles um 12 Uhr an einem Mittwoch in vier bis fünf Wochen, dort liegt sonst nur das Mannschaftstraining des Seeds
 * (Platz 4, 18 Uhr; es reicht 55 Tage ab dem letzten `db:reset`). Die gespielte Buchung liegt lange zurück, so hängt
 * „nach Spielbeginn“ nicht an der Uhrzeit.
 */
const TAG = [28, 29, 30, 31, 32, 33, 34].map(tagIn).find((t) => new Date(`${t}T12:00:00Z`).getUTCDay() === 3)!;
const FRUEHER = tagIn(-40);
const TITEL = "ZZTest Linien";

const id = (nr: number) => `00000000-0000-4000-e200-${String(nr).padStart(12, "0")}`;
const FREMD = id(1), OFFEN = id(2), SPERRE = id(3), GESPIELT = id(4);
const EIGEN = { vorstand: id(5), platzwart: id(6) };
const ALLE = [FREMD, OFFEN, SPERRE, GESPIELT, EIGEN.vorstand, EIGEN.platzwart].map((i) => `'${i}'`).join();
const loeschen = `delete from public.belegungen where id in (${ALLE});`;

test.beforeEach(() => sqlLokal(`
  ${loeschen}
  insert into public.belegungen (id, platz_id, zeit, sorte, belegungsart_id, person_id, titel, sucht_mitspieler)
  select v.id::uuid, v.platz::uuid, tstzrange(b.beginn, b.beginn + interval '1 hour'), a.sorte, a.id, v.person::uuid, v.titel, v.sucht
    from (values
      ('${FREMD}', '${platzId(1)}', '${TAG}', 'einzel', '${PERSON_ID.bernd}', null, false),
      ('${OFFEN}', '${platzId(2)}', '${TAG}', 'einzel', '${PERSON_ID.bernd}', null, true),
      ('${SPERRE}', '${platzId(3)}', '${TAG}', 'platzpflege', null, '${TITEL}', false),
      ('${GESPIELT}', '${platzId(1)}', '${FRUEHER}', 'einzel', '${PERSON_ID.bernd}', null, false),
      ('${EIGEN.vorstand}', '${platzId(5)}', '${TAG}', 'einzel', '${PERSON_ID.vorstand}', null, false),
      ('${EIGEN.platzwart}', '${platzId(6)}', '${TAG}', 'einzel', '${PERSON_ID.platzwart}', null, false)
    ) v (id, platz, tag, art, person, titel, sucht)
    join public.belegungsarten a on a.schluessel = v.art
    cross join lateral (select (v.tag || ' 12:00')::timestamp at time zone 'Europe/Berlin' as beginn) b;
  insert into public.mitspieler (belegung_id, person_id)
  select id, '${PERSON_ID.clara}' from public.belegungen where id in (${ALLE}) and sorte = 'buchung' and not sucht_mitspieler;
`, "Buchungen anlegen"));
test.afterAll(() => sqlLokal(loeschen, "Buchungen löschen"));

const fenster = (page: Page) => page.locator("dialog.fenster");
const block = (page: Page, welche: string) => page.locator(`[data-belegung="${welche}"]`);
const breite = (page: Page, width: number) => page.setViewportSize({ width, height: 844 });
const oeffnetEtwas = (page: Page, welche: string) => block(page, welche).evaluate((el) => el.tagName === "BUTTON");

/** Die Aufschriften aller Knöpfe im Blatt, das ein Klick auf diese Belegung öffnet. Danach ist es wieder zu. */
async function knoepfe(page: Page, welche: string) {
  await page.locator(welche.startsWith(".") ? welche : `[data-belegung="${welche}"]`).click();
  await expect(fenster(page)).toBeVisible();
  const texte = (await fenster(page).getByRole("button").allInnerTexts()).map((t) => t.trim()).filter(Boolean);
  await fenster(page).getByRole("button", { name: "Schließen" }).click();
  await expect(fenster(page)).toHaveCount(0);
  return texte;
}

for (const [konto, pfad] of [["vorstand", "/plan"], ["platzwart", "/admin/plaetze"]] as const) {
  test(`${konto} auf ${pfad}: am Handy Sperrungen und Serien, am Rechner auch fremde Buchungen`, async ({ page }) => {
    test.slow(); // rund zwanzig Blätter
    const fehler: string[] = [];
    page.on("pageerror", (e) => fehler.push(e.message));
    await breite(page, 1280);
    await anmeldenImFormular(page, NUTZER[konto]); // auch dabei kein Fehler
    await page.goto(`${pfad}?tag=${TAG}`);
    const verwaltung = pfad !== "/plan";
    const serie = `.spalte[aria-label="Platz 4"] .beleg.serie`;

    // Breit zuerst: Erst mit React wird die fremde Buchung zum Knopf, danach zählt jeder Klick.
    for (const px of [1280, 1024, 820, 390]) {
      const rechner = px >= 1024;
      await breite(page, px);
      await expect.poll(() => oeffnetEtwas(page, FREMD), `${px} px`).toBe(rechner);
      if (rechner) {
        expect(await knoepfe(page, FREMD)).toEqual(["Bearbeiten", "Teilen", "Umsetzen", "Buchung stornieren"]);
      } else {
        // Nur Anzeige: Vorgelesen wird, was dasteht.
        const gelesen = await page.locator('.spalte[aria-label="Platz 1"]').ariaSnapshot();
        expect(gelesen).toMatch(/12:00–13:00/);
        expect(gelesen).toMatch(/Block/);
        expect(gelesen).toMatch(/Cross/);
        expect(gelesen).not.toContain("verwalten");
      }
      expect(await knoepfe(page, OFFEN)).toEqual(rechner
        ? ["Bearbeiten", "Teilen", "Umsetzen", "Buchung stornieren", "Mitspielen"]
        : ["Teilen", "Mitspielen"]);
      expect(await knoepfe(page, EIGEN[konto])).toEqual(["Bearbeiten", "Teilen", ...(rechner ? ["Umsetzen"] : []), "Buchung stornieren"]);
      expect(await knoepfe(page, SPERRE)).toEqual(["Bearbeiten", "Sperrung aufheben"]);
      expect(await knoepfe(page, serie)).toEqual([verwaltung ? "Nur diesen Termin absagen" : "Fällt diese Woche aus"]);
      if (verwaltung) {
        await expect(page.getByText("Klick auf einen Termin zeigt Details.")).toBeVisible({ visible: rechner });
        await waehleUndBuche(page, freieStunde(page, "Platz 7", "12:00"));
        await expect(fenster(page).getByRole("button", { name: "Stattdessen sperren" })).toBeVisible();
        await fenster(page).getByRole("button", { name: "Schließen" }).click();
        // Am Handy bleibt die Zeit danach gewählt.
        const auswahl = page.getByRole("region", { name: "Auswahl" });
        if (!rechner) await auswahl.getByRole("button", { name: /buchen$/ }).press("Escape");
        await expect(auswahl).toHaveCount(0);
      }
    }

    await breite(page, 1280);
    await page.goto(`${pfad}?tag=${FRUEHER}`);
    await expect.poll(() => oeffnetEtwas(page, GESPIELT)).toBe(true);
    expect(await knoepfe(page, GESPIELT)).toEqual(["Bearbeiten", "Teilen", "Buchung stornieren"]);
    await breite(page, 820);
    await expect.poll(() => oeffnetEtwas(page, GESPIELT)).toBe(false);
    expect(fehler).toEqual([]);
  });
}

test("wechselt die Breite bei offenem Blatt, bleibt es, wie es aufging", async ({ page }) => {
  await breite(page, 1280);
  await anmelden(page, NUTZER.platzwart);
  await page.goto(`/admin/plaetze?tag=${TAG}`);
  await expect.poll(() => oeffnetEtwas(page, FREMD)).toBe(true);
  await breite(page, 390);
  await expect.poll(() => oeffnetEtwas(page, FREMD)).toBe(false);
  const blatt = fenster(page), umsetzen = blatt.getByRole("button", { name: "Umsetzen", exact: true });

  // Schmal geöffnet: Der Grund bleibt stehen, und auch danach kommt nichts dazu. Erst das nächste Blatt ist das vom Rechner.
  await block(page, EIGEN.platzwart).click();
  await blatt.getByRole("button", { name: "Buchung stornieren" }).click();
  await blatt.getByLabel("Grund (freiwillig)").fill("ZZTest Regen");
  await breite(page, 1280);
  await expect.poll(() => oeffnetEtwas(page, FREMD)).toBe(true);
  await expect(blatt.getByLabel("Grund (freiwillig)")).toHaveValue("ZZTest Regen");
  await blatt.getByRole("button", { name: "Doch nicht" }).click();
  await expect(blatt.getByRole("button", { name: "Teilen" })).toBeVisible();
  await expect(umsetzen).toHaveCount(0);
  await blatt.getByRole("button", { name: "Schließen" }).click();
  await block(page, EIGEN.platzwart).click();
  await expect(umsetzen).toBeVisible();

  // Am Rechner geöffnet: Die fremde Buchung lässt sich noch zu Ende umsetzen oder stornieren.
  await block(page, FREMD).click();
  await umsetzen.click();
  await blatt.getByLabel("Grund", { exact: true }).fill("ZZTest nass");
  await breite(page, 820);
  await expect.poll(() => oeffnetEtwas(page, FREMD)).toBe(false);
  await expect(blatt.getByLabel("Grund", { exact: true })).toHaveValue("ZZTest nass");
  await expect(blatt.getByLabel("Grund", { exact: true }), "das Blatt bleibt im Bild").toBeInViewport({ ratio: 1 });
  await expect(blatt.getByRole("button", { name: "Hierhin umsetzen" })).toBeEnabled();
  await blatt.getByRole("button", { name: "Doch nicht" }).click();
  await blatt.getByRole("button", { name: "Buchung stornieren" }).click();
  await blatt.getByLabel("Grund", { exact: true }).fill("ZZTest Regen");

  // Auch eine laufende Anfrage endet wie gewohnt.
  const aktionen = await aktionenHalten(page);
  await blatt.getByRole("button", { name: "Wirklich stornieren" }).click();
  await aktionen.unterwegs();
  await breite(page, 1280);
  await expect.poll(() => oeffnetEtwas(page, FREMD)).toBe(true);
  await breite(page, 390);
  await expect(blatt.getByLabel("Grund", { exact: true })).toHaveValue("ZZTest Regen");
  await aktionen.laufen();
  await expect(blatt).toHaveCount(0, { timeout: 15_000 }); // nach dem Haken; bei einem Nein bliebe es
  await expect(block(page, FREMD)).toHaveCount(0);
});
