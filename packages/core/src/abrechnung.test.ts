import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  abrechnungsAnteile, abrechnungKurz, eigeneMandatZeile, MANDAT_FEHLT, mandatZeile, forderungZeileLesen, istOffeneForderung, mandatVorschauLesen,
  meinBeitragLesen, meineForderungenLesen, meineLastschriftenLesen, meinMandatLesen, offenJePersonLesen, ruecklastschriftText,
} from "./abrechnung";
import { FORDERUNGSSTAND } from "./forderungen";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten vom lokalen Stack mit
 * den Konten aus supabase/seed.sql (Passwort nur lokal):
 *
 *   meine_forderungen.json            kai@tcm.local     (Kai, ein Kind, zahlt selbst)
 *   meine_forderungen-bernd.json      bernd@tcm.local   (eigene Forderungen)
 *   meine_lastschriften.json          bernd@tcm.local   (geplant und zurueckgegeben)
 *   meine_lastschriften-kind.json     kai@tcm.local     (Kais eigene Lastschrift)
 *   mein_mandat.json                  kai@tcm.local     (eigenes Mandat, Inhaberin Eva Elternteil)
 *   mein_mandat-ohne.json             clara@tcm.local   (kein Mandat)
 *   mandat_vorschau.json              clara@tcm.local
 *   mein_beitrag.json                 anna@tcm.local    (Paar mit Clara)
 *   mein_beitrag-ohne.json            eltern@tcm.local  (ohne Mitgliedschaft)
 *   mein_beitrag-kind.json            kai@tcm.local     (Kai, ein Kind)
 *
 * Jede Person zahlt selbst (TCM-129): Keine Antwort nennt einen Zahler.
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const EVA = "00000000-0000-4000-a000-000000000007";
const KAI = "00000000-0000-4000-a000-000000000008";

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];

describe("meineForderungenLesen", () => {
  it("ein Kind sieht seine eigene Forderung", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen"));
    expect(liste).toEqual([{
      id: "4e53afc1-b825-40c0-bf0a-fb141b533723", person_id: KAI, person: "Kai", art: "sonstiges", zeitraum: null,
      bezeichnung: "Trainingsgruppe Herbst", betrag_cent: 6000, faellig_ab: "2026-12-18", stand: "angekuendigt",
      storno_grund: null, einzugstag: "2027-01-04",
    }]);
  });

  it("eigene Forderungen", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen-bernd"));
    expect(liste.map((f) => [f.art, f.betrag_cent, f.stand])).toEqual([
      ["bankgebuehr", 350, "angekuendigt"],
      ["sonstiges", 2500, "angekuendigt"],
    ]);
  });

  it("wirft nie und setzt Vorgaben", () => {
    for (const k of kaputt) expect(meineForderungenLesen(k)).toEqual([]);
    expect(meineForderungenLesen([null, 3, {}])).toHaveLength(1);
    expect(forderungZeileLesen({ betrag_cent: "12", stand: 4, art: "neue_art" })).toEqual({
      id: "", person_id: "", person: "", art: "neue_art", zeitraum: null, bezeichnung: "", betrag_cent: 0,
      faellig_ab: "", stand: "", storno_grund: null, einzugstag: null,
    });
  });
});

describe("istOffeneForderung", () => {
  it.each(Object.keys(FORDERUNGSSTAND))("%s", (stand) => {
    const offen = ["offen", "ruecklaeufer", "zur_klaerung", "angekuendigt", "im_einzug"].includes(stand);
    expect(istOffeneForderung({ stand })).toBe(offen);
  });

  it("ein unbekannter Stand ist nicht offen", () => {
    expect(istOffeneForderung({ stand: "" })).toBe(false);
  });
});

it("offenJePersonLesen zählt je Person die offenen Stände zusammen", () => {
  const zeile = (person_id: string, stand: string, summe_cent: number) => ({ person_id, stand, summe_cent });
  expect(offenJePersonLesen([
    zeile("a", "offen", 700), zeile("a", "ruecklaeufer", 1000), zeile("a", "bezahlt", 5000), zeile("b", "bezahlt", 100),
  ])).toEqual(new Map([["a", 1700]]));
  expect(offenJePersonLesen([])).toEqual(new Map());
});

