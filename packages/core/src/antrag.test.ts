import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  ANTRAG_BESTAETIGUNG, ANTRAG_KONTO_PERSON_FELDER, ANTRAG_PERSON_FELDER, ANTRAG_TEXT, antragAkteLesen,
  antragAusKontoEingabe, antragBestaetigungStand, antragEingabe, ANTRAGSPERSONENSTAND, antragsstand,
  ANTRAGSSTAND, einladenNachAnnahme, personAkteLesen,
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
 *                     Frida Familie (wird nicht Mitglied) mit Sohn Finn
 *   person_akte.json  person_akte('00000000-0000-4000-a000-000000000008'),
 *                     Kai Elternteil, minderjährig, vertreten von Eva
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

/** Die Liste v_erlaubt einer Funktion. */
function erlaubt(name: string): string[] {
  const t = /v_erlaubt constant text\[\] := array\[([^\]]*)\]/.exec(letzteFassung(name));
  if (!t) throw new Error(`v_erlaubt fehlt in ${name}`);
  return [...t[1]!.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]!);
}

describe("erlaubte Schlüssel wie in der Migration", () => {
  it("antrag_beginnen", () => {
    expect([...ANTRAG_PERSON_FELDER]).toEqual(erlaubt("public.antrag_beginnen"));
  });
  it("antrag_aus_konto", () => {
    expect([...ANTRAG_KONTO_PERSON_FELDER]).toEqual(erlaubt("public.antrag_aus_konto"));
  });
});

describe("Sätze wortgleich mit der Datenbank", () => {
  it.each(Object.entries(ANTRAG_TEXT))("%s", (_, satz) => {
    expect(SQL).toContain(`'${satz}'`);
  });
});

const ANNA = {
  ist_antragsteller: true, vorname: " Anna ", nachname: "Neu", geburtsdatum: "1990-01-01",
  email: " Anna@Example.COM ", geschlecht: "weiblich", telefon: "", titel: null,
};

describe("antragEingabe", () => {
  it("baut p_daten: leere Texte fallen weg, E-Mail klein, Wahrheitswerte gesetzt", () => {
    expect(antragEingabe({ nachricht: "  ", personen: [ANNA] })).toEqual({
      ok: true,
      daten: {
        personen: [{
          ist_antragsteller: true, wird_mitglied: true, vorname: "Anna", nachname: "Neu",
          geburtsdatum: "1990-01-01", email: "anna@example.com", geschlecht: "weiblich",
        }],
      },
    });
  });

  it("nimmt die Nachricht und weitere Personen mit, unbekannte Felder fallen weg", () => {
    const r = antragEingabe({
      nachricht: " Hallo ",
      personen: [
        { ...ANNA, wird_mitglied: false },
        { vorname: "Finn", nachname: "Neu", geburtsdatum: "2016-07-08", ...{ hobby: "Tennis" } },
      ],
    });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.daten.nachricht).toBe("Hallo");
    expect(r.daten.personen[0]!.wird_mitglied).toBe(false);
    expect(r.daten.personen[1]).toEqual({
      ist_antragsteller: false, wird_mitglied: true, vorname: "Finn", nachname: "Neu", geburtsdatum: "2016-07-08",
    });
    for (const p of r.daten.personen) {
      for (const k of Object.keys(p)) expect(ANTRAG_PERSON_FELDER).toContain(k);
    }
  });

  it("ohne Person", () => {
    expect(antragEingabe({ personen: [] })).toEqual({ ok: false, meldung: "Bitte mindestens eine Person angeben." });
  });

  it("genau ein Antragsteller", () => {
    const ohne = { ...ANNA, ist_antragsteller: false };
    expect(antragEingabe({ personen: [ohne] })).toEqual({ ok: false, meldung: "Genau eine Person stellt den Antrag." });
    expect(antragEingabe({ personen: [ANNA, ANNA] })).toEqual({ ok: false, meldung: "Genau eine Person stellt den Antrag." });
  });

  it("Vor- und Nachname, Geburtsdatum; bei einer Person ohne Namen davor", () => {
    expect(antragEingabe({ personen: [{ ...ANNA, nachname: " " }] }))
      .toEqual({ ok: false, meldung: "Bitte Vor- und Nachnamen angeben." });
    expect(antragEingabe({ personen: [{ ...ANNA, geburtsdatum: "" }] }))
      .toEqual({ ok: false, meldung: "Bitte das Geburtsdatum angeben." });
  });

  it("bei mehreren Personen mit Namen davor, wie private.antragsperson_praefix", () => {
    expect(antragEingabe({ personen: [ANNA, { vorname: "Finn", nachname: "Neu" }] }))
      .toEqual({ ok: false, meldung: "Finn Neu: Bitte das Geburtsdatum angeben." });
    expect(antragEingabe({ personen: [ANNA, { geburtsdatum: "2016-07-08" }] }))
      .toEqual({ ok: false, meldung: "Person 2: Bitte Vor- und Nachnamen angeben." });
  });
});

