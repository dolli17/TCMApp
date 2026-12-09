/**
 * Golden Files, Bereich konto: Konto (merkmaltexte.test.ts). Paket 3.
 */

import { type GoldenEingabe } from "../hilfen";

const FOTO =
  "Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? " +
  "Bei Minderjährigen erteilen die Erziehungsberechtigten die Einwilligung.";
const BUCHUNGSMAIL =
  "Ob Änderungen an deinen Platzbuchungen zusätzlich per E-Mail kommen. In der App siehst du sie in jedem Fall.";

const merkmalBeschreibungFaelle: GoldenEingabe[] = [
  { name: "duzt das Mitglied im Konto", input: { code: "foto", beschreibung: FOTO, sicht: "mitglied" } },
  { name: "neutraler Text in der Verwaltung", input: { code: "foto", beschreibung: FOTO, sicht: "verwaltung" } },
  {
    name: "Verwaltung spricht nicht von deinen Buchungen",
    input: { code: "booking_mail", beschreibung: BUCHUNGSMAIL, sicht: "verwaltung" },
  },
  {
    name: "Mitglied behaelt den Buchungsmail-Text",
    input: { code: "booking_mail", beschreibung: BUCHUNGSMAIL, sicht: "mitglied" },
  },
  {
    name: "alter Text ohne Umlaute",
    input: {
      code: "booking_mail",
      beschreibung:
        "Ob Aenderungen an deinen Platzbuchungen zusaetzlich per E-Mail kommen. In der App siehst du sie in jedem Fall.",
      sicht: "verwaltung",
    },
  },
  { name: "vom Vorstand geaendert", input: { code: "foto", beschreibung: "Eigener Text.", sicht: "mitglied" } },
  {
    name: "unbekanntes Merkmal",
    input: { code: "ehrung", beschreibung: "Vom Verein verliehen.", sicht: "mitglied" },
  },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  merkmalBeschreibung: merkmalBeschreibungFaelle,
};
