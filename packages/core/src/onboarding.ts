/**
 * Onboarding nach dem ersten Login: Antwort von mein_onboarding() (jsonb)
 *
 * Die Datenbank liefert die Schritte, ihre Pflicht und ihren Stand
 * (private.onboarding_schritte), dazu, was an Stammdaten und Rechtstexten
 * fehlt. Der Kern rechnet nichts davon nach (Teil 9, Regel 4); hier stehen nur
 * die Titel je Schritt und die Bezeichnungen fuer das Formular. Den Text des
 * Mandats liefert mandat_vorschau() (Leser mandatVorschauLesen, abrechnung.ts),
 * mein_onboarding() bettet ihn ein.
 */

import { mandatVorschauLesen, type MandatVorschau } from "./abrechnung";
import { translateDbError, type PostgresLikeError } from "./errors";
import { objekt, objektListe, objektOderNull, text, textListe, textOderNull, wahr, type Objekt } from "./geld-leser";
import type { ProfilFeld } from "./schemas";

/** Die Schluessel, die private.onboarding_schritte liefert, in ihrer Reihenfolge. */
export const ONBOARDING_SCHRITTE = [
  "passwort", "stammdaten", "rechtliches", "notfallkontakt", "mandat", "einwilligungen", "tennis", "einstellungen",
] as const;

export type OnboardingSchrittKey = (typeof ONBOARDING_SCHRITTE)[number];

/** Ein Schritt, wie die Datenbank ihn liefert. Unbekannte Schluessel bleiben als Text. */
export interface OnboardingSchrittStand {
  schluessel: OnboardingSchrittKey | string;
  pflicht: boolean;
  erledigt: boolean;
}

/** Eine Person, fuer die die angemeldete Person handeln darf: sie selbst, dann die Vertretenen. */
export interface OnboardingPerson {
  id: string;
  vorname: string;
  nachname: string;
  onboarding_offen: boolean;
}

export interface MeinOnboarding {
  person_id: string;
  abgeschlossen_am: string | null;
  minderjaehrig: boolean;
  schritte: OnboardingSchrittStand[];
  /** Woerter aus private.fehlende_stammdaten: "Geburtsdatum", "Telefon" … */
  fehlende_stammdaten: string[];
  /** Codes der Rechtstexte, denen noch zugestimmt werden muss. */
  offene_rechtstexte: string[];
  /** Was der Schritt mandat zeigt; null, wenn es fehlt. */
  mandat_vorschau: MandatVorschau | null;
  /** Gewaehlte Mail-Vorliebe; null heisst: noch nicht gewaehlt, es gilt "wichtige". */
  mailbenachrichtigung: string | null;
  push_geraet: boolean;
  personen: OnboardingPerson[];
}

function schrittLesen(o: Objekt): OnboardingSchrittStand {
  return { schluessel: text(o.schluessel), pflicht: wahr(o.pflicht), erledigt: wahr(o.erledigt) };
}

function personLesen(o: Objekt): OnboardingPerson {
  return {
    id: text(o.id),
    vorname: text(o.vorname),
    nachname: text(o.nachname),
    onboarding_offen: wahr(o.onboarding_offen),
  };
}

/** Antwort von mein_onboarding(). Wirft nie. */
export function meinOnboardingLesen(json: unknown): MeinOnboarding {
  const o = objekt(json);
  return {
    person_id: text(o.person_id),
    abgeschlossen_am: textOderNull(o.abgeschlossen_am),
    minderjaehrig: wahr(o.minderjaehrig),
    schritte: objektListe(o.schritte, schrittLesen),
    fehlende_stammdaten: textListe(o.fehlende_stammdaten),
    offene_rechtstexte: textListe(o.offene_rechtstexte),
    mandat_vorschau: objektOderNull(o.mandat_vorschau, mandatVorschauLesen),
    mailbenachrichtigung: textOderNull(o.mailbenachrichtigung),
    push_geraet: wahr(o.push_geraet),
    personen: objektListe(o.personen, personLesen),
  };
}

/** Titel je Schritt. */
export const ONBOARDING_SCHRITT_TITEL: Record<OnboardingSchrittKey, string> = {
  passwort: "Passwort",
  stammdaten: "Deine Daten",
  rechtliches: "Vereinsregeln und Datenschutz",
  notfallkontakt: "Notfallkontakt",
  mandat: "SEPA-Lastschriftmandat",
  einwilligungen: "Einwilligungen",
  tennis: "Tennis",
  einstellungen: "Benachrichtigungen",
};

