"use client";

import { useEffect, useRef, useState, useTransition, type FormEvent } from "react";
import {
  BENACHRICHTIGUNGS_GRUPPEN, einstellungsEingabe, einstellungsEingabeWert, formatCents,
  type BenachrichtigungsGruppe, type EinstellungZeile,
} from "@tcm/core";
import {
  benachrichtigungenSpeichern, einstellungenSpeichern, type AktionsErgebnis,
} from "@/app/admin/einstellungs-aktionen";
import { KapselFeld } from "@/components/KapselFeld";
import { Gruppenkopf } from "@/components/Listenzeile";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Zeile der Tabelle einstellungen (EinstellungZeile im Kern). */
export type Einstellung = EinstellungZeile;

/**
 * Anker für Hinweise wie „Es fehlt noch die IBAN“ (Finanzen): Ein Link auf
 * /admin/einstellungen/lastschrift#iban setzt den Cursor gleich ins Feld (U50).
 */
const ANKER: Record<string, string> = {
  "sepa.glaeubiger_name": "glaeubiger-name",
  "sepa.glaeubiger_id": "glaeubiger-id",
  "sepa.glaeubiger_iban": "iban",
  "sepa.glaeubiger_bic": "bic",
};

/** Einheit hinter einer Zahl, am Ende des Schlüssels erkannt. */
function einheit(schluessel: string): string | null {
  if (schluessel.endsWith("_tage")) return "Tage";
  if (schluessel.endsWith("_minuten")) return "Minuten";
  if (schluessel.endsWith("_monate")) return "Monate";
  return null;
}

/**
 * Eine Einstellung als Zeile: Bezeichnung, Beschreibung, rechts die Eingabe.
 *
 * Bezeichnung und Beschreibung stehen in der Tabelle, welches Feld eine
 * Einstellung bekommt, sagt der Kern (einstellungsEingabe). Beträge stehen
 * in Cent in der Datenbank und werden hier in Euro gezeigt; der Kern rechnet
 * beim Speichern zurück.
 */
