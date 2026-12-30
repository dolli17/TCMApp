/**
 * Buchungsregeln fuer die Oberflaeche
 *
 * WICHTIG: Das hier ist keine Absicherung. Durchgesetzt werden die Regeln
 * ausschliesslich in public.buchung_anlegen - es gibt bewusst kein
 * Schreibrecht auf belegungen, an dem ein Client vorbeikommen koennte.
 *
 * Diese Funktionen dienen nur dazu, belegte oder unzulaessige Slots gar nicht
 * erst anklickbar zu machen und dem Mitglied den Grund zu nennen, bevor es
 * absendet. Weicht das Ergebnis von der Datenbank ab, gilt die Datenbank.
 */

import type { MitNull, RpcZeile } from "./rpc-zeilen";

/**
 * Zeile von sperrungen_uebersicht(p_bis) (Teil 21, S10): eine Sperrung über
 * einen oder mehrere Plätze, ohne Serientermine, ab jetzt bis p_bis.
 * ids, platz_ids und plaetze gehören paarweise zusammen.
 */
export type SperrungZeile = MitNull<RpcZeile<"sperrungen_uebersicht">, "titel">;

/** Zeile von belegungsarten_uebersicht() (Teil 21, S10): alle Arten, auch stillgelegte. */
export type BelegungsartZeile = MitNull<
  RpcZeile<"belegungsarten_uebersicht">,
  "dauer_minuten" | "min_spieler" | "max_spieler" | "mitspieler_pflicht" | "zaehlt_kontingent"
>;

export interface BookingRules {
  maxOpenBookings: number;
  leadDays: number;
  openingTime: string; // "08:00"
  closingTime: string; // "21:00"
  slotMinutes: number;
  /** Wie lange eine Zeile im Plan dauert (buchung.anzeige_minuten) */
  anzeigeMinuten: number;
  /** Gastgebuehr je Gast in Cent, Hinweis beim Buchen (buchung.gastgebuehr_cent) */
  gastgebuehrCent: number;
}

