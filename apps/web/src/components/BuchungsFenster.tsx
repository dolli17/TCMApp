"use client";

import { Vereinsbild } from "@/components/Vereinsbild";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import {
  berlinTime, blockingLabel, bookingActions, bookingTypeInfo, checkPlayers, dayLabel, istEingeschraenkt, lkText,
  missingPlayers, namenVerborgen, NAMEN_VERBORGEN_TEXT, otherPlayersLabel, partnerFilterAusEingabe, partnerFilterAusZeile, partnerFilterText,
  timeToMinutes, umsetzZiele, LK_MAX, LK_MIN, PARTNER_FUER_TEXT, VERBINDUNGSFEHLER_TEXT, type PartnerFilter, type PartnerFuer, type UmsetzZiel,
} from "@tcm/core";
import type { AktionsErgebnis } from "@/app/plan/aktionen";
import {
  alsUhrzeit, lokaleMinuten,
  type Belegung, type Blockungsart, type Buchungsart, type Fenster, type Mitglied, type Platz,
} from "@/components/Belegungsplan";
import { initialen, Mitspielersuche, type MitspielerHandle } from "@/components/Mitspielersuche";
import type { Meldung } from "@/components/Rueckmeldung";
import { SperrGrund } from "@/components/SperrGrund";
import { SperrKnopf } from "@/components/SperrKnopf";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { amRechner } from "@/lib/breite";
import { GebuchtAnsicht, type Gebucht } from "@/components/GebuchtAnsicht";

/** Eine Serie, wie die Verwaltung sie im Blatt eines Serientermins zeigt (Board VwBelegung). */
export interface SerieKurz { id: string; wochentag: number; gueltig_bis: string; kuenftige: number; platz_name: string }

interface Props {
  /** Nur in der Verwaltung: Serien, damit ein Serientermin Wiederholung und Rest zeigt. */
  serien?: SerieKurz[];
  fenster: Fenster;
  datum: string;
  plaetze: Platz[];
  /** Belegung des Tages, der im Plan zu sehen ist - fuer die Ziele beim Umsetzen. */
  belegungen: Belegung[];
  arten: Buchungsart[];
  /** Kategorien einer Sperrung, die erste ist die Vorgabe. */
  blockungsarten: Blockungsart[];
  verzeichnis: Mitglied[];
  /** Eigene Mitglieds-Id, damit man sich nicht selbst als Mitspieler waehlt. */
  meineId: string | null;
  /** Jetzt, mit der Uhr des Plans - entscheidet, ob eine Buchung schon laeuft. */
  jetzt: Date;
  oeffnungMinuten: number;
  schlussMinuten: number;
  /** Gleiche Prüfung wie im Plan, jeweils für die Dauer der gewählten Spielart. */
  startMoeglich: (courtId: string, minute: number, dauer: number) => boolean;
  rasterMinuten: number;
  anzeigeMinuten: number;
  /** Wie viele Tage im Voraus der Plan reicht - so weit geht die Tagesleiste beim Umsetzen. */
  vorlaufTage: number;
  /** Gastgebuehr je Gast in Cent. */
  gastgebuehrCents: number;
  /** Vorstand, App Admin oder Platzwart: sperren, am Rechner auch fremde Buchungen verwalten. */
  darfPlaetze: boolean;
  laeuft: boolean;
  /** Das Ergebnis, für den Haken im Knopf (useAbschluss). */
  meldung: Meldung | null;
  /** Warum es nicht geklappt hat, steht ueber dem Hauptknopf. */
  fehler: string;
  /** Wohin jemand die Buchung verlegt hat, seit das Blatt offen ist */
  verlegt: string;
  /** Eine andere Ansicht des Blatts: Der Fehler gehoert zur vorigen. */
  onAnsicht: () => void;
  onBuchen: (fd: FormData) => void;
  onSpeichern: (bookingId: string, mitgliedIds: string[], gaeste: string[]) => void;
  onStornieren: (bookingId: string, grund?: string) => void;
  onTerminAbsagen: (bookingId: string, grund?: string) => void;
  /** startsAt als ISO-Zeitstempel, schon in Berliner Zeit gebildet. */
  onUmsetzen: (bookingId: string, courtId: string, startsAt: string, grund?: string) => void;
  /** Belegung eines anderen Tages, fuer das Umsetzen dorthin. */
  onTagLaden: (tag: string) => Promise<AktionsErgebnis & { belegung?: Belegung[] }>;
  /** imWeg: wie viele Buchungen dort liegen, wenn ohne Verdraengen abgebrochen wurde; sonst null. */
  onSperren: (
    platzIds: string[], von: number, bis: number, typCode: string, grund: string, verdraengen: boolean, imWeg: (zahl: number | null) => void,
  ) => void;
  /** Wie onSperren, fuer eine bestehende Sperrung. Minuten am Tag des Plans. */
  onSperreAendern: (
    bookingId: string, platzIds: string[], von: number, bis: number, typCode: string, grund: string,
    verdraengen: boolean, imWeg: (zahl: number | null) => void,
  ) => void;
  onSperreAufheben: (bookingId: string) => void;
  /** nurFilter: die Suche lief schon, nur "Nur für …" aendert sich. */
  onAusschreiben: (bookingId: string, gesucht: boolean, filter?: PartnerFilter, nurFilter?: boolean) => void;
  onBeitreten: (bookingId: string) => void;
  /** Als Mitspieler austragen (buchung_austragen). */
  onAustragen: (bookingId: string) => void;
  onSchliessen: () => void;
  /** Nach dem Buchen: die Bestätigung statt des Formulars. */
  gebucht?: Gebucht | null;
  onGebuchtFertig?: () => void;
  onGebuchtMitspieler?: () => void;
}

const TAG = new Intl.DateTimeFormat("de-DE", {
  weekday: "long", day: "numeric", month: "long", timeZone: "UTC",
});
/** "Montag, 28. September" - der Tag kommt als JJJJ-MM-TT und wird mittags gelesen. */
const tagText = (tag: string) => TAG.format(new Date(`${tag}T12:00:00Z`));

function buchungstag({ datum, jetzt, serien }: Props): string {
  return serien ? tagText(datum) : dayLabel(`${datum}T12:00:00Z`, jetzt);
}

/**
 * Das Buchungsblatt (docs/design/clubhaus, Abschnitt 4 - im Web weiter als
 * <dialog class="fenster">): dieselben Felder in derselben Reihenfolge wie
 * das Blatt der App. Am Telefon faehrt es von unten herein, ab 768 px steht
 * es in der Mitte.
 *
 * Das native <dialog>-Element statt einer nachgebauten Overlay-Loesung: es
 * bringt Fokusfalle, Escape zum Schliessen und Inertheit des Hintergrunds
 * mit - drei Dinge, die von Hand regelmaessig schieflaufen.
 */
export function BuchungsFenster(props: Props) {
  const dialog = useRef<HTMLDialogElement>(null);
  // Gilt, bis das Blatt zugeht: Wird das Fenster schmaler oder breiter, geht keine Eingabe verloren.
  const [rechner] = useState(amRechner);

  useEffect(() => {
    const el = dialog.current;
    if (!el || el.open) return;
    // Board Plätze: am Rechner steht das Blatt rechts neben dem Plan, der Plan
    // bleibt bedienbar. Am Telefon faehrt es als Blatt von unten herein.
    if (rechner) {
      el.show();
      el.querySelector<HTMLElement>(".blatt-zu")?.focus({ preventScroll: true });
    } else {
      el.showModal();
    }
  }, [rechner]);

  return (
    <dialog
      ref={dialog}
      className="fenster blatt blatt-neu"
      // Nur das eigene Schließen zählt, nicht das einer Rückfrage darin.
      onClose={(e) => { if (e.target === dialog.current) props.onSchliessen(); }}
      onCancel={(e) => { if (e.target === dialog.current) props.onSchliessen(); }}
      onKeyDown={(e) => {
        // Ein nicht modaler Dialog schliesst nicht von selbst mit Escape.
        if (e.key === "Escape" && rechner && !e.defaultPrevented) {
          e.preventDefault();
          props.onSchliessen();
        }
      }}
      onClick={(e) => {
        // Klick auf die Flaeche neben dem Fenster schliesst es. Das Ziel ist
        // nur dann der Dialog selbst, wenn wirklich daneben geklickt wurde.
        if (e.target === dialog.current && !rechner) dialog.current?.close();
      }}
      aria-label={props.gebucht ? "Gebucht" : props.fenster.modus === "buchen" ? "Platz buchen" : "Buchung verwalten"}
    >
      <div className="griff" aria-hidden="true" />
      {props.gebucht ? (
        <GebuchtAnsicht
          gebucht={props.gebucht}
          onFertig={() => props.onGebuchtFertig?.()}
          onMitspieler={() => props.onGebuchtMitspieler?.()}
        />
      ) : props.fenster.modus === "buchen" ? (
        <BuchenInhalt {...props} fenster={props.fenster} />
      ) : (
        <VerwaltenInhalt {...props} fenster={props.fenster} rechner={rechner} />
      )}
    </dialog>
  );
}

