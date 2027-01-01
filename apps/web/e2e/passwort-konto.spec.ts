import { expect, test, type Page } from "@playwright/test";
import { anmeldenImFormular, NUTZER, PASSWORT } from "./hilfen";
import { loescheMails, mailLink, mailsAn, warteAufMails } from "./mailpit";

/**
 * Das neue Passwort gilt nur für das Konto, das /passwort-setzen nennt. Die Anmeldung steckt in Cookies, die
 * sich alle Tabs teilen: Wechselt sie in einem anderen Tab, darf die Seite nicht für das neue Konto speichern.
 */

const NEU = "Nie-gespeichert-26";
const genannt = (seite: Page, email: string) => expect(seite.locator(".anmelde-kopf")).toHaveText(`Für das Konto ${email}`);

/** Fängt neue Passwörter ab und schreibt mit, für welches Konto sie gegolten hätten. Kein Passwort ändert sich. */
async function gespeichertFuer(seite: Page): Promise<string[]> {
  const konten: string[] = [];
  await seite.route("**/auth/v1/user**", (route) => {
    if (route.request().method() !== "PUT") return route.continue();
    const token = JSON.parse(Buffer.from(route.request().headers()["authorization"]!.split(".")[1]!, "base64url").toString());
    konten.push(token.email);
    return route.fulfill({ json: { id: token.sub, email: token.email } });
  });
  return konten;
}

async function speichern(seite: Page) {
  await seite.getByLabel("Neues Passwort").fill(NEU);
  await seite.getByLabel("Noch einmal").fill(NEU);
  await seite.getByRole("button", { name: "Passwort speichern" }).click();
}

/** Auth hat eine Sitzung ausgestellt (`beantwortet`), im Tab ist sie erst nach `ankommen`. */
async function antwortHalten(seite: Page) {
  let ankommen = () => {}, da = () => {};
  const frei = new Promise<void>((r) => { ankommen = r; }), beantwortet = new Promise<void>((r) => { da = r; });
  await seite.route("**/auth/v1/token**", async (route) => {
    const antwort = await route.fetch();
    da();
    await frei;
    await route.fulfill({ response: antwort });
  });
  return { beantwortet, ankommen };
}

/** Nichts gespeichert, der Knopf sagt es, und es geht zu einem neuen Link. */
async function abgelehnt(seite: Page, konten: string[]) {
  await expect(seite.locator(".knopf-mit-grund").getByRole("alert")).toHaveText("Der Link ist abgelaufen. Bitte fordere einen neuen an.");
  expect(konten).toEqual([]);
  await seite.getByRole("link", { name: "Neuen Link anfordern" }).click();
  await expect(seite.getByRole("heading", { name: "Passwort vergessen" })).toBeVisible();
}

test("kommt die Anmeldung für ein anderes Konto erst nach dem Link an, wird nichts gespeichert", async ({ page, context, request }) => {
  const vorher = (await mailsAn(NUTZER.kind)).length;
  await request.post(`${process.env.NEXT_PUBLIC_SUPABASE_URL}/auth/v1/recover`, {
    headers: { apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY! },
    data: { email: NUTZER.kind },
  });
  const mail = (await warteAufMails(NUTZER.kind, vorher + 1))[0]!;
  const link = new URL(mailLink(mail, "recovery"));
  await loescheMails([mail.id]);

  const anmeldung = await antwortHalten(page);
  await page.goto("/login");
  await page.getByLabel("E-Mail").fill(NUTZER.clara);
  await page.getByLabel("Passwort", { exact: true }).fill(PASSWORT);
  await page.getByRole("button", { name: "Anmelden" }).click();
  await anmeldung.beantwortet;

  const tab2 = await context.newPage();
  const konten = await gespeichertFuer(tab2);
  await tab2.goto(`/passwort-setzen${link.search}`);
  await genannt(tab2, NUTZER.kind);
  anmeldung.ankommen();
  await page.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 20_000 });

  await speichern(tab2);
  await abgelehnt(tab2, konten);
  await page.goto("/konto");
  await expect(page).toHaveURL(/\/konto$/); // Clara bleibt angemeldet
});

for (const wechsel of ["meldet sich im anderen Tab ein anderes Konto an", "meldet sich jemand im anderen Tab ab"]) {
  test(`${wechsel}, wird nichts gespeichert`, async ({ page, context }) => {
    await anmeldenImFormular(page, NUTZER.kind);
    const tab2 = await context.newPage();
    const konten = await gespeichertFuer(tab2);
    await tab2.goto("/passwort-setzen");
    await genannt(tab2, NUTZER.kind);
    if (wechsel.endsWith("an")) await anmeldenImFormular(page, NUTZER.clara);
    else {
      await page.goto("/konto");
      await page.getByRole("button", { name: "Abmelden" }).first().click();
      await page.waitForURL(/\/login/);
    }
    await speichern(tab2);
    await abgelehnt(tab2, konten);
  });
}

test("eine neue Sitzung desselben Kontos ist kein Wechsel, auch nicht während die alte erneuert wird", async ({ page, context }) => {
  await anmeldenImFormular(page, NUTZER.kind);
  const tab2 = await context.newPage();
  const konten = await gespeichertFuer(tab2);
  await tab2.clock.install();
  await tab2.goto("/passwort-setzen");
  await genannt(tab2, NUTZER.kind);
  const erneuerung = await antwortHalten(tab2);
  await tab2.clock.setSystemTime(Date.now() + 59 * 60_000); // Das Zugangstoken läuft gleich ab.
  await speichern(tab2);
  await erneuerung.beantwortet;
  await tab2.clock.setSystemTime(Date.now()); // Die neue Sitzung soll nicht auch gleich ablaufen.
  await anmeldenImFormular(page, NUTZER.kind);
  erneuerung.ankommen();
  await expect(tab2.getByText("Passwort gespeichert")).toBeVisible();
  expect(konten).toEqual([NUTZER.kind]);
});
