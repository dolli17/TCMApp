/**
 * Veranstaltungen fuer Mitglieder (Entwurf "Veranstaltungen": Main, Detail, Home)
 *
 * Liste nach Monat, Kartentexte, Belegung, Betrag und der eigene Anmeldestand
 * - fuer Web und App gleich. Die Zeilen kommen aus veranstaltungen_fuer_mich().
 * Ob die Anmeldung wirklich klappt, entscheiden die RPCs
 * (veranstaltung_anmelden, anmeldung_aendern, veranstaltung_abmelden); hier
 * steht nur, was die Oberflaeche anbietet und wie sie es sagt.
 *
 * Die Gebuehr entsteht nicht mit der Anmeldung, sondern mit dem Lauf nach dem
 * Anmeldeschluss (Teil 7, Entscheidung 1). Bis dahin ist Abmelden kostenlos;
 * meldet sich ein Mitglied danach ab, bleibt die Gebuehr.
 */

import { FORDERUNGSSTAND } from "./forderungen";
import { formatCents } from "./money";
import {
  eventBegonnen, eventGebuehrCents, eventSchluss, eventSchlussVorbei, eventTagKurz, eventVorbei, stundenText,
  type EventTon, type MitgliedEventZeile,
} from "./veranstaltungen";

/** Eine Zeile aus veranstaltungen_fuer_mich(). */
export type MitgliedEvent = MitgliedEventZeile;

const BERLIN = "Europe/Berlin";
const BERLIN_TAG = new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN });
const MONAT_JAHR = new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric", timeZone: BERLIN });
const WOCHENTAG_KURZ = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: BERLIN });
const LANG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: BERLIN });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });

function uhr(d: Date): string {
  const t = UHR.format(d);
  return t.endsWith(":00") ? t.slice(0, -3) : t;
}

function uhrSpanne(beginn: string, ende: string | null): string {
  const a = new Date(beginn);
  if (!ende) return `${uhr(a)} Uhr`;
  const b = new Date(ende);
  if (BERLIN_TAG.format(a) !== BERLIN_TAG.format(b)) return `ab ${uhr(a)} Uhr`;
  return `${uhr(a)}–${uhr(b)} Uhr`;
}

/** Bin ich dabei (angemeldet oder auf der Warteliste)? */
export function eventIchDabei(e: Pick<MitgliedEvent, "mein_stand">): boolean {
  return e.mein_stand === "angemeldet" || e.mein_stand === "wartend";
}

// ---------------------------------------------------------------------------
// Liste
// ---------------------------------------------------------------------------

export interface EventMonat<T> {
  /** "2026-11" */
  schluessel: string;
  /** "November 2026" */
  titel: string;
  events: T[];
}

/**
 * Kommende (bzw. mit vergangen: vergangene) Veranstaltungen nach Monat.
 * Kommendes der Reihe nach, Vergangenes neueste zuerst.
 */
export function eventMonatsGruppen<T extends Pick<MitgliedEvent, "beginn" | "ende" | "stand">>(
  liste: readonly T[],
  now: Date,
  vergangen = false,
): EventMonat<T>[] {
  const auswahl = liste
    .filter((e) => e.stand !== "entwurf" && eventVorbei(e, now) === vergangen)
    .sort((a, b) => {
      const d = new Date(a.beginn).getTime() - new Date(b.beginn).getTime();
      return vergangen ? -d : d;
    });
  const gruppen: EventMonat<T>[] = [];
  for (const e of auswahl) {
    const d = new Date(e.beginn);
    const schluessel = BERLIN_TAG.format(d).slice(0, 7);
    let g = gruppen[gruppen.length - 1];
    if (!g || g.schluessel !== schluessel) {
      g = { schluessel, titel: MONAT_JAHR.format(d), events: [] };
      gruppen.push(g);
    }
    g.events.push(e);
  }
  return gruppen;
}

/** Die naechsten n veroeffentlichten Veranstaltungen fuer die Startseite. */
export function eventDemnaechst<T extends Pick<MitgliedEvent, "beginn" | "ende" | "stand">>(
  liste: readonly T[],
  now: Date,
  n = 2,
): T[] {
  return liste
    .filter((e) => e.stand === "veroeffentlicht" && !eventVorbei(e, now))
    .sort((a, b) => new Date(a.beginn).getTime() - new Date(b.beginn).getTime())
    .slice(0, n);
}

/** "Fr 19 Uhr · Clubhaus", "Sa 9–13 Uhr · Anlage". */
export function eventKartenZeit(e: Pick<MitgliedEvent, "beginn" | "ende" | "ort">): string {
  const tag = WOCHENTAG_KURZ.format(new Date(e.beginn)).replace(".", "");
  const zeit = `${tag} ${uhrSpanne(e.beginn, e.ende)}`;
  return e.ort ? `${zeit} · ${e.ort}` : zeit;
}

/** Freie Plaetze, ohne Grenze null. */
export function eventFrei(e: Pick<MitgliedEvent, "plaetze" | "personen">): number | null {
  if (e.plaetze == null) return null;
  return Math.max(0, e.plaetze - e.personen);
}

