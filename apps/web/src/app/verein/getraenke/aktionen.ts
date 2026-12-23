"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { entnahmeAbgelehnt } from "@/lib/verein";

/** Nach einer verlorenen Antwort nur lesen, die Buchung nie wiederholen. */
export async function getraenkeAktualisieren() {
  revalidatePath("/verein/getraenke");
}

/** Bucht ein Getränk (entnahme_buchen). */
export async function getraenkBuchen(getraenkId: string, menge: number) {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("entnahme_buchen", {
    p_getraenk: getraenkId,
    p_menge: menge,
  });

  if (error && !entnahmeAbgelehnt(error.code)) return null;
  if (error) return { ok: false, meldung: translateDbError(error) };
  if (!data) return null;

  revalidatePath("/verein/getraenke");
  // Die Id der Entnahme: „Rückgängig“ im Toast nimmt genau sie zurück.
  return { ok: true, meldung: "Gebucht.", id: data };
}

/** Nimmt eine Entnahme zurück, solange stornierbar_bis es erlaubt (die Datenbank prüft). */
export async function getraenkStornieren(entnahmeId: string) {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("entnahme_stornieren", {
    p_id: entnahmeId,
    p_grund: "Fehlbuchung",
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/verein/getraenke");
  return { ok: true, meldung: "Zurückgenommen." };
}
