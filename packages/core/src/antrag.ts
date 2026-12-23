/**
 * Mitgliedsantrag: Eingabe, Stände, Bestätigung und die Akten
 * (Teil 14, Abschnitt 3.2; Datenbank: 20270101000600_antrag.sql, Teil 2).
 *
 * Ein Antrag gilt für genau eine Person (TCM-128). Zwei Wege, ihn zu stellen:
 *
 *   Formular ohne Konto   antrag_beginnen(p_daten) über die Edge Function
 *                         mitgliedsantrag; p_daten = { nachricht?,
 *                         kontakt_email?, person, erziehungsberechtigt? }
 *   aus dem Konto         antrag_aus_konto(p_daten) direkt;
 *                         p_daten = { nachricht?, erziehungsberechtigt? }:
 *                         die angemeldete Person wird selbst Mitglied
 *
 * Bei Minderjährigen gehören Name und Zustimmung einer
 * erziehungsberechtigten Person dazu, bei Erwachsenen nicht. Die
 * Kontaktadresse darf bei Minderjährigen die der Eltern sein; die Adresse der
 * Person selbst ist dann freiwillig.
 *
 * Die Datenbank weist unbekannte Schlüssel ab. Deshalb stehen die erlaubten
 * Schlüssel hier als Liste, und ein Test hält sie gleich mit der Migration.
 * Geprüft wird hier nur, was ohne Datenbank klar ist; alle übrigen Regeln
 * (Volljährigkeit, Adressen, Sperren) meldet die Datenbank, und ihre
 * Meldung geht unverändert durch.
 *
 * Nach der Annahme (antragsperson_annehmen) lädt der Client die Person über
 * member-login ein, wenn `einladen` wahr ist (einladenNachAnnahme).
 */

import type { Enums } from "./client";
import type { Beschriftung, Forderungsstand } from "./forderungen";
import {
  objekt, objektListe, objektOderNull, text, textOderNull, wahr, zahl, type Objekt,
} from "./geld-leser";

// ---------------------------------------------------------------------------
// Eingabe
// ---------------------------------------------------------------------------

/** Schlüssel der Person in antrag_beginnen (v_erlaubt in private.antragsperson_eingabe). */
export const ANTRAG_PERSON_FELDER = [
  "vorname", "nachname", "titel", "geschlecht", "anrede", "geburtsdatum", "email",
  "telefon", "mobil", "strasse", "plz", "ort", "land", "gewuenschte_beitragsart_id",
] as const;

export type AntragPersonFeld = (typeof ANTRAG_PERSON_FELDER)[number];

/** Die Person in p_daten. Leere Texte fehlen. */
export type AntragPerson = { [F in AntragPersonFeld]?: string };

/** Die erziehungsberechtigte Person, nur bei Minderjährigen. Typen statt Schnittstellen: p_daten geht als Json an die RPC. */
export type AntragErziehungsberechtigt = {
  name: string;
  zustimmung: true;
};

/** p_daten für antrag_beginnen. */
export interface AntragEingabe {
  nachricht?: string;
  kontakt_email?: string;
  person: AntragPerson;
  erziehungsberechtigt?: AntragErziehungsberechtigt;
}

/** p_daten für antrag_aus_konto: die angemeldete Person wird selbst Mitglied. */
export type AntragAusKontoEingabe = {
  nachricht?: string;
  erziehungsberechtigt?: AntragErziehungsberechtigt;
};

/** Die Person, wie das Formular sie hält: Texte dürfen leer sein. */
export type AntragFormularPerson = { [F in AntragPersonFeld]?: string | null };

/** Die erziehungsberechtigte Person, wie das Formular sie hält. */
export interface AntragFormularErziehungsberechtigt {
  name?: string | null;
  zustimmung?: boolean | null;
}

/** Die Sätze der Vorprüfung, wortgleich mit der Migration (der Test prüft das). */
export const ANTRAG_TEXT = {
  name: "Bitte Vor- und Nachnamen angeben.",
  geburtsdatum: "Bitte das Geburtsdatum angeben.",
  erziehungsberechtigtName: "Bitte den Namen einer erziehungsberechtigten Person angeben.",
  zustimmung: "Bitte die Zustimmung der erziehungsberechtigten Person bestätigen.",
} as const;

