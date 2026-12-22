/**
 * Golden Files: die Eingaben
 *
 * Jeder Fall stammt aus einem bestehenden Vitest-Test (Datei im Kommentar
 * ueber der Gruppe). Die Ausgaben stehen hier nicht: scripts/build-golden.ts
 * rechnet sie mit der Implementierung aus und schreibt beides nach
 * packages/core/golden/. Die Vitest-Tests halten fest, dass diese Ausgaben
 * die gewollten sind; golden.test.ts haelt fest, dass die Dateien zur
 * Implementierung passen.
 *
 * Zeitpunkte stehen als ISO-Zeitstempel in UTC, damit die Dateien ohne
 * Zeitzonenrechnung lesbar sind. Wo ein Test in Berliner Zeit denkt, rechnet
 * um() das hier einmal um.
 *
 * Die Faelle stehen je Bereich unter faelle/<bereich>.ts, die Adapter unter
 * aufrufe/<bereich>.ts. Ein Bereich gehoert dem Paket, dem das Modul der
 * Funktion gehoert (docs/umbau/09-kern-grundlage.md, Abschnitt 10). Diese
 * Datei fuehrt nur zusammen; jedes Paket aendert hier nur seine Zeile.
 */

import type { GoldenEingabe } from "./hilfen";
// Grundlage (Paket 0)
import { faelle as grundlage } from "./faelle/grundlage";
// Plaetze und Startseite (Paket 1)
import { faelle as zeit } from "./faelle/zeit";
import { faelle as plaetze } from "./faelle/plaetze";
// Geld (Paket 2)
import { faelle as geld } from "./faelle/geld";
// Mitgliedschaft und Verein (Paket 3)
import { faelle as getraenke } from "./faelle/getraenke";
import { faelle as veranstaltungen } from "./faelle/veranstaltungen";
import { faelle as konto } from "./faelle/konto";
// Versand (Paket 3b)
import { faelle as versand } from "./faelle/versand";
// Oberflächen der Verwaltung (TCM-134)
import { faelle as verwaltung } from "./faelle/verwaltung";

export type { GoldenEingabe } from "./hilfen";

/** Alle Dateien: Name der Datei (ohne .json) -> Faelle */
export const faelle: Record<string, GoldenEingabe[]> = {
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
