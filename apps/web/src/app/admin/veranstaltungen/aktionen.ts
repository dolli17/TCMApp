"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, VERBINDUNGSFEHLER_TEXT, type Database, type EventSpeichernDaten } from "@tcm/core";
import type { Ergebnis as AktionsErgebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

/** Jede Korrektur kann eine Forderung oder Stunden ändern: Finanzen und Konto mit. */
function frisch(id: string) {
  revalidatePath("/admin/veranstaltungen");
  revalidatePath(`/admin/veranstaltungen/${id}`);
  revalidatePath("/admin/finanzen");
  revalidatePath("/admin/arbeitsdienst");
  revalidatePath("/admin");
  revalidatePath("/konto");
}

/** Für mitNeuemStand. Ist die Veranstaltung gerade nicht zu lesen, bleibt die Seite, wie sie ist, samt allem Eingetippten. */
export async function veranstaltungNeuLaden(id: string) {
  const supabase = await createServerSupabase();
  const { status } = await supabase.rpc("veranstaltungen_uebersicht").eq("id", id).maybeSingle();
  if (status === 200) frisch(id); // auch ohne Zeile: dann ist sie gelöscht
}

/**
 * Die Mitglieder über die Veröffentlichung benachrichtigen
 * (veranstaltung_ankuendigen). Die Datenbank schreibt genau einmal je
 * Veranstaltung; ein zweiter Aufruf liefert 0. Ein Fehler hier macht die
 * Veröffentlichung nicht rückgängig, steht aber als Fehler da: Nachholen lässt es sich in der Verwaltung nicht.
 */
async function veroeffentlicht(
  supabase: Awaited<ReturnType<typeof createServerSupabase>>, id: string, benachrichtigen: boolean,
): Promise<AktionsErgebnis> {
  const meldung = "Die Veranstaltung ist veröffentlicht.";
  if (!benachrichtigen) return { ok: true, meldung };
  const { data, error } = await supabase.rpc("veranstaltung_ankuendigen", { p_id: id });
  if (error || data == null) {
    const grund = absage(error).meldung;
    return { ok: false, meldung: `${meldung} ${grund === VERBINDUNGSFEHLER_TEXT
      ? "Ob die Mitglieder benachrichtigt sind, ist nicht sicher."
      : `Die Mitglieder ließen sich nicht benachrichtigen: ${grund}`}` };
  }
  if (data === 0) return { ok: true, meldung };
  return { ok: true, mehr: true, meldung: `${meldung} ${data === 1 ? "Ein Mitglied ist" : `${data} Mitglieder sind`} benachrichtigt.` };
}

/**
 * Anlegen oder speichern. Die Argumente kommen fertig aus eventFormularPruefen
 * (Kern); die Regeln prüft veranstaltung_speichern noch einmal, etwa keine
 * Gebühr ändern nach dem Anmeldeschluss, keine Plätze unter die Belegung.
 *
 * Ohne `frisch`: Das Formular lädt danach die Veranstaltung und mit ihr alles neu. Bis dahin bleiben seine Knöpfe, wie sie sind.
 */
export async function veranstaltungSpeichern(
  daten: EventSpeichernDaten,
  benachrichtigen = false,
): Promise<AktionsErgebnis & { id?: string }> {
  const supabase = await createServerSupabase();
  // Leere Felder gehen als null: die Funktion nimmt null als "ohne", der
  // erzeugte Typ kennt nur string bzw. number.
  type Argumente = Database["public"]["Functions"]["veranstaltung_speichern"]["Args"];
  const { data, error } = await supabase.rpc("veranstaltung_speichern", daten as unknown as Argumente);

  if (error || !data) return absage(error);

  const e = daten.p_veroeffentlichen ? await veroeffentlicht(supabase, data, benachrichtigen) : { ok: true, meldung: "Gespeichert." };
  return { ...e, id: data };
}

export async function veranstaltungVeroeffentlichen(
  id: string, benachrichtigen = false,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("veranstaltung_veroeffentlichen", { p_id: id });
  if (error || status > 299) return absage(error);
  const e = await veroeffentlicht(supabase, id, benachrichtigen);
  frisch(id);
  return e;
}

/**
 * Absagen: Offene Gebühren storniert die Datenbank; was schon bezahlt, im
 * Einzug oder erlassen ist, bleibt stehen (verbleibend) und wird von Hand
 * erstattet.
 */
export async function veranstaltungAbsagen(id: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("veranstaltung_absagen", { p_id: id });
  const z = data?.[0];
  if (error || !z) return absage(error);
  frisch(id);

  const { storniert: weg, verbleibend: rest } = z;
  return {
    ok: true,
    mehr: true,
    meldung: `Abgesagt. ${weg === 1 ? "Eine Gebühr ist" : `${weg} Gebühren sind`} storniert.${
      rest > 0
        ? ` ${rest === 1 ? "Eine bleibt" : `${rest} bleiben`} stehen, weil sie schon bezahlt oder im Einzug ${rest === 1 ? "ist" : "sind"} – bitte in den Finanzen erstatten.`
        : ""
    }`,
  };
}

/** Ohne `frisch`: Die Antwort brächte sonst schon die leere Seite mit, bevor der Haken steht. Neu lädt VeranstaltungsAktionen danach. */
export async function veranstaltungLoeschen(id: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("veranstaltung_loeschen", { p_id: id });
  if (error || status > 299) return absage(error);
  return { ok: true, meldung: "Der Entwurf ist gelöscht." };
}

/** Jemanden anmelden oder von der Warteliste holen (anmeldung_anlegen, auch über die Plätze hinaus). */
export async function teilnehmerHinzufuegen(daten: {
  veranstaltungId: string;
  personId: string;
  begleitpersonen: number;
  bemerkung: string;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("anmeldung_anlegen", {
    p_veranstaltung: daten.veranstaltungId,
    p_person: daten.personId,
    p_begleitpersonen: daten.begleitpersonen,
    p_bemerkung: daten.bemerkung,
  });
  if (error || !data) return absage(error);
  frisch(daten.veranstaltungId);
  return { ok: true, meldung: "Angemeldet." };
}

export async function teilnahmeAendern(daten: {
  veranstaltungId: string;
  anmeldungId: string;
  begleitpersonen: number;
  bemerkung: string;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("anmeldung_setzen", {
    p_anmeldung: daten.anmeldungId,
    p_begleitpersonen: daten.begleitpersonen,
    p_bemerkung: daten.bemerkung,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(daten.veranstaltungId);
  return { ok: true, meldung: "Geändert." };
}

export async function teilnahmeAbmelden(veranstaltungId: string, anmeldungId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("anmeldung_abmelden", { p_anmeldung: anmeldungId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return { ok: true, meldung: "Abgemeldet." };
}

/**
 * Beim Arbeitseinsatz die Teilnahme bestätigen oder die Bestätigung
 * zurücknehmen. Mit der Bestätigung stehen die Stunden im Arbeitsdienst
 * (arbeitseinsatz_bestaetigen); früher waren das zwei Schritte, „anwesend“
 * und „Stunden gutschreiben“.
 */
export async function teilnahmeBestaetigen(
  veranstaltungId: string, anmeldungId: string, bestaetigt: boolean,
  /** Ohne Angabe die Stunden des Einsatzes; die Grenzen prüft die Datenbank. */
  stunden?: number,
  /** Schon bestätigt, nur die Stunden ändern sich. */
  berichtigen = false,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = bestaetigt
    ? await supabase.rpc("arbeitseinsatz_bestaetigen", { p_anmeldung: anmeldungId, p_stunden: stunden })
    : await supabase.rpc("arbeitseinsatz_bestaetigung_zuruecknehmen", { p_anmeldung: anmeldungId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(veranstaltungId);
  return {
    ok: true,
    meldung: !bestaetigt
      ? "Die Bestätigung ist zurückgenommen."
      : berichtigen
        ? "Die Stunden sind berichtigt."
        : "Bestätigt, die Stunden stehen im Arbeitsdienst.",
  };
}
