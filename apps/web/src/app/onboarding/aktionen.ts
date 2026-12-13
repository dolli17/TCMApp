"use server";

import { revalidatePath } from "next/cache";
import {
  NOTFALL_PAAR_TEXT,
  mandatErteilenFehlerText,
  memberProfileSchema,
  tennisEingabePruefen,
  translateDbError,
  type PostgresLikeError,
  type ProfilFeld,
} from "@tcm/core";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
  /** Nur mandatErteilen: das Mandat ist erteilt, der Abschluss scheiterte. */
  mandatErteilt?: boolean;
}

/**
 * Die Schritte des Onboardings, je eine Aktion.
 *
 * Alle handeln für die gewählte Person (supabaseFuerPerson): ein Elternteil
 * richtet so auch das Konto seines Kindes ein. Geprüft wird in den RPCs
 * (Pflichtfelder, Minderjährigkeit, IBAN, Gläubigerdaten); was ein Kind
 * selbst darf, entscheidet die Datenbank, und ihr Satz geht durch
 * translateDbError. Hier wird nur weitergereicht.
 */

function fertig(meldung = "Gespeichert."): AktionsErgebnis {
  revalidatePath("/onboarding");
  return { ok: true, meldung };
}

async function fehlerOderNull(error: PostgresLikeError | null): Promise<AktionsErgebnis | null> {
  await handelnAbgelehntBehandeln(error);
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

  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("onboarding_stammdaten_speichern", { p_daten: daten });
  return (await fehlerOderNull(error)) ?? fertig();
}

export async function rechtstexteZustimmen(codes: string[]): Promise<AktionsErgebnis> {
  if (codes.length === 0) return fertig();
  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("rechtstexte_zustimmen", { p_codes: codes });
  return (await fehlerOderNull(error)) ?? fertig();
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

  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: aenderung });
  return (await fehlerOderNull(error)) ?? fertig();
}

/**
 * Das Konto freischalten (onboarding_abschliessen). Die Datenbank prüft alle
 * Pflichtschritte noch einmal; fehlt etwas, nennt die Meldung, was.
 */
export async function onboardingAbschliessen(): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("onboarding_abschliessen");
  const fehler = await fehlerOderNull(error);
  if (fehler) return fehler;
  // Ab jetzt gilt der volle Rahmen mit Menü, auch auf den übrigen Seiten.
  revalidatePath("/", "layout");
  return fertig("Dein Konto ist freigeschaltet.");
}

/**
 * Mandat erteilen und gleich abschließen: mit dem Mandat ist das Konto frei.
 * mandat_erteilen läuft ohne Kopf; es gilt immer für das angemeldete Konto.
 * Fehlen die Gläubigerdaten des Vereins, sehen Mitglieder den Satz der Apps
 * statt dem der Datenbank (mandatErteilenFehlerText, Teil 23, Z-h).
 */
export async function mandatErteilen(d: {
  iban: string;
  inhaber: string;
  zustimmung: boolean;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mandat_erteilen", {
    p_iban: d.iban,
    p_inhaber: d.inhaber.trim(),
    p_zustimmung: d.zustimmung,
  });
  if (error) return { ok: false, meldung: mandatErteilenFehlerText(error) };
  revalidatePath("/konto/bank");
  // Das Mandat steht jetzt. Scheitert der Abschluss, lädt die Seite neu
  // (mandatErteilt): ein zweiter Klick erteilte sonst ein zweites Mandat.
  const abschluss = await onboardingAbschliessen();
  return abschluss.ok ? abschluss : { ...abschluss, mandatErteilt: true };
}

/** Einwilligungen (Merkmale ja/nein): nur, was sich geändert hat. */
export async function einwilligungenSpeichern(gewaehlt: string[], bisher: string[], angeboten: string[]): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  for (const code of angeboten) {
    const an = gewaehlt.includes(code);
    if (an === bisher.includes(code)) continue;
    const { error } = an
      ? await supabase.rpc("merkmal_setzen", { p_code: code })
      : await supabase.rpc("merkmal_entfernen", { p_code: code });
    const fehler = await fehlerOderNull(error);
    if (fehler) return fehler;
  }
  revalidatePath("/konto/einwilligungen");
  return fertig();
}

/** LK und nuLiga-ID (person_aendern); dieselbe Prüfung wie im Konto. */
export async function tennisSpeichern(d: { lk: string; nuliga_id: string }): Promise<AktionsErgebnis> {
  const eingabe = tennisEingabePruefen(d);
  if (!eingabe.ok) return { ok: false, meldung: eingabe.meldung };
  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("person_aendern", { p_aenderung: { ...eingabe.aenderung } });
  const fehler = await fehlerOderNull(error);
  if (fehler) return fehler;
  revalidatePath("/konto/tennis");
  return fertig();
}

/** Welche Benachrichtigungen per E-Mail kommen: das Merkmal mailbenachrichtigung, ein Wert. */
export async function mailbenachrichtigungSpeichern(wert: string): Promise<AktionsErgebnis> {
  const supabase = await supabaseFuerPerson();
  const { error } = await supabase.rpc("merkmal_setzen", { p_code: "mailbenachrichtigung", p_option: wert });
  const fehler = await fehlerOderNull(error);
  if (fehler) return fehler;
  revalidatePath("/konto/einwilligungen");
  return fertig();
}
