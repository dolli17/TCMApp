import { describe, expect, it } from "vitest";
import { KEIN_ZUGANG_KONTAKT, keinZugangText, zugangsGrund, type ZugangsGrund } from "./zugang";

describe("zugangsGrund", () => {
  it.each(["keine_person", "geloescht", "gesperrt", "unbekannt"])("übernimmt %s", (g) => {
    expect(zugangsGrund(g)).toBe(g);
  });

  it.each([null, undefined, "", "admin", "<script>", "archiviert", "ausgetreten", "pausiert"])("macht aus %s unbekannt", (g) => {
    expect(zugangsGrund(g)).toBe("unbekannt");
  });
});

describe("keinZugangText", () => {
  it.each<[ZugangsGrund, string]>([
    ["keine_person", "Zu diesem Konto gehört keine Person im Verein."],
    ["geloescht", "Dieses Konto wurde gelöscht."],
    ["gesperrt", "Der Verein hat deinen Zugang gesperrt."],
    ["unbekannt", "Mit diesem Konto ist im Moment keine Anmeldung möglich."],
  ])("%s", (grund, satz) => {
    expect(keinZugangText(grund)).toBe(satz);
  });
});

describe("KEIN_ZUGANG_KONTAKT", () => {
  it("verweist an den Vorstand", () => {
    expect(KEIN_ZUGANG_KONTAKT).toContain("Vorstand");
  });
});
