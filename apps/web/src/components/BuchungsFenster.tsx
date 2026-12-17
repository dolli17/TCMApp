"use client";

import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from "react";
import {
  berlinTime, blockingLabel, bookingActions, bookingTypeInfo, checkPlayers, dayLabel, istEingeschraenkt, lkText,
  missingPlayers, namenVerborgen, NAMEN_VERBORGEN_TEXT, otherPlayersLabel, partnerFilterAusEingabe, partnerFilterAusZeile, partnerFilterText,
  timeToMinutes, umsetzZiele, LK_MAX, LK_MIN, PARTNER_FUER_TEXT, type PartnerFilter, type PartnerFuer,
} from "@tcm/core";
import type { AktionsErgebnis, TagesBelegung } from "@/app/plan/aktionen";
import {
  alsUhrzeit, lokaleMinuten,
  type Belegung, type Blockungsart, type BuchbarePerson, type Buchungsart, type Fenster, type Mitglied, type Platz,
} from "@/components/Belegungsplan";
import { initialen, Mitspielersuche, type MitspielerHandle } from "@/components/Mitspielersuche";
import { SperrGrund } from "@/components/SperrGrund";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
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
  /** „Buchen für“: wer buchen kann, die vorgewählte Person zuerst. Ab zwei Personen steht die Wahl im Blatt. */
  personen?: BuchbarePerson[];
  /** Jetzt, mit der Uhr des Plans - entscheidet, ob eine Buchung schon laeuft. */
  jetzt: Date;
  oeffnungMinuten: number;
  schlussMinuten: number;
  /** Nur im Buchen-Modus: die in diesem Anzeigeblock noch freien Startzeiten. */
  startzeiten: number[];
  rasterMinuten: number;
  anzeigeMinuten: number;
  /** Wie viele Tage im Voraus der Plan reicht - so weit geht die Tagesleiste beim Umsetzen. */
  vorlaufTage: number;
  /** Gastgebuehr je Gast in Cent. */
  gastgebuehrCents: number;
  /** Vorstand, App Admin oder Platzwart: sperren und fremde Buchungen verwalten. */
  darfPlaetze: boolean;
  laeuft: boolean;
  /** Rueckmeldung der Datenbank, steht ueber dem Hauptknopf. */
  fehler: string | null;
  onBuchen: (fd: FormData) => void;
  onSpeichern: (bookingId: string, mitgliedIds: string[], gaeste: string[]) => void;
  onStornieren: (bookingId: string, grund?: string) => void;
  onTerminAbsagen: (bookingId: string, grund?: string) => void;
  /** startsAt als ISO-Zeitstempel, schon in Berliner Zeit gebildet. */
  onUmsetzen: (bookingId: string, courtId: string, startsAt: string, grund?: string) => void;
  /** Belegung eines anderen Tages, fuer das Umsetzen dorthin. */
  onTagLaden: (tag: string) => Promise<AktionsErgebnis & { belegung?: TagesBelegung[] }>;
  /** Gibt die Zahl der Kollisionen zurueck, wenn ohne Verdraengen abgebrochen wurde. */
  onSperren: (
    platzIds: string[], von: number, bis: number, typCode: string, grund: string, verdraengen: boolean,
  ) => Promise<number | null>;
  /** Wie onSperren, fuer eine bestehende Sperrung. Minuten am Tag des Plans. */
  onSperreAendern: (
    bookingId: string, platzIds: string[], von: number, bis: number, typCode: string, grund: string,
    verdraengen: boolean,
  ) => Promise<number | null>;
  onSperreAufheben: (bookingId: string) => void;
  /** nurFilter: die Suche lief schon, nur "Nur für …" aendert sich. */
  onAusschreiben: (bookingId: string, gesucht: boolean, filter?: PartnerFilter, nurFilter?: boolean) => void;
  /** fuer: die Person unter „Mitspielen für“, ohne Wahl die eigene. */
  onBeitreten: (bookingId: string, fuer?: string | null) => void;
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
  const seitlich = useRef(false);

  useEffect(() => {
    const el = dialog.current;
    if (!el || el.open) return;
    // Board Plätze: am Rechner steht das Blatt rechts neben dem Plan, der Plan
    // bleibt bedienbar. Am Telefon faehrt es als Blatt von unten herein.
    seitlich.current = window.matchMedia("(min-width: 1024px)").matches;
    if (seitlich.current) {
      el.show();
      el.querySelector<HTMLElement>(".blatt-zu")?.focus({ preventScroll: true });
    } else {
      el.showModal();
    }
  }, []);

  return (
    <dialog
      ref={dialog}
      className="fenster blatt blatt-neu"
      // Nur das eigene Schließen zählt, nicht das einer Rückfrage darin.
      onClose={(e) => { if (e.target === dialog.current) props.onSchliessen(); }}
      onCancel={(e) => { if (e.target === dialog.current) props.onSchliessen(); }}
      onKeyDown={(e) => {
        // Ein nicht modaler Dialog schliesst nicht von selbst mit Escape.
        if (e.key === "Escape" && seitlich.current && !e.defaultPrevented) {
          e.preventDefault();
          props.onSchliessen();
        }
      }}
      onClick={(e) => {
        // Klick auf die Flaeche neben dem Fenster schliesst es. Das Ziel ist
        // nur dann der Dialog selbst, wenn wirklich daneben geklickt wurde.
        if (e.target === dialog.current && !seitlich.current) dialog.current?.close();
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
        <VerwaltenInhalt {...props} fenster={props.fenster} />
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

/** Fehler der Datenbank - ueber dem Hauptknopf, damit man ihn beim Klicken sieht. */
function Fehler({ text }: { text: string | null }) {
  if (!text) return null;
  return (
    <div className="blatt-fehler" role="alert">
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

  const [start, setStart] = useState(
    props.startzeiten.includes(props.fenster.start) ? props.fenster.start : (props.startzeiten[0] ?? stunde),
  );
  const [art, setArt] = useState(props.arten[0]?.schluessel ?? "einzel");
  const [mitglieder, setMitglieder] = useState<string[]>([]);
  const [gaeste, setGaeste] = useState<string[]>([]);
  const [sucheMitspieler, setSucheMitspieler] = useState(false);
  const [filter, setFilter] = useState<FilterFelder>(() => filterFelder({ lkVon: null, lkBis: null, fuer: null }));
  const [sperre, setSperre] = useState<true | null>(null);
  // „Buchen für“: vorgewählt ist immer die erste Person (die eigene, wenn sie buchen kann).
  const personen = props.personen ?? [];
  const [fuer, setFuer] = useState(personen[0]?.id ?? null);
  const fuerPerson = personen.find((p) => p.id === fuer) ?? null;
  const fuerSelbst = !fuerPerson || fuerPerson.id === props.meineId;

  const gewaehlt = props.arten.find((a) => a.schluessel === art);
  const dauer = gewaehlt?.dauer_minuten ?? 60;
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
  const sperrHinweis = fehlen > 0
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
    return <SperrenAnsicht {...props} start={{ platzIds: [props.fenster.courtId], von: stunde, bis: stunde + props.anzeigeMinuten }} onZu={() => setSperre(null)} />;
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

      <form action={props.onBuchen} className="fenster-inhalt">
        <input type="hidden" name="courtId" value={props.fenster.courtId} />
        <input type="hidden" name="startsAt" value={startZeitpunkt.toISOString()} />
        {mitglieder.map((id) => <input key={id} type="hidden" name="mitspieler" value={id} />)}
        {gaeste.map((g, i) => <input key={`g${i}`} type="hidden" name="gast" value={g} />)}
        {fuer && <input type="hidden" name="fuer" value={fuer} />}

        {personen.length > 1 && (
          <FuerWahl
            titel="Buchen für"
            personen={personen}
            wert={fuer}
            onWahl={(id) => {
              setFuer(id);
              // Wer jetzt bucht, kann nicht zugleich Mitspieler sein.
              setMitglieder(mitglieder.filter((m) => m !== id));
            }}
          />
        )}
        {sucheMitspieler && nochPlatz && (
          <input type="hidden" name="partnerWanted" value="1" />
        )}

        {haelften.length > 1 && (
          <fieldset className="blatt-gruppe startwahl">
            <legend className="blatt-abschnitt">Beginn</legend>
            <div className="wahl-raster">
              {haelften.map((m) => {
                const frei = props.startzeiten.includes(m);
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
            ohnehin mit. Bucht ein Elternteil für sein Kind, steht das Kind
            vorn und der Elternteil kann mitspielen. */}
        <Mitspielersuche
          verzeichnis={props.verzeichnis.filter((m) => m.id !== (fuer ?? props.meineId))}
          kopf={fuerSelbst || !fuerPerson ? undefined : { initialen: initialen(fuerPerson.text, undefined), name: fuerPerson.text, gelb: true }}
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
          <button type="button" className="blatt-zeile" onClick={() => setSperre(true)}>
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
          <Fehler text={props.fehler} />
          {blockiert && <p className="hinweis besetzung" id={hinweisId}>{sperrHinweis}</p>}
          {/* aria-disabled statt disabled: ein gesperrter Knopf nimmt dann noch
              Klicks an und fuehrt zur Mitspielersuche, statt stumm zu bleiben. */}
          <button
            className={`knopf haupt gross block${blockiert ? " wartet" : ""}`}
            disabled={props.laeuft}
            aria-disabled={sperrHinweis !== null || undefined}
            aria-describedby={blockiert ? hinweisId : undefined}
            onClick={(e) => {
              if (sperrHinweis === null) return;
              e.preventDefault();
              suche.current?.suchen();
            }}
          >
            <KnopfInhalt laedt={props.laeuft} ladetext="Wird gebucht…">
              {fuerSelbst || !fuerPerson
                ? `${platz?.name ?? "Platz"} buchen`
                : `${platz?.name ?? "Platz"} für ${fuerPerson.text} buchen`}
            </KnopfInhalt>
          </button>
          <p className="fussnote">Stornieren geht bis Spielbeginn.</p>
        </div>
      </form>
    </>
  );
}

/**
 * „Buchen für“ (Handeln ohne Umschalter, Entscheidung 13.12.2026): eine
 * Kapsel je Person, die buchen kann, gestaltet wie „Beginn“. Vorgewählt ist
 * die erste, also die eigene Person, wenn sie Mitglied ist. Wessen Kontingent
 * aufgebraucht ist, bleibt wählbar; die Datenbank sagt dann, warum es nicht geht.
 */
function FuerWahl(props: {
  titel: string;
  personen: BuchbarePerson[];
  wert: string | null;
  onWahl: (id: string) => void;
}) {
  const kennung = useId();
  const gewaehlt = props.personen.find((p) => p.id === props.wert);
  const voll = gewaehlt?.kontingentFrei === 0;
  return (
    <fieldset className="blatt-gruppe fuer-wahl">
      <legend className="blatt-abschnitt">{props.titel}</legend>
      <div className="wahl-raster">
        {props.personen.map((p) => (
          <label key={p.id} className="wahl-kapsel">
            <input
              type="radio"
              name={`${kennung}-fuer`}
              value={p.id}
              checked={props.wert === p.id}
              onChange={() => props.onWahl(p.id)}
            />
            <span>{p.text}</span>
          </label>
        ))}
      </div>
      {voll && gewaehlt && (
        <p className="fussnote">
          {gewaehlt.text === "Ich" ? "Dein Kontingent ist ausgeschöpft." : `Das Kontingent von ${gewaehlt.text} ist ausgeschöpft.`}
        </p>
      )}
    </fieldset>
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
          <input type="text" value={grund} placeholder="z. B. nach Regen" onChange={(e) => setGrund(e.target.value)} />
        </BlattFeld>
        {kollisionen !== null && <Verdraengt anzahl={kollisionen} />}
        <div className="blatt-fuss">
          <Fehler text={props.fehler} />
          <button data-laden
            type="button"
            className={`knopf ${kollisionen === null ? "haupt" : "gefahr"} gross block`}
            disabled={props.laeuft || plaetze.length === 0 || !zeitOk}
            onClick={async () => {
              setKollisionen(await props.onSperren(plaetze, vonMin, bisMin, art, grund, kollisionen !== null));
            }}
          >
            {kollisionen === null
              ? "Sperren"
              : `${kollisionen} ${kollisionen === 1 ? "Buchung" : "Buchungen"} verdrängen`}
          </button>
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

function VerwaltenInhalt(props: Props & { fenster: Extract<Fenster, { modus: "verwalten" }> }) {
  const b = props.fenster.belegung;
  const platz = props.plaetze.find((p) => p.id === b.platz_id);

  const [mitglieder, setMitglieder] = useState<string[]>(b.spieler_ids ?? []);
  const [gaeste, setGaeste] = useState<string[]>(b.gaeste ?? []);
  const [ansicht, setAnsicht] = useState<"haupt" | "spieler" | "umsetzen" | "sperre">("haupt");
  const [stornoOffen, setStornoOffen] = useState(false);
  const [grund, setGrund] = useState("");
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
    managesCourts: props.darfPlaetze,
    now: props.jetzt,
  });
  const darfVerwalten = darf.cancel;

  // Ein Serientermin faellt aus, eine Blockung wird aufgehoben, eine fremde
  // Buchung wird storniert - drei Vorgaenge mit drei verschiedenen Folgen. Nur
  // beim Storno einer fremden Buchung und beim Absagen eines Serientermins
  // ist ein Grund Pflicht: dort sitzt jemand, der eine Erklaerung verdient.
  const istSerientermin = b.serie_id !== null;
  // Umsetzen nur fuer normale Buchungen, die noch nicht vorbei sind - so
  // eng wie buchung_umsetzen. Sperrungen und Serientermine haben eigene Wege.
  const kannUmsetzen =
    props.darfPlaetze && b.sorte === "buchung" && !istSerientermin && ende > props.jetzt.getTime();
  const grundNoetig = props.darfPlaetze && !b.ist_eigene && b.sorte === "buchung";
  const grundPflicht = grundNoetig || (istSerientermin && darfVerwalten);
  // Eine Sperrung aendert, wer sperren darf (sperrung_aendern). Serientermine
  // gehoeren zur Serie und werden dort geaendert.
  const kannSperreAendern = props.darfPlaetze && nurStorno && !istSerientermin;
  const kannSpielerAendern = darf.editPlayers && !nurStorno && !istSerientermin;
  const sperre = blockingLabel(b);
  const geaendert =
    JSON.stringify([...mitglieder].sort()) !== JSON.stringify([...(b.spieler_ids ?? [])].sort()) ||
    JSON.stringify([...gaeste].sort()) !== JSON.stringify([...(b.gaeste ?? [])].sort());

  const [vorname, ...rest] = (b.bucher_name ?? "").split(" ");
  // Hat ein Kind gebucht (kreisSicht), steht sein Name statt „Du“, gelb bleibt es.
  const fuerKind = b.ist_eigene ? (b.fuer ?? null) : null;
  // Spielt ein Kind bei einem fremden Spiel mit, trägt der Knopf es aus.
  const dabeiKind = !b.ist_eigene && b.bin_dabei ? (b.fuer ?? null) : null;
  // Namen ausgeschaltet (TCM-120): Der Plan öffnet so eine Buchung nicht
  // (verwaltbar), das Blatt sagt trotzdem nur „Gebucht“.
  const verborgen = namenVerborgen(b);
  const bucher = {
    initialen: b.ist_eigene && !fuerKind ? "Du" : initialen(vorname, rest.at(-1)),
    name: b.ist_eigene ? (fuerKind?.vorname ?? "Du") : verborgen ? NAMEN_VERBORGEN_TEXT : (b.bucher_name ?? "Bucher"),
    gelb: b.ist_eigene,
  };
  // „Mitspielen für“, wenn mehr als eine Person buchen kann.
  const personen = props.personen ?? [];
  const [mitFuer, setMitFuer] = useState(personen[0]?.id ?? null);

  const zeit = `${alsUhrzeit(lokaleMinuten(b.beginn))} – ${alsUhrzeit(lokaleMinuten(b.ende))}`;
  const ort = `${platz?.name ?? "Platz"} · ${buchungstag(props)}`;
  const eigenesSpiel = b.ist_eigene && !nurStorno && !istSerientermin;
  const sucht = b.sucht_mitspieler && b.frei > 0;
  // Spiel eines Kindes (kreisSicht): sein Name statt „Dein“ bzw. „Du“.
  const deinMarke = b.fuer ? <span className="blatt-marke gelb">Spiel von {b.fuer.vorname}</span> : MARKE.dein;
  const dabeiMarke = b.fuer ? <span className="blatt-marke gelb">{b.fuer.vorname} ist dabei</span> : MARKE.dabei;
  const marke = eigenesSpiel ? deinMarke : b.bin_dabei ? dabeiMarke : sucht ? MARKE.sucht : undefined;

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
          marke={eigenesSpiel ? deinMarke : MARKE.sucht}
          titel="Wer spielt mit?"
          klein
          ort={`${ort} · ${b.art_name}`}
          onSchliessen={props.onSchliessen}
        />
        <div className="fenster-inhalt">
          <Mitspielersuche
            zeilen
            kopf={bucher}
            verzeichnis={props.verzeichnis.filter((m) => m.id !== b.bucher_id)}
            mitglieder={mitglieder}
            gaeste={gaeste}
            maxWeitere={maxWeitere}
            umfang={art ? otherPlayersLabel(bookingTypeInfo(art)) : ""}
            gastgebuehrCents={props.gastgebuehrCents}
            onMitglieder={setMitglieder}
            onGaeste={setGaeste}
          />

          {(b.frei > 0 || b.sucht_mitspieler) && (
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
          {b.sucht_mitspieler && (
            <div className="suchfilter-block">
              <SuchFilter felder={filter} onFelder={setFilter} deaktiviert={props.laeuft} />
              {!filterPruefung.ok && <p className="hinweis fehler" role="alert">{filterPruefung.meldung}</p>}
              {filterGeaendert && (
                <button data-laden
                  type="button"
                  className="knopf klein"
                  disabled={props.laeuft}
                  onClick={() =>
                    filterPruefung.ok && props.onAusschreiben(b.belegung_id, true, filterPruefung.filter, true)
                  }
                >
                  Suche anpassen
                </button>
              )}
            </div>
          )}

          <div className="blatt-fuss">
            <Fehler text={props.fehler} />
            <button
              type="button"
              className="knopf haupt gross block"
              disabled={props.laeuft || !geaendert}
              onClick={() => props.onSpeichern(b.belegung_id, mitglieder, gaeste)}
            >
              <KnopfInhalt laedt={props.laeuft} ladetext="Wird gespeichert…">Mitspieler speichern</KnopfInhalt>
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
        : `${b.art_name} · gebucht von ${b.ist_eigene ? (fuerKind?.vorname ?? "dir") : (b.bucher_name ?? "unbekannt")}`;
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

  const serie = istSerientermin ? props.serien?.find((s) => s.id === b.serie_id) : undefined;
  const gefahrText = istSerientermin
    ? serie ? "Nur diesen Termin absagen" : "Fällt diese Woche aus"
    : nurStorno
      ? "Sperrung aufheben"
      : darfVerwalten
        ? "Buchung stornieren"
        : dabeiKind ? `${dabeiKind.vorname} austragen` : "Mich austragen";
  const darfGefahr = darfVerwalten || darf.leave;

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
            Ganze Serie öffnen
          </a>
          <div className="blatt-fuss">
            <Fehler text={props.fehler} />
            <button data-laden type="button" className="knopf gefahr-sanft gross block" disabled={props.laeuft} onClick={() => setStornoOffen(true)}>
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
        {!laeuftGerade && (
          <p className="blatt-art">
            <span aria-hidden="true">{istSerientermin ? <SerienSymbol /> : nurStorno ? <SperrSymbol /> : <BallSymbol />}</span>
            {artText}
          </p>
        )}
        {nurStorno && !istSerientermin && sperre.grund && <p className="blatt-notiz">{sperre.grund}</p>}
        {props.darfPlaetze && !b.ist_eigene && !nurStorno && !istSerientermin && (
          <p className="blatt-notiz">Du bearbeitest eine fremde Buchung mit Platzrechten.</p>
        )}
        {laeuftSchon && !nurStorno && (
          <p className="blatt-hinweis">Die Spielzeit läuft bereits – Änderungen nur mit Platzrechten.</p>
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
                const kind = !ich && b.fuer != null && b.spieler_ids?.[i] === b.fuer.personId;
                return (
                  <li key={`${p}${i}`}>
                    <span className={`avatar${ich || kind ? " ich" : ""}`} aria-hidden="true">{ich ? "Du" : initialen(v, n.at(-1))}</span>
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
            {!nurStorno && !istSerientermin && b.spieler.length > 0 && darfVerwalten && (
              <p className="blatt-satz">
                Mit {mitWem}. {b.spieler.length === 1 ? `${b.spieler[0]} bekommt` : "Alle bekommen"} eine Nachricht mit deinem Grund.
              </p>
            )}
            {!darfVerwalten && darf.leave && (
              <p className="blatt-satz">Wenn du dich austrägst, ist die ganze Buchung storniert. Alle bekommen Bescheid.</p>
            )}
            {darfVerwalten && !(nurStorno && !istSerientermin) && (
              <BlattFeld name={`Grund${grundPflicht ? "" : " (freiwillig)"}`} fehler={grundPflicht && grund.trim() === ""}>
                <input
                  type="text"
                  value={grund}
                  placeholder={istSerientermin ? "z. B. Ferien" : "Steht in der Nachricht an die Betroffenen"}
                  onChange={(e) => setGrund(e.target.value)}
                />
              </BlattFeld>
            )}
            {grundPflicht && grund.trim() === "" && !props.laeuft && <SperrGrund grund="Erst einen Grund eingeben." />}
          </div>
        )}

        <div className="blatt-fuss">
          <Fehler text={props.fehler} />

          {stornoOffen ? (
            <div className="knopf-paar">
              <button type="button" className="knopf leise" disabled={props.laeuft} onClick={() => setStornoOffen(false)}>
                Doch nicht
              </button>
              <button data-laden
                type="button"
                className={`knopf gefahr${istSerientermin ? " rand" : ""}`}
                disabled={props.laeuft || (grundPflicht && grund.trim() === "")}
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
                {!darfVerwalten
                  ? "Wirklich austragen"
                  : istSerientermin ? "Termin wirklich absagen" : nurStorno ? "Wirklich aufheben" : "Wirklich stornieren"}
              </button>
            </div>
          ) : (
            <>
              {darfGefahr && (!laeuftGerade || props.darfPlaetze) && (
                <button data-laden type="button" className="knopf gefahr-sanft gross block" disabled={props.laeuft} onClick={() => setStornoOffen(true)}>
                  {gefahrText}
                </button>
              )}
              {darf.join && personen.length > 1 && (
                <FuerWahl titel="Mitspielen für" personen={personen} wert={mitFuer} onWahl={setMitFuer} />
              )}
              {darf.join && (
                <button
                  type="button"
                  className="knopf haupt gross block"
                  disabled={props.laeuft}
                  onClick={() => props.onBeitreten(b.belegung_id, mitFuer)}
                >
                  <KnopfInhalt laedt={props.laeuft} ladetext="Wird eingetragen…">
                    {(() => {
                      const wer = personen.find((p) => p.id === mitFuer)?.text;
                      return wer && wer !== "Ich" ? `${wer} spielt mit` : "Mitspielen";
                    })()}
                  </KnopfInhalt>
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

  async function speichern(verdraengen: boolean) {
    setKollisionen(await props.onSperreAendern(b.belegung_id, plaetze, vonMin, bisMin, art, grund, verdraengen));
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
          <input type="text" value={grund} placeholder="z. B. nach Regen" onChange={(e) => setGrund(e.target.value)} />
        </BlattFeld>

        {kollisionen !== null && <Verdraengt anzahl={kollisionen} />}

        <div className="blatt-fuss">
          <Fehler text={props.fehler} />
          {kollisionen === null ? (
            <button
              type="button"
              className="knopf haupt gross block"
              disabled={props.laeuft || plaetze.length === 0 || !zeitOk}
              onClick={() => void speichern(false)}
            >
              <KnopfInhalt laedt={props.laeuft} ladetext="Wird gespeichert…">Änderungen speichern</KnopfInhalt>
            </button>
          ) : (
            <button data-laden type="button" className="knopf gefahr gross block" disabled={props.laeuft} onClick={() => void speichern(true)}>
              {kollisionen} {kollisionen === 1 ? "Buchung" : "Buchungen"} verdrängen
            </button>
          )}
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
  const [andererTag, setAndererTag] = useState<{ tag: string; belegung: TagesBelegung[] } | null>(null);
  const [ladeFehler, setLadeFehler] = useState<string | null>(null);
  const [platzWahl, setPlatzWahl] = useState<string | null>(null);
  const [minuteWahl, setMinuteWahl] = useState<number | null>(null);
  const [grund, setGrund] = useState("");
  // Nur die letzte Anfrage zaehlt: wer schnell durch die Tage klickt, soll
  // nicht die Belegung von Mittwoch unter dem Donnerstag sehen.
  const angefragt = useRef(props.datum);

  async function tagWaehlen(neu: string) {
    setTag(neu);
    setLadeFehler(null);
    angefragt.current = neu;
    if (neu === props.datum || !neu) return;
    const r = await props.onTagLaden(neu);
    if (angefragt.current !== neu) return;
    if (r.ok) setAndererTag({ tag: neu, belegung: r.belegung ?? [] });
    else setLadeFehler(r.meldung);
  }

  const belegung: readonly TagesBelegung[] | null =
    tag === props.datum ? props.belegungen : andererTag?.tag === tag ? andererTag.belegung : null;

  const ziele = useMemo(
    () =>
      belegung
        ? umsetzZiele({
            booking: b,
            day: tag,
            courtIds: props.plaetze.map((p) => p.id),
            openingMinutes: props.oeffnungMinuten,
            closingMinutes: props.schlussMinuten,
            slotMinutes: props.rasterMinuten,
            occupied: belegung,
            now: props.jetzt,
          })
        : [],
    [b, belegung, tag, props.plaetze, props.oeffnungMinuten, props.schlussMinuten, props.rasterMinuten, props.jetzt],
  );

  // Die Wahl bleibt, solange sie noch ein Ziel ist; sonst rueckt die naechste
  // nach. Vorgewaehlt wird ein anderer Platz zur selben Zeit - der Regelfall,
  // wenn ein Platz unter Wasser steht.
  const mitZiel = props.plaetze.filter((p) => ziele.some((z) => z.courtId === p.id));
  const platz =
    mitZiel.find((p) => p.id === platzWahl) ??
    mitZiel.find((p) => p.id !== b.platz_id) ??
    mitZiel[0];
  const zeiten = ziele.filter((z) => z.courtId === platz?.id).map((z) => z.minute);
  const eigeneMinute = lokaleMinuten(b.beginn);
  const minute =
    minuteWahl !== null && zeiten.includes(minuteWahl)
      ? minuteWahl
      : zeiten.includes(eigeneMinute) ? eigeneMinute : (zeiten[0] ?? null);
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
                        onChange={() => setPlatzWahl(p.id)}
                      />
                      <span>{p.kurzname.replace(/^P/, "")}</span>
                    </label>
                  );
                })}
              </div>
            </fieldset>

            <fieldset className="blatt-gruppe umsetz-zeiten">
              <legend className="blatt-abschnitt">Beginn</legend>
              <div className="wahl-raster vier">
                {zeiten.map((m) => (
                  <label key={m} className="wahl-kapsel">
                    <input
                      type="radio"
                      name={`${kennung}-beginn`}
                      value={m}
                      checked={minute === m}
                      onChange={() => setMinuteWahl(m)}
                    />
                    <span className="tnum">{alsUhrzeit(m)}</span>
                  </label>
                ))}
              </div>
            </fieldset>
          </>
        )}

        <BlattFeld name={`Grund${grundNoetig ? "" : " (freiwillig)"}`}>
          <input
            type="text"
            value={grund}
            placeholder="z. B. Platz 3 steht unter Wasser"
            onChange={(e) => setGrund(e.target.value)}
          />
        </BlattFeld>

        <div className="blatt-fuss">
          <Fehler text={props.fehler} />
          <button
              type="button"
              className="knopf haupt gross block"
              disabled={props.laeuft || !bereit}
              onClick={() => {
                if (!platz || minute === null) return;
                props.onUmsetzen(b.belegung_id, platz.id, berlinTime(tag, minute).toISOString(), grund);
              }}
            >
              <KnopfInhalt laedt={props.laeuft} ladetext="Wird umgesetzt…">Hierhin umsetzen</KnopfInhalt>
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