describe("abrechnungKurz", () => {
  const forderungen = [
    { stand: "offen", betrag_cent: 12000 },
    { stand: "ruecklaeufer", betrag_cent: 500 },
    { stand: "zur_klaerung", betrag_cent: 700 },
    { stand: "bezahlt", betrag_cent: 9900 },
    { stand: "erlassen", betrag_cent: 300 },
  ];

  it("zählt offene Forderungen und die Getränke des Monats als Posten", () => {
    expect(abrechnungKurz({ fehler: false, forderungen, getraenkeLaufendCents: 930 })).toEqual({
      art: "stand", posten: 4, summeCents: 12000 + 500 + 700 + 930, zurueck: 2,
    });
  });

  it("ohne Offenes: kein Posten, Summe null", () => {
    expect(abrechnungKurz({ fehler: false, forderungen: [], getraenkeLaufendCents: 0 })).toEqual({
      art: "stand", posten: 0, summeCents: 0, zurueck: 0,
    });
  });

  it("bei einem Fehler weder Anzahl noch Summe, auch nicht aus den Getränken (TCM-42)", () => {
    expect(abrechnungKurz({ fehler: true, forderungen: [], getraenkeLaufendCents: 930 })).toEqual({ art: "fehler" });
    expect(abrechnungKurz({ fehler: true, forderungen, getraenkeLaufendCents: 0 })).toEqual({ art: "fehler" });
  });

  it("nimmt die Zeilen von meine_forderungen", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen-bernd"));
    expect(abrechnungKurz({ fehler: false, forderungen: liste, getraenkeLaufendCents: 0 }))
      .toEqual({ art: "stand", posten: 2, summeCents: 2850, zurueck: 0 });
  });
});

describe("abrechnungsAnteile", () => {
  it("Einzug am selben Tag, Rückläufer mit altem Termin und laufende Getränke", () => {
    expect(abrechnungsAnteile([
      { stand: "ruecklaeufer", betrag_cent: 1350, einzugstag: "2026-10-12" },
      { stand: "im_einzug", betrag_cent: 8000, einzugstag: "2026-12-18" },
      { stand: "bezahlt", betrag_cent: 600, einzugstag: "2026-10-05" },
      { stand: "angekuendigt", betrag_cent: 10000, einzugstag: "2026-12-18" },
    ], 650)).toEqual([
      { titel: "Einzug am 18.12.2026", cent: 18000 },
      { titel: "Zurückgebucht", cent: 1350 },
      { titel: "Getränke · läuft noch", cent: 650 },
    ]);
  });

  it("Zwei Termine über den Jahreswechsel und ein offener Betrag ohne Termin", () => {
    expect(abrechnungsAnteile([
      { stand: "offen", betrag_cent: 500, einzugstag: null },
      { stand: "angekuendigt", betrag_cent: 600, einzugstag: "2027-01-05" },
      { stand: "angekuendigt", betrag_cent: 700, einzugstag: "2026-12-28" },
    ], 0)).toEqual([
      { titel: "Einzug am 28.12.2026", cent: 700 },
      { titel: "Einzug am 05.01.2027", cent: 600 },
      { titel: "Ohne Einzugstermin", cent: 500 },
    ]);
  });

  it("Rückläufer und Beträge zur Klärung gehören zusammen, überholte Termine entfallen", () => {
    expect(abrechnungsAnteile([
      { stand: "zur_klaerung", betrag_cent: 900, einzugstag: "2026-10-20" },
      { stand: "ruecklaeufer", betrag_cent: 200, einzugstag: null },
      { stand: "offen", betrag_cent: 800, einzugstag: "2026-10-20" },
      { stand: "im_einzug", betrag_cent: 400, einzugstag: null },
    ], 0)).toEqual([
      { titel: "Zurückgebucht", cent: 1100 },
      { titel: "Ohne Einzugstermin", cent: 1200 },
    ]);
  });

  it("Ohne offenen Betrag bleibt die Aufstellung leer", () => {
    expect(abrechnungsAnteile([
      { stand: "storniert", betrag_cent: 300, einzugstag: null },
      { stand: "erlassen", betrag_cent: 500, einzugstag: null },
    ], 0)).toEqual([]);
  });
});

