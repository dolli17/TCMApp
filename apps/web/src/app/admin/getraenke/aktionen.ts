"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, type Database } from "@tcm/core";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
  /** Die Meldung sagt mehr als „hat geklappt“ und bleibt deshalb stehen, statt nur einer Kapsel im Knopf. */
  mehr?: boolean;
}

/**
 * In getraenke und getraenkepreise schreibt kein Client. Alles Schreibende
 * läuft über SECURITY-DEFINER-RPCs, genau wie bei den Plätzen.
 */

/**
 * Nach jeder Änderung drei Seiten auffrischen.
 *
 * /verein/getraenke und /kiosk sind kein Beiwerk: eine Preisänderung muss an der
 * Theke sofort ankommen, sonst bucht das nächste Mitglied noch zum alten
 * Preis - und wundert sich später über die Abrechnung.
 */
function frisch() {
  revalidatePath("/admin/getraenke");
  revalidatePath("/verein/getraenke");
  revalidatePath("/kiosk");
}

export async function getraenkSpeichern(daten: {
  id: string | null;
  name: string;
  beschreibung: string;
  art: Database["public"]["Enums"]["getraenkekategorie"];
  preisCents: number | null;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("getraenk_speichern", {
    // Beim Anlegen gibt es noch keine Id; die Funktion nimmt null als
    // "neu anlegen", der erzeugte Typ kennt aber nur string.
    p_id: daten.id as string,
    p_name: daten.name,
    p_beschreibung: daten.beschreibung,
    p_kategorie: daten.art,
    p_preis_cent: daten.preisCents ?? undefined,
  });

  if (error || !data) return absage(error);

  frisch();
  return { ok: true, meldung: daten.id ? "Getränk gespeichert." : "Getränk angelegt." };
}

export async function preisSetzen(daten: {
  itemId: string;
  preisCents: number;
  gueltigAb: string | null;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("getraenkepreis_setzen", {
    p_getraenk: daten.itemId,
    p_preis_cent: daten.preisCents,
    p_gueltig_ab: daten.gueltigAb ?? undefined,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  // Die RPC gibt zurück, wie viele nicht abgerechnete Entnahmen den alten
  // Preis behalten. Das ist die Frage, die sich der Vorstand beim Ändern
  // stellt - deshalb steht die Antwort in der Meldung und nicht im Kleingedruckten.
  const alt = typeof data === "number" ? data : 0;
  const geplant = daten.gueltigAb && daten.gueltigAb > heuteInBerlin();

  if (geplant) {
    return {
      ok: true,
      meldung: `Der neue Preis gilt ab dem ${new Intl.DateTimeFormat("de-DE").format(
        new Date(daten.gueltigAb!),
      )}. Bis dahin bleibt alles beim Alten.`,
      mehr: true,
    };
  }

  return {
    ok: true,
    meldung:
      alt > 0
        ? `Preis geändert. ${alt} ${alt === 1 ? "Buchung" : "Buchungen"} aus diesem Monat ${
            alt === 1 ? "behält" : "behalten"
          } den alten Preis.`
        : "Preis geändert.",
    mehr: alt > 0,
  };
}

export async function geplantenPreisEntfernen(
  itemId: string,
  gueltigAb: string,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("getraenkepreis_entfernen", {
    p_getraenk: itemId,
    p_gueltig_ab: gueltigAb,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Der geplante Preis ist zurückgenommen." };
}

export async function getraenkUmschalten(
  id: string,
  aktiv: boolean,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("getraenk_aktiv_setzen", {
    p_id: id,
    p_aktiv: aktiv,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  const offen = typeof data === "number" ? data : 0;
  if (!aktiv && offen > 0) {
    return {
      ok: true,
      meldung: `Getränk stillgelegt. ${offen} ${
        offen === 1 ? "Buchung wird" : "Buchungen werden"
      } aus diesem Monat noch abgerechnet.`,
    };
  }
  return { ok: true, meldung: aktiv ? "Getränk ist wieder in der Karte." : "Getränk stillgelegt." };
}

export async function getraenkeSortieren(ids: string[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("getraenke_sortieren", { p_ids: ids });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Reihenfolge gespeichert." };
}

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}
