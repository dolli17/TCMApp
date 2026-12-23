import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { funktion } from "./geld-testhilfe";
import {
  KONTO_LOESCHEN_BESTAETIGUNG_FALSCH, KONTO_LOESCHEN_LAEUFT_NOCH, KONTO_LOESCHEN_TEXT, kontoLoeschenPruefen, KUENDIGUNG_GRUND_ZU_LANG,
  KUENDIGUNG_TEXT, kuendigungPruefen, kuendigungStand,
} from "./kontoloeschung";
import { meinProfilLesen } from "./profil";

/** mein_profil.json: anna@tcm.local vom lokalen Stack (siehe profil.test.ts). */
const beispiel = (name: string): unknown =>
  JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), "beispiele", `${name}.json`), "utf-8"));

describe("kuendigungPruefen", () => {
  it("leer heisst kein Grund", () => {
    expect(kuendigungPruefen("")).toEqual({ ok: true, grund: null });
    expect(kuendigungPruefen("   ")).toEqual({ ok: true, grund: null });
    expect(kuendigungPruefen(null)).toEqual({ ok: true, grund: null });
  });

  it("schneidet Leerraum ab, 500 Zeichen gehen, 501 nicht", () => {
    expect(kuendigungPruefen("  Umzug  ")).toEqual({ ok: true, grund: "Umzug" });
    expect(kuendigungPruefen("x".repeat(500)).ok).toBe(true);
    expect(kuendigungPruefen("x".repeat(501))).toEqual({ ok: false, meldung: KUENDIGUNG_GRUND_ZU_LANG });
  });

  it("Grenze und Satz wie kuendigen()", () => {
    const sql = funktion("public.kuendigen")!;
    expect(sql).toContain("char_length(v_grund) > 500");
    expect(sql).toContain(`'${KUENDIGUNG_GRUND_ZU_LANG}'`);
  });
});

describe("kontoLoeschenPruefen", () => {
  it("der Nachname, ohne Gross- und Kleinschreibung und Leerraum aussen", () => {
    expect(kontoLoeschenPruefen("Aufschlag", "Aufschlag")).toEqual({ ok: true });
    expect(kontoLoeschenPruefen("  aufschlag ", "Aufschlag")).toEqual({ ok: true });
    expect(kontoLoeschenPruefen("AUFSCHLAG", "Aufschlag")).toEqual({ ok: true });
  });

  it("alles andere nicht", () => {
    for (const e of ["", null, undefined, "Aufschla", "Anna Aufschlag"]) {
      expect(kontoLoeschenPruefen(e, "Aufschlag")).toEqual({ ok: false, meldung: KONTO_LOESCHEN_BESTAETIGUNG_FALSCH });
    }
  });

  it("Regel und Satz wie konto_loeschen()", () => {
    const sql = funktion("public.konto_loeschen")!;
    expect(sql).toContain("lower(btrim(coalesce(p_bestaetigung, ''))) <> lower(v_p.nachname)");
    expect(sql).toContain(`'${KONTO_LOESCHEN_BESTAETIGUNG_FALSCH}'`);
  });
});

describe("kuendigungStand", () => {
  const heute = "2026-12-09";
  const m = (ende: string | null, gekuendigt_am: string | null, kuendigung_bestaetigt_am: string | null = null) =>
    ({ ende, gekuendigt_am, kuendigung_bestaetigt_am });

  it("ohne Mitgliedschaft null", () => {
    expect(kuendigungStand(null, heute)).toBeNull();
  });

  it("nicht gekuendigt (echte Antwort von Anna)", () => {
    const p = meinProfilLesen(beispiel("mein_profil"));
    expect(kuendigungStand(p.mitgliedschaft, heute)).toEqual({
      stand: "laeuft", text: "Nicht gekündigt", zuruecknehmbar: false, kuendbar: true,
    });
  });

  it("eingereicht, auch ohne das Feld kuendigung_bestaetigt_am (heutiger Stand von mein_profil)", () => {
    const p = meinProfilLesen({ mitgliedschaft: { beginn: "2015-04-01", ende: "2026-12-31", gekuendigt_am: "2026-12-01T09:00:00+00:00" } });
    expect(kuendigungStand(p.mitgliedschaft, heute)).toEqual({
      stand: "eingereicht",
      text: "Kündigung zum 31.12.2026 eingereicht, der Vorstand bestätigt sie noch",
      zuruecknehmbar: true,
      kuendbar: false,
    });
  });

  it("vom Vorstand bestaetigt", () => {
    expect(kuendigungStand(m("2026-12-31", "2026-12-01T09:00:00+00:00", "2026-12-03T10:00:00+00:00"), heute)).toEqual({
      stand: "bestaetigt", text: "Kündigung zum 31.12.2026 vom Vorstand bestätigt", zuruecknehmbar: false, kuendbar: false,
    });
  });

  it("ein Ende ohne Kuendigung zaehlt wie bestaetigt", () => {
    expect(kuendigungStand(m("2027-03-31", null), heute)).toEqual({
      stand: "bestaetigt", text: "Mitgliedschaft endet am 31.03.2027", zuruecknehmbar: false, kuendbar: false,
    });
  });

  it("beendet, sobald das Ende vor heute liegt; am letzten Tag noch nicht", () => {
    expect(kuendigungStand(m("2025-12-31", null), heute)?.stand).toBe("beendet");
    expect(kuendigungStand(m("2025-12-31", "2025-11-01T09:00:00+00:00"), heute)).toEqual({
      stand: "beendet", text: "Mitgliedschaft beendet am 31.12.2025", zuruecknehmbar: false, kuendbar: false,
    });
    expect(kuendigungStand(m("2026-12-09", "2026-11-01T09:00:00+00:00"), heute)?.stand).toBe("eingereicht");
    expect(kuendigungStand(m("2026-12-08", "2026-11-01T09:00:00+00:00"), heute)?.stand).toBe("beendet");
  });

  it("nimmt auch ein Date als heute", () => {
    expect(kuendigungStand(m("2026-12-08", null), new Date("2026-12-09T10:00:00Z"))?.stand).toBe("beendet");
  });

  it("zuruecknehmen geht in der Datenbank nur ohne Bestaetigung", () => {
    expect(funktion("public.kuendigung_zuruecknehmen")).toContain("if v_m.kuendigung_bestaetigt_am is not null then");
  });
});

describe("Texte", () => {
  it("die Kuendigung klingt nie erledigt: Knopf und Erfolgsmeldung nennen den Vorstand", () => {
    expect(KUENDIGUNG_TEXT.absenden).toBe("Kündigung einreichen");
    expect(KUENDIGUNG_TEXT.eingereicht).toContain("Der Vorstand bestätigt sie noch");
    expect(KUENDIGUNG_TEXT.erklaerung.join(" ")).toContain("31.12.");
    expect(KUENDIGUNG_TEXT.erklaerung.join(" ")).toContain("zurücknehmen");
  });

  it("die Erklaerung zum Loeschen nennt Konto, Anmeldung fuer App und Web und die Aufbewahrung", () => {
    const e = KONTO_LOESCHEN_TEXT.erklaerung.join(" ");
    expect(e).toContain("Konto und deine Anmeldung für App und Web");
    expect(e).toContain("aufbewahren");
    expect(e).toContain("wenn sie zum Jahresende geendet hat");
  });

  it("das Hindernis 'laeuft noch' steht so in der Datenbank, die Erklaerung passt dazu", () => {
    expect(funktion("private.konto_loeschen_hindernisse")).toContain(`'${KONTO_LOESCHEN_LAEUFT_NOCH}'`);
  });
});
