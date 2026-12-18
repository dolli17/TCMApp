"use server";

import { revalidatePath } from "next/cache";
import {
  KONTO_LOESCHEN_TEXT,
  KUENDIGUNG_TEXT,
  PROFIL_FELDER,
  kontoLoeschenPruefen,
  kuendigungPruefen,
  meinProfilLesen,
  memberProfileSchema,
  profilAenderung,
  tennisEingabePruefen,
  translateDbError,
  type MeinProfil,
  type ProfilFeld,
} from "@tcm/core";
import { mandatErteilenRpc, type MandatEingabe } from "@/lib/mandat-erteilen";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/**
 * Die Aktionen des Kontos. Was ein Kind selbst darf, entscheidet die
 * Datenbank (Einstellung minderjaehrige.erlaubt); ihren Satz zeigt das
 * Formular.
 */

function neuLaden(...pfade: string[]) {
  revalidatePath("/konto");
  for (const p of pfade) revalidatePath(p);
}

/**
 * Das eigene SEPA-Mandat hinzufügen oder wechseln (TCM-123). Hat bisher
 * jemand anderes gezahlt, endet das damit.
 */
export async function mandatSpeichern(d: MandatEingabe): Promise<AktionsErgebnis> {
  const fehler = await mandatErteilenRpc(d);
  if (fehler) return { ok: false, meldung: fehler };
  neuLaden("/konto/bank", "/konto/abrechnung");
  return { ok: true, meldung: "Das Mandat ist erteilt." };
}

/** Das eigene Profil, als Vergleich für profilAenderung. */
async function profilLaden(): Promise<{ profil: MeinProfil } | { fehler: string }> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("mein_profil");
  if (error) return { fehler: translateDbError(error) };
  return { profil: meinProfilLesen(data) };
}

/**
 * Felder des Profils speichern (person_aendern). Jedes Feld kommt als
 * `wert:<feld>` aus der Stammdatenkarte. Geprüft wird das ganze Profil mit
 * den neuen Werten (memberProfileSchema), geschickt werden nur die
 * geänderten (profilAenderung).
 */
async function profilSpeichern(formData: FormData, felder: readonly ProfilFeld[]): Promise<AktionsErgebnis> {
  const geladen = await profilLaden();
  if ("fehler" in geladen) return { ok: false, meldung: geladen.fehler };
  const bisher = geladen.profil;

  const eingabe: Partial<Record<ProfilFeld, string>> = {};
  for (const f of felder) eingabe[f] = String(formData.get(`wert:${f}`) ?? "");

  const alles = Object.fromEntries(PROFIL_FELDER.map((f) => [f, eingabe[f] ?? bisher[f] ?? ""]));
  const geprueft = memberProfileSchema.safeParse(alles);
  if (!geprueft.success) {
    return { ok: false, meldung: geprueft.error.issues[0]?.message ?? "Bitte die Eingaben prüfen." };
  }

  const aenderung = profilAenderung(eingabe, bisher);
  if (Object.keys(aenderung).length === 0) return { ok: false, meldung: "Nichts geändert." };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: aenderung });
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "Gespeichert." };
}

/** Meine Daten: Name, Titel, Rufnummern, Anschrift. */
export async function eigeneDatenSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const e = await profilSpeichern(formData, ["vorname", "nachname", "titel", "telefon", "mobil", "strasse", "plz", "ort"]);
  if (e.ok) neuLaden("/konto/daten", "/konto/profil");
  return e;
}

/**
 * Notfallkontakt. Name und Telefon gehören zusammen; das prüft
 * memberProfileSchema mit dem Satz der Datenbank (NOTFALL_PAAR_TEXT).
 */
export async function notfallkontaktSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const e = await profilSpeichern(formData, ["notfall_name", "notfall_telefon", "notfall_beziehung"]);
  if (e.ok) {
    neuLaden("/konto/notfall");
    return { ok: true, meldung: "Notfallkontakt gespeichert." };
  }
  return e;
}

/**
 * LK und nuLiga-ID nach dem Onboarding pflegen. Dieselbe Prüfung wie der
 * Onboarding-Schritt Tennis; es gehen immer beide Werte mit.
 */
export async function tennisAngabenSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const eingabe = tennisEingabePruefen({
    lk: String(formData.get("wert:lk") ?? ""),
    nuliga_id: String(formData.get("wert:nuliga_id") ?? ""),
  });
  if (!eingabe.ok) return { ok: false, meldung: eingabe.meldung };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: { ...eingabe.aenderung } });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden("/konto/tennis", "/konto/profil");
  return { ok: true, meldung: "Gespeichert." };
}

/**
 * Kündigung einreichen (kuendigen). Sie gilt zum 31.12.; der Vorstand
 * bestätigt sie in der Verwaltung, bis dahin lässt sie sich zurücknehmen.
 */
export async function kuendigungEinreichen(formData: FormData): Promise<AktionsErgebnis> {
  const eingabe = kuendigungPruefen(String(formData.get("grund") ?? ""));
  if (!eingabe.ok) return { ok: false, meldung: eingabe.meldung };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("kuendigen", eingabe.grund ? { p_grund: eingabe.grund } : {});
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden("/konto/loeschen");
  return { ok: true, meldung: KUENDIGUNG_TEXT.eingereicht };
}

/** Eine eingereichte, noch nicht bestätigte Kündigung zurücknehmen. */
export async function kuendigungZuruecknehmen(): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("kuendigung_zuruecknehmen");
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden("/konto/loeschen");
  return { ok: true, meldung: KUENDIGUNG_TEXT.zurueckgenommen };
}

/**
 * Konto löschen (konto_loeschen). Bestätigt wird mit dem Nachnamen; was
 * dagegen steht, meldet die Datenbank in fertigen Sätzen. Danach endet die
 * Sitzung.
 */
export async function kontoLoeschen(formData: FormData): Promise<AktionsErgebnis> {
  const geladen = await profilLaden();
  if ("fehler" in geladen) return { ok: false, meldung: geladen.fehler };

  const bestaetigung = String(formData.get("bestaetigung") ?? "");
  const vorpruefung = kontoLoeschenPruefen(bestaetigung, geladen.profil.nachname);
  if (!vorpruefung.ok) return { ok: false, meldung: vorpruefung.meldung };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("konto_loeschen", { p_bestaetigung: bestaetigung.trim() });
  if (error) return { ok: false, meldung: translateDbError(error) };

  await supabase.auth.signOut();
  return { ok: true, meldung: KONTO_LOESCHEN_TEXT.geloescht };
}
