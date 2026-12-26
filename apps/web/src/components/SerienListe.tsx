"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import type { Database } from "@tcm/core";
import { BlattKopf } from "@/components/BlattKopf";
import { serieAendern, serieBeenden } from "@/app/admin/plaetze/aktionen";
import { Leerzustand } from "@/components/Leerzustand";
import { Listenzeile } from "@/components/Listenzeile";
import { useVerwerfenFrage } from "@/components/VerwerfenFrage";
import { KapselFeld } from "./KapselFeld";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";

/** Eine Zeile aus serien_uebersicht. */
export type SerienZeile = Database["public"]["Functions"]["serien_uebersicht"]["Returns"][number];

const WOCHENTAGE = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"];
const KURZDATUM = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit" });

/** Farbe des Balkens nach Art: Training blau, Spiele gold, Pflege und Sperren rot (Board VwSerien). */
function artTon(art: string): string {
  const a = art.toLowerCase();
  if (a.includes("spiel")) return "gold";
  if (a.includes("pflege") || a.includes("sperr")) return "rot";
  return "blau";
}

/**
 * Angelegte Serien als Listenzeilen (docs/design/clubhaus/verwaltung, VwSerien):
 * Wochentag-Kachel in der Serien-Schraffur, Titel, Zeit, Art und Platz.
 * Ein Tippen öffnet das Blatt zum Ändern; dort steht auch „Serie beenden“.
 *
 * Beenden statt Löschen: die vergangenen Termine bleiben stehen. Wer sie
 * mitlöscht, kann hinterher nicht mehr belegen, wer wann auf dem Platz stand –
 * und genau das ist die Frage, die bei einem Streit gestellt wird.
 */
