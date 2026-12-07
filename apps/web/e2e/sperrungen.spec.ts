import { expect, test } from "@playwright/test";
import { anmelden, NUTZER, erfolgIn } from "./hilfen";
import { alsKonto } from "./verwaltung-hilfen";

/**
 * Seite Sperrungen (Board VwSperrungen, /admin/plaetze?ansicht=sperrungen):
 * kommende Sperrungen nach Art, eine Zeile je Sperrung über alle Plätze,
 * „Aufheben“ gibt sie nach einer Rückfrage auf allen Plätzen frei.
 */
test.describe("Sperrungen", () => {
  test("eine Sperrung über zwei Plätze steht als eine Zeile und lässt sich aufheben", async ({ page }) => {
    const admin = await alsKonto(NUTZER.admin);
    const { data: plaetze } = await admin
      .from("courts").select("id, name").eq("active", true).order("position").limit(2);
    expect(plaetze).toHaveLength(2);

    // Früh am Morgen in drei Wochen: dort liegt sonst nichts.
    const tag = new Date(Date.now() + 21 * 864e5).toISOString().slice(0, 10);
    const titel = `ZZTestSperre${Date.now().toString().slice(-6)}`;
    const { error } = await admin.rpc("create_blocking", {
      p_court_ids: plaetze!.map((p) => p.id),
      p_von: `${tag}T05:00:00Z`,
      p_bis: `${tag}T06:00:00Z`,
      p_type_code: "platzpflege",
      p_title: titel,
      p_force: true,
    });
    expect(error).toBeNull();
    const { data: buchungen } = await admin
      .from("bookings").select("id").eq("title", titel).neq("status", "cancelled");
    expect(buchungen).toHaveLength(2);

    try {
      await anmelden(page, NUTZER.admin);
      await page.goto("/admin/plaetze?ansicht=sperrungen");
      const gruppe = page.getByRole("region", { name: "Platzpflege" });
      const zeile = gruppe.getByRole("listitem").filter({ hasText: titel });
      await expect(zeile).toHaveCount(1);
      await expect(zeile.getByRole("link", { name: "Im Plan" })).toHaveAttribute("href", `/admin/plaetze?tag=${tag}`);

      // Erst die Rückfrage, „Behalten“ ändert nichts.
      await zeile.getByRole("button", { name: `${titel} aufheben` }).click();
      await zeile.getByRole("button", { name: "Behalten" }).click();
      await expect(zeile.getByRole("button", { name: `${titel} aufheben` })).toBeVisible();

      await zeile.getByRole("button", { name: `${titel} aufheben` }).click();
      await zeile.getByRole("button", { name: "Wirklich aufheben" }).click();
      await expect(erfolgIn(zeile)).toBeVisible({ timeout: 20_000 });

      const { data: offen } = await admin
        .from("bookings").select("id").eq("title", titel).neq("status", "cancelled");
      expect(offen ?? []).toHaveLength(0);
      await page.reload();
      await expect(page.getByText(titel)).toHaveCount(0);
    } finally {
      for (const b of buchungen ?? []) await admin.rpc("cancel_booking", { p_booking_id: b.id });
    }
  });
});
