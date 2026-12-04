import { describe, expect, it } from "vitest";
import { abzurechnen, bereitZumEinzug, imEinzugKarte, type AbzurechnenInput } from "./geldweg";
import { formatCents } from "./money";

const HEUTE = "2026-12-03";

const leer: AbzurechnenInput = { today: HEUTE, getraenkemonate: [], beitraege: null, arbeitsdienst: null };
const monat = (month: number, status: "open" | "closed" | "charged", year = 2026) =>
  ({ year, month, status, mitglieder: 47, summe_cents: 128450 });
const beitraege = (laufMonat: number, laufTag: number, positionen = [
  { amount_cents: 12000, already_charged: false },
  { amount_cents: 6000, already_charged: false },
  { amount_cents: 0, already_charged: false },
]) => ({ jahr: 2026, laufMonat, laufTag, positionen });

describe("abzurechnen: Getränkemonat", () => {
  it("nimmt einen vergangenen offenen Monat", () => {
    const [q] = abzurechnen({ ...leer, getraenkemonate: [monat(11, "open")] });
    expect(q).toMatchObject({
      key: "getraenke-2026-11", art: "drinks", titel: "Getränke November 2026",
      knopf: "November abrechnen", jahr: 2026, monat: 11, mitglieder: 47, summeCents: 128450,
    });
    expect(q!.umfang).toBe(`47 Mitglieder · ${formatCents(128450)}`);
  });

  it("nimmt einen geschlossenen Monat, aber keinen abgerechneten", () => {
    const quellen = abzurechnen({ ...leer, getraenkemonate: [monat(10, "charged"), monat(9, "closed")] });
    expect(quellen.map((q) => q.key)).toEqual(["getraenke-2026-09"]);
  });

  it("lässt den laufenden Monat stehen, auch über den Jahreswechsel", () => {
    expect(abzurechnen({ ...leer, getraenkemonate: [monat(12, "open")] })).toEqual([]);
    const januar = abzurechnen({ ...leer, today: "2027-01-02", getraenkemonate: [monat(12, "open")] });
    expect(januar.map((q) => q.knopf)).toEqual(["Dezember abrechnen"]);
  });

  it("sortiert die Monate von alt nach neu und sagt, wenn nichts entnommen wurde", () => {
    const quellen = abzurechnen({
      ...leer,
      getraenkemonate: [monat(10, "open"), { ...monat(8, "closed"), mitglieder: 0, summe_cents: 0 }],
    });
    expect(quellen.map((q) => q.key)).toEqual(["getraenke-2026-08", "getraenke-2026-10"]);
    expect(quellen[0]!.umfang).toBe("keine Entnahmen");
  });
});

describe("abzurechnen: Jahresbeiträge", () => {
  it("steht ab dem Stichtag da, mit allen Positionen, die einen Betrag haben", () => {
    const [q] = abzurechnen({ ...leer, beitraege: beitraege(1, 15) });
    expect(q).toMatchObject({
      key: "beitraege-2026", art: "fee", titel: "Jahresbeiträge 2026",
      mitglieder: 2, summeCents: 18000, knopf: "2 Beiträge abrechnen", jahr: 2026,
    });
    expect(q!.umfang).toBe(`2 Mitglieder · ${formatCents(18000)}`);
  });

  it("steht vor dem Stichtag nicht da", () => {
    expect(abzurechnen({ ...leer, beitraege: beitraege(12, 4) })).toEqual([]);
    expect(abzurechnen({ ...leer, beitraege: beitraege(12, 3) })).toHaveLength(1);
  });

  it("verschwindet, wenn der Beitragslauf ausgeführt ist", () => {
    const gelaufen = beitraege(1, 15, [
      { amount_cents: 12000, already_charged: true },
      { amount_cents: 0, already_charged: false },
    ]);
    expect(abzurechnen({ ...leer, beitraege: gelaufen })).toEqual([]);
  });

  it("nennt nach dem Lauf nur den Rest, etwa ein später zugeordnetes Mitglied", () => {
    const rest = beitraege(1, 15, [
      { amount_cents: 12000, already_charged: true },
      { amount_cents: 9000, already_charged: false },
    ]);
    const [q] = abzurechnen({ ...leer, beitraege: rest });
    expect(q).toMatchObject({ mitglieder: 1, summeCents: 9000, knopf: "1 Beitrag abrechnen" });
  });
});

