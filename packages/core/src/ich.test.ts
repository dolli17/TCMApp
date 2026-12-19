import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { ichLesen, type Ich } from "./ich";

/**
 * Die Beispiele unter beispiele/ich-*.json sind echte Antworten von
 * public.ich(), geholt vom lokalen Stack nach pnpm db:reset mit den Konten
 * aus supabase/seed.sql (Passwort nur lokal):
 *
 *   ich-vorstand.json  vorstand@tcm.local  (Vera Vorstand, volle Rechte)
 *   ich-eltern.json    eltern@tcm.local    (Eva Elternteil, kein Mitglied,
 *                                           nichts offen)
 *   ich-theke.json     theke@tcm.local     (Thekengerät, keine Person)
 *   ich-gesperrt.json  gesperrt@tcm.local  (Gerd Gesperrt, kein Zugang)
 *   ich-platzwart.json platzwart@tcm.local (Paul Platzwart)
 *
 * Ein Konto ist genau eine Person (TCM-128): Die Antwort nennt keine
 * weiteren Personen. Jede Person zahlt selbst (TCM-129): Wer kein Mitglied ist
 * und nichts schuldet, braucht kein Mandat.
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `ich-${name}.json`), "utf-8"));

const VERA = "00000000-0000-4000-a000-000000000001";
const EVA = "00000000-0000-4000-a000-000000000007";
const PAUL = "00000000-0000-4000-a000-000000000003";

describe("ichLesen mit Antworten vom Stack", () => {
  it("Vorstand", () => {
    expect(ichLesen(beispiel("vorstand"))).toEqual({
      zugang: true,
      grund: null,
      theke: false,
      person: { id: VERA, vorname: "Vera", nachname: "Vorstand" },
      rollen: ["vorstand"],
      volle_rechte: true,
      mitglied: true,
      onboarding_offen: false,
      braucht_mandat: true,
      hat_mandat: true,
    });
  });

  it("ohne Mitgliedschaft und ohne Forderung: braucht kein Mandat", () => {
    const ich = ichLesen(beispiel("eltern"));
    expect(ich.person?.id).toBe(EVA);
    expect(ich.mitglied).toBe(false);
    expect(ich.volle_rechte).toBe(false);
    expect(ich.braucht_mandat).toBe(false);
  });

  it("Thekenkonto: Zugang ohne Person, ohne Angaben zum Mandat", () => {
    expect(ichLesen(beispiel("theke"))).toEqual({
      zugang: true,
      grund: null,
      theke: true,
      person: null,
      rollen: [],
      volle_rechte: false,
      mitglied: false,
      onboarding_offen: false,
      braucht_mandat: false,
      hat_mandat: false,
    });
  });

  it("Platzwart", () => {
    const ich = ichLesen(beispiel("platzwart"));
    expect(ich.person?.id).toBe(PAUL);
    expect(ich.rollen).toEqual(["platzwart"]);
  });

  it("gesperrte Person: kein Zugang, mit Grund", () => {
    const ich = ichLesen(beispiel("gesperrt"));
    expect(ich.zugang).toBe(false);
    expect(ich.grund).toBe("gesperrt");
    expect(ich.person).toBeNull();
    expect(ich.braucht_mandat).toBe(false);
  });

  it.each(["vorstand", "eltern", "theke", "platzwart", "gesperrt"])("%s: keine weiteren Personen", (name) => {
    expect(Object.keys(beispiel(name) as object)).not.toContain("personen");
  });
});

describe("ichLesen wirft nie", () => {
  const LEER: Ich = {
    zugang: false, grund: null, theke: false, person: null, rollen: [], volle_rechte: false, mitglied: false,
    onboarding_offen: false, braucht_mandat: false, hat_mandat: false,
  };

  it.each([null, undefined, {}, [], "ich", 42])("%j ergibt die Vorgaben", (json) => {
    expect(ichLesen(json)).toEqual(LEER);
  });

  it("falsche Typen ergeben die Vorgaben", () => {
    const ich = ichLesen({
      zugang: "ja",
      grund: 3,
      theke: 1,
      person: "Vera",
      rollen: ["vorstand", 7, null],
      volle_rechte: "true",
    });
    expect(ich).toEqual({ ...LEER, rollen: ["vorstand"] });
  });

  it("eine Person mit falschen Typen", () => {
    expect(ichLesen({ person: { id: 1, vorname: null, nachname: "X" } }).person)
      .toEqual({ id: "", vorname: "", nachname: "X" });
  });
});
