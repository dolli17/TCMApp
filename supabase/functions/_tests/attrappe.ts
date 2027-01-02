/**
 * Eine Edge Function ohne Supabase und ohne Netz aufrufen.
 *
 * Die Functions rufen beim Laden Deno.serve auf und sprechen danach nur über
 * fetch mit Auth, PostgREST und Brevo. Beides fängt diese Attrappe ab:
 * Deno.serve merkt sich den Handler, statt einen Port zu öffnen, und fetch geht
 * an einen Router, der je Pfad eine vorbereitete Antwort gibt und jede Anfrage
 * mitschreibt. So bleibt die Function, wie sie ist - getestet wird genau der
 * Code, der ausgerollt wird.
 *
 * Jeder RPC-Name, den ein Test vorbereitet oder eine Function ruft, wird gegen
 * die Funktionen in packages/core/src/database.types.ts geprüft. So fällt ein
 * vergessener alter Name auf, auch wenn Test und Function denselben Fehler
 * teilen.
 *
 * Der Ordner beginnt mit einem Unterstrich, damit "supabase functions deploy"
 * ihn nicht für eine Function hält.
 */

export const URL_ = "http://supabase.test";
/** Die neuen Schlüssel, wie Supabase sie in SUPABASE_PUBLISHABLE_KEYS und SUPABASE_SECRET_KEYS setzt. */
export const ANON = "sb_publishable_test";
export const DIENST = "sb_secret_test";
/** Die alten. In der Cloud stehen sie bis zur Abschaltung daneben; benutzen darf sie keine Function mehr. */
export const ANON_ALT = "anon-schluessel";
export const DIENST_ALT = "dienst-schluessel";
/** Umgebung eines Stacks, der die neuen Schlüssel noch nicht setzt. */
export const NUR_ALTE_SCHLUESSEL = { SUPABASE_PUBLISHABLE_KEYS: "", SUPABASE_SECRET_KEYS: "" };
/** Das Token eines angemeldeten Mitglieds, wie es das Web mitschickt. */
export const NUTZER = "Bearer nutzer-token";

/** Eine mitgeschriebene Anfrage, schon ausgelesen. */
export interface Aufruf {
  methode: string;
  /** Der Rechner, etwa api.push.apple.com. */
  host: string;
  pfad: string;
  suche: URLSearchParams;
  /** Wer gefragt hat: der apikey-Kopf. */
  schluessel: string | null;
  authorization: string | null;
  kopf: Headers;
  koerper: unknown;
}

/**
 * Die Functions, die ohne die Prüfung der RPC-Namen laufen. Seit Paket 4 des
 * Umbaus leer: Jede Function ruft nur noch RPCs aus database.types.ts.
 */
export const OHNE_NAMENSPRUEFUNG: ReadonlySet<string> = new Set();

const TYPEN = new URL("../../../packages/core/src/database.types.ts", import.meta.url);

