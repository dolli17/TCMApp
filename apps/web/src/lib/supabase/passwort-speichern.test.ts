import { LINK_ABGELAUFEN_TEXT, VERBINDUNGSFEHLER_TEXT, ohneAuthAntwort, passwortFehlerText } from "@tcm/core";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { passwortSpeichern } from "./passwort-speichern";

const ICH = "00000000-0000-4000-a000-000000000001";
const FREMD = "00000000-0000-4000-a000-000000000002";
const SITZUNG = "sb-tcm-auth-token", PRUEFSCHLUESSEL = `${SITZUNG}-code-verifier`;

/** Die Cookies, die sich alle Tabs teilen, und ein Server, der mitschreibt. auth-js und der Client sind echt. */
let kekse: Map<string, string>, gesendet: string[], erneuert: number;
let erneuern: () => Response | Promise<Response>, speichern: (token: string) => Response | Promise<Response>;

const base64url = (inhalt: unknown) => Buffer.from(JSON.stringify(inhalt)).toString("base64url");
const token = (sub: string | undefined, nr = 1) => `kopf.${base64url({ sub, nr })}.siegel`;
const sitzung = (sub: string | undefined, { nr = 1, sekunden = 3600 } = {}) => ({
  access_token: token(sub, nr), refresh_token: `r-${sub}-${nr}`, token_type: "bearer", expires_in: sekunden,
  expires_at: Math.floor(Date.now() / 1000) + sekunden, user: { id: sub },
});
const imBrowser = (neu: ReturnType<typeof sitzung> | null) => {
  if (neu) kekse.set(SITZUNG, `base64-${base64url(neu)}`);
  else kekse.delete(SITZUNG);
};
const antwort = (inhalt: unknown, status = 200) => new Response(JSON.stringify(inhalt), { status, headers: { "Content-Type": "application/json" } });
const abgesagt = (code = "refresh_token_not_found") => antwort({ error_code: code }, 400);
const ohneNetz = () => { throw new TypeError("Failed to fetch"); };

beforeEach(() => {
  vi.useFakeTimers();
  vi.spyOn(console, "warn").mockImplementation(() => {}); // auth-js zählt seine Clients
  kekse = new Map();
  gesendet = [];
  erneuert = 0;
  erneuern = abgesagt;
  speichern = (zugang) => antwort({ id: JSON.parse(Buffer.from(zugang.split(".")[1]!, "base64url").toString()).sub });
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://tcm.example.com");
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "schluessel");
  const document = {
    visibilityState: "visible",
    get cookie() { return [...kekse].map((k) => k.join("=")).join("; "); },
    set cookie(zeile: string) {
      const [, name, wert] = /^([^=]+)=([^;]*)/.exec(zeile)!;
      if (/max-age=0/i.test(zeile)) kekse.delete(name!);
      else kekse.set(name!, wert!);
    },
  };
  vi.stubGlobal("document", document);
  // Den Listener meldet auth-js am Ende seines Starts an. Bis es die Sitzung liest, vergehen hier zwei Sekunden.
  vi.stubGlobal("window", { document, location: { href: "https://tcm.example.com/passwort-setzen" }, addEventListener: () => vi.setSystemTime(Date.now() + 2_000), removeEventListener() {} });
  vi.stubGlobal("fetch", async (ziel: string, init: RequestInit) => {
    if (init.method !== "PUT") {
      erneuert++;
      return erneuern();
    }
    const zugang = new Headers(init.headers).get("Authorization")!.slice("Bearer ".length);
    gesendet.push(zugang);
    return speichern(zugang);
  });
});
afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals(); vi.unstubAllEnvs(); vi.restoreAllMocks(); });

/** Ein Klick, samt aller Wartezeiten von auth-js. */
async function klick(konto?: string) {
  const ergebnis = passwortSpeichern("Neu-12345", konto);
  await vi.advanceTimersByTimeAsync(30_000);
  return ergebnis;
}

