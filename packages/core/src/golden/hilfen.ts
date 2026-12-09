/**
 * Golden Files: gemeinsame Hilfen fuer die Eingaben (faelle/) und die
 * Adapter (aufrufe/).
 */

import { berlinTime, timeToMinutes } from "../booking";

export interface GoldenEingabe {
  name: string;
  input: Record<string, unknown>;
}

/** Berliner Wanduhr -> ISO in UTC */
export function um(tag: string, hhmm: string): string {
  return berlinTime(tag, timeToMinutes(hhmm)).toISOString();
}

// Die Eingaben kommen aus JSON und sind deshalb nicht typisiert. Jeder
// Adapter sagt mit `as`, was er erwartet; stimmt eine Datei nicht, faellt das
// im Test als falsches Ergebnis auf.
/* eslint-disable-next-line @typescript-eslint/no-explicit-any */
export type Eingabe = any;

/** Ein Adapter: ruft die Funktion mit den Parametern aus der JSON-Eingabe auf. */
export type Aufruf = (input: Eingabe) => unknown;

/** "now" als Date, sofern angegeben */
export function jetzt(input: Eingabe): { now?: Date } {
  return input.now === undefined ? {} : { now: new Date(input.now as string) };
}
