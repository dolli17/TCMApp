"use server";

import { revalidatePath } from "next/cache";
import {
  EINZUGSSTAND, beschriftung, buildPain008, dateiSummen, einzugDateiLesen, formatCents, isoDateLabel, lastschriftPfad,
  pain008Filename, translateDbError, type Einzug, type Enums, type Json,
} from "@tcm/core";
import { absage } from "@/lib/absage";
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
 * Welcher Schritt in welchem Stand geht, prüft die Datenbank.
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

/** Zahl und Summe, wie sie in der Rückfrage stehen. */
const umfang = (e: { anzahl: number; summe_cent: number }) => `${anzahl(e.anzahl, "Lastschrift", "Lastschriften")}, ${formatCents(e.summe_cent)}`;

// ---------------------------------------------------------------------------
// Vorbereiten und ankündigen
// ---------------------------------------------------------------------------

/** Eine Zeile von einzug_vorschau: je Person, grund leer = wird eingezogen. */
export interface VorschauZeile {
  person_id: string;
  name: string;
  anzahl: number;
  summe_cent: number;
  grund: string | null;
}

/** Wer mitginge - dieselbe Prüfung, die der Einzug selbst nimmt. */
export async function einzugVorschau(
  einzugstag: string,
  arten: Forderungsart[],
): Promise<{ ok: true; zeilen: VorschauZeile[] } | { ok: false; meldung: string }> {
  const supabase = await createServerSupabase();
  const { data, count, error } = await supabase.rpc("einzug_vorschau", { p_einzugstag: einzugstag, p_arten: arten }, { count: "exact" });
  if (error || !data) return { ok: false, meldung: translateDbError(error) };
  // Lange Listen kürzt die Schnittstelle (max_rows). Der Einzug nähme trotzdem alle.
  if (data.length !== count) return { ok: false, meldung: "Die Vorschau zeigt nicht alle Personen. Wähle weniger Arten auf einmal." };
  return {
    ok: true,
    zeilen: data.map((z) => ({
      person_id: z.person_id,
      name: z.name,
      anzahl: z.anzahl,
      summe_cent: Number(z.summe_cent),
      grund: z.grund ? z.grund : null,
    })),
  };
}

/**
 * Einzug anlegen: je Person eine Lastschrift, jede Person bekommt die
 * Vorabankündigung. Ob der Tag ein Bankarbeitstag ist und der Vorlauf
 * reicht, prüft die Datenbank und sagt es in ihrem Satz.
 *
 * Hinaus geht nur, was in der Rückfrage stand (`gezeigt`): Die Datenbank nimmt, was gerade offen ist. Aus einem alten
 * Fenster entstünde sonst ein zweiter Einzug mit einer zweiten Ankündigung an dieselbe Person.
 */
export async function einzugVorbereiten(daten: {
  einzugstag: string;
  /** Die angehakten. Nie leer: Das hieße für die Datenbank alle, auch solche, die die Seite nicht zeigt. */
  arten: Forderungsart[];
  bezeichnung: string;
  gezeigt: { anzahl: number; summe_cent: number };
}): Promise<AktionsErgebnis & { id?: string }> {
  const gezeigt = umfang(daten.gezeigt), vorschau = await einzugVorschau(daten.einzugstag, daten.arten);
  if (!vorschau.ok) return { ok: false, meldung: `Dieser Versuch hat nichts angekündigt. ${vorschau.meldung}` };
  const dabei = vorschau.zeilen.filter((z) => !z.grund);
  const jetzt = umfang({ anzahl: dabei.length, summe_cent: dabei.reduce((s, z) => s + z.summe_cent, 0) });
  if (jetzt !== gezeigt) {
    return { ok: false, meldung: `Dieser Versuch hat nichts angekündigt. Inzwischen sind es ${jetzt} statt ${gezeigt}. Sieh dir die Vorschau noch einmal an.` };
  }

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("einzug_vorbereiten", {
    p_einzugstag: daten.einzugstag,
    p_arten: daten.arten,
    p_bezeichnung: daten.bezeichnung.trim() ? daten.bezeichnung.trim() : undefined,
  });
  if (error || !data) return absage(error);
  frisch(data);

  // Die Datenbank gibt nur die Id zurück. Zahl und Summe nennt die Meldung nur, wenn sie sich gleich lesen lassen.
  const { data: neu } = await supabase.from("einzuege").select("anzahl, summe_cent").eq("id", data).retry(false).maybeSingle();
  const anders = !!neu && umfang(neu) !== gezeigt;
  return {
    ok: true, id: data, mehr: true, sofort: anders,
    meldung: `Der Einzug am ${isoDateLabel(daten.einzugstag)} ist angelegt${
      anders ? `, aber anders als in der Vorschau: ${umfang(neu)} statt ${gezeigt}` : neu ? `: ${gezeigt}` : ""
    }. Die Ankündigungen sind verschickt.`,
  };
}

