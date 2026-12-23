import { describe, expect, it } from "vitest";
import {
  eventAbmeldbar, eventAbmeldenKnopf, eventAenderbar, eventAnmeldbar, eventAnmeldenKnopf, eventBelegungAnteil,
  eventBelegungText, eventDemnaechst, eventFrei, eventGebuehrHinweis, eventKartenZeile, eventKartenZeit,
  eventLangeZeit, eventMeineGebuehrText, eventMeineMarke, eventMonatsGruppen, eventNurWarteliste, eventPersonenText, eventWartelisteText,
  type MitgliedEvent,
} from "./veranstaltungen-mitglieder";
import { funktion } from "./geld-testhilfe";
import { formatCents } from "./money";

const fest: MitgliedEvent = {
  id: "fest",
  art: "fest",
  titel: "Saisonabschlussfest",
  beschreibung: null,
  ort: "Clubhaus",
  stand: "veroeffentlicht",
  beginn: "2026-11-06T18:00:00.000Z", // Fr 19 Uhr in Berlin
  ende: "2026-11-06T22:30:00.000Z",
  mit_anmeldung: true,
  anmeldeschluss: "2026-10-30T22:59:00.000Z",
  plaetze: 80,
  begleitpersonen_erlaubt: true,
  gebuehr_cent: 1800,
  stunden: null,
  personen: 62,
  warteliste: 0,
  mein_stand: null,
  meine_begleitpersonen: null,
  meine_bemerkung: null,
  meine_stunden: null,
  meine_gebuehr_cent: null,
  meine_forderung_id: null,
  meine_forderung_stand: null,
};

const dienst: MitgliedEvent = {
  ...fest,
  id: "dienst",
  art: "arbeitseinsatz",
  titel: "Frühjahrsputz",
  ort: "Anlage",
  beginn: "2026-11-14T08:00:00.000Z", // Sa 9 Uhr
  ende: "2026-11-14T12:00:00.000Z",
  plaetze: 25,
  gebuehr_cent: null,
  stunden: 3,
  personen: 14,
};

const vorher = new Date("2026-10-20T10:00:00Z");
const nachSchluss = new Date("2026-11-02T10:00:00Z");
const danach = new Date("2026-11-08T10:00:00Z");
const euro = (c: number) => formatCents(c);

describe("Liste nach Monat", () => {
  const dezember: MitgliedEvent = { ...fest, id: "dez", beginn: "2026-12-11T18:00:00.000Z", ende: null };
  const oktober: MitgliedEvent = { ...fest, id: "okt", beginn: "2026-10-10T16:00:00.000Z", ende: null };

  it("gruppiert Kommendes der Reihe nach", () => {
    const g = eventMonatsGruppen([dezember, dienst, fest, oktober], vorher);
    expect(g.map((x) => x.titel)).toEqual(["November 2026", "Dezember 2026"]);
    expect(g[0]!.events.map((e) => e.id)).toEqual(["fest", "dienst"]);
  });

  it("zeigt Vergangenes neueste zuerst", () => {
    const g = eventMonatsGruppen([oktober, fest, dienst], danach, true);
    expect(g.map((x) => x.titel)).toEqual(["November 2026", "Oktober 2026"]);
    expect(g[0]!.events.map((e) => e.id)).toEqual(["fest"]);
  });

  it("die Startseite nimmt die naechsten zwei, ohne Abgesagtes", () => {
    const abgesagt: MitgliedEvent = { ...fest, id: "weg", stand: "abgesagt", beginn: "2026-10-25T10:00:00Z" };
    expect(eventDemnaechst([dezember, abgesagt, dienst, fest], vorher).map((e) => e.id)).toEqual(["fest", "dienst"]);
  });
});

