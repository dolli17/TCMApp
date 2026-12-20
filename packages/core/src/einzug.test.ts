import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  einzugAktionen, einzugDateiDatenLesen, einzugDateiLesen, einzuegeUebersichtLesen, einzugLesen, einzugStand,
  isoPlusTage, naechsterEinzug, zeitraumText, type EinzugStandInput,
} from "./einzug";
import { buildPain008, dateiSummen } from "./sepa/pain008";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten vom lokalen Stack, geholt
 * als vorstand@tcm.local (Seed, Passwort nur lokal):
 *
 *   einzuege_uebersicht.json  ein Entwurf und ein abgeschlossener Einzug
 *   einzug.json               der abgeschlossene Einzug „Umlage Platzpflege“
 *                             mit Bernds Rückgabe (Folge erneut)
 *   einzug-entwurf.json       der Entwurf „Einzug 04.01.2027“
 *   einzug_datei_daten.json   Daten der Bankdatei zum Entwurf. Der Aufruf
 *                             schreibt einen Protokolleintrag „Bankdatei
 *                             erzeugt“ (hingenommen, Teil 11, 5.2). Die IBANs
 *                             des Seeds sind erfunden.
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];
const ZEIT = new Date("2026-12-09T19:00:00Z");

describe("Datum und Zeitraum", () => {
  it("rechnet Tage ohne Zeitzone, auch über den Jahreswechsel", () => {
    expect(isoPlusTage("2026-12-20", 14)).toBe("2027-01-03");
  });

  it("schreibt Monate aus und lässt Jahre stehen", () => {
    expect(zeitraumText("2026-09")).toBe("September 2026");
    expect(zeitraumText("2027")).toBe("2027");
    expect(zeitraumText(null)).toBeNull();
  });
});

describe("naechsterEinzug", () => {
  const [vorlage] = einzuegeUebersichtLesen(beispiel("einzuege_uebersicht"));
  const dezember = { ...vorlage!, einzugstag: "2026-12-31" };
  const januar = { ...dezember, id: "a", einzugstag: "2027-01-15", anzahl: 1, summe_cent: 2345 };
  const gleicherTag = { ...januar, id: "b", summe_cent: 1250 };
  const einzuege = [januar, gleicherTag, dezember];

  it("zeigt den frühesten anstehenden Einzug mit seiner eigenen Summe und Kennung", () => {
    expect(naechsterEinzug(einzuege, "2026-12-17")).toBe(dezember);
    expect(naechsterEinzug(einzuege, "2026-12-31")).toBe(dezember);
  });

  it("behält am selben Tag die Reihenfolge der Einzugsliste und trennt die Beträge", () => {
    expect(naechsterEinzug([januar, gleicherTag], "2027-01-01")).toBe(januar);
  });

  it.each(["entwurf", "datei_erzeugt"])("zeigt einen überfälligen Einzug im Stand %s vor dem nächsten Termin", (stand) => {
    const offen = { ...dezember, stand };
    expect(naechsterEinzug([januar, offen], "2027-01-01")).toBe(offen);
  });

  it("überspringt abgelaufene bereits eingereichte Einzüge", () => {
    const eingereicht = { ...dezember, stand: "eingereicht" };
    expect(naechsterEinzug([eingereicht, januar], "2027-01-01")).toBe(januar);
    expect(naechsterEinzug([eingereicht], "2027-01-01")).toBeNull();
  });

  it.each(["datei_erzeugt", "eingereicht"])("berücksichtigt %s, überspringt leere und beendete Einzüge", (stand) => {
    const lauf = { ...januar, stand };
    expect(naechsterEinzug([
      { ...dezember, anzahl: 0 }, { ...dezember, stand: "abgebrochen" },
      { ...dezember, stand: "abgeschlossen" }, lauf,
    ], "2026-12-17")).toBe(lauf);
  });
});

