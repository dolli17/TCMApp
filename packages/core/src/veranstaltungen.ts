/**
 * Veranstaltungen: Feste, Termine und Arbeitseinsaetze
 * (Entwurf "Veranstaltungen", AdminListe, AdminDetail, AdminFormular)
 *
 * Reine Darstellung und Formularlogik. Die Zeilen kommen aus
 * veranstaltungen_fuer_mich() (Mitglieder, veranstaltungen-mitglieder.ts),
 * veranstaltungen_uebersicht() und veranstaltung_teilnehmer() (Verwaltung);
 * gespeichert wird ueber veranstaltung_speichern. Ob jemand sich anmelden
 * darf, wer nachrueckt und wann die Gebuehr faellig wird, entscheidet die
 * Datenbank (private.veranstaltung_nachruecken, der Lauf
 * private.veranstaltungsgebuehren_erzeugen nach dem Schluss). Hier wird nur
 * dieselbe Regel fuer die Anzeige nachgezeichnet: der Schluss ist der
 * Anmeldeschluss, ohne Angabe der Beginn (private.veranstaltung_schluss).
 */

import { isoDateLabel } from "./admin";
import { berlinTime } from "./booking";
import type { Enums } from "./client";
import type { Database } from "./database.types";
import { formatCents } from "./money";
import type { MitNull, RpcZeile } from "./rpc-zeilen";

/** Enum veranstaltungsart. */
export type EventKind = Enums<"veranstaltungsart">;
/** Enum veranstaltungsstand. */
export type EventStatus = Enums<"veranstaltungsstand">;
/** Enum anmeldestand. */
export type EventRegistrationStatus = Enums<"anmeldestand">;

/** Reihenfolge wie im Enum veranstaltungsart. */
export const EVENT_KINDS: readonly EventKind[] = ["fest", "termin", "arbeitseinsatz"];

export const EVENT_KIND_LABEL: Record<EventKind, string> = {
  fest: "Fest",
  termin: "Termin",
  arbeitseinsatz: "Arbeitseinsatz",
};

export type EventTon = "gelb" | "gruen" | "blau" | "grau" | "rot";

export const EVENT_KIND_TON: Record<EventKind, EventTon> = {
  fest: "gelb",
  termin: "blau",
  arbeitseinsatz: "grau",
};

export const REGISTRATION_STATUS_LABEL: Record<EventRegistrationStatus, string> = {
  angemeldet: "angemeldet",
  wartend: "Warteliste",
  abgemeldet: "abgemeldet",
};

/** Zeile von veranstaltungen_fuer_mich(). */
export type MitgliedEventZeile = MitNull<
  RpcZeile<"veranstaltungen_fuer_mich">,
  | "beschreibung" | "ort" | "ende" | "anmeldeschluss" | "plaetze" | "gebuehr_cent" | "stunden" | "mein_stand"
  | "meine_begleitpersonen" | "meine_bemerkung" | "meine_stunden" | "meine_gebuehr_cent" | "meine_forderung_id"
  | "meine_forderung_stand"
>;

/** Zeile von veranstaltungen_uebersicht() (Verwaltung). */
export type VerwaltungEvent = MitNull<
  RpcZeile<"veranstaltungen_uebersicht">,
  | "beschreibung" | "ort" | "ende" | "anmeldeschluss" | "plaetze" | "gebuehr_cent" | "stunden" | "gebuehren_am"
  | "veroeffentlicht_am" | "abgesagt_am" | "angekuendigt_am" | "erinnert_am"
>;

/** Was Liste und Detail von einer Veranstaltung brauchen; beide Zeilen haben es. */
export type EventInfo = Pick<
  MitgliedEventZeile,
  "art" | "stand" | "beginn" | "ende" | "mit_anmeldung" | "anmeldeschluss" | "plaetze" | "gebuehr_cent" | "stunden"
>;

