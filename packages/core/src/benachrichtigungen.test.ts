import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  BENACHRICHTIGUNGS_GRUPPEN, benachrichtigungTitel, groupNotifications, notificationSymbol, notificationWebZiel,
  notificationZiel, STORNO_ARTEN, type Benachrichtigung,
} from "./benachrichtigungen";
import { katalog, katalogGruppen } from "./versand-testhilfe";

/**
 * Die Beispiele unter beispiele/meine_benachrichtigungen*.json sind echte
 * Antworten von public.meine_benachrichtigungen(), geholt vom lokalen Stack
 * mit den Konten aus supabase/seed.sql (Passwort nur lokal):
 *
 *   meine_benachrichtigungen.json         anna@tcm.local   (Anna, eigene Nachrichten)
 *   meine_benachrichtigungen-eltern.json  eltern@tcm.local (Eva Elternteil, eine
 *                                         Nachricht betrifft Lina)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): Benachrichtigung[] =>
  JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8")) as Benachrichtigung[];

describe("BENACHRICHTIGUNGS_GRUPPEN", () => {
  it("Bezeichnung, Symbol und Ziel je Gruppe", () => {
    expect(BENACHRICHTIGUNGS_GRUPPEN).toEqual({
      buchung: { bezeichnung: "Buchungen", symbol: "platz", web: { href: "/plan/meine", text: "Meine Buchungen" } },
      veranstaltung: {
        bezeichnung: "Veranstaltungen",
        symbol: "glocke",
        web: { href: "/verein/veranstaltungen", text: "Veranstaltungen" },
      },
      geld: { bezeichnung: "Konto", symbol: "geld", web: { href: "/konto", text: "Zum Konto" } },
      mitgliedschaft: { bezeichnung: "Mitgliedschaft", symbol: "person", web: { href: "/konto", text: "Zum Konto" } },
      verwaltung: { bezeichnung: "Verwaltung", symbol: "glocke", web: { href: "/admin", text: "Zur Verwaltung" } },
    });
  });

  it("jede Gruppe des Katalogs hat einen Eintrag, und keiner mehr", () => {
    expect(Object.keys(BENACHRICHTIGUNGS_GRUPPEN).sort()).toEqual(katalogGruppen().sort());
    expect(katalogGruppen()).toHaveLength(5);
  });

  it("jede Art im Katalog nennt eine dieser Gruppen", () => {
    const arten = katalog();
    expect(arten.length).toBeGreaterThan(30);
    for (const a of arten) expect(Object.keys(BENACHRICHTIGUNGS_GRUPPEN)).toContain(a.gruppe);
  });

  it("jede Storno-Art gibt es im Katalog", () => {
    const arten = katalog().map((a) => a.art);
    for (const art of STORNO_ARTEN) expect(arten).toContain(art);
  });
});

describe("notificationSymbol", () => {
  it("nach der Gruppe", () => {
    expect(notificationSymbol({ art: "buchung_eingetragen", gruppe: "buchung" })).toBe("platz");
    expect(notificationSymbol({ art: "veranstaltung_neu", gruppe: "veranstaltung" })).toBe("glocke");
    expect(notificationSymbol({ art: "lastschrift_angekuendigt", gruppe: "geld" })).toBe("geld");
    expect(notificationSymbol({ art: "antrag_angenommen", gruppe: "mitgliedschaft" })).toBe("person");
    expect(notificationSymbol({ art: "antrag_neu", gruppe: "verwaltung" })).toBe("glocke");
  });

  it("die Absagen bekommen storno", () => {
    for (const art of ["buchung_storniert", "buchung_verdraengt", "buchung_ausgetragen"]) {
      expect(notificationSymbol({ art, gruppe: "buchung" })).toBe("storno");
    }
    expect(notificationSymbol({ art: "veranstaltung_abgesagt", gruppe: "veranstaltung" })).toBe("storno");
  });

  it("eine unbekannte Gruppe bekommt die Glocke", () => {
    expect(notificationSymbol({ art: "etwas_neues", gruppe: "mannschaft" })).toBe("glocke");
    expect(notificationSymbol({ art: "etwas_neues", gruppe: null })).toBe("glocke");
    // Kein Prototyp-Schlüssel wird zur Gruppe.
    expect(notificationSymbol({ art: "x", gruppe: "toString" })).toBe("glocke");
  });

  it("englische Präfixe zählen nicht mehr", () => {
    expect(notificationSymbol({ art: "booking_cancelled", gruppe: "verwaltung" })).toBe("glocke");
  });
});

describe("notificationZiel", () => {
  it("führt zur Veranstaltung, in Web und App mit eigenem Pfad", () => {
    expect(notificationZiel({ veranstaltung_id: "e1" })).toEqual({
      web: "/verein/veranstaltungen/e1",
      app: "/verein/veranstaltung/e1",
    });
  });

  it("ohne Veranstaltung nirgends hin", () => {
    expect(notificationZiel({ veranstaltung_id: null })).toBeNull();
    expect(notificationZiel({})).toBeNull();
  });
});

describe("notificationWebZiel", () => {
  it("nach der Tabelle der Gruppen", () => {
    expect(notificationWebZiel({ gruppe: "buchung" })).toEqual({ href: "/plan/meine", text: "Meine Buchungen" });
    expect(notificationWebZiel({ gruppe: "veranstaltung" })).toEqual({
      href: "/verein/veranstaltungen",
      text: "Veranstaltungen",
    });
    expect(notificationWebZiel({ gruppe: "geld" })).toEqual({ href: "/konto", text: "Zum Konto" });
    expect(notificationWebZiel({ gruppe: "mitgliedschaft" })).toEqual({ href: "/konto", text: "Zum Konto" });
    expect(notificationWebZiel({ gruppe: "verwaltung" })).toEqual({ href: "/admin", text: "Zur Verwaltung" });
  });

  it("mit veranstaltung_id zur Veranstaltung, gleich welche Gruppe", () => {
    const ziel = { href: "/verein/veranstaltungen/e1", text: "Zur Veranstaltung" };
    expect(notificationWebZiel({ gruppe: "veranstaltung", veranstaltung_id: "e1" })).toEqual(ziel);
    expect(notificationWebZiel({ gruppe: "verwaltung", veranstaltung_id: "e1" })).toEqual(ziel);
  });

  it("unbekannte Gruppe ohne Veranstaltung: nirgends", () => {
    expect(notificationWebZiel({ gruppe: "mannschaft" })).toBeNull();
  });

  it("gibt keine Tabelle heraus, die man verändern könnte", () => {
    const ziel = notificationWebZiel({ gruppe: "geld" })!;
    ziel.href = "/anders";
    expect(BENACHRICHTIGUNGS_GRUPPEN.geld.web.href).toBe("/konto");
  });
});

describe("benachrichtigungTitel", () => {
  it("ohne betrifft_name der Titel allein", () => {
    expect(benachrichtigungTitel({ titel: "Deine Buchung wurde storniert", betrifft_name: null })).toBe(
      "Deine Buchung wurde storniert",
    );
    expect(benachrichtigungTitel({ titel: "T" })).toBe("T");
    expect(benachrichtigungTitel({ titel: "T", betrifft_name: "  " })).toBe("T");
  });

  it("mit betrifft_name der Name davor", () => {
    expect(benachrichtigungTitel({ titel: "Deine Buchung wurde storniert", betrifft_name: "Kai" })).toBe(
      "Kai: Deine Buchung wurde storniert",
    );
  });
});

describe("echte Antworten von meine_benachrichtigungen", () => {
  it("Anna: eigene Nachrichten, kein Name davor", () => {
    const liste = beispiel("meine_benachrichtigungen");
    expect(liste.map((n) => [n.art, notificationSymbol(n), notificationWebZiel(n)?.href])).toEqual([
      ["lastschrift_angekuendigt", "geld", "/konto"],
      ["veranstaltung_neu", "glocke", "/verein/veranstaltungen"],
      ["buchung_eingetragen", "platz", "/plan/meine"],
    ]);
    // Die Lastschrift trägt die eigene Person als betrifft_id, aber keinen Namen.
    expect(liste.map(benachrichtigungTitel)).toEqual(liste.map((n) => n.titel));
  });

  it("Elternteil: die Nachricht über Lina trägt ihren Vornamen", () => {
    const [lina, eigene] = beispiel("meine_benachrichtigungen-eltern");
    expect([lina!.betrifft_name, lina!.betrifft_vorname]).toEqual(["Lina Elternteil", "Lina"]);
    expect(benachrichtigungTitel(lina!)).toBe("Lina: Du bist als Mitspieler eingetragen");
    expect(benachrichtigungTitel({ ...lina!, betrifft_vorname: null })).toBe("Lina Elternteil: Du bist als Mitspieler eingetragen");
    expect(benachrichtigungTitel(eigene!)).toBe(eigene!.titel);
  });

  it("groupNotifications liest angelegt_am", () => {
    const liste = beispiel("meine_benachrichtigungen");
    const jetzt = new Date(liste[0]!.angelegt_am);
    expect(groupNotifications(liste, jetzt).map((g) => [g.label, g.items.length])).toEqual([
      ["Heute", 2],
      ["Diese Woche", 1],
    ]);
  });
});

describe("groupNotifications", () => {
  // Montag, 28.09.2026, 10:00 in Berlin
  const jetzt = new Date("2026-09-28T08:00:00Z");
  const n = (iso: string) => ({ angelegt_am: iso });

  it("gruppiert nach Kalendertagen in Berlin", () => {
    const g = groupNotifications(
      [
        n("2026-09-28T07:00:00Z"),
        // 00:30 Berlin am 28. - in UTC noch der 27.
        n("2026-09-27T22:30:00Z"),
        n("2026-09-27T10:00:00Z"),
        n("2026-09-23T10:00:00Z"),
        n("2026-09-10T10:00:00Z"),
      ],
      jetzt,
    );
    expect(g.map((x) => [x.label, x.items.length])).toEqual([
      ["Heute", 2], ["Gestern", 1], ["Diese Woche", 1], ["Früher", 1],
    ]);
  });

  it("lässt leere Gruppen weg", () => {
    expect(groupNotifications([n("2026-09-01T10:00:00Z")], jetzt).map((x) => x.label)).toEqual(["Früher"]);
    expect(groupNotifications([], jetzt)).toEqual([]);
  });
});