/** Die Funktionen im Schema public, wie database.types.ts sie nennt. */
export function rpcNamen(quelle: string = Deno.readTextFileSync(TYPEN)): Set<string> {
  const zeilen = quelle.split("\n");
  const schema = zeilen.indexOf("  public: {");
  const start = zeilen.indexOf("    Functions: {", schema);
  const namen = new Set<string>();
  if (schema < 0 || start < 0) return namen;
  for (let i = start + 1; i < zeilen.length; i++) {
    const zeile = zeilen[i]!;
    if (/^ {4}\S/.test(zeile)) break;
    const treffer = /^ {6}([a-z0-9_]+): \{/.exec(zeile);
    if (treffer) namen.add(treffer[1]!);
  }
  return namen;
}

let bekannt: Set<string> | null = null;

/** Wirft, wenn es die RPC in database.types.ts nicht gibt. */
export function pruefeRpc(name: string): void {
  bekannt ??= rpcNamen();
  if (!bekannt.has(name)) {
    throw new Error(`RPC ${name} gibt es nicht in database.types.ts (alter Name?)`);
  }
}

const RPC_PFAD = /^\/rest\/v1\/rpc\/([^/]+)$/;

type Antwort = Response | { status?: number; json: unknown };
type Route = {
  methode: string;
  pfad: string | RegExp;
  antwort: (a: Aufruf) => Antwort | Promise<Antwort>;
};

export class Router {
  aufrufe: Aufruf[] = [];
  private routen: Route[] = [];
  /** RPC-Namen gegen database.types.ts prüfen; ladeFunction stellt es für OHNE_NAMENSPRUEFUNG ab. */
  rpcPruefen = true;
  /** Vorbereitete RPCs, geprüft beim Laden der Function. */
  readonly rpcs: string[] = [];
  /**
   * RPCs, die die Function gerufen hat und die es nicht gibt. supabase-js
   * fängt den Fehler aus fetch ab und macht daraus { error }; wertet die
   * Function das nicht aus, bliebe er still. Der Handler aus ladeFunction
   * wirft deshalb nach dem Aufruf, wenn hier etwas steht.
   */
  readonly unbekannt: string[] = [];

  /** Spätere Routen gehen vor: ein Test überschreibt so die Vorgaben. */
  route(methode: string, pfad: string | RegExp, antwort: Route["antwort"]): this {
    this.routen.unshift({ methode, pfad, antwort });
    return this;
  }

  /** Eine RPC unter /rest/v1/rpc/<name>. */
  rpc(name: string, antwort: Route["antwort"]): this {
    this.rpcs.push(name);
    return this.route("POST", `/rest/v1/rpc/${name}`, antwort);
  }

  /** Alle Aufrufe auf einen Pfad (ohne Suchteil). */
  an(pfad: string | RegExp, methode?: string): Aufruf[] {
    return this.aufrufe.filter(
      (a) => passt(pfad, a.pfad) && (!methode || a.methode === methode),
    );
  }

  /** Der Ersatz für globalThis.fetch. */
  fetch = async (eingabe: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const req = new Request(eingabe, init);
    const url = new URL(req.url);
    const text = await req.text();
    let koerper: unknown = null;
    try {
      koerper = text ? JSON.parse(text) : null;
    } catch {
      koerper = text;
    }
    const aufruf: Aufruf = {
      methode: req.method,
      host: url.host,
      pfad: url.pathname,
      suche: url.searchParams,
      schluessel: req.headers.get("apikey"),
      authorization: req.headers.get("Authorization"),
      kopf: req.headers,
      koerper,
    };
    this.aufrufe.push(aufruf);

    const rpc = RPC_PFAD.exec(url.pathname);
    if (rpc && this.rpcPruefen) {
      const name = decodeURIComponent(rpc[1]!);
      try {
        pruefeRpc(name);
      } catch (e) {
        this.unbekannt.push(name);
        throw e;
      }
    }

    const route = this.routen.find((r) => r.methode === req.method && passt(r.pfad, url.pathname));
    if (!route) {
      return json({ message: `Keine Route für ${req.method} ${url.pathname}` }, 599);
    }
    const a = await route.antwort(aufruf);
    return a instanceof Response ? a : json(a.json, a.status ?? 200);
  };
}

function passt(muster: string | RegExp, pfad: string): boolean {
  return typeof muster === "string" ? muster === pfad : muster.test(pfad);
}

export function json(wert: unknown, status = 200): Response {
  return new Response(JSON.stringify(wert), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/** Ein Fehler, wie PostgREST ihn schickt. */
export function pgFehler(message: string, code = "P0001", status = 400): Antwort {
  return { status, json: { message, code, details: null, hint: null } };
}

/** Ein Fehler, wie Auth (GoTrue) ihn schickt. */
export function authFehler(msg: string, status = 422, error_code = "unexpected_failure"): Antwort {
  return { status, json: { code: status, error_code, msg } };
}

/** Ein Benutzer aus auth.users, so weit die Functions ihn lesen. */
export function benutzer(id: string, felder: Record<string, unknown> = {}) {
  return {
    id,
    aud: "authenticated",
    role: "authenticated",
    email: `${id}@tcm.test`,
    app_metadata: {},
    user_metadata: {},
    created_at: "2026-01-01T00:00:00Z",
    ...felder,
  };
}

type Handler = (req: Request) => Response | Promise<Response>;

let geladen = 0;

/**
 * Lädt die Function frisch und gibt ihren Handler.
 *
 * Die Umgebung wird vorher gesetzt, weil die Functions sie beim Laden in
 * Konstanten lesen. Jeder Aufruf lädt das Modul neu (Suchteil im Pfad), damit
 * eine andere Umgebung auch wirklich greift.
 */
export async function ladeFunction(
  modul: URL,
  router: Router,
  umgebung: Record<string, string> = {},
): Promise<Handler> {
  const env = {
    SUPABASE_URL: URL_,
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: ANON }),
    SUPABASE_SECRET_KEYS: JSON.stringify({ default: DIENST }),
    SUPABASE_ANON_KEY: ANON_ALT,
    SUPABASE_SERVICE_ROLE_KEY: DIENST_ALT,
    SITE_URL: "https://tcm.test",
    ...umgebung,
  };
  const vorher = [
    "BREVO_API_KEY",
    "MAIL_FROM",
    "MAILPIT_URL",
    "PUSH_AKTIV",
    "APNS_KEY_ID",
    "APNS_TEAM_ID",
    "APNS_PRIVATE_KEY",
    "APNS_BUNDLE_ID",
    "APNS_UMGEBUNG",
    "FCM_SERVICE_ACCOUNT",
  ];
  for (const name of vorher) Deno.env.delete(name);
  for (const [k, v] of Object.entries(env)) Deno.env.set(k, v);

  // Der Name der Function ist der Ordner, in dem index.ts liegt.
  const name = modul.pathname.split("/").at(-2) ?? "";
  router.rpcPruefen = !OHNE_NAMENSPRUEFUNG.has(name);
  if (router.rpcPruefen) router.rpcs.forEach(pruefeRpc);

  globalThis.fetch = router.fetch;

  let handler: Handler | null = null;
  const deno = Deno as unknown as { serve: unknown };
  const serve = deno.serve;
  deno.serve = (h: Handler) => {
    handler = h;
    return { finished: Promise.resolve(), shutdown: () => Promise.resolve() };
  };
  try {
    await import(`${modul.href}?laden=${++geladen}`);
  } finally {
    deno.serve = serve;
  }
  if (!handler) throw new Error("Die Function hat Deno.serve nicht aufgerufen.");
  const fertig: Handler = handler;
  return async (req) => {
    const res = await fertig(req);
    if (router.unbekannt.length > 0) {
      throw new Error(`Die Function rief RPCs, die es nicht gibt: ${router.unbekannt.join(", ")}`);
    }
    return res;
  };
}

/** Eine POST-Anfrage an die Function. */
export function anfrage(
  koerper: unknown,
  { token = NUTZER, apikey = null, methode = "POST" }: {
    token?: string | null;
    apikey?: string | null;
    methode?: string;
  } = {},
): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (token) headers.set("Authorization", token);
  if (apikey) headers.set("apikey", apikey);
  return new Request("http://function.test/", {
    method: methode,
    headers,
    body: methode === "GET" ? undefined : typeof koerper === "string" ? koerper : JSON.stringify(koerper),
  });
}

/** Status und JSON-Körper einer Antwort. */
export async function lies(res: Response): Promise<{ status: number; koerper: Record<string, unknown> }> {
  return { status: res.status, koerper: await res.json() };
}
