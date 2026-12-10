/**
 * Mitgliedsantrag: Eingabe, Stände, Bestätigung und die Akten
 * (Teil 14, Abschnitt 3.2; Datenbank: 20270101000600_antrag.sql, Teil 2).
 *
 * Zwei Wege, einen Antrag zu stellen:
 *
 *   Formular ohne Konto   antrag_beginnen(p_daten) über die Edge Function
 *                         mitgliedsantrag; p_daten = { nachricht?, personen }
 *   aus dem Konto         antrag_aus_konto(p_daten) direkt;
 *                         p_daten = { nachricht?, ich?, personen }, je Person
 *                         entweder { person_id } (ein vertretenes Kind) oder
 *                         die Angaben einer neuen minderjährigen Person
 *
 * Die Datenbank weist unbekannte Schlüssel ab. Deshalb stehen die erlaubten
 * Schlüssel hier als Liste, und ein Test hält sie gleich mit der Migration.
 * Geprüft wird hier nur, was ohne Datenbank klar ist; alle übrigen Regeln
 * (Volljährigkeit, Adressen, Sperren) meldet die Datenbank, und ihre
 * Meldung geht unverändert durch.
 *
 * Nach der Annahme einer Person (antragsperson_annehmen) lädt der Client die
 * Personen aus `einladen` über member-login ein (einladenNachAnnahme).
 */

import type { Enums } from "./client";
import type { Beschriftung } from "./forderungen";
import {
  objekt, objektListe, objektOderNull, text, textOderNull, wahr, type Objekt,
} from "./geld-leser";

// ---------------------------------------------------------------------------
// Eingabe
// ---------------------------------------------------------------------------

/** Schlüssel je Person in antrag_beginnen (v_erlaubt). */
export const ANTRAG_PERSON_FELDER = [
  "ist_antragsteller", "wird_mitglied", "vorname", "nachname", "titel", "geschlecht", "anrede",
  "geburtsdatum", "email", "telefon", "mobil", "strasse", "plz", "ort", "land",
  "gewuenschte_beitragsart_id",
] as const;

/** Schlüssel je neuer Person in antrag_aus_konto (v_erlaubt): ohne die beiden Wahrheitswerte. */
export const ANTRAG_KONTO_PERSON_FELDER = [
  "vorname", "nachname", "titel", "geschlecht", "anrede", "geburtsdatum", "email",
  "telefon", "mobil", "strasse", "plz", "ort", "land", "gewuenschte_beitragsart_id",
] as const;

export type AntragPersonFeld = (typeof ANTRAG_PERSON_FELDER)[number];
type AntragTextFeld = Exclude<AntragPersonFeld, "ist_antragsteller" | "wird_mitglied">;

/** Eine Person in p_daten. Leere Texte fehlen. */
export type AntragPerson = { [F in AntragTextFeld]?: string } & {
  ist_antragsteller: boolean;
  wird_mitglied: boolean;
};

/** p_daten für antrag_beginnen. */
export interface AntragEingabe {
  nachricht?: string;
  personen: AntragPerson[];
}

/** Eine neue Person in antrag_aus_konto. */
export type AntragKontoPerson = { [F in AntragTextFeld]?: string };

/** p_daten für antrag_aus_konto. */
export interface AntragAusKontoEingabe {
  nachricht?: string;
  /** Die handelnde Person wird selbst Mitglied. */
  ich: boolean;
  personen: (AntragKontoPerson | { person_id: string })[];
}

/** Eine Person, wie das Formular sie hält: Texte dürfen leer sein. */
export type AntragFormularPerson = { [F in AntragTextFeld]?: string | null } & {
  ist_antragsteller?: boolean;
  wird_mitglied?: boolean;
};

/** Die Sätze der Vorprüfung, wortgleich mit der Migration (der Test prüft das). */
export const ANTRAG_TEXT = {
  keinePerson: "Bitte mindestens eine Person angeben.",
  genauEinAntragsteller: "Genau eine Person stellt den Antrag.",
  name: "Bitte Vor- und Nachnamen angeben.",
  geburtsdatum: "Bitte das Geburtsdatum angeben.",
  keinMitglied: "Mindestens eine Person muss Mitglied werden.",
} as const;

export type AntragEingabeErgebnis<T> = { ok: true; daten: T } | { ok: false; meldung: string };

