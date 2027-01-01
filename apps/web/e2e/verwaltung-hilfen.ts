import { expect, type Locator, type Page } from "@playwright/test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "@tcm/core";
import { NUTZER, PASSWORT, erfolgIn } from "./hilfen";

/**
 * Rüstzeug für die Abläufe der Verwaltung (kasse-geld, mitglieder-verwaltung,
 * plaetze-serien, verwaltung-rest).
 *
 * Jeder dieser Tests arbeitet mit eigenen Datensätzen (Präfix ZZTest) und
 * räumt sie über die Oberfläche wieder ab. Was die Oberfläche nicht löschen
 * kann (Beitragsart, Buchungsart, Getränk), gibt es genau einmal mit festem
 * Namen: der erste Lauf legt an, jeder weitere benutzt denselben Datensatz
 * und legt ihn am Ende wieder still.
 */

export function testEmail(nachname: string, vorname = "Test"): string {
  return `${vorname}.${nachname}@example.com`.toLowerCase();
}

/** Ein Supabase-Client, angemeldet als dieses Konto - für Vorbereitung und Gegenprobe. */
export async function alsKonto(email: string): Promise<SupabaseClient<Database>> {
  const supabase = createClient<Database>(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    { auth: { persistSession: false } },
  );
  const { error } = await supabase.auth.signInWithPassword({ email, password: PASSWORT });
  if (error) throw error;
  return supabase;
}

/** Das laufende Jahr in Berliner Zeit. */
export function diesesJahr(): number {
  return Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4));
}

/** Das offene Blatt (FensterKnopf, Buchungsfenster). */
export function blatt(page: Page): Locator {
  return page.locator("dialog.fenster");
}

/** Die Zeile einer Liste (`.liste-gruppe[aria-label=…]`), die diesen Text trägt. */
export function zeileIn(page: Page, liste: string, text: string | RegExp): Locator {
  return page.locator(`.liste-gruppe[aria-label="${liste}"] > li`).filter({ hasText: text });
}

/**
 * Legt ein Mitglied an und gibt die Adresse seiner Akte zurück, ohne
 * Abschnitt. Die Adresse endet auf example.com (Testadresse).
 * Die Person entsteht über person_anlegen, den Zugang gibt die Einladung
 * gleich danach. Eintritt 2020: so lässt sich die Mitgliedschaft beim
 * Aufräumen mit gestern beenden und das Konto löschen.
 */
export async function mitgliedAnlegen(page: Page, nachname: string, vorname = "Test"): Promise<string> {
  await page.goto("/admin/mitglieder");
  await page.getByRole("button", { name: "Neues Mitglied" }).click();

  const fenster = blatt(page);
  await expect(fenster).toBeVisible();
  await fenster.getByLabel("Vorname").fill(vorname);
  await fenster.getByLabel("Nachname").fill(nachname);
  await fenster.getByLabel("E-Mail").fill(testEmail(nachname, vorname));
  await fenster.getByLabel("Geburtstag").fill("1990-05-17");
  // Werte wie das Enum geschlecht der Datenbank (weiblich, maennlich, divers).
  await fenster.getByLabel("Geschlecht").selectOption("divers");
  await fenster.getByLabel("Telefon").fill("07223 12345");
  await fenster.getByLabel("Straße und Hausnummer").fill("Hauptstraße 1");
  await fenster.getByLabel("PLZ").fill("77815");
  await fenster.getByLabel("Ort", { exact: true }).fill("Muckensturm");
  await fenster.getByLabel("Eintritt").fill("2020-01-01");
  await fenster.getByRole("button", { name: "Anlegen" }).click();

  await page.waitForURL(/\/admin\/mitglieder\/[0-9a-f-]{36}/, { timeout: 40_000 });
  return page.url().split("?")[0]!;
}

/** Die Karte „Konto löschen“ einer Person. */
export async function gefahrenzone(page: Page, adresse: string): Promise<Locator> {
  await page.goto(`${adresse}?teil=austritt`);
  const zone = page.locator('section[aria-label="Konto löschen"]');
  await expect(zone).toBeVisible();
  return zone;
}

/** Gestern in Berliner Zeit, ISO: ein Kalendertag, denn 24 Stunden vor dem späten Abend der Zeitumstellung ist noch derselbe Tag. */
function gestern(): string {
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  return new Date(Date.parse(heute) - 864e5).toISOString().slice(0, 10);
}

/**
 * Ein Testmitglied abräumen: die Mitgliedschaft zu gestern beenden (dann
 * vollzieht die Datenbank den Austritt sofort) und das Konto löschen. Das
 * Löschen macht die Person unkenntlich und nimmt die Anmeldung mit; was an
 * Buchungen und Forderungen hängt, bleibt ohne Namen. Aufräumen ist Kür: ein
 * Fehler hier kippt den Test nicht, der nächste Lauf legt ein neues an.
 */
