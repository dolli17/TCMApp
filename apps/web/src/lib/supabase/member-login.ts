/**
 * Aufruf des Anmeldedienstes, der Edge Function `member-login`.
 *
 * Nur sie hat den Dienstschlüssel, mit dem sich Konten in `auth.users`
 * einladen, Passwörter zurücksetzen und Adressen ändern lassen. Der Vertrag
 * (Aktionen, Felder, Antwort, feste Sätze) steht in
 * packages/core/src/anmeldedienst.ts; hier nur der typisierte Aufruf mit dem
 * Token der Sitzung.
 *
 * Was der Dienst nicht mehr tut, rufen die Bereiche direkt als RPC: Personen
 * anlegen (person_anlegen), Anträge annehmen (antragsperson_annehmen), sperren
 * (person_sperren), Konten löschen (konto_loeschen, konto_loeschen_verwaltung).
 * Danach, wo nötig, anmeldedienst({ aktion: "einladen", … }).
 *
 * Wie server.ts nur für Server Actions und Server-Komponenten. Und bewusst
 * keine "use server"-Datei: dort würde jeder Export zu einer öffentlich
 * aufrufbaren Server Action, auch dieser rohe Durchgriff auf die Function.
 */

import {
  ALLGEMEINER_FEHLER_TEXT,
  ANMELDEDIENST_TEXT,
  VERBINDUNGSFEHLER_TEXT,
  translateDbError,
  type AnmeldedienstAnfrage,
  type AnmeldedienstAntwort,
} from "@tcm/core";
import { createServerSupabase } from "./server";

/**
 * Danach gilt der Dienst als nicht erreichbar. Eine Einladung braucht mit
 * Kaltstart und Mailversand wenige Sekunden; ohne Grenze wartet fetch fünf
 * Minuten. Der Dienst läuft weiter, geschehen sein kann es also trotzdem.
 */
const ZEITLIMIT_MS = 30_000;

/** Die Basisadresse der Edge Functions, auch für den Mitgliedsantrag. */
export function funktionsAdresse(): string | null {
  const direkt = process.env.SUPABASE_FUNCTIONS_URL;
  if (direkt) return direkt.replace(/\/$/, "");

  // Ohne eigene Angabe die übliche Ableitung aus der Projekt-URL.
  const basis = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!basis) return null;
  return `${basis.replace(/\/$/, "")}/functions/v1`;
}

function istObjekt(wert: unknown): wert is Record<string, unknown> {
  return typeof wert === "object" && wert !== null && !Array.isArray(wert);
}

/**
 * Den Anmeldedienst aufrufen. Wirft nie. Kein revalidatePath hier – das
 * entscheidet der Aufrufer.
 *
 * Trägt die Antwort einen `code`, kam der Fehler aus einer RPC, die mit dem
 * Token des Aufrufers lief; die Meldung geht dann durch translateDbError wie
 * bei einem direkten Aufruf. Die festen Sätze der Function sind schon für
 * Menschen geschrieben und gehen unverändert durch. Ist die Function nicht
 * erreichbar oder antwortet nicht rechtzeitig, gilt VERBINDUNGSFEHLER_TEXT.
 */
export async function anmeldedienst(anfrage: AnmeldedienstAnfrage): Promise<AnmeldedienstAntwort> {
  const adresse = funktionsAdresse();
  if (!adresse) {
    console.error("anmeldedienst: SUPABASE_FUNCTIONS_URL und NEXT_PUBLIC_SUPABASE_URL fehlen.");
    return { ok: false, meldung: VERBINDUNGSFEHLER_TEXT };
  }

  const supabase = await createServerSupabase();
  const {
    data: { session },
  } = await supabase.auth.getSession();
  if (!session) return { ok: false, meldung: ANMELDEDIENST_TEXT.nichtAngemeldet };

  let antwort: Response;
  try {
    antwort = await fetch(`${adresse}/member-login`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${session.access_token}`,
        // Ohne apikey weist das Gateway die Anfrage ab, bevor die Funktion
        // überhaupt läuft.
        apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
      },
      body: JSON.stringify(anfrage),
      cache: "no-store",
      signal: AbortSignal.timeout(ZEITLIMIT_MS),
    });
  } catch (fehler) {
    console.error("member-login nicht erreichbar:", fehler);
    return { ok: false, meldung: VERBINDUNGSFEHLER_TEXT };
  }

  let roh: unknown;
  try {
    roh = await antwort.json();
  } catch {
    console.error(`member-login: keine JSON-Antwort (${antwort.status}).`);
    return { ok: false, meldung: VERBINDUNGSFEHLER_TEXT };
  }
  if (!istObjekt(roh)) return { ok: false, meldung: VERBINDUNGSFEHLER_TEXT };

  const ergebnis = roh as Partial<AnmeldedienstAntwort>;
  const ok = ergebnis.ok === true;
  const meldung = typeof ergebnis.meldung === "string" ? ergebnis.meldung : "";
  const code = typeof ergebnis.code === "string" ? ergebnis.code : undefined;

  return {
    ...ergebnis,
    ok,
    meldung: !ok && code !== undefined
      ? translateDbError({ message: meldung, code, details: ergebnis.details ?? null })
      : meldung || (ok ? ANMELDEDIENST_TEXT.standGeliefert : ALLGEMEINER_FEHLER_TEXT),
  };
}
