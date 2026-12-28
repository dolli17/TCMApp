"use server";

import { revalidatePath } from "next/cache";
import { translateDbError, VERBINDUNGSFEHLER_TEXT } from "@tcm/core";
import type { LoginAktion } from "@/components/LoginKarte";
import { anmeldedienst } from "@/lib/supabase/member-login";
import { createServerSupabase } from "@/lib/supabase/server";
import type { AktionsErgebnis } from "./aktionen";

/**
 * Zugänge verwalten.
 *
 * Einladen, neu einladen und das Passwort zurücksetzen macht der
 * Anmeldedienst (Edge Function member-login) – nur er hat den
 * Dienstschlüssel für auth.users. Sperren und entsperren ist eine RPC
 * (person_sperren); die Datenbank lässt eine gesperrte Person nicht mehr
 * handeln, auch wenn ihr Token noch gilt.
 */
export async function loginVerwalten(personId: string, aktion: LoginAktion): Promise<AktionsErgebnis> {
  let ergebnis: AktionsErgebnis;
  if (aktion === "sperren" || aktion === "entsperren") {
    const supabase = await createServerSupabase();
    const { error } = await supabase.rpc("person_sperren", { p_person_id: personId, p_gesperrt: aktion === "sperren" });
    ergebnis = error
      ? { ok: false, meldung: translateDbError(error) }
      : { ok: true, meldung: aktion === "sperren" ? "Der Zugang ist gesperrt." : "Die Sperre ist aufgehoben." };
  } else {
    const e = aktion === "einladen"
      ? await anmeldedienst({ aktion, personIds: [personId] })
      : await anmeldedienst({ aktion, personId });
    // Beim Einladen steht der Satz je Person in den Ergebnissen.
    const eins = e.ergebnisse?.find((r) => r.personId === personId);
    ergebnis = eins ? { ok: eins.ok, meldung: eins.meldung } : { ok: e.ok, meldung: e.meldung };
  }

  // Der Stand der Karte kommt vom selben Dienst: Fehlt auch er, nähme die Fehlerseite den Grund mit.
  if (ergebnis.meldung === VERBINDUNGSFEHLER_TEXT) return ergebnis;
  revalidatePath(`/admin/mitglieder/${personId}`);
  revalidatePath("/admin/mitglieder");
  return ergebnis;
}
