import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, erfolgIn, wechseltOhneDruck } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Seite Sperrungen (Board VwSperrungen, /admin/plaetze?ansicht=sperrungen):
 * kommende Sperrungen nach Art, eine Zeile je Sperrung über alle Plätze,
 * „Aufheben“ gibt sie nach einer Rückfrage auf allen Plätzen frei.
 */
test.describe("Sperrungen", () => {
  test("eine Sperrung über zwei Plätze steht als eine Zeile und lässt sich aufheben", async ({ page }) => {
    const admin = await alsKonto(NUTZER.admin);
    const { data: aktiv } = await admin.rpc("plaetze_aktiv");
    const plaetze = ((aktiv ?? []) as { id: string; name: string }[]).slice(0, 2);
    expect(plaetze).toHaveLength(2);

    // Früh am Morgen in drei Wochen: dort liegt sonst nichts.
    const tag = new Date(Date.now() + 21 * 864e5).toISOString().slice(0, 10);
    const titel = `ZZTestSperre${Date.now().toString().slice(-6)}`;
    const { error } = await admin.rpc("sperrung_anlegen", {
      p_plaetze: plaetze.map((p) => p.id),
      p_von: `${tag}T05:00:00Z`,
      p_bis: `${tag}T06:00:00Z`,
      p_art: "platzpflege",
      p_titel: titel,
      p_verdraengen: true,
    });
    expect(error).toBeNull();
    const { data: sperrungen } = await admin
      .from("belegungen").select("id").eq("titel", titel).is("storniert_am", null);
    expect(sperrungen).toHaveLength(2);

    try {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze?ansicht=sperrungen");
      const gruppe = page.getByRole("region", { name: "Platzpflege" });
      const zeile = gruppe.getByRole("listitem").filter({ hasText: titel });
      await expect(zeile).toHaveCount(1);
      await expect(zeile.getByRole("link", { name: "Im Plan" })).toHaveAttribute("href", `/admin/plaetze?tag=${tag}`);

      // Die eigene Sperrung bleibt verfügbar, auch wenn die aus dem Seed schon aufgehoben ist.
      const vorher = page.viewportSize();
      await page.setViewportSize({ width: 320, height: 640 });
      const ueberlauf = () => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      await expect.poll(() => zeile.evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(1);
      await expect.poll(ueberlauf).toBeLessThanOrEqual(1);

      // Erst die Rückfrage, „Behalten“ ändert nichts. Die Zeile steht dafür mitten im Fenster: Wie weit unten
      // sie sonst liegt, hängt an den anderen Sperrungen, etwa der aus dem Seed.
      await zeile.evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }));
      await zeile.getByRole("button", { name: `${titel} aufheben` }).click();
      await expect(zeile.getByRole("button", { name: "Wirklich aufheben" })).toBeInViewport({ ratio: 1 });
      await expect.poll(ueberlauf).toBeLessThanOrEqual(1);
      await zeile.getByRole("button", { name: "Behalten" }).click();
      await expect(zeile.getByRole("button", { name: `${titel} aufheben` })).toBeVisible();
      if (vorher) await page.setViewportSize(vorher);

      for (const mit of ["Maus", "Finger"] as const) {
        await wechseltOhneDruck(page, zeile.getByRole("button", { name: `${titel} aufheben` }), mit);
        await zeile.getByRole("button", { name: "Behalten" }).click();
      }

      await zeile.getByRole("button", { name: `${titel} aufheben` }).click();
      await zeile.getByRole("button", { name: "Wirklich aufheben" }).click();
      await expect(erfolgIn(zeile)).toBeVisible({ timeout: 20_000 });

      const { data: offen } = await admin
        .from("belegungen").select("id").eq("titel", titel).is("storniert_am", null);
      expect(offen ?? []).toHaveLength(0);
      await page.reload();
      await expect(page.getByText(titel)).toHaveCount(0);
    } finally {
      // Schon aufgehobene melden einen Fehler; das stört beim Aufräumen nicht.
      for (const b of (sperrungen ?? []) as { id: string }[]) await admin.rpc("sperrung_aufheben", { p_id: b.id });
    }
  });
});
