import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, expect, it, vi } from "vitest";
import { register } from "./instrumentation";

afterEach(() => { vi.unstubAllEnvs(); });

it("nutzt eine Verbindung nach 6 s Ruhe weiter", async () => {
  vi.stubEnv("NEXT_RUNTIME", "nodejs");
  await fetch("data:,"); // Erst damit lädt Node den Verteiler; im Webserver hat Next das schon getan.
  register();

  let verbindungen = 0;
  // Der Server nennt wie Supabase keine eigene Frist.
  const server = createServer({ keepAliveTimeout: 0 }, (_, antwort) => antwort.end()).on("connection", () => { verbindungen++; });
  await new Promise<void>((bereit) => server.listen(0, "127.0.0.1", bereit));
  const senden = async () => (await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}`, { method: "POST" })).text();
  await senden();
  await new Promise((weiter) => setTimeout(weiter, 6000));
  await senden();
  server.closeAllConnections();
  server.close();

  expect(verbindungen).toBe(1);
}, 15_000);