describe("passwortSpeichern", () => {
  it("speichert für das genannte Konto, und die Sitzung im Browser bleibt, wie sie ist", async () => {
    imBrowser(sitzung(ICH));
    const vorher = kekse.get(SITZUNG);
    expect((await klick(ICH)).error).toBeNull();
    expect(gesendet).toEqual([token(ICH)]);
    expect(kekse.get(SITZUNG)).toBe(vorher);
  });

  it("speichert nicht für ein anderes oder unbekanntes Konto und nicht ohne Sitzung", async () => {
    for (const [genannt, neu] of [[ICH, sitzung(FREMD)], [ICH, null], [undefined, sitzung(ICH)], [undefined, sitzung(undefined)], ["", sitzung("")]] as const) {
      imBrowser(neu);
      const { error } = await klick(genannt);
      expect(passwortFehlerText(error), `${genannt} ${neu?.user.id}`).toBe(LINK_ABGELAUFEN_TEXT);
    }
    expect(gesendet).toEqual([]);
  });

  it("nimmt die neue Sitzung desselben Kontos, wenn ein anderer Tab sie beim Erneuern der alten bekommt", async () => {
    for (const [sekunden, fuerDieAlte] of [
      [60, abgesagt], [60, () => abgesagt("session_not_found")], [60, () => antwort(sitzung(ICH, { nr: 3 }))],
      [91, abgesagt], // erneuert wird ab 90 Sekunden, hier also nicht beim Start, sondern erst beim Lesen
    ] as const) {
      imBrowser(sitzung(ICH, { sekunden }));
      erneuern = () => {
        imBrowser(sitzung(ICH, { nr: 2 }));
        return fuerDieAlte();
      };
      expect((await klick(ICH)).error).toBeNull();
      expect(gesendet.splice(0)).toEqual([token(ICH, 2)]);
    }
  });

  it("nimmt sie nicht, wenn sie einem anderen Konto gehört", async () => {
    imBrowser(sitzung(ICH, { sekunden: 60 }));
    erneuern = () => { imBrowser(sitzung(FREMD)); return abgesagt(); };
    expect(passwortFehlerText((await klick(ICH)).error)).toBe(LINK_ABGELAUFEN_TEXT);
    expect(gesendet).toEqual([]);
  });

  it("speichert nach einem Netzausfall beim nächsten Klick, auch mit abgelaufenem Zugangstoken", async () => {
    imBrowser(sitzung(ICH, { sekunden: -1 }));
    erneuern = ohneNetz;
    const { error, gesendet: ging } = await klick(ICH);
    expect(passwortFehlerText(error)).toBe(VERBINDUNGSFEHLER_TEXT);
    const neu = sitzung(ICH, { nr: 2 });
    erneuern = () => antwort(neu);
    expect((await klick(ICH)).error).toBeNull();
    expect(gesendet).toEqual([token(ICH, 2)]);
    expect(ging).toBe(false);
    expect(kekse.get(SITZUNG)).toBe(`base64-${base64url(neu)}`); // auch der Browser kennt die neue Sitzung
  });

  it("lässt bei einer Absage den Prüfschlüssel eines anderen Passwortlinks stehen", async () => {
    imBrowser(sitzung(FREMD));
    kekse.set(PRUEFSCHLUESSEL, "geheim");
    await klick(ICH);
    expect(kekse.get(PRUEFSCHLUESSEL)).toBe("geheim");
  });

  it("sendet ein Passwort ohne Antwort nicht noch einmal", async () => {
    imBrowser(sitzung(ICH));
    speichern = ohneNetz;
    const { error, gesendet: ging } = await klick(ICH);
    expect([ohneAuthAntwort(error), ging]).toEqual([true, true]);
    expect(gesendet).toHaveLength(1);
  });

  it("erneuert die Sitzung höchstens einmal, sonst wüsste der Browser nichts von der neuen", async () => {
    imBrowser(sitzung(ICH, { sekunden: 60 }));
    expect((await klick(ICH)).error).toBeNull(); // abgelehnt, das Zugangstoken gilt aber noch
    expect([erneuert, gesendet]).toEqual([1, [token(ICH)]]);
  });
});
