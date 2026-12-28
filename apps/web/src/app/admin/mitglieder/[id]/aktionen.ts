"use server";

import { revalidatePath } from "next/cache";
import { lkNormalisieren, rollenLabel, translateDbError, type Rolle } from "@tcm/core";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
  /** Die Meldung sagt mehr als „hat geklappt“ und bleibt deshalb stehen, statt nur einer Kapsel im Knopf. */
  mehr?: boolean;
}

/** Alle Seiten, die eine geänderte Person betreffen. */
function neuLaden(id: string) {
  revalidatePath(`/admin/mitglieder/${id}`);
  revalidatePath("/admin/mitglieder");
}

/** Schlüssel und Pfand: dazu die Liste der Hinweise, die Aufgaben und die Forderungen. */
function schluesselNeuLaden(id: string) {
  neuLaden(id);
  revalidatePath("/admin/mitglieder/pfand");
  revalidatePath("/admin");
  revalidatePath("/admin/finanzen", "layout");
}

/** Felder, die an der Mitgliedschaft hängen (mitgliedschaft_aendern), nicht an der Person. */
const MITGLIEDSCHAFT_FELDER = new Set(["nummer", "beginn", "spielrecht", "spielrecht_seit", "notizen"]);

/** Die geänderten Felder aus den Paaren wert:/alt: (Muster aus EinstellungsGruppe). */
function geaendert(formData: FormData): Record<string, string> {
  const patch: Record<string, string> = {};
  for (const [name, wert] of formData.entries()) {
    if (!name.startsWith("wert:")) continue;
    const feld = name.slice("wert:".length);
    const neu = String(wert);
    if (neu === String(formData.get(`alt:${feld}`) ?? "")) continue;
    patch[feld] = neu;
  }
  return patch;
}

/**
 * Geänderte Stammdaten speichern.
 *
 * Die Felder tragen die Präfixe `wert:` und `alt:`; geschickt wird nur das
 * Geänderte, das hält das Protokoll frei von leeren Einträgen. Was zur
 * Person gehört, geht an person_aendern_verwaltung, Spielrecht und Nummer an
 * mitgliedschaft_aendern (verstecktes Feld `mitgliedschaft`), die E-Mail an
 * den Anmeldedienst, der Person und Anmeldung zugleich ändert.
 */
export async function stammdatenSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const id = String(formData.get("person") ?? "");
  if (!id) return { ok: false, meldung: "Keine Person angegeben." };
  const mitgliedschaft = String(formData.get("mitgliedschaft") ?? "");

  const patch = geaendert(formData);
  if (Object.keys(patch).length === 0) return { ok: false, meldung: "Nichts geändert." };

  // Die LK einheitlich als "LK14,5" - offene_spiele muss sie lesen können.
  if (typeof patch.lk === "string") {
    const lk = lkNormalisieren(patch.lk);
    if (!lk.ok) return { ok: false, meldung: lk.meldung };
    patch.lk = lk.wert ?? "";
  }

  // Die E-Mail zuerst: Scheitert sie, ist gar nichts gespeichert.
  let emailGespeichert = false;
  let hinweis: string | undefined;
  if (typeof patch.email === "string") {
    const e = await anmeldedienst({ aktion: "email_aendern", personId: id, email: patch.email });
    if (!e.ok) {
      if (e.teilweise) neuLaden(id);
      return { ok: false, meldung: e.meldung };
    }
    emailGespeichert = true;
    hinweis = e.hinweis;
    delete patch.email;
  }

  const person: Record<string, string> = {};
  const ms: Record<string, string> = {};
  for (const [feld, wert] of Object.entries(patch)) (MITGLIEDSCHAFT_FELDER.has(feld) ? ms : person)[feld] = wert;

  if (Object.keys(ms).length > 0 && !mitgliedschaft) {
    return { ok: false, meldung: "Ohne Mitgliedschaft gibt es kein Spielrecht und keine Nummer." };
  }

  const supabase = await createServerSupabase();
  const fehler = async () => {
    if (Object.keys(person).length > 0) {
      const { error } = await supabase.rpc("person_aendern_verwaltung", { p_person_id: id, p_aenderung: person });
      if (error) return error;
    }
    if (Object.keys(ms).length > 0) {
      const { error } = await supabase.rpc("mitgliedschaft_aendern", { p_id: mitgliedschaft, p_aenderung: ms });
      if (error) return error;
    }
    return null;
  };
  const error = await fehler();

  neuLaden(id);
  if (error) {
    // Die Adresse ist da schon durch; das muss in der Meldung stehen (B20).
    const grund = translateDbError(error);
    return {
      ok: false,
      meldung: emailGespeichert
        ? `Die E-Mail-Adresse ist gespeichert, die übrigen Änderungen nicht: ${grund}${hinweis ? ` ${hinweis}` : ""}`
        : grund,
    };
  }
  return hinweis ? { ok: true, meldung: `Gespeichert. ${hinweis}`, mehr: true } : { ok: true, meldung: "Gespeichert." };
}

export async function rolleSetzen(id: string, rolle: Rolle, erteilen: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("rolle_setzen", { p_person_id: id, p_rolle: rolle, p_erteilt: erteilen });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  const label = rollenLabel(rolle);
  return { ok: true, meldung: erteilen ? `${label} vergeben.` : `${label} entzogen.` };
}

/** Das Ende einer Mitgliedschaft eintragen (mitgliedschaft_beenden). Liegt es vor heute, vollzieht die Datenbank den Austritt. */
export async function mitgliedschaftBeenden(formData: FormData): Promise<AktionsErgebnis> {
  const id = String(formData.get("person") ?? "");
  const mitgliedschaft = String(formData.get("mitgliedschaft") ?? "");
  const ende = String(formData.get("ende") ?? "");
  const grund = String(formData.get("grund") ?? "").trim();

  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mitgliedschaft_beenden", {
    p_id: mitgliedschaft,
    p_ende: ende,
    p_grund: grund || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Das Ende ist eingetragen. Offene Forderungen bleiben bestehen.", mehr: true };
}

