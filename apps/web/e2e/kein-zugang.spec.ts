import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, PERSON_ID } from "./hilfen";
import { istLokalerStack, sqlLokal } from "./lokale-db";

/**
 * Kein Zugang mehr (B22)
 *
 * ich() sagt, ob ein Konto Zugang hat (packages/core/src/zugang.ts). Ohne
 * Zugang liefert die Datenbank nichts mehr; statt leerer Seiten sieht die
 * Person den Hinweis und ist danach abgemeldet - gleich nach der Anmeldung
 * wie bei einer Sitzung, die schon bestand.
 *
 * Seit dem Umbau behält, wer ausgetreten ist, den Zugang und ist nur kein
 * Mitglied mehr. Die Gründe sind: keine Person, gelöscht, gesperrt, pausiert.
 *
 * Die Konten stammen aus dem Seed. Zustände, die der Seed nicht hat, setzt der
 * Test per psql und nimmt sie danach zurück; nur lokal.
 */

const OTTO = PERSON_ID.ausgetreten;
const KAI = PERSON_ID.kind;

function zuruecknehmen() {
  sqlLokal(
    `update public.personen set gesperrt_am = null, gesperrt_von = null where id = '${OTTO}';
     update public.personen set zugang_pausiert_am = null where id = '${KAI}';`,
    "Zustand für B22 ließ sich nicht zurücknehmen",
  );
}

test.describe("Kein Zugang mehr", () => {
  test.skip(!istLokalerStack(), "setzt Zustände per psql, nur gegen den lokalen Stack");

  test.beforeEach(() => zuruecknehmen());
  test.afterAll(() => zuruecknehmen());

  test("wer gesperrt ist, sieht nach der Anmeldung den Hinweis und ist abgemeldet", async ({ page }) => {
    await anmelden(page, NUTZER.gesperrt);

    await expect(page).toHaveURL(/\/kein-zugang\?grund=gesperrt$/);
    await expect(page.getByRole("heading", { name: "Kein Zugang mehr" })).toBeVisible();
    await expect(page.getByText("Der Verein hat deinen Zugang gesperrt.")).toBeVisible();
    await expect(page.getByRole("link", { name: "Vorstand kontaktieren" })).toHaveAttribute(
      "href",
      "/impressum#kontakt",
    );

    // Abgemeldet: der Plan führt zur Anmeldung, nicht auf eine leere Seite.
    await page.goto("/plan");
    await expect(page).toHaveURL(/\/login/);
  });

  test("wer ausgetreten ist, behält den Zugang, sieht aber keine Plätze", async ({ page }) => {
    await anmelden(page, NUTZER.ausgetreten);
    await expect(page).not.toHaveURL(/kein-zugang/);
    const menue = page.getByRole("navigation", { name: "Hauptmenü" }).first();
    await expect(menue.getByRole("link", { name: "Konto" })).toBeVisible();
    await expect(menue.getByRole("link", { name: "Plätze" })).toHaveCount(0);
  });

  test("eine bestehende Sitzung endet beim nächsten Seitenaufruf", async ({ page }) => {
    await anmelden(page, NUTZER.ausgetreten);
    await expect(page).not.toHaveURL(/kein-zugang/);

    sqlLokal(
      `update public.personen set gesperrt_am = now(), gesperrt_von = '${PERSON_ID.vorstand}' where id = '${OTTO}';`,
      "Sperre für B22 ließ sich nicht setzen",
    );
    await page.goto("/konto");

    await expect(page).toHaveURL(/\/kein-zugang\?grund=gesperrt$/);
    await page.goto("/");
    await expect(page).toHaveURL(/\/login/);
  });

  test("ist der Zugang eines Kindes pausiert, verweist der Hinweis nicht auf den Vorstand", async ({ page }) => {
    sqlLokal(
      `update public.personen set zugang_pausiert_am = now() where id = '${KAI}';`,
      "Pause für B22 ließ sich nicht setzen",
    );
    await anmelden(page, NUTZER.kind);

    await expect(page).toHaveURL(/\/kein-zugang\?grund=pausiert$/);
    await expect(page.getByText("Dein Zugang ist im Moment pausiert. Bitte sprich mit deinen Eltern.")).toBeVisible();
    await expect(page.getByRole("link", { name: "Vorstand kontaktieren" })).toHaveCount(0);
    await expect(page.getByText("melde dich beim Vorstand", { exact: false })).toHaveCount(0);
  });

  test("ein unbekannter Grund in der Adresse bleibt beim allgemeinen Satz", async ({ page }) => {
    await page.goto("/kein-zugang?grund=ausgetreten");
    await expect(page.getByText("Mit diesem Konto ist im Moment keine Anmeldung möglich.")).toBeVisible();
  });
});
