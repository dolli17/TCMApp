/**
 * Aufbereitung fuer die Startseite
 *
 * Reine Funktionen, die App und Web gleich brauchen: welche Termine noch
 * kommen, wie ein Termin ueberschrieben wird, wie alt eine Nachricht ist, was
 * im Monat an Getraenken aufgelaufen ist und wie eine Belegung auf der kleinen
 * Zeitleiste liegt. Gerechnet wird in Europe/Berlin, wie ueberall.
 */

import { minutesOf } from "./booking";

const BERLIN = "Europe/Berlin";
const tagFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN });
const wochentagLang = new Intl.DateTimeFormat("de-DE", { weekday: "long", timeZone: BERLIN });
const wochentagKurz = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: BERLIN });
/** "30.09." - der Schlusspunkt kommt von Intl selbst */
const tagMonat = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: BERLIN });

/** "2026-09-28" fuer diesen Zeitpunkt in Berlin */
export function berlinDay(zeit: Date): string {
  return tagFormat.format(zeit);
}

/** Abstand in Kalendertagen (Berlin) von a nach b */
function tageZwischen(a: Date, b: Date): number {
  const tag = (d: Date) => Date.parse(berlinDay(d) + "T00:00:00Z");
  return Math.round((tag(b) - tag(a)) / 86_400_000);
}

/** Wochentag ohne den Punkt, den Intl anhaengt: "Mi" statt "Mi." */
function kurzerWochentag(zeit: Date): string {
  return wochentagKurz.format(zeit).replace(".", "");
}

/** Termine, die noch nicht vorbei sind, der naechste zuerst. */
export function upcomingBookings<T extends { beginn: string; ende: string }>(
  termine: readonly T[],
  now: Date = new Date(),
): T[] {
  return termine
    .filter((t) => new Date(t.ende).getTime() > now.getTime())
    .slice()
    .sort((a, b) => a.beginn.localeCompare(b.beginn));
}

/** Wessen Termin: die Person aus dem Kreis (sie selbst oder ein Vertretener). */
export interface TerminPerson {
  id: string;
  vorname: string;
  /** Die angemeldete Person selbst: dann steht kein Name am Termin. */
  selbst: boolean;
}

/**
 * Die kommenden Termine des ganzen Kreises (Teil 21, W13): der angemeldeten
 * Person und aller, die sie vertritt. Jede Liste kommt aus einem eigenen
 * Aufruf mit dem Kopf der Person. Ein Termin, den mehrere aus dem Kreis
 * teilen, steht einmal da, bei der ersten Person in der Reihenfolge der
 * Listen (die eigene zuerst); die anderen stehen in `auch`.
 */
export function termineImKreis<T extends { beginn: string; ende: string }>(
  listen: readonly { person: TerminPerson; termine: readonly T[] }[],
  schluessel: (t: T) => string,
  now: Date = new Date(),
): (T & { person: TerminPerson; auch: TerminPerson[] })[] {
  const nachSchluessel = new Map<string, T & { person: TerminPerson; auch: TerminPerson[] }>();
  for (const { person, termine } of listen) {
    for (const t of upcomingBookings(termine, now)) {
      const k = schluessel(t);
      const schon = nachSchluessel.get(k);
      if (schon) {
        if (schon.person.id !== person.id && !schon.auch.some((p) => p.id === person.id)) schon.auch.push(person);
      } else {
        nachSchluessel.set(k, { ...t, person, auch: [] });
      }
    }
  }
  return [...nachSchluessel.values()].sort((a, b) => a.beginn.localeCompare(b.beginn));
}

/** Die Namen am Termin: leer, wenn er nur die eigene Person betrifft. */
export function terminNamen(t: { person: TerminPerson; auch: readonly TerminPerson[] }): string | null {
  const andere = [t.person, ...t.auch].filter((p) => !p.selbst).map((p) => p.vorname);
  return andere.length > 0 ? andere.join(", ") : null;
}

/**
 * Die Marke einer Veranstaltung, zu der Vertretene angemeldet sind (Teil 23,
 * Z-d): je Person der Vorname, bei Warteliste mit Zusatz, in der Reihenfolge
 * der Liste: "Kai (Warteliste), Lina". Wortlaut wie Android
 * (HomeLogik.eventFuerText).
 */
export function eventFuerText(fuer: readonly { vorname: string; stand: string | null | undefined }[]): string {
  return fuer.map((p) => (p.stand === "wartend" ? `${p.vorname} (Warteliste)` : p.vorname)).join(", ");
}

