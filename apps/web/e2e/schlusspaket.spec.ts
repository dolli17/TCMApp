import { expect, test } from "@playwright/test";
import { anmelden, NUTZER } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";

/**
 * Schlusspaket vor der Gesamtprüfung, Teil Web (docs/umbau/23-schluss.md, Z1).
 *
 * Je Punkt mit Oberfläche ein Test. Kein Test überspringt still: Fehlt der
 * Zustand aus dem Seed, scheitert er. Was ein Test an der Datenbank ändert,
 * räumt er am Ende selbst wieder ab (sqlLokal, nur gegen den lokalen Stack).
 */

// ---------------------------------------------------------------------------
// Z-b Kachel „Ohne Mandat“
// ---------------------------------------------------------------------------

test.describe("Z-b Ohne Mandat", () => {
  test("Kachel auf /admin und Liste zeigen dieselbe Zahl, die Kachel führt auf die Liste", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    const kachel = page.locator("a.kennzahl", { hasText: "Ohne Mandat" });
    await expect(kachel.locator(".info")).toHaveText("Personen ohne SEPA-Mandat");
    const zahlKachel = Number(await kachel.locator(".wert").textContent());
    // Im Seed: Clara ohne Mandat, Gerd gesperrt, Nora im Onboarding (W3), Wanda mit widerrufenem Mandat.
    expect(zahlKachel).toBeGreaterThanOrEqual(3);

    await kachel.click();
    await expect(page).toHaveURL(/\/admin\/mitglieder\?art=ohne-mandat$/);
    const ansicht = page.getByRole("navigation", { name: "Ansichten" }).getByRole("link", { name: /^Ohne Mandat/ });
    await expect(ansicht).toHaveAttribute("aria-current", "true");
    await expect(ansicht.locator(".zahl")).toHaveText(String(zahlKachel));
    await expect(page.locator(".tabellenfuss")).toContainText(new RegExp(`^${zahlKachel} Personen ·`));
  });
});

// ---------------------------------------------------------------------------
// Z-c Getränke-Hinweis ohne Minuten
// ---------------------------------------------------------------------------

test.describe("Z-c Getränke", () => {
  // Ohne Minuten heißt: getraenkekarte liefert keine Zeile (leere Karte).
  // Eine Frist von 0 ist ein Wert und hat seit Teil 24 (Y-a) einen eigenen
  // Satz (abgleich.spec.ts). Der Test nimmt die aktiven Getränke kurz von der
  // Karte und stellt genau diese danach wieder her.
  test.beforeEach(() => {
    sqlLokal(`
      begin;
      set local session_replication_role = replica;
      create schema if not exists e2e_leere_karte;
      create table if not exists e2e_leere_karte.aktiv (id uuid primary key);
      insert into e2e_leere_karte.aktiv select id from public.getraenke where aktiv on conflict do nothing;
      update public.getraenke set aktiv = false where id in (select id from e2e_leere_karte.aktiv);
      commit;
    `, "Karte leeren");
  });
  test.afterEach(() => {
    sqlLokal(`
      begin;
      set local session_replication_role = replica;
      update public.getraenke set aktiv = true where id in (select id from e2e_leere_karte.aktiv);
      drop schema e2e_leere_karte cascade;
      commit;
    `, "Karte zurück");
  });

  test("ohne Minuten (leere Karte) steht der Satz ohne Zahl da, wie in den Apps", async ({ page }) => {
    expect(sqlWert(`select count(*) from e2e_leere_karte.aktiv`, "Getränke gemerkt")).not.toBe("0");
    await anmelden(page, NUTZER.mitglied);
    await page.goto("/verein/getraenke");
    await expect(page.locator(".gruppen-fuss", { hasText: "Eine Entnahme" })).toHaveText(
      "Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen. Danach hilft der Vorstand weiter.",
    );
    await expect(page.locator("main")).not.toContainText("15 Minuten");
  });
});
