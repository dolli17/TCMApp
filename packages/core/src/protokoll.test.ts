import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import type { Json } from "./database.types";
import { alleMigrationen, funktion } from "./geld-testhilfe";
import {
  berlinTagesbeginn, OHNE_PROTOKOLL, PROTOKOLL_BEREICHE, PROTOKOLL_EREIGNISSE, protokollAenderungen, protokollBereich,
  protokollFeld, protokollHandelnde, protokollSatz, protokollVorgang, protokollWert, type ProtokollEintrag,
} from "./protokoll";

/**
 * beispiele/protokoll.json: je Tabelle, Aktion und Ereignis der erste Eintrag
 * aus der Tabelle protokoll am lokalen Stack, gelesen als vorstand@tcm.local
 * über PostgREST (select, nur lesend), dazu die Änderung an der IBAN des
 * Vereins. Der Seed schreibt die meisten Zeilen ohne angemeldete Person; sie
 * erscheinen als „Die App“.
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const echte = JSON.parse(readFileSync(join(ordner, "protokoll.json"), "utf-8")) as (ProtokollEintrag & { id: number })[];
const echt = (id: number) => echte.find((e) => e.id === id)!;

const VERA = "00000000-0000-4000-a000-000000000001";
const EVA = "00000000-0000-4000-a000-000000000007";
const KAI = "00000000-0000-4000-a000-000000000008";
const NAMEN: Record<string, string> = {
  [VERA]: "Vera Vorstand",
  "00000000-0000-4000-b000-000000000001": "Vera Vorstand",
  "00000000-0000-4000-a000-000000000003": "Paul Platzwart",
  "00000000-0000-4000-b000-000000000003": "Paul Platzwart",
  "00000000-0000-4000-a000-000000000004": "Anna Aufschlag",
  "00000000-0000-4000-a000-000000000005": "Bernd Block",
  "00000000-0000-4000-a000-000000000006": "Clara Cross",
  [EVA]: "Eva Elternteil",
  "00000000-0000-4000-b000-000000000007": "Eva Elternteil",
  [KAI]: "Kai Elternteil",
  "00000000-0000-4000-b000-000000000008": "Kai Elternteil",
  "00000000-0000-4000-a000-000000000011": "Gerd Gesperrt",
  "63054c60-d3d1-49db-8561-0488d96ca5aa": "Erwachsener",
  "00000000-0000-4000-e000-000000000001": "Wasser still",
  "4f9963c7-e041-48a4-bcc4-1285451b288f": "Umlage Platzpflege",
  "462e6ffd-bb24-4521-b9ed-13c71ceff1cc": "Einzug 23.12.2026",
  "0829d60a-2e4c-4e04-bd21-ef51f5dc3807": "Newsletter",
  "00000000-0000-4000-c000-000000000001": "Platz 1",
};
const namen = (id: string) => NAMEN[id];

const eintrag = (e: Partial<ProtokollEintrag> & Pick<ProtokollEintrag, "tabelle" | "aktion">): ProtokollEintrag => ({
  zeile_id: null, betrifft_id: null, aenderung: {}, ereignis: null, kennung: null, gehandelt_von: VERA,
  gehandelt_als: "00000000-0000-4000-b000-000000000001", ...e,
});

/** Die öffentlichen Tabellen aus database.types.ts. */
function oeffentlicheTabellen(): string[] {
  const src = readFileSync(join(dirname(fileURLToPath(import.meta.url)), "database.types.ts"), "utf-8");
  const pub = src.slice(src.indexOf("  public: {"));
  const tabellen = pub.slice(pub.indexOf("    Tables: {"), pub.indexOf("    Views: {"));
  return [...tabellen.matchAll(/^ {6}([a-z_0-9]+): \{$/gm)].map((m) => m[1]!);
}

/** Tabellen mit Trigger private.protokollieren. */
function tabellenMitTrigger(): string[] {
  const t = new Set<string>();
  for (const m of alleMigrationen().matchAll(/create trigger[^;]*?;/g)) {
    if (!m[0].includes("private.protokollieren(")) continue;
    t.add(/on public\.(\w+)/.exec(m[0])![1]!);
  }
  return [...t];
}

/** Ereignisse, die die Migrationen ins Protokoll schreiben, mit der Tabelle, wo bekannt. */
function ereignisseAusMigrationen(): Set<string> {
  const sql = alleMigrationen();
  const e = new Set<string>();
  // Sammelläufe (jsonb_build_object('ereignis', 'x' …)) und direkte Einträge (…, 'ereignis', 'x', …).
  for (const m of sql.matchAll(/'ereignis',\s*'([a-z_]+)'/g)) e.add(m[1]!);
  // Helfer: private.entnahme_protokollieren(id, 'x'), private.anmeldung_protokollieren(id, 'x' …).
  for (const m of sql.matchAll(/_protokollieren\([^,()]+,\s*'([a-z_]+)'/g)) e.add(m[1]!);
  // public.zugang_protokollieren nimmt nur die Ereignisse seiner Liste.
  const zugang = /not in \(([^)]*)\)/.exec(funktion("public.zugang_protokollieren")!)![1]!;
  for (const m of zugang.matchAll(/'([a-z_]+)'/g)) e.add(m[1]!);
  return e;
}

describe("PROTOKOLL_BEREICHE", () => {
  it("jede Tabelle in public steht in genau einem Bereich oder ausdrücklich ohne Protokoll", () => {
    const vergeben = [...Object.values(PROTOKOLL_BEREICHE).flatMap((b) => b.tabellen), ...OHNE_PROTOKOLL];
    const tabellen = oeffentlicheTabellen();
    expect(tabellen.length).toBeGreaterThan(40);
    for (const t of tabellen) expect(vergeben.filter((x) => x === t), t).toHaveLength(1);
    for (const t of vergeben) expect(tabellen, t).toContain(t);
  });

  it("was einen Trigger oder ein Ereignis hat, steht in einem Bereich, nicht unter „ohne Protokoll“", () => {
    for (const t of [...tabellenMitTrigger(), "entnahmen", "anmeldungen"]) expect(protokollBereich(t), t).not.toBeNull();
  });

  it("protokollBereich", () => {
    expect(protokollBereich("forderungen")).toBe("finanzen");
    expect(protokollBereich("belegungen")).toBe("plaetze");
    expect(protokollBereich("charges")).toBeNull();
  });
});

describe("PROTOKOLL_EREIGNISSE", () => {
  it("kennt genau die Ereignisse der Migrationen", () => {
    expect(new Set(Object.keys(PROTOKOLL_EREIGNISSE))).toEqual(ereignisseAusMigrationen());
  });

  it("Sammelläufe sind die mit tcm.protokoll_sammel", () => {
    const sammel = [...alleMigrationen().matchAll(/set_config\('tcm\.protokoll_sammel',\s*jsonb_build_object\('ereignis',\s*'([a-z_]+)'/g)]
      .map((m) => m[1]!);
    expect(Object.entries(PROTOKOLL_EREIGNISSE).filter(([, v]) => v.sammel).map(([k]) => k).sort()).toEqual([...new Set(sammel)].sort());
  });
});

describe("protokollSatz mit echten Einträgen", () => {
  const satz = (id: number) => protokollSatz(echt(id), namen);

  it("Finanzen", () => {
    expect(satz(216)).toBe("Vera Vorstand hat Forderung „Bankgebühr zur Rücklastschrift vom 21.11.2026 3,50 €“ für Bernd Block angelegt");
    expect(satz(217)).toBe("Vera Vorstand hat Rückgabe (Erneut einziehen) angelegt");
    expect(satz(211)).toBe("Die App hat Zahlung „25,00 € Lastschrift“ angelegt");
    expect(satz(202)).toBe("Die App hat Einzug „Umlage Platzpflege“ (Abbuchung 23.12.2026) angelegt");
    expect(satz(204)).toBe("Die App hat Einzug „Umlage Platzpflege“ (Abbuchung 23.12.2026) auf „Bankdatei erzeugt“ gesetzt");
    expect(satz(206)).toBe("Die App hat Lastschrift „TCM-4F9963C7E041-6524D61A97B0 25,00 €“ für Anna Aufschlag auf „Eingereicht“ gesetzt");
    expect(satz(190)).toBe("Die App hat Bankverbindung …0001 für Vera Vorstand angelegt");
    expect(satz(191)).toBe("Die App hat Mandat TCM-2026-00001 für Vera Vorstand angelegt");
    expect(satz(210)).toBe("Die App hat Mandat TCM-2026-00004 für Anna Aufschlag geändert");
    expect(satz(7)).toBe("Die App hat Beitragsart „Erwachsener“ angelegt");
    expect(satz(16)).toBe("Die App hat Beitragspreis „Erwachsener ab 2026“ angelegt");
    expect(satz(170)).toBe("Die App hat Beitragsstaffel „Erwachsener Monat 7 bis 9 50 %“ angelegt");
    expect(satz(175)).toBe("Die App hat Beitragszuordnung „Erwachsener“ ab 01.04.1995 angelegt");
  });

  it("Mitglieder", () => {
    expect(satz(101)).toBe("Die App hat Person Vera Vorstand angelegt");
    expect(satz(113)).toBe("Die App hat Person Gerd Gesperrt gesperrt");
    expect(satz(114)).toBe("Die App hat Mitgliedschaft 1 für Vera Vorstand angelegt");
    expect(satz(169)).toBe("Die App hat Mitgliedschaft 5 für Bernd Block gekündigt");
    expect(satz(125)).toBe("Die App hat Rolle „Vorstand“ für Vera Vorstand angelegt");
    expect(satz(128)).toBe("Die App hat Vertretung durch Eva Elternteil für Kai Elternteil angelegt");
    expect(satz(133)).toBe("Die App hat Zustimmung zu „satzung“ (Fassung 1) für Vera Vorstand angelegt");
    expect(satz(165)).toBe("Die App hat Merkmal „Newsletter“ für Anna Aufschlag angelegt");
    expect(satz(172)).toBe("Die App hat Beitragsgemeinschaft angelegt");
  });

  it("Plätze, Verein, System", () => {
    expect(satz(222)).toBe("Die App hat Platz „Platz 1“ angelegt");
    expect(satz(44)).toBe("Die App hat Belegungsart „Einzel“ angelegt");
    expect(satz(231)).toBe("Paul Platzwart hat Serie „Mannschaftstraining Herren“ angelegt");
    expect(satz(233)).toBe("Die App hat Getränk „Wasser still“ angelegt");
    expect(satz(244)).toBe("Die App hat Getränkepreis „Wasser still 1,50 €“ ab 01.01.2026 angelegt");
    expect(satz(258)).toBe("Die App hat Regel zum Arbeitsdienst „Erwachsener ab 2025“ angelegt");
    expect(satz(261)).toBe("Vera Vorstand hat Veranstaltung „Sommerfest“ angelegt");
    expect(satz(276)).toBe("Die App hat Kiosk-Gerät „Theke Clubheim“ angelegt");
    expect(satz(100)).toBe("Die App hat Merkmal „E-Mail-Benachrichtigungen“ angelegt");
    expect(satz(1)).toBe("Die App hat Einstellung „Was Minderjährige selbst dürfen“ angelegt");
    expect(satz(58)).toBe("Die App hat Einstellung „Personen je Mitgliedsantrag“ geändert");
    expect(satz(130)).toBe("Die App hat Rechtstext „Satzung“ (Fassung 1) angelegt");
  });

  it("Ereignisse", () => {
    expect(satz(203)).toBe("Die App hat beim Anlegen des Einzugs „Umlage Platzpflege“ 2 Lastschriften (zusammen 50,00 €) angelegt");
    expect(satz(256)).toBe("Die App hat bei der Abrechnung der Getränke für November 2026 2 Forderungen (zusammen 14,00 €) angelegt");
    expect(satz(275)).toBe("Vera Vorstand hat bei der Abrechnung des Arbeitsdienstes 2025 2 Forderungen (zusammen 195,00 €) angelegt");
    expect(satz(230)).toBe("Paul Platzwart hat beim Anlegen der Sperrung „Linien nachziehen“ 1 Termin angelegt");
    expect(satz(232)).toBe("Paul Platzwart hat beim Anlegen der Serie „Mannschaftstraining Herren“ 7 Termine angelegt");
    expect(satz(257)).toBe("Vera Vorstand hat für Clara Cross 2 × Wasser still (3,00 €) nachgetragen");
    expect(satz(266)).toBe("Paul Platzwart hat 3 Stunden von Anna Aufschlag bei „Hecke schneiden“ bestätigt");
    expect(satz(6640)).toBe("Vera Vorstand hat die Bankdatei des Einzugs „Einzug 23.12.2026“ mit 2 Lastschriften (88,50 €) erzeugt");
  });

  it("jeder echte Eintrag ergibt einen Satz ohne Tabellennamen", () => {
    for (const e of echte) {
      const s = protokollSatz(e, namen);
      expect(s, String(e.id)).not.toMatch(/Eintrag in|undefined|null|\[object/);
    }
  });
});

describe("Ereignisse, die der Seed nicht schreibt", () => {
  const ereignis = (ereignis: string, e: Partial<ProtokollEintrag> = {}) =>
    protokollVorgang(eintrag({ tabelle: "personen", aktion: "ereignis", ereignis, betrifft_id: "00000000-0000-4000-a000-000000000005", ...e }), namen);

  it("Personen und Zugang", () => {
    expect(ereignis("geburtsdatum_geaendert")).toBe("das Geburtsdatum von Bernd Block geändert");
    expect(ereignis("einladung")).toBe("Bernd Block eingeladen");
    expect(ereignis("einladung_erneut")).toBe("die Einladung an Bernd Block erneut gesendet");
    expect(ereignis("passwort_zuruecksetzen", { betrifft_id: "unbekannt", kennung: { vorname: "Nora", nachname: "Neu" } }))
      .toBe("Nora Neu einen Link zum Zurücksetzen des Passworts gesendet");
    expect(ereignis("konto_geloescht", { kennung: { grund: "auf Wunsch" } })).toBe("das Konto von Bernd Block gelöscht (Grund: auf Wunsch)");
    expect(ereignis("konto_geloescht", { betrifft_id: null })).toBe("das Konto von einer Person gelöscht");
    expect(ereignis("versand_gescheitert", { kennung: { versand: "einladung_erneut", grund: "Mailserver antwortet nicht" } }))
      .toBe("den gescheiterten Versand der erneuten Einladung an Bernd Block vermerkt (Grund: Mailserver antwortet nicht)");
    expect(ereignis("versand_gescheitert", { kennung: { versand: "einladung" } }))
      .toBe("den gescheiterten Versand der Einladung an Bernd Block vermerkt");
    expect(ereignis("versand_gescheitert", { kennung: { versand: "passwort_zuruecksetzen" } }))
      .toBe("den gescheiterten Versand des Links zum Zurücksetzen des Passworts an Bernd Block vermerkt");
    expect(ereignis("versand_gescheitert", { kennung: { versand: 7 } })).toBe("den gescheiterten Versand einer Mail an Bernd Block vermerkt");
  });

  it("Getränke und Anmeldungen", () => {
    const entnahme = { tabelle: "entnahmen", kennung: { menge: 1, getraenk: "Apfelschorle", summe_cent: 200, grund: "falsch getippt" } };
    expect(ereignis("entnahme_storniert", entnahme)).toBe("die Entnahme von 1 × Apfelschorle (2,00 €) für Bernd Block storniert (Grund: falsch getippt)");
    const anm = { tabelle: "anmeldungen", kennung: { titel: "Sommerfest", stunden: 1.5 } };
    expect(ereignis("anmeldung_angelegt", anm)).toBe("Bernd Block zu „Sommerfest“ angemeldet");
    expect(ereignis("anmeldung_geaendert", anm)).toBe("die Anmeldung von Bernd Block zu „Sommerfest“ geändert");
    expect(ereignis("anmeldung_abgemeldet", anm)).toBe("Bernd Block von „Sommerfest“ abgemeldet");
    expect(ereignis("stunden_bestaetigt", anm)).toBe("1,5 Stunden von Bernd Block bei „Sommerfest“ bestätigt");
    expect(ereignis("bestaetigung_zurueckgenommen", anm)).toBe("die Bestätigung der Stunden von Bernd Block bei „Sommerfest“ zurückgenommen");
  });

  it("Sammelläufe", () => {
    const sammel = (ereignis: string, tabelle: string, kennung: Json) =>
      protokollVorgang(eintrag({ tabelle, aktion: "ereignis", ereignis, kennung }), namen);
    expect(sammel("beitragslauf", "forderungen", { jahr: 2027, aktion: "angelegt", anzahl: 10, betrag_cent: 162000 }))
      .toBe("im Beitragslauf 2027 10 Forderungen (zusammen 1.620,00 €) angelegt");
    expect(sammel("einzug_eingereicht", "lastschriften", { einzug_id: "4f9963c7-e041-48a4-bcc4-1285451b288f", aktion: "geaendert", anzahl: 1, betrag_cent: 2500 }))
      .toBe("beim Einreichen des Einzugs „Umlage Platzpflege“ 1 Lastschrift (zusammen 25,00 €) geändert");
    expect(sammel("lastschriften_eingezogen", "zahlungen", { aktion: "angelegt", anzahl: 2, betrag_cent: 0 }))
      .toBe("beim Vermerken eingezogener Lastschriften 2 Zahlungen angelegt");
    expect(sammel("sperrung_aendern", "belegungen", { belegung_id: "x", aktion: "geloescht", anzahl: 3 }))
      .toBe("beim Ändern der Sperrung 3 Termine gelöscht");
    expect(sammel("serie_beenden", "belegungen", { serie_id: "s", aktion: "geaendert", anzahl: 4 }))
      .toBe("beim Beenden der Serie 4 Termine geändert");
    expect(sammel("serie_aendern", "belegungen", { serie_id: "s", aktion: "angelegt", anzahl: 1 }))
      .toBe("beim Ändern der Serie 1 Termin angelegt");
  });

  it("ein unbekanntes Ereignis ergibt einen allgemeinen Satz mit seinem Namen", () => {
    expect(ereignis("neu_in_der_db")).toBe("das Ereignis „neu_in_der_db“ für Bernd Block festgehalten");
    expect(protokollVorgang(eintrag({ tabelle: "x", aktion: "ereignis", ereignis: "neu" }))).toBe("das Ereignis „neu“ festgehalten");
    expect(protokollVorgang(eintrag({ tabelle: "forderungen", aktion: "ereignis", ereignis: "neuer_lauf", kennung: { aktion: "angelegt", anzahl: 2 } })))
      .toBe("bei „neuer_lauf“ 2 Forderungen angelegt");
    expect(protokollVorgang(eintrag({ tabelle: "x", aktion: "ereignis", ereignis: null }))).toBe("das Ereignis „ohne Namen“ festgehalten");
  });
});

describe("Aktionen und Verben", () => {
  const vorgang = (e: Partial<ProtokollEintrag> & Pick<ProtokollEintrag, "tabelle" | "aktion">) => protokollVorgang(eintrag(e), namen);

  it("gelöscht, eingesehen, unbekannte Tabelle", () => {
    expect(vorgang({ tabelle: "notizen", aktion: "geloescht", betrifft_id: KAI, aenderung: { _aktion: "geloescht" } }))
      .toBe("Notiz für Kai Elternteil gelöscht");
    expect(vorgang({ tabelle: "einzuege", aktion: "gelesen", kennung: { bezeichnung: "Beiträge 2027" } })).toBe("Einzug „Beiträge 2027“ eingesehen");
    expect(vorgang({ tabelle: "neue_tabelle", aktion: "angelegt" })).toBe("Eintrag in neue_tabelle angelegt");
  });

  it("besondere Verben aus der Änderung", () => {
    const neu = (feld: string, wert: Json): Json => ({ [feld]: { alt: null, neu: wert } });
    expect(vorgang({ tabelle: "forderungen", aktion: "geaendert", kennung: { bezeichnung: "Gastgebühr", betrag_cent: 1000 }, aenderung: neu("storniert_am", "2026-12-01T10:00:00Z") }))
      .toBe("Forderung „Gastgebühr 10,00 €“ storniert");
    expect(vorgang({ tabelle: "belegungen", aktion: "geaendert", kennung: { sorte: "buchung", platz_id: "00000000-0000-4000-c000-000000000001", zeit: "[\"2026-12-10 17:00:00+00\",\"2026-12-10 18:00:00+00\")" }, aenderung: neu("storniert_am", "x") }))
      .toBe("Buchung Platz 1 am 10.12.2026, 18:00 storniert");
    expect(vorgang({ tabelle: "personen", aktion: "geaendert", kennung: { vorname: "Gerd", nachname: "Gesperrt" }, aenderung: { gesperrt_am: { alt: "x", neu: null } } }))
      .toBe("Person Gerd Gesperrt entsperrt");
    expect(vorgang({ tabelle: "mitgliedsantraege", aktion: "geaendert", aenderung: neu("spam_am", "x") })).toBe("Mitgliedsantrag als Spam markiert");
    expect(vorgang({ tabelle: "antragspersonen", aktion: "geaendert", kennung: { vorname: "Nora", nachname: "Neu" }, aenderung: neu("stand", "angenommen") }))
      .toBe("Mitgliedsantrag von Nora Neu angenommen");
    expect(vorgang({ tabelle: "antragspersonen", aktion: "geaendert", kennung: { vorname: "Nora", nachname: "Neu" }, aenderung: neu("stand", "abgelehnt") }))
      .toBe("Mitgliedsantrag von Nora Neu abgelehnt");
    expect(vorgang({ tabelle: "vertretungen", aktion: "geaendert", betrifft_id: KAI, kennung: { vertreter_id: EVA }, aenderung: neu("beendet_am", "x") }))
      .toBe("Vertretung durch Eva Elternteil für Kai Elternteil beendet");
    expect(vorgang({ tabelle: "rueckgaben", aktion: "geaendert", kennung: { folge: "melden" }, aenderung: neu("aufloesung", "bezahlt") }))
      .toBe("Rückgabe (Zur Klärung) aufgelöst: Anders bezahlt");
    expect(vorgang({ tabelle: "mandate", aktion: "geaendert", kennung: { referenz: "TCM-1" }, aenderung: neu("stand", "widerrufen") }))
      .toBe("Mandat TCM-1 auf „Widerrufen“ gesetzt");
    expect(vorgang({ tabelle: "einzuege", aktion: "geaendert", kennung: { bezeichnung: "X" }, aenderung: neu("stand", "abgebrochen") }))
      .toBe("Einzug „X“ auf „Abgebrochen“ gesetzt");
  });

  it("die eigene Zeile nennt niemanden doppelt", () => {
    expect(vorgang({ tabelle: "arbeitsstunden", aktion: "angelegt", betrifft_id: VERA, kennung: { tag: "2026-11-02", stunden: 2 } }))
      .toBe("2 Stunden Arbeitsdienst vom 02.11.2026 angelegt");
    expect(vorgang({ tabelle: "arbeitsstunden", aktion: "angelegt", betrifft_id: KAI, kennung: { tag: "2026-11-02", stunden: 1 } }))
      .toBe("1 Stunde Arbeitsdienst vom 02.11.2026 für Kai Elternteil angelegt");
  });
});

describe("protokollHandelnde", () => {
  it("die handelnde Person ist das Subjekt; für wen, sagt betrifft_id im Vorgang", () => {
    // Eva bucht für Kai: gehandelt_von ist Eva, gehandelt_als ihr Konto, betrifft_id Kai.
    const e = { gehandelt_von: EVA, gehandelt_als: "00000000-0000-4000-b000-000000000007" };
    expect(protokollHandelnde(e, namen)).toBe("Eva Elternteil");
    expect(protokollSatz(eintrag({ ...e, tabelle: "belegungen", aktion: "angelegt", betrifft_id: KAI, kennung: { titel: "Training" } }), namen))
      .toBe("Eva Elternteil hat Buchung „Training“ für Kai Elternteil angelegt");
  });

  it("nennt nie zwei Namen, auch wenn das Konto einen anderen Namen hat", () => {
    expect(protokollHandelnde({ gehandelt_von: EVA, gehandelt_als: "00000000-0000-4000-b000-000000000008" }, namen)).toBe("Eva Elternteil");
  });

  it("ohne Person das Konto (Theke), ohne beides die App, unbekannte Namen allgemein", () => {
    expect(protokollHandelnde({ gehandelt_von: null, gehandelt_als: "theke" }, (id) => (id === "theke" ? "Theke Clubheim" : undefined)))
      .toBe("Theke Clubheim");
    expect(protokollHandelnde({ gehandelt_von: "x", gehandelt_als: "y" })).toBe("Eine Person");
    expect(protokollHandelnde({ gehandelt_von: null, gehandelt_als: "y" })).toBe("Ein Konto");
    expect(protokollHandelnde({ gehandelt_von: null, gehandelt_als: null })).toBe("Die App");
  });
});

describe("Felder der Änderung", () => {
  it("beschriftet häufige Felder, die übrigen mit ihrem Namen", () => {
    expect(protokollFeld("betrag_cent")).toBe("Betrag");
    expect(protokollFeld("storno_grund")).toBe("Grund der Stornierung");
    expect(protokollFeld("ebusy_id")).toBe("ebusy_id");
    expect(protokollFeld("constructor")).toBe("constructor");
  });

  it("zeigt Werte lesbar", () => {
    expect(protokollWert("betrag_cent", 1250)).toBe("12,50 €");
    expect(protokollWert("aktiv", true)).toBe("ja");
    expect(protokollWert("ende", null)).toBe("–");
    expect(protokollWert("beginn", "1995-04-01")).toBe("01.04.1995");
    expect(protokollWert("wert", ["getraenke", "plaetze_buchen"])).toBe("getraenke, plaetze_buchen");
    expect(protokollWert("wert", { a: 1 })).toBe("{\"a\":1}");
    expect(protokollWert("nummer", 5)).toBe("5");
  });

  it("listet die Änderung ohne _aktion, auch aus echten Einträgen", () => {
    expect(protokollAenderungen(echt(169).aenderung)).toEqual([
      { feld: "ende", bezeichnung: "Ende", alt: "–", neu: "31.12.2026" },
      { feld: "gekuendigt_am", bezeichnung: "Gekündigt am", alt: "–", neu: "09.12.2026, 19:45" },
      { feld: "kuendigung_grund", bezeichnung: "Grund der Kündigung", alt: "–", neu: "Umzug" },
    ]);
    expect(protokollAenderungen({ referenz: { alt: "TCM-1", neu: null }, _aktion: "geloescht" }))
      .toEqual([{ feld: "referenz", bezeichnung: "Mandatsreferenz", alt: "TCM-1", neu: "–" }]);
    expect(protokollAenderungen(null)).toEqual([]);
    expect(protokollAenderungen("x")).toEqual([]);
  });
});

describe("berlinTagesbeginn", () => {
  it("Sommer- und Winterzeit", () => {
    expect(berlinTagesbeginn("2026-07-01")).toBe("2026-07-01T00:00:00+02:00");
    expect(berlinTagesbeginn("2026-12-01")).toBe("2026-12-01T00:00:00+01:00");
    // Tage der Umstellung: Mitternacht liegt noch vor ihr
    expect(berlinTagesbeginn("2026-03-29")).toBe("2026-03-29T00:00:00+01:00");
    expect(berlinTagesbeginn("2026-10-25")).toBe("2026-10-25T00:00:00+02:00");
  });
});

describe("Ideen & Fehler", () => {
  const entfernt = (art: string) =>
    protokollSatz({
      tabelle: "rueckmeldungen", zeile_id: "00000000-0000-4000-f000-000000000001", betrifft_id: null,
      aktion: "geaendert", aenderung: { entfernt_am: { alt: null, neu: "2026-12-14T10:00:00+00:00" } }, ereignis: null,
      kennung: { art, titel: "Licht auf Platz 3" }, gehandelt_von: "v", gehandelt_als: null,
    }, (id) => (id === "v" ? "Vera Vorstand" : undefined));

  it("Entfernen einer Idee und eines Fehlers", () => {
    expect(entfernt("idee")).toBe("Vera Vorstand hat Idee „Licht auf Platz 3“ entfernt");
    expect(entfernt("fehler")).toBe("Vera Vorstand hat Fehler „Licht auf Platz 3“ entfernt");
    expect(protokollBereich("rueckmeldungen")).toBe("system");
  });
});
