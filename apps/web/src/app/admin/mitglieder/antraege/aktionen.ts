"use server";

import { revalidatePath } from "next/cache";
import { einladenNachAnnahme, translateDbError } from "@tcm/core";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AntragsErgebnis {
  ok: boolean;
  meldung: string;
  /** Bei Annahme die Id der aufgenommenen Person, damit die Oberfläche dorthin führt. */
  personId?: string;
}

function neuLaden() {
  revalidatePath("/admin/mitglieder/antraege");
  revalidatePath("/admin/mitglieder");
}

/**
 * Die Person eines Antrags aufnehmen (antragsperson_annehmen).
 *
 * Die Datenbank legt Person (oder nimmt die gewählte bestehende),
 * Mitgliedschaft, Beitragsart und Einwilligungen in einer Transaktion an.
 * Hat die Person eine E-Mail-Adresse und noch keinen Zugang (einladen), lädt
 * der Anmeldedienst sie danach ein – das ist ein eigener Schritt: Scheitert
 * die Einladung, bleibt die Aufnahme bestehen, und die Meldung sagt es.
 * Einladen lässt sich dann in der Akte.
 *
 * „Später festlegen“ heißt: keine Beitragsart (beitragsart_id: null), nicht
 * der Wunsch aus dem Antrag.
 */
export async function antragspersonAnnehmen(formData: FormData): Promise<AntragsErgebnis> {
  const id = String(formData.get("antragsperson") ?? "");
  const nummer = String(formData.get("nummer") ?? "").trim();
  const beginn = String(formData.get("beginn") ?? "").trim();
  const beitragsart = String(formData.get("beitragsart") ?? "").trim();
  const person = String(formData.get("person") ?? "").trim();

  const angaben: Record<string, string | null> = { beitragsart_id: beitragsart || null };
  if (nummer) angaben.nummer = nummer;
  if (beginn) angaben.beginn = beginn;
  if (person) angaben.person_id = person;

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("antragsperson_annehmen", { p_id: id, p_angaben: angaben });
  if (error) return { ok: false, meldung: translateDbError(error) };

  const zeile = data?.[0];
  const teile = [zeile?.nummer ? `Aufgenommen mit Nummer ${zeile.nummer}.` : "Aufgenommen."];
  const einladen = einladenNachAnnahme(data);
  if (einladen) {
    const e = await anmeldedienst({ aktion: "einladen", personIds: [einladen] });
    teile.push(e.ok ? e.meldung : `Die Einladung ist nicht raus: ${e.meldung}`);
  } else if (zeile) {
    // Etwa ein Kind ohne eigene Adresse oder eine bestehende Person ohne
    // Adresse: Den Zugang richtet die Verwaltung später in der Akte ein.
    teile.push("Keine Einladung: Die Person hat keine eigene E-Mail-Adresse oder schon einen Zugang.");
  }

  // Bewusst ohne neuLaden(): sonst verschwindet die Meldung mit der Nummer,
  // bevor sie gelesen ist. Die Liste frischt die Komponente auf, wenn der
  // Vorstand weitergeht.
  return { ok: true, meldung: teile.join(" "), personId: zeile?.person_id };
}

export async function antragspersonAblehnen(id: string, hinweis: string): Promise<AntragsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("antragsperson_ablehnen", {
    p_id: id,
    p_hinweis: hinweis.trim() || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden();
  return { ok: true, meldung: "Abgelehnt. Eine Absage schreibt der Vorstand persönlich." };
}

export async function antragAlsSpam(id: string): Promise<AntragsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("antrag_als_spam", { p_antrag_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden();
  return { ok: true, meldung: "Als Spam gekennzeichnet." };
}

