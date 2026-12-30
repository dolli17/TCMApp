import { readFile } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Viele Forderungen in der Kasse. Der Browser berechnet nur die Zeilen im Bild, und ein Häkchen zeichnet nur seine Zeile.
 * Auswahl, Summe, CSV und die vorgewählte Forderung meinen trotzdem immer die ganze Ansicht: Daran hängen Zahlungen.
 */
const ZWECK = "ZZTestViele", ANZAHL = 300;
const sql = (was: string, zweck: string) =>
  sqlLokal(`begin; set local session_replication_role = replica; ${was}; commit;`, zweck);
const wegraeumen = () => sql(`delete from public.forderungen where bezeichnung like '${ZWECK}%'`, "Forderungen wegräumen");

test.beforeAll(() => {
  wegraeumen();
  sql(`insert into public.forderungen (person_id, art, betrag_cent, bezeichnung, faellig_ab)
       select '${PERSON_ID.clara}', 'sonstiges', 100, '${ZWECK} ' || i, current_date - i from generate_series(1, ${ANZAHL}) i`, "Forderungen anlegen");
});
test.afterAll(wegraeumen);

/** Zählt, wie oft ein Betrag gezeichnet wird: einmal je Zeile, die React neu zeichnet. */
async function gezeichnet(page: Page) {
  await page.addInitScript(() => {
    const echt = Object.getOwnPropertyDescriptor(Intl.NumberFormat.prototype, "format")!;
    let n = 0;
    Object.defineProperty(Intl.NumberFormat.prototype, "format", { ...echt, get() { n++; return echt.get!.call(this); } });
    Object.assign(window, { betraege: () => { const bisher = n; n = 0; return bisher; } });
  });
  return () => page.evaluate(() => (window as unknown as { betraege: () => number }).betraege());
}

test("auch außerhalb des Bilds zählt jede Forderung, und ein Häkchen zeichnet nicht alle neu", async ({ page }) => {
  const letzte = sqlWert(`select id from public.forderungen where bezeichnung = '${ZWECK} ${ANZAHL}'`, "Kennung lesen");
  const betraege = await gezeichnet(page);
  await anmelden(page, NUTZER.vorstand);
  await page.goto(`/admin/finanzen?abschnitt=forderungen&stand=offen&forderung=${letzte}`);

  // Vom Mitglied aus vorgewählt: offen, auch weit hinten. Beim Schließen kommt der Browser zu ihrer Zeile.
  const detail = page.getByRole("complementary", { name: "Forderung von Clara Cross" });
  await expect(detail).toContainText(`${ZWECK} ${ANZAHL}`);
  const ausloeser = page.locator(`button[aria-label="Clara Cross, ${ZWECK} ${ANZAHL} öffnen"]`);
  await expect(page.locator('.fz-tabelle tr[aria-selected="true"]')).toContainText(`${ZWECK} ${ANZAHL}`);
  const berechnet = () => ausloeser.evaluate((el) => el.checkVisibility({ contentVisibilityAuto: true }));
  expect(await berechnet()).toBe(false);
  await detail.getByRole("button", { name: "Schließen" }).click();
  await expect(ausloeser).toBeFocused();
  await expect(ausloeser).toBeInViewport();
  await expect.poll(berechnet).toBe(true);

  await page.getByLabel("Person oder Zweck suchen").fill(ZWECK);
  await expect(page.locator(".fz-fuss")).toHaveText(new RegExp(`^${ANZAHL} angezeigt`));

  await betraege();
  await page.locator(".fz-tabelle tbody input").first().check();
  const leiste = page.getByRole("region", { name: "Auswahl" });
  await expect(leiste).toContainText("1 ausgewählt");
  expect(await betraege()).toBeLessThan(10);

  await page.getByRole("checkbox", { name: "Alle in dieser Ansicht auswählen" }).check();
  await expect(leiste).toContainText(`${ANZAHL} ausgewählt · ${ANZAHL},00`);
  const download = page.waitForEvent("download");
  await leiste.getByRole("button", { name: "Exportieren" }).click();
  const zeilen = (await readFile(await (await download).path(), "utf8")).split("\n").slice(1);
  expect(zeilen).toHaveLength(ANZAHL);
  expect(zeilen.at(-1)).toContain(`${ZWECK} ${ANZAHL}`);
});
