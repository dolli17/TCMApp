/**
 * Der Weg des Geldes in der Finanzen-Übersicht (TCM-69): abrechnen,
 * einziehen, abschließen.
 *
 * Reine Darstellung. Was „abzurechnen“ ist, liest diese Datei aus dem Stand,
 * den die RPCs liefern (billing_period_overview, fee_run_preview,
 * work_duty_settlement_preview, einzug_gruppen). Ob abgerechnet werden darf
 * und was dabei entsteht, entscheidet weiter die Datenbank.
 */

import type { DebitBatchStatus } from "./admin";
import {
  einzugGruppeSchluessel, einzugGruppeTitel, einzugStand,
  type EinzugGruppe, type EinzugStand,
} from "./einzug";
import { formatCents } from "./money";

const MONATE = [
  "Januar", "Februar", "März", "April", "Mai", "Juni",
  "Juli", "August", "September", "Oktober", "November", "Dezember",
];

/** Die Quellen, aus denen beim Abrechnen Forderungen entstehen. */
export type AbrechnungsArt = "drinks" | "fee" | "work_duty";

export interface AbrechnungsQuelle {
  /** Für Adresse und Liste: „getraenke-2026-11“, „beitraege-2026“, „arbeitsdienst-2025“ */
  key: string;
  art: AbrechnungsArt;
  marke: { text: string; ton: "gold" | "blau" | "grau" };
  /** „Getränke November 2026“, „Jahresbeiträge 2026“, „Arbeitsdienst 2025“ */
  titel: string;
  /** Wie viele Mitglieder eine Forderung bekommen */
  mitglieder: number;
  summeCents: number;
  /** „47 Mitglieder · 1.284,50 €“ */
  umfang: string;
  /** Text des Knopfs im Blatt: „November abrechnen“, „312 Beiträge abrechnen“ */
  knopf: string;
  jahr: number;
  /** Nur beim Getränkemonat */
  monat?: number;
}

export interface AbzurechnenInput {
  /** Heute in Europe/Berlin, ISO */
  today: string;
  /** billing_period_overview(): je Monat Stand, Mitglieder und Summe */
  getraenkemonate: readonly {
    year: number;
    month: number;
    status: "open" | "closed" | "charged";
    mitglieder: number;
    summe_cents: number;
  }[];
  /**
   * Der Beitragslauf des laufenden Jahres: Stichtag aus
   * fees.annual_run_month / fees.annual_run_day und die Zeilen aus
   * fee_run_preview(jahr). null, wenn nicht geladen.
   */
  beitraege: {
    jahr: number;
    laufMonat: number;
    laufTag: number;
    positionen: readonly { amount_cents: number; already_charged: boolean }[];
  } | null;
  /** work_duty_settlement_preview(vorjahr); null, wenn nicht geladen */
  arbeitsdienst: {
    jahr: number;
    positionen: readonly { amount_cents: number; schon_abgerechnet: boolean }[];
  } | null;
}

function mitgliederText(n: number): string {
  return `${n} ${n === 1 ? "Mitglied" : "Mitglieder"}`;
}

/** „2026-01-15“ aus Jahr, Monat und Tag. */
function isoTag(jahr: number, monat: number, tag: number): string {
  return `${jahr}-${String(monat).padStart(2, "0")}-${String(tag).padStart(2, "0")}`;
}

/**
 * Was gerade abzurechnen ist, in Spalte 1 der Übersicht und in Schritt 1 des
 * Blatts „Abrechnen“:
 *
 * - **Getränkemonat:** jeder vergangene Monat, der noch nicht abgerechnet ist
 *   (offen oder geschlossen). Der laufende Monat nicht: An der Theke kommt
 *   noch etwas dazu, die Datenbank weist ihn ohnehin ab.
 * - **Jahresbeiträge:** ab dem Stichtag des laufenden Jahres, solange der
 *   Beitragslauf für eine Position mit Betrag noch keine Forderung gemacht hat.
 *   Nach dem Lauf ist das keine mehr; kommt danach ein Mitglied dazu, steht die
 *   Quelle mit genau diesem Rest wieder da (fee_run_execute erzeugt nur, was
 *   fehlt).
 * - **Arbeitsdienst:** das Vorjahr, solange darin jemand nicht abgerechnet ist.
 *   Auch wer nichts nachzahlt, wird dabei eingefroren.
 */
