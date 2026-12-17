import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { MANDAT_FEHLT } from "@tcm/core";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Das Mandat im Konto (TCM-123): Ohne Mandat ist die Karte „Offen“ rot und
 * führt zum Mandat, überwiesen wird nicht. Unter „Bankverbindung & Mandat“
 * fügt die Person es selbst hinzu und wechselt es; was schon in einer
 * Bankdatei steckt, läuft über das alte.
 *
 * Alles mit Clara aus dem Seed (kein Mandat, zahlt selbst, offene Forderung).
 * Danach ist sie wieder ohne Mandat, andere Tests rechnen damit.
 */

const SATZ = "Kein Mandat, Lastschrifteinzug nicht möglich. Bitte Mandat hinzufügen.";
// Erfundene IBANs mit gültiger Prüfziffer (Beispiele aus den öffentlichen Testdaten der Banken).
const IBAN_1 = "DE89 3704 0044 0532 0130 00";
const IBAN_2 = "DE02 1203 0000 0000 2020 51";
const EINZUG = "00000000-0000-4000-e000-000000000123";
const LASTSCHRIFT = "00000000-0000-4000-e000-000000000124";

// Mandate, Bankverbindungen und Einzüge löscht die App nie (Trigger); nur hier, wie in onboarding-zuruecksetzen.ts.
const ZURUECK = `
begin;
set local session_replication_role = replica;
delete from public.lastschriften where id = '${LASTSCHRIFT}';
delete from public.einzuege where id = '${EINZUG}';
delete from public.mandate where person_id = '${PERSON_ID.clara}';
delete from public.bankverbindungen where person_id = '${PERSON_ID.clara}';
delete from public.benachrichtigungen where betrifft_id = '${PERSON_ID.clara}' and art in ('zahlt_selbst', 'bankdatei_pruefen');
update public.mitgliedschaften set zahler_id = null where person_id = '${PERSON_ID.clara}';
commit;`;
const zuruecksetzen = () => sqlLokal(ZURUECK, "Clara zurücksetzen");

const karte = (page: Page) => page.locator(".konto-geld");
const blatt = (page: Page, titel: string) => page.getByRole("dialog", { name: titel });

async function erteilen(page: Page, titel: string, iban: string) {
  const d = blatt(page, titel);
  const knopf = d.getByRole("button", { name: titel });
  await d.getByLabel("IBAN").fill(iban);
  await expect(knopf).toBeDisabled();
  await d.getByRole("checkbox", { name: "Ich erteile dieses SEPA-Lastschriftmandat." }).check();
  await knopf.click();
  await expect(page.getByText("Das Mandat ist erteilt.")).toBeVisible();
  await expect(d).toHaveCount(0);
}

