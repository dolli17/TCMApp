"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { NICHT_ERLAUBT, supabaseFuer } from "@/lib/person";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/** Eine Anmeldung ändert Belegung und später die Gebühr: Konto und Start mit. */
function frisch(id: string) {
  revalidatePath("/verein/veranstaltungen");
  revalidatePath(`/verein/veranstaltungen/${id}`);
  revalidatePath("/verein/arbeitsdienst");
  revalidatePath("/konto");
  revalidatePath("/");
}

/**
 * Anmelden: für sich selbst, oder mit fuer für ein vertretenes Kind (Kopf
 * x-tcm-person, „Für“ oben auf der Seite; keine Mehrfachanmeldung). Die
 * Regeln (Anmeldeschluss, Plätze, Warteliste, was ein Kind selbst darf)
 * prüft veranstaltung_anmelden.
 */
export async function anmelden(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string, fuer?: string | null,
): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuer(fuer);
  if (!supabase) return { ok: false, meldung: NICHT_ERLAUBT };
  const { data, error } = await supabase.rpc("veranstaltung_anmelden", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return {
    ok: true,
    meldung: data === "wartend"
      ? fuer ? "Ausgebucht – auf der Warteliste." : "Ausgebucht – du stehst auf der Warteliste."
      : fuer ? "Angemeldet." : "Du bist angemeldet.",
  };
}

export async function anmeldungAendern(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string, fuer?: string | null,
): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuer(fuer);
  if (!supabase) return { ok: false, meldung: NICHT_ERLAUBT };
  const { data, error } = await supabase.rpc("anmeldung_aendern", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return {
    ok: true,
    meldung: data === "wartend"
      ? fuer ? "Geändert – weiter auf der Warteliste." : "Geändert – du stehst weiter auf der Warteliste."
      : fuer ? "Die Anmeldung ist geändert." : "Deine Anmeldung ist geändert.",
  };
}

export async function abmelden(veranstaltungId: string, fuer?: string | null): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuer(fuer);
  if (!supabase) return { ok: false, meldung: NICHT_ERLAUBT };
  const { error } = await supabase.rpc("veranstaltung_abmelden", { p_veranstaltung: veranstaltungId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return { ok: true, meldung: fuer ? "Abgemeldet." : "Du bist abgemeldet." };
}