function EinstellungsFeld({ e }: { e: Einstellung }) {
  const eingabe = einstellungsEingabe(e);
  const wert = einstellungsEingabeWert(e);
  const text = typeof wert === "string" ? wert : "";
  const anker = ANKER[e.schluessel];
  const feld = useRef<HTMLInputElement & HTMLSelectElement>(null);
  const id = `einstellung-${e.schluessel.replace(/\W/g, "-")}`;

  useEffect(() => {
    if (anker && window.location.hash === `#${anker}`) feld.current?.focus();
  }, [anker]);

  if (eingabe.feld === "liste") {
    const an = new Set(Array.isArray(wert) ? wert : []);
    if (!eingabe.optionen) {
      // Eine freie Liste ohne feste Werte: durch Kommas getrennt.
      return (
        <label className="einstellung">
          <span className="titel">{e.bezeichnung}</span>
          {e.beschreibung && <span className="beschreibung">{e.beschreibung}</span>}
          <input type="text" name={`kommas:${e.schluessel}`} defaultValue={[...an].join(", ")} aria-label={e.bezeichnung} />
        </label>
      );
    }
    const rechte = e.schluessel === "minderjaehrige.erlaubt";
    // Eine Gruppe statt fieldset: dessen Legende sitzt in der Trennlinie.
    return (
      <div className="einstellung liste" role="group" aria-labelledby={id}>
        <span className="titel" id={id}>{e.bezeichnung}</span>
        {e.beschreibung && <span className="beschreibung">{e.beschreibung}</span>}
        <input type="hidden" name={`liste:${e.schluessel}`} value="" />
        <div className={rechte ? "rechte-liste" : "haken-raster"}>
          {eingabe.optionen.map((o) => (
            <label key={o.wert} className={rechte ? "schalter" : "wahl"}>
              <input type="checkbox" role={rechte ? "switch" : undefined} name={`art:${e.schluessel}`} value={o.wert} defaultChecked={an.has(o.wert)} />
              {o.bezeichnung}
            </label>
          ))}
        </div>
      </div>
    );
  }

  if (eingabe.feld === "schalter") {
    // Schalter wie im Board (VwLastschrift): eine Checkbox mit role="switch".
    // Nicht angehakt fehlt sie in den Formulardaten; die Marke `schalter:`
    // sagt der Aktion, dass dann „aus“ gemeint ist.
    return (
      <div className="einstellung schalter-zeile">
        <label className="titel" htmlFor={id}>{e.bezeichnung}</label>
        {e.beschreibung && <span className="beschreibung">{e.beschreibung}</span>}
        <span className="schalter-platz">
          <input
            ref={feld}
            id={id}
            type="checkbox"
            role="switch"
            className="einstellung-schalter"
            name={`an:${e.schluessel}`}
            value="true"
            defaultChecked={wert === true}
          />
        </span>
        <input type="hidden" name={`schalter:${e.schluessel}`} value="" />
      </div>
    );
  }

  let feldElement;
  switch (eingabe.feld) {
    case "euro":
      feldElement = (
        <span className="feld-einheit">
          <input
            ref={feld}
            id={anker}
            type="text"
            inputMode="decimal"
            name={`euro:${e.schluessel}`}
            defaultValue={text}
            placeholder="0,00"
            aria-label={e.bezeichnung}
            title={eingabe.maximum !== null ? `Höchstens ${formatCents(eingabe.maximum)}` : undefined}
          />
          <span aria-hidden="true">€</span>
        </span>
      );
      break;
    case "auswahl": {
      const optionen = eingabe.optionen.some((o) => o.wert === text)
        ? eingabe.optionen
        : [...eingabe.optionen, { wert: text, bezeichnung: text }];
      feldElement = (
        <select ref={feld} id={anker} name={`wert:${e.schluessel}`} defaultValue={text} aria-label={e.bezeichnung}>
          {optionen.map((o) => (
            <option key={o.wert} value={o.wert}>{o.bezeichnung}</option>
          ))}
        </select>
      );
      break;
    }
    case "uhrzeit":
    case "datum":
      // Uhrzeit und Datum als Kapsel mit deutschem Wert (TCM-54)
      feldElement = (
        <KapselFeld
          ref={feld}
          id={anker}
          type={eingabe.feld === "uhrzeit" ? "time" : "date"}
          name={`wert:${e.schluessel}`}
          defaultValue={text}
          step={eingabe.feld === "uhrzeit" ? 900 : undefined}
          aria-label={e.bezeichnung}
        />
      );
      break;
    case "zahl": {
      const zahl = (
        <input
          ref={feld}
          id={anker}
          type="number"
          name={`wert:${e.schluessel}`}
          defaultValue={text}
          min={eingabe.minimum ?? undefined}
          max={eingabe.maximum ?? undefined}
          aria-label={e.bezeichnung}
        />
      );
      const e2 = einheit(e.schluessel);
      feldElement = e2 ? (
        <span className="feld-einheit">
          {zahl}
          <span aria-hidden="true">{e2}</span>
        </span>
      ) : zahl;
      break;
    }
    case "kommazahl":
      feldElement = (
        <input ref={feld} id={anker} type="text" inputMode="decimal" name={`wert:${e.schluessel}`} defaultValue={text} aria-label={e.bezeichnung} />
      );
      break;
    default:
      feldElement = (
        <input ref={feld} id={anker} type="text" name={`wert:${e.schluessel}`} defaultValue={text} aria-label={e.bezeichnung} />
      );
  }

  return (
    <label className="einstellung">
      <span className="titel">{e.bezeichnung}</span>
      {e.beschreibung && <span className="beschreibung">{e.beschreibung}</span>}
      {feldElement}
    </label>
  );
}

/**
 * onSubmit statt `<form action>`: React 19 setzt ein Formular nach jeder
 * Action zurück, auch wenn sie {ok:false} meldet - dann wären alle Eingaben
 * weg. So bleiben sie stehen. Nach einem Erfolg baut `stand` die Felder neu
 * auf, damit sie die gespeicherten Werte zeigen (etwa "17,50" statt "17,5").
 */