describe("ruecklastschriftText", () => {
  it("sagt, dass die Beträge wieder offen sind", () => {
    expect(ruecklastschriftText(0)).toBeNull();
    expect(ruecklastschriftText(1)).toBe(
      "Eine Lastschrift kam zurück – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.",
    );
    expect(ruecklastschriftText(2)).toMatch(/^2 Lastschriften kamen zurück – die Beträge sind wieder offen\./);
  });
});

describe("meineLastschriftenLesen", () => {
  it("Bernd: geplant und zurückgegeben, mit Posten", () => {
    const l = meineLastschriftenLesen(beispiel("meine_lastschriften"));
    expect(l.map((x) => [x.stand, x.betrag_cent, x.rueckgabe_datum, x.posten.length])).toEqual([
      ["geplant", 2850, null, 2],
      ["zurueckgegeben", 2500, "2026-11-30", 1],
    ]);
    expect(l[0]!.posten[1]).toEqual({ bezeichnung: "Bankgebühr zur Rücklastschrift vom 30.11.2026", betrag_cent: 350 });
  });

  it("ein Kind: die eigene Lastschrift über sein Mandat, Posten ohne Namen", () => {
    const [l] = meineLastschriftenLesen(beispiel("meine_lastschriften-kind"));
    expect(l!.posten).toEqual([{ bezeichnung: "Trainingsgruppe Herbst", betrag_cent: 6000 }]);
    expect(l!.mandatsreferenz).toBe("TCM-2026-00006");
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(meineLastschriftenLesen(k)).toEqual([]);
    expect(meineLastschriftenLesen([{ posten: "x" }])[0]).toEqual({
      id: "", einzugstag: "", betrag_cent: 0, stand: "", mandatsreferenz: "", rueckgabe_datum: null, posten: [],
    });
  });
});

describe("meinMandatLesen", () => {
  it("ein Kind mit eigenem Mandat, Inhaberin ist die Mutter", () => {
    const m = meinMandatLesen(beispiel("mein_mandat"));
    expect(m.mandat).toMatchObject({
      referenz: "TCM-2026-00006", stand: "aktiv", iban_ende: "0007", bank: null, beendet_am: null, inhaber: "Eva Elternteil",
    });
    expect(m.braucht_mandat).toBe(true);
  });

  it("ohne Mandat", () => {
    expect(meinMandatLesen(beispiel("mein_mandat-ohne"))).toEqual({ mandat: null, braucht_mandat: true, laufende_lastschriften: [] });
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(meinMandatLesen(k)).toEqual({ mandat: null, braucht_mandat: false, laufende_lastschriften: [] });
    expect(meinMandatLesen({ mandat: [], braucht_mandat: "ja" }).mandat).toBeNull();
  });

  it("was noch über ein Mandat läuft (TCM-123)", () => {
    const l = { einzugstag: "2027-01-15", betrag_cent: 12000, mandat_id: "m1", iban_ende: "0007" };
    expect(meinMandatLesen({ laufende_lastschriften: [l] }).laufende_lastschriften).toEqual([l]);
    expect(meinMandatLesen({ laufende_lastschriften: [{}] }).laufende_lastschriften)
      .toEqual([{ einzugstag: "", betrag_cent: 0, mandat_id: "", iban_ende: null }]);
  });
});

describe("mandatVorschauLesen", () => {
  it("mit Gläubigerdaten", () => {
    const v = mandatVorschauLesen(beispiel("mandat_vorschau"));
    expect(v).toMatchObject({
      moeglich: true, glaeubiger_name: "TC Muckensturm e.V.", glaeubiger_id: "DE13ZZZ00000012345",
    });
    expect(v.mandatstext).toMatch(/^SEPA-Lastschriftmandat/);
    expect(beispiel("mandat_vorschau")).not.toHaveProperty("inhaber");
  });

  it("wirft nie", () => {
    for (const k of kaputt) {
      expect(mandatVorschauLesen(k)).toEqual({
        moeglich: false, glaeubiger_name: null, glaeubiger_id: null, mandatstext: null,
      });
    }
  });
});

