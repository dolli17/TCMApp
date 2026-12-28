"use client";

import { useState, useTransition } from "react";
import { berlinTime, timeToMinutes, type Database } from "@tcm/core";
import {
  buchungsartSpeichern, platzSpeichern, platzUmschalten, plaetzeSortieren, sperren,
} from "@/app/admin/plaetze/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";

/** Eine Zeile aus plaetze_uebersicht. */
export type PlatzZeile = Database["public"]["Functions"]["plaetze_uebersicht"]["Returns"][number];

type Belegungssorte = Database["public"]["Enums"]["belegungssorte"];

/**
 * Eine Belegungsart, wie die Einstellungen sie aus belegungsarten lesen. Bei
 * Sperrungen sind Dauer, Spieler und Kontingent leer.
 */
export type ArtZeile = Pick<
  Database["public"]["Tables"]["belegungsarten"]["Row"],
  | "schluessel" | "name" | "sorte" | "dauer_minuten" | "min_spieler" | "max_spieler"
  | "mitspieler_pflicht" | "zaehlt_kontingent" | "aktiv"
>;

/** Kategorie einer Sperrung aus belegungsarten_aktiv('sperrung'). */
export interface SperrArt { schluessel: string; name: string }

interface Props {
  plaetze: PlatzZeile[];
  arten: ArtZeile[];
  /** Was heute gerade auf dem Platz liegt, etwa "gesperrt bis 14:00" */
  zustand: Record<string, { text: string; art: "gesperrt" | "serie" }>;
}

const LEERER_PLATZ = { id: null as string | null, name: "", kurzname: "", zusatz: "" };

export function PlatzVerwaltung(props: Props) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  const melde: Melder = (e) => {
    setMeldung(e && { ok: e.ok, text: e.meldung });
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}

      <Artenliste arten={props.arten} laeuft={laeuft} starte={starte} melde={melde} />

      <Platzliste
        plaetze={props.plaetze}
        zustand={props.zustand}
        laeuft={laeuft}
        starte={starte}
        melde={melde}
      />
    </>
  );
}

type Starter = (f: () => void | Promise<void>) => void;
/** `null` räumt die letzte Meldung weg, wenn ein Blatt mit eigener aufgeht. */
type Melder = (e: { ok: boolean; meldung: string } | null) => void;

/**
 * Das Sperrformular fuer sich, mit eigener Rueckmeldung - es steht im
 * Fenster hinter dem Kopfknopf "Plätze sperren".
 */
export function PlatzSperren(props: {
  plaetze: PlatzZeile[];
  /** Kategorien der Sperrung, nach position. */
  arten: SperrArt[];
  /** Oeffnungs- und Schliesszeit aus den Einstellungen, als "HH:MM". */
  oeffnung: string;
  schluss: string;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <>
      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}
      <Sperrformular
        {...props}
        plaetze={props.plaetze.filter((p) => p.aktiv)}
        laeuft={laeuft}
        starte={starte}
        melde={(e) => setMeldung(e && { ok: e.ok, text: e.meldung })}
      />
    </>
  );
}

/**
 * Platz sperren.
 *
 * Bis jetzt ging das nur, indem der Vorstand eine Serie ueber einen einzigen
 * Tag legte. Der zweistufige Ablauf ist derselbe wie bei den Serien: erst
 * zaehlen, dann fragen, dann verdraengen.
 */
