/**
 * Die Abrechnung im Konto: Forderungen, Lastschriften, Mandat und Beitrag der
 * Person (Teil 4, Abschnitt 8.1). Jede Person zahlt selbst (TCM-129).
 *
 * Die Leser machen aus den Antworten in jsonb feste Typen (Teil 9, Regel 5).
 *
 * Eine gescheiterte Abfrage ist nicht "nichts offen" (B14) - und auch keine
 * Teilsumme: Schlaegt eine der beiden Quellen fehl, zeigt das Konto weder
 * Anzahl noch Summe, nur den Fehler (TCM-42).
 */

import type { Enums } from "./client";
import { beschriftung, MANDATSSTAND, type Forderungsart, type Forderungsstand } from "./forderungen";
import {
  objekt, objektListe, objektOderNull, text, textOderNull, wahr, zahl, zahlOderNull, type Objekt,
} from "./geld-leser";

// ---------------------------------------------------------------------------
// Forderungen
// ---------------------------------------------------------------------------

/**
 * Eine Forderung, wie private.forderung_zeile sie liefert (meine_forderungen,
 * forderungen_uebersicht, forderung_akte).
 */
export interface ForderungZeile {
  id: string;
  person_id: string;
  /** Vorname der Person; in der Verwaltung der ganze Name. */
  person: string;
  art: Forderungsart | string;
  zeitraum: string | null;
  bezeichnung: string;
  betrag_cent: number;
  faellig_ab: string;
  stand: Forderungsstand | string;
  storno_grund: string | null;
  /** Einzugstag der laufenden Lastschrift, sonst null. */
  einzugstag: string | null;
}

export function forderungZeileLesen(json: unknown): ForderungZeile {
  const o = objekt(json);
  return {
    id: text(o.id),
    person_id: text(o.person_id),
    person: text(o.person),
    art: text(o.art),
    zeitraum: textOderNull(o.zeitraum),
    bezeichnung: text(o.bezeichnung),
    betrag_cent: zahl(o.betrag_cent),
    faellig_ab: text(o.faellig_ab),
    stand: text(o.stand),
    storno_grund: textOderNull(o.storno_grund),
    einzugstag: textOderNull(o.einzugstag),
  };
}

/** Antwort von meine_forderungen(). */
export function meineForderungenLesen(json: unknown): ForderungZeile[] {
  return objektListe(json, forderungZeileLesen);
}

/**
 * Offen ist, was noch zu zahlen ist: die Staende, an denen
 * private.konto_loeschen_hindernisse das Loeschen des Kontos scheitern laesst.
 */
const OFFENE_STAENDE: ReadonlySet<string> = new Set(["offen", "ruecklaeufer", "zur_klaerung", "angekuendigt", "im_einzug"]);

export function istOffeneForderung(f: { stand: string }): boolean {
  return OFFENE_STAENDE.has(f.stand);
}

/** Der offene Betrag je Person aus forderungen_summen_je_person(). Wer nichts offen hat, fehlt. */
export function offenJePersonLesen(json: unknown): Map<string, number> {
  const offen = new Map<string, number>();
  const zeilen = objektListe(json, (o) => ({ person: text(o.person_id), stand: text(o.stand), cent: zahl(o.summe_cent) }));
  for (const z of zeilen.filter(istOffeneForderung)) offen.set(z.person, (offen.get(z.person) ?? 0) + z.cent);
  return offen;
}

/** Staende, in denen eine Lastschrift zurueckkam und noch nichts erledigt ist. */
const ZURUECK_STAENDE: ReadonlySet<string> = new Set(["ruecklaeufer", "zur_klaerung"]);

/** Nur angekündigte oder laufende Einzüge nach Termin gruppieren. Ein Datum bei Rückläufern bleibt unberücksichtigt. */
export function abrechnungsAnteile(
  forderungen: readonly Pick<ForderungZeile, "stand" | "einzugstag" | "betrag_cent">[],
  laufend: number,
) {
  const termine = new Map<string, number>();
  let zurueck = 0;
  let undatiert = 0;
  for (const f of forderungen.filter(istOffeneForderung)) {
    if (ZURUECK_STAENDE.has(f.stand)) zurueck += f.betrag_cent;
    else if (f.einzugstag && (f.stand === "angekuendigt" || f.stand === "im_einzug")) {
      termine.set(f.einzugstag, (termine.get(f.einzugstag) ?? 0) + f.betrag_cent);
    } else undatiert += f.betrag_cent;
  }
  const zeilen = Array.from(termine.keys()).sort().map((tag) => ({
    titel: `Einzug am ${datumDe(tag)}`,
    cent: termine.get(tag) ?? 0,
  }));
  if (zurueck) zeilen.push({ titel: "Zurückgebucht", cent: zurueck });
  if (undatiert) zeilen.push({ titel: "Ohne Einzugstermin", cent: undatiert });
  if (laufend) zeilen.push({ titel: "Getränke · läuft noch", cent: laufend });
  return zeilen;
}

