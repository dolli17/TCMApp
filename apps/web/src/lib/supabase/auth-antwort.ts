/**
 * Was von Auth kommt und was nur von etwas davor (Gateway, WLAN-Anmeldung)
 *
 * auth-js liest aus jeder Antwort mit 200 einen Erfolg, auch aus `null`, und
 * verliert bei einer HTML-Seite den Status. Auth selbst antwortet immer mit
 * einem JSON-Objekt. Alles andere wird hier zu 503: Für auth-js und
 * ohneAuthAntwort (@tcm/core) heißt das, es kam keine Antwort. Nur "zu viele
 * Versuche" (429) bleibt, was es ist, auch wenn ein Gateway es sagt.
 */
export async function nurVonAuth(antwort: Response): Promise<Response> {
  if (antwort.status === 204) return antwort;
  const inhalt: unknown = await antwort.clone().json().catch(() => null);
  if (typeof inhalt === "object" && inhalt !== null) return antwort;
  if (antwort.status === 429) return new Response('{"code":"over_request_rate_limit"}', { status: 429 });
  return new Response(null, { status: 503 });
}

/** `fetch` für den Supabase-Client im Browser. */
export async function authFetch(ziel: RequestInfo | URL, init?: RequestInit): Promise<Response> {
  const antwort = await fetch(ziel, init);
  const adresse = ziel instanceof Request ? ziel.url : String(ziel);
  return adresse.includes("/auth/v1/") ? nurVonAuth(antwort) : antwort;
}
