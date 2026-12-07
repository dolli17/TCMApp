"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/**
 * Alles Schreibende an Plaetzen und Buchungsarten laeuft ueber RPCs.
 *
 * Auf courts und booking_types gibt es nur "grant select" - auch fuer Admins.
 * Die *_admin_all-Policies erlauben zwar jede Zeile, aber ohne Tabellenrecht
 * kommt die Anweisung gar nicht erst bis zur Policy. Ein direktes
 * supabase.from("courts").update(...) scheitert deshalb still an der
 * Berechtigung, nicht an der Regel.
 */

function frisch() {
  revalidatePath("/admin/plaetze");
  revalidatePath("/admin/einstellungen/buchen");
  revalidatePath("/plan");
}

export async function platzSpeichern(daten: {
  id: string | null;
  name: string;
  kurzname: string;
  zusatz: string;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("upsert_court", {
    // Beim Anlegen gibt es noch keine Id. Der generierte Typ kennt nur string,
    // die Funktion selbst nimmt null als "neu anlegen" - deshalb hier explizit.
    p_id: daten.id as string,
    p_name: daten.name,
    p_short_name: daten.kurzname,
    p_subline: daten.zusatz,
    p_position: undefined,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: daten.id ? "Platz gespeichert." : "Platz angelegt." };
}

export async function platzUmschalten(id: string, aktiv: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("set_court_active", {
    p_id: id,
    p_active: aktiv,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  // Die RPC gibt zurueck, wie viele kuenftige Buchungen auf dem Platz haengen.
  // Sie werden bewusst nicht mitstorniert - der Vorstand soll sie sehen und
  // selbst entscheiden, statt zwanzig Leuten wortlos den Platz zu nehmen.
  const offen = typeof data === "number" ? data : 0;
  if (!aktiv && offen > 0) {
    return {
      ok: true,
      meldung: `Platz stillgelegt. Achtung: ${offen} künftige ${
        offen === 1 ? "Buchung liegt" : "Buchungen liegen"
      } noch darauf – bitte sperren und die Betroffenen informieren.`,
    };
  }
  return { ok: true, meldung: aktiv ? "Platz ist wieder im Plan." : "Platz stillgelegt." };
}

export async function plaetzeSortieren(ids: string[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("reorder_courts", { p_ids: ids });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Reihenfolge gespeichert." };
}

export async function buchungsartSpeichern(daten: {
  code: string;
  name: string;
  art: "booking" | "blocking";
  dauer: number;
  minSpieler: number;
  maxSpieler: number;
  brauchtPartner: boolean;
  zaehltAufKontingent: boolean;
  aktiv: boolean;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("upsert_booking_type", {
    p_code: daten.code,
    p_name: daten.name,
    p_applies_to: daten.art,
    p_duration_minutes: daten.dauer,
    p_min_players: daten.minSpieler,
    p_max_players: daten.maxSpieler,
    p_requires_partner: daten.brauchtPartner,
    p_counts_towards_quota: daten.zaehltAufKontingent,
    p_active: daten.aktiv,
    p_sort_order: undefined,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Buchungsart gespeichert." };
}

/**
 * Einen Zeitraum auf mehreren Plaetzen sperren.
 *
 * Zweistufig: der erste Aufruf ohne `verdraengen` bricht ab, sobald Buchungen
 * im Weg sind, und nennt ihre Zahl. Erst der zweite raeumt sie weg und
 * benachrichtigt die Betroffenen.
 */
export async function sperren(daten: {
  platzIds: string[];
  von: string;
  bis: string;
  artCode: string;
  grund: string;
  verdraengen: boolean;
}): Promise<AktionsErgebnis & { kollisionen?: number }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("create_blocking", {
    p_court_ids: daten.platzIds,
    p_von: daten.von,
    p_bis: daten.bis,
    p_type_code: daten.artCode,
    p_title: daten.grund,
    p_force: daten.verdraengen,
  });

  if (error) {
    const treffer = /^(\d+) Buchungen liegen/.exec(error.message);
    if (treffer) {
      return {
        ok: false,
        meldung: translateDbError(error),
        kollisionen: Number(treffer[1]),
      };
    }
    return { ok: false, meldung: translateDbError(error) };
  }

  frisch();
  const zeile = (data ?? [])[0];
  const angelegt = zeile?.created_count ?? 0;
  const verdraengt = zeile?.displaced_count ?? 0;

  return {
    ok: true,
    meldung:
      verdraengt > 0
        ? `${angelegt} Plätze gesperrt, ${verdraengt} Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.`
        : `${angelegt} ${angelegt === 1 ? "Platz" : "Plätze"} gesperrt.`,
  };
}

export async function serieBeenden(seriesId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("end_series", {
    p_series_id: seriesId,
    p_ab: undefined,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");

  const weg = typeof data === "number" ? data : 0;
  return {
    ok: true,
    meldung:
      weg > 0
        ? `Serie beendet. ${weg} künftige ${weg === 1 ? "Termin wurde" : "Termine wurden"} abgesagt.`
        : "Serie beendet. Es standen keine Termine mehr aus.",
  };
}

/**
 * Uhrzeit, Titel oder Enddatum einer Serie aendern.
 *
 * Zweistufig wie das Anlegen: der erste Aufruf ohne `verdraengen` bricht ab,
 * sobald fremde Buchungen in der neuen Lage liegen, und nennt ihre Zahl.
 */
export async function serieAendern(daten: {
  seriesId: string;
  startTime: string;
  endTime: string;
  titel: string;
  validTo: string | null;
  verdraengen: boolean;
}): Promise<AktionsErgebnis & { kollisionen?: number }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("update_series", {
    p_series_id: daten.seriesId,
    p_start_time: daten.startTime,
    p_end_time: daten.endTime,
    p_title: daten.titel,
    p_valid_to: daten.validTo ?? undefined,
    p_displace: daten.verdraengen,
  });

  if (error) {
    const treffer = /^(\d+) Termine kollidieren/.exec(error.message);
    if (treffer) {
      return { ok: false, meldung: translateDbError(error), kollisionen: Number(treffer[1]) };
    }
    return { ok: false, meldung: translateDbError(error) };
  }

  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");

  const zeile = (data ?? [])[0];
  const neu = zeile?.created_count ?? 0;
  const verdraengt = zeile?.displaced_count ?? 0;

  return {
    ok: true,
    meldung:
      verdraengt > 0
        ? `Serie geändert: ${neu} Termine neu angelegt, ${verdraengt} Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.`
        : `Serie geändert: ${neu} künftige ${neu === 1 ? "Termin steht" : "Termine stehen"} in der neuen Lage.`,
  };
}

// ---------------------------------------------------------------------------
// Serien
//
// Frueher lagen diese beiden in app/admin/serien/aktionen.ts, waehrend
// serieAendern und serieBeenden hier standen - dieselbe Sache in zwei Dateien.
// Seit Serien und Plaetze auf einer Seite stehen, stehen auch ihre Aktionen
// beieinander.
// ---------------------------------------------------------------------------

export interface Kollision {
  starts_at: string;
  ends_at: string;
  conflict_booking_id: string | null;
  conflict_member_name: string | null;
  conflict_kind: string | null;
}

/**
 * Vorschau: reine Leseoperation. Aendert nichts, auch nicht bei Konflikten.
 */
export async function serieVorschau(daten: {
  courtId: string;
  weekday: number;
  startTime: string;
  endTime: string;
  validFrom: string;
  validTo: string;
}): Promise<{ ok: boolean; meldung?: string; termine: Kollision[] }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("preview_series", {
    p_court_id: daten.courtId,
    p_weekday: daten.weekday,
    p_start_time: daten.startTime,
    p_end_time: daten.endTime,
    p_valid_from: daten.validFrom,
    p_valid_to: daten.validTo,
  });

  if (error) return { ok: false, meldung: translateDbError(error), termine: [] };
  return { ok: true, termine: (data ?? []) as Kollision[] };
}

/**
 * Anlegen. Ohne verdraengen bricht der Aufruf ab, sobald ein Termin kollidiert -
 * der Admin muss das Verdraengen also ausdruecklich bestaetigen.
 */
export async function serieAnlegen(daten: {
  courtId: string;
  bookingTypeCode: string;
  weekday: number;
  startTime: string;
  endTime: string;
  validFrom: string;
  validTo: string;
  title: string;
  verdraengen: boolean;
}) {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("create_series", {
    p_court_id: daten.courtId,
    p_booking_type_code: daten.bookingTypeCode,
    p_weekday: daten.weekday,
    p_start_time: daten.startTime,
    p_end_time: daten.endTime,
    p_valid_from: daten.validFrom,
    p_valid_to: daten.validTo,
    p_title: daten.title,
    p_displace: daten.verdraengen,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  const zeile = data?.[0];
  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");

  return {
    ok: true,
    meldung:
      `Serie angelegt: ${zeile?.created_count ?? 0} Termine` +
      (zeile?.displaced_count
        ? `, ${zeile.displaced_count} bestehende Buchungen verdrängt und die Betroffenen benachrichtigt.`
        : "."),
  };
}

// ---------------------------------------------------------------------------
// Sperrungen (Liste unter Plätze › Sperrungen)
// ---------------------------------------------------------------------------

/**
 * Eine Sperrung über mehrere Plätze aufheben. Jeder Platz ist eine eigene
 * Buchung; cancel_booking wie beim Aufheben im Plan, nacheinander. Scheitert
 * eine, sagt die Meldung, wie viele schon aufgehoben sind.
 */
export async function sperrungenAufheben(ids: string[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  let fertig = 0;
  for (const id of ids) {
    const { error } = await supabase.rpc("cancel_booking", { p_booking_id: id });
    if (error) {
      revalidatePath("/admin/plaetze");
      revalidatePath("/plan");
      const meldung = translateDbError(error);
      return { ok: false, meldung: fertig > 0 ? `${fertig} von ${ids.length} Plätzen freigegeben, dann: ${meldung}` : meldung };
    }
    fertig += 1;
  }
  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");
  return { ok: true, meldung: ids.length === 1 ? "Die Sperrung ist aufgehoben." : `Die Sperrung ist auf ${ids.length} Plätzen aufgehoben.` };
}
