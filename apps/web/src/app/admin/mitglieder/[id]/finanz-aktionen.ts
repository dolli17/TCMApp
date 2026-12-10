"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import type { AktionsErgebnis } from "./aktionen";

/**
 * Mandate und Beitragsarten in der Akte.
 *
 * Eigene Datei, weil das ein eigener Zuständigkeitsbereich ist: hier arbeitet
 * der Kassenwart. Die IBAN geht nur durch mandatErfassen; eine
 * Bankverbindung entsteht nur mit einem Mandat (mandat_erfassen), und ein
 * neues Mandat legt die alte Bankverbindung still.
 */

function neuLaden(id: string) {
  revalidatePath(`/admin/mitglieder/${id}`);
  revalidatePath("/admin/finanzen");
}

/** Ein Mandat auf Papier erfassen: IBAN, Kontoinhaber, Tag der Unterschrift. */
export async function mandatErfassen(formData: FormData): Promise<AktionsErgebnis> {
  const id = String(formData.get("person") ?? "");
  const iban = String(formData.get("iban") ?? "").trim();
  const inhaber = String(formData.get("inhaber") ?? "").trim();
  const erteiltAm = String(formData.get("erteilt_am") ?? "").trim();

  if (!iban) return { ok: false, meldung: "Bitte eine IBAN eingeben." };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mandat_erfassen", {
    p_person: id,
    p_iban: iban,
    p_inhaber: inhaber,
    p_erteilt_am: erteiltAm,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Mandat erfasst." };
}

export async function mandatWiderrufen(id: string, mandatId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mandat_widerrufen", { p_id: mandatId });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Mandat widerrufen." };
}

/**
 * Eine Beitragsart zuordnen (beitragsart_zuordnen). Ohne „Korrektur“ gilt ein
 * Wechsel zum 1. Januar des nächsten Jahres oder ab dem gewählten Tag; mit
 * Korrektur ersetzt die Art die heute gültige von deren Beginn an. Was
 * erlaubt ist, entscheidet die Datenbank.
 */
export async function beitragsartZuordnen(formData: FormData): Promise<AktionsErgebnis> {
  const id = String(formData.get("person") ?? "");
  const mitgliedschaft = String(formData.get("mitgliedschaft") ?? "");
  const beitragsart = String(formData.get("beitragsart") ?? "");
  const ab = String(formData.get("ab") ?? "").trim();
  const hinweis = String(formData.get("hinweis") ?? "").trim();
  const korrektur = formData.get("korrektur") === "on";

  if (!beitragsart) return { ok: false, meldung: "Bitte eine Beitragsart wählen." };

  const angaben: Record<string, string | boolean> = {};
  if (korrektur) angaben.korrektur = true;
  else if (ab) angaben.ab = ab;
  if (hinweis) angaben.hinweis = hinweis;

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("beitragsart_zuordnen", {
    p_mitgliedschaft_id: mitgliedschaft,
    p_beitragsart_id: beitragsart,
    p_angaben: angaben,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Beitragsart zugeordnet." };
}

/** Eine künftige Zuordnung entfernen (beitragszuordnung_entfernen); laufende und vergangene bleiben. */
export async function beitragszuordnungEntfernen(id: string, zuordnungId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("beitragszuordnung_entfernen", { p_id: zuordnungId });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Zuordnung entfernt." };
}

