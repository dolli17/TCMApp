import { partnerFilterAusEingabe, partnerFilterAusZeile } from "@tcm/core";
import type { Belegung } from "@/components/Belegungsplan";

const ZONE = "Europe/Berlin";
const TAG = new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, day: "numeric", month: "numeric" });
const UHR = new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, hour: "2-digit", minute: "2-digit" });

/** „Platz 3“, „Plätze 1–3“ bei lückenloser Folge, sonst „Plätze 1, 4, 6“ */
export function plaetzeText(namen: string[]): string {
  if (namen.length === 1) return namen[0]!;
  const nummern = namen.map((n) => Number(n.replace(/\D+/g, "")));
  const folge = nummern.every((n, i) => Number.isFinite(n) && n > 0 && (i === 0 || n === nummern[i - 1]! + 1));
  return folge ? `Plätze ${nummern[0]}–${nummern[nummern.length - 1]}` : `Plätze ${nummern.every((n) => n > 0) ? nummern.join(", ") : namen.join(", ")}`;
}

/** „Platz 3 am 2.1. um 18:00“: So beginnt jede Meldung aus dem Plan, denn sie kommt oft an, wenn dort etwas anderes steht. */
export const ort = (plaetze: string[], beginn: Date) => `${plaetzeText(plaetze)} am ${TAG.format(beginn)} um ${UHR.format(beginn)}`;

/** Steht im Plan genau die Buchung aus diesem Formular? Eine mit anderen Mitspielern oder anderer Suche ist nicht der Versuch von eben. */
export function istGebucht(fd: FormData) {
  const text = (name: string) => String(fd.get(name) ?? ""), alle = (name: string) => fd.getAll(name).map(String).sort();
  const suche = partnerFilterAusEingabe(text("lkVon"), text("lkBis"), text("partnerFuer"));
  const angaben = JSON.stringify([
    text("courtId"), Date.parse(text("startsAt")), text("bookingType"), alle("mitspieler"), alle("gast"), text("partnerWanted") === "1" && suche.ok && suche.filter,
  ]);
  return (b: Belegung) => b.ist_eigene && angaben === JSON.stringify([
    b.platz_id, Date.parse(b.beginn), b.art_schluessel, [...b.spieler_ids].sort(), [...b.gaeste].sort(), b.sucht_mitspieler && partnerFilterAusZeile(b),
  ]);
}

/** Ist es eine Sperrung mit genau diesen Angaben? Ein Serientermin ist keine, auch wenn er gleich heißt. */
export const istGesperrt = (a: { platzIds: string[]; von: string; bis: string; artSchluessel: string; grund: string }) => (b: Belegung) =>
  b.sorte === "sperrung" && !b.serie_id && a.platzIds.includes(b.platz_id) && b.art_schluessel === a.artSchluessel
  && (b.titel ?? "") === a.grund.trim() && Date.parse(b.beginn) === Date.parse(a.von) && Date.parse(b.ende) === Date.parse(a.bis);

/** Zeigt der Plan, dass es geklappt hat? Beim Sperren mehrerer Plätze erst, wenn jeder davon dasteht (`anzahl`). */
export const imPlan = (a: { steht?: (b: Belegung) => boolean; anzahl?: number }, plan: Belegung[] = []) =>
  !!a.steht && plan.filter(a.steht).length >= (a.anzahl ?? 1);
