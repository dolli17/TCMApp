import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  summeFuerStand,
  adminTodos, beitraegeVorschauLesen, forderungAkteLesen, forderungenUebersichtLesen, isoDateLabel, istOffenerAntrag,
  klaerungenLesen, memberCategory, ohneMandatLesen, personFinanzenLesen, type AdminTodoInput, type GeldAufgabenInput,
} from "./admin";
import { kasseTodos } from "./einzug";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten vom lokalen Stack, geholt
 * als vorstand@tcm.local (Seed, Passwort nur lokal):
 *
 *   forderungen_uebersicht.json  ohne Filter
 *   person_finanzen.json         Bernd Block (Mandat, geplante Lastschrift)
 *   forderung_akte.json          Bernds „Umlage Platzpflege“: eingezogen,
 *                                zurückgegeben, erneut im Entwurf
 *   ohne_mandat.json             Clara und Gerd
 *   klaerungen.json              leer: der Seed hat keine Rückgabe mit Folge
 *                                melden. Die Fälle mit Inhalt sind von Hand
 *                                nach public.klaerungen() in
 *                                20270101001500_geldlaeufe.sql gebildet.
 *   beitraege_vorschau.json      p_jahr 2027
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];
const BERND = "00000000-0000-4000-a000-000000000005";

describe("summeFuerStand (Teil 21, S4)", () => {
  const zeilen = [
    { stand: "offen", anzahl: 3, summe_cent: 4200, ohne_mandat: 3, zahler: 1 },
    { stand: "bezahlt", anzahl: 1, summe_cent: 400, ohne_mandat: 0, zahler: 1 },
  ];
  it("liefert die Zeile des Stands", () => {
    expect(summeFuerStand(zeilen, "offen").summe_cent).toBe(4200);
  });
  it("ohne Zeile: Nullen", () => {
    expect(summeFuerStand(zeilen, "erlassen")).toEqual({ stand: "erlassen", anzahl: 0, summe_cent: 0, ohne_mandat: 0, zahler: 0 });
    expect(summeFuerStand([], "offen").anzahl).toBe(0);
  });
});

describe("isoDateLabel", () => {
  it("schreibt das Datum deutsch, ohne Zeitzone", () => {
    expect(isoDateLabel("2026-10-12")).toBe("12.10.2026");
    expect(isoDateLabel("2026-01-01T00:30:00+01:00")).toBe("01.01.2026");
  });
});

