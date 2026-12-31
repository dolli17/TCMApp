import { describe, expect, it } from "vitest";
import { buildPain008, dateiSummen, escapeXml, lastschriftPfad, painNamespace, sepaText } from "./pain008";
import { hasErrors, validateBatch } from "./validation";
import { ibanCheckDigits } from "../iban";
import type { DirectDebitBatch, DebtorItem, Mandate } from "./types";

const HEUTE = new Date("2026-08-03T12:00:00Z");

function iban(bban: string): string {
  return `DE${ibanCheckDigits(bban)}${bban}`;
}

const VEREINS_IBAN = iban("600501010405665356");

function mandat(over: Partial<Mandate> = {}): Mandate {
  return {
    reference: "TCM-00001",
    signedOn: "2025-03-01",
    ...over,
  };
}

function posten(over: Partial<DebtorItem> = {}): DebtorItem {
  return {
    endToEndId: "TCM-2026-0001",
    debtorName: "Max Mustermann",
    debtorIban: iban("370400440532013000"),
    amountCents: 19000,
    remittanceInfo: "Jahresbeitrag 2026",
    mandate: mandat(),
    ...over,
  };
}

function lauf(over: Partial<DirectDebitBatch> = {}): DirectDebitBatch {
  return {
    messageId: "TCM-MSG-2026-01",
    paymentInfoId: "TCM-PMT-2026-01",
    collectionDate: "2026-09-15",
    creationDateTime: "2026-08-03T12:00:00Z",
    creditor: {
      name: "TC Muckensturm e.V.",
      creditorId: "DE98ZZZ09999999999",
      iban: VEREINS_IBAN,
    },
    painVersion: "pain.008.001.08",
    items: [posten()],
    ...over,
  };
}

describe("escapeXml", () => {
  it("ersetzt die fuenf Sonderzeichen", () => {
    expect(escapeXml(`A & B < C > D " E ' F`)).toBe(
      "A &amp; B &lt; C &gt; D &quot; E &apos; F",
    );
  });

  it("laesst Umlaute stehen", () => {
    // Die Datei ist UTF-8, Umlaute brauchen keine Entity.
    expect(escapeXml("Müller-Lüdenscheidt")).toBe("Müller-Lüdenscheidt");
  });
});

describe("sepaText (B27)", () => {
  it("schreibt Umlaute und ß um", () => {
    expect(sepaText("Äpfel Öl Übung ärger öde über Straße")).toBe(
      "Aepfel Oel Uebung aerger oede ueber Strasse",
    );
  });

  it("nimmt Akzente weg und ersetzt Zeichen außerhalb des SEPA-Zeichensatzes", () => {
    expect(sepaText("Café – Gäste & Freunde: 5 € (Juni); \"Fest\"! #2")).toBe(
      "Cafe - Gaeste + Freunde: 5 EUR (Juni) 'Fest' 2",
    );
  });

  it("lässt erlaubte Zeichen stehen", () => {
    const erlaubt = "abc XYZ 0123 / - ? : ( ) . , ' +";
    expect(sepaText(erlaubt)).toBe(erlaubt);
  });
});

