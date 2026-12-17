/**
 * Der Einzug: was die Finanzen ueber einen Einzug anzeigen (Teil 11,
 * Abschnitt 4; Teil 4, Abschnitt 6).
 *
 * Ein Einzug entsteht mit der Ankuendigung (einzug_vorbereiten oder der
 * Monatslauf) und hat fuenf Staende: entwurf (angekuendigt) -> datei_erzeugt
 * -> eingereicht -> abgeschlossen, daneben abgebrochen. Abgeschlossen wird er
 * nicht von Hand: Die Lastschriften gelten einzug.eingezogen_nach_tagen
 * Bankarbeitstage nach dem Einzugstag als eingezogen, dann schliesst er sich
 * selbst. Eine Rueckgabe laesst sich auch danach erfassen.
 *
 * Reine Darstellung. Was erlaubt ist, entscheidet die Datenbank; die Leser
 * machen aus ihren Antworten feste Typen (Teil 9, Regel 5).
 */

import type { Enums } from "./client";
import { geldAufgaben, isoDateLabel, type GeldAufgabe, type GeldAufgabenInput } from "./admin";
import type { Forderungsart } from "./forderungen";
import { EINZUGSSTAND, beschriftung, type GeldTon } from "./forderungen";
import {
  objekt, objektListe, objektOderNull, text, textListe, textOderNull, wahr, zahl, type Objekt,
} from "./geld-leser";
import type { DebtorItem, DirectDebitBatch, PainVersion } from "./sepa/types";

const MONATE = [
  "Januar", "Februar", "März", "April", "Mai", "Juni",
  "Juli", "August", "September", "Oktober", "November", "Dezember",
];

/** ISO-Tag plus n Tage, ohne Zeitzonenfalle. */
export function isoPlusTage(iso: string, tage: number): string {
  const [j, m, t] = iso.slice(0, 10).split("-").map(Number) as [number, number, number];
  return new Date(Date.UTC(j, m - 1, t + tage)).toISOString().slice(0, 10);
}

/** "2026-09" -> "September 2026", "2027" bleibt "2027" (forderungen.zeitraum). */
export function zeitraumText(period: string | null | undefined): string | null {
  if (!period) return null;
  const monat = /^(\d{4})-(\d{2})$/.exec(period);
  if (monat) {
    const name = MONATE[Number(monat[2]) - 1];
    return name ? `${name} ${monat[1]}` : period;
  }
  return period;
}

// ---------------------------------------------------------------------------
// Leser
// ---------------------------------------------------------------------------

export type Einzugsstand = Enums<"einzugsstand">;

/** Eine Zeile von einzuege_uebersicht(). */
export interface EinzugZeile {
  id: string;
  einzugstag: string;
  bezeichnung: string;
  automatisch: boolean;
  stand: Einzugsstand | string;
  summe_cent: number;
  anzahl: number;
  /** Zahl der Rueckgaben im Einzug. */
  rueckgaben: number;
}

export function einzugLaeuft(einzug: EinzugZeile): boolean {
  return ["entwurf", "datei_erzeugt", "eingereicht"].includes(einzug.stand);
}

/** Offene Entwürfe und Bankdateien bleiben auch nach dem Termin sichtbar. Bei Gleichstand zählt die RPC-Reihenfolge. */
export function naechsterEinzug(einzuege: readonly EinzugZeile[], heute: string): EinzugZeile | null {
  let naechster: EinzugZeile | null = null;
  for (const einzug of einzuege) {
    if (!einzugLaeuft(einzug) || einzug.anzahl <= 0) continue;
    if (einzug.stand === "eingereicht" && einzug.einzugstag < heute) continue;
    if (!naechster || einzug.einzugstag < naechster.einzugstag) naechster = einzug;
  }
  return naechster;
}

/** Antwort von einzuege_uebersicht(). */
export function einzuegeUebersichtLesen(json: unknown): EinzugZeile[] {
  return objektListe(json, (o) => ({
    id: text(o.id),
    einzugstag: text(o.einzugstag),
    bezeichnung: text(o.bezeichnung),
    automatisch: wahr(o.automatisch),
    stand: text(o.stand),
    summe_cent: zahl(o.summe_cent),
    anzahl: zahl(o.anzahl),
    rueckgaben: zahl(o.rueckgaben),
  }));
}

