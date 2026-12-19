import { KEIN_MANDAT_TEXT } from "@tcm/core";
import { expect, test } from "vitest";
import { ohneMandatHinweis } from "./konto";

/**
 * Jede Person zahlt selbst (TCM-129): Der Hinweis hängt nur am eigenen
 * Mandat und an den eigenen Posten, nicht am Alter. Darum braucht er auch
 * kein geladenes Profil (TCM-128, Mandatshinweis ohne Profil).
 */
const eingabe = (mandat: { data: unknown; error: unknown }, stand = "offen") => ({
  mandat,
  forderungen: [{ stand }],
  getraenkeLaufendCents: 0,
});
const ohne = { data: { mandat: null, braucht_mandat: true }, error: null };

test("ohne Mandat mit offenem Posten: der Knopf, für Kinder und Erwachsene gleich", () => {
  expect(ohneMandatHinweis(eingabe(ohne))).toEqual({ text: KEIN_MANDAT_TEXT, knopf: true });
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
