import { describe, expect, it } from "vitest";
import { arbeitsdienstText, stundenAnzahl, type ArbeitsdienstZeile } from "./arbeitsdienst";
import { funktion } from "./geld-testhilfe";
import { formatCents } from "./money";

const zeile = (z: Partial<ArbeitsdienstZeile>): ArbeitsdienstZeile => ({
  jahr: 2026, soll: 10, ist: 4, fehlend: 6, abgerechnet: false, betrag_cent: 9000, forderung_id: null, ...z,
});

describe("stundenAnzahl", () => {
  it("Einzahl, Mehrzahl, Komma", () => {
    expect(stundenAnzahl(1)).toBe("1 Stunde");
    expect(stundenAnzahl(2)).toBe("2 Stunden");
    expect(stundenAnzahl(1.5)).toBe("1,5 Stunden");
    expect(stundenAnzahl(0)).toBe("0 Stunden");
  });
});

describe("arbeitsdienstText", () => {
  it("Stunden fehlen: mit dem Betrag, der dafuer anfiele", () => {
    expect(arbeitsdienstText(zeile({}))).toEqual({
      fall: "fehlt",
      kurz: "4 von 10 Stunden",
      satz: `Für 2026 fehlen noch 6 Stunden. Bleiben sie offen, berechnet der Verein dafür ${formatCents(9000)}.`,
    });
    expect(arbeitsdienstText(zeile({ ist: 9.5, fehlend: 0.5, betrag_cent: 750 })).kurz).toBe("9,5 von 10 Stunden");
    expect(arbeitsdienstText(zeile({ soll: 1, ist: 0, fehlend: 1, betrag_cent: 1500 })).satz)
      .toBe(`Für 2026 fehlt noch 1 Stunde. Bleibt sie offen, berechnet der Verein dafür ${formatCents(1500)}.`);
    expect(arbeitsdienstText(zeile({ jahr: 2025, abgerechnet: true, soll: 1, ist: 0, fehlend: 1, betrag_cent: 1500 })).satz)
      .toBe(`Der Arbeitsdienst für 2025 ist abgerechnet: 1 Stunde fehlte, dafür wurden ${formatCents(1500)} berechnet.`);
  });

  it("Stunden können fehlen, ohne dass ein Ersatzbetrag anfällt", () => {
    expect(arbeitsdienstText(zeile({ betrag_cent: 0 })).satz).toBe("Für 2026 fehlen noch 6 Stunden.");
    expect(arbeitsdienstText(zeile({ betrag_cent: 0, abgerechnet: true })).satz)
      .toBe("Der Arbeitsdienst für 2026 ist abgerechnet. Es wurde kein Ersatzbetrag berechnet.");
  });

  it("Soll erfuellt, auch uebererfuellt", () => {
    expect(arbeitsdienstText(zeile({ ist: 10, fehlend: 0, betrag_cent: 0 }))).toEqual({
      fall: "erfuellt", kurz: "10 von 10 Stunden · erfüllt", satz: "Du hast deinen Arbeitsdienst für 2026 erfüllt.",
    });
    expect(arbeitsdienstText(zeile({ ist: 12, fehlend: 0, betrag_cent: 0 })).fall).toBe("erfuellt");
  });

  it("kein Soll", () => {
    expect(arbeitsdienstText(zeile({ soll: 0, ist: 0, fehlend: 0, betrag_cent: 0 }))).toEqual({
      fall: "kein_soll", kurz: "Kein Arbeitsdienst", satz: "Für 2026 ist für dich kein Arbeitsdienst vorgesehen.",
    });
    expect(arbeitsdienstText(zeile({ soll: 0, ist: 3, fehlend: 0, betrag_cent: 0 })).satz)
      .toBe("Für 2026 ist für dich kein Arbeitsdienst vorgesehen. Eingetragen sind trotzdem 3 Stunden, danke!");
  });

  it("abgerechnet, mit und ohne Betrag", () => {
    expect(arbeitsdienstText(zeile({ jahr: 2025, abgerechnet: true, forderung_id: "f1" }))).toEqual({
      fall: "abgerechnet",
      kurz: "4 von 10 Stunden · abgerechnet",
      satz: `Der Arbeitsdienst für 2025 ist abgerechnet: 6 Stunden fehlten, dafür wurden ${formatCents(9000)} berechnet.`,
    });
    expect(arbeitsdienstText(zeile({ jahr: 2025, abgerechnet: true, ist: 10, fehlend: 0, betrag_cent: 0 })).satz)
      .toBe("Der Arbeitsdienst für 2025 ist abgerechnet, es fehlte keine Stunde.");
  });

  it("die Datenbank rechnet Fehlend und Betrag (mein_arbeitsdienst)", () => {
    const sql = funktion("public.mein_arbeitsdienst")!;
    expect(sql).toContain("greatest(v_soll - v_ist, 0)");
    expect(sql).toContain("arbeitsdienst.stundensatz_cent");
  });
});
