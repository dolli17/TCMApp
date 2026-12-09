/**
 * Hilfen für die Tests des Versands (Paket 3b): lesen den Katalog
 * benachrichtigungsarten aus den Migrationen, damit Gruppen, Storno-Arten und
 * Pflichtmails im Kern gegen die Datenbank geprüft werden. Nur für Tests;
 * index.ts exportiert sie nicht.
 */
import { alleMigrationen } from "./geld-testhilfe";

export interface KatalogArt {
  art: string;
  gruppe: string;
  mail: boolean;
  push: boolean;
  pflichtmail: boolean;
}

const EINFUEGEN =
  /insert into public\.benachrichtigungsarten \(art, gruppe, bezeichnung, mail, push, pflichtmail, rang\) values([\s\S]*?);/g;
const ZEILE = /\(\s*'([a-z0-9_]+)'\s*,\s*'([a-z_]+)'\s*,\s*'(?:[^']|'')*'\s*,\s*(true|false)\s*,\s*(true|false)\s*,\s*(true|false)\s*,\s*\d+\s*\)/g;

/** Alle Arten, die die Migrationen in den Katalog schreiben. */
export function katalog(): KatalogArt[] {
  const sql = alleMigrationen();
  const arten: KatalogArt[] = [];
  for (const block of sql.matchAll(EINFUEGEN)) {
    for (const z of block[1]!.matchAll(ZEILE)) {
      arten.push({ art: z[1]!, gruppe: z[2]!, mail: z[3] === "true", push: z[4] === "true", pflichtmail: z[5] === "true" });
    }
  }
  return arten;
}

/** Die Gruppen aus dem Check benachrichtigungsarten_gruppe (letzter Stand). */
export function katalogGruppen(): string[] {
  const treffer = [...alleMigrationen().matchAll(/benachrichtigungsarten_gruppe\s+check \(gruppe in \(([^)]*)\)\)/g)];
  const letzter = treffer.at(-1);
  if (!letzter) return [];
  return [...letzter[1]!.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]!);
}
