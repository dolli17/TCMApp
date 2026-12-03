import { describe, expect, it } from "vitest";
import {
  einzugGruppeSchluessel, einzugGruppeTitel, einzugStand, einzugTitel, einzugUmfang, isoPlusTage, kasseTodos,
  zeitraumText, type EinzugStandInput,
} from "./einzug";

const HEUTE = "2026-10-17";
const stand = (e: Partial<EinzugStandInput> = {}) =>
  einzugStand({ status: "draft", collectionDate: "2026-11-03", itemCount: 45, returned: 0, today: HEUTE, ...e });

describe("Datum und Zeitraum", () => {
  it("rechnet Tage ohne Zeitzone, auch ueber den Jahreswechsel", () => {
    expect(isoPlusTage("2026-12-20", 14)).toBe("2027-01-03");
    expect(isoPlusTage("2026-11-03", 56)).toBe("2026-12-29");
  });

  it("schreibt Monate aus und laesst Jahre stehen", () => {
    expect(zeitraumText("2026-09")).toBe("September 2026");
    expect(zeitraumText("2027")).toBe("2027");
    expect(zeitraumText(null)).toBeNull();
  });
});

describe("einzugGruppeTitel", () => {
  it("nennt Art und Zeitraum so, wie man sie spricht", () => {
    expect(einzugGruppeTitel({ kind: "fee", period_label: "2027", ruecklaeufer: false })).toBe("Jahresbeiträge 2027");
    expect(einzugGruppeTitel({ kind: "drinks", period_label: "2026-09", ruecklaeufer: false })).toBe("Getränke September 2026");
    expect(einzugGruppeTitel({ kind: "guest", period_label: null, ruecklaeufer: false })).toBe("Gastgebühren");
    expect(einzugGruppeTitel({ kind: "fee", period_label: "2026", ruecklaeufer: true })).toBe("Rückläufer · Beitrag 2026");
  });

  it("ein Einzug aus einer Gruppe heisst wie sie, sonst nach dem Tag", () => {
    const g = { kind: "drinks" as const, period_label: "2026-09", ruecklaeufer: false };
    expect(einzugTitel([g], "2026-11-03")).toBe("Getränke September 2026");
    expect(einzugTitel([g, { ...g, kind: "guest", period_label: null }], "2026-11-03")).toBe("Einzug 03.11.2026");
  });

  it("der Schluessel unterscheidet Rückläufer und fehlenden Zeitraum", () => {
    expect(einzugGruppeSchluessel({ kind: "fee", period_label: null, ruecklaeufer: true })).toBe("fee||r");
  });
});

describe("einzugStand", () => {
  const knoepfe = (s: ReturnType<typeof stand>) =>
    [s.naechster?.haupt?.label ?? null, s.naechster?.neben?.label ?? null];

  it("angekuendigt: die Datei ist sofort dran, ohne auf die Frist zu warten", () => {
    const s = stand();
    expect(s.label).toBe("Angekündigt");
    expect(s.ton).toBe("gelb");
    expect(s.schritte.map((x) => x.state)).toEqual(["erledigt", "aktuell", "offen", "offen"]);
    expect(s.schritte.map((x) => x.info)).toEqual([
      "Abbuchung 03.11.2026", "jetzt möglich", "nach dem Hochladen vermerken", "ab 30.12.2026",
    ]);
    expect(s.naechster!.titel).toBe("Bankdatei erzeugen und im Onlinebanking einreichen");
    expect(s.naechster!.text).toContain("03.11.2026");
    expect(knoepfe(s)).toEqual(["Bankdatei erzeugen", null]);
    expect(s.naechster!.haupt!.key).toBe("datei_erzeugen");
  });

  it("Bankdatei erzeugt: herunterladen ist der Hauptknopf, eingereicht vermerken der leise", () => {
    const s = stand({ status: "generated" });
    expect(s.label).toBe("Bankdatei erzeugt");
    expect(s.schritte.map((x) => x.state)).toEqual(["erledigt", "erledigt", "aktuell", "offen"]);
    expect(s.schritte[1]!.info).toBe("liegt bereit");
    expect(s.naechster!.titel).toBe("Im Onlinebanking einreichen");
    expect(knoepfe(s)).toEqual(["Bankdatei herunterladen", "Als eingereicht vermerken"]);
    expect([s.naechster!.haupt!.key, s.naechster!.neben!.key]).toEqual(["datei_herunterladen", "eingereicht"]);
  });

  it("eingereicht, Frist läuft: kein Hauptknopf, nur Rückläufer erfassen", () => {
    const s = stand({ status: "submitted" });
    expect(s.label).toBe("Eingereicht");
    expect(s.ton).toBe("blau");
    expect(s.ruecklaeuferBis).toBe("2026-12-29");
    expect(s.abschliessbarAb).toBe("2026-12-30");
    expect(s.schritte.map((x) => x.state)).toEqual(["erledigt", "erledigt", "erledigt", "aktuell"]);
    expect(s.schritte[2]!.info).toBe("bei der Bank");
    expect(s.schritte[3]!.info).toBe("ab 30.12.2026");
    expect(s.naechster!.text).toBe("Rückläufer bis 29.12.2026 möglich. Kommt eine zurück, hier erfassen.");
    expect(knoepfe(s)).toEqual([null, "Rückläufer erfassen"]);
    // Am letzten Tag der Frist kann noch etwas zurückkommen
    expect(knoepfe(stand({ status: "submitted", today: "2026-12-29" }))).toEqual([null, "Rückläufer erfassen"]);
  });

  it("eingereicht, Frist vorbei: Abschließen", () => {
    const s = stand({ status: "submitted", today: "2026-12-30" });
    expect(s.naechster!.titel).toBe("Einzug abschließen");
    expect(knoepfe(s)).toEqual(["Abschließen", null]);
    expect(s.naechster!.haupt!.key).toBe("abschliessen");
  });

  it("abgeschlossen: alles erledigt und kein Kasten", () => {
    const fertig = stand({ status: "completed", returned: 2 });
    expect(fertig.label).toBe("Abgeschlossen");
    expect(fertig.ton).toBe("gruen");
    expect(fertig.naechster).toBeNull();
    expect(fertig.schritte.every((x) => x.state === "erledigt")).toBe(true);
    expect(fertig.schritte[3]!.info).toBe("2 Rückläufer");
    expect(stand({ status: "completed" }).schritte[3]!.info).toBe("keine Rückläufer");
  });

  it("ein leerer Entwurf ist nichts Angekuendigtes und laesst sich loeschen", () => {
    const s = stand({ itemCount: 0 });
    expect(s.label).toBe("Leer");
    expect(s.ton).toBe("grau");
    expect(s.schritte[0]!.state).toBe("aktuell");
    expect(knoepfe(s)).toEqual(["Leeren Einzug löschen", null]);
  });
});

