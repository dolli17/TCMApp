import { mandatErteilenFehlerText } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface MandatEingabe {
  iban: string;
  inhaber: string;
  zustimmung: boolean;
}

/**
 * Das SEPA-Mandat erteilen (mandat_erteilen), im Onboarding wie im Konto;
 * null, wenn es geklappt hat, sonst der Fehlertext. Läuft ohne Kopf: Es gilt
 * immer für das angemeldete Konto. Ein bisheriges Mandat widerruft die
 * Datenbank dabei. Fehlen die Gläubigerdaten des Vereins, sehen Mitglieder den
 * Satz der Apps statt dem der Datenbank (Teil 23, Z-h).
 */
export async function mandatErteilenRpc(d: MandatEingabe): Promise<string | null> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mandat_erteilen", {
    p_iban: d.iban,
    p_inhaber: d.inhaber.trim(),
    p_zustimmung: d.zustimmung,
  });
  return error ? mandatErteilenFehlerText(error) : null;
}
