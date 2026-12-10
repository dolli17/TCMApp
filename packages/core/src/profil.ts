/**
 * Das eigene Profil: Antwort von mein_profil() (jsonb, Teil 9, Regel 5)
 *
 * mein_profil() liest die betroffene Person (private.betroffene_person, also
 * mit dem Kopf x-tcm-person auch ein vertretenes Kind). Die Felder heissen wie
 * in der Datenbank. Geaendert wird ueber person_aendern(p_aenderung); die
 * Eingabe prueft memberProfileSchema (schemas.ts), das Objekt baut
 * profilAenderung.
 *
 * kuendigung_bestaetigt_am liefert mein_profil() seit der Sammel-Migration
 * (20270101002900_sammel.sql, S6); fehlt es, gilt null.
 */

import type { Enums } from "./client";
import { objekt, objektOderNull, text, textOderNull, wahr, type Objekt } from "./geld-leser";

/** Die laufende, sonst die juengste Mitgliedschaft der Person. */
export interface MeineMitgliedschaft {
  nummer: string | null;
  beginn: string;
  ende: string | null;
  gekuendigt_am: string | null;
  /** Wann der Vorstand die Kündigung bestätigt hat; sonst null. */
  kuendigung_bestaetigt_am: string | null;
  spielrecht: Enums<"spielrecht"> | string;
  spielrecht_seit: string | null;
}

export interface MeinProfil {
  id: string;
  vorname: string;
  nachname: string;
  titel: string | null;
  geschlecht: Enums<"geschlecht"> | string | null;
  anrede: Enums<"anrede"> | string | null;
  geburtsdatum: string | null;
  email: string | null;
  telefon: string | null;
  mobil: string | null;
  strasse: string | null;
  plz: string | null;
  ort: string | null;
  land: string | null;
  staatsangehoerigkeit: string | null;
  notfall_name: string | null;
  notfall_telefon: string | null;
  notfall_beziehung: string | null;
  lk: string | null;
  nuliga_id: string | null;
  /** Die Person hat eine eigene Anmeldung (personen.auth_user_id). */
  hat_zugang: boolean;
  /** Seit wann der Elternteil den Zugang pausiert hat; null, wenn nicht pausiert (Teil 21, S2). */
  zugang_pausiert_am: string | null;
  minderjaehrig: boolean;
  /** Laufende Mitgliedschaft heute (private.ist_mitglied). */
  mitglied: boolean;
  mitgliedschaft: MeineMitgliedschaft | null;
}

function mitgliedschaftLesen(o: Objekt): MeineMitgliedschaft {
  return {
    nummer: textOderNull(o.nummer),
    beginn: text(o.beginn),
    ende: textOderNull(o.ende),
    gekuendigt_am: textOderNull(o.gekuendigt_am),
    kuendigung_bestaetigt_am: textOderNull(o.kuendigung_bestaetigt_am),
    spielrecht: text(o.spielrecht),
    spielrecht_seit: textOderNull(o.spielrecht_seit),
  };
}

/** Antwort von mein_profil(). Wirft nie. */
export function meinProfilLesen(json: unknown): MeinProfil {
  const o = objekt(json);
  return {
    id: text(o.id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    titel: textOderNull(o.titel),
    geschlecht: textOderNull(o.geschlecht),
    anrede: textOderNull(o.anrede),
    geburtsdatum: textOderNull(o.geburtsdatum),
    email: textOderNull(o.email),
    telefon: textOderNull(o.telefon),
    mobil: textOderNull(o.mobil),
    strasse: textOderNull(o.strasse),
    plz: textOderNull(o.plz),
    ort: textOderNull(o.ort),
    land: textOderNull(o.land),
    staatsangehoerigkeit: textOderNull(o.staatsangehoerigkeit),
    notfall_name: textOderNull(o.notfall_name),
    notfall_telefon: textOderNull(o.notfall_telefon),
    notfall_beziehung: textOderNull(o.notfall_beziehung),
    lk: textOderNull(o.lk),
    nuliga_id: textOderNull(o.nuliga_id),
    hat_zugang: wahr(o.hat_zugang),
    zugang_pausiert_am: textOderNull(o.zugang_pausiert_am),
    minderjaehrig: wahr(o.minderjaehrig),
    mitglied: wahr(o.mitglied),
    mitgliedschaft: objektOderNull(o.mitgliedschaft, mitgliedschaftLesen),
  };
}
