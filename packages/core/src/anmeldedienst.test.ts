import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  ANMELDEDIENST_AKTIONEN, ANMELDEDIENST_TEXT, anfrageLesen, EINLADEN_HOECHSTENS, istKennung,
  STAND_HOECHSTENS, THEKE_PASSWORT_MIN, thekePasswortPruefen,
} from "./anmeldedienst";

const MIGRATIONEN = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..", "supabase", "migrations");
const SQL = readdirSync(MIGRATIONEN)
  .filter((d) => d.startsWith("2027") && d.endsWith(".sql"))
  .map((d) => readFileSync(join(MIGRATIONEN, d), "utf-8"))
  .join("\n");

const A = "00000000-0000-4000-a000-000000000001";
const B = "00000000-0000-4000-a000-000000000002";
const unvollstaendig = { ok: false, meldung: ANMELDEDIENST_TEXT.unvollstaendig };

function kennungen(n: number): string[] {
  return Array.from({ length: n }, (_, i) => `00000000-0000-4000-a000-${String(i).padStart(12, "0")}`);
}

describe("anfrageLesen: Form und Aktion", () => {
  it.each([null, undefined, "text", 3, [], {}, { aktion: "" }, { aktion: 7 }])("%j ist unvollständig", (json) => {
    expect(anfrageLesen(json)).toEqual(unvollstaendig);
  });

  it("unbekannte und entfallene Aktionen", () => {
    for (const aktion of ["allmacht", "anlegen", "antrag_annehmen", "login_deaktivieren", "loeschen", "einladung_status", "kind_einladen"]) {
      expect(anfrageLesen({ aktion, personId: A })).toEqual({ ok: false, meldung: "Unbekannte Aktion." });
    }
  });

  it("kennt genau sieben Aktionen", () => {
    expect(ANMELDEDIENST_AKTIONEN).toHaveLength(7);
  });
});

describe("anfrageLesen: einladen und stand", () => {
  it("gültig, doppelte fallen weg, klein geschrieben", () => {
    expect(anfrageLesen({ aktion: "einladen", personIds: [A, B, A.toUpperCase()] })).toEqual({
      ok: true,
      anfrage: { aktion: "einladen", personIds: [A, B] },
    });
  });

  it("andere Felder im Körper fallen weg", () => {
    expect(anfrageLesen({ aktion: "einladen", personIds: [A], email: "x@example.com" })).toEqual({
      ok: true,
      anfrage: { aktion: "einladen", personIds: [A] },
    });
  });

  it("einladen: 1 bis 20 Kennungen", () => {
    expect(anfrageLesen({ aktion: "einladen", personIds: [] })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "einladen", personIds: kennungen(EINLADEN_HOECHSTENS) }).ok).toBe(true);
    expect(anfrageLesen({ aktion: "einladen", personIds: kennungen(EINLADEN_HOECHSTENS + 1) })).toEqual(unvollstaendig);
  });

  it("stand: 0 bis 200 Kennungen", () => {
    expect(anfrageLesen({ aktion: "stand", personIds: [] })).toEqual({ ok: true, anfrage: { aktion: "stand", personIds: [] } });
    expect(anfrageLesen({ aktion: "stand", personIds: kennungen(STAND_HOECHSTENS) }).ok).toBe(true);
    expect(anfrageLesen({ aktion: "stand", personIds: kennungen(STAND_HOECHSTENS + 1) })).toEqual(unvollstaendig);
  });

  it.each([
    ["fehlt", {}],
    ["kein Feld", { personIds: A }],
    ["keine UUID", { personIds: [A, "m-1"] }],
    ["falscher Typ", { personIds: [A, 3] }],
  ])("%s", (_, felder) => {
    expect(anfrageLesen({ aktion: "einladen", ...felder })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "stand", ...felder })).toEqual(unvollstaendig);
  });
});

