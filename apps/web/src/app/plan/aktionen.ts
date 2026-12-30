"use server";

import { revalidatePath } from "next/cache";
import { partnerFilterAusEingabe, type PartnerFilter } from "@tcm/core";
import type { Belegung } from "@/components/Belegungsplan";
import type { Ergebnis } from "@/components/Rueckmeldung";
import { absage } from "@/lib/absage";
import { createServerSupabase } from "@/lib/supabase/server";

export type AktionsErgebnis = Ergebnis;

export async function buchen(formData: FormData): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const courtId = String(formData.get("courtId") ?? "");
  const startsAt = String(formData.get("startsAt") ?? "");
  const typ = String(formData.get("bookingType") ?? "einzel");
  const mitspieler = formData
    .getAll("mitspieler")
    .map(String)
    .filter((v) => v.length > 0);
  const gaeste = formData
    .getAll("gast")
    .map((v) => String(v).trim())
    .filter((v) => v.length > 0);
  const sucheMitspieler = formData.get("partnerWanted") === "1";

  if (!courtId || !startsAt) {
    return { ok: false, meldung: "Platz oder Zeitpunkt fehlt." };
  }

  // "Nur für …" zaehlt nur, wenn wirklich gesucht wird.
  let filter: PartnerFilter | null = null;
  if (sucheMitspieler) {
    const e = partnerFilterAusEingabe(
      String(formData.get("lkVon") ?? ""),
      String(formData.get("lkBis") ?? ""),
      String(formData.get("partnerFuer") ?? ""),
    );
    if (!e.ok) return { ok: false, meldung: e.meldung };
    filter = e.filter;
  }

  const { data, error } = await supabase.rpc("buchung_anlegen", {
    p_platz: courtId,
    p_beginn: startsAt,
    p_art: typ,
    p_mitspieler: mitspieler,
    p_gaeste: gaeste,
    p_sucht: sucheMitspieler,
    ...filterParameter(filter, "p_lk_von", "p_lk_bis", "p_fuer"),
  });

  if (error || !data) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return { ok: true, meldung: "Platz gebucht." };
}

/**
 * Tauscht die Mitspieler einer bestehenden Buchung komplett aus.
 *
 * Die Oberflaeche schickt den Zustand, den der Benutzer sieht - nicht einzelne
 * Zu- und Abgaenge. So sieht die Regelpruefung in der Datenbank immer die
 * fertige Besetzung, und ein halb angewendeter Tausch kann nicht entstehen.
 */
export async function mitspielerAendern(
  belegungId: string,
  personIds: string[],
  gaeste: string[],
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_mitspieler_setzen", {
    p_id: belegungId,
    p_mitspieler: personIds,
    p_gaeste: gaeste.map((g) => g.trim()).filter((g) => g.length > 0),
  });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return { ok: true, meldung: "Mitspieler aktualisiert." };
}

/**
 * Eine Buchung stornieren, wahlweise mit Grund.
 *
 * Der Grund landet in der Benachrichtigung an die Betroffenen. Storniert
 * jemand mit Platzrechten eine fremde Buchung, ist er praktisch Pflicht:
 * "Die Buchung wurde storniert." ohne jede Erklaerung ist genau die
 * Nachricht, die einen Anruf beim Vorstand ausloest.
 */
export async function stornieren(
  belegungId: string,
  grund?: string,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_stornieren", {
    p_id: belegungId,
    p_grund: grund?.trim() || undefined,
  });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return { ok: true, meldung: "Buchung storniert." };
}

/**
 * Ein einzelner Serientermin faellt aus.
 *
 * Nicht ueber stornieren(): serientermin_absagen verlangt, dass der Termin
 * wirklich zu einer Serie gehoert, und traegt einen sprechenden Grund ein. Wer
 * "Faellt diese Woche aus" drueckt, soll nicht versehentlich eine fremde
 * Platzbuchung abraeumen, weil er eine Zeile daneben getroffen hat.
 */
export async function serienterminAbsagen(
  belegungId: string,
  grund?: string,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("serientermin_absagen", {
    p_id: belegungId,
    p_grund: grund?.trim() || undefined,
  });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/admin/plaetze");
  return { ok: true, meldung: "Der Termin ist abgesagt." };
}

