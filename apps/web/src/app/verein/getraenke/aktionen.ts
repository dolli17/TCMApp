"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { NICHT_ERLAUBT, supabaseFuer } from "@/lib/person";

/**
 * Bucht ein Getränk (entnahme_buchen): für sich selbst, oder mit fuer für ein
 * vertretenes Kind (Kopf x-tcm-person, „Für“ oben auf der Seite).
 */
export async function getraenkBuchen(getraenkId: string, menge: number, fuer?: string | null) {
  const supabase = await supabaseFuer(fuer);
  if (!supabase) return { ok: false, meldung: NICHT_ERLAUBT };

  const { data, error } = await supabase.rpc("entnahme_buchen", {
    p_getraenk: getraenkId,
    p_menge: menge,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/verein/getraenke");
  // Die Id der Entnahme: „Rückgängig“ im Toast nimmt genau sie zurück.
  return { ok: true, meldung: "Gebucht.", id: data };
}

/** Nimmt eine Entnahme zurück, solange stornierbar_bis es erlaubt (die Datenbank prüft). */
export async function getraenkStornieren(entnahmeId: string, fuer?: string | null) {
  const supabase = await supabaseFuer(fuer);
  if (!supabase) return { ok: false, meldung: NICHT_ERLAUBT };

  const { error } = await supabase.rpc("entnahme_stornieren", {
    p_id: entnahmeId,
    p_grund: "Fehlbuchung",
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/verein/getraenke");
  return { ok: true, meldung: "Zurückgenommen." };
}
