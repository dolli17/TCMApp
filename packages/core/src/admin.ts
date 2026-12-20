/**
 * Verwaltung: was heute zu tun ist, und die Leser der Finanzen (Teil 11,
 * Abschnitte 3 und 6; Teil 4, Abschnitt 8.2).
 *
 * Die Aufgaben des Geldwegs stehen in der Kasse (kasseTodos, einzug.ts) und
 * auf dem Start der Verwaltung (adminTodos) gleich; die Verwaltung zeigt
 * davor die Mitgliedsantraege. Reine Darstellung: Was einziehbar ist und wer
 * ohne Mandat ist, rechnet die Datenbank.
 */

import type { Enums } from "./client";
import { forderungZeileLesen, type ForderungZeile } from "./abrechnung";
import { formatCents } from "./money";
import type { RpcZeile } from "./rpc-zeilen";
import {
  objekt, objektListe, objektOderNull, text, textOderNull, wahr, zahl, zahlOderNull, type Objekt,
} from "./geld-leser";

/**
 * Zeile von forderungen_summen(p_filter) (Teil 21, S4): je Stand Anzahl und
 * Summe, wie viele davon ohne gültiges Mandat sind und wie viele Zahler es
 * betrifft. Dieselben Filter wie forderungen_uebersicht, dazu jahr.
 */
export type ForderungenSumme = RpcZeile<"forderungen_summen">;

/** Die Zeile eines Stands; fehlt er, eine Zeile mit Nullen. */
export function summeFuerStand(zeilen: readonly ForderungenSumme[], stand: string): ForderungenSumme {
  return zeilen.find((z) => z.stand === stand) ?? { stand, anzahl: 0, summe_cent: 0, ohne_mandat: 0, zahler: 0 };
}

