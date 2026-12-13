import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  ALLGEMEINER_FEHLER_TEXT, CONSTRAINT_TEXTE, HANDELN_ABGELEHNT_TEXT, PLATZ_BELEGT_TEXT, VERBINDUNGSFEHLER_TEXT,
  isNetworkError, isSlotConflict, istHandelnAbgelehnt, translateDbError,
} from "./errors";

/**
 * translateDbError entscheidet, was ein Mitglied im Fehlerfall zu lesen bekommt.
 * Die Regeln sind still, aber folgenreich - besonders die dritte: eine Meldung
 * aus einer RPC wird nur durchgereicht, wenn sie auf ein Satzzeichen endet.
 * Genau deshalb enden alle raise-exception-Texte in den Migrationen auf einen
 * Punkt. Diese Tests halten den Zusammenhang fest.
 */

const MIGRATIONEN = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..", "supabase", "migrations");
const SQL = readdirSync(MIGRATIONEN)
  .filter((d) => d.endsWith(".sql"))
  .map((d) => readFileSync(join(MIGRATIONEN, d), "utf-8"))
  .join("\n");

describe("CONSTRAINT_TEXTE gegen die Migrationen", () => {
  it.each(Object.keys(CONSTRAINT_TEXTE))("%s steht in supabase/migrations", (name) => {
    // Faellt ein Constraint weg oder wird umbenannt, faellt das hier auf.
    expect(SQL).toMatch(new RegExp(`\\b(constraint|index)\\s+${name}\\b`));
  });

  it("jeder Text ist ein Satz und ohne Fachwort der Datenbank", () => {
    for (const text of Object.values(CONSTRAINT_TEXTE)) {
      expect(text).toMatch(/[.!?]$/);
      expect(text).not.toMatch(/constraint|violates|_/);
    }
  });
});

describe("Wortlaute, die der Kern erkennt, stehen in den Migrationen", () => {
  it.each([PLATZ_BELEGT_TEXT, HANDELN_ABGELEHNT_TEXT])("%s", (satz) => {
    expect(SQL).toContain(`'${satz}'`);
  });
});

