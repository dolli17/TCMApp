/**
 * Supabase auf dem Server.
 *
 * Nutzt next/headers und darf deshalb nur aus Server-Komponenten, Route
 * Handlern und Server Actions importiert werden - nie aus einer Datei mit
 * "use client".
 *
 * Auch hier ausschliesslich der oeffentliche Schluessel: was ein Benutzer
 * sehen darf, entscheidet RLS, nicht die Server-Komponente.
 */

import { cache } from "react";
import { createServerClient } from "@supabase/ssr";
import { ichLesen, type Database, type Ich } from "@tcm/core";
import { cookies, headers } from "next/headers";
import { KONTO_KOPF, kontoLesen } from "@/lib/konto-kopf";

export async function createServerSupabase() {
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
 * Beim Laden einer Seite hat die Middleware beides schon geprueft und reicht es
 * im Kopf weiter (lib/konto-kopf.ts); gefragt wird nur, was dort fehlt.
 * Scheitert der Aufruf, gilt ichLesen(null): kein Zugang, keine Rechte.
 *
 * Rechte in der Oberflaeche: ich.volle_rechte (Vorstand, App Admin),
 * hatPlatzRechte(ich.rollen) (dazu der Platzwart), ich.theke (Thekengeraet),
 * ich.mitglied (buchen, Getraenke). Massgeblich bleibt die Datenbank.
 */
export const ichHolen = cache(async (): Promise<{ user: { id: string }; ich: Ich } | null> => {
  const geprueft = kontoLesen((await headers()).get(KONTO_KOPF));
  if (geprueft?.ich) return { user: { id: geprueft.id }, ich: geprueft.ich };

  const supabase = await createServerSupabase();
  const id = geprueft?.id ?? (await supabase.auth.getUser()).data.user?.id;
  if (!id) return null;

  const { data, error } = await supabase.rpc("ich");
  if (error) console.error("ich() fehlgeschlagen:", error.message);
  return { user: { id }, ich: ichLesen(error ? null : data) };
});
