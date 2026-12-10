"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";

/** Bucht ein Getränk für die handelnde Person (entnahme_buchen, Kopf x-tcm-person). */
export async function getraenkBuchen(getraenkId: string, menge: number) {
  const supabase = await supabaseFuerPerson();

  const { data, error } = await supabase.rpc("entnahme_buchen", {
    p_getraenk: getraenkId,
    p_menge: menge,
  });
  await handelnAbgelehntBehandeln(error);

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/verein/getraenke");
  // Die Id der Entnahme: „Rückgängig“ im Toast nimmt genau sie zurück.
  return { ok: true, meldung: "Gebucht.", id: data };
}

/** Nimmt eine eigene Entnahme zurück, solange stornierbar_bis es erlaubt (die Datenbank prüft). */
export async function getraenkStornieren(entnahmeId: string) {
  const supabase = await supabaseFuerPerson();

  const { error } = await supabase.rpc("entnahme_stornieren", {
    p_id: entnahmeId,
    p_grund: "Fehlbuchung",
  });
  await handelnAbgelehntBehandeln(error);

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/verein/getraenke");
  return { ok: true, meldung: "Zurückgenommen." };
}
