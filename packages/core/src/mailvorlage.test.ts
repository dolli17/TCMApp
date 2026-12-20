/**
 * Die Mailvorlage der Edge Function.
 *
 * Der Versand selbst läuft in Deno und lässt sich hier nicht aufrufen — die
 * Vorlage dagegen ist reines TypeScript ohne Laufzeitbindung, und sie ist der
 * Teil mit dem meisten Text: Pluralformen, Escaping, Kürzung. Genau dort
 * entstehen die Fehler, die man erst im Postfach sieht.
 */

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  betreff, fussart, html, mailZiel, postenLesen, postenTitel, text, type Posten,
} from "./mailvorlage";
import { funktion } from "./geld-testhilfe";
import { katalog } from "./versand-testhilfe";

const SITE = "https://tcm.example";

function eintrag(felder: Partial<Posten> = {}): Posten {
  return {
    art: "buchung_verdraengt",
    gruppe: "buchung",
    titel: "Deine Platzbuchung wurde aufgehoben",
    text: "Die Buchung am 12.08.2026 auf Platz 3 fällt aus: Regen.",
    angelegt_am: "2026-08-10T16:30:00.000Z",
    pflichtmail: false,
    betrifft_name: null,
    betrifft_vorname: null,
    veranstaltung_id: null,
    belegung_id: null,
    ...felder,
  };
}

function viele(anzahl: number, felder: Partial<Posten> = {}): Posten[] {
  return Array.from({ length: anzahl }, (_, i) => eintrag({ titel: `Hinweis ${i + 1}`, ...felder }));
}

const lastschrift = eintrag({
  art: "lastschrift_angekuendigt",
  gruppe: "geld",
  titel: "Lastschrift am 15.01.2027",
  text: "Am 15.01.2027 ziehen wir 270,00 Euro von deinem Konto ein.",
  pflichtmail: true,
});
const sommerfest = eintrag({
  art: "veranstaltung_abgesagt",
  gruppe: "veranstaltung",
  titel: "Abgesagt: Sommerfest",
  text: "Sommerfest am 06.11.2026, 19:00 Uhr, fällt aus.",
  veranstaltung_id: "e1",
});
const antrag = eintrag({
  art: "antrag_neu",
  gruppe: "verwaltung",
  titel: "Neuer Mitgliedsantrag",
  text: "Erika Mustermann möchte dem Verein beitreten.",
});
const angenommen = eintrag({
  art: "antrag_angenommen",
  gruppe: "mitgliedschaft",
  titel: "Willkommen im Verein",
  text: "Dein Antrag ist angenommen.",
});

describe("postenLesen", () => {
  it("liest eine echte Zeile (meine_benachrichtigungen hat dieselben Felder wie eintraege)", () => {
    // beispiele/meine_benachrichtigungen-eltern.json: eltern@tcm.local, siehe benachrichtigungen.test.ts
    const datei = join(dirname(fileURLToPath(import.meta.url)), "beispiele", "meine_benachrichtigungen-eltern.json");
    const [lastschrift] = postenLesen(JSON.parse(readFileSync(datei, "utf-8")));
    expect(lastschrift).toEqual({
      art: "lastschrift_angekuendigt",
      gruppe: "geld",
      titel: "Lastschrift am 04.01.2027",
      text: "Am 04.01.2027 ziehen wir 60,00 Euro von deinem Konto ein: Trainingsgruppe Herbst für Kai. Mandat TCM-2026-00006, Gläubiger-ID DE13ZZZ00000012345. Bitte sorge für Deckung.",
      angelegt_am: "2026-12-18T15:34:53.653033+00:00",
      // meine_benachrichtigungen trägt kein pflichtmail; der Leser setzt false.
      pflichtmail: false,
      betrifft_name: null,
      betrifft_vorname: null,
      veranstaltung_id: null,
      belegung_id: null,
    });
  });

  it("wirft nie", () => {
    expect(postenLesen(null)).toEqual([]);
    expect(postenLesen({})).toEqual([]);
    const leer = {
      art: "", gruppe: "", titel: "", text: "", angelegt_am: "", pflichtmail: false,
      betrifft_name: null, betrifft_vorname: null, veranstaltung_id: null, belegung_id: null,
    };
    expect(postenLesen([null, 3, { art: 1, titel: "T", betrifft_name: 5, pflichtmail: "ja" }])).toEqual([
      leer, leer, { ...leer, titel: "T" },
    ]);
  });

  it("liest pflichtmail aus eintraege von mails_abholen", () => {
    expect(postenLesen([{ art: "lastschrift_angekuendigt", pflichtmail: true }])[0]!.pflichtmail).toBe(true);
    expect(postenLesen([{ art: "austritt", pflichtmail: false }])[0]!.pflichtmail).toBe(false);
    expect(postenLesen([{ art: "austritt" }])[0]!.pflichtmail).toBe(false);
    expect(funktion("public.mails_abholen")).toContain("'pflichtmail', a.pflichtmail");
  });
});

