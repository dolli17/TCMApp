"use client";

import { useId, useState, useTransition } from "react";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";

/** Was die Aktion einer Karte zurückgibt; Konto und Verwaltung liefern dieselbe Form. */
export interface AktionsErgebnis {
  ok: boolean;
  meldung: string;
  /** Die Meldung sagt mehr als „hat geklappt“ und bleibt deshalb stehen, statt nur einer Kapsel im Knopf. */
  mehr?: boolean;
}

export type FeldArt = "text" | "email" | "tel" | "datum" | "auswahl" | "schalter";

export interface Feld {
  name: string;
  label: string;
  art: FeldArt;
  wert: string | boolean | null;
  hinweis?: string;
  /** Nur bei art: "auswahl". */
  optionen?: { wert: string; label: string }[];
  breit?: boolean;
  /** Teilt sich die Zeile mit dem Nachbarfeld (Vorname | Nachname, PLZ | Ort). */
  halb?: boolean;
  /** Nur bei den eigenen Daten; fremde Datensätze füllt der Browser nicht aus. */
  autoComplete?: string;
}

interface Props {
  titel: string;
  text?: string;
  felder: Feld[];
  /** Versteckte Felder, die jede Übermittlung mitschickt (z. B. die Id). */
  versteckt?: Record<string, string>;
  aktion: (fd: FormData) => Promise<AktionsErgebnis>;
  /** Den Titel nur als Namen der Karte führen, wenn die Seite ihn schon als Überschrift trägt. */
  ohneTitel?: boolean;
  /** Die eine Hauptaktion der Seite: "Speichern" kräftig blau über die volle Breite (Konto). */
  hauptaktion?: boolean;
  /** Weitere Karte auf derselben Seite: "Speichern" als Zweitknopf (Akte: Notfallkontakt, Sport). */
  zweitknopf?: boolean;
}

function eingabetyp(art: FeldArt): string {
  switch (art) {
    case "email":
      return "email";
    case "tel":
      return "tel";
    default:
      return "text";
  }
}

function alsText(wert: string | boolean | null): string {
  if (wert === null || wert === undefined) return "";
  if (typeof wert === "boolean") return wert ? "true" : "false";
  return wert;
}

/**
 * Ein Block Stammdaten mit eigenem Formular und eigener Rückmeldung.
 *
 * Übernimmt das Muster aus EinstellungsGruppe: jedes Feld schickt seinen
 * aktuellen Wert als `wert:` und den ursprünglichen als `alt:` mit, und der
 * Server Action vergleicht beide. Unveränderte Felder gehen gar nicht erst zur
 * Datenbank – das hält das Änderungsprotokoll sauber.
 *
 * Dieselbe Komponente trägt die Adminansicht und die Selbstpflege im Konto;
 * unterschiedlich ist nur, welche Felder hineingereicht werden.
 */
export function Stammdatenkarte(props: Props) {
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();
  const id = useId();

  // Über onSubmit statt <form action>: React setzt ein Formular mit action
  // nach jedem Aufruf zurück, auch wenn die Datenbank abgelehnt hat. Dann
  // wären die Eingaben weg, und neben der Meldung stünde der alte Wert.
  function abschicken(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    starte(async () => {
      const ergebnis = await props.aktion(fd);
      setMeldung({ ok: ergebnis.ok, text: ergebnis.meldung, amKnopf: ergebnis.ok && !ergebnis.mehr });
    });
  }

  return (
    <section className="karte einstellungen" aria-label={props.titel}>
      {!props.ohneTitel && <h2 className="dpl">{props.titel}</h2>}
      {props.text && <p className="unterzeile">{props.text}</p>}

      <form onSubmit={abschicken}>
        {Object.entries(props.versteckt ?? {}).map(([name, wert]) => (
          <input key={name} type="hidden" name={name} value={wert} />
        ))}

        <div className="formraster">
          {props.felder.map((f) => {
            const wert = alsText(f.wert);
            // Der Hinweis steht im label, gehört aber nicht zum Namen (wie HinweisFeld).
            const verweise = f.hinweis
              ? { "aria-labelledby": `${id}-${f.name}`, "aria-describedby": `${id}-${f.name}-hinweis` }
              : {};
            return (
              f.art === "schalter" ? (
                /* Ja/Nein ist ein Schalter: Text links, Schalter rechts (docs/design/stitch) */
                <label key={f.name} className="schalter-zeile breit">
                  <span className="text">
                    <b>{f.label}</b>
                    {f.hinweis && <small>{f.hinweis}</small>}
                  </span>
                  {/* Ein ausgeschalteter Schalter schickt gar nichts mit. Das
                      Begleitfeld sagt dem Server Action, dass es ihn gibt. */}
                  <input type="hidden" name={`schalter:${f.name}`} value="1" />
                  <input
                    type="checkbox"
                    role="switch"
                    className="schalter-feld"
                    name={`wert:${f.name}`}
                    defaultChecked={wert === "true"}
                  />
                  <input type="hidden" name={`alt:${f.name}`} value={wert} />
                </label>
              ) : (
              <label key={f.name} className={f.breit ? "breit" : f.halb ? "halb" : undefined}>
                <span id={`${id}-${f.name}`}>{f.label}</span>

                {f.art === "auswahl" ? (
                  <select {...verweise} name={`wert:${f.name}`} defaultValue={wert}>
                    {(f.optionen ?? []).map((o) => (
                      <option key={o.wert} value={o.wert}>
                        {o.label}
                      </option>
                    ))}
                  </select>
                ) : f.art === "datum" ? (
                  <KapselFeld {...verweise} type="date" name={`wert:${f.name}`} defaultValue={wert} />
                ) : (
                  <input
                    {...verweise}
                    placeholder=" "
                    type={eingabetyp(f.art)}
                    name={`wert:${f.name}`}
                    defaultValue={wert}
                    autoComplete={f.autoComplete ?? "off"}
                  />
                )}

                {f.hinweis && <span id={`${id}-${f.name}-hinweis`} className="beschreibung">{f.hinweis}</span>}
                <input type="hidden" name={`alt:${f.name}`} value={wert} />
              </label>
              )
            );
          })}
        </div>

        {/* Die Rückmeldung steht am Knopf, nicht über dem Formular - am
            Telefon wäre sie dort längst aus dem Bild (U56). */}
        {meldung && (
          <Rueckmeldung meldung={meldung} />
        )}

        <button className={props.hauptaktion ? "knopf haupt gross block" : props.zweitknopf ? "knopf leise" : "knopf haupt"} disabled={laeuft}>
          <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.amKnopf} verdeckt={() => setMeldung({ ...meldung!, amKnopf: false })}>Speichern</KnopfInhalt>
        </button>
      </form>
    </section>
  );
}