export interface OnboardingSchritt extends OnboardingSchrittStand {
  titel: string;
}

/**
 * Die Schritte der Datenbank in ihrer Reihenfolge, mit Titel. Ein
 * unbekannter Schluessel behaelt seinen Namen als Titel und bleibt in der
 * Liste.
 */
export function onboardingSchritte(onboarding: Pick<MeinOnboarding, "schritte">): OnboardingSchritt[] {
  return onboarding.schritte.map((s) => ({
    ...s,
    titel: ONBOARDING_SCHRITT_TITEL[s.schluessel as OnboardingSchrittKey] ?? s.schluessel,
  }));
}

/** Der erste Schritt mit Pflicht, der nicht erledigt ist, oder null. */
export function naechsterPflichtschritt(onboarding: Pick<MeinOnboarding, "schritte">): OnboardingSchritt | null {
  return onboardingSchritte(onboarding).find((s) => s.pflicht && !s.erledigt) ?? null;
}

/**
 * Die Funktionen aus der Einstellung minderjaehrige.erlaubt, die ein Kind
 * braucht, um sein Onboarding selbst zu erledigen (private.darf_selbst):
 * daten_aendern fuer Stammdaten, Notfallkontakt und Abschliessen
 * (onboarding_stammdaten_speichern, person_aendern, onboarding_abschliessen),
 * einwilligungen fuer die Rechtstexte (rechtstexte_zustimmen).
 */
export const MINDERJAEHRIGE_ONBOARDING_FUNKTIONEN = { daten: "daten_aendern", rechtstexte: "einwilligungen" } as const;

/**
 * Der Wert der Einstellung minderjaehrige.erlaubt (jsonb-Liste von
 * Schluesseln). Nicht lesbar, keine Liste oder kaputt: leer. Wirft nie.
 *
 * Lesen: Tabelle einstellungen, Zeile minderjaehrige.erlaubt, Spalte wert.
 * Die RLS zeigt sie nur Mitgliedern; ein Kind ohne laufende Mitgliedschaft
 * bekommt keine Zeile, dann gilt die leere Liste.
 */
export function minderjaehrigeErlaubtLesen(wert: unknown): string[] {
  return textListe(wert);
}

/**
 * Wartet die angemeldete Person im Onboarding auf ihr Elternteil (TCM-111)?
 *
 * Ja, wenn sie ihr eigenes Onboarding sieht (person_id ist die eigene
 * Person, nicht ein vertretenes Kind), minderjaehrig ist, das Onboarding
 * nicht abgeschlossen ist und die Datenbank sie es nicht selbst erledigen
 * laesst: minderjaehrige.erlaubt enthaelt daten_aendern nicht, oder es sind
 * Rechtstexte offen und einwilligungen fehlt. Dann zeigt die Oberflaeche
 * statt der Schritte den Hinweis ONBOARDING_ELTERNTEIL_TITEL mit
 * „Noch einmal pruefen“ und „Abmelden“.
 *
 * `erlaubt` ist minderjaehrigeErlaubtLesen(...); nicht lesbar heisst leer,
 * also wartet das Kind (so wie die Datenbank ohne Eintrag entscheidet).
 */
export function wartetAufElternteil(
  onboarding: Pick<MeinOnboarding, "person_id" | "minderjaehrig" | "abgeschlossen_am" | "offene_rechtstexte">,
  angemeldetePersonId: string,
  erlaubt: readonly string[],
): boolean {
  if (onboarding.person_id !== angemeldetePersonId) return false;
  if (!onboarding.minderjaehrig || onboarding.abgeschlossen_am) return false;
  if (!erlaubt.includes(MINDERJAEHRIGE_ONBOARDING_FUNKTIONEN.daten)) return true;
  return onboarding.offene_rechtstexte.length > 0 && !erlaubt.includes(MINDERJAEHRIGE_ONBOARDING_FUNKTIONEN.rechtstexte);
}

/** Titel des Hinweises, wenn ein Kind auf sein Elternteil wartet (docs/begriffe.md). */
export const ONBOARDING_ELTERNTEIL_TITEL = "Dein Elternteil richtet dein Konto ein";