/** Die Zahlen der Verwaltung aus veranstaltungen_uebersicht(). */
export type EventZahlen = Pick<
  VerwaltungEvent,
  | "anmeldungen" | "personen" | "begleitpersonen" | "warteliste" | "abgemeldet" | "bestaetigt" | "forderungen"
  | "forderungen_cent" | "offen" | "offen_cent" | "gebuehren_am" | "angekuendigt_am" | "erinnert_am"
>;

const BERLIN = "Europe/Berlin";
const WOCHENTAG = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: BERLIN });
const DATUM = new Intl.DateTimeFormat("de-DE", {
  day: "2-digit", month: "2-digit", year: "numeric", timeZone: BERLIN,
});
const DATUM_KURZ = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: BERLIN });
const TAG = new Intl.DateTimeFormat("de-DE", { day: "2-digit", timeZone: BERLIN });
const MONAT_KURZ = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: BERLIN });
const BERLIN_TAG = new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });

/** "19:00" -> "19", "23:30" bleibt. */
function uhrText(d: Date): string {
  const t = UHR.format(d);
  return t.endsWith(":00") ? t.slice(0, -3) : t;
}

/** Ab wann die Anmeldung feststeht: Anmeldeschluss, sonst Beginn. */
export function eventSchluss(e: Pick<EventInfo, "anmeldeschluss" | "beginn">): string {
  return e.anmeldeschluss ?? e.beginn;
}

/** Vorbei ist eine Veranstaltung mit ihrem Ende, ohne Ende mit dem Beginn. */
export function eventVorbei(e: Pick<EventInfo, "beginn" | "ende">, now: Date): boolean {
  return new Date(e.ende ?? e.beginn).getTime() < now.getTime();
}

export function eventBegonnen(e: Pick<EventInfo, "beginn">, now: Date): boolean {
  return new Date(e.beginn).getTime() <= now.getTime();
}

export function eventSchlussVorbei(
  e: Pick<EventInfo, "anmeldeschluss" | "beginn">, now: Date,
): boolean {
  return new Date(eventSchluss(e)).getTime() <= now.getTime();
}

/** Was eine Anmeldung kostet: Preis pro Person, Begleitpersonen eingerechnet. */
export function eventGebuehrCents(feeCents: number | null | undefined, begleitpersonen: number): number {
  return (feeCents ?? 0) * (1 + Math.max(0, begleitpersonen));
}

export type EventReiter = "kommend" | "entwuerfe" | "vergangen";

/** Entwuerfe fuer sich, sonst nach dem Datum. Abgesagte bleiben, wo ihr Datum sie hinstellt. */
export function eventReiter(e: Pick<EventInfo, "stand" | "beginn" | "ende">, now: Date): EventReiter {
  if (e.stand === "entwurf") return "entwuerfe";
  return eventVorbei(e, now) ? "vergangen" : "kommend";
}

export interface EventMarke {
  text: string;
  ton: EventTon;
}

/** Die Statusmarke: "Entwurf", "Anmeldung offen", "Abgeschlossen" … */
export function eventStatusMarke(e: EventInfo, now: Date): EventMarke {
  if (e.stand === "entwurf") return { text: "Entwurf", ton: "grau" };
  if (e.stand === "abgesagt") return { text: "Abgesagt", ton: "rot" };
  if (eventVorbei(e, now)) return { text: "Abgeschlossen", ton: "gruen" };
  if (eventBegonnen(e, now)) return { text: "Läuft", ton: "gelb" };
  if (!e.mit_anmeldung) return { text: "Veröffentlicht", ton: "grau" };
  return eventSchlussVorbei(e, now)
    ? { text: "Anmeldung geschlossen", ton: "gelb" }
    : { text: "Anmeldung offen", ton: "blau" };
}

/** Datum fuer die Kachel links: { tag: "06", monat: "Nov" }. */
export function eventDatumKachel(beginn: string): { tag: string; monat: string } {
  const d = new Date(beginn);
  return { tag: TAG.format(d), monat: MONAT_KURZ.format(d).replace(".", "") };
}

