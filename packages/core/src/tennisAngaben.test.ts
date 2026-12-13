import { describe, expect, it } from "vitest";
import { LK_TEXT } from "./mitspielerFilter";
import { NULIGA_ID_FEHLER, tennisEingabePruefen, tennisKurzfassung } from "./tennisAngaben";

describe("tennisEingabePruefen", () => {
  it("normalisiert die LK und schickt beide Werte als Änderung für person_aendern", () => {
    expect(tennisEingabePruefen({ lk: "lk 14.5", nuliga_id: " 12345678 " })).toEqual({
      ok: true,
      aenderung: { lk: "LK14,5", nuliga_id: "12345678" },
    });
  });

  it("leere Eingaben werden null", () => {
    expect(tennisEingabePruefen({ lk: "  ", nuliga_id: null })).toEqual({
      ok: true,
      aenderung: { lk: null, nuliga_id: null },
    });
    expect(tennisEingabePruefen({ lk: undefined, nuliga_id: "   " })).toEqual({
      ok: true,
      aenderung: { lk: null, nuliga_id: null },
    });
  });

  it("weist eine ungültige LK mit den Sätzen der Datenbank ab", () => {
    expect(tennisEingabePruefen({ lk: "30", nuliga_id: "" })).toEqual({ ok: false, meldung: LK_TEXT.bereich });
    expect(tennisEingabePruefen({ lk: "0,5", nuliga_id: "" })).toEqual({ ok: false, meldung: LK_TEXT.bereich });
    expect(tennisEingabePruefen({ lk: "gut", nuliga_id: "" })).toEqual({ ok: false, meldung: LK_TEXT.bereich });
    expect(tennisEingabePruefen({ lk: "14,55", nuliga_id: "" })).toEqual({ ok: false, meldung: LK_TEXT.nachkomma });
    expect(tennisEingabePruefen({ lk: "30,55", nuliga_id: "" })).toEqual({ ok: false, meldung: LK_TEXT.bereich });
  });

  it("nimmt an, was die Datenbank annimmt", () => {
    for (const [ein, aus] of [["LK 14,5", "LK14,5"], ["14.50", "LK14,5"], ["25", "LK25,0"], ["lk1", "LK1,0"]] as const) {
      expect(tennisEingabePruefen({ lk: ein, nuliga_id: "" }), ein).toEqual({ ok: true, aenderung: { lk: aus, nuliga_id: null } });
    }
  });

  it("weist eine zu lange nuLiga-ID ab", () => {
    expect(tennisEingabePruefen({ lk: "", nuliga_id: "x".repeat(40) }).ok).toBe(true);
    expect(tennisEingabePruefen({ lk: "", nuliga_id: "x".repeat(41) })).toEqual({
      ok: false,
      meldung: NULIGA_ID_FEHLER,
    });
  });
});

describe("tennisKurzfassung", () => {
  it("nennt, was gesetzt ist", () => {
    expect(tennisKurzfassung({ lk: "LK14,5", nuliga_id: "12345678" })).toBe("LK14,5 · nuLiga 12345678");
    expect(tennisKurzfassung({ lk: "LK7,0", nuliga_id: null })).toBe("LK7,0");
    expect(tennisKurzfassung({ lk: null, nuliga_id: "12345678" })).toBe("nuLiga 12345678");
  });

  it("sagt, wenn nichts da ist", () => {
    expect(tennisKurzfassung({ lk: null, nuliga_id: " " })).toBe("Noch keine Angaben");
    expect(tennisKurzfassung(null)).toBe("Noch keine Angaben");
  });
});
