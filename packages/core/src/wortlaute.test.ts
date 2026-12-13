/**
 * Der Kern sagt, was die Datenbank sagt (docs/umbau/15-abschluss-phase-2.md,
 * Abschnitt 3.1): Für die Sätze der Tabellen „Abweichende Wortlaute“ (#232)
 * und „Sätze, die Kern und Datenbank verschieden sagen“ (#236), die der Kern
 * übernommen hat, steht hier je ein Vergleich mit dem letzten Stand der
 * Funktion in den Migrationen. Platzhalter der Datenbank (%) stehen im Kern
 * für einen Wert; der Test setzt Beispielwerte ein und ersetzt sie durch %.
 *
 * Ausnahmen, bei denen der Satz des Kerns bleibt (der Kern ist dem Feld
 * näher): Längen der Profilfelder, Geschlecht, Anrede, unlesbares Datum,
 * Ende und Anmeldeschluss im Veranstaltungsformular, Preis und Plätze, ein
 * unbekannter Wert für „für wen“, die Länge der nuLiga-ID.
 */
import { describe, expect, it } from "vitest";
import { checkPlayers, checkQuota, checkSlot, type BookingRules, type BookingTypeInfo } from "./booking";
import { funktion } from "./geld-testhilfe";
import { LK_TEXT, partnerFilterAusEingabe } from "./mitspielerFilter";
import { tennisEingabePruefen } from "./tennisAngaben";

const ART: BookingTypeInfo = {
  code: "doppel", name: "Spielform", durationMinutes: 60, minPlayers: 3, maxPlayers: 4, requiresPartner: true,
};

const REGELN: BookingRules = {
  maxOpenBookings: 2, leadDays: 7, openingTime: "08:00", closingTime: "21:00",
  slotMinutes: 30, anzeigeMinuten: 60, gastgebuehrCent: 1000,
};

function grund(c: { ok: true } | { ok: false; reason: string }): string {
  if (c.ok) throw new Error("erwartet abgelehnt");
  return c.reason;
}

function meldung(c: { ok: true } | { ok: false; meldung: string }): string {
  if (c.ok) throw new Error("erwartet abgelehnt");
  return c.meldung;
}

/** Ersetzt Beispielwerte durch den Platzhalter der Datenbank. */
function alsVorlage(satz: string, ...werte: string[]): string {
  return werte.reduce((s, w) => s.replace(w, "%"), satz);
}

/** Der Satz steht als Text im letzten Stand der Funktion. */
function steht(name: string, satz: string) {
  const sql = funktion(name);
  expect(sql, name).not.toBeNull();
  expect(sql!, `${name}: ${satz}`).toContain(`'${satz}'`);
}

describe("LK (#232, Paket 5 S4)", () => {
  it("Grenzen und Nachkommastelle wie private.suchfilter_pruefen und private.person_eingabe", () => {
    for (const f of ["private.suchfilter_pruefen", "private.person_eingabe"]) {
      steht(f, LK_TEXT.bereich);
      steht(f, LK_TEXT.nachkomma);
    }
    steht("private.suchfilter_pruefen", LK_TEXT.vonBis);
  });

  it("Suchfilter und Tennis-Angaben sagen diese Sätze", () => {
    expect(meldung(partnerFilterAusEingabe("30", "", null))).toBe(LK_TEXT.bereich);
    expect(meldung(partnerFilterAusEingabe("14,55", "", null))).toBe(LK_TEXT.nachkomma);
    expect(meldung(partnerFilterAusEingabe("16", "10", null))).toBe(LK_TEXT.vonBis);
    expect(meldung(tennisEingabePruefen({ lk: "30", nuliga_id: null }))).toBe(LK_TEXT.bereich);
    expect(meldung(tennisEingabePruefen({ lk: "14,55", nuliga_id: null }))).toBe(LK_TEXT.nachkomma);
  });
});

describe("Buchung (#232, Paket 5 S11)", () => {
  it("Mitspielerpflicht und Mindestbesetzung wie private.pruefe_mindestbesetzung", () => {
    steht("private.pruefe_mindestbesetzung", alsVorlage(grund(checkPlayers(ART, 0, 0)), "Spielform"));
    steht("private.pruefe_mindestbesetzung", alsVorlage(grund(checkPlayers(ART, 1, 0)), "Spielform", "3"));
  });

  it("Obergrenze wie buchung_anlegen und buchung_mitspieler_setzen", () => {
    const satz = alsVorlage(grund(checkPlayers(ART, 4, 0)), "Spielform", "4");
    steht("public.buchung_anlegen", satz);
    steht("public.buchung_mitspieler_setzen", satz);
  });

  it("Spielzeit wie private.pruefe_spielzeit, Vorlauf wie buchung_anlegen", () => {
    const jetzt = new Date("2026-06-10T08:00:00Z");
    const zuFrueh = new Date("2026-06-11T05:00:00Z"); // 07:00 in Berlin
    steht("private.pruefe_spielzeit", alsVorlage(grund(checkSlot(zuFrueh, ART, REGELN, jetzt)), "08:00"));
    const zuSpaet = new Date("2026-06-11T18:30:00Z"); // 20:30, endet 21:30
    steht("private.pruefe_spielzeit", alsVorlage(grund(checkSlot(zuSpaet, ART, REGELN, jetzt)), "21:00"));
    const schief = new Date("2026-06-11T08:15:00Z");
    steht("private.pruefe_spielzeit", alsVorlage(grund(checkSlot(schief, ART, REGELN, jetzt)), "30"));
    steht("private.pruefe_spielzeit", grund(checkSlot(new Date("2026-06-09T08:00:00Z"), ART, REGELN, jetzt)));
    const weit = new Date("2026-06-30T08:00:00Z");
    steht("public.buchung_anlegen", alsVorlage(grund(checkSlot(weit, ART, REGELN, jetzt)), "7"));
  });

  it("Kontingent wie private.pruefe_kontingent", () => {
    steht("private.pruefe_kontingent", alsVorlage(grund(checkQuota(2, 2)), "2"));
  });
});
