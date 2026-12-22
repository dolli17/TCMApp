"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Für das Thekengerät: bucht auf eine Person aus dem Verzeichnis
 * (entnahme_buchen_fuer). Die Theke hat keine eigene Person; ob das Gerät
 * buchen darf, prüft die Datenbank.
 */
export async function kioskBuchen(personId: string, getraenkId: string, menge: number) {
  const supabase = await createServerSupabase();

  const { error, status } = await supabase.rpc("entnahme_buchen_fuer", {
    p_person: personId,
    p_getraenk: getraenkId,
    p_menge: menge,
  });

  // Ohne verlässliche Antwort ist unklar, ob die Entnahme schon verbucht wurde.
  if (error && (status === 0 || status >= 500)) return null;
  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/kiosk");
  return { ok: true, meldung: "Gebucht." };
}
