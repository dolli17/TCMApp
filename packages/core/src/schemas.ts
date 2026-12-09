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

export const memberProfileSchema = z.object({
  firstName: z.string().trim().min(1, "Vorname fehlt.").max(100),
  lastName: z.string().trim().min(1, "Nachname fehlt.").max(100),
  title: z.string().trim().max(50).optional().or(z.literal("")),
  phone: z.string().trim().max(50).optional().or(z.literal("")),
  mobile: z.string().trim().max(50).optional().or(z.literal("")),
  street: z.string().trim().max(200).optional().or(z.literal("")),
  postcode: z
    .string()
    .trim()
    .regex(/^\d{5}$/, "Postleitzahl muss fünfstellig sein.")
    .optional()
    .or(z.literal("")),
  city: z.string().trim().max(100).optional().or(z.literal("")),
});

export type MemberProfileInput = z.infer<typeof memberProfileSchema>;
