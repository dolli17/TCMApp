/**
 * Verwaltung: Rechtstexte, Schlüssel und Beitragsstaffel (TCM-134)
 *
 * Was möglich ist, entscheidet die Datenbank. Hier steht nur, wie Web, iOS
 * und Android es zeigen, damit alle drei dieselben Worte und dieselben
 * Knöpfe haben. Golden Files: Bereich verwaltung.
 */

import type { Enums } from "./client";
import type { AkteMitgliedschaft } from "./antrag";
import { objektListe, zahlOderNull } from "./geld-leser";

// ---------------------------------------------------------------------------
// Rechtstexte
// ---------------------------------------------------------------------------

export type RechtstextKreis = Enums<"rechtstext_kreis">;

/** Die Texte, die es im Verein gibt, in der Reihenfolge der Seite. */
export const RECHTSTEXT_ARTEN: readonly { code: string; name: string; gilt_fuer: RechtstextKreis }[] = [
  { code: "satzung", name: "Satzung", gilt_fuer: "mitglieder" },
  { code: "beitragsordnung", name: "Beitragsordnung", gilt_fuer: "mitglieder" },
  { code: "datenschutz", name: "Datenschutz", gilt_fuer: "alle" },
];

export const RECHTSTEXT_KREIS_TEXT: Record<RechtstextKreis, string> = {
  mitglieder: "Mitglieder",
  alle: "Alle mit Zugang",
};

/** Eine Zeile von rechtstexte_uebersicht(). */
export interface RechtstextFassung {
  id: string;
  code: string;
  fassung: number;
  titel: string;
  gilt_fuer: RechtstextKreis;
  aktiv: boolean;
}

export interface RechtstextGruppe<T extends RechtstextFassung> {
  code: string;
  name: string;
  /** Vorgabe für die nächste Fassung: wie bisher, sonst nach der Art. */
  gilt_fuer: RechtstextKreis;
  aktiv: T | null;
  /** Alle anderen Fassungen, die neueste zuerst. */
  fruehere: T[];
}

/**
 * Je Text eine Gruppe: Satzung, Beitragsordnung und Datenschutz immer, auch
 * ohne Text. Weitere Codes aus der Datenbank folgen nach Code, mit dem Titel
 * ihrer neuesten Fassung als Namen.
 */
export function rechtstextGruppen<T extends RechtstextFassung>(zeilen: readonly T[]): RechtstextGruppe<T>[] {
  const bekannt = RECHTSTEXT_ARTEN.map((a) => a.code);
  const weitere = [...new Set(zeilen.map((z) => z.code))].filter((c) => !bekannt.includes(c)).sort();
  return [...bekannt, ...weitere].map((code) => {
    const eigene = zeilen.filter((z) => z.code === code).sort((a, b) => b.fassung - a.fassung);
    const art = RECHTSTEXT_ARTEN.find((a) => a.code === code);
    const aktiv = eigene.find((z) => z.aktiv) ?? null;
    return {
      code,
      name: art?.name ?? eigene[0]!.titel,
      gilt_fuer: eigene[0]?.gilt_fuer ?? art?.gilt_fuer ?? "mitglieder",
      aktiv,
      fruehere: eigene.filter((z) => z !== aktiv),
    };
  });
}

/** „Niemand hat zugestimmt“, „1 Person hat zugestimmt“, „12 Personen haben zugestimmt“ */
export function zustimmungenText(anzahl: number): string {
  if (anzahl <= 0) return "Niemand hat zugestimmt";
  return anzahl === 1 ? "1 Person hat zugestimmt" : `${anzahl} Personen haben zugestimmt`;
}

// ---------------------------------------------------------------------------
// Schlüssel und Pfand
// ---------------------------------------------------------------------------

export type SchluesselAktion = "ausgeben" | "zuruecknehmen" | "abhaken";

/** Was ein Hinweis zum Pfand verlangt (pfand_hinweise.art). */
export type PfandHinweisArt = "zurueckzahlen" | "zurueckfordern";

