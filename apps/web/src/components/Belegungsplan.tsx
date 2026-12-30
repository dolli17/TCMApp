"use client";

import { useEffect, useMemo, useRef, useState, type CSSProperties, type RefObject, type UIEvent } from "react";
import { useSearchParams } from "next/navigation";
import {
  berlinDay, berlinTime, blockingLabel, canStartAt, courtStatusAt, freeGaps, localMinutes, minutesOf,
  minutesToTime, namenVerborgen, NAMEN_VERBORGEN_TEXT, nextSlotMinute, occupancyKind, timeToMinutes, partnerFilterAusZeile, type BookingTypeRow, type Database, type PartnerFilter,
  type TimelineKind,
} from "@tcm/core";
import {
  austragen, belegungAm, buchen, mitspielen, mitspielerAendern, mitspielerSuchen, serienterminAbsagen,
  sperreAendern, sperreAufheben, stornieren, stundeSperren, umsetzen, type SperrErgebnis,
} from "@/app/plan/aktionen";
import { BuchungsFenster, type SerieKurz } from "@/components/BuchungsFenster";
import { gebuchtAus, type Gebucht } from "@/components/GebuchtAnsicht";
import { amRechner, useAmRechner } from "@/lib/breite";
import { buchungsWunsch } from "@/lib/freiePlaetze";
import { mitAntwort, toast, toastWeg, type Meldung } from "@/components/Rueckmeldung";
import { weitergegangen } from "@/instrumentation-client";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";
import { neuLaden } from "@/lib/finanzen";
import { stilllegen } from "@/lib/knopf-vorgang";
import { imPlan, istGebucht, istGesperrt, ort } from "@/lib/plan";

type Belegungssorte = Database["public"]["Enums"]["belegungssorte"];

/** Ein Platz aus plaetze_aktiv. */
export interface Platz { id: string; name: string; kurzname: string }

/**
 * Eine Zeile aus tagesplan. Felder wie in der Datenbank; was dort leer sein
 * kann (Sperrung ohne Bucher, Buchung ohne Titel, Suche ohne Filter), ist
 * hier nullable.
 */
export interface Belegung {
  belegung_id: string;
  platz_id: string;
  beginn: string;
  ende: string;
  sorte: Belegungssorte;
  art_schluessel: string;
  art_name: string;
  titel: string | null;
  bucher_name: string | null;
  bucher_id: string | null;
  ist_eigene: boolean;
  /** Mitspieler ohne den Bucher, Personen und Gäste. */
  spieler: string[];
  spieler_ids: string[];
  gaeste: string[];
  /** Der Bucher sucht Mitspieler - die Buchung steht bei den offenen Spielen. */
  sucht_mitspieler: boolean;
  /** "Nur für …": LK-Bereich (1 beste, 25 schwaechste) und Damen/Herren, null = offen. */
  suche_lk_von?: number | string | null;
  suche_lk_bis?: number | string | null;
  suche_fuer?: string | null;
  /** Wie viele Plaetze diese Buchung noch frei hat. */
  frei: number;
  /** Steht man selbst als Mitspieler drin? */
  bin_dabei: boolean;
  /** Gesetzt, wenn die Belegung ein Termin einer Serie ist. */
  serie_id: string | null;
}

/** Eine Spielform aus belegungsarten_aktiv('buchung'), wie der Kern sie liest (bookingTypeInfo). */
export type Buchungsart = BookingTypeRow;

/** Ein Eintrag aus verzeichnis. */
export interface Mitglied { id: string; vorname: string; nachname: string }

/** Kategorie einer Sperrung aus belegungsarten_aktiv('sperrung'). */
export interface Blockungsart { schluessel: string; name: string }

interface Props {
  datum: string;
  /** Jetzt, vom Server - damit Server und Browser beim ersten Zeichnen dasselbe rechnen. */
  jetzt: string;
  plaetze: Platz[];
  belegungen: Belegung[];
  arten: Buchungsart[];
  /** Kategorien einer Sperrung, nach position. */
  blockungsarten: Blockungsart[];
  verzeichnis: Mitglied[];
  /** Die eigene Kennung - wer bucht, kann sich nicht selbst als Mitspieler waehlen. */
  meineId: string | null;
  oeffnung: string;
  schluss: string;
  /** Buchungsraster in Minuten - 30, also :00 und :30. */
  rasterMinuten: number;
  /** Anzeigeraster in Minuten - 60; daraus nimmt das Blatt seine :00/:30. */
  anzeigeMinuten: number;
  /** Immer 60: die Dauer, die eine neue Buchung belegt. */
  dauerMinuten: number;
  /** Buchungsvorlauf in Tagen (buchung.vorlauf_tage) - am letzten Tag ist nur bis zur jetzigen Uhrzeit frei. */
  vorlaufTage: number;
  /** null bedeutet unbegrenzt (Kontingent auf 0 gestellt). */
  kontingentFrei: number | null;
  /** Gastgebuehr je Gast in Cent. */
  gastgebuehrCents: number;
  /** Vorstand, App Admin oder Platzwart: sperren, am Rechner auch fremde Buchungen verwalten. */
  darfPlaetze: boolean;
  /** Belegung in der Verwaltung (Board VwBelegung): im Kopf „N Std frei“ statt des Status. */
  verwaltung?: boolean;
  /** Serien für das Blatt eines Serientermins in der Verwaltung */
  serien?: SerieKurz[];
  /** Meldet, wann eine eigene Aktion beginnt, und ihr Ende, sobald auch der neue Plan da ist (TagesPlan). */
  beiVorgang?: (laeuft: boolean) => void;
}

// Die Zeitrechnung kommt aus @tcm/core: dieselben Funktionen benutzt die
// mobile App, und sie rechnen in Europe/Berlin statt in der Zeitzone des
// Geraets. Vorher stand das hier und dort je einmal - mit dem Ergebnis, dass
// ein Telefon auf Reisen die falsche Startzeit an die Datenbank schickte.
export const lokaleMinuten = minutesOf;
const zuMinuten = timeToMinutes;

export const alsUhrzeit = minutesToTime;

/**
 * Was im Blatt gerade bearbeitet wird. stunde ist der Anzeigeblock, aus dem
 * "Beginn" seine :00/:30 nimmt; start die vorgewaehlte Zeit.
 */
export type Fenster =
  | { modus: "buchen"; courtId: string; stunde: number; start: number }
  | { modus: "verwalten"; belegung: Belegung };

/**
 * Wohin nach einer Aktion der Blick soll: eine bestehende Buchung oder - bei
 * einer neuen, deren ID der Server nicht zurueckgibt - Platz und Beginn.
 */
type Markierung = { bookingId: string } | { courtId: string; startsAt: number };
const MARKIERT_MS = 5000;

/** Was das Blatt abschickt. */
interface Auftrag {
  /** Die Buchung; eine neue hat noch keine Kennung. */
  id?: string;
  /** „Platz 3 am 2.1. um 18:00“ */
  wo: string;
  aktion: () => Promise<SperrErgebnis>;
  /** „Die Buchung ist vielleicht schon storniert.“: wenn die Antwort ausbleibt */
  vielleicht: string;
  /** Der Tag im Plan, an dem `steht` zeigt, dass es doch geklappt hat. Ohne: Das beweist der Plan nicht. */
  tag?: string;
  steht?: (b: Belegung) => boolean;
  /** So viele müssen es sein, beim Sperren eine je Platz. Ohne: eine */
  anzahl?: number;
  /** Was danach aufleuchtet. Ohne: nichts, der Fokus geht aufs Raster. */
  ziel?: Markierung;
  /** Was nach dem Haken noch der Toast sagt */
  mehr?: string;
  /** Statt des Hakens: gleich weiter */
  sofort?: () => void;
  /** Sperren: wie viele Buchungen im Weg liegen, `null` nach jedem anderen Misserfolg */
  imWeg?: (zahl: number | null) => void;
}