/** Ein eingetragenes Ende wieder aufheben, solange der Austritt nicht vollzogen ist. */
export async function mitgliedschaftEndeAufheben(id: string, mitgliedschaft: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mitgliedschaft_ende_aufheben", { p_id: mitgliedschaft });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Das Ende ist aufgehoben. Die Mitgliedschaft läuft weiter." };
}

/** Eine eingereichte Kündigung bestätigen (kuendigung_bestaetigen). Die Person bekommt eine Nachricht. */
export async function kuendigungBestaetigen(id: string, mitgliedschaft: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("kuendigung_bestaetigen", { p_mitgliedschaft_id: mitgliedschaft });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Kündigung bestätigt." };
}

/**
 * Das Konto einer Person löschen (konto_loeschen_verwaltung). Die Datenbank
 * prüft, was dagegen spricht (laufende Mitgliedschaft, offene Forderungen
 * …), und meldet es; sonst anonymisiert sie die Person samt
 * Anmeldung. Der getippte Nachname ist nur die Rückfrage der Oberfläche.
 */
export async function kontoLoeschen(id: string, grund: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("konto_loeschen_verwaltung", { p_person_id: id, p_grund: grund.trim() || undefined });
  if (error) return { ok: false, meldung: translateDbError(error) };

  neuLaden(id);
  return { ok: true, meldung: "Das Konto ist gelöscht." };
}

/** Eine Notiz für den Vorstand anlegen (notiz_anlegen). Jede Notiz ist ein eigener Eintrag mit Verfasser und Zeit. */
export async function notizAnhaengen(id: string, text: string): Promise<AktionsErgebnis> {
  const notiz = text.trim();
  if (!notiz) return { ok: false, meldung: "Erst eine Notiz schreiben." };
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("notiz_anlegen", { p_person_id: id, p_text: notiz });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden(id);
  return { ok: true, meldung: "Notiz gespeichert." };
}

/** Eine einzelne Notiz löschen (notiz_loeschen). */
export async function notizLoeschen(personId: string, notizId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("notiz_loeschen", { p_id: notizId });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden(personId);
  return { ok: true, meldung: "Notiz gelöscht." };
}

/** Merkmal einer Person setzen, als Verwaltung (merkmal_setzen_verwaltung). Für MerkmaleKarte mit bind(null, id). */
export async function merkmalSetzenVerwaltung(
  id: string,
  code: string,
  option?: string,
  textwert?: string,
): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmal_setzen_verwaltung", {
    p_person_id: id,
    p_code: code,
    p_option: option || undefined,
    p_textwert: textwert || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden(id);
  return { ok: true, meldung: "Gespeichert." };
}

/** Merkmal einer Person entfernen, als Verwaltung (merkmal_entfernen_verwaltung). */
export async function merkmalEntfernenVerwaltung(id: string, code: string, option?: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmal_entfernen_verwaltung", {
    p_person_id: id,
    p_code: code,
    p_option: option || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden(id);
  return { ok: true, meldung: "Entfernt." };
}

/**
 * Eine ausgetretene Person wieder aufnehmen (mitgliedschaft_anlegen, Teil 21,
 * S1): neue Mitgliedschaft mit neuer Nummer ab dem Beginn und mit
 * Beitragsart. Die alte Mitgliedschaft bleibt, wie sie ist.
 */
export async function wiederAufnehmen(id: string, beginn: string, beitragsartId: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("mitgliedschaft_anlegen", {
    p_person_id: id,
    p_beginn: beginn,
    p_beitragsart_id: beitragsartId,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  neuLaden(id);
  return { ok: true, meldung: "Wieder aufgenommen." };
}

/**
 * Einen Schlüssel ausgeben (schluessel_setzen). Die Datenbank fordert dabei
 * das Pfand; mit `pfandVorApp` nicht, dann war es schon vor der App bezahlt.
 */
export async function schluesselAusgeben(id: string, mitgliedschaft: string, pfandVorApp: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("schluessel_setzen", {
    p_mitgliedschaft_id: mitgliedschaft, p_schluessel: true, p_ohne_forderung: pfandVorApp,
  });
  // Auch nach einer Ablehnung: Dann war der Bildschirm veraltet.
  schluesselNeuLaden(id);
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "Schlüssel ausgegeben." };
}

/** Den Schlüssel zurücknehmen; was mit dem Pfand geschieht, entscheidet die Datenbank. */
export async function schluesselZuruecknehmen(id: string, mitgliedschaft: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("schluessel_setzen", { p_mitgliedschaft_id: mitgliedschaft, p_schluessel: false });
  // Auch nach einer Ablehnung: Dann war der Bildschirm veraltet.
  schluesselNeuLaden(id);
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "Schlüssel zurückgenommen." };
}

/**
 * Den Hinweis zum Schlüsselpfand abhaken (pfand_erledigen). `art` ist der
 * gezeigte Hinweis: Verlangt er inzwischen etwas anderes, lehnt die Datenbank
 * ab, und die Seite zeigt den neuen Stand.
 */
export async function pfandAbhaken(id: string, mitgliedschaft: string, art: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("pfand_erledigen", { p_mitgliedschaft_id: mitgliedschaft, p_art: art });
  schluesselNeuLaden(id);
  if (error) return { ok: false, meldung: translateDbError(error) };
  return { ok: true, meldung: "Hinweis abgehakt." };
}
