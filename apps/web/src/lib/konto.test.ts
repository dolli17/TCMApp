import { KEIN_MANDAT_OHNE_FORMULAR_TEXT, KEIN_MANDAT_TEXT } from "@tcm/core";
import { expect, test } from "vitest";
import { abrechnungsAnteile, ohneMandatHinweis } from "./konto";

/**
 * Jede Person zahlt selbst (TCM-129): Der Hinweis hängt nur am eigenen
 * Mandat und an den eigenen Posten, nicht am Alter; das Konto kennt keins
 * (19.12.2026). Den Knopf gibt es nur, wenn das Formular geht (mandat_vorschau).
 */
const VORSCHAU = { data: { moeglich: true, mandatstext: "SEPA-Lastschriftmandat …" }, error: null };
const eingabe = (mandat: { data: unknown; error: unknown }, stand = "offen", vorschau: { data: unknown; error: unknown } = VORSCHAU) => ({
  mandat,
  vorschau,
  forderungen: [{ stand }],
  getraenkeLaufendCents: 0,
});
const ohne = { data: { mandat: null, braucht_mandat: true }, error: null };

test("ohne Mandat mit offenem Posten: der Knopf, wenn das Formular geht", () => {
  expect(ohneMandatHinweis(eingabe(ohne))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
});

test("geht das Formular nicht (keine Gläubigerdaten, Vorschau nicht geladen): der Satz ohne Aufforderung und ohne Knopf", () => {
  expect(KEIN_MANDAT_OHNE_FORMULAR_TEXT).toBe("Kein Mandat, Lastschrifteinzug nicht möglich.");
  const ohneFormular = { text: KEIN_MANDAT_OHNE_FORMULAR_TEXT, knopf: false };
  const ohneGlaeubiger = { data: { moeglich: false, mandatstext: null }, error: null };
  expect(ohneMandatHinweis(eingabe(ohne, "offen", ohneGlaeubiger))).toEqual(ohneFormular);
  expect(ohneMandatHinweis(eingabe(ohne, "offen", { data: null, error: { message: "Netz" } }))).toEqual(ohneFormular);
});

test("gesperrtes Mandat: sein Satz bleibt, ohne Knopf", () => {
  const gesperrt = { data: { mandat: { id: "m1", stand: "gesperrt" }, braucht_mandat: true }, error: null };
  expect(ohneMandatHinweis(eingabe(gesperrt))).toEqual({
    text: "Dein Mandat ist gesperrt, Lastschrifteinzug nicht möglich. Bitte wende dich an den Vorstand.", knopf: false,
  });
});

test("mit aktivem Mandat: kein Hinweis", () => {
  const aktiv = { data: { mandat: { id: "m1", stand: "aktiv" }, braucht_mandat: true }, error: null };
  expect(ohneMandatHinweis(eingabe(aktiv))).toBeNull();
});

test("nichts offen: kein Hinweis", () => {
  expect(ohneMandatHinweis(eingabe(ohne, "bezahlt"))).toBeNull();
});

test("mein_mandat nicht geladen: kein Hinweis, die Karte bleibt wie nach jedem Ladefehler", () => {
  expect(ohneMandatHinweis(eingabe({ data: null, error: { message: "weg" } }))).toBeNull();
});

test("Nur tatsächlich angekündigte Beträge stehen beim Einzugstermin", () => {
  const anteile = abrechnungsAnteile([
    { stand: "ruecklaeufer", betrag_cent: 1350, einzugstag: "2026-10-12" },
    { stand: "im_einzug", betrag_cent: 8000, einzugstag: "2026-12-18" },
    { stand: "bezahlt", betrag_cent: 600, einzugstag: "2026-10-05" },
    { stand: "angekuendigt", betrag_cent: 10000, einzugstag: "2026-12-18" },
  ], 650);
  expect(anteile).toEqual([
    { titel: "Einzug am 18.12.2026", cent: 18000 },
    { titel: "Zurückgebucht", cent: 1350 },
    { titel: "Getränke · läuft noch", cent: 650 },
  ]);
  expect(anteile.reduce((summe, a) => summe + a.cent, 0)).toBe(20000);
});

test("Zwei Termine und ein Posten ohne Termin bleiben getrennt", () => {
  expect(abrechnungsAnteile([
    { stand: "offen", betrag_cent: 500, einzugstag: null },
    { stand: "angekuendigt", betrag_cent: 600, einzugstag: "2027-01-05" },
    { stand: "angekuendigt", betrag_cent: 700, einzugstag: "2026-12-28" },
  ], 0)).toEqual([
    { titel: "Einzug am 28.12.2026", cent: 700 },
    { titel: "Einzug am 05.01.2027", cent: 600 },
    { titel: "Ohne Einzugstermin", cent: 500 },
  ]);
});