describe("abzurechnen: Arbeitsdienst", () => {
  it("nimmt das Vorjahr, solange es nicht abgerechnet ist", () => {
    const [q] = abzurechnen({
      ...leer,
      arbeitsdienst: {
        jahr: 2025,
        positionen: [
          { amount_cents: 4000, schon_abgerechnet: false },
          { amount_cents: 0, schon_abgerechnet: false },
        ],
      },
    });
    expect(q).toMatchObject({
      key: "arbeitsdienst-2025", art: "work_duty", titel: "Arbeitsdienst 2025",
      mitglieder: 1, summeCents: 4000, knopf: "Arbeitsdienst 2025 abrechnen", jahr: 2025,
    });
    expect(q!.umfang).toBe(`1 Mitglied · ${formatCents(4000)}`);
  });

  it("verschwindet, wenn das Vorjahr abgerechnet ist", () => {
    const abgerechnet = {
      jahr: 2025,
      positionen: [{ amount_cents: 4000, schon_abgerechnet: true }, { amount_cents: 0, schon_abgerechnet: true }],
    };
    expect(abzurechnen({ ...leer, arbeitsdienst: abgerechnet })).toEqual([]);
    expect(abzurechnen({ ...leer, arbeitsdienst: { jahr: 2025, positionen: [] } })).toEqual([]);
  });

  it("friert auch ein Jahr ohne fehlende Stunden ein", () => {
    const [q] = abzurechnen({
      ...leer,
      arbeitsdienst: { jahr: 2025, positionen: [{ amount_cents: 0, schon_abgerechnet: false }] },
    });
    expect(q).toMatchObject({ mitglieder: 0, summeCents: 0, umfang: "keine fehlenden Stunden" });
  });
});

describe("abzurechnen: Reihenfolge", () => {
  it("Getränke, dann Beiträge, dann Arbeitsdienst", () => {
    const quellen = abzurechnen({
      today: HEUTE,
      getraenkemonate: [monat(11, "open")],
      beitraege: beitraege(1, 15),
      arbeitsdienst: { jahr: 2025, positionen: [{ amount_cents: 4000, schon_abgerechnet: false }] },
    });
    expect(quellen.map((q) => q.art)).toEqual(["drinks", "fee", "work_duty"]);
  });
});

describe("bereitZumEinzug", () => {
  it("stellt Rückläufer vor alles andere und wählt die Gruppe im Link vor", () => {
    const karten = bereitZumEinzug([
      { kind: "drinks", period_label: "2026-10", ruecklaeufer: false, anzahl: 6, summe_cents: 6000 },
      { kind: "guest", period_label: null, ruecklaeufer: false, anzahl: 0, summe_cents: 0 },
      { kind: "fee", period_label: "2026", ruecklaeufer: true, anzahl: 1, summe_cents: 12000 },
      { kind: "misc", period_label: null, ruecklaeufer: false, anzahl: 2, summe_cents: 500 },
    ]);
    expect(karten.map((k) => k.titel)).toEqual(["Rückläufer · Beitrag 2026", "Getränke Oktober 2026", "Sonstiges"]);
    expect(karten[1]!.umfang).toBe(`6 Forderungen · ${formatCents(6000)}`);
    expect(karten[0]!.umfang).toBe(`1 Forderung · ${formatCents(12000)}`);
    expect(karten[1]!.href).toBe(`/admin/finanzen/einzuege/neu?gruppe=${encodeURIComponent("drinks|2026-10|")}`);
    expect(karten[0]!.ruecklaeufer).toBe(true);
  });
});

describe("imEinzugKarte", () => {
  const karte = (status: "draft" | "generated" | "submitted", item_count = 12) =>
    imEinzugKarte({ status, collection_date: "2026-12-20", item_count, zurueck: 0, today: HEUTE });

  it("nennt den erreichten Stand und den nächsten Schritt", () => {
    expect(karte("draft")).toMatchObject({ erreicht: 1, standText: "Stand 1 von 4 · Angekündigt" });
    expect(karte("generated")).toMatchObject({
      erreicht: 2,
      standText: "Stand 2 von 4 · Bankdatei erzeugt",
      naechsterText: "Als Nächstes: Im Onlinebanking einreichen",
    });
    expect(karte("submitted").standText).toBe("Stand 3 von 4 · Eingereicht");
  });

  it("zeigt einen leeren Einzug ohne Zählung", () => {
    expect(karte("draft", 0)).toMatchObject({ erreicht: 0, standText: "Leer" });
  });
});