export function abzurechnen(input: AbzurechnenInput): AbrechnungsQuelle[] {
  const liste: AbrechnungsQuelle[] = [];
  const [jahr, monat] = input.today.split("-").map(Number) as [number, number];
  const reihe = (p: { year: number; month: number }) => p.year * 12 + p.month;

  for (const p of [...input.getraenkemonate].sort((a, b) => reihe(a) - reihe(b))) {
    if (p.status === "charged") continue;
    if (reihe(p) >= jahr * 12 + monat) continue;
    const name = MONATE[p.month - 1] ?? String(p.month);
    liste.push({
      key: `getraenke-${p.year}-${String(p.month).padStart(2, "0")}`,
      art: "drinks",
      marke: { text: "Getränke", ton: "gold" },
      titel: `Getränke ${name} ${p.year}`,
      mitglieder: p.mitglieder,
      summeCents: p.summe_cents,
      umfang: p.mitglieder > 0
        ? `${mitgliederText(p.mitglieder)} · ${formatCents(p.summe_cents)}`
        : "keine Entnahmen",
      knopf: `${name} abrechnen`,
      jahr: p.year,
      monat: p.month,
    });
  }

  const b = input.beitraege;
  if (b && input.today >= isoTag(b.jahr, b.laufMonat, b.laufTag)) {
    const offen = b.positionen.filter((z) => z.amount_cents > 0 && !z.already_charged);
    if (offen.length > 0) {
      const summe = offen.reduce((s, z) => s + z.amount_cents, 0);
      liste.push({
        key: `beitraege-${b.jahr}`,
        art: "fee",
        marke: { text: "Beitrag", ton: "blau" },
        titel: `Jahresbeiträge ${b.jahr}`,
        mitglieder: offen.length,
        summeCents: summe,
        umfang: `${mitgliederText(offen.length)} · ${formatCents(summe)}`,
        knopf: `${offen.length} ${offen.length === 1 ? "Beitrag" : "Beiträge"} abrechnen`,
        jahr: b.jahr,
      });
    }
  }

  const a = input.arbeitsdienst;
  if (a) {
    const offen = a.positionen.filter((z) => !z.schon_abgerechnet);
    if (offen.length > 0) {
      const zahlen = offen.filter((z) => z.amount_cents > 0);
      const summe = zahlen.reduce((s, z) => s + z.amount_cents, 0);
      liste.push({
        key: `arbeitsdienst-${a.jahr}`,
        art: "work_duty",
        marke: { text: "Arbeitsdienst", ton: "grau" },
        titel: `Arbeitsdienst ${a.jahr}`,
        mitglieder: zahlen.length,
        summeCents: summe,
        umfang: zahlen.length > 0
          ? `${mitgliederText(zahlen.length)} · ${formatCents(summe)}`
          : "keine fehlenden Stunden",
        knopf: `Arbeitsdienst ${a.jahr} abrechnen`,
        jahr: a.jahr,
      });
    }
  }

  return liste;
}

// ---------------------------------------------------------------------------
// Spalte 2: Bereit zum Einzug
// ---------------------------------------------------------------------------

export interface BereitZumEinzug {
  key: string;
  titel: string;
  /** „6 Forderungen · 60,00 €“ */
  umfang: string;
  ruecklaeufer: boolean;
  /** Einzug vorbereiten mit dieser Gruppe vorgewählt */
  href: string;
}

/**
 * Die offenen Forderungen je Gruppe (einzug_gruppen), Rückläufer zuerst.
 * Sonst bleibt die Reihenfolge der Datenbank.
 */
export function bereitZumEinzug(
  gruppen: readonly (EinzugGruppe & { anzahl: number; summe_cents: number })[],
): BereitZumEinzug[] {
  return gruppen
    .filter((g) => g.anzahl > 0)
    .map((g, i) => ({ g, i }))
    .sort((x, y) => Number(y.g.ruecklaeufer) - Number(x.g.ruecklaeufer) || x.i - y.i)
    .map(({ g }) => {
      const schluessel = einzugGruppeSchluessel(g);
      return {
        key: schluessel,
        titel: einzugGruppeTitel(g),
        umfang: `${g.anzahl} ${g.anzahl === 1 ? "Forderung" : "Forderungen"} · ${formatCents(g.summe_cents)}`,
        ruecklaeufer: g.ruecklaeufer,
        href: `/admin/finanzen/einzuege/neu?gruppe=${encodeURIComponent(schluessel)}`,
      };
    });
}

// ---------------------------------------------------------------------------
// Spalte 3: Im Einzug
// ---------------------------------------------------------------------------

export interface ImEinzugKarte {
  stand: EinzugStand;
  /** Wie viele der vier Stände erreicht sind, 0 bei einem leeren Einzug */
  erreicht: number;
  /** „Stand 2 von 4 · Bankdatei erzeugt“ */
  standText: string;
  /** „Als Nächstes: Im Onlinebanking einreichen“ oder null */
  naechsterText: string | null;
}

/** Ein laufender Einzug als Karte: Balken, erreichter Stand, nächster Schritt. */
export function imEinzugKarte(input: {
  status: DebitBatchStatus;
  collection_date: string;
  item_count: number;
  zurueck: number;
  today: string;
}): ImEinzugKarte {
  const stand = einzugStand({
    status: input.status,
    collectionDate: input.collection_date,
    itemCount: input.item_count,
    returned: input.zurueck,
    today: input.today,
  });
  const erreicht = stand.schritte.filter((s) => s.state === "erledigt").length;
  return {
    stand,
    erreicht,
    standText: erreicht === 0 ? stand.label : `Stand ${erreicht} von 4 · ${stand.label}`,
    naechsterText: stand.naechster ? `Als Nächstes: ${stand.naechster.titel}` : null,
  };
}
