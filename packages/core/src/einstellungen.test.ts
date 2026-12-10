import { describe, expect, it } from "vitest";
import {
  centsAlsEingabe, einstellungenAenderung, einstellungenGruppieren, einstellungsEingabe, einstellungsEingabeFehler,
  einstellungsEingabeWert, euroEingabeAlsCents, EINSTELLUNGS_GRUPPEN, type EinstellungZeile,
} from "./einstellungen";
import { alleMigrationen, funktion } from "./geld-testhilfe";
import { formatCents } from "./money";

/** Was die Migrationen in einstellungen einfuegen: Schluessel, Wert, Art, Bezeichnung. */
function eingefuegt(): EinstellungZeile[] {
  const zeilen: EinstellungZeile[] = [];
  for (const anweisung of alleMigrationen().matchAll(/insert into public\.einstellungen\s*\([^)]*\)\s*values([\s\S]*?)\);\s*$/gm)) {
    const muster = /\(\s*'([a-z_]+\.[a-z0-9_]+)',\s*'((?:[^']|'')*)'::jsonb,\s*'([a-z]+)',\s*'((?:[^']|'')*)'/g;
    for (const [, schluessel, wert, art, bezeichnung] of anweisung[1]!.matchAll(muster)) {
      zeilen.push({
        schluessel: schluessel!, wert: JSON.parse(wert!), art: art!, bezeichnung: bezeichnung!.replaceAll("''", "'"),
        beschreibung: null, nur_verwaltung: false, minimum: null, maximum: null,
      });
    }
  }
  return zeilen;
}

const zeile = (z: Partial<EinstellungZeile> & Pick<EinstellungZeile, "schluessel" | "art">): EinstellungZeile => ({
  wert: null, bezeichnung: "Wert", beschreibung: null, nur_verwaltung: false, minimum: null, maximum: null, ...z,
});

describe("EINSTELLUNGS_GRUPPEN", () => {
  const ausMigrationen = eingefuegt();

  it("liest die Migrationen", () => {
    expect(ausMigrationen.length).toBeGreaterThanOrEqual(25);
    expect(ausMigrationen.find((z) => z.schluessel === "protokoll.aufbewahrung_tage")).toMatchObject({ art: "ganzzahl", wert: 1095 });
  });

  it("jeder Schlüssel, den eine Migration einfügt, steht in genau einer Gruppe", () => {
    const alle = EINSTELLUNGS_GRUPPEN.flatMap((g) => g.schluessel);
    for (const { schluessel } of ausMigrationen) {
      expect(alle.filter((s) => s === schluessel), schluessel).toHaveLength(1);
    }
  });

  it("keine Gruppe nennt einen Schlüssel, den es nicht gibt, und jeder steht in der Gruppe seines Bereichs", () => {
    const bekannt = new Set(ausMigrationen.map((z) => z.schluessel));
    for (const g of EINSTELLUNGS_GRUPPEN) {
      for (const s of g.schluessel) {
        expect(bekannt.has(s), s).toBe(true);
        expect(s.split(".")[0]).toBe(g.id);
      }
    }
    expect(EINSTELLUNGS_GRUPPEN.map((g) => g.id)).toEqual([
      "buchung", "einzug", "sepa", "getraenke", "arbeitsdienst", "schluessel", "antrag", "konto", "minderjaehrige", "protokoll",
    ]);
  });

  it("gruppiert in der Reihenfolge der Seite, lässt leere Gruppen weg, Unbekanntes unter „Weitere“", () => {
    const zeilen = [
      zeile({ schluessel: "neu.zweite", art: "text" }),
      zeile({ schluessel: "getraenke.storno_minuten", art: "ganzzahl" }),
      zeile({ schluessel: "buchung.schluss", art: "uhrzeit" }),
      zeile({ schluessel: "neu.erste", art: "text" }),
      zeile({ schluessel: "buchung.vorlauf_tage", art: "ganzzahl" }),
    ];
    expect(einstellungenGruppieren(zeilen).map((g) => [g.titel, g.zeilen.map((z) => z.schluessel)])).toEqual([
      ["Platzbuchung", ["buchung.vorlauf_tage", "buchung.schluss"]],
      ["Getränke", ["getraenke.storno_minuten"]],
      ["Weitere", ["neu.erste", "neu.zweite"]],
    ]);
    expect(einstellungenGruppieren(ausMigrationen).map((g) => g.id)).not.toContain("weitere");
    expect(einstellungenGruppieren([])).toEqual([]);
  });
});

describe("einstellungsEingabe", () => {
  it("leitet das Feld aus art und Schlüssel ab", () => {
    const feld = (schluessel: string, art: string) => einstellungsEingabe(zeile({ schluessel, art })).feld;
    expect(feld("buchung.vorlauf_tage", "ganzzahl")).toBe("zahl");
    expect(feld("buchung.gastgebuehr_cent", "ganzzahl")).toBe("euro");
    expect(feld("sepa.glaeubiger_name", "text")).toBe("text");
    expect(feld("einzug.automatisch", "wahrheitswert")).toBe("schalter");
    expect(feld("buchung.oeffnung", "uhrzeit")).toBe("uhrzeit");
    expect(feld("x.tag", "datum")).toBe("datum");
    expect(feld("x.faktor", "dezimal")).toBe("kommazahl");
    expect(feld("sepa.pain_version", "text")).toBe("auswahl");
    expect(feld("minderjaehrige.erlaubt", "liste")).toBe("liste");
    expect(feld("x.y", "unbekannt")).toBe("text");
  });

  it("jede Einstellung aus den Migrationen bekommt ein Feld; Beträge in Euro nur bei Ganzzahlen auf _cent", () => {
    for (const z of eingefuegt()) {
      const e = einstellungsEingabe(z);
      expect(e.feld === "euro", z.schluessel).toBe(z.schluessel.endsWith("_cent"));
      expect(e.feld === "text" ? z.art : "text", z.schluessel).toBe("text");
    }
  });

  it("Auswahl und Liste nennen genau die Werte, die die Datenbank annimmt", () => {
    const pruefen = funktion("private.einstellung_pruefen")!;
    const pain = einstellungsEingabe(zeile({ schluessel: "sepa.pain_version", art: "text" }));
    expect(pain.feld === "auswahl" && pain.optionen.map((o) => o.wert)).toEqual(["pain.008.001.08", "pain.008.001.02"]);
    expect(pruefen).toContain("not in ('pain.008.001.08', 'pain.008.001.02')");
    const mj = einstellungsEingabe(zeile({ schluessel: "minderjaehrige.erlaubt", art: "liste" }));
    expect(mj.feld === "liste" && mj.optionen?.map((o) => o.wert)).toEqual(["plaetze_buchen", "getraenke", "veranstaltungen"]);
    expect(pruefen).toContain("not in ('plaetze_buchen', 'getraenke', 'veranstaltungen')");
    expect(einstellungsEingabe(zeile({ schluessel: "x.liste", art: "liste" }))).toEqual({ feld: "liste", optionen: null });
  });

  it("gibt die Grenzen mit", () => {
    expect(einstellungsEingabe(zeile({ schluessel: "einzug.tag", art: "ganzzahl", minimum: 1, maximum: 28 })))
      .toEqual({ feld: "zahl", minimum: 1, maximum: 28 });
  });
});

describe("einstellungsEingabeWert", () => {
  it("macht aus dem gespeicherten Wert den Wert des Felds", () => {
    expect(einstellungsEingabeWert(zeile({ schluessel: "buchung.gastgebuehr_cent", art: "ganzzahl", wert: 1000 }))).toBe("10,00");
    expect(einstellungsEingabeWert(zeile({ schluessel: "einzug.tag", art: "ganzzahl", wert: 15 }))).toBe("15");
    expect(einstellungsEingabeWert(zeile({ schluessel: "einzug.automatisch", art: "wahrheitswert", wert: true }))).toBe(true);
    expect(einstellungsEingabeWert(zeile({ schluessel: "einzug.automatisch", art: "wahrheitswert", wert: "ja" }))).toBe(false);
    expect(einstellungsEingabeWert(zeile({ schluessel: "minderjaehrige.erlaubt", art: "liste", wert: ["getraenke", 3] }))).toEqual(["getraenke"]);
    expect(einstellungsEingabeWert(zeile({ schluessel: "sepa.glaeubiger_bic", art: "text", wert: "" }))).toBe("");
    expect(einstellungsEingabeWert(zeile({ schluessel: "sepa.glaeubiger_bic", art: "text", wert: null }))).toBe("");
  });
});

describe("Euro-Eingabe", () => {
  it("zeigt Cent als Euro und rechnet zurück", () => {
    expect(centsAlsEingabe(1500)).toBe("15,00");
    expect(centsAlsEingabe(-5)).toBe("-0,05");
    expect(centsAlsEingabe("x")).toBe("");
    expect(euroEingabeAlsCents("15,5")).toBe("1550");
    expect(euroEingabeAlsCents("abc")).toBeNull();
  });
});

describe("einstellungsEingabeFehler: Sätze wie private.einstellung_pruefen", () => {
  const pruefen = funktion("private.einstellung_pruefen")!;

  it("die Sätze stehen so in der Datenbank", () => {
    for (const satz of [
      "'\"%\" ist kein gültiger Wert für %.'",
      "'% darf höchstens 200 Zeichen lang sein.'",
      "'% muss zwischen % und % liegen.'",
      "'% muss mindestens % sein.'",
      "'% darf höchstens % sein.'",
      "'Die IBAN des Vereins ist ungültig.'",
    ]) {
      expect(pruefen, satz).toContain(satz);
    }
    expect(funktion("public.einstellungen_setzen")).toContain("'Die Öffnung muss vor dem Schluss liegen.'");
  });

  it("ganzzahl: Form und Grenzen", () => {
    const z = zeile({ schluessel: "einzug.tag", art: "ganzzahl", bezeichnung: "Einzugstag im Monat", minimum: 1, maximum: 28 });
    expect(einstellungsEingabeFehler(z, "15")).toBeNull();
    expect(einstellungsEingabeFehler(z, " 28 ")).toBeNull();
    expect(einstellungsEingabeFehler(z, "1,5")).toBe("\"1,5\" ist kein gültiger Wert für Einzugstag im Monat.");
    expect(einstellungsEingabeFehler(z, "")).toBe("\"\" ist kein gültiger Wert für Einzugstag im Monat.");
    expect(einstellungsEingabeFehler(z, "29")).toBe("Einzugstag im Monat muss zwischen 1 und 28 liegen.");
    expect(einstellungsEingabeFehler(z, "0")).toBe("Einzugstag im Monat muss zwischen 1 und 28 liegen.");
    const nurMin = { ...z, bezeichnung: "Aufbewahrung des Protokolls in Tagen", minimum: 365, maximum: null };
    expect(einstellungsEingabeFehler(nurMin, "30")).toBe("Aufbewahrung des Protokolls in Tagen muss mindestens 365 sein.");
    expect(einstellungsEingabeFehler(nurMin, "99999")).toBeNull();
    expect(einstellungsEingabeFehler(nurMin, "2147483648")).toMatch(/kein gültiger Wert/);
    const nurMax = { ...z, minimum: null, maximum: 10 };
    expect(einstellungsEingabeFehler(nurMax, "11")).toBe("Einzugstag im Monat darf höchstens 10 sein.");
    expect(einstellungsEingabeFehler({ ...z, minimum: null, maximum: null }, "-3")).toBeNull();
  });

  it("die Datenbank nennt die Grenzen der Euro-Felder wie formatCents (S2)", () => {
    // Die Grenzen gehen bei Schlüsseln auf _cent durch private.euro_anzeige.
    expect(pruefen).toContain("v_betrag boolean := p_e.schluessel like '%\\_cent';");
    expect(pruefen).toContain("case when v_betrag then private.euro_anzeige(p_e.minimum) else p_e.minimum::text end");
    expect(pruefen).toContain("case when v_betrag then private.euro_anzeige(p_e.maximum) else p_e.maximum::text end");
    expect(pruefen).toContain("'% muss zwischen % und % liegen.', p_e.bezeichnung, v_min, v_max");
    // private.euro_anzeige: Tausenderpunkt, Komma, geschütztes Leerzeichen.
    // Dieselben Werte prüft test_sammel_euro_anzeige in supabase/tests/31_sammel.sql.
    const anzeige = funktion("private.euro_anzeige")!;
    expect(anzeige).toContain("translate(to_char(abs(p_cent) / 100.0, 'FM999,999,999,999,990.00'), ',.', '.,')");
    expect(anzeige).toContain("E'\\u00a0€'");
    for (const [cent, text] of [[0, "0,00"], [5, "0,05"], [-5, "-0,05"], [1000000, "10.000,00"], [123456789, "1.234.567,89"]] as const) {
      expect(formatCents(cent)).toBe(`${text}\u00a0€`);
    }
  });

  it("ganzzahl auf _cent: Eingabe und Grenzen in Euro, Bezeichnung aus der Tabelle", () => {
    const z = zeile({ schluessel: "buchung.gastgebuehr_cent", art: "ganzzahl", bezeichnung: "Gastgebühr", minimum: 0, maximum: 1000000 });
    expect(einstellungsEingabeFehler(z, "10,00")).toBeNull();
    expect(einstellungsEingabeFehler(z, "10000,00")).toBeNull();
    expect(einstellungsEingabeFehler(z, "zehn")).toBe("\"zehn\" ist kein gültiger Wert für Gastgebühr.");
    expect(einstellungsEingabeFehler(z, "10000,01")).toBe("Gastgebühr muss zwischen 0,00\u00a0€ und 10.000,00\u00a0€ liegen.");
    expect(einstellungsEingabeFehler(z, "-0,01")).toBe("Gastgebühr muss zwischen 0,00\u00a0€ und 10.000,00\u00a0€ liegen.");
    expect(einstellungsEingabeFehler({ ...z, maximum: null }, "-1")).toBe("Gastgebühr muss mindestens 0,00\u00a0€ sein.");
    expect(einstellungsEingabeFehler({ ...z, minimum: null, maximum: 500 }, "5,01")).toBe("Gastgebühr darf höchstens 5,00\u00a0€ sein.");
  });

  it("dezimal, wahrheitswert, uhrzeit, datum", () => {
    const dez = zeile({ schluessel: "x.faktor", art: "dezimal", bezeichnung: "Faktor" });
    expect(einstellungsEingabeFehler(dez, "1,5")).toBeNull();
    expect(einstellungsEingabeFehler(dez, "")).toBe("\"\" ist kein gültiger Wert für Faktor.");
    const ja = zeile({ schluessel: "einzug.automatisch", art: "wahrheitswert", bezeichnung: "Einzug automatisch anlegen" });
    expect(einstellungsEingabeFehler(ja, false)).toBeNull();
    expect(einstellungsEingabeFehler(ja, "true")).toBeNull();
    expect(einstellungsEingabeFehler(ja, "ja")).toBe("\"ja\" ist kein gültiger Wert für Einzug automatisch anlegen.");
    const uhr = zeile({ schluessel: "buchung.oeffnung", art: "uhrzeit", bezeichnung: "Spielbeginn am Morgen" });
    expect(einstellungsEingabeFehler(uhr, "08:00")).toBeNull();
    expect(einstellungsEingabeFehler(uhr, "8:00")).toBe("\"8:00\" ist kein gültiger Wert für Spielbeginn am Morgen.");
    expect(einstellungsEingabeFehler(uhr, "24:00")).toMatch(/kein gültiger Wert/);
    expect(einstellungsEingabeFehler(uhr, "08:00:00")).toMatch(/kein gültiger Wert/);
    const tag = zeile({ schluessel: "x.stichtag", art: "datum", bezeichnung: "Stichtag" });
    expect(einstellungsEingabeFehler(tag, "2027-02-28")).toBeNull();
    expect(einstellungsEingabeFehler(tag, "2027-02-29")).toBe("\"2027-02-29\" ist kein gültiger Wert für Stichtag.");
    expect(einstellungsEingabeFehler(tag, "28.02.2027")).toMatch(/kein gültiger Wert/);
  });

  it("text: Länge, Format der Bankdatei, IBAN des Vereins", () => {
    const name = zeile({ schluessel: "sepa.glaeubiger_name", art: "text", bezeichnung: "Name des Gläubigers" });
    expect(einstellungsEingabeFehler(name, "TC Muckensturm e.V.")).toBeNull();
    expect(einstellungsEingabeFehler(name, "x".repeat(201))).toBe("Name des Gläubigers darf höchstens 200 Zeichen lang sein.");
    expect(einstellungsEingabeFehler(name, true)).toMatch(/kein gültiger Wert/);
    const pain = zeile({ schluessel: "sepa.pain_version", art: "text", bezeichnung: "Format der Bankdatei" });
    expect(einstellungsEingabeFehler(pain, "pain.008.001.02")).toBeNull();
    expect(einstellungsEingabeFehler(pain, "pain.008.003.02")).toBe("\"pain.008.003.02\" ist kein gültiger Wert für Format der Bankdatei.");
    const iban = zeile({ schluessel: "sepa.glaeubiger_iban", art: "text", bezeichnung: "IBAN des Vereins" });
    expect(einstellungsEingabeFehler(iban, "DE82 8765 4321 0000 0047 11")).toBeNull();
    expect(einstellungsEingabeFehler(iban, "")).toBeNull();
    expect(einstellungsEingabeFehler(iban, "DE00 1234")).toBe("Die IBAN des Vereins ist ungültig.");
  });

  it("liste: nur bekannte Werte bei minderjaehrige.erlaubt, sonst Text", () => {
    const mj = zeile({ schluessel: "minderjaehrige.erlaubt", art: "liste", bezeichnung: "Was Minderjährige selbst dürfen" });
    expect(einstellungsEingabeFehler(mj, ["getraenke"])).toBeNull();
    expect(einstellungsEingabeFehler(mj, [])).toBeNull();
    expect(einstellungsEingabeFehler(mj, ["getraenke", "kuendigen"])).toBe("\"kuendigen\" ist kein gültiger Wert für Was Minderjährige selbst dürfen.");
    expect(einstellungsEingabeFehler(mj, "getraenke")).toMatch(/kein gültiger Wert/);
    expect(einstellungsEingabeFehler(zeile({ schluessel: "x.liste", art: "liste" }), ["beliebig"])).toBeNull();
  });
});

describe("einstellungenAenderung", () => {
  const zeilen = [
    zeile({ schluessel: "buchung.oeffnung", art: "uhrzeit", wert: "08:00", bezeichnung: "Spielbeginn am Morgen" }),
    zeile({ schluessel: "buchung.schluss", art: "uhrzeit", wert: "21:00", bezeichnung: "Spielschluss am Abend" }),
    zeile({ schluessel: "buchung.gastgebuehr_cent", art: "ganzzahl", wert: 1000, bezeichnung: "Gastgebühr in Cent", minimum: 0, maximum: 1000000 }),
    zeile({ schluessel: "einzug.automatisch", art: "wahrheitswert", wert: true }),
    zeile({ schluessel: "einzug.tag", art: "ganzzahl", wert: 15, minimum: 1, maximum: 28, bezeichnung: "Einzugstag im Monat" }),
    zeile({ schluessel: "minderjaehrige.erlaubt", art: "liste", wert: ["getraenke", "plaetze_buchen", "veranstaltungen"] }),
    zeile({ schluessel: "sepa.glaeubiger_iban", art: "text", wert: "DE82876543210000004711" }),
  ];

  it("nimmt nur geänderte Schlüssel, in der Form der Datenbank", () => {
    expect(einstellungenAenderung(zeilen, {
      "buchung.oeffnung": "08:00",
      "buchung.gastgebuehr_cent": "12,50",
      "einzug.automatisch": false,
      "einzug.tag": "15",
      "minderjaehrige.erlaubt": ["veranstaltungen", "plaetze_buchen", "getraenke"],
      "sepa.glaeubiger_iban": "de82 8765 4321 0000 0047 11",
      "gibt.es_nicht": "1",
    })).toEqual({
      werte: { "buchung.gastgebuehr_cent": 1250, "einzug.automatisch": false },
      fehler: [],
    });
  });

  it("nichts geändert heißt: leeres Objekt", () => {
    expect(einstellungenAenderung(zeilen, { "einzug.tag": "15" })).toEqual({ werte: {}, fehler: [] });
    expect(einstellungenAenderung(zeilen, {})).toEqual({ werte: {}, fehler: [] });
  });

  it("sammelt die Fehler je Schlüssel", () => {
    expect(einstellungenAenderung(zeilen, { "einzug.tag": "30", "einzug.automatisch": true, "minderjaehrige.erlaubt": ["getraenke"] })).toEqual({
      werte: { "minderjaehrige.erlaubt": ["getraenke"] },
      fehler: [{ schluessel: "einzug.tag", meldung: "Einzugstag im Monat muss zwischen 1 und 28 liegen." }],
    });
  });

  it("die Öffnung muss vor dem Schluss liegen, auch wenn nur eins von beiden geändert wird", () => {
    expect(einstellungenAenderung(zeilen, { "buchung.schluss": "07:30" }).fehler)
      .toEqual([{ schluessel: "buchung.schluss", meldung: "Die Öffnung muss vor dem Schluss liegen." }]);
    expect(einstellungenAenderung(zeilen, { "buchung.oeffnung": "21:00" }).fehler).toHaveLength(1);
    expect(einstellungenAenderung(zeilen, { "buchung.oeffnung": "07:00", "buchung.schluss": "22:00" })).toEqual({
      werte: { "buchung.oeffnung": "07:00", "buchung.schluss": "22:00" }, fehler: [],
    });
  });
});
