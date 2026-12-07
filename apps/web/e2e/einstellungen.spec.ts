import { expect, test, type Locator, type Page } from "@playwright/test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Die Einstellungen der Verwaltung (Board VwLastschrift): eine zweite Spalte
 * mit allen Bereichen, je Bereich Karten mit Zeilen, das Feld rechts.
 * Deutsche Namen statt Schlüssel, Euro statt Cent, Schalter statt An/Aus,
 * Häkchen statt Kommaliste (U12, U64).
 *
 * Geprüft wird, was in der Datenbank ankommt, nicht nur, was die Seite nach
 * dem Neuladen zeigt - eine falsche Umrechnung in beide Richtungen sähe auf
 * der Seite richtig aus.
 */

const STUNDENSATZ = "work_duty.hourly_rate_cents";
const PUSH_ARTEN = "notifications.push_kinds";
const MINDESTBETRAG = "drinks.min_debit_cents";
const FRIST = "sepa.return_deadline_days";
const AUTOMATISCH = "sepa.auto_collection";

async function alsAdmin(): Promise<SupabaseClient> {
  const supabase = createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    { auth: { persistSession: false } },
  );
  const { error } = await supabase.auth.signInWithPassword({ email: NUTZER.admin, password: PASSWORT });
  if (error) throw error;
  return supabase;
}

async function wert(supabase: SupabaseClient, key: string): Promise<unknown> {
  const { data, error } = await supabase.from("settings").select("value").eq("key", key).single();
  expect(error).toBeNull();
  return data!.value;
}

/** Eine Karte der Einstellungen, gespeichert über ihre dunkle Leiste. */
function karte(page: Page, titel: string): Locator {
  return page.getByRole("region", { name: titel, exact: true });
}

async function speichern(k: Locator, knopf = "Speichern") {
  await k.getByRole("region", { name: "Ungespeicherte Änderungen" }).getByRole("button", { name: knopf }).click();
  await expect(k.locator(".hinweis.erfolg")).toContainText("gespeichert", { timeout: 15_000 });
}

