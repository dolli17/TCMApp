import { afterEach, describe, expect, it, vi } from "vitest";
import { createTcmClient } from "./client";

const URL = "http://127.0.0.1:54321";
const ANON = "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.x";

/** Fängt den nächsten fetch ab und liefert die Kopfzeilen der Anfrage. */
function abfangen() {
  const aufrufe: Headers[] = [];
  vi.stubGlobal("fetch", vi.fn(async (_url: unknown, init?: RequestInit) => {
    aufrufe.push(new Headers(init?.headers));
    return new Response("{}", { status: 200, headers: { "Content-Type": "application/json" } });
  }));
  return aufrufe;
}

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("createTcmClient", () => {
  it("schickt den Kopf bei jedem Aufruf mit", async () => {
    const aufrufe = abfangen();
    const client = createTcmClient({ url: URL, anonKey: ANON }, { kopf: { "x-tcm-person": "kind-1" } });
    await client.rpc("ich");
    expect(aufrufe).toHaveLength(1);
    expect(aufrufe[0]!.get("x-tcm-person")).toBe("kind-1");
  });

  it("ohne Kopf kein x-tcm-person", async () => {
    const aufrufe = abfangen();
    for (const client of [
      createTcmClient({ url: URL, anonKey: ANON }),
      createTcmClient({ url: URL, anonKey: ANON }, { kopf: {} }),
    ]) {
      await client.rpc("ich");
    }
    expect(aufrufe).toHaveLength(2);
    expect(aufrufe.map((h) => h.get("x-tcm-person"))).toEqual([null, null]);
  });

  it("weist fehlende Zugangsdaten ab", () => {
    expect(() => createTcmClient({ url: "", anonKey: ANON })).toThrow(/Zugangsdaten fehlen/);
    expect(() => createTcmClient({ url: URL, anonKey: "" })).toThrow(/Zugangsdaten fehlen/);
  });

  it("weist einen Dienstschlüssel ab, auch mit Kopf", () => {
    expect(() => createTcmClient({ url: URL, anonKey: "service_role-x" }, { kopf: { "x-tcm-person": "k" } }))
      .toThrow(/service_role/);
  });
});
