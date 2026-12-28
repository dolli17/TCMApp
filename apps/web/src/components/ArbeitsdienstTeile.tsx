"use client";

import { useState, useTransition, type FormEvent } from "react";
import { formatCents, stundenText, type Database } from "@tcm/core";
import { jahrAbrechnen, sollStundenSetzen, stundenEintragen, stundenEntfernen } from "@/app/admin/arbeitsdienst/aktionen";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { useAbschluss, useGehalten } from "@/lib/abschluss";
import { dienstName } from "@/lib/arbeitsdienst";

type Zeile<N extends keyof Database["public"]["Functions"]> =
  Database["public"]["Functions"][N]["Returns"] extends readonly (infer Z)[] ? Z : never;

/** Zeile von arbeitsdienst_uebersicht(p_jahr); name ist "Nachname, Vorname". */
export type DienstZeile = Zeile<"arbeitsdienst_uebersicht">;

/**
 * Eine Beitragsart mit ihrem Soll, so wie beitragsarten_uebersicht(p_jahr) sie
 * liefert (die Seite der Einstellungen reicht die Zeilen unverändert herein).
 * Ohne Regel ist pflichtstunden leer.
 */
export type SollZeile = Pick<Zeile<"beitragsarten_uebersicht">, "id" | "name" | "zuordnungen"> & {
  pflichtstunden: number | null;
  pflichtstunden_erstes_jahr: number | null;
};

/** Ein Eintrag aus arbeitsstunden (Spalten wie in der Tabelle). */
export interface DienstEintrag {
  id: string;
  tag: string;
  stunden: number;
  beschreibung: string | null;
}


type Meldung = { ok: boolean; text: string } | null;

function Meldezeile({ meldung }: { meldung: Meldung }) {
  return meldung ? (
    <Rueckmeldung meldung={meldung} />
  ) : null;
}

