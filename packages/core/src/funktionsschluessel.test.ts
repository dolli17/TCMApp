import { describe, expect, it } from "vitest";
import { funktionsschluessel } from "./funktionsschluessel";

const ALT = { SUPABASE_ANON_KEY: "anon-alt", SUPABASE_SERVICE_ROLE_KEY: "dienst-alt" };

function aus(umgebung: Record<string, string>) {
  return funktionsschluessel((name) => umgebung[name]);
}

describe("funktionsschluessel", () => {
  it("die neuen Schlüssel gehen vor, auch wenn die alten noch gesetzt sind", () => {
    expect(
      aus({
        ...ALT,
        SUPABASE_PUBLISHABLE_KEYS: '{"web":"sb_publishable_web","default":"sb_publishable_neu"}',
        SUPABASE_SECRET_KEYS: '{"zeitgeber":"sb_secret_zeitgeber","default":"sb_secret_neu"}',
      }),
    ).toEqual({ oeffentlich: "sb_publishable_neu", geheim: "sb_secret_neu" });
  });

  it("ohne default gilt der erste andere Schlüssel", () => {
    expect(aus({ ...ALT, SUPABASE_SECRET_KEYS: '{"zwei":"sb_secret_zwei"}' }).geheim).toBe("sb_secret_zwei");
  });

  it("ohne neue Schlüssel gelten die alten", () => {
    expect(aus(ALT)).toEqual({ oeffentlich: "anon-alt", geheim: "dienst-alt" });
  });

  it.each(["", "{}", "kein json", "null", '["sb_secret_x"]', '{"default":""}', '{"default":1}'])(
    "ein unbrauchbares Wörterbuch (%s) zählt wie keins",
    (roh) => {
      expect(aus({ ...ALT, SUPABASE_PUBLISHABLE_KEYS: roh, SUPABASE_SECRET_KEYS: roh })).toEqual({
        oeffentlich: "anon-alt",
        geheim: "dienst-alt",
      });
    },
  );

  it("ganz ohne Schlüssel bleibt es leer", () => {
    expect(aus({})).toEqual({ oeffentlich: "", geheim: "" });
  });
});