// ---------------------------------------------------------------------------
// Die Schritte des Einzugs
// ---------------------------------------------------------------------------

/** Was die Seite zeigt, von der aus jemand einen Schritt abschickt. */
export type Gezeigt = Pick<Einzug, "id" | "stand" | "datei_pfad" | "anzahl" | "summe_cent">;

const geaendert = (was: string): AktionsErgebnis =>
  ({ ok: false, meldung: `${was}. Dieser Versuch hat nichts geändert, prüfe den Einzug zuerst.` });

/**
 * Ein Schritt geht nur, solange der Einzug noch so ist, wie er in der Rückfrage stand. Die RPCs bekommen allein seine Id:
 * „Datei verwerfen“ aus einem alten Fenster träfe sonst die Datei, die jemand inzwischen neu erzeugt und eingereicht hat.
 * Zwischen Lesen und Schreiben bleiben Millisekunden, die nur ein Parameter in den RPCs schließen könnte.
 */
async function schritt(g: Gezeigt, tun: (db: Awaited<ReturnType<typeof createServerSupabase>>) => Promise<AktionsErgebnis>): Promise<AktionsErgebnis> {
  const db = await createServerSupabase();
  const { data: jetzt } = await db.from("einzuege").select("stand, datei_pfad, anzahl, summe_cent").eq("id", g.id).maybeSingle();
  if (!jetzt) return { ok: false, meldung: "Der Einzug ließ sich nicht prüfen. Dieser Versuch hat nichts geändert, probiere es noch einmal." };
  const anders =
    jetzt.datei_pfad !== g.datei_pfad
      ? !jetzt.datei_pfad ? "Die Bankdatei ist inzwischen verworfen" : `Inzwischen gibt es eine ${g.datei_pfad ? "andere " : ""}Bankdatei`
      : jetzt.stand !== g.stand ? `Der Einzug steht inzwischen auf „${beschriftung(EINZUGSSTAND, jetzt.stand).bezeichnung}“`
        : umfang(jetzt) !== umfang(g) ? `Inzwischen sind es ${umfang(jetzt)}` : null;
  if (anders) return geaendert(anders);
  const e = await tun(db);
  if (e.ok) frisch(g.id);
  return e;
}

/** Diese RPCs geben nichts zurück: Der Status 204 ist der einzige Beleg, dass sie durch sind. */
const erledigt = ({ error, status }: { error: Parameters<typeof absage>[0]; status: number }, meldung: string, mehr = false): AktionsErgebnis =>
  (status === 204 ? { ok: true, meldung, mehr } : absage(error));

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
export async function dateiErzeugen(g: Gezeigt): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => {
    const { data, error } = await db.rpc("einzug_datei_daten", { p_einzug: g.id });
    if (error || !data) return absage(error);

    const gelesen = einzugDateiLesen(data, new Date());
    if (!gelesen.ok) return { ok: false, meldung: gelesen.meldung };
    const { summe_cent, anzahl: n } = dateiSummen(gelesen.batch), drin = umfang({ anzahl: n, summe_cent });
    if (drin !== umfang(g)) return geaendert(`Inzwischen sind es ${drin}`);

    let xml: string;
    try {
      xml = buildPain008(gelesen.batch);
    } catch (e) {
      // buildPain008 wirft mit einer Liste aller Beanstandungen. Sie ist genau
      // das, was der Vorstand lesen muss, um sie abzustellen.
      return { ok: false, mehr: true, meldung: e instanceof Error ? e.message : "Die Bankdatei ließ sich nicht erzeugen." };
    }

    // Je Versuch ein eigener Pfad (B7): der Bucket kennt kein Überschreiben,
    // und nach einem Teilfehler soll sich die Datei neu erzeugen lassen. Bis
    // zum Vermerk gilt keine: Eine Datei ohne ihn lädt niemand herunter.
    const pfad = lastschriftPfad(g.id, pain008Filename(gelesen.batch), crypto.randomUUID());
    const { error: ablageFehler } = await db.storage.from("sepa").upload(pfad, xml, { contentType: "application/xml" });
    if (ablageFehler) {
      console.error("Bankdatei ablegen:", ablageFehler.message);
      return { ok: false, meldung: `Die Datei ließ sich nicht ablegen. ${translateDbError(ablageFehler)}` };
    }

    return erledigt(
      await db.rpc("einzug_datei_vermerken", { p_einzug: g.id, p_pfad: pfad, p_summe_cent: summe_cent, p_anzahl: n }),
      `Die Datei ist erzeugt (${anzahl(n, "Lastschrift", "Lastschriften")}). Jetzt herunterladen und im Onlinebanking einreichen.`, true,
    );
  });
}

