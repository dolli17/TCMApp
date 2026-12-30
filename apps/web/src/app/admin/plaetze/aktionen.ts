"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, VERBINDUNGSFEHLER_TEXT, type Database } from "@tcm/core";

type Belegungssorte = Database["public"]["Enums"]["belegungssorte"];
import type { Ergebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

/**
 * Alles Schreibende an Plaetzen und Belegungsarten laeuft ueber RPCs.
 *
 * Auf plaetze, belegungsarten und belegungen gibt es nur "grant select" -
 * auch fuer volle Rechte. Ein direktes supabase.from("plaetze").update(...)
 * scheitert deshalb an der Berechtigung, nicht an der Regel.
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

  const { error } = await supabase.rpc("platz_speichern", {
    // Beim Anlegen gibt es noch keine Id. Der generierte Typ kennt nur string,
    // die Funktion selbst nimmt null als "neu anlegen" - deshalb hier explizit.
    p_id: daten.id as string,
    p_name: daten.name,
    p_kurzname: daten.kurzname,
    p_zusatz: daten.zusatz,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: daten.id ? "Platz gespeichert." : "Platz angelegt." };
}

export async function platzUmschalten(id: string, aktiv: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("platz_aktiv_setzen", {
    p_id: id,
    p_aktiv: aktiv,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  // Die RPC gibt zurueck, wie viele kuenftige Buchungen auf dem Platz haengen.
  // Sie werden bewusst nicht mitstorniert - der Vorstand soll sie sehen und
  // selbst entscheiden, statt zwanzig Leuten wortlos den Platz zu nehmen.
  const offen: number = typeof data === "number" ? data : 0;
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

  const { error } = await supabase.rpc("plaetze_sortieren", { p_ids: ids });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Reihenfolge gespeichert." };
}

export async function buchungsartSpeichern(daten: {
  schluessel: string;
  name: string;
  sorte: Belegungssorte;
  dauer: number;
  minSpieler: number;
  maxSpieler: number;
  brauchtPartner: boolean;
  zaehltAufKontingent: boolean;
  aktiv: boolean;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("belegungsart_speichern", {
    p_schluessel: daten.schluessel,
    p_name: daten.name,
    p_sorte: daten.sorte,
    p_dauer_minuten: daten.dauer,
    p_min_spieler: daten.minSpieler,
    p_max_spieler: daten.maxSpieler,
    p_mitspieler_pflicht: daten.brauchtPartner,
    p_zaehlt_kontingent: daten.zaehltAufKontingent,
    p_aktiv: daten.aktiv,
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
  artSchluessel: string;
  grund: string;
  verdraengen: boolean;
}): Promise<AktionsErgebnis & { kollisionen?: number }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("sperrung_anlegen", {
    p_plaetze: daten.platzIds,
    p_von: daten.von,
    p_bis: daten.bis,
    p_art: daten.artSchluessel,
    p_titel: daten.grund,
    p_verdraengen: daten.verdraengen,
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
  const angelegt = zeile?.angelegt ?? 0;
  const verdraengt = zeile?.verdraengt ?? 0;

  return {
    ok: true,
    meldung:
      verdraengt > 0
        ? `${angelegt} Plätze gesperrt, ${verdraengt} Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.`
        : `${angelegt} ${angelegt === 1 ? "Platz" : "Plätze"} gesperrt.`,
  };
}

/** `angekuendigt`: wie viele Termine der Knopf genannt hat. */
export async function serieBeenden(serieId: string, angekuendigt: number): Promise<Ergebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("serie_beenden", { p_id: serieId });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");

  const weg: number = typeof data === "number" ? data : 0;
  return {
    ok: true,
    meldung:
      weg > 0
        ? `Serie beendet. ${weg} künftige ${weg === 1 ? "Termin wurde" : "Termine wurden"} abgesagt.`
        : "Serie beendet. Es standen keine Termine mehr aus.",
    mehr: true,
    sofort: weg === 0 || weg !== angekuendigt,
  };
}

/**
 * Uhrzeit, Titel oder Enddatum einer Serie aendern.
 *
 * Zweistufig wie das Anlegen: der erste Aufruf ohne `verdraengen` bricht ab,
 * sobald fremde Buchungen in der neuen Lage liegen, und nennt ihre Zahl.
 */