/** Eine Lastschrift in einzug(). */
export interface EinzugLastschrift {
  id: string;
  zahler_id: string;
  zahler: string;
  kennung: string;
  betrag_cent: number;
  stand: Enums<"lastschriftstand"> | string;
  mandatsreferenz: string;
  /** Namen der Personen, deren Forderungen darin stecken. */
  personen: string[];
  arten: (Forderungsart | string)[];
  rueckgabe: {
    id: string;
    datum: string;
    folge: Enums<"rueckgabefolge"> | string;
    aufloesung: Enums<"rueckgabefolge"> | string | null;
    grund: string | null;
    bankgebuehr_cent: number;
  } | null;
}

/** Antwort von einzug(p_id): die Zeile aus einzuege und die Lastschriften. */
export interface Einzug {
  id: string;
  einzugstag: string;
  bezeichnung: string;
  automatisch: boolean;
  stand: Einzugsstand | string;
  /** Leer heisst alle Arten. */
  arten: (Forderungsart | string)[];
  datei_pfad: string | null;
  glaeubiger_id: string | null;
  pain_version: string | null;
  summe_cent: number;
  anzahl: number;
  eingereicht_am: string | null;
  abgeschlossen_am: string | null;
  abgebrochen_am: string | null;
  abbruch_grund: string | null;
  /** Zeitpunkt des Anlegens, zugleich der Ankuendigung. */
  angelegt_am: string;
  /** Name, wer den Einzug angelegt hat; null beim Monatslauf. */
  angelegt_von: string | null;
  lastschriften: EinzugLastschrift[];
}

function einzugLastschriftLesen(o: Objekt): EinzugLastschrift {
  return {
    id: text(o.id),
    zahler_id: text(o.zahler_id),
    zahler: text(o.zahler),
    kennung: text(o.kennung),
    betrag_cent: zahl(o.betrag_cent),
    stand: text(o.stand),
    mandatsreferenz: text(o.mandatsreferenz),
    personen: textListe(o.personen),
    arten: textListe(o.arten),
    rueckgabe: objektOderNull(o.rueckgabe, (r) => ({
      id: text(r.id),
      datum: text(r.datum),
      folge: text(r.folge),
      aufloesung: textOderNull(r.aufloesung),
      grund: textOderNull(r.grund),
      bankgebuehr_cent: zahl(r.bankgebuehr_cent),
    })),
  };
}

/** Liest die Antwort von einzug(p_id). Wirft nie. */
export function einzugLesen(json: unknown): Einzug {
  const o = objekt(json);
  return {
    id: text(o.id),
    einzugstag: text(o.einzugstag),
    bezeichnung: text(o.bezeichnung),
    automatisch: wahr(o.automatisch),
    stand: text(o.stand),
    arten: textListe(o.arten),
    datei_pfad: textOderNull(o.datei_pfad),
    glaeubiger_id: textOderNull(o.glaeubiger_id),
    pain_version: textOderNull(o.pain_version),
    summe_cent: zahl(o.summe_cent),
    anzahl: zahl(o.anzahl),
    eingereicht_am: textOderNull(o.eingereicht_am),
    abgeschlossen_am: textOderNull(o.abgeschlossen_am),
    abgebrochen_am: textOderNull(o.abgebrochen_am),
    abbruch_grund: textOderNull(o.abbruch_grund),
    angelegt_am: text(o.angelegt_am),
    angelegt_von: textOderNull(o.angelegt_von),
    lastschriften: objektListe(o.lastschriften, einzugLastschriftLesen),
  };
}

/** Antwort von einzug_datei_daten(p_einzug), wie die Datenbank sie liefert. */
export interface EinzugDateiDaten {
  kopf: {
    glaeubiger_name: string;
    glaeubiger_id: string;
    iban: string;
    /** "NOTPROVIDED", wenn der Verein keine BIC eingetragen hat. */
    bic: string | null;
    einzugstag: string;
    pain_version: string;
    bezeichnung: string;
    nachrichtenkennung: string;
    summe_cent: number;
    anzahl: number;
  };
  lastschriften: {
    kennung: string;
    inhaber: string;
    /** Die IBAN im Klartext. Nie speichern oder protokollieren. */
    iban: string;
    betrag_cent: number;
    mandatsreferenz: string;
    mandat_erteilt_am: string;
    verwendungszweck: string;
  }[];
}