describe("buildPain008", () => {
  it("schreibt Namen und Verwendungszweck in den SEPA-Zeichensatz um (B27)", () => {
    const xml = buildPain008(
      lauf({
        creditor: { name: "Tennisclub Mückensturm e.V.", creditorId: "DE98ZZZ09999999999", iban: VEREINS_IBAN },
        items: [posten({ debtorName: "Jürgen Weiß", remittanceInfo: "Gastgebühr 12.05.2026 um 18:00 Uhr auf Platz 1" })],
      }),
      HEUTE,
    );
    expect(xml).toContain("<Nm>Juergen Weiss</Nm>");
    expect(xml).toContain("<Ustrd>Gastgebuehr 12.05.2026 um 18:00 Uhr auf Platz 1</Ustrd>");
    expect(xml).toContain("<Nm>Tennisclub Mueckensturm e.V.</Nm>");
    expect(xml).not.toMatch(/[äöüÄÖÜß]/);
  });

  it("erzeugt eine Datei mit korrektem Namensraum", () => {
    const xml = buildPain008(lauf(), HEUTE);
    expect(xml).toContain(painNamespace("pain.008.001.08"));
    expect(xml).toContain("<CstmrDrctDbtInitn>");
    expect(xml).toContain("<PmtMtd>DD</PmtMtd>");
    expect(xml).toContain("<Cd>CORE</Cd>");
    expect(xml).toContain("<ChrgBr>SLEV</ChrgBr>");
  });

  it("nimmt in der Fassung .02 das Element BIC, in .08 BICFI", () => {
    const mitBic = { bic: "GENODEF1S02" };
    const alt = buildPain008(
      lauf({
        painVersion: "pain.008.001.02",
        creditor: { ...lauf().creditor, ...mitBic },
      }),
      HEUTE,
    );
    const neu = buildPain008(
      lauf({
        painVersion: "pain.008.001.08",
        creditor: { ...lauf().creditor, ...mitBic },
      }),
      HEUTE,
    );

    expect(alt).toContain("<BIC>GENODEF1S02</BIC>");
    expect(alt).not.toContain("<BICFI>");
    expect(neu).toContain("<BICFI>GENODEF1S02</BICFI>");
  });

  it("setzt NOTPROVIDED, wenn keine BIC vorliegt", () => {
    // Bei IBAN-only ist das der vorgesehene Weg.
    const xml = buildPain008(lauf(), HEUTE);
    expect(xml).toContain("<Id>NOTPROVIDED</Id>");
  });

  it("die Kontrollsumme entspricht der Summe der Posten", () => {
    const xml = buildPain008(
      lauf({
        items: [
          posten({ amountCents: 19000, endToEndId: "A", mandate: mandat({ reference: "R1" }) }),
          posten({ amountCents: 9000, endToEndId: "B", mandate: mandat({ reference: "R2" }) }),
          posten({ amountCents: 5, endToEndId: "C", mandate: mandat({ reference: "R3" }) }),
        ],
      }),
      HEUTE,
    );

    // 190,00 + 90,00 + 0,05 = 280,05
    expect(xml).toContain("<CtrlSum>280.05</CtrlSum>");
    expect(xml).toContain("<NbOfTxs>3</NbOfTxs>");
    // Kopf und Zahlungsblock muessen uebereinstimmen.
    expect(xml.match(/<CtrlSum>280\.05<\/CtrlSum>/g)).toHaveLength(2);
    expect(xml.match(/<NbOfTxs>3<\/NbOfTxs>/g)).toHaveLength(2);
  });

  it("schreibt Betraege mit genau zwei Nachkommastellen", () => {
    const xml = buildPain008(lauf({ items: [posten({ amountCents: 5 })] }), HEUTE);
    expect(xml).toContain('<InstdAmt Ccy="EUR">0.05</InstdAmt>');
  });

  it("bringt Sonderzeichen im Namen in den SEPA-Zeichensatz", () => {
    const xml = buildPain008(
      lauf({ items: [posten({ debtorName: "Meyer & Söhne <GmbH>" })] }),
      HEUTE,
    );
    expect(xml).toContain("<Nm>Meyer + Soehne GmbH</Nm>");
    expect(xml).not.toContain("<GmbH>");
  });

  it("entfernt Zeilenumbrueche aus Feldern", () => {
    // Ein Umbruch im Namen wuerde die Datei ungueltig machen.
    const xml = buildPain008(
      lauf({ items: [posten({ debtorName: "Max\nMustermann" })] }),
      HEUTE,
    );
    expect(xml).toContain("<Nm>Max Mustermann</Nm>");
  });

  it("kuerzt den Verwendungszweck auf 140 Zeichen", () => {
    const lang = "x".repeat(200);
    const xml = buildPain008(lauf({ items: [posten({ remittanceInfo: lang })] }), HEUTE);
    const treffer = xml.match(/<Ustrd>(.*?)<\/Ustrd>/)?.[1] ?? "";
    expect(treffer).toHaveLength(140);
  });

  it("uebernimmt Mandatsreferenz und Mandatsdatum unveraendert", () => {
    // Daran haengt die Gueltigkeit der Bestandsmandate: Glaeubiger-ID,
    // Referenz und Datum muessen exakt so bleiben wie im bisherigen Vereinsprogramm.
    const xml = buildPain008(
      lauf({
        items: [posten({ mandate: mandat({ reference: "SEPA-0005", signedOn: "2023-04-11" }) })],
      }),
      HEUTE,
    );
    expect(xml).toContain("<MndtId>SEPA-0005</MndtId>");
    expect(xml).toContain("<DtOfSgntr>2023-04-11</DtOfSgntr>");
    expect(xml).toContain("<Id>DE98ZZZ09999999999</Id>");
  });

  it("normalisiert IBANs mit Leerzeichen", () => {
    const mitLuecken = "DE89 3704 0044 0532 0130 00";
    const xml = buildPain008(lauf({ items: [posten({ debtorIban: mitLuecken })] }), HEUTE);
    expect(xml).toContain("<IBAN>DE89370400440532013000</IBAN>");
  });
});

