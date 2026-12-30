import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { GoTrueClient } from "@supabase/supabase-js";
import { unstable_doesMiddlewareMatch } from "next/experimental/testing/server";
import { NextRequest, type NextResponse } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { AKTIV_COOKIE } from "@/lib/inaktivitaet";
import { KONTO_KOPF, kontoSchreiben } from "@/lib/konto-kopf";
import { ichHolen } from "@/lib/supabase/server";
import { config, middleware } from "./middleware";

/**
 * Middleware und ichHolen hintereinander, dahinter ein nachgestelltes
 * Supabase: Was die Seite bekommt, ist genau das, was die Middleware
 * weiterreicht.
 */

const SEITE = vi.hoisted(() => ({ kopf: new Headers(), cookies: [] as { name: string; value: string }[] }));
vi.mock("next/headers", () => ({
  headers: async () => SEITE.kopf,
  cookies: async () => ({ getAll: () => SEITE.cookies, set: () => {} }),
}));

const ID = "00000000-0000-4000-a000-000000000001";
const FREMD = "00000000-0000-4000-a000-000000000002";
const MITGLIED = {
  zugang: true, grund: null, theke: false, person: { id: ID, vorname: "Jörg", nachname: "Größer-Çelik 🎾" },
  rollen: [], volle_rechte: false, mitglied: true, onboarding_offen: false, braucht_mandat: true, hat_mandat: true,
};
const OHNE_PERSON = { ...MITGLIED, zugang: false, person: null, mitglied: false };
const GEFAELSCHT = kontoSchreiben({ id: FREMD, ich: { ...MITGLIED, volle_rechte: true, rollen: ["vorstand"] } });
const VORAB = { rsc: "1", "next-router-prefetch": "1" };

let aufrufe: string[];
let ich: unknown;
let angemeldet: boolean;