/** "2026-10-12" -> "12.10.2026" - ohne Date, also ohne Zeitzonenfalle. */
export function isoDateLabel(iso: string): string {
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

// ---------------------------------------------------------------------------
// Leser der Finanzen
// ---------------------------------------------------------------------------

/** Eine Zeile von forderungen_uebersicht: wie im Konto, dazu der Zahler. */
export interface ForderungUebersichtZeile extends ForderungZeile {
  zahler_id: string;
  /** Name des Zahlers, auch wenn die Person selbst zahlt. */
  zahler: string;
  /** Der Zahler hat heute ein gueltiges Mandat. */
  hat_mandat: boolean;
}

/** Antwort von forderungen_uebersicht(p_filter). */
export function forderungenUebersichtLesen(json: unknown): ForderungUebersichtZeile[] {
  return objektListe(json, (o) => ({
    ...forderungZeileLesen(o),
    zahler_id: text(o.zahler_id),
    zahler: text(o.zahler),
    hat_mandat: wahr(o.hat_mandat),
  }));
}

export interface PersonFinanzen {
  /** Ohne IBAN; nur die letzten vier Zeichen. */
  bankverbindungen: {
    id: string;
    iban_ende: string | null;
    inhaber: string | null;
    bank_name: string | null;
    aktiv: boolean;
    angelegt_am: string;
  }[];
  mandate: {
    id: string;
    referenz: string;
    stand: Enums<"mandatsstand"> | string;
    erteilt_am: string;
    /** Online erteilt; sonst vom Vorstand auf Papier erfasst. */
    online: boolean;
    beendet_am: string | null;
    sperrgrund: string | null;
    zuletzt_genutzt_am: string | null;
    bankverbindung_id: string;
  }[];
  /** Wer fuer die Person zahlt, wenn nicht sie selbst. */
  zahler: { id: string; name: string } | null;
  zahlt_fuer: { id: string; name: string }[];
  braucht_mandat: boolean;
  /** Lastschriften, die geplant oder eingereicht sind. */
  lastschriften: {
    id: string;
    einzug_id: string;
    einzugstag: string;
    betrag_cent: number;
    stand: Enums<"lastschriftstand"> | string;
    mandatsreferenz: string;
  }[];
}

/** Antwort von person_finanzen(p_person). */
export function personFinanzenLesen(json: unknown): PersonFinanzen {
  const o = objekt(json);
  const idName = (x: Objekt) => ({ id: text(x.id), name: text(x.name) });
  return {
    bankverbindungen: objektListe(o.bankverbindungen, (b) => ({
      id: text(b.id),
      iban_ende: textOderNull(b.iban_ende),
      inhaber: textOderNull(b.inhaber),
      bank_name: textOderNull(b.bank_name),
      aktiv: wahr(b.aktiv),
      angelegt_am: text(b.angelegt_am),
    })),
    mandate: objektListe(o.mandate, (m) => ({
      id: text(m.id),
      referenz: text(m.referenz),
      stand: text(m.stand),
      erteilt_am: text(m.erteilt_am),
      online: wahr(m.online),
      beendet_am: textOderNull(m.beendet_am),
      sperrgrund: textOderNull(m.sperrgrund),
      zuletzt_genutzt_am: textOderNull(m.zuletzt_genutzt_am),
      bankverbindung_id: text(m.bankverbindung_id),
    })),
    zahler: objektOderNull(o.zahler, idName),
    zahlt_fuer: objektListe(o.zahlt_fuer, idName),
    braucht_mandat: wahr(o.braucht_mandat),
    lastschriften: objektListe(o.lastschriften, (l) => ({
      id: text(l.id),
      einzug_id: text(l.einzug_id),
      einzugstag: text(l.einzugstag),
      betrag_cent: zahl(l.betrag_cent),
      stand: text(l.stand),
      mandatsreferenz: text(l.mandatsreferenz),
    })),
  };
}

/**
 * Ein Eintrag im Verlauf einer Forderung. `art` sagt, welche Felder gesetzt
 * sind: angelegt (nur zeit), zahlung, lastschrift, rueckgabe, storniert. Was
 * zur Art nicht gehoert, ist null.
 */
export interface ForderungVerlaufEintrag {
  art: "angelegt" | "zahlung" | "lastschrift" | "rueckgabe" | "storniert" | string;
  zeit: string;
  id: string | null;
  /** zahlung: plus oder minus (Gegenzahlung). */
  betrag_cent: number | null;
  /** zahlung, rueckgabe */
  datum: string | null;
  weg: Enums<"zahlungsweg"> | string | null;
  quelle: Enums<"zahlungsquelle"> | string | null;
  notiz: string | null;
  lastschrift_id: string | null;
  rueckgabe_id: string | null;
  gebucht_von: string | null;
  /** lastschrift */
  einzug_id: string | null;
  einzugstag: string | null;
  stand: Enums<"lastschriftstand"> | string | null;
  gilt: boolean | null;
  zahler: string | null;
  kennung: string | null;
  /** rueckgabe */
  folge: Enums<"rueckgabefolge"> | string | null;
  aufloesung: Enums<"rueckgabefolge"> | string | null;
  aufgeloest_am: string | null;
  bankgebuehr_cent: number | null;
  /** rueckgabe, storniert */
  grund: string | null;
}

export interface ForderungAkte extends ForderungZeile {
  mitgliedschaft_id: string | null;
  storniert_am: string | null;
  storniert_von: string | null;
  verlauf: ForderungVerlaufEintrag[];
}

function verlaufLesen(v: Objekt): ForderungVerlaufEintrag {
  return {
    art: text(v.art),
    zeit: text(v.zeit),
    id: textOderNull(v.id),
    betrag_cent: zahlOderNull(v.betrag_cent),
    datum: textOderNull(v.datum),
    weg: textOderNull(v.weg),
    quelle: textOderNull(v.quelle),
    notiz: textOderNull(v.notiz),
    lastschrift_id: textOderNull(v.lastschrift_id),
    rueckgabe_id: textOderNull(v.rueckgabe_id),
    gebucht_von: textOderNull(v.gebucht_von),
    einzug_id: textOderNull(v.einzug_id),
    einzugstag: textOderNull(v.einzugstag),
    stand: textOderNull(v.stand),
    gilt: typeof v.gilt === "boolean" ? v.gilt : null,
    zahler: textOderNull(v.zahler),
    kennung: textOderNull(v.kennung),
    folge: textOderNull(v.folge),
    aufloesung: textOderNull(v.aufloesung),
    aufgeloest_am: textOderNull(v.aufgeloest_am),
    bankgebuehr_cent: zahlOderNull(v.bankgebuehr_cent),
    grund: textOderNull(v.grund),
  };
}

/** Antwort von forderung_akte(p_forderung). */
export function forderungAkteLesen(json: unknown): ForderungAkte {
  const o = objekt(json);
  return {
    ...forderungZeileLesen(o),
    mitgliedschaft_id: textOderNull(o.mitgliedschaft_id),
    storniert_am: textOderNull(o.storniert_am),
    storniert_von: textOderNull(o.storniert_von),
    verlauf: objektListe(o.verlauf, verlaufLesen),
  };
}

/** Eine Zeile von ohne_mandat(). */
export interface OhneMandatZeile {
  zahler_id: string;
  name: string;
  summe_cent: number;
  anzahl: number;
  aelteste_faelligkeit: string;
  /** Eine minderjaehrige Person ohne Zahler. */
  kind_ohne_zahler: boolean;
  /** Stand des juengsten Mandats oder "keins". */
  mandat: Enums<"mandatsstand"> | "keins" | string;
}

/** Antwort von ohne_mandat(). */
export function ohneMandatLesen(json: unknown): OhneMandatZeile[] {
  return objektListe(json, (o) => ({
    zahler_id: text(o.zahler_id),
    name: text(o.name),
    summe_cent: zahl(o.summe_cent),
    anzahl: zahl(o.anzahl),
    aelteste_faelligkeit: text(o.aelteste_faelligkeit),
    kind_ohne_zahler: wahr(o.kind_ohne_zahler),
    mandat: text(o.mandat) || "keins",
  }));
}

/** Eine Zeile von klaerungen(): Rueckgabe mit Folge melden, nicht aufgeloest. */
export interface Klaerung {
  id: string;
  lastschrift_id: string;
  zahler_id: string;
  zahler: string;
  betrag_cent: number;
  datum: string;
  grund: string | null;
}

/** Antwort von klaerungen(). */
export function klaerungenLesen(json: unknown): Klaerung[] {
  return objektListe(json, (o) => ({
    id: text(o.id),
    lastschrift_id: text(o.lastschrift_id),
    zahler_id: text(o.zahler_id),
    zahler: text(o.zahler),
    betrag_cent: zahl(o.betrag_cent),
    datum: text(o.datum),
    grund: textOderNull(o.grund),
  }));
}

/** Mitgliedschaft in einer Liste der Beitragsvorschau. */
export interface BeitragsvorschauPerson {
  mitgliedschaft_id: string;
  person_id: string;
  name: string;
  nummer: string | null;
  zuordnung_id: string | null;
  beitragsart: string | null;
}

export interface BeitraegeVorschau {
  jahr: number;
  stichtag: string;
  forderungen: { anzahl: number; summe_cent: number };
  uebersprungen: number;
  ohne_beitragsart: BeitragsvorschauPerson[];
  ohne_preis: BeitragsvorschauPerson[];
  wechsel: {
    mitgliedschaft_id: string;
    person_id: string;
    name: string;
    alte_art: string | null;
    neue_art: string | null;
    grund: string;
  }[];
  ohne_geburtsdatum: BeitragsvorschauPerson[];
  paar_unvollstaendig: BeitragsvorschauPerson[];
  ohne_mandat: { zahler_id: string; name: string; anzahl: number; summe_cent: number }[];
}

function vorschauPerson(o: Objekt): BeitragsvorschauPerson {
  return {
    mitgliedschaft_id: text(o.mitgliedschaft_id),
    person_id: text(o.person_id),
    name: text(o.name),
    nummer: textOderNull(o.nummer),
    zuordnung_id: textOderNull(o.zuordnung_id),
    beitragsart: textOderNull(o.beitragsart),
  };
}

/** Antwort von beitraege_vorschau(p_jahr). */
export function beitraegeVorschauLesen(json: unknown): BeitraegeVorschau {
  const o = objekt(json);
  const f = objekt(o.forderungen);
  return {
    jahr: zahl(o.jahr),
    stichtag: text(o.stichtag),
    forderungen: { anzahl: zahl(f.anzahl), summe_cent: zahl(f.summe_cent) },
    uebersprungen: zahl(o.uebersprungen),
    ohne_beitragsart: objektListe(o.ohne_beitragsart, vorschauPerson),
    ohne_preis: objektListe(o.ohne_preis, vorschauPerson),
    wechsel: objektListe(o.wechsel, (w) => ({
      mitgliedschaft_id: text(w.mitgliedschaft_id),
      person_id: text(w.person_id),
      name: text(w.name),
      alte_art: textOderNull(w.alte_art),
      neue_art: textOderNull(w.neue_art),
      grund: text(w.grund),
    })),
    ohne_geburtsdatum: objektListe(o.ohne_geburtsdatum, vorschauPerson),
    paar_unvollstaendig: objektListe(o.paar_unvollstaendig, vorschauPerson),
    ohne_mandat: objektListe(o.ohne_mandat, (z) => ({
      zahler_id: text(z.zahler_id), name: text(z.name), anzahl: zahl(z.anzahl), summe_cent: zahl(z.summe_cent),
    })),
  };
}

// ---------------------------------------------------------------------------
// Aufgaben des Geldwegs (Kasse und Start der Verwaltung)
// ---------------------------------------------------------------------------

export type AufgabeTon = "blau" | "gold" | "grau" | "rot" | "gelb";

/** Eine Aufgabe mit Marke, wie die Kasse sie zeigt. */
export interface GeldAufgabe {
  key: string;
  /** Marke vor dem Titel: ein Vorgang. */
  marke: { text: string; ton: AufgabeTon };
  title: string;
  text: string;
  action: string;
  href: string;
  /** true = es muss jemand handeln; false = zur Kenntnis. */
  urgent: boolean;
}

/**
 * Eingaben der Aufgaben, je mit den Feldern der RPC, aus der sie stammen
 * (Teil 9, Regel 2).
 */
export interface GeldAufgabenInput {
  /** Heute in Berlin, ISO (YYYY-MM-DD). */
  heute: string;
  /** einzuege_uebersicht(): die laufenden zaehlen, die uebrigen fallen heraus. */
  einzuege: readonly { id: string; bezeichnung: string; stand: string; einzugstag: string }[];
  /** klaerungen() */
  klaerungen: readonly Pick<Klaerung, "id" | "zahler" | "betrag_cent">[];
  /** ohne_mandat() */
  ohne_mandat: readonly Pick<OhneMandatZeile, "zahler_id" | "name" | "summe_cent" | "kind_ohne_zahler">[];
  /** Einstellung einzug.automatisch. */
  einzug_automatisch: boolean;
  /** naechster_einzugstag(); null, wenn unbekannt. */
  naechster_einzugstag: string | null;
  /** einzug_vorschau(naechster_einzugstag()): je Zahler, grund leer = wird eingezogen. */
  einzug_vorschau: readonly { zahler_id: string; summe_cent: number; grund: string | null }[];
  /** pfand_hinweise() */
  pfand_hinweise: readonly { mitgliedschaft_id: string; name: string; art: string; betrag_cent: number }[];
}

/** "Tim Wagner und Eva Schulz", ab drei Namen "Tim Wagner, Eva Schulz und 3 weiteren" */
function namenListe(namen: readonly string[]): string {
  if (namen.length <= 2) return namen.join(" und ");
  return `${namen.slice(0, 2).join(", ")} und ${namen.length - 2} weiteren`;
}

function summe(werte: readonly { summe_cent?: number; betrag_cent?: number }[]): number {
  return werte.reduce((s, w) => s + (w.summe_cent ?? w.betrag_cent ?? 0), 0);
}

/**
 * Die Aufgaben des Geldwegs in der Reihenfolge, in der sie zu tun sind:
 * laufende Einzuege, Klaerungen, ohne Mandat, Einzug vorbereiten, Pfand
 * (Teil 11, Abschnitt 6.2). Leer heisst: nichts zu tun.
 */
export function geldAufgaben(input: GeldAufgabenInput): GeldAufgabe[] {
  const liste: GeldAufgabe[] = [];

  for (const e of input.einzuege) {
    const href = `/admin/finanzen/einzuege/${e.id}`;
    const abbuchung = isoDateLabel(e.einzugstag);
    if (e.stand === "entwurf") {
      liste.push({
        key: `einzug-${e.id}`, marke: { text: "Einzug", ton: "gelb" },
        title: `${e.bezeichnung} · Bankdatei erzeugen`,
        text: `Abbuchung am ${abbuchung}. Die Bankdatei kannst du schon jetzt erzeugen und einreichen.`,
        action: "Bankdatei erzeugen", href, urgent: true,
      });
    } else if (e.stand === "datei_erzeugt") {
      liste.push({
        key: `einzug-${e.id}`, marke: { text: "Einzug", ton: "gelb" },
        title: `${e.bezeichnung} · im Onlinebanking einreichen`,
        text: `Die Bankdatei liegt bereit. Abbuchung am ${abbuchung}. Nach dem Hochladen hier vermerken.`,
        action: "Zum Einzug", href, urgent: true,
      });
    }
  }

  if (input.klaerungen.length > 0) {
    const n = input.klaerungen.length;
    const namen = [...new Set(input.klaerungen.map((k) => k.zahler))];
    liste.push({
      key: "klaerungen", marke: { text: "Rückläufer", ton: "rot" },
      title: n === 1 ? "1 Rückgabe klären" : `${n} Rückgaben klären`,
      text: `${n === 1 ? "Die Lastschrift" : "Lastschriften"} von ${namenListe(namen)} ${n === 1 ? "kam" : "kamen"} zurück · ${formatCents(summe(input.klaerungen))}. Danach erneut einziehen, als bezahlt vermerken oder stornieren.`,
      action: "Rückgaben klären",
      href: "/admin/finanzen?abschnitt=forderungen&stand=zur_klaerung",
      urgent: true,
    });
  }

  if (input.ohne_mandat.length > 0) {
    const n = input.ohne_mandat.length;
    const kinder = input.ohne_mandat.filter((z) => z.kind_ohne_zahler).length;
    liste.push({
      key: "ohne-mandat", marke: { text: "Mandat", ton: "grau" },
      title: n === 1 ? "1 Zahler ohne Mandat" : `${n} Zahler ohne Mandat`,
      text: `${namenListe(input.ohne_mandat.map((z) => z.name))} · ${formatCents(summe(input.ohne_mandat))}. Die Forderungen warten, bis ein Mandat da ist.`
        + (kinder === 0 ? "" : kinder === 1 ? " Darunter ein Kind ohne Zahler." : ` Darunter ${kinder} Kinder ohne Zahler.`),
      action: "Forderungen ansehen",
      href: "/admin/finanzen?abschnitt=forderungen",
      urgent: false,
    });
  }

  if (!input.einzug_automatisch && input.naechster_einzugstag) {
    const bereit = input.einzug_vorschau.filter((z) => !z.grund);
    if (bereit.length > 0) {
      const n = bereit.length;
      liste.push({
        key: "einzug-vorbereiten", marke: { text: "Einzug", ton: "blau" },
        title: "Einzug vorbereiten",
        text: `${n === 1 ? "1 Zahler" : `${n} Zahler`} mit zusammen ${formatCents(summe(bereit))} ${n === 1 ? "kann" : "können"} zum ${isoDateLabel(input.naechster_einzugstag)} eingezogen werden. Der automatische Einzug ist aus.`,
        action: "Einzug vorbereiten",
        href: "/admin/finanzen/einzuege/neu",
        urgent: false,
      });
    }
  }

  if (input.pfand_hinweise.length > 0) {
    const zahlen = input.pfand_hinweise.filter((p) => p.art === "zurueckzahlen");
    const fordern = input.pfand_hinweise.filter((p) => p.art !== "zurueckzahlen");
    const n = input.pfand_hinweise.length;
    const teile = [
      zahlen.length > 0 ? `${namenListe(zahlen.map((p) => p.name))}: Pfand zurückzahlen (${formatCents(summe(zahlen))})` : null,
      fordern.length > 0 ? `${namenListe(fordern.map((p) => p.name))}: Schlüssel zurückfordern` : null,
    ].filter(Boolean);
    liste.push({
      key: "pfand", marke: { text: "Pfand", ton: "grau" },
      title: n === 1 ? "1 Hinweis zum Schlüsselpfand" : `${n} Hinweise zum Schlüsselpfand`,
      text: `${teile.join(". ")}. Danach den Hinweis abhaken.`,
      action: "Hinweise ansehen",
      href: "/admin/mitglieder",
      urgent: false,
    });
  }

  return liste;
}

// ---------------------------------------------------------------------------
// Heute zu tun (Start der Verwaltung)
// ---------------------------------------------------------------------------

/** Eine Zeile von antraege_uebersicht(), soweit sie zaehlt. */
export interface AntragUebersichtStand {
  /** Stand der einen Person des Antrags (Enum antragsstand). */
  stand: string;
  spam: boolean;
}

/**
 * Wartet der Antrag auf den Vorstand? Die Person ist noch nicht entschieden,
 * und der Antrag ist kein Spam. Ein Antrag gilt fuer genau eine Person
 * (TCM-128).
 */
export function istOffenerAntrag(a: AntragUebersichtStand): boolean {
  return a.stand === "neu" && !a.spam;
}

export interface AdminTodoInput extends GeldAufgabenInput {
  /** antraege_uebersicht(): offen sind die Antraege nach istOffenerAntrag. */
  antraege: readonly (AntragUebersichtStand & { eingegangen_am: string })[];
}

export interface AdminTodo {
  key: string;
  title: string;
  text: string;
  action: string;
  href: string;
  /** true = es muss jemand handeln; false = nur zur Kenntnis */
  urgent: boolean;
}

/** Ganze Tage zwischen zwei ISO-Tagen, ohne Zeitzonenfalle. */
function tageZwischen(von: string, bis: string): number {
  const tag = (iso: string) => {
    const [j, m, t] = iso.slice(0, 10).split("-").map(Number) as [number, number, number];
    return Date.UTC(j, m - 1, t);
  };
  return Math.round((tag(bis) - tag(von)) / 86_400_000);
}

/**
 * Nur echte offene Punkte, je mit einem Ziel: die Mitgliedsantraege zuerst,
 * dann die Aufgaben des Geldwegs wie in der Kasse. Leer heisst: alles
 * erledigt.
 */
export function adminTodos(input: AdminTodoInput): AdminTodo[] {
  const liste: AdminTodo[] = [];

  const offen = input.antraege.filter(istOffenerAntrag);
  if (offen.length > 0) {
    const n = offen.length;
    // Eingangsdatum als Berliner Tag: Antraege kommen als Zeitstempel.
    const aeltester = offen.map((a) => a.eingegangen_am).sort()[0]!;
    const tage = Math.max(0, tageZwischen(berlinTag(aeltester), input.heute));
    liste.push({
      key: "antraege",
      title: n === 1 ? "1 Mitgliedsantrag" : `${n} Mitgliedsanträge`,
      text: tage === 0 ? "Der älteste ist von heute." : `Ältester seit ${tage} ${tage === 1 ? "Tag" : "Tagen"} offen`,
      action: "Anträge prüfen",
      href: "/admin/mitglieder/antraege",
      urgent: true,
    });
  }

  for (const a of geldAufgaben(input)) {
    liste.push({ key: a.key, title: a.title, text: a.text, action: a.action, href: a.href, urgent: a.urgent });
  }
  return liste;
}

const BERLIN_TAG = new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Berlin", year: "numeric", month: "2-digit", day: "2-digit" });

/** Ein Zeitstempel als Berliner Tag (ISO); ein reines Datum bleibt, wie es ist. */
function berlinTag(wert: string): string {
  if (/^\d{4}-\d{2}-\d{2}$/.test(wert)) return wert;
  const d = new Date(wert);
  return Number.isNaN(d.getTime()) ? wert.slice(0, 10) : BERLIN_TAG.format(d);
}

// ---------------------------------------------------------------------------
// Mitgliedschaft
// ---------------------------------------------------------------------------

export type MemberCategory = "aktiv" | "jugend" | "passiv";

/**
 * Die Beitragsarten eines Jahres grob eingeordnet, fuer die Filter der
 * Mitgliederliste. Beitragsarten legt der Vorstand selbst an; eingeordnet wird
 * deshalb nach Code und Name, nicht nach einer festen Liste. Seit Teil 3 hat
 * eine Mitgliedschaft je Tag genau eine Beitragsart; bei mehreren (etwa ueber
 * ein Jahr mit Wechsel) gewinnt passiv vor Jugend vor aktiv.
 */
export function memberCategory(fees: readonly { code: string; name: string }[]): MemberCategory | null {
  if (fees.length === 0) return null;
  const text = fees.map((f) => `${f.code} ${f.name}`).join(" ").toLowerCase();
  if (/passiv/.test(text)) return "passiv";
  if (/jugend|kind/.test(text)) return "jugend";
  return "aktiv";
}
