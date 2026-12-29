"use server";

import { revalidatePath } from "next/cache";
import {
  forderungAkteLesen, formatCents, translateDbError, VERBINDUNGSFEHLER_TEXT,
  type Enums, type ForderungAkte, type Json, type StaffelZeile,
} from "@tcm/core";
import type { Ergebnis } from "@/components/Rueckmeldung";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";

export type AktionsErgebnis = Ergebnis;

/**
 * Die RPCs nennen die Person als Parameter. Was erlaubt ist, prüft die
 * Datenbank (volle Rechte).
 */

/**
 * Nach jeder Änderung auffrischen.
 *
 * /konto gehört dazu: eine erzeugte oder erlassene Forderung muss beim
 * Mitglied sofort ankommen, sonst sieht es einen Betrag, den es nicht mehr
 * schuldet.
 */
function frisch() {
  // Mit allen Unterseiten: Zahlung, Erlass und Storno nehmen Posten aus Einzügen.
  revalidatePath("/admin/finanzen", "layout");
  revalidatePath("/admin/getraenke");
  revalidatePath("/admin/einstellungen/beitraege");
  revalidatePath("/konto");
}

/** Nur neu laden, für lib/finanzen.ts. Ohne Anmeldung geschieht nichts. */
export async function finanzenNeuLaden(): Promise<boolean> {
  if (!(await ichHolen())) return false;
  frisch();
  return true;
}

/**
 * Ohne Code von Postgres oder PostgREST kam die Absage von unterwegs (502, Zeit abgelaufen): Gebucht sein kann es trotzdem.
 * Ebenso, wenn mit dem Erfolg nicht kommt, was die Datenbank dazu sagt (null).
 */
const absage = (error: { code?: string; message: string } | null): AktionsErgebnis =>
  ({ ok: false, meldung: /^(PGRST[1-9]\d\d|(?=.*\d)[0-9A-Z]{5})$/.test(error?.code ?? "") ? translateDbError(error) : VERBINDUNGSFEHLER_TEXT });

function anzahl(n: number, eins: string, mehr: string): string {
  return `${n} ${n === 1 ? eins : mehr}`;
}

// ---------------------------------------------------------------------------
// Beitragsarten und Preise (die Pflege steht in den Einstellungen)
// ---------------------------------------------------------------------------

/** Felder, die beitragsart_speichern annimmt; was fehlt, bleibt, wie es ist. */
export interface BeitragsartDaten {
  code?: string;
  name?: string;
  beschreibung?: string | null;
  gemeinschaft?: string | null;
  alter_hoechstens?: number | null;
  laufzeit_jahre?: number | null;
  nachfolge_id?: string | null;
  im_antrag?: boolean;
  reihenfolge?: number | null;
}

/** id null legt eine neue Beitragsart an. Der Code lässt sich danach nicht mehr ändern. */
export async function beitragsartSpeichern(
  daten: { id: string | null } & BeitragsartDaten,
): Promise<AktionsErgebnis> {
  const { id, ...felder } = daten;
  const angaben = Object.fromEntries(Object.entries(felder).filter(([, w]) => w !== undefined));
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("beitragsart_speichern", {
    // Beim Anlegen gibt es noch keine Id; die Funktion nimmt null als
    // "neu anlegen", der erzeugte Typ kennt aber nur string.
    p_id: id as string,
    p_daten: angaben as Json,
  });

  if (error) return absage(error);

  frisch();
  return { ok: true, meldung: id ? "Beitragsart gespeichert." : "Beitragsart angelegt." };
}