/**
 * "Fr 06.11.2026 · 19–23:30 Uhr", mehrtaegig "Fr 06.11.2026, 19 Uhr – Sa 07.11.2026, 2 Uhr".
 */
export function eventZeitText(beginn: string, ende: string | null): string {
  const a = new Date(beginn);
  const tagA = `${WOCHENTAG.format(a).replace(".", "")} ${DATUM.format(a)}`;
  if (!ende) return `${tagA} · ${uhrText(a)} Uhr`;
  const b = new Date(ende);
  if (BERLIN_TAG.format(a) === BERLIN_TAG.format(b)) {
    return `${tagA} · ${uhrText(a)}–${uhrText(b)} Uhr`;
  }
  const tagB = `${WOCHENTAG.format(b).replace(".", "")} ${DATUM.format(b)}`;
  return `${tagA}, ${uhrText(a)} Uhr – ${tagB}, ${uhrText(b)} Uhr`;
}

/** "06.11." */
export function eventTagKurz(iso: string): string {
  return DATUM_KURZ.format(new Date(iso));
}

/** "14 von 25", ohne Grenze "14 Personen". */
export function eventPlaetzeText(personen: number, max: number | null): string {
  if (max != null) return `${personen} von ${max}`;
  return personen === 1 ? "1 Person" : `${personen} Personen`;
}

/** Stunden deutsch: 3 -> "3", 2.5 -> "2,5". */
export function stundenText(h: number): string {
  return String(Math.round(h * 100) / 100).replace(".", ",");
}

/** Die Unterzeile in der Liste: "Sa 9–13 Uhr · Anlage · 18,00 € p. P. · Anmeldung bis 30.10." */
export function eventListenText(
  e: EventInfo & { ort: string | null },
): string {
  const teile: string[] = [eventZeitText(e.beginn, e.ende)];
  if (e.ort) teile.push(e.ort);
  if (e.gebuehr_cent) teile.push(`${formatCents(e.gebuehr_cent)} p. P.`);
  if (e.art === "arbeitseinsatz" && e.stunden) teile.push(`${stundenText(e.stunden)} Std. je Teilnahme`);
  if (e.mit_anmeldung && e.anmeldeschluss) {
    teile.push(`Anmeldung bis ${eventTagKurz(e.anmeldeschluss)}`);
  }
  return teile.join(" · ");
}

// ---------------------------------------------------------------------------
// Staende im Detail
// ---------------------------------------------------------------------------

export type EventSchrittState = "erledigt" | "aktuell" | "offen";

export interface EventSchritt {
  key: "angelegt" | "veroeffentlicht" | "schluss" | "termin" | "gebuehren" | "einziehen" | "stunden";
  name: string;
  info: string;
  state: EventSchrittState;
}

/**
 * Die Staende einer Veranstaltung: angelegt, veroeffentlicht, Anmeldeschluss
 * (ohne Anmeldung der Termin) und was danach geschieht.
 *
 *   Gebuehr          faellig       der Lauf legt die Forderungen nach dem
 *                                 Schluss an (gebuehren_am), niemand von Hand
 *                    einziehen     erledigt, wenn keine Gebuehr mehr offen ist
 *   Arbeitseinsatz   stunden       die Verwaltung bestaetigt die Stunden je
 *                                 Person (arbeitseinsatz_bestaetigen)
 *
 * Bei einer Absage gibt es keinen aktuellen Schritt mehr.
 */