beforeEach(() => {
  aufrufe = [];
  ich = MITGLIED;
  angemeldet = true;
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "http://127.0.0.1:54999");
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
  vi.stubGlobal("fetch", async (ziel: RequestInfo | URL, init?: RequestInit) => {
    const was = new URL(String(ziel)).pathname.split("/").at(-1)!;
    aufrufe.push(`${was} ${new Headers(init?.headers).get("authorization")?.replace("Bearer ", "")}`);
    if (was === "token") return Response.json(sitzung("neu", 3600));
    if (was === "logout") return new Response(null, { status: 204 });
    if (was === "ich") return ich instanceof Response ? ich.clone() : Response.json(ich);
    return angemeldet
      ? Response.json({ id: ID, email: "test@example.com" })
      : Response.json({ code: "session_not_found", message: "Session not found" }, { status: 403 });
  });
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

const sitzung = (token: string, sekunden: number) => ({
  access_token: token, refresh_token: "r", token_type: "bearer", expires_in: sekunden,
  expires_at: Math.floor(Date.now() / 1000) + sekunden, user: { id: ID },
});
const cookie = (sekunden = 3600, aktivVor = 0) =>
  `sb-127-auth-token=base64-${Buffer.from(JSON.stringify(sitzung("alt", sekunden))).toString("base64url")}; ${AKTIV_COOKIE}=${Date.now() - aktivVor}`;

/** Eine Anfrage durch die Middleware; danach sieht ichHolen, was sie weitergibt. */
async function anfrage(pfad: string, kopf: Record<string, string> = {}, method = "GET"): Promise<NextResponse> {
  const antwort = await middleware(new NextRequest(`http://localhost${pfad}`, { method, headers: { cookie: cookie(), ...kopf } }));
  SEITE.kopf = new Headers();
  for (const name of antwort.headers.get("x-middleware-override-headers")?.split(",") ?? []) {
    SEITE.kopf.set(name, antwort.headers.get(`x-middleware-request-${name}`)!);
  }
  SEITE.cookies = (SEITE.kopf.get("cookie") ?? "").split("; ").filter(Boolean).map((c) => {
    const i = c.indexOf("=");
    return { name: c.slice(0, i), value: c.slice(i + 1) };
  });
  return antwort;
}
const ziel = (antwort: NextResponse) => antwort.headers.get("location")?.replace("http://localhost", "");

describe("Zugang wird je Seite einmal geprüft", () => {
  it("die Seite übernimmt Kennung und ich() samt Umlauten und fragt nicht noch einmal", async () => {
    await anfrage("/konto");
    expect(await ichHolen()).toEqual({ user: { id: ID }, ich: MITGLIED });
    expect(aufrufe.sort()).toEqual(["ich alt", "user alt"]);
  });

  it("nach einer Aktion liest die Seite Rechte und Anmeldung frisch", async () => {
    await anfrage("/konto", { "next-action": "abc" }, "POST");
    ich = { ...MITGLIED, volle_rechte: true };
    expect((await ichHolen())?.ich.volle_rechte).toBe(true);
    angemeldet = false;
    expect(await ichHolen()).toBeNull();
  });

  it("ein abgelaufenes Token wird erst erneuert, dann gilt überall das neue", async () => {
    const antwort = await anfrage("/konto", { cookie: cookie(-10) });
    expect(aufrufe[0]).toMatch(/^token/);
    expect(aufrufe.slice(1).sort()).toEqual(["ich neu", "user neu"]);
    expect(antwort.cookies.get("sb-127-auth-token")?.value).toBeTruthy();
    expect(SEITE.cookies.find((c) => c.name === "sb-127-auth-token")?.value).toBe(antwort.cookies.get("sb-127-auth-token")?.value);
    expect((await ichHolen())?.user.id).toBe(ID);
  });

  it("wirft getSession() bei einem kaputten Cookie, bleibt die Anmeldung erreichbar", async () => {
    // Nachgestellt: Mit echtem Cookie (leerer refresh_token) wirft auth-js noch einmal im Hintergrund.
    vi.spyOn(GoTrueClient.prototype, "getSession").mockRejectedValueOnce(new Error("Auth session missing!"));
    angemeldet = false;
    expect((await anfrage("/login")).status).toBe(200);
    expect(aufrufe).toEqual(["user alt"]);
  });

  it("scheitert ich(), fragt die Seite selbst", async () => {
    ich = Response.json({ message: "kaputt" }, { status: 500 });
    await anfrage("/konto");
    ich = MITGLIED;
    expect(await ichHolen()).toEqual({ user: { id: ID }, ich: MITGLIED });
    expect(aufrufe.filter((a) => a.startsWith("user"))).toHaveLength(1);
  });

  it("öffentliche Seiten leiten niemanden um und kennen das Konto trotzdem", async () => {
    ich = { ...MITGLIED, onboarding_offen: true };
    expect(ziel(await anfrage("/satzung"))).toBeUndefined();
    expect((await ichHolen())?.ich).toEqual(ich);
    expect(aufrufe.sort()).toEqual(["ich alt", "user alt"]);
  });
});

describe("Die Weichen bleiben", () => {
  it("ohne Sitzung: zur Anmeldung, ohne Supabase zu fragen", async () => {
    expect(ziel(await anfrage("/konto", { cookie: "a=b" }))).toBe("/login?weiter=%2Fkonto");
    expect(aufrufe).toEqual([]);
  });

  it("auf einem anderen Gerät abgemeldet: getUser() entscheidet, auch wenn ich() noch antwortet", async () => {
    angemeldet = false;
    expect(ziel(await anfrage("/konto"))).toBe("/login?weiter=%2Fkonto");
    await anfrage("/satzung");
    expect(SEITE.kopf.has(KONTO_KOPF)).toBe(false);
    expect(await ichHolen()).toBeNull();
  });

  it.each([
    ["gesperrt", { ...OHNE_PERSON, grund: "gesperrt" }, "/kein-zugang?grund=gesperrt"],
    ["gelöscht", { ...OHNE_PERSON, grund: "geloescht" }, "/kein-zugang?grund=geloescht"],
    ["Theke", { ...OHNE_PERSON, zugang: true, theke: true }, "/kiosk"],
    ["Onboarding offen", { ...MITGLIED, onboarding_offen: true }, "/onboarding"],
  ])("%s", async (_, antwortIch, wohin) => {
    ich = antwortIch;
    expect(ziel(await anfrage("/konto"))).toBe(wohin);
  });

  it("zu lange nichts getan: abgemeldet und zur Anmeldung", async () => {
    const antwort = await anfrage("/konto", { cookie: cookie(3600, 86_400_000) });
    expect(ziel(antwort)).toBe("/login?grund=inaktiv&weiter=%2Fkonto");
    expect(antwort.cookies.get("sb-127-auth-token")?.value).toBe("");
    expect(aufrufe).toEqual(["user alt", "logout alt"]);
  });
});

describe("Ein mitgeschicktes Konto wirkt nie", () => {
  it.each(["GET", "POST"])("%s, angemeldet: es gilt das eigene", async (method) => {
    await anfrage("/konto", { "X-TCM-Konto": GEFAELSCHT }, method);
    expect(await ichHolen()).toEqual({ user: { id: ID }, ich: MITGLIED });
  });

  it("ohne Sitzung auf einer öffentlichen Seite: niemand ist angemeldet", async () => {
    await anfrage("/satzung", { "X-TCM-Konto": GEFAELSCHT, cookie: "a=b" });
    expect(await ichHolen()).toBeNull();
  });

  it("keine Adresse und keine Vorab-Ladung kommt damit an der Middleware vorbei", () => {
    for (const url of ["/", "/konto", "/verein/veranstaltungen/x.png", "/_next/static/x.js", "/_next/image", "/favicon.ico"]) {
      for (const kopf of [{}, VORAB]) expect(laeuft(url, { ...kopf, [KONTO_KOPF]: GEFAELSCHT }), url).toBe(true);
    }
  });
});

const laeuft = (url: string, headers: Record<string, string> = {}) => unstable_doesMiddlewareMatch({ config, url, headers });

describe("Nur die leere Vorab-Ladung lässt die Middleware aus", () => {
  it("die Vorab-Ladung eines Links", () => {
    for (const url of ["/", "/plan", "/konto", "/admin"]) expect(laeuft(url, VORAB), url).toBe(false);
  });

  it("alles andere läuft durch", () => {
    const faelle: Record<string, string>[] = [
      {}, { rsc: "1" }, { "next-router-prefetch": "1" }, { ...VORAB, rsc: "0" }, { ...VORAB, "next-router-prefetch": "2" },
      { ...VORAB, "next-action": "abc" }, { ...VORAB, "content-type": "multipart/form-data; boundary=x" },
    ];
    for (const kopf of faelle) expect(laeuft("/konto", kopf), JSON.stringify(kopf)).toBe(true);
  });

  it("jeder Download hinter der Anmeldung, auch als Vorab-Ladung", () => {
    const app = path.join(import.meta.dirname, "app");
    const routen = readdirSync(app, { recursive: true, encoding: "utf8" }).filter((d) => /(^|\/)route\.tsx?$/.test(d));
    expect(routen.length).toBeGreaterThan(0);
    for (const r of routen.filter((d) => !d.startsWith(".well-known"))) {
      expect(laeuft(`/${path.dirname(r).replace(/\[[^\]]+\]/g, ID)}`, VORAB), r).toBe(true);
    }
  });

  it("weder loading.tsx noch generateMetadata: damit wäre die Vorab-Ladung nicht mehr leer", () => {
    const app = path.join(import.meta.dirname, "app");
    const dateien = readdirSync(app, { recursive: true, encoding: "utf8" }).filter((d) => /\.[jt]sx?$/.test(d));
    expect(dateien.filter((d) => /(^|\/)loading\./.test(d))).toEqual([]);
    expect(dateien.filter((d) => /\bgenerate(Metadata|Viewport)\b/.test(readFileSync(path.join(app, d), "utf8")))).toEqual([]);
  });
});