/**
 * Kopf eines Blatts (Board Buchungsblätter): oben links Kicker oder Marke,
 * rechts „Bearbeiten“ und Schließen; darunter groß die Zeit, klein der Ort.
 */
function Kopf({ kicker, marke, titel, ort, onBearbeiten, onSchliessen, klein }: {
  kicker?: string; marke?: ReactNode; titel: string; ort?: string;
  onBearbeiten?: () => void; onSchliessen: () => void;
  /** Ein Satz statt einer Zeit („Anderer Platz oder andere Zeit“) */
  klein?: boolean;
}) {
  return (
    <div className="fenster-kopf blatt-kopf">
      <div className="blatt-kopf-zeile">
        {marke ?? (kicker ? <p className="blatt-kicker">{kicker}</p> : <span />)}
        <span className="blatt-kopf-knoepfe">
          {onBearbeiten && (
            <button type="button" className="blatt-bearbeiten" onClick={onBearbeiten}>Bearbeiten</button>
          )}
          <button type="button" className="blatt-zu" aria-label="Schließen" onClick={onSchliessen}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="M6 6l12 12M18 6 6 18" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
            </svg>
          </button>
        </span>
      </div>
      <h2 className={`blatt-zeit tnum${klein ? " satz" : ""}`}>{titel}</h2>
      {ort && <p className="blatt-ort">{ort}</p>}
    </div>
  );
}

const MARKE = {
  dein: <span className="blatt-marke gelb">Dein Spiel</span>,
  dabei: <span className="blatt-marke gelb">Du bist dabei</span>,
  sucht: <span className="blatt-marke blau">Mitspieler gesucht</span>,
};

function SperrSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" focusable="false">
      <path d="M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3" />
    </svg>
  );
}

function SerienSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" focusable="false">
      <path d="M4 9h13l-3-3M20 15H7l3 3" />
    </svg>
  );
}

/**
 * Fehler der Datenbank - ueber dem Hauptknopf, damit man ihn beim Klicken sieht. Beim Haken danach geht er, sein Platz
 * bleibt: Sonst rutschte der Knopf weg.
 */
function Fehler({ fehler, meldung }: Pick<Props, "fehler" | "meldung">) {
  const zuletzt = useRef(fehler);
  if (!meldung?.danach) zuletzt.current = fehler;
  const text = zuletzt.current;
  if (!text) return null;
  return (
    <div className="blatt-fehler" role="alert" style={meldung?.danach && { visibility: "hidden" }}>
      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
        <path d="M12 4 2.5 20h19zM12 10v4.5M12 17.2v.3" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      <span>{text}</span>
    </div>
  );
}

/** "Mitspieler gesucht" als Schalter mit Erklaerung - ohne sie raet man, was das bewirkt. */
function GesuchtKarte({ an, onWechsel, deaktiviert }: {
  an: boolean; onWechsel: (an: boolean) => void; deaktiviert?: boolean;
}) {
  return (
    <label className="gesucht-karte">
      <span>
        <b>Mitspieler gesucht</b>
        <small>Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.</small>
      </span>
      <input
        type="checkbox"
        role="switch"
        className="schalter-feld"
        checked={an}
        disabled={deaktiviert}
        onChange={(e) => onWechsel(e.target.checked)}
      />
    </label>
  );
}

/** Ein Feld mit kleinem Namen im Rahmen (Board: „Grund (freiwillig)“, „Von“). */
function BlattFeld({ name, fehler, children }: { name: string; fehler?: boolean; children: ReactNode }) {
  return (
    <label className={`blatt-feld${fehler ? " fehler" : ""}`}>
      <span>{name}</span>
      {children}
    </label>
  );
}

