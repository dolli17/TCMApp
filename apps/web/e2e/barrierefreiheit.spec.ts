import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { berlinTime } from "@tcm/core";
import { anmelden, NUTZER, PERSON_ID, platzId, tagIn } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Automatische Prüfung auf Barrierefreiheit (U6).
 *
 * axe findet nicht alles - ob eine Beschriftung verständlich ist, sieht es
 * nicht. Was es findet, ist aber eindeutig: fehlende Namen, Kontraste unter
 * der Schwelle, falsch verschachtelte Rollen. Geprüft werden die Seiten, die
 * jedes Mitglied sieht, dazu die Verwaltung und die beiden öffentlichen
 * Formulare, jeweils hell und dunkel. Schwere Verstöße (critical, serious)
 * lassen den Test scheitern; die leichteren stehen im Bericht.
 */

const SCHWER = new Set(["critical", "serious"]);

async function pruefe(page: Page, pfad: string) {
  await page.goto(pfad);
  await page.waitForLoadState("networkidle");
  const ergebnis = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
  const schwer = ergebnis.violations
    .filter((v) => SCHWER.has(v.impact ?? ""))
    .map((v) => `${v.id} (${v.impact}): ${v.help}\n  ${v.nodes.map((n) => n.target.join(" ")).join("\n  ")}`);
  expect(schwer, `${pfad}\n${schwer.join("\n")}`).toEqual([]);
}

for (const schema of ["light", "dark"] as const) {
  test.describe(`axe, ${schema === "light" ? "hell" : "dunkel"}`, () => {
    test.use({ colorScheme: schema });

    test("Anmelden und Antrag", async ({ page }) => {
      await pruefe(page, "/login");
      await pruefe(page, "/antrag");
      // Nach dem Absenden und der Link aus der Mail (ohne gültiges Token:
      // die Seite „Link abgelaufen“).
      await pruefe(page, "/antrag/danke");
      await pruefe(page, "/antrag/bestaetigen?token=unbekannt");
    });

    test("Seiten des Mitglieds", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      for (const pfad of [
        "/", "/plan", "/verein", "/verein/veranstaltungen", "/verein/arbeitsdienst",
        "/konto", "/konto/profil", "/konto/abrechnung",
        "/konto/ideen", "/konto/ideen?sortierung=neu",
      ]) await pruefe(page, pfad);
    });

    // Das Blatt „Idee vorschlagen“ (TCM-101) offen, mit Segment und Kästen.
    test("Blatt Idee vorschlagen", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto("/konto/ideen");
      await page.getByRole("button", { name: "Idee vorschlagen" }).click();
      await expect(page.getByRole("dialog", { name: "Idee vorschlagen" })).toBeVisible();
      const ergebnis = await new AxeBuilder({ page }).include("dialog[open]").withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
      const schwer = ergebnis.violations.filter((v) => SCHWER.has(v.impact ?? "")).map((v) => `${v.id}: ${v.help}`);
      expect(schwer).toEqual([]);
    });

    // Mit einer anstehenden Buchung steht über dem Plan eine Kapsel zu den
    // eigenen Spielen - ohne sie prüfte axe sie gar nicht (U58).
    // Fester Termin im Fenster des Seeds (T3, ablaeufe.spec.ts): Tag +1,
    // Platz 3, hell um 13:00 und dunkel um 14:00, damit sich beide Läufe
    // nicht in die Quere kommen.
    test("Plan mit anstehender Buchung", async ({ page }) => {
      const supabase = await alsKonto(NUTZER.mitglied);
      const { data: buchungId, error } = await supabase.rpc("buchung_anlegen", {
        p_platz: platzId(3),
        p_beginn: berlinTime(tagIn(1), schema === "light" ? 13 * 60 : 14 * 60).toISOString(),
        p_art: "einzel",
        p_mitspieler: [PERSON_ID.clara],
      });
      expect(error).toBeNull();

      try {
        await anmelden(page, NUTZER.mitglied);
        await pruefe(page, "/plan");
        // Der Weg zu den eigenen Spielen ist eine Kapsel (neues Design), kein Link im Fließtext.
        await expect(page.locator("a.plan-anstehend")).toHaveAttribute("href", "/plan/spiele");
      } finally {
        await supabase.rpc("buchung_stornieren", { p_id: buchungId as string });
      }
    });

    // Was erst nach einem Klick dasteht: die gewählte Zeit und Spielform im
    // Buchungsblatt und die Leiste „1 ausgewählt“ in den Finanzen. Mit festen
    // hellen Farben waren beide im Dunkeln nicht zu lesen.
    test("Auswahl beim Buchen", async ({ page }) => {
      await anmelden(page, NUTZER.mitglied);
      await page.goto(`/plan?tag=${tagIn(1)}`);
      await page.getByRole("button", { name: /^Platz \d um \d\d:\d\d wählen$/ }).first().click();
      await expect(page.locator(".wahl-karte input:checked").first()).toBeAttached();
      const ergebnis = await new AxeBuilder({ page }).include("dialog[open]").withRules(["color-contrast"]).analyze();
      expect(ergebnis.violations.flatMap((v) => v.nodes.map((n) => n.target.join(" ")))).toEqual([]);
    });

    test("Auswahl in den Finanzen", async ({ page }) => {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/finanzen?abschnitt=forderungen");
      await page.locator("tbody .fz-haken input").first().check();
      await expect(page.locator(".fz-stapel")).toBeVisible();
      const ergebnis = await new AxeBuilder({ page }).include(".fz-stapel").withRules(["color-contrast"]).analyze();
      expect(ergebnis.violations.flatMap((v) => v.nodes.map((n) => n.target.join(" ")))).toEqual([]);
    });

    test("Verwaltung", async ({ page }) => {
      test.slow();
      await anmelden(page, NUTZER.admin);
      await pruefe(page, "/admin");
      // Übersicht und Mitglieder im iOS-Stil (TCM-44)
      await pruefe(page, "/admin/mitglieder");
      await pruefe(page, "/admin/mitglieder/antraege");
      await pruefe(page, "/admin/mitglieder/pfand");
      // Die Seiten nach dem Board „TCM Web – neues Design“
      for (const pfad of [
        "/admin/finanzen",
        "/admin/finanzen?abschnitt=forderungen",
        "/admin/finanzen?abschnitt=einzuege",
        "/admin/arbeitsdienst",
        "/admin/veranstaltungen",
        "/admin/plaetze",
        "/admin/plaetze?ansicht=serien",
        "/admin/plaetze?ansicht=sperrungen",
        "/admin/getraenke",
        "/admin/einstellungen",
        "/admin/einstellungen/buchen",
        "/admin/einstellungen/lastschrift",
        "/admin/einstellungen/getraenke",
        "/admin/einstellungen/arbeitsdienst",
        "/admin/einstellungen/mitgliederfelder",
        "/admin/einstellungen/rechtstexte",
        "/admin/einstellungen/protokoll",
        "/admin/einstellungen/ideen-fehler",
      ]) {
        await pruefe(page, pfad);
      }
    });
  });
}
