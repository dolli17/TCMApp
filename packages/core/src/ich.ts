/**
 * Wer bin ich?
 *
 * public.ich() liefert in einem Aufruf, was Web und App nach der Anmeldung
 * brauchen: Zugang und Grund (zugang.ts), Rollen und volle Rechte, ob die
 * Person Mitglied ist und offene Schritte (Onboarding, Mandat). Es ersetzt
 * mein_zugang und am_i_admin.
 *
 * Ein Konto ist genau eine Person: Jeder Aufruf handelt fuer die angemeldete
 * Person (TCM-128).
 */

/** Antwort von public.ich(). */
export interface Ich {
  zugang: boolean;
  grund: string | null;
  theke: boolean;
  person: { id: string; vorname: string; nachname: string } | null;
  rollen: string[];
  volle_rechte: boolean;
  mitglied: boolean;
  onboarding_offen: boolean;
  /** Fehlt in der Antwort ohne Person; dann false. */
  braucht_mandat: boolean;
  /** Fehlt in der Antwort ohne Person; dann false. */
  hat_mandat: boolean;
}

type Objekt = Record<string, unknown>;

function istObjekt(wert: unknown): wert is Objekt {
  return typeof wert === "object" && wert !== null && !Array.isArray(wert);
}

function text(wert: unknown): string {
  return typeof wert === "string" ? wert : "";
}

function textOderNull(wert: unknown): string | null {
  return typeof wert === "string" ? wert : null;
}

function wahr(wert: unknown): boolean {
  return wert === true;
}

function liste(wert: unknown): unknown[] {
  return Array.isArray(wert) ? wert : [];
}

/** Liest die Antwort von ich(). Wirft nie; Fehlendes bekommt die Vorgabe. */
export function ichLesen(json: unknown): Ich {
  const o = istObjekt(json) ? json : {};
  const p = istObjekt(o.person) ? o.person : null;
  return {
    zugang: wahr(o.zugang),
    grund: textOderNull(o.grund),
    theke: wahr(o.theke),
    person: p ? { id: text(p.id), vorname: text(p.vorname), nachname: text(p.nachname) } : null,
    rollen: liste(o.rollen).filter((r): r is string => typeof r === "string"),
    volle_rechte: wahr(o.volle_rechte),
    mitglied: wahr(o.mitglied),
    onboarding_offen: wahr(o.onboarding_offen),
    braucht_mandat: wahr(o.braucht_mandat),
    hat_mandat: wahr(o.hat_mandat),
  };
}