describe("Leser der Finanzen", () => {
  it("forderungen_uebersicht: Zeile wie im Konto, dazu Zahler und Mandat", () => {
    const liste = forderungenUebersichtLesen(beispiel("forderungen_uebersicht"));
    expect(liste.length).toBeGreaterThan(3);
    const umlage = liste.find((f) => f.id === "52f57706-6c03-4803-a9bb-bde291b32ae4")!;
    expect(umlage).toMatchObject({
      person: "Bernd Block", zahler: "Bernd Block", zahler_id: BERND, hat_mandat: true, stand: "angekuendigt", betrag_cent: 2500,
    });
    expect(liste.some((f) => f.zahlt === "Eva Elternteil" && f.zahler === "Eva Elternteil")).toBe(true);
    for (const k of kaputt) expect(forderungenUebersichtLesen(k)).toEqual([]);
    expect(forderungenUebersichtLesen([{ hat_mandat: "ja" }])[0]).toMatchObject({ hat_mandat: false, zahler: "", stand: "" });
  });

  it("person_finanzen", () => {
    const p = personFinanzenLesen(beispiel("person_finanzen"));
    expect(p.bankverbindungen).toEqual([{
      id: "44620635-e438-48eb-9e9b-eb4650ba0ad0", iban_ende: "0005", inhaber: "Bernd Block", bank_name: null, aktiv: true,
      angelegt_am: "2026-12-09T18:45:25.94564+00:00",
    }]);
    expect(p.mandate[0]).toMatchObject({ referenz: "TCM-2026-00005", stand: "aktiv", online: false, zuletzt_genutzt_am: "2026-11-18" });
    expect(p.zahler).toBeNull();
    expect(p.lastschriften).toEqual([{
      id: "494b4e5b-28f2-40f0-9af3-3f2a98a7fa68", einzug_id: "462e6ffd-bb24-4521-b9ed-13c71ceff1cc", einzugstag: "2026-12-23",
      betrag_cent: 2850, stand: "geplant", mandatsreferenz: "TCM-2026-00005",
    }]);
    for (const k of kaputt) {
      expect(personFinanzenLesen(k)).toEqual({
        bankverbindungen: [], mandate: [], zahler: null, zahlt_fuer: [], braucht_mandat: false, lastschriften: [],
      });
    }
    expect(personFinanzenLesen({ zahler: { id: "z", name: "Eva" } }).zahler).toEqual({ id: "z", name: "Eva" });
  });

  it("forderung_akte: Verlauf in zeitlicher Folge", () => {
    const a = forderungAkteLesen(beispiel("forderung_akte"));
    expect(a).toMatchObject({ bezeichnung: "Umlage Platzpflege", stand: "angekuendigt", storniert_am: null });
    expect(a.verlauf.map((v) => [v.art, v.stand ?? v.quelle ?? v.folge])).toEqual([
      ["angelegt", null],
      ["lastschrift", "zurueckgegeben"],
      ["lastschrift", "geplant"],
      ["zahlung", "lastschrift"],
      ["rueckgabe", "erneut"],
      ["zahlung", "rueckgabe"],
    ]);
    const gegen = a.verlauf[5]!;
    expect([gegen.betrag_cent, gegen.weg, gegen.gilt]).toEqual([-2500, "lastschrift", null]);
    expect(a.verlauf[1]!.gilt).toBe(false);
    expect(a.verlauf[4]!.bankgebuehr_cent).toBe(350);
    for (const k of kaputt) expect(forderungAkteLesen(k).verlauf).toEqual([]);
  });

  it("ohne_mandat", () => {
    expect(ohneMandatLesen(beispiel("ohne_mandat")).map((z) => [z.name, z.summe_cent, z.mandat, z.kind_ohne_zahler])).toEqual([
      ["Clara Cross", 8400, "keins", false],
      ["Gerd Gesperrt", 12500, "keins", false],
    ]);
    for (const k of kaputt) expect(ohneMandatLesen(k)).toEqual([]);
    expect(ohneMandatLesen([{ mandat: null }])[0]!.mandat).toBe("keins");
    expect(ohneMandatLesen([{ mandat: "gesperrt" }])[0]!.mandat).toBe("gesperrt");
  });

  it("klaerungen: echte leere Antwort und ein Fall von Hand", () => {
    expect(klaerungenLesen(beispiel("klaerungen"))).toEqual([]);
    expect(klaerungenLesen([{
      id: "r1", lastschrift_id: "l1", zahler_id: BERND, zahler: "Bernd Block", betrag_cent: 2850, datum: "2026-12-28", grund: null,
    }])).toEqual([{
      id: "r1", lastschrift_id: "l1", zahler_id: BERND, zahler: "Bernd Block", betrag_cent: 2850, datum: "2026-12-28", grund: null,
    }]);
    for (const k of kaputt) expect(klaerungenLesen(k)).toEqual([]);
  });

  it("beitraege_vorschau", () => {
    const v = beitraegeVorschauLesen(beispiel("beitraege_vorschau"));
    expect(v).toMatchObject({ jahr: 2027, stichtag: "2027-01-01", forderungen: { anzahl: 10, summe_cent: 162000 }, uebersprungen: 0 });
    expect(v.ohne_mandat.map((z) => z.name)).toEqual(["Clara Cross", "Gerd Gesperrt", "Nora Neu"]);
    expect(beitraegeVorschauLesen({ wechsel: [{ name: "Kai", alte_art: "Jugend", neue_art: "Erwachsener", grund: "alter" }] }).wechsel[0])
      .toMatchObject({ name: "Kai", grund: "alter" });
    for (const k of kaputt) expect(beitraegeVorschauLesen(k).forderungen).toEqual({ anzahl: 0, summe_cent: 0 });
  });
});

const leer: GeldAufgabenInput = {
  heute: "2026-12-09", einzuege: [], klaerungen: [], ohne_mandat: [], einzug_automatisch: true,
  naechster_einzugstag: "2026-12-28", einzug_vorschau: [], pfand_hinweise: [],
};

