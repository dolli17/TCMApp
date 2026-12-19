import { KEIN_MANDAT_TEXT, type Ich } from "@tcm/core";
import { expect, test } from "vitest";
import { ohneMandatHinweis } from "./konto";

const ICH = "00000000-0000-4000-a000-000000000003";
const ich = { person: { id: ICH, vorname: "Clara" } } as unknown as Ich;
/** volljaehrig aus mandat_vorschau; null: die Vorschau ließ sich nicht laden. */
const eingabe = (volljaehrig: boolean | null, zahler: Record<string, unknown>, braucht_mandat = true) => ({
  ich,
  mandat: { data: { mandat: null, braucht_mandat }, error: null },
  vorschau: volljaehrig === null
    ? { data: null, error: { message: "Netz" } }
    : { data: { moeglich: true, volljaehrig, mandatstext: "SEPA-Lastschriftmandat …" }, error: null },
  beitrag: { data: { person_id: ICH, zahler }, error: null },
  forderungen: [{ stand: "offen" }],
  getraenkeLaufendCents: 0,
});
const selbst = { person_id: ICH, vorname: "Clara", nachname: "Beispiel", selbst: true, hat_mandat: false };
const eva = { person_id: "00000000-0000-4000-a000-000000000007", vorname: "Eva", nachname: "Elternteil", selbst: false, hat_mandat: false };

test("ohne Mandat: geht das Formular (mandat_vorschau), gibt es den Knopf", () => {
  expect(ohneMandatHinweis(eingabe(true, selbst))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
});

test("geht das Formular nicht (nicht volljährig oder Vorschau nicht geladen): derselbe Satz ohne Knopf", () => {
  expect(ohneMandatHinweis(eingabe(false, selbst))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: false });
  expect(ohneMandatHinweis(eingabe(null, selbst))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: false });
});

test("kein Satz über das Alter: das Konto kennt keins", () => {
  for (const v of [true, false, null]) expect(ohneMandatHinweis(eingabe(v, selbst))?.text).not.toMatch(/Elternteil/);
});

test("der Hinweis zum Zahler ohne Mandat hängt nicht an der Vorschau", () => {
  const mit = ohneMandatHinweis(eingabe(true, eva, false));
  expect(mit?.knopf).toBe(false);
  expect(ohneMandatHinweis(eingabe(null, eva, false))).toEqual(mit);
});