/** Zwei Stufen: Liegen Buchungen im Weg, kommt ihre Zahl zurueck, und erst mit `verdraengen` werden sie abgesagt. */
export type SperrErgebnis = Ergebnis & { kollisionen?: number };

/** Was eine Sperr-RPC sagt: "3 Buchungen liegen in diesem Zeitraum ..." als Zahl fuer die Rueckfrage, sonst, was verdraengt wurde. */
function sperrErgebnis(
  { data, error }: { data: { angelegt: number; verdraengt: number }[] | null; error: { code?: string; message: string } | null },
  was: (angelegt: number) => string,
): SperrErgebnis {
  const zeile = data?.[0];
  if (error || !zeile) {
    const n = Number(/^(\d+) Buchungen liegen/.exec(error?.message ?? "")?.[1] ?? 0);
    return n > 0 ? { ok: false, kollisionen: n, meldung: `Noch nichts geändert. ${n} ${n === 1 ? "Buchung liegt" : "Buchungen liegen"} im Weg.` } : absage(error);
  }
  revalidatePath("/plan");
  revalidatePath("/admin/plaetze");
  const n = zeile.verdraengt;
  return n > 0
    ? { ok: true, mehr: true, meldung: `${was(zeile.angelegt)}, ${n} ${n === 1 ? "Buchung" : "Buchungen"} verdrängt.` }
    : { ok: true, meldung: `${was(zeile.angelegt)}.` };
}

/** Einen Zeitraum direkt aus dem Belegungsplan sperren, mit derselben RPC wie die Platzverwaltung. Die Kategorie ist Pflicht, der Grund nicht. */
export async function stundeSperren(daten: {
  platzIds: string[];
  von: string;
  bis: string;
  artSchluessel: string;
  grund: string;
  verdraengen: boolean;
}): Promise<SperrErgebnis> {
  const supabase = await createServerSupabase();

  return sperrErgebnis(await supabase.rpc("sperrung_anlegen", {
    p_plaetze: daten.platzIds,
    p_von: daten.von,
    p_bis: daten.bis,
    p_art: daten.artSchluessel,
    p_titel: daten.grund.trim(),
    p_verdraengen: daten.verdraengen,
  }), (angelegt) => `${angelegt} ${angelegt === 1 ? "Platz" : "Plätze"} gesperrt`);
}

/**
 * Eine Sperrung aendern: Zeit, Plaetze, Kategorie und Grund (sperrung_aendern).
 *
 * Zweistufig wie das Sperren: liegen am neuen Ort Buchungen, kommt ihre Zahl
 * zurueck, und erst mit verdraengen werden sie abgesagt.
 */
export async function sperreAendern(daten: {
  belegungId: string;
  platzIds: string[];
  von: string;
  bis: string;
  artSchluessel: string;
  grund: string;
  verdraengen: boolean;
}): Promise<SperrErgebnis> {
  const supabase = await createServerSupabase();

  return sperrErgebnis(await supabase.rpc("sperrung_aendern", {
    p_id: daten.belegungId,
    p_plaetze: daten.platzIds,
    p_von: daten.von,
    p_bis: daten.bis,
    p_art: daten.artSchluessel,
    p_titel: daten.grund.trim(),
    p_verdraengen: daten.verdraengen,
  }), () => "Sperrung geändert");
}

/** Eine Sperrung aufheben (sperrung_aufheben). */
export async function sperreAufheben(belegungId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("sperrung_aufheben", { p_id: belegungId });
  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/admin/plaetze");
  return { ok: true, meldung: "Die Sperrung ist aufgehoben." };
}

/**
 * Sich selbst aus einer fremden Buchung austragen.
 *
 * Nicht ueber buchung_mitspieler_setzen: die gehoert dem Bucher und wuerde einem
 * Mitspieler erlauben, die ganze Besetzung umzuwerfen. buchung_austragen kennt nur
 * den eigenen Platz. Wer sich austraegt, storniert damit die ganze Buchung;
 * Bucher und uebrige Mitspieler werden benachrichtigt (Vereinsentscheidung
 * vom 02.11.2026).
 */
