"use server";

import { revalidatePath } from "next/cache";
import { einladenNachAnnahme } from "@tcm/core";
import type { Ergebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AntragsErgebnis extends Ergebnis {
  /** Bei Annahme die Id der aufgenommenen Person, damit die Oberfläche dorthin führt. */
  personId?: string;
  /** Ein Nein zu den Angaben: Es lässt sich am Formular beheben. Sonst ist der Antrag womöglich schon entschieden. */
  zurEingabe?: boolean;
}

/** Woran es lag, sagt der Code nicht: „bereits bearbeitet“ und „zu alt“ haben denselben. Ist der Antrag noch offen, sind es die Angaben. */
async function nein(error: Parameters<typeof absage>[0], id: string): Promise<AntragsErgebnis> {
  const supabase = await createServerSupabase();
  const { data } = await supabase.from("antragspersonen").select("id, mitgliedsantraege!inner(spam_am)")
    .eq("id", id).eq("stand", "neu").is("mitgliedsantraege.spam_am", null).maybeSingle();
  return { ...absage(error), zurEingabe: !!data };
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
  const zeile = data?.[0];
  if (error || !zeile?.nummer) return nein(error, id);

  const teile = [`Aufgenommen mit Nummer ${zeile.nummer}.`];
  const einladen = einladenNachAnnahme(data);
  let sofort = false;
  if (einladen) {
    const e = await anmeldedienst({ aktion: "einladen", personIds: [einladen] });
    // Ohne Ergebnis je Person hat der Dienst nicht selbst geantwortet: Die Mail kann trotzdem unterwegs sein.
    teile.push(e.ok ? e.meldung : e.ergebnisse ? `Die Einladung hat nicht geklappt: ${e.meldung}`
      : "Ob die Einladung raus ist, steht nicht fest: Sieh in der Akte unter „Zugang“ nach.");
    // Anders als angekündigt: gescheitert, eine Testadresse, oder zur Adresse gab es schon einen Zugang.
    sofort = !e.meldung.startsWith("Einladung an ");
  } else {
    // Etwa ein Kind ohne eigene Adresse oder eine bestehende Person ohne
    // Adresse: Den Zugang richtet die Verwaltung später in der Akte ein.
    teile.push("Keine Einladung: Die Person hat keine eigene E-Mail-Adresse oder schon einen Zugang.");
  }

  // Bewusst ohne neuLaden(): sonst verschwindet die Meldung mit der Nummer,
  // bevor sie gelesen ist. Die Liste frischt die Komponente auf, wenn der
  // Vorstand weitergeht.
  return { ok: true, meldung: teile.join(" "), personId: zeile.person_id, sofort };
}

export async function antragspersonAblehnen(id: string, hinweis: string): Promise<AntragsErgebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("antragsperson_ablehnen", {
    p_id: id,
    p_hinweis: hinweis.trim() || undefined,
  });
  if (status !== 204) return nein(error, id); // mehr sagt die Datenbank zum Erfolg nicht

  neuLaden();
  return { ok: true, meldung: "Abgelehnt. Eine Absage schreibt der Vorstand persönlich.", mehr: true };
}

export async function antragAlsSpam(id: string): Promise<AntragsErgebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("antrag_als_spam", { p_antrag_id: id });
  if (status !== 204) return absage(error);

  neuLaden();
  return { ok: true, meldung: "Als Spam gekennzeichnet." };
}

