import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Abgleich nach dem Schlusspaket, Teil Web (docs/umbau/24-abgleich.md).
 *
 * Je Punkt mit Oberfläche ein Test. Kein Test überspringt still: Fehlt der
 * Zustand aus dem Seed, scheitert er. Was ein Test an der Datenbank ändert,
 * räumt er am Ende selbst wieder ab (sqlLokal, nur gegen den lokalen Stack).
 */

// ---------------------------------------------------------------------------
// Y-a Getränke bei einer Frist von 0 Minuten
// ---------------------------------------------------------------------------

test.describe("Y-a Getränke", () => {
  let vorher = "";
  test.beforeEach(() => {
    vorher = sqlWert(`select wert::text from public.einstellungen where schluessel = 'getraenke.storno_minuten'`, "Minuten lesen");
  });
  test.afterEach(() => {
    sqlLokal(`update public.einstellungen set wert = '${vorher}'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten zurück");
  });

  test("bei 0 Minuten: „Eine Entnahme nimmt der Vorstand zurück.“", async ({ page }) => {
    expect(vorher).not.toBe("");
    sqlLokal(`update public.einstellungen set wert = '0'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten auf 0");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.locator(".gruppen-fuss", { hasText: "Eine Entnahme" })).toHaveText("Eine Entnahme nimmt der Vorstand zurück.");
    await expect(page.locator("main")).not.toContainText("selbst zurücknehmen");
  });

  test("bei 1 Minute steht „1 Minute lang“", async ({ page }) => {
    expect(vorher).not.toBe("");
    sqlLokal(`update public.einstellungen set wert = '1'::jsonb where schluessel = 'getraenke.storno_minuten';`, "Minuten auf 1");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.locator(".gruppen-fuss", { hasText: "Eine Entnahme" })).toHaveText(
      "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
    );
  });
});

// ---------------------------------------------------------------------------
// Y-b Abrechnung bei nicht aktivem Mandat
// ---------------------------------------------------------------------------

test.describe("Y-b Abrechnung", () => {
  test.use({ viewport: { width: 1280, height: 900 } });
  const clara = PERSON_ID.clara;
  const bank = "00000000-0000-4000-a000-0000000024b1";
  const mandat = "00000000-0000-4000-a000-0000000024b2";

  // Ein Mandat wird nie gelöscht und ein widerrufenes nie wieder aktiv
  // (private.mandat_schuetzen). Der Test legt Clara deshalb ein schon
  // widerrufenes Mandat an und räumt es danach mit abgeschalteten Triggern
  // ab (session_replication_role, nur in dieser Transaktion, nur lokal).
  const aufraeumen = () => sqlLokal(`
    begin;
    set local session_replication_role = replica;
    delete from public.mandate where id = '${mandat}';
    delete from public.bankverbindungen where id = '${bank}';
    commit;
  `, "Mandat von Clara entfernen");
  test.beforeEach(aufraeumen);
  test.afterEach(aufraeumen);

  test("ohne je ein Mandat „Noch kein Mandat …“, nach dem Widerruf das letzte Mandat mit Marke", async ({ page }) => {
    expect(sqlWert(`select count(*) from public.mandate where person_id = '${clara}'`, "Mandate von Clara")).toBe("0");
    await anmelden(page, NUTZER.clara);
    await page.goto("/konto/abrechnung");
    const zeile = page.locator("a.abr-mandat small");
    await expect(zeile).toHaveText("Noch kein Mandat – der Vorstand meldet sich.");

    sqlLokal(`
      begin;
      set local session_replication_role = replica;
      insert into public.bankverbindungen (id, person_id, iban_ende, inhaber, bank_name)
        values ('${bank}', '${clara}', '4321', 'Clara Cross', 'Testbank');
      insert into public.mandate (id, person_id, bankverbindung_id, referenz, erteilt_am, stand, beendet_am)
        values ('${mandat}', '${clara}', '${bank}', 'E2E-Y-B-CLARA', current_date - 30, 'widerrufen', current_date);
      commit;
    `, "Widerrufenes Mandat für Clara anlegen");

    await page.reload();
    await expect(zeile).toHaveText("Mandat widerrufen · IBAN •••• 4321");
    await expect(page.locator("main")).not.toContainText("Noch kein Mandat");
    // Dieselbe Marke wie auf /konto/bank.
    await page.goto("/konto/bank");
    await expect(page.locator(".mandat .kopf .marke-klein")).toHaveText("Mandat widerrufen");
  });
});
