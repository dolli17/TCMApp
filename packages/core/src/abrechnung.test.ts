import { describe, expect, it } from "vitest";
import { abrechnungKurz, istOffeneForderung, ruecklastschriftText } from "./abrechnung";

describe("abrechnungKurz", () => {
  const forderungen = [
    { status: "open", amount_cents: 12000 },
    { status: "returned", amount_cents: 500 },
    { status: "settled", amount_cents: 9900 },
    { status: "waived", amount_cents: 300 },
  ];

  it("zählt offene Forderungen und die Getränke des Monats als Posten", () => {
    expect(abrechnungKurz({ fehler: false, forderungen, getraenkeLaufendCents: 930 })).toEqual({
      art: "stand", posten: 3, summeCents: 12000 + 500 + 930, zurueck: 1,
    });
  });

  it("ohne Offenes: kein Posten, Summe null", () => {
    expect(abrechnungKurz({ fehler: false, forderungen: [], getraenkeLaufendCents: 0 })).toEqual({
      art: "stand", posten: 0, summeCents: 0, zurueck: 0,
    });
  });

  it("bei einem Fehler weder Anzahl noch Summe, auch nicht aus den Getränken (TCM-42)", () => {
    // my_charges gescheitert, Getränke im laufenden Monat offen: früher stand
    // hier „Offen · 1 Posten“ mit einer Summe nur aus den Getränken.
    expect(abrechnungKurz({ fehler: true, forderungen: [], getraenkeLaufendCents: 930 })).toEqual({ art: "fehler" });
    expect(abrechnungKurz({ fehler: true, forderungen, getraenkeLaufendCents: 0 })).toEqual({ art: "fehler" });
  });
});

describe("istOffeneForderung", () => {
  it("offen, angekündigt und zurückgebucht sind offen", () => {
    expect(["open", "notified", "returned"].every((status) => istOffeneForderung({ status }))).toBe(true);
    expect(["submitted", "settled", "waived"].some((status) => istOffeneForderung({ status }))).toBe(false);
  });
});

describe("ruecklastschriftText", () => {
  it("sagt, dass die Beträge wieder offen sind", () => {
    expect(ruecklastschriftText(0)).toBeNull();
    expect(ruecklastschriftText(1)).toBe(
      "Eine Lastschrift kam zurück – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.",
    );
    expect(ruecklastschriftText(2)).toMatch(/^2 Lastschriften kamen zurück – die Beträge sind wieder offen\./);
  });
});