function Sperrformular({
  plaetze, arten, oeffnung, schluss, laeuft, starte, melde,
}: {
  plaetze: PlatzZeile[];
  arten: SperrArt[];
  oeffnung: string;
  schluss: string;
  laeuft: boolean;
  starte: Starter;
  melde: Melder;
}) {
  const [gewaehlt, setGewaehlt] = useState<string[]>([]);
  const [tag, setTag] = useState("");
  // Vorgabe aus den Einstellungen, nicht aus zwei fest eingetippten Zeiten:
  // sonst schlaegt das Formular weiter 08:00 bis 21:00 vor, nachdem der
  // Vorstand die Oeffnungszeiten geaendert hat.
  const [von, setVon] = useState(oeffnung);
  const [bis, setBis] = useState(schluss);
  const [artSchluessel, setArtSchluessel] = useState(arten[0]?.schluessel ?? "platzpflege");
  const [grund, setGrund] = useState("");
  const [kollisionen, setKollisionen] = useState<number | null>(null);

  // Der Grund ist freiwillig; was die Sperrung ist, sagt die Kategorie.
  const vollstaendig = gewaehlt.length > 0 && tag !== "";

  function absenden(verdraengen: boolean) {
    starte(async () => {
      // Ueber berlinTime, nicht als "2026-08-11T08:00:00": ein Zeitstempel ohne
      // Zonenangabe wird von Postgres in der Zeitzone der Verbindung gelesen -
      // und die steht auf UTC. Die Sperrung landete dadurch zwei Stunden
      // spaeter, und der Vormittag blieb buchbar.
      const e = await sperren({
        platzIds: gewaehlt,
        von: berlinTime(tag, timeToMinutes(von)).toISOString(),
        bis: berlinTime(tag, timeToMinutes(bis)).toISOString(),
        artSchluessel,
        grund,
        verdraengen,
      });
      melde(e);
      setKollisionen(e.kollisionen ?? null);
      if (e.ok) {
        setGewaehlt([]);
        setGrund("");
        setKollisionen(null);
      }
    });
  }

  return (
    <section className="karte sperrformular">
      <h2 className="dpl">Plätze sperren</h2>
      <p className="unterzeile">
        Regen, Turnier, Platzpflege. Bestehende Buchungen werden erst nach Rückfrage verdrängt.
      </p>

      {/* Aufbau wie "Serie anlegen" (VwBlatt): Chips, grosse Tippfelder, Folgen vor dem Absenden */}
      <fieldset className="chipwahl">
        <legend>Plätze</legend>
        <div>
          {plaetze.map((p) => {
            const an = gewaehlt.includes(p.id);
            return (
              <button
                key={p.id}
                type="button"
                className="dpl"
                aria-pressed={an}
                aria-label={p.name}
                onClick={() => {
                  setGewaehlt(an ? gewaehlt.filter((x) => x !== p.id) : [...gewaehlt, p.id]);
                  setKollisionen(null);
                }}
              >
                {p.kurzname.replace(/^P/, "")}
              </button>
            );
          })}
          <button
            type="button"
            aria-pressed={gewaehlt.length === plaetze.length}
            onClick={() => {
              setGewaehlt(gewaehlt.length === plaetze.length ? [] : plaetze.map((p) => p.id));
              setKollisionen(null);
            }}
          >
            {gewaehlt.length === plaetze.length ? "Keinen" : "Alle"}
          </button>
        </div>
      </fieldset>

      <div className="formraster">
        <label>
          <span>Tag</span>
          <KapselFeld type="date" value={tag} onChange={(e) => { setTag(e.target.value); setKollisionen(null); }} />
        </label>
        <label>
          <span>Von</span>
          <KapselFeld type="time" step={1800} value={von} onChange={(e) => { setVon(e.target.value); setKollisionen(null); }} />
        </label>
        <label>
          <span>Bis</span>
          <KapselFeld type="time" step={1800} value={bis} onChange={(e) => { setBis(e.target.value); setKollisionen(null); }} />
        </label>
      </div>

      <div className="formraster">
        <label>
          <span>Kategorie</span>
          <select value={artSchluessel} onChange={(e) => setArtSchluessel(e.target.value)}>
            {arten.map((a) => (
              <option key={a.schluessel} value={a.schluessel}>{a.name}</option>
            ))}
          </select>
        </label>
        <label>
          <span>Grund (freiwillig)</span>
          <input
            type="text"
            value={grund}
            placeholder=" "
            onChange={(e) => setGrund(e.target.value)}
          />
        </label>
      </div>

      {kollisionen !== null && (
        <div className="folgen" role="status">
          <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" focusable="false">
            <path d="M12 3 2 20h20zM12 10v4M12 17.5v.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          <div>
            <b>{kollisionen} {kollisionen === 1 ? "Buchung liegt" : "Buchungen liegen"} im Weg.</b>{" "}
            Sie werden abgesagt, die Mitglieder bekommen Bescheid.
          </div>
        </div>
      )}

      {kollisionen === null ? (
        <>
          <button
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || !vollstaendig}
            onClick={() => absenden(false)}
          >
            <KnopfInhalt laedt={laeuft} ladetext="Wird gesperrt…">Sperren</KnopfInhalt>
          </button>
          {!laeuft && (
            <SperrGrund grund={gewaehlt.length === 0 ? "Erst einen Platz wählen." : tag === "" ? "Erst einen Tag wählen." : null} />
          )}
        </>
      ) : (
        <div className="fenster-fuss">
          <button data-laden type="button" className="knopf gefahr" disabled={laeuft} onClick={() => absenden(true)}>
            {kollisionen} {kollisionen === 1 ? "Buchung" : "Buchungen"} verdrängen
          </button>
          <button type="button" className="knopf leise" onClick={() => setKollisionen(null)}>
            Doch nicht
          </button>
        </div>
      )}
    </section>
  );
}

