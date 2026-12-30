/**
 * Stand der Anmeldung für die Verwaltung (O24).
 *
 * Ob jemand den Link je geöffnet hat und wann die Einladung rausging, steht
 * nur in auth.users und personen. Das liest die RPC anmeldungen_stand (volle
 * Rechte); den Stand der Einladung rechnet der Kern (einladungsStatus).
 *
 * Nur für Server-Komponenten.
 */

import { einladungsStatus, type AnmeldungStand, type EinladungsStatus } from "@tcm/core";
import type { createServerSupabase } from "./supabase/server";

/**
 * Der Stand der Anmeldung je Person. Ohne Kennungen alle offenen Einladungen:
 * Personen mit Zugang, deren Onboarding offen ist. null, wenn die Abfrage
 * scheitert.
 */
export async function ladeAnmeldungStand(
  supabase: Awaited<ReturnType<typeof createServerSupabase>>,
  personIds?: string[],
): Promise<Map<string, AnmeldungStand> | null> {
  const { data, error } = await supabase.rpc("anmeldungen_stand", { p_personen: personIds });
  if (error) {
    console.error("anmeldungen_stand:", error.message);
    return null;
  }
  return new Map(data.map(({ person_id, ...stand }) => [person_id, stand]));
}

/** Wo die Einladung einer Person mit offenem Onboarding steht. Ist der Stand nicht bekannt, bleibt der sichere Teil: offen. */
export function einladungVon(stand: AnmeldungStand | null): EinladungsStatus | null {
  return einladungsStatus({
    onboardingAbgeschlossen: false,
    angemeldetAm: stand?.letzte_anmeldung ?? null,
    gesendetAm: stand?.eingeladen_am ?? null,
  });
}
