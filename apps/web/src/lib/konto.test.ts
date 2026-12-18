import { KEIN_MANDAT_TEXT, type Ich } from "@tcm/core";
import { expect, test } from "vitest";
import { ohneMandatHinweis } from "./konto";

const ICH = "00000000-0000-4000-a000-000000000003";
const ich = { person: { id: ICH, vorname: "Clara" } } as unknown as Ich;
const eingabe = (minderjaehrig: boolean | null, zahler: Record<string, unknown>, braucht_mandat = true) => ({
  ich,
  minderjaehrig,
  mandat: { data: { mandat: null, braucht_mandat }, error: null },
  beitrag: { data: { person_id: ICH, zahler }, error: null },
  forderungen: [{ stand: "offen" }],
  getraenkeLaufendCents: 0,
});
const selbst = { person_id: ICH, vorname: "Clara", nachname: "Beispiel", selbst: true, hat_mandat: false };
const eva = { person_id: "00000000-0000-4000-a000-000000000007", vorname: "Eva", nachname: "Elternteil", selbst: false, hat_mandat: false };

test("ohne Mandat: Erwachsene bekommen den Knopf", () => {
  expect(ohneMandatHinweis(eingabe(false, selbst))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
});

test("Alter unbekannt (Profil nicht geladen): kein Satz, der vom Alter abhängt", () => {
  expect(ohneMandatHinweis(eingabe(null, selbst))).toBeNull();
});

test("Alter unbekannt: der Hinweis zum Zahler ohne Mandat bleibt, er lautet für alle gleich", () => {
  const bekannt = ohneMandatHinweis(eingabe(false, eva, false));
  expect(bekannt?.knopf).toBe(false);
  expect(ohneMandatHinweis(eingabe(null, eva, false))).toEqual(bekannt);
});
