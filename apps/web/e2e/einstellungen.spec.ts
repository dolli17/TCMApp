import { expect, test, type Locator, type Page } from "@playwright/test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, erfolgIn } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Die Einstellungen der Verwaltung (Board VwLastschrift): eine zweite Spalte
 * mit allen Bereichen, je Bereich Karten mit Zeilen, das Feld rechts.
 * Bezeichnungen aus der Tabelle statt Schlüssel, Euro statt Cent, Schalter
 * statt An/Aus, Häkchen für E-Mail und Push (U12, U64).
 *
 * Geprüft wird, was in der Datenbank ankommt, nicht nur, was die Seite nach
 * dem Neuladen zeigt - eine falsche Umrechnung in beide Richtungen sähe auf
 * der Seite richtig aus.
 */

const STUNDENSATZ = "arbeitsdienst.stundensatz_cent";
const MINDESTBETRAG = "einzug.mindestbetrag_cent";
const FRIST = "einzug.eingezogen_nach_tagen";
const AUTOMATISCH = "einzug.automatisch";
const ERINNERUNG = "veranstaltung_erinnerung";

async function wert(supabase: SupabaseClient, schluessel: string): Promise<unknown> {
  const { data, error } = await supabase.from("einstellungen").select("wert").eq("schluessel", schluessel).single();
  expect(error).toBeNull();
  return data!.wert;
}

interface Art { art: string; mail: boolean; push: boolean }

async function arten(supabase: SupabaseClient): Promise<Art[]> {
  const { data, error } = await supabase.from("benachrichtigungsarten").select("art, mail, push").order("art");
  expect(error).toBeNull();
  return data as Art[];
}

/** Eine Karte der Einstellungen, gespeichert über ihre dunkle Leiste. */
function karte(page: Page, titel: string): Locator {
  return page.getByRole("region", { name: titel, exact: true });
}

async function speichern(k: Locator, knopf = "Speichern") {
  await k.getByRole("region", { name: "Ungespeicherte Änderungen" }).getByRole("button", { name: knopf }).click();
  await expect(erfolgIn(k)).toContainText("gespeichert", { timeout: 15_000 });
}

