import { readFile } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";
import { anmelden, NUTZER, PASSWORT, ZAHLERIN } from "./hilfen";
import { forderungAnlegen } from "./verwaltung-hilfen";

/**
 * Die SEPA-Datei Ende zu Ende (T5).
 *
 * Bisher endete der Einzug in den E2E beim Hinweis „Die Datei ist erzeugt“.
 * Ob in der Datei steht, was die Bank einziehen soll, prüften nur die
 * Unit-Tests von pain008.ts gegen selbst gebaute Eingaben. Hier geht es den
 * ganzen Weg: Forderung anlegen, Einzug ankündigen, Datei erzeugen, über den
 * Knopf herunterladen und die XML gegen drei unabhängige Quellen halten - die
 * Rückfrage in der Oberfläche, die Lastschriften des Einzugs in der Datenbank
 * (einzug()) und die festen Testdaten der Zahlerin aus supabase/seed.sql.
 *
 * Im Einzug können neben der Zahlerin weitere offene Forderungen der Art
 * „Sonstiges“ landen (andere Tests lassen welche liegen). Deshalb vergleicht
 * der Test Anzahl und Summe mit Oberfläche und Datenbank, nicht mit festen
 * Zahlen; die Zeile der Zahlerin prüft er wörtlich.
 */

/**
 * Aus supabase/seed.sql: Vera Vorstand (Person 1) hat ein Mandat auf Papier,
 * IBAN mit Bankleitzahl 12345678 und der Nummer der Person als Konto, die
 * Prüfziffer gerechnet wie dort. Seit dem Umbau immer RCUR.
 */
function seedIban(nr: number): string {
  const bban = `12345678${String(nr).padStart(10, "0")}`;
  const pruef = 98 - Number(BigInt(`${bban}131400`) % 97n);
  return `DE${String(pruef).padStart(2, "0")}${bban}`;
}
const ZAHLERIN_BANK = { iban: seedIban(1), sequenz: "RCUR" };

/** Die Kasse als Admin, für Einstellungen und den Blick auf die Posten. */
async function alsAdmin() {
  const supabase = createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    { auth: { persistSession: false } },
  );
  const { error } = await supabase.auth.signInWithPassword({ email: NUTZER.admin, password: PASSWORT });
  expect(error).toBeNull();
  return supabase;
}

/** Prüfsumme nach ISO 13616: (Rest der umgestellten Ziffernfolge) mod 97 = 1. */
function ibanGueltig(iban: string): boolean {
  const umgestellt = iban.slice(4) + iban.slice(0, 4);
  const ziffern = umgestellt.replace(/[A-Z]/g, (b) => String(b.charCodeAt(0) - 55));
  let rest = 0;
  for (const z of ziffern) rest = (rest * 10 + Number(z)) % 97;
  return rest === 1;
}

/** "1.234,50 €" -> 123450 */
function euroZuCent(text: string): number {
  return Math.round(Number(text.replace(/[^\d,]/g, "").replace(",", ".")) * 100);
}

/** "123.45" -> 12345 */
function betragZuCent(text: string): number {
  return Math.round(Number(text) * 100);
}

interface Transaktion {
  endToEnd: string;
  betrag: string;
  waehrung: string;
  mandat: string;
  unterschrieben: string;
  name: string;
  iban: string;
  verwendung: string;
  sequenz: string;
}

interface Datei {
  fehler: string | null;
  namensraum: string;
  kopf: { anzahl: string; summe: string };
  bloecke: {
    anzahl: string;
    summe: string;
    faellig: string;
    sequenz: string;
    glaeubigerIban: string;
    glaeubigerId: string;
  }[];
  transaktionen: Transaktion[];
}

/** Die XML im Browser lesen: DOMParser gibt es dort, in Node nicht. */
async function lies(page: Page, xml: string): Promise<Datei> {
  return page.evaluate((text) => {
    const doc = new DOMParser().parseFromString(text, "application/xml");
    const fehler = doc.getElementsByTagName("parsererror")[0]?.textContent ?? null;
    const alle = (wo: Element | Document, name: string) => [...wo.getElementsByTagNameNS("*", name)];
    const eins = (wo: Element | Document, name: string) => alle(wo, name)[0]?.textContent?.trim() ?? "";
    const kopf = alle(doc, "GrpHdr")[0]!;
    return {
      fehler,
      namensraum: doc.documentElement.namespaceURI ?? "",
      kopf: { anzahl: eins(kopf, "NbOfTxs"), summe: eins(kopf, "CtrlSum") },
      bloecke: alle(doc, "PmtInf").map((b) => ({
        anzahl: eins(b, "NbOfTxs"),
        summe: eins(b, "CtrlSum"),
        faellig: eins(b, "ReqdColltnDt"),
        sequenz: eins(b, "SeqTp"),
        glaeubigerIban: eins(alle(b, "CdtrAcct")[0]!, "IBAN"),
        // Das innerste Id: das äußere umfasst auch SchmeNm ("SEPA").
        glaeubigerId: eins(alle(alle(b, "CdtrSchmeId")[0]!, "Othr")[0]!, "Id"),
      })),
      transaktionen: alle(doc, "PmtInf").flatMap((b) =>
        alle(b, "DrctDbtTxInf").map((t) => ({
          endToEnd: eins(t, "EndToEndId"),
          betrag: eins(t, "InstdAmt"),
          waehrung: alle(t, "InstdAmt")[0]?.getAttribute("Ccy") ?? "",
          mandat: eins(t, "MndtId"),
          unterschrieben: eins(t, "DtOfSgntr"),
          name: eins(alle(t, "Dbtr")[0]!, "Nm"),
          iban: eins(alle(t, "DbtrAcct")[0]!, "IBAN"),
          verwendung: eins(t, "Ustrd"),
          sequenz: eins(b, "SeqTp"),
        })),
      ),
    };
  }, xml);
}