export type AntragEingabeErgebnis<T> = { ok: true; daten: T } | { ok: false; meldung: string };

function bereinigt(wert: string | null | undefined, feld: AntragPersonFeld): string | undefined {
  const t = (wert ?? "").trim();
  if (t === "") return undefined;
  return feld === "email" ? t.toLowerCase() : t;
}

function textfelder(p: AntragFormularPerson): AntragPerson {
  const aus: AntragPerson = {};
  for (const f of ANTRAG_PERSON_FELDER) {
    const w = bereinigt(p[f], f);
    if (w !== undefined) aus[f] = w;
  }
  return aus;
}

function nachricht(wert: string | null | undefined): { nachricht?: string } {
  const t = (wert ?? "").trim();
  return t ? { nachricht: t } : {};
}

/**
 * Die erziehungsberechtigte Person aus dem Formular. Ohne Namen und ohne
 * Zustimmung fehlt sie ganz (Erwachsene, oder das Formular zeigt die Felder
 * nicht); ob sie fehlen darf, sagt die Datenbank. Sonst braucht sie beides.
 */
function erziehungsberechtigt(
  e: AntragFormularErziehungsberechtigt | null | undefined,
): AntragEingabeErgebnis<{ erziehungsberechtigt?: AntragErziehungsberechtigt }> {
  const name = (e?.name ?? "").trim();
  const zustimmung = e?.zustimmung === true;
  if (!name && !zustimmung) return { ok: true, daten: {} };
  if (!name) return { ok: false, meldung: ANTRAG_TEXT.erziehungsberechtigtName };
  if (!zustimmung) return { ok: false, meldung: ANTRAG_TEXT.zustimmung };
  return { ok: true, daten: { erziehungsberechtigt: { name, zustimmung: true } } };
}

/**
 * Baut p_daten für antrag_beginnen aus dem Formular. Leere Texte fallen weg,
 * die E-Mail-Adressen werden klein, unbekannte Felder fallen weg. Vorgeprüft:
 * Vor- und Nachname, Geburtsdatum, und eine angefangene Angabe zur
 * erziehungsberechtigten Person braucht Namen und Zustimmung.
 */
export function antragEingabe(formular: {
  nachricht?: string | null;
  kontakt_email?: string | null;
  person: AntragFormularPerson;
  erziehungsberechtigt?: AntragFormularErziehungsberechtigt | null;
}): AntragEingabeErgebnis<AntragEingabe> {
  const person = textfelder(formular.person ?? {});
  if (!person.vorname || !person.nachname) return { ok: false, meldung: ANTRAG_TEXT.name };
  if (!person.geburtsdatum) return { ok: false, meldung: ANTRAG_TEXT.geburtsdatum };

  const erz = erziehungsberechtigt(formular.erziehungsberechtigt);
  if (!erz.ok) return erz;

  const kontakt = (formular.kontakt_email ?? "").trim().toLowerCase();
  return {
    ok: true,
    daten: {
      ...nachricht(formular.nachricht),
      ...(kontakt ? { kontakt_email: kontakt } : {}),
      person,
      ...erz.daten,
    },
  };
}

/** Baut p_daten für antrag_aus_konto: die angemeldete Person wird selbst Mitglied. */
export function antragAusKontoEingabe(formular: {
  nachricht?: string | null;
  erziehungsberechtigt?: AntragFormularErziehungsberechtigt | null;
}): AntragEingabeErgebnis<AntragAusKontoEingabe> {
  const erz = erziehungsberechtigt(formular.erziehungsberechtigt);
  if (!erz.ok) return erz;
  return { ok: true, daten: { ...nachricht(formular.nachricht), ...erz.daten } };
}

function alsDatum(wert: string | Date): { j: number; m: number; t: number } | null {
  if (wert instanceof Date) {
    return { j: wert.getFullYear(), m: wert.getMonth() + 1, t: wert.getDate() };
  }
  const treffer = /^(\d{4})-(\d{2})-(\d{2})/.exec(wert);
  if (!treffer) return null;
  return { j: Number(treffer[1]), m: Number(treffer[2]), t: Number(treffer[3]) };
}

