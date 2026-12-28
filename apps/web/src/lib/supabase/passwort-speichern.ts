import { AuthSessionMissingError, createClient as neuerClient, type AuthError, type Session } from "@supabase/supabase-js";
import { authFetch, kontoAus } from "./auth-antwort";
import { createClient } from "./client";

/**
 * Speichert ein neues Passwort, aber nur für `konto`. Die Anmeldung steckt in Cookies, die sich alle Tabs teilen,
 * und `updateUser` liest sie erst beim Senden. Deshalb geht genau die Sitzung hinaus, die hier geprüft wurde.
 * `gesendet`: Nur dann kann das Passwort trotz Fehler schon gelten.
 */
export async function passwortSpeichern(passwort: string, konto?: string): Promise<{ error: AuthError | null; gesendet: boolean }> {
  // Je Versuch ein eigener Client: auth-js merkt sich eine gescheiterte Erneuerung 60 Sekunden lang.
  const { auth } = createClient({ linkSelbstEinloesen: true });
  try {
    let { data: { session }, error } = await auth.getSession();
    // Vielleicht hat ein anderer Tab die Sitzung inzwischen ersetzt. Ist es noch dieselbe, fragt auth-js nicht noch einmal nach.
    if (error) ({ data: { session }, error } = await auth.getSession());
    if (error) return { error, gesendet: false };
    // Das Konto aus dem Zugangstoken, denn danach richtet sich Auth.
    if (!session || !konto || kontoAus(session.access_token) !== konto) return { error: new AuthSessionMissingError(), gesendet: false };
    return { error: await senden(session, passwort), gesendet: true };
  } finally {
    void auth.dispose();
  }
}

/**
 * Mit genau dieser Sitzung, ohne die Cookies zu lesen oder zu ändern. Ohne Ablaufzeit erneuert auth-js sie hier auch
 * nicht: Von der neuen erführe der Browser nichts, und seine alte gälte nicht mehr.
 */
async function senden(session: Session, passwort: string) {
  const ablage = JSON.stringify({ ...session, expires_at: 0 });
  const { auth } = neuerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    global: { fetch: authFetch },
    auth: {
      storage: { getItem: () => ablage, setItem() {}, removeItem() {} },
      storageKey: "passwort", // sonst hörten die anderen Tabs mit
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  });
  const { error } = await auth.updateUser({ password: passwort });
  void auth.dispose();
  return error;
}
