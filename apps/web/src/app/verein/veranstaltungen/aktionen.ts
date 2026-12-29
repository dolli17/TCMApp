"use server";

import { revalidatePath } from "next/cache";
import { uuidSchema, type MitgliedEvent } from "@tcm/core";
import type { Ergebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Nur die angezeigte Veranstaltung neu abfragen, beim Zurückkehren und nach einem Fehler. Ist sie gerade nicht zu lesen,
 * wirft es, und die Seite bleibt: Sonst ersetzte der Ladefehler das Formular samt den Eingaben.
 */
export async function wartelisteAktualisieren(id: string) {
  const supabase = await createServerSupabase();
  const { data } = await supabase.rpc("veranstaltungen_fuer_mich").eq("id", id).maybeSingle();
  if (!data) throw new Error("Die Veranstaltung ließ sich nicht laden.");
  revalidatePath(`/verein/veranstaltungen/${uuidSchema.parse(id)}`);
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
 * Anmelden. Die Regeln (Anmeldeschluss, Plätze, Warteliste, was ein Kind
 * selbst darf) prüft veranstaltung_anmelden.
 *
 * `erwartet` ist der Stand, den der Knopf angekündigt hat. Wird es ein anderer, steht das sofort da (wie in den Apps).
 */
export async function anmelden(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string, erwartet: MitgliedEvent["mein_stand"],
): Promise<Ergebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("veranstaltung_anmelden", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  if (error || !data) return absage(error);
  frisch(veranstaltungId);
  const sofort = data !== erwartet;
  return {
    ok: true,
    sofort,
    meldung: data === "wartend"
      ? `${sofort ? `Für ${begleitpersonen > 0 ? "euch alle" : "dich"} war kein Platz mehr frei. ` : ""}Du stehst auf der Warteliste.`
      : `${sofort ? "Es war doch noch Platz: " : ""}Du bist angemeldet.`,
  };
}

/** `erwartet` ist der Stand von vorher: Wer dabei nachrückt, erfährt es sofort. */
export async function anmeldungAendern(
  veranstaltungId: string, begleitpersonen: number, bemerkung: string, erwartet: MitgliedEvent["mein_stand"],
): Promise<Ergebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("anmeldung_aendern", {
    p_veranstaltung: veranstaltungId,
    p_begleitpersonen: begleitpersonen,
    p_bemerkung: bemerkung,
  });
  if (error || !data) return absage(error);
  frisch(veranstaltungId);
  const sofort = data !== erwartet;
  return {
    ok: true,
    sofort,
    meldung: data === "wartend"
      ? "Geändert – du stehst weiter auf der Warteliste."
      : sofort ? "Geändert – du bist jetzt angemeldet." : "Deine Anmeldung ist geändert.",
  };
}

export async function abmelden(veranstaltungId: string): Promise<Ergebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("veranstaltung_abmelden", { p_veranstaltung: veranstaltungId });
  if (error || status > 299) return absage(error); // sonst sagt sie zum Erfolg nichts
  frisch(veranstaltungId);
  return { ok: true, meldung: "Du bist abgemeldet." };
}
