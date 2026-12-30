/**
 * Jede RPC, die Json liefert, hat einen Leser (Regel der Phase 2,
 * docs/umbau/09-kern-grundlage.md): xLesen(json: unknown) wirft nie, und
 * unter src/beispiele/ liegt eine echte Antwort vom lokalen Stack. Was keinen
 * Leser braucht, steht in OHNE_LESER mit einem Satz, warum.
 *
 * Der Test liest die RPCs aus database.types.ts. Kommt eine RPC mit Json
 * dazu, schlägt er fehl, bis sie hier steht.
 */

import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  mandatVorschauLesen, meinBeitragLesen, meineForderungenLesen, meineLastschriftenLesen, meinMandatLesen, offenJePersonLesen,
} from "./abrechnung";
import {
  beitraegeVorschauLesen, forderungAkteLesen, forderungenUebersichtLesen, klaerungenLesen, ohneMandatLesen,
  personFinanzenLesen,
} from "./admin";
import { antragAkteLesen, personAkteLesen } from "./antrag";
import { einzugDateiDatenLesen, einzuegeUebersichtLesen, einzugLesen } from "./einzug";
import { ichLesen } from "./ich";
import { meinOnboardingLesen } from "./onboarding";
import { meinProfilLesen } from "./profil";

const hier = dirname(fileURLToPath(import.meta.url));

/** RPC -> Leser. Die Beispiele heißen <rpc>.json oder <rpc>-<fall>.json. */
const LESER: Record<string, (json: unknown) => unknown> = {
  antrag_akte: antragAkteLesen,
  beitraege_vorschau: beitraegeVorschauLesen,
  einzuege_uebersicht: einzuegeUebersichtLesen,
  einzug: einzugLesen,
  einzug_datei_daten: einzugDateiDatenLesen,
  forderung_akte: forderungAkteLesen,
  forderungen_summen_je_person: offenJePersonLesen,
  forderungen_uebersicht: forderungenUebersichtLesen,
  ich: ichLesen,
  klaerungen: klaerungenLesen,
  mandat_vorschau: mandatVorschauLesen,
  mein_beitrag: meinBeitragLesen,
  mein_mandat: meinMandatLesen,
  mein_onboarding: meinOnboardingLesen,
  mein_profil: meinProfilLesen,
  meine_forderungen: meineForderungenLesen,
  meine_lastschriften: meineLastschriftenLesen,
  ohne_mandat: ohneMandatLesen,
  person_akte: personAkteLesen,
  person_finanzen: personFinanzenLesen,
};

/**
 * RPCs mit Json, die keinen Leser brauchen, und warum. Zurzeit keine:
 * graphql liegt im Schema graphql_public und zählt nicht.
 */
const OHNE_LESER: Record<string, string> = {};

/** Die RPCs aus database.types.ts (Schema public), deren Rückgabe Json ist. */
function rpcsMitJson(): string[] {
  const typen = readFileSync(join(hier, "database.types.ts"), "utf-8");
  const anfang = typen.indexOf("    Functions: {", typen.indexOf("  public: {"));
  const teil = typen.slice(anfang, typen.indexOf("    Enums: {", anfang));
  const namen: string[] = [];
  let aktuell = "";
  for (const zeile of teil.split("\n")) {
    const m = /^ {6}([a-z_0-9]+): /.exec(zeile);
    if (m) aktuell = m[1]!;
    // "Returns: Json" steht in einer eigenen Zeile oder kurz in der Zeile der Funktion.
    if (/Returns: Json( \}|$)/.test(zeile) && !namen.includes(aktuell)) namen.push(aktuell);
  }
  return namen.sort();
}

const beispiele = readdirSync(join(hier, "beispiele")).filter((d) => d.endsWith(".json"));
const beispieleVon = (rpc: string) => beispiele.filter((d) => d === `${rpc}.json` || d.startsWith(`${rpc}-`));

describe("Leser", () => {
  it("jede RPC mit Json hat einen Leser oder steht in OHNE_LESER", () => {
    const alle = rpcsMitJson();
    expect(alle.length).toBeGreaterThan(15);
    expect([...Object.keys(LESER), ...Object.keys(OHNE_LESER)].sort()).toEqual(alle);
  });

  it.each(Object.keys(LESER))("%s: liest jedes Beispiel und wirft nie", (rpc) => {
    const dateien = beispieleVon(rpc);
    expect(dateien.length, `src/beispiele/${rpc}.json fehlt`).toBeGreaterThan(0);
    const lesen = LESER[rpc]!;
    for (const d of dateien) {
      const ergebnis = lesen(JSON.parse(readFileSync(join(hier, "beispiele", d), "utf-8")));
      expect(ergebnis, d).toBeTruthy();
    }
    for (const kaputt of [null, undefined, 42, "text", [], {}, [null, 3]]) expect(() => lesen(kaputt)).not.toThrow();
  });
});
