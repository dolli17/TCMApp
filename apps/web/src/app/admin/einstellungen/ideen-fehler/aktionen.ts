"use server";

import { revalidatePath } from "next/cache";
import type { Ergebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Eine Idee oder einen Fehler entfernen (TCM-101). Nur mit vollen Rechten;
 * das prüft rueckmeldung_entfernen selbst. Der Eintrag verschwindet aus
 * beiden Listen und steht im Protokoll.
 */
export async function rueckmeldungEntfernen(id: string): Promise<Ergebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("rueckmeldung_entfernen", { p_id: id });
  if (status !== 204) return absage(error);
  revalidatePath("/admin/einstellungen/ideen-fehler");
  revalidatePath("/konto/ideen");
  return { ok: true, meldung: "Entfernt." };
}
