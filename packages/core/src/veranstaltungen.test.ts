import { describe, expect, it } from "vitest";
import { Constants } from "./database.types";
import { funktion } from "./geld-testhilfe";
import { formatCents } from "./money";
import {
  berlinLokalZuIso, centsZuPreisText, csvFeld, EVENT_FORMULAR_FEHLER, EVENT_KIND_LABEL, EVENT_KIND_TON, EVENT_KINDS,
  eventFormularPruefen, eventGebuehrCents, eventPlaetzeText, eventReiter, eventSchritte, eventStatusMarke,
  eventTagKurz, eventTodos, eventZeitText, isoZuBerlinLokal, REGISTRATION_STATUS_LABEL, teilnehmerCsv,
  type EventFormular, type EventInfo, type EventZahlen, type TeilnehmerZeile,
} from "./veranstaltungen";

const fest: EventInfo = {
  art: "fest",
  stand: "veroeffentlicht",
  beginn: "2026-11-06T18:00:00.000Z", // 19 Uhr in Berlin
  ende: "2026-11-06T22:30:00.000Z",
  mit_anmeldung: true,
  anmeldeschluss: "2026-10-30T22:59:00.000Z",
  plaetze: 80,
  gebuehr_cent: 1800,
  stunden: null,
};

const null_zahlen: EventZahlen = {
  anmeldungen: 0, personen: 0, begleitpersonen: 0, warteliste: 0, abgemeldet: 0, bestaetigt: 0,
  forderungen: 0, forderungen_cent: 0, offen: 0, offen_cent: 0, gebuehren_am: null, angekuendigt_am: null,
  erinnert_am: null,
};

const vorher = new Date("2026-10-20T10:00:00Z");
const nachSchluss = new Date("2026-11-02T10:00:00Z");
const danach = new Date("2026-11-08T10:00:00Z");

describe("Werte", () => {
  it("jeder Wert der Enums hat eine Bezeichnung, keiner zu viel", () => {
    expect([...EVENT_KINDS]).toEqual([...Constants.public.Enums.veranstaltungsart]);
    expect(Object.keys(EVENT_KIND_LABEL)).toEqual([...Constants.public.Enums.veranstaltungsart]);
    expect(Object.keys(EVENT_KIND_TON)).toEqual([...Constants.public.Enums.veranstaltungsart]);
    expect(Object.keys(REGISTRATION_STATUS_LABEL)).toEqual([...Constants.public.Enums.anmeldestand]);
    expect(EVENT_KIND_LABEL.arbeitseinsatz).toBe("Arbeitseinsatz");
  });
});

describe("Gebuehr", () => {
  it("gilt pro Person, Begleitpersonen eingerechnet", () => {
    expect(eventGebuehrCents(1800, 2)).toBe(5400);
    expect(eventGebuehrCents(1800, 0)).toBe(1800);
    expect(eventGebuehrCents(null, 3)).toBe(0);
  });
});

describe("Reiter und Marke", () => {
  it("ordnet nach Stand und Datum", () => {
    expect(eventReiter({ ...fest, stand: "entwurf" }, danach)).toBe("entwuerfe");
    expect(eventReiter(fest, vorher)).toBe("kommend");
    expect(eventReiter(fest, danach)).toBe("vergangen");
    expect(eventReiter({ ...fest, stand: "abgesagt" }, vorher)).toBe("kommend");
  });

  it("zeigt den Stand der Anmeldung", () => {
    expect(eventStatusMarke(fest, vorher).text).toBe("Anmeldung offen");
    expect(eventStatusMarke(fest, nachSchluss).text).toBe("Anmeldung geschlossen");
    expect(eventStatusMarke(fest, danach).text).toBe("Abgeschlossen");
    expect(eventStatusMarke({ ...fest, stand: "abgesagt" }, vorher).text).toBe("Abgesagt");
    expect(eventStatusMarke({ ...fest, mit_anmeldung: false, anmeldeschluss: null }, vorher).text)
      .toBe("Veröffentlicht");
  });

  it("nimmt ohne Anmeldeschluss den Beginn, wie private.veranstaltung_schluss", () => {
    const ohne = { ...fest, anmeldeschluss: null };
    expect(eventStatusMarke(ohne, nachSchluss).text).toBe("Anmeldung offen");
    expect(eventStatusMarke(ohne, new Date("2026-11-06T18:30:00Z")).text).toBe("Läuft");
    expect(funktion("private.veranstaltung_schluss")).toContain("coalesce(v.anmeldeschluss, v.beginn)");
  });
});