describe("postenTitel", () => {
  it("nimmt den Vornamen, sonst den vollen Namen", () => {
    expect(postenTitel({ titel: "T", betrifft_name: "Lina Elternteil", betrifft_vorname: "Lina" })).toBe("Lina: T");
    expect(postenTitel({ titel: "T", betrifft_name: "Lina Elternteil", betrifft_vorname: null })).toBe("Lina Elternteil: T");
    expect(postenTitel({ titel: "T", betrifft_name: null, betrifft_vorname: " " })).toBe("T");
    expect(funktion("public.mails_abholen")).toContain("'betrifft_vorname'");
  });
});

describe("Einleitung, Knopf und Ziel nach Gruppe", () => {
  const fall = (posten: Posten[]) => {
    const h = html(null, posten, SITE);
    const t = text(null, posten, SITE);
    return { h, t, ziel: mailZiel(posten, SITE) };
  };

  it("nur buchung", () => {
    const { h, t, ziel } = fall(viele(2));
    expect(ziel).toEqual({ href: `${SITE}/plan/meine`, knopf: "Meine Buchungen ansehen", kurz: "Meine Buchungen" });
    expect(h).toContain("an deinen Platzbuchungen hat sich etwas geändert:");
    expect(h).toContain("Neues zu deinen Platzbuchungen");
    expect(t).toContain("an deinen Platzbuchungen hat sich etwas geändert:");
    expect(t).toContain(`Meine Buchungen: ${SITE}/plan/meine`);
  });

  it("eine Buchung in der Einzahl", () => {
    const { h, t } = fall([eintrag()]);
    expect(h).toContain("an deiner Platzbuchung hat sich etwas geändert:");
    expect(t).toContain("an deiner Platzbuchung hat sich etwas geändert:");
  });

  it("nur geld", () => {
    const { h, t, ziel } = fall([lastschrift]);
    expect(ziel).toEqual({ href: `${SITE}/konto`, knopf: "Konto ansehen", kurz: "Konto" });
    expect(h).toContain("das betrifft dein Konto beim Verein:");
    expect(h).toContain("Zu deinem Beitragskonto");
    expect(t).toContain(`Konto: ${SITE}/konto`);
  });

  it("nur veranstaltung, eine: Knopf auf ihre Seite", () => {
    const { h, t, ziel } = fall([sommerfest]);
    expect(ziel).toEqual({
      href: `${SITE}/verein/veranstaltungen/e1`,
      knopf: "Veranstaltung ansehen",
      kurz: "Zur Veranstaltung",
    });
    expect(h).toContain("es gibt Neues zu Veranstaltungen im Verein:");
    expect(h).toContain(`href="${SITE}/verein/veranstaltungen/e1"`);
    expect(t).toContain(`Zur Veranstaltung: ${SITE}/verein/veranstaltungen/e1`);
  });

  it("nur veranstaltung, mehrere oder ohne Kennung: auf die Liste", () => {
    const liste = { href: `${SITE}/verein/veranstaltungen`, knopf: "Veranstaltungen ansehen", kurz: "Veranstaltungen" };
    expect(mailZiel([sommerfest, { ...sommerfest, veranstaltung_id: "e2" }], SITE)).toEqual(liste);
    expect(mailZiel([{ ...sommerfest, veranstaltung_id: null }], SITE)).toEqual(liste);
    expect(mailZiel([sommerfest, { ...sommerfest, veranstaltung_id: null }], SITE)).toEqual(liste);
  });

  it("nur mitgliedschaft", () => {
    const { h, ziel } = fall([angenommen]);
    expect(ziel).toEqual({ href: `${SITE}/konto`, knopf: "Konto ansehen", kurz: "Konto" });
    expect(h).toContain("es gibt Neues zu deiner Mitgliedschaft:");
  });

  it("nur verwaltung", () => {
    const { h, t, ziel } = fall([antrag]);
    expect(ziel).toEqual({ href: `${SITE}/admin`, knopf: "Zur Verwaltung", kurz: "Zur Verwaltung" });
    expect(h).toContain("in der Verwaltung gibt es etwas zu tun:");
    expect(h).not.toContain("Platzbuchungen");
    expect(t).toContain(`Zur Verwaltung: ${SITE}/admin`);
  });

  it("gemischt: der allgemeine Satz und die Startseite", () => {
    const { h, t, ziel } = fall([sommerfest, eintrag()]);
    expect(ziel).toEqual({ href: SITE, knopf: "In der App ansehen", kurz: "Zur App" });
    expect(h).toContain("es gibt Neues aus dem Verein:");
    expect(h).toContain("Neues aus dem Verein");
    expect(t).toContain(`Zur App: ${SITE}`);
  });

  it("eine unbekannte Gruppe gilt als gemischt", () => {
    expect(mailZiel([eintrag({ gruppe: "mannschaft" })], SITE).href).toBe(SITE);
    expect(mailZiel([eintrag({ gruppe: "toString" })], SITE).href).toBe(SITE);
  });
});

