import type { EinstellungZeile } from "@tcm/core";
import type { createServerSupabase } from "@/lib/supabase/server";

/** Die Spalten von einstellungen, die Anzeige und Vorprüfung im Kern brauchen (EinstellungZeile). */
export const EINSTELLUNG_SPALTEN = "schluessel, wert, art, bezeichnung, beschreibung, nur_verwaltung, minimum, maximum";

type Client = Awaited<ReturnType<typeof createServerSupabase>>;

/**
 * Zeilen der Tabelle einstellungen, nach Schlüssel sortiert. Es gibt keine
 * RPC, die Einstellungen liest; die Verwaltung darf die Tabelle lesen (RLS).
 * Mit `praefixe` nur die Schlüssel, die so beginnen ("buchung" für buchung.*).
 */
export async function einstellungenLaden(
  supabase: Client,
  praefixe?: readonly string[],
) {
  let abfrage = supabase.from("einstellungen").select(EINSTELLUNG_SPALTEN).order("schluessel");
  if (praefixe && praefixe.length > 0) {
    abfrage = abfrage.or(praefixe.map((p) => `schluessel.like.${p}.%`).join(","));
  }
  const { data, error } = await abfrage;
  const zeilen: EinstellungZeile[] = data ?? [];
  return { zeilen, error };
}
