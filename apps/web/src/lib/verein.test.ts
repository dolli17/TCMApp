import { expect, test } from "vitest";
import { haeufigGewaehlt } from "./verein";

test("Häufig gewählt zählt wiederholte Entnahmen eindeutig angebotener Artikel", () => {
  const karte = ["Tee", "Saft", "Wasser", "Kaffee", "Kaffee"].map((name) => ({ name }));
  const buchungen = ["Tee", "Tee", "Wasser", "Wasser", "Wasser", "Saft", "Kaffee", "Kaffee", "Alt", "Alt"]
    .map((getraenk_name) => ({ getraenk_name, storniert_am: null }));
  expect(haeufigGewaehlt(karte, [...buchungen, { getraenk_name: "Saft", storniert_am: "2026-12-17" }]))
    .toEqual([{ name: "Wasser" }, { name: "Tee" }]);
  expect(haeufigGewaehlt(karte, [])).toEqual([]);
});
