import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { alleMigrationen, funktion } from "./geld-testhilfe";
import {
  FEHLENDE_STAMMDATEN, fehlendeStammdaten, istMinderjaehrig, LASTSCHRIFT_NICHT_EINGERICHTET_TEXT, mandatErteilenFehlerText,
  meinOnboardingLesen, naechsterPflichtschritt,
  ONBOARDING_SCHRITT_TITEL, ONBOARDING_SCHRITTE, onboardingSchritte, wartetAufElternteil,
} from "./onboarding";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten von mein_onboarding()
 * vom lokalen Stack mit den Konten aus supabase/seed.sql, ohne Kopf
 * x-tcm-person:
 *
 *   mein_onboarding-offen.json    nora@tcm.local    (Onboarding offen)
 *   mein_onboarding.json          anna@tcm.local    (fertig)
 *   mein_onboarding-eltern.json   eltern@tcm.local  (Elternteil mit Kai und Lina)
 *
 * und mit Kopf x-tcm-person:
 *
 *   mein_onboarding-kind.json     eltern@tcm.local für Kai (Kind, Teil 23, Z-g)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];

describe("meinOnboardingLesen", () => {
  it("offenes Onboarding", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding-offen"));
    expect(o.person_id).toBe("00000000-0000-4000-a000-000000000012");
    expect(o.abgeschlossen_am).toBeNull();
    expect(o.minderjaehrig).toBe(false);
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
    expect(o.personen).toEqual([
      { id: "00000000-0000-4000-a000-000000000012", vorname: "Nora", nachname: "Neu", onboarding_offen: true },
    ]);
  });

  it("fertiges Onboarding", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding"));
    expect(o.abgeschlossen_am).not.toBeNull();
    expect(o.fehlende_stammdaten).toEqual([]);
    expect(o.offene_rechtstexte).toEqual([]);
    expect(o.mailbenachrichtigung).toBe("alle");
  });

  it("Elternteil: sich selbst zuerst, dann die Kinder", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding-eltern"));
    expect(o.personen.map((p) => [p.vorname, p.onboarding_offen])).toEqual([
      ["Eva", false], ["Kai", false], ["Lina", false],
    ]);
  });

  it("Kind: ohne Schritt mandat (Teil 21, S8; Teil 23, Z-g)", () => {
    const o = meinOnboardingLesen(beispiel("mein_onboarding-kind"));
    expect(o.person_id).toBe("00000000-0000-4000-a000-000000000008");
    expect(o.minderjaehrig).toBe(true);
    expect(o.schritte.map((s) => s.schluessel)).toEqual([
      "passwort", "stammdaten", "rechtliches", "notfallkontakt", "einwilligungen", "tennis", "einstellungen",
    ]);
    expect(o.schritte.some((s) => s.schluessel === "mandat")).toBe(false);
    expect(onboardingSchritte(o).map((s) => s.schluessel)).not.toContain("mandat");
    expect(o.personen[0]?.vorname).toBe("Eva");
    expect(o.personen.map((p) => p.vorname)).toContain("Kai");
  });

  it("wirft nie und setzt Vorgaben", () => {
    for (const k of kaputt) {
      expect(meinOnboardingLesen(k)).toEqual({
        person_id: "", abgeschlossen_am: null, minderjaehrig: false, schritte: [], fehlende_stammdaten: [],
        offene_rechtstexte: [], mandat_vorschau: null, mailbenachrichtigung: null, push_geraet: false, personen: [],
      });
    }
    const o = meinOnboardingLesen({
      schritte: [null, { schluessel: 1, pflicht: "ja" }], fehlende_stammdaten: ["Ort", 3], personen: {},
    });
    expect(o.schritte).toEqual([{ schluessel: "", pflicht: false, erledigt: false }]);
    expect(o.fehlende_stammdaten).toEqual(["Ort"]);
    expect(o.personen).toEqual([]);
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

describe("istMinderjaehrig", () => {
  it("bis zum Tag vor dem 18. Geburtstag", () => {
    expect(istMinderjaehrig("2008-10-15", "2026-10-14")).toBe(true);
    expect(istMinderjaehrig("2008-10-14", "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("2008-10-13", "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("2014-01-01", "2026-10-14")).toBe(true);
    expect(istMinderjaehrig("1990-06-15", "2026-10-14")).toBe(false);
  });

  it("29. Februar: volljährig am 28. Februar eines Nicht-Schaltjahres, wie Postgres", () => {
    expect(istMinderjaehrig("2008-02-29", "2026-02-27")).toBe(true);
    expect(istMinderjaehrig("2008-02-29", "2026-02-28")).toBe(false);
    expect(istMinderjaehrig("2008-02-29", "2026-03-01")).toBe(false);
    expect(istMinderjaehrig("2012-02-29", "2030-02-27")).toBe(true);
    expect(istMinderjaehrig("2010-02-28", "2028-02-28")).toBe(false);
    expect(funktion("private.ist_minderjaehrig")).toContain("(p.geburtsdatum + interval '18 years')::date > private.heute()");
  });

  it("ohne Geburtsdatum nicht minderjährig", () => {
    expect(istMinderjaehrig(null, "2026-10-14")).toBe(false);
    expect(istMinderjaehrig("", "2026-10-14")).toBe(false);
  });

  it("nimmt auch Date-Objekte", () => {
    expect(istMinderjaehrig(new Date(2015, 4, 1), new Date(2026, 9, 14))).toBe(true);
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
 * TCM-111: Ein minderjähriges Kind mit eigenem Zugang kam im Onboarding nicht
 * weiter. Das Formular „Deine Daten“ endete mit „Deine Daten ändert dein
 * Elternteil.“, weil die Datenbank (private.darf_selbst) es nicht selbst
 * speichern lässt. Die Seite zeigt dann einen Hinweis statt der Schritte.
 */
describe("wartetAufElternteil (TCM-111)", () => {
  // Ida (ida@tcm.local): minderjährig, eigener Zugang, Onboarding offen.
  const IDA = "00000000-0000-4000-a000-000000000014";
  const ida = {
    person_id: IDA,
    minderjaehrig: true,
    abgeschlossen_am: null,
    offene_rechtstexte: ["beitragsordnung", "datenschutz", "satzung"],
  };
  const VORGABE = ["plaetze_buchen", "getraenke", "veranstaltungen"];

  it("Kind mit offenem Onboarding, Einstellung wie ausgeliefert: wartet", () => {
    expect(wartetAufElternteil(ida, IDA, VORGABE)).toBe(true);
  });

  it("leere Liste (so rufen Web und Apps heute auf, TCM-116): wartet", () => {
    expect(wartetAufElternteil(ida, IDA, [])).toBe(true);
  });

  it("darf Daten ändern und Einwilligungen geben: richtet selbst ein", () => {
    expect(wartetAufElternteil(ida, IDA, [...VORGABE, "daten_aendern", "einwilligungen"])).toBe(false);
  });

  it("darf Daten ändern, aber Rechtstexte sind offen und Einwilligungen nicht erlaubt: wartet", () => {
    expect(wartetAufElternteil(ida, IDA, ["daten_aendern"])).toBe(true);
  });

  it("darf Daten ändern, keine Rechtstexte offen: richtet selbst ein", () => {
    expect(wartetAufElternteil({ ...ida, offene_rechtstexte: [] }, IDA, ["daten_aendern"])).toBe(false);
  });

  it("Einwilligungen allein reichen nicht: Abschließen braucht daten_aendern", () => {
    expect(wartetAufElternteil({ ...ida, offene_rechtstexte: [] }, IDA, ["einwilligungen"])).toBe(true);
  });

  it("Onboarding abgeschlossen: wartet nicht", () => {
    expect(wartetAufElternteil({ ...ida, abgeschlossen_am: "2026-12-15T10:00:00Z" }, IDA, [])).toBe(false);
  });

  it("volljährig: wartet nicht", () => {
    expect(wartetAufElternteil({ ...ida, minderjaehrig: false }, IDA, [])).toBe(false);
  });

  it("Elternteil richtet das Konto des Kindes ein: wartet nicht", () => {
    expect(wartetAufElternteil(ida, "00000000-0000-4000-a000-000000000007", [])).toBe(false);
  });

  // Kais Onboarding ist im Beispiel abgeschlossen; dann wartet niemand, egal
  // wer angemeldet ist. Damit der Fall die Unterscheidung nach der
  // angemeldeten Person prüft, ist es hier wieder offen.
  it("mit dem Beispiel von mein_onboarding für Kai, Onboarding offen: wartet nur Kai selbst", () => {
    const kai = meinOnboardingLesen({ ...(beispiel("mein_onboarding-kind") as object), abgeschlossen_am: null });
    expect(kai.minderjaehrig).toBe(true);
    expect(kai.abgeschlossen_am).toBeNull();
    expect(wartetAufElternteil(kai, kai.person_id, [])).toBe(true);
    // Eva richtet Kais Konto über Konto › Familie ein.
    expect(wartetAufElternteil(kai, "00000000-0000-4000-a000-000000000007", [])).toBe(false);
  });

  it("mit dem Beispiel von mein_onboarding für Kai, abgeschlossen: wartet nicht", () => {
    const kai = meinOnboardingLesen(beispiel("mein_onboarding-kind"));
    expect(kai.abgeschlossen_am).not.toBeNull();
    expect(wartetAufElternteil(kai, kai.person_id, [])).toBe(false);
  });

  it("die Schlüssel sind die, die die RPCs des Onboardings prüfen", () => {
    for (const name of ["public.onboarding_stammdaten_speichern", "public.onboarding_abschliessen", "public.person_aendern"]) {
      expect(funktion(name), name).toContain("private.darf_selbst('daten_aendern')");
    }
    expect(funktion("public.rechtstexte_zustimmen")).toContain("private.darf_selbst('einwilligungen')");
  });

  // Warum Web und Apps die leere Liste übergeben: Ein Kind mit offenem
  // Onboarding ist kein Mitglied und sieht die Zeile in einstellungen nicht.
  // Geprüft wird der Text der Migrationen (letzter Stand der Policy
  // einstellungen_lesen und von private.ist_mitglied), nicht die laufende
  // Datenbank. Ändert sich eines davon, schlägt der Fall fehl, und es ist zu
  // klären, ob die Einstellung jetzt lesbar ist (TCM-116).
  it("Policy einstellungen_lesen und ist_mitglied: ein Kind mit offenem Onboarding liest die Einstellung nicht", () => {
    const policies = [...alleMigrationen().matchAll(/create policy einstellungen_lesen on public\.einstellungen([\s\S]*?);/g)];
    const letzte = policies.at(-1)?.[1];
    expect(letzte, "Policy einstellungen_lesen").toBeDefined();
    const using = /using\s*\(([\s\S]*)\)\s*$/.exec(letzte!.trim())?.[1]?.replace(/\s+/g, " ").trim();
    // Ohne volle Rechte nur Mitglieder und Theke, kein anderer Weg.
    expect(using).toBe(
      "(select private.hat_volle_rechte()) or (not nur_verwaltung and ((select private.ist_mitglied()) or (select private.ist_theke())))",
    );
    expect(funktion("private.ist_mitglied")).toContain("p.onboarding_abgeschlossen_am is not null");
  });
});