/** "08:00:00" oder "08:00" -> "08:00"; alles andere ergibt "". */
function uhrzeitLesen(wert: unknown): string {
  if (typeof wert !== "string") return "";
  const treffer = /^(\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?$/.exec(wert.trim());
  return treffer ? `${treffer[1]}:${treffer[2]}` : "";
}

function ganzzahlLesen(wert: unknown): number {
  return typeof wert === "number" && Number.isInteger(wert) ? wert : 0;
}

/**
 * Die Zeile von buchungsregeln() als BookingRules. Die RPC liefert eine
 * Tabelle mit einer Zeile (max_offen, vorlauf_tage, oeffnung, schluss,
 * raster_minuten, anzeige_minuten, gastgebuehr_cent); die Uhrzeiten kommen
 * als "HH:MM:SS". Wirft nie: Fehlt die Zeile, ergibt das null. Fehlt ein
 * Feld oder hat es den falschen Typ, steht 0 bzw. "" da.
 */
export function buchungsregelnLesen(json: unknown): BookingRules | null {
  const zeile = Array.isArray(json) ? json[0] : json;
  if (zeile === null || typeof zeile !== "object" || Array.isArray(zeile)) return null;
  const z = zeile as Record<string, unknown>;
  return {
    maxOpenBookings: ganzzahlLesen(z.max_offen),
    leadDays: ganzzahlLesen(z.vorlauf_tage),
    openingTime: uhrzeitLesen(z.oeffnung),
    closingTime: uhrzeitLesen(z.schluss),
    slotMinutes: ganzzahlLesen(z.raster_minuten),
    anzeigeMinuten: ganzzahlLesen(z.anzeige_minuten),
    gastgebuehrCent: ganzzahlLesen(z.gastgebuehr_cent),
  };
}

export interface BookingTypeInfo {
  code: string;
  name: string;
  durationMinutes: number;
  minPlayers: number;
  maxPlayers: number;
  requiresPartner: boolean;
}

/** Eine Zeile aus belegungsarten_aktiv('buchung'), wie Web und App sie laden. */
export interface BookingTypeRow {
  schluessel: string;
  name: string;
  dauer_minuten: number;
  min_spieler: number;
  max_spieler: number;
  mitspieler_pflicht: boolean;
}

export function bookingTypeInfo(row: BookingTypeRow): BookingTypeInfo {
  return {
    code: row.schluessel,
    name: row.name,
    durationMinutes: row.dauer_minuten,
    minPlayers: row.min_spieler,
    maxPlayers: row.max_spieler,
    requiresPartner: row.mitspieler_pflicht,
  };
}

export type BookingCheck =
  | { ok: true }
  | { ok: false; reason: string };

/** "08:30" → 510. */
export function timeToMinutes(value: string): number {
  const [h, m] = value.split(":").map(Number);
  return (h ?? 0) * 60 + (m ?? 0);
}

/** 510 → "08:30". */
export function minutesToTime(minutes: number): string {
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`;
}

const berlinDatumUndZeit = new Intl.DateTimeFormat("en-GB", {
  timeZone: "Europe/Berlin",
  hour12: false,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
});

/** Uhrzeit in Minuten seit Mitternacht, gerechnet in Europe/Berlin. */
export function localMinutes(date: Date): number {
  const minuten = Math.floor(date.getTime() / 60_000) + berlinOffsetMinutes(date);
  // Vor 1970 sind die Minuten negativ, der Rest soll es nicht sein.
  return ((minuten % 1440) + 1440) % 1440;
}

/** Dasselbe für einen ISO-Zeitstempel aus der Datenbank. */
export function minutesOf(iso: string): number {
  return localMinutes(new Date(iso));
}

// Der Platzplan prüft jeden möglichen Beginn auf jedem Platz und fragt dabei
// tausendfach nach denselben Stunden. Der Kern läuft auch dauerhaft im
// Webserver, deshalb ist der Merker begrenzt.
const versatzJeStunde = new Map<number, number>();
const VERSATZ_HOECHSTENS = 1000;

/**
 * Wie weit liegt die Berliner Wanduhr zu diesem Zeitpunkt vor UTC?
 *
 * Gemerkt je UTC-Stunde: umgestellt wird immer zur vollen UTC-Stunde, der
 * Versatz gilt also für die ganze Stunde (seit 1893, davor galt Ortszeit).
 */
function berlinOffsetMinutes(at: Date): number {
  const stunde = Math.floor(at.getTime() / 3_600_000);
  let versatz = versatzJeStunde.get(stunde);
  if (versatz === undefined) {
    versatz = berlinOffsetBestimmen(new Date(stunde * 3_600_000));
    if (versatzJeStunde.size >= VERSATZ_HOECHSTENS) versatzJeStunde.clear();
    versatzJeStunde.set(stunde, versatz);
  }
  return versatz;
}

/**
 * Der Versatz ohne Merker: im Winter 60 Minuten, im Sommer 120. Ermittelt wird
 * er, indem dieselbe Sekunde einmal in Berliner Zeit ausgelesen und wieder als
 * UTC gelesen wird – die Differenz ist der Versatz.
 */
function berlinOffsetBestimmen(at: Date): number {
  const parts = berlinDatumUndZeit.formatToParts(at);

  const teil = (name: string) => Number(parts.find((p) => p.type === name)?.value ?? "0");
  // 24 statt 0 kommt bei Mitternacht vor, je nach Laufzeitumgebung.
  const stunde = teil("hour") % 24;

  const alsWaereBerlinUtc = Date.UTC(
    teil("year"),
    teil("month") - 1,
    teil("day"),
    stunde,
    teil("minute"),
    teil("second"),
  );

  return Math.round((alsWaereBerlinUtc - at.getTime()) / 60_000);
}

/**
 * Aus Tag und Uhrzeit den echten Zeitpunkt machen – in Europe/Berlin, nicht in
 * der Zeitzone des Geräts.
 *
 * Das ist der Weg zurück zu `minutesOf`. Ohne ihn schickt ein Telefon, das auf
 * einer anderen Zeitzone steht, eine um Stunden verschobene Startzeit an die
 * Datenbank – die Regeln dort rechnen in Berliner Zeit, und die Buchung landet
 * an der falschen Stelle oder wird grundlos abgewiesen.
 *
 * Der Versatz wird zweimal bestimmt: einmal grob aus der als UTC gelesenen
 * Zeit, dann noch einmal mit dem so gewonnenen Zeitpunkt. Nur dadurch stimmt
 * auch die Stunde nach einer Zeitumstellung. In der Stunde, die es zweimal
 * gibt, entscheidet sich das Ergebnis für die erste – Buchungen laufen von 8
 * bis 21 Uhr, der Sprung liegt um 3 Uhr nachts.
 */
export function berlinTime(dayIso: string, minutes: number): Date {
  const [jahr, monat, tag] = dayIso.split("-").map(Number);
  const stunde = Math.floor(minutes / 60);
  const minute = minutes % 60;

  const naiv = Date.UTC(jahr ?? 1970, (monat ?? 1) - 1, tag ?? 1, stunde, minute);
  const ersterVersuch = new Date(naiv - berlinOffsetMinutes(new Date(naiv)) * 60_000);
  return new Date(naiv - berlinOffsetMinutes(ersterVersuch) * 60_000);
}

/**
 * Der spaeteste Beginn, den buchung_anlegen jetzt noch annimmt: now() plus
 * buchung.vorlauf_tage Tage.
 *
 * Die Datenbank rechnet in UTC, ein Tag sind dort immer 24 Stunden. Ueber
 * eine Zeitumstellung hinweg verschiebt sich die Grenze deshalb auf der
 * Berliner Uhr um eine Stunde: am 18.10. um 10:00 reicht der Vorlauf bis
 * zum 25.10. um 09:00.
 */
export function latestStart(leadDays: number, now: Date = new Date()): Date {
  return new Date(now.getTime() + leadDays * 86_400_000);
}

export function checkSlot(
  startsAt: Date,
  type: BookingTypeInfo,
  rules: BookingRules,
  now: Date = new Date(),
): BookingCheck {
  if (startsAt.getTime() < now.getTime()) {
    return { ok: false, reason: "Dieser Zeitpunkt liegt in der Vergangenheit." };
  }

  if (startsAt.getTime() > latestStart(rules.leadDays, now).getTime()) {
    return {
      ok: false,
      reason: `Es kann höchstens ${rules.leadDays} Tage im Voraus gebucht werden.`,
    };
  }

  const start = localMinutes(startsAt);
  if (start % rules.slotMinutes !== 0) {
    return {
      ok: false,
      reason: `Startzeit muss auf ein ${rules.slotMinutes}-Minuten-Raster fallen.`,
    };
  }

  const ende = start + type.durationMinutes;
  if (start < timeToMinutes(rules.openingTime)) {
    return { ok: false, reason: `Vor ${rules.openingTime} Uhr wird nicht gespielt.` };
  }
  if (ende > timeToMinutes(rules.closingTime)) {
    return { ok: false, reason: `Die Buchung endet nach ${rules.closingTime} Uhr.` };
  }

  return { ok: true };
}

/**
 * Wie viele Mitspieler fehlen noch bis zur Untergrenze? Der Bucher zaehlt
 * mit; eine Spielform mit mitspieler_pflicht braucht mindestens zwei Leute,
 * auch wenn min_spieler niedriger steht.
 */
export function missingPlayers(
  type: BookingTypeInfo,
  memberCount: number,
  guestCount: number,
): number {
  const gesamt = 1 + memberCount + guestCount;
  const mindestens = Math.max(type.minPlayers, type.requiresPartner ? 2 : 1);
  return Math.max(mindestens - gesamt, 0);
}

/**
 * Wie viele Leute neben dem Bucher mitspielen, fuer die Ueberschrift
 * "Wer spielt mit?": "1 weitere Person" beim Einzel, "2–3 weitere Personen"
 * beim Doppel. Untergrenze wie missingPlayers, Obergrenze aus max_spieler.
 */
export function otherPlayersLabel(type: BookingTypeInfo): string {
  const bis = type.maxPlayers - 1;
  if (bis <= 0) return "";
  const von = Math.min(Math.max(type.minPlayers, type.requiresPartner ? 2 : 1) - 1, bis);
  const zahl = von === bis ? `${bis}` : von === 0 ? `bis zu ${bis}` : `${von}–${bis}`;
  return `${zahl} ${bis === 1 ? "weitere Person" : "weitere Personen"}`;
}

/**
 * Passt die Besetzung zur Spielform? Dieselben Grenzen und Sätze wie
 * buchung_anlegen (private.pruefe_mindestbesetzung): wer Mitspieler sucht,
 * darf unterbesetzt buchen, die Obergrenze gilt immer.
 */
export function checkPlayers(
  type: BookingTypeInfo,
  memberCount: number,
  guestCount: number,
  partnerWanted = false,
): BookingCheck {
  const gesamt = 1 + memberCount + guestCount;

  if (!partnerWanted) {
    if (type.requiresPartner && gesamt < 2) {
      return { ok: false, reason: `Für „${type.name}“ musst du mindestens einen Mitspieler angeben.` };
    }
    if (gesamt < type.minPlayers) {
      return { ok: false, reason: `„${type.name}“ braucht mindestens ${type.minPlayers} Spieler.` };
    }
  }
  if (gesamt > type.maxPlayers) {
    return { ok: false, reason: `„${type.name}“ erlaubt höchstens ${type.maxPlayers} Spieler.` };
  }
  return { ok: true };
}

/**
 * Reicht das Kontingent fuer eine weitere Buchung? Die Zahlen kommen aus
 * mein_kontingent(): used ist belegt, allowed ist erlaubt. Erlaubt 0 oder
 * weniger heisst unbegrenzt, wie in private.pruefe_kontingent.
 */
export function checkQuota(used: number, allowed: number): BookingCheck {
  if (allowed > 0 && used >= allowed) {
    return {
      ok: false,
      reason: `Du hast bereits ${allowed} offene Buchungen. Mehr sind nicht möglich.`,
    };
  }
  return { ok: true };
}

/** Alle waehlbaren Startzeiten eines Tages im erlaubten Raster. */
export function slotsForDay(
  day: Date,
  type: BookingTypeInfo,
  rules: BookingRules,
): Date[] {
  const out: Date[] = [];
  const oeffnung = timeToMinutes(rules.openingTime);
  const schluss = timeToMinutes(rules.closingTime);

  for (let m = oeffnung; m + type.durationMinutes <= schluss; m += rules.slotMinutes) {
    const d = new Date(day);
    d.setHours(Math.floor(m / 60), m % 60, 0, 0);
    out.push(d);
  }
  return out;
}

/** Eine Belegung, wie tagesplan sie liefert - nur was die Frei-Rechnung braucht. */
export interface OccupiedSlot {
  platz_id: string;
  beginn: string;
  ende: string;
}

/**
 * Kann auf diesem Platz um genau diese Minute eine Buchung beginnen?
 *
 * Geprueft wird gegen die volle Dauer, nicht nur gegen die Startminute -
 * sonst liesse sich 18:00 waehlen, obwohl 18:30 schon belegt ist. Jede
 * Belegung zaehlt, auch Sperrungen und Serien.
 *
 * Stand vorher je einmal im Belegungsplan des Webs und in der App; die
 * Startseite braucht dieselbe Regel ein drittes Mal.
 */
export function canStartAt(opts: {
  day: string;
  courtId: string;
  minute: number;
  durationMinutes: number;
  closingMinutes: number;
  occupied: readonly OccupiedSlot[];
  /** Buchungsvorlauf wie buchung.vorlauf_tage; ohne Angabe keine Grenze (Umsetzen kennt keinen). */
  leadDays?: number | undefined;
  now?: Date;
}): boolean {
  const jetzt = opts.now ?? new Date();
  const beginn = berlinTime(opts.day, opts.minute).getTime();
  if (beginn < jetzt.getTime()) return false;
  if (opts.leadDays !== undefined && beginn > latestStart(opts.leadDays, jetzt).getTime()) return false;
  if (opts.minute + opts.durationMinutes > opts.closingMinutes) return false;
  return !opts.occupied.some(
    (b) =>
      b.platz_id === opts.courtId &&
      minutesOf(b.beginn) < opts.minute + opts.durationMinutes &&
      minutesOf(b.ende) > opts.minute,
  );
}

/**
 * Die naechste Startzeit im Raster ab jetzt - vor der Oeffnung die Oeffnung.
 * Bei 30 Minuten um 15:10 also 15:30, um 15:30 genau 15:30.
 */
export function nextSlotMinute(opts: {
  openingMinutes: number;
  slotMinutes: number;
  now?: Date;
}): number {
  const zeit = opts.now ?? new Date();
  // Angebrochene Minuten zaehlen als vorbei: um 13:30:20 ist 13:30 schon
  // Vergangenheit, und canStartAt wuerde die Zeit zu Recht ablehnen.
  const angebrochen = zeit.getUTCSeconds() > 0 || zeit.getUTCMilliseconds() > 0 ? 1 : 0;
  const jetzt = localMinutes(zeit) + angebrochen;
  if (jetzt <= opts.openingMinutes) return opts.openingMinutes;
  return opts.openingMinutes + Math.ceil((jetzt - opts.openingMinutes) / opts.slotMinutes) * opts.slotMinutes;
}

export interface FreeWindow {
  courtId: string;
  /** Erste Startzeit im Raster ab jetzt, in Minuten seit Mitternacht */
  fromMinute: number;
  /** Beginn der naechsten Belegung auf diesem Platz, sonst Schluss */
  untilMinute: number;
}

/**
 * Welche Plaetze sind ab jetzt frei - und bis wann?
 *
 * "Ab jetzt" heisst: ab der naechsten Startzeit im Raster (bei 30 Minuten um
 * 15:10 also 15:30), frueh am Morgen ab der Oeffnung. Frei ist ein Platz, wenn
 * dort zu dieser Zeit eine Buchung beginnen koennte - dieselbe Regel wie
 * canStartAt. Frei bis zur naechsten Belegung, sonst bis zum Schluss.
 *
 * Sortiert nach der laengsten freien Zeit; bei Gleichstand bleibt die
 * Reihenfolge der Plaetze.
 */
export function freeCourtsNow(opts: {
  day: string;
  courtIds: readonly string[];
  openingMinutes: number;
  closingMinutes: number;
  slotMinutes: number;
  durationMinutes: number;
  occupied: readonly OccupiedSlot[];
  leadDays?: number | undefined;
  now?: Date;
}): FreeWindow[] {
  const jetzt = opts.now ?? new Date();
  const ab = nextSlotMinute({ ...opts, now: jetzt });

  const out: FreeWindow[] = [];
  for (const courtId of opts.courtIds) {
    const frei = canStartAt({
      day: opts.day,
      courtId,
      minute: ab,
      durationMinutes: opts.durationMinutes,
      closingMinutes: opts.closingMinutes,
      occupied: opts.occupied,
      leadDays: opts.leadDays,
      now: jetzt,
    });
    if (!frei) continue;

    const naechste = opts.occupied
      .filter((b) => b.platz_id === courtId && minutesOf(b.ende) > ab)
      .map((b) => minutesOf(b.beginn));
    out.push({ courtId, fromMinute: ab, untilMinute: Math.min(opts.closingMinutes, ...naechste) });
  }

  return out
    .map((f, i) => ({ f, i }))
    .sort((a, b) => b.f.untilMinute - a.f.untilMinute || a.i - b.i)
    .map(({ f }) => f);
}

/** Eine Buchung, die umgesetzt werden soll - wie tagesplan sie liefert. */
export interface UmsetzBuchung extends OccupiedSlot {
  belegung_id: string;
}

export interface UmsetzZiel {
  courtId: string;
  /** Startzeit in Minuten seit Mitternacht (Berlin) */
  minute: number;
}

const berlinTag = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" });

/**
 * Wohin laesst sich eine Buchung umsetzen?
 *
 * Dieselbe Frei-Regel wie canStartAt, nur ohne die Buchung selbst: wer eine
 * halbe Stunde nach hinten rutscht, ueberschneidet sich allein mit der eigenen
 * alten Lage. Die Dauer bleibt. Die Lage, in der die Buchung schon liegt,
 * zaehlt nicht als Ziel.
 *
 * Eine laufende Buchung darf nur den Platz wechseln: dann kommen nur andere
 * Plaetze zur selben Zeit in Frage, und nur am Tag der Buchung. Eine
 * vergangene Buchung hat keine Ziele. Den Buchungsvorlauf gibt es beim
 * Umsetzen nicht.
 *
 * Wie bei canStartAt: occupied ist die Belegung des Zieltags, courtIds sind
 * die aktiven Plaetze. Durchgesetzt wird alles in public.buchung_umsetzen.
 */
export function umsetzZiele(opts: {
  booking: UmsetzBuchung;
  day: string;
  courtIds: readonly string[];
  openingMinutes: number;
  closingMinutes: number;
  slotMinutes: number;
  occupied: readonly (OccupiedSlot & { belegung_id?: string | null })[];
  now?: Date;
}): UmsetzZiel[] {
  const jetzt = opts.now ?? new Date();
  const beginn = new Date(opts.booking.beginn);
  const ende = new Date(opts.booking.ende);
  if (ende.getTime() <= jetzt.getTime()) return [];

  const dauer = Math.round((ende.getTime() - beginn.getTime()) / 60_000);
  const andere = opts.occupied.filter((b) => b.belegung_id !== opts.booking.belegung_id);
  const out: UmsetzZiel[] = [];

  if (beginn.getTime() <= jetzt.getTime()) {
    if (opts.day !== berlinTag.format(beginn)) return [];
    const minute = minutesOf(opts.booking.beginn);
    for (const courtId of opts.courtIds) {
      if (courtId === opts.booking.platz_id) continue;
      // Die Zeit steht schon fest: weder Vergangenheit noch Schluss sind hier
      // eine Frage, nur ob der Platz frei ist.
      const frei = canStartAt({
        day: opts.day,
        courtId,
        minute,
        durationMinutes: dauer,
        closingMinutes: Number.POSITIVE_INFINITY,
        occupied: andere,
        now: beginn,
      });
      if (frei) out.push({ courtId, minute });
    }
    return out;
  }

  // Das Raster zaehlt wie in der Datenbank ab Mitternacht, nicht ab Oeffnung.
  const erste = Math.ceil(opts.openingMinutes / opts.slotMinutes) * opts.slotMinutes;
  for (const courtId of opts.courtIds) {
    for (let minute = erste; minute + dauer <= opts.closingMinutes; minute += opts.slotMinutes) {
      const dortSchon =
        courtId === opts.booking.platz_id &&
        berlinTime(opts.day, minute).getTime() === beginn.getTime();
      if (dortSchon) continue;
      const frei = canStartAt({
        day: opts.day,
        courtId,
        minute,
        durationMinutes: dauer,
        closingMinutes: opts.closingMinutes,
        occupied: andere,
        now: jetzt,
      });
      if (frei) out.push({ courtId, minute });
    }
  }
  return out;
}

/** Was der Betrachter an einer Buchung tun darf. */
export interface BookingActions {
  /** Stornieren (buchung_stornieren) */
  cancel: boolean;
  /** Mitspieler aendern (buchung_mitspieler_setzen) */
  editPlayers: boolean;
  /** Sich als Mitspieler austragen (buchung_austragen, storniert die ganze Buchung) */
  leave: boolean;
  /** Sich als Mitspieler eintragen (buchung_mitspielen) */
  join: boolean;
}

/**
 * Welche Knoepfe eine Buchung bekommt - abgelesen aus den RPCs, damit Web
 * und App nichts anbieten, was die Datenbank ablehnt.
 *
 * Begonnen ist eine Buchung ab ihrem Beginn (lower(zeit) <= now()). Danach
 * duerfen nur noch Platzrechte (private.darf_plaetze) stornieren und die Besetzung
 * aendern - etwa wenn ein Platz waehrend der Spielzeit gesperrt wird.
 * Austragen und Mitspielen enden mit dem Beginn fuer alle.
 *
 * Austragen storniert die ganze Buchung (buchung_austragen), eine Untergrenze
 * spielt dabei keine Rolle. Nicht geprueft wird, was die Liste nicht weiss:
 * ob das Kontingent reicht. Das sagt die Datenbank beim Absenden.
 */
export function bookingActions(opts: {
  startsAt: string | Date;
  /** Der Betrachter hat gebucht. */
  own: boolean;
  /** Der Betrachter ist als Mitspieler eingetragen. */
  joined?: boolean;
  partnerWanted?: boolean;
  /** Freie Plaetze bis max_spieler */
  free?: number;
  /** Platzrechte: private.darf_plaetze (Platzwart oder volle Rechte) */
  managesCourts?: boolean;
  now?: Date;
}): BookingActions {
  const jetzt = opts.now ?? new Date();
  const begonnen = new Date(opts.startsAt).getTime() <= jetzt.getTime();
  const platzrechte = opts.managesCourts === true;
  const verwalten = (opts.own || platzrechte) && (!begonnen || platzrechte);
  return {
    cancel: verwalten,
    editPlayers: verwalten,
    leave: !opts.own && opts.joined === true && !begonnen,
    join:
      !opts.own && opts.joined !== true && opts.partnerWanted === true &&
      (opts.free ?? 0) > 0 && !begonnen,
  };
}