describe("Texte", () => {
  it("schreibt Zeit und Plaetze deutsch", () => {
    expect(eventZeitText(fest.beginn, fest.ende)).toBe("Fr 06.11.2026 · 19–23:30 Uhr");
    expect(eventZeitText(fest.beginn, null)).toBe("Fr 06.11.2026 · 19 Uhr");
    expect(eventTagKurz(fest.beginn)).toBe("06.11.");
    expect(eventPlaetzeText(62, 80)).toBe("62 von 80");
    expect(eventPlaetzeText(1, null)).toBe("1 Person");
  });
});

describe("Staende", () => {
  const e = { ...fest, angelegt_am: "2026-10-01T10:00:00Z", veroeffentlicht_am: "2026-10-02T10:00:00Z" };
  const einsatz = {
    ...e, art: "arbeitseinsatz" as const, gebuehr_cent: null, stunden: 3, mit_anmeldung: true,
    anmeldeschluss: null,
  };

  it("mit Gebuehr: kein Schritt von Hand, die Gebuehr wird nach dem Schluss faellig", () => {
    const s = eventSchritte(e, null_zahlen, vorher);
    expect(s.map((x) => [x.key, x.name, x.state])).toEqual([
      ["angelegt", "Angelegt", "erledigt"],
      ["veroeffentlicht", "Veröffentlicht", "erledigt"],
      ["schluss", "Anmeldeschluss", "aktuell"],
      ["gebuehren", "Gebühren fällig", "offen"],
      ["einziehen", "Einziehen", "offen"],
    ]);
    expect(s[3]!.info).toBe("nach dem Anmeldeschluss am 30.10., von selbst");
  });

  it("nach dem Schluss, vor dem Lauf: Gebuehren aktuell", () => {
    const s = eventSchritte(e, null_zahlen, nachSchluss);
    expect(s.map((x) => x.state)).toEqual(["erledigt", "erledigt", "erledigt", "aktuell", "offen"]);
  });

  it("nach dem Lauf: offene Gebuehren, dann fertig, wenn keine mehr offen ist", () => {
    const lauf = { ...null_zahlen, gebuehren_am: "2026-10-30T23:00:00Z", forderungen: 3, offen: 2 };
    const s = eventSchritte(e, lauf, nachSchluss);
    expect(s.slice(3).map((x) => [x.state, x.info])).toEqual([
      ["erledigt", "am 31.10., 3 Forderungen"],
      ["aktuell", "2 offen, mit dem nächsten Einzug"],
    ]);
    expect(eventSchritte(e, { ...lauf, offen: 0 }, nachSchluss).at(-1)).toMatchObject({
      state: "erledigt", info: "keine Gebühr mehr offen",
    });
  });

  it("ohne Anmeldung: der Termin statt des Schlusses", () => {
    const s = eventSchritte({ ...e, mit_anmeldung: false, anmeldeschluss: null, gebuehr_cent: null }, null_zahlen, vorher);
    expect(s.map((x) => [x.key, x.info, x.state])).toEqual([
      ["angelegt", "am 01.10.", "erledigt"],
      ["veroeffentlicht", "am 02.10.", "erledigt"],
      ["termin", "06.11.", "aktuell"],
    ]);
  });

  it("Arbeitseinsatz: Stunden je Person bestaetigen", () => {
    expect(eventSchritte(einsatz, { ...null_zahlen, anmeldungen: 4 }, vorher).at(-1)).toMatchObject({
      key: "stunden", name: "Stunden bestätigen", info: "ab 06.11.", state: "offen",
    });
    expect(eventSchritte(einsatz, { ...null_zahlen, anmeldungen: 4, bestaetigt: 1 }, danach).at(-1)).toMatchObject({
      info: "1 von 4 bestätigt", state: "aktuell",
    });
    expect(eventSchritte(einsatz, { ...null_zahlen, anmeldungen: 4, bestaetigt: 4 }, danach).at(-1)).toMatchObject({
      info: "4 bestätigt", state: "erledigt",
    });
    expect(eventSchritte(einsatz, null_zahlen, vorher).at(-1)).toMatchObject({ state: "offen" });
    expect(eventSchritte(einsatz, null_zahlen, danach).at(-1)).toMatchObject({
      info: "keine Anmeldungen", state: "erledigt",
    });
  });

  it("Entwurf und Absage", () => {
    const entwurf = eventSchritte({ ...e, stand: "entwurf", veroeffentlicht_am: null }, null_zahlen, vorher);
    expect(entwurf[1]).toMatchObject({ info: "noch Entwurf", state: "aktuell" });
    const abgesagt = eventSchritte({ ...e, stand: "abgesagt" }, null_zahlen, vorher);
    expect(abgesagt.filter((x) => x.state === "aktuell")).toEqual([]);
  });
});

