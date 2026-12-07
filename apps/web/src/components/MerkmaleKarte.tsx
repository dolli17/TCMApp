"use client";

import { useState, useTransition } from "react";
import { merkmalBeschreibung } from "@tcm/core";
import { merkmalEntfernen, merkmalSetzen } from "@/app/merkmale-aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";

export interface MerkmalZeile {
  code: string;
  name: string;
  description: string;
  value_kind: "list" | "text" | "date" | "boolean" | "number";
  multiple: boolean;
  self_editable: boolean;
  darf_ich: boolean;
  option_value: string | null;
  option_label: string | null;
  text_value: string | null;
  set_at: string | null;
  optionen: { value: string; label: string }[];
}

/** Aus den Zeilen der RPC wird je Merkmal ein Eintrag mit allen seinen Werten. */
interface Merkmal {
  code: string;
  name: string;
  description: string;
  art: MerkmalZeile["value_kind"];
  multiple: boolean;
  darfIch: boolean;
  optionen: { value: string; label: string }[];
  werte: { option: string | null; label: string | null; text: string | null; seit: string | null }[];
}

function buendeln(zeilen: MerkmalZeile[]): Merkmal[] {
  const map = new Map<string, Merkmal>();

  for (const z of zeilen) {
    let m = map.get(z.code);
    if (!m) {
      m = {
        code: z.code,
        name: z.name,
        description: z.description,
        art: z.value_kind,
        multiple: z.multiple,
        darfIch: z.darf_ich,
        optionen: z.optionen ?? [],
        werte: [],
      };
      map.set(z.code, m);
    }
    // Die RPC liefert auch Merkmale ohne Wert – dann bleibt die Liste leer.
    if (z.option_value !== null || z.text_value !== null) {
      m.werte.push({
        option: z.option_value,
        label: z.option_label,
        text: z.text_value,
        seit: z.set_at,
      });
    }
  }

  return [...map.values()];
}

function datum(wert: string | null): string {
  if (!wert) return "";
  return new Intl.DateTimeFormat("de-DE").format(new Date(wert));
}

interface Props {
  mitgliedId: string;
  zeilen: MerkmalZeile[];
  titel?: string;
  text?: string;
  /** Nur Merkmale zeigen, die das Mitglied selbst setzen darf (Konto-Ansicht). */
  nurSelbstpflege?: boolean;
  /** Den Titel nur als Namen der Karte führen, wenn die Seite ihn schon als Überschrift trägt. */
  ohneTitel?: boolean;
}

/**
 * Merkmale eines Mitglieds anzeigen und setzen.
 *
 * Dieselbe Komponente trägt zwei Ansichten: beim Vorstand alle Merkmale, im
 * Konto nur die Einwilligungen. Was jemand ändern darf, entscheidet die
 * Datenbank – `darf_ich` kommt fertig aus der RPC, hier wird es nur angezeigt.
 */
export function MerkmaleKarte(props: Props) {
  // Die Rückmeldung gehört zu dem Merkmal, das gerade gespeichert wurde, und
  // steht an seiner Zeile. Oben in der Karte sähe sie am Telefon niemand (U56).
  const [meldung, setMeldung] = useState<{ code: string; ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [entwuerfe, setEntwuerfe] = useState<Record<string, string>>({});

  const merkmale = buendeln(props.zeilen).filter((m) =>
    props.nurSelbstpflege ? props.zeilen.some((z) => z.code === m.code && z.self_editable) : true,
  );

  function fuehreAus(code: string, auf: () => Promise<{ ok: boolean; meldung: string }>) {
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
        const einzelwahl = m.art === "list" && !m.multiple && m.optionen.length > 1 && m.optionen.length <= 4;

        return (
          <div key={m.code} className="einstellung">
            <span className="titel">{m.name}</span>
            <span className="beschreibung">
              {merkmalBeschreibung(m.code, m.description, props.nurSelbstpflege ? "mitglied" : "verwaltung")}
            </span>

            {m.art === "boolean" ? (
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
                        gesetzt ? merkmalEntfernen(props.mitgliedId, m.code) : merkmalSetzen(props.mitgliedId, m.code),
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
                    if (wert && wert !== m.werte[0]?.option) fuehreAus(m.code, () => merkmalSetzen(props.mitgliedId, m.code, wert));
                  }}
                >
                  {!gesetzt && <option value="">Noch nichts gewählt</option>}
                  {m.optionen.map((o) => (
                    <option key={o.value} value={o.value}>
                      {o.label}
                    </option>
                  ))}
                </select>
              </>
            ) : m.art === "list" ? (
              <>
                {m.werte.length > 0 && (
                  <ul className="marken" aria-label={`${m.name}: gewählt`}>
                    {m.werte.map((w) => (
                      <li key={w.option ?? w.text}>
                        <span>{w.label ?? w.option}</span>
                        {m.darfIch && (
                          <button data-laden
                            type="button"
                            aria-label={`${w.label ?? w.option} entfernen`}
                            disabled={laeuft}
                            onClick={() =>
                              fuehreAus(m.code, () =>
                                merkmalEntfernen(props.mitgliedId, m.code, w.option ?? undefined),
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

                {m.darfIch && (m.multiple || m.werte.length === 0) && (
                  <select
                    aria-label={m.name}
                    value=""
                    disabled={laeuft}
                    onChange={(e) => {
                      const wert = e.target.value;
                      if (wert) fuehreAus(m.code, () => merkmalSetzen(props.mitgliedId, m.code, wert));
                    }}
                  >
                    <option value="">Auswählen…</option>
                    {m.optionen
                      .filter((o) => !m.werte.some((w) => w.option === o.value))
                      .map((o) => (
                        <option key={o.value} value={o.value}>
                          {o.label}
                        </option>
                      ))}
                  </select>
                )}
              </>
            ) : (
              <>
                <input
                  type={m.art === "date" ? "date" : m.art === "number" ? "number" : "text"}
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
                        merkmalSetzen(props.mitgliedId, m.code, undefined, entwuerfe[m.code] ?? ""),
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
