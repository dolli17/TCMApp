import { describe, expect, it } from "vitest";
import {
  amountSchema,
  emailSchema,
  ibanSchema,
  memberProfileSchema,
  NOTFALL_PAAR_TEXT,
  PROFIL_FELDER,
  PROFIL_GRENZEN,
  profilAenderung,
  uuidSchema,
} from "./schemas";
import { meinProfilLesen } from "./profil";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

/** mein_profil.json: anna@tcm.local, vom lokalen Stack (siehe profil.test.ts). */
const beispiel = (name: string): unknown =>
  JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), "beispiele", `${name}.json`), "utf-8"));

import { Constants } from "./database.types";
import { alleMigrationen, migrationen } from "./geld-testhilfe";

/** Der Block "create table public.personen ( ... );" aus den Migrationen. */
function personenTabelle(): string {
  const sql = migrationen().find((m) => m.sql.includes("create table public.personen ("))!.sql;
  const start = sql.indexOf("create table public.personen (");
  return sql.slice(start, sql.indexOf("\n);", start));
}

const gueltig = {
  vorname: "Anna",
  nachname: "Meier",
  titel: "",
  geschlecht: "weiblich",
  anrede: "frau",
  geburtsdatum: "1990-01-30",
  telefon: "",
  mobil: "0170 1234567",
  strasse: "Bahnhofstr. 20",
  plz: "70376",
  ort: "Stuttgart",
  land: "DE",
  staatsangehoerigkeit: "de",
  notfall_name: "",
  notfall_telefon: "",
  notfall_beziehung: "",
};

const fehler = (eingabe: Record<string, unknown>) => {
  const e = memberProfileSchema.safeParse(eingabe);
  return e.success ? [] : e.error.issues.map((i) => [i.path.join("."), i.message]);
};