describe("translateDbError", () => {
  it.each(Object.entries(CONSTRAINT_TEXTE))("erkennt %s", (name, text) => {
    expect(translateDbError({ message: `duplicate key value violates unique constraint "${name}"`, code: "23505" }))
      .toBe(text);
  });

  it("erkennt einen Constraint auch, wenn er nur in details steht", () => {
    expect(
      translateDbError({ message: "irgendwas", details: "Key (person_id)=(…) conflicts with mitgliedschaften_ohne_ueberschneidung" }),
    ).toBe("Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.");
  });

  it("der Ausschluss gegen Doppelbelegung sagt dasselbe wie die RPC", () => {
    expect(
      translateDbError({
        message: 'conflicting key value violates exclusion constraint "belegungen_keine_ueberschneidung"',
        code: "23P01",
      }),
    ).toBe(PLATZ_BELEGT_TEXT);
  });

  it("reicht eine für Menschen geschriebene RPC-Meldung durch", () => {
    const satz = "Die letzte Person mit vollen Rechten kann die Rolle nicht abgeben.";
    expect(translateDbError({ message: satz, code: "23514" })).toBe(satz);
    expect(translateDbError({ message: HANDELN_ABGELEHNT_TEXT, code: "42501" })).toBe(HANDELN_ABGELEHNT_TEXT);
  });

  it("reicht die Doppelbelegung einer Person durch, ohne sie als belegten Platz zu werten", () => {
    const fehler = { message: "Robin Heinzler spielt zu dieser Zeit schon auf Platz 2.", code: "23514" };
    expect(translateDbError(fehler)).toBe(fehler.message);
    expect(isSlotConflict(fehler)).toBe(false);
  });

  it("reicht eine Meldung ohne Satzzeichen NICHT durch", () => {
    expect(translateDbError({ message: "something went wrong", code: "23514" })).toBe("Die Eingabe verletzt eine Regel.");
  });

  it("roher Text mit violates ohne bekannten Namen ergibt den Text des Codes", () => {
    expect(
      translateDbError({ message: 'new row violates row-level security policy for table "personen".', code: "42501" }),
    ).toBe("Dafür fehlt dir die Berechtigung.");
    expect(
      translateDbError({ message: 'duplicate key value violates unique constraint "members_email_key"', code: "23505" }),
    ).toBe("Dieser Eintrag existiert bereits.");
  });

  it.each([
    ["22023", "Die Eingabe ist ungültig."],
    ["23514", "Die Eingabe verletzt eine Regel."],
    ["P0002", "Der gesuchte Datensatz wurde nicht gefunden."],
    ["42501", "Dafür fehlt dir die Berechtigung."],
    ["23505", "Dieser Eintrag existiert bereits."],
    ["23P01", "Dieser Platz ist zu der Zeit bereits belegt."],
  ])("Code %s", (code, text) => {
    expect(translateDbError({ code })).toBe(text);
  });

  it("zeigt keinen technischen Rohtext ohne bekannten Code", () => {
    expect(
      translateDbError({ message: "Cannot coerce the result to a single JSON object", code: "PGRST116" }),
    ).toBe(ALLGEMEINER_FEHLER_TEXT);
    expect(translateDbError({ message: "permission denied for table personen" })).toBe(ALLGEMEINER_FEHLER_TEXT);
  });

  it("erkennt eine fehlende Verbindung, egal aus welcher Laufzeit", () => {
    for (const message of [
      "TypeError: fetch failed",
      "TypeError: Failed to fetch",
      "NetworkError when attempting to fetch resource.",
      "Load failed",
      "Network request failed",
    ]) {
      expect(translateDbError({ message, details: "", code: "" })).toBe(VERBINDUNGSFEHLER_TEXT);
      expect(isNetworkError({ message })).toBe(true);
    }
    expect(translateDbError({ message: "x", details: "Error: connect ECONNREFUSED 127.0.0.1:54321" })).toBe(
      VERBINDUNGSFEHLER_TEXT,
    );
    expect(isNetworkError({ code: "42501" })).toBe(false);
    expect(isNetworkError(null)).toBe(false);
  });

  it("hat immer etwas zu sagen", () => {
    expect(translateDbError({})).toBe("Unbekannter Fehler.");
    expect(translateDbError(null)).toBe("Unbekannter Fehler.");
  });
});

describe("isSlotConflict", () => {
  it("erkennt die Doppelbuchung am Fehlercode", () => {
    expect(isSlotConflict({ code: "23P01" })).toBe(true);
  });

  it("erkennt sie auch am Satz der Datenbank", () => {
    expect(isSlotConflict({ message: PLATZ_BELEGT_TEXT, code: "23P01" })).toBe(true);
    expect(isSlotConflict({ message: PLATZ_BELEGT_TEXT })).toBe(true);
  });

  it("hält andere Fehler auseinander", () => {
    expect(isSlotConflict({ code: "23505" })).toBe(false);
    expect(isSlotConflict({ message: "Diese Buchung ist bereits voll.", code: "23514" })).toBe(false);
    expect(isSlotConflict(null)).toBe(false);
  });
});

describe("istHandelnAbgelehnt", () => {
  it("erkennt die Ablehnung am Code und am Satz", () => {
    expect(istHandelnAbgelehnt({ message: HANDELN_ABGELEHNT_TEXT, code: "42501" })).toBe(true);
  });

  it("nicht mit vorangestelltem Namen: das ist eine Person im Antrag, nicht der Umschalter", () => {
    expect(istHandelnAbgelehnt({ message: `Kai Elternteil: ${HANDELN_ABGELEHNT_TEXT}`, code: "42501" })).toBe(false);
  });

  it("nicht bei anderen fehlenden Rechten", () => {
    expect(istHandelnAbgelehnt({ message: "Dafür fehlen dir die Rechte.", code: "42501" })).toBe(false);
    expect(istHandelnAbgelehnt({ code: "42501" })).toBe(false);
  });

  it("nicht beim selben Satz mit anderem Code", () => {
    expect(istHandelnAbgelehnt({ message: HANDELN_ABGELEHNT_TEXT, code: "23514" })).toBe(false);
    expect(istHandelnAbgelehnt(null)).toBe(false);
  });
});
