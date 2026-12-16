import { expect, test, type Page } from "@playwright/test";
import { berlinTime, NAMEN_VERBORGEN_TEXT } from "@tcm/core";
import { anmelden, NUTZER, PERSON_ID, platzId, tagIn } from "./hilfen";
import { FREMDE_BUCHUNG } from "./testbestand-zuruecksetzen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Namen in der Belegung abschaltbar (TCM-120). Die Regel steht in der
 * Datenbank (tagesplan, pgTAP 35_namen_sichtbar); hier geht es darum, dass
 * der Schalter in der Verwaltung sie umstellt und der Plan den Fall ohne
 * Namen richtig zeigt.
 *
 * Termine (Tag +1, siehe ablaeufe.spec.ts):
 *   Platz 8 12:00  fremde Buchung aus dem globalSetup (Bernd Block mit Clara Cross)
 *   Platz 7 13:00  eigene Buchung von Anna mit Clara Cross, legt dieser Test an
 */

const EIGENE = { platz: "Platz 7", nr: 7, minute: 13 * 60, zeit: "13:00" } as const;
const SCHALTER = "Mitglieder sehen in der Belegung, wer einen Platz gebucht hat.";

function block(page: Page, platz: string, zeit: string) {
  return page.locator(`.plan-raster .spalte[aria-label="${platz}"] .beleg`).filter({ hasText: `${zeit}–` });
}

test.describe("Namen in der Belegung", () => {
  test.describe.configure({ mode: "serial" });

  let eigeneId: string | null = null;

  test.beforeAll(async () => {
    const anna = await alsKonto(NUTZER.mitglied);
    const { data, error } = await anna.rpc("buchung_anlegen", {
      p_platz: platzId(EIGENE.nr),
      p_beginn: berlinTime(tagIn(1), EIGENE.minute).toISOString(),
      p_art: "einzel",
      p_mitspieler: [PERSON_ID.clara],
    });
    expect(error).toBeNull();
    eigeneId = data as string;
  });

  // Wieder an, auch wenn ein Test mittendrin scheitert: sonst kippen andere Specs.
  test.afterAll(async () => {
    const admin = await alsKonto(NUTZER.admin);
    const { error } = await admin.rpc("einstellungen_setzen", { p_werte: { "buchung.namen_sichtbar": true } });
    expect(error).toBeNull();
    if (eigeneId) await (await alsKonto(NUTZER.mitglied)).rpc("buchung_stornieren", { p_id: eigeneId });
  });

  test("Vorstand schaltet die Namen aus", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto("/admin/einstellungen/buchen");
    const form = page.getByRole("form", { name: "Regeln fürs Buchen" });
    const schalter = form.getByRole("checkbox", { name: SCHALTER });
    await expect(schalter).toBeChecked();
    await expect(page.locator(".vorschau-beleg")).toContainText("Becker");

    await schalter.uncheck();
    await expect(page.locator(".vorschau-beleg")).toContainText(NAMEN_VERBORGEN_TEXT);
    await form.getByRole("button", { name: "Speichern" }).click();
    await expect(page.locator(".hinweis.erfolg").first()).toContainText("gespeichert", { timeout: 15_000 });

    await page.reload();
    await expect(page.getByRole("form", { name: "Regeln fürs Buchen" }).getByRole("checkbox", { name: SCHALTER })).not.toBeChecked();
    const admin = await alsKonto(NUTZER.admin);
    const { data } = await admin.from("einstellungen").select("wert").eq("schluessel", "buchung.namen_sichtbar").single();
    expect(data?.wert).toBe(false);
  });

  test("Mitglied sieht eine fremde Buchung als „Gebucht“, die eigene mit Namen", async ({ page }) => {
    await anmelden(page, NUTZER.mitglied);
    await page.goto(`/plan?tag=${tagIn(FREMDE_BUCHUNG.inTagen)}`);

    const fremd = block(page, FREMDE_BUCHUNG.platz, FREMDE_BUCHUNG.zeit);
    await expect(fremd).toHaveCount(1);
    // Sichtbar steht „Gebucht“, vorgelesen dazu die Art; kein Name, nichts zum Anklicken.
    await expect(fremd).toContainText(NAMEN_VERBORGEN_TEXT);
    await expect(fremd).toContainText("Einzel");
    await expect(fremd).not.toContainText("Block");
    await expect(fremd).not.toContainText("Cross");
    await expect(fremd).not.toContainText("belegt");
    expect(await fremd.evaluate((e) => e.tagName)).not.toBe("BUTTON");

    const eigen = block(page, EIGENE.platz, EIGENE.zeit);
    await expect(eigen).toHaveClass(/eigen/);
    await expect(eigen).toContainText("Clara Cross");
    await expect(eigen).not.toContainText(NAMEN_VERBORGEN_TEXT);
  });

  test("Vorstand sieht weiter alle Namen", async ({ page }) => {
    await anmelden(page, NUTZER.vorstand);
    await page.goto(`/plan?tag=${tagIn(FREMDE_BUCHUNG.inTagen)}`);
    const fremd = block(page, FREMDE_BUCHUNG.platz, FREMDE_BUCHUNG.zeit);
    await expect(fremd).toContainText("Bernd Block");
    await expect(fremd).toContainText("Clara Cross");
    await expect(fremd).not.toContainText(NAMEN_VERBORGEN_TEXT);
  });
});
