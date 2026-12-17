"use client";

import { useState, useTransition } from "react";
import { merkmalBeschreibung, type Database, type Json } from "@tcm/core";
import { merkmalEntfernen, merkmalSetzen } from "@/app/merkmale-aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/**
 * Eine Zeile von meine_merkmale bzw. merkmale_verwaltung (dieselben
 * Spalten). Die erzeugten Typen kennen kein null; ohne Wert sind
 * option_wert, option_bezeichnung, textwert und gesetzt_am leer.
 */
export type MerkmalZeile = Database["public"]["Functions"]["meine_merkmale"]["Returns"][number];

export interface MerkmalErgebnis {
  ok: boolean;
  meldung: string;
}

/** Setzen und Entfernen, je nach Sicht für die gewählte Person oder in der Verwaltung (app/merkmale-aktionen.ts). */
export type MerkmalSetzen = (code: string, option?: string, textwert?: string) => Promise<MerkmalErgebnis>;
export type MerkmalEntfernen = (code: string, option?: string) => Promise<MerkmalErgebnis>;

interface Option {
  wert: string;
  bezeichnung: string;
}

/** optionen kommt als jsonb-Liste von { wert, bezeichnung } (private.merkmale_von). */
function optionenLesen(json: Json | null | undefined): Option[] {
  if (!Array.isArray(json)) return [];
  const aus: Option[] = [];
  for (const o of json) {
    if (o && typeof o === "object" && !Array.isArray(o) && typeof o.wert === "string") {
      aus.push({ wert: o.wert, bezeichnung: typeof o.bezeichnung === "string" ? o.bezeichnung : o.wert });
    }
  }
  return aus;
}

/** Aus den Zeilen der RPC wird je Merkmal ein Eintrag mit allen seinen Werten. */
interface Merkmal {
  code: string;
  name: string;
  beschreibung: string | null;
  wertart: MerkmalZeile["wertart"];
  mehrfach: boolean;
  selbstAenderbar: boolean;
  darfIch: boolean;
  optionen: Option[];
  werte: { option: string | null; bezeichnung: string | null; text: string | null; seit: string | null }[];
}

function buendeln(zeilen: MerkmalZeile[]): Merkmal[] {
  const map = new Map<string, Merkmal>();

  for (const z of zeilen) {
    let m = map.get(z.code);
    if (!m) {
      m = {
        code: z.code,
        name: z.name,
        beschreibung: z.beschreibung ?? null,
        wertart: z.wertart,
        mehrfach: z.mehrfach,
        selbstAenderbar: z.selbst_aenderbar,
        darfIch: z.darf_ich,
        optionen: optionenLesen(z.optionen),
        werte: [],
      };
      map.set(z.code, m);
    }
    // Die RPC liefert auch Merkmale ohne Wert – dann bleibt die Liste leer.
    const option = z.option_wert ?? null;
    const text = z.textwert ?? null;
    if (option !== null || text !== null || (m.wertart === "ja_nein" && z.gesetzt_am)) {
      m.werte.push({ option, bezeichnung: z.option_bezeichnung ?? null, text, seit: z.gesetzt_am ?? null });
    }
  }

  return [...map.values()];
}

function datum(wert: string | null): string {
  if (!wert) return "";
  return new Intl.DateTimeFormat("de-DE").format(new Date(wert));
}

interface Props {
  zeilen: MerkmalZeile[];
  /** Ohne Angabe die Aktionen des Kontos (für die gewählte Person). Die Verwaltung reicht ihre mit der Person hinein. */
  setzen?: MerkmalSetzen;
  entfernen?: MerkmalEntfernen;
  titel?: string;
  text?: string;
  /** Konto: nur Merkmale, die die Person selbst pflegt, in der Anrede „du“. */
  nurSelbstpflege?: boolean;
  fuerAndere?: boolean;
  /** Den Titel nur als Namen der Karte führen, wenn die Seite ihn schon als Überschrift trägt. */
  ohneTitel?: boolean;
}

/**
 * Merkmale einer Person anzeigen und setzen.
 *
 * Dieselbe Komponente trägt zwei Ansichten: beim Vorstand alle Merkmale, im
 * Konto nur die Einwilligungen. Was jemand ändern darf, entscheidet die
 * Datenbank – `darf_ich` kommt fertig aus der RPC, hier wird es nur angezeigt.
 * Ohne eigene Aktionen gelten die des Kontos (merkmalSetzen,
 * merkmalEntfernen); die Verwaltung reicht ihre Fassungen mit der Person hinein.
 */