/** Was im offenen Blatt gerade eingegeben und gewählt ist. Was nur zur Wahl steht, ändert auch der neue Plan. */
const eingaben = () => JSON.stringify([...document.querySelectorAll<HTMLInputElement>(
  'dialog.blatt-neu[open] :is(input:not([type="radio"]), textarea, :checked, [aria-pressed="true"], [aria-label$=" entfernen"])',
)].map((el) => [el.value, el.checked, el.ariaLabel]));

/** Eine Startzeit ist im Mitgliederraster mindestens eine Zeile hoch. */
const hoehe = (minuten: number, plus = 0) => `calc(var(--std) * ${minuten / 60} + ${plus}px)`;

/** "Platz 3" -> "3"; andere Namen bleiben bei der Kurzform. */
const nummer = (p: Platz) => p.name.match(/^Platz\s+(.+)$/i)?.[1] ?? p.kurzname;

/** Klassen der Bloecke nach der Statustabelle - dieselbe Einordnung wie die Zeitleiste. */
const ART_KLASSE: Record<TimelineKind, string> = {
  belegt: "belegt", eigen: "eigen", sucht: "sucht", serie: "serie", gesperrt: "gesperrt",
};

/**
 * Der Belegungsplan (Entwurf WebPlan, docs/design/clubhaus).
 *
 * Eine Darstellung für alle Breiten (docs/design/stitch, Entwurf
 * "Plätze (Belegungsplan Final)"): das Raster mit den Plätzen als Spalten und
 * der Zeit von oben nach unten. In schmalen Spalten steht die Kurzform,
 * bei ausreichend Platz kommen Status und Uhrzeiten dazu.
 *
 * Gebucht wird zur vollen oder halben Stunde, immer 60 Minuten. Ob eine Zeit
 * frei ist, entscheidet canStartAt (@tcm/core), durchgesetzt wird es nur in
 * buchung_anlegen.
 */