describe("Aufgaben des Geldwegs (kasseTodos)", () => {
  it("nichts bei leeren Eingaben", () => {
    expect(kasseTodos(leer)).toEqual([]);
    expect(adminTodos({ ...leer, antraege: [] })).toEqual([]);
  });

  it("Bankdatei erzeugen: Einzug im Entwurf", () => {
    const t = kasseTodos({ ...leer, einzuege: [{ id: "e1", bezeichnung: "Einzug 23.12.2026", stand: "entwurf", einzugstag: "2026-12-23" }] });
    expect(t).toEqual([{
      key: "einzug-e1", marke: { text: "Einzug", ton: "gelb" },
      title: "Einzug 23.12.2026 · Bankdatei erzeugen",
      text: "Abbuchung am 23.12.2026. Die Bankdatei kannst du schon jetzt erzeugen und einreichen.",
      action: "Bankdatei erzeugen", href: "/admin/finanzen/einzuege/e1", urgent: true,
    }]);
  });

  it("Im Onlinebanking einreichen: Datei erzeugt", () => {
    const [t] = kasseTodos({ ...leer, einzuege: [{ id: "e2", bezeichnung: "Beiträge", stand: "datei_erzeugt", einzugstag: "2027-01-15" }] });
    expect(t).toMatchObject({
      title: "Beiträge · im Onlinebanking einreichen",
      text: "Die Bankdatei liegt bereit. Abbuchung am 15.01.2027. Nach dem Hochladen hier vermerken.",
      action: "Zum Einzug", urgent: true,
    });
  });

  it("eingereichte, abgeschlossene und abgebrochene Einzüge sind keine Aufgabe, auch nicht nach acht Wochen", () => {
    const einzuege = ["eingereicht", "abgeschlossen", "abgebrochen"].map((stand, i) => ({
      id: `e${i}`, bezeichnung: "X", stand, einzugstag: "2026-09-01",
    }));
    expect(kasseTodos({ ...leer, heute: "2027-03-01", einzuege })).toEqual([]);
  });

  it("die echte Übersicht: nur der Entwurf", () => {
    const einzuege = beispiel("einzuege_uebersicht") as GeldAufgabenInput["einzuege"];
    expect(kasseTodos({ ...leer, einzuege }).map((t) => t.key)).toEqual(["einzug-462e6ffd-bb24-4521-b9ed-13c71ceff1cc"]);
  });

  it("Rückgabe klären", () => {
    const eins = kasseTodos({ ...leer, klaerungen: [{ id: "r1", zahler: "Bernd Block", betrag_cent: 2850 }] });
    expect(eins).toEqual([{
      key: "klaerungen", marke: { text: "Rückläufer", ton: "rot" },
      title: "1 Rückgabe klären",
      text: "Die Lastschrift von Bernd Block kam zurück · 28,50 €. Danach erneut einziehen, als bezahlt vermerken oder stornieren.",
      action: "Rückgaben klären", href: "/admin/finanzen?abschnitt=forderungen&stand=zur_klaerung", urgent: true,
    }]);
    const drei = kasseTodos({
      ...leer,
      klaerungen: [
        { id: "a", zahler: "A B", betrag_cent: 100 }, { id: "b", zahler: "C D", betrag_cent: 100 }, { id: "c", zahler: "E F", betrag_cent: 100 },
      ],
    });
    expect(drei[0]!.title).toBe("3 Rückgaben klären");
    expect(drei[0]!.text).toBe("Lastschriften von A B, C D und 1 weiteren kamen zurück · 3,00 €. Danach erneut einziehen, als bezahlt vermerken oder stornieren.");
  });

  it("Ohne Mandat, mit echter Antwort und mit Kind ohne Zahler", () => {
    const ohne_mandat = ohneMandatLesen(beispiel("ohne_mandat"));
    expect(kasseTodos({ ...leer, ohne_mandat })).toEqual([{
      key: "ohne-mandat", marke: { text: "Mandat", ton: "grau" },
      title: "2 Zahler ohne Mandat",
      text: "Clara Cross und Gerd Gesperrt · 209,00 €. Die Forderungen warten, bis ein Mandat da ist.",
      action: "Forderungen ansehen", href: "/admin/finanzen?abschnitt=forderungen", urgent: false,
    }]);
    const kind = kasseTodos({ ...leer, ohne_mandat: [{ zahler_id: "k", name: "Kai Elternteil", summe_cent: 9000, kind_ohne_zahler: true }] });
    expect(kind[0]!.title).toBe("1 Zahler ohne Mandat");
    expect(kind[0]!.text).toMatch(/ Darunter ein Kind ohne Zahler\.$/);
  });

  it("Einzug vorbereiten: nur, wenn der automatische Einzug aus ist und es etwas einzuziehen gibt", () => {
    const einzug_vorschau = [
      { zahler_id: "a", summe_cent: 2850, grund: null },
      { zahler_id: "b", summe_cent: 6000, grund: "" },
      { zahler_id: "c", summe_cent: 8400, grund: "Kein gültiges Mandat hinterlegt." },
    ];
    expect(kasseTodos({ ...leer, einzug_vorschau })).toEqual([]);
    expect(kasseTodos({ ...leer, einzug_automatisch: false, einzug_vorschau: [einzug_vorschau[2]!] })).toEqual([]);
    expect(kasseTodos({ ...leer, einzug_automatisch: false, naechster_einzugstag: null, einzug_vorschau })).toEqual([]);
    expect(kasseTodos({ ...leer, einzug_automatisch: false, einzug_vorschau })).toEqual([{
      key: "einzug-vorbereiten", marke: { text: "Einzug", ton: "blau" },
      title: "Einzug vorbereiten",
      text: "2 Zahler mit zusammen 88,50 € können zum 28.12.2026 eingezogen werden. Der automatische Einzug ist aus.",
      action: "Einzug vorbereiten", href: "/admin/finanzen/einzuege/neu", urgent: false,
    }]);
  });

  it("Pfand: zurückzahlen und zurückfordern", () => {
    const t = kasseTodos({
      ...leer,
      pfand_hinweise: [
        { mitgliedschaft_id: "m1", name: "Vera Vorstand", art: "zurueckzahlen", betrag_cent: 5000 },
        { mitgliedschaft_id: "m2", name: "Otto Ausgetreten", art: "zurueckfordern", betrag_cent: 0 },
      ],
    });
    expect(t).toEqual([{
      key: "pfand", marke: { text: "Pfand", ton: "grau" },
      title: "2 Hinweise zum Schlüsselpfand",
      text: "Vera Vorstand: Pfand zurückzahlen (50,00 €). Otto Ausgetreten: Schlüssel zurückfordern. Danach den Hinweis abhaken.",
      action: "Hinweise ansehen", href: "/admin/mitglieder", urgent: false,
    }]);
    expect(kasseTodos({ ...leer, pfand_hinweise: [{ mitgliedschaft_id: "m1", name: "Vera Vorstand", art: "zurueckzahlen", betrag_cent: 5000 }] })[0]!.title)
      .toBe("1 Hinweis zum Schlüsselpfand");
  });

  it("Reihenfolge: laufende Einzüge, Klärungen, ohne Mandat, Einzug vorbereiten, Pfand", () => {
    const t = kasseTodos({
      ...leer,
      einzug_automatisch: false,
      pfand_hinweise: [{ mitgliedschaft_id: "m1", name: "V", art: "zurueckzahlen", betrag_cent: 5000 }],
      einzug_vorschau: [{ zahler_id: "a", summe_cent: 100, grund: null }],
      ohne_mandat: [{ zahler_id: "c", name: "C", summe_cent: 100, kind_ohne_zahler: false }],
      klaerungen: [{ id: "r", zahler: "B", betrag_cent: 100 }],
      einzuege: [
        { id: "e1", bezeichnung: "A", stand: "datei_erzeugt", einzugstag: "2026-12-23" },
        { id: "e2", bezeichnung: "B", stand: "entwurf", einzugstag: "2027-01-15" },
      ],
    });
    expect(t.map((x) => x.key)).toEqual(["einzug-e1", "einzug-e2", "klaerungen", "ohne-mandat", "einzug-vorbereiten", "pfand"]);
    expect(t.every((x) => x.href.startsWith("/admin/"))).toBe(true);
  });

  it("nichts mehr zu Getränkemonaten, Einzugsgruppen, Abschluss oder angekündigten Forderungen ohne Einzug", () => {
    const t = kasseTodos({
      ...leer,
      einzuege: [{ id: "e", bezeichnung: "X", stand: "eingereicht", einzugstag: "2026-01-01" }],
    });
    expect(t).toEqual([]);
  });
});