/**
 * Die Zeile ueber der Uhrzeit einer Terminkarte.
 *
 * Heute: wie lange noch ("Heute · in 3 Stunden", "Heute · läuft gerade").
 * Morgen: "Morgen". Danach Wochentag und Datum: "Mittwoch · 30.09.".
 */
export function bookingKicker(beginn: string, ende: string, now: Date = new Date()): string {
  const start = new Date(beginn);
  const tage = tageZwischen(now, start);

  if (tage <= 0) {
    if (start.getTime() <= now.getTime()) {
      return new Date(ende).getTime() > now.getTime() ? "Heute · läuft gerade" : "Heute";
    }
    const minuten = Math.round((start.getTime() - now.getTime()) / 60_000);
    if (minuten < 60) return `Heute · in ${minuten} ${minuten === 1 ? "Minute" : "Minuten"}`;
    const stunden = Math.round(minuten / 60);
    return `Heute · in ${stunden} ${stunden === 1 ? "Stunde" : "Stunden"}`;
  }
  if (tage === 1) return "Morgen";
  return `${wochentagLang.format(start)} · ${tagMonat.format(start)}`;
}

/** Der Tag eines Termins in Worten: "Heute", "Morgen", "Donnerstag, 01.10." */
export function dayLabel(beginn: string, now: Date = new Date()): string {
  const start = new Date(beginn);
  const tage = tageZwischen(now, start);
  if (tage === 0) return "Heute";
  if (tage === 1) return "Morgen";
  return `${wochentagLang.format(start)}, ${tagMonat.format(start)}`;
}

/** Kurzer Tag fuer die Datumsmarke eines offenen Spiels: "HEUTE", "MORGEN", "MI". */
export function dayTag(beginn: string, now: Date = new Date()): string {
  const tage = tageZwischen(now, new Date(beginn));
  if (tage <= 0) return "HEUTE";
  if (tage === 1) return "MORGEN";
  return kurzerWochentag(new Date(beginn)).toUpperCase();
}

/**
 * Wie alt ist eine Nachricht? "gerade eben", "vor 5 Min.", "vor 2 Std.",
 * "gestern", innerhalb einer Woche der Wochentag ("Sa"), danach das Datum.
 */
export function relativeTimeLabel(iso: string, now: Date = new Date()): string {
  const zeit = new Date(iso);
  const minuten = Math.floor((now.getTime() - zeit.getTime()) / 60_000);
  const tage = tageZwischen(zeit, now);

  if (tage <= 0) {
    if (minuten < 1) return "gerade eben";
    if (minuten < 60) return `vor ${minuten} Min.`;
    return `vor ${Math.floor(minuten / 60)} Std.`;
  }
  if (tage === 1) return "gestern";
  if (tage < 7) return kurzerWochentag(zeit);
  return tagMonat.format(zeit);
}

/** So viele Tage bleibt eine gelesene Nachricht auf der Startseite stehen. */
export const NEUIGKEITEN_TAGE = 7;

/**
 * Was die Startseite unter "Neuigkeiten" zeigt: Ungelesenes, egal wie alt,
 * und Gelesenes der letzten sieben Tage, hoechstens `max` Stueck. Die
 * Reihenfolge bleibt die der Liste (meine_benachrichtigungen: ungelesen
 * zuerst, dann die neuesten). Glocke und Nachrichtenliste zeigen weiter alles.
 */
export function startseitenNeuigkeiten<T extends { gelesen_am: string | null; angelegt_am: string }>(
  liste: readonly T[],
  now: Date = new Date(),
  max = 3,
): T[] {
  const grenze = now.getTime() - NEUIGKEITEN_TAGE * 86_400_000;
  return liste
    .filter((n) => n.gelesen_am === null || new Date(n.angelegt_am).getTime() >= grenze)
    .slice(0, max);
}

/** Summe der Getraenke, die nicht zurueckgenommen wurden (Zeilen aus meine_entnahmen). */
export function sumOpenDrinks(
  kaeufe: readonly { summe_cent: number | null; storniert_am: string | null }[],
): number {
  return kaeufe.reduce((s, k) => s + (k.storniert_am ? 0 : (k.summe_cent ?? 0)), 0);
}

export type TimelineKind = "belegt" | "eigen" | "sucht" | "serie" | "gesperrt";

/** Was eine Belegung ausmacht, soweit es fuer ihre Einordnung zaehlt. */
export interface OccupancyFlags {
  /** Enum belegungssorte: "buchung" oder "sperrung" */
  sorte?: string | null;
  /** Ich bin der Bucher (tagesplan.ist_eigene) */
  ist_eigene?: boolean | null;
  /** Als Mitspieler eingetragen (tagesplan.bin_dabei) */
  bin_dabei?: boolean | null;
  sucht_mitspieler?: boolean | null;
  frei?: number | null;
  serie_id?: string | null;
}