// Arbeitsstunden sind ganze Stunden (Teil 21, S5); stundenText zeigt sie ohne Nachkommastellen.
const std = (h: number) => `${stundenText(Number(h))} Std`;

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
    <aside className="dienst-mitglied" aria-label={`Arbeitsdienst von ${dienstName(zeile.name)}`}>
      <h2>{dienstName(zeile.name)}</h2>
      <p className="unter">{zeile.beitragsarten} · Soll {std(zeile.soll)}</p>
      <p className="gross tnum">
        {std(zeile.ist)} <small>von {std(zeile.soll)}</small>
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
              const r = await stundenEintragen({ personId: zeile.person_id, stunden: Number(stunden), amTag, beschreibung: was });
              setMeldung({ ok: r.ok, text: r.meldung });
              if (r.ok) setWas("");
            });
          }}
        >
          <h3>Stunden eintragen</h3>
          <div className="zwei">
            <label className="dienst-feld">
              <span>Tag</span>
              <KapselFeld type="date" aria-label="Am" max={heute} value={amTag} onChange={(e) => setAmTag(e.target.value)} />
            </label>
            <label className="dienst-feld">
              <span>Stunden</span>
              <input placeholder=" " type="number" min={1} max={24} step={1} inputMode="numeric" value={stunden} onChange={(e) => setStunden(e.target.value)} />
            </label>
          </div>
          <label className="dienst-feld">
            <span>Was wurde gemacht</span>
            <input value={was} placeholder=" " onChange={(e) => setWas(e.target.value)} />
          </label>
          <button className="knopf haupt breit" disabled={laeuft || amTag === "" || Number(stunden) <= 0}>
            <KnopfInhalt laedt={laeuft} ladetext="Wird eingetragen…">Eintragen</KnopfInhalt>
          </button>
        </form>
      )}

      {eintraege.length > 0 && (
        <ul className="dienst-einsaetze" aria-label="Einsätze">
          {eintraege.map((e) => (
            <li key={e.id}>
              <span className="tag tnum">{new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit" }).format(new Date(`${e.tag}T12:00:00Z`))}</span>
              <span className="was">{e.beschreibung || "Arbeitsdienst"}</span>
              <b className="tnum">{std(e.stunden)}</b>
              {!zeile.abgerechnet && (
                <button data-laden
                  type="button"
                  className="weg"
                  aria-label={`Einsatz vom ${e.tag} entfernen`}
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
/**
 * Soll-Stunden je Beitragsart als Zeilen der Einstellungen (Board
 * VwLastschrift): links die Beitragsart, rechts die Stunden. Gespeichert wird
 * über die dunkle Leiste, nur was sich geändert hat.
 */
export function SollJeBeitragsart({ arten: geladen, jahr }: { arten: SollZeile[]; jahr: number }) {
  // Nur geänderte Felder stehen in `werte`; alle anderen zeigen den Stand aus der Datenbank,
  // auch nachdem die Seite nach dem Speichern neu geladen hat.
  const gespeichert = (a: SollZeile) => String(Number(a.pflichtstunden ?? 0));
  const [werte, setWerte] = useState<Record<string, string>>({});
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss();
  const arten = useGehalten(geladen, meldung);
  const wert = (a: SollZeile) => werte[a.id] ?? gespeichert(a);
  const geaendert = arten.filter((a) => wert(a) !== gespeichert(a));

  function speichern(ev: FormEvent) {
    ev.preventDefault();
    abschicken(async () => {
      for (const a of geaendert) {
        const r = await sollStundenSetzen({
          artId: a.id, jahr, stunden: Number(wert(a).replace(",", ".")),
          // Das Soll im ersten Jahr pflegt diese Liste nicht: es bleibt, wie es ist.
          ersteJahr: a.pflichtstunden_erstes_jahr ?? Number(wert(a).replace(",", ".")),
        });
        if (!r.ok) return { ok: false, meldung: `${a.name}: ${r.meldung}` };
      }
      return { ok: true, meldung: geaendert.length === 1 ? "Das Soll ist gespeichert." : "Die Soll-Stunden sind gespeichert." };
    }, () => setWerte({}));
  }

  return (
    <section className="liste-abschnitt einstellungen" aria-label={`Soll je Beitragsart ${jahr}`}>
      <h2>Soll je Beitragsart {jahr}</h2>
      <p className="unterzeile">0 heißt: keine Pflicht. Gehört ein Mitglied zu mehreren Beitragsarten, gilt das höchste Soll.</p>
      <Meldezeile meldung={meldung} />
      <form onSubmit={speichern}>
        <div className="liste-gruppe einstellungs-felder">
          {arten.map((a) => (
            <label key={a.id} className="einstellung">
              <span className="titel">{a.name}</span>
              <span className="beschreibung">{a.zuordnungen === 1 ? "1 Mitglied" : `${a.zuordnungen} Mitglieder`}</span>
              <span className="feld-einheit">
                <input
                  type="number" min={0} max={200} step={0.5}
                  value={wert(a)}
                  onChange={(e) => { setWerte({ ...werte, [a.id]: e.target.value }); setMeldung(null); }}
                  aria-label={`Soll-Stunden für ${a.name}`}
                />
                <span aria-hidden="true">Stunden</span>
              </span>
            </label>
          ))}
        </div>
        <div className={`ungespeichert-leiste${geaendert.length > 0 ? " an" : ""}`} role="region" aria-label="Ungespeicherte Änderungen" hidden={geaendert.length === 0}>
          <span>Du hast Änderungen, die noch nicht gespeichert sind.</span>
          <button type="button" className="verwerfen" onClick={() => { setWerte({}); setMeldung(null); }} disabled={laeuft}>Verwerfen</button>
          <button className="speichern" disabled={laeuft}><KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gespeichert…">Speichern</KnopfInhalt></button>
        </div>
      </form>
    </section>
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
          <button data-laden
            type="button"
            className="knopf gefahr"
            disabled={laeuft}
            onClick={() => starte(async () => {
              const r = await jahrAbrechnen(jahr);
              setMeldung({ ok: r.ok, text: r.meldung });
              setGefragt(false);
            })}
          >
            {anzahl} {anzahl === 1 ? "Forderung" : "Forderungen"} über {formatCents(summeCents)} erzeugen
          </button>
        </>
      ) : (
        <button data-laden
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
