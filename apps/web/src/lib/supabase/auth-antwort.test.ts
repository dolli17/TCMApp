import { createClient } from "@supabase/supabase-js";
import { LINK_ABGELAUFEN_TEXT, authStoerungText, ohneAuthAntwort, passwortFehlerText } from "@tcm/core";
import { afterEach, describe, expect, it, vi } from "vitest";
import { authFetch, passwortNurFuer } from "./auth-antwort";

const ICH = "00000000-0000-4000-a000-000000000001";
const FREMD = "00000000-0000-4000-a000-000000000002";
/** Ein Zugangstoken, so weit wir hineinsehen. */
const zugang = (sub: string) => `kopf.${btoa(JSON.stringify({ sub, x: "???>>>~~~" })).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}.siegel`;

type Inhalt = BodyInit | null;
const json = { "Content-Type": "application/json" };
/** Status und Text kommen an, das Ende nie. */
const ohneEnde = () => new ReadableStream({ start: (s) => s.enqueue(new TextEncoder().encode("<html>")) });

function antwortet(inhalt: Inhalt, status: number, headers: HeadersInit = json) {
  vi.stubGlobal("fetch", async () => new Response(inhalt, { status, headers }));
}
afterEach(() => { vi.unstubAllGlobals(); });

/** Was auth-js bekommt: der Status, oder „Abbruch“ wie ohne Netz. „hängt“, wenn es auf den Text wartet. */
async function kommtAn(pfad: string, inhalt: Inhalt, status = 200, headers?: HeadersInit): Promise<number | string> {
  antwortet(inhalt, status, headers);
  return Promise.race([
    authFetch(`https://tcm.example.com/auth/v1/${pfad}`, { headers: { Authorization: `Bearer ${zugang(ICH)}` } }).then((a) => a.status, () => "Abbruch"),
    new Promise<string>((r) => setTimeout(r, 100, "hängt")),
  ]);
}

describe("authFetch", () => {
  it("lässt durch, was Auth selbst sagt", async () => {
    expect(await kommtAn("recover", "{}")).toBe(200);
    expect(await kommtAn("reauthenticate", null, 204)).toBe(204);
    expect(await kommtAn("token?grant_type=password", '{"code":"invalid_credentials"}', 400)).toBe(400);
    expect(await kommtAn("token?grant_type=password", '{"code":"unexpected_failure"}', 500)).toBe(500);
    antwortet('{"access_token":"a"}', 200);
    expect(await (await authFetch("https://tcm.example.com/auth/v1/token")).json()).toEqual({ access_token: "a" }); // der Inhalt bleibt lesbar
  });

  it("macht aus allem anderen „keine Antwort“, auch mit Status 200", async () => {
    for (const inhalt of ["<html>Bitte anmelden</html>", "null", ""]) expect(await kommtAn("recover", inhalt), inhalt).toBe(503);
    expect(await kommtAn("token", "<html>", 500, { "Content-Type": "text/html" })).toBe(503);
    expect(await kommtAn("token", "<html>", 401)).toBe(503);
  });

  it("wartet bei einer Störung nicht auf den Text, wie auth-js selbst", async () => {
    const html = { "Content-Type": "text/html" };
    for (const status of [500, 501, 502, 503, 504, 507, 520, 530, 544]) expect(await kommtAn("token", ohneEnde(), status, html), String(status)).toBe(503);
    expect(await kommtAn("token", ohneEnde(), 500)).toBe(500);
    expect(await kommtAn("token", ohneEnde(), 507)).toBe(503); // sagt Auth nie, und auth-js wartete hier auf den Text
    expect(await kommtAn("token", ohneEnde(), 408, html)).toBe("Abbruch"); // „Keine Verbindung“, wie in den Apps
  });

  it("wartet auch bei gelungener Abmeldung nicht auf den Text", async () => {
    expect(await kommtAn("logout?scope=global", ohneEnde(), 200)).toBe(200);
  });

  it("nimmt ein gespeichertes Passwort erst an, wenn das eigene Konto dabei ist", async () => {
    for (const inhalt of [{}, { id: null }, { id: "1" }, { id: FREMD }, { user: { id: FREMD } }, { id: ICH, user: {} }, [ICH]]) {
      expect(await kommtAn("user", JSON.stringify(inhalt)), JSON.stringify(inhalt)).toBe(503);
    }
    for (const inhalt of [{ id: ICH }, { user: { id: ICH } }]) expect(await kommtAn("user?redirect_to=x", JSON.stringify(inhalt))).toBe(200);
    expect(await kommtAn("user", '{"code":"same_password"}', 422)).toBe(422);
    antwortet(JSON.stringify({ id: ICH }), 200);
    expect((await authFetch("https://tcm.example.com/auth/v1/user", { headers: { Authorization: "Bearer unlesbar" } })).status).toBe(503);
  });

  it("behält „zu viele Versuche“, auch von einem Gateway", async () => {
    antwortet("<html>", 429);
    const antwort = await authFetch("https://tcm.example.com/auth/v1/token");
    expect(antwort.status).toBe(429);
    expect(await antwort.json()).toEqual({ code: "over_request_rate_limit" });
  });

  it("rührt nichts an, was nicht an Auth geht", async () => {
    antwortet("<html>", 500, { "Content-Type": "text/html" });
    expect((await authFetch("https://tcm.example.com/rest/v1/rpc/x")).status).toBe(500);
  });
});