/** Kategorie einer Sperrung als Kapseln (Board: Training, Verbandsspiel, Platzpflege). */
function KategorieWahl({ arten, wert, onWert }: {
  arten: { schluessel: string; name: string }[]; wert: string; onWert: (code: string) => void;
}) {
  const kennung = useId();
  return (
    <fieldset className="blatt-gruppe">
      <legend className="blatt-abschnitt">Kategorie</legend>
      <div className="kapsel-wahl" role="radiogroup" aria-label="Kategorie">
        {arten.map((a) => (
          <label key={a.schluessel} className="kapsel">
            <input type="radio" name={`${kennung}-kategorie`} value={a.schluessel} checked={wert === a.schluessel} onChange={() => onWert(a.schluessel)} />
            <span>{a.name}</span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}

/** Plätze als Kreise mit Alle/Keinen (Board: Platz sperren, Sperrung bearbeiten). */
function PlatzKreise({ plaetze, gewaehlt, onWahl }: {
  plaetze: Platz[]; gewaehlt: string[]; onWahl: (ids: string[]) => void;
}) {
  const kennung = useId();
  return (
    <div className="blatt-gruppe" role="group" aria-labelledby={`${kennung}-plaetze`}>
      <div className="blatt-abschnitt-kopf">
        <span className="blatt-abschnitt" id={`${kennung}-plaetze`}>Plätze</span>
        <span className="alle-keinen">
          <button type="button" className="textknopf" onClick={() => onWahl(plaetze.map((p) => p.id))}>Alle</button>
          <button type="button" className="textknopf" onClick={() => onWahl([])}>Keinen</button>
        </span>
      </div>
      <div className="platz-kreise">
        {plaetze.map((p) => {
          const an = gewaehlt.includes(p.id);
          return (
            <button
              key={p.id}
              type="button"
              className="dpl platz-kreis"
              aria-pressed={an}
              aria-label={p.name}
              onClick={() => onWahl(an ? gewaehlt.filter((x) => x !== p.id) : [...gewaehlt, p.id])}
            >
              {p.kurzname.replace(/^P/, "")}
            </button>
          );
        })}
      </div>
    </div>
  );
}

/** Was in den drei Feldern von "Nur für …" steht - als Text, wie getippt. */
interface FilterFelder { von: string; bis: string; fuer: string }

/** Felder aus einem gespeicherten Filter; offene Grenzen zeigen 1 bzw. 25. */
function filterFelder(f: PartnerFilter): FilterFelder {
  return {
    von: lkText(f.lkVon ?? LK_MIN),
    bis: lkText(f.lkBis ?? LK_MAX),
    fuer: f.fuer ?? "",
  };
}

// Die Werte sind die des Enums geschlecht (PartnerFuer im Kern); andere
// verwirft partnerFilterAusEingabe still.
const FUER_AUSWAHL = [
  { wert: "", text: "Alle" },
  { wert: "weiblich", text: PARTNER_FUER_TEXT.weiblich },
  { wert: "maennlich", text: PARTNER_FUER_TEXT.maennlich },
] as const satisfies readonly { wert: PartnerFuer | ""; text: string }[];

/**
 * "Nur für …" unter "Mitspieler gesucht": LK-Bereich und Damen/Herren.
 *
 * Standard ist 1–25 und Alle, also keine Einschraenkung. Mit name-Attributen
 * im Buchen-Formular, ohne im Verwalten-Blatt (dort schickt ein eigener Knopf).
 */
function SuchFilter({ felder, onFelder, mitNamen, deaktiviert }: {
  felder: FilterFelder;
  onFelder: (f: FilterFelder) => void;
  mitNamen?: boolean;
  deaktiviert?: boolean;
}) {
  const kennung = useId();
  return (
    <fieldset className="suchfilter blatt-gruppe" disabled={deaktiviert}>
      <legend className="blatt-abschnitt">Gesucht</legend>
      <div className="kapsel-wahl">
        <span className="kapsel lk-kapsel">
          <span aria-hidden="true">LK</span>
          <input
            type="text"
            inputMode="decimal"
            aria-label="LK von"
            name={mitNamen ? "lkVon" : undefined}
            value={felder.von}
            maxLength={6}
            onChange={(e) => onFelder({ ...felder, von: e.target.value })}
          />
          <span aria-hidden="true">–</span>
          <input
            type="text"
            inputMode="decimal"
            aria-label="LK bis"
            name={mitNamen ? "lkBis" : undefined}
            value={felder.bis}
            maxLength={6}
            onChange={(e) => onFelder({ ...felder, bis: e.target.value })}
          />
        </span>
        <span className="kapsel-gruppe" role="radiogroup" aria-label="Für wen">
          {FUER_AUSWAHL.map((a) => (
            <label key={a.wert} className="kapsel">
              <input
                type="radio"
                name={mitNamen ? "partnerFuer" : `${kennung}-fuer`}
                value={a.wert}
                checked={felder.fuer === a.wert}
                onChange={() => onFelder({ ...felder, fuer: a.wert })}
              />
              <span>{a.text}</span>
            </label>
          ))}
        </span>
      </div>
      <small className="suchfilter-hinweis">1 ist die beste LK, 25 die schwächste. 1 bis 25 heißt: alle.</small>
    </fieldset>
  );
}

function BuchenInhalt(props: Props & { fenster: Extract<Fenster, { modus: "buchen" }> }) {
  const platz = props.plaetze.find((p) => p.id === props.fenster.courtId);
  const stunde = props.fenster.stunde;
  const kennung = useId();

  // Halbe Stunden desselben Blocks, damit belegte Haelften sichtbar bleiben
  // statt einfach zu fehlen.
  const haelften: number[] = [];
  for (let m = stunde; m < stunde + props.anzeigeMinuten; m += props.rasterMinuten) haelften.push(m);

  const [start, setStart] = useState(props.fenster.start);
  const [art, setArt] = useState(props.arten[0]?.schluessel ?? "einzel");
  const [mitglieder, setMitglieder] = useState<string[]>([]);
  const [gaeste, setGaeste] = useState<string[]>([]);
  const [sucheMitspieler, setSucheMitspieler] = useState(false);
  const [filter, setFilter] = useState<FilterFelder>(() => filterFelder({ lkVon: null, lkBis: null, fuer: null }));
  const [sperre, setSperre] = useState<true | null>(null);

  const gewaehlt = props.arten.find((a) => a.schluessel === art);
  const dauer = gewaehlt?.dauer_minuten ?? 60;
  const startzeiten = haelften.filter((minute) => props.startMoeglich(props.fenster.courtId, minute, dauer));
  const zeitFehlt = !startzeiten.includes(start);
  const maxWeitere = Math.max((gewaehlt?.max_spieler ?? 2) - 1, 0);
  const anzahl = mitglieder.length + gaeste.length;
  const nochPlatz = anzahl < maxWeitere;

  // Ueber berlinTime, nicht ueber new Date(...): der Konstruktor rechnet in
  // der Zeitzone des Geraets. Ein Rechner, der auf London steht, haette hier
  // eine um eine Stunde verschobene Startzeit an die Datenbank geschickt.
  const startZeitpunkt = berlinTime(props.datum, start);

  // Dieselbe Besetzungsregel wie buchung_anlegen: ein Doppel braucht drei
  // Spieler, wer Mitspieler sucht, darf unterbesetzt buchen - genau dafuer ist
  // der Schalter da.
  const besetzung = gewaehlt
    ? checkPlayers(bookingTypeInfo(gewaehlt), mitglieder.length, gaeste.length, sucheMitspieler && nochPlatz)
    : null;
  const besetzungFehlt = besetzung !== null && !besetzung.ok ? besetzung.reason : null;
  const fehlen = gewaehlt && !(sucheMitspieler && nochPlatz)
    ? missingPlayers(bookingTypeInfo(gewaehlt), mitglieder.length, gaeste.length)
    : 0;
  // Der Grund steht ueber dem Knopf (HANDOFF: Meldungen ueber dem Knopf) und
  // sagt, was als Naechstes zu tun ist - nicht, gegen welche Regel man verstoesst.
  const filterPruefung = sucheMitspieler && nochPlatz ? partnerFilterAusEingabe(filter.von, filter.bis, filter.fuer) : null;
  const sperrHinweis = zeitFehlt
    ? "Diese Zeit ist nicht mehr frei. Bitte wähle eine andere."
    : fehlen > 0
    ? `Noch ${fehlen} Mitspieler wählen${nochPlatz ? " – oder „Mitspieler gesucht“ einschalten" : ""}.`
    : filterPruefung && !filterPruefung.ok ? filterPruefung.meldung : besetzungFehlt;
  const hinweisId = useId();
  const suche = useRef<MitspielerHandle>(null);

  function spielformWechseln(neu: string) {
    setArt(neu);
    // Wer von Doppel auf Einzel wechselt, hat womoeglich zu viele Leute
    // eingetragen; die ueberzaehligen fallen hinten weg.
    const max = Math.max((props.arten.find((a) => a.schluessel === neu)?.max_spieler ?? 2) - 1, 0);
    const m = mitglieder.slice(0, max);
    setMitglieder(m);
    setGaeste(gaeste.slice(0, Math.max(0, max - m.length)));
  }

  // Sperren ist eine eigene Ansicht des Blatts (Board Buchungsblätter, 10):
  // Plätze, Von/Bis, Kategorie, Grund, darunter der Knopf.
  if (sperre !== null) {
    return <SperrenAnsicht {...props} start={{ platzIds: [props.fenster.courtId], von: stunde, bis: stunde + props.anzeigeMinuten }} onZu={() => { setSperre(null); props.onAnsicht(); }} />;
  }

  const ort = `${platz?.name ?? "Platz"} · ${buchungstag(props)}`;
  const blockiert = sperrHinweis !== null && !props.laeuft;

  return (
    <>
      <Kopf
        kicker="Neue Buchung"
        titel={`${alsUhrzeit(start)} – ${alsUhrzeit(start + dauer)}`}
        ort={ort}
        onSchliessen={props.onSchliessen}
      />

      <form className="fenster-inhalt" onSubmit={(e) => { e.preventDefault(); if (!zeitFehlt) props.onBuchen(new FormData(e.currentTarget)); }}>
        <input type="hidden" name="courtId" value={props.fenster.courtId} />
        <input type="hidden" name="startsAt" value={startZeitpunkt.toISOString()} />
        {mitglieder.map((id) => <input key={id} type="hidden" name="mitspieler" value={id} />)}
        {gaeste.map((g, i) => <input key={`g${i}`} type="hidden" name="gast" value={g} />)}
        {sucheMitspieler && nochPlatz && (
          <input type="hidden" name="partnerWanted" value="1" />
        )}

        {haelften.length > 1 && (
          <fieldset className="blatt-gruppe startwahl">
            <legend className="blatt-abschnitt">Beginn</legend>
            <div className="wahl-raster">
              {haelften.map((m) => {
                const frei = startzeiten.includes(m);
                return (
                  <label key={m} className="wahl-kapsel" title={frei ? undefined : "Zu dieser Zeit ist der Platz nicht mehr frei"}>
                    <input
                      type="radio"
                      name={`${kennung}-beginn`}
                      value={m}
                      checked={start === m}
                      disabled={!frei}
                      onChange={() => setStart(m)}
                    />
                    <span className="tnum">{alsUhrzeit(m)}</span>
                  </label>
                );
              })}
            </div>
          </fieldset>
        )}

        <fieldset className="blatt-gruppe">
          <legend className="blatt-abschnitt">Spielform</legend>
          <div className="wahl-raster">
            {props.arten.map((a) => (
              <label key={a.schluessel} className="wahl-karte">
                <input
                  type="radio"
                  name="bookingType"
                  value={a.schluessel}
                  checked={art === a.schluessel}
                  onChange={() => spielformWechseln(a.schluessel)}
                />
                <span>
                  <b>{a.name}</b>
                  <small>{a.max_spieler} Spieler · {a.dauer_minuten} Min</small>
                </span>
              </label>
            ))}
          </div>
        </fieldset>

        {/* Sich selbst mitzunehmen weist die Datenbank ab - der Bucher zaehlt
            ohnehin mit. */}
        <Mitspielersuche
          verzeichnis={props.verzeichnis.filter((m) => m.id !== props.meineId)}
          mitglieder={mitglieder}
          gaeste={gaeste}
          maxWeitere={maxWeitere}
          umfang={gewaehlt ? otherPlayersLabel(bookingTypeInfo(gewaehlt)) : ""}
          gefragt={fehlen > 0}
          gastgebuehrCents={props.gastgebuehrCents}
          onMitglieder={setMitglieder}
          onGaeste={setGaeste}
          ref={suche}
        />

        {nochPlatz && <GesuchtKarte an={sucheMitspieler} onWechsel={setSucheMitspieler} />}
        {nochPlatz && sucheMitspieler && <SuchFilter felder={filter} onFelder={setFilter} mitNamen />}

        {/* Sperren ist keine Buchung: der Knopf schickt das Formular nicht ab. */}
        {props.darfPlaetze && (
          <button type="button" className="blatt-zeile" onClick={() => { setSperre(true); props.onAnsicht(); }}>
            <span className="symbolkreis" aria-hidden="true"><SperrSymbol /></span>
            <span className="text">
              <b>Stattdessen sperren</b>
              <small>Nur mit Platzrechten</small>
            </span>
            <svg className="pfeil" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="m9 6 6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </button>
        )}

        <div className="blatt-fuss">
          <Fehler {...props} />
          {blockiert && <p className="hinweis besetzung" id={hinweisId} role="status">{sperrHinweis}</p>}
          {/* aria-disabled statt disabled: ein gesperrter Knopf nimmt dann noch
              Klicks an und fuehrt zur Mitspielersuche, statt stumm zu bleiben. */}
          <button
            className={`knopf haupt gross block${blockiert ? " wartet" : ""}`}
            disabled={props.laeuft}
            aria-disabled={blockiert || undefined}
            aria-describedby={blockiert ? hinweisId : undefined}
            onClick={(e) => {
              if (sperrHinweis === null) return;
              e.preventDefault();
              if (!zeitFehlt) suche.current?.suchen();
            }}
          >
            <KnopfInhalt laedt={props.laeuft} ladetext="Wird gebucht…">
              {`${platz?.name ?? "Platz"} buchen`}
            </KnopfInhalt>
          </button>
          <p className="fussnote">Stornieren geht bis Spielbeginn.</p>
        </div>
      </form>
    </>
  );
}

/**
 * Platz sperren (Board Buchungsblätter, 10): mehrere Plätze, Von und Bis,
 * Kategorie und Grund. Liegen Buchungen im Weg, nennt der erste Versuch ihre
 * Zahl, und erst der zweite verdraengt sie.
 */
function SperrenAnsicht(props: Props & { start: { platzIds: string[]; von: number; bis: number }; onZu: () => void }) {
  const [plaetze, setPlaetze] = useState(props.start.platzIds);
  const [von, setVon] = useState(alsUhrzeit(props.start.von));
  const [bis, setBis] = useState(alsUhrzeit(Math.min(props.start.bis, 24 * 60 - 1)));
  // Vorgabe bleibt die Platzpflege, wie vor der Kategoriewahl; sonst die erste.
  const [art, setArt] = useState(
    props.blockungsarten.find((a) => a.schluessel === "platzpflege")?.schluessel ?? props.blockungsarten[0]?.schluessel ?? "platzpflege",
  );
  const [grund, setGrund] = useState("");
  const [kollisionen, setKollisionen] = useState<number | null>(null);

  const vonMin = von ? timeToMinutes(von) : NaN;
  const bisMin = bis ? timeToMinutes(bis) : NaN;
  const zeitOk = Number.isFinite(vonMin) && Number.isFinite(bisMin) && bisMin > vonMin;

  function neu<T>(setzen: (w: T) => void) {
    return (w: T) => {
      setzen(w);
      setKollisionen(null);
    };
  }

  return (
    <>
      <Kopf
        kicker="Platz sperren"
        titel={zeitOk ? `${von} – ${bis}` : "Platz sperren"}
        ort={tagText(props.datum)}
        onSchliessen={props.onSchliessen}
      />
      <div className="fenster-inhalt">
        <PlatzKreise plaetze={props.plaetze} gewaehlt={plaetze} onWahl={neu(setPlaetze)} />
        <div className="blatt-zwei">
          <BlattFeld name="Von">
            <KapselFeld type="time" step={props.rasterMinuten * 60} value={von} onChange={(e) => neu(setVon)(e.target.value)} />
          </BlattFeld>
          <BlattFeld name="Bis">
            <KapselFeld type="time" step={props.rasterMinuten * 60} value={bis} onChange={(e) => neu(setBis)(e.target.value)} />
          </BlattFeld>
        </div>
        <KategorieWahl arten={props.blockungsarten} wert={art} onWert={neu(setArt)} />
        <BlattFeld name="Grund (freiwillig)">
          <input type="text" value={grund} placeholder=" " onChange={(e) => setGrund(e.target.value)} />
        </BlattFeld>
        {kollisionen !== null && <Verdraengt anzahl={kollisionen} />}
        <div className="blatt-fuss">
          <Fehler {...props} />
          <SperrKnopf
            zahl={kollisionen}
            laeuft={props.laeuft}
            aus={plaetze.length === 0 || !zeitOk}
            erfolg={props.meldung}
            ladetext="Wird gesperrt…"
            onKlick={() => props.onSperren(plaetze, vonMin, bisMin, art, grund, kollisionen !== null, setKollisionen)}
          >
            Sperren
          </SperrKnopf>
          <button type="button" className="textknopf zurueck" onClick={props.onZu}>Zurück zur Buchung</button>
          {!props.laeuft && kollisionen === null && (
            <SperrGrund
              grund={plaetze.length === 0 ? "Erst einen Platz wählen." : !zeitOk ? "Das Ende muss nach dem Beginn liegen." : null}
            />
          )}
        </div>
      </div>
    </>
  );
}

function VerwaltenInhalt(props: Props & { fenster: Extract<Fenster, { modus: "verwalten" }>; rechner: boolean }) {
  const b = props.fenster.belegung;
  const platz = props.plaetze.find((p) => p.id === b.platz_id);

  const [mitglieder, setMitglieder] = useState<string[]>(b.spieler_ids ?? []);
  const [gaeste, setGaeste] = useState<string[]>(b.gaeste ?? []);
  const [ansicht, setzeAnsicht] = useState<"haupt" | "spieler" | "umsetzen" | "sperre" | "storno">("haupt");
  const setAnsicht = (neu: typeof ansicht) => { setzeAnsicht(neu); props.onAnsicht(); };
  // Gefragt war nach dem alten Platz: Dann beginnt die Rückfrage von vorn.
  useEffect(() => { if (props.verlegt) setzeAnsicht((a) => (a === "storno" ? "haupt" : a)); }, [props.verlegt]);
  const [grund, setGrund] = useState("");
  const grundHinweis = useId();
  const [geteilt, setGeteilt] = useState(false);
  const gespeicherterFilter = partnerFilterAusZeile({
    lk_von: b.suche_lk_von, lk_bis: b.suche_lk_bis, fuer: b.suche_fuer,
  });
  const [filter, setFilter] = useState<FilterFelder>(() => filterFelder(gespeicherterFilter));
  const filterPruefung = partnerFilterAusEingabe(filter.von, filter.bis, filter.fuer);
  const filterGeaendert =
    filterPruefung.ok && JSON.stringify(filterPruefung.filter) !== JSON.stringify(gespeicherterFilter);
  const filterZusatz = istEingeschraenkt(gespeicherterFilter) ? partnerFilterText(gespeicherterFilter) : null;

  const art = props.arten.find((a) => a.schluessel === b.art_schluessel);
  const maxWeitere = Math.max((art?.max_spieler ?? 4) - 1, 0);
  const anfang = new Date(b.beginn).getTime();
  const ende = new Date(b.ende).getTime();
  const laeuftSchon = anfang <= props.jetzt.getTime();
  const laeuftGerade = laeuftSchon && ende > props.jetzt.getTime();

  // Eine Blockung hat keine Mitspieler - dort bleibt nur das Aufheben.
  const nurStorno = b.sorte === "sperrung";
  // Fremde Buchungen verwaltet man am Rechner; darunter zählen Platzrechte
  // nur für Sperrungen und Serientermine (wie Verwalten in PlaetzeLogik.kt).
  const platzrechte = props.darfPlaetze && (props.rechner || nurStorno);

  // Drei Rollen an demselben Blatt: der Bucher verwaltet, wer Platzrechte
  // hat, verwaltet fremd, und wer nur eingeladen ist, kann ausschliesslich
  // mitspielen oder sich austragen. Ab Spielbeginn bleibt nur, wer
  // Platzrechte hat - so eng wie die RPCs (bookingActions).
  const darf = bookingActions({
    startsAt: b.beginn,
    own: b.ist_eigene,
    joined: b.bin_dabei,
    partnerWanted: b.sucht_mitspieler,
    free: b.frei,
    managesCourts: platzrechte,
    now: props.jetzt,
  });
  const darfVerwalten = darf.cancel;
  const darfGefahr = darfVerwalten || darf.leave;
  // Beginnt das Spiel, während die Rückfrage offen ist, geht sie zu: Sonst würde aus „Wirklich stornieren“ „Wirklich austragen“.
  const stornoOffen = ansicht === "storno" && darfGefahr;

  // Ein Serientermin faellt aus, eine Blockung wird aufgehoben, eine fremde
  // Buchung wird storniert - drei Vorgaenge mit drei verschiedenen Folgen. Nur
  // beim Storno einer fremden Buchung und beim Absagen eines Serientermins
  // ist ein Grund Pflicht: dort sitzt jemand, der eine Erklaerung verdient.
  const istSerientermin = b.serie_id !== null;
  // Umsetzen nur fuer normale Buchungen, die noch nicht vorbei sind - so
  // eng wie buchung_umsetzen. Sperrungen und Serientermine haben eigene Wege.
  const kannUmsetzen =
    platzrechte && b.sorte === "buchung" && !istSerientermin && ende > props.jetzt.getTime();
  const grundNoetig = platzrechte && !b.ist_eigene && b.sorte === "buchung";
  const grundPflicht = grundNoetig || (istSerientermin && darfVerwalten);
  const grundFehlt = grundPflicht && grund.trim() === "";
  // Eine Sperrung aendert, wer sperren darf (sperrung_aendern). Serientermine
  // gehoeren zur Serie und werden dort geaendert.
  const kannSperreAendern = platzrechte && nurStorno && !istSerientermin;
  const kannSpielerAendern = darf.editPlayers && !nurStorno && !istSerientermin;
  const sperre = blockingLabel(b);
  const geaendert =
    JSON.stringify([...mitglieder].sort()) !== JSON.stringify([...(b.spieler_ids ?? [])].sort()) ||
    JSON.stringify([...gaeste].sort()) !== JSON.stringify([...(b.gaeste ?? [])].sort());

  const [vorname, ...rest] = (b.bucher_name ?? "").split(" ");
  // Namen ausgeschaltet (TCM-120): Der Plan öffnet so eine Buchung nicht
  // (verwaltbar), das Blatt sagt trotzdem nur „Gebucht“.
  const verborgen = namenVerborgen(b);
  const bucher = {
    initialen: b.ist_eigene ? "Du" : initialen(vorname, rest.at(-1)),
    name: b.ist_eigene ? "Du" : verborgen ? NAMEN_VERBORGEN_TEXT : (b.bucher_name ?? "Bucher"),
    gelb: b.ist_eigene,
  };

  const zeit = `${alsUhrzeit(lokaleMinuten(b.beginn))} – ${alsUhrzeit(lokaleMinuten(b.ende))}`;
  const ort = `${platz?.name ?? "Platz"} · ${buchungstag(props)}`;
  const eigenesSpiel = b.ist_eigene && !nurStorno && !istSerientermin;
  const sucht = b.sucht_mitspieler && b.frei > 0;
  const marke = eigenesSpiel ? MARKE.dein : b.bin_dabei ? MARKE.dabei : sucht ? MARKE.sucht : undefined;

  if (ansicht === "umsetzen" && kannUmsetzen) {
    return <UmsetzBereich {...props} belegung={b} onZu={() => setAnsicht("haupt")} />;
  }
  if (ansicht === "sperre" && kannSperreAendern) {
    return <SperreBearbeiten {...props} sperre={b} onZu={() => setAnsicht("haupt")} />;
  }

  // Mitspieler ändern (Board Buchungsblätter, 12): wer spielt mit, Gast,
  // die Suche nach Mitspielern und ihr Filter.
  if (ansicht === "spieler" && kannSpielerAendern) {
    return (
      <>
        <Kopf
          marke={eigenesSpiel ? MARKE.dein : MARKE.sucht}
          titel="Wer spielt mit?"
          klein
          ort={`${ort} · ${b.art_name}`}
          onSchliessen={props.onSchliessen}
        />
        <div className="fenster-inhalt">
          <Mitspielersuche
            zeilen={bucher}
            verzeichnis={props.verzeichnis.filter((m) => m.id !== b.bucher_id)}
            mitglieder={mitglieder}
            gaeste={gaeste}
            maxWeitere={maxWeitere}
            umfang={art ? otherPlayersLabel(bookingTypeInfo(art)) : ""}
            gastgebuehrCents={props.gastgebuehrCents}
            onMitglieder={setMitglieder}
            onGaeste={setGaeste}
          />

          {/* Schalter und Filter schließen das Blatt: Ungespeicherte Mitspieler gingen damit verloren. */}
          {geaendert && (b.frei > 0 || b.sucht_mitspieler) && (
            <p className="hinweis" role="status">Speichere zuerst die Mitspieler. Die Suche stellst du danach ein.</p>
          )}
          {!geaendert && (b.frei > 0 || b.sucht_mitspieler) && (
            <GesuchtKarte
              an={b.sucht_mitspieler}
              deaktiviert={props.laeuft}
              onWechsel={(an) =>
                props.onAusschreiben(b.belegung_id, an, an && filterPruefung.ok ? filterPruefung.filter : undefined)
              }
            />
          )}

          {/* Den Filter einer laufenden Suche zeigen und aendern. Vor dem
              Einschalten bleibt er verborgen: dann gilt, was beim Schalten in
              den Feldern steht - Standard 1–25 und Alle. */}
          {!geaendert && b.sucht_mitspieler && (
            <div className="suchfilter-block">
              <SuchFilter felder={filter} onFelder={setFilter} deaktiviert={props.laeuft} />
              {!filterPruefung.ok && <p className="hinweis fehler" role="alert">{filterPruefung.meldung}</p>}
              {filterGeaendert && (
                <button
                  type="button"
                  className="knopf klein"
                  disabled={props.laeuft}
                  onClick={() =>
                    filterPruefung.ok && props.onAusschreiben(b.belegung_id, true, filterPruefung.filter, true)
                  }
                >
                  <KnopfInhalt laedt={props.laeuft} erfolg={props.meldung} ladetext="Wird angepasst…">Suche anpassen</KnopfInhalt>
                </button>
              )}
            </div>
          )}

          <div className="blatt-fuss">
            <Fehler {...props} />
            <button
              type="button"
              className="knopf haupt gross block"
              disabled={props.laeuft || !geaendert}
              onClick={() => props.onSpeichern(b.belegung_id, mitglieder, gaeste)}
            >
              <KnopfInhalt laedt={props.laeuft} erfolg={props.meldung} ladetext="Wird gespeichert…">Mitspieler speichern</KnopfInhalt>
            </button>
            <button type="button" className="textknopf zurueck" onClick={() => setAnsicht("haupt")}>Zurück</button>
          </div>
        </div>
      </>
    );
  }

  async function teilen() {
    const text = `${platz?.name ?? "Platz"} · ${tagText(props.datum)}, ${zeit}`;
    const url = `${window.location.origin}/plan?tag=${props.datum}`;
    try {
      if (navigator.share) {
        await navigator.share({ title: "TC Muckensturm", text, url });
        return;
      }
      await navigator.clipboard.writeText(`${text}\n${url}`);
      setGeteilt(true);
    } catch {
      // Abgebrochen - nichts zu tun.
    }
  }

  const artText = istSerientermin
    ? `${b.titel ?? b.art_name} · Serientermin`
    : nurStorno
      ? `Gesperrt · ${sperre.kategorie}`
      : verborgen
        ? `${b.art_name} · ${NAMEN_VERBORGEN_TEXT}`
        : `${b.art_name} · gebucht von ${b.ist_eigene ? "dir" : (b.bucher_name ?? "unbekannt")}`;
  const restMinuten = laeuftGerade ? Math.ceil((ende - props.jetzt.getTime()) / 60_000) : 0;
  const zeigeKreise = !nurStorno && !istSerientermin && (sucht || darf.join);
  const zeigeListe = !nurStorno && !istSerientermin && !zeigeKreise;
  const kreise = [
    { k: bucher.initialen, name: bucher.name.split(" ")[0] ?? "", gelb: bucher.gelb },
    ...b.spieler.map((p) => {
      const [v, ...n] = p.split(" ");
      return { k: initialen(v, n.at(-1)), name: v ?? p, gelb: false };
    }),
  ];
  const gesamt = kreise.length + b.frei;
  const mitWem = b.spieler.join(", ");
  // Wer beim Storno die Nachricht mit dem Grund bekommt, wie private.belegung_stornieren:
  // wer gebucht hat und Mitspieler aus dem Verein, keine Gäste und nicht man selbst.
  // spieler_ids[i] gehört zu spieler[i], Gäste stehen ohne Kennung am Ende.
  const benachrichtigt = [
    ...(b.ist_eigene ? [] : [b.bucher_name ?? "Wer gebucht hat"]),
    ...b.spieler.filter((_, i) => b.spieler_ids?.[i] && b.spieler_ids[i] !== props.meineId),
  ];
  const stornoSatz = !nurStorno && !istSerientermin && darfVerwalten && (b.spieler.length > 0 || benachrichtigt.length > 0);

  const serie = istSerientermin ? props.serien?.find((s) => s.id === b.serie_id) : undefined;
  const gefahrText = istSerientermin
    ? serie ? "Nur diesen Termin absagen" : "Fällt diese Woche aus"
    : nurStorno
      ? "Sperrung aufheben"
      : darfVerwalten
        ? "Buchung stornieren"
        : "Mich austragen";

  if (serie && !stornoOffen) {
    const WOCHE = ["sonntags", "montags", "dienstags", "mittwochs", "donnerstags", "freitags", "samstags"];
    const kurzTag = new Intl.DateTimeFormat("de-DE", { weekday: "short", day: "numeric", month: "numeric", timeZone: "UTC" })
      .format(new Date(`${props.datum}T12:00:00Z`));
    return (
      <>
        <Kopf
          marke={<span className="blatt-marke blau">Serie</span>}
          titel={b.titel ?? b.art_name}
          klein
          ort={`${kurzTag} · ${zeit.replace(" – ", "–")}`}
          onSchliessen={props.onSchliessen}
        />
        <div className="fenster-inhalt">
          <dl className="serien-daten">
            <div><dt>Platz</dt><dd>{platz?.name ?? serie.platz_name}</dd></div>
            <div><dt>Wiederholt</dt><dd>{WOCHE[serie.wochentag]} bis {new Intl.DateTimeFormat("de-DE").format(new Date(`${String(serie.gueltig_bis).slice(0, 10)}T12:00:00Z`))}</dd></div>
            <div><dt>Noch</dt><dd>{serie.kuenftige} {serie.kuenftige === 1 ? "Termin" : "Termine"}</dd></div>
          </dl>
          <a className="knopf leise block serie-oeffnen" href="/admin/plaetze?ansicht=serien">
            <SerienSymbol />
            Zur Serienliste
          </a>
          <div className="blatt-fuss">
            <Fehler {...props} />
            <button type="button" className="knopf gefahr-sanft gross block" disabled={props.laeuft} onClick={() => setAnsicht("storno")}>
              Nur diesen Termin absagen
            </button>
            <p className="fussnote">Die Serie läuft danach weiter.</p>
          </div>
        </div>
      </>
    );
  }

  return (
    <>
      <Kopf
        marke={marke}
        titel={zeit}
        ort={laeuftGerade ? `${platz?.name ?? "Platz"} · Heute, ${tagText(props.datum).split(",")[0]}` : ort}
        onBearbeiten={
          kannSpielerAendern ? () => setAnsicht("spieler") : kannSperreAendern ? () => setAnsicht("sperre") : undefined
        }
        onSchliessen={props.onSchliessen}
      />

      <div className="fenster-inhalt">
        {laeuftGerade && (
          <p className="laeuft-marke"><span aria-hidden="true" />Läuft · noch {restMinuten} Min</p>
        )}
        {(!laeuftGerade || nurStorno) && (
          <p className="blatt-art">
            <span aria-hidden="true">{istSerientermin ? <SerienSymbol /> : nurStorno ? <SperrSymbol /> : <BallSymbol />}</span>
            {artText}
          </p>
        )}
        {nurStorno && !istSerientermin && sperre.grund && <p className="blatt-notiz">{sperre.grund}</p>}
        {nurStorno && !istSerientermin && b.art_schluessel === "platzpflege" && <Vereinsbild motiv="pflege" />}
        {platzrechte && !b.ist_eigene && !nurStorno && !istSerientermin && (
          <p className="blatt-notiz">Du bearbeitest eine fremde Buchung mit Platzrechten.</p>
        )}
        {laeuftSchon && !nurStorno && (
          <p className="blatt-hinweis">Die Spielzeit läuft bereits – Änderungen nur mit Platzrechten{props.darfPlaetze && !platzrechte && " am Rechner"}.</p>
        )}

        {!nurStorno && !istSerientermin && !stornoOffen && !laeuftGerade && (
          <div className="blatt-aktionen">
            <button type="button" className="blatt-aktion" onClick={() => void teilen()}>
              <TeilenSymbol />
              {geteilt ? "Link kopiert" : "Teilen"}
            </button>
            {kannUmsetzen && (
              <button type="button" className="blatt-aktion" onClick={() => setAnsicht("umsetzen")}>
                <UmsetzSymbol />
                Umsetzen
              </button>
            )}
          </div>
        )}

        {zeigeKreise && !stornoOffen && (
          <section className="blatt-gruppe" aria-label="Spieler">
            <div className="blatt-abschnitt-kopf">
              <p className="blatt-abschnitt">Spieler</p>
              <span>{kreise.length} von {gesamt} dabei</span>
            </div>
            <ul className="spieler-kreise">
              {kreise.map((p, i) => (
                <li key={i} className="kreis">
                  <span className={`avatar${p.gelb ? " ich" : ""}`} aria-hidden="true">{p.k}</span>
                  <small>{p.name}</small>
                </li>
              ))}
              {Array.from({ length: b.frei }, (_, i) => (
                <li key={`f${i}`} className="kreis frei">
                  <span className="avatar leer" aria-hidden="true">+</span>
                  <small>frei</small>
                </li>
              ))}
            </ul>
          </section>
        )}

        {zeigeListe && !stornoOffen && (
          <section className="blatt-gruppe" aria-label="Spieler">
            <p className="blatt-abschnitt mit-linie">Spieler</p>
            <ul className="spieler-zeilen">
              <li>
                <span className={`avatar${bucher.gelb ? " ich" : ""}`} aria-hidden="true">{bucher.initialen}</span>
                <span className="wer"><b>{bucher.name}</b></span>
                <small className="rolle">hat gebucht</small>
              </li>
              {b.spieler.map((p, i) => {
                const [v, ...n] = p.split(" ");
                const ich = props.meineId !== null && b.spieler_ids?.[i] === props.meineId;
                return (
                  <li key={`${p}${i}`}>
                    <span className={`avatar${ich ? " ich" : ""}`} aria-hidden="true">{ich ? "Du" : initialen(v, n.at(-1))}</span>
                    <span className="wer"><b>{ich ? "Du" : p}</b></span>
                  </li>
                );
              })}
            </ul>
          </section>
        )}

        {sucht && !stornoOffen && (
          <section className="blatt-gruppe" aria-label="Gesucht">
            <p className="blatt-abschnitt">Gesucht</p>
            <p className="kapsel-wahl"><span className="kapsel an">{filterZusatz ?? "alle LK"}</span></p>
          </section>
        )}

        {zeigeListe && !laeuftGerade && !stornoOffen && (
          <section className="blatt-gruppe" aria-label="Details">
            <p className="blatt-abschnitt mit-linie">Details</p>
            <p className="blatt-detail"><span>Spielform</span><span>{b.art_name}</span></p>
          </section>
        )}

        {/* Zweiter Schritt im Blatt, kein eigenes Fenster (Board 13 und 14). */}
        {stornoOffen && (
          <div className="blatt-gruppe">
            {stornoSatz && (
              <p id={`${grundHinweis}-satz`} className="blatt-satz">
                {b.spieler.length > 0 && `Mit ${mitWem}. `}
                {benachrichtigt.length > 0 &&
                  `${new Intl.ListFormat("de").format(benachrichtigt)} ${benachrichtigt.length === 1 ? "bekommt" : "bekommen"} eine Nachricht${grundPflicht ? " mit deinem Grund." : ". Wenn du einen Grund angibst, steht er darin."}`}
              </p>
            )}
            {!darfVerwalten && darf.leave && (
              <p className="blatt-satz">Wenn du dich austrägst, ist die ganze Buchung storniert. Alle bekommen Bescheid.</p>
            )}
            {darfVerwalten && !(nurStorno && !istSerientermin) && (
              <BlattFeld name={`Grund${grundPflicht ? "" : " (freiwillig)"}`} fehler={grundFehlt}>
                <input
                  type="text"
                  required={grundPflicht}
                  aria-invalid={grundFehlt || undefined}
                  aria-describedby={[stornoSatz && `${grundHinweis}-satz`, grundFehlt && grundHinweis].filter(Boolean).join(" ") || undefined}
                  value={grund}
                  placeholder=" "
                  onChange={(e) => setGrund(e.target.value)}
                />
              </BlattFeld>
            )}
            {grundFehlt && !props.laeuft && <SperrGrund id={grundHinweis} grund="Erst einen Grund eingeben." />}
          </div>
        )}

        <div className="blatt-fuss">
          <Fehler {...props} />

          {stornoOffen ? (
            <div className="knopf-paar">
              <button type="button" className="knopf leise" disabled={props.laeuft} onClick={() => setAnsicht("haupt")}>
                Doch nicht
              </button>
              <button
                type="button"
                className={`knopf gefahr${istSerientermin ? " rand" : ""}`}
                disabled={props.laeuft || grundFehlt}
                onClick={() =>
                  !darfVerwalten
                    ? props.onAustragen(b.belegung_id)
                    : istSerientermin
                      ? props.onTerminAbsagen(b.belegung_id, grund)
                      : nurStorno
                        ? props.onSperreAufheben(b.belegung_id)
                        : props.onStornieren(b.belegung_id, grund)
                }
              >
                <KnopfInhalt
                  laedt={props.laeuft}
                  erfolg={props.meldung}
                  ladetext={!darfVerwalten ? "Wird ausgetragen…" : istSerientermin ? "Wird abgesagt…" : nurStorno ? "Wird aufgehoben…" : "Wird storniert…"}
                >
                  {!darfVerwalten
                    ? "Wirklich austragen"
                    : istSerientermin ? "Termin wirklich absagen" : nurStorno ? "Wirklich aufheben" : "Wirklich stornieren"}
                </KnopfInhalt>
              </button>
            </div>
          ) : (
            <>
              {darfGefahr && (!laeuftGerade || platzrechte) && (
                <button type="button" className="knopf gefahr-sanft gross block" disabled={props.laeuft} onClick={() => setAnsicht("storno")}>
                  {gefahrText}
                </button>
              )}
              {darf.join && (
                <button
                  type="button"
                  className="knopf haupt gross block"
                  disabled={props.laeuft}
                  onClick={() => props.onBeitreten(b.belegung_id)}
                >
                  <KnopfInhalt laedt={props.laeuft} erfolg={props.meldung} ladetext="Wird eingetragen…">Mitspielen</KnopfInhalt>
                </button>
              )}
              {laeuftGerade && !nurStorno && (
                <button type="button" className="knopf sanft gross block" onClick={() => void teilen()}>
                  {geteilt ? "Link kopiert" : "Teilen"}
                </button>
              )}
            </>
          )}

          {darf.join && !stornoOffen && <p className="fussnote">Hier fehlt noch jemand. Ein Tipp genügt.</p>}
          {b.ist_eigene && !nurStorno && !laeuftSchon && (stornoOffen || !darf.join) && (
            <p className="fussnote">Stornieren geht bis Spielbeginn.</p>
          )}
        </div>
      </div>
    </>
  );
}

function TeilenSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
      <path d="M12 3v12M8 7l4-4 4 4M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6" />
    </svg>
  );
}

function BallSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" focusable="false">
      <circle cx="12" cy="12" r="8.5" />
      <path d="M5.2 6.8c2.6 2.9 2.6 7.5 0 10.4M18.8 6.8c-2.6 2.9-2.6 7.5 0 10.4" />
    </svg>
  );
}

function InfoSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="9" />
      <path d="M12 11v5.5M12 7.6v.2" />
    </svg>
  );
}

/** Buchungen im Weg einer Sperrung: was mit ihnen geschieht, bevor der zweite Knopf sie verdrängt. */
function Verdraengt({ anzahl }: { anzahl: number }) {
  return (
    <div className="folgen warnung" role="status">
      <InfoSymbol />
      <div>
        <b>
          {anzahl} {anzahl === 1 ? "Buchung liegt" : "Buchungen liegen"} im Weg.
        </b>{" "}
        {anzahl === 1 ? "Sie wird" : "Sie werden"} abgesagt, die Mitglieder bekommen Bescheid.
      </div>
    </div>
  );
}

/**
 * Zeit, Plaetze, Kategorie und Grund einer Sperrung - wie beim Sperren
 * zweistufig: liegen Buchungen im Weg, nennt der erste Versuch ihre Zahl,
 * und erst der zweite verdraengt sie. Der Tag bleibt der des Plans; ein Ende
 * nach Mitternacht steht als 24:00 da.
 */
function SperreBearbeiten(props: Props & { sperre: Belegung; onZu: () => void }) {
  const b = props.sperre;
  const anfangVon = lokaleMinuten(b.beginn);
  const dauer = Math.round((new Date(b.ende).getTime() - new Date(b.beginn).getTime()) / 60_000);
  const [plaetze, setPlaetze] = useState<string[]>([b.platz_id]);
  const [von, setVon] = useState(alsUhrzeit(anfangVon));
  const [bis, setBis] = useState(alsUhrzeit(Math.min(anfangVon + dauer, 24 * 60 - 1)));
  const [art, setArt] = useState(b.art_schluessel);
  const [grund, setGrund] = useState(b.titel?.trim() ?? "");
  const [kollisionen, setKollisionen] = useState<number | null>(null);

  // Eine abgeschaltete Kategorie bleibt waehlbar, solange die Sperrung sie traegt.
  const arten = props.blockungsarten.some((a) => a.schluessel === b.art_schluessel)
    ? props.blockungsarten
    : [{ schluessel: b.art_schluessel, name: b.art_name }, ...props.blockungsarten];
  const vonMin = von ? timeToMinutes(von) : NaN;
  const bisMin = bis ? timeToMinutes(bis) : NaN;
  const zeitOk = Number.isFinite(vonMin) && Number.isFinite(bisMin) && bisMin > vonMin;

  function neu<T>(setzen: (w: T) => void) {
    return (w: T) => {
      setzen(w);
      setKollisionen(null);
    };
  }

  const platzName = props.plaetze.find((p) => p.id === b.platz_id)?.name ?? "Platz";

  return (
    <>
      <Kopf
        kicker="Sperrung bearbeiten"
        titel={platzName}
        ort={tagText(props.datum)}
        onSchliessen={props.onSchliessen}
      />
      <div className="fenster-inhalt sperre-bearbeiten">
        <PlatzKreise plaetze={props.plaetze} gewaehlt={plaetze} onWahl={neu(setPlaetze)} />
        <div className="blatt-zwei">
          <BlattFeld name="Von">
            <KapselFeld type="time" step={props.rasterMinuten * 60} value={von} onChange={(e) => neu(setVon)(e.target.value)} />
          </BlattFeld>
          <BlattFeld name="Bis">
            <KapselFeld type="time" step={props.rasterMinuten * 60} value={bis} onChange={(e) => neu(setBis)(e.target.value)} />
          </BlattFeld>
        </div>
        <KategorieWahl arten={arten} wert={art} onWert={neu(setArt)} />
        <BlattFeld name="Grund (freiwillig)">
          <input type="text" value={grund} placeholder=" " onChange={(e) => setGrund(e.target.value)} />
        </BlattFeld>

        {kollisionen !== null && <Verdraengt anzahl={kollisionen} />}

        <div className="blatt-fuss">
          <Fehler {...props} />
          <SperrKnopf
            zahl={kollisionen}
            laeuft={props.laeuft}
            aus={plaetze.length === 0 || !zeitOk}
            erfolg={props.meldung}
            ladetext="Wird gespeichert…"
            onKlick={() => props.onSperreAendern(b.belegung_id, plaetze, vonMin, bisMin, art, grund, kollisionen !== null, setKollisionen)}
          >
            Änderungen speichern
          </SperrKnopf>
          <button type="button" className="textknopf zurueck" onClick={props.onZu}>Doch nicht</button>
          {kollisionen === null && !props.laeuft && (
            <SperrGrund
              grund={plaetze.length === 0 ? "Erst einen Platz wählen." : !zeitOk ? "Das Ende muss nach dem Beginn liegen." : null}
            />
          )}
        </div>
      </div>
    </>
  );
}

