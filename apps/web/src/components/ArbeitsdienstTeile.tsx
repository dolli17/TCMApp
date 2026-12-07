"use client";

import { useState, useTransition } from "react";
import { formatCents } from "@tcm/core";
import { jahrAbrechnen, sollStundenSetzen, stundenEintragen, stundenEntfernen } from "@/app/admin/arbeitsdienst/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";

export interface DienstZeile {
  member_id: string;
  member_name: string;
  arten: string;
  required_hours: number;
  completed_hours: number;
  missing_hours: number;
  eintraege: number;
  betrag_cents: number;
  abgerechnet: boolean;
}

export interface SollZeile {
  id: string;
  name: string;
  soll_stunden: number | null;
  mitglieder: number;
}

export interface DienstEintrag {
  id: string;
  worked_on: string;
  hours: number;
  description: string | null;
}

type Meldung = { ok: boolean; text: string } | null;

function Meldezeile({ meldung }: { meldung: Meldung }) {
  return meldung ? (
    <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">{meldung.text}</div>
  ) : null;
}

const std = (h: number) => `${String(Number(h)).replace(".", ",")} Std`;

/**
 * Rechts neben der Tabelle: das gewählte Mitglied mit seinem Stand,
 * „Stunden eintragen“ und den Einsätzen des Jahres (Board VwArbeitsdienst).
 * Nur der Vorstand trägt ein; gezählt werden ausschließlich bestätigte Stunden.
 */
