/**
 * Hilfen fuer die Tests des Geldwegs (Paket 2): lesen die Migrationen, damit
 * Listen im Kern (Staende, Einstellungen, Ereignisse, Saetze) gegen die
 * Datenbank geprueft werden. Nur fuer Tests; index.ts exportiert sie nicht.
 */
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ORDNER = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..", "supabase", "migrations");

// Einmal gelesen: funktion() braucht den ganzen Bestand, und app-api.test.ts fragt je RPC danach.
const MIGRATIONEN = readdirSync(ORDNER)
  .filter((d) => d.endsWith(".sql"))
  .sort()
  .map((datei) => ({ datei, sql: readFileSync(join(ORDNER, datei), "utf-8") }));

/** Alle Migrationen in der Reihenfolge, in der sie laufen. */
export function migrationen(): readonly { datei: string; sql: string }[] {
  return MIGRATIONEN;
}

/** Alle Migrationen als ein Text. */
export function alleMigrationen(): string {
  return migrationen().map((m) => m.sql).join("\n");
}

/**
 * Der letzte Stand einer Funktion: die letzte Definition ("create [or replace]
 * function <name>(") bis zum Ende ihres Rumpfs ($$;). null, wenn es sie nicht
 * gibt.
 */
export function funktion(name: string): string | null {
  let letzte: string | null = null;
  const muster = new RegExp(`create (?:or replace )?function ${name.replace(".", "\\.")}\\s*\\(`, "g");
  for (const { sql } of migrationen()) {
    for (const m of sql.matchAll(muster)) {
      const rumpf = sql.indexOf("$$", m.index);
      const ende = sql.indexOf("$$;", rumpf + 2);
      letzte = sql.slice(m.index, ende + 3);
    }
  }
  return letzte;
}
