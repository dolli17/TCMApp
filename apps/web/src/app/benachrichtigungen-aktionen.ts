"use server";

import { translateDbError, type Benachrichtigung } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

/**
 * Die eigenen Benachrichtigungen holen.
 *
 * Bewusst als Server Action und nicht beim Rendern des Layouts: die Glocke
 * steht auf jeder Seite, und ein zusaetzlicher Datenbankaufruf je Seitenaufruf
 * kostet mehr, als er einbringt. Der Zaehler kommt beim Anmelden einmal mit,
 * die Liste erst beim Oeffnen.
 *
 * Ohne den Kopf x-tcm-person: Nachrichten gehoeren dem angemeldeten Konto,
 * auch die zu einem vertretenen Kind (betrifft_vorname steht dann im Titel),
 * wie meine_ungelesenen im Layout.
 */
export async function ladeBenachrichtigungen(): Promise<
  { daten: Benachrichtigung[]; fehler: string }
> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("meine_benachrichtigungen", { p_limit: 30 });
  // Nicht still als leere Liste ausgeben - sonst sieht ein Fehler aus wie
  // "Es liegt nichts vor".
  if (error) return { daten: [], fehler: translateDbError(error) };
  return { daten: data ?? [], fehler: "" };
}

export async function alsGelesenMarkieren(): Promise<{ ok: boolean; meldung: string }> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("benachrichtigungen_gelesen", {});
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "" };
}