describe("meinBeitragLesen", () => {
  it("Beitragsart mit Partner", () => {
    const b = meinBeitragLesen(beispiel("mein_beitrag"));
    expect(b.beitragsart).toMatchObject({ name: "Erwachsener Paare", jahr: 2026, betrag_cent: 15000, anteil_prozent: 100, gueltig_bis: null });
    expect(b.partner).toEqual({ name: "Clara Cross" });
    expect(b.naechste).toBeNull();
  });

  it("ohne Mitgliedschaft", () => {
    expect(meinBeitragLesen(beispiel("mein_beitrag-ohne"))).toEqual({
      person_id: EVA, mitgliedschaft_id: null, beitragsart: null, naechste: null, partner: null,
    });
  });

  it("für ein Kind: der eigene Beitrag, ohne Zahler", () => {
    const b = meinBeitragLesen(beispiel("mein_beitrag-kind"));
    expect(b.person_id).toBe(KAI);
    expect(b.beitragsart).toMatchObject({ name: "Kinder und Jugendliche", betrag_cent: 9000 });
    expect(b).not.toHaveProperty("zahler");
  });

  it("von Hand: nächste Beitragsart ohne Preis (Seed hat keinen Wechsel)", () => {
    const b = meinBeitragLesen({ naechste: { id: "a", name: "Passiv", ab: "2027-01-01", betrag_cent: null } });
    expect(b.naechste).toEqual({ id: "a", name: "Passiv", ab: "2027-01-01", betrag_cent: null });
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(meinBeitragLesen(k).beitragsart).toBeNull();
    expect(meinBeitragLesen({ beitragsart: { jahr: "2026" } }).beitragsart).toMatchObject({ jahr: 0, betrag_cent: null });
  });
});

describe("mandatZeile (Teil 24, Y-b)", () => {
  it("das letzte Mandat mit seiner Marke und dem Ende der IBAN", () => {
    expect(mandatZeile({ stand: "aktiv", iban_ende: "4321" })).toBe("Mandat aktiv · IBAN •••• 4321");
    expect(mandatZeile({ stand: "widerrufen", iban_ende: "4321" })).toBe("Mandat widerrufen · IBAN •••• 4321");
    expect(mandatZeile({ stand: "erloschen", iban_ende: "4321" })).toBe("Mandat erloschen · IBAN •••• 4321");
    expect(mandatZeile({ stand: "gesperrt", iban_ende: "4321" })).toBe("Mandat gesperrt · IBAN •••• 4321");
  });

  it("ohne IBAN-Ende nur die Marke", () => {
    expect(mandatZeile({ stand: "aktiv", iban_ende: null })).toBe("Mandat aktiv");
    expect(mandatZeile({ stand: "widerrufen", iban_ende: "" })).toBe("Mandat widerrufen");
  });

  it("„Noch kein Mandat“ nur, wenn es nie eines gab", () => {
    expect(mandatZeile(null)).toBe(MANDAT_FEHLT);
    expect(MANDAT_FEHLT).toBe("Noch kein Mandat");
  });
});

describe("eigeneMandatZeile (Teil 24, Y-b, Frage 1)", () => {
  it("aus der Antwort von mein_mandat das letzte Mandat oder MANDAT_FEHLT", () => {
    const widerrufen = { mandat: { id: "m1", referenz: "R-1", erteilt_am: "2026-10-01", stand: "widerrufen", iban_ende: "0015" } };
    expect(eigeneMandatZeile({ data: widerrufen, error: null })).toBe("Mandat widerrufen · IBAN •••• 0015");
    expect(eigeneMandatZeile({ data: { mandat: null }, error: null })).toBe(MANDAT_FEHLT);
    expect(eigeneMandatZeile({ data: null, error: null })).toBe(MANDAT_FEHLT);
  });

  it("nach einem Ladefehler keine Zeile, wie in den Apps: kein „Noch kein Mandat“ ohne Wissen", () => {
    expect(eigeneMandatZeile({ data: null, error: { message: "weg" } })).toBeNull();
  });
});