describe("betreff", () => {
  it("nimmt bei einer einzelnen Nachricht deren eigenen Titel", () => {
    expect(betreff([eintrag()])).toBe("Deine Platzbuchung wurde aufgehoben");
  });

  it("mit betrifft_name der Name davor", () => {
    expect(betreff([eintrag({ betrifft_name: "Kai" })])).toBe("Kai: Deine Platzbuchung wurde aufgehoben");
  });

  it("zählt bei mehreren", () => {
    expect(betreff(viele(3))).toBe("3 Hinweise vom TC Muckensturm");
  });
});

describe("Zeilen", () => {
  it("Titel mit betrifft_name, Text und Zeit", () => {
    const p = [eintrag({ betrifft_name: "Lina Elternteil" })];
    const h = html("Eva", p, SITE);
    expect(h).toContain("<strong>Lina Elternteil: Deine Platzbuchung wurde aufgehoben</strong>");
    expect(h).toContain("Die Buchung am 12.08.2026 auf Platz 3 fällt aus: Regen.");
    expect(h).toContain("10.08., 18:30 Uhr");
    expect(text("Eva", p, SITE)).toContain(
      "- Lina Elternteil: Deine Platzbuchung wurde aufgehoben\n  Die Buchung am 12.08.2026 auf Platz 3 fällt aus: Regen.\n  10.08., 18:30 Uhr",
    );
  });

  it("ohne lesbare Zeit keine kaputte Angabe", () => {
    expect(html(null, [eintrag({ angelegt_am: "" })], SITE)).not.toContain("Invalid");
  });

  it("spricht den Empfänger mit Vornamen an und kommt ohne aus", () => {
    expect(html("Johanna", [eintrag()], SITE)).toContain("Hallo Johanna,");
    const ohne = html(null, [eintrag()], SITE);
    expect(ohne).toContain("Hallo,");
    expect(ohne).not.toContain("null");
  });

  it("kürzt nach 20 Einträgen und sagt, wie viele fehlen", () => {
    const h = html(null, viele(25), SITE);
    expect(h).toContain("… und 5 weitere");
    expect(h.split("<li").length - 1).toBe(20);
    const t = text(null, viele(25), SITE);
    expect(t).toContain("Hinweis 20");
    expect(t).not.toContain("Hinweis 21");
    expect(t).toContain("… und 5 weitere. Alle stehen in der App.");
  });

  it("bei genau 20 kein Rest", () => {
    expect(html(null, viele(20), SITE)).not.toContain("weitere");
  });
});

