"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Eine Idee oder einen Fehler entfernen (TCM-101). Nur mit vollen Rechten;
 * das prüft rueckmeldung_entfernen selbst. Der Eintrag verschwindet aus
 * beiden Listen und steht im Protokoll.
 */
export async function rueckmeldungEntfernen(id: string): Promise<{ ok: boolean; meldung: string }> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rueckmeldung_entfernen", { p_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };
  revalidatePath("/admin/einstellungen/ideen-fehler");
  revalidatePath("/konto/ideen");
  return { ok: true, meldung: "Entfernt." };
}