export function eventSchritte(
  e: EventInfo & Pick<VerwaltungEvent, "angelegt_am" | "veroeffentlicht_am">,
  z: Pick<EventZahlen, "anmeldungen" | "bestaetigt" | "forderungen" | "offen" | "gebuehren_am">,
  now: Date,
): EventSchritt[] {
  const schluss = eventSchluss(e);
  const schlussTag = `${WOCHENTAG.format(new Date(schluss)).replace(".", "")} ${eventTagKurz(schluss)}`;
  const fertig: Partial<Record<EventSchritt["key"], boolean>> = {
    angelegt: true,
    veroeffentlicht: e.stand !== "entwurf",
    schluss: eventSchlussVorbei(e, now),
    termin: eventVorbei(e, now),
  };

  const schritte: Omit<EventSchritt, "state">[] = [
    { key: "angelegt", name: "Angelegt", info: `am ${eventTagKurz(e.angelegt_am)}` },
    {
      key: "veroeffentlicht", name: "Veröffentlicht",
      info: e.veroeffentlicht_am ? `am ${eventTagKurz(e.veroeffentlicht_am)}` : "noch Entwurf",
    },
  ];

  if (e.mit_anmeldung) {
    schritte.push({ key: "schluss", name: "Anmeldeschluss", info: `${schlussTag}${e.anmeldeschluss ? "" : " (Beginn)"}` });
  } else {
    schritte.push({ key: "termin", name: "Termin", info: eventTagKurz(e.beginn) });
  }

  if (e.art === "arbeitseinsatz") {
    // Ohne Anmeldungen gibt es nach dem Ende nichts zu bestaetigen.
    fertig.stunden = z.anmeldungen > 0 ? z.bestaetigt >= z.anmeldungen : eventVorbei(e, now);
    schritte.push({
      key: "stunden", name: "Stunden bestätigen",
      info: fertig.stunden
        ? z.anmeldungen > 0 ? `${z.bestaetigt} bestätigt` : "keine Anmeldungen"
        : eventBegonnen(e, now)
          ? `${z.bestaetigt} von ${z.anmeldungen} bestätigt`
          : `ab ${eventTagKurz(e.beginn)}`,
    });
  } else if (e.gebuehr_cent) {
    fertig.gebuehren = z.gebuehren_am != null;
    fertig.einziehen = fertig.gebuehren && z.offen === 0;
    schritte.push({
      key: "gebuehren", name: "Gebühren fällig",
      info: z.gebuehren_am
        ? `am ${eventTagKurz(z.gebuehren_am)}, ${z.forderungen} ${z.forderungen === 1 ? "Forderung" : "Forderungen"}`
        : `nach dem Anmeldeschluss am ${eventTagKurz(schluss)}, von selbst`,
    });
    schritte.push({
      key: "einziehen", name: "Einziehen",
      info: fertig.einziehen
        ? "keine Gebühr mehr offen"
        : fertig.gebuehren
          ? `${z.offen} offen, mit dem nächsten Einzug`
          : "mit dem nächsten Einzug nach der Fälligkeit",
    });
  }

  const aktuell = e.stand === "abgesagt" ? null : schritte.find((s) => !fertig[s.key])?.key ?? null;
  return schritte.map((s) => ({
    ...s,
    state: fertig[s.key] ? "erledigt" : s.key === aktuell ? "aktuell" : "offen",
  }));
}

// ---------------------------------------------------------------------------
// Zu tun
// ---------------------------------------------------------------------------

export interface EventTodo {
  key: string;
  eventId: string;
  title: string;
  text: string;
  marke: string;
}

/**
 * Was bei den Veranstaltungen wartet:
 *
 *   einziehen   faellige Gebuehren, die noch offen sind (auch Ruecklaeufer
 *               und Klaerungen); sie gehen mit dem naechsten Einzug
 *   stunden     ein begonnener Arbeitseinsatz mit Anmeldungen ohne
 *               bestaetigte Stunden
 *   erstatten   eine abgesagte Veranstaltung, an der noch Gebuehren haengen.
 *               Die offenen hat die Absage storniert; was bleibt, ist
 *               bezahlt, im Einzug oder erlassen (die Zahl unterscheidet das
 *               nicht). Bis die Veranstaltung vorbei waere.
 */
