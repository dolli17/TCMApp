/**
 * Verwaltung: was heute zu tun ist (Entwurf AdminUebersicht,
 * docs/design/clubhaus). Den Stand eines Einzugs rechnet einzug.ts.
 *
 * Reine Darstellung. Ob eine Forderung eingezogen werden darf, entscheidet
 * weiter die Datenbank - keine Frist wird nachgerechnet.
 */

import { formatCents } from "./money";

export type DebitBatchStatus = "draft" | "generated" | "submitted" | "completed";

/** "2026-10-12" -> "12.10.2026" - ohne Date, also ohne Zeitzonenfalle. */
export function isoDateLabel(iso: string): string {
  const [j, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.${j}`;
}

// ---------------------------------------------------------------------------
// Heute zu tun
// ---------------------------------------------------------------------------

export interface AdminTodoInput {
  /** Heute in Berlin, ISO (YYYY-MM-DD) */
  today: string;
  openApplications: number;
  /**
   * Angekuendigte Forderungen, die in keinem Einzug stecken (aus der alten
   * Kasse, in der Ankuendigung und Lauf getrennt waren), oder null
   */
  notice: {
    count: number;
    totalCents: number;
    /** Der spaeteste angekuendigte Faelligkeitstag, ISO */
    dueDate: string;
    /** Wie die Gruppen heissen, etwa "Jahresbeiträge 2026" */
    groups: string[];
  } | null;
  /** Der juengste noch nicht abgeschlossene Lastschriftlauf */
  batchStatus: DebitBatchStatus | null;
  /** Wohin "Lauf ansehen" fuehrt */
  batchHref: string;
  /** Zurueckgebuchte Forderungen, die noch offen sind */
  returnedCharges: number;
  /** Getraenkemonate, die noch offen sind (auch der laufende) */
  openDrinkMonths: { year: number; month: number }[];
  /**
   * Getraenkemonate, die geschlossen, aber noch nicht abgerechnet sind
   * (Altfall aus der Zeit der zwei Schritte, TCM-66)
   */
  closedDrinkMonths?: { year: number; month: number }[];
  /**
   * Genauer als die Zahlen oben (Board VwEingang): wer zurückgebucht wurde,
   * seit wann der älteste Antrag wartet, was im Einzug steckt, was im
   * Getränkemonat entnommen wurde. Fehlt etwas, bleibt der allgemeine Satz.
   */
  details?: {
    returnedNames?: string[];
    returnedTotalCents?: number;
    oldestApplicationDays?: number;
    batch?: { collectionDate: string; count: number; totalCents: number };
    drinkMonths?: { year: number; month: number; entries: number; members?: number; totalCents?: number }[];
  };
}

/** "Tim Wagner und Eva Schulz", ab drei Namen "Tim Wagner, Eva Schulz und 3 weiteren" */
function namenListe(namen: string[]): string {
  if (namen.length <= 2) return namen.join(" und ");
  return `${namen.slice(0, 2).join(", ")} und ${namen.length - 2} weiteren`;
}

/** "15.12." */
function tagMonat(iso: string): string {
  const [, m, t] = iso.slice(0, 10).split("-");
  return `${t}.${m}.`;
}

export interface AdminTodo {
  key: string;
  title: string;
  text: string;
  action: string;
  href: string;
  /** true = es muss jemand handeln; false = nur zur Kenntnis */
  urgent: boolean;
}

const MONATE = [
  "Januar", "Februar", "März", "April", "Mai", "Juni",
  "Juli", "August", "September", "Oktober", "November", "Dezember",
];

/** Wie viele Tage vor Monatsende der laufende Getraenkemonat erwaehnt wird */
export const DRINK_MONTH_NOTICE_DAYS = 3;

/**
 * Nur echte offene Punkte, je mit einem Ziel. Was zu handeln ist, steht
 * vorn; was nur zur Kenntnis ist, danach. Leer heisst: alles erledigt.
 */
/** Der Getränkemonat in der Kasse, mit offenem Blatt für seinen nächsten Schritt. */
export function getraenkemonatHref(p: { year: number; month: number }): string {
  return `/admin/finanzen?abschnitt=uebersicht&monat=${p.year}-${String(p.month).padStart(2, "0")}`;
}

export function adminTodos(input: AdminTodoInput): AdminTodo[] {
  const { today } = input;
  const [jahr, monat, tag] = today.split("-").map(Number) as [number, number, number];
  const liste: AdminTodo[] = [];

  if (input.openApplications > 0) {
    const n = input.openApplications;
    liste.push({
      key: "antraege",
      title: n === 1 ? "1 Mitgliedsantrag" : `${n} Mitgliedsanträge`,
      text: input.details?.oldestApplicationDays !== undefined
        ? input.details.oldestApplicationDays === 0
          ? "Der älteste ist von heute."
          : `Ältester seit ${input.details.oldestApplicationDays} ${input.details.oldestApplicationDays === 1 ? "Tag" : "Tagen"} offen`
        : "Prüfen, Mitgliedschaft zuordnen, Zugang anlegen.",
      action: "Anträge prüfen",
      href: "/admin/mitglieder/antraege",
      urgent: true,
    });
  }

  if (input.returnedCharges > 0) {
    const n = input.returnedCharges;
    liste.push({
      key: "ruecklaeufer",
      title: n === 1 ? "1 Rückläufer offen" : `${n} Rückläufer offen`,
      text: input.details?.returnedNames?.length
        ? `Lastschriften von ${namenListe(input.details.returnedNames)} kamen zurück`
          + (input.details.returnedTotalCents !== undefined ? ` · ${formatCents(input.details.returnedTotalCents)}` : "")
        : "Zurückgebuchte Lastschriften ansehen; sie kommen in den nächsten Einzug.",
      action: "Rückläufer ansehen",
      href: "/admin/finanzen?abschnitt=forderungen&stand=returned",
      urgent: true,
    });
  }

  // Ein vergangener Monat wird in einem Schritt geschlossen und abgerechnet
  // (TCM-66). Ein schon geschlossener Monat gehoert genauso auf die Liste;
  // frueher fiel er heraus, weil hier nur offene Monate ankamen.
  const vorbei = [
    ...input.openDrinkMonths.filter((p) => p.year * 12 + p.month < jahr * 12 + monat),
    ...(input.closedDrinkMonths ?? []),
  ].sort((a, b) => a.year * 12 + a.month - (b.year * 12 + b.month));
  for (const p of vorbei) {
    const name = MONATE[p.month - 1];
    const d = input.details?.drinkMonths?.find((x) => x.year === p.year && x.month === p.month);
    liste.push({
      key: `getraenke-${p.year}-${p.month}`,
      title: `Getränkemonat ${name} abrechnen`,
      text: d
        ? [
            `${d.entries} ${d.entries === 1 ? "Entnahme" : "Entnahmen"}${d.members !== undefined ? ` von ${d.members} ${d.members === 1 ? "Mitglied" : "Mitgliedern"}` : ""}`,
            d.totalCents !== undefined ? formatCents(d.totalCents) : null,
          ].filter(Boolean).join(" · ")
        : "Der Monat ist vorbei. Abrechnen macht daraus die Forderungen, damit sie in den Einzug können.",
      action: `${name} abrechnen`,
      href: getraenkemonatHref(p),
      urgent: true,
    });
  }

  // Nach der Ankuendigung ist sofort etwas zu tun: Lauf und Datei duerfen
  // vor Ablauf der Frist entstehen, die Bank bucht erst am angekuendigten Tag
  // ab. Frueher stand hier "Bis dahin ist nichts zu tun", und nach Ablauf der
  // Frist verschwand der Punkt ganz, obwohl noch nichts eingezogen war.
  if (input.batchStatus === "draft") {
    liste.push({
      key: "lauf-datei",
      title: input.details?.batch
        ? `Einzug am ${Number(input.details.batch.collectionDate.slice(8, 10))}. ${MONATE[Number(input.details.batch.collectionDate.slice(5, 7)) - 1]} prüfen`
        : "Einzug: Bankdatei erzeugen",
      text: input.details?.batch
        ? `Abbuchung am ${tagMonat(input.details.batch.collectionDate)} · ${input.details.batch.count} ${input.details.batch.count === 1 ? "Lastschrift" : "Lastschriften"} · ${formatCents(input.details.batch.totalCents)}`
        : "Die Bankdatei kannst du schon jetzt erzeugen und einreichen. Abgebucht wird erst am Abbuchungstag.",
      action: "Zum Einzug",
      href: input.batchHref,
      urgent: true,
    });
  } else if (input.batchStatus === "generated") {
    liste.push({
      key: "lauf-einreichen",
      title: "Bankdatei einreichen",
      text: "Die Bankdatei im Onlinebanking hochladen und danach im Einzug vermerken.",
      action: "Zum Einzug",
      href: input.batchHref,
      urgent: true,
    });
  } else if (input.notice) {
    const { count, totalCents, dueDate, groups } = input.notice;
    liste.push({
      key: "ankuendigung",
      title: `${count === 1 ? "1 angekündigte Forderung" : `${count} angekündigte Forderungen`} ohne Einzug`,
      text: `${groups.join(", ")}: ${formatCents(totalCents)}, angekündigt zum ${isoDateLabel(dueDate)}, aber in keinem Einzug – abgebucht wird so nichts. Ein neuer Einzug kündigt sie mit seinem Abbuchungstag erneut an.`,
      action: "Einzug vorbereiten",
      href: "/admin/finanzen/einzuege/neu",
      urgent: true,
    });
  }

  const letzter = new Date(Date.UTC(jahr, monat, 0)).getUTCDate();
  const laufend = input.openDrinkMonths.some((p) => p.year === jahr && p.month === monat);
  if (laufend && letzter - tag < DRINK_MONTH_NOTICE_DAYS) {
    liste.push({
      key: "getraenkemonat",
      title: `Getränkemonat ${MONATE[monat - 1]}`,
      text: `Endet am ${String(letzter).padStart(2, "0")}.${String(monat).padStart(2, "0")}. Danach wird die Abrechnung erzeugt.`,
      action: "Zur Getränkeabrechnung",
      href: "/admin/finanzen?abschnitt=uebersicht",
      urgent: false,
    });
  }

  return liste;
}

// ---------------------------------------------------------------------------
// Mitgliedschaft
// ---------------------------------------------------------------------------

export type MemberCategory = "aktiv" | "jugend" | "passiv";

/**
 * Die Beitragsarten eines Jahres grob eingeordnet, fuer die Filter der
 * Mitgliederliste. Beitragsarten legt der Vorstand selbst an; eingeordnet wird
 * deshalb nach Code und Name, nicht nach einer festen Liste. Hat jemand
 * mehrere (etwa Beitrag und Pfand), gewinnt passiv vor Jugend vor aktiv.
 */
export function memberCategory(fees: readonly { code: string; name: string }[]): MemberCategory | null {
  if (fees.length === 0) return null;
  const text = fees.map((f) => `${f.code} ${f.name}`).join(" ").toLowerCase();
  if (/passiv/.test(text)) return "passiv";
  if (/jugend|kind/.test(text)) return "jugend";
  return "aktiv";
}
