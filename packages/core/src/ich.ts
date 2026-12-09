/**
 * Wer bin ich, und fuer wen handle ich?
 *
 * public.ich() liefert in einem Aufruf, was Web und App nach der Anmeldung
 * brauchen: Zugang und Grund (zugang.ts), Rollen und volle Rechte, ob die
 * Person Mitglied ist, offene Schritte (Onboarding, Mandat) und die Personen
 * im Umschalter. Es ersetzt mein_zugang und am_i_admin.
 *
 * Der Umschalter: Die Datenbank liest aus dem Kopf x-tcm-person, fuer wen
 * gehandelt wird (private.betroffene_person). Erlaubt sind die eigene Person
 * und Personen mit art = vertretung. Fuer Personen mit art = zahler darf man
 * nicht handeln; man sieht nur ihre Abrechnung. Nennt der Kopf eine andere
 * Person, lehnt die Datenbank ab (istHandelnAbgelehnt in errors.ts).
 */

export type HandelnArt = "selbst" | "vertretung" | "zahler";

/** Eine Person im Umschalter. Unbekannte Werte von art bleiben als Text stehen. */
export interface IchPerson {
  id: string;
  vorname: string;
  nachname: string;
  minderjaehrig: boolean;
  mitglied: boolean;
  art: HandelnArt | string;
  onboarding_offen: boolean;
}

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
  personen: IchPerson[];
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

function personLesen(json: unknown): IchPerson {
  const o = istObjekt(json) ? json : {};
  return {
    id: text(o.id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    minderjaehrig: wahr(o.minderjaehrig),
    mitglied: wahr(o.mitglied),
    art: text(o.art),
    onboarding_offen: wahr(o.onboarding_offen),
  };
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
    personen: liste(o.personen).filter(istObjekt).map(personLesen),
  };
}

/** Name des Kopfs, aus dem die Datenbank liest, fuer wen gehandelt wird. */
export const HANDELN_KOPF = "x-tcm-person";

/** Die eigene Person aus der Liste, sonst null (Theke, kein Zugang). */
function eigenePerson(ich: Ich): IchPerson | null {
  if (!ich.person) return null;
  const id = ich.person.id;
  return ich.personen.find((p) => p.id === id && p.art === "selbst") ?? ich.personen.find((p) => p.id === id) ?? null;
}

/** Fuer wen die Person im Umschalter handeln kann: sie selbst zuerst, dann die Vertretenen. */
export function handelbarePersonen(ich: Ich): IchPerson[] {
  const selbst = eigenePerson(ich);
  if (!selbst) return [];
  return [selbst, ...ich.personen.filter((p) => p.art === "vertretung" && p.id !== selbst.id)];
}

/** Personen, deren Abrechnung man als Zahler sieht, ohne fuer sie zu handeln. */
export function zahlerPersonen(ich: Ich): IchPerson[] {
  return ich.personen.filter((p) => p.art === "zahler");
}

/** Die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene. Nie eine fremde. */
export function gewaehltePerson(ich: Ich, personId: string | null | undefined): IchPerson | null {
  const erlaubt = handelbarePersonen(ich);
  return erlaubt.find((p) => p.id === personId) ?? erlaubt[0] ?? null;
}

/** Kopfzeilen fuer einen Aufruf: leer fuer die eigene Person, sonst der Kopf. */
export function handelnKopf(ich: Ich, personId: string | null | undefined): Record<string, string> {
  const selbst = eigenePerson(ich);
  const gewaehlt = handelbarePersonen(ich).find((p) => p.id === personId);
  if (!gewaehlt || !selbst || gewaehlt.id === selbst.id) return {};
  return { [HANDELN_KOPF]: gewaehlt.id };
}

/** Beschriftung im Umschalter: "Vorname Nachname", bei der eigenen Person "Ich (Vorname)". */
export function umschalterText(ich: Ich, person: IchPerson): string {
  if (ich.person && person.id === ich.person.id) return `Ich (${person.vorname})`;
  return `${person.vorname} ${person.nachname}`.trim();
}
