import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  ANTRAG_BESTAETIGUNG, ANTRAG_PERSON_FELDER, ANTRAG_TEXT, antragAkteLesen,
  antragAusKontoEingabe, antragBestaetigungStand, antragEingabe, ANTRAGSPERSONENSTAND, antragsstand,
  ANTRAGSSTAND, einladenNachAnnahme, istMinderjaehrig, personAkteLesen,
} from "./antrag";
import type { Database } from "./database.types";

const hier = dirname(fileURLToPath(import.meta.url));
const MIGRATIONEN = join(hier, "..", "..", "..", "supabase", "migrations");
const DATEIEN = readdirSync(MIGRATIONEN).filter((d) => d.startsWith("2027") && d.endsWith(".sql")).sort();
const SQL = DATEIEN.map((d) => readFileSync(join(MIGRATIONEN, d), "utf-8")).join("\n");

/**
 * Die Beispiele sind echte Antworten vom lokalen Stack (supabase/seed.sql),
 * geholt mit vorstand@tcm.local (Vera Vorstand, volle Rechte):
 *
 *   antrag_akte.json  antrag_akte('00000000-0000-4000-c000-000000000001'),
 *                     Finn Familie, minderjährig; Frida Familie stimmt als
 *                     erziehungsberechtigte Person zu
 *   person_akte.json  person_akte('00000000-0000-4000-a000-000000000008'),
 *                     Kai Elternteil, minderjährig, mit eigenem Zugang
 */
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(hier, "beispiele", `${name}.json`), "utf-8"));

/** Der Körper der letzten Fassung einer Funktion in den Migrationen. */
function letzteFassung(name: string): string {
  const muster = new RegExp(`create (or replace )?function ${name.replace(".", "\\.")}\\(`, "g");
  let start = -1;
  for (const t of SQL.matchAll(muster)) start = t.index;
  if (start < 0) throw new Error(`${name} fehlt in den Migrationen`);
  const ende = SQL.indexOf("\n$$;", start);
  return SQL.slice(start, ende);
}

describe("erlaubte Schlüssel wie in der Migration", () => {
  it("die Person (private.antragsperson_eingabe)", () => {
    const t = /v_erlaubt constant text\[\] := array\[([^\]]*)\]/.exec(letzteFassung("private.antragsperson_eingabe"));
    expect(t, "v_erlaubt fehlt in antragsperson_eingabe").not.toBeNull();
    expect([...ANTRAG_PERSON_FELDER]).toEqual([...t![1]!.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]!));
  });

  it("p_daten von antrag_beginnen und antrag_aus_konto", () => {
    expect(letzteFassung("public.antrag_beginnen"))
      .toContain("if v_feld not in ('nachricht', 'kontakt_email', 'person', 'erziehungsberechtigt') then");
    expect(letzteFassung("public.antrag_aus_konto"))
      .toContain("if v_feld not in ('nachricht', 'erziehungsberechtigt') then");
    expect(letzteFassung("private.antrag_erziehungsberechtigt"))
      .toContain("if v_feld not in ('name', 'zustimmung') then");
  });
});

describe("Sätze wortgleich mit der Datenbank", () => {
  it.each(Object.entries(ANTRAG_TEXT))("%s", (_, satz) => {
    expect(SQL).toContain(`'${satz}'`);
  });
});

const ANNA = {
  vorname: " Anna ", nachname: "Neu", geburtsdatum: "1990-01-01",
  email: " Anna@Example.COM ", geschlecht: "weiblich", telefon: "", titel: null,
};

