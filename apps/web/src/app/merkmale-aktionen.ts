"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/**
 * Merkmale setzen und entfernen im Konto und im Onboarding
 * (merkmal_setzen). Was die Person selbst darf, sagt die Datenbank
 * (selbst_aenderbar, Einwilligungen nicht als Kind).
 * Die Verwaltung hat eigene Aktionen (merkmal_setzen_verwaltung) und reicht
 * sie an MerkmaleKarte.
 */

function neuLaden() {
  revalidatePath("/konto");
  revalidatePath("/konto/einwilligungen");
}

export async function merkmalSetzen(code: string, option?: string, textwert?: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmal_setzen", {
    p_code: code,
    p_option: option || undefined,
    p_textwert: textwert || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden();
  return { ok: true, meldung: "Gespeichert." };
}

export async function merkmalEntfernen(code: string, option?: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmal_entfernen", { p_code: code, p_option: option || undefined });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden();
  return { ok: true, meldung: "Entfernt." };
}