describe("Abbruchbedingungen", () => {
  it("bricht ohne Glaeubiger-ID ab", () => {
    expect(() =>
      buildPain008(lauf({ creditor: { ...lauf().creditor, creditorId: "" } }), HEUTE),
    ).toThrow(/Gläubiger-Identifikationsnummer fehlt/);
  });

  it("bricht bei ungueltiger IBAN ab", () => {
    expect(() =>
      buildPain008(lauf({ items: [posten({ debtorIban: "DE00000000000000000000" })] }), HEUTE),
    ).toThrow(/ungültig/);
  });

  it("bricht bei doppelter Mandatsreferenz ab", () => {
    // Kommt im uebernommenen Bestand vor.
    expect(() =>
      buildPain008(
        lauf({
          items: [
            posten({ endToEndId: "A", mandate: mandat({ reference: "SEPA-0005" }) }),
            posten({ endToEndId: "B", mandate: mandat({ reference: "SEPA-0005" }) }),
          ],
        }),
        HEUTE,
      ),
    ).toThrow(/mehrfach/);
  });

  it("bricht bei leerem Einzug ab", () => {
    expect(() => buildPain008(lauf({ items: [] }), HEUTE)).toThrow(/keine Lastschrift/);
  });

  it("bricht bei zu langer Kennung ab, statt sie zu kuerzen", () => {
    // Gefunden im ersten echten Durchstich: die Kennung war 45 Zeichen lang,
    // wurde beim Schreiben auf 35 gekuerzt - und zwar am Ende, wo das Mitglied
    // steht. Aus 300 unterscheidbaren Lastschriften wurden 300 mit derselben
    // Kennung, ohne dass irgendetwas fehlgeschlagen waere.
    expect(() =>
      buildPain008(lauf({ items: [posten({ endToEndId: "X".repeat(45) })] }), HEUTE),
    ).toThrow(/35/);
  });

  it("bricht bei Betrag null ab", () => {
    expect(() =>
      buildPain008(lauf({ items: [posten({ amountCents: 0 })] }), HEUTE),
    ).toThrow(/größer als null/);
  });

  it("bricht bei einem Abbuchungstag in der Vergangenheit ab", () => {
    expect(() =>
      buildPain008(lauf({ collectionDate: "2020-01-01" }), HEUTE),
    ).toThrow(/Vergangenheit/);
  });
});

describe("validateBatch", () => {
  it("meldet einen zu langen Verwendungszweck als Warnung, nicht als Fehler", () => {
    const issues = validateBatch(
      lauf({ items: [posten({ remittanceInfo: "x".repeat(200) })] }),
      HEUTE,
    );
    expect(hasErrors(issues)).toBe(false);
    expect(issues.some((i) => i.severity === "warning")).toBe(true);
  });

  it("nennt den Namen des Betroffenen im Befund", () => {
    const issues = validateBatch(
      lauf({ items: [posten({ debtorName: "Erika Beispiel", debtorIban: "DE00" })] }),
      HEUTE,
    );
    expect(issues.some((i) => i.debtorName === "Erika Beispiel")).toBe(true);
  });
});

describe("Sequenztyp und Block (Teil 11, 5.3)", () => {
  it("schreibt einen Zahlungsblock mit RCUR für alle Lastschriften", () => {
    const xml = buildPain008(
      lauf({
        items: [
          posten({ endToEndId: "A", mandate: mandat({ reference: "R1", signedOn: "2026-12-01" }) }),
          posten({ endToEndId: "B", mandate: mandat({ reference: "R2" }) }),
        ],
      }),
      HEUTE,
    );
    expect(xml.match(/<PmtInf>/g)).toHaveLength(1);
    expect(xml.match(/<SeqTp>RCUR<\/SeqTp>/g)).toHaveLength(1);
    expect(xml).not.toMatch(/FRST|OOFF|FNAL/);
  });
});