export async function mitgliedLoeschen(page: Page, adresse: string, nachname: string): Promise<void> {
  try {
    await page.goto(`${adresse}?teil=mitgliedschaft`);
    const karte = page.locator('section[aria-label="Mitgliedschaft"]');
    const eintragen = karte.getByRole("button", { name: "Austritt eintragen" });
    if (await eintragen.isVisible()) {
      await eintragen.click();
      await karte.getByLabel("Austritt zum").fill(gestern());
      const beenden = karte.getByRole("button", { name: /^Zum .* beenden$/ });
      await beenden.click();
      // Nach dem Austritt ist der Knopf weg. Lehnt die Datenbank ab (Eintritt erst heute), bleibt er, und der Grund steht da.
      const abgelehnt = karte.locator(".hinweis.fehler");
      await expect.poll(async () => await beenden.count() === 0 || await abgelehnt.isVisible(), { timeout: 20_000, intervals: [50] }).toBe(true);
      if (await abgelehnt.isVisible()) return;
    }
    const zone = await gefahrenzone(page, adresse);
    await zone.getByRole("button", { name: /^Konto löschen/ }).click();
    await zone.getByLabel(/Nachnamen tippen/).fill(nachname);
    await zone.getByRole("button", { name: "Endgültig löschen" }).click();
    // Oder die Datenbank sagt, was dagegen spricht (Forderung offen, Arbeitsdienst nicht abgerechnet): Dann bleibt die Person.
    await expect(zone.getByRole("heading", { name: "Konto gelöscht" }).or(zone.getByRole("alert"))).toBeVisible({ timeout: 30_000 });
  } catch {
    // siehe oben
  }
}

/**
 * Hinter sich aufräumen, wo der Weg über die Oberfläche (mitgliedLoeschen) nicht geprüft wird: dieselben RPCs, die deren
 * Server-Aktionen rufen. Lehnt die Datenbank ab (Beginn erst heute, Arbeitsdienst offen), bleibt die Person stehen.
 */
export async function mitgliedWegraeumen(adresse: string): Promise<void> {
  const person = /[0-9a-f-]{36}/.exec(adresse)![0], admin = await alsKonto(NUTZER.admin);
  const { data } = await admin.from("mitgliedschaften").select("id").eq("person_id", person).is("ende", null);
  for (const { id } of data ?? []) await admin.rpc("mitgliedschaft_beenden", { p_id: id, p_ende: gestern() });
  await admin.rpc("konto_loeschen_verwaltung", { p_person_id: person });
}

/** Eine Forderung von Hand anlegen (Kasse › Forderungen › Forderung anlegen). */
export async function forderungAnlegen(
  page: Page,
  // art: Werte wie das Enum forderungsart (früher deposit, misc).
  daten: { mitglied: string; art: "schluesselpfand" | "sonstiges"; betrag: string; beschreibung: string },
): Promise<void> {
  await page.goto("/admin/finanzen?abschnitt=forderungen");
  await page.getByRole("button", { name: /Forderung anlegen/ }).first().click();
  const fenster = blatt(page);
  await fenster.getByLabel("Person").fill(daten.mitglied);
  await fenster.getByLabel("Art").selectOption(daten.art);
  await fenster.getByLabel("Betrag in Euro").fill(daten.betrag);
  await fenster.getByLabel("Beschreibung").fill(daten.beschreibung);
  await fenster.getByRole("button", { name: "Forderung anlegen" }).click();
  await expect(erfolgIn(fenster)).toBeVisible({ timeout: 20_000 });
}

/**
 * Eine Forderung in der Tabelle der Finanzen öffnen: nach Art und Stand
 * gefiltert, über alle Zeiträume und mit der Suche eingegrenzt. Gibt das
 * Seitenblatt zurück („Forderung von …“).
 */
export async function forderungOeffnen(
  page: Page,
  filter: { art: string; stand: string },
  text: string,
): Promise<Locator> {
  await page.goto(`/admin/finanzen?abschnitt=forderungen&art=${filter.art}&stand=${filter.stand}`);
  await page.getByLabel("Zeitraum").selectOption("");
  await page.getByLabel("Person oder Zweck suchen").fill(text);
  const tabelle = page.getByRole("table", { name: "Forderungen" });
  const knopf = tabelle.getByRole("button", { name: / öffnen$/ });
  await expect(knopf).toHaveCount(1);
  await knopf.click();
  const fenster = page.getByRole("complementary", { name: /^Forderung von / });
  await expect(fenster).toBeVisible();
  return fenster;
}

/** Im Seitenblatt einer Forderung den Weg wählen und übernehmen. */
export async function forderungErledigen(
  fenster: Locator,
  weg: "bezahlt" | "erlassen",
  grund = "ZZTest Aufräumen",
): Promise<void> {
  await fenster.getByRole("radio", { name: weg === "bezahlt" ? /^Als bezahlt vermerken/ : /^Erlassen/ }).check();
  if (weg === "erlassen") await fenster.getByLabel("Grund").fill(grund);
  await fenster.getByRole("button", { name: "Übernehmen" }).click();
}
