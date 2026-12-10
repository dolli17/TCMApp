import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { funktion } from "./geld-testhilfe";
import { meinProfilLesen } from "./profil";

/**
 * Die Beispiele unter beispiele/ sind echte Antworten von mein_profil() vom
 * lokalen Stack mit den Konten aus supabase/seed.sql, ohne Kopf x-tcm-person:
 *
 *   mein_profil.json        anna@tcm.local    (Mitglied)
 *   mein_profil-ohne.json   eltern@tcm.local  (ohne Mitgliedschaft)
 */
const ordner = join(dirname(fileURLToPath(import.meta.url)), "beispiele");
const beispiel = (name: string): unknown => JSON.parse(readFileSync(join(ordner, `${name}.json`), "utf-8"));

const kaputt: unknown[] = [null, undefined, 42, "text", [], {}];

describe("meinProfilLesen", () => {
  it("Mitglied mit Mitgliedschaft", () => {
    const p = meinProfilLesen(beispiel("mein_profil"));
    expect(p).toEqual({
      id: "00000000-0000-4000-a000-000000000004", vorname: "Anna", nachname: "Aufschlag", titel: null,
      geschlecht: "weiblich", anrede: "frau", geburtsdatum: "1990-01-30", email: "anna@tcm.local",
      telefon: null, mobil: "0170 00000004", strasse: "Teststraße 4", plz: "77777", ort: "Musterstadt",
      land: "DE", staatsangehoerigkeit: null, notfall_name: null, notfall_telefon: null, notfall_beziehung: null,
      lk: null, nuliga_id: null, hat_zugang: true, zugang_pausiert_am: null, minderjaehrig: false, mitglied: true,
      mitgliedschaft: {
        nummer: "4", beginn: "2015-04-01", ende: null, gekuendigt_am: null, kuendigung_bestaetigt_am: null,
        spielrecht: "eigener_verein", spielrecht_seit: null,
      },
    });
  });

  it("Person ohne Mitgliedschaft", () => {
    const p = meinProfilLesen(beispiel("mein_profil-ohne"));
    expect([p.vorname, p.mitglied, p.hat_zugang, p.mitgliedschaft]).toEqual(["Eva", false, true, null]);
  });

  it("liest kuendigung_bestaetigt_am, wenn es kommt", () => {
    const p = meinProfilLesen({ mitgliedschaft: { beginn: "2015-04-01", kuendigung_bestaetigt_am: "2026-11-02T10:00:00+00:00" } });
    expect(p.mitgliedschaft?.kuendigung_bestaetigt_am).toBe("2026-11-02T10:00:00+00:00");
  });

  it("mein_profil() liefert kuendigung_bestaetigt_am (Sammel-Migration, S6)", () => {
    expect(funktion("public.mein_profil")).toContain("'kuendigung_bestaetigt_am', v_m.kuendigung_bestaetigt_am");
  });

  it("liest zugang_pausiert_am (Teil 21, S2)", () => {
    expect(meinProfilLesen({ zugang_pausiert_am: "2026-12-10T09:00:00+00:00" }).zugang_pausiert_am).toBe("2026-12-10T09:00:00+00:00");
    expect(meinProfilLesen({ zugang_pausiert_am: 5 }).zugang_pausiert_am).toBeNull();
    expect(funktion("public.mein_profil")).toContain("'zugang_pausiert_am'");
  });

  it("wirft nie und setzt Vorgaben", () => {
    for (const k of kaputt) {
      const p = meinProfilLesen(k);
      expect([p.id, p.vorname, p.titel, p.hat_zugang, p.mitglied, p.mitgliedschaft]).toEqual(["", "", null, false, false, null]);
    }
    const p = meinProfilLesen({ vorname: 3, titel: 4, mitglied: "ja", mitgliedschaft: [], geschlecht: "neu" });
    expect([p.vorname, p.titel, p.mitglied, p.mitgliedschaft, p.geschlecht]).toEqual(["", null, false, null, "neu"]);
    expect(meinProfilLesen({ mitgliedschaft: { nummer: 9, ende: 1 } }).mitgliedschaft).toEqual({
      nummer: null, beginn: "", ende: null, gekuendigt_am: null, kuendigung_bestaetigt_am: null,
      spielrecht: "", spielrecht_seit: null,
    });
  });
});
