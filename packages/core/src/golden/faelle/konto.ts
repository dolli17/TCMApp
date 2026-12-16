/**
 * Golden Files, Bereich konto: Konto (abrechnung.test.ts, merkmaltexte.test.ts, onboarding.test.ts, arbeitsdienst.test.ts). Paket 3.
 */

import { MERKMAL_AUSGANG } from "../../merkmaltexte";
import { type GoldenEingabe } from "../hilfen";

const FOTO = MERKMAL_AUSGANG.foto!;

const merkmalBeschreibungFaelle: GoldenEingabe[] = [
  { name: "duzt das Mitglied im Konto", input: { code: "foto", beschreibung: FOTO, sicht: "mitglied" } },
  { name: "neutraler Text in der Verwaltung", input: { code: "foto", beschreibung: FOTO, sicht: "verwaltung" } },
  { name: "vom Vorstand geaendert", input: { code: "foto", beschreibung: "Eigener Text.", sicht: "mitglied" } },
  {
    name: "unbekanntes Merkmal",
    input: { code: "ehrung", beschreibung: "Vom Verein verliehen.", sicht: "mitglied" },
  },
];

const SCHRITTE = [
  { schluessel: "passwort", pflicht: true, erledigt: true },
  { schluessel: "stammdaten", pflicht: true, erledigt: false },
  { schluessel: "rechtliches", pflicht: true, erledigt: false },
  { schluessel: "notfallkontakt", pflicht: false, erledigt: false },
  { schluessel: "mandat", pflicht: true, erledigt: false },
  { schluessel: "einwilligungen", pflicht: false, erledigt: false },
  { schluessel: "tennis", pflicht: false, erledigt: false },
  { schluessel: "einstellungen", pflicht: false, erledigt: false },
];

const onboardingSchritteFaelle: GoldenEingabe[] = [
  { name: "die Schritte der Datenbank mit Titel (Nora)", input: { onboarding: { schritte: SCHRITTE } } },
  {
    name: "unbekannter Schluessel bleibt mit seinem Namen",
    input: { onboarding: { schritte: [{ schluessel: "foto_upload", pflicht: false, erledigt: false }] } },
  },
];

// wartetAufElternteil (TCM-111, onboarding.test.ts): Wann ein Kind statt der
// Schritte den Hinweis „Dein Elternteil richtet dein Konto ein“ sieht.
const IDA = "00000000-0000-4000-a000-000000000014";
const EVA = "00000000-0000-4000-a000-000000000007";
const VORGABE = ["plaetze_buchen", "getraenke", "veranstaltungen"];
const ida = (o: Record<string, unknown> = {}) => ({
  person_id: IDA, minderjaehrig: true, abgeschlossen_am: null,
  offene_rechtstexte: ["beitragsordnung", "datenschutz", "satzung"], ...o,
});
const wartetAufElternteilFaelle: GoldenEingabe[] = [
  { name: "Kind, Einstellung wie ausgeliefert", input: { onboarding: ida(), angemeldetePersonId: IDA, erlaubt: VORGABE } },
  { name: "Einstellung nicht lesbar", input: { onboarding: ida(), angemeldetePersonId: IDA, erlaubt: [] } },
  {
    name: "darf Daten aendern und Einwilligungen geben",
    input: { onboarding: ida(), angemeldetePersonId: IDA, erlaubt: [...VORGABE, "daten_aendern", "einwilligungen"] },
  },
  {
    name: "darf Daten aendern, Rechtstexte offen",
    input: { onboarding: ida(), angemeldetePersonId: IDA, erlaubt: ["daten_aendern"] },
  },
  {
    name: "darf Daten aendern, keine Rechtstexte offen",
    input: { onboarding: ida({ offene_rechtstexte: [] }), angemeldetePersonId: IDA, erlaubt: ["daten_aendern"] },
  },
  {
    name: "nur Einwilligungen erlaubt",
    input: { onboarding: ida({ offene_rechtstexte: [] }), angemeldetePersonId: IDA, erlaubt: ["einwilligungen"] },
  },
  {
    name: "Onboarding abgeschlossen",
    input: { onboarding: ida({ abgeschlossen_am: "2026-12-15T10:00:00Z" }), angemeldetePersonId: IDA, erlaubt: [] },
  },
  { name: "volljaehrig", input: { onboarding: ida({ minderjaehrig: false }), angemeldetePersonId: IDA, erlaubt: [] } },
  { name: "Elternteil richtet das Konto des Kindes ein", input: { onboarding: ida(), angemeldetePersonId: EVA, erlaubt: [] } },
];

const zeile = (z: Record<string, unknown>) => ({
  jahr: 2026, soll: 10, ist: 4, fehlend: 6, abgerechnet: false, betrag_cent: 9000, forderung_id: null, ...z,
});

const arbeitsdienstTextFaelle: GoldenEingabe[] = [
  { name: "Stunden fehlen", input: { zeile: zeile({}) } },
  { name: "eine Stunde fehlt, halbe Stunden", input: { zeile: zeile({ soll: 1.5, ist: 0.5, fehlend: 1, betrag_cent: 1500 }) } },
  { name: "Soll erfuellt", input: { zeile: zeile({ ist: 10, fehlend: 0, betrag_cent: 0 }) } },
  { name: "kein Soll", input: { zeile: zeile({ soll: 0, ist: 0, fehlend: 0, betrag_cent: 0 }) } },
  { name: "kein Soll, trotzdem Stunden", input: { zeile: zeile({ soll: 0, ist: 3, fehlend: 0, betrag_cent: 0 }) } },
  { name: "abgerechnet mit Betrag", input: { zeile: zeile({ jahr: 2025, abgerechnet: true, forderung_id: "f1" }) } },
  {
    name: "abgerechnet ohne Betrag",
    input: { zeile: zeile({ jahr: 2025, abgerechnet: true, ist: 10, fehlend: 0, betrag_cent: 0 }) },
  },
];

// mandatZeile (Teil 24, Y-b): die Zeile „SEPA-Lastschrift“ der eigenen
// Abrechnung. Hält zugleich die Tabelle der Mandatsstände fest, die die Apps
// spiegeln (KontoLogik.mandatsstand).
const mandatZeileFaelle: GoldenEingabe[] = [
  { name: "aktiv", input: { mandat: { stand: "aktiv", iban_ende: "4321" } } },
  { name: "widerrufen", input: { mandat: { stand: "widerrufen", iban_ende: "4321" } } },
  { name: "erloschen", input: { mandat: { stand: "erloschen", iban_ende: "4321" } } },
  { name: "gesperrt", input: { mandat: { stand: "gesperrt", iban_ende: "4321" } } },
  { name: "ohne IBAN-Ende", input: { mandat: { stand: "aktiv", iban_ende: null } } },
  { name: "kein Mandat", input: { mandat: null } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  mandatZeile: mandatZeileFaelle,
  merkmalBeschreibung: merkmalBeschreibungFaelle,
  onboardingSchritte: onboardingSchritteFaelle,
  wartetAufElternteil: wartetAufElternteilFaelle,
  arbeitsdienstText: arbeitsdienstTextFaelle,
};
