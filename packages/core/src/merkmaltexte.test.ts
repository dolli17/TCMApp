import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { alleMigrationen } from "./geld-testhilfe";
import { MERKMAL_AUSGANG, merkmalBeschreibung } from "./merkmaltexte";

const SEED = readFileSync(
  join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..", "supabase", "seed.sql"), "utf-8",
);

/** Die Beschreibungen der Merkmalsarten aus seed.sql und den Migrationen, Teilstuecke in SQL zusammengesetzt. */
function beschreibungen(sql: string): Record<string, string> {
  const ergebnis: Record<string, string> = {};
  for (const m of sql.matchAll(/\('(\w+)', '[^']*',\s*((?:'(?:[^']|'')*'\s*)+),\s*'(?:ja_nein|liste|text)'/g)) {
    ergebnis[m[1]!] = [...m[2]!.matchAll(/'((?:[^']|'')*)'/g)].map((t) => t[1]!.replace(/''/g, "'")).join("");
  }
  return ergebnis;
}

const FOTO = MERKMAL_AUSGANG.foto!;

describe("merkmalBeschreibung", () => {
  it("duzt das Mitglied im Konto", () => {
    expect(merkmalBeschreibung("foto", FOTO, "mitglied")).toMatch(/^Dürfen wir dich/);
  });

  it("laesst den neutralen Text in der Verwaltung stehen", () => {
    expect(merkmalBeschreibung("foto", FOTO, "verwaltung")).toBe(FOTO);
  });

  it("ohne Beschreibung ein leerer Text", () => {
    expect(merkmalBeschreibung("foto", null, "mitglied")).toBe("");
  });

  it("behaelt einen Text, den der Vorstand geaendert hat", () => {
    expect(merkmalBeschreibung("foto", "Eigener Text.", "mitglied")).toBe("Eigener Text.");
  });

  it("behaelt unbekannte Merkmale und die entfallenen alten", () => {
    expect(merkmalBeschreibung("ehrung", "Vom Verein verliehen.", "mitglied")).toBe("Vom Verein verliehen.");
    expect(merkmalBeschreibung("booking_mail", "Alter Text.", "verwaltung")).toBe("Alter Text.");
  });

  it("der Ausgangstext von foto steht so im Seed", () => {
    const db = { ...beschreibungen(alleMigrationen()), ...beschreibungen(SEED) };
    for (const [code, text] of Object.entries(MERKMAL_AUSGANG)) expect([code, db[code]]).toEqual([code, text]);
  });

  it("mailbenachrichtigung ist neutral und bleibt in beiden Sichten", () => {
    const text = beschreibungen(alleMigrationen()).mailbenachrichtigung!;
    expect(text).toMatch(/^Welche Benachrichtigungen/);
    expect(text).not.toMatch(/\b(du|dein|deine|dich)\b/i);
    expect(merkmalBeschreibung("mailbenachrichtigung", text, "mitglied")).toBe(text);
    expect(merkmalBeschreibung("mailbenachrichtigung", text, "verwaltung")).toBe(text);
  });
});