describe("Zu tun", () => {
  const zeile = (z: Partial<EventInfo & EventZahlen & { id: string; titel: string }>) =>
    ({ ...fest, ...null_zahlen, id: "x", titel: "Fest", ...z });

  it("offene Gebuehren nach dem Lauf, Stunden beim begonnenen Arbeitseinsatz", () => {
    const todos = eventTodos([
      zeile({ id: "a", titel: "Oktoberfest", gebuehren_am: "2026-10-31T00:00:00Z", offen: 38, offen_cent: 71400 }),
      zeile({ id: "b", titel: "Clubhaus streichen", art: "arbeitseinsatz", gebuehr_cent: null, stunden: 4, anmeldungen: 11, bestaetigt: 3 }),
      zeile({ id: "c", titel: "Entwurf", stand: "entwurf", gebuehren_am: "2026-10-31T00:00:00Z", offen: 1 }),
      zeile({ id: "d", titel: "Vor dem Lauf", offen: 5 }),
    ], danach);
    expect(todos.map((t) => [t.key, t.title, t.text, t.marke])).toEqual([
      ["einziehen-a", "Oktoberfest · einziehen",
        `38 Gebühren über ${formatCents(71400)} offen · gehen mit dem nächsten Einzug`, "Noch nicht eingezogen"],
      ["stunden-b", "Clubhaus streichen · Stunden bestätigen", "8 Anmeldungen ohne bestätigte Stunden · je 4 Std.",
        "Stunden offen"],
    ]);
  });

  it("Arbeitseinsatz vor dem Beginn oder alles bestaetigt: nichts", () => {
    const einsatz = zeile({ art: "arbeitseinsatz", gebuehr_cent: null, stunden: null, anmeldungen: 1 });
    expect(eventTodos([einsatz], vorher)).toEqual([]);
    expect(eventTodos([{ ...einsatz, bestaetigt: 1 }], danach)).toEqual([]);
    expect(eventTodos([einsatz], danach)[0]!.text).toBe("1 Anmeldung ohne bestätigte Stunden");
  });

  it("Absage mit Gebuehren, die bezahlt oder im Einzug sind: erstatten", () => {
    const abgesagt = zeile({ id: "z", titel: "Sommerfest", stand: "abgesagt", forderungen: 2 });
    expect(eventTodos([abgesagt], vorher)).toEqual([{
      key: "erstatten-z", eventId: "z", title: "Sommerfest · Gebühren erstatten",
      text: "Abgesagt · 2 Gebühren bleiben stehen · bezahlte von Hand erstatten", marke: "Abgesagt",
    }]);
    expect(eventTodos([abgesagt], danach)).toEqual([]);
    expect(eventTodos([{ ...abgesagt, forderungen: 0 }], vorher)).toEqual([]);
  });
});

