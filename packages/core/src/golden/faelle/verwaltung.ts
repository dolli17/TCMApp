/**
 * Golden Files, Bereich verwaltung: Rechtstexte, Schlüssel und Staffel
 * (verwaltung.test.ts, TCM-134).
 */

import type { GoldenEingabe } from "../hilfen";

const HEUTE = "2026-12-22";

const schluessel = (m: Record<string, unknown>) => ({
  mitgliedschaft: {
    schluessel: false, pfand_vor_app: false, pfand_rueckgabe_am: null, pfand_erledigt_am: null, pfand_stand: null,
    ende: null, ...m,
  },
  heute: HEUTE,
});

const schluesselStandFaelle: GoldenEingabe[] = [
  { name: "kein Schlüssel", input: schluessel({}) },
  { name: "ausgegeben, Pfand offen", input: schluessel({ schluessel: true, pfand_stand: "offen" }) },
  { name: "ausgegeben, Pfand angekündigt zählt als offen", input: schluessel({ schluessel: true, pfand_stand: "angekuendigt" }) },
  { name: "ausgegeben, Pfand im Einzug", input: schluessel({ schluessel: true, pfand_stand: "im_einzug" }) },
  { name: "ausgegeben, Pfand bezahlt", input: schluessel({ schluessel: true, pfand_stand: "bezahlt" }) },
  { name: "ausgegeben, Pfand erlassen", input: schluessel({ schluessel: true, pfand_stand: "erlassen" }) },
  { name: "ausgegeben, Pfand vor der App bezahlt", input: schluessel({ schluessel: true, pfand_vor_app: true }) },
  { name: "ausgegeben, ohne Pfand", input: schluessel({ schluessel: true }) },
  {
    name: "zurück, bezahltes Pfand noch auszuzahlen",
    input: schluessel({ pfand_stand: "bezahlt", pfand_rueckgabe_am: "2026-12-20" }),
  },
  {
    name: "zurück, Zahlung danach zurückgenommen",
    input: schluessel({ pfand_stand: "offen", pfand_rueckgabe_am: "2026-12-20" }),
  },
  { name: "zurück, Pfand noch im Einzug", input: schluessel({ pfand_stand: "im_einzug", pfand_rueckgabe_am: "2026-12-20" }) },
  { name: "zurück, Pfand war erlassen", input: schluessel({ pfand_stand: "erlassen" }) },
  { name: "zurück, Pfand vor der App bezahlt", input: schluessel({ pfand_vor_app: true, pfand_rueckgabe_am: "2026-12-20" }) },
  { name: "zurück, Forderung danach storniert", input: schluessel({ pfand_rueckgabe_am: "2026-12-20" }) },
  {
    name: "zurück, Hinweis abgehakt",
    input: schluessel({ pfand_rueckgabe_am: "2026-12-20", pfand_erledigt_am: "2026-12-21T09:00:00+00:00" }),
  },
  {
    name: "ausgetreten, Schlüssel noch draußen, Pfand bezahlt",
    input: schluessel({ schluessel: true, pfand_stand: "bezahlt", pfand_rueckgabe_am: "2026-12-21", ende: "2026-12-20" }),
  },
  {
    name: "ausgetreten, Schlüssel noch draußen, nie bezahlt",
    input: schluessel({ schluessel: true, pfand_rueckgabe_am: "2026-12-21", ende: "2026-12-20" }),
  },
  { name: "ausgetreten ohne Schlüssel", input: schluessel({ ende: "2026-12-20" }) },
  { name: "am letzten Tag geht es noch", input: schluessel({ schluessel: true, pfand_stand: "offen", ende: HEUTE }) },
];

const pfandHinweisTextFaelle: GoldenEingabe[] = [
  { name: "Schlüssel zurück", input: { hinweis: { art: "zurueckzahlen", schluessel: false } } },
  { name: "Schlüssel noch draußen, Pfand bezahlt", input: { hinweis: { art: "zurueckzahlen", schluessel: true } } },
  { name: "Schlüssel noch draußen, nichts bezahlt", input: { hinweis: { art: "zurueckfordern", schluessel: true } } },
];

const fassung = (code: string, nr: number, aktiv: boolean, extra: Record<string, unknown> = {}) => ({
  id: `${code}-${nr}`, code, fassung: nr, titel: `Titel ${code}`, gilt_fuer: "mitglieder", aktiv, ...extra,
});

const rechtstextGruppenFaelle: GoldenEingabe[] = [
  { name: "noch kein Text", input: { zeilen: [] } },
  {
    name: "zwei Fassungen der Satzung, eigener Kreis und ein weiterer Text",
    input: {
      zeilen: [
        fassung("hausordnung", 1, true),
        fassung("satzung", 1, false, { gilt_fuer: "alle" }),
        fassung("satzung", 2, true, { gilt_fuer: "alle" }),
      ],
    },
  },
  { name: "keine Fassung aktiv", input: { zeilen: [fassung("datenschutz", 1, false, { gilt_fuer: "alle" })] } },
];

const zustimmungenTextFaelle: GoldenEingabe[] = [0, 1, 12].map((anzahl) => ({ name: `${anzahl}`, input: { anzahl } }));

const zeile = (monat_von: number, monat_bis: number, anteil_prozent: number) => ({ monat_von, monat_bis, anteil_prozent });

const staffelTextFaelle: GoldenEingabe[] = [
  { name: "ohne Staffel", input: { staffel: [] } },
  { name: "zwei Zeilen, falsch herum", input: { staffel: [zeile(10, 12, 25), zeile(7, 9, 50)] } },
  { name: "ein Monat", input: { staffel: [zeile(12, 12, 0)] } },
];

const staffelFehlerFaelle: GoldenEingabe[] = [
  { name: "leer ist erlaubt", input: { staffel: [] } },
  { name: "in Ordnung", input: { staffel: [zeile(7, 9, 50), zeile(10, 12, 25)] } },
  { name: "von nach bis", input: { staffel: [zeile(9, 7, 50)] } },
  { name: "über 100 Prozent", input: { staffel: [zeile(7, 9, 101)] } },
  { name: "überschneidet sich", input: { staffel: [zeile(9, 12, 25), zeile(7, 9, 50)] } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  schluesselStand: schluesselStandFaelle,
  pfandHinweisText: pfandHinweisTextFaelle,
  rechtstextGruppen: rechtstextGruppenFaelle,
  zustimmungenText: zustimmungenTextFaelle,
  staffelText: staffelTextFaelle,
  staffelFehler: staffelFehlerFaelle,
};
