/**
 * Mitspielersuche mit LK-Bereich und "für wen" (Vereinsentscheidung vom
 * 02.11.2026, Vertrag in docs: LK 1,0 ist die beste, 25,0 die schwaechste).
 *
 * Durchgesetzt wird alles in der Datenbank (offene_spiele, tagesplan,
 * buchung_mitspielen, private.suchfilter_pruefen). Hier
 * steht nur, was die Oberflaechen gleich machen muessen: die LK lesen und
 * normalisieren, den Filter vor dem Senden pruefen und ihn kurz beschriften.
 */

export const LK_MIN = 1;
export const LK_MAX = 25;

/** Beschriftung des LK-Feldes in Onboarding, Konto und Verwaltung. */
export const LK_FELD_LABEL = "LK oder geschätzte LK";
/** Hinweis unter dem LK-Feld. */
export const LK_FELD_HINWEIS = "Keine offizielle LK? Schätz dich ein – 1 ist die beste, 25 die schwächste.";
/** Hinweis am LK-Feld, wenn die Eingabe nicht passt (steht unter dem Feld, keine Meldung der Datenbank). */
export const LK_FELD_FEHLER = "Bitte eine LK zwischen 1 und 25 angeben, höchstens eine Nachkommastelle (z. B. 14,5).";

/**
 * Die Sätze der Datenbank zur LK, wortgleich mit private.suchfilter_pruefen
 * und private.person_eingabe (20270101002900_sammel.sql, S4).
 */
export const LK_TEXT = {
  bereich: "Die LK muss zwischen 1 und 25 liegen.",
  nachkomma: "Die LK hat höchstens eine Nachkommastelle.",
  vonBis: "Beim LK-Bereich darf „von“ nicht größer sein als „bis“.",
} as const;

/** Fuer wen eine Suche gilt (Enum geschlecht ohne divers); null heisst alle. */
export type PartnerFuer = "weiblich" | "maennlich";

export const PARTNER_FUER_TEXT: Record<PartnerFuer, string> = {
  weiblich: "Damen",
  maennlich: "Herren",
};

function partnerFuer(wert: string | null | undefined): PartnerFuer | null {
  return wert === "weiblich" || wert === "maennlich" ? wert : null;
}

/** "LK 14,5", "lk14.5", "14", " 3,0 " - Zahl mit hoechstens einer Nachkommastelle. */
const LK_MUSTER = /^(?:lk\s*)?(\d{1,2})(?:[.,](\d))?$/i;

/**
 * Die LK als Zahl, wie private.lk_zahl in der Datenbank: nicht lesbar oder
 * ausserhalb 1-25 ergibt null.
 */
export function lkZahl(text: string | null | undefined): number | null {
  const t = (text ?? "").trim();
  const treffer = LK_MUSTER.exec(t);
  if (!treffer) return null;
  const zahl = Number(`${treffer[1]}.${treffer[2] ?? "0"}`);
  return zahl >= LK_MIN && zahl <= LK_MAX ? zahl : null;
}

/** 14.5 -> "14,5", 14 -> "14" */
export function lkText(zahl: number): string {
  return Number.isInteger(zahl) ? String(zahl) : zahl.toFixed(1).replace(".", ",");
}

export type LkEingabe = { ok: true; wert: string | null } | { ok: false; meldung: string };

/** Was die Datenbank als LK annimmt: "LK" davor erlaubt, Punkt oder Komma. */
const LK_EINGABE = /^(?:lk)?\s*(\d+)(?:[.,](\d+))?$/i;

type LkPruefung = { ok: true; zahl: number } | { ok: false; meldung: string };

/**
 * Prüft eine LK wie die Datenbank (private.person_eingabe,
 * private.suchfilter_pruefen): zwischen 1 und 25, sonst LK_TEXT.bereich (auch
 * für Text, der keine Zahl ist); höchstens eine Nachkommastelle, sonst
 * LK_TEXT.nachkomma. Die Eingabe ist schon getrimmt und nicht leer.
 */
function lkPruefen(t: string): LkPruefung {
  const treffer = LK_EINGABE.exec(t);
  if (!treffer) return { ok: false, meldung: LK_TEXT.bereich };
  const ganz = treffer[1]!;
  const nachkomma = (treffer[2] ?? "").replace(/0+$/, "");
  const zahl = Number(`${ganz}.${nachkomma || "0"}`);
  if (zahl < LK_MIN || zahl > LK_MAX) return { ok: false, meldung: LK_TEXT.bereich };
  if (nachkomma.length > 1) return { ok: false, meldung: LK_TEXT.nachkomma };
  return { ok: true, zahl };
}

/**
 * Eingabe aus dem LK-Feld pruefen und so normalisieren, wie sie in
 * personen.lk steht: "LK14,5". Leer bleibt erlaubt (null). Die Meldungen
 * sind die der Datenbank (LK_TEXT).
 */