describe("antragEingabe", () => {
  it("baut p_daten: leere Texte fallen weg, E-Mail klein", () => {
    expect(antragEingabe({ nachricht: "  ", kontakt_email: " Anna@Example.COM ", person: ANNA })).toEqual({
      ok: true,
      daten: {
        kontakt_email: "anna@example.com",
        person: {
          vorname: "Anna", nachname: "Neu", geburtsdatum: "1990-01-01",
          email: "anna@example.com", geschlecht: "weiblich",
        },
      },
    });
  });

  it("nimmt Nachricht und erziehungsberechtigte Person mit, unbekannte Felder fallen weg", () => {
    const r = antragEingabe({
      nachricht: " Hallo ",
      kontakt_email: "",
      person: { vorname: "Finn", nachname: "Neu", geburtsdatum: "2016-07-08", ...{ hobby: "Tennis" } },
      erziehungsberechtigt: { name: " Frida Neu ", zustimmung: true },
    });
    expect(r).toEqual({
      ok: true,
      daten: {
        nachricht: "Hallo",
        person: { vorname: "Finn", nachname: "Neu", geburtsdatum: "2016-07-08" },
        erziehungsberechtigt: { name: "Frida Neu", zustimmung: true },
      },
    });
  });

  it("ohne Namen und ohne Zustimmung fehlt die erziehungsberechtigte Person", () => {
    const r = antragEingabe({ person: ANNA, erziehungsberechtigt: { name: " ", zustimmung: false } });
    expect(r.ok && "erziehungsberechtigt" in r.daten).toBe(false);
  });

  it("angefangen braucht sie Namen und Zustimmung", () => {
    expect(antragEingabe({ person: ANNA, erziehungsberechtigt: { name: "", zustimmung: true } }))
      .toEqual({ ok: false, meldung: "Bitte den Namen einer erziehungsberechtigten Person angeben." });
    expect(antragEingabe({ person: ANNA, erziehungsberechtigt: { name: "Frida" } }))
      .toEqual({ ok: false, meldung: "Bitte die Zustimmung der erziehungsberechtigten Person bestätigen." });
  });

  it("Vor- und Nachname, Geburtsdatum", () => {
    expect(antragEingabe({ person: { ...ANNA, nachname: " " } }))
      .toEqual({ ok: false, meldung: "Bitte Vor- und Nachnamen angeben." });
    expect(antragEingabe({ person: { ...ANNA, geburtsdatum: "" } }))
      .toEqual({ ok: false, meldung: "Bitte das Geburtsdatum angeben." });
  });
});

describe("antragAusKontoEingabe", () => {
  it("Nachricht und erziehungsberechtigte Person, leere fallen weg", () => {
    expect(antragAusKontoEingabe({ nachricht: "Gern" })).toEqual({ ok: true, daten: { nachricht: "Gern" } });
    expect(antragAusKontoEingabe({ nachricht: " ", erziehungsberechtigt: null })).toEqual({ ok: true, daten: {} });
    expect(antragAusKontoEingabe({ erziehungsberechtigt: { name: "Frida", zustimmung: true } }))
      .toEqual({ ok: true, daten: { erziehungsberechtigt: { name: "Frida", zustimmung: true } } });
    expect(antragAusKontoEingabe({ erziehungsberechtigt: { name: "Frida" } }))
      .toEqual({ ok: false, meldung: "Bitte die Zustimmung der erziehungsberechtigten Person bestätigen." });
  });
});