export function eventTodos(
  liste: readonly (EventInfo & EventZahlen & { id: string; titel: string })[],
  now: Date,
): EventTodo[] {
  const todos: EventTodo[] = [];
  for (const e of liste) {
    if (e.stand === "abgesagt") {
      if (e.gebuehr_cent && e.forderungen > 0 && !eventVorbei(e, now)) {
        const n = e.forderungen;
        todos.push({
          key: `erstatten-${e.id}`, eventId: e.id,
          title: `${e.titel} · Gebühren erstatten`,
          text: `Abgesagt · ${n} ${n === 1 ? "Gebühr bleibt" : "Gebühren bleiben"} stehen · bezahlte von Hand erstatten`,
          marke: "Abgesagt",
        });
      }
      continue;
    }
    if (e.stand !== "veroeffentlicht") continue;
    if (e.gebuehren_am && e.offen > 0) {
      const n = e.offen;
      todos.push({
        key: `einziehen-${e.id}`, eventId: e.id,
        title: `${e.titel} · einziehen`,
        text: `${n} ${n === 1 ? "Gebühr" : "Gebühren"} über ${formatCents(e.offen_cent)} offen · gehen mit dem nächsten Einzug`,
        marke: "Noch nicht eingezogen",
      });
    }
    if (e.art === "arbeitseinsatz" && eventBegonnen(e, now)) {
      const offen = Math.max(0, e.anmeldungen - e.bestaetigt);
      if (offen > 0) {
        todos.push({
          key: `stunden-${e.id}`, eventId: e.id,
          title: `${e.titel} · Stunden bestätigen`,
          text: `${offen} ${offen === 1 ? "Anmeldung" : "Anmeldungen"} ohne bestätigte Stunden`
            + (e.stunden ? ` · je ${stundenText(e.stunden)} Std.` : ""),
          marke: "Stunden offen",
        });
      }
    }
  }
  return todos;
}

// ---------------------------------------------------------------------------
// Formular
// ---------------------------------------------------------------------------

/** Die Felder des Formulars, eine eigene Form des Kerns. */
export interface EventFormular {
  kind: EventKind;
  title: string;
  description: string;
  location: string;
  /** datetime-local in Berliner Zeit: "2026-11-06T19:00" */
  start: string;
  ende: string;
  anmeldung: boolean;
  /** datetime-local oder leer */
  schluss: string;
  plaetze: string;
  begleitung: boolean;
  gebuehr: boolean;
  /** "18,00" */
  preis: string;
  stunden: string;
}

/** Die Argumente von veranstaltung_speichern; leer kann sein, was die Funktion als null nimmt. */
export type EventSpeichernDaten = MitNull<
  Required<Database["public"]["Functions"]["veranstaltung_speichern"]["Args"]>,
  "p_id" | "p_beschreibung" | "p_ort" | "p_ende" | "p_anmeldeschluss" | "p_plaetze" | "p_gebuehr_cent" | "p_stunden"
>;

/** "2026-11-06T19:00" in Berliner Zeit -> ISO in UTC (ueber berlinTime, wie bei Buchungen). */
export function berlinLokalZuIso(wert: string): string | null {
  const m = /^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2})$/.exec(wert.trim());
  if (!m) return null;
  return berlinTime(m[1]!, Number(m[2]) * 60 + Number(m[3])).toISOString();
}

/** ISO -> "2026-11-06T19:00" in Berliner Zeit, fuer datetime-local. */
export function isoZuBerlinLokal(iso: string | null | undefined): string {
  if (!iso) return "";
  const d = new Date(iso);
  return `${BERLIN_TAG.format(d)}T${UHR.format(d)}`;
}

function zahl(text: string): number | null {
  const t = text.trim().replace(",", ".");
  if (t === "") return null;
  const n = Number(t);
  return Number.isFinite(n) ? n : NaN;
}

/** "18,00 €", "18", "18.5" -> Cent; leer -> null; Unsinn -> NaN. */
function preisCents(text: string): number | null {
  const t = text.replace(/€/g, "").replace(/\s/g, "");
  if (t === "") return null;
  if (!/^\d+([.,]\d{1,2})?$/.test(t)) return NaN;
  const [euro, cent = ""] = t.split(/[.,]/);
  return Number(euro) * 100 + Number(cent.padEnd(2, "0"));
}

