import { describe, expect, it } from "vitest";
import { adminTodos, getraenkemonatHref, isoDateLabel, memberCategory } from "./admin";

const HEUTE = "2026-09-28";

describe("isoDateLabel", () => {
  it("schreibt das Datum deutsch, ohne Zeitzone", () => {
    expect(isoDateLabel("2026-10-12")).toBe("12.10.2026");
    expect(isoDateLabel("2026-01-01T00:30:00+01:00")).toBe("01.01.2026");
  });
});

describe("adminTodos", () => {
  const notice = { count: 144, totalCents: 36500, dueDate: "2026-10-12", groups: ["Gastgebühren", "Jahresbeiträge 2026"] };
  const leer = {
    today: HEUTE, openApplications: 0, notice: null, batchStatus: null, batchHref: "/admin/finanzen?abschnitt=einzuege",
    returnedCharges: 0, openDrinkMonths: [{ year: 2026, month: 9 }],
  };

  it("ohne offene Punkte ist die Liste leer", () => {
    expect(adminTodos({ ...leer, today: "2026-09-10" })).toEqual([]);
  });

  it("mit Details stehen Namen, Alter, Einzug und Entnahmen im Text (Board VwEingang)", () => {
    const t = adminTodos({
      ...leer, today: "2026-12-04", openApplications: 3, returnedCharges: 2, batchStatus: "draft", batchHref: "/x",
      openDrinkMonths: [{ year: 2026, month: 11 }, { year: 2026, month: 12 }],
      details: {
        returnedNames: ["Tim Wagner", "Eva Schulz"], returnedTotalCents: 17990, oldestApplicationDays: 6,
        batch: { collectionDate: "2026-12-15", count: 219, totalCents: 1834000 },
        drinkMonths: [{ year: 2026, month: 11, entries: 61, members: 24, totalCents: 41240 }],
      },
    });
    const text = Object.fromEntries(t.map((x) => [x.key, x]));
    expect(text.antraege!.text).toBe("Ältester seit 6 Tagen offen");
    expect(text.ruecklaeufer!.text).toBe("Lastschriften von Tim Wagner und Eva Schulz kamen zurück · 179,90\u00a0€");
    expect(text["getraenke-2026-11"]!.text).toBe("61 Entnahmen von 24 Mitgliedern · 412,40\u00a0€");
    expect(text["lauf-datei"]!.title).toBe("Einzug am 15. Dezember prüfen");
    expect(text["lauf-datei"]!.text).toBe("Abbuchung am 15.12. · 219 Lastschriften · 18.340,00\u00a0€");
  });

  it("ab drei Namen werden die Rückläufer zusammengefasst", () => {
    const t = adminTodos({ ...leer, today: "2026-09-10", returnedCharges: 4, details: { returnedNames: ["A B", "C D", "E F", "G H"] } });
    expect(t[0]!.text).toBe("Lastschriften von A B, C D und 2 weiteren kamen zurück");
  });

  it("Antraege und Ruecklaeufer sind zu handeln, mit Zahl im Titel", () => {
    const t = adminTodos({ ...leer, today: "2026-09-10", openApplications: 2, returnedCharges: 1 });
    expect(t.map((x) => x.title)).toEqual(["2 Mitgliedsanträge", "1 Rückläufer offen"]);
    expect(t.every((x) => x.urgent)).toBe(true);
    expect(t[0]!.href).toBe("/admin/mitglieder/antraege");
  });

  it("angekuendigt ohne Lauf: sofort einziehen, auch waehrend die Frist laeuft", () => {
    const t = adminTodos({ ...leer, today: "2026-09-10", notice });
    expect(t).toHaveLength(1);
    expect(t[0]!).toMatchObject({ title: "144 angekündigte Forderungen ohne Einzug", urgent: true, href: "/admin/finanzen/einzuege/neu" });
    expect(t[0]!.text).toContain("12.10.2026");
    expect(t[0]!.text).toContain("Gastgebühren, Jahresbeiträge 2026");
    expect(t[0]!.text).toContain("365,00");
  });

  it("nach Ablauf der Frist bleibt der Punkt stehen, bis eingezogen ist", () => {
    expect(adminTodos({ ...leer, today: "2026-10-20", notice, openDrinkMonths: [] }))
      .toHaveLength(1);
  });

  it("ein offener Lauf fuehrt zu seinem naechsten Schritt", () => {
    const entwurf = adminTodos({ ...leer, today: "2026-09-10", notice, batchStatus: "draft", batchHref: "/admin/finanzen/einzuege/x" });
    expect(entwurf.map((x) => x.title)).toEqual(["Einzug: Bankdatei erzeugen"]);
    expect(entwurf[0]!.href).toBe("/admin/finanzen/einzuege/x");
    expect(adminTodos({ ...leer, today: "2026-09-10", batchStatus: "generated" }).map((x) => x.title))
      .toEqual(["Bankdatei einreichen"]);
    expect(adminTodos({ ...leer, today: "2026-09-10", batchStatus: "submitted" })).toEqual([]);
  });

  it("alle Ziele liegen unter den Finanzen, keins mehr unter der Kasse (TCM-67)", () => {
    const t = adminTodos({
      ...leer, today: "2026-10-10", returnedCharges: 1, notice,
      openDrinkMonths: [{ year: 2026, month: 9 }],
    });
    expect(t.map((x) => x.href)).toEqual([
      "/admin/finanzen?abschnitt=forderungen&stand=returned",
      "/admin/finanzen?abschnitt=uebersicht&monat=2026-09",
      "/admin/finanzen/einzuege/neu",
    ]);
    const laufend = adminTodos({ ...leer, today: "2026-09-28" });
    expect(laufend[0]!.href).toBe("/admin/finanzen?abschnitt=uebersicht");
  });

  it("der Getränkemonat steht in der Übersicht der Finanzen", () => {
    expect(getraenkemonatHref({ year: 2026, month: 3 })).toBe("/admin/finanzen?abschnitt=uebersicht&monat=2026-03");
  });

  it("der laufende Getraenkemonat erscheint erst kurz vor dem Ende", () => {
    expect(adminTodos({ ...leer, today: "2026-09-27" })).toEqual([]);
    const t = adminTodos({ ...leer, today: "2026-09-28" });
    expect(t[0]!).toMatchObject({ title: "Getränkemonat September", urgent: false });
    expect(t[0]!.text).toContain("30.09.");
  });

  it("ein vergangener offener Monat ist zu handeln und steht vor den Hinweisen", () => {
    const t = adminTodos({
      ...leer, today: "2026-09-29", notice,
      openDrinkMonths: [{ year: 2026, month: 9 }, { year: 2026, month: 8 }],
    });
    expect(t.map((x) => x.title)).toEqual([
      "Getränkemonat August abrechnen", "144 angekündigte Forderungen ohne Einzug", "Getränkemonat September",
    ]);
  });

  it("Monatsende im Februar und Jahreswechsel", () => {
    expect(adminTodos({ ...leer, today: "2027-02-27", openDrinkMonths: [{ year: 2027, month: 2 }] })[0]!.text)
      .toContain("28.02.");
    expect(adminTodos({ ...leer, today: "2027-01-05", openDrinkMonths: [{ year: 2026, month: 12 }] })[0]!.title)
      .toBe("Getränkemonat Dezember abrechnen");
  });

  it("ein vergangener Monat heißt „<Monat> abrechnen“, ein Schritt statt schließen und abrechnen", () => {
    const [t] = adminTodos({ ...leer, today: "2026-10-05", openDrinkMonths: [{ year: 2026, month: 9 }] });
    expect(t).toMatchObject({
      key: "getraenke-2026-9", title: "Getränkemonat September abrechnen", action: "September abrechnen", urgent: true,
      href: "/admin/finanzen?abschnitt=uebersicht&monat=2026-09",
    });
    expect(t!.text).not.toContain("schließen");
  });

  it("ein geschlossener, nicht abgerechneter Monat steht auch auf der Liste (TCM-66)", () => {
    const t = adminTodos({
      ...leer, today: "2026-10-05",
      openDrinkMonths: [{ year: 2026, month: 10 }, { year: 2026, month: 9 }],
      closedDrinkMonths: [{ year: 2026, month: 8 }],
    });
    expect(t.map((x) => x.title)).toEqual(["Getränkemonat August abrechnen", "Getränkemonat September abrechnen"]);
    expect(t[0]).toMatchObject({ action: "August abrechnen", urgent: true, href: "/admin/finanzen?abschnitt=uebersicht&monat=2026-08" });
  });
});

describe("memberCategory", () => {
  it("ordnet nach Code und Name ein", () => {
    expect(memberCategory([{ code: "erwachsener", name: "Erwachsener" }])).toBe("aktiv");
    expect(memberCategory([{ code: "erwachsener_passiv", name: "Erwachsener Passiv" }])).toBe("passiv");
    expect(memberCategory([{ code: "jugend", name: "Kinder und Jugendliche" }])).toBe("jugend");
    expect(memberCategory([{ code: "x1", name: "Kinder" }])).toBe("jugend");
    expect(memberCategory([])).toBeNull();
  });

  it("bei mehreren Beitragsarten gewinnt passiv vor Jugend vor aktiv", () => {
    const pfand = { code: "pfand", name: "Schluesselpfand" };
    expect(memberCategory([pfand, { code: "erwachsener_passiv", name: "Erwachsener Passiv" }])).toBe("passiv");
    expect(memberCategory([{ code: "jugend", name: "Jugend" }, pfand])).toBe("jugend");
    expect(memberCategory([pfand])).toBe("aktiv");
  });
});
