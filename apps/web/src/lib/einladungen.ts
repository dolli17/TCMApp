/**
 * Einladungsstatus für die Verwaltung (O24).
 *
 * Ob jemand den Link je geöffnet hat und wann die Einladung rausging, steht
 * nur in auth.users und personen. Das liest der Anmeldedienst mit der Aktion
 * `stand` (AnmeldungStand); den Stand der Einladung rechnet der Kern
 * (einladungsStatus). Gefragt wird nur nach Personen mit offenem Onboarding.
 *
 * Nur für Server-Komponenten (über member-login.ts).
 */

import { STAND_HOECHSTENS, einladungsStatus, type AnmeldungStand, type EinladungsStatus } from "@tcm/core";
import { anmeldedienst } from "./supabase/member-login";

/** Der Stand der Anmeldung je Person, in Teilen zu höchstens STAND_HOECHSTENS. Fehlt etwas, fehlt die Person. */
export async function ladeAnmeldungStand(personIds: string[]): Promise<Map<string, AnmeldungStand>> {
  const ergebnis = new Map<string, AnmeldungStand>();
  const ids = [...new Set(personIds)];
  for (let i = 0; i < ids.length; i += STAND_HOECHSTENS) {
    const teil = ids.slice(i, i + STAND_HOECHSTENS);
    const antwort = await anmeldedienst({ aktion: "stand", personIds: teil });
    if (!antwort.ok || !antwort.stand) continue;
    for (const [id, stand] of Object.entries(antwort.stand)) ergebnis.set(id, stand);
  }
  return ergebnis;
}

/** Je Person mit offenem Onboarding: ausstehend, abgelaufen oder Onboarding offen. */
export async function ladeEinladungsstatus(offeneIds: string[]): Promise<Map<string, EinladungsStatus>> {
  const ergebnis = new Map<string, EinladungsStatus>();
  if (offeneIds.length === 0) return ergebnis;

  const stand = await ladeAnmeldungStand(offeneIds);
  for (const id of offeneIds) {
    const s = stand.get(id);
    // Antwortet der Dienst nicht, bleibt es beim sicheren Teil: offen ist
    // das Onboarding auf jeden Fall.
    const status = s
      ? einladungsStatus({ onboardingAbgeschlossen: false, angemeldetAm: s.letzte_anmeldung, gesendetAm: s.eingeladen_am })
      : "onboarding_offen";
    if (status) ergebnis.set(id, status);
  }
  return ergebnis;
}