describe("auth-js mit authFetch", () => {
  const { auth } = createClient("https://tcm.example.com", "schluessel", { global: { fetch: authFetch }, auth: { persistSession: false, autoRefreshToken: false } });
  const anmelden = () => auth.signInWithPassword({ email: "anna@example.com", password: "x" });

  it("liest jeden Gateway-Status als „keine Antwort“, auch wenn der Text nie endet", async () => {
    for (const [status, text] of [[408, "Keine Verbindung"], [502, "nicht erreichbar"], [504, "nicht erreichbar"], [522, "nicht erreichbar"], [544, "nicht erreichbar"]] as const) {
      antwortet(ohneEnde(), status);
      const { error: fehler } = await anmelden();
      expect(ohneAuthAntwort(fehler), String(status)).toBe(true);
      expect(authStoerungText(fehler), String(status)).toContain(text);
    }
  }, 2_000);

  it("meldet bei jeder Störung ab, ohne auf den Text zu warten", async () => {
    for (const status of [200, 408, 503, 544]) {
      antwortet(JSON.stringify({ access_token: zugang(ICH), refresh_token: "r", expires_in: 3600, token_type: "bearer", user: { id: ICH } }), 200);
      await anmelden();
      expect((await auth.getSession()).data.session?.user.id, String(status)).toBe(ICH);
      antwortet(ohneEnde(), status);
      await auth.signOut();
      expect((await auth.getSession()).data.session, String(status)).toBeNull();
    }
  }, 2_000);
});

describe("auth-js mit passwortNurFuer", () => {
  it("speichert nur für das genannte Konto, sonst bittet es um einen neuen Link", async () => {
    const sitzung = (sub: string) => JSON.stringify({ access_token: zugang(sub), refresh_token: "r", expires_at: 4e9, token_type: "bearer", user: { id: sub } });
    let genannt: string | undefined, ablage: string | null = null;
    const gesendet: unknown[] = [];
    vi.stubGlobal("fetch", async (_ziel: string, init: RequestInit) => {
      gesendet.push(new Headers(init.headers).get("Authorization"));
      return new Response(JSON.stringify({ id: ICH }), { headers: json });
    });
    const { auth } = createClient("https://tcm.example.com", "schluessel", {
      global: { fetch: passwortNurFuer(() => genannt) },
      auth: { autoRefreshToken: false, storage: { getItem: () => ablage, setItem: () => {}, removeItem: () => {} } },
    });
    const falsch: [string | undefined, string | null][] = [[undefined, sitzung(ICH)], [ICH, sitzung(FREMD)], [ICH, null]];
    for ([genannt, ablage] of falsch) {
      expect(passwortFehlerText((await auth.updateUser({ password: "x" })).error)).toBe(LINK_ABGELAUFEN_TEXT);
    }
    expect(gesendet).toEqual([]);
    ablage = sitzung(ICH);
    expect((await auth.updateUser({ password: "x" })).error).toBeNull();
    expect(gesendet).toEqual([`Bearer ${zugang(ICH)}`]);
  });
});
