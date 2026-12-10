"use server";

import { revalidatePath } from "next/cache";
import { personAkteLesen, translateDbError } from "@tcm/core";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AnlegeErgebnis {
  ok: boolean;
  meldung: string;
  /** Bei Erfolg die Id der neuen Person, damit die Oberfläche dorthin führen kann. */
  id?: string;
}

/** Die Felder des Formulars, wie person_anlegen sie annimmt (private.person_eingabe). */
const PERSON_FELDER = ["vorname", "nachname", "geschlecht", "geburtsdatum", "email", "mobil", "strasse", "plz", "ort"] as const;

/**
 * Neues Mitglied anlegen.
 *
 * Erst die Person mit ihrer Mitgliedschaft (person_anlegen, eine
 * Transaktion), dann die Beitragsart (beitragsart_zuordnen) und zuletzt der
 * Zugang: Mit E-Mail-Adresse lädt der Anmeldedienst ein. Scheitert ein
 * späterer Schritt, bleibt die Person bestehen; die Meldung sagt, was noch
 * fehlt, und die Akte zeigt es.
 */
export async function mitgliedAnlegen(formData: FormData): Promise<AnlegeErgebnis> {
  const text = (name: string): string | undefined => {
    const wert = String(formData.get(name) ?? "").trim();
    return wert.length > 0 ? wert : undefined;
  };

  const daten: Record<string, string> = {};
  for (const feld of PERSON_FELDER) {
    const wert = text(feld);
    if (wert !== undefined) daten[feld] = wert;
  }
  const mitgliedschaft: Record<string, string> = {};
  const nummer = text("nummer");
  const beginn = text("beginn");
  if (nummer) mitgliedschaft.nummer = nummer;
  if (beginn) mitgliedschaft.beginn = beginn;
  const beitragsart = text("beitragsart");

  const supabase = await createServerSupabase();
  const { data: id, error } = await supabase.rpc("person_anlegen", {
    p_daten: daten,
    p_mitgliedschaft: mitgliedschaft,
  });
  if (error || !id) return { ok: false, meldung: translateDbError(error) };

  const name = `${daten.vorname ?? ""} ${daten.nachname ?? ""}`.trim();
  const teile = [`${name} ist angelegt.`];

  if (beitragsart) {
    const { data: akte } = await supabase.rpc("person_akte", { p_person_id: id });
    const ms = personAkteLesen(akte).mitgliedschaften[0];
    const { error: zFehler } = ms
      ? await supabase.rpc("beitragsart_zuordnen", { p_mitgliedschaft_id: ms.id, p_beitragsart_id: beitragsart })
      : { error: null };
    if (!ms || zFehler) {
      teile.push(`Die Beitragsart ist nicht zugeordnet: ${ms ? translateDbError(zFehler) : "Die Mitgliedschaft fehlt."}`);
    }
  }

  if (daten.email) {
    const e = await anmeldedienst({ aktion: "einladen", personIds: [id] });
    teile.push(e.ergebnisse?.[0]?.meldung ?? e.meldung);
  }

  revalidatePath("/admin/mitglieder");
  return { ok: true, meldung: teile.join(" "), id };
}