describe("memberProfileSchema", () => {
  it("nimmt einen vollstaendigen Datensatz an und schneidet Leerraum ab", () => {
    const e = memberProfileSchema.safeParse({ ...gueltig, vorname: "  Anna  " });
    expect(e.success).toBe(true);
    expect(e.data?.vorname).toBe("Anna");
  });

  it("nimmt nur Vor- und Nachname an, alles andere leer oder null", () => {
    expect(fehler({ vorname: "Anna", nachname: "Meier" })).toEqual([]);
    expect(fehler({ vorname: "Anna", nachname: "Meier", titel: null, geschlecht: "", plz: null })).toEqual([]);
  });

  it("die Felder sind die von private.person_eingabe ohne lk, nuliga_id und email", () => {
    const f = /v_erlaubt text\[\] := array\[([^\]]+)\]/.exec(alleMigrationen().split("private.person_eingabe").at(-1)!)!;
    const db = [...f[1]!.matchAll(/'(\w+)'/g)].map((m) => m[1]);
    expect([...PROFIL_FELDER, "lk", "nuliga_id"]).toEqual(db);
  });

  it("die Grenzen stehen so in den Constraints personen_*_laenge", () => {
    const tabelle = personenTabelle();
    const db = Object.fromEntries(
      [...tabelle.matchAll(/char_length\((\w+)\) <= (\d+)/g)].map((m) => [m[1], Number(m[2])]),
    );
    for (const [feld, max] of Object.entries(PROFIL_GRENZEN)) expect([feld, db[feld]]).toEqual([feld, max]);
  });

  it.each(Object.entries(PROFIL_GRENZEN))("%s: %i Zeichen gehen, eins mehr nicht", (feld, max) => {
    const genau = { ...gueltig, notfall_name: "N", notfall_telefon: "1", [feld]: "x".repeat(max) };
    expect(fehler(genau)).toEqual([]);
    const zuLang = fehler({ ...genau, [feld]: "x".repeat(max + 1) });
    expect(zuLang).toHaveLength(1);
    expect(zuLang[0]![0]).toBe(feld);
  });

  it("Saetze der Datenbank fuer Vor- und Nachname", () => {
    expect(fehler({ ...gueltig, vorname: "   " })).toEqual([["vorname", "Der Vorname fehlt oder ist zu lang."]]);
    expect(fehler({ ...gueltig, nachname: "" })).toEqual([["nachname", "Der Nachname fehlt oder ist zu lang."]]);
    expect(alleMigrationen()).toContain("'Der Vorname fehlt oder ist zu lang.'");
    expect(alleMigrationen()).toContain("'Der Nachname fehlt oder ist zu lang.'");
  });

  it("Geschlecht und Anrede nur mit den Werten der Enums", () => {
    for (const g of Constants.public.Enums.geschlecht) expect(fehler({ ...gueltig, geschlecht: g })).toEqual([]);
    for (const a of Constants.public.Enums.anrede) expect(fehler({ ...gueltig, anrede: a })).toEqual([]);
    expect(fehler({ ...gueltig, geschlecht: "female" })).toEqual([["geschlecht", "Bitte ein Geschlecht wählen."]]);
    expect(fehler({ ...gueltig, anrede: "none" })).toEqual([["anrede", "Bitte eine Anrede wählen."]]);
    const sql = alleMigrationen();
    expect(sql).toContain("create type public.geschlecht as enum ('weiblich', 'maennlich', 'divers');");
    expect(sql).toContain("create type public.anrede as enum ('frau', 'herr', 'keine');");
  });

  it("Geburtsdatum: Datum, nicht in der Zukunft (personen_geburtsdatum_vergangen)", () => {
    expect(fehler({ ...gueltig, geburtsdatum: "" })).toEqual([]);
    expect(fehler({ ...gueltig, geburtsdatum: "30.01.1990" })).toEqual([["geburtsdatum", "Bitte ein Datum angeben."]]);
    expect(fehler({ ...gueltig, geburtsdatum: "2001-02-29" })).toEqual([["geburtsdatum", "Bitte ein Datum angeben."]]);
    expect(fehler({ ...gueltig, geburtsdatum: "2999-01-01" })).toEqual([
      ["geburtsdatum", "Das Geburtsdatum liegt in der Zukunft."],
    ]);
    expect(alleMigrationen()).toContain("'Das Geburtsdatum liegt in der Zukunft.'");
  });

  it("Staatsangehoerigkeit: zwei Buchstaben, wie personen_staatsangehoerigkeit_format", () => {
    expect(fehler({ ...gueltig, staatsangehoerigkeit: "AT" })).toEqual([]);
    expect(fehler({ ...gueltig, staatsangehoerigkeit: "DEU" })).toEqual([
      ["staatsangehoerigkeit", "Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE."],
    ]);
    expect(alleMigrationen()).toContain("'Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.'");
  });

  it("die Postleitzahl ist nur in der Laenge begrenzt, auch fuer das Ausland", () => {
    expect(fehler({ ...gueltig, plz: "7037" })).toEqual([]);
    expect(fehler({ ...gueltig, plz: "SW1A 1AA", land: "GB" })).toEqual([]);
  });

  describe("Notfallkontakt: beides oder keins", () => {
    it("keins", () => expect(fehler(gueltig)).toEqual([]));
    it("beides", () => expect(fehler({ ...gueltig, notfall_name: "Max", notfall_telefon: "0170 1" })).toEqual([]));
    it("nur der Name: der Fehler haengt am Telefon", () => {
      expect(fehler({ ...gueltig, notfall_name: "Max" })).toEqual([["notfall_telefon", NOTFALL_PAAR_TEXT]]);
    });
    it("nur das Telefon: der Fehler haengt am Namen", () => {
      expect(fehler({ ...gueltig, notfall_telefon: "0170 1", notfall_beziehung: "Vater" })).toEqual([
        ["notfall_name", NOTFALL_PAAR_TEXT],
      ]);
    });
    it("der Satz steht so in der Datenbank", () => {
      expect(alleMigrationen()).toContain(`'${NOTFALL_PAAR_TEXT}'`);
    });
  });
});