describe("istMinderjaehrig (nur für den Antrag)", () => {
  it("bis zum Tag vor dem 18. Geburtstag", () => {
    expect(istMinderjaehrig("2008-10-15", "2026-10-14")).toBe(true);
    expect(istMinderjaehrig("2008-10-14", "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("2008-10-13", "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("2014-01-01", "2026-10-14")).toBe(true);
    expect(istMinderjaehrig("1990-06-15", "2026-10-14")).toBe(false);
  });

  it("29. Februar: im Gemeinjahr am 1. März volljährig (§ 188 Abs. 3 BGB), wie private.volljaehrig_am", () => {
    expect(istMinderjaehrig("2008-02-29", "2026-02-27")).toBe(true);
    expect(istMinderjaehrig("2008-02-29", "2026-02-28")).toBe(true);
    expect(istMinderjaehrig("2008-02-29", "2026-03-01")).toBe(false);
    expect(istMinderjaehrig("2010-03-01", "2028-02-29")).toBe(true);
    expect(istMinderjaehrig("2010-03-01", "2028-03-01")).toBe(false);
    expect(istMinderjaehrig("18.12.2010", "2026-12-18")).toBe(false);
    expect(istMinderjaehrig("2012-02-29", "2030-02-27")).toBe(true);
    expect(istMinderjaehrig("2010-02-28", "2028-02-28")).toBe(false);
    expect(letzteFassung("private.volljaehrig_am")).toContain("then make_date(extract(year from p_geburtsdatum)::integer + 18, 3, 1)");
  });

  it("ohne Geburtsdatum nicht minderjährig", () => {
    expect(istMinderjaehrig(null, "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("", "2026-10-14")).toBe(false);
  });

  it("nimmt auch Date-Objekte", () => {
    expect(istMinderjaehrig(new Date(2015, 4, 1), new Date(2026, 9, 14))).toBe(true);
  });
});

describe("Stände", () => {
  it("jeder Wert des Enums antragsstand hat eine Beschriftung", () => {
    const werte: Database["public"]["Enums"]["antragsstand"][] = ["neu", "angenommen", "abgelehnt"];
    expect(Object.keys(ANTRAGSPERSONENSTAND).sort()).toEqual([...werte].sort());
    expect(SQL).toContain("create type public.antragsstand as enum ('neu', 'angenommen', 'abgelehnt');");
  });

  it("der Stand des Antrags folgt den Filtern von antraege_uebersicht", () => {
    expect(letzteFassung("public.antraege_uebersicht")).toContain("not in ('offen', 'erledigt', 'spam')");
    expect(Object.keys(ANTRAGSSTAND)).toEqual(["offen", "erledigt", "spam"]);
    expect(antragsstand({ offen: true, spam_am: null })).toBe("offen");
    expect(antragsstand({ offen: false, spam_am: null })).toBe("erledigt");
    expect(antragsstand({ offen: true, spam_am: "2026-12-01T00:00:00Z" })).toBe("spam");
  });
});

describe("Bestätigung", () => {
  it("jede Rückgabe der beiden RPCs hat Titel und Hinweis", () => {
    const stand = letzteFassung("public.antrag_bestaetigung_stand");
    const bestaetigen = letzteFassung("public.antrag_bestaetigen");
    for (const w of ["bestaetigt", "offen", "abgelaufen"]) expect(stand).toContain(`'${w}'`);
    for (const w of ["bestaetigt", "schon_bestaetigt", "abgelaufen"]) expect(bestaetigen).toContain(`'${w}'`);
    for (const t of Object.values(ANTRAG_BESTAETIGUNG)) {
      expect(t.titel).not.toBe("");
      expect(t.hinweis).not.toBe("");
    }
  });

  it("Unbekanntes gilt als abgelaufen", () => {
    expect(antragBestaetigungStand("offen")).toBe("offen");
    expect(antragBestaetigungStand("schon_bestaetigt")).toBe("schon_bestaetigt");
    expect(antragBestaetigungStand("pending")).toBe("abgelaufen");
    expect(antragBestaetigungStand("toString")).toBe("abgelaufen");
    expect(antragBestaetigungStand(null)).toBe("abgelaufen");
  });
});

describe("antragAkteLesen", () => {
  it("echte Antwort: Finn Familie mit Zustimmung von Frida", () => {
    const akte = antragAkteLesen(beispiel("antrag_akte"));
    expect(akte.antrag).toMatchObject({
      id: "00000000-0000-4000-c000-000000000001",
      email: "familie@tcm.local",
      antragsteller_id: null,
      nachricht: "Finn möchte gern im Training mitspielen.",
      spam_am: null,
      offen: true,
    });
    expect(akte.antrag.bestaetigt_am).not.toBeNull();
    expect(akte.person).toMatchObject({
      vorname: "Finn", minderjaehrig: true, stand: "neu", email: null,
      erziehungsberechtigt_name: "Frida Familie", dubletten: [],
    });
    expect(akte.person!.erziehungsberechtigt_zugestimmt_am).not.toBeNull();
    expect(akte.person!.gewuenschte_beitragsart_id).not.toBeNull();
  });

  it("liest Dubletten", () => {
    const akte = antragAkteLesen({
      antrag: {},
      person: { dubletten: [{ person_id: "p", vorname: "A", nachname: "B", geburtsdatum: null, email: 3, stand: "mitglied" }, "x"] },
    });
    expect(akte.person!.dubletten).toEqual([
      { person_id: "p", vorname: "A", nachname: "B", geburtsdatum: null, email: null, stand: "mitglied" },
    ]);
  });

  it.each([null, {}, "x", { antrag: 3, person: [] }])("%j ergibt die Vorgaben", (json) => {
    const akte = antragAkteLesen(json);
    expect(akte.person).toBeNull();
    expect(akte.antrag).toEqual({
      id: "", email: "", antragsteller_id: null, nachricht: null, eingegangen_am: "",
      bestaetigt_am: null, spam_am: null, offen: false,
    });
  });

  it("falsche Typen in der Person", () => {
    const p = antragAkteLesen({ person: { vorname: 3, erziehungsberechtigt_name: 5, dubletten: "x" } }).person;
    expect(p).toMatchObject({ vorname: "", erziehungsberechtigt_name: null, dubletten: [] });
  });
});

describe("personAkteLesen", () => {
  it("echte Antwort: Kai, minderjährig, mit eigenem Zugang", () => {
    const akte = personAkteLesen(beispiel("person_akte"));
    expect(akte.person).toMatchObject({
      id: "00000000-0000-4000-a000-000000000008",
      vorname: "Kai",
      nachname: "Elternteil",
      email: "kai@tcm.local",
      auth_user_id: "00000000-0000-4000-b000-000000000008",
      gesperrt_am: null,
      herkunft: "app",
    });
    expect(akte.mitglied).toBe(true);
    expect(akte.rollen).toEqual([]);
    expect(akte.mitgliedschaften).toHaveLength(1);
    expect(akte.mitgliedschaften[0]).toMatchObject({
      nummer: "7", ende: null, spielrecht: "eigener_verein", schluessel: false,
      pfand_vor_app: false, pfand_rueckgabe_am: null, pfand_stand: null, partner: null,
    });
    expect(akte.pfand_cent).toBe(5000);
    expect(akte.mitgliedschaften[0]).not.toHaveProperty("zahler_id");
    expect(Object.keys(beispiel("person_akte") as object).sort())
      .toEqual(["mitglied", "mitgliedschaften", "person", "pfand_cent", "rollen"]);
  });

  it("Partner der Beitragsgemeinschaft und Pfand", () => {
    const partner = { person_id: "p", mitgliedschaft_id: "m", name: "Clara Club" };
    const lies = (m: object) => personAkteLesen({ mitgliedschaften: [m] }).mitgliedschaften[0]!;
    expect(lies({ partner, pfand_stand: "offen", pfand_vor_app: true })).toMatchObject({
      partner, pfand_stand: "offen", pfand_vor_app: true,
    });
    expect(lies({ partner: "x", pfand_stand: 3 })).toMatchObject({ partner: null, pfand_stand: null });
  });

  it.each([null, {}, 5, { person: "x", rollen: {} }])("%j ergibt die Vorgaben", (json) => {
    const akte = personAkteLesen(json);
    expect(akte.person.id).toBe("");
    expect(akte.person.email).toBeNull();
    expect(akte).toMatchObject({ mitglied: false, mitgliedschaften: [], rollen: [] });
  });

  it("unbekannte Rolle bleibt als Text", () => {
    expect(personAkteLesen({ rollen: [{ rolle: "kassierer", erteilt_am: 1 }] }).rollen).toEqual([
      { rolle: "kassierer", erteilt_am: null, erteilt_von: null },
    ]);
  });
});

describe("einladenNachAnnahme", () => {
  it("die Person, wenn einladen wahr ist", () => {
    expect(einladenNachAnnahme([{ person_id: "k", mitgliedschaft_id: "m", nummer: "1", einladen: true }])).toBe("k");
    expect(einladenNachAnnahme([{ person_id: "k", mitgliedschaft_id: "m", nummer: "1", einladen: false }])).toBeNull();
    expect(einladenNachAnnahme({ person_id: "k", einladen: true })).toBe("k");
  });

  it("wirft nie", () => {
    expect(einladenNachAnnahme(null)).toBeNull();
    expect(einladenNachAnnahme([])).toBeNull();
    expect(einladenNachAnnahme([{ einladen: "ja", person_id: "k" }])).toBeNull();
    expect(einladenNachAnnahme([{ einladen: true, person_id: "" }])).toBeNull();
  });

  it("die Spalte heißt in der Datenbank einladen", () => {
    expect(letzteFassung("public.antragsperson_annehmen"))
      .toContain("returns table (person_id uuid, mitgliedschaft_id uuid, nummer text, einladen boolean)");
  });
});
