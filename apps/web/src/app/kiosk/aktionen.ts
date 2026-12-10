"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Für das Thekengerät: bucht auf eine Person aus dem Verzeichnis
 * (entnahme_buchen_fuer). Die Theke handelt ohne eigene Person und ohne den
 * Kopf x-tcm-person; ob das Gerät buchen darf, prüft die Datenbank.
 */
export async function kioskBuchen(personId: string, getraenkId: string, menge: number) {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("entnahme_buchen_fuer", {
    p_person: personId,
    p_getraenk: getraenkId,
    p_menge: menge,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/kiosk");
  return { ok: true, meldung: "Gebucht." };
}
