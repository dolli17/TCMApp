import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  abrechnungKurz, eigeneMandatZeile, forderungenNachPerson, MANDAT_FEHLT, mandatZeile, forderungZeileLesen, istOffeneForderung, mandatVorschauLesen,
  meinBeitragLesen, meineForderungenLesen, meineLastschriftenLesen, meinMandatLesen, ruecklastschriftText,
  type ForderungZeile,
} from "./abrechnung";
import { FORDERUNGSSTAND } from "./forderungen";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten vom lokalen Stack mit
 * den Konten aus supabase/seed.sql (Passwort nur lokal):
 *
 *   meine_forderungen.json            eltern@tcm.local  (Eva zahlt fuer Kai)
 *   meine_forderungen-bernd.json      bernd@tcm.local   (eigene Forderungen)
 *   meine_lastschriften.json          bernd@tcm.local   (geplant und zurueckgegeben)
 *   meine_lastschriften-eltern.json   eltern@tcm.local  (Posten von Kai)
 *   mein_mandat.json                  eltern@tcm.local  (Mandat, zahlt fuer Kai und Lina)
 *   mein_mandat-ohne.json             clara@tcm.local   (kein Mandat)
 *   mandat_vorschau.json              clara@tcm.local
 *   mein_beitrag.json                 anna@tcm.local    (Paar mit Clara)
 *   mein_beitrag-ohne.json            eltern@tcm.local  (ohne Mitgliedschaft)
 *   mein_beitrag-kind.json            kai@tcm.local     (Kai, Eva zahlt; bis TCM-128 über
 *                                                       den Kopf x-tcm-person geholt, Inhalt gleich)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const BERND = "00000000-0000-4000-a000-000000000005";
const EVA = "00000000-0000-4000-a000-000000000007";
const KAI = "00000000-0000-4000-a000-000000000008";

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];

