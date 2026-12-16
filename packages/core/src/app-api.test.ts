import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { describe, expect, it } from "vitest";
import { appApiJson, FUNCTIONS, KOPF, NATIVE_RPCS, RPCS, TABELLEN } from "../scripts/app-api";
import { funktion } from "./geld-testhilfe";

/**
 * Der API-Vertrag (docs/native/app-api.json) ist die Liste, an der die
 * nativen Apps sich abarbeiten. Er muss zum Schema passen.
 */

const hier = dirname(fileURLToPath(import.meta.url));
const wurzel = join(hier, "..", "..", "..");
const typen = readFileSync(join(hier, "database.types.ts"), "utf-8");

describe("docs/native/app-api.json", () => {
  it("ist aktuell", () => {
    const datei = readFileSync(join(wurzel, "docs", "native", "app-api.json"), "utf-8");
    expect(datei, "pnpm --filter @tcm/core build:app-api").toBe(appApiJson(typen));
  });

  it("jede Tabelle hat einen Ersatz, und den gibt es als RPC", () => {
    for (const [name, t] of Object.entries(TABELLEN)) {
      expect(t.ersatz.length, name).toBeGreaterThan(0);
      for (const r of t.ersatz) expect(r in NATIVE_RPCS || r in RPCS, `${name}: ${r}`).toBe(true);
    }
  });

  it("die RPCs nur fuer die nativen Apps stehen nicht in der Liste der frueheren Expo-App", () => {
    expect(Object.keys(NATIVE_RPCS).filter((r) => r in RPCS)).toEqual([]);
  });

  it("nennt so viele RPCs, wie die Apps mindestens brauchen", () => {
    // Die fruehere Expo-App rief 51 RPCs auf und las 9 Tabellen direkt.
    expect(Object.keys(RPCS).length).toBeGreaterThanOrEqual(50);
    expect(Object.keys(NATIVE_RPCS).length).toBeGreaterThanOrEqual(6);
  });

  it("der Kopf wirkt nur bei RPCs, die die betroffene Person lesen", () => {
    for (const name of KOPF.wirkt) {
      expect(name in RPCS || name in NATIVE_RPCS, name).toBe(true);
      expect(funktion(`public.${name}`), name).toMatch(/private\.(betroffene_person|ist_mitglied|pruefe_mitglied|abrechnung_fuer|darf_selbst|entnahmen_leser|pruefe_kontingent|belegung_stornieren|pruefe_darf_buchen|merkmal_schreiben|merkmal_loeschen|pruefe_darf_veranstaltungen)\(/);
    }
    expect(funktion("public.mandat_erteilen")).toContain("private.pruefe_ohne_kopf(");
  });

  it("member-login kennt die Aktionen der Apps", () => {
    const quelle = readFileSync(join(wurzel, "supabase", "functions", "member-login", "index.ts"), "utf-8");
    for (const f of FUNCTIONS) expect(quelle, f.aktion).toContain(`case "${f.aktion}":`);
  });
});
