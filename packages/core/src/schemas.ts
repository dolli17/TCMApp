/**
 * Eingabepruefung mit Zod
 *
 * Diese Schemas pruefen Formulare, bevor etwas an die Datenbank geht. Sie
 * ersetzen keine der serverseitigen Regeln - sie sorgen nur dafuer, dass
 * offensichtlich Falsches gar nicht erst abgeschickt wird und der Benutzer
 * eine Meldung an der richtigen Stelle im Formular sieht.
 *
 * Die Meldungstexte stehen mit Umlauten hier, weil sie unveraendert im
 * Formular landen. Fuer Kommentare und SQL bleibt es bei der ASCII-Schreibung
 * wie im uebrigen Repo.
 */

import { z } from "zod";
import { Constants } from "./database.types";
import { isValidIban } from "./iban";

export const uuidSchema = z.string().uuid("Ungültige Kennung.");

export const emailSchema = z
  .string()
  .trim()
  .min(1, "E-Mail-Adresse fehlt.")
  .email("Das ist keine gültige E-Mail-Adresse.");

export const ibanSchema = z
  .string()
  .trim()
  .refine(isValidIban, "Diese IBAN ist nicht gültig – bitte Ziffern prüfen.");

/** Betrag als Text, wie er aus einem Eingabefeld kommt. */
export const amountSchema = z
  .string()
  .trim()
  .regex(/^\d+([.,]\d{1,2})?$/, "Betrag im Format 19,00 angeben.");

/**
 * Die Felder, die das Mitglied ueber person_aendern(p_aenderung) aendert, in
 * der Reihenfolge von private.person_eingabe. lk und nuliga_id prueft
 * tennisEingabePruefen (tennisAngaben.ts), die E-Mail aendert das Mitglied
 * nicht ueber dieses Schema.
 */
export const PROFIL_FELDER = [
  "vorname", "nachname", "titel", "geschlecht", "anrede", "geburtsdatum",
  "telefon", "mobil", "strasse", "plz", "ort", "land", "staatsangehoerigkeit",
  "notfall_name", "notfall_telefon", "notfall_beziehung",
] as const;

export type ProfilFeld = (typeof PROFIL_FELDER)[number];

/**
 * Hoechstlaengen aus den Constraints personen_*_laenge
 * (20270101000200_personen.sql). Der Test liest sie aus der Migration.
 */
export const PROFIL_GRENZEN = {
  vorname: 100,
  nachname: 100,
  titel: 100,
  telefon: 50,
  mobil: 50,
  strasse: 200,
  plz: 20,
  ort: 200,
  land: 100,
  notfall_name: 100,
  notfall_telefon: 50,
  notfall_beziehung: 100,
} as const satisfies Partial<Record<ProfilFeld, number>>;

/** Satz der Datenbank (private.person_eingabe), wenn nur eins der beiden Notfallfelder gesetzt ist. */
export const NOTFALL_PAAR_TEXT = "Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins.";

const leer = z.literal("");

function freiText(max: number) {
  return z.string().trim().max(max, `Höchstens ${max} Zeichen.`).optional().or(leer).nullable();
}

/** Ein Wert eines Enums oder leer. */
function auswahl<T extends string>(werte: readonly T[], meldung: string) {
  return z.string().refine((v): v is T | "" => v === "" || (werte as readonly string[]).includes(v), meldung)
    .optional().nullable();
}

function heuteBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}

function istDatum(wert: string): boolean {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(wert);
  if (!m) return false;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return d.getUTCFullYear() === Number(m[1]) && d.getUTCMonth() === Number(m[2]) - 1 && d.getUTCDate() === Number(m[3]);
}

/**
 * Die Eingabe fuer person_aendern(p_aenderung). Grenzen und Saetze wie in der
 * Datenbank (personen_*_laenge, private.person_fehler, private.person_eingabe);
 * Geschlecht und Anrede aus den Enums. Leer heisst: kein Wert.
 *
 * Notfallkontakt: Name und Telefon beide oder keins. Der Fehler haengt am
 * Feld, das fehlt.
 */