/** Saetze der Datenbank (veranstaltung_speichern), die das Formular vorher prueft. */
export const EVENT_FORMULAR_FEHLER = {
  titel: "Der Titel ist Pflicht.",
  zuLang: "Titel, Beschreibung oder Ort sind zu lang.",
  beginn: "Der Beginn ist Pflicht.",
  endeVorBeginn: "Das Ende liegt vor dem Beginn.",
  schlussNachBeginn: "Der Anmeldeschluss liegt nach dem Beginn.",
  arbeitseinsatz: "Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.",
  /** Wie private.stunden_pruefen (Teil 21, S5). */
  ganzeStunden: "Arbeitsstunden sind immer ganze Stunden.",
  stunden: "Die Stundenzahl muss zwischen 1 und 24 liegen.",
  artFest: "Es gibt schon Anmeldungen. Die Art lässt sich nicht mehr ändern.",
} as const;

/**
 * Das Formular pruefen und in die Argumente von veranstaltung_speichern
 * uebersetzen.
 *
 * Dieselben Regeln wie in der Datenbank, nur frueher, damit ein Tippfehler
 * nicht erst nach dem Absenden auffaellt: Stunden gibt es nur beim
 * Arbeitseinsatz, Gebuehr, Plaetze und Begleitpersonen nur mit Anmeldung, ein
 * Arbeitseinsatz hat weder Gebuehr noch Begleitpersonen. Mit bisher (der
 * gespeicherten Veranstaltung) prueft es auch, dass sich die Art mit
 * Anmeldungen nicht mehr aendert. Dafuer zaehlt jede Anmeldung, auch
 * wartend oder abgemeldet; aus veranstaltungen_uebersicht() also
 * anmeldungen + warteliste + abgemeldet > 0.
 */
export function eventFormularPruefen(
  f: EventFormular,
  optionen: {
    id?: string | null;
    veroeffentlichen?: boolean;
    bisher?: { art: EventKind; hat_anmeldungen: boolean } | null;
  } = {},
): { ok: true; daten: EventSpeichernDaten } | { ok: false; fehler: string } {
  const F = EVENT_FORMULAR_FEHLER;
  const titel = f.title.trim();
  if (!titel) return { ok: false, fehler: F.titel };
  const beschreibung = f.description.trim() || null;
  const ort = f.location.trim() || null;
  if (titel.length > 200 || (beschreibung?.length ?? 0) > 4000 || (ort?.length ?? 0) > 200) {
    return { ok: false, fehler: F.zuLang };
  }

  const b = optionen.bisher;
  if (b && b.hat_anmeldungen && b.art !== f.kind) return { ok: false, fehler: F.artFest };

  const beginn = berlinLokalZuIso(f.start);
  if (!beginn) return { ok: false, fehler: F.beginn };
  const ende = f.ende.trim() ? berlinLokalZuIso(f.ende) : null;
  if (f.ende.trim() && !ende) return { ok: false, fehler: "Das Ende ist kein gültiger Zeitpunkt." };
  if (ende && ende < beginn) return { ok: false, fehler: F.endeVorBeginn };

  let anmeldeschluss: string | null = null;
  let plaetze: number | null = null;
  let gebuehrCent: number | null = null;
  if (f.anmeldung) {
    if (f.kind === "arbeitseinsatz" && (f.gebuehr || f.begleitung)) return { ok: false, fehler: F.arbeitseinsatz };
    if (f.schluss.trim()) {
      anmeldeschluss = berlinLokalZuIso(f.schluss);
      if (!anmeldeschluss) return { ok: false, fehler: "Der Anmeldeschluss ist kein gültiger Zeitpunkt." };
      if (anmeldeschluss > beginn) return { ok: false, fehler: F.schlussNachBeginn };
    }
    const p = zahl(f.plaetze);
    if (p != null) {
      if (!Number.isInteger(p) || p < 1) {
        return { ok: false, fehler: "Plätze: eine ganze Zahl ab 1, oder leer für unbegrenzt." };
      }
      plaetze = p;
    }
    if (f.gebuehr) {
      const cents = preisCents(f.preis);
      if (cents == null || Number.isNaN(cents) || cents <= 0 || cents > 100000) {
        return { ok: false, fehler: "Bitte einen Preis zwischen 0,01 € und 1.000,00 € angeben." };
      }
      gebuehrCent = cents;
    }
  }

  let stunden: number | null = null;
  if (f.kind === "arbeitseinsatz" && f.stunden.trim()) {
    const h = zahl(f.stunden);
    if (h == null || Number.isNaN(h) || !Number.isInteger(h) || h < 1) return { ok: false, fehler: F.ganzeStunden };
    if (h > 24) return { ok: false, fehler: F.stunden };
    stunden = h;
  }

  return {
    ok: true,
    daten: {
      p_id: optionen.id ?? null,
      p_art: f.kind,
      p_titel: titel,
      p_beschreibung: beschreibung,
      p_ort: ort,
      p_beginn: beginn,
      p_ende: ende,
      p_mit_anmeldung: f.anmeldung,
      p_anmeldeschluss: anmeldeschluss,
      p_plaetze: plaetze,
      p_begleitpersonen_erlaubt: f.anmeldung && f.begleitung,
      p_gebuehr_cent: gebuehrCent,
      p_stunden: stunden,
      p_veroeffentlichen: optionen.veroeffentlichen ?? false,
    },
  };
}

