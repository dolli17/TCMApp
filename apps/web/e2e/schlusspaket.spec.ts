import { createClient } from "@supabase/supabase-js";
import { expect, test } from "@playwright/test";
import type { Database } from "@tcm/core";
import { anmelden, erfolgIn, NUTZER, PASSWORT, PERSON_ID, testName } from "./hilfen";
import { sqlLokal, sqlWert } from "./lokale-db";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Schlusspaket vor der Gesamtprüfung, Teil Web (docs/umbau/23-schluss.md, Z1).
 *
 * Je Punkt mit Oberfläche ein Test. Kein Test überspringt still: Fehlt der
 * Zustand aus dem Seed, scheitert er. Was ein Test an der Datenbank ändert,
 * räumt er am Ende selbst wieder ab (sqlLokal, nur gegen den lokalen Stack).
 */

/** Ein angemeldeter Client, der für p_fuer handelt (Kopf x-tcm-person), wie der Umschalter. */
async function alsKontoFuer(email: string, fuer: string) {
  const supabase = createClient<Database>(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    { auth: { persistSession: false }, global: { headers: { "x-tcm-person": fuer } } },
  );
  const { error } = await supabase.auth.signInWithPassword({ email, password: PASSWORT });
  if (error) throw error;
  return supabase;
}

// ---------------------------------------------------------------------------
// Z-b Kachel „Ohne Mandat“
// ---------------------------------------------------------------------------

test.describe("Z-b Ohne Mandat", () => {
  test("Kachel auf /admin und Liste zeigen dieselbe Zahl, die Kachel führt auf die Liste", async ({ page }) => {
    await anmelden(page, NUTZER.admin);
    await page.goto("/admin");
    const kachel = page.locator("a.kennzahl", { hasText: "Ohne Mandat" });
    await expect(kachel.locator(".info")).toHaveText("Zahler ohne SEPA-Mandat");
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

// ---------------------------------------------------------------------------
// Z-d Marke bei Veranstaltungen der Vertretenen
// ---------------------------------------------------------------------------

test.describe("Z-d Startseite", () => {
  test.use({ viewport: { width: 1280, height: 900 } });

  test("je Kind der Name, bei Warteliste mit Zusatz: „Kai (Warteliste), Lina“", async ({ page }) => {
    const titel = testName("Geschwister");
    const admin = await alsKonto(NUTZER.admin);
    // In drei Stunden: so steht es sicher unter „Demnächst im Verein“. Ein Platz.
    const beginn = new Date(Date.now() + 3 * 3_600_000);
    const { data: id, error } = await admin.rpc("veranstaltung_speichern", {
      p_id: null as unknown as string,
      p_art: "fest",
      p_titel: titel,
      p_beschreibung: "",
      p_ort: "Clubhaus",
      p_beginn: beginn.toISOString(),
      p_ende: new Date(beginn.getTime() + 2 * 3_600_000).toISOString(),
      p_mit_anmeldung: true,
      p_anmeldeschluss: new Date(beginn.getTime() - 3_600_000).toISOString(),
      p_plaetze: 1,
      p_begleitpersonen_erlaubt: false,
      p_gebuehr_cent: null as unknown as number,
      p_stunden: null as unknown as number,
      p_veroeffentlichen: true,
    });
    expect(error).toBeNull();

    try {
      // Lina bekommt den einen Platz (Verwaltung), Kai meldet Eva danach an: Warteliste.
      const { error: linaFehler } = await admin.rpc("anmeldung_anlegen", { p_veranstaltung: id!, p_person: PERSON_ID.lina });
      expect(linaFehler).toBeNull();
      const fuerKai = await alsKontoFuer(NUTZER.eltern, PERSON_ID.kind);
      const { data: kaiStand, error: kaiFehler } = await fuerKai.rpc("veranstaltung_anmelden", { p_veranstaltung: id!, p_begleitpersonen: 0 });
      expect(kaiFehler).toBeNull();
      expect(kaiStand).toBe("wartend");

      await anmelden(page, NUTZER.eltern);
      await page.goto("/");
      const kachel = page.locator(".event-kachel", { hasText: titel });
      // Reihenfolge wie die Personen im Umschalter: Kai vor Lina.
      await expect(kachel.locator(".dabei-marke")).toHaveText("Kai (Warteliste), Lina");
      await expect(kachel.locator(".dabei-marke")).not.toContainText("Angemeldet");
      await expect(kachel.locator(".dabei-marke")).toHaveClass(/\bgruen\b/);
    } finally {
      await admin.rpc("veranstaltung_absagen", { p_id: id! });
    }
  });
});

// ---------------------------------------------------------------------------
// Z-f Pausieren ohne Kopf
// ---------------------------------------------------------------------------

test.describe("Z-f Zugang pausieren", () => {
  test.use({ viewport: { width: 1280, height: 900 } });
  const kai = PERSON_ID.kind;

  // Ein Trigger im lokalen Stack hält fest, mit welchem Kopf x-tcm-person die
  // Pause ankam (PostgREST reicht die Köpfe als request.headers durch).
  test.beforeEach(() => {
    sqlLokal(`
      create schema if not exists e2e_schluss;
      create table if not exists e2e_schluss.koepfe (person uuid, kopf text);
      create or replace function e2e_schluss.kopf_merken() returns trigger language plpgsql security definer set search_path = '' as $$
      begin
        insert into e2e_schluss.koepfe (person, kopf)
        values (new.id, coalesce(nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-tcm-person', '(ohne)'));
        return new;
      end $$;
      drop trigger if exists e2e_schluss_kopf on public.personen;
      create trigger e2e_schluss_kopf after update of zugang_pausiert_am on public.personen
        for each row execute function e2e_schluss.kopf_merken();
    `, "Trigger für den Kopf anlegen");
  });
  test.afterEach(() => {
    sqlLokal(`
      drop trigger if exists e2e_schluss_kopf on public.personen;
      drop schema if exists e2e_schluss cascade;
      update public.personen set zugang_pausiert_am = null where id = '${kai}';
    `, "Trigger und Pause entfernen");
  });

  test("das Web ruft kinderzugang_pausieren ohne x-tcm-person, das Kind steht im Parameter", async ({ page }) => {
    await anmelden(page, NUTZER.eltern);
    const umschalter = page.locator(".seitenleiste details.person-umschalter");
    await umschalter.locator("summary").click();
    await umschalter.locator(".umschalter-liste").getByRole("button", { name: "Kai Elternteil" }).click();
    await expect(umschalter.locator("summary")).toContainText("Kai Elternteil");
    await page.goto("/konto/profil");

    await page.getByRole("switch", { name: "Zugang pausieren" }).click();
    await expect(erfolgIn(page)).toContainText("Der Zugang von Kai ist pausiert.");
    await page.getByRole("switch", { name: "Zugang pausieren" }).click();
    await expect(erfolgIn(page)).toContainText("Kai kann sich wieder anmelden.");

    const koepfe = sqlWert(
      `select string_agg(kopf, ',' order by kopf) from e2e_schluss.koepfe where person = '${kai}'`,
      "Köpfe lesen",
    );
    expect(koepfe).toBe("(ohne),(ohne)");
  });
});