export function DienstMitglied({ zeile, vorname, eintraege, jahr }: {
  zeile: DienstZeile;
  vorname: string;
  eintraege: DienstEintrag[];
  jahr: number;
}) {
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  // Das Jahr ergibt sich aus dem Tag: im vergangenen Jahr steht der letzte Tag drin.
  const vorgabe = heute.startsWith(String(jahr)) ? heute : `${jahr}-12-31`;
  const [amTag, setAmTag] = useState(vorgabe);
  const [stunden, setStunden] = useState("2");
  const [was, setWas] = useState("");
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();

  return (
    <aside className="dienst-mitglied" aria-label={`Arbeitsdienst von ${zeile.member_name}`}>
      <h2>{zeile.member_name}</h2>
      <p className="unter">{zeile.arten} · Soll {std(zeile.required_hours)}</p>
      <p className="gross tnum">
        {std(zeile.completed_hours)} <small>von {std(zeile.required_hours)}</small>
      </p>
      <Meldezeile meldung={meldung} />

      {zeile.abgerechnet ? (
        <p className="dienst-abgerechnet"><span className="statusmarke gruen">abgerechnet</span> {jahr} ist eingefroren, Stunden lassen sich nicht mehr nachtragen.</p>
      ) : (
        <form
          className="dienst-eintragen"
          aria-label={`${vorname}: Einsatz eintragen`}
          onSubmit={(e) => {
            e.preventDefault();
            starte(async () => {
              const r = await stundenEintragen({ mitgliedId: zeile.member_id, stunden: Number(stunden), amTag, beschreibung: was });
              setMeldung({ ok: r.ok, text: r.meldung });
              if (r.ok) setWas("");
            });
          }}
        >
          <h3>Stunden eintragen</h3>
          <div className="zwei">
            <label className="dienst-feld">
              <span>Tag</span>
              <input type="date" aria-label="Am" max={heute} value={amTag} onChange={(e) => setAmTag(e.target.value)} />
            </label>
            <label className="dienst-feld">
              <span>Stunden</span>
              <input type="number" min={0.25} max={24} step={0.25} value={stunden} onChange={(e) => setStunden(e.target.value)} />
            </label>
          </div>
          <label className="dienst-feld">
            <span>Was</span>
            <input aria-label="Was wurde gemacht" value={was} placeholder="z. B. Laub rechen" onChange={(e) => setWas(e.target.value)} />
          </label>
          <button className="knopf haupt breit" disabled={laeuft || amTag === "" || Number(stunden) <= 0}>Eintragen</button>
        </form>
      )}

      {eintraege.length > 0 && (
        <ul className="dienst-einsaetze" aria-label="Einsätze">
          {eintraege.map((e) => (
            <li key={e.id}>
              <span className="tag tnum">{new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit" }).format(new Date(`${e.worked_on}T12:00:00Z`))}</span>
              <span className="was">{e.description || "Arbeitsdienst"}</span>
              <b className="tnum">{std(e.hours)}</b>
              {!zeile.abgerechnet && (
                <button
                  type="button"
                  className="weg"
                  aria-label={`Einsatz vom ${e.worked_on} entfernen`}
                  disabled={laeuft}
                  onClick={() => starte(async () => {
                    const r = await stundenEntfernen(e.id);
                    setMeldung({ ok: r.ok, text: r.meldung });
                  })}
                >
                  ×
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
    </aside>
  );
}

/** „Soll je Beitragsart“ im Kopf: wer überhaupt Arbeitsdienst schuldet. */
export function SollFenster({ arten, jahr }: { arten: SollZeile[]; jahr: number }) {
  const [offen, setOffen] = useState(false);
  const [gewaehlt, setGewaehlt] = useState<SollZeile | null>(null);
  const [wert, setWert] = useState("");
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();

  return (
    <>
      <button type="button" className="knopf leise" onClick={() => setOffen(true)}>
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round" />
        </svg>
        Soll je Beitragsart
      </button>
      {offen && (
        <FensterKnopf
          titel={gewaehlt ? gewaehlt.name : "Soll je Beitragsart"}
          unterzeile={`Soll-Stunden ${jahr}`}
          offen
          onSchliessen={() => { setOffen(false); setGewaehlt(null); setMeldung(null); }}
        >
          <Meldezeile meldung={meldung} />
          {gewaehlt ? (
            <div className="soll-bearbeiten">
              <label className="dienst-feld">
                <span>Stunden</span>
                <input
                  type="number" min={0} max={200} step={0.5}
                  aria-label={`Soll-Stunden für ${gewaehlt.name}`}
                  value={wert}
                  onChange={(e) => setWert(e.target.value)}
                />
              </label>
              <div className="knopfreihe">
                <button type="button" className="knopf leise" onClick={() => setGewaehlt(null)}>Zurück</button>
                <button
                  type="button"
                  className="knopf haupt"
                  disabled={laeuft}
                  onClick={() => starte(async () => {
                    const r = await sollStundenSetzen({ artId: gewaehlt.id, jahr, stunden: Number(wert) });
                    setMeldung({ ok: r.ok, text: r.meldung });
                    if (r.ok) setGewaehlt(null);
                  })}
                >
                  Setzen
                </button>
              </div>
            </div>
          ) : (
            <>
              <p className="unterzeile">0 bedeutet: diese Beitragsart leistet keinen Arbeitsdienst. Das Soll eines Mitglieds ist die höchste Regel seiner Beitragsarten, nicht ihre Summe.</p>
              <ul className="liste-gruppe soll-liste" aria-label={`Soll-Stunden ${jahr}`}>
                {arten.map((a) => (
                  <li key={a.id}>
                    <button type="button" className="listenzeile" onClick={() => { setGewaehlt(a); setWert(String(a.soll_stunden ?? 0)); setMeldung(null); }}>
                      <span className="text"><b className="titel">{a.name}</b><small>{a.mitglieder} Mitglieder</small></span>
                      <span className={`hinweis-rechts${a.soll_stunden ? " gold" : ""}`}>{a.soll_stunden === null ? "—" : `${Number(a.soll_stunden)} h`}</span>
                    </button>
                  </li>
                ))}
              </ul>
            </>
          )}
        </FensterKnopf>
      )}
    </>
  );
}

/** „Jahr abrechnen …“ mit Rückfrage: friert das Jahr ein und erzeugt die Forderungen. */
export function JahrAbrechnen({ jahr, anzahl, summeCents, moeglich, erledigt }: {
  jahr: number;
  anzahl: number;
  summeCents: number;
  moeglich: boolean;
  /** Schon alles abgerechnet: nur noch die Meldung des letzten Laufs */
  erledigt: boolean;
}) {
  const [gefragt, setGefragt] = useState(false);
  const [meldung, setMeldung] = useState<Meldung>(null);
  const [laeuft, starte] = useTransition();

  return (
    <div className="jahr-abrechnen">
      {meldung && <Meldezeile meldung={meldung} />}
      {erledigt ? null : gefragt ? (
        <>
          <button type="button" className="knopf leise" onClick={() => setGefragt(false)}>Doch nicht</button>
          <button
            type="button"
            className="knopf gefahr"
            disabled={laeuft}
            onClick={() => starte(async () => {
              const r = await jahrAbrechnen(jahr, null);
              setMeldung({ ok: r.ok, text: r.meldung });
              setGefragt(false);
            })}
          >
            {anzahl} {anzahl === 1 ? "Forderung" : "Forderungen"} über {formatCents(summeCents)} erzeugen
          </button>
        </>
      ) : (
        <button
          type="button"
          className="knopf haupt"
          disabled={laeuft || !moeglich}
          title={moeglich ? undefined : `Abrechnen geht erst, wenn ${jahr} vorbei ist.`}
          onClick={() => setGefragt(true)}
        >
          Jahr abrechnen …
        </button>
      )}
    </div>
  );
}