const TEXT_FELDER = ANTRAG_PERSON_FELDER.filter(
  (f): f is AntragTextFeld => f !== "ist_antragsteller" && f !== "wird_mitglied",
);

function bereinigt(wert: string | null | undefined, feld: AntragTextFeld): string | undefined {
  const t = (wert ?? "").trim();
  if (t === "") return undefined;
  return feld === "email" ? t.toLowerCase() : t;
}

function textfelder(p: AntragFormularPerson, felder: readonly AntragTextFeld[]): AntragKontoPerson {
  const aus: AntragKontoPerson = {};
  for (const f of felder) {
    const w = bereinigt(p[f], f);
    if (w !== undefined) aus[f] = w;
  }
  return aus;
}

/** Name vor einer Meldung, wie private.antragsperson_praefix: nur, wenn es mehrere Personen gibt. */
function praefix(p: AntragKontoPerson, nr: number, mehrere: boolean): string {
  if (!mehrere) return "";
  const name = `${p.vorname ?? ""} ${p.nachname ?? ""}`.trim();
  return `${name || `Person ${nr}`}: `;
}

function namenUndGeburt(personen: AntragKontoPerson[], mehrere: boolean): string | null {
  for (const [i, p] of personen.entries()) {
    if (!p.vorname || !p.nachname) return praefix(p, i + 1, mehrere) + ANTRAG_TEXT.name;
    if (!p.geburtsdatum) return praefix(p, i + 1, mehrere) + ANTRAG_TEXT.geburtsdatum;
  }
  return null;
}

function nachricht(wert: string | null | undefined): { nachricht?: string } {
  const t = (wert ?? "").trim();
  return t ? { nachricht: t } : {};
}

/**
 * Baut p_daten für antrag_beginnen aus dem Formular. Leere Texte fallen weg,
 * die E-Mail-Adresse wird klein, unbekannte Felder fallen weg. Vorgeprüft:
 * mindestens eine Person, genau ein Antragsteller, Vor- und Nachname,
 * Geburtsdatum. `wird_mitglied` ist ohne Angabe wahr, wie in der Datenbank.
 */
export function antragEingabe(formular: {
  nachricht?: string | null;
  personen: readonly AntragFormularPerson[];
}): AntragEingabeErgebnis<AntragEingabe> {
  const roh = formular.personen ?? [];
  if (roh.length === 0) return { ok: false, meldung: ANTRAG_TEXT.keinePerson };
  if (roh.filter((p) => p.ist_antragsteller === true).length !== 1) {
    return { ok: false, meldung: ANTRAG_TEXT.genauEinAntragsteller };
  }

  const personen: AntragPerson[] = roh.map((p) => ({
    ...textfelder(p, TEXT_FELDER),
    ist_antragsteller: p.ist_antragsteller === true,
    wird_mitglied: p.wird_mitglied !== false,
  }));

  const fehler = namenUndGeburt(personen, personen.length > 1);
  if (fehler) return { ok: false, meldung: fehler };

  return { ok: true, daten: { ...nachricht(formular.nachricht), personen } };
}

/**
 * Baut p_daten für antrag_aus_konto. `kinder` sind vertretene Personen
 * (Kennungen aus ich().personen), `neue` minderjährige Personen ohne Konto.
 * Vorgeprüft: mindestens eine Person wird Mitglied, Vor- und Nachname und
 * Geburtsdatum der neuen Personen.
 */
