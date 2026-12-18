/**
 * Golden Files, Bereich versand: Benachrichtigungen und Push
 * (benachrichtigungen.test.ts, pushvorlage.test.ts). Paket 3b.
 */

import { type GoldenEingabe } from "../hilfen";

const notificationSymbolFaelle: GoldenEingabe[] = [
  { name: "buchung", input: { n: { art: "buchung_eingetragen", gruppe: "buchung" } } },
  { name: "veranstaltung", input: { n: { art: "veranstaltung_neu", gruppe: "veranstaltung" } } },
  { name: "geld", input: { n: { art: "lastschrift_angekuendigt", gruppe: "geld" } } },
  { name: "mitgliedschaft", input: { n: { art: "antrag_angenommen", gruppe: "mitgliedschaft" } } },
  { name: "verwaltung", input: { n: { art: "antrag_neu", gruppe: "verwaltung" } } },
  { name: "buchung storniert", input: { n: { art: "buchung_storniert", gruppe: "buchung" } } },
  { name: "buchung verdraengt", input: { n: { art: "buchung_verdraengt", gruppe: "buchung" } } },
  { name: "aus buchung ausgetragen", input: { n: { art: "buchung_ausgetragen", gruppe: "buchung" } } },
  { name: "veranstaltung abgesagt", input: { n: { art: "veranstaltung_abgesagt", gruppe: "veranstaltung" } } },
  { name: "unbekannte Gruppe", input: { n: { art: "etwas_neues", gruppe: "mannschaft" } } },
];

const notificationZielFaelle: GoldenEingabe[] = [
  { name: "mit Veranstaltung", input: { n: { veranstaltung_id: "e1" } } },
  { name: "ohne Veranstaltung", input: { n: { veranstaltung_id: null } } },
];

const eintrag = (art: string, gruppe: string, titel: string, felder: Record<string, unknown> = {}) => ({
  art, gruppe, titel, text: `Text zu ${titel}`, ...felder,
});

const pushMeldungFaelle: GoldenEingabe[] = [
  {
    name: "ein Eintrag zur Veranstaltung",
    input: { items: [eintrag("veranstaltung_nachgerueckt", "veranstaltung", "Du bist nachgerückt", { veranstaltung_id: "e1" })] },
  },
  {
    name: "ein Eintrag mit betrifft_name",
    input: { items: [eintrag("buchung_storniert", "buchung", "Deine Buchung wurde storniert", { betrifft_name: "Kai" })] },
  },
  {
    name: "mehrere Buchungen",
    input: { items: [eintrag("buchung_eingetragen", "buchung", "A"), eintrag("mitspieler_dazu", "buchung", "B")] },
  },
  {
    name: "mehrere zur selben Veranstaltung",
    input: {
      items: [
        eintrag("veranstaltung_geaendert", "veranstaltung", "A", { veranstaltung_id: "e1" }),
        eintrag("veranstaltung_nachgerueckt", "veranstaltung", "B", { veranstaltung_id: "e1" }),
      ],
    },
  },
  {
    name: "mehrere zum Konto",
    input: { items: [eintrag("mandat_fehlt", "geld", "A"), eintrag("lastschrift_zurueck", "geld", "B")] },
  },
  {
    name: "mehrere zur Mitgliedschaft",
    input: { items: [eintrag("beitragsart_wechsel", "mitgliedschaft", "A"), eintrag("austritt", "mitgliedschaft", "B")] },
  },
  {
    name: "mehrere in der Verwaltung",
    input: {
      items: [eintrag("antrag_neu", "verwaltung", "A"), eintrag("kuendigung_eingegangen", "verwaltung", "B", { betrifft_name: "Lina" })],
    },
  },
  {
    name: "ein Eintrag für ein Kind: der Vorname davor",
    input: {
      items: [eintrag("buchung_storniert", "buchung", "A", { betrifft_name: "Lina Elternteil", betrifft_vorname: "Lina" })],
    },
  },
  {
    name: "gemischt",
    input: {
      items: [
        eintrag("buchung_storniert", "buchung", "A"),
        eintrag("veranstaltung_geaendert", "veranstaltung", "B", { veranstaltung_id: "e1" }),
      ],
    },
  },
];

const benachrichtigungTitelFaelle: GoldenEingabe[] = [
  { name: "ohne betrifft_name", input: { n: { titel: "Deine Buchung wurde storniert", betrifft_name: null } } },
  { name: "mit betrifft_name", input: { n: { titel: "Deine Buchung wurde storniert", betrifft_name: "Kai" } } },
  // Sammel-Migration, S9: der Vorname hat Vorrang, sonst der volle Name.
  {
    name: "mit betrifft_vorname",
    input: { n: { titel: "Deine Buchung wurde storniert", betrifft_name: "Kai Elternteil", betrifft_vorname: "Kai" } },
  },
  {
    name: "Vorname leer: der volle Name",
    input: { n: { titel: "Deine Buchung wurde storniert", betrifft_name: "Kai Elternteil", betrifft_vorname: " " } },
  },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  notificationSymbol: notificationSymbolFaelle,
  notificationZiel: notificationZielFaelle,
  pushMeldung: pushMeldungFaelle,
  benachrichtigungTitel: benachrichtigungTitelFaelle,
};
