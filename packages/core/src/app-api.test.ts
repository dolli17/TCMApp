import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { describe, expect, it } from "vitest";
import { appApiJson, NATIVE_RPCS, RPCS, TABELLEN } from "../scripts/app-api";
import { alleMigrationen, funktion } from "./geld-testhilfe";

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

  it("keine RPC der Apps kennt noch Vertretung oder den Kopf x-tcm-person (TCM-128)", () => {
    for (const name of [...Object.keys(RPCS), ...Object.keys(NATIVE_RPCS)]) {
      const rumpf = funktion(`public.${name}`);
      expect(rumpf, name).not.toBeNull();
      expect(rumpf, name).not.toMatch(/x-tcm-person|betroffene_person|darf_handeln_fuer|pruefe_ohne_kopf/);
    }
  });

  it("die Android-App wiederholt nur, was in der Datenbank nur liest (TCM-182)", () => {
    const kotlin = "apps/android/app/src/main/kotlin/de/tcmuckensturm/app/daten/SupabaseVerbindung.kt";
    const liste = readFileSync(join(wurzel, kotlin), "utf-8").match(/LESENDE_RPCS = setOf\(([^)]*)\)/)?.[1] ?? "";
    const hinweis = `${kotlin} - soll eine davon kuenftig schreiben, braucht sie einen neuen Namen: Installierte Apps wiederholen den alten weiter`;
    const lesende = [...Object.keys(RPCS), ...Object.keys(NATIVE_RPCS)].filter((name) => {
      const kopf = funktion(`public.${name}`)?.split("$$")[0] ?? "";
      return /^\s*(?:language \w+ )?(?:stable|immutable)\b/m.test(kopf);
    });
    expect([...liste.matchAll(/"(\w+)"/g)].map((m) => m[1]).sort(), hinweis).toEqual(lesende.sort());
    // Sonst gaelte der Kopf der letzten Definition nicht mehr.
    expect(alleMigrationen()).not.toMatch(/alter function[^;]*\bvolatile\b/i);
  });
});