describe("einzuegeUebersichtLesen", () => {
  it("echte Antwort", () => {
    expect(einzuegeUebersichtLesen(beispiel("einzuege_uebersicht"))).toEqual([
      {
        id: "d350519e-d49b-4d21-837c-a98ac6e30169", einzugstag: "2027-01-04", bezeichnung: "Einzug 04.01.2027",
        automatisch: false, stand: "entwurf", summe_cent: 8850, anzahl: 2, rueckgaben: 0,
      },
      {
        id: "d5e465c4-d747-4304-a3ad-b159ebdcde89", einzugstag: "2026-11-27", bezeichnung: "Umlage Platzpflege",
        automatisch: false, stand: "abgeschlossen", summe_cent: 5000, anzahl: 2, rueckgaben: 1,
      },
    ]);
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(einzuegeUebersichtLesen(k)).toEqual([]);
    expect(einzuegeUebersichtLesen([{ anzahl: "2", stand: "neu_in_der_db" }])[0]).toMatchObject({ anzahl: 0, stand: "neu_in_der_db" });
  });
});

describe("einzugLesen", () => {
  it("abgeschlossen mit Rückgabe", () => {
    const e = einzugLesen(beispiel("einzug"));
    expect(e).toMatchObject({
      stand: "abgeschlossen", arten: ["sonstiges"], bezeichnung: "Umlage Platzpflege", eingereicht_am: "2026-11-24",
      angelegt_von: null, abbruch_grund: null,
    });
    expect(e.lastschriften.map((l) => [l.name, l.stand, l.rueckgabe?.folge ?? null])).toEqual([
      ["Anna Aufschlag", "eingezogen", null],
      ["Bernd Block", "zurueckgegeben", "erneut"],
    ]);
    expect(e.lastschriften[1]!.person_id).toBe("00000000-0000-4000-a000-000000000005");
    expect(e.lastschriften[1]).not.toHaveProperty("zahler");
    expect(e.lastschriften[1]).not.toHaveProperty("personen");
    expect(e.lastschriften[1]!.rueckgabe).toMatchObject({ datum: "2026-11-30", bankgebuehr_cent: 350, aufloesung: null });
  });

  it("Entwurf über alle Arten", () => {
    const e = einzugLesen(beispiel("einzug-entwurf"));
    expect(e.arten).toEqual([]);
    expect(e.lastschriften[0]!.arten).toEqual(["bankgebuehr", "sonstiges"]);
  });

  it("wirft nie", () => {
    for (const k of kaputt) {
      const e = einzugLesen(k);
      expect(e).toMatchObject({ id: "", stand: "", lastschriften: [], datei_pfad: null, summe_cent: 0 });
    }
    expect(einzugLesen({ lastschriften: [{ rueckgabe: "x", name: 1 }] }).lastschriften[0])
      .toMatchObject({ rueckgabe: null, name: "", person_id: "" });
  });
});

describe("einzugDateiDatenLesen", () => {
  it("echte Antwort", () => {
    const d = einzugDateiDatenLesen(beispiel("einzug_datei_daten"));
    expect(d.kopf).toMatchObject({
      bic: "NOTPROVIDED", glaeubiger_id: "DE13ZZZ00000012345", pain_version: "pain.008.001.08",
      nachrichtenkennung: "TCM-D350519ED49B4D21837CA98A", summe_cent: 8850, anzahl: 2,
    });
    expect(d.lastschriften.map((l) => [l.inhaber, l.betrag_cent])).toEqual([["Bernd Block", 2850], ["Eva Elternteil", 6000]]);
  });

  it("wirft nie", () => {
    for (const k of kaputt) expect(einzugDateiDatenLesen(k).lastschriften).toEqual([]);
    expect(einzugDateiDatenLesen({ kopf: { bic: null } }).kopf.bic).toBeNull();
  });
});