const WOCHENTAG_KURZ = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: "UTC" });
const berlinTag = (d: Date) =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(d);

/**
 * Wohin mit der Buchung? Platz, Tag und Beginn.
 *
 * Was waehlbar ist, rechnet umsetzZiele (@tcm/core) aus der Belegung des
 * Zieltags; fuer einen anderen Tag als den im Plan wird tagesplan
 * nachgeladen. Eine laufende Buchung wechselt nur den Platz - dann gibt es
 * keinen Tag zu waehlen und als Beginn nur den, der schon gilt.
 */
function UmsetzBereich(props: Props & { belegung: Belegung; onZu: () => void }) {
  const b = props.belegung;
  const kennung = useId();
  const laeuftSchon = new Date(b.beginn).getTime() <= props.jetzt.getTime();
  const heute = berlinTag(props.jetzt);
  // Die Tagesleiste reicht so weit wie der Plan, mindestens zwei Wochen.
  const tage = Array.from({ length: Math.max(props.vorlaufTage, 13) + 1 }, (_, i) => {
    const d = new Date(`${heute}T12:00:00Z`);
    d.setUTCDate(d.getUTCDate() + i);
    return d.toISOString().slice(0, 10);
  });
  if (!tage.includes(props.datum)) tage.unshift(props.datum);

  const [tag, setTag] = useState(props.datum);
  const [andererTag, setAndererTag] = useState<{ tag: string; belegung: Belegung[] } | null>(null);
  const [ladeFehler, setLadeFehler] = useState<string | null>(null);
  const [grund, setGrund] = useState("");
  // Nur die letzte Anfrage zaehlt: wer schnell durch die Tage klickt, soll
  // nicht die Belegung von Mittwoch unter dem Donnerstag sehen.
  const angefragt = useRef(props.datum);

  async function tagWaehlen(neu: string) {
    setTag(neu);
    setLadeFehler(null);
    angefragt.current = neu;
    if (neu === props.datum) return setWahl(vorschlag(zieleAm(neu, props.belegungen)));
    // Auch beim zweiten Besuch: Bis die Belegung da ist, gilt keine Zeit. Sonst ginge eine andere hinaus, als gleich dasteht.
    setAndererTag(null);
    setWahl(undefined);
    const r = await props.onTagLaden(neu).catch(() => ({ ok: false, meldung: VERBINDUNGSFEHLER_TEXT, belegung: undefined }));
    if (angefragt.current !== neu) return;
    if (!r.ok || !r.belegung) return setLadeFehler(r.meldung);
    setAndererTag({ tag: neu, belegung: r.belegung });
    setWahl(vorschlag(zieleAm(neu, r.belegung)));
  }

  const belegung: readonly Belegung[] | null =
    tag === props.datum ? props.belegungen : andererTag?.tag === tag ? andererTag.belegung : null;

  const zieleAm = (day: string, occupied: readonly Belegung[]) => umsetzZiele({
    booking: b,
    day,
    courtIds: props.plaetze.map((p) => p.id),
    openingMinutes: props.oeffnungMinuten,
    closingMinutes: props.schlussMinuten,
    slotMinutes: props.rasterMinuten,
    occupied,
    now: props.jetzt,
  });
  const ziele = belegung ? zieleAm(tag, belegung) : [];

  // Vorgewaehlt wird ein anderer Platz zur selben Zeit - der Regelfall, wenn ein Platz unter Wasser steht.
  const eigeneMinute = lokaleMinuten(b.beginn);
  // Was jemand selbst gewaehlt hat, gilt auf dem naechsten Platz und Tag weiter, solange es dort frei ist.
  const gewuenscht = useRef<Partial<UmsetzZiel>>({});
  function vorschlag(alle: UmsetzZiel[]) {
    const { courtId, minute } = gewuenscht.current;
    const platzId = (alle.find((z) => z.courtId === courtId) ?? alle.find((z) => z.courtId !== b.platz_id) ?? alle[0])?.courtId;
    const dort = alle.filter((z) => z.courtId === platzId);
    return dort.find((z) => z.minute === minute) ?? dort.find((z) => z.minute === eigeneMinute) ?? dort[0];
  }
  // Die Wahl aendert nur, wer sie trifft. Ist das Ziel inzwischen belegt, fehlt sie: Sonst laege die Buchung ploetzlich woanders als gelesen.
  const [wahl, setWahl] = useState(() => vorschlag(ziele));
  const mitZiel = props.plaetze.filter((p) => ziele.some((z) => z.courtId === p.id));
  const platz = mitZiel.find((p) => p.id === wahl?.courtId);
  const zeiten = ziele.filter((z) => z.courtId === platz?.id).map((z) => z.minute);
  const minute = wahl && zeiten.includes(wahl.minute) ? wahl.minute : null;
  const grundNoetig = !b.ist_eigene;
  const bereit = platz !== undefined && minute !== null && !(grundNoetig && grund.trim() === "");

  const bisherPlatz = props.plaetze.find((p) => p.id === b.platz_id)?.name ?? "Platz";

  return (
    <>
      <Kopf kicker="Umsetzen" titel="Anderer Platz oder andere Zeit" klein onSchliessen={props.onSchliessen} />
      <div className="fenster-inhalt">
        <div className="umsetz-vergleich">
          <div className="umsetz-karte">
            <small>Bisher</small>
            <b className="tnum">{bisherPlatz} · {WOCHENTAG_KURZ.format(new Date(b.beginn)).replace(".", "")} {alsUhrzeit(eigeneMinute)}</b>
          </div>
          <div className="umsetz-karte neu" aria-live="polite">
            <small>Neu</small>
            <b className="tnum">
              {platz && minute !== null
                ? `${platz.name} · ${WOCHENTAG_KURZ.format(new Date(`${tag}T12:00:00Z`)).replace(".", "")} ${alsUhrzeit(minute)}`
                : "noch wählen"}
            </b>
          </div>
        </div>
        {laeuftSchon ? (
          <p className="mit">Die Buchung läuft schon – sie kann nur noch den Platz wechseln.</p>
        ) : (
          <fieldset className="blatt-gruppe umsetz-tage">
            <legend className="blatt-abschnitt">Tag</legend>
            <div className="tage-leiste">
              {tage.map((t) => {
                const d = new Date(`${t}T12:00:00Z`);
                return (
                  <label key={t} className="segment tag">
                    <input
                      type="radio"
                      name={`${kennung}-tag`}
                      value={t}
                      checked={tag === t}
                      aria-label={tagText(t)}
                      onChange={() => void tagWaehlen(t)}
                    />
                    <span aria-hidden="true">
                      <small>{WOCHENTAG_KURZ.format(d).replace(".", "")}</small>
                      <b className="tnum">{d.getUTCDate()}</b>
                    </span>
                  </label>
                );
              })}
            </div>
          </fieldset>
        )}

        {ladeFehler ? (
          <div className="hinweis fehler" role="alert">{ladeFehler}</div>
        ) : belegung === null ? (
          <p className="mit">Belegung wird geladen…</p>
        ) : ziele.length === 0 ? (
          <p className="mit">An diesem Tag ist kein Platz frei, auf den die Buchung passt.</p>
        ) : (
          <>
            <fieldset className="blatt-gruppe umsetz-plaetze">
              <legend className="blatt-abschnitt">Platz</legend>
              <div className="platz-kreise">
                {props.plaetze.map((p) => {
                  const frei = mitZiel.includes(p);
                  return (
                    <label key={p.id} className="platz-kreis" title={frei ? p.name : `${p.name} ist zu keiner passenden Zeit frei`}>
                      <input
                        type="radio"
                        name={`${kennung}-platz`}
                        value={p.id}
                        checked={platz?.id === p.id}
                        disabled={!frei}
                        aria-label={p.name}
                        onChange={() => { gewuenscht.current.courtId = p.id; setWahl(vorschlag(ziele)); }}
                      />
                      <span>{p.kurzname.replace(/^P/, "")}</span>
                    </label>
                  );
                })}
              </div>
            </fieldset>

            {platz && <fieldset className="blatt-gruppe umsetz-zeiten">
              <legend className="blatt-abschnitt">Beginn</legend>
              <div className="wahl-raster vier">
                {zeiten.map((m) => (
                  <label key={m} className="wahl-kapsel">
                    <input
                      type="radio"
                      name={`${kennung}-beginn`}
                      value={m}
                      checked={minute === m}
                      onChange={() => { gewuenscht.current.minute = m; setWahl({ courtId: platz.id, minute: m }); }}
                    />
                    <span className="tnum">{alsUhrzeit(m)}</span>
                  </label>
                ))}
              </div>
            </fieldset>}
          </>
        )}

        <BlattFeld name={`Grund${grundNoetig ? "" : " (freiwillig)"}`}>
          <input
            type="text"
            value={grund}
            placeholder=" "
            onChange={(e) => setGrund(e.target.value)}
          />
        </BlattFeld>

        <div className="blatt-fuss">
          <Fehler {...props} />
          <button
              type="button"
              className="knopf haupt gross block"
              disabled={props.laeuft || !bereit}
              onClick={() => {
                if (!platz || minute === null) return;
                props.onUmsetzen(b.belegung_id, platz.id, berlinTime(tag, minute).toISOString(), grund);
              }}
            >
              <KnopfInhalt laedt={props.laeuft} erfolg={props.meldung} ladetext="Wird umgesetzt…">Hierhin umsetzen</KnopfInhalt>
            </button>
          <p className="fussnote">Die Mitspieler bekommen Bescheid.</p>
          <button type="button" className="textknopf zurueck" onClick={props.onZu}>Doch nicht</button>
          {!props.laeuft && (
            <SperrGrund
              grund={
                platz === undefined || minute === null
                  ? "Erst Platz und Uhrzeit wählen."
                  : grundNoetig && grund.trim() === ""
                    ? "Erst einen Grund eingeben."
                    : null
              }
            />
          )}
        </div>
      </div>
    </>
  );
}

function UmsetzSymbol() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" focusable="false">
      <path d="M8 3v3M16 3v3M4 9h16M12 20H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v4" />
      <path d="M15.5 16.5a3 3 0 1 1 .9 2.1M15.5 19.5v-2.4h2.4" />
    </svg>
  );
}

// Der Bucher darf nicht zusaetzlich als Mitspieler auftauchen - die Datenbank
// weist das ab. Frueher wurde er ueber den Namen im Verzeichnis gesucht; bei
// zwei Mitgliedern gleichen Namens traf das den Falschen. tagesplan liefert
// die Kennung mit (bucher_id).
