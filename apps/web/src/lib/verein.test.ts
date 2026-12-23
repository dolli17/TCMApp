import { expect, test } from "vitest";
import { geplanteStunden, haeufigGewaehlt } from "./verein";

test("Häufig gewählt zählt wiederholte Entnahmen eindeutig angebotener Artikel", () => {
  const karte = ["Tee", "Saft", "Wasser", "Kaffee", "Kaffee"].map((name) => ({ name }));
  const buchungen = ["Tee", "Tee", "Wasser", "Wasser", "Wasser", "Saft", "Kaffee", "Kaffee", "Alt", "Alt"]
    .map((getraenk_name) => ({ getraenk_name, storniert_am: null }));
  expect(haeufigGewaehlt(karte, [...buchungen, { getraenk_name: "Saft", storniert_am: "2026-12-17" }]))
    .toEqual([{ name: "Wasser" }, { name: "Tee" }]);
  expect(haeufigGewaehlt(karte, [])).toEqual([]);
});

test("Geplante Stunden umfassen nur eigene, kommende Zusagen im Berliner Dienstjahr", () => {
  const jetzt = new Date("2026-10-20T10:00:00Z");
  const e = { art: "arbeitseinsatz", mein_stand: "angemeldet", stand: "veroeffentlicht", beginn: "2026-10-23T12:00:00Z", stunden: 3 } as const;
  expect(geplanteStunden([
    e,
    { ...e, mein_stand: "wartend" },
    { ...e, stand: "abgesagt" },
    { ...e, beginn: "2026-10-19T12:00:00Z" },
    { ...e, beginn: "2026-12-31T23:30:00Z" },
  ], 2026, jetzt)).toBe(3);
});
