import { cache } from "react";
import type { createServerSupabase } from "./supabase/server";

type Supabase = Awaited<ReturnType<typeof createServerSupabase>>;

/** Eine Beitragsart zur Auswahl beim Anlegen, Aufnehmen und Zuordnen. */
export interface Beitragsart {
  id: string;
  name: string;
  code: string;
  /** Der Preis, der in diesem Jahr gilt. Ohne hinterlegten Preis null. */
  preis_cent: number | null;
  /** Der Preis im Jahr darauf. */
  folgepreis_cent: number | null;
}

/** Das laufende Jahr in Berlin. */
export function berlinJahr(): number {
  return Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin", year: "numeric" }).format(new Date()));
}

/** beitragsarten_uebersicht eines Jahres, je Seite einmal: Mehrere Auswahlen einer Seite teilen sich den Aufruf. */
const uebersicht = cache(async (supabase: Supabase, jahr: number) => supabase.rpc("beitragsarten_uebersicht", { p_jahr: jahr }));

/**
 * Die Beitragsarten, die eine Person beim Anlegen oder Aufnehmen bekommen
 * kann (beitragsarten_uebersicht des Jahres).
 *
 * Ohne stillgelegte, ohne das Schlüsselpfand (eine Kaution, kommt mit dem
 * Schlüssel) und ohne Arten für Paare: die ordnet erst eine
 * Beitragsgemeinschaft zu, nicht die einzelne Mitgliedschaft. Welcher Preis
 * gilt, rechnet die Datenbank (preis_cent).
 */
export async function ladeBeitragsarten(
  supabase: Supabase,
  jahr: number = berlinJahr(),
  /** false: alle Arten des Jahres, auch Paar-Arten und das Pfand (für Namen in Listen). "paar": nur aktive Arten für Paare. */
  nurZuordenbar: boolean | "paar" = true,
): Promise<Beitragsart[]> {
  const { data, error } = await uebersicht(supabase, jahr);
  if (error) {
    console.error("beitragsarten_uebersicht:", error.message);
    return [];
  }

  return (data ?? [])
    .filter((a) => !nurZuordenbar
      || (a.aktiv && a.code !== "schluesselpfand" && a.gemeinschaft === (nurZuordenbar === "paar" ? "paar" : "keine")))
    .sort((a, b) => a.reihenfolge - b.reihenfolge)
    .map((a) => ({
      id: a.id,
      name: a.name,
      code: a.code,
      // Die Spalte ist leer, wenn für das Jahr kein Preis gilt.
      preis_cent: (a.preis_cent as number | null) ?? null,
      folgepreis_cent: (a.naechster_preis_ab_jahr === jahr + 1 ? a.naechster_preis_cent : (a.preis_cent as number | null)) ?? null,
    }));
}
