/**
 * Golden Files: wie jede Funktion aus den JSON-Eingaben aufgerufen wird
 *
 * Die Dateien unter packages/core/golden/ halten Eingabe und Ausgabe der
 * Rechenlogik fest, die die App nutzt. Swift und Kotlin pruefen ihre
 * Portierung gegen dieselben Dateien (golden/README.md). Damit die Dateien
 * wahr bleiben, rechnet golden.test.ts jeden Fall mit der
 * TypeScript-Implementierung nach - ueber die Adapter hier.
 *
 * Konventionen fuer die Eingabe: Parameter heissen wie in der Signatur,
 * Zeitpunkte (now, Date-Parameter) stehen als ISO-Zeitstempel in UTC. Ein
 * Feld, das fehlt, ist undefined. Die Ausgabe ist das Ergebnis nach
 * JSON.stringify - ein Date also ebenfalls als ISO-Zeitstempel, undefined
 * faellt weg.
 *
 * Die Adapter stehen je Bereich unter aufrufe/<bereich>.ts (wie faelle/).
 * Diese Datei fuehrt nur zusammen; jedes Paket aendert hier nur seine Zeile.
 */

import type { Aufruf } from "./hilfen";
// Grundlage (Paket 0)
import { aufrufe as grundlage } from "./aufrufe/grundlage";
// Plaetze und Startseite (Paket 1)
import { aufrufe as zeit } from "./aufrufe/zeit";
import { aufrufe as plaetze } from "./aufrufe/plaetze";
// Geld (Paket 2)
import { aufrufe as geld } from "./aufrufe/geld";
// Mitgliedschaft und Verein (Paket 3)
import { aufrufe as getraenke } from "./aufrufe/getraenke";
import { aufrufe as veranstaltungen } from "./aufrufe/veranstaltungen";
import { aufrufe as konto } from "./aufrufe/konto";
// Versand (Paket 3b)
import { aufrufe as versand } from "./aufrufe/versand";
// Oberflächen der Verwaltung (TCM-134)
import { aufrufe as verwaltung } from "./aufrufe/verwaltung";

/** Ein Fall, wie er in der JSON-Datei steht. */
export interface GoldenFall {
  name: string;
  input: Record<string, unknown>;
  output: unknown;
}

export const aufrufe: Record<string, Aufruf> = {
  ...grundlage,
  ...zeit,
  ...plaetze,
  ...geld,
  ...getraenke,
  ...veranstaltungen,
  ...konto,
  ...versand,
  ...verwaltung,
};

/** Das Ergebnis so, wie es in der Datei steht: nach JSON-Regeln. */
export function alsJson(wert: unknown): unknown {
  return wert === undefined ? null : JSON.parse(JSON.stringify(wert));
}
