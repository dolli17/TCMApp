/**
 * Der Bereich "Verein": Getränke, Veranstaltungen und Arbeitsdienst als drei
 * Reiter (docs/design/ios-stil.md, Abschnitt 4; TCM-42).
 *
 * /verein führt auf den zuletzt gewählten Reiter, beim ersten Mal auf die
 * Getränke. Gemerkt wird er in einem Cookie, damit schon der Server weiß,
 * wohin - ohne Umweg über eine leere Seite.
 */

import {
  basketAfterBatch, berlinDay, drinkBatchReport,
  type DrinkBasket, type DrinkBatchResult, type GetraenkekartenZeile, type MitgliedEvent,
} from "@tcm/core";

/** SQLSTATE (auch P0002 mit HTTP 500) und konkrete PostgREST-Absagen sind eindeutig.
 * Ohne Code oder bei einer Störung der Datenbankverbindung bleibt der Ausgang offen. */
export function entnahmeAbgelehnt(code?: string) {
  return /^([0-9A-Z]{5}|PGRST[1-3][0-9]{2})$/.test(code ?? "");
}

/** Pro Getränk eine Anfrage. Nach einem Verbindungsabbruch kann genau eine Antwort fehlen.
 * Diese Position nicht erneut anbieten, bevor die Person den Eintrag geprüft hat. */
export async function korbEintragen(
  positionen: readonly Pick<GetraenkekartenZeile, "id" | "name">[],
  korb: DrinkBasket,
  buchen: (id: string, menge: number) => Promise<{ ok: boolean; meldung: string; id?: string } | null>,
  pruefhinweis: string,
) {
  const ergebnisse: (DrinkBatchResult & { id: string })[] = [];
  const neu: string[] = [];
  let unklar = "";
  for (const { id, name } of positionen) {
    const quantity = korb[id] ?? 0;
    if (unklar) {
      ergebnisse.push({ id, name, quantity, ok: false, message: "Nicht gesendet" });
      continue;
    }
    const antwort = await buchen(id, quantity).catch(() => null);
    if (!antwort) {
      unklar = `Eintrag für ${quantity}× ${name} nicht bestätigt. ${pruefhinweis}`;
      continue;
    }
    if (antwort.ok && antwort.id) neu.push(antwort.id);
    ergebnisse.push({ id, name, quantity, ok: antwort.ok, message: antwort.meldung });
  }
  const bekannt = drinkBatchReport(ergebnisse);
  const bericht = unklar
    ? { ok: false, text: unklar + (ergebnisse.length ? " " + bekannt.text : "") }
    : bekannt;
  return { bericht, neu, rest: basketAfterBatch(ergebnisse), unbestaetigt: Boolean(unklar) };
}

/** Ausblick, keine Gutschrift. Entscheidend für den Fortschritt bleibt mein_arbeitsdienst. */
export function geplanteStunden(
  termine: readonly Pick<MitgliedEvent, "art" | "stand" | "mein_stand" | "beginn" | "stunden">[],
  jahr: number,
  jetzt: Date,
) {
  return termine.reduce((summe, e) => {
    const beginn = new Date(e.beginn);
    return e.art === "arbeitseinsatz" && e.stand === "veroeffentlicht" && e.mein_stand === "angemeldet"
      && beginn > jetzt && berlinDay(beginn).startsWith(`${jahr}-`)
      ? summe + Number(e.stunden ?? 0) : summe;
  }, 0);
}

export type VereinReiter = "getraenke" | "veranstaltungen" | "arbeitsdienst";

export const VEREIN_REITER: readonly { reiter: VereinReiter; label: string }[] = [
  { reiter: "getraenke", label: "Getränke" },
  { reiter: "veranstaltungen", label: "Veranstaltungen" },
  { reiter: "arbeitsdienst", label: "Arbeitsdienst" },
];

export const VEREIN_REITER_COOKIE = "tcm_verein_reiter";

export function alsVereinReiter(wert: string | undefined): VereinReiter {
  return VEREIN_REITER.find((r) => r.reiter === wert)?.reiter ?? "getraenke";
}

/** Die Kategorien der Karte (Enum getraenkekategorie) als Überschrift, wie in iOS. */
const KATEGORIE: Record<string, string> = { getraenk: "Getränke", speise: "Essen & Snacks", sonstiges: "Weiteres" };

/**
 * Die Karte nach Kategorie, in der Reihenfolge der Karte. Gibt es nur eine
 * Kategorie, steht alles unter "Getränkekarte" (wie `GetraenkeAnsicht.abschnitte`
 * in iOS).
 */
export function kartenAbschnitte<T extends { kategorie?: string | null }>(
  karte: readonly T[],
): { titel: string; artikel: T[] }[] {
  const gruppen: { titel: string; artikel: T[] }[] = [];
  for (const a of karte) {
    const titel = KATEGORIE[a.kategorie ?? ""] ?? "Weiteres";
    const gruppe = gruppen.find((g) => g.titel === titel);
    if (gruppe) gruppe.artikel.push(a);
    else gruppen.push({ titel, artikel: [a] });
  }
  if (gruppen.length <= 1) return karte.length === 0 ? [] : [{ titel: "Getränkekarte", artikel: [...karte] }];
  return gruppen;
}

/** Die Entnahmen enthalten nur den Namen. Bei Mehrdeutigkeit keine Abkürzung anbieten. */
export function haeufigGewaehlt<T extends { name: string }>(
  karte: readonly T[],
  buchungen: readonly { getraenk_name: string; storniert_am: string | null }[],
): T[] {
  const angebot = new Set<string>();
  const mehrfach = new Set<string>();
  for (const a of karte) {
    if (angebot.has(a.name)) mehrfach.add(a.name);
    angebot.add(a.name);
  }
  const anzahl = new Map<string, number>();
  for (const b of buchungen) {
    if (!b.storniert_am) anzahl.set(b.getraenk_name, (anzahl.get(b.getraenk_name) ?? 0) + 1);
  }
  const haeufigkeit = (a: T) => anzahl.get(a.name) ?? 0;
  return karte
    .filter((a) => haeufigkeit(a) >= 2 && !mehrfach.has(a.name))
    .sort((a, b) => haeufigkeit(b) - haeufigkeit(a))
    .slice(0, 3);
}
