import { describe, expect, it } from "vitest";
import { KEIN_ZUGANG_KONTAKT, keinZugangKontakt, keinZugangText, zugangsGrund, type ZugangsGrund } from "./zugang";

describe("zugangsGrund", () => {
  it.each(["keine_person", "geloescht", "gesperrt", "pausiert", "unbekannt"])("übernimmt %s", (g) => {
    expect(zugangsGrund(g)).toBe(g);
  });

  it.each([null, undefined, "", "admin", "<script>", "archiviert", "ausgetreten"])("macht aus %s unbekannt", (g) => {
    expect(zugangsGrund(g)).toBe("unbekannt");
  });
});

describe("keinZugangText", () => {
  it.each<[ZugangsGrund, string]>([
    ["keine_person", "Zu diesem Konto gehört keine Person im Verein."],
    ["geloescht", "Dieses Konto wurde gelöscht."],
    ["gesperrt", "Der Verein hat deinen Zugang gesperrt."],
    ["pausiert", "Dein Zugang ist im Moment pausiert. Bitte sprich mit deinen Eltern."],
    ["unbekannt", "Mit diesem Konto ist im Moment keine Anmeldung möglich."],
  ])("%s", (grund, satz) => {
    expect(keinZugangText(grund)).toBe(satz);
  });
});

describe("keinZugangKontakt", () => {
  it("ohne Kontakt-Satz, wenn die Eltern pausiert haben", () => {
    expect(keinZugangKontakt("pausiert")).toBeNull();
  });

  it.each<ZugangsGrund>(["keine_person", "geloescht", "gesperrt", "unbekannt"])("%s: an den Vorstand", (grund) => {
    expect(keinZugangKontakt(grund)).toBe(KEIN_ZUGANG_KONTAKT);
  });
});