describe("Kartentexte", () => {
  it("Zeit und Ort kurz", () => {
    expect(eventKartenZeit(fest)).toBe("Fr 19–23:30 Uhr · Clubhaus");
    expect(eventKartenZeit({ ...fest, ende: null, ort: null })).toBe("Fr 19 Uhr");
  });

  it("Preis und freie Plaetze", () => {
    expect(eventKartenZeile(fest, vorher)).toBe(`${euro(1800)} p. P. · noch 18 Plätze frei`);
    expect(eventKartenZeile({ ...fest, personen: 79 }, vorher)).toBe(`${euro(1800)} p. P. · noch 1 Platz frei`);
    expect(eventKartenZeile({ ...fest, personen: 80 }, vorher)).toBe(`${euro(1800)} p. P. · ausgebucht · Warteliste`);
  });

  it("eine eigene Zusage bekommt bei ausgebuchtem Fest keinen Hinweis auf eine neue Warteliste", () => {
    for (const mein_stand of ["angemeldet", "wartend"] as const) {
      const eigenes = { ...fest, mein_stand, personen: 80 };
      expect(eventKartenZeile(eigenes, vorher)).toBe(`${euro(1800)} p. P. · ausgebucht`);
      expect(eventMeineMarke(eigenes, vorher)?.text).toBe(mein_stand === "angemeldet" ? "Angemeldet" : "Warteliste");
    }
  });

  it("ohne Platzgrenze der Anmeldeschluss", () => {
    expect(eventKartenZeile({ ...fest, plaetze: null }, vorher))
      .toBe(`${euro(1800)} p. P. · Anmeldung bis 30.10.`);
    expect(eventKartenZeile({ ...fest, plaetze: null, anmeldeschluss: null }, vorher))
      .toBe(`${euro(1800)} p. P. · Anmeldung offen`);
  });

  it("Arbeitseinsatz mit Stunden, ohne Anmeldung, geschlossen, abgesagt", () => {
    expect(eventKartenZeile(dienst, vorher)).toBe("3 Std. Arbeitsdienst · 14 von 25 Plätzen");
    expect(eventKartenZeile({ ...fest, mit_anmeldung: false, gebuehr_cent: null }, vorher)).toBe("Ohne Anmeldung");
    expect(eventKartenZeile(fest, nachSchluss)).toBe(`${euro(1800)} p. P. · Anmeldung geschlossen`);
    expect(eventKartenZeile({ ...fest, stand: "abgesagt" }, vorher)).toBe("Abgesagt");
  });

  it("die eigene Marke", () => {
    expect(eventMeineMarke(fest, vorher)).toBeNull();
    expect(eventMeineMarke(fest, vorher, true)).toEqual({ text: "Anmelden", ton: "gelb" });
    expect(eventMeineMarke(fest, nachSchluss, true)).toBeNull();
    expect(eventMeineMarke({ ...fest, mein_stand: "angemeldet", meine_begleitpersonen: 1 }, vorher))
      .toEqual({ text: "Angemeldet · 2", ton: "gruen" });
    expect(eventMeineMarke({ ...fest, mein_stand: "angemeldet", meine_begleitpersonen: 0 }, vorher)!.text)
      .toBe("Angemeldet");
    expect(eventMeineMarke({ ...fest, mein_stand: "wartend" }, vorher)!.text).toBe("Warteliste");
    expect(eventMeineMarke({ ...fest, mein_stand: "abgemeldet" }, vorher, true)!.text).toBe("Anmelden");
  });
});

