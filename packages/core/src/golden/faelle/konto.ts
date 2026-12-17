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

// Mandat im Konto (TCM-123, mandat.test.ts): rote Karte, Knopf und Hinweise.
const zahlerVon = (person_id: string, vorname: string, selbst: boolean, hat_mandat: boolean) =>
  ({ person_id, vorname, nachname: "Elternteil", selbst, hat_mandat });
const CLARA = "00000000-0000-4000-a000-000000000003";
const hinweis = (o: Record<string, unknown> = {}) => ({
  ich: { id: CLARA, minderjaehrig: false },
  andere: false,
  mandat: { stand: null, braucht_mandat: true },
  zahler: zahlerVon(CLARA, "Clara", true, false),
  forderungen: [{ stand: "offen" }],
  getraenkeLaufendCents: 0,
  ...o,
});
const ALS_EVA = { ich: { id: EVA, minderjaehrig: false }, andere: true };
const ALS_IDA = { ich: { id: IDA, minderjaehrig: true } };
const mandatHinweisFaelle: GoldenEingabe[] = [
  { name: "nie ein Mandat", input: hinweis() },
  { name: "widerrufen", input: hinweis({ mandat: { stand: "widerrufen", braucht_mandat: true } }) },
  { name: "erloschen", input: hinweis({ mandat: { stand: "erloschen", braucht_mandat: true } }) },
  { name: "gesperrt: nur der Vorstand", input: hinweis({ mandat: { stand: "gesperrt", braucht_mandat: true } }) },
  { name: "aktiv", input: hinweis({ mandat: { stand: "aktiv", braucht_mandat: true } }) },
  { name: "Mandat nicht geladen", input: hinweis({ mandat: null }) },
  { name: "Zahler nicht bekannt", input: hinweis({ zahler: null }) },
  { name: "ohne Mitgliedschaft, nur Getraenke", input: hinweis({ mandat: { stand: null, braucht_mandat: false }, forderungen: [], getraenkeLaufendCents: 250 }) },
  { name: "nichts offen", input: hinweis({ forderungen: [{ stand: "bezahlt" }] }) },
  { name: "alles schon im Einzug", input: hinweis({ forderungen: [{ stand: "angekuendigt" }, { stand: "im_einzug" }] }) },
  { name: "Ruecklaeufer", input: hinweis({ forderungen: [{ stand: "im_einzug" }, { stand: "ruecklaeufer" }] }) },
  { name: "zur Klaerung", input: hinweis({ forderungen: [{ stand: "zur_klaerung" }] }) },
  {
    name: "Eva zahlt fuer Clara",
    input: hinweis({ mandat: { stand: null, braucht_mandat: false }, zahler: zahlerVon(EVA, "Eva", false, true) }),
  },
  {
    name: "Eva zahlt fuer Clara, ohne Mandat",
    input: hinweis({ mandat: { stand: null, braucht_mandat: false }, zahler: zahlerVon(EVA, "Eva", false, false) }),
  },
  {
    name: "Eva zahlt fuer Clara, Clara zahlt selbst fuer andere",
    input: hinweis({ zahler: zahlerVon(EVA, "Eva", false, true) }),
  },
  {
    name: "Kind ohne Zahler, eigenes Konto",
    input: hinweis({ ...ALS_IDA, mandat: { stand: null, braucht_mandat: false }, zahler: zahlerVon(IDA, "Ida", true, false) }),
  },
  { name: "Elternteil im Konto des Kindes, ohne Mandat", input: hinweis({ ...ALS_EVA, zahler: zahlerVon(EVA, "Eva", false, false) }) },
  {
    name: "Elternteil im Konto des Kindes, mit Mandat",
    input: hinweis({ ...ALS_EVA, mandat: { stand: "aktiv", braucht_mandat: true }, zahler: zahlerVon(EVA, "Eva", false, true) }),
  },
  {
    name: "Elternteil im Konto des Kindes, ein anderer zahlt ohne Mandat",
    input: hinweis({ ...ALS_EVA, zahler: zahlerVon("00000000-0000-4000-a000-000000000099", "Uwe", false, false) }),
  },
  {
    name: "Elternteil im Konto des Kindes, ein anderer zahlt mit Mandat",
    input: hinweis({ ...ALS_EVA, zahler: zahlerVon("00000000-0000-4000-a000-000000000099", "Uwe", false, true) }),
  },
  { name: "Kind ohne Zahler, Konto Familie", input: hinweis({ ...ALS_EVA, zahler: zahlerVon(IDA, "Ida", true, false) }) },
  { name: "andere Person, Zahler nicht geladen", input: hinweis({ ...ALS_EVA, zahler: null }) },
];

const vorschau = (o: Record<string, unknown> = {}) => ({ moeglich: true, volljaehrig: true, mandatstext: "SEPA-Lastschriftmandat …", ...o });
const mandatAktionFaelle: GoldenEingabe[] = [
  { name: "nie ein Mandat", input: { stand: null, vorschau: vorschau() } },
  { name: "aktiv", input: { stand: "aktiv", vorschau: vorschau() } },
  { name: "widerrufen", input: { stand: "widerrufen", vorschau: vorschau() } },
  { name: "erloschen", input: { stand: "erloschen", vorschau: vorschau() } },
  { name: "gesperrt", input: { stand: "gesperrt", vorschau: vorschau() } },
  { name: "minderjaehrig", input: { stand: null, vorschau: vorschau({ volljaehrig: false }) } },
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

const zahlerWechselTextFaelle: GoldenEingabe[] = [
  { name: "Eva zahlt bisher", input: { zahler: zahlerVon(EVA, "Eva", false, true) } },
  { name: "zahlt schon selbst", input: { zahler: zahlerVon(CLARA, "Clara", true, true) } },
  { name: "Zahler nicht bekannt", input: { zahler: null } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  mandatZeile: mandatZeileFaelle,
  mandatHinweis: mandatHinweisFaelle,
  mandatAktion: mandatAktionFaelle,
  laufendeEinzuegeText: laufendeEinzuegeTextFaelle,
  zahlerWechselText: zahlerWechselTextFaelle,
  merkmalBeschreibung: merkmalBeschreibungFaelle,
  onboardingSchritte: onboardingSchritteFaelle,
  wartetAufElternteil: wartetAufElternteilFaelle,
  arbeitsdienstText: arbeitsdienstTextFaelle,
};