describe("meineForderungenLesen", () => {
  it("Zahler: Eva sieht Kais Forderung mit sich als Zahlerin", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen"));
    expect(liste).toEqual([{
      id: "bbbf2084-97dd-4f2b-a3fc-8166c4adccfc", person_id: KAI, person: "Kai", art: "sonstiges", zeitraum: null,
      bezeichnung: "Trainingsgruppe Herbst", betrag_cent: 6000, faellig_ab: "2026-12-09", stand: "angekuendigt",
      storno_grund: null, einzugstag: "2026-12-23", zahlt: "Eva Elternteil",
    }]);
  });

  it("eigene Forderungen ohne Zahler", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen-bernd"));
    expect(liste.map((f) => [f.art, f.betrag_cent, f.stand, f.zahlt])).toEqual([
      ["bankgebuehr", 350, "angekuendigt", null],
      ["sonstiges", 2500, "angekuendigt", null],
    ]);
  });

  it("wirft nie und setzt Vorgaben", () => {
    for (const k of kaputt) expect(meineForderungenLesen(k)).toEqual([]);
    expect(meineForderungenLesen([null, 3, {}])).toHaveLength(1);
    expect(forderungZeileLesen({ betrag_cent: "12", stand: 4, zahlt: 1, art: "neue_art" })).toEqual({
      id: "", person_id: "", person: "", art: "neue_art", zeitraum: null, bezeichnung: "", betrag_cent: 0,
      faellig_ab: "", stand: "", storno_grund: null, einzugstag: null, zahlt: null,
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

describe("ruecklastschriftText", () => {
  it("sagt, dass die Beträge wieder offen sind", () => {
    expect(ruecklastschriftText(0)).toBeNull();
    expect(ruecklastschriftText(1)).toBe(
      "Eine Lastschrift kam zurück – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.",
    );
    expect(ruecklastschriftText(2)).toMatch(/^2 Lastschriften kamen zurück – die Beträge sind wieder offen\./);
  });
});

describe("forderungenNachPerson", () => {
  const f = (person_id: string, person: string, zahlt: string | null, id: string): ForderungZeile =>
    forderungZeileLesen({ id, person_id, person, zahlt, stand: "offen", betrag_cent: 100 });

  it("gruppiert nach Person, die eigene zuerst", () => {
    const liste = [f(KAI, "Kai", "Eva Elternteil", "1"), f(EVA, "Eva", null, "2"), f(KAI, "Kai", "Eva Elternteil", "3")];
    const g = forderungenNachPerson(liste, EVA);
    expect(g.map((x) => [x.person, x.forderungen.map((y) => y.id)])).toEqual([["Eva", ["2"]], ["Kai", ["1", "3"]]]);
  });

  it("ohne bekannte eigene Person: wer selbst zahlt, steht vorn", () => {
    const liste = [f(KAI, "Kai", "Eva Elternteil", "1"), f(EVA, "Eva", null, "2")];
    expect(forderungenNachPerson(liste).map((x) => x.person)).toEqual(["Eva", "Kai"]);
  });

  it("nur Forderungen anderer: Reihenfolge der Liste", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen"));
    expect(forderungenNachPerson(liste, EVA).map((x) => x.person_id)).toEqual([KAI]);
    expect(forderungenNachPerson([], EVA)).toEqual([]);
  });

  it("eigene Forderungen allein", () => {
    const liste = meineForderungenLesen(beispiel("meine_forderungen-bernd"));
    expect(forderungenNachPerson(liste, BERND)).toHaveLength(1);
  });
});

describe("meineLastschriftenLesen", () => {
  it("Bernd: geplant und zurückgegeben, mit Posten", () => {
    const l = meineLastschriftenLesen(beispiel("meine_lastschriften"));
    expect(l.map((x) => [x.stand, x.betrag_cent, x.rueckgabe_datum, x.posten.length])).toEqual([
      ["geplant", 2850, null, 2],
      ["zurueckgegeben", 2500, "2026-11-21", 1],
    ]);
    expect(l[0]!.posten[1]).toEqual({ bezeichnung: "Bankgebühr zur Rücklastschrift vom 21.11.2026", betrag_cent: 350, vorname: "Bernd" });
  });

  it("Eva zahlt Kais Posten", () => {
    const [l] = meineLastschriftenLesen(beispiel("meine_lastschriften-eltern"));
    expect(l!.posten).toEqual([{ bezeichnung: "Trainingsgruppe Herbst", betrag_cent: 6000, vorname: "Kai" }]);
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
  it("mit Mandat und Personen, für die gezahlt wird", () => {
    const m = meinMandatLesen(beispiel("mein_mandat"));
    expect(m.mandat).toMatchObject({ referenz: "TCM-2026-00006", stand: "aktiv", iban_ende: "0007", bank: null, beendet_am: null });
    expect(m.braucht_mandat).toBe(true);
    expect(m.zahlt_fuer.map((p) => p.vorname)).toEqual(["Kai", "Lina"]);
  });

  it("ohne Mandat", () => {
    expect(meinMandatLesen(beispiel("mein_mandat-ohne"))).toEqual({ mandat: null, braucht_mandat: true, zahlt_fuer: [], laufende_lastschriften: [] });
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(meinMandatLesen(k)).toEqual({ mandat: null, braucht_mandat: false, zahlt_fuer: [], laufende_lastschriften: [] });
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
      inhaber: "Clara Cross", volljaehrig: true,
    });
    expect(v.mandatstext).toMatch(/^SEPA-Lastschriftmandat/);
  });

  it("wirft nie", () => {
    for (const k of kaputt) {
      expect(mandatVorschauLesen(k)).toEqual({
        moeglich: false, glaeubiger_name: null, glaeubiger_id: null, inhaber: "", volljaehrig: false, mandatstext: null,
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
    expect(b.zahler).toMatchObject({ vorname: "Anna", selbst: true, hat_mandat: true });
  });

  it("ohne Mitgliedschaft", () => {
    expect(meinBeitragLesen(beispiel("mein_beitrag-ohne"))).toEqual({
      person_id: EVA, mitgliedschaft_id: null, beitragsart: null, naechste: null, partner: null,
      zahler: { person_id: EVA, vorname: "Eva", nachname: "Elternteil", selbst: true, hat_mandat: true },
    });
  });

  it("für das Kind: der Elternteil zahlt (Teil 21, S7)", () => {
    const b = meinBeitragLesen(beispiel("mein_beitrag-kind"));
    expect(b.person_id).toBe("00000000-0000-4000-a000-000000000008");
    expect(b.zahler).toEqual({ person_id: EVA, vorname: "Eva", nachname: "Elternteil", selbst: false, hat_mandat: true });
  });

  it("von Hand: nächste Beitragsart ohne Preis (Seed hat keinen Wechsel)", () => {
    const b = meinBeitragLesen({ naechste: { id: "a", name: "Passiv", ab: "2027-01-01", betrag_cent: null } });
    expect(b.naechste).toEqual({ id: "a", name: "Passiv", ab: "2027-01-01", betrag_cent: null });
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(meinBeitragLesen(k).beitragsart).toBeNull();
    for (const k of kaputt) expect(meinBeitragLesen(k).zahler).toBeNull();
    expect(meinBeitragLesen({ zahler: { selbst: "ja", hat_mandat: 1 } }).zahler)
      .toEqual({ person_id: "", vorname: "", nachname: "", selbst: false, hat_mandat: false });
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