function useSpeichern(aktion: (fd: FormData) => Promise<AktionsErgebnis> = einstellungenSpeichern) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [stand, setStand] = useState(0);
  const [geaendert, setGeaendert] = useState(false);
  const [laeuft, starte] = useTransition();

  function abschicken(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const fd = new FormData(ev.currentTarget);
    starte(async () => {
      const e = await aktion(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) { setStand((n) => n + 1); setGeaendert(false); }
    });
  }

  /** „Verwerfen“: das Formular baut sich mit den gespeicherten Werten neu auf. */
  function verwerfen() {
    setStand((n) => n + 1);
    setGeaendert(false);
    setMeldung(null);
  }

  const hinweis = meldung && (
    <Rueckmeldung meldung={meldung} />
  );
  const leiste = (text = "Speichern") => (
    <div className={`ungespeichert-leiste${geaendert ? " an" : ""}`} role="region" aria-label="Ungespeicherte Änderungen" hidden={!geaendert}>
      <span>Du hast Änderungen, die noch nicht gespeichert sind.</span>
      <button type="button" className="verwerfen" onClick={verwerfen} disabled={laeuft}>Verwerfen</button>
      <button className="speichern" disabled={laeuft}><KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.ok}>{text}</KnopfInhalt></button>
    </div>
  );
  const merken = () => setGeaendert(true);
  return { abschicken, stand, laeuft, hinweis, leiste, merken };
}

/**
 * Die geladenen Werte als Schlüssel fürs Formular. `stand` allein reicht
 * nicht: das Formular baut sich nach dem Speichern neu auf, bevor die frischen
 * Werte vom Server da sind, und die Felder behielten den alten Stand. Ändern
 * sich die Werte, baut es sich noch einmal auf.
 */
function fassung(eintraege: readonly { schluessel: string; wert: unknown }[]): string {
  return eintraege.map((e) => `${e.schluessel}=${JSON.stringify(e.wert)}`).join("|");
}

function Felder({ eintraege }: { eintraege: Einstellung[] }) {
  return (
    <div className="liste-gruppe einstellungs-felder">
      {eintraege.map((e) => <EinstellungsFeld key={e.schluessel} e={e} />)}
    </div>
  );
}

/**
 * Eine gruppierte Karte je Themengruppe, jede mit eigenem Formular und eigener
 * Rückmeldung; die Felder stehen als Zeilen darin, das Eingabefeld rechts.
 *
 * Getrennt statt ein großes Formular über alles: wer die Schließzeit ändert,
 * soll nicht versehentlich die Gläubiger-ID mit abschicken.
 */
export function EinstellungsGruppe({
  titel, text, eintraege,
}: {
  titel: string;
  text: string;
  eintraege: Einstellung[];
}) {
  const { abschicken, stand, hinweis, leiste, merken } = useSpeichern();
  if (eintraege.length === 0) return null;

  // Gespeichert wird über die dunkle Leiste, sobald sich etwas geändert hat (Board VwLastschrift).
  return (
    <section className="liste-abschnitt einstellungen" aria-label={titel}>
      <Gruppenkopf titel={titel} />
      <p className="unterzeile">{text}</p>
      {hinweis}

      <form key={`${stand}:${fassung(eintraege)}`} onSubmit={abschicken} onChange={merken} onInput={merken}>
        <Felder eintraege={eintraege} />
        {leiste()}
      </form>
    </section>
  );
}

/**
 * Mehrere Gruppen in einem Formular mit einem Knopf (Allgemein, U12). Dort
 * stehen lauter kleine, unabhängige Werte; drei Knöpfe ließen offen, welcher
 * was speichert. Gespeichert wird ohnehin nur, was sich geändert hat. Der
 * Knopf haftet unten am Bildschirm, solange das Formular zu sehen ist (U64).
 */
export function EinstellungsFormular({
  gruppen,
}: {
  gruppen: { titel: string; text: string; eintraege: Einstellung[] }[];
}) {
  const { abschicken, stand, hinweis, leiste, merken } = useSpeichern();

  return (
    <form
      key={`${stand}:${fassung(gruppen.flatMap((g) => g.eintraege))}`}
      onSubmit={abschicken}
      onChange={merken}
      onInput={merken}
      className="einstellungs-formular"
    >
      <div className="einstellungs-raster">
        {gruppen.map((g) => (
          <section key={g.titel} className="liste-abschnitt einstellungen" aria-label={g.titel}>
            <Gruppenkopf titel={g.titel} />
            <p className="unterzeile">{g.text}</p>
            <Felder eintraege={g.eintraege} />
          </section>
        ))}
      </div>
      {hinweis}
      {leiste("Alle Änderungen speichern")}
    </form>
  );
}

/** Eine Zeile des Katalogs benachrichtigungsarten. */
export interface Benachrichtigungsart {
  art: string;
  gruppe: string;
  bezeichnung: string;
  mail: boolean;
  push: boolean;
  pflichtmail: boolean;
  rang: number;
}

const GRUPPEN_REIHE: readonly BenachrichtigungsGruppe[] = ["buchung", "veranstaltung", "geld", "mitgliedschaft", "verwaltung"];

