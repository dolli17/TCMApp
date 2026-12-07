import { describe, expect, it } from "vitest";
import {
  BENACHRICHTIGUNGS_ARTEN,
  centsAlsEingabe,
  einstellungsEingabeFehler,
  einstellungsText,
  euroEingabeAlsCents,
  listeAusWert,
  listenOptionen,
} from "./einstellungen";

describe("einstellungsText", () => {
  it("nimmt für bekannte Schlüssel den Text aus dem Code", () => {
    const t = einstellungsText({
      key: "work_duty.hourly_rate_cents",
      label: "Stundensatz Arbeitsdienst",
      description: "Platzhalter",
    });
    expect(t.label).toBe("Stundensatz Arbeitsdienst");
    expect(t.art).toBe("euro");
    expect(t.beschreibung).not.toContain("Platzhalter");
  });

  it("fällt für unbekannte Schlüssel auf die Datenbank zurück", () => {
    expect(einstellungsText({ key: "neu.etwas", label: "Etwas", description: "Text" })).toEqual({
      label: "Etwas",
      beschreibung: "Text",
      art: "einfach",
    });
    expect(einstellungsText({ key: "neu.betrag_cents", label: null, description: null }).art).toBe("euro");
  });

  it("zeigt keinen Roh-Schlüssel und keine Cent-Angabe in Label oder Beschreibung", () => {
    for (const key of [
      "booking.display_minutes",
      "booking.guest_fee_cents",
      "sepa.mandate_text_version",
      "sepa.creditor_id",
      "notifications.mail_kinds",
    ]) {
      const t = einstellungsText({ key, label: null, description: null });
      expect(`${t.label} ${t.beschreibung}`).not.toMatch(/[a-z_]+\.[a-z_]+|Cent|Backend|Kommagetrennt/);
    }
  });

  it("nennt bei der Lastschrift die Einschränkungen, die fachlich gelten", () => {
    const text = (key: string) => einstellungsText({ key, label: null, description: null }).beschreibung ?? "";
    // Abgeschlossen werden nur automatisch angelegte Einzüge, bezahlt nur Forderungen ohne Rückläufer.
    expect(text("sepa.return_deadline_days")).toMatch(/automatisch angelegt/);
    expect(text("sepa.return_deadline_days")).toMatch(/ohne Rückläufer/);
    // Eine neue Gläubiger-ID macht die bestehenden Mandate ungültig.
    expect(text("sepa.creditor_id")).toMatch(/eBuSy/);
    expect(text("sepa.creditor_id")).toMatch(/Mandate/);
    // Ob die Ankündigung als E-Mail kommt, hängt an den Benachrichtigungen.
    expect(text("sepa.prenotification_days")).toMatch(/Ankündigung/);
    expect(text("sepa.prenotification_days")).not.toMatch(/E-Mail/);
  });
});

describe("Euro-Eingabe", () => {
  it("zeigt Cent als Euro", () => {
    expect(centsAlsEingabe(1500)).toBe("15,00");
    expect(centsAlsEingabe(5)).toBe("0,05");
    expect(centsAlsEingabe(0)).toBe("0,00");
    expect(centsAlsEingabe("1250")).toBe("12,50");
    expect(centsAlsEingabe(null)).toBe("0,00");
    expect(centsAlsEingabe("x")).toBe("");
  });

  it("rechnet die Eingabe in Cent um", () => {
    expect(euroEingabeAlsCents("15,00")).toBe("1500");
    expect(euroEingabeAlsCents("12,5")).toBe("1250");
    expect(euroEingabeAlsCents("7")).toBe("700");
    expect(euroEingabeAlsCents(" 0,99 ")).toBe("99");
    expect(euroEingabeAlsCents("15,001")).toBeNull();
    expect(euroEingabeAlsCents("abc")).toBeNull();
    expect(euroEingabeAlsCents("")).toBeNull();
  });
});

describe("Listen", () => {
  it("liest die Kommaliste", () => {
    expect(listeAusWert("a, b,,c ")).toEqual(["a", "b", "c"]);
    expect(listeAusWert("")).toEqual([]);
    expect(listeAusWert(3)).toEqual([]);
  });

  it("bietet alle bekannten Arten und behält unbekannte", () => {
    const optionen = listenOptionen("booking_cancelled,neue_art");
    expect(optionen.slice(0, BENACHRICHTIGUNGS_ARTEN.length)).toEqual(BENACHRICHTIGUNGS_ARTEN);
    expect(optionen.at(-1)).toEqual({ kind: "neue_art", label: "neue_art" });
  });

  it("hat für jede Art einen deutschen Namen", () => {
    for (const a of BENACHRICHTIGUNGS_ARTEN) expect(a.label).not.toMatch(/_/);
  });
});

describe("einstellungsEingabeFehler", () => {
  it("lässt gültige Werte durch", () => {
    expect(einstellungsEingabeFehler("integer", "7")).toBeNull();
    expect(einstellungsEingabeFehler("integer", "0")).toBeNull();
    expect(einstellungsEingabeFehler("time", "08:00")).toBeNull();
    expect(einstellungsEingabeFehler("time", "21:30:00")).toBeNull();
    expect(einstellungsEingabeFehler("date", "2026-10-21")).toBeNull();
    expect(einstellungsEingabeFehler("text", "")).toBeNull();
  });

  it("lehnt ab, was set_setting ablehnen würde", () => {
    expect(einstellungsEingabeFehler("integer", "")).toMatch(/ganze Zahl/);
    expect(einstellungsEingabeFehler("integer", "-1")).toMatch(/ganze Zahl/);
    expect(einstellungsEingabeFehler("integer", "1,5")).toMatch(/ganze Zahl/);
    expect(einstellungsEingabeFehler("integer", "99999999999")).toMatch(/ganze Zahl/);
    expect(einstellungsEingabeFehler("time", "25:00")).toMatch(/Uhrzeit/);
    expect(einstellungsEingabeFehler("date", "morgen")).toMatch(/Datum/);
  });
});

describe("Einstellungen des automatischen Einzugs", () => {
  it("Einzug automatisch ist ein Schalter, der Einzugstag eine Auswahl 1. bis 28. des Monats", () => {
    const schalter = einstellungsText({ key: "sepa.auto_collection", label: null, description: null });
    expect(schalter.label).toBe("Einzug automatisch");
    expect(schalter.art).toBe("schalter");
    const tag = einstellungsText({ key: "sepa.collection_day", label: null, description: null });
    expect(tag.label).toBe("Einzugstag");
    expect(tag.art).toBe("auswahl");
    expect(tag.optionen?.map((o) => o.wert)).toEqual(Array.from({ length: 28 }, (_, i) => String(i + 1)));
    expect(tag.optionen?.[14]?.label).toBe("15. des Monats");
    expect(einstellungsText({ key: "sepa.return_deadline_days", label: null, description: null }).label)
      .toBe("Frist für Rückläufer");
  });
});
