"use server";

import { revalidatePath } from "next/cache";
import { rueckmeldungSchema, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import paket from "../../../../../../package.json";

/**
 * Ideen & Fehler (TCM-101). Es handelt immer die angemeldete Person: Der
 * Kopf x-tcm-person wirkt bei diesen RPCs nicht, deshalb der Client ohne
 * Kopf. Die Regeln (Grenzen, 5 je Tag, wer darf) prüft die Datenbank; ihre
 * Sätze gehen unverändert an die Oberfläche.
 */

export interface RueckmeldungErgebnis {
  ok: boolean;
  meldung: string;
}

/** Version des Webs aus der Root-package.json, wie sie der Release hochzählt. */
const VERSION = typeof paket.version === "string" ? paket.version.slice(0, 30) : undefined;

/** „Idee vorschlagen“ bzw. „Fehler melden“ aus dem Blatt. */
export async function rueckmeldungAnlegen(fd: FormData): Promise<RueckmeldungErgebnis> {
  const geprueft = rueckmeldungSchema.safeParse({
    art: fd.get("art"),
    titel: String(fd.get("titel") ?? ""),
    beschreibung: String(fd.get("beschreibung") ?? ""),
  });
  if (!geprueft.success) {
    return { ok: false, meldung: geprueft.error.issues[0]?.message ?? "Bitte prüfe deine Eingaben." };
  }
  const { art, titel, beschreibung } = geprueft.data;

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rueckmeldung_anlegen", {
    p_art: art,
    p_titel: titel,
    p_beschreibung: beschreibung ?? undefined,
    p_plattform: "web",
    p_version: VERSION,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  if (art === "idee") revalidatePath("/konto/ideen");
  return {
    ok: true,
    meldung: art === "idee" ? "Danke, deine Idee steht jetzt in der Liste." : "Danke, dein Fehler ist beim Vorstand angekommen.",
  };
}

/** Die eigene Stimme setzen oder zurücknehmen; liefert die neue Zahl. */
export async function stimmeSetzen(
  id: string,
  dafuer: boolean,
): Promise<{ ok: true; stimmen: number } | { ok: false; meldung: string }> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("idee_stimme_setzen", { p_id: id, p_dafuer: dafuer });
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, stimmen: data };
}