export function lkNormalisieren(eingabe: string | null | undefined): LkEingabe {
  const t = (eingabe ?? "").trim();
  if (t === "") return { ok: true, wert: null };
  const lk = lkPruefen(t);
  if (!lk.ok) return lk;
  return { ok: true, wert: `LK${lk.zahl.toFixed(1).replace(".", ",")}` };
}

/** Der Filter, wie ihn die RPCs erwarten: null heisst "keine Grenze". */
export interface PartnerFilter {
  lkVon: number | null;
  lkBis: number | null;
  fuer: PartnerFuer | null;
}

export const KEIN_FILTER: PartnerFilter = { lkVon: null, lkBis: null, fuer: null };

export type PartnerFilterEingabe = { ok: true; filter: PartnerFilter } | { ok: false; meldung: string };

/**
 * Die beiden LK-Felder und die Auswahl aus dem Buchungsblatt pruefen.
 *
 * Leer, 1 bzw. 25 an der jeweiligen Grenze heissen "offen" und gehen als null
 * an die Datenbank - so bleibt eine Suche ohne Einschraenkung genau das, was
 * sie vor dem Filter war.
 */
export function partnerFilterAusEingabe(
  vonText: string,
  bisText: string,
  fuer: string | null | undefined,
): PartnerFilterEingabe {
  const lies = (t: string, grenze: number): LkPruefung | null => {
    const getrimmt = t.trim();
    if (getrimmt === "") return null;
    const lk = lkPruefen(getrimmt);
    return lk.ok && lk.zahl === grenze ? null : lk;
  };
  const vonLk = lies(vonText, LK_MIN);
  const bisLk = lies(bisText, LK_MAX);
  // Reihenfolge wie private.suchfilter_pruefen: erst die Grenzen beider
  // Felder, dann die Nachkommastelle, dann von und bis.
  const fehler = [vonLk, bisLk].filter((l): l is { ok: false; meldung: string } => l !== null && !l.ok);
  const bereich = fehler.find((f) => f.meldung === LK_TEXT.bereich);
  if (bereich || fehler[0]) return { ok: false, meldung: (bereich ?? fehler[0])!.meldung };
  const von = vonLk && vonLk.ok ? vonLk.zahl : null;
  const bis = bisLk && bisLk.ok ? bisLk.zahl : null;
  if (von !== null && bis !== null && von > bis) {
    return { ok: false, meldung: LK_TEXT.vonBis };
  }
  return { ok: true, filter: { lkVon: von, lkBis: bis, fuer: partnerFuer(fuer) } };
}

/**
 * Der Filter einer Zeile; numeric kommt als Zahl oder Text. Liest beide
 * Formen: lk_von, lk_bis, fuer aus offene_spiele und suche_lk_von,
 * suche_lk_bis, suche_fuer aus tagesplan. Sind beide da, gilt die erste.
 */
export function partnerFilterAusZeile(zeile: {
  lk_von?: number | string | null;
  lk_bis?: number | string | null;
  fuer?: string | null;
  suche_lk_von?: number | string | null;
  suche_lk_bis?: number | string | null;
  suche_fuer?: string | null;
}): PartnerFilter {
  const zahl = (w: number | string | null | undefined) => {
    if (w === null || w === undefined || w === "") return null;
    const n = typeof w === "number" ? w : Number(w);
    return Number.isFinite(n) ? n : null;
  };
  const da = (w: unknown) => w !== undefined;
  const von = zahl(da(zeile.lk_von) ? zeile.lk_von : zeile.suche_lk_von);
  const bis = zahl(da(zeile.lk_bis) ? zeile.lk_bis : zeile.suche_lk_bis);
  return {
    lkVon: von === LK_MIN ? null : von,
    lkBis: bis === LK_MAX ? null : bis,
    fuer: partnerFuer(da(zeile.fuer) ? zeile.fuer : zeile.suche_fuer),
  };
}

export function istEingeschraenkt(f: PartnerFilter): boolean {
  return f.lkVon !== null || f.lkBis !== null || f.fuer !== null;
}

/**
 * Kurzer Zusatz auf der Karte: "LK 10–16 · Herren", "bis LK 16", "ab LK 10",
 * "Damen". Ohne Einschraenkung null.
 */
export function partnerFilterText(f: PartnerFilter): string | null {
  const teile: string[] = [];
  if (f.lkVon !== null && f.lkBis !== null) {
    teile.push(f.lkVon === f.lkBis ? `LK ${lkText(f.lkVon)}` : `LK ${lkText(f.lkVon)}–${lkText(f.lkBis)}`);
  } else if (f.lkBis !== null) {
    teile.push(`bis LK ${lkText(f.lkBis)}`);
  } else if (f.lkVon !== null) {
    teile.push(`ab LK ${lkText(f.lkVon)}`);
  }
  if (f.fuer) teile.push(PARTNER_FUER_TEXT[f.fuer]);
  return teile.length > 0 ? teile.join(" · ") : null;
}