describe("antragAusKontoEingabe", () => {
  const KAI = "00000000-0000-4000-a000-000000000008";

  it("Kinder als person_id, dann die neuen Personen", () => {
    expect(antragAusKontoEingabe({
      ich: false, kinder: [KAI, KAI],
      neue: [{ vorname: "Mia", nachname: "Neu", geburtsdatum: "2018-02-02", email: "" }],
    })).toEqual({
      ok: true,
      daten: { ich: false, personen: [{ person_id: KAI }, { vorname: "Mia", nachname: "Neu", geburtsdatum: "2018-02-02" }] },
    });
  });

  it("nur selbst", () => {
    expect(antragAusKontoEingabe({ ich: true, nachricht: "Gern" })).toEqual({
      ok: true, daten: { nachricht: "Gern", ich: true, personen: [] },
    });
  });

  it("niemand wird Mitglied", () => {
    expect(antragAusKontoEingabe({ ich: false })).toEqual({ ok: false, meldung: "Mindestens eine Person muss Mitglied werden." });
  });

  it("neue Person ohne Geburtsdatum, gezählt nach den Kindern", () => {
    expect(antragAusKontoEingabe({ ich: true, kinder: [KAI], neue: [{ vorname: "Mia", nachname: "Neu" }] }))
      .toEqual({ ok: false, meldung: "Mia Neu: Bitte das Geburtsdatum angeben." });
    expect(antragAusKontoEingabe({ ich: true, neue: [{ geburtsdatum: "2018-02-02" }] }))
      .toEqual({ ok: false, meldung: "Person 1: Bitte Vor- und Nachnamen angeben." });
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
  it("echte Antwort: Frida Familie mit Finn", () => {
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
    expect(akte.personen.map((p) => [p.vorname, p.ist_antragsteller, p.wird_mitglied, p.minderjaehrig, p.stand])).toEqual([
      ["Frida", true, false, false, "neu"],
      ["Finn", false, true, true, "neu"],
    ]);
    expect(akte.personen[1]!.email).toBeNull();
    expect(akte.personen[1]!.gewuenschte_beitragsart_id).not.toBeNull();
    expect(akte.personen[0]!.dubletten).toEqual([]);
  });

  it("liest Dubletten", () => {
    const akte = antragAkteLesen({
      antrag: {},
      personen: [{ dubletten: [{ person_id: "p", vorname: "A", nachname: "B", geburtsdatum: null, email: 3, stand: "mitglied" }, "x"] }],
    });
    expect(akte.personen[0]!.dubletten).toEqual([
      { person_id: "p", vorname: "A", nachname: "B", geburtsdatum: null, email: null, stand: "mitglied" },
    ]);
  });

  it.each([null, {}, "x", { antrag: 3, personen: {} }])("%j ergibt die Vorgaben", (json) => {
    const akte = antragAkteLesen(json);
    expect(akte.personen).toEqual([]);
    expect(akte.antrag).toEqual({
      id: "", email: "", antragsteller_id: null, nachricht: null, eingegangen_am: "",
      bestaetigt_am: null, spam_am: null, offen: false,
    });
  });

  it("falsche Typen in einer Person", () => {
    const [p] = antragAkteLesen({ personen: [{ vorname: 3, ist_antragsteller: "ja", wird_mitglied: null, dubletten: "x" }] }).personen;
    expect(p).toMatchObject({ vorname: "", ist_antragsteller: false, wird_mitglied: true, dubletten: [] });
  });
});

describe("personAkteLesen", () => {
  it("echte Antwort: Kai, vertreten von Eva", () => {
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
    expect(akte.minderjaehrig).toBe(true);
    expect(akte.mitglied).toBe(true);
    expect(akte.rollen).toEqual([]);
    expect(akte.mitgliedschaften).toHaveLength(1);
    expect(akte.mitgliedschaften[0]).toMatchObject({
      nummer: "7", ende: null, spielrecht: "eigener_verein", zahler_id: "00000000-0000-4000-a000-000000000007", schluessel: false,
    });
    expect(akte.vertretungen).toEqual([expect.objectContaining({
      vertreter_name: "Eva Elternteil", vertretene_name: "Kai Elternteil", art: "erziehungsberechtigt", gueltig: true,
    })]);
  });

  it.each([null, {}, 5, { person: "x", rollen: {}, vertretungen: null }])("%j ergibt die Vorgaben", (json) => {
    const akte = personAkteLesen(json);
    expect(akte.person.id).toBe("");
    expect(akte.person.email).toBeNull();
    expect(akte).toMatchObject({ minderjaehrig: false, mitglied: false, mitgliedschaften: [], rollen: [], vertretungen: [] });
  });

  it("unbekannte Rolle bleibt als Text", () => {
    expect(personAkteLesen({ rollen: [{ rolle: "kassierer", erteilt_am: 1 }] }).rollen).toEqual([
      { rolle: "kassierer", erteilt_am: null, erteilt_von: null },
    ]);
  });
});

describe("einladenNachAnnahme", () => {
  it("die Kennungen aus einladen, ohne Doppelte", () => {
    expect(einladenNachAnnahme([
      { person_id: "k", mitgliedschaft_id: "m", nummer: "1", einladen: ["a", "b"] },
      { person_id: "l", mitgliedschaft_id: "n", nummer: "2", einladen: ["a"] },
      { einladen: [] },
    ])).toEqual(["a", "b"]);
  });

  it("wirft nie", () => {
    expect(einladenNachAnnahme(null)).toEqual([]);
    expect(einladenNachAnnahme({})).toEqual([]);
    expect(einladenNachAnnahme([null, { einladen: null }, { einladen: [3, "", "c"] }])).toEqual(["c"]);
  });

  it("die Spalte heißt in der Datenbank einladen", () => {
    expect(letzteFassung("public.antragsperson_annehmen"))
      .toContain("returns table (person_id uuid, mitgliedschaft_id uuid, nummer text, einladen uuid[])");
  });
});
