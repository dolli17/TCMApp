import { describe, expect, it } from "vitest";
import { hatPlatzRechte, hatVolleRechte, ROLLEN, rollenLabel, rollenMarken } from "./rollen";

describe("ROLLEN", () => {
  it("Vorstand, App Admin, Platzwart in dieser Reihenfolge", () => {
    expect(ROLLEN.map((r) => r.rolle)).toEqual(["vorstand", "app_admin", "platzwart"]);
  });

  it("volle Rechte brauchen einen Zugang, der Platzwart nicht", () => {
    expect(ROLLEN.map((r) => [r.rolle, r.brauchtZugang])).toEqual([
      ["vorstand", true],
      ["app_admin", true],
      ["platzwart", false],
    ]);
  });
});

describe("hatVolleRechte", () => {
  it("Vorstand und App Admin dürfen alles", () => {
    expect(hatVolleRechte(["vorstand"])).toBe(true);
    expect(hatVolleRechte(["platzwart", "app_admin"])).toBe(true);
  });

  it("Platzwart und Personen ohne Rolle nicht", () => {
    expect(hatVolleRechte(["platzwart"])).toBe(false);
    expect(hatVolleRechte([])).toBe(false);
  });

  it("alte englische Werte zählen nicht mehr", () => {
    expect(hatVolleRechte(["board", "admin"])).toBe(false);
  });
});

describe("hatPlatzRechte", () => {
  it("Vorstand, App Admin und Platzwart verwalten die Plätze", () => {
    expect(hatPlatzRechte(["vorstand"])).toBe(true);
    expect(hatPlatzRechte(["app_admin"])).toBe(true);
    expect(hatPlatzRechte(["platzwart"])).toBe(true);
  });

  it("ohne Rolle nicht", () => {
    expect(hatPlatzRechte([])).toBe(false);
    expect(hatPlatzRechte(["groundskeeper"])).toBe(false);
  });
});

describe("rollenLabel", () => {
  it("übersetzt die Werte", () => {
    expect(rollenLabel("vorstand")).toBe("Vorstand");
    expect(rollenLabel("app_admin")).toBe("App Admin");
    expect(rollenLabel("platzwart")).toBe("Platzwart");
  });

  it("kein Sonderfall mehr für member; Unbekanntes bleibt stehen", () => {
    expect(rollenLabel("member")).toBe("member");
  });
});

describe("rollenMarken", () => {
  it("nur die Rollen, in der Reihenfolge von ROLLEN", () => {
    expect(rollenMarken(["platzwart", "vorstand"])).toEqual(["Vorstand", "Platzwart"]);
  });

  it("leer ohne Rollen", () => {
    expect(rollenMarken([])).toEqual([]);
    expect(rollenMarken(null)).toEqual([]);
    expect(rollenMarken(undefined)).toEqual([]);
  });

  it("unbekannte Werte fallen weg", () => {
    expect(rollenMarken(["trainer", "app_admin"])).toEqual(["App Admin"]);
  });
});