export async function beitragspreisSetzen(daten: {
  artId: string;
  jahr: number;
  betragCents: number;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("beitragspreis_setzen", {
    p_beitragsart_id: daten.artId,
    p_gueltig_ab_jahr: daten.jahr,
    p_betrag_cent: daten.betragCents,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  // Die Liste zeigt nur den nächsten Preis, nicht jeden späteren.
  return { ok: true, meldung: `Preis ab ${daten.jahr} auf ${formatCents(daten.betragCents)} gesetzt.`, mehr: true };
}

/** Der Anteil im Eintrittsjahr, die ganze Liste auf einmal (beitragsstaffel_setzen). Leer: voller Beitrag. */
export async function beitragsstaffelSetzen(id: string, staffel: StaffelZeile[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("beitragsstaffel_setzen", {
    p_beitragsart_id: id,
    p_staffel: staffel.map(({ monat_von, monat_bis, anteil_prozent }) => ({ monat_von, monat_bis, anteil_prozent })),
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch();
  return { ok: true, meldung: "Anteil im Eintrittsjahr gespeichert." };
}

export async function beitragsartUmschalten(id: string, aktiv: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("beitragsart_aktiv_setzen", { p_id: id, p_aktiv: aktiv });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  // Die Zahl der laufenden Zuordnungen, die die Art noch tragen.
  const betroffen = typeof data === "number" ? data : 0;
  if (!aktiv && betroffen > 0) {
    return {
      ok: true,
      meldung: `Beitragsart stillgelegt. ${anzahl(betroffen, "Mitgliedschaft trägt", "Mitgliedschaften tragen")} sie noch.`,
    };
  }
  return { ok: true, meldung: aktiv ? "Beitragsart ist wieder verfügbar." : "Beitragsart stillgelegt." };
}

// ---------------------------------------------------------------------------
// Beiträge und Monatslauf von Hand
// ---------------------------------------------------------------------------

/**
 * Den Beitragslauf von Hand anstoßen (beitraege_nachziehen_jetzt). Er läuft
 * sonst von selbst mit dem Monatslauf; von Hand rechnet er zum heutigen Tag
 * nach, was fehlt, und ist beliebig oft wiederholbar. Entsteht etwas anderes
 * als angekündigt, kommt die Meldung sofort, ohne Haken.
 */
export async function beitraegeNachziehen(angekuendigt: { anzahl: number; summe_cent: number }): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("beitraege_nachziehen_jetzt");
  // Immer genau eine Zeile, auch wenn nichts fehlte.
  if (error || !data?.[0]) return absage(error);

  frisch();

  const { erzeugt, summe_cent, uebersprungen } = data[0];
  // Null erzeugte Forderungen ist kein Fehler, sondern der Normalfall beim
  // zweiten Klick. Die Meldung sagt das, statt schweigend Erfolg zu melden.
  const neu = erzeugt === 0
    ? "Es wurde keine neue Forderung erzeugt."
    : `${anzahl(erzeugt, "Forderung", "Forderungen")} über ${formatCents(summe_cent)} erzeugt.`;
  return {
    ok: true,
    meldung: uebersprungen === 0 ? neu : `${neu} ${anzahl(uebersprungen, "Mitgliedschaft", "Mitgliedschaften")} ohne Preis ausgelassen.`,
    mehr: true,
    sofort: uebersprungen > 0 || erzeugt !== angekuendigt.anzahl || summe_cent !== angekuendigt.summe_cent,
  };
}

/**
 * Den Monatslauf von Hand starten (monatslauf_jetzt): schließt den
 * Getränkemonat, zieht Beiträge nach, legt den automatischen Einzug an und
 * erinnert, wer kein Mandat hat. Ein zweiter Lauf im selben Monat holt nur
 * nach, was noch fehlt; dazu zählt auch ein abgebrochener Einzug.
 */
export async function monatslaufStarten(): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error, status } = await supabase.rpc("monatslauf_jetzt");
  // Sie gibt nichts zurück: Der Status 204 ist der einzige Beleg, dass sie durch ist.
  if (error || status !== 204) return absage(error);
  frisch();
  revalidatePath("/verein/getraenke");
  // Scheitert ein Schritt, laufen die übrigen weiter, und nur eine Benachrichtigung an die Verwaltung sagt es.
  return { ok: true, meldung: "Der Monatslauf ist durch. Ist ein Schritt gescheitert, steht es in deinen Benachrichtigungen.", mehr: true };
}

// ---------------------------------------------------------------------------
// Forderungen
// ---------------------------------------------------------------------------

type Forderungsart = Enums<"forderungsart">;
/** Wege einer Zahlung von Hand; Lastschrift und Erlass entstehen anders. */
export type HandWeg = Extract<Enums<"zahlungsweg">, "ueberweisung" | "bar">;

export async function forderungAnlegen(daten: {
  personId: string;
  art: Exclude<Forderungsart, "schluesselpfand">;
  betragCents: number;
  bezeichnung: string;
  /** ISO-Tag; leer heißt heute. */
  faelligAb?: string | null;
  zeitraum?: string | null;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const angaben: Record<string, string> = {};
  if (daten.faelligAb) angaben.faellig_ab = daten.faelligAb;
  if (daten.zeitraum) angaben.zeitraum = daten.zeitraum;

  const { data, error } = await supabase.rpc("forderung_anlegen", {
    p_person: daten.personId,
    p_art: daten.art,
    p_betrag_cent: daten.betragCents,
    p_bezeichnung: daten.bezeichnung,
    p_angaben: angaben,
  });

  if (error || !data) return absage(error);

  frisch();
  return { ok: true, meldung: "Die Forderung ist angelegt." };
}

/** Der Verlauf einer Forderung für das Detail rechts (forderung_akte). */
export async function forderungAkteLaden(
  id: string,
): Promise<{ ok: true; akte: ForderungAkte } | { ok: false; meldung: string }> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("forderung_akte", { p_forderung: id });
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, akte: forderungAkteLesen(data) };
}

/** Das Geld kam per Überweisung oder bar: Zahlung über den vollen Betrag. */
export async function zahlungErfassen(id: string, weg: HandWeg, notiz?: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("zahlung_erfassen", {
    p_forderung: id,
    p_weg: weg,
    p_notiz: notiz?.trim() ? notiz.trim() : undefined,
  });
  if (error) return absage(error);
  frisch();
  return { ok: true, meldung: "Die Forderung ist als bezahlt vermerkt." };
}

/** Erlassen: die Forderung bleibt als Beleg und wird nicht mehr eingezogen. */
export async function forderungErlassen(id: string, grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("forderung_erlassen", { p_forderung: id, p_grund: grund });
  if (error) return absage(error);
  frisch();
  return { ok: true, meldung: "Die Forderung ist erlassen." };
}

/**
 * Eine Zahlung oder einen Erlass von Hand zurücknehmen
 * (zahlung_zuruecknehmen). Danach ist die Forderung wieder offen. `zahlung`
 * ist die gezeigte Buchung: Gibt es inzwischen eine andere, lehnt die
 * Datenbank ab, und die Seite zeigt den neuen Stand.
 */
export async function zahlungZuruecknehmen(
  id: string, zahlung: string | null, grund: string, erlass: boolean,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("zahlung_zuruecknehmen", {
    p_forderung: id, p_grund: grund, p_zahlung: zahlung ?? undefined,
  });
  frisch();
  if (error) return absage(error);
  return { ok: true, meldung: erlass ? "Erlass zurückgenommen." : "Zahlung zurückgenommen." };
}

/** Stornieren: die Forderung war ein Fehler und gilt nicht. */
export async function forderungStornieren(id: string, grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("forderung_stornieren", { p_forderung: id, p_grund: grund });
  if (error) return absage(error);
  frisch();
  return { ok: true, meldung: "Die Forderung ist storniert." };
}

/**
 * Eine Rückgabe mit der Folge „Zur Klärung“ auflösen: erneut einziehen,
 * anders bezahlt (mit Weg) oder stornieren. Gilt für alle Forderungen der
 * Lastschrift, die noch zur Klärung stehen.
 */
export async function rueckgabeAufloesen(
  rueckgabeId: string,
  folge: Exclude<Enums<"rueckgabefolge">, "melden">,
  weg?: HandWeg,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rueckgabe_aufloesen", {
    p_id: rueckgabeId,
    p_folge: folge,
    p_weg: folge === "bezahlt" ? weg : undefined,
  });
  if (error) return absage(error);
  frisch();
  return {
    ok: true,
    meldung:
      folge === "erneut"
        ? "Geklärt. Was von der Lastschrift noch offen ist, lässt sich wieder einziehen."
        : folge === "bezahlt"
          ? "Geklärt: als bezahlt vermerkt."
          : "Geklärt: storniert.",
  };
}

// ---------------------------------------------------------------------------
// Mehrere Forderungen auf einmal (Auswahl in der Tabelle)
// ---------------------------------------------------------------------------

/** Alle gewählten als bezahlt vermerken - alle oder keine (zahlungen_erfassen). */
export async function zahlungenErfassen(ids: string[], weg: HandWeg): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("zahlungen_erfassen", { p_forderungen: ids, p_weg: weg });
  if (error || !data) return absage(error);
  frisch();
  return { ok: true, meldung: `${anzahl(data, "Forderung ist", "Forderungen sind")} als bezahlt vermerkt.`, mehr: true };
}

/** Alle gewählten mit einem Grund erlassen - alle oder keine (forderungen_erlassen). */
export async function forderungenErlassen(ids: string[], grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("forderungen_erlassen", { p_forderungen: ids, p_grund: grund });
  if (error || !data) return absage(error);
  frisch();
  return { ok: true, meldung: `${anzahl(data, "Forderung ist", "Forderungen sind")} erlassen.`, mehr: true };
}