describe("istOffenerAntrag", () => {
  it("nur unentschieden und kein Spam", () => {
    expect(istOffenerAntrag({ stand: "neu", spam: false })).toBe(true);
    expect(istOffenerAntrag({ stand: "neu", spam: true })).toBe(false);
    expect(istOffenerAntrag({ stand: "angenommen", spam: false })).toBe(false);
    expect(istOffenerAntrag({ stand: "abgelehnt", spam: false })).toBe(false);
  });
});

describe("adminTodos", () => {
  const admin = (e: Partial<AdminTodoInput>) => adminTodos({ ...leer, antraege: [], ...e });

  it("Mitgliedsanträge zuerst, mit dem Alter des ältesten", () => {
    const t = admin({
      antraege: [
        { eingegangen_am: "2026-12-03T10:00:00+00:00", stand: "neu", spam: false },
        { eingegangen_am: "2026-12-08T22:30:00+00:00", stand: "neu", spam: false },
        { eingegangen_am: "2026-11-01T10:00:00+00:00", stand: "angenommen", spam: false },
        { eingegangen_am: "2026-10-01T10:00:00+00:00", stand: "neu", spam: true },
      ],
      klaerungen: [{ id: "r", zahler: "Bernd Block", betrag_cent: 2850 }],
    });
    expect(t.map((x) => x.key)).toEqual(["antraege", "klaerungen"]);
    expect(t[0]).toEqual({
      key: "antraege", title: "2 Mitgliedsanträge", text: "Ältester seit 6 Tagen offen", action: "Anträge prüfen",
      href: "/admin/mitglieder/antraege", urgent: true,
    });
    expect(t[1]).not.toHaveProperty("marke");
  });

  it("ein Antrag von heute (Berliner Tag)", () => {
    const [t] = admin({ antraege: [{ eingegangen_am: "2026-12-08T23:30:00+00:00", stand: "neu", spam: false }] });
    expect([t!.title, t!.text]).toEqual(["1 Mitgliedsantrag", "Der älteste ist von heute."]);
    expect(admin({ antraege: [{ eingegangen_am: "2026-12-08", stand: "neu", spam: false }] })[0]!.text).toBe("Ältester seit 1 Tag offen");
  });

  it("dieselben Aufgaben des Geldwegs wie in der Kasse, ohne Marke", () => {
    const input: GeldAufgabenInput = {
      ...leer,
      einzuege: [{ id: "e1", bezeichnung: "Einzug", stand: "entwurf", einzugstag: "2026-12-23" }],
      ohne_mandat: [{ zahler_id: "c", name: "Clara Cross", summe_cent: 8400, kind_ohne_zahler: false }],
    };
    const kasse = kasseTodos(input).map(({ marke: _marke, ...rest }) => rest);
    expect(adminTodos({ ...input, antraege: [] })).toEqual(kasse);
  });
});

