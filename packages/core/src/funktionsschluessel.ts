/**
 * Die Supabase-Schlüssel aus der Umgebung einer Edge Function.
 *
 * Supabase stellt um: Statt der alten JWT-Schlüssel anon und service_role
 * (SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY) gibt es sb_publishable_… und
 * sb_secret_…. Die neuen stehen als JSON-Wörterbuch Name -> Schlüssel in
 * SUPABASE_PUBLISHABLE_KEYS und SUPABASE_SECRET_KEYS; der erste heißt immer
 * default. Gibt es sie, gelten sie. Die alten bleiben der Rückfall für einen
 * Stack, der die neuen noch nicht setzt.
 *
 * Hier und nicht neben den Functions, damit es testbar ist. Neben jeder
 * Function liegt ein Symlink hierher. Keine Importe: die Functions laufen in
 * Deno.
 */

export interface Funktionsschluessel {
  /** Für Clients mit dem Token des Aufrufers, es gelten die Policies. */
  oeffentlich: string;
  /** Der Dienstschlüssel. Darf die Serverseite nie verlassen. */
  geheim: string;
}

/**
 * Der Schlüssel default aus dem Wörterbuch. Fehlt er, weil er beim Wechseln
 * gelöscht wurde, der erste andere: Jeder geheime Schlüssel darf dasselbe.
 */
function ausWoerterbuch(roh: string | undefined): string {
  if (!roh) return "";
  let woerterbuch: unknown;
  try {
    woerterbuch = JSON.parse(roh);
  } catch {
    return "";
  }
  if (typeof woerterbuch !== "object" || woerterbuch === null || Array.isArray(woerterbuch)) return "";
  const o = woerterbuch as Record<string, unknown>;
  const gefunden = [o.default, ...Object.values(o)].find((s) => typeof s === "string" && s !== "");
  return (gefunden as string | undefined) ?? "";
}

export function funktionsschluessel(lesen: (name: string) => string | undefined): Funktionsschluessel {
  return {
    oeffentlich: ausWoerterbuch(lesen("SUPABASE_PUBLISHABLE_KEYS")) || (lesen("SUPABASE_ANON_KEY") ?? ""),
    geheim: ausWoerterbuch(lesen("SUPABASE_SECRET_KEYS")) || (lesen("SUPABASE_SERVICE_ROLE_KEY") ?? ""),
  };
}