function gruppenTitel(gruppe: string): string {
  return Object.hasOwn(BENACHRICHTIGUNGS_GRUPPEN, gruppe)
    ? BENACHRICHTIGUNGS_GRUPPEN[gruppe as BenachrichtigungsGruppe].bezeichnung
    : "Weitere";
}

/**
 * Die Benachrichtigungsarten als eine Tabelle (U64): eine Zeile je Ereignis,
 * eine Spalte für E-Mail und eine für Push, nach Gruppe des Katalogs
 * gegliedert. Eine Pflichtmail geht immer per E-Mail; ihr Schalter bleibt an.
 *
 * Je Art geht `art:<art>` mit dem bisherigen Stand mit, damit die Aktion nur
 * Geändertes speichert.
 */
export function BenachrichtigungsFormular({ arten }: { arten: Benachrichtigungsart[] }) {
  const { abschicken, stand, hinweis, leiste, merken } = useSpeichern(benachrichtigungenSpeichern);
  const bekannt = new Set<string>(GRUPPEN_REIHE);
  const gruppen = [...GRUPPEN_REIHE, "weitere"]
    .map((g) => ({
      titel: gruppenTitel(g),
      arten: arten
        .filter((a) => (g === "weitere" ? !bekannt.has(a.gruppe) : a.gruppe === g))
        .sort((a, b) => a.rang - b.rang || a.bezeichnung.localeCompare(b.bezeichnung, "de")),
    }))
    .filter((g) => g.arten.length > 0);

  return (
    <form
      key={`${stand}:${arten.map((a) => `${a.art}=${a.mail ? 1 : 0}${a.push ? 1 : 0}`).join("|")}`}
      onSubmit={abschicken}
      onChange={merken}
      className="einstellungs-formular"
    >
      <section className="liste-abschnitt einstellungen mit-matrix" aria-label="E-Mail und Push">
        <Gruppenkopf titel="E-Mail und Push" />
        <p className="unterzeile">Je Ereignis, ob es zusätzlich verschickt wird.</p>
        <div className="liste-gruppe matrix-karte">
          <table className="benachrichtigungs-matrix">
            <caption className="sr-only">E-Mail und Push</caption>
            <thead>
              <tr>
                <th scope="col">Ereignis</th>
                <th scope="col">E-Mail</th>
                <th scope="col">Push</th>
              </tr>
            </thead>
            {gruppen.map((g) => (
              <tbody key={g.titel}>
                <tr className="bereich">
                  <th scope="colgroup" colSpan={3}>{g.titel}</th>
                </tr>
                {g.arten.map((a) => (
                  <tr key={a.art}>
                    <th scope="row">
                      {a.bezeichnung}
                      <input type="hidden" name={`art:${a.art}`} value={`${a.mail ? 1 : 0},${a.push ? 1 : 0}`} />
                    </th>
                    <td>
                      <label className="schalter">
                        <input
                          type="checkbox"
                          role="switch"
                          name={`mail:${a.art}`}
                          defaultChecked={a.mail || a.pflichtmail}
                          disabled={a.pflichtmail}
                          title={a.pflichtmail ? "Geht immer per E-Mail." : undefined}
                        />
                        <span className="sr-only">{`${a.bezeichnung} – E-Mail`}</span>
                      </label>
                      {/* Ein gesperrter Schalter schickt nichts mit; die Pflichtmail bleibt an. */}
                      {a.pflichtmail && <input type="hidden" name={`mail:${a.art}`} value="on" />}
                    </td>
                    <td>
                      <label className="schalter">
                        <input type="checkbox" role="switch" name={`push:${a.art}`} defaultChecked={a.push} />
                        <span className="sr-only">{`${a.bezeichnung} – Push`}</span>
                      </label>
                    </td>
                  </tr>
                ))}
              </tbody>
            ))}
          </table>
          <dl className="matrix-erklaerung">
            <div>
              <dt>E-Mail</dt>
              <dd>Geht zusätzlich als E-Mail. Was immer per E-Mail geht, lässt sich nicht abschalten.</dd>
            </div>
            <div>
              <dt>Push</dt>
              <dd>Geht zusätzlich als Mitteilung aufs Telefon, wenn die App dort angemeldet ist.</dd>
            </div>
          </dl>
        </div>
      </section>
      {hinweis}
      {leiste("Alle Änderungen speichern")}
    </form>
  );
}
