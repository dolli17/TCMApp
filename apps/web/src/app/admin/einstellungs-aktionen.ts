"use server";

import { revalidatePath } from "next/cache";
import {
  ANMELDEDIENST_TEXT, einstellungenAenderung, thekePasswortPruefen, translateDbError,
  type EinstellungsEingabeWert, type Json,
} from "@tcm/core";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { EINSTELLUNG_SPALTEN } from "@/lib/einstellungen";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

function auffrischen() {
  // Die Werte stehen bei ihrem Gegenstand, also auf mehreren Seiten der
  // Einstellungen. /admin frischt den ganzen Zweig auf; /plan und
  // /verein/getraenke, weil dort die Zeiten und das Storno-Fenster wirken.
  revalidatePath("/admin", "layout");
  revalidatePath("/plan");
  revalidatePath("/verein/getraenke");
}

/**
 * Die Eingaben einer Karte als Werte je Schlüssel, wie der Kern sie prüft.
 *
 * Die Felder kommen in fünf Formen (EinstellungsGruppe, BuchungsRegeln):
 * `wert:` als Text, `euro:` als Eurobetrag für einen Wert in Cent,
 * `schalter:` als Marke für Ja/Nein (angehakt kommt dazu `an:`) und `liste:`
 * als Marke für eine Liste, deren angehakte Werte als `art:` kommen – ein
 * leeres Häkchenfeld schickt sonst gar nichts. `kommas:` ist eine freie
 * Liste, durch Kommas getrennt. `alt:` und `typ:` aus älteren
 * Formularen werden nicht mehr gebraucht: Was sich geändert hat und welche
 * Art ein Wert hat, steht in der Tabelle.
 */
function eingabenAus(formData: FormData): Record<string, EinstellungsEingabeWert> {
  const eingaben: Record<string, EinstellungsEingabeWert> = {};
  for (const [feld, roh] of formData.entries()) {
    const wert = String(roh);
    if (feld.startsWith("wert:")) eingaben[feld.slice("wert:".length)] = wert;
    else if (feld.startsWith("euro:")) eingaben[feld.slice("euro:".length)] = wert;
    else if (feld.startsWith("schalter:")) {
      const schluessel = feld.slice("schalter:".length);
      eingaben[schluessel] = formData.has(`an:${schluessel}`);
    } else if (feld.startsWith("liste:")) {
      const schluessel = feld.slice("liste:".length);
      eingaben[schluessel] = formData.getAll(`art:${schluessel}`).map(String);
    } else if (feld.startsWith("kommas:")) {
      // Eine freie Liste ohne feste Werte, durch Kommas getrennt
      eingaben[feld.slice("kommas:".length)] = wert.split(",").map((t) => t.trim()).filter(Boolean);
    }
  }
  return eingaben;
}

/**
 * Speichert alle geänderten Werte einer Karte in einem Zug.
 *
 * Der Kern prüft vor (einstellungenAenderung: Art, Grenzen, IBAN, Öffnung
 * vor Schluss) und baut das Objekt nur mit dem, was sich geändert hat.
 * einstellungen_setzen speichert alles oder nichts; ein unsinniger Wert
 * hält deshalb die ganze Karte auf.
 */
export async function einstellungenSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const eingaben = eingabenAus(formData);
  const schluessel = Object.keys(eingaben);
  if (schluessel.length === 0) return { ok: false, meldung: "Nichts zu speichern." };

  const supabase = await createServerSupabase();
  const { data: zeilen, error: lesefehler } = await supabase
    .from("einstellungen")
    .select(EINSTELLUNG_SPALTEN)
    // Öffnung und Schluss immer beide, damit der Kern ihre Reihenfolge prüft
    .in("schluessel", [...new Set([...schluessel, "buchung.oeffnung", "buchung.schluss"])]);
  if (lesefehler) return { ok: false, meldung: translateDbError(lesefehler) };

  const { werte, fehler } = einstellungenAenderung(zeilen ?? [], eingaben);
  if (fehler.length > 0) {
    return { ok: false, meldung: `${fehler.map((f) => f.meldung).join(" ")} Nichts wurde gespeichert.` };
  }
  if (Object.keys(werte).length === 0) return { ok: true, meldung: "Keine Änderungen." };

  const { error } = await supabase.rpc("einstellungen_setzen", { p_werte: werte as Json });
  if (error) return { ok: false, meldung: `${translateDbError(error)} Nichts wurde gespeichert.` };

  auffrischen();
  return { ok: true, meldung: "Einstellungen gespeichert." };
}