/**
 * Ob jemand für den Mitgliedsantrag minderjährig ist: Dann gehören Name und
 * Zustimmung einer erziehungsberechtigten Person dazu (öffentliches Formular
 * und Antrag aus dem Konto). Sonst schaut nichts aufs Alter; das Konto kennt
 * keins (Entscheidung vom 19.12.2026).
 *
 * Minderjährig bis zum Tag vor dem 18. Geburtstag, wie private.volljaehrig_am.
 * Wer am 29. Februar geboren ist, wird in einem Gemeinjahr am 1. März
 * volljährig (§ 188 Abs. 3 BGB). Ohne gültiges Geburtsdatum: nicht
 * minderjährig. Die Regel selbst prüft die Datenbank.
 */
export function istMinderjaehrig(
  birthday: string | Date | null | undefined,
  heute: string | Date = new Date(),
): boolean {
  if (!birthday) return false;
  const g = alsDatum(birthday);
  const h = alsDatum(heute);
  if (!g || !h) return false;
  const jahr = g.j + 18;
  if (h.j !== jahr) return h.j < jahr;
  // Den 29. Februar gibt es im Gemeinjahr nicht: dann ab dem 1. März.
  const letzterTag = new Date(Date.UTC(jahr, g.m, 0)).getUTCDate();
  const [monat, tag] = g.t > letzterTag ? [g.m + 1, 1] : [g.m, g.t];
  return h.m < monat || (h.m === monat && h.t < tag);
}

// ---------------------------------------------------------------------------
// Stände
// ---------------------------------------------------------------------------

export type Antragspersonenstand = Enums<"antragsstand">;

/** Stand einer Person im Antrag (Enum antragsstand an antragspersonen.stand). */
export const ANTRAGSPERSONENSTAND: Record<Antragspersonenstand, Beschriftung> = {
  neu: { bezeichnung: "Offen", ton: "gelb" },
  angenommen: { bezeichnung: "Aufgenommen", ton: "gruen" },
  abgelehnt: { bezeichnung: "Abgelehnt", ton: "grau" },
};

/**
 * Stand eines Antrags als Ganzes. Die Datenbank hat dafür kein Enum, nur
 * `offen` und `spam_am`; die Werte heißen wie die Filter von
 * antraege_uebersicht.
 */
export type Antragsstand = "offen" | "erledigt" | "spam";

export const ANTRAGSSTAND: Record<Antragsstand, Beschriftung> = {
  offen: { bezeichnung: "Offen", ton: "gelb" },
  erledigt: { bezeichnung: "Erledigt", ton: "grau" },
  spam: { bezeichnung: "Spam", ton: "rot" },
};

/** Der Stand eines Antrags aus `offen` und `spam_am`, wie der Filter von antraege_uebersicht. */
export function antragsstand(antrag: { offen: boolean; spam_am: string | null }): Antragsstand {
  if (antrag.spam_am) return "spam";
  return antrag.offen ? "offen" : "erledigt";
}

// ---------------------------------------------------------------------------
// Bestätigung über den Link
// ---------------------------------------------------------------------------

/** Rückgabe von antrag_bestaetigung_stand (bestaetigt, offen, abgelaufen) und antrag_bestaetigen (dazu schon_bestaetigt). */
export type AntragBestaetigungStand = "bestaetigt" | "offen" | "abgelaufen" | "schon_bestaetigt";

export interface AntragBestaetigungText {
  titel: string;
  unterzeile: string;
  /** Der hervorgehobene Satz. */
  hinweis: string;
  /** Die Absätze darunter. */
  text: readonly string[];
}

const BESTAETIGT_TEXT = [
  "Der Vorstand meldet sich in den nächsten Tagen bei dir, meist per E-Mail. Sobald er " +
    "deinen Antrag angenommen hat, bekommst du eine Einladung zur Vereins-App. Damit buchst " +
    "du Plätze, siehst deine Getränke und pflegst deine Daten selbst.",
  "Fragen bis dahin? Sprich uns einfach auf der Anlage an.",
] as const;