describe("anfrageLesen: eine Person", () => {
  it.each(["einladung_erneut", "passwort_zuruecksetzen"] as const)("%s", (aktion) => {
    expect(anfrageLesen({ aktion, personId: A })).toEqual({ ok: true, anfrage: { aktion, personId: A } });
    expect(anfrageLesen({ aktion })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion, personId: "m-1" })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion, personId: [A] })).toEqual(unvollstaendig);
  });

  it("email_aendern: Adresse getrimmt und klein", () => {
    expect(anfrageLesen({ aktion: "email_aendern", personId: A, email: "  Neu@Example.COM " })).toEqual({
      ok: true,
      anfrage: { aktion: "email_aendern", personId: A, email: "neu@example.com" },
    });
    expect(anfrageLesen({ aktion: "email_aendern", personId: A })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "email_aendern", personId: A, email: "  " })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "email_aendern", personId: A, email: 5 })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "email_aendern", personId: "x", email: "neu@example.com" })).toEqual(unvollstaendig);
  });
});

describe("anfrageLesen: Theke", () => {
  const theke = { aktion: "theke_anlegen", email: " Theke2@TCM.local ", passwort: "lang genug, wirklich", name: " Bar " };

  it("theke_anlegen: Ort ist freiwillig", () => {
    expect(anfrageLesen(theke)).toEqual({
      ok: true,
      anfrage: { aktion: "theke_anlegen", email: "theke2@tcm.local", passwort: "lang genug, wirklich", name: "Bar", ort: null },
    });
    expect(anfrageLesen({ ...theke, ort: " Halle " })).toMatchObject({ ok: true, anfrage: { ort: "Halle" } });
    expect(anfrageLesen({ ...theke, ort: "" })).toMatchObject({ ok: true, anfrage: { ort: null } });
  });

  it("theke_anlegen: das Passwort bleibt, wie es ist", () => {
    expect(anfrageLesen({ ...theke, passwort: "  mit Leerzeichen  " })).toMatchObject({
      ok: true, anfrage: { passwort: "  mit Leerzeichen  " },
    });
  });

  it.each([
    ["ohne Adresse", { email: undefined }],
    ["ohne Namen", { name: "  " }],
    ["ohne Passwort", { passwort: "" }],
    ["Passwort kein Text", { passwort: 123456789012 }],
    ["Ort kein Text", { ort: 3 }],
  ])("theke_anlegen %s", (_, felder) => {
    expect(anfrageLesen({ ...theke, ...felder })).toEqual(unvollstaendig);
  });

  it("theke_passwort", () => {
    expect(anfrageLesen({ aktion: "theke_passwort", geraetId: A, passwort: "x" })).toEqual({
      ok: true, anfrage: { aktion: "theke_passwort", geraetId: A, passwort: "x" },
    });
    expect(anfrageLesen({ aktion: "theke_passwort", geraetId: "g-1", passwort: "x" })).toEqual(unvollstaendig);
    expect(anfrageLesen({ aktion: "theke_passwort", geraetId: A })).toEqual(unvollstaendig);
  });
});

describe("thekePasswortPruefen", () => {
  it("verlangt mindestens 12 Zeichen", () => {
    expect(THEKE_PASSWORT_MIN).toBe(12);
    expect(thekePasswortPruefen("a".repeat(11))).toBe("Das Passwort der Theke braucht mindestens 12 Zeichen.");
    expect(thekePasswortPruefen("a".repeat(12))).toBeNull();
  });

  it("zählt Zeichen, nicht Bytes", () => {
    expect(thekePasswortPruefen("ä".repeat(12))).toBeNull();
    expect(thekePasswortPruefen("😀".repeat(11))).not.toBeNull();
  });
});

describe("istKennung", () => {
  it("nur UUIDs", () => {
    expect(istKennung(A)).toBe(true);
    expect(istKennung(A.toUpperCase())).toBe(true);
    expect(istKennung("m-1")).toBe(false);
    expect(istKennung(`${A} `)).toBe(false);
    expect(istKennung(null)).toBe(false);
  });
});

describe("Sätze, die die Datenbank genauso sagt", () => {
  it("gelöschte Konten wie anmeldung_stand.grund", () => {
    expect(SQL).toContain(`'${ANMELDEDIENST_TEXT.geloescht}'`);
  });
  it("fehlende Adresse wie anmeldung_stand.grund", () => {
    expect(SQL).toContain(`'${ANMELDEDIENST_TEXT.ohneEmail}'`);
  });
  it("fehlende Person wie person_akte und anmeldung_verknuepfen", () => {
    expect(SQL).toContain(`'${ANMELDEDIENST_TEXT.personFehlt}'`);
  });
});