function plaetzeFreiText(frei: number): string {
  if (frei === 0) return "ausgebucht · Warteliste";
  return `noch ${frei} ${frei === 1 ? "Platz" : "Plätze"} frei`;
}

/**
 * Die fette Zeile der Karte:
 * "18,00 € p. P. · noch 18 Plätze frei", "3 Std. Arbeitsdienst · 14 von 25 Plätzen",
 * "Ohne Anmeldung", "15,00 € p. P. · Anmeldung bis 05.12.".
 */
export function eventKartenZeile(e: MitgliedEvent, now: Date): string {
  if (e.stand === "abgesagt") return "Abgesagt";
  const vorbei = eventVorbei(e, now);

  if (e.art === "arbeitseinsatz" && e.stunden) {
    const stunden = `${stundenText(e.stunden)} Std. Arbeitsdienst`;
    if (!e.mit_anmeldung) return stunden;
    const belegt = e.plaetze != null
      ? `${e.personen} von ${e.plaetze} Plätzen`
      : `${e.personen} angemeldet`;
    return `${stunden} · ${belegt}`;
  }

  if (!e.mit_anmeldung) return "Ohne Anmeldung";
  const teile: string[] = [];
  if (e.gebuehr_cent) teile.push(`${formatCents(e.gebuehr_cent)} p. P.`);
  if (vorbei) {
    teile.push(e.personen === 1 ? "1 Person war dabei" : `${e.personen} Personen waren dabei`);
  } else if (eventSchlussVorbei(e, now)) {
    teile.push("Anmeldung geschlossen");
  } else {
    // Mit Platzgrenze zaehlt, was frei ist, sonst bis wann man sich anmeldet.
    const frei = eventFrei(e);
    // Die Marke darunter zeigt schon die eigene Zusage bzw. die Warteliste.
    if (frei === 0 && (e.mein_stand === "angemeldet" || e.mein_stand === "wartend")) teile.push("ausgebucht");
    else if (frei != null) teile.push(plaetzeFreiText(frei));
    else if (e.anmeldeschluss) teile.push(`Anmeldung bis ${eventTagKurz(e.anmeldeschluss)}`);
    else teile.push("Anmeldung offen");
  }
  return teile.join(" · ");
}

export interface MeineMarke {
  text: string;
  ton: EventTon;
}

/**
 * Der eigene Stand als Marke: "Angemeldet · 2", "Warteliste". Mit
 * aufforderung (Startseite) auch "Anmelden", solange es geht.
 */
export function eventMeineMarke(e: MitgliedEvent, now: Date, aufforderung = false): MeineMarke | null {
  if (e.stand === "abgesagt") return null;
  if (e.mein_stand === "angemeldet") {
    const b = e.meine_begleitpersonen ?? 0;
    return { text: b > 0 ? `Angemeldet · ${1 + b}` : "Angemeldet", ton: "gruen" };
  }
  if (e.mein_stand === "wartend") return { text: "Warteliste", ton: "gelb" };
  if (aufforderung && eventAnmeldbar(e, now)) return { text: "Anmelden", ton: "gelb" };
  return null;
}

// ---------------------------------------------------------------------------
// Detail
// ---------------------------------------------------------------------------

/** "Freitag, 6. November · 19–23:30 Uhr" */
export function eventLangeZeit(beginn: string, ende: string | null): string {
  return `${LANG.format(new Date(beginn))} · ${uhrSpanne(beginn, ende)}`;
}

/** Kann ich mich (noch) anmelden? */
export function eventAnmeldbar(e: MitgliedEvent, now: Date): boolean {
  return e.stand === "veroeffentlicht" && e.mit_anmeldung && !eventSchlussVorbei(e, now) && !eventIchDabei(e);
}

/** Begleitpersonen und Bemerkung aendern geht bis zum Anmeldeschluss. */
export function eventAenderbar(e: MitgliedEvent, now: Date): boolean {
  return e.stand === "veroeffentlicht" && eventIchDabei(e) && !eventSchlussVorbei(e, now);
}

/** Abmelden geht bis zum Beginn - nach dem Anmeldeschluss kostet es trotzdem. */
export function eventAbmeldbar(e: MitgliedEvent, now: Date): boolean {
  return e.stand === "veroeffentlicht" && eventIchDabei(e) && !eventBegonnen(e, now);
}

/** Wuerde diese Gruppe nur noch auf die Warteliste passen? */
export function eventNurWarteliste(e: MitgliedEvent, begleitpersonen: number): boolean {
  if (e.plaetze == null) return false;
  return e.personen + 1 + Math.max(0, begleitpersonen) > e.plaetze;
}

