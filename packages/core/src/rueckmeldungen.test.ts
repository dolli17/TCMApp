import { describe, expect, it } from "vitest";
import { funktion, migrationen } from "./geld-testhilfe";
import {
  IDEEN_SORTIERUNGEN, RUECKMELDUNG_GRENZEN, RUECKMELDUNG_PLATTFORMEN, RUECKMELDUNGSART_TEXT, RUECKMELDUNGSARTEN,
  rueckmeldungSchema,
} from "./rueckmeldungen";

const tabelle = () => migrationen().find((m) => m.sql.includes("create table public.rueckmeldungen ("))!.sql;

describe("Grenzen wie in der Datenbank", () => {
  it("Titel, Beschreibung und Version wie die Constraints", () => {
    const sql = tabelle();
    expect(sql).toContain(
      `char_length(titel) between ${RUECKMELDUNG_GRENZEN.titelMin} and ${RUECKMELDUNG_GRENZEN.titelMax}`,
    );
    expect(sql).toContain(`char_length(beschreibung) between 1 and ${RUECKMELDUNG_GRENZEN.beschreibungMax}`);
    expect(sql).toContain(`char_length(app_version) between 1 and ${RUECKMELDUNG_GRENZEN.versionMax}`);
    expect(sql).toContain(`plattform in (${RUECKMELDUNG_PLATTFORMEN.map((p) => `'${p}'`).join(", ")})`);
  });

  it("Constraint und RPC trimmen denselben Leerraum wie .trim()", () => {
    const leerraum = String.raw`E' \t\n\r'`;
    expect(tabelle()).toContain(`titel = btrim(titel, ${leerraum})`);
    expect(funktion("public.rueckmeldung_anlegen")).toContain(`btrim(coalesce(p_titel, ''), ${leerraum})`);
    expect(rueckmeldungSchema.safeParse({ art: "idee", titel: "\t\n\r " }).success).toBe(false);
  });

  it("Limit und Sortierungen wie in den RPCs", () => {
    expect(funktion("public.rueckmeldung_anlegen")).toContain(`>= ${RUECKMELDUNG_GRENZEN.jeTag} then`);
    expect(funktion("public.ideen")).toContain(
      `not in (${IDEEN_SORTIERUNGEN.map((s) => `'${s}'`).join(", ")})`,
    );
  });

  it("jede Art hat eine Bezeichnung", () => {
    expect(Object.keys(RUECKMELDUNGSART_TEXT).sort()).toEqual([...RUECKMELDUNGSARTEN].sort());
  });
});

describe("rueckmeldungSchema", () => {
  it("trimmt und macht eine leere Beschreibung zu null", () => {
    expect(rueckmeldungSchema.parse({ art: "idee", titel: "  Licht  ", beschreibung: "   " })).toEqual({
      art: "idee",
      titel: "Licht",
      beschreibung: null,
    });
    expect(rueckmeldungSchema.parse({ art: "fehler", titel: "Knopf", beschreibung: " kaputt " }).beschreibung).toBe("kaputt");
    expect(rueckmeldungSchema.parse({ art: "fehler", titel: "Knopf" }).beschreibung).toBeNull();
  });

  it("weist mit den Sätzen der Datenbank ab", () => {
    const fehler = (eingabe: unknown) => rueckmeldungSchema.safeParse(eingabe).error?.issues[0]?.message;
    expect(fehler({ art: "idee", titel: " ab " })).toBe("Der Titel braucht mindestens 3 Zeichen.");
    expect(fehler({ art: "idee", titel: "x".repeat(121) })).toBe("Der Titel darf höchstens 120 Zeichen lang sein.");
    expect(fehler({ art: "idee", titel: "Titel", beschreibung: "x".repeat(2001) })).toBe(
      "Die Beschreibung darf höchstens 2000 Zeichen lang sein.",
    );
    expect(fehler({ art: "lob", titel: "Titel" })).toBe("Bitte wähle, ob es eine Idee oder ein Fehler ist.");
    expect(rueckmeldungSchema.safeParse({ art: "idee", titel: "x".repeat(120) }).success).toBe(true);
    const sql = funktion("public.rueckmeldung_anlegen")!;
    for (const satz of [
      "Der Titel braucht mindestens 3 Zeichen.",
      "Der Titel darf höchstens 120 Zeichen lang sein.",
      "Die Beschreibung darf höchstens 2000 Zeichen lang sein.",
      "Bitte wähle, ob es eine Idee oder ein Fehler ist.",
    ]) {
      expect(sql, satz).toContain(`'${satz}'`);
    }
  });
});
