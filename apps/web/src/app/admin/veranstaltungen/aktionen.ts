"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, type Database, type EventSpeichernDaten } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/** Jede Korrektur kann eine Forderung oder Stunden ändern: Finanzen und Konto mit. */
function frisch(id?: string) {
  revalidatePath("/admin/veranstaltungen");
  if (id) revalidatePath(`/admin/veranstaltungen/${id}`);
  revalidatePath("/admin/finanzen");
  revalidatePath("/admin/arbeitsdienst");
  revalidatePath("/admin");
  revalidatePath("/konto");
}

/**
 * Die Mitglieder über die Veröffentlichung benachrichtigen
 * (veranstaltung_ankuendigen). Die Datenbank schreibt genau einmal je
 * Veranstaltung; ein zweiter Aufruf liefert 0. Ein Fehler hier macht die
 * Veröffentlichung nicht rückgängig.
 */
async function mitgliederBenachrichtigen(
  supabase: Awaited<ReturnType<typeof createServerSupabase>>, id: string,
): Promise<string> {
  const { data, error } = await supabase.rpc("veranstaltung_ankuendigen", { p_id: id });
  if (error) return ` Die Mitglieder ließen sich nicht benachrichtigen: ${translateDbError(error)}`;
  const n = data ?? 0;
  if (n === 0) return "";
  return n === 1 ? " Ein Mitglied ist benachrichtigt." : ` ${n} Mitglieder sind benachrichtigt.`;
}

/**
 * Anlegen oder speichern. Die Argumente kommen fertig aus eventFormularPruefen
 * (Kern); die Regeln prüft veranstaltung_speichern noch einmal, etwa keine
 * Gebühr ändern nach dem Anmeldeschluss, keine Plätze unter die Belegung.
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

  if (error) return { ok: false, meldung: translateDbError(error) };

  const veroeffentlichen = daten.p_veroeffentlichen;
  const nachricht = veroeffentlichen && benachrichtigen && data
    ? await mitgliederBenachrichtigen(supabase, data)
    : "";
  frisch(data ?? undefined);
  return {
    ok: true,
    id: data ?? undefined,
    meldung: veroeffentlichen ? `Die Veranstaltung ist veröffentlicht.${nachricht}` : "Gespeichert.",
  };
}

export async function veranstaltungVeroeffentlichen(
  id: string, benachrichtigen = false,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("veranstaltung_veroeffentlichen", { p_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };
  const nachricht = benachrichtigen ? await mitgliederBenachrichtigen(supabase, id) : "";
  frisch(id);
  return { ok: true, meldung: `Die Veranstaltung ist veröffentlicht.${nachricht}` };
}

/**
 * Absagen: Offene Gebühren storniert die Datenbank; was schon bezahlt, im
 * Einzug oder erlassen ist, bleibt stehen (verbleibend) und wird von Hand
 * erstattet.
 */
export async function veranstaltungAbsagen(id: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("veranstaltung_absagen", { p_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(id);

  const z = data?.[0];
  const weg = z?.storniert ?? 0;
  const rest = z?.verbleibend ?? 0;
  return {
    ok: true,
    meldung: `Abgesagt. ${weg === 1 ? "Eine Gebühr ist" : `${weg} Gebühren sind`} storniert.${
      rest > 0
        ? ` ${rest === 1 ? "Eine bleibt" : `${rest} bleiben`} stehen, weil sie schon bezahlt oder im Einzug ${rest === 1 ? "ist" : "sind"} – bitte in den Finanzen erstatten.`
        : ""
    }`,
  };
}

export async function veranstaltungLoeschen(id: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("veranstaltung_loeschen", { p_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch();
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
  const { error } = await supabase.rpc("anmeldung_anlegen", {
    p_veranstaltung: daten.veranstaltungId,
    p_person: daten.personId,
    p_begleitpersonen: daten.begleitpersonen,
    p_bemerkung: daten.bemerkung,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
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
