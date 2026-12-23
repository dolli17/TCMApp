import { describe, expect, it } from "vitest";
import { mitspielerNamen, mitText } from "./termin";

// meine_buchungen nennt in `spieler` alle Mitspieler, auch einen selbst, wenn
// man nicht gebucht hat. Wer gebucht hat, steht nur in `bucher_name`.
describe("Mitspieler des eigenen Termins", () => {
  const gebucht = { bin_bucher: true, bucher_name: "Bernd Block", spieler: ["Clara Cross", "Gast Eins"] };

  it("selbst gebucht: alle Mitspieler", () => {
    expect(mitspielerNamen(gebucht, "Bernd Block")).toEqual(["Clara Cross", "Gast Eins"]);
    expect(mitText(gebucht, "Bernd Block")).toBe("mit Clara Cross, Gast Eins");
  });

  it("als Mitspielerin: wer gebucht hat zuerst, man selbst fehlt", () => {
    const dabei = { ...gebucht, bin_bucher: false };
    expect(mitspielerNamen(dabei, "Clara Cross")).toEqual(["Bernd Block", "Gast Eins"]);
    expect(mitText(dabei, "Clara Cross")).toBe("mit Bernd Block, Gast Eins");
  });

  it("wer genauso heißt, bleibt stehen", () => {
    const dabei = { bin_bucher: false, bucher_name: "Bernd Block", spieler: ["Clara Cross", "Clara Cross"] };
    expect(mitspielerNamen(dabei, "Clara Cross")).toEqual(["Bernd Block", "Clara Cross"]);
  });

  it("noch allein: der Satz nennt, dass man selbst gebucht hat", () => {
    expect(mitText({ ...gebucht, spieler: [] }, "Bernd Block")).toBe("Du hast gebucht");
  });

  it("ohne Namen des Buchenden bleibt der Satz verständlich", () => {
    expect(mitText({ bin_bucher: false, bucher_name: null, spieler: ["Clara Cross"] }, "Clara Cross")).toBe("Du spielst mit");
  });
});