export const memberProfileSchema = z
  .object({
    vorname: z.string().trim().min(1, "Der Vorname fehlt oder ist zu lang.")
      .max(PROFIL_GRENZEN.vorname, "Der Vorname fehlt oder ist zu lang."),
    nachname: z.string().trim().min(1, "Der Nachname fehlt oder ist zu lang.")
      .max(PROFIL_GRENZEN.nachname, "Der Nachname fehlt oder ist zu lang."),
    titel: freiText(PROFIL_GRENZEN.titel),
    geschlecht: auswahl(Constants.public.Enums.geschlecht, "Bitte ein Geschlecht wählen."),
    anrede: auswahl(Constants.public.Enums.anrede, "Bitte eine Anrede wählen."),
    geburtsdatum: z.string().trim()
      .refine((d) => d === "" || istDatum(d), "Bitte ein Datum angeben.")
      .refine((d) => d === "" || !istDatum(d) || d <= heuteBerlin(), "Das Geburtsdatum liegt in der Zukunft.")
      .optional().nullable(),
    telefon: freiText(PROFIL_GRENZEN.telefon),
    mobil: freiText(PROFIL_GRENZEN.mobil),
    strasse: freiText(PROFIL_GRENZEN.strasse),
    plz: freiText(PROFIL_GRENZEN.plz),
    ort: freiText(PROFIL_GRENZEN.ort),
    land: freiText(PROFIL_GRENZEN.land),
    staatsangehoerigkeit: z.string().trim()
      .refine((s) => s === "" || /^[A-Za-z]{2}$/.test(s), "Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.")
      .optional().nullable(),
    notfall_name: freiText(PROFIL_GRENZEN.notfall_name),
    notfall_telefon: freiText(PROFIL_GRENZEN.notfall_telefon),
    notfall_beziehung: freiText(PROFIL_GRENZEN.notfall_beziehung),
  })
  .superRefine((p, ctx) => {
    const name = !!p.notfall_name;
    const telefon = !!p.notfall_telefon;
    if (name !== telefon) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: NOTFALL_PAAR_TEXT,
        path: [name ? "notfall_telefon" : "notfall_name"],
      });
    }
  });

export type MemberProfileInput = z.infer<typeof memberProfileSchema>;

/** Was person_aendern bekommt: nur geaenderte Felder, leer als null. */
export type ProfilAenderung = Partial<Record<ProfilFeld, string | null>>;

function wert(feld: ProfilFeld, roh: unknown): string | null {
  if (typeof roh !== "string") return null;
  const t = roh.trim();
  if (t === "") return null;
  return feld === "staatsangehoerigkeit" ? t.toUpperCase() : t;
}

/**
 * Das Objekt fuer person_aendern(p_aenderung): nur die Felder, die sich
 * gegenueber bisher (etwa mein_profil()) geaendert haben; leer wird null.
 * Aendert sich eines der beiden Notfallfelder, gehen immer beide mit, weil
 * die Datenbank das Paar in der Eingabe prueft (Teil 8, Nachbesserung).
 * Ein Feld, das in der Eingabe fehlt (undefined), bleibt unberuehrt.
 */
export function profilAenderung(
  eingabe: Partial<Record<ProfilFeld, string | null | undefined>>,
  bisher: Partial<Record<ProfilFeld, string | null | undefined>>,
): ProfilAenderung {
  const aenderung: ProfilAenderung = {};
  for (const feld of PROFIL_FELDER) {
    if (eingabe[feld] === undefined) continue;
    const neu = wert(feld, eingabe[feld]);
    if (neu !== wert(feld, bisher[feld])) aenderung[feld] = neu;
  }
  if ("notfall_name" in aenderung || "notfall_telefon" in aenderung) {
    for (const feld of ["notfall_name", "notfall_telefon"] as const) {
      if (!(feld in aenderung)) aenderung[feld] = wert(feld, eingabe[feld] ?? bisher[feld]);
    }
  }
  return aenderung;
}
