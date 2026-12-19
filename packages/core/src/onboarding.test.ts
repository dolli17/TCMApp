import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { funktion } from "./geld-testhilfe";
import {
  FEHLENDE_STAMMDATEN, fehlendeStammdaten, LASTSCHRIFT_NICHT_EINGERICHTET_TEXT, mandatErteilenFehlerText,
  meinOnboardingLesen, naechsterPflichtschritt,
  ONBOARDING_SCHRITT_TITEL, ONBOARDING_SCHRITTE, onboardingSchritte,
} from "./onboarding";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten von mein_onboarding()
 * vom lokalen Stack mit den Konten aus supabase/seed.sql:
 *
 *   mein_onboarding-offen.json    nora@tcm.local    (Onboarding offen)
 *   mein_onboarding.json          anna@tcm.local    (fertig)
 *   mein_onboarding-eltern.json   eltern@tcm.local  (ohne Mitgliedschaft, zahlt für Kinder)
 *   mein_onboarding-kind.json     kai@tcm.local     (Kind mit eigenem Zugang, Eva zahlt)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];

describe("meinOnboardingLesen", () => {
  it("offenes Onboarding", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding-offen"));
    expect(o.person_id).toBe("00000000-0000-4000-a000-000000000012");
    expect(o.abgeschlossen_am).toBeNull();
    expect(o).not.toHaveProperty("minderjaehrig");
    expect(o.schritte.map((s) => [s.schluessel, s.pflicht, s.erledigt])).toEqual([
      ["passwort", true, true], ["stammdaten", true, false], ["rechtliches", true, false],
      ["notfallkontakt", false, false], ["mandat", true, false], ["einwilligungen", false, false],
      ["tennis", false, false], ["einstellungen", false, false],
    ]);
    expect(o.fehlende_stammdaten).toEqual(["Telefon"]);
    expect(o.offene_rechtstexte).toEqual(["beitragsordnung", "datenschutz", "satzung"]);
    expect(o.mandat_vorschau?.moeglich).toBe(true);
    expect(o.mandat_vorschau?.inhaber).toBe("Nora Neu");
    expect(o.mailbenachrichtigung).toBeNull();
    expect(o.push_geraet).toBe(false);
  });

  it("fertiges Onboarding", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding"));
    expect(o.abgeschlossen_am).not.toBeNull();
    expect(o.fehlende_stammdaten).toEqual([]);
    expect(o.offene_rechtstexte).toEqual([]);
    expect(o.mailbenachrichtigung).toBe("alle");
  });

  it("ohne Mitgliedschaft: nur die eigene Person, ohne Liste weiterer Personen (TCM-128)", () => {
    const roh = beispiel("mein_onboarding-eltern") as Record<string, unknown>;
    expect(roh.person_id).toBe("00000000-0000-4000-a000-000000000007");
    expect(roh).not.toHaveProperty("personen");
    expect(meinOnboardingLesen(roh)).not.toHaveProperty("personen");
  });

  it("Kind mit eigenem Zugang: ohne Schritt mandat, Notfallkontakt freiwillig wie für alle (Teil 21, S8; 19.12.2026)", () => {
    const roh = beispiel("mein_onboarding-kind") as Record<string, unknown>;
    expect(roh).not.toHaveProperty("minderjaehrig");
    const o = meinOnboardingLesen(roh);
    expect(o.person_id).toBe("00000000-0000-4000-a000-000000000008");
    expect(o.schritte.map((s) => s.schluessel)).toEqual([
      "passwort", "stammdaten", "rechtliches", "notfallkontakt", "einwilligungen", "tennis", "einstellungen",
    ]);
    expect(o.schritte.some((s) => s.schluessel === "mandat")).toBe(false);
    expect(onboardingSchritte(o).map((s) => s.schluessel)).not.toContain("mandat");
    expect(o.schritte.find((s) => s.schluessel === "notfallkontakt")?.pflicht).toBe(false);
  });

  it("wirft nie und setzt Vorgaben", () => {
    for (const k of kaputt) {
      expect(meinOnboardingLesen(k)).toEqual({
        person_id: "", abgeschlossen_am: null, schritte: [], fehlende_stammdaten: [],
        offene_rechtstexte: [], mandat_vorschau: null, mailbenachrichtigung: null, push_geraet: false,
      });
    }
    const o = meinOnboardingLesen({
      schritte: [null, { schluessel: 1, pflicht: "ja" }], fehlende_stammdaten: ["Ort", 3],
    });
    expect(o.schritte).toEqual([{ schluessel: "", pflicht: false, erledigt: false }]);
    expect(o.fehlende_stammdaten).toEqual(["Ort"]);
  });
});

