/**
 * Golden Files, Bereich konto: Konto (merkmaltexte.test.ts, onboarding.test.ts, arbeitsdienst.test.ts). Paket 3.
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

export const faelle: Record<string, GoldenEingabe[]> = {
  merkmalBeschreibung: merkmalBeschreibungFaelle,
  onboardingSchritte: onboardingSchritteFaelle,
  arbeitsdienstText: arbeitsdienstTextFaelle,
};