export function Belegungsplan(props: Props) {
  const [fenster, setFenster] = useState<Fenster | null>(null);
  /** Was der Plan von sich aus sagt. Was aus dem Blatt kommt, ist `meldung`. */
  const [hinweis, setHinweis] = useState<Meldung | null>(null);
  const [markiert, setMarkiert] = useState<Markierung | null>(null);
  const { meldung, setMeldung, laeuft, starte, abschicken, gezeigt } = useAbschluss("Plan");
  const [gesendet, setGesendet] = useState<Auftrag | null>(null);
  /** Blieb ohne Antwort: Ein Nein zum selben Auftrag heißt danach vielleicht nur, dass er längst erledigt ist. */
  const ohneAntwort = useRef<{ a: Auftrag; blatt: Fenster | null; felder: string } | null>(null);
  // Wie jeder Toast aus dem Plan: Mit dem nächsten Ergebnis geht er.
  useEffect(() => { if (hinweis) gezeigt.current = toast(hinweis); }, [hinweis]);
  const offen = useRef(fenster);
  const fokusRaster = useRef(false);
  useEffect(() => {
    offen.current = fenster;
    // Erst wenn das Blatt weg ist: Am Telefon nimmt der Plan dahinter keinen Fokus an.
    if (fenster || !fokusRaster.current) return;
    fokusRaster.current = false;
    fokusAufRaster();
  });
  const rechner = useAmRechner();
  // Die gewaehlte freie Zeit (iOS-Stil, TCM-40): erst waehlen, dann unten in
  // der Buchen-Leiste buchen - wie PlaetzeBildschirm.swift.
  const [wahl, setAuswahl] = useState<{ tag: string; courtId: string; minute: number } | null>(null);
  const auswahl = wahl?.tag === props.datum ? wahl : null;
  const [nurFrei, setNurFrei] = useState(false);
  const buchenKnopf = useRef<HTMLButtonElement>(null);
  // Nach einer erfolgreichen Aktion: Fokus auf den Block statt auf body.
  const fokusNachAktion = useRef<Markierung | null>(null);
  /** Nach dem Buchen: die Bestätigung im Blatt (iOS: GebuchtAnsicht). */
  const [gebucht, setGebucht] = useState<Gebucht | null>(null);
  const rasterRef = useRef<HTMLDivElement>(null);
  useEffect(() => { props.beiVorgang?.(laeuft); }, [laeuft]);
  useEffect(() => {
    setAuswahl(null);
    setFenster(null);
    setMeldung(null);
    setGebucht(null);
  }, [props.datum]);

  // Der Kopf mit den Nummern steht ausserhalb des waagerechten Scrollers,
  // damit er beim senkrechten Scrollen stehen bleiben kann (sticky). Beim
  // Wischen laeuft er mit dem Koerper mit (ios-stil.md, Abschnitt 6).
  const kopfHuelle = useRef<HTMLDivElement>(null);
  const mitwischen = (e: UIEvent<HTMLDivElement>) => {
    if (kopfHuelle.current) kopfHuelle.current.scrollLeft = e.currentTarget.scrollLeft;
  };

  // Jetzt kommt beim ersten Zeichnen vom Server; danach laeuft die Uhr mit,
  // damit die rote Linie und die freien Zeiten mitwandern.
  const [jetztMs, setJetztMs] = useState(() => Date.parse(props.jetzt));
  useEffect(() => {
    const uhr = setInterval(() => setJetztMs(Date.now()), 60_000);
    return () => clearInterval(uhr);
  }, []);
  const jetzt = useMemo(() => new Date(jetztMs), [jetztMs]);

  const oeffnungMin = zuMinuten(props.oeffnung);
  const schlussMin = zuMinuten(props.schluss);
  const heute = useMemo(
    () => new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(jetzt),
    [jetzt],
  );
  const istHeute = props.datum === heute;

  // Nur beim Tageswechsel. Der Minuten-Takt und neue Belegungen lassen
  // die gewählte Position stehen. Kopf und Fokus bleiben unberührt.
  useEffect(() => {
    if (props.verwaltung) return;
    const scroller = rasterRef.current?.querySelector<HTMLElement>(".raster-scroller");
    if (!scroller) return;
    const vergangen = scroller.querySelector<HTMLElement>(".vorbei-flaeche");
    scroller.scrollTop = istHeute && vergangen
      ? Math.max(0, vergangen.offsetHeight - scroller.clientHeight / 5)
      : 0;
  }, [props.datum, props.verwaltung, istHeute]);

  // Bis wohin der Tag schon vorbei ist: an frueheren Tagen ganz, heute bis
  // jetzt. Die Flaeche darueber sieht sonst aus wie freie Zeit.
  const vorbeiBis =
    props.datum < heute ? schlussMin
    : istHeute ? Math.min(Math.max(lokaleJetzt(jetzt), oeffnungMin), schlussMin)
    : oeffnungMin;

  const zeitpunkt = (minute: number) => berlinTime(props.datum, minute);
  const vergangen = (minute: number) => zeitpunkt(minute).getTime() < jetzt.getTime();

  /**
   * Kann auf diesem Platz um genau diese Minute eine Buchung beginnen? Die
   * Regel steht in @tcm/core und gilt in der App und auf der Startseite gleich.
   */
  function startMoeglich(courtId: string, minute: number, dauer = props.dauerMinuten, stand = { belegungen: props.belegungen, jetzt }): boolean {
    return canStartAt({
      day: props.datum,
      courtId,
      minute,
      durationMinutes: dauer,
      closingMinutes: schlussMin,
      occupied: stand.belegungen,
      leadDays: props.vorlaufTage,
      now: stand.jetzt,
    });
  }

  /** Für das Blatt: Vom Klick bis zum Haken gilt dort der Plan von vorher, auch die Uhr. */
  const stand = useGehalten({ belegungen: props.belegungen, jetzt }, meldung, laeuft);

  const blockVon = (minute: number) =>
    oeffnungMin + Math.floor((minute - oeffnungMin) / props.anzeigeMinuten) * props.anzeigeMinuten;

  const kontingentAus = props.kontingentFrei !== null && props.kontingentFrei <= 0;

  /** Nach dem Haken: Das Blatt geht zu, der betroffene Block leuchtet auf und bekommt den Fokus (U16). */
  function fertig(ziel?: Markierung) {
    setMarkiert(ziel ?? null);
    setFenster(null);
    fokusNachAktion.current = ziel ?? null;
    // Ohne Ziel (etwa nach einem Storno) gibt es keinen Block: dann das Raster.
    fokusRaster.current = !ziel;
  }

  /** Bis zum Ergebnis, mit Platz und Zeit davor. Den neuen Plan bringt die Antwort mit. */
  async function erledige(a: Auftrag): Promise<SperrErgebnis> {
    const vorher = weitergegangen, blatt = offen.current, davor = ohneAntwort.current?.a;
    const nachlesen = (was: Auftrag) => `${was.vielleicht} Lade neu und sieh zuerst im Plan nach.`, pruefen = nachlesen(a);
    // Steht sie nicht mehr da, liegt sie vielleicht an einem anderen Tag. Das träfe eine Zeit, die hier niemand sieht.
    if (a.id && anders && !verlegt) return { ok: false, meldung: `${a.wo}: Hier lässt sich nichts mehr ändern.` };
    // Und ging das Umsetzen dorthin ohne Antwort aus, steht sie hier vielleicht nur noch, weil der Plan alt ist.
    if (a.id && davor?.id === a.id && davor.vielleicht !== a.vielleicht && davor.tag && davor.tag !== props.datum) return { ok: false, meldung: `${a.wo}: ${nachlesen(davor)}` };
    let e: SperrErgebnis = await mitAntwort(a.aktion(), pruefen), plan: Belegung[] | null | undefined;
    const weiter = weitergegangen > vorher, unklar = !e.ok && e.meldung.endsWith(pruefen);
    const nachsehen = !weiter && (unklar || !e.ok && davor?.wo === a.wo && davor.vielleicht === a.vielleicht);
    if (nachsehen) {
      // Erst nachsehen, und neu laden nur, wenn sich etwas geändert hat: Reißt das ab, kommt die Fehlerseite, und alle Eingaben sind weg.
      const tag = a.tag ?? props.datum;
      plan = (await belegungAm(tag).catch(() => null))?.belegung;
      if (imPlan(a, plan)) e = { ok: true, meldung: "Das hat geklappt." };
      if (e.ok || plan && a.id && tag === props.datum && !plan.some((b) => b.belegung_id === a.id)) void neuLaden();
    } else if (weiter && (e.ok || unklar)) void neuLaden();
    ohneAntwort.current = !e.ok && (unklar || nachsehen && !plan) ? { a, blatt, felder: eingaben() } : null;
    if (!e.ok) a.imWeg?.(e.kollisionen ?? null);
    else if (a.mehr) e = { ok: true, mehr: true, meldung: a.mehr };
    // Sonst hieße es nach dem Schließen „nicht mehr verfügbar“, obwohl dort die eigene Buchung steht.
    if (e.ok || unklar) setAuswahl(null);
    if (e.ok && offen.current !== blatt) setMarkiert(a.ziel ?? null);
    return { ...e, sofort: Boolean(a.sofort), meldung: `${a.wo}: ${e.meldung}` };
  }

  /** Scheitert es, bleibt das Blatt offen und der Grund steht über dem Knopf. Wer schon weitergeht, läse dort nichts mehr. */
  function sende(a: Auftrag) {
    const vorher = weitergegangen;
    let e: SperrErgebnis | undefined;
    setGesendet(a);
    abschicken(
      async () => (e = await erledige(a)),
      () => {
        if (a.sofort && weitergegangen === vorher) return a.sofort();
        if (a.sofort) gezeigt.current = toast({ ok: true, text: e!.meldung });
        fertig(a.ziel);
      },
      (fehler) => (weitergegangen > vorher ? toast(fehler) : setMeldung(e?.kollisionen ? null : fehler)),
    );
  }

  /** Ein Schalter ist kein Knopf und zeigt keinen Haken: Das Blatt geht gleich zu, und der Toast sagt es. */
  function schalte(a: Auftrag) {
    const vorher = weitergegangen, blatt = offen.current, freigeben = stilllegen(document.querySelector<HTMLElement>("dialog.blatt-neu[open]")!);
    setGesendet(a);
    starte(async () => {
      const e = await erledige(a), neu = { ok: e.ok, text: e.meldung }, nochDa = offen.current === blatt;
      freigeben();
      toastWeg(gezeigt.current);
      if (nochDa && !e.ok && weitergegangen === vorher) return setMeldung(neu);
      gezeigt.current = toast(neu);
      if (nochDa && e.ok) fertig(a.ziel);
    });
  }

  // Zeigt erst der nächste neue Plan, dass es geklappt hat, sagte das Blatt „Diese Zeit ist nicht mehr frei“ oder
  // „1 Buchung liegt im Weg“, und das wäre die eigene. Was jemand inzwischen geändert hat, bleibt stehen.
  useEffect(() => {
    const o = ohneAntwort.current;
    if (laeuft || !o || o.blatt !== fenster || !imPlan(o.a, props.belegungen)) return;
    ohneAntwort.current = null;
    if (o.felder !== eingaben()) return setMeldung({ ok: false, text: `Dein Versuch von eben (${o.a.wo}) hat doch geklappt.` });
    setMeldung(null);
    if (o.a.sofort) return o.a.sofort();
    gezeigt.current = toast({ ok: true, text: `${o.a.wo}: Das hat geklappt.` });
    fertig(o.a.ziel);
  }, [props.belegungen, laeuft]);

  const wo = (platzIds: string[], beginn: Date | string) =>
    ort(props.plaetze.filter((p) => platzIds.includes(p.id)).map((p) => p.name), new Date(beginn));

  /**
   * Buchen: klappt es, wechselt das Blatt zur Bestätigung (wie in der
   * iOS-App) statt zu schließen; erst „Fertig“ schließt es, dann leuchtet die
   * Buchung im Plan auf. Scheitert es, steht der Grund über dem Knopf.
   */
  function platzBuchen(fd: FormData) {
    const ziel = {
      courtId: String(fd.get("courtId") ?? ""),
      startsAt: Date.parse(String(fd.get("startsAt") ?? "")),
    };
    const art = props.arten.find((a) => a.schluessel === String(fd.get("bookingType") ?? "einzel"));
    const startMin = lokaleMinuten(String(fd.get("startsAt") ?? ""));
    const bestaetigung = gebuchtAus({
      platzName: props.plaetze.find((p) => p.id === ziel.courtId)?.name,
      datum: props.datum,
      startMin,
      dauerMin: art?.dauer_minuten ?? props.anzeigeMinuten,
      artName: art?.name,
      maxSpieler: art?.max_spieler ?? 2,
      mitspieler: fd.getAll("mitspieler").filter((v) => String(v).length > 0).length,
      gaeste: fd.getAll("gast").filter((v) => String(v).trim().length > 0).length,
      ...ziel,
    });
    const vorher = new Set(props.belegungen.map((b) => b.belegung_id));
    const genau = istGebucht(fd);
    sende({
      wo: wo([ziel.courtId], new Date(ziel.startsAt)), ziel,
      aktion: () => buchen(fd), vielleicht: "Der Platz ist vielleicht schon gebucht.",
      steht: (b) => !vorher.has(b.belegung_id) && genau(b),
      sofort: () => { setNurFrei(false); setGebucht(bestaetigung); },
    });
  }

  /** „Fertig“ in der Bestätigung: Blatt zu, die neue Buchung leuchtet auf. */
  function gebuchtFertig() {
    const g = gebucht;
    setGebucht(null);
    setFenster(null);
    if (g) {
      setMarkiert(fokusNachAktion.current = { courtId: g.courtId, startsAt: g.startsAt });
    }
  }

  /** „Mitspieler eintragen“: dieselbe Buchung im Blatt zum Verwalten öffnen. */
  function gebuchtMitspieler() {
    const g = gebucht;
    const b = g && props.belegungen.find((x) => x.platz_id === g.courtId && Date.parse(x.beginn) === g.startsAt);
    if (!b) { gebuchtFertig(); return; }
    setGebucht(null);
    oeffneVerwalten(b);
  }

  /** Die Buchung im offenen Blatt, wie sie beim Öffnen war. */
  const belegung = fenster?.modus === "verwalten" ? fenster.belegung : null;
  const zu = (id: string) => ({ id, wo: belegung ? wo([belegung.platz_id], belegung.beginn) : "" });
  /** Sie leuchtet danach auf, solange es sie noch gibt. */
  const wieder = (bookingId: string) => ({ ...zu(bookingId), ziel: { bookingId } });

  function speichern(bookingId: string, mitgliedIds: string[], gaeste: string[]) {
    const neu = JSON.stringify([[...mitgliedIds].sort(), [...gaeste].sort()]);
    sende({
      ...wieder(bookingId), aktion: () => mitspielerAendern(bookingId, mitgliedIds, gaeste), vielleicht: "Die Mitspieler sind vielleicht schon gespeichert.",
      steht: (b) => b.belegung_id === bookingId && JSON.stringify([[...b.spieler_ids].sort(), [...b.gaeste].sort()]) === neu,
    });
  }

  function abbrechen(bookingId: string, grund?: string) {
    sende({ ...zu(bookingId), aktion: () => stornieren(bookingId, grund), vielleicht: "Die Buchung ist vielleicht schon storniert." });
  }

  function terminAbsagen(bookingId: string, grund?: string) {
    sende({ ...zu(bookingId), aktion: () => serienterminAbsagen(bookingId, grund), vielleicht: "Der Termin ist vielleicht schon abgesagt." });
  }

  function setzeUm(bookingId: string, courtId: string, startsAt: string, grund?: string) {
    const tag = berlinDay(new Date(startsAt));
    // An einem anderen Tag leuchtet hier nichts auf: Dann sagt der Toast, wo sie jetzt liegt.
    sende({
      ...(tag === props.datum ? wieder(bookingId) : { ...zu(bookingId), mehr: `Die Buchung ist umgesetzt, jetzt ${wo([courtId], startsAt)}.` }),
      aktion: () => umsetzen(bookingId, courtId, startsAt, grund), vielleicht: "Die Buchung ist vielleicht schon umgesetzt.",
      tag, steht: (b) => b.belegung_id === bookingId && b.platz_id === courtId && Date.parse(b.beginn) === Date.parse(startsAt),
    });
  }

  /** Sperren, ohne den Plan zu verlassen. Minuten am Tag des Plans; zweistufig, siehe SperrKnopf. */
  function sperren(
    platzIds: string[], von: number, bis: number, artSchluessel: string, grund: string, verdraengen: boolean, imWeg: (zahl: number | null) => void,
  ) {
    const [beginn, ende] = [zeitpunkt(von), zeitpunkt(bis)], vorher = new Set(props.belegungen.map((b) => b.belegung_id));
    const angaben = { platzIds, von: beginn.toISOString(), bis: ende.toISOString(), artSchluessel, grund }, genau = istGesperrt(angaben);
    sende({
      wo: wo(platzIds, beginn), ziel: { courtId: platzIds[0]!, startsAt: beginn.getTime() }, imWeg, vielleicht: "Der Platz ist vielleicht schon gesperrt.",
      aktion: () => stundeSperren({ ...angaben, verdraengen }),
      anzahl: platzIds.length,
      steht: (b) => !vorher.has(b.belegung_id) && genau(b),
    });
  }

  function sperreBearbeiten(
    belegungId: string, platzIds: string[], von: number, bis: number, artSchluessel: string, grund: string,
    verdraengen: boolean, imWeg: (zahl: number | null) => void,
  ) {
    sende({
      ...wieder(belegungId), imWeg, vielleicht: "Die Änderung ist vielleicht schon gespeichert.",
      aktion: () => sperreAendern({
        belegungId, platzIds, von: zeitpunkt(von).toISOString(), bis: zeitpunkt(bis).toISOString(), artSchluessel, grund, verdraengen,
      }),
    });
  }

  function aufheben(bookingId: string) {
    sende({ ...zu(bookingId), aktion: () => sperreAufheben(bookingId), vielleicht: "Die Sperrung ist vielleicht schon aufgehoben." });
  }

  /** `nurFilter`: Die Suche läuft schon, und es ist ein Knopf statt des Schalters. */
  function ausschreiben(bookingId: string, gesucht: boolean, filter?: PartnerFilter, nurFilter?: boolean) {
    (nurFilter ? sende : schalte)({
      ...wieder(bookingId), aktion: () => mitspielerSuchen(bookingId, gesucht, filter, nurFilter), vielleicht: "Die Suche ist vielleicht schon geändert.",
      steht: (b) => b.belegung_id === bookingId && b.sucht_mitspieler === gesucht && (!filter || JSON.stringify(filter) === JSON.stringify(partnerFilterAusZeile(b))),
    });
  }

  function austragenAus(bookingId: string) {
    sende({ ...zu(bookingId), aktion: () => austragen(bookingId), vielleicht: "Die Buchung ist vielleicht schon storniert." });
  }

  function beitreten(bookingId: string) {
    sende({
      ...wieder(bookingId), aktion: () => mitspielen(bookingId), vielleicht: "Du bist vielleicht schon eingetragen.",
      steht: (b) => b.belegung_id === bookingId && b.bin_dabei,
    });
  }

  function oeffneBuchen(courtId: string, minute: number) {
    setMeldung(null);
    setFenster({ modus: "buchen", courtId, stunde: blockVon(minute), start: minute });
  }

  function auswahlAufheben() {
    setAuswahl(null);
    if (fenster?.modus === "buchen" && !gebucht) {
      setFenster(null);
      setMeldung(null);
    }
  }

  /**
   * Eine freie Zeit waehlen; der Fokus springt auf "Buchen" in der Leiste.
   * Ein zweiter Klick auf dieselbe Zeit hebt die Wahl wieder auf.
   */
  function waehle(courtId: string, minute: number) {
    if (laeuft || gebucht) return;
    if (gewaehlt(courtId, minute)) {
      auswahlAufheben();
      return;
    }
    setAuswahl({ tag: props.datum, courtId, minute });
    // Board Plätze: am Rechner steht das Blatt rechts neben dem Plan und
    // öffnet sich mit der Wahl; die Leiste unten gibt es nur am Telefon.
    if (amRechner()) {
      oeffneBuchen(courtId, minute);
      return;
    }
    requestAnimationFrame(() => {
      if (nurFrei) {
        rasterRef.current?.closest(".plan-raster")?.querySelector(".zeit-liste [aria-pressed=true]")
          ?.scrollIntoView({ block: "nearest", behavior: "instant" });
      }
      buchenKnopf.current?.focus({ preventScroll: true });
    });
  }

  /** Die Wahl verwerfen; der Fokus geht zurueck auf die gewaehlte Zeit im Raster. */
  function verwerfen() {
    setAuswahl(null);
    rasterRef.current?.closest(".plan-raster")?.querySelector<HTMLElement>(
      nurFrei ? ".zeit-liste [aria-pressed=true]" : ".frei-slot.gewaehlt",
    )?.focus();
  }

  const gewaehlt = (courtId: string, minute: number) =>
    auswahl?.courtId === courtId && auswahl.minute === minute;

  function oeffneVerwalten(b: Belegung) {
    setMeldung(null);
    setFenster({ modus: "verwalten", belegung: b });
  }

  /**
   * Wer darf eine bestehende Buchung anfassen?
   *
   * Neben Bucher und Platzrechten auch jeder, dem sie offensteht: eine
   * ausgeschriebene Buchung ist eine Einladung, und die muss anklickbar sein,
   * ebenso ein Spiel, in dem man eingetragen ist. Andere fremde Buchungen
   * bleiben fuer Mitglieder reine Anzeige. Unter 1024 px zaehlen Platzrechte
   * nur fuer Sperrungen und Serien.
   */
  function verwaltbar(b: Belegung): boolean {
    if (props.darfPlaetze && (rechner || b.sorte === "sperrung")) return true;
    if (vergangen(lokaleMinuten(b.beginn)) || b.sorte !== "buchung") return false;
    // Ohne Namen (TCM-120) ist die Buchung fremd und sucht niemanden: nur Anzeige.
    if (namenVerborgen(b)) return false;
    // Wer eingetragen ist, öffnet sein Spiel wie der Bucher: Blatt „Du bist dabei“
    // mit „Mich austragen“ (Board Buchungsblätter, 5).
    return b.ist_eigene || b.bin_dabei || (b.sucht_mitspieler && b.frei > 0);
  }

  /** Wer oder was steht im Block. */
  function wer(b: Belegung): string {
    if (b.serie_id) return b.titel ?? b.art_name;
    // Sperrung: oben die Kategorie, der Grund steht darunter (siehe unten).
    if (b.sorte === "sperrung") return blockingLabel(b).kategorie;
    // Namen ausgeschaltet (TCM-120): „Gebucht“, die Art steht darunter.
    if (namenVerborgen(b)) return NAMEN_VERBORGEN_TEXT;
    return b.bucher_name ?? "belegt";
  }

  /** Kurzform im Raster. Bei offenen Spielen steht die Zahl neben dem Personensymbol. */
  function kurz(b: Belegung): string {
    if (b.serie_id) return b.titel ?? b.art_name;
    if (b.sorte === "sperrung") return blockingLabel(b).kategorie;
    // Wie occupancyKind (#203): wer eingetragen ist, sieht sein Spiel als „Du“.
    return b.ist_eigene || b.bin_dabei
      ? "Du"
      : namenVerborgen(b)
        ? NAMEN_VERBORGEN_TEXT
        : (b.bucher_name?.trim().split(/\s+/).at(-1) ?? "belegt");
  }

  /** Gehoert diese Belegung zur letzten erfolgreichen Aktion? */
  function istMarkiert(b: Belegung): boolean {
    if (!markiert) return false;
    if ("bookingId" in markiert) return b.belegung_id === markiert.bookingId;
    return b.platz_id === markiert.courtId && Date.parse(b.beginn) === markiert.startsAt;
  }

  // Die Markierung verblasst nach ein paar Sekunden. Sobald der Block nach
  // dem Neuladen da ist, rollt er ins Bild, falls er ausserhalb liegt.
  useEffect(() => {
    if (!markiert) return;
    const uhr = setTimeout(() => setMarkiert(null), MARKIERT_MS);
    return () => clearTimeout(uhr);
  }, [markiert]);
  useEffect(() => {
    if (!markiert) return;
    const el = [...document.querySelectorAll<HTMLElement>(".markiert")].find((e) => e.offsetParent !== null);
    el?.scrollIntoView({ block: "nearest", inline: "nearest", behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth" });
    // Nach einer Aktion steht der Fokus auf dem betroffenen Block, sobald er
    // da ist - nicht auf body, wo das geschlossene Blatt ihn liesse. Kommt
    // der neue Plan erst danach, ist es beim Umsetzen ein anderer Block.
    if (el && (fokusNachAktion.current === markiert || !fenster && document.activeElement === document.body)) {
      fokusNachAktion.current = null;
      if (el.matches("button")) el.focus({ preventScroll: true });
      else fokusAufRaster();
    }
  }, [markiert, props.belegungen]);

  /** Fallback: der Fokus auf das Raster (fokussierbarer Scroller). */
  function fokusAufRaster() {
    rasterRef.current?.querySelector<HTMLElement>(".raster-scroller")?.focus({ preventScroll: true });
  }

  /**
   * "Platz buchen" (Seitenleiste und Kachel auf Start) kommt mit
   * ?buchen=jetzt hierher, eine Karte unter "Jetzt frei" mit &platz= ihrem
   * Platz - wie in der App (U54). Das Blatt geht zur naechsten freien Zeit
   * auf. Bei einer konkreten Wahl bleiben Platz und Zeit zusammen. Danach
   * verschwinden die Parameter aus der Adresse, damit Neuladen das Blatt
   * nicht wieder oeffnet.
   */
  const parameter = useSearchParams();
  const buchenJetzt = parameter.get("buchen") === "jetzt";
  const wunschPlatz = parameter.get("platz");
  const wunschBeginn = parameter.get("ab");
  const wunschTag = parameter.get("am");
  useEffect(() => {
    if (!buchenJetzt) return;
    const adresse = new URL(window.location.href);
    adresse.searchParams.delete("buchen");
    adresse.searchParams.delete("platz");
    adresse.searchParams.delete("ab");
    adresse.searchParams.delete("am");
    window.history.replaceState(null, "", adresse.pathname + adresse.search);
    if (!istHeute) return;
    if (kontingentAus) {
      setHinweis({ ok: false, text: "Dein Kontingent ist ausgeschöpft." });
      return;
    }
    const plan = {
      day: props.datum, courtIds: props.plaetze.map((p) => p.id), openingMinutes: oeffnungMin,
      closingMinutes: schlussMin, slotMinutes: props.rasterMinuten, durationMinutes: props.dauerMinuten,
      occupied: props.belegungen, leadDays: props.vorlaufTage, now: jetzt,
    };
    const wunsch = wunschTag && wunschTag !== heute ? undefined : buchungsWunsch(plan, wunschPlatz, wunschBeginn);
    if (wunsch) {
      oeffneBuchen(wunsch.courtId, wunsch.minute);
    } else if (wunschPlatz) {
      const name = props.plaetze.find((p) => p.id === wunschPlatz)?.name ?? "Der Platz";
      setHinweis({ ok: false, text: `${name} ist zu dieser Zeit nicht mehr verfügbar. Wähle eine freie Zeit.` });
      setNurFrei(true);
    } else {
      setHinweis({ ok: false, text: "Heute ist kein Platz mehr frei." });
    }
    // Nur beim Ankommen mit dem Parameter, nicht bei jeder neuen Belegung.
  }, [buchenJetzt, wunschPlatz, wunschBeginn, wunschTag]);

  // Nur geänderte Felder hervorheben. Beim Tageswechsel bleibt das ganze Raster ruhig.
  const vorher = useRef({ tag: props.datum, daten: props.belegungen });
  useEffect(() => {
    const alt = vorher.current;
    vorher.current = { tag: props.datum, daten: props.belegungen };
    if (alt.tag !== props.datum || nurFrei || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const vorherBelegt = new Set(alt.daten.map((b) => b.belegung_id));
    const belegt = new Set(props.belegungen.map((b) => b.belegung_id));
    const raster = rasterRef.current;
    for (const id of belegt) {
      if (!vorherBelegt.has(id)) raster?.querySelector(`[data-belegung="${id}"]`)?.animate(
        [{ opacity: 0.4 }, { opacity: 1 }], { duration: 200, easing: "ease-out" },
      );
    }
    for (const b of alt.daten) {
      if (!belegt.has(b.belegung_id)) raster?.querySelector(`[data-zeit="${b.platz_id}-${lokaleMinuten(b.beginn)}"]`)?.animate(
        [{ backgroundColor: "var(--blue-soft)" }, { backgroundColor: "transparent" }], 250,
      );
    }
  }, [props.belegungen, props.datum, nurFrei]);

  // Wird die Zeit inzwischen belegt oder ist sie vorbei, verschwindet die Leiste.
  const gueltigeAuswahl =
    auswahl && !kontingentAus && startMoeglich(auswahl.courtId, auswahl.minute) ? auswahl : null;

  useEffect(() => {
    if (auswahl && !gueltigeAuswahl && !fenster && !laeuft && !gebucht) {
      setAuswahl(null);
      setHinweis({ ok: false, text: "Diese Zeit ist nicht mehr verfügbar. Bitte wähle eine andere." });
    }
  }, [auswahl, gueltigeAuswahl, fenster, laeuft, gebucht]);

  /** Bis wann der Platz ab dieser Minute frei ist - dieselbe Rechnung wie die freie Fläche. */
  function freiBis(courtId: string, minute: number): number {
    const luecke = freeGaps({
      day: props.datum, courtId, openingMinutes: oeffnungMin, closingMinutes: schlussMin,
      slotMinutes: props.rasterMinuten, durationMinutes: props.dauerMinuten, occupied: props.belegungen,
      leadDays: props.vorlaufTage, now: jetzt,
    }).find((l) => l.from <= minute && minute < l.until);
    return luecke?.until ?? minute + props.dauerMinuten;
  }

  // Dieselben Beginnzeiten und dasselbe Blatt wie im Raster, nur nach Uhrzeit gruppiert.
  const zeiten: { minute: number; plaetze: Platz[] }[] = [];
  if (nurFrei && !kontingentAus) {
    for (let m = oeffnungMin; m + props.dauerMinuten <= schlussMin; m += props.rasterMinuten) {
      const plaetze = props.plaetze.filter((p) => startMoeglich(p.id, m));
      if (plaetze.length) zeiten.push({ minute: m, plaetze });
    }
  }

  // Im Blatt stehen Platz und Zeit schon oben.
  const grund = meldung && !meldung.ok && meldung.text.replace(`${gesendet?.wo}: `, "");
  // Das Blatt behält, was es beim Öffnen zeigte. Hat derweil jemand storniert oder umgesetzt, sagt es das dazu.
  const neuer = belegung && (gesendet?.id === belegung.belegung_id ? stand : props).belegungen.find((b) => b.belegung_id === belegung.belegung_id);
  const verlegt = neuer && (neuer.platz_id !== belegung.platz_id || neuer.beginn !== belegung.beginn || neuer.ende !== belegung.ende)
    ? `${wo([neuer.platz_id], neuer.beginn)}, bis ${alsUhrzeit(lokaleMinuten(neuer.ende))}` : "";
  const anders = belegung && berlinDay(new Date(belegung.beginn)) === props.datum && (!neuer || verlegt)
    && `Diese${belegung.serie_id ? "r Termin" : belegung.sorte === "sperrung" ? " Sperrung" : " Buchung"} steht ${verlegt ? `jetzt anders im Plan: ${verlegt}.` : "nicht mehr im Plan."}`;

  return (
    <div className={`plan-buehne${fenster ? " mit-blatt" : ""}`}>

      {/* --- Das Raster: Bloecke ueber die ganze Dauer ----------------------- */}
      <div
        className="plan-raster"
        onKeyDown={(e) => {
          if (e.key === "Escape" && auswahl && !fenster) verwerfen();
        }}
      >
        {/* Am Rechner steht die Legende rechts neben der Datumsleiste (Seite). */}
        {!props.verwaltung && (
          <button type="button" className="zeiten-filter" aria-pressed={nurFrei} disabled={laeuft || !!gebucht}
            onClick={() => { setNurFrei(!nurFrei); auswahlAufheben(); }}>
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
              {nurFrei ? <path d="M4 13l5 5L20 6" /> : <path d="M3 5h18M6 12h12m-9 7h6" />}
            </svg>
            Nur freie Zeiten
          </button>
        )}
        {nurFrei ? (
          <section aria-label="Freie Zeiten" className="zeit-liste">
            {!zeiten.length && <p>{kontingentAus ? "Dein Kontingent ist ausgeschöpft." : "An diesem Tag ist keine Zeit mehr frei."}</p>}
            {zeiten.map(({ minute, plaetze }) => (
              <div key={minute} className="freie-zeit">
                <b className="tnum">{alsUhrzeit(minute)} – {alsUhrzeit(minute + props.dauerMinuten)}</b>
                <div>
                  {plaetze.map((p) => (
                    <button key={p.id} type="button" aria-label={`${p.name} um ${alsUhrzeit(minute)} wählen`}
                      aria-pressed={gewaehlt(p.id, minute)} onClick={() => waehle(p.id, minute)}>{p.name}</button>
                  ))}
                </div>
              </div>
            ))}
          </section>
        ) : <div className="raster-oben"><Legende verwaltung={props.verwaltung} /></div>}

        {/* Passen nicht alle Plätze, wischt man
            waagerecht; Zeitspalte und Kopf bleiben stehen (ios-stil.md, Abschnitt 6). */}
        <div
          ref={rasterRef}
          hidden={nurFrei}
          className="raster"
          role="region"
          aria-label="Belegung nach Plätzen"
          style={{ "--plaetze": props.plaetze.length, "--starts-pro-stunde": 60 / props.rasterMinuten, "--tag-stunden": (schlussMin - oeffnungMin) / 60 } as CSSProperties}
        >
          <div className="raster-kopf-huelle" ref={kopfHuelle}>
          <div className="raster-kopf" style={{ gridTemplateColumns: `var(--zeitspalte) repeat(${props.plaetze.length}, minmax(var(--spalte-min), 1fr))` }}>
            <div className="ecke" />
            {props.plaetze.map((platz) => {
              const st = courtStatusAt({
                day: props.datum,
                courtId: platz.id,
                minute: istHeute
                  ? nextSlotMinute({ openingMinutes: oeffnungMin, slotMinutes: props.rasterMinuten, now: jetzt })
                  : oeffnungMin,
                durationMinutes: props.dauerMinuten,
                closingMinutes: schlussMin,
                occupied: props.belegungen,
                leadDays: props.vorlaufTage,
                now: jetzt,
              });
              // Verwaltung: freie Stunden des ganzen Tags; ganz gesperrt heißt „gesperrt“.
              const belegtMin = props.belegungen
                .filter((b) => b.platz_id === platz.id)
                .reduce((s, b) => s + Math.max(0, Math.min(schlussMin, lokaleMinuten(b.ende)) - Math.max(oeffnungMin, lokaleMinuten(b.beginn))), 0);
              const freiStd = Math.max(0, schlussMin - oeffnungMin - belegtMin) / 60;
              const stunden = props.verwaltung ? String(Math.round(freiStd * 10) / 10).replace(".", ",") : "";
              const ganzGesperrt = props.belegungen.some((b) => b.platz_id === platz.id && b.sorte === "sperrung" && !b.serie_id
                && lokaleMinuten(b.beginn) <= oeffnungMin && lokaleMinuten(b.ende) >= schlussMin);
              return (
                <div key={platz.id} className="spalten-kopf" title={props.verwaltung ? undefined : `${platz.name} · ${st.text}`}>
                  <b className="dpl lang">{platz.name}</b>
                  <b className="dpl kurz" aria-hidden="true">{nummer(platz)}</b>
                  {props.verwaltung ? (
                    <small className="status-verwaltung">
                      <span className="verfuegbar-lang">{ganzGesperrt ? "gesperrt" : `${stunden} Std frei`}</span>
                      <span className="verfuegbar-kurz" aria-hidden="true">{ganzGesperrt ? "×" : `${stunden}h`}</span>
                    </small>
                  ) : (
                    <small className={`status-${st.art}`}>{st.text.replace(" – ", "–")}</small>
                  )}
                </div>
              );
            })}
          </div>
          </div>

          {/* Fokussierbar, damit man auch mit den Pfeiltasten wischen kann. */}
          <div className="raster-scroller" tabIndex={0} onScroll={mitwischen}>
          <div
            className="raster-koerper"
            style={{
              gridTemplateColumns: `var(--zeitspalte) repeat(${props.plaetze.length}, minmax(var(--spalte-min), 1fr))`,
              height: hoehe(schlussMin - oeffnungMin),
            }}
          >
            {vorbeiBis > oeffnungMin && (
              <div className="vorbei-flaeche" style={{ height: hoehe(vorbeiBis - oeffnungMin) }} aria-hidden="true" />
            )}

            <div className="raster-zeiten" aria-hidden="true">
              {stundenmarken(oeffnungMin, schlussMin).map((m) => (
                <span
                  key={m}
                  className={`stunde tnum${istHeute && verdecktVonJetzt(m, lokaleJetzt(jetzt)) ? " verdeckt" : ""}`}
                  style={{ top: hoehe(m - oeffnungMin) }}
                >
                  {String(Math.floor(m / 60)).padStart(2, "0")}{props.verwaltung ? ":00" : ""}
                </span>
              ))}
            </div>

            {props.plaetze.map((platz) => {
              const belegt = props.belegungen
                .filter((b) => b.platz_id === platz.id)
                .map((b) => ({ art: "block" as const, minute: lokaleMinuten(b.beginn), b }));
              const frei: { art: "frei"; minute: number }[] = [];
              if (!kontingentAus) {
                for (let m = oeffnungMin; m + props.dauerMinuten <= schlussMin; m += props.rasterMinuten) {
                  if (startMoeglich(platz.id, m)) frei.push({ art: "frei", minute: m });
                }
              }
              // Nach der Zeit sortiert, damit die Tabulatortaste von oben nach unten laeuft.
              const eintraege = [...belegt, ...frei].sort((a, b) => a.minute - b.minute);
              // Freie Zeit als gruene Flaeche ueber die ganze Luecke, wie am
              // Telefon (U66) - dieselbe Rechnung (freeGaps). Die Knoepfe je
              // Startzeit liegen unsichtbar darueber.
              const luecken = kontingentAus ? [] : freeGaps({
                day: props.datum, courtId: platz.id, openingMinutes: oeffnungMin, closingMinutes: schlussMin,
                slotMinutes: props.rasterMinuten, durationMinutes: props.dauerMinuten, occupied: props.belegungen,
                leadDays: props.vorlaufTage, now: jetzt,
              });

              return (
                <div key={platz.id} className="spalte" role="group" aria-label={platz.name}>
                  {stundenmarken(oeffnungMin, schlussMin).map((m) => (
                    <i
                      key={`k${m}`}
                      className="stunden-kachel"
                      style={{ top: hoehe(m - oeffnungMin, 3), height: hoehe(Math.min(60, schlussMin - m), -6) }}
                      aria-hidden="true"
                    />
                  ))}
                  {luecken.map((l) => (
                    <div
                      key={`l${l.from}`}
                      className="frei-flaeche"
                      style={{ top: hoehe(l.from - oeffnungMin, 2), height: hoehe(l.until - l.from, -4) }}
                      aria-hidden="true"
                    >
                      {l.until - l.from >= props.dauerMinuten && <span>frei bis {alsUhrzeit(l.until)}</span>}
                    </div>
                  ))}
                  {eintraege.map((e) => {
                    if (e.art === "frei") {
                      return (
                        <button
                          key={`f${e.minute}`}
                          data-zeit={`${platz.id}-${e.minute}`}
                          type="button"
                          className={`frei-slot${gewaehlt(platz.id, e.minute) ? " gewaehlt" : ""}`}
                          style={{ top: hoehe(e.minute - oeffnungMin), height: hoehe(props.rasterMinuten) }}
                          onClick={() => waehle(platz.id, e.minute)}
                          aria-label={`${platz.name} um ${alsUhrzeit(e.minute)} wählen`}
                          aria-pressed={gewaehlt(platz.id, e.minute)}
                        >
                          <span className="vorschau" style={{ height: hoehe(props.dauerMinuten, -4) }}>
                            + {alsUhrzeit(e.minute)}
                          </span>
                        </button>
                      );
                    }

                    const b = e.b;
                    const von = Math.max(oeffnungMin, lokaleMinuten(b.beginn));
                    const bis = Math.min(schlussMin, lokaleMinuten(b.ende));
                    const art = occupancyKind(b);
                    const sucht = b.sucht_mitspieler && b.frei > 0;
                    const klasse = `beleg ${ART_KLASSE[art]}${istMarkiert(b) ? " markiert" : ""}`;
                    const stil = { top: hoehe(von - oeffnungMin, 2), height: `max(${hoehe(bis - von, -4)}, 18px)` };
                    // Verwaltung (Board VwBelegung): Namen oder Titel fett, darunter Zeit und Art.
                    const nachname = (n: string) => n.trim().split(/\s+/).at(-1) ?? n;
                    const vTitel = b.serie_id
                      ? (b.titel ?? b.art_name)
                      : b.sorte === "sperrung"
                        ? blockingLabel(b).kategorie
                        : [b.bucher_name, ...b.spieler].filter(Boolean).map((n) => nachname(n!)).slice(0, 2).join(" / ")
                          + (b.spieler.length > 1 ? ` +${b.spieler.length - 1}` : "");
                    const oeffnet = verwaltbar(b);
                    // Der Knopf nennt die Zeit in seinem Vorspann, reine Anzeige liest sie hier vor. Die Namen kommen einmal, in ganzer Länge.
                    const inhalt = props.verwaltung ? (
                      <>
                        <b className="v-titel" aria-hidden="true">{vTitel || "belegt"}</b>
                        <span className="v-zeit tnum" aria-hidden={oeffnet || undefined}>
                          {alsUhrzeit(lokaleMinuten(b.beginn))}–{alsUhrzeit(lokaleMinuten(b.ende))} · {b.serie_id ? "Serie" : b.sorte === "sperrung" ? (blockingLabel(b).grund || "Sperrung") : b.art_name}
                        </span>
                        <span className="wer">{[wer(b), ...b.spieler].join(", ")}</span>
                      </>
                    ) : (
                      <>
                        <span className={sucht ? "kurz mit-gesuch" : "kurz"} aria-hidden="true">
                          {sucht ? (
                            <>
                              <span className="gesuch-name">{kurz(b)}</span>
                              <span className="gesuch-zahl">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                                  <circle cx="9" cy="8" r="3.7" />
                                  <path d="M2.5 20c0-7.5 13-7.5 13 0M19 7v6m-3-3h6" />
                                </svg>
                                {b.frei}
                              </span>
                            </>
                          ) : kurz(b)}
                        </span>
                        <span className="zeit tnum">
                          {alsUhrzeit(lokaleMinuten(b.beginn))}–{alsUhrzeit(lokaleMinuten(b.ende))}
                        </span>
                        <span className="wer">
                          {wer(b)}
                          {sucht && <span className="sucht-marke">sucht {b.frei}</span>}
                        </span>
                        {b.spieler.length > 0 && <span className="mit">{b.spieler.join(", ")}</span>}
                        {namenVerborgen(b) && <span className="mit">{b.art_name}</span>}
                        {b.sorte === "sperrung" && !b.serie_id && blockingLabel(b).grund && (
                          <span className="mit">{blockingLabel(b).grund}</span>
                        )}
                      </>
                    );

                    const info = props.verwaltung ? undefined
                      : `${platz.name} · ${alsUhrzeit(von)}–${alsUhrzeit(bis)} · ${wer(b)}`;
                    return oeffnet ? (
                      <button
                        key={b.belegung_id}
                        type="button"
                        data-belegung={b.belegung_id}
                        className={klasse}
                        title={info}
                        style={stil}
                        onClick={() => oeffneVerwalten(b)}
                        {...gesperrt(laeuft && gesendet?.id === b.belegung_id)}
                      >
                        {/* Kein aria-label: der Name muss den sichtbaren Text
                            enthalten (axe label-content-name-mismatch, etwa
                            "sucht 1"). Der Vorspann gibt nur den Zusammenhang. */}
                        <span className="sr-only">
                          Buchung {alsUhrzeit(lokaleMinuten(b.beginn))} auf {platz.name} verwalten:{" "}
                        </span>
                        {inhalt}
                      </button>
                    ) : (
                      <div key={b.belegung_id} data-belegung={b.belegung_id} className={klasse} title={info} style={stil}>
                        {inhalt}
                      </div>
                    );
                  })}
                </div>
              );
            })}

            {istHeute && lokaleJetzt(jetzt) >= oeffnungMin && lokaleJetzt(jetzt) <= schlussMin && (
              <div className="jetzt-linie" style={{ top: hoehe(lokaleJetzt(jetzt) - oeffnungMin) }} aria-hidden="true">
                <span className="tnum">{alsUhrzeit(lokaleJetzt(jetzt))}</span>
              </div>
            )}
          </div>
          </div>
        </div>
      </div>

      {gueltigeAuswahl && !fenster && (
        <BuchenLeiste
          platz={props.plaetze.find((p) => p.id === gueltigeAuswahl.courtId)?.name ?? "Platz"}
          von={gueltigeAuswahl.minute}
          bis={gueltigeAuswahl.minute + props.dauerMinuten}
          freiBis={freiBis(gueltigeAuswahl.courtId, gueltigeAuswahl.minute)}
          knopf={buchenKnopf}
          onBuchen={() => oeffneBuchen(gueltigeAuswahl.courtId, gueltigeAuswahl.minute)}
          laeuft={laeuft}
          onVerwerfen={verwerfen}
        />
      )}

      {fenster && (
        <BuchungsFenster
          key={fenster.modus === "buchen" ? `b${fenster.courtId}${fenster.start}` : `v${fenster.belegung.belegung_id}`}
          fenster={fenster}
          serien={props.serien}
          datum={props.datum}
          plaetze={props.plaetze}
          belegungen={stand.belegungen}
          arten={props.arten}
          blockungsarten={props.blockungsarten}
          verzeichnis={props.verzeichnis}
          meineId={props.meineId}
          jetzt={stand.jetzt}
          oeffnungMinuten={oeffnungMin}
          schlussMinuten={schlussMin}
          startMoeglich={(courtId, minute, dauer) => startMoeglich(courtId, minute, dauer, stand)}
          rasterMinuten={props.rasterMinuten}
          anzeigeMinuten={props.anzeigeMinuten}
          vorlaufTage={props.vorlaufTage}
          gastgebuehrCents={props.gastgebuehrCents}
          darfPlaetze={props.darfPlaetze}
          laeuft={laeuft}
          meldung={meldung}
          verlegt={verlegt}
          fehler={[grund, anders].filter(Boolean).join(" ")}
          onAnsicht={() => setMeldung(null)}
          onBuchen={platzBuchen}
          onSpeichern={speichern}
          onStornieren={abbrechen}
          onTerminAbsagen={terminAbsagen}
          onUmsetzen={setzeUm}
          onTagLaden={belegungAm}
          onSperren={sperren}
          onSperreAendern={sperreBearbeiten}
          onSperreAufheben={aufheben}
          onAusschreiben={ausschreiben}
          onBeitreten={beitreten}
          onAustragen={austragenAus}
          gebucht={gebucht}
          onGebuchtFertig={gebuchtFertig}
          onGebuchtMitspieler={gebuchtMitspieler}
          onSchliessen={() => {
            if (gebucht) { gebuchtFertig(); return; }
            setFenster(null);
            setMeldung(null);
            if (amRechner()) setAuswahl(null);
            // Die Leiste kommt zurueck; der Fokus geht auf "Buchen" statt auf body.
            requestAnimationFrame(() => buchenKnopf.current?.focus());
          }}
        />
      )}
    </div>
  );
}

const lokaleJetzt = (d: Date) => localMinutes(d);

/** Volle Stunden von der Oeffnung bis vor den Schluss: 08:00 bis 20:00. */
function stundenmarken(oeffnung: number, schluss: number): number[] {
  const out: number[] = [];
  for (let m = Math.ceil(oeffnung / 60) * 60; m < schluss; m += 60) out.push(m);
  return out;
}

/**
 * Liegt die Jetzt-Marke ueber der Stundenbeschriftung? Die Marke ist 20 px
 * hoch und mittig auf der Linie, die Beschriftung steht 4 bis 20 px unter
 * ihrer Stunde - dann bleibt nur die Marke stehen, sie nennt die Zeit ja
 * selbst (U67: "13:11 0").
 */
function verdecktVonJetzt(stunde: number, jetzt: number): boolean {
  const abstand = jetzt - stunde;
  return abstand > -11 && abstand < 41;
}

/* --- Buchen-Leiste ---------------------------------------------------------- */

/**
 * Unten über dem Inhalt: Platz und Zeit der Auswahl, daneben "Buchen"
 * (BuchenLeiste in PlaetzeBildschirm.swift). Escape verwirft die Auswahl.
 */
function BuchenLeiste({ platz, von, bis, freiBis, knopf, laeuft, onBuchen, onVerwerfen }: {
  platz: string; von: number; bis: number; freiBis: number; laeuft: boolean;
  knopf: RefObject<HTMLButtonElement | null>;
  onBuchen: () => void; onVerwerfen: () => void;
}) {
  return (
    <div
      className="buchen-leiste"
      role="region"
      aria-label="Auswahl"
      onKeyDown={(e) => { if (e.key === "Escape") onVerwerfen(); }}
    >
      <div className="text">
        <b className="tnum">{platz} · {alsUhrzeit(von)} – {alsUhrzeit(bis)}</b>
        <small className="tnum">frei bis {alsUhrzeit(freiBis)}</small>
      </div>
      <button
        ref={knopf}
        type="button"
        className="knopf haupt"
        onClick={onBuchen}
        aria-label={`${platz} um ${alsUhrzeit(von)} Uhr buchen`}
        {...gesperrt(laeuft)}
      >
        Buchen
      </button>
    </div>
  );
}

/* --- Legende --------------------------------------------------------------- */

export function Legende({ verwaltung }: { verwaltung?: boolean } = {}) {
  if (verwaltung) {
    return (
      <ul className="legende verwaltung" aria-label="Legende">
        <li><i className="belegt" aria-hidden="true" />Buchung</li>
        <li><i className="serie-voll" aria-hidden="true" />Serie (Training, Medenspiel)</li>
        <li><i className="gesperrt" aria-hidden="true" />Sperrung</li>
        <li><i className="jetzt" aria-hidden="true" />Jetzt</li>
        <li className="freie-stunden">h = freie Stunden · × = gesperrt</li>
      </ul>
    );
  }
  const eintraege: { name: string; art: TimelineKind | "frei" | "vorbei" }[] = [
    { name: "frei", art: "frei" },
    { name: "belegt", art: "belegt" },
    { name: "Du", art: "eigen" },
    { name: "sucht Mitspieler", art: "sucht" },
    { name: "Training", art: "serie" },
    { name: "gesperrt", art: "gesperrt" },
    { name: "vorbei", art: "vorbei" },
  ];
  return (
    <ul className="legende" aria-label="Legende">
      {eintraege.map((e) => (
        <li key={e.art}>
          <i className={e.art} aria-hidden="true" />
          {e.name}
        </li>
      ))}
    </ul>
  );
}
