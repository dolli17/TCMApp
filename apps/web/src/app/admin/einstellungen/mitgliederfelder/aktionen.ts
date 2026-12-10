"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, type Enums } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

type Wertart = Enums<"wertart">;
const WERTARTEN: readonly Wertart[] = ["liste", "text", "datum", "ja_nein", "zahl"];

/**
 * Ein Merkmal anlegen oder ändern – samt Werteliste in einem Zug.
 *
 * Die Liste kommt als eine Zeile je Wert aus einem Textfeld: `wert = Anzeige`
 * oder nur `wert`. Das ist die schlichteste Form, die eine Werteliste
 * bearbeitbar macht, ohne eine eigene Tabellenoberfläche zu bauen.
 */
export async function merkmalSpeichern(formData: FormData): Promise<AktionsErgebnis> {
  const text = (name: string) => String(formData.get(name) ?? "").trim();
  const an = (name: string) => formData.get(name) === "on";

  const code = text("code");
  const roh = text("wertart") as Wertart;
  const art: Wertart = WERTARTEN.includes(roh) ? roh : "liste";

  // Schlüssel, Name und Zweck prüft merkmalsart_speichern mit eigenen Sätzen.
  const supabase = await createServerSupabase();

  const { data: id, error } = await supabase.rpc("merkmalsart_speichern", {
    p_code: code,
    p_name: text("name"),
    p_beschreibung: text("beschreibung"),
    p_wertart: art,
    p_mehrfach: an("mehrfach"),
    p_selbst_aenderbar: an("selbst_aenderbar"),
    p_einwilligung: an("einwilligung"),
    p_aktiv: !an("stillgelegt"),
    p_reihenfolge: Number(text("reihenfolge")) || 0,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  // Werteliste nur bei Auswahl-Merkmalen.
  if (art === "liste" && id) {
    const optionen = text("optionen")
      .split("\n")
      .map((zeile) => zeile.trim())
      .filter(Boolean)
      .map((zeile) => {
        const [wert, ...rest] = zeile.split("=");
        const w = (wert ?? "").trim();
        const bezeichnung = rest.join("=").trim();
        return { wert: w, bezeichnung: bezeichnung || w };
      })
      .filter((o) => o.wert.length > 0);

    const { error: fehler } = await supabase.rpc("merkmalsoptionen_setzen", {
      p_merkmalsart_id: id,
      p_optionen: optionen,
    });

    if (fehler) return { ok: false, meldung: translateDbError(fehler) };
  }

  revalidatePath("/admin/einstellungen/mitgliederfelder");
  return { ok: true, meldung: `„${text("name")}" gespeichert.` };
}

/**
 * Ein Merkmal löschen.
 *
 * Geht nur, solange niemand einen Wert dazu hat – die Datenbank weist es sonst
 * ab und nennt die Zahl. Gedacht ist das für den versehentlich angelegten
 * Eintrag, dessen Schlüssel sich nachträglich nicht mehr ändern lässt.
 */
export async function merkmalLoeschen(code: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();
  const { error } = await supabase.rpc("merkmalsart_loeschen", { p_code: code });

  if (error) return { ok: false, meldung: translateDbError(error) };

  revalidatePath("/admin/einstellungen/mitgliederfelder");
  return { ok: true, meldung: "Merkmal gelöscht." };
}