test.describe("Einstellungen der Verwaltung", () => {
  let admin: SupabaseClient;
  let vorher: Record<string, unknown>;
  let artenVorher: Art[];

  test.beforeAll(async () => {
    admin = await alsKonto(NUTZER.admin);
    vorher = Object.fromEntries(
      await Promise.all([STUNDENSATZ, MINDESTBETRAG, FRIST, AUTOMATISCH].map(async (k) => [k, await wert(admin, k)])),
    );
    artenVorher = await arten(admin);
  });

  // Zurück auf den Ausgangswert, auch wenn ein Test mittendrin scheitert.
  test.afterAll(async () => {
    await admin.rpc("einstellungen_setzen", { p_werte: vorher });
    const jetzt = await arten(admin);
    for (const a of artenVorher) {
      const n = jetzt.find((j) => j.art === a.art);
      if (n && (n.mail !== a.mail || n.push !== a.push)) {
        await admin.rpc("benachrichtigungsart_setzen", { p_art: a.art, p_mail: a.mail, p_push: a.push });
      }
    }
  });

  test("Einstellungen öffnen das Layout mit der zweiten Spalte, alte Adressen leiten dorthin", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    await page.getByRole("complementary").getByRole("link", { name: "Einstellungen", exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/einstellungen\/[a-z]+$/);
    const spalte = page.locator("main").getByRole("navigation", { name: "Einstellungen" });
    // In dieser Reihenfolge; Thekengeräte stehen unter „Verein“ nach den Rollen.
    const namen = [
      "Allgemein", "Rollen & Zugang", "Thekengeräte", "Mitgliederfelder", "Buchen & Plätze", "Beiträge & Preise",
      "Lastschrift & Bank", "Getränke", "Arbeitsdienst", "Benachrichtigungen", "Protokoll",
    ];
    for (const name of namen) await expect(spalte.getByRole("link", { name, exact: true })).toBeVisible();
    await expect(spalte.getByRole("link")).toHaveText(namen);

    for (const [alt, neu] of [
      ["/admin/system", "/admin/einstellungen/allgemein"],
      ["/admin/system/merkmale", "/admin/einstellungen/mitgliederfelder"],
      ["/admin/system/protokoll", "/admin/einstellungen/protokoll"],
      ["/admin/finanzen?abschnitt=arten", "/admin/einstellungen/beitraege"],
      ["/admin/finanzen?abschnitt=regeln", "/admin/einstellungen/lastschrift"],
    ]) {
      await page.goto(alt!);
      await expect(page).toHaveURL(new RegExp(`${neu}$`));
      await expect(page.locator("main").getByRole("navigation", { name: "Einstellungen" })).toBeVisible();
    }
  });

  test("Lastschrift & Bank zeigt Gläubiger und Einzug mit Mindestbetrag", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    const empfaenger = karte(page, "Verein als Zahlungsempfänger");
    for (const name of ["Name des Gläubigers", "Gläubiger-Identifikationsnummer", "IBAN des Vereins", "BIC des Vereins", "Format der Bankdatei"]) {
      await expect(empfaenger.getByLabel(name, { exact: true })).toBeVisible();
    }
    const einzug = karte(page, "Einzug");
    await expect(einzug.getByRole("switch", { name: "Einzug automatisch anlegen" })).toBeVisible();
    await expect(einzug.getByLabel("Einzugstag im Monat")).toHaveValue(/^([1-9]|1\d|2[0-8])$/);
    for (const name of ["Tage zwischen Ankündigung und Abbuchung", "Mindestbetrag je Zahler", "Eingezogen nach Bankarbeitstagen"]) {
      await expect(einzug.getByLabel(name, { exact: true })).toBeVisible();
    }
    await expect(einzug.getByText("Tage", { exact: true })).toBeVisible();
    const text = (await page.locator("main").textContent()) ?? "";
    expect(text).not.toMatch(/\b(sepa|einzug)\.|_cent\b|_tage\b/);
    // Der Mindestbetrag steht nicht bei den Getränken.
    await page.goto("/admin/einstellungen/getraenke");
    await expect(page.getByLabel("Mindestbetrag je Zahler")).toHaveCount(0);
  });

  test("Euro-Eingabe speichert Cent", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/arbeitsdienst");

    const abrechnung = karte(page, "Abrechnung");
    const feld = abrechnung.getByLabel("Stundensatz Arbeitsdienst");
    const satz = Number(vorher[STUNDENSATZ]);
    await expect(feld).toHaveValue(`${Math.floor(satz / 100)},${String(satz % 100).padStart(2, "0")}`);

    const [neu, cents] = satz === 1750 ? ["16,25", 1625] : ["17,50", 1750];
    await feld.fill(neu);
    await speichern(abrechnung);
    expect(await wert(admin, STUNDENSATZ)).toBe(cents);

    await page.reload();
    await expect(karte(page, "Abrechnung").getByLabel("Stundensatz Arbeitsdienst")).toHaveValue(neu);
  });

  test("ein ungültiger Mindestbetrag hält die ganze Karte auf und lässt die Eingaben stehen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    const einzug = karte(page, "Einzug");
    const frist = einzug.getByLabel("Eingezogen nach Bankarbeitstagen", { exact: true });
    const neueFrist = String(Number(vorher[FRIST]) === 7 ? 6 : 7);
    await frist.fill(neueFrist);
    await einzug.getByLabel("Mindestbetrag je Zahler").fill("5,001");
    await einzug.getByRole("region", { name: "Ungespeicherte Änderungen" }).getByRole("button", { name: "Speichern" }).click();
    await expect(einzug.locator(".hinweis.fehler")).toContainText("kein gültiger Wert für Mindestbetrag je Zahler", { timeout: 15_000 });
    await expect(einzug.locator(".hinweis.fehler")).toContainText("Nichts wurde gespeichert");
    expect(await wert(admin, MINDESTBETRAG)).toBe(vorher[MINDESTBETRAG]);
    expect(await wert(admin, FRIST)).toBe(vorher[FRIST]);
    // Die Eingaben stehen noch da (React 19 setzt <form action> zurück).
    await expect(frist).toHaveValue(neueFrist);
    await expect(einzug.getByLabel("Mindestbetrag je Zahler")).toHaveValue("5,001");

    // Mit gültigem Betrag geht beides in einem Zug durch, der Mindestbetrag in Cent.
    await einzug.getByLabel("Mindestbetrag je Zahler").fill("7,50");
    await speichern(einzug);
    expect(await wert(admin, MINDESTBETRAG)).toBe(750);
    expect(await wert(admin, FRIST)).toBe(Number(neueFrist));
  });

  test("der Schalter „Einzug automatisch anlegen“ speichert an und aus", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    const einzug = karte(page, "Einzug");
    const schalter = einzug.getByRole("switch", { name: "Einzug automatisch anlegen" });
    const warAn = await schalter.isChecked();
    expect(warAn).toBe(vorher[AUTOMATISCH] === true);

    await schalter.setChecked(!warAn);
    await speichern(einzug);
    expect(await wert(admin, AUTOMATISCH)).toBe(!warAn);

    await page.reload();
    const wieder = karte(page, "Einzug").getByRole("switch", { name: "Einzug automatisch anlegen" });
    await expect(wieder).toBeChecked({ checked: !warAn });
    await wieder.setChecked(warAn);
    await speichern(karte(page, "Einzug"));
    expect(await wert(admin, AUTOMATISCH)).toBe(warAn);
  });

  test("Häkchen speichern Push je Benachrichtigungsart, eine Pflichtmail bleibt fest", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/benachrichtigungen");

    await expect(page.getByRole("checkbox", { name: "Lastschrift angekündigt – E-Mail" })).toBeDisabled();
    const haken = page.getByRole("checkbox", { name: "Erinnerung an eine Veranstaltung – Push" });
    const warAn = await haken.isChecked();
    await haken.setChecked(!warAn);
    await page.getByRole("button", { name: "Alle Änderungen speichern" }).click();
    await expect(erfolgIn(page.locator(".einstellungs-formular"))).toContainText("gespeichert", { timeout: 15_000 });

    const jetzt = await arten(admin);
    expect(jetzt.find((a) => a.art === ERINNERUNG)?.push).toBe(!warAn);
    // Die übrigen Arten bleiben, wie sie waren.
    const ohne = (l: Art[]) => l.filter((a) => a.art !== ERINNERUNG);
    expect(ohne(jetzt)).toEqual(ohne(artenVorher));
  });
});