test.describe("SEPA-Datei", () => {
  test("Einzug anlegen, Datei herunterladen: Summe, Anzahl, IBANs, Mandate und Fälligkeit stimmen (T5)", async ({
    page,
    playwright,
  }) => {
    const supabase = await alsAdmin();

    // Die Gläubigerdaten setzt der Seed (sepa.glaeubiger_id, sepa.glaeubiger_iban).
    const einstellung = async (schluessel: string) =>
      String((await supabase.from("einstellungen").select("wert").eq("schluessel", schluessel).maybeSingle()).data?.wert ?? "");
    const glaeubigerIban = (await einstellung("sepa.glaeubiger_iban")).replace(/\s/g, "");
    const glaeubigerId = await einstellung("sepa.glaeubiger_id");
    expect(glaeubigerIban, "Gläubiger-IBAN aus dem Seed").not.toBe("");

    // Eine eigene Forderung mit einem Betrag, den sonst niemand hat.
    const beschreibung = `ZZTest SEPA-Datei ${Date.now().toString().slice(-6)}`;
    await anmelden(page, NUTZER.admin);
    await forderungAnlegen(page, { mitglied: ZAHLERIN, art: "sonstiges", betrag: "23,45", beschreibung });

    // Einzug: nur „Sonstiges“ wählen, Tag merken, Rückfrage mit Anzahl und Summe lesen
    await page.goto("/admin/finanzen/einzuege/neu");
    for (const box of await page.getByRole("checkbox").all()) {
      if (await box.isChecked()) await box.uncheck();
    }
    await page.getByRole("checkbox", { name: /Sonstiges/ }).first().check();
    const tag = await page.getByLabel("Abbuchungstag").inputValue();
    const wer = page.locator("section", { has: page.getByRole("heading", { name: "Wer ist dabei?" }) });
    await expect(wer.locator(".kachel.gruen")).toContainText("Lastschrift", { timeout: 20_000 });

    await expect(wer).toHaveAttribute("aria-busy", "false");
    const betraege = await wer.getByRole("list", { name: "Ausnahmen" }).locator(".betrag").allTextContents();
    if (betraege.length) {
      const gesamt = await wer.locator(".kachel.gelb small").innerText();
      expect(euroZuCent(gesamt)).toBe(betraege.reduce((summe, betrag) => summe + euroZuCent(betrag), 0));
    } else {
      await expect(wer.locator(".kachel.grau")).toContainText("0");
    }

    await page.getByRole("button", { name: "Ankündigen und Einzug anlegen" }).click();
    const rueckfrage = page.getByRole("dialog", { name: "Rückfrage" });
    const frage = (await rueckfrage.textContent()) ?? "";
    const treffer = /(\d+) Lastschrift(?:en)?, ([\d.]+,\d\d)\s€/.exec(frage);
    expect(treffer, `Rückfrage: ${frage}`).not.toBeNull();
    const angekuendigt = { anzahl: Number(treffer![1]), summe: euroZuCent(treffer![2]!) };

    await rueckfrage.getByRole("button", { name: "Ja, ankündigen" }).click();
    await page.waitForURL(/\/admin\/finanzen\/einzuege\/[0-9a-f-]{36}$/, { timeout: 20_000 });
    const laufId = new URL(page.url()).pathname.split("/").pop()!;

    // Datei erzeugen und über den Knopf herunterladen, wie die Kasse es tut
    await page.getByRole("button", { name: "Bankdatei erzeugen" }).click();
    await rueckfrage.getByRole("button", { name: "Ja, Bankdatei erzeugen" }).click();
    await expect(page.locator(".hinweis.erfolg").last()).toContainText("Die Datei ist erzeugt", { timeout: 20_000 });

    const [download] = await Promise.all([
      page.waitForEvent("download"),
      page.getByRole("link", { name: "Bankdatei herunterladen" }).click(),
    ]);
    expect(download.suggestedFilename()).toMatch(/\.xml$/);
    const xml = await readFile((await download.path())!, "utf8");
    const datei = await lies(page, xml);

    // Wohlgeformt, richtiges Format
    expect(datei.fehler).toBeNull();
    expect(datei.namensraum).toMatch(/^urn:iso:std:iso:20022:tech:xsd:pain\.008\.001\.\d\d$/);

    // Anzahl und Summe: Kopf, Blöcke und Zeilen stimmen untereinander ...
    const zeilen = datei.transaktionen;
    const zeilenSumme = zeilen.reduce((s, t) => s + betragZuCent(t.betrag), 0);
    expect(Number(datei.kopf.anzahl)).toBe(zeilen.length);
    expect(betragZuCent(datei.kopf.summe)).toBe(zeilenSumme);
    expect(datei.bloecke.reduce((s, b) => s + Number(b.anzahl), 0)).toBe(zeilen.length);
    expect(datei.bloecke.reduce((s, b) => s + betragZuCent(b.summe), 0)).toBe(zeilenSumme);

    // ... mit der Rückfrage beim Ankündigen ...
    expect(zeilen.length).toBe(angekuendigt.anzahl);
    expect(zeilenSumme).toBe(angekuendigt.summe);

    // ... und mit den Lastschriften des Einzugs in der Datenbank (einzug()).
    const { data: einzug, error: einzugFehler } = await supabase.rpc("einzug", { p_id: laufId });
    expect(einzugFehler).toBeNull();
    const lastschriften = ((einzug as { lastschriften?: unknown[] } | null)?.lastschriften ?? []) as {
      kennung: string; betrag_cent: number; mandatsreferenz: string; stand: string; zahler: string;
    }[];
    const geplant = lastschriften.filter((l) => l.stand !== "verworfen");
    expect(geplant).toHaveLength(zeilen.length);
    const nachId = new Map(zeilen.map((t) => [t.endToEnd, t]));
    expect(nachId.size, "EndToEndIds sind eindeutig").toBe(zeilen.length);
    for (const l of geplant) {
      const t = nachId.get(l.kennung);
      expect(t, `Lastschrift ${l.kennung} fehlt in der Datei`).toBeTruthy();
      expect(betragZuCent(t!.betrag)).toBe(l.betrag_cent);
      expect(t!.mandat).toBe(l.mandatsreferenz);
      expect(t!.unterschrieben).toMatch(/^\d{4}-\d{2}-\d{2}$/);
      expect(t!.sequenz, `Sequenztyp von ${t!.name}`).toBe("RCUR");
    }

    // Jede Zeile: Euro, gültige IBAN, Mandat; jeder Block: Tag und Gläubiger
    for (const t of zeilen) {
      expect(t.waehrung).toBe("EUR");
      expect(t.iban, `IBAN von ${t.name}`).toMatch(/^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$/);
      expect(ibanGueltig(t.iban), `Prüfsumme der IBAN von ${t.name}`).toBe(true);
      expect(t.mandat).not.toBe("");
    }
    for (const b of datei.bloecke) {
      expect(b.faellig).toBe(tag);
      expect(b.glaeubigerIban).toBe(glaeubigerIban);
      expect(b.glaeubigerId).toBe(glaeubigerId);
    }

    // Die Zeile der Zahlerin: Bankverbindung aus dem Seed. Im Betrag stecken
    // auch ihre übrigen offenen Forderungen dieser Art, deshalb mindestens 23,45.
    const eigene = zeilen.filter((t) => t.name === ZAHLERIN);
    expect(eigene).toHaveLength(1);
    expect(eigene[0]).toMatchObject({ waehrung: "EUR", iban: ZAHLERIN_BANK.iban, sequenz: ZAHLERIN_BANK.sequenz });
    expect(betragZuCent(eigene[0]!.betrag)).toBeGreaterThanOrEqual(2345);
    const ihre = geplant.find((l) => l.kennung === eigene[0]!.endToEnd);
    expect(eigene[0]!.mandat).toBe(ihre?.mandatsreferenz);

    // Ohne Anmeldung gibt es die Datei nicht, auch mit bekannter Adresse.
    const fremd = await playwright.request.newContext({ baseURL: test.info().project.use.baseURL });
    const ohneAnmeldung = await fremd.get(`/admin/finanzen/einzuege/${laufId}/datei`, { maxRedirects: 0 });
    expect(ohneAnmeldung.status()).not.toBe(200);
    expect(await ohneAnmeldung.text()).not.toContain(ZAHLERIN_BANK.iban);
    await fremd.dispose();
  });
});