export function antragAusKontoEingabe(formular: {
  nachricht?: string | null;
  ich: boolean;
  kinder?: readonly string[];
  neue?: readonly AntragFormularPerson[];
}): AntragEingabeErgebnis<AntragAusKontoEingabe> {
  // Doppelte Kinder bleiben stehen: Die Datenbank weist sie mit Namen ab.
  const kinder = [...(formular.kinder ?? [])];
  const neue = (formular.neue ?? []).map((p) => textfelder(p, ANTRAG_KONTO_PERSON_FELDER));
  if (!formular.ich && kinder.length + neue.length === 0) {
    return { ok: false, meldung: ANTRAG_TEXT.keinMitglied };
  }

  // Die Datenbank zählt die Personen der Liste ab 1 und setzt den Namen
  // immer davor (mehrere = true): Kinder zuerst, dann die neuen.
  for (const [i, p] of neue.entries()) {
    const nr = kinder.length + i + 1;
    if (!p.vorname || !p.nachname) return { ok: false, meldung: praefix(p, nr, true) + ANTRAG_TEXT.name };
    if (!p.geburtsdatum) return { ok: false, meldung: praefix(p, nr, true) + ANTRAG_TEXT.geburtsdatum };
  }

  return {
    ok: true,
    daten: {
      ...nachricht(formular.nachricht),
      ich: formular.ich,
      personen: [...kinder.map((person_id) => ({ person_id })), ...neue],
    },
  };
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
  ist_antragsteller: boolean;
  wird_mitglied: boolean;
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
  personen: AntragAktePerson[];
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
    ist_antragsteller: wahr(o.ist_antragsteller),
    // Ohne Angabe wird die Person Mitglied, wie in der Tabelle.
    wird_mitglied: o.wird_mitglied !== false,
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
    personen: objektListe(o.personen, antragAktePersonLesen),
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
  zugang_pausiert_am: string | null;
  geloescht_am: string | null;
  herkunft: Enums<"herkunft"> | string;
  angelegt_am: string;
  geaendert_am: string;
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
  pfand_erledigt_am: string | null;
  zahler_id: string | null;
  beitragsgemeinschaft_id: string | null;
  notizen: string | null;
}

export interface AkteRolle {
  rolle: Enums<"rolle"> | string;
  erteilt_am: string | null;
  erteilt_von: string | null;
}

export interface AkteVertretung {
  id: string;
  vertreter_id: string;
  vertreter_name: string;
  vertretene_id: string;
  vertretene_name: string;
  art: Enums<"vertretungsart"> | string;
  gueltig_bis: string | null;
  beendet_am: string | null;
  gueltig: boolean;
}

export interface PersonAkte {
  person: AktePerson;
  minderjaehrig: boolean;
  mitglied: boolean;
  mitgliedschaften: AkteMitgliedschaft[];
  rollen: AkteRolle[];
  vertretungen: AkteVertretung[];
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
    zugang_pausiert_am: textOderNull(o.zugang_pausiert_am),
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
    pfand_erledigt_am: textOderNull(o.pfand_erledigt_am),
    zahler_id: textOderNull(o.zahler_id),
    beitragsgemeinschaft_id: textOderNull(o.beitragsgemeinschaft_id),
    notizen: textOderNull(o.notizen),
  };
}

function akteRolleLesen(o: Objekt): AkteRolle {
  return { rolle: text(o.rolle), erteilt_am: textOderNull(o.erteilt_am), erteilt_von: textOderNull(o.erteilt_von) };
}

function akteVertretungLesen(o: Objekt): AkteVertretung {
  return {
    id: text(o.id),
    vertreter_id: text(o.vertreter_id),
    vertreter_name: text(o.vertreter_name),
    vertretene_id: text(o.vertretene_id),
    vertretene_name: text(o.vertretene_name),
    art: text(o.art),
    gueltig_bis: textOderNull(o.gueltig_bis),
    beendet_am: textOderNull(o.beendet_am),
    gueltig: wahr(o.gueltig),
  };
}

const LEERE_PERSON = aktePersonLesen({});

/** Antwort von person_akte(p_person_id). Wirft nie. */
export function personAkteLesen(json: unknown): PersonAkte {
  const o = objekt(json);
  return {
    person: objektOderNull(o.person, aktePersonLesen) ?? LEERE_PERSON,
    minderjaehrig: wahr(o.minderjaehrig),
    mitglied: wahr(o.mitglied),
    mitgliedschaften: objektListe(o.mitgliedschaften, akteMitgliedschaftLesen),
    rollen: objektListe(o.rollen, akteRolleLesen),
    vertretungen: objektListe(o.vertretungen, akteVertretungLesen),
  };
}

// ---------------------------------------------------------------------------
// Nach der Annahme
// ---------------------------------------------------------------------------

/**
 * Aus den Zeilen von antragsperson_annehmen die Personen, die jetzt einen
 * Zugang brauchen (Spalte `einladen`), ohne Doppelte, in der Reihenfolge der
 * Zeilen. Das gibt der Client danach an member-login (`einladen`).
 */
export function einladenNachAnnahme(zeilen: unknown): string[] {
  if (!Array.isArray(zeilen)) return [];
  const ids = new Set<string>();
  for (const z of zeilen) {
    const liste = objekt(z).einladen;
    if (!Array.isArray(liste)) continue;
    for (const id of liste) if (typeof id === "string" && id !== "") ids.add(id);
  }
  return [...ids];
}