export async function austragen(belegungId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_austragen", { p_id: belegungId });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return { ok: true, mehr: true, meldung: "Du bist ausgetragen. Die Buchung ist storniert." };
}

/**
 * Nur die gesetzten Grenzen als Parameter. Was fehlt, ist in der Datenbank
 * null - und ohne Filter sieht der Aufruf genau aus wie vor dem Filter.
 */
function filterParameter<V extends string, B extends string, F extends string>(
  filter: PartnerFilter | null,
  von: V,
  bis: B,
  fuer: F,
): Partial<Record<V | B, number> & Record<F, string>> {
  if (!filter) return {};
  return {
    ...(filter.lkVon !== null ? { [von]: filter.lkVon } : {}),
    ...(filter.lkBis !== null ? { [bis]: filter.lkBis } : {}),
    ...(filter.fuer !== null ? { [fuer]: filter.fuer } : {}),
  } as Partial<Record<V | B, number> & Record<F, string>>;
}

/**
 * Die Buchung fuer andere oeffnen, wieder schliessen oder den Filter "Nur
 * für …" aendern. Nur der Bucher. buchung_suche_setzen setzt bei gesucht=true
 * den Filter jedes Mal neu; fehlende Grenzen heissen offen.
 */
export async function mitspielerSuchen(
  belegungId: string,
  gesucht: boolean,
  filter?: PartnerFilter,
  /** Die Suche war schon an, nur der Filter aendert sich. */
  nurFilter = false,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_suche_setzen", {
    p_id: belegungId,
    p_sucht: gesucht,
    ...filterParameter(gesucht ? (filter ?? null) : null, "p_lk_von", "p_lk_bis", "p_fuer"),
  });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return {
    ok: true,
    meldung: !gesucht
      ? "Die Buchung ist nicht mehr ausgeschrieben."
      : nurFilter
        ? "Die Suche ist angepasst."
        : "Die Buchung steht jetzt bei den offenen Spielen.",
  };
}

/**
 * Einer offenen Buchung beitreten.
 *
 * Nicht ueber buchung_mitspieler_setzen: die gehoert dem Bucher und wuerde einem
 * Fremden erlauben, dessen Besetzung umzuwerfen. buchung_mitspielen traegt nur den
 * Aufrufer ein - und nur, wenn die Buchung wirklich ausgeschrieben ist.
 */
export async function mitspielen(belegungId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_mitspielen", { p_id: belegungId });

  if (error) return absage(error);

  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  return { ok: true, meldung: "Du bist eingetragen. Viel Spaß!" };
}

/**
 * Eine Buchung auf einen anderen Platz oder eine andere Zeit legen.
 *
 * Nur mit Platzrechten; welche Ziele das Blatt anbietet, rechnet umsetzZiele
 * (@tcm/core), durchgesetzt wird alles in buchung_umsetzen. Der Grund steht in der
 * Nachricht an Bucher und Mitspieler - bei einer fremden Buchung verlangt ihn
 * die Oberflaeche, wie beim Storno.
 */
export async function umsetzen(
  belegungId: string,
  platzId: string,
  beginn: string,
  grund?: string,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("buchung_umsetzen", {
    p_id: belegungId,
    p_platz: platzId,
    p_beginn: beginn,
    p_grund: grund?.trim() || undefined,
  });

  if (error) return absage(error);

  // Die Buchung taucht womoeglich an einem anderen Tag wieder auf - und bei
  // Bucher und Mitspielern in deren Listen.
  revalidatePath("/plan");
  revalidatePath("/plan/spiele");
  revalidatePath("/plan/meine");
  revalidatePath("/plan/offen");
  return { ok: true, meldung: "Die Buchung ist umgesetzt." };
}

/**
 * Die Belegung eines Tages, ohne die Seite neu zu laden: fuer das Umsetzen auf
 * einen anderen Tag, dessen freie Zeiten der Plan nicht kennt, und zum
 * Nachsehen, wenn eine Antwort ausblieb.
 */
export async function belegungAm(tag: string): Promise<AktionsErgebnis & { belegung?: Belegung[] }> {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(tag)) return { ok: false, meldung: "Ungültiger Tag." };

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("tagesplan", { p_tag: tag });
  if (error || !data) return absage(error);

  return { ok: true, meldung: "", belegung: data };
}