/** Die Sätze der Seite /antrag/bestaetigen, übernommen aus dem bisherigen Web. */
export const ANTRAG_BESTAETIGUNG: Record<AntragBestaetigungStand, AntragBestaetigungText> = {
  bestaetigt: {
    titel: "Bestätigt.",
    unterzeile: "Dein Antrag ist beim Vorstand angekommen.",
    hinweis: "Danke! Deine E-Mail-Adresse ist bestätigt.",
    text: BESTAETIGT_TEXT,
  },
  schon_bestaetigt: {
    titel: "Bestätigt.",
    unterzeile: "Dein Antrag ist beim Vorstand angekommen.",
    hinweis: "Deine E-Mail-Adresse war schon bestätigt.",
    text: BESTAETIGT_TEXT,
  },
  offen: {
    titel: "Antrag bestätigen.",
    unterzeile: "Ein Klick, dann geht dein Antrag an den Vorstand.",
    hinweis: "Damit bestätigst du, dass die E-Mail-Adresse im Antrag dir gehört.",
    text: [],
  },
  abgelaufen: {
    titel: "Link abgelaufen.",
    unterzeile: "Dieser Bestätigungslink gilt nicht mehr.",
    hinweis: "Ein Bestätigungslink gilt 24 Stunden, und immer nur der neueste aus deinem Postfach.",
    text: ["Stell den Antrag einfach noch einmal. Du bekommst dann einen frischen Link."],
  },
};

/** Der Stand aus der Rückgabe der RPC; Unbekanntes gilt als abgelaufen. */
export function antragBestaetigungStand(wert: unknown): AntragBestaetigungStand {
  return typeof wert === "string" && Object.hasOwn(ANTRAG_BESTAETIGUNG, wert)
    ? (wert as AntragBestaetigungStand)
    : "abgelaufen";
}

// ---------------------------------------------------------------------------
// antrag_akte()
// ---------------------------------------------------------------------------

export interface AntragDublette {
  person_id: string;
  vorname: string;
  nachname: string;
  geburtsdatum: string | null;
  email: string | null;
  /** private.mitgliedsstand: etwa mitglied, ehemalig, ohne_mitgliedschaft. */
  stand: string;
}

export interface AntragAktePerson {
  id: string;
  person_id: string | null;
  vorname: string;
  nachname: string;
  titel: string | null;
  geschlecht: Enums<"geschlecht"> | string | null;
  anrede: Enums<"anrede"> | string | null;
  geburtsdatum: string | null;
  email: string | null;
  telefon: string | null;
  mobil: string | null;
  strasse: string | null;
  plz: string | null;
  ort: string | null;
  land: string | null;
  gewuenschte_beitragsart_id: string | null;
  moegliches_duplikat: boolean;
  stand: Antragspersonenstand | string;
  entschieden_am: string | null;
  entschieden_von: string | null;
  hinweis: string | null;
  mitgliedschaft_id: string | null;
  angelegt_am: string;
  minderjaehrig: boolean;
  /** Name der erziehungsberechtigten Person, nur bei Minderjährigen. */
  erziehungsberechtigt_name: string | null;
  /** Wann sie zugestimmt hat (mit dem Antrag). */
  erziehungsberechtigt_zugestimmt_am: string | null;
  dubletten: AntragDublette[];
}

export interface AntragAkte {
  antrag: {
    id: string;
    email: string;
    antragsteller_id: string | null;
    nachricht: string | null;
    eingegangen_am: string;
    bestaetigt_am: string | null;
    spam_am: string | null;
    offen: boolean;
  };
  /** Die eine Person des Antrags; null nur bei einer kaputten Antwort. */
  person: AntragAktePerson | null;
}