describe("einzugDateiLesen", () => {
  const echt = beispiel("einzug_datei_daten") as { kopf: Record<string, unknown>; lastschriften: Record<string, unknown>[] };
  const mit = (kopf: Record<string, unknown> = {}, lastschrift: Record<string, unknown> = {}) => ({
    kopf: { ...echt.kopf, ...kopf },
    lastschriften: echt.lastschriften.map((l, i) => (i === 0 ? { ...l, ...lastschrift } : l)),
  });

  it("macht aus der echten Antwort die Eingabe für buildPain008", () => {
    const r = einzugDateiLesen(echt, ZEIT);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.batch).toMatchObject({
      messageId: "TCM-D350519ED49B4D21837CA98A",
      paymentInfoId: "TCM-PMT-D350519ED49B4D21837C",
      collectionDate: "2027-01-04",
      creationDateTime: "2026-12-09T19:00:00.000Z",
      painVersion: "pain.008.001.08",
      creditor: { name: "TC Muckensturm e.V.", creditorId: "DE13ZZZ00000012345", iban: "DE82876543210000004711" },
    });
    expect(r.batch.items[0]).toEqual({
      endToEndId: "TCM-D350519ED49B-639BC1BA243E",
      debtorName: "Bernd Block",
      debtorIban: "DE06123456780000000005",
      amountCents: 2850,
      remittanceInfo: "Umlage Platzpflege, Bankgebühr zur Rücklastschrift vom 30.11.2026",
      mandate: { reference: "TCM-2026-00005", signedOn: "2026-10-19" },
    });
    expect(dateiSummen(r.batch)).toEqual({ summe_cent: 8850, anzahl: 2 });
    const xml = buildPain008(r.batch, ZEIT);
    expect(xml).toContain("<NbOfTxs>2</NbOfTxs>");
    expect(xml).toContain("<CtrlSum>88.50</CtrlSum>");
  });

  it.each([["NOTPROVIDED"], ["notprovided"], [""], ["  "], [null], [undefined]])("BIC %j heißt: keine BIC", (bic) => {
    const r = einzugDateiLesen(mit({ bic }), ZEIT);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect("bic" in r.batch.creditor).toBe(false);
    for (const v of ["pain.008.001.08", "pain.008.001.02"] as const) {
      const xml = buildPain008({ ...r.batch, painVersion: v }, ZEIT);
      expect(xml).not.toMatch(/<BICFI>|<BIC>/);
      expect(xml).toContain("<Othr>\n            <Id>NOTPROVIDED</Id>");
    }
  });

  it("eine vorhandene BIC landet im Element der Fassung", () => {
    const r = einzugDateiLesen(mit({ bic: "GENODEF1S02" }), ZEIT);
    expect(r.ok && r.batch.creditor.bic).toBe("GENODEF1S02");
    if (!r.ok) return;
    expect(buildPain008(r.batch, ZEIT)).toContain("<BICFI>GENODEF1S02</BICFI>");
    expect(buildPain008({ ...r.batch, painVersion: "pain.008.001.02" }, ZEIT)).toContain("<BIC>GENODEF1S02</BIC>");
  });

  it("fehlende Pflichtangaben ergeben einen Satz, keine Ausnahme", () => {
    expect(einzugDateiLesen(null, ZEIT)).toEqual({ ok: false, meldung: "Für die Bankdatei fehlt der Name des Vereins." });
    expect(einzugDateiLesen(mit({ glaeubiger_id: "" }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt die Gläubiger-ID des Vereins." });
    expect(einzugDateiLesen(mit({ iban: null }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt die IBAN des Vereins." });
    expect(einzugDateiLesen(mit({ einzugstag: 5 }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt der Abbuchungstag." });
    expect(einzugDateiLesen(mit({ pain_version: "pain.008.003.02" }), ZEIT))
      .toEqual({ ok: false, meldung: "Das Format der Bankdatei „pain.008.003.02“ kennt die App nicht." });
    expect(einzugDateiLesen({ ...mit(), lastschriften: [] }, ZEIT))
      .toEqual({ ok: false, meldung: "Der Einzug enthält keine Lastschrift." });
    expect(einzugDateiLesen(mit({}, { iban: "" }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt bei Bernd Block die IBAN." });
    expect(einzugDateiLesen(mit({}, { betrag_cent: 0 }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt bei Bernd Block der Betrag." });
    expect(einzugDateiLesen(mit({}, { inhaber: "", mandatsreferenz: "x" }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt bei TCM-D350519ED49B-639BC1BA243E der Kontoinhaber." });
    expect(einzugDateiLesen(mit({}, { mandat_erteilt_am: null }), ZEIT))
      .toEqual({ ok: false, meldung: "Für die Bankdatei fehlt bei Bernd Block das Datum des Mandats." });
  });
});

describe("einzugStand", () => {
  const HEUTE = "2026-12-09";
  const stand = (e: Partial<EinzugStandInput> = {}) =>
    einzugStand({
      stand: "entwurf", einzugstag: "2026-12-23", anzahl: 2, rueckgaben: 0, angelegt_am: "2026-12-01T03:00:00+00:00",
      heute: HEUTE, eingezogen_nach_tagen: 5, ...e,
    });
  const states = (e: Partial<EinzugStandInput>) => stand(e).schritte.map((s) => s.state);

  it("hat vier Schritte ohne „abschließen“ von Hand", () => {
    expect(stand().schritte.map((s) => s.name)).toEqual(["Angekündigt", "Bankdatei", "Eingereicht", "Abgeschlossen"]);
  });

  it("entwurf: die Datei ist sofort dran", () => {
    const s = stand();
    expect([s.label, s.ton]).toEqual(["Angekündigt", "gelb"]);
    expect(states({})).toEqual(["erledigt", "aktuell", "offen", "offen"]);
    expect(s.schritte[0]!.info).toBe("01.12.2026 · Abbuchung 23.12.2026");
    expect(s.schritte[1]!.info).toBe("jetzt möglich");
    expect(s.naechster).toEqual({
      titel: "Bankdatei erzeugen und im Onlinebanking einreichen",
      text: "Du musst nicht warten: Die Bankdatei enthält den 23.12.2026 als Abbuchungstag, die Bank bucht erst dann ab.",
    });
    expect(s.grund).toBeNull();
    expect(stand({ angelegt_am: null }).schritte[0]!.info).toBe("Abbuchung 23.12.2026");
  });

  it("datei_erzeugt", () => {
    const s = stand({ stand: "datei_erzeugt" });
    expect([s.label, s.ton]).toEqual(["Bankdatei erzeugt", "gelb"]);
    expect(states({ stand: "datei_erzeugt" })).toEqual(["erledigt", "erledigt", "aktuell", "offen"]);
    expect(s.naechster!.titel).toBe("Im Onlinebanking einreichen");
  });

  it("eingereicht: vor dem Abbuchungstag und danach, mit der Zahl der Bankarbeitstage als Eingabe", () => {
    const vorher = stand({ stand: "eingereicht" });
    expect([vorher.label, vorher.ton]).toEqual(["Eingereicht", "blau"]);
    expect(states({ stand: "eingereicht" })).toEqual(["erledigt", "erledigt", "erledigt", "aktuell"]);
    expect(vorher.schritte[3]!.info).toBe("von selbst, wenn alles eingezogen ist");
    expect(vorher.naechster).toEqual({
      titel: "Abbuchung am 23.12.2026",
      text: "Die Lastschriften gelten 5 Bankarbeitstage nach dem Abbuchungstag als eingezogen; dann schließt sich der Einzug von selbst ab. Eine Rückgabe lässt sich auch danach noch erfassen.",
    });
    const danach = stand({ stand: "eingereicht", heute: "2026-12-23", eingezogen_nach_tagen: 1 });
    expect(danach.naechster!.titel).toBe("Rückläufer eintragen, wenn welche kommen");
    expect(danach.naechster!.text).toMatch(/^Die Lastschriften gelten 1 Bankarbeitstag nach/);
  });

  it("abgeschlossen, mit und ohne Rückgaben", () => {
    const ohne = stand({ stand: "abgeschlossen" });
    expect([ohne.label, ohne.ton, ohne.naechster]).toEqual(["Abgeschlossen", "gruen", null]);
    expect(ohne.schritte.every((s) => s.state === "erledigt")).toBe(true);
    expect(ohne.schritte[3]!.info).toBe("keine Rückläufer");
    expect(stand({ stand: "abgeschlossen", rueckgaben: 1 }).schritte[3]!.info).toBe("1 Rückläufer");
    expect(stand({ stand: "abgeschlossen", rueckgaben: 3 }).schritte[3]!.info).toBe("3 Rückläufer");
  });

  it("abgebrochen: graue Marke, Grund, kein nächster Schritt", () => {
    const s = stand({ stand: "abgebrochen", anzahl: 0, abbruch_grund: "Keine Lastschrift mehr übrig." });
    expect([s.label, s.ton, s.naechster, s.grund]).toEqual(["Abgebrochen", "grau", null, "Keine Lastschrift mehr übrig."]);
    expect(s.schritte.some((x) => x.state === "aktuell")).toBe(false);
    expect(s.schritte[0]!.state).toBe("erledigt");
    expect(stand({ stand: "abgebrochen" }).grund).toBeNull();
    expect(stand({ stand: "abgeschlossen", abbruch_grund: "x" }).grund).toBeNull();
  });

  it("nimmt die Felder der echten Antworten", () => {
    const [entwurf, fertig] = einzuegeUebersichtLesen(beispiel("einzuege_uebersicht"));
    expect(einzugStand({ ...entwurf!, heute: HEUTE, eingezogen_nach_tagen: 5 }).label).toBe("Angekündigt");
    expect(einzugStand({ ...fertig!, heute: HEUTE, eingezogen_nach_tagen: 5 }).schritte[3]!.info).toBe("1 Rückläufer");
    const e = einzugLesen(beispiel("einzug"));
    const rueckgaben = e.lastschriften.filter((l) => l.rueckgabe).length;
    expect(einzugStand({ ...e, rueckgaben, heute: HEUTE, eingezogen_nach_tagen: 5 }).schritte[0]!.info)
      .toBe("18.12.2026 · Abbuchung 27.11.2026");
  });

  it("ein unbekannter Stand bleibt als Text, ohne nächsten Schritt", () => {
    const s = stand({ stand: "neu_in_der_db" });
    expect([s.label, s.ton, s.naechster]).toEqual(["neu_in_der_db", "grau", null]);
  });
});

describe("einzugAktionen", () => {
  const rpcs = (stand: string, lastschriften?: { stand: string }[]) =>
    einzugAktionen({ stand, ...(lastschriften ? { lastschriften } : {}) }).map((a) => a.rpc);

  it("je Stand, was die Datenbank erlaubt (Teil 4, 6.3)", () => {
    expect(rpcs("entwurf")).toEqual(["einzug_datei_daten", "einzug_abbrechen"]);
    expect(rpcs("datei_erzeugt")).toEqual(["einzug_eingereicht", "einzug_datei_verwerfen", "einzug_abbrechen"]);
    expect(rpcs("eingereicht", [{ stand: "eingereicht" }])).toEqual(["einzug_abgelehnt"]);
    expect(rpcs("abgeschlossen")).toEqual([]);
    expect(rpcs("abgebrochen")).toEqual([]);
    expect(rpcs("neu_in_der_db")).toEqual([]);
  });

  it("„Bank hat die Datei abgelehnt“ nur, solange nichts eingezogen oder zurückgegeben ist", () => {
    expect(rpcs("eingereicht", [{ stand: "eingereicht" }, { stand: "eingezogen" }])).toEqual([]);
    expect(rpcs("eingereicht", [{ stand: "zurueckgegeben" }])).toEqual([]);
    expect(rpcs("eingereicht", [{ stand: "verworfen" }, { stand: "eingereicht" }])).toEqual(["einzug_abgelehnt"]);
  });

  it("Titel und Wege zurück", () => {
    expect(einzugAktionen({ stand: "datei_erzeugt" })).toEqual([
      { rpc: "einzug_eingereicht", titel: "Als eingereicht vermerken", zurueck: false },
      { rpc: "einzug_datei_verwerfen", titel: "Datei verwerfen", zurueck: true },
      { rpc: "einzug_abbrechen", titel: "Einzug abbrechen", zurueck: true },
    ]);
    expect(einzugAktionen({ stand: "eingereicht" })).toEqual([
      { rpc: "einzug_abgelehnt", titel: "Bank hat die Datei abgelehnt", zurueck: true },
    ]);
  });

  it("aus der echten Antwort: der abgeschlossene Einzug hat keine Aktion", () => {
    expect(einzugAktionen(einzugLesen(beispiel("einzug")))).toEqual([]);
    expect(einzugAktionen(einzugLesen(beispiel("einzug-entwurf"))).map((a) => a.titel))
      .toEqual(["Bankdatei erzeugen", "Einzug abbrechen"]);
  });
});