describe("Maskierung", () => {
  it("maskiert HTML in Titel, Text und betrifft_name", () => {
    const boese = eintrag({
      titel: '<script>alert("hallo")</script>',
      text: "Platz 1 & 2 <b>",
      betrifft_name: "<img src=x>",
    });
    const h = html("<i>Eva</i>", [boese], SITE);
    expect(h).not.toContain("<script>");
    expect(h).not.toContain("<img");
    expect(h).not.toContain("<i>Eva");
    expect(h).toContain("&lt;img src=x&gt;: &lt;script&gt;alert(&quot;hallo&quot;)&lt;/script&gt;");
    expect(h).toContain("Platz 1 &amp; 2 &lt;b&gt;");
    expect(h).toContain("Hallo &lt;i&gt;Eva&lt;/i&gt;,");
  });

  it("im Text nichts maskiert - dort gibt es kein Markup", () => {
    const t = text(null, [eintrag({ text: "Platz 1 & 2" })], SITE);
    expect(t).toContain("Platz 1 & 2");
    expect(t).not.toContain("&amp;");
  });
});

describe("Fußzeile", () => {
  const GEWOEHNLICH =
    "Welche E-Mails du bekommst, stellst du unter Konto → Einwilligungen → E-Mail-Benachrichtigungen ein. In der App stehen immer alle.";
  const PFLICHT = "Diese E-Mail bekommst du immer: Eine Lastschrift müssen wir dir vorher ankündigen.";
  const ZUSATZ = "Die Ankündigung einer Lastschrift kommt immer per E-Mail.";

  it("gewöhnlich", () => {
    expect(fussart([eintrag()])).toBe("gewoehnlich");
    const t = text(null, [eintrag()], SITE);
    expect(t).toContain(GEWOEHNLICH);
    expect(t).not.toContain(ZUSATZ);
    expect(html(null, [eintrag()], SITE)).toContain(
      "Welche E-Mails du bekommst, stellst du unter <em>Konto → Einwilligungen → E-Mail-Benachrichtigungen</em> ein. In der App stehen immer alle.",
    );
  });

  it("richtet sich nach pflichtmail, nicht nach der Art", () => {
    expect(fussart([{ ...lastschrift, pflichtmail: false }])).toBe("gewoehnlich");
    expect(fussart([eintrag({ pflichtmail: true })])).toBe("pflicht");
  });

  it("nur Pflichtmails: ohne Hinweis aufs Abstellen", () => {
    expect(fussart([lastschrift, lastschrift])).toBe("pflicht");
    for (const ausgabe of [text(null, [lastschrift], SITE), html(null, [lastschrift], SITE)]) {
      expect(ausgabe).toContain(PFLICHT);
      expect(ausgabe).not.toContain("Einwilligungen");
    }
  });

  it("gemischt: der gewöhnliche Satz und der Zusatz", () => {
    const p = [lastschrift, eintrag({ art: "mandat_fehlt", gruppe: "geld" })];
    expect(fussart(p)).toBe("gemischt");
    expect(text(null, p, SITE)).toContain(`${GEWOEHNLICH} ${ZUSATZ}`);
    expect(html(null, p, SITE)).toContain(ZUSATZ);
  });

  it("die alte Einwilligung „E-Mails zu Buchungen“ ist weg", () => {
    expect(html(null, [eintrag()], SITE)).not.toContain("E-Mails zu");
    expect(text(null, [eintrag()], SITE)).not.toContain("E-Mails zu");
  });
});

describe("Pflichtmails im Katalog", () => {
  it("die Arten des Katalogs mit pflichtmail sind die, für die der Satz der Fußzeile passt", () => {
    // Der Satz FUSS_PFLICHT spricht von der Lastschrift; kommt eine weitere
    // Pflicht-Art in den Katalog, muss er mitwachsen.
    expect(katalog().filter((a) => a.pflichtmail).map((a) => a.art)).toEqual(["lastschrift_angekuendigt"]);
  });
});