describe("BIC des Gläubigers (Teil 9, 1.4)", () => {
  it.each(["pain.008.001.08", "pain.008.001.02"] as const)("%s: mit BIC im Element, ohne BIC der Zweig NOTPROVIDED", (v) => {
    const tag = v === "pain.008.001.02" ? "BIC" : "BICFI";
    const mit = buildPain008(lauf({ painVersion: v, creditor: { ...lauf().creditor, bic: "GENODEF1S02" } }), HEUTE);
    expect(mit).toContain(`<${tag}>GENODEF1S02</${tag}>`);
    const ohne = buildPain008(lauf({ painVersion: v }), HEUTE);
    expect(ohne).not.toMatch(/<BICFI>|<BIC>/);
    expect(ohne).toContain("<CdtrAgt>\n        <FinInstnId>\n          <Othr>\n            <Id>NOTPROVIDED</Id>");
    for (const xml of [mit, ohne]) {
      expect(xml).not.toContain("<BICFI>NOTPROVIDED</BICFI>");
      expect(xml).not.toContain("<BIC>NOTPROVIDED</BIC>");
    }
  });
});

describe("validateBatch: jede verbliebene Prüfung", () => {
  const fehler = (b: DirectDebitBatch) => validateBatch(b, HEUTE).filter((i) => i.severity === "error").map((i) => i.message);

  it("ein gültiger Einzug hat keinen Befund", () => {
    expect(validateBatch(lauf(), HEUTE)).toEqual([]);
  });

  it("Gläubiger: ID fehlt, ID im falschen Format, Name fehlt, IBAN ungültig", () => {
    expect(fehler(lauf({ creditor: { ...lauf().creditor, creditorId: " " } }))[0]).toMatch(/Gläubiger-Identifikationsnummer fehlt/);
    expect(fehler(lauf({ creditor: { ...lauf().creditor, creditorId: "XYZ" } }))).toEqual(["Die Gläubiger-ID „XYZ“ hat kein gültiges Format."]);
    expect(fehler(lauf({ creditor: { ...lauf().creditor, name: "" } }))).toEqual(["Der Name des Zahlungsempfängers fehlt."]);
    expect(fehler(lauf({ creditor: { ...lauf().creditor, iban: "DE00" } }))).toEqual(["Die IBAN des Vereinskontos ist ungültig."]);
  });

  it("Kopf: Nachrichtenkennung fehlt, zu lang, falsche Zeichen", () => {
    expect(fehler(lauf({ messageId: "" }))).toEqual(["Die Nachrichtenkennung fehlt."]);
    expect(fehler(lauf({ messageId: "M".repeat(36) }))[0]).toMatch(/länger als 35/);
    expect(fehler(lauf({ paymentInfoId: "P#1" }))[0]).toMatch(/Zeichen, die die Bank nicht annimmt/);
  });

  it("Abbuchungstag: ungültig oder vergangen", () => {
    expect(fehler(lauf({ collectionDate: "morgen" }))).toEqual(["Der Abbuchungstag ist ungültig."]);
    expect(fehler(lauf({ collectionDate: "2026-08-02" }))).toEqual(["Der Abbuchungstag liegt in der Vergangenheit."]);
    expect(fehler(lauf({ collectionDate: "2026-08-03" }))).toEqual([]);
  });

  it("Lastschrift: Betrag, Cent, IBAN, Name", () => {
    expect(fehler(lauf({ items: [posten({ amountCents: -1 })] }))).toEqual(["Der Betrag muss größer als null sein."]);
    expect(fehler(lauf({ items: [posten({ amountCents: 10.5 })] }))).toEqual(["Der Betrag muss ganzzahlig in Cent vorliegen."]);
    expect(fehler(lauf({ items: [posten({ debtorIban: "DE00" })] }))).toEqual(["Die IBAN von Max Mustermann ist ungültig."]);
    expect(fehler(lauf({ items: [posten({ debtorName: " " })] }))).toEqual(["Der Name des Kontoinhabers fehlt."]);
    // In der Datei bliebe nichts übrig: kein leeres <Nm>, sondern ein Fehler.
    expect(fehler(lauf({ items: [posten({ debtorName: "ØŁĐ" })] })))
      .toEqual(["Der Kontoinhaber „ØŁĐ“ enthält keine Zeichen, die die Bank annimmt."]);
    expect(fehler(lauf({ items: [posten({ debtorName: "Łukasz Øst" })] }))).toEqual([]);
  });

  it("Mandat: Referenz fehlt, zu lang, falsche Zeichen, Datum ungültig", () => {
    expect(fehler(lauf({ items: [posten({ mandate: mandat({ reference: "" }) })] }))).toEqual(["Die Mandatsreferenz fehlt."]);
    expect(fehler(lauf({ items: [posten({ mandate: mandat({ reference: "R".repeat(36) }) })] }))[0]).toMatch(/länger als 35/);
    expect(fehler(lauf({ items: [posten({ mandate: mandat({ reference: "TCM_1" }) })] }))[0]).toMatch(/nicht annimmt/);
    expect(fehler(lauf({ items: [posten({ mandate: mandat({ signedOn: "gestern" }) })] }))).toEqual([
      "Das Datum des Mandats von Max Mustermann ist ungültig.",
    ]);
  });

  it("Leerzeichen in der Mandatsreferenz sind erlaubt und kommen so in die Datei", () => {
    const b = lauf({ items: [posten({ mandate: mandat({ reference: "TCM 2019 017" }) })] });
    expect(fehler(b)).toEqual([]);
    expect(buildPain008(b, HEUTE)).toContain("<MndtId>TCM 2019 017</MndtId>");
  });

  it("Kennung, Nachrichtenkennung und Kennung des Zahlungsblocks bleiben ohne Leerzeichen", () => {
    expect(fehler(lauf({ messageId: "TCM 1" }))[0]).toMatch(/nicht annimmt/);
    expect(fehler(lauf({ paymentInfoId: "TCM PMT" }))[0]).toMatch(/nicht annimmt/);
    expect(fehler(lauf({ items: [posten({ endToEndId: "TCM 1" })] }))[0]).toMatch(/nicht annimmt/);
  });

  it("ein Mandat wird nicht auf Stand und Verfall geprüft, das tut die Datenbank", () => {
    expect(fehler(lauf({ items: [posten({ mandate: mandat({ signedOn: "2015-01-01" }) })] }))).toEqual([]);
  });

  it("Kennung: fehlt, zu lang, falsche Zeichen, doppelt", () => {
    expect(fehler(lauf({ items: [posten({ endToEndId: " " })] }))).toEqual(["Die Kennung fehlt."]);
    expect(fehler(lauf({ items: [posten({ endToEndId: "K".repeat(36) })] }))[0]).toMatch(/36 Zeichen lang/);
    expect(fehler(lauf({ items: [posten({ endToEndId: "TCM_1" })] }))[0]).toMatch(/nicht annimmt/);
    expect(fehler(lauf({
      items: [posten({ endToEndId: "A", mandate: mandat({ reference: "R1" }) }), posten({ endToEndId: "A", mandate: mandat({ reference: "R2" }) })],
    }))).toEqual(["Die Kennung „A“ kommt mehrfach vor."]);
  });

  it("Warnungen: Verwendungszweck zu lang, IBAN des Vereins", () => {
    const w = validateBatch(lauf({ items: [posten({ debtorIban: VEREINS_IBAN })] }), HEUTE);
    expect(w).toEqual([expect.objectContaining({ severity: "warning", message: "Der Zahlungspflichtige hat dieselbe IBAN wie der Verein." })]);
  });
});

