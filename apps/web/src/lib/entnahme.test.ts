import { expect, test, vi } from "vitest";
import { kioskBuchen } from "../app/kiosk/aktionen";
import { getraenkBuchen } from "../app/verein/getraenke/aktionen";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: () => ({ rpc }) }));
vi.mock("@/lib/verein", () => import("./verein"));
vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }));

test("Getränkekarte und Theke unterscheiden eine Datenbankabsage von einer fehlenden Antwort", async () => {
  for (const buchen of [getraenkBuchen, kioskBuchen.bind(null, "person")]) {
    rpc.mockResolvedValueOnce({ status: 500, error: { code: "P0002", message: "Unbekannter Artikel." } });
    expect(await buchen("wasser", 1)).toEqual({ ok: false, meldung: "Unbekannter Artikel." });
    rpc.mockResolvedValueOnce({ status: 504, error: { message: "The upstream server is timing out" } });
    expect(await buchen("wasser", 1)).toBeNull();
    rpc.mockResolvedValueOnce({ status: 200, error: null, data: null });
    expect(await buchen("wasser", 1)).toBeNull();
  }
});