/** Satz unter dem Titel. */
export const ONBOARDING_ELTERNTEIL_TEXT =
  "Deine Daten und die Zustimmung zu den Vereinsregeln gibt dein Elternteil in seinem Konto unter Familie an. Sobald das erledigt ist, kannst du loslegen.";

/** Knopf, der den Stand neu laedt. */
export const ONBOARDING_ELTERNTEIL_PRUEFEN = "Noch einmal prüfen";

/** Rueckmeldung, wenn das Elternteil noch nicht fertig ist. */
export const ONBOARDING_ELTERNTEIL_NOCH_OFFEN = "Dein Konto ist noch nicht eingerichtet.";

/** Ein fehlendes Stammdatum fuers Formular: Bezeichnung und die Felder, die es fuellen. */
export interface FehlendesStammdatum {
  /** Das Wort der Datenbank. */
  wort: string;
  bezeichnung: string;
  /** Felder von memberProfileSchema; bei Telefon reicht eins der beiden. */
  felder: ProfilFeld[];
}

/** Je Wort aus private.fehlende_stammdaten. Der Test liest die Woerter aus der Migration. */
export const FEHLENDE_STAMMDATEN: Record<string, Omit<FehlendesStammdatum, "wort">> = {
  Geburtsdatum: { bezeichnung: "Geburtsdatum", felder: ["geburtsdatum"] },
  Geschlecht: { bezeichnung: "Geschlecht", felder: ["geschlecht"] },
  "Straße": { bezeichnung: "Straße und Hausnummer", felder: ["strasse"] },
  PLZ: { bezeichnung: "Postleitzahl", felder: ["plz"] },
  Ort: { bezeichnung: "Ort", felder: ["ort"] },
  Telefon: { bezeichnung: "Telefon oder Mobilnummer", felder: ["telefon", "mobil"] },
};

/** Was an Stammdaten fehlt, mit Bezeichnung. Ein unbekanntes Wort bleibt, ohne Feld. */
export function fehlendeStammdaten(onboarding: Pick<MeinOnboarding, "fehlende_stammdaten">): FehlendesStammdatum[] {
  return onboarding.fehlende_stammdaten.map((wort) => {
    const bekannt = FEHLENDE_STAMMDATEN[wort];
    return bekannt ? { wort, ...bekannt } : { wort, bezeichnung: wort, felder: [] };
  });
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
 * Fuer Formulare, die vor dem Speichern wissen muessen, ob jemand
 * minderjaehrig ist (Antrag, Person anlegen). Sonst liefert die Datenbank den
 * Wert (mein_profil, mein_onboarding, ich).
 *
 * Minderjährig bis zum Tag vor dem 18. Geburtstag. Genauso rechnet
 * private.ist_minderjaehrig ((geburtsdatum + interval '18 years')::date >
 * heute): Wer am 29. Februar geboren ist, wird in Nicht-Schaltjahren am
 * 28. Februar volljährig, weil Postgres auf das Monatsende kürzt. Ohne
 * Geburtsdatum: nicht minderjährig.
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
  // Der 18. Geburtstag, gekuerzt auf das Monatsende wie in Postgres.
  const letzterTag = new Date(Date.UTC(jahr, g.m, 0)).getUTCDate();
  const tag = Math.min(g.t, letzterTag);
  return h.m < g.m || (h.m === g.m && h.t < tag);
}

/**
 * Der Satz, wenn sich kein Mandat erteilen laesst, weil die Lastschrift des
 * Vereins nicht eingerichtet ist (mandat_vorschau.moeglich = false, kein
 * Mandatstext). Gilt in allen Faellen, wie in den Apps (Teil 22, N-d;
 * docs/begriffe.md).
 */
export const LASTSCHRIFT_NICHT_EINGERICHTET_TEXT =
  "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.";

/**
 * Der Fehlertext von mandat_erteilen fuer Mitglieder (Teil 23, Z-h). Fehlen
 * die Glaeubigerdaten des Vereins, meldet die Datenbank das mit einem Satz
 * fuer die Verwaltung; Mitglieder sehen stattdessen
 * LASTSCHRIFT_NICHT_EINGERICHTET_TEXT. Alles andere wie translateDbError.
 */
export function mandatErteilenFehlerText(error: PostgresLikeError | null | undefined): string {
  if (error?.message?.includes("Gläubigerdaten")) return LASTSCHRIFT_NICHT_EINGERICHTET_TEXT;
  return translateDbError(error);
}

