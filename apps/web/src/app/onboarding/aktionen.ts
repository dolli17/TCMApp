"use server";

import { revalidatePath } from "next/cache";
import {
  NOTFALL_PAAR_TEXT,
  memberProfileSchema,
  tennisEingabePruefen,
  translateDbError,
  type PostgresLikeError,
  type ProfilFeld,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { mandatErteilenRpc, type MandatEingabe } from "@/lib/mandat-erteilen";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
  /** Nur mandatErteilen: das Mandat ist erteilt, der Abschluss scheiterte. */
  mandatErteilt?: boolean;
}

/**
 * Die Schritte des Onboardings, je eine Aktion.
 *
 * Geprüft wird in den RPCs (Pflichtfelder, IBAN, Gläubigerdaten); ihr Satz
 * geht durch translateDbError. Hier wird nur weitergereicht.
 */

function fertig(meldung = "Gespeichert."): AktionsErgebnis {
  revalidatePath("/onboarding");
  return { ok: true, meldung };
}

function fehlerOderNull(error: PostgresLikeError | null): AktionsErgebnis | null {
  return error ? { ok: false, meldung: translateDbError(error) } : null;
}

function leerAlsNull(wert: string | null | undefined): string | null {
  const t = (wert ?? "").trim();
  return t ? t : null;
}

/** Die Felder des Schritts „Deine Daten“, wie sie p_daten bekommt. */
export type StammdatenEingabe = Partial<Record<ProfilFeld, string>>;

/**
 * Stammdaten speichern und bestätigen (onboarding_stammdaten_speichern).
 * Auch unverändert geht der Aufruf raus: er setzt den Schritt erledigt.
 */
export async function stammdatenSpeichern(d: StammdatenEingabe): Promise<AktionsErgebnis> {
  const geprueft = memberProfileSchema.safeParse(d);
  if (!geprueft.success) {
    return { ok: false, meldung: geprueft.error.issues[0]?.message ?? "Bitte die Eingaben prüfen." };
  }
  const daten = Object.fromEntries(Object.entries(d).map(([k, v]) => [k, leerAlsNull(v)]));

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("onboarding_stammdaten_speichern", { p_daten: daten });
  return fehlerOderNull(error) ?? fertig();
}

/**
 * Zustimmen mit der Fassung, die auf der Seite stand. Gilt inzwischen eine
 * neue, lehnt die Datenbank ab, und die Seite lädt sie.
 */
export async function rechtstexteZustimmen(texte: { code: string; fassung: number }[]): Promise<AktionsErgebnis> {
  if (texte.length === 0) return fertig();
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rechtstexte_zustimmen", {
    p_codes: texte.map((t) => t.code), p_fassungen: texte.map((t) => t.fassung),
  });
  if (error) revalidatePath("/onboarding");
  return fehlerOderNull(error) ?? fertig();
}

/** Notfallkontakt (person_aendern). Name und Telefon beide oder keins, wie in der Datenbank. */
export async function notfallkontaktSpeichern(d: {
  notfall_name: string;
  notfall_telefon: string;
  notfall_beziehung: string;
}): Promise<AktionsErgebnis> {
  const aenderung = {
    notfall_name: leerAlsNull(d.notfall_name),
    notfall_telefon: leerAlsNull(d.notfall_telefon),
    notfall_beziehung: leerAlsNull(d.notfall_beziehung),
  };
  if (!aenderung.notfall_name !== !aenderung.notfall_telefon) return { ok: false, meldung: NOTFALL_PAAR_TEXT };

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: aenderung });
  return fehlerOderNull(error) ?? fertig();
}

/**
 * Das Konto freischalten (onboarding_abschliessen). Die Datenbank prüft alle
 * Pflichtschritte noch einmal; fehlt etwas, nennt die Meldung, was.
 */
export async function onboardingAbschliessen(): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("onboarding_abschliessen");
  const fehler = fehlerOderNull(error);
  if (fehler) return fehler;
  // Ab jetzt gilt der volle Rahmen mit Menü, auch auf den übrigen Seiten.
  revalidatePath("/", "layout");
  return fertig("Dein Konto ist freigeschaltet.");
}

/**
 * Mandat erteilen und gleich abschließen: mit dem Mandat ist das Konto frei.
 */
export async function mandatErteilen(d: MandatEingabe): Promise<AktionsErgebnis> {
  const fehler = await mandatErteilenRpc(d);
  if (fehler) return { ok: false, meldung: fehler };
  revalidatePath("/konto/bank");
  // Das Mandat steht jetzt. Scheitert der Abschluss, lädt die Seite neu
  // (mandatErteilt): ein zweiter Klick erteilte sonst ein zweites Mandat.
  const abschluss = await onboardingAbschliessen();
  return abschluss.ok ? abschluss : { ...abschluss, mandatErteilt: true };
}

/** Einwilligungen (Merkmale ja/nein): nur, was sich geändert hat. */
export async function einwilligungenSpeichern(gewaehlt: string[], bisher: string[], angeboten: string[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  for (const code of angeboten) {
    const an = gewaehlt.includes(code);
    if (an === bisher.includes(code)) continue;
    const { error } = an
      ? await supabase.rpc("merkmal_setzen", { p_code: code })
      : await supabase.rpc("merkmal_entfernen", { p_code: code });
    const fehler = fehlerOderNull(error);
    if (fehler) return fehler;
  }
  revalidatePath("/konto/einwilligungen");
  return fertig();
}

/** LK und nuLiga-ID (person_aendern); dieselbe Prüfung wie im Konto. */
export async function tennisSpeichern(d: { lk: string; nuliga_id: string }): Promise<AktionsErgebnis> {
  const eingabe = tennisEingabePruefen(d);
  if (!eingabe.ok) return { ok: false, meldung: eingabe.meldung };
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: { ...eingabe.aenderung } });
  const fehler = fehlerOderNull(error);
  if (fehler) return fehler;
  revalidatePath("/konto/tennis");
  return fertig();
}

/** Welche Benachrichtigungen per E-Mail kommen: das Merkmal mailbenachrichtigung, ein Wert. */
export async function mailbenachrichtigungSpeichern(wert: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmal_setzen", { p_code: "mailbenachrichtigung", p_option: wert });
  const fehler = fehlerOderNull(error);
  if (fehler) return fehler;
  revalidatePath("/konto/einwilligungen");
  return fertig();
}
