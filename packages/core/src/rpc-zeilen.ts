/**
 * Typen fuer Zeilen von RPCs, die eine Tabelle liefern (Teil 12, Abschnitt 2).
 *
 * Die Zeilen leiten sich aus database.types.ts ab. Die erzeugten Typen kennen
 * bei solchen RPCs aber kein null: Jede Spalte steht dort als Pflichtwert.
 * Welche Spalten leer sein koennen, markiert das Modul mit MitNull nach dem
 * SQL der Funktion. index.ts exportiert diese Hilfen nicht.
 */

import type { Database } from "./database.types";

/** Zeile einer RPC, die eine Tabelle liefert. */
export type RpcZeile<N extends keyof Database["public"]["Functions"]> =
  Database["public"]["Functions"][N]["Returns"] extends readonly (infer Z)[] ? Z : never;

/** T, bei dem die Felder K auch null sein koennen. */
export type MitNull<T, K extends keyof T> = Omit<T, K> & { [P in K]: T[P] | null };