/** Liest die Antwort von einzug_datei_daten. Wirft nie. */
export function einzugDateiDatenLesen(json: unknown): EinzugDateiDaten {
  const o = objekt(json);
  const k = objekt(o.kopf);
  return {
    kopf: {
      glaeubiger_name: text(k.glaeubiger_name),
      glaeubiger_id: text(k.glaeubiger_id),
      iban: text(k.iban),
      bic: textOderNull(k.bic),
      einzugstag: text(k.einzugstag),
      pain_version: text(k.pain_version),
      bezeichnung: text(k.bezeichnung),
      nachrichtenkennung: text(k.nachrichtenkennung),
      summe_cent: zahl(k.summe_cent),
      anzahl: zahl(k.anzahl),
    },
    lastschriften: objektListe(o.lastschriften, (l) => ({
      kennung: text(l.kennung),
      inhaber: text(l.inhaber),
      iban: text(l.iban),
      betrag_cent: zahl(l.betrag_cent),
      mandatsreferenz: text(l.mandatsreferenz),
      mandat_erteilt_am: text(l.mandat_erteilt_am),
      verwendungszweck: text(l.verwendungszweck),
    })),
  };
}

// ---------------------------------------------------------------------------
// Adapter fuer die Bankdatei
// ---------------------------------------------------------------------------

const PAIN_VERSIONEN: readonly PainVersion[] = ["pain.008.001.08", "pain.008.001.02"];

/**
 * Keine BIC: NOTPROVIDED, leer oder null. Die Datenbank liefert bei fehlender
 * BIC den Text NOTPROVIDED (Teil 9, 1.4); landete er als BIC in der Datei,
 * stuende <BICFI>NOTPROVIDED</BICFI> darin.
 */
function bicOderNichts(bic: string | null): string | undefined {
  const b = (bic ?? "").trim();
  return b === "" || b.toUpperCase() === "NOTPROVIDED" ? undefined : b;
}

/**
 * Macht aus der Antwort von einzug_datei_daten die Eingabe fuer buildPain008.
 * Fehlt etwas, das die Datei braucht, ein Satz statt einer Ausnahme.
 */
export function einzugDateiLesen(
  json: unknown,
  erzeugtAm: Date,
): { ok: true; batch: DirectDebitBatch } | { ok: false; meldung: string } {
  const { kopf, lastschriften } = einzugDateiDatenLesen(json);

  const fehltImKopf: [string, string][] = [
    [kopf.glaeubiger_name, "der Name des Vereins"],
    [kopf.glaeubiger_id, "die Gläubiger-ID des Vereins"],
    [kopf.iban, "die IBAN des Vereins"],
    [kopf.einzugstag, "der Abbuchungstag"],
    [kopf.nachrichtenkennung, "die Nachrichtenkennung"],
  ];
  const kopfFehlt = fehltImKopf.find(([wert]) => !wert.trim());
  if (kopfFehlt) return { ok: false, meldung: `Für die Bankdatei fehlt ${kopfFehlt[1]}.` };

  const painVersion = PAIN_VERSIONEN.find((v) => v === kopf.pain_version);
  if (!painVersion) {
    return { ok: false, meldung: `Das Format der Bankdatei „${kopf.pain_version}“ kennt die App nicht.` };
  }
  if (lastschriften.length === 0) {
    return { ok: false, meldung: "Der Einzug enthält keine Lastschrift." };
  }

  const items: DebtorItem[] = [];
  for (const l of lastschriften) {
    const wer = l.inhaber.trim() || l.kennung.trim() || "einer Lastschrift";
    const fehlt: [unknown, string][] = [
      [l.kennung.trim(), "die Kennung"],
      [l.inhaber.trim(), "der Kontoinhaber"],
      [l.iban.trim(), "die IBAN"],
      [l.betrag_cent > 0, "der Betrag"],
      [l.mandatsreferenz.trim(), "die Mandatsreferenz"],
      [l.mandat_erteilt_am.trim(), "das Datum des Mandats"],
    ];
    const luecke = fehlt.find(([wert]) => !wert);
    if (luecke) return { ok: false, meldung: `Für die Bankdatei fehlt bei ${wer} ${luecke[1]}.` };
    items.push({
      endToEndId: l.kennung,
      debtorName: l.inhaber,
      debtorIban: l.iban,
      amountCents: l.betrag_cent,
      remittanceInfo: l.verwendungszweck,
      mandate: { reference: l.mandatsreferenz, signedOn: l.mandat_erteilt_am },
    });
  }

  const bic = bicOderNichts(kopf.bic);
  return {
    ok: true,
    batch: {
      messageId: kopf.nachrichtenkennung,
      // Wie bisher: TCM-PMT- und die ersten 20 Zeichen der Kennung des Einzugs.
      paymentInfoId: `TCM-PMT-${kopf.nachrichtenkennung.replace(/^TCM-/, "").slice(0, 20)}`,
      collectionDate: kopf.einzugstag,
      creationDateTime: erzeugtAm.toISOString(),
      creditor: {
        name: kopf.glaeubiger_name,
        creditorId: kopf.glaeubiger_id,
        iban: kopf.iban,
        ...(bic ? { bic } : {}),
      },
      painVersion,
      items,
    },
  };
}