describe("onboardingSchritte", () => {
  it("die Schritte der Datenbank in ihrer Reihenfolge, mit Titel", () => {
    const s = onboardingSchritte(meinOnboardingLesen(beispiel("mein_onboarding-offen")));
    expect(s.map((x) => [x.schluessel, x.titel, x.pflicht, x.erledigt])).toEqual([
      ["passwort", "Passwort", true, true],
      ["stammdaten", "Deine Daten", true, false],
      ["rechtliches", "Vereinsregeln und Datenschutz", true, false],
      ["notfallkontakt", "Notfallkontakt", false, false],
      ["mandat", "SEPA-Lastschriftmandat", true, false],
      ["einwilligungen", "Einwilligungen", false, false],
      ["tennis", "Tennis", false, false],
      ["einstellungen", "Benachrichtigungen", false, false],
    ]);
  });

  it("ein unbekannter Schluessel bleibt mit seinem Namen", () => {
    const s = onboardingSchritte({ schritte: [{ schluessel: "foto_upload", pflicht: false, erledigt: false }] });
    expect(s).toEqual([{ schluessel: "foto_upload", titel: "foto_upload", pflicht: false, erledigt: false }]);
  });

  it("die Schluessel sind die von private.onboarding_schritte, in derselben Reihenfolge", () => {
    const sql = funktion("private.onboarding_schritte")!;
    const db = [...sql.matchAll(/\(\d+(?:\.\d+)?, '(\w+)',/g)].map((m) => m[1]);
    expect(db).toEqual([...ONBOARDING_SCHRITTE]);
    expect(Object.keys(ONBOARDING_SCHRITT_TITEL)).toEqual([...ONBOARDING_SCHRITTE]);
  });
});

describe("naechsterPflichtschritt", () => {
  it("der erste Pflichtschritt, der nicht erledigt ist", () => {
    expect(naechsterPflichtschritt(meinOnboardingLesen(beispiel("mein_onboarding-offen")))?.schluessel)
      .toBe("stammdaten");
  });

  it("ueberspringt Schritte ohne Pflicht", () => {
    expect(naechsterPflichtschritt({
      schritte: [
        { schluessel: "passwort", pflicht: true, erledigt: true },
        { schluessel: "notfallkontakt", pflicht: false, erledigt: false },
        { schluessel: "mandat", pflicht: true, erledigt: false },
      ],
    })?.schluessel).toBe("mandat");
  });

  it("null, wenn alles Pflichtige erledigt ist", () => {
    expect(naechsterPflichtschritt(meinOnboardingLesen(beispiel("mein_onboarding")))).toBeNull();
    expect(naechsterPflichtschritt({ schritte: [] })).toBeNull();
  });
});

describe("fehlendeStammdaten", () => {
  it("Bezeichnung und Felder je Wort", () => {
    expect(fehlendeStammdaten(meinOnboardingLesen(beispiel("mein_onboarding-offen")))).toEqual([
      { wort: "Telefon", bezeichnung: "Telefon oder Mobilnummer", felder: ["telefon", "mobil"] },
    ]);
  });

  it("ein unbekanntes Wort bleibt, ohne Feld", () => {
    expect(fehlendeStammdaten({ fehlende_stammdaten: ["Beruf"] })).toEqual([
      { wort: "Beruf", bezeichnung: "Beruf", felder: [] },
    ]);
  });

  it("die Woerter sind die von private.fehlende_stammdaten", () => {
    const sql = funktion("private.fehlende_stammdaten")!;
    const db = [...sql.matchAll(/then '([^']+)' end/g)].map((m) => m[1]);
    expect(Object.keys(FEHLENDE_STAMMDATEN)).toEqual(db);
  });
});

describe("mandatErteilenFehlerText (Teil 23, Z-h)", () => {
  it("fehlende Gläubigerdaten: der neue Satz, nicht der alte der Datenbank", () => {
    const alt = "Die Gläubigerdaten des Vereins fehlen noch. Bitte wende dich an den Vorstand.";
    const text = mandatErteilenFehlerText({ code: "23514", message: alt });
    expect(text).toBe(LASTSCHRIFT_NICHT_EINGERICHTET_TEXT);
    expect(text).toBe("Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.");
    expect(text).not.toContain("Gläubiger");
  });

  it("andere Fehler wie translateDbError", () => {
    expect(mandatErteilenFehlerText({ code: "22023", message: "Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen." }))
      .toBe("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.");
    expect(mandatErteilenFehlerText(null)).toBe("Unbekannter Fehler.");
  });
});


/**
 * TCM-111, seit TCM-128 ohne Elternteil: Ein minderjähriges Kind mit eigenem
 * Zugang richtet sein Konto selbst ein. Die RPCs des Onboardings prüfen keine
 * Erlaubnis für Minderjährige mehr.
 */
describe("Onboarding für Minderjährige (TCM-128)", () => {
  it("die RPCs des Onboardings verlangen keine Erlaubnis für Minderjährige", () => {
    for (const name of [
      "public.onboarding_stammdaten_speichern", "public.onboarding_abschliessen", "public.person_aendern",
      "public.rechtstexte_zustimmen",
    ]) {
      expect(funktion(name), name).not.toBeNull();
      expect(funktion(name), name).not.toContain("darf_selbst");
    }
  });
});