describe("dateiSummen", () => {
  it("Summe und Zahl der Lastschriften für einzug_datei_vermerken", () => {
    const b = lauf({
      items: [
        posten({ endToEndId: "A", amountCents: 2850, mandate: mandat({ reference: "R1" }) }),
        posten({ endToEndId: "B", amountCents: 6000, mandate: mandat({ reference: "R2" }) }),
      ],
    });
    expect(dateiSummen(b)).toEqual({ summe_cent: 8850, anzahl: 2 });
    expect(dateiSummen(lauf({ items: [] }))).toEqual({ summe_cent: 0, anzahl: 0 });
  });
});

describe("lastschriftPfad", () => {
  // B7: Der Bucket sepa kennt kein Überschreiben. Scheitert nach dem Ablegen
  // etwas, braucht der nächste Versuch einen eigenen Pfad, sonst lässt sich
  // die Datei nie wieder erzeugen.
  it("legt jeden Versuch unter einem eigenen Pfad ab", () => {
    const a = lastschriftPfad("lauf-1", "TCM-Lastschrift-2026-11-02.xml", "v1");
    const b = lastschriftPfad("lauf-1", "TCM-Lastschrift-2026-11-02.xml", "v2");
    expect(a).not.toBe(b);
  });

  it("bleibt im Ordner des Laufs und behält den Dateinamen", () => {
    expect(lastschriftPfad("lauf-1", "TCM-Lastschrift-2026-11-02.xml", "v1")).toBe(
      "lauf-1/v1/TCM-Lastschrift-2026-11-02.xml",
    );
  });
});
