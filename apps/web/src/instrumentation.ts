/**
 * Next ruft das einmal beim Start auf. Node schließt ungenutzte Verbindungen
 * sonst nach 4 s, und die nächste Seite baut alle zu Supabase neu auf. Gilt
 * für jedes `fetch` des Servers, auch in der Middleware.
 *
 * 60 s liegen unter der Frist der Gegenseite (lokales Gateway 75 s, Supabase
 * länger). Schließt sie zuerst, kann eine Buchung auf eine tote Leitung treffen.
 *
 * Node gibt den Verteiler hinter `fetch` nur über dieses Symbol heraus. Seine
 * eigene Klasse passt immer zur Node-Version, ein Paket `undici` nicht.
 */
export function register() {
  if (process.env.NEXT_RUNTIME !== "nodejs") return;
  const ort = globalThis as unknown as Record<symbol, { constructor: new (optionen: { keepAliveTimeout: number }) => never } | undefined>;
  const symbol = Symbol.for("undici.globalDispatcher.1");
  const bisher = ort[symbol];
  if (bisher) ort[symbol] = new bisher.constructor({ keepAliveTimeout: 60_000 });
  else console.warn("Verbindungen zu Supabase bleiben nur 4 s offen: Node hat keinen globalen Dispatcher.");
}