/**
 * Welche Benachrichtigung zusätzlich per E-Mail oder Push geht
 * (benachrichtigungsarten). Je Art kommen `art:<art>` als Marke mit dem
 * bisherigen Stand (`mail,push` als "1"/"0") und angehakt `mail:<art>`
 * bzw. `push:<art>`. Gespeichert wird nur, was sich geändert hat, je Art mit
 * benachrichtigungsart_setzen; eine Pflichtmail lehnt die Datenbank ab.
 */
export async function benachrichtigungenSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const aenderungen: { art: string; mail: boolean; push: boolean }[] = [];
  for (const [feld, roh] of formData.entries()) {
    if (!feld.startsWith("art:")) continue;
    const art = feld.slice("art:".length);
    const [mailVorher, pushVorher] = String(roh).split(",");
    const mail = formData.has(`mail:${art}`);
    const push = formData.has(`push:${art}`);
    if (mail !== (mailVorher === "1") || push !== (pushVorher === "1")) aenderungen.push({ art, mail, push });
  }
  if (aenderungen.length === 0) return { ok: true, meldung: "Keine Änderungen." };

  const supabase = await createServerSupabase();
  let gespeichert = 0;
  for (const a of aenderungen) {
    const { error } = await supabase.rpc("benachrichtigungsart_setzen", { p_art: a.art, p_mail: a.mail, p_push: a.push });
    if (error) {
      if (gespeichert > 0) auffrischen();
      const stand = gespeichert > 0
        ? `${gespeichert} von ${aenderungen.length} Änderungen sind gespeichert, die übrigen nicht.`
        : "Nichts wurde gespeichert.";
      return { ok: false, meldung: `${translateDbError(error)} ${stand}` };
    }
    gespeichert += 1;
  }

  auffrischen();
  return { ok: true, meldung: "Benachrichtigungen gespeichert." };
}

// ---------------------------------------------------------------------------
// Thekengeräte
// ---------------------------------------------------------------------------

function thekeAuffrischen() {
  revalidatePath("/admin/einstellungen/theke");
}

/**
 * Ein Thekengerät anlegen: Der Anmeldedienst legt das Konto an und macht es
 * mit kiosk_geraet_anlegen zum Gerät. Das Passwort wählt der Vorstand; es
 * wird nirgends gespeichert und nicht gezeigt.
 */
export async function thekeAnlegen(daten: {
  name: string;
  ort: string;
  email: string;
  passwort: string;
}): Promise<AktionsErgebnis> {
  const name = daten.name.trim();
  const email = daten.email.trim();
  if (!name || !email) return { ok: false, meldung: ANMELDEDIENST_TEXT.unvollstaendig };
  const kurz = thekePasswortPruefen(daten.passwort);
  if (kurz) return { ok: false, meldung: kurz };

  const antwort = await anmeldedienst({
    aktion: "theke_anlegen",
    email,
    passwort: daten.passwort,
    name,
    ort: daten.ort.trim() || null,
  });
  if (antwort.ok) thekeAuffrischen();
  return { ok: antwort.ok, meldung: antwort.meldung };
}

/** Neues Passwort für das Konto eines Thekengeräts. */
export async function thekePasswortSetzen(geraetId: string, passwort: string): Promise<AktionsErgebnis> {
  const kurz = thekePasswortPruefen(passwort);
  if (kurz) return { ok: false, meldung: kurz };
  const antwort = await anmeldedienst({ aktion: "theke_passwort", geraetId, passwort });
  return { ok: antwort.ok, meldung: antwort.meldung };
}

/** Name und Ort eines Thekengeräts. */
export async function thekeSpeichern(id: string, name: string, ort: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("kiosk_geraet_speichern", {
    p_id: id,
    p_name: name.trim(),
    p_ort: ort.trim() || undefined,
  });
  if (error) return { ok: false, meldung: translateDbError(error) };
  thekeAuffrischen();
  return { ok: true, meldung: "Thekengerät gespeichert." };
}

/** Stilllegen und wieder einschalten. Ein stillgelegtes Gerät ist keine Theke mehr. */
export async function thekeAktivSetzen(id: string, aktiv: boolean): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("kiosk_geraet_aktiv_setzen", { p_id: id, p_aktiv: aktiv });
  if (error) return { ok: false, meldung: translateDbError(error) };
  thekeAuffrischen();
  return { ok: true, meldung: aktiv ? "Thekengerät ist wieder eingeschaltet." : "Thekengerät stillgelegt." };
}