describe("Formular", () => {
  const leer: EventFormular = {
    kind: "fest", title: "Saisonabschlussfest", description: "", location: "Clubhaus",
    start: "2026-11-06T19:00", ende: "2026-11-06T23:30", anmeldung: true,
    schluss: "2026-10-30T23:59", plaetze: "80", begleitung: true, gebuehr: true, preis: "18,00 €", stunden: "",
  };
  const fehler = (f: Partial<EventFormular>, o?: Parameters<typeof eventFormularPruefen>[1]) => {
    const r = eventFormularPruefen({ ...leer, ...f }, o);
    return r.ok ? null : r.fehler;
  };

  it("rechnet Berliner Zeit in UTC", () => {
    expect(berlinLokalZuIso("2026-11-06T19:00")).toBe("2026-11-06T18:00:00.000Z");
    expect(berlinLokalZuIso("2026-07-01T19:00")).toBe("2026-07-01T17:00:00.000Z");
    expect(isoZuBerlinLokal("2026-11-06T18:00:00.000Z")).toBe("2026-11-06T19:00");
  });

  it("uebersetzt ein gueltiges Formular in die Argumente von veranstaltung_speichern", () => {
    const r = eventFormularPruefen(leer, { id: "v1", veroeffentlichen: true });
    expect(r).toEqual({
      ok: true,
      daten: {
        p_id: "v1", p_art: "fest", p_titel: "Saisonabschlussfest", p_beschreibung: null, p_ort: "Clubhaus",
        p_beginn: "2026-11-06T18:00:00.000Z", p_ende: "2026-11-06T22:30:00.000Z", p_mit_anmeldung: true,
        p_anmeldeschluss: "2026-10-30T22:59:00.000Z", p_plaetze: 80, p_begleitpersonen_erlaubt: true,
        p_gebuehr_cent: 1800, p_stunden: null, p_veroeffentlichen: true,
      },
    });
    const neu = eventFormularPruefen(leer);
    expect(neu.ok && [neu.daten.p_id, neu.daten.p_veroeffentlichen]).toEqual([null, false]);
  });

  it("die Argumente sind die von veranstaltung_speichern", () => {
    const r = eventFormularPruefen(leer);
    const sql = funktion("public.veranstaltung_speichern")!;
    const args = [...sql.slice(0, sql.indexOf("returns")).matchAll(/\b(p_\w+)\s/g)].map((m) => m[1]);
    expect(r.ok && Object.keys(r.daten)).toEqual(args);
  });

  it("weist Unstimmiges ab, mit den Saetzen der Datenbank", () => {
    expect(fehler({ title: " " })).toBe(EVENT_FORMULAR_FEHLER.titel);
    expect(fehler({ start: "" })).toBe(EVENT_FORMULAR_FEHLER.beginn);
    expect(fehler({ ende: "2026-11-06T18:00" })).toBe(EVENT_FORMULAR_FEHLER.endeVorBeginn);
    expect(fehler({ schluss: "2026-11-07T10:00" })).toBe(EVENT_FORMULAR_FEHLER.schlussNachBeginn);
    expect(fehler({ title: "x".repeat(201) })).toBe(EVENT_FORMULAR_FEHLER.zuLang);
    expect(fehler({ location: "x".repeat(201) })).toBe(EVENT_FORMULAR_FEHLER.zuLang);
    expect(fehler({ description: "x".repeat(4001) })).toBe(EVENT_FORMULAR_FEHLER.zuLang);
    expect(fehler({ plaetze: "0" })).not.toBeNull();
    expect(fehler({ preis: "abc" })).not.toBeNull();
    // Die Sätze zu den Stunden stehen seit Teil 21 in private.stunden_pruefen.
    const sql = funktion("public.veranstaltung_speichern")! + funktion("private.stunden_pruefen")!;
    for (const satz of Object.values(EVENT_FORMULAR_FEHLER)) expect(sql).toContain(`'${satz}'`);
  });

  it("ein Arbeitseinsatz hat weder Gebuehr noch Begleitpersonen", () => {
    const einsatz = { kind: "arbeitseinsatz" as const, gebuehr: false, begleitung: false, preis: "" };
    expect(fehler({ ...einsatz, gebuehr: true, preis: "5" })).toBe(EVENT_FORMULAR_FEHLER.arbeitseinsatz);
    expect(fehler({ ...einsatz, begleitung: true })).toBe(EVENT_FORMULAR_FEHLER.arbeitseinsatz);
    const r = eventFormularPruefen({ ...leer, ...einsatz, stunden: "3" });
    expect(r.ok && [r.daten.p_stunden, r.daten.p_gebuehr_cent, r.daten.p_begleitpersonen_erlaubt]).toEqual([3, null, false]);
    expect(fehler({ ...einsatz, stunden: "25" })).toBe(EVENT_FORMULAR_FEHLER.stunden);
  });

  it("nur ganze Stunden von 1 bis 24, wie veranstaltung_speichern (Teil 21, S5)", () => {
    const einsatz = { kind: "arbeitseinsatz" as const, gebuehr: false, begleitung: false, preis: "" };
    expect(fehler({ ...einsatz, stunden: "0,25" })).toBe(EVENT_FORMULAR_FEHLER.ganzeStunden);
    expect(fehler({ ...einsatz, stunden: "2,5" })).toBe(EVENT_FORMULAR_FEHLER.ganzeStunden);
    expect(fehler({ ...einsatz, stunden: "0" })).toBe(EVENT_FORMULAR_FEHLER.ganzeStunden);
    expect(fehler({ ...einsatz, stunden: "1" })).toBeNull();
    expect(fehler({ ...einsatz, stunden: "24" })).toBeNull();
    expect(funktion("public.veranstaltung_speichern")).toContain("private.stunden_pruefen(p_stunden)");
    expect(funktion("private.stunden_pruefen")).toContain(EVENT_FORMULAR_FEHLER.ganzeStunden);
    expect(funktion("private.stunden_pruefen")).toContain(EVENT_FORMULAR_FEHLER.stunden);
  });

  it("die Art laesst sich mit Anmeldungen nicht mehr aendern", () => {
    expect(fehler({ kind: "termin" }, { bisher: { art: "fest", hat_anmeldungen: true } })).toBe(EVENT_FORMULAR_FEHLER.artFest);
    expect(fehler({ kind: "termin" }, { bisher: { art: "fest", hat_anmeldungen: false } })).toBeNull();
    expect(fehler({}, { bisher: { art: "fest", hat_anmeldungen: true } })).toBeNull();
    // Die Datenbank sperrt bei jeder Anmeldung, auch wartend oder abgemeldet.
    expect(funktion("public.veranstaltung_speichern")).toContain(
      "if p_art <> v_alt.art and exists (select 1 from public.anmeldungen a where a.veranstaltung_id = p_id) then",
    );
  });

  it("nimmt Gebuehr und Plaetze nur mit Anmeldung, Stunden nur beim Arbeitseinsatz", () => {
    const ohne = eventFormularPruefen({ ...leer, anmeldung: false, stunden: "3" });
    expect(ohne.ok && ohne.daten).toMatchObject({
      p_gebuehr_cent: null, p_plaetze: null, p_begleitpersonen_erlaubt: false, p_stunden: null, p_anmeldeschluss: null,
    });
    expect(centsZuPreisText(1850)).toBe("18,50");
  });
});