/** "2026-12-31" -> "31.12.2026" */
export function datumDe(iso: string | null | undefined): string {
  if (!iso) return "";
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

export type AbrechnungKurz =
  | { art: "fehler" }
  | { art: "stand"; posten: number; summeCents: number; zurueck: number };

/**
 * Der Stand fuer die Zeile im Konto. `fehler` ist gesetzt, wenn die
 * Forderungen oder die Getraenke des Monats sich nicht laden liessen.
 * Die Getraenke des laufenden Monats sind noch keine Forderung, zaehlen aber
 * als ein Posten mit, damit die Summe die ehrliche Zahl ist.
 */
export function abrechnungKurz(eingabe: {
  fehler: boolean;
  forderungen: readonly { stand: string; betrag_cent: number }[];
  getraenkeLaufendCents: number;
}): AbrechnungKurz {
  if (eingabe.fehler) return { art: "fehler" };
  const offen = eingabe.forderungen.filter(istOffeneForderung);
  return {
    art: "stand",
    posten: offen.length + (eingabe.getraenkeLaufendCents > 0 ? 1 : 0),
    summeCents: offen.reduce((s, f) => s + f.betrag_cent, 0) + eingabe.getraenkeLaufendCents,
    zurueck: offen.filter((f) => ZURUECK_STAENDE.has(f.stand)).length,
  };
}

/** Hinweis bei zurueckgegebenen Lastschriften, im Konto wie in der Abrechnung. */
export function ruecklastschriftText(anzahl: number): string | null {
  if (anzahl <= 0) return null;
  const wer = anzahl === 1 ? "Eine Lastschrift kam zurück" : `${anzahl} Lastschriften kamen zurück`;
  return `${wer} – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.`;
}

// ---------------------------------------------------------------------------
// Lastschriften
// ---------------------------------------------------------------------------

export interface MeineLastschrift {
  id: string;
  einzugstag: string;
  betrag_cent: number;
  stand: Enums<"lastschriftstand"> | string;
  mandatsreferenz: string;
  /** Tag der Rueckgabe, wenn die Lastschrift zurueckkam. */
  rueckgabe_datum: string | null;
  posten: { bezeichnung: string; betrag_cent: number }[];
}

/** Antwort von meine_lastschriften(). */
export function meineLastschriftenLesen(json: unknown): MeineLastschrift[] {
  return objektListe(json, (o) => ({
    id: text(o.id),
    einzugstag: text(o.einzugstag),
    betrag_cent: zahl(o.betrag_cent),
    stand: text(o.stand),
    mandatsreferenz: text(o.mandatsreferenz),
    rueckgabe_datum: textOderNull(o.rueckgabe_datum),
    posten: objektListe(o.posten, (p) => ({
      bezeichnung: text(p.bezeichnung),
      betrag_cent: zahl(p.betrag_cent),
    })),
  }));
}

// ---------------------------------------------------------------------------
// Mandat
// ---------------------------------------------------------------------------

export interface MeinMandat {
  /** Das laufende Mandat, sonst das juengste; null ohne Mandat. */
  mandat: {
    id: string;
    referenz: string;
    erteilt_am: string;
    stand: Enums<"mandatsstand"> | string;
    beendet_am: string | null;
    inhaber: string | null;
    bank: string | null;
    iban_ende: string | null;
  } | null;
  braucht_mandat: boolean;
  /** Was schon in einer Bankdatei steckt oder bei der Bank liegt: Ein Wechsel des Mandats ändert es nicht mehr (TCM-123). */
  laufende_lastschriften: LaufendeLastschrift[];
}

export interface LaufendeLastschrift {
  einzugstag: string;
  betrag_cent: number;
  mandat_id: string;
  iban_ende: string | null;
}

/** Antwort von mein_mandat(). */
export function meinMandatLesen(json: unknown): MeinMandat {
  const o = objekt(json);
  return {
    mandat: objektOderNull(o.mandat, (m) => ({
      id: text(m.id),
      referenz: text(m.referenz),
      erteilt_am: text(m.erteilt_am),
      stand: text(m.stand),
      beendet_am: textOderNull(m.beendet_am),
      inhaber: textOderNull(m.inhaber),
      bank: textOderNull(m.bank),
      iban_ende: textOderNull(m.iban_ende),
    })),
    braucht_mandat: wahr(o.braucht_mandat),
    laufende_lastschriften: objektListe(o.laufende_lastschriften, (l) => ({
      einzugstag: text(l.einzugstag),
      betrag_cent: zahl(l.betrag_cent),
      mandat_id: text(l.mandat_id),
      iban_ende: textOderNull(l.iban_ende),
    })),
  };
}

/** Wenn es nie ein Mandat gab (docs/begriffe.md). Hinzufügen kann die Person es selbst (mandat.ts). */
export const MANDAT_FEHLT = "Noch kein Mandat";

/**
 * Die Zeile unter „SEPA-Lastschrift“ für die eigene Person (konto/abrechnung,
 * in den Apps KontoLogik): das letzte Mandat aus mein_mandat mit seiner Marke
 * (MANDATSSTAND), auch widerrufen, erloschen oder gesperrt, dazu das Ende der
 * IBAN, wenn es eines gibt: „Mandat widerrufen · IBAN •••• 4321“. MANDAT_FEHLT
 * nur, wenn es nie eines gab (Teil 24, Y-b; wie /konto/bank).
 */
export function mandatZeile(mandat: { stand: string; iban_ende: string | null } | null): string {
  if (!mandat) return MANDAT_FEHLT;
  const marke = `Mandat ${beschriftung(MANDATSSTAND, mandat.stand).bezeichnung.toLowerCase()}`;
  return mandat.iban_ende ? `${marke} · IBAN •••• ${mandat.iban_ende}` : marke;
}

/**
 * Die Zeile für die eigene Person aus der Antwort von mein_mandat ({ data,
 * error } des Clients). Nach einem Ladefehler null: Dann steht keine Zeile da,
 * wie in den Apps, statt „Noch kein Mandat“ ohne Wissen (Teil 24, Y-b).
 */
export function eigeneMandatZeile(antwort: { data: unknown; error: unknown }): string | null {
  if (antwort.error) return null;
  return mandatZeile(meinMandatLesen(antwort.data).mandat);
}

export interface MandatVorschau {
  /** Gläubigerdaten vorhanden: ein Mandat laesst sich erteilen. */
  moeglich: boolean;
  glaeubiger_name: string | null;
  glaeubiger_id: string | null;
  /** Text des Mandats; null, wenn die Gläubigerdaten fehlen. */
  mandatstext: string | null;
}

/** Antwort von mandat_vorschau(). */
export function mandatVorschauLesen(json: unknown): MandatVorschau {
  const o = objekt(json);
  return {
    moeglich: wahr(o.moeglich),
    glaeubiger_name: textOderNull(o.glaeubiger_name),
    glaeubiger_id: textOderNull(o.glaeubiger_id),
    mandatstext: textOderNull(o.mandatstext),
  };
}

// ---------------------------------------------------------------------------
// Beitrag
// ---------------------------------------------------------------------------

export interface MeinBeitrag {
  person_id: string;
  /** Laufende, sonst naechste kuenftige Mitgliedschaft; null ohne. */
  mitgliedschaft_id: string | null;
  beitragsart: {
    id: string;
    name: string;
    gueltig_ab: string;
    gueltig_bis: string | null;
    jahr: number;
    /** null, wenn fuer das Jahr kein Preis steht. */
    betrag_cent: number | null;
    anteil_prozent: number | null;
  } | null;
  naechste: { id: string; name: string; ab: string; betrag_cent: number | null } | null;
  partner: { name: string } | null;
}

/** Antwort von mein_beitrag(). */
export function meinBeitragLesen(json: unknown): MeinBeitrag {
  const o = objekt(json);
  return {
    person_id: text(o.person_id),
    mitgliedschaft_id: textOderNull(o.mitgliedschaft_id),
    beitragsart: objektOderNull(o.beitragsart, (b: Objekt) => ({
      id: text(b.id),
      name: text(b.name),
      gueltig_ab: text(b.gueltig_ab),
      gueltig_bis: textOderNull(b.gueltig_bis),
      jahr: zahl(b.jahr),
      betrag_cent: zahlOderNull(b.betrag_cent),
      anteil_prozent: zahlOderNull(b.anteil_prozent),
    })),
    naechste: objektOderNull(o.naechste, (n) => ({
      id: text(n.id), name: text(n.name), ab: text(n.ab), betrag_cent: zahlOderNull(n.betrag_cent),
    })),
    partner: objektOderNull(o.partner, (p) => ({ name: text(p.name) })),
  };
}