test.describe("Einstellungen der Verwaltung", () => {
  let admin: SupabaseClient;
  let vorher: Record<string, unknown>;

  test.beforeAll(async () => {
    admin = await alsAdmin();
    vorher = Object.fromEntries(
      await Promise.all([STUNDENSATZ, PUSH_ARTEN, MINDESTBETRAG, FRIST, AUTOMATISCH].map(async (k) => [k, await wert(admin, k)])),
    );
  });

  // Zurück auf den Ausgangswert, auch wenn ein Test mittendrin scheitert.
  test.afterAll(async () => {
    for (const [k, v] of Object.entries(vorher)) await admin.rpc("set_setting", { p_key: k, p_value: String(v) });
  });

  test("Einstellungen öffnen das Layout mit der zweiten Spalte, alte Adressen leiten dorthin", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    await page.getByRole("complementary").getByRole("link", { name: "Einstellungen", exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/einstellungen\/[a-z]+$/);
    const spalte = page.locator("main").getByRole("navigation", { name: "Einstellungen" });
    for (const name of ["Allgemein", "Rollen & Zugang", "Mitgliederfelder", "Buchen & Plätze", "Beiträge & Preise", "Lastschrift & Bank", "Getränke", "Arbeitsdienst", "Benachrichtigungen", "Protokoll"]) {
      await expect(spalte.getByRole("link", { name, exact: true })).toBeVisible();
    }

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

  test("Lastschrift & Bank zeigt die Zeilen des Boards mit Mindestbetrag", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    const empfaenger = karte(page, "Verein als Zahlungsempfänger");
    for (const name of ["Zahlungsempfänger", "Gläubiger-ID", "IBAN des Vereins", "BIC"]) {
      await expect(empfaenger.getByLabel(name, { exact: true })).toBeVisible();
    }
    const einzug = karte(page, "Einzug");
    await expect(einzug.getByRole("switch", { name: "Einzug automatisch" })).toBeVisible();
    await expect(einzug.getByLabel("Einzugstag")).toHaveValue(/^([1-9]|1\d|2[0-8])$/);
    await expect(einzug.getByLabel("Einzugstag").locator("option")).toHaveCount(28);
    for (const name of ["Vorabankündigung", "Mindestbetrag", "Frist für Rückläufer", "Format der Bankdatei"]) {
      await expect(einzug.getByLabel(name, { exact: true })).toBeVisible();
    }
    await expect(einzug.getByText("Tage vorher")).toBeVisible();
    const text = (await page.locator("main").textContent()) ?? "";
    expect(text).not.toMatch(/\b(sepa|drinks)\.|_cents|_days/);
    // Der Mindestbetrag steht nicht mehr bei den Getränken.
    await page.goto("/admin/einstellungen/getraenke");
    await expect(page.getByLabel("Mindestbetrag")).toHaveCount(0);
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
    const frist = einzug.getByLabel("Frist für Rückläufer", { exact: true });
    const neueFrist = String(Number(vorher[FRIST]) === 50 ? 49 : 50);
    await frist.fill(neueFrist);
    await einzug.getByLabel("Mindestbetrag").fill("5,001");
    await einzug.getByRole("region", { name: "Ungespeicherte Änderungen" }).getByRole("button", { name: "Speichern" }).click();
    await expect(einzug.locator(".hinweis.fehler")).toContainText("Mindestbetrag: Bitte einen Betrag in Euro", { timeout: 15_000 });
    await expect(einzug.locator(".hinweis.fehler")).toContainText("Nichts wurde gespeichert");
    expect(await wert(admin, MINDESTBETRAG)).toBe(vorher[MINDESTBETRAG]);
    expect(await wert(admin, FRIST)).toBe(vorher[FRIST]);
    // Die Eingaben stehen noch da (React 19 setzt <form action> zurück).
    await expect(frist).toHaveValue(neueFrist);
    await expect(einzug.getByLabel("Mindestbetrag")).toHaveValue("5,001");

    // Mit gültigem Betrag geht beides durch, der Mindestbetrag in Cent.
    await einzug.getByLabel("Mindestbetrag").fill("7,50");
    await speichern(einzug);
    expect(await wert(admin, MINDESTBETRAG)).toBe(750);
    expect(await wert(admin, FRIST)).toBe(Number(neueFrist));
  });

  test("der Schalter „Einzug automatisch“ speichert an und aus", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/lastschrift");

    const einzug = karte(page, "Einzug");
    const schalter = einzug.getByRole("switch", { name: "Einzug automatisch" });
    const warAn = await schalter.isChecked();
    expect(warAn).toBe(String(vorher[AUTOMATISCH]) === "true");

    await schalter.setChecked(!warAn);
    await speichern(einzug);
    expect(String(await wert(admin, AUTOMATISCH))).toBe(String(!warAn));

    await page.reload();
    const wieder = karte(page, "Einzug").getByRole("switch", { name: "Einzug automatisch" });
    await expect(wieder).toBeChecked({ checked: !warAn });
    await wieder.setChecked(warAn);
    await speichern(karte(page, "Einzug"));
    expect(String(await wert(admin, AUTOMATISCH))).toBe(String(warAn));
  });

  test("Häkchen speichern die Liste der Push-Arten", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin/einstellungen/benachrichtigungen");

    const haken = page.getByRole("checkbox", { name: "Erinnerung an eine Veranstaltung – Push" });
    const warAn = await haken.isChecked();
    await haken.setChecked(!warAn);
    await page.getByRole("button", { name: "Alle Änderungen speichern" }).click();
    await expect(page.locator(".einstellungs-formular .hinweis.erfolg")).toContainText("gespeichert", { timeout: 15_000 });

    const liste = String(await wert(admin, PUSH_ARTEN)).split(",");
    expect(liste.includes("event_reminder")).toBe(!warAn);
    // Die übrigen Arten bleiben, wie sie waren.
    const ohne = (l: string[]) => l.filter((k) => k !== "event_reminder").sort();
    expect(ohne(liste)).toEqual(ohne(String(vorher[PUSH_ARTEN]).split(",")));
  });
});