// ---------------------------------------------------------------------------
// Stand eines Einzugs
// ---------------------------------------------------------------------------

export type EinzugStandKey = "angekuendigt" | "datei" | "eingereicht" | "abgeschlossen";
export type EinzugSchrittState = "erledigt" | "aktuell" | "offen";

export interface EinzugSchritt {
  key: EinzugStandKey;
  name: string;
  info: string;
  state: EinzugSchrittState;
}

export interface EinzugStand {
  /** Text der Marke: der erreichte Stand, in den Worten der Datenbank. */
  label: string;
  ton: GeldTon;
  schritte: EinzugSchritt[];
  /** Was als Naechstes zu tun ist, oder null. */
  naechster: { titel: string; text: string } | null;
  /** Grund des Abbruchs, nur im Stand abgebrochen. */
  grund: string | null;
}

export interface EinzugStandInput {
  /** Felder wie einzug(p_id) und einzuege_uebersicht sie liefern. */
  stand: Einzugsstand | string;
  einzugstag: string;
  /** Zahl der Lastschriften, die nicht verworfen sind. */
  anzahl: number;
  /** Zahl der Rueckgaben (einzuege_uebersicht.rueckgaben). */
  rueckgaben: number;
  /** Zeitpunkt der Ankuendigung (einzuege.angelegt_am), falls bekannt. */
  angelegt_am?: string | null;
  abbruch_grund?: string | null;
  /** Heute in Berlin, ISO. */
  heute: string;
  /** Einstellung einzug.eingezogen_nach_tagen. */
  eingezogen_nach_tagen: number;
}

const SCHRITT_NAMEN: Record<EinzugStandKey, string> = {
  angekuendigt: "Angekündigt",
  datei: "Bankdatei",
  eingereicht: "Eingereicht",
  abgeschlossen: "Abgeschlossen",
};
const REIHE: EinzugStandKey[] = ["angekuendigt", "datei", "eingereicht", "abgeschlossen"];

function bankarbeitstage(n: number): string {
  return n === 1 ? "1 Bankarbeitstag" : `${n} Bankarbeitstage`;
}

function rueckgabenText(n: number): string {
  return n === 0 ? "keine Rückläufer" : `${n} Rückläufer`;
}

/**
 * Die vier Schritte eines Einzugs und der naechste Schritt. Einen Schritt
 * "abschliessen" von Hand gibt es nicht; ein abgebrochener Einzug hat eine
 * graue Marke, den Grund und keinen naechsten Schritt.
 */
export function einzugStand(input: EinzugStandInput): EinzugStand {
  const { stand, einzugstag, anzahl, rueckgaben, angelegt_am, heute, eingezogen_nach_tagen } = input;
  const abbuchung = isoDateLabel(einzugstag);
  const abgebrochen = stand === "abgebrochen";
  const ab = (staende: readonly string[]) => staende.includes(stand);

  const fertig: Record<EinzugStandKey, boolean> = {
    // Einen Einzug ohne Lastschrift bricht die Datenbank ab; nach dem Abbruch
    // zaehlt anzahl keine Lastschrift mehr, angekuendigt war er trotzdem.
    angekuendigt: anzahl > 0 || stand !== "entwurf",
    datei: ab(["datei_erzeugt", "eingereicht", "abgeschlossen"]),
    eingereicht: ab(["eingereicht", "abgeschlossen"]),
    abgeschlossen: stand === "abgeschlossen",
  };
  const aktuell = abgebrochen ? null : REIHE.find((k) => !fertig[k]) ?? null;
  const state = (k: EinzugStandKey): EinzugSchrittState =>
    fertig[k] ? "erledigt" : k === aktuell ? "aktuell" : "offen";

  const info: Record<EinzugStandKey, string> = {
    angekuendigt: angelegt_am ? `${isoDateLabel(angelegt_am)} · Abbuchung ${abbuchung}` : `Abbuchung ${abbuchung}`,
    datei: fertig.datei ? "liegt am Einzug" : stand === "entwurf" ? "jetzt möglich" : "–",
    eingereicht: fertig.eingereicht ? "bei der Bank" : abgebrochen ? "–" : "nach dem Hochladen vermerken",
    abgeschlossen: fertig.abgeschlossen
      ? rueckgabenText(rueckgaben)
      : abgebrochen ? "–" : "von selbst, wenn alles eingezogen ist",
  };
  const schritte = REIHE.map((key) => ({ key, name: SCHRITT_NAMEN[key], info: info[key], state: state(key) }));

  let naechster: EinzugStand["naechster"] = null;
  const nachTagen = `Die Lastschriften gelten ${bankarbeitstage(eingezogen_nach_tagen)} nach dem Abbuchungstag als eingezogen; dann schließt sich der Einzug von selbst ab. Eine Rückgabe lässt sich auch danach noch erfassen.`;
  if (stand === "entwurf") {
    naechster = {
      titel: "Bankdatei erzeugen und im Onlinebanking einreichen",
      text: `Du musst nicht warten: Die Bankdatei enthält den ${abbuchung} als Abbuchungstag, die Bank bucht erst dann ab.`,
    };
  } else if (stand === "datei_erzeugt") {
    naechster = {
      titel: "Im Onlinebanking einreichen",
      text: "Die Bankdatei im Onlinebanking hochladen. Die App bekommt von dort keine Rückmeldung – danach hier vermerken.",
    };
  } else if (stand === "eingereicht") {
    naechster = heute < einzugstag
      ? { titel: `Abbuchung am ${abbuchung}`, text: nachTagen }
      : { titel: "Rückläufer eintragen, wenn welche kommen", text: nachTagen };
  }

  const marke = beschriftung(EINZUGSSTAND, stand);
  return {
    label: marke.bezeichnung,
    ton: marke.ton,
    schritte,
    naechster,
    grund: abgebrochen ? input.abbruch_grund ?? null : null,
  };
}

