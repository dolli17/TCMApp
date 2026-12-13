"use server";

import { revalidatePath } from "next/cache";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
}

function frisch() {
  revalidatePath("/admin/arbeitsdienst");
  revalidatePath("/admin/einstellungen/arbeitsdienst");
  revalidatePath("/admin/finanzen");
  revalidatePath("/konto");
}

/** Stunden von Hand (arbeitsstunden_eintragen); sie zählen sofort, eingetragen hat sie die Verwaltung. */
export async function stundenEintragen(daten: {
  personId: string;
  stunden: number;
  amTag: string;
  beschreibung: string;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("arbeitsstunden_eintragen", {
    p_person: daten.personId,
    p_stunden: daten.stunden,
    p_tag: daten.amTag,
    p_beschreibung: daten.beschreibung,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: `${daten.stunden} Stunden eingetragen.` };
}

export async function stundenEntfernen(id: string): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("arbeitsstunden_loeschen", { p_id: id });
  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return { ok: true, meldung: "Der Eintrag ist entfernt." };
}

/** Das Soll einer Beitragsart ab einem Jahr (arbeitsdienst_regel_speichern), dazu das Soll im ersten Jahr. */
export async function sollStundenSetzen(daten: {
  artId: string;
  jahr: number;
  stunden: number;
  ersteJahr: number;
}): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { error } = await supabase.rpc("arbeitsdienst_regel_speichern", {
    p_beitragsart: daten.artId,
    p_gueltig_ab_jahr: daten.jahr,
    p_pflichtstunden: daten.stunden,
    p_pflichtstunden_erstes_jahr: daten.ersteJahr,
  });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();
  return {
    ok: true,
    meldung:
      daten.stunden === 0
        ? "Diese Beitragsart leistet keinen Arbeitsdienst mehr."
        : `Soll auf ${daten.stunden} Stunden gesetzt.`,
  };
}

/**
 * Das Jahr abrechnen.
 *
 * Die folgenreichste Aktion des Arbeitsdienstes: sie friert Soll, Ist und
 * Stundensatz ein und macht aus fehlenden Stunden Geld. Danach lässt sich für
 * dieses Jahr nichts mehr nachtragen.
 */
export async function jahrAbrechnen(jahr: number): Promise<AktionsErgebnis> {
  const supabase = await createServerSupabase();

  const { data, error } = await supabase.rpc("arbeitsdienst_abrechnen", { p_jahr: jahr });

  if (error) return { ok: false, meldung: translateDbError(error) };

  frisch();

  const z = data?.[0];
  const anzahl = z?.abgerechnet ?? 0;
  if (anzahl === 0) {
    return { ok: true, meldung: "Es gab nichts abzurechnen." };
  }

  return {
    ok: true,
    meldung: `${anzahl} ${anzahl === 1 ? "Mitglied" : "Mitglieder"} abgerechnet, ${
      z?.forderungen ?? 0
    } ${(z?.forderungen ?? 0) === 1 ? "Forderung" : "Forderungen"} entstanden.`,
  };
}
