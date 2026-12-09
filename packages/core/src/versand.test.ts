/**
 * Gleichstand der Gruppen und Titel in benachrichtigungen.ts, mailvorlage.ts
 * und pushvorlage.ts. Die Vorlagen laufen in Deno ohne Importe und führen die
 * Gruppen deshalb selbst; dieser Test hält die drei Listen und den Katalog
 * in den Migrationen gleich.
 */
import { describe, expect, it } from "vitest";
import { BENACHRICHTIGUNGS_GRUPPEN, benachrichtigungTitel } from "./benachrichtigungen";
import { MAIL_GRUPPEN, postenTitel } from "./mailvorlage";
import { PUSH_SAMMELTITEL, pushTitel } from "./pushvorlage";
import { katalogGruppen } from "./versand-testhilfe";

describe("Gruppen im Versand", () => {
  const katalog = katalogGruppen().sort();

  it("dieselben fünf Gruppen in Katalog, Oberfläche, Mail und Push", () => {
    expect(katalog).toHaveLength(5);
    expect(Object.keys(BENACHRICHTIGUNGS_GRUPPEN).sort()).toEqual(katalog);
    expect(Object.keys(MAIL_GRUPPEN).sort()).toEqual(katalog);
    expect(Object.keys(PUSH_SAMMELTITEL).sort()).toEqual(katalog);
  });

  it("Mail und Oberfläche führen je Gruppe ohne Veranstaltung an dasselbe Ziel", () => {
    for (const g of katalog as (keyof typeof MAIL_GRUPPEN)[]) {
      expect(MAIL_GRUPPEN[g].pfad).toBe(BENACHRICHTIGUNGS_GRUPPEN[g].web.href);
    }
  });

  it("der Titel mit betrifft_name ist überall derselbe", () => {
    for (const n of [
      { titel: "T", betrifft_name: "Kai" },
      { titel: "T", betrifft_name: null },
      { titel: "T", betrifft_name: " " },
      { titel: "T" },
    ]) {
      expect(postenTitel(n)).toBe(benachrichtigungTitel(n));
      expect(pushTitel(n)).toBe(benachrichtigungTitel(n));
    }
  });
});
