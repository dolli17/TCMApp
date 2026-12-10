"use server";

import { revalidatePath } from "next/cache";
import {
  buildPain008, dateiSummen, einzugDateiLesen, lastschriftPfad, pain008Filename, translateDbError,
  type Enums, type Json,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import type { AktionsErgebnis, HandWeg } from "../aktionen";

/**
 * Der Einzug (docs/umbau/04-geld.md, Abschnitt 6): vorbereiten und
 * ankündigen in einem Schritt, Bankdatei erzeugen, einreichen; daneben
 * abbrechen, Datei verwerfen, „Bank hat die Datei abgelehnt“, Lastschrift
 * verwerfen und Rückgabe erfassen. Abgeschlossen wird er nicht von Hand: Die
 * Lastschriften gelten nach einigen Bankarbeitstagen als eingezogen, dann
 * schließt er sich selbst.
 *
 * Alles ohne den Kopf x-tcm-person (Verwaltung); welcher Schritt in welchem
 * Stand geht, prüft die Datenbank.
 */

type Forderungsart = Enums<"forderungsart">;

function frisch(einzugId?: string) {
  revalidatePath("/admin/finanzen", "layout");
  if (einzugId) revalidatePath(`/admin/finanzen/einzuege/${einzugId}`);
  revalidatePath("/konto");
}

function anzahl(n: number, eins: string, mehr: string): string {
  return `${n} ${n === 1 ? eins : mehr}`;
}

/** Leere Auswahl heißt: alle Arten (die RPC nimmt dafür null). */
function artenOderAlle(arten: readonly Forderungsart[] | null | undefined): Forderungsart[] | undefined {
  return arten && arten.length > 0 ? [...arten] : undefined;
}

// ---------------------------------------------------------------------------
// Vorbereiten und ankündigen
// ---------------------------------------------------------------------------

/** Eine Zeile von einzug_vorschau: je Zahler, grund leer = wird eingezogen. */
export interface VorschauZeile {
  zahler_id: string;
  name: string;
  personen: string[];
  anzahl: number;
  summe_cent: number;
  grund: string | null;
}

/** Wer mitginge - dieselbe Prüfung, die der Einzug selbst nimmt. */
export async function einzugVorschau(
  einzugstag: string,
  arten: Forderungsart[] | null,
): Promise<{ ok: true; zeilen: VorschauZeile[] } | { ok: false; meldung: string }> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("einzug_vorschau", {
    p_einzugstag: einzugstag,
    p_arten: artenOderAlle(arten),
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  return {
    ok: true,
    zeilen: (data ?? []).map((z) => ({
      zahler_id: z.zahler_id,
      name: z.name,
      personen: z.personen ?? [],
      anzahl: z.anzahl,
      summe_cent: Number(z.summe_cent),
      grund: z.grund ? z.grund : null,
    })),
  };
}

/**
 * Einzug anlegen: je Zahler eine Lastschrift, jeder Zahler bekommt die
 * Vorabankündigung. Ob der Tag ein Bankarbeitstag ist und der Vorlauf
 * reicht, prüft die Datenbank und sagt es in ihrem Satz.
 */
export async function einzugVorbereiten(daten: {
  einzugstag: string;
  arten: Forderungsart[] | null;
  bezeichnung: string;
}): Promise<AktionsErgebnis & { id?: string }> {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("einzug_vorbereiten", {
    p_einzugstag: daten.einzugstag,
    p_arten: artenOderAlle(daten.arten),
    p_bezeichnung: daten.bezeichnung.trim() ? daten.bezeichnung.trim() : undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch(data);
  return { ok: true, id: data, meldung: "Der Einzug ist angelegt, die Ankündigungen sind verschickt." };
}

// ---------------------------------------------------------------------------
// Die Bankdatei
// ---------------------------------------------------------------------------

/**
 * Die Bankdatei bauen und ablegen.
 *
 * Einmal bauen, nicht bei jedem Abruf neu: die eingereichte Datei ist ein
 * Buchungsbeleg und muss byteidentisch bleiben. Die Daten kommen aus
 * einzug_datei_daten (je Lastschrift eine Zeile, die IBAN im Klartext), die
 * Datei aus dem Kern (einzugDateiLesen, buildPain008). Danach hält
 * einzug_datei_vermerken Pfad, Summe und Zahl fest; passt beides nicht zum
 * Einzug, weist die Datenbank die Datei ab.
 */
export async function dateiErzeugen(einzugId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("einzug_datei_daten", { p_einzug: einzugId });
  if (error) return { ok: false, meldung: translateDbError(error) };

  const gelesen = einzugDateiLesen(data, new Date());
  if (!gelesen.ok) return { ok: false, meldung: gelesen.meldung };

  let xml: string;
  try {
    xml = buildPain008(gelesen.batch);
  } catch (e) {
    // buildPain008 wirft mit einer Liste aller Beanstandungen. Sie ist genau
    // das, was der Vorstand lesen muss, um sie abzustellen.
    return { ok: false, meldung: e instanceof Error ? e.message : "Die Bankdatei ließ sich nicht erzeugen." };
  }

  // Je Versuch ein eigener Pfad (B7): der Bucket kennt kein Überschreiben,
  // und nach einem Teilfehler soll sich die Datei neu erzeugen lassen.
  const pfad = lastschriftPfad(einzugId, pain008Filename(gelesen.batch), crypto.randomUUID());
  const { error: ablageFehler } = await supabase.storage
    .from("sepa")
    .upload(pfad, xml, { contentType: "application/xml" });
  if (ablageFehler) {
    console.error("Bankdatei ablegen:", ablageFehler.message);
    return { ok: false, meldung: `Die Datei ließ sich nicht ablegen. ${translateDbError(ablageFehler)}` };
  }

  const { summe_cent, anzahl: n } = dateiSummen(gelesen.batch);
  const { error: vermerkFehler } = await supabase.rpc("einzug_datei_vermerken", {
    p_einzug: einzugId,
    p_pfad: pfad,
    p_summe_cent: summe_cent,
    p_anzahl: n,
  });
  if (vermerkFehler) return { ok: false, meldung: translateDbError(vermerkFehler) };

  frisch(einzugId);
  return {
    ok: true,
    meldung: `Die Datei ist erzeugt: ${anzahl(n, "Lastschrift", "Lastschriften")}. Jetzt herunterladen und im Onlinebanking einreichen.`,
  };
}

/** Zurück auf „Angekündigt“, etwa um eine Lastschrift noch zu verwerfen. Die alte Datei bleibt als Beleg liegen. */
export async function dateiVerwerfen(einzugId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("einzug_datei_verwerfen", { p_einzug: einzugId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(einzugId);
  return { ok: true, meldung: "Die Datei ist verworfen. Der Einzug steht wieder auf „Angekündigt“." };
}

export async function einzugEingereicht(einzugId: string, am: string | null): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("einzug_eingereicht", {
    p_einzug: einzugId,
    p_am: am ?? undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(einzugId);
  return { ok: true, meldung: "Der Einzug ist als eingereicht vermerkt." };
}

/** Abbrechen, solange nichts bei der Bank ist. Jeder Zahler bekommt eine Nachricht. */
export async function einzugAbbrechen(einzugId: string, grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("einzug_abbrechen", { p_einzug: einzugId, p_grund: grund.trim() });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(einzugId);
  return { ok: true, meldung: "Der Einzug ist abgebrochen. Die Zahler sind benachrichtigt." };
}

/** Die Bank hat die eingereichte Datei abgelehnt: alles zurück, ohne Nachricht an die Zahler. */
export async function einzugAbgelehnt(einzugId: string, grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("einzug_abgelehnt", { p_einzug: einzugId, p_grund: grund.trim() });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(einzugId);
  return { ok: true, meldung: "Vermerkt: Die Bank hat die Datei abgelehnt. Die Forderungen sind wieder offen." };
}

// ---------------------------------------------------------------------------
// Je Lastschrift
// ---------------------------------------------------------------------------

/** Eine Lastschrift aus dem angekündigten Einzug nehmen; der Zahler bekommt eine Nachricht. */
export async function lastschriftVerwerfen(einzugId: string, lastschriftId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("lastschrift_verwerfen", { p_id: lastschriftId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  frisch(einzugId);
  return { ok: true, meldung: "Die Lastschrift ist verworfen. Ihre Forderungen sind wieder offen." };
}

/**
 * Eine Lastschrift kam zurück. Die Folge gilt für alle Forderungen der
 * Lastschrift (Entscheidung vom 08.12.2026): erneut einziehen, anders
 * bezahlt, stornieren oder zur Klärung beim Zahler melden.
 */
export async function rueckgabeErfassen(daten: {
  einzugId: string;
  lastschriftId: string;
  folge: Enums<"rueckgabefolge">;
  /** ISO-Tag; leer heißt heute. */
  datum: string | null;
  grund: string;
  bankgebuehrCent: number;
  gebuehrWeitergeben: boolean;
  mandatSperren: boolean;
  /** Nur bei der Folge „Anders bezahlt“. */
  weg?: HandWeg;
}): Promise<AktionsErgebnis> {
  const angaben: Record<string, Json> = {
    folge: daten.folge,
    bankgebuehr_cent: daten.bankgebuehrCent,
    gebuehr_weitergeben: daten.gebuehrWeitergeben,
    mandat_sperren: daten.mandatSperren,
  };
  if (daten.datum) angaben.datum = daten.datum;
  if (daten.grund.trim()) angaben.grund = daten.grund.trim();
  if (daten.folge === "bezahlt" && daten.weg) angaben.weg = daten.weg;

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rueckgabe_erfassen", {
    p_lastschrift: daten.lastschriftId,
    p_angaben: angaben,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch(daten.einzugId);
  const folge: Record<Enums<"rueckgabefolge">, string> = {
    erneut: "Die Forderungen gehen in den nächsten Einzug, der Zahler ist benachrichtigt.",
    bezahlt: "Die Forderungen sind als bezahlt vermerkt.",
    storniert: "Die Forderungen sind storniert.",
    melden: "Die Forderungen stehen zur Klärung, der Zahler ist benachrichtigt.",
  };
  return { ok: true, meldung: `Rückgabe erfasst. ${folge[daten.folge]}` };
}
