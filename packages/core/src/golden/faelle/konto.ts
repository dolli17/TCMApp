/**
 * Golden Files, Bereich konto: Konto (abrechnung.test.ts, merkmaltexte.test.ts, onboarding.test.ts, arbeitsdienst.test.ts). Paket 3.
 */

import { MERKMAL_AUSGANG } from "../../merkmaltexte";
import { type GoldenEingabe } from "../hilfen";

const FOTO = MERKMAL_AUSGANG.foto!;

const anteileFaelle: GoldenEingabe[] = [
  {
    name: "Einzug am selben Tag, Rückläufer mit altem Termin und laufende Getränke",
    input: {
      forderungen: [
        { stand: "ruecklaeufer", betrag_cent: 1350, einzugstag: "2026-10-12" },
        { stand: "im_einzug", betrag_cent: 8000, einzugstag: "2026-12-18" },
        { stand: "bezahlt", betrag_cent: 600, einzugstag: "2026-10-05" },
        { stand: "angekuendigt", betrag_cent: 10000, einzugstag: "2026-12-18" },
      ],
      laufend: 650,
    },
  },
  {
    name: "Zwei Termine über den Jahreswechsel und ein offener Betrag ohne Termin",
    input: {
      forderungen: [
        { stand: "offen", betrag_cent: 500, einzugstag: null },
        { stand: "angekuendigt", betrag_cent: 600, einzugstag: "2027-01-05" },
        { stand: "angekuendigt", betrag_cent: 700, einzugstag: "2026-12-28" },
      ],
      laufend: 0,
    },
  },
  {
    name: "Rückläufer und Beträge zur Klärung gehören zusammen, überholte Termine entfallen",
    input: {
      forderungen: [
        { stand: "zur_klaerung", betrag_cent: 900, einzugstag: "2026-10-20" },
        { stand: "ruecklaeufer", betrag_cent: 200, einzugstag: null },
        { stand: "offen", betrag_cent: 800, einzugstag: "2026-10-20" },
        { stand: "im_einzug", betrag_cent: 400, einzugstag: null },
      ],
      laufend: 0,
    },
  },
  {
    name: "Ohne offenen Betrag bleibt die Aufstellung leer",
    input: {
      forderungen: [
        { stand: "storniert", betrag_cent: 300, einzugstag: null },
        { stand: "erlassen", betrag_cent: 500, einzugstag: null },
      ],
      laufend: 0,
    },
  },
];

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
  { name: "Stunden fehlen ohne Ersatzbetrag", input: { zeile: zeile({ betrag_cent: 0 }) } },
  { name: "Stunden fehlen ohne Ersatzbetrag nach Abrechnung", input: { zeile: zeile({ betrag_cent: 0, abgerechnet: true }) } },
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

// Mandat im Konto (TCM-123, mandat.test.ts): rote Karte, Knopf und Hinweise.
// Seit TCM-129 zahlt jede Person selbst, auch ein Kind.
const hinweis = (o: Record<string, unknown> = {}) => ({
  mandat: { stand: null },
  forderungen: [{ stand: "offen" }],
  getraenkeLaufendCents: 0,
  ...o,
});
const mandatHinweisFaelle: GoldenEingabe[] = [
  { name: "nie ein Mandat", input: hinweis() },
  { name: "widerrufen", input: hinweis({ mandat: { stand: "widerrufen" } }) },
  { name: "erloschen", input: hinweis({ mandat: { stand: "erloschen" } }) },
  { name: "gesperrt: nur der Vorstand", input: hinweis({ mandat: { stand: "gesperrt" } }) },
  { name: "aktiv", input: hinweis({ mandat: { stand: "aktiv" } }) },
  { name: "Mandat nicht geladen", input: hinweis({ mandat: null }) },
  { name: "ohne Mitgliedschaft, nur Getraenke", input: hinweis({ forderungen: [], getraenkeLaufendCents: 250 }) },
  { name: "nichts offen", input: hinweis({ forderungen: [{ stand: "bezahlt" }] }) },
  { name: "alles schon im Einzug", input: hinweis({ forderungen: [{ stand: "angekuendigt" }, { stand: "im_einzug" }] }) },
  { name: "Ruecklaeufer", input: hinweis({ forderungen: [{ stand: "im_einzug" }, { stand: "ruecklaeufer" }] }) },
  { name: "zur Klaerung", input: hinweis({ forderungen: [{ stand: "zur_klaerung" }] }) },
];

const vorschau = (o: Record<string, unknown> = {}) => ({ moeglich: true, mandatstext: "SEPA-Lastschriftmandat …", ...o });
const mandatAktionFaelle: GoldenEingabe[] = [
  { name: "nie ein Mandat", input: { stand: null, vorschau: vorschau() } },
  { name: "aktiv", input: { stand: "aktiv", vorschau: vorschau() } },
  { name: "widerrufen", input: { stand: "widerrufen", vorschau: vorschau() } },
  { name: "erloschen", input: { stand: "erloschen", vorschau: vorschau() } },
  { name: "gesperrt", input: { stand: "gesperrt", vorschau: vorschau() } },
  { name: "Glaeubigerdaten fehlen", input: { stand: null, vorschau: vorschau({ moeglich: false, mandatstext: null }) } },
  { name: "Mandatstext leer", input: { stand: "aktiv", vorschau: vorschau({ mandatstext: " " }) } },
  { name: "Vorschau nicht geladen", input: { stand: null, vorschau: null } },
];

const LAUFEND = [
  { einzugstag: "2027-01-15", betrag_cent: 12000, mandat_id: "m1", iban_ende: "0007" },
  { einzugstag: "2027-02-01", betrag_cent: 450, mandat_id: "m1", iban_ende: null },
];
const laufendFall = (mandat: string | null, laufende: unknown[], vorWechsel: boolean) =>
  ({ mein_mandat: { mandat: mandat ? { id: mandat } : null, laufende_lastschriften: laufende }, vorWechsel });
const laufendeEinzuegeTextFaelle: GoldenEingabe[] = [
  { name: "vor dem Wechsel", input: laufendFall("m1", [LAUFEND[0]], true) },
  { name: "vor dem Wechsel, zwei Einzuege", input: laufendFall("m1", LAUFEND, true) },
  { name: "nichts laeuft", input: laufendFall("m1", [], true) },
  { name: "ohne Wechsel nichts zu sagen", input: laufendFall("m1", LAUFEND, false) },
  { name: "nach dem Wechsel", input: laufendFall("m2", [LAUFEND[0], { ...LAUFEND[0], mandat_id: "m2" }], false) },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  abrechnungsAnteile: anteileFaelle,
  mandatZeile: mandatZeileFaelle,
  mandatHinweis: mandatHinweisFaelle,
  mandatAktion: mandatAktionFaelle,
  laufendeEinzuegeText: laufendeEinzuegeTextFaelle,
  merkmalBeschreibung: merkmalBeschreibungFaelle,
  onboardingSchritte: onboardingSchritteFaelle,
  arbeitsdienstText: arbeitsdienstTextFaelle,
};
