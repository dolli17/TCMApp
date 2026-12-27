import { ohneAuthAntwort } from "@tcm/core";

/**
 * Was von Auth kommt und was nur von etwas davor (Gateway, WLAN-Anmeldung)
 *
 * auth-js liest aus jeder Antwort mit 200 einen Erfolg, auch aus `null`, und
 * verliert bei einer HTML-Seite den Status. Auth selbst antwortet immer mit
 * einem JSON-Objekt. Alles andere wird hier zu 503: Für auth-js und
 * ohneAuthAntwort (@tcm/core) heißt das, es kam keine Antwort. Nur "zu viele
 * Versuche" (429) bleibt, was es ist, auch wenn ein Gateway es sagt, und 408
 * gilt wie in den Apps als "Keine Verbindung".
 */
async function nurVonAuth(antwort: Response): Promise<Response> {
  const { status } = antwort;
  if (status === 204) return antwort;
  if (status === 408) throw new TypeError("Zeitüberschreitung (408)");
  // Ohne den Text zu lesen: Bei einer Störung endet er vielleicht nie, und auch auth-js wartet dort nicht auf ihn.
  if (status >= 500) return !ohneAuthAntwort({ status }) && antwort.headers.get("Content-Type")?.includes("json") ? antwort : keine();
  const inhalt: unknown = await antwort.clone().json().catch(() => null);
  if (typeof inhalt === "object" && inhalt !== null) return antwort;
  return status === 429 ? new Response('{"code":"over_request_rate_limit"}', { status }) : keine();
}

const keine = () => new Response(null, { status: 503 });

/**
 * Bei Erfolg enthält /user das Konto, dem das Zugangstoken der Anfrage gehört.
 * auth-js übernähme sonst auch `{}` oder ein fremdes Konto als angemeldete
 * Person in die Sitzung. Es nimmt `user`, wenn es das gibt, sonst die ganze Antwort.
 */
async function nurMeinKonto(antwort: Response, headers?: HeadersInit): Promise<Response> {
  if (!antwort.ok) return antwort;
  const inhalt = await antwort.clone().json() as { id?: unknown; user?: { id?: unknown } };
  const id = (inhalt.user ?? inhalt).id;
  return id && id === kontoAus(new Headers(headers).get("Authorization")) ? antwort : keine();
}

/** `sub` aus „Bearer …“. Die Prüfung der Unterschrift ist Sache von Auth. */
function kontoAus(zugang: string | null): unknown {
  try {
    return JSON.parse(atob(zugang!.split(".")[1]!.replace(/-/g, "+").replace(/_/g, "/"))).sub;
  } catch {
    return null;
  }
}

/** `fetch` für den Supabase-Client im Browser. Beim Abmelden liest auth-js keinen Text, dort bleibt alles, wie es ist. */
export async function authFetch(ziel: RequestInfo | URL, init?: RequestInit): Promise<Response> {
  const antwort = await fetch(ziel, init);
  const pfad = /\/auth\/v1\/([^?]*)/.exec(ziel instanceof Request ? ziel.url : String(ziel))?.[1];
  if (pfad === undefined || pfad === "logout") return antwort;
  const geprueft = await nurVonAuth(antwort);
  return pfad === "user" ? nurMeinKonto(geprueft, init?.headers) : geprueft;
}