describe("einzugUmfang", () => {
  it("nennt Anzahl und Summe, in Einzahl und Mehrzahl", () => {
    expect(einzugUmfang(44, 110280)).toMatch(/^44 Lastschriften · 1\.102,80\s€$/);
    expect(einzugUmfang(1, 940)).toMatch(/^1 Lastschrift · 9,40\s€$/);
  });
});

describe("kasseTodos", () => {
  const leer = { today: HEUTE, gruppen: [], einzuege: [], getraenkemonate: [] };

  it("ohne offene Punkte ist die Liste leer", () => {
    expect(kasseTodos(leer)).toEqual([]);
  });

  it("laufende Einzuege zuerst, dann Rückläufer, dann was noch einzuziehen ist, dann Getraenke", () => {
    const t = kasseTodos({
      ...leer,
      einzuege: [{ id: "e1", title: "Getränke September 2026", status: "draft", item_count: 45, collection_date: "2026-11-03" }],
      gruppen: [
        { kind: "fee", period_label: "2027", ruecklaeufer: false, anzahl: 214, mitglieder: 198, summe_cents: 3842000 },
        { kind: "fee", period_label: "2026", ruecklaeufer: true, anzahl: 3, mitglieder: 3, summe_cents: 18600 },
      ],
      getraenkemonate: [{ year: 2026, month: 10, status: "open" }, { year: 2026, month: 9, status: "open" }],
    });
    expect(t.map((x) => x.title)).toEqual([
      "Getränke September 2026 · Bankdatei erzeugen",
      "Rückläufer · Beitrag 2026 · 3 Lastschriften zurückgebucht",
      "Jahresbeiträge 2027 · noch nicht eingezogen",
      "Getränke September abrechnen",
    ]);
    expect(t[0]!).toMatchObject({ urgent: true, href: "/admin/finanzen/einzuege/e1" });
    expect(t[2]!.href).toBe("/admin/finanzen/einzuege/neu?gruppe=fee%7C2027%7C");
    expect(t[3]!.href).toBe("/admin/finanzen?abschnitt=uebersicht&monat=2026-09");
    expect(t.every((x) => x.href.startsWith("/admin/finanzen"))).toBe(true);
  });

  it("Getränkemonate: offen und vorbei oder geschlossen heißt beides „<Monat> abrechnen“ (TCM-66)", () => {
    const t = kasseTodos({
      ...leer, today: "2026-10-05",
      getraenkemonate: [
        { year: 2026, month: 10, status: "open" },
        { year: 2026, month: 9, status: "open" },
        { year: 2026, month: 8, status: "closed" },
      ],
    });
    expect(t.map((x) => [x.title, x.action])).toEqual([
      ["Getränke August abrechnen", "August abrechnen"],
      ["Getränke September abrechnen", "September abrechnen"],
    ]);
    expect(t.map((x) => x.href)).toEqual([
      "/admin/finanzen?abschnitt=uebersicht&monat=2026-08",
      "/admin/finanzen?abschnitt=uebersicht&monat=2026-09",
    ]);
    expect(t.some((x) => /schließen/.test(x.title + x.text + x.action))).toBe(false);
  });

  it("ein eingereichter Einzug meldet sich erst nach acht Wochen", () => {
    const e = { id: "e2", title: "Beiträge", status: "submitted" as const, item_count: 5, collection_date: "2026-09-01" };
    expect(kasseTodos({ ...leer, einzuege: [e] })).toEqual([]);
    expect(kasseTodos({ ...leer, today: "2026-11-01", einzuege: [e] }).map((x) => x.title)).toEqual(["Beiträge · abschließen"]);
  });
});
