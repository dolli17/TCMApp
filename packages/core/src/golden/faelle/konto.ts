/**
 * Golden Files, Bereich konto: Konto (merkmaltexte.test.ts, onboarding.test.ts). Paket 3.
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

export const faelle: Record<string, GoldenEingabe[]> = {
  merkmalBeschreibung: merkmalBeschreibungFaelle,
};
