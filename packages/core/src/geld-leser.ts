/**
 * Lesehilfen fuer die Antworten des Geldwegs in jsonb (Teil 9, Regel 5).
 *
 * Ein Leser wirft nie. Fehlt ein Feld oder hat es den falschen Typ, gilt die
 * Vorgabe: "" fuer Pflichttext, null fuer Felder, die die Datenbank leer
 * liefern kann, 0, false, []. Unbekannte Werte eines Enums bleiben als Text
 * stehen. Die Leser selbst liegen beim Thema (abrechnung.ts, einzug.ts,
 * admin.ts); index.ts exportiert diese Hilfen nicht.
 */

export type Objekt = Record<string, unknown>;

export function istObjekt(wert: unknown): wert is Objekt {
  return typeof wert === "object" && wert !== null && !Array.isArray(wert);
}

/** Das Objekt selbst, sonst ein leeres. */
export function objekt(wert: unknown): Objekt {
  return istObjekt(wert) ? wert : {};
}

export function text(wert: unknown): string {
  return typeof wert === "string" ? wert : "";
}

export function textOderNull(wert: unknown): string | null {
  return typeof wert === "string" ? wert : null;
}

/** Eine ganze Zahl (Cent, Anzahl). jsonb liefert bigint-Summen als Zahl. */
export function zahl(wert: unknown): number {
  return typeof wert === "number" && Number.isFinite(wert) ? wert : 0;
}

export function zahlOderNull(wert: unknown): number | null {
  return typeof wert === "number" && Number.isFinite(wert) ? wert : null;
}

export function wahr(wert: unknown): boolean {
  return wert === true;
}

/** Die Eintraege einer Liste, die Objekte sind, gelesen mit `lesen`. */
export function objektListe<T>(wert: unknown, lesen: (o: Objekt) => T): T[] {
  return Array.isArray(wert) ? wert.filter(istObjekt).map(lesen) : [];
}

/** Die Texte einer Liste; alles andere faellt heraus. */
export function textListe(wert: unknown): string[] {
  return Array.isArray(wert) ? wert.filter((x): x is string => typeof x === "string") : [];
}

/** Ein eingebettetes Objekt, gelesen mit `lesen`, oder null. */
export function objektOderNull<T>(wert: unknown, lesen: (o: Objekt) => T): T | null {
  return istObjekt(wert) ? lesen(wert) : null;
}