// ---------------------------------------------------------------------------
// Was am Einzug moeglich ist
// ---------------------------------------------------------------------------

export type EinzugAktionRpc =
  | "einzug_datei_daten" | "einzug_eingereicht" | "einzug_datei_verwerfen" | "einzug_abbrechen" | "einzug_abgelehnt";

export interface EinzugAktion {
  rpc: EinzugAktionRpc;
  titel: string;
  /** Ein Weg zurueck (verwerfen, abbrechen, abgelehnt), kein Schritt nach vorn. */
  zurueck: boolean;
}

/**
 * Was am Einzug moeglich ist, abgelesen aus Teil 4, Abschnitt 6.3. Die
 * Datenbank prueft es noch einmal; hier geht es nur darum, keinen Knopf zu
 * zeigen, der sicher abgewiesen wird.
 */
export function einzugAktionen(einzug: {
  stand: Einzugsstand | string;
  lastschriften?: readonly { stand: string }[];
}): EinzugAktion[] {
  switch (einzug.stand) {
    case "entwurf":
      return [
        { rpc: "einzug_datei_daten", titel: "Bankdatei erzeugen", zurueck: false },
        { rpc: "einzug_abbrechen", titel: "Einzug abbrechen", zurueck: true },
      ];
    case "datei_erzeugt":
      return [
        { rpc: "einzug_eingereicht", titel: "Als eingereicht vermerken", zurueck: false },
        { rpc: "einzug_datei_verwerfen", titel: "Datei verwerfen", zurueck: true },
        { rpc: "einzug_abbrechen", titel: "Einzug abbrechen", zurueck: true },
      ];
    case "eingereicht": {
      const schonGebucht = (einzug.lastschriften ?? []).some((l) => l.stand === "eingezogen" || l.stand === "zurueckgegeben");
      return schonGebucht ? [] : [{ rpc: "einzug_abgelehnt", titel: "Bank hat die Datei abgelehnt", zurueck: true }];
    }
    default:
      return [];
  }
}

// ---------------------------------------------------------------------------
// Zu tun in der Kasse
// ---------------------------------------------------------------------------

/** Eine Aufgabe in der Kasse, mit Marke vor dem Titel. */
export type KasseTodo = GeldAufgabe;

/** Eingaben aus einzuege_uebersicht, klaerungen, ohne_mandat, einzug_vorschau, pfand_hinweise und der Einstellung einzug.automatisch. */
export type KasseTodoInput = GeldAufgabenInput;

/**
 * Was in der Kasse gerade wartet, in der Reihenfolge, in der es zu tun ist:
 * laufende Einzuege, Klaerungen, ohne Mandat, Einzug vorbereiten, Pfand.
 * Dieselben Eintraege zeigt der Start der Verwaltung (adminTodos).
 */
export function kasseTodos(input: KasseTodoInput): KasseTodo[] {
  return geldAufgaben(input);
}