test.describe("Mandat im Konto", () => {
  test.beforeEach(zuruecksetzen);
  test.afterEach(zuruecksetzen);

  for (const breite of [1280, 390]) {
    test(`rote Karte führt zum Mandat, danach ist sie blau (${breite} px)`, async ({ page }) => {
      await page.setViewportSize({ width: breite, height: 900 });
      await anmelden(page, NUTZER.clara);
      for (const pfad of ["/konto/abrechnung", "/konto"]) {
        await page.goto(pfad);
        await expect(karte(page)).toHaveClass(/ohne-mandat/);
        await expect(karte(page)).toContainText(SATZ);
        await expect(page.locator("main")).not.toContainText(/überweis/i);
      }

      await karte(page).getByRole("link", { name: "Mandat hinzufügen" }).click();
      await expect(blatt(page, "Mandat hinzufügen")).toBeVisible();

      // Eine falsche Prüfziffer lehnt schon das Formular ab.
      const feld = blatt(page, "Mandat hinzufügen").getByLabel("IBAN");
      await feld.fill("DE00 3704 0044 0532 0130 00");
      await feld.blur();
      await expect(page.getByText("Diese IBAN ist nicht gültig")).toBeVisible();

      await erteilen(page, "Mandat hinzufügen", IBAN_1);
      await expect(page).toHaveURL(/\/konto\/bank$/);
      await expect(page.locator(".mandat .kopf .marke-klein")).toHaveText("Mandat aktiv");
      await expect(page.locator("dl.mandat")).toContainText("•••• 3000");

      for (const pfad of ["/konto", "/konto/abrechnung"]) {
        await page.goto(pfad);
        await expect(karte(page)).not.toHaveClass(/ohne-mandat/);
        await expect(karte(page)).toContainText("Per Lastschrift beim nächsten Einzug");
      }
    });
  }

  test("wechseln: das alte wird widerrufen, der laufende Einzug geht noch darüber", async ({ page }) => {
    await anmelden(page, NUTZER.clara);
    await page.goto("/konto/bank");
    await expect(page.locator(".bank-ohne-mandat")).toHaveText(MANDAT_FEHLT);
    await page.getByRole("button", { name: "Mandat hinzufügen" }).click();
    await erteilen(page, "Mandat hinzufügen", IBAN_1);

    // Mit diesem Mandat steckt eine Lastschrift schon in einer erzeugten Bankdatei.
    sqlLokal(`begin;
      set local session_replication_role = replica;
      insert into public.einzuege (id, einzugstag, bezeichnung, stand, datei_pfad, summe_cent, anzahl)
      values ('${EINZUG}', '2027-01-15', 'E2E Mandatswechsel', 'datei_erzeugt', 'e2e/mandat.xml', 12000, 1);
      insert into public.lastschriften (id, einzug_id, zahler_id, betrag_cent, kennung, mandat_id, mandatsreferenz, mandat_erteilt_am, bankverbindung_id)
      select '${LASTSCHRIFT}', '${EINZUG}', person_id, 12000, 'E2E-MANDAT-123', id, referenz, erteilt_am, bankverbindung_id
        from public.mandate where person_id = '${PERSON_ID.clara}';
      commit;`, "Bankdatei mit altem Mandat");

    const hinweis = /Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: 120,00\s€ am 15\.01\.2027 \(IBAN •••• 3000\)\./;
    await page.goto("/konto/bank");
    await expect(page.locator("main")).not.toContainText("Laufende Einzüge");
    await page.getByRole("button", { name: "Mandat wechseln" }).click();
    await expect(blatt(page, "Mandat wechseln")).toContainText(hinweis);
    await expect(blatt(page, "Mandat wechseln")).toContainText("automatisch widerrufen");
    await erteilen(page, "Mandat wechseln", IBAN_2);

    await expect(page.locator("dl.mandat")).toContainText("•••• 2051");
    await expect(page.locator(".bank-aktion > .hinweis")).toHaveText(hinweis);
    expect(sqlWert(
      `select string_agg(m.stand || ':' || b.iban_ende, ',' order by m.angelegt_am) from public.mandate m
         join public.bankverbindungen b on b.id = m.bankverbindung_id where m.person_id = '${PERSON_ID.clara}'`,
      "Mandate von Clara",
    )).toBe("widerrufen:3000,aktiv:2051");
  });

  test("zahlt bisher jemand anderes: vorher der Hinweis, danach zahlt die Person selbst", async ({ page }) => {
    sqlLokal(
      `update public.mitgliedschaften set zahler_id = '${PERSON_ID.eltern}' where person_id = '${PERSON_ID.clara}';`,
      "Eva zahlt für Clara",
    );
    await anmelden(page, NUTZER.clara);
    await page.goto("/konto/bank");
    await page.getByRole("button", { name: "Mandat hinzufügen" }).click();
    await expect(blatt(page, "Mandat hinzufügen")).toContainText("Eva Elternteil zahlt bisher für dich. Mit einem eigenen Mandat zahlst du ab sofort selbst");
    await erteilen(page, "Mandat hinzufügen", IBAN_1);
    expect(sqlWert(
      `select count(*) from public.mitgliedschaften where person_id = '${PERSON_ID.clara}' and zahler_id is not null`, "Zahler von Clara",
    )).toBe("0");
    expect(sqlWert(
      `select count(*) from public.benachrichtigungen where art = 'zahlt_selbst' and betrifft_id = '${PERSON_ID.clara}'`, "Nachricht an Eva",
    )).toBe("1");
  });

  test("wer es nicht selbst kann, sieht warum: das Kind und das Konto des Kindes", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    await page.goto(`/konto/familie/${PERSON_ID.kind}/bank`);
    await expect(page.getByRole("button", { name: /^Mandat / })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "deinem Konto" })).toHaveAttribute("href", "/konto/bank");
    await page.context().clearCookies();
    await anmelden(page, NUTZER.kind);
    await page.goto("/konto/bank");
    await expect(page.locator(".bank-aktion")).toContainText("Ein Mandat erteilen Erwachsene.");
    await expect(page.getByRole("button", { name: /^Mandat / })).toHaveCount(0);
  });

  for (const schema of ["light", "dark"] as const) {
    test(`axe: rote Karte und Blatt, ${schema === "light" ? "hell" : "dunkel"}`, async ({ page }) => {
      await page.emulateMedia({ colorScheme: schema });
      await anmelden(page, NUTZER.clara);
      for (const pfad of ["/konto", "/konto/abrechnung", "/konto/bank", "/konto/bank?mandat=neu"]) {
        await page.goto(pfad);
        await page.waitForLoadState("networkidle");
        const ergebnis = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
        const schwer = ergebnis.violations
          .filter((v) => v.impact === "critical" || v.impact === "serious")
          .map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
        expect(schwer, pfad).toEqual([]);
      }
    });
  }
});