function dubletteLesen(o: Objekt): AntragDublette {
  return {
    person_id: text(o.person_id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    geburtsdatum: textOderNull(o.geburtsdatum),
    email: textOderNull(o.email),
    stand: text(o.stand),
  };
}

function antragAktePersonLesen(o: Objekt): AntragAktePerson {
  return {
    id: text(o.id),
    person_id: textOderNull(o.person_id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    titel: textOderNull(o.titel),
    geschlecht: textOderNull(o.geschlecht),
    anrede: textOderNull(o.anrede),
    geburtsdatum: textOderNull(o.geburtsdatum),
    email: textOderNull(o.email),
    telefon: textOderNull(o.telefon),
    mobil: textOderNull(o.mobil),
    strasse: textOderNull(o.strasse),
    plz: textOderNull(o.plz),
    ort: textOderNull(o.ort),
    land: textOderNull(o.land),
    gewuenschte_beitragsart_id: textOderNull(o.gewuenschte_beitragsart_id),
    moegliches_duplikat: wahr(o.moegliches_duplikat),
    stand: text(o.stand),
    entschieden_am: textOderNull(o.entschieden_am),
    entschieden_von: textOderNull(o.entschieden_von),
    hinweis: textOderNull(o.hinweis),
    mitgliedschaft_id: textOderNull(o.mitgliedschaft_id),
    angelegt_am: text(o.angelegt_am),
    minderjaehrig: wahr(o.minderjaehrig),
    erziehungsberechtigt_name: textOderNull(o.erziehungsberechtigt_name),
    erziehungsberechtigt_zugestimmt_am: textOderNull(o.erziehungsberechtigt_zugestimmt_am),
    dubletten: objektListe(o.dubletten, dubletteLesen),
  };
}

/** Antwort von antrag_akte(p_antrag_id). Wirft nie. */
export function antragAkteLesen(json: unknown): AntragAkte {
  const o = objekt(json);
  const a = objekt(o.antrag);
  return {
    antrag: {
      id: text(a.id),
      email: text(a.email),
      antragsteller_id: textOderNull(a.antragsteller_id),
      nachricht: textOderNull(a.nachricht),
      eingegangen_am: text(a.eingegangen_am),
      bestaetigt_am: textOderNull(a.bestaetigt_am),
      spam_am: textOderNull(a.spam_am),
      offen: wahr(a.offen),
    },
    person: objektOderNull(o.person, antragAktePersonLesen),
  };
}

// ---------------------------------------------------------------------------
// person_akte()
// ---------------------------------------------------------------------------

/** Die Zeile der Person, wie person_akte sie liefert (to_jsonb ohne altdaten), soweit die Verwaltung sie zeigt. */
export interface AktePerson {
  id: string;
  auth_user_id: string | null;
  vorname: string;
  nachname: string;
  titel: string | null;
  geschlecht: Enums<"geschlecht"> | string | null;
  anrede: Enums<"anrede"> | string | null;
  geburtsdatum: string | null;
  email: string | null;
  telefon: string | null;
  mobil: string | null;
  strasse: string | null;
  plz: string | null;
  ort: string | null;
  land: string | null;
  staatsangehoerigkeit: string | null;
  notfall_name: string | null;
  notfall_telefon: string | null;
  notfall_beziehung: string | null;
  lk: string | null;
  nuliga_id: string | null;
  eingeladen_am: string | null;
  onboarding_stammdaten_am: string | null;
  onboarding_abgeschlossen_am: string | null;
  gesperrt_am: string | null;
  gesperrt_von: string | null;
  geloescht_am: string | null;
  herkunft: Enums<"herkunft"> | string;
  angelegt_am: string;
  geaendert_am: string;
}

export interface AktePartner {
  person_id: string;
  mitgliedschaft_id: string;
  name: string;
}

export interface AkteMitgliedschaft {
  id: string;
  nummer: string | null;
  beginn: string;
  ende: string | null;
  gekuendigt_am: string | null;
  kuendigung_grund: string | null;
  kuendigung_bestaetigt_am: string | null;
  austritt_vollzogen_am: string | null;
  spielrecht: Enums<"spielrecht"> | string;
  spielrecht_seit: string | null;
  schluessel: boolean;
  /** Das Pfand ist schon vor der App bezahlt, es gibt keine Forderung dazu. */
  pfand_vor_app: boolean;
  /** Seit wann der Hinweis zum Pfand besteht; offen, solange pfand_erledigt_am leer ist. */
  pfand_rueckgabe_am: string | null;
  pfand_erledigt_am: string | null;
  /** Stand der Pfandforderung, die gerade zählt: die letzte, weder storniert noch ausgezahlt. Sonst null. */
  pfand_stand: Forderungsstand | string | null;
  beitragsgemeinschaft_id: string | null;
  /** Die andere Person der Beitragsgemeinschaft. */
  partner: AktePartner | null;
  notizen: string | null;
}

export interface AkteRolle {
  rolle: Enums<"rolle"> | string;
  erteilt_am: string | null;
  erteilt_von: string | null;
}

export interface PersonAkte {
  person: AktePerson;
  mitglied: boolean;
  /** So viel Pfand fordert die Verwaltung beim Ausgeben eines Schlüssels. */
  pfand_cent: number;
  mitgliedschaften: AkteMitgliedschaft[];
  rollen: AkteRolle[];
}

function aktePersonLesen(o: Objekt): AktePerson {
  return {
    id: text(o.id),
    auth_user_id: textOderNull(o.auth_user_id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    titel: textOderNull(o.titel),
    geschlecht: textOderNull(o.geschlecht),
    anrede: textOderNull(o.anrede),
    geburtsdatum: textOderNull(o.geburtsdatum),
    email: textOderNull(o.email),
    telefon: textOderNull(o.telefon),
    mobil: textOderNull(o.mobil),
    strasse: textOderNull(o.strasse),
    plz: textOderNull(o.plz),
    ort: textOderNull(o.ort),
    land: textOderNull(o.land),
    staatsangehoerigkeit: textOderNull(o.staatsangehoerigkeit),
    notfall_name: textOderNull(o.notfall_name),
    notfall_telefon: textOderNull(o.notfall_telefon),
    notfall_beziehung: textOderNull(o.notfall_beziehung),
    lk: textOderNull(o.lk),
    nuliga_id: textOderNull(o.nuliga_id),
    eingeladen_am: textOderNull(o.eingeladen_am),
    onboarding_stammdaten_am: textOderNull(o.onboarding_stammdaten_am),
    onboarding_abgeschlossen_am: textOderNull(o.onboarding_abgeschlossen_am),
    gesperrt_am: textOderNull(o.gesperrt_am),
    gesperrt_von: textOderNull(o.gesperrt_von),
    geloescht_am: textOderNull(o.geloescht_am),
    herkunft: text(o.herkunft),
    angelegt_am: text(o.angelegt_am),
    geaendert_am: text(o.geaendert_am),
  };
}

function akteMitgliedschaftLesen(o: Objekt): AkteMitgliedschaft {
  return {
    id: text(o.id),
    nummer: textOderNull(o.nummer),
    beginn: text(o.beginn),
    ende: textOderNull(o.ende),
    gekuendigt_am: textOderNull(o.gekuendigt_am),
    kuendigung_grund: textOderNull(o.kuendigung_grund),
    kuendigung_bestaetigt_am: textOderNull(o.kuendigung_bestaetigt_am),
    austritt_vollzogen_am: textOderNull(o.austritt_vollzogen_am),
    spielrecht: text(o.spielrecht),
    spielrecht_seit: textOderNull(o.spielrecht_seit),
    schluessel: wahr(o.schluessel),
    pfand_vor_app: wahr(o.pfand_vor_app),
    pfand_rueckgabe_am: textOderNull(o.pfand_rueckgabe_am),
    pfand_erledigt_am: textOderNull(o.pfand_erledigt_am),
    pfand_stand: textOderNull(o.pfand_stand),
    beitragsgemeinschaft_id: textOderNull(o.beitragsgemeinschaft_id),
    partner: objektOderNull(o.partner, (p) => ({
      person_id: text(p.person_id), mitgliedschaft_id: text(p.mitgliedschaft_id), name: text(p.name),
    })),
    notizen: textOderNull(o.notizen),
  };
}

function akteRolleLesen(o: Objekt): AkteRolle {
  return { rolle: text(o.rolle), erteilt_am: textOderNull(o.erteilt_am), erteilt_von: textOderNull(o.erteilt_von) };
}

const LEERE_PERSON = aktePersonLesen({});

/** Antwort von person_akte(p_person_id). Wirft nie. */
export function personAkteLesen(json: unknown): PersonAkte {
  const o = objekt(json);
  return {
    person: objektOderNull(o.person, aktePersonLesen) ?? LEERE_PERSON,
    mitglied: wahr(o.mitglied),
    pfand_cent: zahl(o.pfand_cent),
    mitgliedschaften: objektListe(o.mitgliedschaften, akteMitgliedschaftLesen),
    rollen: objektListe(o.rollen, akteRolleLesen),
  };
}

// ---------------------------------------------------------------------------
// Nach der Annahme
// ---------------------------------------------------------------------------

/**
 * Wen der Client nach der Annahme über member-login einlädt (`einladen`):
 * die Person der ersten Zeile, wenn `einladen` wahr ist, sonst niemanden.
 * Wirft nie.
 */
export function einladenNachAnnahme(zeilen: unknown): string | null {
  const z = Array.isArray(zeilen) ? objekt(zeilen[0]) : objekt(zeilen);
  if (z.einladen !== true) return null;
  const id = textOderNull(z.person_id);
  return id || null;
}