export interface SchluesselStand {
  /** Ein Satzteil ohne Punkt, z. B. „Schlüssel ausgegeben, Pfand noch offen“ */
  text: string;
  /** Der offene Hinweis: was noch zu tun ist, bevor man ihn abhakt. */
  hinweis: string | null;
  /** Dazu, was pfand_erledigen als p_art bekommt: Hat sich der Hinweis inzwischen geändert, lehnt sie ab. */
  hinweis_art: PfandHinweisArt | null;
  /** Warum beim Ausgeben kein neues Pfand entsteht, für das Blatt. null: Der Verein fordert Pfand wie immer. */
  kein_neues_pfand: string | null;
  /** Was beim Zurücknehmen mit dem Pfand geschieht, für die Rückfrage. Ohne Schlüssel null. */
  folge: string | null;
  /** Was die Datenbank jetzt annimmt, in der Reihenfolge der Knöpfe. */
  aktionen: SchluesselAktion[];
}

/**
 * Was ein offener Hinweis zum Pfand verlangt, für die Liste (pfand_hinweise)
 * und die Karte am Mitglied. Ist der Schlüssel noch draußen, steht das zuerst:
 * Abhaken setzt ihn auf „zurück“.
 */
export function pfandHinweisText(hinweis: { art: string; schluessel: boolean }): string {
  if (hinweis.art !== "zurueckzahlen") return "Schlüssel zurückfordern";
  return hinweis.schluessel ? "Schlüssel zurückfordern und Pfand zurückzahlen" : "Pfand zurückzahlen";
}

/**
 * Stand des Schlüssels einer Mitgliedschaft aus person_akte. heute ist der
 * Berliner Tag. Die Bedingungen sind die von schluessel_setzen,
 * pfand_erledigen und pfand_hinweise.
 */
export function schluesselStand(
  mitgliedschaft: Pick<
    AkteMitgliedschaft, "schluessel" | "pfand_vor_app" | "pfand_rueckgabe_am" | "pfand_erledigt_am" | "pfand_stand" | "ende"
  >,
  heute: string,
): SchluesselStand {
  const m = mitgliedschaft;
  // Nur was bezahlt wurde, gibt es zurück; erlassenes Pfand nicht.
  const zurueckzuzahlen = m.pfand_vor_app || m.pfand_stand === "bezahlt";
  const rueckgabeOffen = m.pfand_rueckgabe_am !== null && m.pfand_erledigt_am === null;
  // Schlüssel zurück und nichts auszuzahlen (Zahlung zurückgenommen, Einzug läuft noch): nichts zu tun.
  const hinweis_art: PfandHinweisArt | null = !rueckgabeOffen ? null
    : zurueckzuzahlen ? "zurueckzahlen"
    : m.schluessel ? "zurueckfordern"
    : null;
  const forderungOffen = m.pfand_stand !== null && m.pfand_stand !== "bezahlt" && m.pfand_stand !== "erlassen";
  const beendet = m.ende !== null && m.ende < heute;

  const pfand = m.pfand_vor_app ? "Pfand schon vor der App bezahlt"
    : m.pfand_stand === null ? "ohne Pfand"
    : m.pfand_stand === "bezahlt" ? "Pfand bezahlt"
    : m.pfand_stand === "erlassen" ? "Pfand erlassen"
    : "Pfand noch offen";

  const aktionen: SchluesselAktion[] = [];
  if (hinweis_art) aktionen.push("abhaken");
  if (!beendet) aktionen.push(m.schluessel ? "zuruecknehmen" : "ausgeben");

  return {
    text: m.schluessel ? `Schlüssel ausgegeben, ${pfand}`
      : forderungOffen ? "Kein Schlüssel ausgegeben, Pfandforderung noch offen"
      : "Kein Schlüssel ausgegeben",
    hinweis: hinweis_art ? pfandHinweisText({ art: hinweis_art, schluessel: m.schluessel }) : null,
    hinweis_art,
    kein_neues_pfand: m.schluessel ? null
      : m.pfand_stand === "bezahlt" || (m.pfand_vor_app && rueckgabeOffen)
        ? "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung."
      : forderungOffen ? "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue."
      : null,
    folge: !m.schluessel ? null
      : zurueckzuzahlen ? "Danach steht hier der Hinweis, das Pfand zurückzuzahlen."
      : m.pfand_stand === null || m.pfand_stand === "erlassen" ? "Es gibt kein Pfand zurückzuzahlen."
      // Was schon bei der Bank liegt, storniert forderung_stornieren nicht.
      : m.pfand_stand === "im_einzug" ? "Das Pfand wird gerade eingezogen. Sobald es bezahlt ist, steht hier der Hinweis, es zurückzuzahlen."
      : m.pfand_stand === "angekuendigt" ? "Das offene Pfand wird storniert. Steht es schon in einer Bankdatei, wird es noch eingezogen, und danach steht hier der Hinweis, es zurückzuzahlen."
      : "Das offene Pfand wird storniert.",
    aktionen,
  };
}

