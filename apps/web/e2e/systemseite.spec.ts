import { expect, test, type Page } from "@playwright/test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, PASSWORT } from "./hilfen";

/**
 * Die Werte der früheren Systemseite, seit TCM-72 auf den Unterseiten der
 * Einstellungen (U12): deutsche Namen statt Schlüssel, Euro statt Cent,
 * Häkchen statt Kommaliste und ein einziger Knopf zum Speichern. Die Häkchen
 * stehen als Matrix, eine Zeile je Ereignis, Spalten E-Mail und Push (U64).
 *
 * Geprüft wird, was in der Datenbank ankommt, nicht nur, was die Seite nach
 * dem Neuladen zeigt - eine falsche Umrechnung in beide Richtungen sähe auf
 * der Seite richtig aus.
 */

const STUNDENSATZ = "work_duty.hourly_rate_cents";
const PUSH_ARTEN = "notifications.push_kinds";
const ARBEITSDIENST = "/admin/einstellungen/arbeitsdienst";
const BENACHRICHTIGUNGEN = "/admin/einstellungen/benachrichtigungen";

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

async function speichern(page: Page) {
  await page.getByRole("button", { name: "Alle Änderungen speichern" }).click();
  await expect(page.locator(".einstellungs-fuss .hinweis.erfolg")).toContainText("gespeichert", {
    timeout: 15_000,
  });
}

test.describe("Einstellungen: Werte der früheren Systemseite", () => {
  let admin: SupabaseClient;
  let vorher: { satz: unknown; push: unknown };

  test.beforeAll(async () => {
    admin = await alsAdmin();
    vorher = { satz: await wert(admin, STUNDENSATZ), push: await wert(admin, PUSH_ARTEN) };
  });

  // Zurück auf den Ausgangswert, auch wenn ein Test mittendrin scheitert.
  test.afterAll(async () => {
    await admin.rpc("set_setting", { p_key: STUNDENSATZ, p_value: String(vorher.satz) });
    await admin.rpc("set_setting", { p_key: PUSH_ARTEN, p_value: String(vorher.push) });
  });

  test("zeigt deutsche Namen, keine Schlüssel und nur einen Speichern-Knopf", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    for (const [pfad, sichtbar] of [
      [ARBEITSDIENST, page.getByLabel("Stundensatz Arbeitsdienst (€)")],
      [BENACHRICHTIGUNGEN, page.getByRole("columnheader", { name: "Push" })],
      ["/admin/einstellungen/datenschutz", page.getByLabel("Aufbewahrung des Änderungsprotokolls in Tagen")],
    ] as const) {
      await page.goto(pfad);
      await expect(sichtbar, pfad).toBeVisible();
      const text = (await page.locator(".einstellungs-formular").textContent()) ?? "";
      expect(text, pfad).not.toMatch(/\b(work_duty|notifications|privacy)\.|_cents|booking_\w+|Kommagetrennt/);
      await expect(page.locator(".einstellungs-formular button"), pfad).toHaveCount(1);
    }
    await page.goto(BENACHRICHTIGUNGEN);
    await expect(page.getByRole("columnheader", { name: "E-Mail" })).toBeVisible();
  });

  test("Euro-Eingabe speichert Cent", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(ARBEITSDIENST);

    const feld = page.getByLabel("Stundensatz Arbeitsdienst (€)");
    const satz = Number(vorher.satz);
    await expect(feld).toHaveValue(`${Math.floor(satz / 100)},${String(satz % 100).padStart(2, "0")}`);

    const [neu, cents] = satz === 1750 ? ["16,25", 1625] : ["17,50", 1750];
    await feld.fill(neu);
    await speichern(page);
    expect(await wert(admin, STUNDENSATZ)).toBe(cents);

    await page.reload();
    await expect(page.getByLabel("Stundensatz Arbeitsdienst (€)")).toHaveValue(neu);
  });

  // Seit TCM-72 steht der Stundensatz allein auf seiner Unterseite; ein
  // zweites Feld daneben gibt es dort nicht mehr.
  test("ein ungültiger Betrag hält alles auf und lässt die Eingabe stehen", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(ARBEITSDIENST);

    const davor = await wert(admin, STUNDENSATZ);
    await page.getByLabel("Stundensatz Arbeitsdienst (€)").fill("15,001");
    await page.getByRole("button", { name: "Alle Änderungen speichern" }).click();
    await expect(page.locator(".einstellungs-fuss .hinweis.fehler")).toContainText(
      "Stundensatz Arbeitsdienst: Bitte einen Betrag in Euro",
      { timeout: 15_000 },
    );
    await expect(page.locator(".einstellungs-fuss .hinweis.fehler")).toContainText("Nichts wurde gespeichert");
    expect(await wert(admin, STUNDENSATZ)).toBe(davor);
    // Die Eingabe steht noch da (React 19 setzt <form action> zurück).
    await expect(page.getByLabel("Stundensatz Arbeitsdienst (€)")).toHaveValue("15,001");
  });

  test("Häkchen speichern die Liste der Push-Arten", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto(BENACHRICHTIGUNGEN);

    const haken = page.getByRole("checkbox", { name: "Erinnerung an eine Veranstaltung – Push" });
    const warAn = await haken.isChecked();
    await haken.setChecked(!warAn);
    await speichern(page);

    const liste = String(await wert(admin, PUSH_ARTEN)).split(",");
    expect(liste.includes("event_reminder")).toBe(!warAn);
    // Die übrigen Arten bleiben, wie sie waren.
    const ohne = (l: string[]) => l.filter((k) => k !== "event_reminder").sort();
    expect(ohne(liste)).toEqual(ohne(String(vorher.push).split(",")));
  });
});