export function MerkmaleKarte(props: Props) {
  const setzen = props.setzen ?? merkmalSetzen;
  const entfernen = props.entfernen ?? merkmalEntfernen;
  // Die Rückmeldung gehört zu dem Merkmal, das gerade gespeichert wurde, und
  // steht an seiner Zeile. Oben in der Karte sähe sie am Telefon niemand (U56).
  const [meldung, setMeldung] = useState<{ code: string; ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [entwuerfe, setEntwuerfe] = useState<Record<string, string>>({});

  const merkmale = buendeln(props.zeilen).filter((m) =>
    props.nurSelbstpflege ? m.selbstAenderbar : true,
  );

  function fuehreAus(code: string, auf: () => Promise<MerkmalErgebnis>) {
    setMeldung(null);
    starte(async () => {
      const e = await auf();
      setMeldung({ code, ok: e.ok, text: e.meldung });
    });
  }

  if (merkmale.length === 0) {
    return (
      <section className="karte einstellungen" aria-label={props.titel ?? "Merkmale"}>
        {!props.ohneTitel && <h2 className="dpl">{props.titel ?? "Merkmale"}</h2>}
        <p className="leer">
          {props.nurSelbstpflege
            ? "Zurzeit sind keine Einwilligungen zu erteilen."
            : "Es sind noch keine Merkmale angelegt."}
        </p>
      </section>
    );
  }

  return (
    <section
      className={`karte einstellungen${props.nurSelbstpflege ? " einwilligungs-karten" : ""}`}
      aria-label={props.titel ?? "Merkmale"}
    >
      {!props.ohneTitel && <h2 className="dpl">{props.titel ?? "Merkmale"}</h2>}
      {props.text && <p className="unterzeile">{props.text}</p>}

      {merkmale.map((m) => {
        const gesetzt = m.werte.length > 0;
        // Eine Liste mit genau einem Wert und wenigen Möglichkeiten ist eine
        // Wahl wie Ja/Nein und sieht auch so aus - kein Auswahlfeld
        // „Auswählen…“ zwischen lauter Segmenten, das nicht zeigt, was gilt (U71).
        const einzelwahl = m.wertart === "liste" && !m.mehrfach && m.optionen.length > 1 && m.optionen.length <= 4;

        return (
          <div key={m.code} className="einstellung">
            <span className="titel">{m.name}</span>
            <span className="beschreibung">
              {merkmalBeschreibung(m.code, m.beschreibung, props.nurSelbstpflege && !props.fuerAndere ? "mitglied" : "verwaltung")}
            </span>

            {m.wertart === "ja_nein" ? (
              <>
                {/* Ja/Nein ist überall derselbe Schalter (knoepfe-felder.css). */}
                <span className="schalter-platz">
                  <input
                    type="checkbox"
                    role="switch"
                    className="schalter-feld"
                    aria-label={m.name}
                    checked={gesetzt}
                    disabled={laeuft || !m.darfIch}
                    onChange={() =>
                      fuehreAus(m.code, () =>
                        gesetzt ? entfernen(m.code) : setzen(m.code),
                      )
                    }
                  />
                </span>
                {gesetzt && m.werte[0]?.seit && (
                  <span className="beschreibung erteilt">Erteilt am {datum(m.werte[0].seit)}</span>
                )}
              </>
            ) : einzelwahl ? (
              <>
                {/* Eine Wahl aus wenigen Möglichkeiten: dasselbe Auswahlfeld wie in
                    den Einstellungen, rechts in der Zeile; es zeigt, was gilt (U71). */}
                <select
                  className="wahl-feld"
                  aria-label={m.name}
                  value={m.werte[0]?.option ?? ""}
                  disabled={laeuft || !m.darfIch}
                  onChange={(e) => {
                    const wert = e.target.value;
                    if (wert && wert !== m.werte[0]?.option) fuehreAus(m.code, () => setzen(m.code, wert));
                  }}
                >
                  {!gesetzt && <option value="">Noch nichts gewählt</option>}
                  {m.optionen.map((o) => (
                    <option key={o.wert} value={o.wert}>
                      {o.bezeichnung}
                    </option>
                  ))}
                </select>
              </>
            ) : m.wertart === "liste" ? (
              <>
                {m.werte.length > 0 && (
                  <ul className="marken" aria-label={`${m.name}: gewählt`}>
                    {m.werte.map((w) => (
                      <li key={w.option ?? w.text}>
                        <span>{w.bezeichnung ?? w.option}</span>
                        {m.darfIch && (
                          <button data-laden
                            type="button"
                            aria-label={`${w.bezeichnung ?? w.option} entfernen`}
                            disabled={laeuft}
                            onClick={() =>
                              fuehreAus(m.code, () =>
                                entfernen(m.code, w.option ?? undefined),
                              )
                            }
                          >
                            ×
                          </button>
                        )}
                      </li>
                    ))}
                  </ul>
                )}

                {m.darfIch && (m.mehrfach || m.werte.length === 0) && (
                  <select
                    aria-label={m.name}
                    value=""
                    disabled={laeuft}
                    onChange={(e) => {
                      const wert = e.target.value;
                      if (wert) fuehreAus(m.code, () => setzen(m.code, wert));
                    }}
                  >
                    <option value="">Auswählen…</option>
                    {m.optionen
                      .filter((o) => !m.werte.some((w) => w.option === o.wert))
                      .map((o) => (
                        <option key={o.wert} value={o.wert}>
                          {o.bezeichnung}
                        </option>
                      ))}
                  </select>
                )}
              </>
            ) : (
              <>
                <input
                  type={m.wertart === "datum" ? "date" : m.wertart === "zahl" ? "number" : "text"}
                  aria-label={m.name}
                  disabled={laeuft || !m.darfIch}
                  value={entwuerfe[m.code] ?? m.werte[0]?.text ?? ""}
                  onChange={(e) => setEntwuerfe({ ...entwuerfe, [m.code]: e.target.value })}
                />
                {m.darfIch && (
                  <button data-laden
                    className="knopf klein"
                    disabled={laeuft || (entwuerfe[m.code] ?? "") === (m.werte[0]?.text ?? "")}
                    onClick={() =>
                      fuehreAus(m.code, () =>
                        setzen(m.code, undefined, entwuerfe[m.code] ?? ""),
                      )
                    }
                  >
                    Speichern
                  </button>
                )}
              </>
            )}

            {!m.darfIch && (
              <span className="beschreibung">Dieses Merkmal pflegt der Vorstand.</span>
            )}

            <div className="zeilen-meldung" role="status">
              {meldung?.code === m.code && (
                <Rueckmeldung meldung={meldung} />
              )}
            </div>
          </div>
        );
      })}
    </section>
  );
}