// ---------------------------------------------------------------------------
// Anteil im Eintrittsjahr (Beitragsstaffel)
// ---------------------------------------------------------------------------

/** Eine Zeile der Staffel, wie beitragsstaffel_setzen sie nimmt. */
export interface StaffelZeile {
  monat_von: number;
  monat_bis: number;
  anteil_prozent: number;
}

export const MONATSNAMEN: readonly string[] = [
  "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember",
];

/** beitragsarten_uebersicht().staffel, nach Monat sortiert. Wirft nie. */
export function staffelLesen(json: unknown): StaffelZeile[] {
  return objektListe(json, (o) => ({
    monat_von: zahlOderNull(o.monat_von) ?? 0,
    monat_bis: zahlOderNull(o.monat_bis) ?? 0,
    anteil_prozent: zahlOderNull(o.anteil_prozent) ?? 0,
  }))
    .filter((z) => z.monat_von >= 1 && z.monat_bis <= 12 && z.monat_von <= z.monat_bis)
    .sort((a, b) => a.monat_von - b.monat_von);
}

/**
 * „Eintritt Juli bis September: 50 %, Oktober bis Dezember: 25 %“. Ohne
 * Staffel „Voller Beitrag, egal in welchem Monat“. Monate ohne Zeile zahlen
 * den vollen Beitrag.
 */
export function staffelText(staffel: readonly StaffelZeile[]): string {
  if (staffel.length === 0) return "Voller Beitrag, egal in welchem Monat";
  const teile = [...staffel].sort((a, b) => a.monat_von - b.monat_von).map((z) => {
    const von = MONATSNAMEN[z.monat_von - 1] ?? "";
    const bis = MONATSNAMEN[z.monat_bis - 1] ?? "";
    return `${z.monat_von === z.monat_bis ? von : `${von} bis ${bis}`}: ${z.anteil_prozent} %`;
  });
  return `Eintritt ${teile.join(", ")}`;
}

/**
 * Was an einer eingegebenen Staffel nicht stimmt, sonst null. Dieselben
 * Regeln wie beitragsstaffel_setzen, damit der Satz schon im Formular steht.
 */
export function staffelFehler(staffel: readonly StaffelZeile[]): string | null {
  for (const z of staffel) {
    if (z.monat_von > z.monat_bis) return "Der erste Monat darf nicht nach dem letzten liegen.";
    if (!Number.isInteger(z.anteil_prozent) || z.anteil_prozent < 0 || z.anteil_prozent > 100) {
      return "Der Anteil ist eine ganze Zahl zwischen 0 und 100.";
    }
  }
  const sortiert = [...staffel].sort((a, b) => a.monat_von - b.monat_von);
  for (let i = 1; i < sortiert.length; i++) {
    if (sortiert[i]!.monat_von <= sortiert[i - 1]!.monat_bis) return "Jeder Monat darf nur einmal vorkommen.";
  }
  return null;
}