/** "62 angemeldet · noch 18 frei", ohne Grenze "62 angemeldet". Nur Zahlen, keine Namen. */
export function eventBelegungText(e: Pick<MitgliedEvent, "personen" | "plaetze" | "warteliste">): string {
  const frei = eventFrei(e);
  const teile = [`${e.personen} angemeldet`];
  if (frei != null) teile.push(frei > 0 ? `noch ${frei} frei` : "ausgebucht");
  if (e.warteliste > 0) teile.push(`${e.warteliste} auf der Warteliste`);
  return teile.join(" · ");
}

/** Fuellstand fuer den Balken (0..1), ohne Grenze null. */
export function eventBelegungAnteil(e: Pick<MitgliedEvent, "personen" | "plaetze">): number | null {
  if (!e.plaetze) return null;
  return Math.min(1, e.personen / e.plaetze);
}

/** "Du allein", "Du + 1 Begleitperson", "Du + 2 Begleitpersonen". */
export function eventPersonenText(begleitpersonen: number): string {
  if (begleitpersonen <= 0) return "Du allein";
  return `Du + ${begleitpersonen} ${begleitpersonen === 1 ? "Begleitperson" : "Begleitpersonen"}`;
}

/** Beschriftung des Anmeldeknopfs: "Verbindlich anmelden · 36,00 €", "Auf die Warteliste". */
export function eventAnmeldenKnopf(e: MitgliedEvent, begleitpersonen: number): string {
  if (eventNurWarteliste(e, begleitpersonen)) return "Auf die Warteliste";
  if (!e.gebuehr_cent) return "Anmelden";
  return `Verbindlich anmelden · ${formatCents(eventGebuehrCents(e.gebuehr_cent, begleitpersonen))}`;
}

/** "Abmelden (bis 30.10. kostenlos)", nach dem Schluss "Abmelden (Gebühr bleibt)". */
export function eventAbmeldenKnopf(e: MitgliedEvent, now: Date): string {
  if (!e.gebuehr_cent || e.mein_stand === "wartend") return "Abmelden";
  return eventSchlussVorbei(e, now)
    ? "Abmelden (Gebühr bleibt)"
    : `Abmelden (bis ${eventTagKurz(eventSchluss(e))} kostenlos)`;
}

/** Vor dem Anmelden zählt die ganze Gruppe. Eine Zusage gilt auch bei vollem Haus. */
export function eventPreisNurBeiZusage(e: MitgliedEvent, begleitpersonen = 0): boolean {
  return e.mein_stand === "wartend"
    || (e.mein_stand !== "angemeldet" && e.mit_anmeldung === true && eventNurWarteliste(e, begleitpersonen));
}

/**
 * Der Hinweis zur Gebuehr vor dem Anmelden. Die Gebuehr wird nach dem
 * Anmeldeschluss faellig (Lauf private.veranstaltungsgebuehren_erzeugen); bis
 * dahin ist Abmelden kostenlos, danach bleibt die Gebuehr.
 */
export function eventGebuehrHinweis(e: MitgliedEvent, begleitpersonen = 0): string | null {
  if (!e.gebuehr_cent) return null;
  const preis = formatCents(e.gebuehr_cent);
  const begleit = e.begleitpersonen_erlaubt ? " – auch für jede Begleitperson" : "";
  const schluss = eventTagKurz(eventSchluss(e));
  const vorbehalt = eventPreisNurBeiZusage(e, begleitpersonen) ? "Du zahlst nur, wenn du nachrückst. " : "";
  return `${preis} pro Person${begleit}. ${vorbehalt}Die Gebühr wird nach dem Anmeldeschluss am ${schluss} fällig `
    + "und per Lastschrift eingezogen. Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr.";
}

/** Der Stand auf der Warteliste: "Platz 2 von 3 auf der Warteliste". */
export function eventWartelisteText(platz: number | null, laenge: number): string {
  const wo = platz != null ? `Platz ${platz} von ${Math.max(platz, laenge)}` : "Du stehst";
  return `${wo} auf der Warteliste. Wird ein Platz frei, rückst du bis zum Anmeldeschluss automatisch nach.`;
}

/**
 * Was das Mitglied nach der Anmeldung zu seiner Gebuehr sieht, aus
 * meine_gebuehr_cent und meine_forderung_stand. Vor dem Lauf gibt es noch
 * keine Forderung: Betrag und Tag der Faelligkeit. Danach der Stand der
 * Forderung in den Worten von FORDERUNGSSTAND. Ohne Gebuehr null.
 */
export function eventMeineGebuehrText(
  e: Pick<MitgliedEvent, "meine_gebuehr_cent" | "meine_forderung_stand" | "anmeldeschluss" | "beginn">,
): string | null {
  if (!e.meine_gebuehr_cent) return null;
  const betrag = formatCents(e.meine_gebuehr_cent);
  if (!e.meine_forderung_stand) {
    return `${betrag} · wird nach dem Anmeldeschluss am ${eventTagKurz(eventSchluss(e))} fällig`;
  }
  const stand = FORDERUNGSSTAND[e.meine_forderung_stand as keyof typeof FORDERUNGSSTAND]?.bezeichnung
    ?? e.meine_forderung_stand;
  return `${betrag} · ${stand}`;
}
