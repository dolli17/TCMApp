import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  abrechnungKopf, abrechnungsPersonen, gewaehltePerson, HANDELN_KOPF, handelbarePersonen, handelnKopf, ichLesen,
  umschalterText, zahlerPersonen, type Ich, type IchPerson,
} from "./ich";

/**
 * Die Beispiele unter beispiele/ich-*.json sind echte Antworten von
 * public.ich(), geholt vom lokalen Stack nach pnpm db:reset mit den Konten
 * aus supabase/seed.sql (Passwort nur lokal):
 *
 *   ich-vorstand.json  vorstand@tcm.local  (Vera Vorstand, volle Rechte)
 *   ich-eltern.json    eltern@tcm.local    (Eva Elternteil, vertritt Kai und Lina)
 *   ich-theke.json     theke@tcm.local     (Thekengerät, keine Person)
 *   ich-gesperrt.json  gesperrt@tcm.local  (Gerd Gesperrt, kein Zugang)
 *   ich-zahler.json    platzwart@tcm.local (Paul Platzwart, zahlt fuer Pia,
 *                                           vertritt sie nicht)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `ich-${name}.json`), "utf-8"));

const VERA = "00000000-0000-4000-a000-000000000001";
const EVA = "00000000-0000-4000-a000-000000000007";
const KAI = "00000000-0000-4000-a000-000000000008";
const LINA = "00000000-0000-4000-a000-000000000009";
const PAUL = "00000000-0000-4000-a000-000000000003";
const PIA = "00000000-0000-4000-a000-000000000013";

describe("ichLesen mit Antworten vom Stack", () => {
  it("Vorstand", () => {
    const ich = ichLesen(beispiel("vorstand"));
    expect(ich).toMatchObject({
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
    expect(ich.personen).toEqual([
      { id: VERA, vorname: "Vera", nachname: "Vorstand", minderjaehrig: false, mitglied: true, art: "selbst", onboarding_offen: false },
    ]);
  });

  it("Elternteil mit Kindern", () => {
    const ich = ichLesen(beispiel("eltern"));
    expect(ich.person?.id).toBe(EVA);
    expect(ich.mitglied).toBe(false);
    expect(ich.volle_rechte).toBe(false);
    expect(ich.personen.map((p) => [p.vorname, p.art, p.minderjaehrig])).toEqual([
      ["Eva", "selbst", false],
      ["Kai", "vertretung", true],
      ["Lina", "vertretung", true],
    ]);
  });

  it("Thekenkonto: Zugang ohne Person, ohne Angaben zum Mandat", () => {
    const ich = ichLesen(beispiel("theke"));
    expect(ich).toEqual({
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
      personen: [],
    });
  });

  it("Zahler ohne Vertretung", () => {
    const ich = ichLesen(beispiel("zahler"));
    expect(ich.person?.id).toBe(PAUL);
    expect(ich.rollen).toEqual(["platzwart"]);
    expect(ich.personen.map((p) => [p.id, p.vorname, p.art, p.minderjaehrig])).toEqual([
      [PAUL, "Paul", "selbst", false],
      [PIA, "Pia", "zahler", false],
    ]);
  });

  it("gesperrte Person: kein Zugang, mit Grund", () => {
    const ich = ichLesen(beispiel("gesperrt"));
    expect(ich.zugang).toBe(false);
    expect(ich.grund).toBe("gesperrt");
    expect(ich.person).toBeNull();
    expect(ich.braucht_mandat).toBe(false);
    expect(ich.personen).toEqual([]);
  });
});

describe("ichLesen wirft nie", () => {
  const LEER: Ich = {
    zugang: false, grund: null, theke: false, person: null, rollen: [], volle_rechte: false, mitglied: false,
    onboarding_offen: false, braucht_mandat: false, hat_mandat: false, personen: [],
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
      personen: [{ id: 1, vorname: null, art: 5, minderjaehrig: "ja" }, "x", null],
    });
    expect(ich.zugang).toBe(false);
    expect(ich.grund).toBeNull();
    expect(ich.theke).toBe(false);
    expect(ich.person).toBeNull();
    expect(ich.rollen).toEqual(["vorstand"]);
    expect(ich.volle_rechte).toBe(false);
    expect(ich.personen).toEqual([
      { id: "", vorname: "", nachname: "", minderjaehrig: false, mitglied: false, art: "", onboarding_offen: false },
    ]);
  });

  it("unbekannte Werte von art bleiben als Text stehen", () => {
    expect(ichLesen({ personen: [{ id: "x", art: "pate" }] }).personen[0]?.art).toBe("pate");
  });
});

/** Eva vertritt Kai und zahlt für Lina, ohne sie zu vertreten. */
const person = (id: string, vorname: string, art: string): IchPerson => ({
  id, vorname, nachname: "Elternteil", minderjaehrig: art !== "selbst", mitglied: true, art, onboarding_offen: false,
});
const FAMILIE: Ich = {
  ...ichLesen(beispiel("eltern")),
  personen: [person(EVA, "Eva", "selbst"), person(KAI, "Kai", "vertretung"), person(LINA, "Lina", "zahler")],
};

/**
 * Paul zahlt fuer Pia (echte Antwort vom Stack). Gegenprobe am Stack:
 * mein_beitrag und meine_forderungen nehmen den Kopf mit Pia an, mein_profil
 * lehnt ihn mit "Für diese Person darfst du nicht handeln." ab.
 */