export async function serieAendern(daten: {
  serieId: string;
  beginn: string;
  ende: string;
  titel: string;
  gueltigBis: string | null;
  /** Wie viele Buchungen der Knopf genannt hat; null: keine verdrängen. */
  verdraengen: number | null;
}): Promise<Ergebnis & { kollisionen?: number }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("serie_aendern", {
    p_id: daten.serieId,
    p_beginn: daten.beginn,
    p_ende: daten.ende,
    p_titel: daten.titel,
    p_gueltig_bis: daten.gueltigBis ?? undefined,
    p_verdraengen: daten.verdraengen !== null,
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
  const neu = zeile?.angelegt ?? 0;
  const verdraengt = zeile?.verdraengt ?? 0;

  return {
    ok: true,
    meldung:
      verdraengt > 0
        ? `Serie geändert: ${neu} Termine neu angelegt, ${verdraengt} Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.`
        : `Serie geändert: ${neu} künftige ${neu === 1 ? "Termin steht" : "Termine stehen"} in der neuen Lage.`,
    mehr: true,
    sofort: neu === 0 || verdraengt !== (daten.verdraengen ?? 0),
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

/** Ein Termin aus serie_vorschau; belegung_id ist gesetzt, wenn dort schon etwas liegt. */
export type Kollision = Database["public"]["Functions"]["serie_vorschau"]["Returns"][number];

/**
 * Vorschau: reine Leseoperation. Aendert nichts, auch nicht bei Konflikten.
 */
export async function serieVorschau(daten: {
  platzId: string;
  wochentag: number;
  beginn: string;
  ende: string;
  gueltigAb: string;
  gueltigBis: string;
}): Promise<{ ok: boolean; meldung?: string; termine: Kollision[] }> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("serie_vorschau", {
    p_platz: daten.platzId,
    p_wochentag: daten.wochentag,
    p_beginn: daten.beginn,
    p_ende: daten.ende,
    p_gueltig_ab: daten.gueltigAb,
    p_gueltig_bis: daten.gueltigBis,
  });

  if (error) return { ok: false, meldung: translateDbError(error), termine: [] };
  return { ok: true, termine: data ?? [] };
}

/**
 * Anlegen. Ohne verdraengen bricht der Aufruf ab, sobald ein Termin kollidiert -
 * der Admin muss das Verdraengen also ausdruecklich bestaetigen.
 */
export async function serieAnlegen(daten: {
  platzId: string;
  artSchluessel: string;
  wochentag: number;
  beginn: string;
  ende: string;
  gueltigAb: string;
  gueltigBis: string;
  titel: string;
  verdraengen: boolean;
}) {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("serie_anlegen", {
    p_platz: daten.platzId,
    p_art: daten.artSchluessel,
    p_wochentag: daten.wochentag,
    p_beginn: daten.beginn,
    p_ende: daten.ende,
    p_gueltig_ab: daten.gueltigAb,
    p_gueltig_bis: daten.gueltigBis,
    p_titel: daten.titel,
    p_verdraengen: daten.verdraengen,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  const zeile = data?.[0];
  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");

  return {
    ok: true,
    meldung:
      `Serie angelegt: ${zeile?.angelegt ?? 0} Termine` +
      (zeile?.verdraengt
        ? `, ${zeile.verdraengt} bestehende Buchungen verdrängt und die Betroffenen benachrichtigt.`
        : "."),
  };
}

// ---------------------------------------------------------------------------
// Sperrungen (Liste unter Plätze › Sperrungen)
// ---------------------------------------------------------------------------

/**
 * Eine Sperrung über mehrere Plätze aufheben. Jeder Platz ist eine eigene
 * Belegung; sperrung_aufheben wie beim Aufheben im Plan, nacheinander. Scheitert
 * eine, sagt die Meldung, wie viele schon aufgehoben sind.
 */
export async function sperrungenAufheben(ids: string[]): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  let fertig = 0;
  for (const id of ids) {
    const { error } = await supabase.rpc("sperrung_aufheben", { p_id: id });
    if (error) {
      revalidatePath("/admin/plaetze");
      revalidatePath("/plan");
      const nein = absage(error);
      // Ohne Antwort weiß niemand, wie viele es sind: Das sagt die neu geladene Liste.
      if (fertig > 0 && nein.meldung !== VERBINDUNGSFEHLER_TEXT) nein.meldung = `${fertig} von ${ids.length} Plätzen freigegeben, dann: ${nein.meldung}`;
      return nein;
    }
    fertig += 1;
  }
  revalidatePath("/admin/plaetze");
  revalidatePath("/plan");
  return { ok: true, meldung: ids.length === 1 ? "Die Sperrung ist aufgehoben." : `Die Sperrung ist auf ${ids.length} Plätzen aufgehoben.` };
}