/** "18,00" aus Cent, fuer das Preisfeld. */
export function centsZuPreisText(cents: number | null | undefined): string {
  if (!cents) return "";
  return `${Math.floor(cents / 100)},${String(cents % 100).padStart(2, "0")}`;
}

// ---------------------------------------------------------------------------
// Export
// ---------------------------------------------------------------------------

/** Zeile von veranstaltung_teilnehmer(p_veranstaltung). */
export type TeilnehmerZeile = MitNull<
  RpcZeile<"veranstaltung_teilnehmer">,
  | "bemerkung" | "wartend_seit" | "abgemeldet_am" | "stunden" | "bestaetigt_am" | "forderung_id" | "forderung_cent"
  | "forderung_stand"
>;

/**
 * Ein Feld fuer die CSV. Beginnt ein Wert mit = + - @, Tab oder CR, liest
 * Excel ihn als Formel (CSV-Injection) - eine Bemerkung wie
 * "=HYPERLINK(...)" liefe beim Vorstand. Ein vorangestelltes Apostroph
 * macht daraus wieder Text.
 */
export function csvFeld(wert: string): string {
  const text = /^[=+\-@\t\r]/.test(wert) ? `'${wert}` : wert;
  return /[";\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

/**
 * Die Teilnehmerliste als CSV fuer Excel: Semikolon, deutsches Komma,
 * BOM vorneweg, damit Umlaute richtig ankommen. Anwesend heisst: die
 * Verwaltung hat die Teilnahme bestaetigt (bestaetigt_am).
 */
export function teilnehmerCsv(zeilen: readonly TeilnehmerZeile[]): string {
  const kopf = ["Mitglied", "Personen", "Begleitpersonen", "Status", "Bemerkung", "Angemeldet", "Abgemeldet", "Anwesend", "Betrag"];
  const reihen = zeilen.map((z) => [
    z.name,
    String(1 + z.begleitpersonen),
    String(z.begleitpersonen),
    REGISTRATION_STATUS_LABEL[z.stand] ?? z.stand,
    z.bemerkung ?? "",
    isoDateLabel(BERLIN_TAG.format(new Date(z.angemeldet_am))),
    z.abgemeldet_am ? isoDateLabel(BERLIN_TAG.format(new Date(z.abgemeldet_am))) : "",
    z.bestaetigt_am ? "ja" : "",
    z.forderung_cent != null ? (z.forderung_cent / 100).toFixed(2).replace(".", ",") : "",
  ]);
  return "\ufeff" + [kopf, ...reihen].map((r) => r.map(csvFeld).join(";")).join("\r\n") + "\r\n";
}