describe("Zahler mit den echten Daten", () => {
  const ich = ichLesen(beispiel("zahler"));

  it("Pia steht nicht im Umschalter, aber in der Abrechnung", () => {
    expect(handelbarePersonen(ich).map((p) => p.id)).toEqual([PAUL]);
    expect(zahlerPersonen(ich).map((p) => p.id)).toEqual([PIA]);
    expect(abrechnungsPersonen(ich).map((p) => p.id)).toEqual([PAUL, PIA]);
  });

  it("handelnKopf bleibt fuer Pia leer, abrechnungKopf nennt sie", () => {
    expect(gewaehltePerson(ich, PIA)?.id).toBe(PAUL);
    expect(handelnKopf(ich, PIA)).toEqual({});
    expect(abrechnungKopf(ich, PIA)).toEqual({ [HANDELN_KOPF]: PIA });
  });

  it("abrechnungKopf leer fuer die eigene Person und Unbekannte", () => {
    expect(abrechnungKopf(ich, PAUL)).toEqual({});
    expect(abrechnungKopf(ich, "unbekannt")).toEqual({});
    expect(abrechnungKopf(ich, null)).toEqual({});
    expect(abrechnungKopf(ich, undefined)).toEqual({});
  });
});

describe("Abrechnung", () => {
  it("eigene Person, dann Vertretene, dann Zahler", () => {
    expect(abrechnungsPersonen(FAMILIE).map((p) => p.vorname)).toEqual(["Eva", "Kai", "Lina"]);
  });

  it("jede Person nur einmal, auch wenn sie doppelt geliefert wird", () => {
    const doppelt: Ich = {
      ...FAMILIE,
      personen: [...FAMILIE.personen, person(KAI, "Kai", "zahler"), person(LINA, "Lina", "zahler"), person(EVA, "Eva", "zahler")],
    };
    expect(abrechnungsPersonen(doppelt).map((p) => p.vorname)).toEqual(["Eva", "Kai", "Lina"]);
  });

  it("abrechnungKopf fuer Vertretene und Zahler, nicht fuer die eigene Person", () => {
    expect(abrechnungKopf(FAMILIE, KAI)).toEqual({ [HANDELN_KOPF]: KAI });
    expect(abrechnungKopf(FAMILIE, LINA)).toEqual({ [HANDELN_KOPF]: LINA });
    expect(abrechnungKopf(FAMILIE, EVA)).toEqual({});
  });

  it("ohne Person (Theke, kein Zugang) gibt es niemanden", () => {
    for (const name of ["theke", "gesperrt"]) {
      const ich = ichLesen(beispiel(name));
      expect(abrechnungsPersonen(ich)).toEqual([]);
      expect(abrechnungKopf(ich, PIA)).toEqual({});
    }
  });
});

describe("Umschalter", () => {
  it("eigene Person zuerst, dann die Vertretenen; Zahler nicht", () => {
    expect(handelbarePersonen(FAMILIE).map((p) => p.vorname)).toEqual(["Eva", "Kai"]);
    expect(zahlerPersonen(FAMILIE).map((p) => p.vorname)).toEqual(["Lina"]);
  });

  it("mit den echten Daten: beide Kinder handelbar", () => {
    expect(handelbarePersonen(ichLesen(beispiel("eltern"))).map((p) => p.id)).toEqual([EVA, KAI, LINA]);
  });

  it("ohne Person (Theke, kein Zugang) gibt es niemanden", () => {
    for (const name of ["theke", "gesperrt"]) {
      const ich = ichLesen(beispiel(name));
      expect(handelbarePersonen(ich)).toEqual([]);
      expect(gewaehltePerson(ich, null)).toBeNull();
      expect(handelnKopf(ich, null)).toEqual({});
    }
  });

  it("gewaehltePerson: erlaubt wird übernommen, sonst die eigene", () => {
    expect(gewaehltePerson(FAMILIE, KAI)?.id).toBe(KAI);
    expect(gewaehltePerson(FAMILIE, EVA)?.id).toBe(EVA);
    expect(gewaehltePerson(FAMILIE, LINA)?.id).toBe(EVA);
    expect(gewaehltePerson(FAMILIE, "unbekannt")?.id).toBe(EVA);
    expect(gewaehltePerson(FAMILIE, null)?.id).toBe(EVA);
    expect(gewaehltePerson(FAMILIE, undefined)?.id).toBe(EVA);
  });

  it("handelnKopf nur für eine vertretene Person", () => {
    expect(handelnKopf(FAMILIE, KAI)).toEqual({ [HANDELN_KOPF]: KAI });
    expect(HANDELN_KOPF).toBe("x-tcm-person");
  });

  it("handelnKopf leer für die eigene Person, Zahler und Unbekannte", () => {
    expect(handelnKopf(FAMILIE, EVA)).toEqual({});
    expect(handelnKopf(FAMILIE, LINA)).toEqual({});
    expect(handelnKopf(FAMILIE, "unbekannt")).toEqual({});
    expect(handelnKopf(FAMILIE, null)).toEqual({});
  });

  it("umschalterText: Ich (Vorname) für sich selbst, sonst der volle Name", () => {
    expect(umschalterText(FAMILIE, FAMILIE.personen[0]!)).toBe("Ich (Eva)");
    expect(umschalterText(FAMILIE, FAMILIE.personen[1]!)).toBe("Kai Elternteil");
  });
});