describe("Export", () => {
  const zeile = (z: Partial<TeilnehmerZeile>): TeilnehmerZeile => ({
    anmeldung_id: "a1", person_id: "p1", name: "Bauer, Nadine", begleitpersonen: 2, bemerkung: "1× vegetarisch; bitte",
    stand: "angemeldet", angemeldet_am: "2026-10-02T10:00:00Z", wartend_seit: null, abgemeldet_am: null, stunden: null,
    bestaetigt_am: "2026-11-07T10:00:00Z", forderung_id: "f1", forderung_cent: 5400, forderung_stand: "offen", ...z,
  });

  it("schreibt CSV fuer Excel", () => {
    const csv = teilnehmerCsv([zeile({})]);
    expect(csv.startsWith("﻿Mitglied;Personen")).toBe(true);
    expect(csv).toContain('Bauer, Nadine;3;2;angemeldet;"1× vegetarisch; bitte";02.10.2026;;ja;54,00');
  });

  it("entschaerft Werte, die Excel als Formel liest", () => {
    expect(csvFeld("=HYPERLINK(\"http://boese.example\")")).toBe(`"'=HYPERLINK(""http://boese.example"")"`);
    expect(csvFeld("+49 170")).toBe("'+49 170");
    expect(csvFeld("-1+1")).toBe("'-1+1");
    expect(csvFeld("@SUM(A1)")).toBe("'@SUM(A1)");
    expect(csvFeld("\t=1")).toBe("'\t=1");
    expect(csvFeld("\r=1")).toBe(`"'\r=1"`);
    expect(csvFeld("Bauer, Nadine")).toBe("Bauer, Nadine");
    expect(csvFeld("a=b")).toBe("a=b");
    expect(csvFeld("")).toBe("");
  });

  it("entschaerft Bemerkung und Name auch in der ganzen Liste", () => {
    const csv = teilnehmerCsv([zeile({
      name: "=1+1", begleitpersonen: 0, bemerkung: "@cmd", bestaetigt_am: null, forderung_cent: null,
    })]);
    expect(csv).toContain("'=1+1;1;0;angemeldet;'@cmd;02.10.2026;;;");
  });

  it("Warteliste und Abmeldung", () => {
    const csv = teilnehmerCsv([
      zeile({ stand: "wartend", wartend_seit: "2026-10-03T10:00:00Z", bestaetigt_am: null, forderung_cent: null, bemerkung: null }),
      zeile({ stand: "abgemeldet", abgemeldet_am: "2026-10-05T10:00:00Z", bestaetigt_am: null, forderung_cent: null, bemerkung: null }),
    ]);
    expect(csv).toContain("Bauer, Nadine;3;2;Warteliste;;02.10.2026;;;");
    expect(csv).toContain("Bauer, Nadine;3;2;abgemeldet;;02.10.2026;05.10.2026;;");
  });
});