/** Zurück auf „Angekündigt“, etwa um eine Lastschrift noch zu verwerfen. Die alte Datei bleibt als Beleg liegen. */
export async function dateiVerwerfen(g: Gezeigt): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => erledigt(
    await db.rpc("einzug_datei_verwerfen", { p_einzug: g.id }),
    "Die Datei ist verworfen."));
}

export async function einzugEingereicht(g: Gezeigt): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => erledigt(
    await db.rpc("einzug_eingereicht", { p_einzug: g.id }), "Der Einzug ist als eingereicht vermerkt."));
}

/** Abbrechen, solange nichts bei der Bank ist. Jede Person bekommt eine Nachricht. */
export async function einzugAbbrechen(g: Gezeigt, grund: string): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => erledigt(
    await db.rpc("einzug_abbrechen", { p_einzug: g.id, p_grund: grund.trim() }),
    "Der Einzug ist abgebrochen. Alle Betroffenen sind benachrichtigt.", true));
}

/** Die Bank hat die eingereichte Datei abgelehnt: alles zurück, ohne Nachricht an die Betroffenen. */
export async function einzugAbgelehnt(g: Gezeigt, grund: string): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => erledigt(
    await db.rpc("einzug_abgelehnt", { p_einzug: g.id, p_grund: grund.trim() }),
    "Vermerkt: Die Bank hat die Datei abgelehnt. Die Forderungen sind wieder offen.", true));
}

// ---------------------------------------------------------------------------
// Je Lastschrift
// ---------------------------------------------------------------------------

/** Eine Lastschrift aus dem angekündigten Einzug nehmen; die Person bekommt eine Nachricht. */
export async function lastschriftVerwerfen(g: Gezeigt, lastschriftId: string): Promise<AktionsErgebnis> {
  return schritt(g, async (db) => erledigt(
    await db.rpc("lastschrift_verwerfen", { p_id: lastschriftId }),
    "Die Lastschrift ist verworfen. Ihre Forderungen sind wieder offen.", true));
}

/**
 * Eine Lastschrift kam zurück. Die Folge gilt für alle Forderungen der
 * Lastschrift (Entscheidung vom 08.12.2026): erneut einziehen, anders
 * bezahlt, stornieren oder zur Klärung bei der Person melden.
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
  const { data, error } = await supabase.rpc("rueckgabe_erfassen", {
    p_lastschrift: daten.lastschriftId,
    p_angaben: angaben,
  });
  if (error || !data) return absage(error);

  frisch(daten.einzugId);
  const folge: Record<Enums<"rueckgabefolge">, string> = {
    erneut: "Die Forderungen gehen in den nächsten Einzug, die Person ist benachrichtigt.",
    bezahlt: "Die Forderungen sind als bezahlt vermerkt.",
    storniert: "Die Forderungen sind storniert.",
    melden: "Die Forderungen stehen zur Klärung, die Person ist benachrichtigt.",
  };
  return { ok: true, mehr: true, meldung: `Rückgabe erfasst. ${folge[daten.folge]}` };
}