describe("profilAenderung", () => {
  const bisher = meinProfilLesen(beispiel("mein_profil"));

  it("nichts geaendert: leeres Objekt", () => {
    expect(profilAenderung({ vorname: "Anna", mobil: "0170 00000004", titel: "" }, bisher)).toEqual({});
  });

  it("nur Geaendertes, leer als null, Leerraum weg, Staatsangehoerigkeit gross", () => {
    expect(profilAenderung(
      { vorname: " Anna ", ort: "Bühl", mobil: "", staatsangehoerigkeit: "de", titel: "Dr." },
      bisher,
    )).toEqual({ ort: "Bühl", mobil: null, staatsangehoerigkeit: "DE", titel: "Dr." });
  });

  it("Felder, die in der Eingabe fehlen, bleiben unberuehrt", () => {
    expect(profilAenderung({ ort: "Bühl" }, bisher)).toEqual({ ort: "Bühl" });
  });

  it("aendert sich ein Notfallfeld, gehen beide mit", () => {
    const mitNotfall = { ...bisher, notfall_name: "Max Aufschlag", notfall_telefon: "0170 9" };
    expect(profilAenderung({ notfall_telefon: "0170 8" }, mitNotfall)).toEqual({
      notfall_name: "Max Aufschlag", notfall_telefon: "0170 8",
    });
    expect(profilAenderung({ notfall_name: "Mia", notfall_telefon: "0170 9" }, mitNotfall)).toEqual({
      notfall_name: "Mia", notfall_telefon: "0170 9",
    });
    expect(profilAenderung({ notfall_name: "", notfall_telefon: "" }, mitNotfall)).toEqual({
      notfall_name: null, notfall_telefon: null,
    });
    expect(profilAenderung({ notfall_beziehung: "Bruder" }, mitNotfall)).toEqual({ notfall_beziehung: "Bruder" });
  });

  it("neuer Notfallkontakt ohne bisherigen", () => {
    expect(profilAenderung({ notfall_name: "Max", notfall_telefon: "0170 1" }, bisher)).toEqual({
      notfall_name: "Max", notfall_telefon: "0170 1",
    });
  });
});

describe("emailSchema", () => {
  it("nimmt eine gewoehnliche Adresse an", () => {
    expect(emailSchema.safeParse("anna.meier@example.org").success).toBe(true);
  });

  it("weist eine Adresse ohne At-Zeichen ab", () => {
    const e = emailSchema.safeParse("anna.meier.example.org");
    expect(e.success).toBe(false);
    expect(e.error?.issues[0]?.message).toBe("Das ist keine gültige E-Mail-Adresse.");
  });

  it("weist eine leere Eingabe ab", () => {
    expect(emailSchema.safeParse("   ").success).toBe(false);
  });
});

describe("ibanSchema", () => {
  it("nimmt eine gueltige IBAN an, auch mit Leerzeichen", () => {
    expect(ibanSchema.safeParse("DE89 3704 0044 0532 0130 00").success).toBe(true);
  });

  it("weist eine IBAN mit vertauschten Ziffern ab", () => {
    const e = ibanSchema.safeParse("DE89370400440532013001");
    expect(e.success).toBe(false);
    expect(e.error?.issues[0]?.message).toContain("nicht gültig");
  });
});

describe("uuidSchema", () => {
  it("nimmt eine Kennung an", () => {
    expect(uuidSchema.safeParse("bab70f7a-d0b8-49dd-9613-46ab5f66e4ab").success).toBe(true);
  });

  it("weist alles andere ab", () => {
    expect(uuidSchema.safeParse("kein-uuid").success).toBe(false);
  });
});

describe("amountSchema", () => {
  it.each(["19", "19,00", "19.50", "0,99"])("nimmt %s an", (wert) => {
    expect(amountSchema.safeParse(wert).success).toBe(true);
  });

  it.each(["19,000", "19€", "abc", "-5"])("weist %s ab", (wert) => {
    expect(amountSchema.safeParse(wert).success).toBe(false);
  });
});