function Platzliste({
  plaetze: geladen, zustand, laeuft: andereLaeuft, starte, melde,
}: {
  plaetze: PlatzZeile[];
  zustand: Props["zustand"];
  laeuft: boolean;
  starte: Starter;
  melde: Melder;
}) {
  const [form, setForm] = useState(LEERER_PLATZ);
  const [offen, setOffen] = useState(false);
  const { meldung, setMeldung, laeuft: speichert, abschicken } = useAbschluss();
  const laeuft = andereLaeuft || speichert;
  const plaetze = useGehalten(geladen, meldung);
  const index = plaetze.findIndex((p) => p.id === form.id);
  const bearbeitet = index >= 0 ? plaetze[index]! : null;

  /** Der nächste Platz derselben Liste (aktiv bzw. stillgelegt) in dieser Richtung. */
  function nachbar(i: number, richtung: -1 | 1): number {
    for (let j = i + richtung; j >= 0 && j < plaetze.length; j += richtung) {
      if (plaetze[j]!.aktiv === plaetze[i]!.aktiv) return j;
    }
    return -1;
  }

  function verschieben(i: number, richtung: -1 | 1) {
    const neu = [...plaetze];
    // Stillgelegte Plätze stehen in einer eigenen Liste; ein Tausch mit
    // einem von ihnen änderte am Plan nichts Sichtbares.
    const ziel = nachbar(i, richtung);
    if (ziel < 0) return;
    [neu[i], neu[ziel]] = [neu[ziel]!, neu[i]!];
    starte(async () => melde(await plaetzeSortieren(neu.map((p) => p.id))));
  }

  function oeffnen(p: PlatzZeile | null) {
    setForm(p ? { id: p.id, name: p.name, kurzname: p.kurzname, zusatz: p.zusatz ?? "" } : LEERER_PLATZ);
    setMeldung(null);
    melde(null);
    setOffen(true);
  }

  // Ziehen zum Sortieren (Board VwBuchen); die Pfeile im Fenster bleiben für die Tastatur.
  const [gezogen, setGezogen] = useState<number | null>(null);
  function ablegen(ziel: number) {
    if (gezogen === null || gezogen === ziel) return;
    const neu = [...plaetze];
    const [p] = neu.splice(gezogen, 1);
    neu.splice(ziel, 0, p!);
    setGezogen(null);
    starte(async () => melde(await plaetzeSortieren(neu.map((x) => x.id))));
  }

  function zeile(p: PlatzZeile, i: number) {
          const heute = zustand[p.id];
          const zusatz = [
            p.zusatz,
            heute ? heute.text : null,
            p.offene_belegungen > 0 ? `${p.offene_belegungen} offene Buchungen` : null,
          ].filter(Boolean).join(" · ");
          return (
            <li
              key={p.id}
              className={p.aktiv ? undefined : "still"}
              draggable={!laeuft}
              onDragStart={() => setGezogen(i)}
              onDragOver={(e) => e.preventDefault()}
              onDrop={() => ablegen(i)}
            >
              <span className="griff" aria-hidden="true">⠿</span>
              <span className="kurz">{p.kurzname}</span>
              <span className="text">
                <b className="titel">{p.name}</b>
                {zusatz && <small>{zusatz}</small>}
              </span>
              <Schalter
                an={p.aktiv}
                label={`${p.name} im Plan`}
                gesperrt={laeuft}
                umschalten={() => starte(async () => melde(await platzUmschalten(p.id, !p.aktiv)))}
              />
              <button type="button" className="zeilen-stift" onClick={() => oeffnen(p)} {...gesperrt(laeuft)} aria-label={`${p.name} bearbeiten`}>
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                  <path d="M4 20h4L19 9l-4-4L4 16v4zM13.5 6.5l4 4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" />
                </svg>
              </button>
            </li>
          );
  }

  return (
    <section className="einstellungen-karte" aria-labelledby="h-plaetze">
      <header className="karte-kopf">
        <div>
          <h2 id="h-plaetze">Plätze</h2>
          <p className="unterzeile">Reihenfolge wie in der Belegung. Ziehen zum Sortieren.</p>
        </div>
        <button type="button" className="knopf leise klein" onClick={() => oeffnen(null)} {...gesperrt(speichert)}>
          <span aria-hidden="true">+</span> Platz
        </button>
      </header>

      <ul className="platz-tabelle" aria-label="Plätze">
        {plaetze.map((p, i) => (p.aktiv ? zeile(p, i) : null))}
      </ul>
      {plaetze.some((p) => !p.aktiv) && (
        <details className="still-plaetze">
          <summary>{plaetze.filter((p) => !p.aktiv).length} stillgelegte Plätze</summary>
          <ul className="platz-tabelle" aria-label="Stillgelegte Plätze">
            {plaetze.map((p, i) => (p.aktiv ? null : zeile(p, i)))}
          </ul>
        </details>
      )}

      {offen && (
        <FensterKnopf
          titel={bearbeitet ? bearbeitet.name : "Neuen Platz anlegen"}
          offen
          onSchliessen={() => setOffen(false)}
        >
          {meldung && <Rueckmeldung meldung={meldung} />}
          <div className="formraster">
            <label>
              <span>Name</span>
              <input
                placeholder=" "
                type="text"
                value={form.name}
                onChange={(e) => setForm({ ...form, name: e.target.value })}
              />
            </label>
            <label>
              <span>Kurzname</span>
              <input
                placeholder=" "
                type="text"
                value={form.kurzname}
                onChange={(e) => setForm({ ...form, kurzname: e.target.value })}
              />
            </label>
            <HinweisFeld name="Zusatz" hinweis="z. B. Sandplatz">
              {(angaben) => (
                <input
                  {...angaben}
                  type="text"
                  value={form.zusatz}
                  onChange={(e) => setForm({ ...form, zusatz: e.target.value })}
                />
              )}
            </HinweisFeld>
          </div>
          <button
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || form.name.trim() === "" || form.kurzname.trim() === ""}
            onClick={() => abschicken(() => platzSpeichern(form), () => setOffen(false))}
          >
            <KnopfInhalt laedt={speichert} erfolg={meldung} ladetext="Wird gespeichert…">{form.id ? "Änderungen speichern" : "Platz anlegen"}</KnopfInhalt>
          </button>
          {!laeuft && (
            <SperrGrund
              grund={form.name.trim() === "" ? "Erst einen Namen eingeben." : form.kurzname.trim() === "" ? "Erst einen Kurznamen eingeben." : null}
            />
          )}

          {bearbeitet && (
            <div className="liste-gruppe">
              <Listenzeile
                titel="Im Plan weiter nach vorne"
                pfeil={false}
                onClick={laeuft || nachbar(index, -1) < 0 ? undefined : () => verschieben(index, -1)}
              />
              <Listenzeile
                titel="Im Plan weiter nach hinten"
                pfeil={false}
                onClick={laeuft || nachbar(index, 1) < 0 ? undefined : () => verschieben(index, 1)}
              />
              <Listenzeile
                titel={bearbeitet.aktiv ? "Stilllegen" : "Aktivieren"}
                gefahr={bearbeitet.aktiv}
                pfeil={false}
                onClick={laeuft ? undefined : () =>
                  starte(async () => {
                    melde(await platzUmschalten(bearbeitet.id, !bearbeitet.aktiv));
                    setOffen(false);
                  })
                }
              />
            </div>
          )}
        </FensterKnopf>
      )}
    </section>
  );
}

