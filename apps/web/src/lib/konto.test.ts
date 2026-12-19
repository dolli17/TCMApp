import { KEIN_MANDAT_OHNE_FORMULAR_TEXT, KEIN_MANDAT_TEXT, type Ich } from "@tcm/core";
import { expect, test } from "vitest";
import { ohneMandatHinweis } from "./konto";

const ICH = "00000000-0000-4000-a000-000000000003";
const ich = { person: { id: ICH, vorname: "Clara" } } as unknown as Ich;
/** volljaehrig aus mandat_vorschau; null: die Vorschau ließ sich nicht laden. */
const eingabe = (volljaehrig: boolean | null, zahler: Record<string, unknown>, braucht_mandat = true, moeglich = true) => ({
  ich,
  mandat: { data: { mandat: null, braucht_mandat }, error: null },
  vorschau: volljaehrig === null
    ? { data: null, error: { message: "Netz" } }
    : { data: { moeglich, volljaehrig, mandatstext: "SEPA-Lastschriftmandat …" }, error: null },
  beitrag: { data: { person_id: ICH, zahler }, error: null },
  forderungen: [{ stand: "offen" }],
  getraenkeLaufendCents: 0,
});
const selbst = { person_id: ICH, vorname: "Clara", nachname: "Beispiel", selbst: true, hat_mandat: false };
const eva = { person_id: "00000000-0000-4000-a000-000000000007", vorname: "Eva", nachname: "Elternteil", selbst: false, hat_mandat: false };

test("ohne Mandat: geht das Formular (mandat_vorschau), gibt es den Knopf", () => {
  expect(ohneMandatHinweis(eingabe(true, selbst))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
});

test("geht das Formular nicht (nicht volljährig, nicht möglich, Vorschau nicht geladen): der Satz ohne Aufforderung und ohne Knopf", () => {
  expect(KEIN_MANDAT_OHNE_FORMULAR_TEXT).toBe("Kein Mandat, Lastschrifteinzug nicht möglich.");
  const ohne = { text: KEIN_MANDAT_OHNE_FORMULAR_TEXT, knopf: false };
  expect(ohneMandatHinweis(eingabe(false, selbst))).toEqual(ohne);
  expect(ohneMandatHinweis(eingabe(true, selbst, true, false))).toEqual(ohne);
  expect(ohneMandatHinweis(eingabe(null, selbst))).toEqual(ohne);
});

test("der Hinweis zum Zahler ohne Mandat hängt nicht an der Vorschau", () => {
  const mit = ohneMandatHinweis(eingabe(true, eva, false));
  expect(mit?.knopf).toBe(false);
  expect(ohneMandatHinweis(eingabe(null, eva, false))).toEqual(mit);
});
