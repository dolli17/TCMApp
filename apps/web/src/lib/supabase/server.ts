/**
 * Supabase auf dem Server.
 *
 * Nutzt next/headers und darf deshalb nur aus Server-Komponenten, Route
 * Handlern und Server Actions importiert werden - nie aus einer Datei mit
 * "use client".
 *
 * Auch hier ausschliesslich der oeffentliche Schluessel: was ein Benutzer
 * sehen darf, entscheidet RLS, nicht die Server-Komponente.
 *
 * Fuer wen gehandelt wird (Kopf x-tcm-person), steht in lib/person.ts. Der
 * Client hier sendet den Kopf nie: fuer die Verwaltung, die Theke, die
 * Anmeldung und alles, was die eigene Person betrifft.
 */

import { cache } from "react";
import { createServerClient } from "@supabase/ssr";
import type { User } from "@supabase/supabase-js";
import { ichLesen, type Database, type Ich } from "@tcm/core";
import { cookies } from "next/headers";

/**
 * kopfzeilen gehen mit jeder Anfrage an Supabase. Gebraucht für
 * x-forwarded-for beim Mitgliedsantrag (die Datenbank liest die Herkunft aus
 * dem Kopf, S6) und für x-tcm-person (lib/person.ts).
 */
export async function createServerSupabase(kopfzeilen?: Record<string, string>) {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  if (!url || !key) {
    throw new Error(
      "NEXT_PUBLIC_SUPABASE_URL und NEXT_PUBLIC_SUPABASE_ANON_KEY fehlen. " +
        ".env aus .env.example anlegen.",
    );
  }

  const store = await cookies();

  return createServerClient<Database>(url, key, {
    global: kopfzeilen && Object.keys(kopfzeilen).length > 0 ? { headers: kopfzeilen } : undefined,
    cookies: {
      getAll: () => store.getAll(),
      setAll: (list) => {
        try {
          for (const { name, value, options } of list) {
            store.set(name, value, options);
          }
        } catch {
          // In Server-Komponenten ist Schreiben nicht erlaubt. Die Middleware
          // erneuert die Sitzung, deshalb ist das hier folgenlos.
        }
      },
    },
  });
}

/**
 * Angemeldetes Konto und die Antwort von ich(). null ohne Sitzung.
 *
 * Je Anfrage einmal (React cache): Layout, Seite und Aktionen fragen dasselbe.
 * ich() laeuft ohne den Kopf x-tcm-person; es beschreibt das Konto und nennt
 * die Personen, fuer die es handeln kann. Scheitert der Aufruf, gilt
 * ichLesen(null): kein Zugang, keine Rechte.
 *
 * Rechte in der Oberflaeche: ich.volle_rechte (Vorstand, App Admin),
 * hatPlatzRechte(ich.rollen) (dazu der Platzwart), ich.theke (Thekengeraet),
 * ich.mitglied (buchen, Getraenke). Massgeblich bleibt die Datenbank.
 */
export const ichHolen = cache(async (): Promise<{ user: User; ich: Ich } | null> => {
  const supabase = await createServerSupabase();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;

  const { data, error } = await supabase.rpc("ich");
  if (error) console.error("ich() fehlgeschlagen:", error.message);
  return { user, ich: ichLesen(error ? null : data) };
});
