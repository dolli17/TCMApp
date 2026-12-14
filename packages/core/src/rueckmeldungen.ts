/**
 * Ideen & Fehler (TCM-99): Grenzen und Formular fuer das Web.
 *
 * Die Regeln stehen in der Datenbank (20270101003200_rueckmeldungen.sql,
 * rueckmeldung_anlegen, ideen, idee_stimme_setzen). Hier steht nur, was das
 * Formular vorab prueft, damit eine Meldung an der richtigen Stelle steht.
 * Die Apps bauen nichts davon nach: Sie zeigen die Saetze der Datenbank.
 */

import { z } from "zod";
import { Constants, type Database } from "./database.types";

export type Rueckmeldungsart = Database["public"]["Enums"]["rueckmeldungsart"];

/** idee, fehler */
export const RUECKMELDUNGSARTEN: readonly Rueckmeldungsart[] = Constants.public.Enums.rueckmeldungsart;

/** Bezeichnung der Art in der Oberflaeche (docs/begriffe.md). */
export const RUECKMELDUNGSART_TEXT: Record<Rueckmeldungsart, string> = {
  idee: "Idee",
  fehler: "Fehler",
};

/**
 * Grenzen aus den Constraints und aus rueckmeldung_anlegen. Der Test liest
 * sie aus der Migration.
 */
export const RUECKMELDUNG_GRENZEN = {
  titelMin: 3,
  titelMax: 120,
  beschreibungMax: 2000,
  versionMax: 30,
  /** Hoechstens so viele Meldungen je Person in 24 Stunden. */
  jeTag: 5,
} as const;

/** Woher eine Meldung kommt (Spalte plattform). */
export const RUECKMELDUNG_PLATTFORMEN = ["web", "ios", "android"] as const;
export type RueckmeldungPlattform = (typeof RUECKMELDUNG_PLATTFORMEN)[number];

/** Sortierung der Liste ideen(p_sortierung). */
export const IDEEN_SORTIERUNGEN = ["beliebt", "neu"] as const;
export type IdeenSortierung = (typeof IDEEN_SORTIERUNGEN)[number];

/**
 * Das Formular „Idee vorschlagen“ bzw. „Fehler melden“. Die Saetze sind
 * dieselben wie in rueckmeldung_anlegen. Eine leere Beschreibung wird null.
 */
export const rueckmeldungSchema = z.object({
  art: z.enum(Constants.public.Enums.rueckmeldungsart, {
    errorMap: () => ({ message: "Bitte wähle, ob es eine Idee oder ein Fehler ist." }),
  }),
  titel: z
    .string()
    .trim()
    .min(RUECKMELDUNG_GRENZEN.titelMin, `Der Titel braucht mindestens ${RUECKMELDUNG_GRENZEN.titelMin} Zeichen.`)
    .max(RUECKMELDUNG_GRENZEN.titelMax, `Der Titel darf höchstens ${RUECKMELDUNG_GRENZEN.titelMax} Zeichen lang sein.`),
  beschreibung: z
    .string()
    .trim()
    .max(
      RUECKMELDUNG_GRENZEN.beschreibungMax,
      `Die Beschreibung darf höchstens ${RUECKMELDUNG_GRENZEN.beschreibungMax} Zeichen lang sein.`,
    )
    .nullish()
    .transform((t) => (t ? t : null)),
});

export type RueckmeldungEingabe = z.infer<typeof rueckmeldungSchema>;
