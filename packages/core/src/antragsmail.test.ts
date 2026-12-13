import { describe, expect, it } from "vitest";
import { antragsLink, antragsmailHtml, antragsmailText, weitereVornamen } from "./antragsmail";

const LINK = antragsLink("https://tcm.example/", "abc123");

describe("antragsLink", () => {
  it("führt auf die Bestätigungsseite, ohne doppelten Schrägstrich", () => {
    expect(LINK).toBe("https://tcm.example/antrag/bestaetigen?token=abc123");
  });
});

describe("antragsmailHtml", () => {
  it("enthält den Link im Knopf und zum Kopieren", () => {
    const html = antragsmailHtml("Anna", LINK);
    expect(html.match(/antrag\/bestaetigen\?token=abc123/g)).toHaveLength(2);
    expect(html).toContain("Hallo Anna,");
    expect(html).toContain("Antrag bestätigen");
  });

  it("maskiert den Vornamen, er ist ungeprüfte Eingabe", () => {
    const html = antragsmailHtml('<a href="x">Klick</a>', LINK);
    expect(html).not.toContain('<a href="x">');
    expect(html).toContain("&lt;a href=&quot;x&quot;&gt;");
  });

  it("kürzt einen langen Vornamen und kommt ohne aus", () => {
    expect(antragsmailHtml("x".repeat(200), LINK)).toContain(`Hallo ${"x".repeat(50)},`);
    expect(antragsmailHtml(null, LINK)).toContain("<p>Hallo,</p>");
  });
});

describe("antragsmailText", () => {
  it("trägt den Link und die Gültigkeit", () => {
    const text = antragsmailText("Anna", LINK);
    expect(text).toContain(`Antrag bestätigen: ${LINK}`);
    expect(text).toContain("24 Stunden");
    expect(text.startsWith("Hallo Anna,")).toBe(true);
  });
});

describe("Text bei einem und bei mehreren Personen", () => {
  it("eine Person: deinen Antrag, nicht deine Mitgliedschaft", () => {
    const text = antragsmailText("Anna", LINK);
    expect(text).toContain("danke für deinen Antrag beim TC Muckensturm. Bitte bestätige noch, dass");
    expect(text).toContain("Erst dann geht der Antrag an den Vorstand.");
    expect(text).not.toContain("Mitgliedschaft");
  });

  it("nennt die Vornamen der weiteren Personen", () => {
    expect(antragsmailText("Frida", LINK, ["Finn"])).toContain("danke für deinen Antrag beim TC Muckensturm, auch für Finn.");
    expect(antragsmailText("Frida", LINK, ["Finn", "Mia"])).toContain("auch für Finn und Mia.");
    expect(antragsmailHtml("Frida", LINK, ["Finn", "Mia", "Lea"])).toContain("auch für Finn, Mia und Lea.");
  });

  it("maskiert und kürzt auch die weiteren Vornamen; leere fallen weg", () => {
    const html = antragsmailHtml("Frida", LINK, ["<b>Finn</b>", "", "y".repeat(80)]);
    expect(html).toContain("&lt;b&gt;Finn&lt;/b&gt;");
    expect(html).toContain(`und ${"y".repeat(50)}.`);
    expect(antragsmailText("Frida", LINK, ["  "])).toContain("beim TC Muckensturm. Bitte");
  });
});

describe("weitereVornamen", () => {
  it("die Vornamen aus p_daten ohne den Antragsteller", () => {
    expect(weitereVornamen({
      personen: [
        { ist_antragsteller: true, vorname: "Frida" },
        { ist_antragsteller: false, vorname: " Finn " },
        { vorname: "Mia" },
        { vorname: "" },
        "x",
      ],
    })).toEqual(["Finn", "Mia"]);
  });

  it("wirft nie", () => {
    expect(weitereVornamen(null)).toEqual([]);
    expect(weitereVornamen({ personen: "x" })).toEqual([]);
    expect(weitereVornamen({ personen: [{ vorname: 3 }] })).toEqual([]);
  });
});