const LEERE_ART = {
  schluessel: "",
  name: "",
  sorte: "buchung" as Belegungssorte,
  dauer: 60,
  minSpieler: 2,
  maxSpieler: 2,
  brauchtPartner: true,
  zaehltAufKontingent: true,
  aktiv: true,
};

function Artenliste({
  arten: geladen, laeuft: andereLaeuft, starte, melde,
}: { arten: ArtZeile[]; laeuft: boolean; starte: Starter; melde: Melder }) {
  const [form, setForm] = useState(LEERE_ART);
  const [offen, setOffen] = useState(false);
  const { meldung, setMeldung, laeuft: speichert, abschicken } = useAbschluss();
  const laeuft = andereLaeuft || speichert;
  const arten = useGehalten(geladen, meldung);
  const vorhanden = arten.some((a) => a.schluessel === form.schluessel);

  function oeffnen(a: ArtZeile | null) {
    setForm(
      a
        ? {
            schluessel: a.schluessel,
            name: a.name,
            sorte: a.sorte,
            dauer: a.dauer_minuten ?? LEERE_ART.dauer,
            minSpieler: a.min_spieler ?? 0,
            maxSpieler: a.max_spieler ?? 0,
            brauchtPartner: a.mitspieler_pflicht ?? false,
            zaehltAufKontingent: a.zaehlt_kontingent ?? false,
            aktiv: a.aktiv,
          }
        : LEERE_ART,
    );
    setMeldung(null);
    melde(null);
    setOffen(true);
  }

  return (
    <section className="einstellungen-karte" aria-labelledby="h-arten">
      <header className="karte-kopf">
        <div>
          <h2 id="h-arten">Buchungsarten</h2>
          <p className="unterzeile">Der Code bleibt nach dem Anlegen fest – er steht in bestehenden Buchungen.</p>
        </div>
        <button type="button" className="knopf leise klein" onClick={() => oeffnen(null)} {...gesperrt(speichert)}>
          <span aria-hidden="true">+</span> Buchungsart
        </button>
      </header>

      <div className="arten-rahmen">
      <table className="arten-tabelle" aria-label="Buchungsarten">
        <thead>
          <tr>
            <th scope="col">Name</th>
            <th scope="col">Dauer</th>
            <th scope="col">Spieler</th>
            <th scope="col">Partner</th>
            <th scope="col">Kontingent</th>
            <th scope="col">Aktiv</th>
            <th scope="col"><span className="sr-only">Bearbeiten</span></th>
          </tr>
        </thead>
        <tbody>
          {arten.map((a) => {
            const buchung = a.sorte === "buchung";
            const min = a.min_spieler ?? 0;
            const max = a.max_spieler ?? 0;
            return (
              <tr key={a.schluessel} className={a.aktiv ? undefined : "still"}>
                <th scope="row">
                  <span className="arten-name">{a.name}</span>
                  <span className={`art-marke ${buchung ? "blau" : "grau"}`}>{buchung ? "Mitglieder" : "Sperre"}</span>
                </th>
                <td className="tnum">{a.dauer_minuten === null ? "–" : `${a.dauer_minuten} Min.`}</td>
                <td className="tnum">{buchung ? (min === max || min <= 0 ? max : `${min}–${max}`) : "–"}</td>
                <td>{buchung ? (a.mitspieler_pflicht ? "nötig" : "frei") : "–"}</td>
                <td>{buchung && a.zaehlt_kontingent ? "zählt" : "zählt nicht"}</td>
                <td>
                  <Schalter
                    an={a.aktiv}
                    label={`${a.name} aktiv`}
                    gesperrt={laeuft}
                    umschalten={() => starte(async () => melde(await buchungsartSpeichern({
                      schluessel: a.schluessel, name: a.name, sorte: a.sorte, dauer: a.dauer_minuten ?? LEERE_ART.dauer,
                      minSpieler: min, maxSpieler: max, brauchtPartner: a.mitspieler_pflicht ?? false,
                      zaehltAufKontingent: a.zaehlt_kontingent ?? false, aktiv: !a.aktiv,
                    })))}
                  />
                </td>
                <td>
                  <button type="button" className="zeilen-stift" onClick={() => oeffnen(a)} {...gesperrt(laeuft)} aria-label={`${a.name} bearbeiten`}>
                    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                      <path d="M4 20h4L19 9l-4-4L4 16v4zM13.5 6.5l4 4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" />
                    </svg>
                  </button>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
      </div>

      {offen && (
        <FensterKnopf
          titel={vorhanden ? `„${arten.find((a) => a.schluessel === form.schluessel)?.name ?? form.schluessel}“ bearbeiten` : "Neue Buchungsart"}
          offen
          onSchliessen={() => setOffen(false)}
        >
          {meldung && <Rueckmeldung meldung={meldung} />}
          <div className="formraster">
            <label>
              <span>Code</span>
              <input
                placeholder=" "
                type="text"
                value={form.schluessel}
                disabled={vorhanden}
                onChange={(e) => setForm({ ...form, schluessel: e.target.value })}
              />
            </label>
            <label>
              <span>Name</span>
              <input
                placeholder=" "
                type="text"
                value={form.name}
                onChange={(e) => setForm({ ...form, name: e.target.value })}
              />
            </label>
            <label>
              <span>Wofür</span>
              <select
                value={form.sorte}
                onChange={(e) => setForm({ ...form, sorte: e.target.value as Belegungssorte })}
              >
                <option value="buchung">Buchung durch Mitglieder</option>
                <option value="sperrung">Blockung durch den Vorstand</option>
              </select>
            </label>
            {/* Dauer, Spielerzahlen und Kontingent gelten nur für Buchungen;
                bei einer Sperrart verwirft die Datenbank sie (belegungsart_speichern). */}
            {form.sorte === "buchung" && (
              <>
                <label>
                  <span>Dauer in Minuten</span>
                  <input
                    placeholder=" "
                    type="number"
                    min={15}
                    max={1440}
                    value={form.dauer}
                    onChange={(e) => setForm({ ...form, dauer: Number(e.target.value) })}
                  />
                </label>
                <label className="halb">
                  <span>Spieler mindestens</span>
                  <input
                    placeholder=" "
                    type="number"
                    min={0}
                    value={form.minSpieler}
                    onChange={(e) => setForm({ ...form, minSpieler: Number(e.target.value) })}
                  />
                </label>
                <label className="halb">
                  <span>Spieler höchstens</span>
                  <input
                    placeholder=" "
                    type="number"
                    min={0}
                    value={form.maxSpieler}
                    onChange={(e) => setForm({ ...form, maxSpieler: Number(e.target.value) })}
                  />
                </label>
                <label className="breit schalter">
                  <input
                    type="checkbox"
                    checked={form.zaehltAufKontingent}
                    onChange={(e) => setForm({ ...form, zaehltAufKontingent: e.target.checked })}
                  />
                  <span>Zählt auf das Buchungskontingent</span>
                </label>
                <label className="breit schalter">
                  <input
                    type="checkbox"
                    checked={form.brauchtPartner}
                    onChange={(e) => setForm({ ...form, brauchtPartner: e.target.checked })}
                  />
                  <span>Mindestens ein Mitspieler ist Pflicht</span>
                </label>
              </>
            )}
            <label className="breit schalter">
              <input
                type="checkbox"
                checked={form.aktiv}
                onChange={(e) => setForm({ ...form, aktiv: e.target.checked })}
              />
              <span>Aktiv – wird zur Auswahl angeboten</span>
            </label>
          </div>
          <button
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || form.schluessel.trim() === "" || form.name.trim() === ""}
            onClick={() => abschicken(() => buchungsartSpeichern(form), () => setOffen(false))}
          >
            <KnopfInhalt laedt={speichert} erfolg={meldung} ladetext="Wird gespeichert…">Speichern</KnopfInhalt>
          </button>
          {!laeuft && (
            <SperrGrund
              grund={form.schluessel.trim() === "" ? "Erst einen Code eingeben." : form.name.trim() === "" ? "Erst einen Namen eingeben." : null}
            />
          )}
        </FensterKnopf>
      )}
    </section>
  );
}

/** Ein Ein-/Aus-Schalter wie im Board: role="switch", sofort wirksam. */
function Schalter({ an, label, gesperrt, umschalten }: { an: boolean; label: string; gesperrt: boolean; umschalten: () => void }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={an}
      aria-label={label}
      className="schalter-knopf"
      disabled={gesperrt}
      onClick={umschalten}
    >
      <span aria-hidden="true" />
    </button>
  );
}
