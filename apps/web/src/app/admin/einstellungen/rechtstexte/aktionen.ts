"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, type RechtstextKreis } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/** Die Texte stehen auch auf den öffentlichen Seiten. */
function frisch() {
  for (const pfad of ["/admin/einstellungen/rechtstexte", "/satzung", "/beitragsordnung", "/datenschutz"]) {
    revalidatePath(pfad);
  }
}

/** Eine neue Fassung, die sofort gilt (rechtstext_anlegen). Die bisherige bleibt als frühere stehen. */
export async function rechtstextAnlegen(daten: {
  code: string; titel: string; text: string; giltFuer: RechtstextKreis;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rechtstext_anlegen", {
    p_code: daten.code, p_titel: daten.titel, p_text_md: daten.text, p_gilt_fuer: daten.giltFuer,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch();
  return { ok: true, meldung: "Die neue Fassung gilt jetzt." };
}

/**
 * Die geltende Fassung berichtigen; nur solange ihr niemand zugestimmt hat
 * (rechtstext_aendern). `fassung` galt beim Öffnen: Hat inzwischen jemand
 * anderes geändert, lehnt die Datenbank ab.
 */
export async function rechtstextAendern(id: string, fassung: number, titel: string, text: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rechtstext_aendern", {
    p_id: id, p_titel: titel, p_text_md: text, p_fassung: fassung,
  });
  // Sonst nur nach „inzwischen geändert“: Bei einer Störung lüde auch die Seite nicht, und ihre Fehlerseite nähme den Text mit.
  if (!error || error.code === "23514") frisch();
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "Text gespeichert." };
}
