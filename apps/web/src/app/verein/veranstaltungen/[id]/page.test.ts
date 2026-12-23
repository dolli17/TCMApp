import { expect, test, vi } from "vitest";
import React from "react";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";
import Seite from "./page";

const antwort = vi.hoisted(() => vi.fn());
const ichHolen = vi.hoisted(() => vi.fn(async () => ({ ich: { person: {}, mitglied: true } })));
vi.mock("@/lib/supabase/server", () => ({
  createServerSupabase: () => ({ rpc: () => ({ eq: () => ({ maybeSingle: antwort }) }) }),
  ichHolen,
}));
vi.mock("@/components/ZurueckKnopf", () => ({}));
vi.mock("@/components/Vereinsbild", () => ({}));
vi.mock("@/components/EventAnmeldung", () => ({}));
vi.mock("@/components/VereinSegmente", () => ({ VereinSegmente: vi.fn() }));
vi.mock("@/components/Leerzustand", () => ({ Leerzustand: vi.fn() }));
vi.mock("@/components/Fehlerzustand", () => ({ Fehlerzustand: vi.fn() }));

test("Beim Nachladen der Warteliste führt nur ein fehlender Termin zu 404", async ({ onTestFinished }) => {
  vi.stubGlobal("React", React);
  onTestFinished(() => { vi.unstubAllGlobals(); });
  const params = Promise.resolve({ id: "e0000000-0000-4000-8000-000000000001" });
  antwort.mockResolvedValueOnce({ data: null, error: { message: "Bad Gateway" }, status: 502 });
  expect((await Seite({ params })).type).toBe(Fehlerzustand);
  antwort.mockResolvedValueOnce({ data: null, error: null });
  await expect(Seite({ params })).rejects.toMatchObject({ digest: "NEXT_HTTP_ERROR_FALLBACK;404" });
});

test("Wer kein Mitglied ist, sieht den Weg zum Antrag statt eines Ladefehlers", async ({ onTestFinished }) => {
  vi.stubGlobal("React", React);
  onTestFinished(() => { vi.unstubAllGlobals(); });
  ichHolen.mockResolvedValueOnce({ ich: { person: {}, mitglied: false } });
  const seite = await Seite({ params: Promise.resolve({ id: "e0000000-0000-4000-8000-000000000001" }) });
  const hinweis = React.Children.toArray(seite.props.children).find((k) => React.isValidElement(k) && k.type === Leerzustand);
  expect(hinweis).toMatchObject({ props: { aktion: { href: "/antrag" } } });
});