describe("memberCategory", () => {
  it("ordnet die Beitragsarten aus Teil 3 nach Code und Name ein", () => {
    const art = (code: string, name: string) => memberCategory([{ code, name }]);
    expect(art("erwachsener", "Erwachsener")).toBe("aktiv");
    expect(art("erwachsener_passiv", "Erwachsener Passiv")).toBe("passiv");
    expect(art("jugend", "Kinder und Jugendliche")).toBe("jugend");
    expect(art("student", "Student")).toBe("aktiv");
    expect(art("paare", "Erwachsener Paare")).toBe("aktiv");
    expect(art("schnuppern", "Erwachsener-Schnuppern")).toBe("aktiv");
    // Beitragsfreie Arten landen bei aktiv (Frage an Lucas im PR).
    expect(art("beitragsbefreit", "Beitragsbefreit")).toBe("aktiv");
    expect(art("ehrenmitglied", "Ehrenmitglied")).toBe("aktiv");
    expect(art("trainer", "Trainer")).toBe("aktiv");
    expect(memberCategory([])).toBeNull();
  });

  it("bei mehreren Beitragsarten gewinnt passiv vor Jugend vor aktiv", () => {
    expect(memberCategory([{ code: "erwachsener", name: "Erwachsener" }, { code: "erwachsener_passiv", name: "Erwachsener Passiv" }])).toBe("passiv");
    expect(memberCategory([{ code: "jugend", name: "Kinder und Jugendliche" }, { code: "erwachsener", name: "Erwachsener" }])).toBe("jugend");
  });
});