/**
 * Die Art einer Belegung nach der Statustabelle im Handoff. Die Reihenfolge
 * zaehlt: Serientermine (Training) legt die Datenbank als sorte = "sperrung"
 * mit serie_id an - die Serie muss deshalb vor der Sperrung stehen, sonst
 * sieht jedes Training aus wie eine Sperrung. Eine Sperrung ist nie "eigen",
 * und eine eigene Buchung, die Mitspieler sucht, bleibt fuer den Bucher
 * "eigen". Wer sich in ein Spiel eingetragen hat, spielt mit: auch das ist
 * "eigen", nicht "belegt" oder "sucht".
 */
export function occupancyKind(b: OccupancyFlags): TimelineKind {
  if (b.serie_id) return "serie";
  if (b.sorte === "sperrung") return "gesperrt";
  if (b.ist_eigene || b.bin_dabei) return "eigen";
  if (b.sucht_mitspieler && (b.frei ?? 0) > 0) return "sucht";
  return "belegt";
}

/** Was im Plan statt des Namens steht, wenn der Betrachter ihn nicht sieht (TCM-120). */
export const NAMEN_VERBORGEN_TEXT = "Gebucht";

/**
 * Sind die Namen dieses Plan-Eintrags verborgen? Ist die Einstellung
 * buchung.namen_sichtbar aus, liefert tagesplan eine fremde Buchung ohne
 * bucher_id und bucher_name, mit leeren spieler, spieler_ids und gaeste. Sonst
 * hat jede Buchung einen Bucher (Regel der Tabelle), eine Sperrung nie.
 * Dann zeigt der Plan NAMEN_VERBORGEN_TEXT statt eines Namens, und niemand
 * darf aus den leeren Feldern schliessen, dass keiner mitspielt.
 *
 * Steht ein Name da, ist nichts verborgen, auch wenn der Aufrufer bucher_id
 * nicht mitgibt.
 */
export function namenVerborgen(b: {
  sorte?: string | null;
  bucher_id?: string | null;
  bucher_name?: string | null;
}): boolean {
  return b.sorte === "buchung" && !b.bucher_id && !b.bucher_name?.trim();
}

/**
 * Kategorie und Grund einer Sperrung. Die Kategorie ist der Name der
 * Belegungsart ("Platzpflege", "Verbandsspiel", tagesplan.art_name), der Grund
 * ist der freiwillige Titel und fehlt dann. Im Plan steht die Kategorie oben,
 * der Grund darunter - in App und Web gleich.
 */
export function blockingLabel(b: { titel?: string | null; art_name?: string | null }): {
  kategorie: string;
  grund: string | null;
} {
  return { kategorie: b.art_name?.trim() || "Gesperrt", grund: b.titel?.trim() || null };
}

export interface TimelineSegment {
  /** Anteil vom linken Rand, 0 bis 100 */
  left: number;
  /** Breite, 0 bis 100 */
  width: number;
  art: TimelineKind;
}

/**
 * Wo eine Belegung auf der Zeitleiste von Oeffnung bis Schluss liegt, in
 * Prozent - fuer die Zeitleisten der Plaetze. Die Art folgt der Statustabelle
 * im Handoff: Sperrung, Serie (Training), eigene Buchung, Mitspieler gesucht,
 * sonst belegt. Serie und Sperrung sehen verschieden aus - die Serie
 * schraffiert, die Sperrung flach.
 */
export function timelineSegments(
  belegungen: readonly ({ beginn: string; ende: string } & OccupancyFlags)[],
  openingMinutes: number,
  closingMinutes: number,
): TimelineSegment[] {
  const spanne = closingMinutes - openingMinutes;
  if (spanne <= 0) return [];

  return belegungen.flatMap((b) => {
    const von = Math.max(openingMinutes, minutesOf(b.beginn));
    const bis = Math.min(closingMinutes, minutesOf(b.ende));
    if (bis <= von) return [];

    return [{
      left: ((von - openingMinutes) / spanne) * 100,
      width: ((bis - von) / spanne) * 100,
      art: occupancyKind(b),
    }];
  });
}

/** Position einer Minute auf derselben Zeitleiste, in Prozent (0 bis 100). */
export function timelinePosition(minute: number, openingMinutes: number, closingMinutes: number): number {
  const spanne = closingMinutes - openingMinutes;
  if (spanne <= 0) return 0;
  return Math.min(100, Math.max(0, ((minute - openingMinutes) / spanne) * 100));
}