export function SerienListe({ serien, beendet }: { serien: SerienZeile[]; beendet: boolean }) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [bearbeitet, setBearbeitet] = useState<SerienZeile | null>(null);
  const [laeuft, starte] = useTransition();

  if (serien.length === 0) {
    return <Leerzustand text={beendet ? "Noch keine beendeten Serien." : "Keine laufenden Serien."} />;
  }

  return (
    <>
      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      <div className="serien-tabelle">
        <table aria-label="Serien">
          <thead>
            <tr>
              <th scope="col">Serie</th>
              <th scope="col">Tag</th>
              <th scope="col">Zeit</th>
              <th scope="col">Platz</th>
              <th scope="col">Zeitraum</th>
              <th scope="col">Noch</th>
              <th scope="col"><span className="sr-only">Bearbeiten</span></th>
            </tr>
          </thead>
          <tbody>
            {serien.map((s) => (
              <tr key={s.id}>
                <th scope="row">
                  <span className={`serien-balken ${artTon(s.art_name)}`} aria-hidden="true" />
                  <span className="serien-name">
                    <b>{s.titel}</b>
                    <small>{s.art_name}</small>
                  </span>
                </th>
                <td>{WOCHENTAGE[s.wochentag]}</td>
                <td className="tnum zeit">{String(s.beginn).slice(0, 5)}–{String(s.ende).slice(0, 5)}</td>
                <td>{s.platz_name}</td>
                <td className="tnum">{KURZDATUM.format(new Date(s.gueltig_ab))}–{KURZDATUM.format(new Date(s.gueltig_bis))}</td>
                <td>
                  <span className={`art-marke ${s.kuenftige > 0 ? "blau" : "grau"}`}>
                    {s.kuenftige > 0 ? `${s.kuenftige} ${s.kuenftige === 1 ? "Termin" : "Termine"}` : "beendet"}
                  </span>
                </td>
                <td>
                  <button data-laden
                    type="button"
                    className="mehr-knopf"
                    aria-label={`${s.titel}, ${WOCHENTAGE[s.wochentag]} ${String(s.beginn).slice(0, 5)} bearbeiten`}
                    disabled={laeuft}
                    onClick={() => setBearbeitet(s)}
                  >
                    <span aria-hidden="true">···</span>
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="serien-fuss">Eine Serie beenden löscht nur künftige Termine. Was schon war, bleibt in der Belegung.</p>

      {bearbeitet && (
        <SerienFenster
          serie={bearbeitet}
          laeuft={laeuft}
          starte={starte}
          melde={(e) => setMeldung({ ok: e.ok, text: e.meldung })}
          onSchliessen={() => setBearbeitet(null)}
          onBeenden={() =>
            starte(async () => {
              const e = await serieBeenden(bearbeitet.id);
              setMeldung({ ok: e.ok, text: e.meldung });
              if (e.ok) setBearbeitet(null);
            })
          }
        />
      )}
    </>
  );
}

/**
 * Uhrzeit, Titel und Enddatum einer Serie ändern.
 *
 * Platz und Wochentag fehlen bewusst: wer die ändert, meint keine Änderung
 * mehr, sondern eine andere Serie. Die legt er besser neu an, statt die
 * Historie der alten mitzuschleppen — deshalb stehen sie hier nur als Text.
 */
function SerienFenster({
  serie, laeuft, starte, melde, onSchliessen, onBeenden,
}: {
  serie: SerienZeile;
  laeuft: boolean;
  starte: (f: () => void | Promise<void>) => void;
  melde: (e: { ok: boolean; meldung: string }) => void;
  onSchliessen: () => void;
  onBeenden: () => void;
}) {
  const [beendenFrage, setBeendenFrage] = useState(false);
  const dialog = useRef<HTMLDialogElement>(null);
  const { fenster, rueckfrage } = useVerwerfenFrage(dialog, onSchliessen);
  const [von, setVon] = useState(String(serie.beginn).slice(0, 5));
  const [bis, setBis] = useState(String(serie.ende).slice(0, 5));
  const [titel, setTitel] = useState(serie.titel);
  const [ende, setEnde] = useState(String(serie.gueltig_bis).slice(0, 10));
  const [kollisionen, setKollisionen] = useState<number | null>(null);

  useEffect(() => {
    const el = dialog.current;
    if (el && !el.open) el.showModal();
  }, []);

  function speichern(verdraengen: boolean) {
    starte(async () => {
      const e = await serieAendern({
        serieId: serie.id,
        beginn: von,
        ende: bis,
        titel,
        gueltigBis: ende,
        verdraengen,
      });
      melde(e);
      setKollisionen(e.kollisionen ?? null);
      if (e.ok) onSchliessen();
    });
  }

  return (
    <dialog
      ref={dialog}
      className="fenster blatt blatt-neu kasten-felder"
      {...fenster}
      aria-label="Serie bearbeiten"
    >
      <span className="griff" aria-hidden="true" />
      <BlattKopf
        titel={serie.titel ?? "Serie"}
        unterzeile={`${serie.platz_name} · ${WOCHENTAGE[serie.wochentag]} · ${serie.art_name}`}
        onSchliessen={() => dialog.current?.close()}
      />
      {rueckfrage}

      <div className="fenster-inhalt">
        <p className="unterzeile">
          Vergangene Termine bleiben stehen. Geändert wird ab heute: die künftigen werden
          abgesagt und in der neuen Lage neu angelegt.
        </p>

        <div className="formraster">
          <label>
            <span>Von</span>
            <KapselFeld type="time" step={1800} value={von} onChange={(e) => setVon(e.target.value)} />
          </label>
          <label>
            <span>Bis</span>
            <KapselFeld type="time" step={1800} value={bis} onChange={(e) => setBis(e.target.value)} />
          </label>
          <label>
            <span>Läuft bis</span>
            <KapselFeld type="date" value={ende} onChange={(e) => setEnde(e.target.value)} />
          </label>
          <label className="breit">
            <span>Titel</span>
            <input placeholder=" " type="text" value={titel} onChange={(e) => setTitel(e.target.value)} />
          </label>
        </div>

        <div className="fenster-fuss">
          <button
            type="button"
            className={kollisionen === null ? "knopf haupt" : "knopf gefahr"}
            disabled={laeuft || titel.trim() === ""}
            onClick={() => speichern(kollisionen !== null)}
          >
            <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…">
              {kollisionen === null
                ? "Änderung speichern"
                : `${kollisionen} ${kollisionen === 1 ? "Buchung" : "Buchungen"} verdrängen`}
            </KnopfInhalt>
          </button>
        </div>

        {/* Zerstörendes am Ende, als rote Zeile mit Rückfrage (Regel 4) */}
        <div className="liste-gruppe">
          <Listenzeile titel="Serie beenden" gefahr pfeil={false} onClick={() => setBeendenFrage(true)} />
          {beendenFrage && (
            <Rueckfrage name="Serie beenden" gefahr onAbbrechen={() => setBeendenFrage(false)}>
              <span>Die künftigen Termine der Serie werden abgesagt. Vergangene bleiben stehen.</span>
              <span className="knopfreihe">
                <button data-laden type="button" className="knopf gefahr klein" disabled={laeuft} onClick={onBeenden}>
                  {serie.kuenftige} Termine absagen
                </button>
                <button type="button" className="knopf leise klein" onClick={() => setBeendenFrage(false)}>
                  Doch nicht
                </button>
              </span>
            </Rueckfrage>
          )}
        </div>
      </div>
    </dialog>
  );
}
