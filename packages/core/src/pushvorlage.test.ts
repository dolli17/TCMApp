import { describe, expect, it } from "vitest";
import { pushDaten, pushMeldung, pushPostenLesen, pushZiel, type PushPosten } from "./pushvorlage";

const nachgerueckt: PushPosten = {
  art: "veranstaltung_nachgerueckt",
  gruppe: "veranstaltung",
  titel: "Du bist nachgerückt",
  text: "Für Sommerfest am 06.11.2026, 19:00 Uhr ist ein Platz frei geworden - du bist jetzt angemeldet.",
  veranstaltung_id: "e1",
};
const buchung: PushPosten = {
  art: "buchung_eingetragen",
  gruppe: "buchung",
  titel: "Du bist als Mitspieler eingetragen",
  text: "…",
  belegung_id: "b1",
};
const geld: PushPosten = { art: "mandat_fehlt", gruppe: "geld", titel: "Mandat fehlt", text: "…" };
const mitgliedschaft: PushPosten = { art: "beitragsart_wechsel", gruppe: "mitgliedschaft", titel: "Neue Beitragsart", text: "…" };
const verwaltung: PushPosten = { art: "antrag_neu", gruppe: "verwaltung", titel: "Neuer Mitgliedsantrag", text: "…" };

describe("pushMeldung", () => {
  it("ein Eintrag: sein Titel und Text, Tippen öffnet die Veranstaltung", () => {
    expect(pushMeldung([nachgerueckt])).toEqual({
      titel: "Du bist nachgerückt",
      text: nachgerueckt.text,
      ziel: "/verein/veranstaltung/e1",
    });
  });

  it("ein Eintrag mit betrifft_name: der Name davor", () => {
    expect(pushMeldung([{ ...buchung, betrifft_name: "Kai" }]).titel).toBe("Kai: Du bist als Mitspieler eingetragen");
  });

  it.each([
    ["buchung", buchung, "2 Änderungen an deinen Buchungen"],
    ["veranstaltung", nachgerueckt, "2 Neuigkeiten zu Veranstaltungen"],
    ["geld", geld, "2 Neuigkeiten zu deinem Konto"],
    ["mitgliedschaft", mitgliedschaft, "2 Neuigkeiten zu deiner Mitgliedschaft"],
    ["verwaltung", verwaltung, "2 Aufgaben in der Verwaltung"],
  ] as const)("mehrere aus %s: Sammeltitel", (_g, p, titel) => {
    expect(pushMeldung([p, { ...p, titel: "Zweiter" }]).titel).toBe(titel);
  });

  it("mehrere: Text sind die Titel, mit betrifft_name", () => {
    const m = pushMeldung([buchung, { ...buchung, titel: "Jemand spielt mit", betrifft_name: "Lina" }]);
    expect(m.text).toBe("Du bist als Mitspieler eingetragen · Lina: Jemand spielt mit");
    expect(m.ziel).toBe("/nachrichten");
  });

  it("mehrere zur selben Veranstaltung: Ziel bleibt die Veranstaltung", () => {
    const m = pushMeldung([nachgerueckt, { ...nachgerueckt, art: "veranstaltung_geaendert", titel: "Geändert" }]);
    expect(m.ziel).toBe("/verein/veranstaltung/e1");
  });

  it("gemischt oder unbekannte Gruppe: der allgemeine Titel", () => {
    expect(pushMeldung([nachgerueckt, buchung]).titel).toBe("2 Neuigkeiten vom TC Muckensturm");
    expect(pushMeldung([{ ...buchung, gruppe: "mannschaft" }, { ...buchung, gruppe: "mannschaft" }]).titel).toBe(
      "2 Neuigkeiten vom TC Muckensturm",
    );
  });
});

describe("pushZiel", () => {
  it("verschiedene Veranstaltungen oder ohne: die Nachrichten", () => {
    expect(pushZiel([nachgerueckt, { ...nachgerueckt, veranstaltung_id: "e2" }])).toBe("/nachrichten");
    expect(pushZiel([nachgerueckt, { ...nachgerueckt, veranstaltung_id: null }])).toBe("/nachrichten");
    expect(pushZiel([buchung])).toBe("/nachrichten");
    expect(pushZiel([])).toBe("/nachrichten");
  });
});

describe("pushDaten", () => {
  it("ein Eintrag: Ziel, Art, Gruppe und seine Kennungen", () => {
    expect(pushDaten([nachgerueckt])).toEqual({
      ziel: "/verein/veranstaltung/e1",
      art: "veranstaltung_nachgerueckt",
      gruppe: "veranstaltung",
      veranstaltung_id: "e1",
    });
    expect(pushDaten([buchung])).toEqual({
      ziel: "/nachrichten",
      art: "buchung_eingetragen",
      gruppe: "buchung",
      belegung_id: "b1",
    });
  });

  it("art nur, wenn alle dieselbe haben; gruppe nur, wenn alle aus einer sind", () => {
    const zwei = [buchung, { ...buchung, art: "mitspieler_dazu" }];
    expect(pushDaten(zwei)).toEqual({ ziel: "/nachrichten", gruppe: "buchung", belegung_id: "b1" });
    expect(pushDaten([buchung, nachgerueckt])).toEqual({ ziel: "/nachrichten" });
  });

  it("veranstaltung_id und belegung_id nur, wenn alle dieselbe nennen", () => {
    expect(pushDaten([nachgerueckt, { ...nachgerueckt, veranstaltung_id: "e2" }])).toEqual({
      ziel: "/nachrichten",
      art: "veranstaltung_nachgerueckt",
      gruppe: "veranstaltung",
    });
    expect(pushDaten([buchung, { ...buchung, belegung_id: "b2" }])).toEqual({
      ziel: "/nachrichten",
      art: "buchung_eingetragen",
      gruppe: "buchung",
    });
    expect(pushDaten([buchung, { ...buchung, belegung_id: null }])).not.toHaveProperty("belegung_id");
  });

  it("die alten Schlüssel kind und event_id gibt es nicht mehr", () => {
    const d = pushDaten([nachgerueckt]);
    expect(d).not.toHaveProperty("kind");
    expect(d).not.toHaveProperty("event_id");
  });
});

describe("pushPostenLesen", () => {
  it("wirft nie und setzt Vorgaben", () => {
    expect(pushPostenLesen(null)).toEqual([]);
    expect(pushPostenLesen([{ art: "a", gruppe: 3 }])).toEqual([
      {
        art: "a", gruppe: "", titel: "", text: "", angelegt_am: "",
        betrifft_name: null, betrifft_vorname: null, veranstaltung_id: null, belegung_id: null,
      },
    ]);
  });
});
