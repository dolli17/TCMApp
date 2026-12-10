"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";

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
 * Anmelden für die handelnde Person (Kopf x-tcm-person). Die Regeln
 * (Anmeldeschluss, Plätze, Warteliste, was ein Kind selbst darf) prüft
 * veranstaltung_anmelden.
 */
export async function anmelden(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string,
): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("veranstaltung_anmelden", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  await handelnAbgelehntBehandeln(error);
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return {
    ok: true,
    meldung: data === "wartend"
      ? "Ausgebucht – du stehst auf der Warteliste."
      : "Du bist angemeldet.",
  };
}

export async function anmeldungAendern(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string,
): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("anmeldung_aendern", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  await handelnAbgelehntBehandeln(error);
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return {
    ok: true,
    meldung: data === "wartend"
      ? "Geändert – du stehst weiter auf der Warteliste."
      : "Deine Anmeldung ist geändert.",
  };
}

export async function abmelden(veranstaltungId: string): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("veranstaltung_abmelden", { p_veranstaltung: veranstaltungId });
  await handelnAbgelehntBehandeln(error);
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return { ok: true, meldung: "Du bist abgemeldet." };
}