describe("Detail", () => {
  const angemeldet: MitgliedEvent = { ...fest, mein_stand: "angemeldet", meine_begleitpersonen: 1 };

  it("lange Zeit", () => {
    expect(eventLangeZeit(fest.beginn, fest.ende)).toBe("Freitag, 6. November · 19–23:30 Uhr");
  });

  it("Belegung nur als Zahl", () => {
    expect(eventFrei(fest)).toBe(18);
    expect(eventBelegungText(fest)).toBe("62 angemeldet · noch 18 frei");
    expect(eventBelegungText({ ...fest, personen: 80, warteliste: 3 })).toBe("80 angemeldet · ausgebucht · 3 auf der Warteliste");
    expect(eventBelegungText({ ...fest, plaetze: null })).toBe("62 angemeldet");
    expect(eventBelegungAnteil(fest)).toBeCloseTo(0.775);
    expect(eventBelegungAnteil({ ...fest, plaetze: null })).toBeNull();
  });

  it("was geht wann", () => {
    expect(eventAnmeldbar(fest, vorher)).toBe(true);
    expect(eventAnmeldbar(fest, nachSchluss)).toBe(false);
    expect(eventAnmeldbar(angemeldet, vorher)).toBe(false);
    expect(eventAnmeldbar({ ...fest, mein_stand: "abgemeldet" }, vorher)).toBe(true);
    expect(eventAenderbar(angemeldet, vorher)).toBe(true);
    expect(eventAenderbar(angemeldet, nachSchluss)).toBe(false);
    expect(eventAbmeldbar(angemeldet, nachSchluss)).toBe(true);
    expect(eventAbmeldbar(angemeldet, danach)).toBe(false);
    expect(eventAbmeldbar({ ...angemeldet, stand: "abgesagt" }, vorher)).toBe(false);
  });

  it("Knoepfe mit Betrag", () => {
    expect(eventPersonenText(0)).toBe("Du allein");
    expect(eventPersonenText(1)).toBe("Du + 1 Begleitperson");
    expect(eventPersonenText(2)).toBe("Du + 2 Begleitpersonen");
    expect(eventAnmeldenKnopf(fest, 1)).toBe(`Verbindlich anmelden · ${euro(3600)}`);
    expect(eventAnmeldenKnopf(dienst, 0)).toBe("Anmelden");
    expect(eventNurWarteliste({ ...fest, personen: 79 }, 1)).toBe(true);
    expect(eventAnmeldenKnopf({ ...fest, personen: 79 }, 1)).toBe("Auf die Warteliste");
    expect(eventAbmeldenKnopf(angemeldet, vorher)).toBe("Abmelden (bis 30.10. kostenlos)");
    expect(eventAbmeldenKnopf(angemeldet, nachSchluss)).toBe("Abmelden (Gebühr bleibt)");
    expect(eventAbmeldenKnopf({ ...angemeldet, mein_stand: "wartend" }, nachSchluss)).toBe("Abmelden");
  });

  it("erklärt den Preis bei einer Warteliste auch dann, wenn erst die Begleitung nicht mehr passt", () => {
    const fastVoll = { ...fest, personen: 79 };
    expect(eventGebuehrHinweis(fastVoll, 1)).toContain("nur, wenn du nachrückst");
    expect(eventGebuehrHinweis(fastVoll, 0)).not.toContain("nachrückst");
    expect(eventGebuehrHinweis({ ...fest, mein_stand: "wartend" })).toContain("nur, wenn du nachrückst");
    expect(eventGebuehrHinweis({ ...fest, personen: 80, mein_stand: "angemeldet" })).not.toContain("nachrückst");
  });

  it("Hinweis zur Gebuehr: faellig nach dem Anmeldeschluss, bis dahin kostenlos abmelden", () => {
    expect(eventGebuehrHinweis(fest)).toBe(
      `${euro(1800)} pro Person – auch für jede Begleitperson. Die Gebühr wird nach dem Anmeldeschluss am 30.10. `
        + "fällig und per Lastschrift eingezogen. Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr.",
    );
    expect(eventGebuehrHinweis({ ...fest, begleitpersonen_erlaubt: false })).toBe(
      `${euro(1800)} pro Person. Die Gebühr wird nach dem Anmeldeschluss am 30.10. `
        + "fällig und per Lastschrift eingezogen. Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr.",
    );
    expect(eventGebuehrHinweis({ ...fest, anmeldeschluss: null })).toContain("am 06.11. fällig");
    expect(eventGebuehrHinweis(fest)).not.toMatch(/Mit der Anmeldung entsteht/);
    expect(eventGebuehrHinweis(dienst)).toBeNull();
  });

  it("Warteliste ohne Forderung", () => {
    expect(eventWartelisteText(2, 3)).toBe(
      "Platz 2 von 3 auf der Warteliste. Wird ein Platz frei, rückst du bis zum Anmeldeschluss automatisch nach.",
    );
    expect(eventWartelisteText(null, 0)).toMatch(/^Du stehst auf der Warteliste/);
    expect(eventWartelisteText(4, 2)).toMatch(/^Platz 4 von 4/);
  });

  it("die eigene Gebuehr: vor dem Lauf Betrag und Faelligkeit, danach der Stand der Forderung", () => {
    expect(eventMeineGebuehrText(fest)).toBeNull();
    const meine = { ...angemeldet, meine_gebuehr_cent: 3600 };
    expect(eventMeineGebuehrText(meine)).toBe(`${euro(3600)} · wird nach dem Anmeldeschluss am 30.10. fällig`);
    expect(eventMeineGebuehrText({ ...meine, meine_forderung_stand: "angekuendigt" }))
      .toBe(`${euro(3600)} · Angekündigt`);
    expect(eventMeineGebuehrText({ ...meine, meine_forderung_stand: "bezahlt" })).toBe(`${euro(3600)} · Bezahlt`);
    expect(eventMeineGebuehrText({ ...meine, meine_forderung_stand: "neu_im_kern" })).toBe(`${euro(3600)} · neu_im_kern`);
  });

  it("veranstaltungen_fuer_mich rechnet die Gebuehr vor dem Lauf aus der Anmeldung", () => {
    const sql = funktion("public.veranstaltungen_fuer_mich")!;
    expect(sql).toContain("a.stand = 'angemeldet' and v.gebuehren_am is null");
  });
});
